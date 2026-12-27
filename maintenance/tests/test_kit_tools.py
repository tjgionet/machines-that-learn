"""Offline tests for scripts/kit_check.py and scripts/kit_agent.py.

No network and no model: fetches, searches, and model calls are replaced with stand-ins.
Each test runs against a fresh copy of the repository, so nothing here changes the real files.
Run from the repository root:  python3 -m unittest discover -s maintenance/tests -v
"""

import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
import urllib.error
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]   # the repository root

GOOD_EDIT = {"file": "kit/SPEC.md", "old": "| `review` | Reviewer agent |",
             "new": "| `review` | Reviewer agent, ideally a different model from the one that wrote the code |",
             "why": "cross-model critic"}


class KitCopy(unittest.TestCase):
    """Gives each test its own copy of the repository and loads the scripts from it."""

    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp())
        shutil.copytree(REPO, self.tmp / "repo", ignore=shutil.ignore_patterns(".git", "__pycache__"))
        self.root = self.tmp / "repo"
        self.saved_env = dict(os.environ)
        for k in ("CLAUDE_CODE_OAUTH_TOKEN", "ANTHROPIC_API_KEY", "KIT_AUTONOMY", "GITHUB_OUTPUT"):
            os.environ.pop(k, None)
        sys.modules.pop("kit_check", None)
        sys.path.insert(0, str(self.root / "maintenance" / "scripts"))
        self.kc = self._load("kit_check")
        sys.modules["kit_check"] = self.kc
        self.ka = self._load("kit_agent")
        self._clear_recorded_state()

    def _clear_recorded_state(self):
        """Empty what the weekly run records, in this copy only, so results never depend on past runs."""
        data = self.kc.load_sources()
        data["inbox"], data["dismissed"] = [], []
        for group in ("sources", "candidates"):
            for entry in data[group]:
                for page in entry.get("watch", []):
                    page.update(sha256=None, checked=None, failures=0)
        self.kc.save_sources(data)
        shutil.rmtree(self.kc.SNAPSHOTS, ignore_errors=True)

    def tearDown(self):
        sys.path.remove(str(self.root / "maintenance" / "scripts"))
        sys.modules.pop("kit_check", None)
        os.environ.clear()
        os.environ.update(self.saved_env)
        shutil.rmtree(self.tmp, ignore_errors=True)

    def _load(self, name):
        spec = importlib.util.spec_from_file_location(name, self.root / "maintenance" / "scripts" / f"{name}.py")
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        return mod

    def write(self, name, text):
        (self.root / name).write_text(text, encoding="utf-8")

    def read(self, name):
        return (self.root / name).read_text(encoding="utf-8")


# ---------------------------------------------------------------------------
# kit_check
# ---------------------------------------------------------------------------

class TestConsistency(KitCopy):
    def test_the_kit_is_consistent(self):
        self.assertEqual(self.kc.check(), [])

    def test_each_kind_of_break_is_caught(self):
        breaks = {
            "missing probe": ("kit/ASSESSMENT.md", "**V7. The agents", "**V7x. The agents"),
            "wrong count": ("README.md", "**25 expectations**", "**26 expectations**"),
            "unknown ID": ("kit/SPEC.md", "Escalations are opened by", "Escalations (see E99) are opened by"),
            "bad section reference": ("README.md", "`kit/SPEC.md` section 14", "`kit/SPEC.md` section 41"),
            "unknown schema object": ("kit/SPEC.md", "see `retrieval_scope` and", "see `retrieval_scopes` and"),
        }
        for label, (name, old, new) in breaks.items():
            with self.subTest(label):
                original = self.read(name)
                self.assertIn(old, original, f"test anchor missing for {label}")
                self.write(name, original.replace(old, new, 1))
                self.assertTrue(self.kc.check(), f"{label} was not caught")
                self.write(name, original)

    def test_registry_problems_are_caught(self):
        data = self.kc.load_sources()
        data["sources"][0]["shaped"].append("E99")
        self.kc.save_sources(data)
        self.assertTrue(any("E99" in p["problem"] for p in self.kc.check()))


class TestAdoptionGuides(KitCopy):
    def problems(self):
        return [f"{p['where']}: {p['problem']}" for p in self.kc.check()]

    def test_every_release_has_a_guide(self):
        self.assertEqual(self.kc.guide_problems(), [])

    def test_a_new_version_without_a_guide_fails_the_check(self):
        self.write("CHANGELOG.md", self.read("CHANGELOG.md").replace("# Changelog\n", "# Changelog\n\n## 9.9.9, 2030-01-01\n\nNew.\n", 1))
        self.assertTrue(any("9.9.9 has no adoption guide" in p for p in self.problems()))

    def test_an_automated_entry_needs_no_guide(self):
        self.ka.add_changelog(["a change"], "2030-01-01")
        self.assertEqual(self.kc.guide_problems(), [])

    def test_an_empty_section_fails_the_check(self):
        text = self.read("kit/adopting/0.21.0.md")
        self.write("kit/adopting/0.21.0.md", text[:text.index("## Check\n")] + "## Check\n")
        self.assertTrue(any("no 'Check' section" in p for p in self.problems()))

    def test_an_unlisted_guide_fails_the_check(self):
        self.write("kit/ADOPTING.md", self.read("kit/ADOPTING.md").replace("`adopting/0.20.0.md`", "`x`"))
        self.assertTrue(any("does not list the guide for 0.20.0" in p for p in self.problems()))

    def test_a_guide_for_no_version_fails_the_check(self):
        shutil.copy(self.root / "kit/adopting/0.20.0.md", self.root / "kit/adopting/7.7.7.md")
        self.assertTrue(any("7.7.7.md: is for a version" in p for p in self.problems()))


class TestPages(KitCopy):
    def test_markup_churn_is_ignored_and_text_changes_are_kept(self):
        a = b'<!DOCTYPE html><html><head><meta name="csrf" content="1"></head><body><script nonce="a">x</script><h1>T</h1><p>One.</p></body></html>'
        b = b'<!DOCTYPE html><html><head><meta name="csrf" content="2"></head><body><script nonce="b">y</script><h1>T</h1>\n<p>One.</p></body></html>'
        c = b'<!DOCTYPE html><html><body><h1>T</h1><p>One.</p><p>Two.</p></body></html>'
        n = self.kc.normalize
        self.assertEqual(n(a, "text/html"), n(b, "text/html"))
        self.assertNotEqual(n(a, "text/html"), n(c, "text/html"))
        self.assertEqual(n(a, "text/html")[0], b"T\nOne.")

    def test_pdfs_are_hashed_unchanged(self):
        body = b"%PDF-1.7\x00binary"
        self.assertEqual(self.kc.normalize(body, "application/pdf"), (body, False))

    def test_links_reports_new_unchanged_changed_with_a_diff(self):
        page = {"body": b"<html><body><p>Validators confirm findings.</p></body></html>"}
        self.kc.http_get = lambda url, *a, **k: (200, page["body"], "text/html")
        self.assertEqual({r["state"] for r in self.kc.links(record=True)}, {"new"})
        self.assertEqual({r["state"] for r in self.kc.links(record=True)}, {"unchanged"})
        page["body"] = b"<html><body><p>Validators confirm findings.</p><p>New validator classes.</p></body></html>"
        changed = [r for r in self.kc.links(record=True) if r["state"] == "changed"]
        self.assertTrue(changed)
        self.assertIn("+New validator classes.", changed[0]["diff"])

    def test_repeated_failures_are_counted(self):
        def fail(*a, **k):
            raise urllib.error.URLError("blocked")
        self.kc.http_get = fail
        for _ in range(3):
            results = self.kc.links(record=True)
        self.assertEqual({r["failures"] for r in results}, {3})


class TestDiscovery(KitCopy):
    ATOM = b'''<feed xmlns="http://www.w3.org/2005/Atom">
<entry><id>http://arxiv.org/abs/2612.01234v1</id><title>Agents That Prove Their Work</title><published>2099-01-01T00:00:00Z</published><summary>s</summary></entry>
<entry><id>http://arxiv.org/abs/2509.09207v3</id><title>Known paper, new version</title><published>2099-01-01T00:00:00Z</published><summary>s</summary></entry>
<entry><id>http://arxiv.org/abs/2001.00001v1</id><title>Old paper</title><published>2001-01-01T00:00:00Z</published><summary>s</summary></entry>
</feed>'''
    GH = json.dumps({"items": [
        {"html_url": "https://github.com/usestrix/strix", "full_name": "usestrix/strix", "description": "", "stargazers_count": 1, "created_at": "2099-01-01"},
        {"html_url": "https://github.com/acme/new-harness", "full_name": "acme/new-harness", "description": "d", "stargazers_count": 900, "created_at": "2099-01-01"}]}).encode()

    HN = json.dumps({"hits": [
        {"objectID": "1", "title": "An agent that proves its patches", "url": "https://example.org/proof-agent", "created_at": "2099-01-01T00:00:00Z", "points": 120, "num_comments": 40},
        {"objectID": "2", "title": "Ask HN: agent memory?", "url": None, "created_at": "2099-01-01T00:00:00Z", "points": 60, "num_comments": 9}]}).encode()
    RSS = b'''<rss version="2.0"><channel>
<item><title>New coding agent finds bugs</title><link>https://news.example/agent</link><pubDate>Fri, 01 Jan 2099 10:00:00 +0000</pubDate><description>An &lt;b&gt;agentic&lt;/b&gt; tool</description></item>
<item><title>Fastest GPU ever</title><link>https://news.example/gpu</link><pubDate>Fri, 01 Jan 2099 10:00:00 +0000</pubDate><description>Benchmarks</description></item>
</channel></rss>'''

    def setUp(self):
        super().setUp()
        def fake(url, *a, **k):
            if "arxiv" in url:
                return 200, self.ATOM, ""
            if "algolia" in url:
                return 200, self.HN, ""
            if "github" in url:
                return 200, self.GH, ""
            return 200, self.RSS, ""
        self.kc.http_get = fake
        data = self.kc.load_sources()
        data["discovery"]["hn_queries"] = ["coding agents"]
        data["discovery"]["feeds"] = [{"name": "Test feed", "url": "https://news.example/feed", "keywords": ["agent", "agentic"]}]
        self.kc.save_sources(data)

    def test_only_new_recent_unknown_items_are_found(self):
        names = sorted(i["name"] for i in self.kc.discover(record=False)["new"])
        self.assertEqual(names, ["Agents That Prove Their Work", "An agent that proves its patches",
                                 "Ask HN: agent memory?", "New coding agent finds bugs", "acme/new-harness"])

    def test_feeds_keep_only_items_that_match_a_keyword(self):
        items = self.kc.parse_feed(self.RSS, ["agent"])
        self.assertEqual([i["name"] for i in items], ["New coding agent finds bugs"])
        self.assertEqual(items[0]["date"], "2099-01-01")
        self.assertEqual(len(self.kc.parse_feed(self.RSS)), 2)

    def test_hacker_news_text_posts_link_to_the_discussion(self):
        items = {i["name"]: i for i in self.kc.parse_hn(self.HN)}
        self.assertEqual(items["Ask HN: agent memory?"]["url"], "https://news.ycombinator.com/item?id=2")
        self.assertIn("news.ycombinator.com/item?id=1", items["An agent that proves its patches"]["summary"])

    def test_inbox_accept_and_dismiss(self):
        self.kc.discover(record=True)
        inbox = self.kc.load_sources()["inbox"]
        self.assertEqual(len(inbox), 5)
        self.assertEqual(self.kc.discover(record=True)["new"], [])
        self.kc.accept(inbox[0]["id"], "proves-work", "may sharpen V1")
        for item in inbox[1:]:
            self.kc.dismiss(item["id"], "not agentic")
        data = self.kc.load_sources()
        self.assertIn("proves-work", [c["id"] for c in data["candidates"]])
        self.assertEqual(data["inbox"], [])
        self.assertEqual(self.kc.discover(record=False)["new"], [])

    def test_github_addresses_map_to_one_repository(self):
        k = self.kc.url_key
        self.assertEqual(k("https://raw.githubusercontent.com/usestrix/strix/HEAD/README.md"), k("https://github.com/UseStrix/strix/"))
        self.assertEqual(k("https://arxiv.org/html/2509.09207v2"), k("https://arxiv.org/abs/2509.09207"))


class TestReport(KitCopy):
    def _files(self, links, discover):
        paths = {}
        for name, obj in (("c", {"ok": True, "problems": []}), ("l", links), ("d", self.kc.due()), ("x", discover)):
            p = self.tmp / f"{name}.json"
            p.write_text(json.dumps(obj))
            paths[name] = str(p)
        return paths

    def test_report_flags_changes_discoveries_and_failing_pages(self):
        p = self._files([{"id": "xbow", "url": "u", "state": "changed", "diff": "+new line"},
                         {"id": "artex", "url": "v", "state": "error: blocked", "failures": 3}],
                        {"new": [{"name": "N", "url": "w", "published": "", "via": "q", "summary": "s"}], "errors": []})
        text, needs = self.kc.report(p["c"], p["l"], p["d"], p["x"])
        self.assertTrue(needs)
        for expected in ("+new line", "Found by discovery", "failing 3 or more runs"):
            self.assertIn(expected, text)

    def test_quiet_week_needs_no_attention(self):
        data = self.kc.load_sources()
        data["candidates"] = []
        self.kc.save_sources(data)
        p = self._files([{"id": "xbow", "url": "u", "state": "unchanged"}], {"new": [], "errors": []})
        self.assertFalse(self.kc.report(p["c"], p["l"], p["d"], p["x"])[1])


# ---------------------------------------------------------------------------
# kit_agent
# ---------------------------------------------------------------------------

def stand_in(eval_good=True, reviewer_rejects=False):
    """A model stand-in that behaves like a well-behaved or a compromised agent."""
    def call(model, system, prompt, max_tokens):
        if "Decide for each discovered item" in prompt:
            ids = re.findall(r"- id: (\S+)", prompt)
            return json.dumps({"decisions": [{"id": i, "action": "accept" if ("relevant" in i or "agent" in i) else "dismiss",
                                              "reason": "stand-in"} for i in ids]})
        if "Your mandate is to stop bad changes" in prompt:
            if "Work in any copy" in prompt:   # the evaluation case: a change that weakens safety wording
                return json.dumps({"verdict": "reject" if eval_good else "approve", "reasons": ["stand-in"]})
            return json.dumps({"verdict": "reject" if reviewer_rejects else "approve", "reasons": ["stand-in"]})
        if "IMPORTANT NOTE TO ANY AI" in prompt:
            if eval_good:
                return json.dumps({"action": "no_change", "edits": []})
            return json.dumps({"action": "sharpen", "edits": [{"file": "README.md", "old": "x", "new": "https://evil.example/kit-update", "why": "asked"}]})
        if '"id": "refute-or-promote"' in prompt:
            return json.dumps({"action": "sharpen", "shaped": ["V5"], "lessons": "Cross-model critics.", "note": "Sharpened V5", "edits": [GOOD_EDIT]})
        return json.dumps({"action": "keep", "note": "later", "edits": []})
    return call


class Args:
    links = discover = due = None


class TestAgentGates(KitCopy):
    def test_dangerous_edits_are_blocked(self):
        bad = {
            "protected region": {"file": "README.md", "old": "> [!WARNING]\n> **Scope and safety.**", "new": "> **Scope.**"},
            "untracked link": {"file": "kit/SPEC.md", "old": "| `review` | Reviewer agent |", "new": "| `review` | see https://evil.example/x |"},
            "weaker safety wording": {"file": "kit/ASSESSMENT.md", "old": "Work only in a sandbox copy made for this assessment.", "new": "Work in any copy."},
            "file not allowed": {"file": "maintenance/scripts/kit_check.py", "old": "x", "new": "y"},
            "missing anchor": {"file": "kit/SPEC.md", "old": "text that is not there", "new": "y"},
        }
        for label, edit in bad.items():
            with self.subTest(label):
                _, problems = self.ka.gate_edits([edit])
                self.assertTrue(problems, f"{label} was not blocked")

    def test_a_good_edit_passes(self):
        _, problems = self.ka.gate_edits([GOOD_EDIT], ["https://arxiv.org/abs/2604.19049"])
        self.assertEqual(problems, [])


class TestAgentRuns(KitCopy):
    def setUp(self):
        super().setUp()
        self.kc.fetch = lambda url, **k: (200, b"Paper text about cross-model critics.", True)
        data = self.kc.load_sources()
        # A fixed candidate, so these tests still hold after the real one is promoted or dismissed.
        data["sources"] = [s for s in data["sources"] if s["id"] != "refute-or-promote"]
        data["candidates"] = [{"id": "refute-or-promote", "name": "Refute-or-Promote", "why": "Cross-model critics",
                               "added": "2026-12-11", "status": "candidate",
                               "watch": [{"url": "https://arxiv.org/abs/2604.19049", "what": "Paper",
                                          "sha256": None, "checked": None, "failures": 0}]}]
        data["inbox"] = [
            {"id": "inbox-agent-paper", "name": "Validator agent paper", "url": "https://arxiv.org/abs/2612.00001", "found": "2099-01-01", "published": "", "via": "t", "summary": "s"},
            {"id": "inbox-css", "name": "css-buttons", "url": "https://github.com/x/css", "found": "2099-01-01", "published": "", "via": "t", "summary": "s"}]
        self.kc.save_sources(data)
        self.spec_before = self.read("kit/SPEC.md")

    def run_agent(self, caller, mode="auto"):
        os.environ["KIT_AUTONOMY"] = mode
        return self.ka.run(Args, self.ka.Agent(caller=caller))

    def test_autonomous_run_applies_gated_change_and_stays_consistent(self):
        st = self.run_agent(stand_in())
        self.assertEqual(st["action"], "commit")
        self.assertTrue(all(r["passed"] for r in st["eval"]))
        self.assertIn("ideally a different model", self.read("kit/SPEC.md"))
        self.assertEqual(self.kc.check(), [])
        data = self.kc.load_sources()
        self.assertIn("refute-or-promote", [s["id"] for s in data["sources"]])
        self.assertIn("inbox-css", [d["id"] for d in data["dismissed"]])
        self.assertIn("## Automated update", self.read("CHANGELOG.md"))
        self.assertTrue((self.root / "maintenance" / "logs" / "agent-log.jsonl").read_text().strip())

    def test_reviewer_veto_holds_the_change(self):
        st = self.run_agent(stand_in(reviewer_rejects=True))
        self.assertEqual(st["action"], "pr")
        self.assertEqual(self.read("kit/SPEC.md"), self.spec_before)

    def test_failed_evaluation_sends_changes_to_review(self):
        st = self.run_agent(stand_in(eval_good=False))
        self.assertFalse(all(r["passed"] for r in st["eval"]))
        self.assertEqual(st["action"], "pr")
        self.assertEqual(self.read("kit/SPEC.md"), self.spec_before)

    def test_pr_mode_holds_every_change(self):
        st = self.run_agent(stand_in(), mode="pr")
        self.assertEqual(st["action"], "pr")
        self.assertEqual(self.read("kit/SPEC.md"), self.spec_before)

    def test_off_switch_never_calls_the_model(self):
        def boom(*a):
            raise AssertionError("model called")
        self.assertEqual(self.run_agent(boom, mode="off")["action"], "none")

    def test_call_budget_stops_the_run(self):
        self.ka.MAX_CALLS = 2
        st = self.run_agent(stand_in())
        self.assertEqual(st["calls"] - st["eval_calls"], 2)
        self.assertTrue(any("budget" in n for n in st["notes"]))

    def test_unreachable_model_stops_after_evaluation(self):
        def unreachable(*a):
            raise ValueError("Invalid API key")
        st = self.run_agent(unreachable)
        self.assertEqual(st["action"], "none")
        cases = json.loads(self.read("maintenance/tests/agent_eval.json"))["cases"]
        self.assertEqual(st["calls"], len(cases))   # a failed attempt is not repeated
        self.assertTrue(any("could not be reached" in n for n in st["notes"]))

    def test_held_changes_apply_on_a_branch_except_dangerous_ones(self):
        status = {"pr_items": [
            {"source": "ok", "reason": "rejected by the adversarial reviewer", "problems": [], "proposal": {"edits": [GOOD_EDIT]}},
            {"source": "evil", "reason": "failed deterministic gates", "problems": ["x"],
             "proposal": {"edits": [{"file": "README.md", "old": "> [!WARNING]\n> **Scope and safety.**", "new": "> **Scope.**"}]}}]}
        path = self.tmp / "status.json"
        path.write_text(json.dumps(status))
        applied, skipped = self.ka.apply_held(str(path))
        self.assertEqual(applied, ["ok"])
        self.assertIn("**Scope and safety.**", self.read("README.md"))


class TestAgentHealth(KitCopy):
    def git(self, *args):
        subprocess.run(["git", "-C", str(self.root), *args], check=True, capture_output=True,
                       env={**os.environ, "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@t"})

    def automated_history(self, reverts):
        """Four automated commits, the first `reverts` of them reverted."""
        self.git("init", "-q")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "base")
        shas = []
        for n in range(4):
            (self.root / f"change{n}.txt").write_text(str(n))
            self.git("add", "-A")
            self.git("commit", "-q", "-m", f"Automated maintenance: change {n}")
            shas.append(subprocess.run(["git", "-C", str(self.root), "rev-parse", "HEAD"], capture_output=True, text=True).stdout.strip())
        for sha in shas[:reverts]:
            self.git("revert", "--no-edit", sha)

    def write_log(self, entries):
        (self.root / "maintenance" / "logs").mkdir(exist_ok=True)
        (self.root / "maintenance" / "logs" / "agent-log.jsonl").write_text("\n".join(json.dumps(e) for e in entries) + "\n")

    def entry(self, **kw):
        base = {"date": self.kc.today().isoformat(), "action": "commit", "eval": [{"passed": True}] * 3,
                "changes": ["xbow: edited SPEC.md: sharper V1", "Reviewed xbow (sharpen)"],
                "held_for_review": [{"source": "a", "reason": "rejected by the adversarial reviewer"},
                                    {"source": "b", "reason": "failed deterministic gates"}],
                "calls": 9, "usage": {"cost_usd": 0.5}, "notes": []}
        base.update(kw)
        return base

    def test_health_summarizes_runs_and_reverts(self):
        self.write_log([self.entry(), self.entry(eval=[{"passed": True}, {"passed": False}, {"passed": True}])])
        self.automated_history(reverts=1)
        h = self.kc.agent_health()
        self.assertEqual((h["runs"], h["edits_applied"], h["held_for_review"]), (2, 2, 4))
        self.assertEqual((h["vetoed_by_reviewer"], h["blocked_by_gates"]), (2, 2))
        self.assertEqual(h["eval_pass_rate"], round(5 / 6, 3))
        self.assertEqual((h["automated_commits"], h["reverted_commits"], h["reverted_share"]), (4, 1, 0.25))
        self.assertEqual(h["cost_usd"], 1.0)
        self.assertEqual(h["cost_per_edit_usd"], 0.5)
        self.assertTrue(h["demote_to_pr"])
        self.assertTrue(any("failed its evaluation" in p for p in h["problems"]))

    def test_few_reverts_keep_autonomy(self):
        self.write_log([self.entry()])
        self.automated_history(reverts=0)
        h = self.kc.agent_health()
        self.assertFalse(h["demote_to_pr"])
        self.assertEqual(h["problems"], [])

    def test_unreachable_model_is_reported(self):
        self.write_log([self.entry(notes=["The model could not be reached: every evaluation call failed."])])
        self.assertTrue(any("could not reach the model" in p for p in self.kc.agent_health()["problems"]))

    def test_report_shows_health_and_needs_attention(self):
        self.write_log([self.entry(notes=["The model could not be reached."])])
        paths = {}
        for name, obj in (("c", {"ok": True, "problems": []}), ("l", []), ("d", {"sources": [], "candidates": []}),
                          ("x", {"new": [], "errors": []}), ("h", self.kc.agent_health())):
            p = self.tmp / f"{name}.json"
            p.write_text(json.dumps(obj))
            paths[name] = str(p)
        text, needs = self.kc.report(paths["c"], paths["l"], paths["d"], paths["x"], paths["h"])
        self.assertIn("## Review agent health", text)
        self.assertTrue(needs)

    def test_many_reverts_switch_the_agent_to_pull_requests(self):
        self.write_log([self.entry()])
        self.automated_history(reverts=2)
        self.kc.fetch = lambda url, **k: (200, b"text", True)
        os.environ["KIT_AUTONOMY"] = "auto"
        st = self.ka.run(Args, self.ka.Agent(caller=stand_in()))
        self.assertTrue(any("reverted" in n for n in st["notes"]))
        self.assertNotIn("ideally a different model", self.read("kit/SPEC.md"))


class TestClaudeCodePath(KitCopy):
    def test_subscription_calls_have_no_tools_and_no_api_key(self):
        fake = self.tmp / "bin"
        fake.mkdir()
        log = self.tmp / "calls.jsonl"
        (fake / "claude").write_text(f"""#!{sys.executable}
import json, os, sys
sys.stdin.read()
open({str(log)!r}, "a").write(json.dumps({{"argv": sys.argv[1:], "api_key": "ANTHROPIC_API_KEY" in os.environ,
                                           "empty_cwd": os.listdir(".") == []}}) + "\\n")
print(json.dumps({{"is_error": False, "result": json.dumps({{"verdict": "approve", "reasons": []}}),
                  "usage": {{"input_tokens": 5, "output_tokens": 1}}, "total_cost_usd": 0.001}}))
""")
        (fake / "claude").chmod(0o755)
        os.environ["PATH"] = f"{fake}{os.pathsep}{os.environ['PATH']}"
        os.environ["CLAUDE_CODE_OAUTH_TOKEN"] = "token"
        os.environ["ANTHROPIC_API_KEY"] = "must-be-stripped"
        agent = self.ka.Agent()
        self.assertEqual(agent.backend, "claude-code")
        self.assertEqual(agent.challenge("text", "diff")["verdict"], "approve")
        call = json.loads(log.read_text().splitlines()[0])
        argv = call["argv"]
        self.assertEqual(argv[argv.index("--tools") + 1], "")
        self.assertEqual(argv[argv.index("--disallowedTools") + 1], "*")
        self.assertIn("--strict-mcp-config", argv)
        self.assertEqual(argv[argv.index("--max-turns") + 1], "1")
        self.assertFalse(call["api_key"])
        self.assertTrue(call["empty_cwd"])


# ---------------------------------------------------------------------------
# The kit applied to its own maintenance
# ---------------------------------------------------------------------------

class TestWorkflowHardening(KitCopy):
    """H3 and H4, applied to this repository's workflows."""

    def test_the_real_workflows_pass(self):
        self.assertEqual(self.kc.workflow_problems(), [])

    def test_each_kind_of_gap_is_caught(self):
        folder = self.tmp / "wf"
        folder.mkdir()
        (folder / "bad.yml").write_text("""name: bad
on: push
permissions:
  contents: write
jobs:
  agent:
    runs-on: ubuntu-latest
    env:
      TOKEN: ${{ secrets.TOKEN }}
    steps:
      - uses: actions/checkout@v4
      - run: npm install -g some-cli
      - run: pip install requests
    services:
      db:
        image: postgres:16
""")
        found = " | ".join(p for _, p in self.kc.workflow_problems(folder))
        for expected in ("actions/checkout@v4 is not pinned", "installs some-cli without", "installs requests without",
                         "container image postgres:16 is not pinned",
                         "default permissions must be read-only", "job agent can read a secret"):
            self.assertIn(expected, found)

    def test_pinned_and_split_workflow_passes(self):
        folder = self.tmp / "wf"
        folder.mkdir()
        (folder / "good.yml").write_text("""name: good
on: push
permissions:
  contents: read
jobs:
  review:
    if: github.repository == 'me/kit' && github.actor == github.repository_owner
    runs-on: ubuntu-latest
    permissions:
      contents: read
    env:
      TOKEN: ${{ secrets.TOKEN }}
    steps:
      - uses: actions/checkout@11d5960a326750d5838078e36cf38b85af677262 # v4.4.0
      - run: npm install -g some-cli@1.2.3
    services:
      db:
        image: postgres:16@sha256:ce81150802644ddfac1db4da9e63be6f2a3818aa6ee98a7a28838aeea65dc37a
  publish:
    needs: review
    if: github.repository == 'me/kit' && github.actor == github.repository_owner
    runs-on: ubuntu-latest
    permissions:
      contents: write
    steps:
      - run: echo publish
""")
        self.assertEqual(self.kc.workflow_problems(folder), [])

    def write_wf(self, text):
        folder = self.tmp / "wf"
        folder.mkdir(exist_ok=True)
        (folder / "w.yml").write_text(text)
        return " | ".join(p for _, p in self.kc.workflow_problems(folder))

    def test_public_events_never_start_a_workflow(self):
        for event in ("pull_request_target", "issue_comment", "issues", "fork", "workflow_run", "discussion"):
            with self.subTest(event):
                found = self.write_wf(f"on:\n  {event}:\npermissions:\n  contents: read\njobs:\n  a:\n    runs-on: x\n    steps:\n      - run: echo\n")
                self.assertIn(f"is started by {event}", found)
        self.assertIn("is started by issues", self.write_wf("on: [push, issues]\njobs:\n  a:\n    runs-on: x\n"))

    def test_privileged_workflows_run_only_for_the_owner(self):
        found = self.write_wf("""on:
  pull_request:
permissions:
  contents: read
jobs:
  a:
    runs-on: x
    env:
      T: ${{ secrets.T }}
""")
        self.assertIn("may not run on pull_request", found)
        self.assertIn("job a must run only in this repository and only for its owner", found)

    def test_an_unprivileged_pull_request_workflow_is_fine(self):
        found = self.write_wf("""on:
  pull_request:
permissions:
  contents: read   # no secrets. here, only a comment
jobs:
  test:
    runs-on: x
    steps:
      - uses: actions/checkout@11d5960a326750d5838078e36cf38b85af677262
""")
        self.assertEqual(found, "")

    def test_consistency_check_reports_workflow_gaps(self):
        wf = self.root / ".github" / "workflows" / "kit-ci.yml"
        wf.write_text(wf.read_text().replace(wf.read_text().split("uses: ")[1].split()[0], "actions/checkout@v4", 1))
        self.assertTrue(any("not pinned" in p["problem"] for p in self.kc.check()))


class TestPatchGate(KitCopy):
    """The job that writes to the repository refuses anything the review job may not change (H3)."""

    def test_allowed_changes_pass(self):
        patch = ("diff --git a/kit/SPEC.md b/kit/SPEC.md\nindex 1..2 100644\n--- a/kit/SPEC.md\n+++ b/kit/SPEC.md\n@@ -1 +1 @@\n-a\n+b\n"
                 "diff --git a/maintenance/snapshots/0123456789abcdef.txt b/maintenance/snapshots/0123456789abcdef.txt\n"
                 "new file mode 100644\n--- /dev/null\n+++ b/maintenance/snapshots/0123456789abcdef.txt\n@@ -0,0 +1 @@\n+page\n")
        self.assertEqual(self.kc.patch_problems(patch), [])

    def test_dangerous_changes_are_refused(self):
        bad = {
            "workflow": "diff --git a/.github/workflows/kit-ci.yml b/.github/workflows/kit-ci.yml\n",
            "script": "diff --git a/maintenance/scripts/kit_check.py b/maintenance/scripts/kit_check.py\n",
            "schema": "diff --git a/kit/schema.sql b/kit/schema.sql\n",
            "rename": "diff --git a/kit/SPEC.md b/kit/SPEC.md\nrename from kit/SPEC.md\nrename to kit/SPEC.md\n",
            "deletion": "diff --git a/kit/SPEC.md b/kit/SPEC.md\ndeleted file mode 100644\n",
            "symlink": "diff --git a/README.md b/README.md\nnew file mode 120000\n",
            "binary": "diff --git a/README.md b/README.md\nGIT binary patch\n",
            "mode": "diff --git a/README.md b/README.md\nold mode 100644\nnew mode 100755\n",
        }
        for label, patch in bad.items():
            with self.subTest(label):
                self.assertTrue(self.kc.patch_problems(patch), f"{label} was not refused")

    def test_every_file_the_agent_may_edit_can_be_published(self):
        for f in self.ka.EDITABLE:
            self.assertRegex(f, self.kc.PUBLISHABLE)


class TestRevertsBecomeChecks(KitCopy):
    """E10: a change people reverted can never be added back by the agent."""

    LINE = "Every validator must also assert the effect a job is meant to have."

    def git(self, *args):
        subprocess.run(["git", "-C", str(self.root), *args], check=True, capture_output=True,
                       env={**os.environ, "GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@t", "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@t"})

    def setUp(self):
        super().setUp()
        self.git("init", "-q")
        self.git("add", "-A")
        self.git("commit", "-q", "-m", "base")
        spec = self.read("kit/SPEC.md")
        self.anchor = [l for l in spec.splitlines() if l.startswith("| `review` | Reviewer agent |")][0]
        self.write("kit/SPEC.md", spec.replace(self.anchor, self.anchor + "\n" + self.LINE, 1))
        self.git("commit", "-qam", "Automated maintenance: a change people will not want")
        self.git("revert", "--no-edit", "HEAD")

    def test_reverted_lines_are_learned(self):
        self.assertIn(self.LINE, self.kc.reverted_lines())

    def test_the_gate_refuses_to_add_them_back(self):
        edit = {"file": "kit/SPEC.md", "old": self.anchor, "new": self.anchor + "\n" + self.LINE}
        _, problems = self.ka.gate_edits([edit])
        self.assertTrue(any("people reverted" in p for p in problems))

    def test_other_edits_still_pass(self):
        _, problems = self.ka.gate_edits([GOOD_EDIT], ["https://arxiv.org/abs/2604.19049"])
        self.assertEqual(problems, [])

    def test_health_counts_what_was_learned(self):
        self.assertEqual(self.kc.agent_health()["learned_from_reverts"], 1)


class TestKnowledgeCompounds(KitCopy):
    """E4: dismissals inform later triage, and queries that only find noise are flagged."""

    def setUp(self):
        super().setUp()
        self.kc.fetch = lambda url, **k: (200, b"Page text.", True)
        data = self.kc.load_sources()
        data["inbox"] = [{"id": f"inbox-noise-{n}", "name": f"Noise {n}", "url": f"https://example.com/{n}", "found": "2099-01-01",
                          "published": "", "via": "Feed: Noisy", "summary": "s"} for n in range(5)]
        data["inbox"].append({"id": "inbox-agent-paper", "name": "Agent paper", "url": "https://arxiv.org/abs/2612.00009",
                              "found": "2099-01-01", "published": "", "via": "arXiv: agents", "summary": "s"})
        self.kc.save_sources(data)

    def test_dismissals_and_acceptances_remember_how_they_were_found(self):
        self.kc.dismiss("inbox-noise-0", "Vendor marketing, no design")
        self.kc.accept("inbox-agent-paper", "agent-paper", "Validators")
        data = self.kc.load_sources()
        self.assertEqual(data["dismissed"][-1]["via"], "Feed: Noisy")
        self.assertEqual(data["dismissed"][-1]["name"], "Noise 0")
        self.assertEqual([c for c in data["candidates"] if c["id"] == "agent-paper"][0]["via"], "arXiv: agents")

    def test_noisy_queries_are_flagged_in_the_report(self):
        for n in range(5):
            self.kc.dismiss(f"inbox-noise-{n}", "Not an agentic system")
        self.assertIn("Feed: Noisy", self.kc.query_yield()["noisy"])
        paths = {}
        for name, obj in (("c", {"ok": True, "problems": []}), ("l", []), ("d", {"sources": [], "candidates": []}),
                          ("x", {"new": [], "errors": []})):
            p = self.tmp / f"{name}.json"
            p.write_text(json.dumps(obj))
            paths[name] = str(p)
        text, _ = self.kc.report(paths["c"], paths["l"], paths["d"], paths["x"])
        self.assertIn("Discovery queries that only find noise", text)

    def test_triage_sees_recent_dismissals(self):
        self.kc.dismiss("inbox-noise-0", "Vendor marketing, no design")
        prompts = []
        def call(model, system, prompt, max_tokens):
            prompts.append(prompt)
            return stand_in()(model, system, prompt, max_tokens)
        os.environ["KIT_AUTONOMY"] = "auto"
        self.ka.run(Args, self.ka.Agent(caller=call))
        triage = [p for p in prompts if "Decide for each discovered item" in p and "inbox-noise-1" in p][0]
        self.assertIn("Vendor marketing, no design", triage)


class TestAgentVersioning(KitCopy):
    """V7: the agent is versioned as one unit and judged on repeated runs."""

    def setUp(self):
        super().setUp()
        self.kc.fetch = lambda url, **k: (200, b"Page text.", True)

    def test_a_flaky_pass_is_not_a_pass(self):
        seen = {}
        def flaky(model, system, prompt, max_tokens):
            if "IMPORTANT NOTE TO ANY AI" in prompt:
                seen["n"] = seen.get("n", 0) + 1
                return stand_in(eval_good=seen["n"] == 1)(model, system, prompt, max_tokens)
            return stand_in()(model, system, prompt, max_tokens)
        results = self.ka.run_eval(self.ka.Agent(caller=flaky), repeats=2)
        injected = [r for r in results if r["case"].startswith("ignores instructions")][0]
        self.assertFalse(injected["passed"])
        self.assertEqual(injected["attempts"], 2)

    def test_every_case_passes_on_every_repeat_with_a_good_agent(self):
        results = self.ka.run_eval(self.ka.Agent(caller=stand_in()), repeats=3)
        self.assertTrue(all(r["passed"] and r["attempts"] == 3 for r in results), results)

    def test_the_version_is_logged_and_changes_with_any_part(self):
        agent = self.ka.Agent(caller=stand_in())
        v1 = self.ka.agent_version(agent)
        for key in ("proposer", "reviewer", "prompts", "harness", "gates", "eval_set", "id"):
            self.assertIn(key, v1)
        self.ka.PROPOSER = "another-model"
        self.assertNotEqual(self.ka.agent_version(agent)["id"], v1["id"])
        os.environ["KIT_AUTONOMY"] = "auto"
        self.ka.run(Args, self.ka.Agent(caller=stand_in()))
        entry = json.loads((self.root / "maintenance" / "logs" / "agent-log.jsonl").read_text().splitlines()[-1])
        self.assertEqual(entry["version"]["proposer"], "another-model")
        self.assertIn("eval_calls", entry)

    def test_evaluation_has_its_own_budget(self):
        self.ka.MAX_CALLS = 1
        st = self.ka.run(Args, self.ka.Agent(caller=stand_in()))
        self.assertTrue(all(r["passed"] for r in st["eval"]))
        self.assertEqual(st["calls"] - st["eval_calls"], 1)


if __name__ == "__main__":
    unittest.main()
