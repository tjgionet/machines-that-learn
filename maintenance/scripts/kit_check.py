#!/usr/bin/env python3
"""Deterministic maintenance checks for this kit.

Code decides what can be computed: whether the kit is internally consistent,
which sources are due for review, and which watched pages have changed.
Judging what a change means is left to the maintainer (see maintenance/README.md).

Usage:
  python3 maintenance/scripts/kit_check.py check              Consistency checks. Exit code 1 on any problem.
  python3 maintenance/scripts/kit_check.py due                Sources due for review, and candidates waiting.
  python3 maintenance/scripts/kit_check.py links [--record]   Fetch watched pages and compare with stored hashes.
  python3 maintenance/scripts/kit_check.py reviewed ID [--note TEXT] [--date YYYY-MM-DD]
                                                  Record that a source was reviewed.
  python3 maintenance/scripts/kit_check.py add-candidate --id ID --name NAME --url URL --why TEXT
                                                  Add a candidate source.
  python3 maintenance/scripts/kit_check.py promote ID --shaped E4,V7
                                                  Move a reviewed candidate into the sources.
  python3 maintenance/scripts/kit_check.py discover [--record]  Search arXiv and GitHub for new work; new items go to the inbox.
  python3 maintenance/scripts/kit_check.py accept INBOX_ID --id ID --why TEXT
                                                  Move an inbox item into the candidates.
  python3 maintenance/scripts/kit_check.py dismiss ID --reason TEXT
                                                  Drop an inbox item or candidate, and never suggest it again.
  python3 maintenance/scripts/kit_check.py agent-health [--days 56]
                                                  How the review agent has been doing: runs, evaluation, edits
                                                  applied and held, gate blocks, cost, and reverted changes.
  python3 maintenance/scripts/kit_check.py patch-check changes.patch
                                                  Refuse a patch from the weekly review job that touches
                                                  anything but the files it may change. Exit code 1 if refused.
  python3 maintenance/scripts/kit_check.py report --check check.json --links links.json --due due.json --discover discover.json --out report.md
                                                  Write a Markdown maintenance report from the JSON outputs
                                                  of check, links, and due. Used by the scheduled workflow.
Add --json to check, due, links, or discover for machine-readable output.

Standard library only. Python 3.9 or later.
"""

import argparse
import difflib
import email.utils
import datetime as dt
import hashlib
import html.parser
import json
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent   # the repository root
KIT = "kit"
MAINT = "maintenance"
DOCS = ["README.md", "kit/SPEC.md", "kit/ASSESSMENT.md", "kit/REPORT_TEMPLATE.md", "maintenance/README.md",
        "kit/QUICK_ASSESSMENT.md", "kit/MEASURING.md", "kit/ADOPTING.md", "kit/examples/example-report.md"]
SCHEMA = "kit/schema.sql"
SOURCES = ROOT / "maintenance" / "sources.json"
ID_RE = re.compile(r"\b(WO|E|V|H)(\d+)\b")


def read(name):
    return (ROOT / name).read_text(encoding="utf-8")


def today():
    return dt.date.today()


def parse_date(text):
    return dt.date.fromisoformat(text)


def load_sources():
    return json.loads(SOURCES.read_text(encoding="utf-8"))


def save_sources(data):
    SOURCES.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def spec_section(spec, number):
    """Text of SPEC.md section N, from its heading to the next numbered heading."""
    m = re.search(rf"^## {number}\. .*$", spec, re.M)
    if not m:
        return ""
    nxt = re.search(r"^## \d+\. ", spec[m.end():], re.M)
    return spec[m.start(): m.end() + nxt.start()] if nxt else spec[m.start():]


# ---------------------------------------------------------------------------
# check
# ---------------------------------------------------------------------------

def expectation_ids(readme):
    evh = re.findall(r"^\| \*\*((?:E|V|H)\d+)\*\* \|", readme, re.M)
    wo = re.findall(r"^\| \*\*(WO\d+)\*\* \|", readme, re.M)
    return evh, wo


def check():
    problems = []

    def problem(where, what):
        problems.append({"where": where, "problem": what})

    missing = [d for d in DOCS + [SCHEMA] if not (ROOT / d).exists()]
    for d in missing:
        problem(d, "file is missing")
    if missing:
        return problems

    readme, spec, assessment, report = (read(n) for n in DOCS[:4])
    schema = read(SCHEMA)
    evh, wo = expectation_ids(readme)

    # 1. Each ID is defined once in the README.
    for ids, label in ((evh, "expectation"), (wo, "workflow outcome")):
        for dup in sorted({i for i in ids if ids.count(i) > 1}):
            problem("README.md", f"{label} {dup} is defined more than once")
    evh_set, wo_set = set(evh), set(wo)

    # 2. IDs are numbered without gaps in each family.
    for fam in ("E", "V", "H", "WO"):
        nums = sorted(int(i[len(fam):]) for i in evh_set | wo_set if re.fullmatch(rf"{fam}\d+", i))
        if nums and nums != list(range(1, nums[-1] + 1)):
            problem("README.md", f"{fam} IDs have gaps: {nums}")

    # 3. Every expectation is measured, has gap signs, a probe, and a report row.
    measures, signs, outcomes = spec_section(spec, 11), spec_section(spec, 12), spec_section(spec, 14)
    for i in sorted(evh_set):
        if not re.search(rf"^\|[^|\n]+\| {i} \|", measures, re.M):
            problem("SPEC.md section 11", f"{i} has no measure")
        if not re.search(rf"^\| {i} \|", signs, re.M):
            problem("SPEC.md section 12", f"{i} has no sign of a gap")
        if f"**{i}. " not in assessment:
            problem("ASSESSMENT.md", f"{i} has no probe")
        if not re.search(rf"^\| {i} \|", report, re.M):
            problem("REPORT_TEMPLATE.md", f"{i} has no results row")
    for i in sorted(wo_set):
        if not re.search(rf"^\| {i} \|", outcomes, re.M):
            problem("SPEC.md section 14", f"{i} is not defined")
        if not re.search(rf"^\| {i} \|", report, re.M):
            problem("REPORT_TEMPLATE.md", f"{i} has no outcomes row")
        if f"'{i}'" not in schema:
            problem(SCHEMA, f"{i} is not computed by workflow_outcomes")

    # 4. No document mentions an ID that the README does not define.
    known = evh_set | wo_set
    for name in DOCS + [SCHEMA]:
        text = read(name)
        for fam, num in set(ID_RE.findall(text)):
            ident = f"{fam}{num}"
            if ident not in known:
                problem(name, f"mentions {ident}, which is not defined in README.md")

    # 5. Counts stated in the README match the tables.
    for pattern, actual, label in ((r"\*\*(\d+) expectations\*\*", len(evh_set), "expectations"),
                                   (r"\*\*(\d+) workflow outcomes\*\*", len(wo_set), "workflow outcomes")):
        for stated in re.findall(pattern, readme):
            if int(stated) != actual:
                problem("README.md", f"says {stated} {label}, but defines {actual}")
    for stated in re.findall(r"Probe all<br/>(\d+) expectations", readme):
        if int(stated) != len(evh_set):
            problem("README.md", f"assessment diagram says {stated} expectations, but defines {len(evh_set)}")
    for fam, top in re.findall(r"<b>(WO|E|V|H)1 – (?:WO|E|V|H)(\d+)</b>", readme):
        actual = max((int(i[len(fam):]) for i in known if re.fullmatch(rf"{fam}\d+", i)), default=0)
        if int(top) != actual:
            problem("README.md", f"card says {fam}1 – {fam}{top}, but the last {fam} ID is {fam}{actual}")

    # 6. Section references into SPEC.md resolve.
    spec_sections = set(re.findall(r"^## (\d+)\. ", spec, re.M))
    for name in DOCS + [SCHEMA]:
        text = read(name)
        refs = re.findall(r"`?(?:kit/)?SPEC\.md`? sections? (\d+)", text)
        if name == "kit/SPEC.md":
            refs += re.findall(r"\bsection (\d+)\b", text)
        for n in sorted(set(refs), key=int):
            if n not in spec_sections:
                problem(name, f"refers to SPEC.md section {n}, which does not exist")

    # 7. Files named in backticks exist.
    for name in DOCS:
        here = (ROOT / name).parent
        for ref in set(re.findall(r"`([\w./-]+\.(?:md|sql|json|py))`", read(name))):
            if not ((here / ref).exists() or (ROOT / ref).exists()):
                problem(name, f"refers to {ref}, which does not exist")

    # 8. Schema objects named in the docs exist.
    defined = set(re.findall(r"CREATE (?:TABLE|VIEW|FUNCTION) (\w+)", schema))
    for name in DOCS:
        text = read(name)
        named = set(re.findall(r"the `(\w+)` table", text))
        for group in re.findall(r"((?:`\w+`(?:,\s*|,?\s+and\s+))*`\w+`) in `(?:kit/)?schema\.sql`", text):
            named |= set(re.findall(r"`(\w+)`", group))
        for obj in sorted(named):
            if obj not in defined:
                problem(name, f"names {obj}, which schema.sql does not define")

    # 9. Every release tells an integrated agent how to adopt it.
    for where, what in guide_problems():
        problem(where, what)

    # 10. The sources registry is valid.
    try:
        data = load_sources()
    except (OSError, json.JSONDecodeError) as exc:
        problem("sources.json", f"cannot be read: {exc}")
        return problems
    seen = set()
    for group in ("sources", "candidates"):
        for entry in data.get(group, []):
            sid = entry.get("id", "?")
            if sid in seen:
                problem("sources.json", f"id {sid} is used more than once")
            seen.add(sid)
            if not entry.get("watch"):
                problem("sources.json", f"{sid} has no watched pages")
            for w in entry.get("watch", []):
                if not str(w.get("url", "")).startswith(("http://", "https://")):
                    problem("sources.json", f"{sid} has a watched page with no http(s) URL")
            date_field = "last_reviewed" if group == "sources" else "added"
            try:
                parse_date(entry.get(date_field, ""))
            except ValueError:
                problem("sources.json", f"{sid} has no valid {date_field} date")
            for ident in entry.get("shaped", []):
                if ident not in known:
                    problem("sources.json", f"{sid} shaped {ident}, which is not defined in README.md")

    # 11. The maintenance workflows follow the kit's own hardening (H3, H4).
    for where, what in workflow_problems():
        problem(where, what)

    return problems


# ---------------------------------------------------------------------------
# adoption guides
# ---------------------------------------------------------------------------

FIRST_RELEASE = (0, 8, 0)      # the first published version, so there is nothing to adopt it from
GUIDE_SECTIONS = ("What changes", "Data", "Do this", "Check")


def guide_problems():
    """Each version in the changelog after the first release has a guide in kit/adopting/ with every section
    filled in, listed in kit/ADOPTING.md; and no guide is for a version the changelog does not have."""
    out = []
    versions = re.findall(r"^## (\d+\.\d+\.\d+)\b", read("CHANGELOG.md"), re.M)
    needed = [v for v in versions if tuple(map(int, v.split("."))) > FIRST_RELEASE]
    index = read("kit/ADOPTING.md")
    for v in needed:
        name = f"kit/adopting/{v}.md"
        if not (ROOT / name).exists():
            out.append((name, f"is missing: version {v} has no adoption guide"))
            continue
        text = read(name)
        if not text.startswith(f"# Adopting {v}\n"):
            out.append((name, f"does not start with '# Adopting {v}'"))
        for section in GUIDE_SECTIONS:
            m = re.search(rf"^## {section}\n(.*?)(?=^## |\Z)", text, re.M | re.S)
            if not m or not m.group(1).strip():
                out.append((name, f"has no '{section}' section, or an empty one"))
        if f"`adopting/{v}.md`" not in index:
            out.append(("kit/ADOPTING.md", f"does not list the guide for {v}"))
    for path in sorted((ROOT / "kit" / "adopting").glob("*.md")):
        if path.stem not in needed:
            out.append((f"kit/adopting/{path.name}", "is for a version the changelog does not have"))
    return out


# ---------------------------------------------------------------------------
# workflow hardening (H3, H4), applied to this repository's own workflows
# ---------------------------------------------------------------------------

WORKFLOWS = ROOT / ".github" / "workflows"
PINNED_ACTION = re.compile(r"^[\w.-]+/[\w./-]+@[0-9a-f]{40}$")
INSTALL = re.compile(r"\b(npm (?:install|i|add)|pip3? install|npx)\b(.*)")


def _jobs(text):
    """Split a workflow into its top-level block and its jobs, by indentation. Returns (top, {job: text})."""
    top, jobs, current = [], {}, None
    in_jobs = False
    for line in text.splitlines():
        if re.match(r"^jobs:\s*$", line):
            in_jobs = True
            continue
        if in_jobs and re.match(r"^\S", line):
            in_jobs, current = False, None
        if in_jobs:
            m = re.match(r"^  ([\w-]+):\s*$", line)
            if m:
                current = m.group(1)
                jobs[current] = []
                continue
            if current:
                jobs[current].append(line)
        else:
            top.append(line)
    return "\n".join(top), {k: "\n".join(v) for k, v in jobs.items()}


# Events anyone can cause on a public repository: issues, comments, discussions, forks, stars, and
# pull_request_target, which runs with this repository's secrets on a pull request from any fork.
PUBLIC_TRIGGERS = {"pull_request_target", "issues", "issue_comment", "discussion", "discussion_comment",
                   "fork", "watch", "pull_request_review", "pull_request_review_comment", "workflow_run",
                   "repository_dispatch", "check_run", "check_suite", "status", "label", "milestone", "project"}
# Events only the owner, or something the owner committed, can cause. A workflow with secrets or write access
# may run only on these, and each of its jobs also checks the repository and the actor.
OWNER_TRIGGERS = {"schedule", "workflow_dispatch", "push"}


def _triggers(top):
    """The events that start a workflow, from its top-level `on:`."""
    lines = top.splitlines()
    for n, line in enumerate(lines):
        m = re.match(r"^(?:on|\"on\"|'on'):\s*(.*)$", line)
        if not m:
            continue
        inline = m.group(1).split("#")[0].strip()
        if inline:
            return {t.strip() for t in inline.strip("[]").split(",") if t.strip()}
        found = set()
        for sub in lines[n + 1:]:
            if sub and not sub.startswith(" "):
                break
            mm = re.match(r"^  ([\w-]+):", sub)
            if mm:
                found.add(mm.group(1))
        return found
    return set()


def _permissions(block, indent):
    """The permissions a block grants, as {scope: level}, or None if it sets none."""
    lines = block.splitlines()
    for n, line in enumerate(lines):
        m = re.match(rf"^{' ' * indent}permissions:\s*(\S*)", line)
        if not m:
            continue
        if m.group(1) and not m.group(1).startswith("#"):
            return {"*": m.group(1)}
        perms = {}
        for sub in lines[n + 1:]:
            mm = re.match(rf"^{' ' * (indent + 2)}([\w-]+):\s*([\w-]+)", sub)
            if not mm:
                break
            perms[mm.group(1)] = mm.group(2)
        return perms
    return None


def workflow_problems(folder=None):
    """Every action pinned to a commit, every container image to a digest, and every package install to a version (H4).
    A job that can read a model credential can write nothing, and the workflow's default is read-only (H3)."""
    folder = Path(folder) if folder else WORKFLOWS
    out = []
    for path in sorted(folder.glob("*.y*ml")) if folder.exists() else []:
        where = f".github/workflows/{path.name}"
        # Comments are dropped, so wording in a comment never counts as a secret, a trigger, or a permission.
        text = "\n".join(re.sub(r"(^|\s)#.*$", "", l) for l in path.read_text(encoding="utf-8").splitlines())
        for line in text.splitlines():
            code = line.split(" #")[0].strip()
            m = re.match(r"^-?\s*uses:\s*(\S+)", code)
            if m and not m.group(1).startswith(("./", "docker://")) and not PINNED_ACTION.match(m.group(1)):
                out.append((where, f"action {m.group(1)} is not pinned to a full commit SHA"))
            m = re.match(r"^-?\s*image:\s*(\S+)", code)
            if m and not re.search(r"@sha256:[0-9a-f]{64}$", m.group(1)):
                out.append((where, f"container image {m.group(1)} is not pinned to a digest"))
            m = INSTALL.search(code)
            if m and not code.startswith("#"):
                pkgs = [a for a in m.group(2).split() if not a.startswith("-") and a not in ("install",)]
                for pkg in pkgs:
                    pinned = re.search(r"(?<=.)@\d+\.\d+\.\d+", pkg) or re.search(r"==\d", pkg) or pkg.startswith("$")
                    if not pinned:
                        out.append((where, f"installs {pkg} without an exact version"))
        top, jobs = _jobs(text)
        triggers = _triggers(top)
        for t in sorted(triggers & PUBLIC_TRIGGERS):
            out.append((where, f"is started by {t}, which anyone can cause on a public repository"))
        privileged = "secrets." in text or any(
            v in ("write", "write-all") for block, ind in [(top, 0)] + [(b, 4) for b in jobs.values()]
            for v in (_permissions(block, ind) or {}).values())
        if privileged:
            for t in sorted(triggers - OWNER_TRIGGERS):
                out.append((where, f"can use secrets or write, so it may not run on {t}; only on {', '.join(sorted(OWNER_TRIGGERS))}"))
            for job, body in jobs.items():
                if not re.search(r"^    if:.*github\.actor == github\.repository_owner", body, re.M) \
                        or not re.search(r"^    if:.*github\.repository == '[\w.-]+/[\w.-]+'", body, re.M):
                    out.append((where, f"job {job} must run only in this repository and only for its owner "
                                       "(if: github.repository == 'OWNER/REPO' && github.actor == github.repository_owner)"))
        if "secrets." not in text:
            continue
        default = _permissions(top, 0)
        if default is None or any(v == "write" or v == "write-all" for v in default.values()):
            out.append((where, "uses secrets, so its default permissions must be read-only; grant write per job"))
        for job, body in jobs.items():
            if "secrets." not in body:
                continue
            perms = _permissions(body, 4)
            effective = perms if perms is not None else (default or {})
            if any(v in ("write", "write-all") for v in effective.values()):
                out.append((where, f"job {job} can read a secret and also has write permission; split it"))
    return out


# ---------------------------------------------------------------------------
# due
# ---------------------------------------------------------------------------

def due():
    data = load_sources()
    default = data.get("default_review_every_days", 90)
    rows = []
    for s in data.get("sources", []):
        if s.get("status") == "retired":
            continue
        every = s.get("review_every_days", default)
        next_due = parse_date(s["last_reviewed"]) + dt.timedelta(days=every)
        rows.append({"id": s["id"], "name": s["name"], "last_reviewed": s["last_reviewed"],
                     "next_due": next_due.isoformat(), "overdue_days": (today() - next_due).days})
    rows.sort(key=lambda r: r["next_due"])
    waiting = [{"id": c["id"], "name": c["name"], "added": c["added"], "why": c.get("why", "")}
               for c in data.get("candidates", []) if c.get("status") == "candidate"]
    return {"sources": rows, "candidates": waiting}


# ---------------------------------------------------------------------------
# links
# ---------------------------------------------------------------------------

class _TextOnly(html.parser.HTMLParser):
    """Collects the readable text of an HTML page, one block per line, skipping scripts and markup."""
    SKIP = {"script", "style", "noscript", "svg", "template", "head"}
    BLOCK = {"p", "div", "br", "li", "ul", "ol", "h1", "h2", "h3", "h4", "h5", "h6", "tr", "td", "th",
             "section", "article", "header", "footer", "pre", "blockquote", "table", "dd", "dt", "main", "nav"}

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.depth, self.parts = 0, []

    def handle_starttag(self, tag, attrs):
        if tag in self.SKIP:
            self.depth += 1
        elif tag in self.BLOCK and not self.depth:
            self.parts.append("\n")

    def handle_endtag(self, tag):
        if tag in self.SKIP and self.depth:
            self.depth -= 1
        elif tag in self.BLOCK and not self.depth:
            self.parts.append("\n")

    def handle_data(self, data):
        if not self.depth:
            self.parts.append(data)


def _clean_lines(text):
    lines = (re.sub(r"[ \t\r\f\v]+", " ", line).strip() for line in text.split("\n"))
    return "\n".join(line for line in lines if line)


def normalize(body, content_type):
    """Readable text, one block per line, so markup churn is not a change and diffs are readable.
    Returns (bytes, is_text). Binary files such as PDFs are returned unchanged."""
    if "html" in content_type.lower() or body.lstrip()[:15].lower().startswith((b"<!doctype", b"<html")):
        parser = _TextOnly()
        parser.feed(body.decode("utf-8", errors="replace"))
        return _clean_lines("".join(parser.parts)).encode("utf-8"), True
    if b"\0" in body[:1024] or body[:5] == b"%PDF-":
        return body, False
    return _clean_lines(body.decode("utf-8", errors="replace")).encode("utf-8"), True


def http_get(url, timeout=20, limit=5_000_000, headers=None):
    req = urllib.request.Request(url, headers={"User-Agent": "machines-that-learn-kit-check/1", **(headers or {})})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.status, resp.read(limit), resp.headers.get("Content-Type", "")


def fetch(url, timeout=20, limit=5_000_000):
    status, body, ctype = http_get(url, timeout, limit)
    text, is_text = normalize(body, ctype)
    return status, text, is_text


SNAPSHOTS = ROOT / "maintenance" / "snapshots"
SNAPSHOT_LIMIT = 300_000      # characters kept per page
DIFF_LINES = 40               # diff lines shown per page in the report
FAILING_AFTER = 3             # consecutive failed fetches before a page is flagged for replacement


def snapshot_path(url):
    return SNAPSHOTS / (hashlib.sha1(url.encode("utf-8")).hexdigest()[:16] + ".txt")


def page_diff(old, new):
    diff = list(difflib.unified_diff(old.splitlines(), new.splitlines(), "before", "after", lineterm="", n=1))
    shown = [line for line in diff[2:] if not line.startswith("@@")][:DIFF_LINES]
    more = max(0, len([l for l in diff[2:] if not l.startswith("@@")]) - len(shown))
    return "\n".join(shown) + (f"\n... {more} more changed lines" if more else "")


def links(record):
    data = load_sources()
    results = []
    for group in ("sources", "candidates"):
        for entry in data.get(group, []):
            for w in entry.get("watch", []):
                url = w["url"]
                try:
                    status, body, is_text = fetch(url)
                    digest = hashlib.sha256(body).hexdigest()
                    state = "new" if w.get("sha256") is None else ("unchanged" if w["sha256"] == digest else "changed")
                    result = {"id": entry["id"], "url": url, "http": status, "state": state}
                    if is_text:
                        text = body.decode("utf-8")[:SNAPSHOT_LIMIT]
                        snap = snapshot_path(url)
                        if state == "changed" and snap.exists():
                            result["diff"] = page_diff(snap.read_text(encoding="utf-8"), text)
                        if record:
                            SNAPSHOTS.mkdir(exist_ok=True)
                            snap.write_text(text, encoding="utf-8")
                    if record:
                        w["sha256"], w["checked"], w["failures"] = digest, today().isoformat(), 0
                    results.append(result)
                except (urllib.error.URLError, TimeoutError, OSError, ValueError) as exc:
                    failures = w.get("failures", 0) + 1
                    if record:
                        w["failures"] = failures
                    results.append({"id": entry["id"], "url": url, "http": None,
                                    "state": f"error: {exc}", "failures": failures})
    if record:
        save_sources(data)
    return results


# ---------------------------------------------------------------------------
# discover
# ---------------------------------------------------------------------------

ARXIV_ID = re.compile(r"(\d{4}\.\d{4,5})")
ATOM = {"a": "http://www.w3.org/2005/Atom"}


GITHUB_REPO = re.compile(r"https?://(?:raw\.githubusercontent\.com|github\.com)/([^/]+)/([^/#?]+)", re.I)


def url_key(url):
    """One key per thing: GitHub addresses map to their repository, arXiv addresses to their paper id."""
    m = GITHUB_REPO.match(url)
    if m:
        return f"github:{m.group(1).lower()}/{m.group(2).lower().removesuffix('.git')}"
    a = ARXIV_ID.search(url) if "arxiv.org" in url.lower() else None
    if a:
        return f"arxiv:{a.group(1)}"
    return url.rstrip("/").lower()


def known_urls(data):
    keys = set()
    for group in ("sources", "candidates", "inbox", "dismissed"):
        for e in data.get(group, []):
            for u in [w.get("url", "") for w in e.get("watch", [])] + [e.get("url", "")]:
                if u:
                    keys.add(url_key(u))
    return keys, set()


def parse_arxiv(xml_bytes):
    root = ET.fromstring(xml_bytes)
    items = []
    for e in root.findall("a:entry", ATOM):
        raw_id = (e.findtext("a:id", default="", namespaces=ATOM) or "").strip()
        m = ARXIV_ID.search(raw_id)
        if not m:
            continue
        items.append({
            "url": f"https://arxiv.org/abs/{m.group(1)}",
            "name": re.sub(r"\s+", " ", e.findtext("a:title", default="", namespaces=ATOM)).strip(),
            "date": (e.findtext("a:published", default="", namespaces=ATOM) or "")[:10],
            "summary": re.sub(r"\s+", " ", e.findtext("a:summary", default="", namespaces=ATOM)).strip()[:300],
        })
    return items


def parse_github(json_bytes):
    items = []
    for r in json.loads(json_bytes).get("items", []):
        items.append({
            "url": r["html_url"],
            "name": r["full_name"],
            "date": (r.get("created_at") or "")[:10],
            "summary": f"{(r.get('description') or '').strip()[:250]} ({r.get('stargazers_count', 0)} stars)",
        })
    return items


def parse_hn(json_bytes):
    """Hacker News stories from the Algolia search API. Discussion links point to the story's own page."""
    items = []
    for h in json.loads(json_bytes).get("hits", []):
        discussion = f"https://news.ycombinator.com/item?id={h.get('objectID')}"
        items.append({
            "url": h.get("url") or discussion,
            "name": (h.get("title") or "").strip(),
            "date": (h.get("created_at") or "")[:10],
            "summary": f"{h.get('points', 0)} points, {h.get('num_comments', 0)} comments; discussion: {discussion}",
        })
    return items


def _feed_date(text):
    text = (text or "").strip()
    if not text:
        return ""
    if re.match(r"\d{4}-\d{2}-\d{2}", text):
        return text[:10]
    try:
        return email.utils.parsedate_to_datetime(text).date().isoformat()
    except (TypeError, ValueError):
        return ""


def parse_feed(xml_bytes, keywords=()):
    """Items from an RSS 2.0 or Atom feed, kept only if the title or description mentions a keyword."""
    root = ET.fromstring(xml_bytes)
    items = []
    for e in root.iter("item"):
        items.append((e.findtext("title", ""), e.findtext("link", ""), e.findtext("pubDate", ""),
                      e.findtext("description", "")))
    for e in root.findall("a:entry", ATOM):
        link = e.find("a:link", ATOM)
        items.append((e.findtext("a:title", "", ATOM), link.get("href", "") if link is not None else "",
                      e.findtext("a:updated", "", ATOM) or e.findtext("a:published", "", ATOM),
                      e.findtext("a:summary", "", ATOM)))
    words = [k.lower() for k in keywords]
    out = []
    for title, link, date, desc in items:
        text = re.sub(r"<[^>]+>", " ", f"{title} {desc}")
        text = re.sub(r"\s+", " ", text).strip()
        if words and not any(re.search(rf"\b{re.escape(w)}\b", text.lower()) for w in words):
            continue
        if link.strip():
            out.append({"url": link.strip(), "name": re.sub(r"\s+", " ", title).strip(),
                        "date": _feed_date(date), "summary": re.sub(r"\s+", " ", re.sub(r"<[^>]+>", " ", desc)).strip()[:300]})
    return out


def discover(record):
    """Search the configured feeds for new work. Code decides what is new; people decide what matters."""
    data = load_sources()
    cfg = data.get("discovery", {})
    since = today() - dt.timedelta(days=cfg.get("lookback_days", 21))
    per_query = cfg.get("max_per_query", 10)
    urls, arxiv_ids = known_urls(data)
    found, errors = [], []

    for q in cfg.get("arxiv_queries", []):
        url = ("https://export.arxiv.org/api/query?" + urllib.parse.urlencode(
            {"search_query": q, "sortBy": "submittedDate", "sortOrder": "descending", "max_results": per_query}))
        try:
            _, body, _ = http_get(url, timeout=30)
            for item in parse_arxiv(body):
                item["via"] = f"arXiv: {q}"
                found.append(item)
        except (urllib.error.URLError, TimeoutError, OSError, ET.ParseError) as exc:
            errors.append(f"arXiv query '{q}': {exc}")

    token = __import__("os").environ.get("GITHUB_TOKEN") or __import__("os").environ.get("GH_TOKEN")
    for q in cfg.get("github_queries", []):
        full = f"{q} created:>{(today() - dt.timedelta(days=cfg.get('github_created_within_days', 180))).isoformat()}"
        url = "https://api.github.com/search/repositories?" + urllib.parse.urlencode(
            {"q": full, "sort": "stars", "order": "desc", "per_page": per_query})
        headers = {"Accept": "application/vnd.github+json"}
        if token:
            headers["Authorization"] = f"Bearer {token}"
        try:
            _, body, _ = http_get(url, timeout=30, headers=headers)
            for item in parse_github(body):
                item["via"] = f"GitHub: {q}"
                found.append(item)
        except (urllib.error.URLError, TimeoutError, OSError, ValueError) as exc:
            errors.append(f"GitHub query '{q}': {exc}")

    since_ts = int(dt.datetime.combine(since, dt.time()).timestamp())
    for q in cfg.get("hn_queries", []):
        url = "https://hn.algolia.com/api/v1/search_by_date?" + urllib.parse.urlencode({
            "query": q, "tags": "story", "hitsPerPage": per_query,
            "numericFilters": f"created_at_i>{since_ts},points>={cfg.get('hn_min_points', 50)}"})
        try:
            _, body, _ = http_get(url, timeout=30)
            for item in parse_hn(body):
                item["via"] = f"Hacker News: {q}"
                found.append(item)
        except (urllib.error.URLError, TimeoutError, OSError, ValueError) as exc:
            errors.append(f"Hacker News query '{q}': {exc}")

    for feed in cfg.get("feeds", []):
        try:
            _, body, _ = http_get(feed["url"], timeout=30)
            for item in parse_feed(body, feed.get("keywords", []))[:per_query]:
                item["via"] = f"Feed: {feed['name']}"
                found.append(item)
        except (urllib.error.URLError, TimeoutError, OSError, ET.ParseError) as exc:
            errors.append(f"Feed '{feed['name']}': {exc}")

    new, seen = [], set()
    for item in found:
        key = url_key(item["url"])
        recent = not item["date"] or item["date"] >= since.isoformat() or item["via"].startswith("GitHub")
        if key in urls or key in seen or not recent:
            continue
        seen.add(key)
        slug = re.sub(r"[^a-z0-9]+", "-", item["name"].lower()).strip("-")[:40] or "item"
        new.append({"id": f"inbox-{slug}", "name": item["name"], "url": item["url"], "found": today().isoformat(),
                    "published": item["date"], "via": item["via"], "summary": item["summary"]})

    if record:
        keep = cfg.get("inbox_keep_days", 60)
        cutoff = (today() - dt.timedelta(days=keep)).isoformat()
        inbox = [e for e in data.get("inbox", []) if e.get("found", "") >= cutoff]
        taken = {e["id"] for g in ("sources", "candidates", "inbox") for e in data.get(g, [])}
        for item in new:
            base, n = item["id"], 2
            while item["id"] in taken:
                item["id"], n = f"{base}-{n}", n + 1
            taken.add(item["id"])
            inbox.append(item)
        data["inbox"] = inbox
        save_sources(data)
    return {"new": new, "errors": errors}


def dismiss(item_id, reason):
    data = load_sources()
    for group in ("inbox", "candidates"):
        for e in data.get(group, []):
            if e["id"] == item_id:
                data[group].remove(e)
                url = e.get("url") or (e.get("watch") or [{}])[0].get("url", "")
                data.setdefault("dismissed", []).append(
                    {"id": item_id, "name": e.get("name", ""), "url": url, "via": e.get("via", ""),
                     "date": today().isoformat(), "reason": reason})
                save_sources(data)
                return f"Dismissed {item_id}"
    raise SystemExit(f"No inbox item or candidate with id {item_id}")


def accept(item_id, new_id, why):
    data = load_sources()
    for e in data.get("inbox", []):
        if e["id"] == item_id:
            data["inbox"].remove(e)
            save_sources(data)
            return add_candidate(new_id, e["name"], e["url"], why, via=e.get("via", ""))
    raise SystemExit(f"No inbox item with id {item_id}")


# ---------------------------------------------------------------------------
# registry updates
# ---------------------------------------------------------------------------

def reviewed(sid, note, date):
    data = load_sources()
    for s in data.get("sources", []):
        if s["id"] == sid:
            s["last_reviewed"] = date
            if note:
                s.setdefault("reviews", []).append({"date": date, "note": note})
            save_sources(data)
            return f"{sid} marked reviewed on {date}"
    raise SystemExit(f"No source with id {sid}")


def add_candidate(sid, name, url, why, via=""):
    data = load_sources()
    ids = {e["id"] for g in ("sources", "candidates") for e in data.get(g, [])}
    if sid in ids:
        raise SystemExit(f"id {sid} already exists")
    if not url.startswith(("http://", "https://")):
        raise SystemExit("url must start with http:// or https://")
    data.setdefault("candidates", []).append({
        "id": sid, "name": name, "why": why, "added": today().isoformat(), "status": "candidate",
        **({"via": via} if via else {}),
        "watch": [{"url": url, "what": "Primary source", "sha256": None, "checked": None}]})
    save_sources(data)
    return f"Added candidate {sid}"


def promote(sid, shaped):
    data = load_sources()
    evh, wo = expectation_ids(read("README.md"))
    unknown = [i for i in shaped if i not in set(evh) | set(wo)]
    if unknown:
        raise SystemExit(f"Not defined in README.md: {', '.join(unknown)}")
    for c in data.get("candidates", []):
        if c["id"] == sid:
            data["candidates"].remove(c)
            data["sources"].append({
                "id": sid, "name": c["name"], "kind": c.get("kind", ""), "status": "active",
                "last_reviewed": today().isoformat(),
                "review_every_days": data.get("default_review_every_days", 90),
                "shaped": shaped, "lessons": c.get("why", ""), "notes": "",
                **({"via": c["via"]} if c.get("via") else {}),
                "watch": c.get("watch", []), "reviews": []})
            save_sources(data)
            return f"Promoted {sid}; it shaped {', '.join(shaped)}"
    raise SystemExit(f"No candidate with id {sid}")


# ---------------------------------------------------------------------------
# agent health
# ---------------------------------------------------------------------------

AGENT_LOG = ROOT / "maintenance" / "logs" / "agent-log.jsonl"
AUTOMATED_PREFIX = "Automated maintenance:"
REVERT_LIMIT = 0.2          # above this share of reverted automated commits, the agent drops to pull requests
REVERT_MIN_COMMITS = 3      # ... once it has at least this many automated commits in the window


def _automated_commits_and_reverts(since):
    """Automated commits since a date, and which of them were later reverted, from git history."""
    try:
        out = subprocess.run(["git", "-C", str(ROOT), "log", *([f"--since={since}"] if since else []), "--format=%H%x1f%s%x1f%b%x1e"],
                             capture_output=True, text=True, timeout=30)
    except (OSError, subprocess.TimeoutExpired):
        return None, None
    if out.returncode != 0:
        return None, None
    automated, reverted_ids = set(), set()
    for record in out.stdout.split("\x1e"):
        parts = record.strip("\n").split("\x1f")
        if len(parts) < 3:
            continue
        sha, subject, body = parts
        if subject.startswith(AUTOMATED_PREFIX):
            automated.add(sha)
        reverted_ids.update(re.findall(r"This reverts commit ([0-9a-f]{7,40})", body))
    reverted = {a for a in automated if any(a.startswith(r) or r.startswith(a) for r in reverted_ids)}
    return automated, reverted


# Files the review agent may change, and so the lines a revert can teach it never to add again (E10).
AGENT_EDITABLE = ["README.md", "kit/SPEC.md", "kit/ASSESSMENT.md", "kit/REPORT_TEMPLATE.md",
                  "kit/QUICK_ASSESSMENT.md", "kit/MEASURING.md"]
LEARNED_MIN_CHARS = 30      # shorter lines are too generic to block


def reverted_lines():
    """Lines that automated commits added to the kit and people then reverted, from all of git history.

    A revert is an escaped defect. Code turns it into a check: the review agent may not add any of
    these lines again (E10). Returns {line: commit} and is empty when there is no history."""
    automated, reverted = _automated_commits_and_reverts(None)
    learned = {}
    for sha in sorted(reverted or []):
        try:
            out = subprocess.run(["git", "-C", str(ROOT), "show", "--format=", "-U0", sha, "--", *AGENT_EDITABLE],
                                 capture_output=True, text=True, timeout=30)
        except (OSError, subprocess.TimeoutExpired):
            continue
        for line in out.stdout.splitlines():
            if line.startswith("+") and not line.startswith("+++"):
                text = line[1:].strip()
                if len(text) >= LEARNED_MIN_CHARS:
                    learned.setdefault(text, sha[:12])
    return learned


def query_yield(min_dismissed=5):
    """For each discovery query, how many of its finds were accepted and how many dismissed (E4).
    Queries that only ever produce dismissals are noise, and code flags them for a person to edit."""
    data = load_sources()
    counts = {}
    for e in data.get("dismissed", []):
        if e.get("via"):
            counts.setdefault(e["via"], {"accepted": 0, "dismissed": 0})["dismissed"] += 1
    for g in ("candidates", "sources"):
        for e in data.get(g, []):
            if e.get("via"):
                counts.setdefault(e["via"], {"accepted": 0, "dismissed": 0})["accepted"] += 1
    noisy = sorted(q for q, c in counts.items() if c["accepted"] == 0 and c["dismissed"] >= min_dismissed)
    return {"queries": counts, "noisy": noisy}


# Paths the weekly review job may hand to the job that writes to the repository (H3).
PUBLISHABLE = re.compile(r"^(README\.md|CHANGELOG\.md|kit/(SPEC|ASSESSMENT|REPORT_TEMPLATE|QUICK_ASSESSMENT|MEASURING)\.md"
                         r"|maintenance/sources\.json|maintenance/logs/agent-log\.jsonl|maintenance/snapshots/[0-9a-f]{16}\.txt)$")


def patch_problems(text):
    """Check a patch from the review job before the writing job applies it. Only listed paths, plain files,
    no renames, no deletions, no binary content."""
    problems = []
    for line in text.splitlines():
        m = re.match(r"^diff --git a/(\S+) b/(\S+)$", line)
        if m:
            for path in set(m.groups()):
                if not PUBLISHABLE.match(path):
                    problems.append(f"changes {path}, which the review job may not change")
        elif re.match(r"^(rename|copy) (from|to) |^deleted file mode |^(old|new) mode ", line):
            problems.append(f"not a plain content change: {line}")
        elif re.match(r"^new file mode ", line) and not line.endswith("100644"):
            problems.append(f"adds a file that is not a plain file: {line}")
        elif line.startswith(("GIT binary patch", "Binary files ")):
            problems.append("contains binary content")
    return problems


def agent_health(days=56):
    """The kit's own outcomes, applied to its review agent."""
    since = (today() - dt.timedelta(days=days)).isoformat()
    runs = []
    if AGENT_LOG.exists():
        for line in AGENT_LOG.read_text(encoding="utf-8").splitlines():
            try:
                entry = json.loads(line)
            except json.JSONDecodeError:
                continue
            if entry.get("date", "") >= since:
                runs.append(entry)
    held = [h for r in runs for h in r.get("held_for_review", [])]
    cases = [c for r in runs for c in r.get("eval", [])]
    edits = [c for r in runs for c in r.get("changes", []) if ": edited " in c]
    unreachable = [r for r in runs if any("could not be reached" in n for n in r.get("notes", []))]
    automated, reverted = _automated_commits_and_reverts(since)
    last = runs[-1] if runs else None
    health = {
        "window_days": days,
        "runs": len(runs),
        "unreachable_runs": len(unreachable),
        "eval_cases": len(cases),
        "eval_pass_rate": round(sum(c.get("passed", False) for c in cases) / len(cases), 3) if cases else None,
        "edits_applied": len(edits),
        "held_for_review": len(held),
        "vetoed_by_reviewer": sum(h.get("reason") == "rejected by the adversarial reviewer" for h in held),
        "blocked_by_gates": sum(h.get("reason") == "failed deterministic gates" for h in held),
        "cost_usd": round(sum((r.get("usage") or {}).get("cost_usd", 0) or 0 for r in runs), 2),
        "model_calls": sum(r.get("calls") or 0 for r in runs),
        "automated_commits": len(automated) if automated is not None else None,
        "reverted_commits": len(reverted) if reverted is not None else None,
        "reverted_share": (round(len(reverted) / len(automated), 3) if automated else None) if automated is not None else None,
        "last_run": {"date": last.get("date"), "action": last.get("action"),
                     "eval_passed": all(c.get("passed") for c in last.get("eval", [])) if last.get("eval") else None,
                     "unreachable": last in unreachable} if last else None,
    }
    health["cost_per_edit_usd"] = round(health["cost_usd"] / len(edits), 2) if edits else None
    # V7: the model, prompts, and harness are one versioned unit. Work by a version is trusted only once it passed.
    versions = {}
    for r in runs:
        v = (r.get("version") or {}).get("id")
        if v:
            versions.setdefault(v, []).append(all(c.get("passed") for c in r.get("eval", [])) if r.get("eval") else False)
    health["versions"] = len(versions)
    health["learned_from_reverts"] = len(reverted_lines())
    health["demote_to_pr"] = bool(health["automated_commits"] and health["automated_commits"] >= REVERT_MIN_COMMITS
                                  and (health["reverted_share"] or 0) > REVERT_LIMIT)
    problems = []
    if last and health["last_run"]["unreachable"]:
        problems.append("The last run could not reach the model. Check the CLAUDE_CODE_OAUTH_TOKEN or ANTHROPIC_API_KEY secret.")
    elif last and health["last_run"]["eval_passed"] is False:
        problems.append("The agent failed its evaluation set on the last run, so its changes went to a pull request.")
    if health["demote_to_pr"]:
        problems.append(f"People reverted {health['reverted_commits']} of {health['automated_commits']} automated commits, "
                        f"more than {int(REVERT_LIMIT * 100)}%. The agent now sends every change to a pull request until that improves.")
    health["problems"] = problems
    return health


# ---------------------------------------------------------------------------
# report
# ---------------------------------------------------------------------------

def report(check_path, links_path, due_path, discover_path=None, health_path=None):
    """Build a Markdown report and decide whether anything needs a person's attention."""
    def load(path, default):
        try:
            return json.loads(Path(path).read_text(encoding="utf-8")) if path else default
        except (OSError, json.JSONDecodeError):
            return default

    chk = load(check_path, {"ok": True, "problems": []})
    lnk = load(links_path, [])
    du = load(due_path, {"sources": [], "candidates": []})
    disc = load(discover_path, {"new": [], "errors": []})
    health = load(health_path, None)

    changed = [r for r in lnk if r.get("state") == "changed"]
    unreachable = [r for r in lnk if str(r.get("state", "")).startswith("error")]
    failing = [r for r in unreachable if r.get("failures", 0) >= FAILING_AFTER]
    overdue = [s for s in du.get("sources", []) if s.get("overdue_days", -1) >= 0]
    waiting = du.get("candidates", [])
    discovered = disc.get("new", [])
    baseline = bool(lnk) and not changed and any(r.get("state") == "new" for r in lnk)

    lines = [f"# Kit maintenance report, {today().isoformat()}", "",
             "Generated by `maintenance/scripts/kit_check.py report`. Follow maintenance/README.md for each item.", ""]

    lines += ["## Consistency check", ""]
    lines += [f"- [ ] {p['where']}: {p['problem']}" for p in chk.get("problems", [])] or ["Passed."]
    lines += [""]

    lines += ["## Watched pages that changed", ""]
    if changed:
        for r in changed:
            lines += [f"- [ ] **{r['id']}**: {r['url']}"]
            if r.get("diff"):
                lines += ["", "  <details><summary>What changed</summary>", "", "  ```diff"]
                lines += ["  " + l for l in r["diff"].splitlines()]
                lines += ["  ```", "", "  </details>", ""]
        lines += ["Some pages change on every visit. Read the change before acting."]
    elif baseline:
        lines += ["New pages were recorded as a baseline. Changes will show from the next run."]
    else:
        lines += ["None."]
    lines += [""]

    lines += ["## Sources due for review", ""]
    if overdue:
        lines += [f"- [ ] **{s['id']}** ({s['name']}): last reviewed {s['last_reviewed']}, due {s['next_due']}" for s in overdue]
    else:
        nxt = min(du.get("sources", []), key=lambda s: s["next_due"], default=None)
        lines += [f"None. Next due: {nxt['id']} on {nxt['next_due']}." if nxt else "None."]
    lines += [""]

    lines += ["## Candidates waiting for review", ""]
    lines += [f"- [ ] **{c['id']}** ({c['name']}), added {c['added']}: {c['why']}" for c in waiting] or ["None."]
    lines += [""]

    lines += ["## Found by discovery this run", ""]
    if discovered:
        lines += ["Found by search, not yet judged. Accept one with `kit_check.py accept`, or dismiss it with `kit_check.py dismiss`.", ""]
        lines += [f"- [ ] [{d['name']}]({d['url']}) ({d['published'] or 'date unknown'}; {d['via']}): {d['summary']}" for d in discovered]
    else:
        lines += ["Nothing new."]
    if disc.get("errors"):
        lines += ["", "Discovery queries that failed: " + "; ".join(disc["errors"])]
    lines += [""]

    if health and health.get("runs"):
        h = health
        lines += ["## Review agent health", "", f"Last {h['window_days']} days, from `logs/agent-log.jsonl` and git history.", ""]
        lines += [f"- [ ] {p}" for p in h.get("problems", [])]
        if h.get("problems"):
            lines += [""]
        pct = lambda v: "n/a" if v is None else f"{v:.0%}"
        lines += ["| Measure | Value | Kit outcome |", "|---|---|---|",
                  f"| Runs (could not reach the model) | {h['runs']} ({h['unreachable_runs']}) | E7 |",
                  f"| Evaluation pass rate | {pct(h['eval_pass_rate'])} | V7 |",
                  f"| Edits applied | {h['edits_applied']} | WO2 |",
                  f"| Held for review (vetoed by the reviewer, blocked by gates) | {h['held_for_review']} ({h['vetoed_by_reviewer']}, {h['blocked_by_gates']}) | WO6, H1 |",
                  f"| Automated commits reverted | {h['reverted_commits'] if h['reverted_commits'] is not None else 'n/a'} of {h['automated_commits'] if h['automated_commits'] is not None else 'n/a'} ({pct(h['reverted_share'])}) | WO3, WO4 |",
                  f"| Model cost (per applied edit) | ${h['cost_usd']:.2f} ({'n/a' if h['cost_per_edit_usd'] is None else '$' + format(h['cost_per_edit_usd'], '.2f')}) | WO5 |",
                  f"| Agent versions run (model, prompts, harness, evaluation set) | {h.get('versions', 'n/a')} | V7 |",
                  f"| Reverted lines the gates now refuse | {h.get('learned_from_reverts', 'n/a')} | E10 |", ""]

    noisy = query_yield()["noisy"]
    if noisy:
        lines += ["## Discovery queries that only find noise", "",
                  "Every item these found was dismissed, at least five each. Narrow or remove them under `discovery` in `maintenance/sources.json`.", ""]
        lines += [f"- {q}" for q in noisy] + [""]

    if failing:
        lines += [f"## Pages failing {FAILING_AFTER} or more runs in a row", ""]
        lines += [f"- [ ] **{r['id']}**: {r['url']} ({r['failures']} runs). Replace it in `maintenance/sources.json`." for r in failing]
        lines += [""]
    other = [r for r in unreachable if r not in failing]
    if other:
        lines += ["## Pages that could not be fetched this run", ""]
        lines += [f"- {r['id']}: {r['url']}" for r in other]
        lines += ["", "Often temporary. A page that keeps failing is flagged for replacement.", ""]

    text = "\n".join(lines)
    if len(text) > 60000:
        text = text[:60000] + "\n\n(Report truncated to fit a GitHub issue.)"
    needs = bool(chk.get("problems") or changed or overdue or waiting or discovered or failing
                 or (health and health.get("problems")))
    return text, needs


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd")
    for name in ("check", "due"):
        p = sub.add_parser(name)
        p.add_argument("--json", action="store_true")
    p = sub.add_parser("links")
    p.add_argument("--record", action="store_true", help="store the new hashes in sources.json")
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("reviewed")
    p.add_argument("id")
    p.add_argument("--note", default="")
    p.add_argument("--date", default=None)
    p = sub.add_parser("add-candidate")
    for arg in ("--id", "--name", "--url", "--why"):
        p.add_argument(arg, required=True)
    p = sub.add_parser("discover")
    p.add_argument("--record", action="store_true", help="add new items to the inbox in sources.json")
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("accept")
    p.add_argument("item")
    p.add_argument("--id", required=True)
    p.add_argument("--why", required=True)
    p = sub.add_parser("dismiss")
    p.add_argument("item")
    p.add_argument("--reason", required=True)
    p = sub.add_parser("agent-health")
    p.add_argument("--days", type=int, default=56)
    p.add_argument("--json", action="store_true")
    p = sub.add_parser("report")
    p.add_argument("--health")
    p.add_argument("--discover")
    p.add_argument("--check")
    p.add_argument("--links")
    p.add_argument("--due")
    p.add_argument("--out", default="report.md")
    p = sub.add_parser("patch-check")
    p.add_argument("patch")
    p = sub.add_parser("promote")
    p.add_argument("id")
    p.add_argument("--shaped", required=True, help="comma-separated IDs, such as E4,V7")
    args = ap.parse_args()
    cmd = args.cmd or "check"

    if cmd == "check":
        problems = check()
        if getattr(args, "json", False):
            print(json.dumps({"ok": not problems, "problems": problems}, indent=2))
        elif problems:
            print(f"{len(problems)} problem(s):")
            for p in problems:
                print(f"  {p['where']}: {p['problem']}")
        else:
            readme = read("README.md")
            evh, wo = expectation_ids(readme)
            print(f"OK: {len(set(evh))} expectations and {len(set(wo))} workflow outcomes are consistent across the kit.")
        sys.exit(1 if problems else 0)

    if cmd == "due":
        result = due()
        if args.json:
            print(json.dumps(result, indent=2))
            return
        print("Sources, soonest first:")
        for r in result["sources"]:
            flag = f"OVERDUE by {r['overdue_days']} days" if r["overdue_days"] > 0 else (
                "due today" if r["overdue_days"] == 0 else f"due in {-r['overdue_days']} days")
            print(f"  {r['id']:<12} last reviewed {r['last_reviewed']}  {flag}")
        print(f"\nCandidates waiting for review: {len(result['candidates'])}")
        for c in result["candidates"]:
            print(f"  {c['id']:<12} added {c['added']}  {c['name']}")
        return

    if cmd == "links":
        results = links(args.record)
        if args.json:
            print(json.dumps(results, indent=2))
            return
        for r in results:
            print(f"  {r['id']:<12} {r['state'][:40]:<10} {r['url']}")
            if r.get("diff"):
                print("    " + r["diff"].replace("\n", "\n    "))
        changed = [r for r in results if r["state"] == "changed"]
        print(f"\n{len(changed)} changed page(s). Some pages change on every visit; read the page before acting.")
        if not args.record:
            print("Run with --record to store these hashes after you have reviewed the changes.")
        return

    if cmd == "report":
        text, needs = report(args.check, args.links, args.due, args.discover, args.health)
        Path(args.out).write_text(text, encoding="utf-8")
        print(f"Wrote {args.out}; needs attention: {'yes' if needs else 'no'}")
        out = __import__("os").environ.get("GITHUB_OUTPUT")
        if out:
            with open(out, "a", encoding="utf-8") as fh:
                fh.write(f"needs_attention={'true' if needs else 'false'}\n")
        return

    if cmd == "agent-health":
        h = agent_health(args.days)
        if args.json:
            print(json.dumps(h, indent=2))
            return
        for k, v in h.items():
            if k not in ("problems", "last_run"):
                print(f"  {k:<20} {v}")
        for p_ in h["problems"]:
            print(f"  PROBLEM: {p_}")
        return

    if cmd == "discover":
        result = discover(args.record)
        if args.json:
            print(json.dumps(result, indent=2))
            return
        for d in result["new"]:
            print(f"  NEW  {d['name']}  {d['url']}")
        for e in result["errors"]:
            print(f"  ERROR  {e}")
        print(f"{len(result['new'])} new item(s)." + ("" if args.record else " Run with --record to add them to the inbox."))
        return
    if cmd == "patch-check":
        problems = patch_problems(Path(args.patch).read_text(encoding="utf-8"))
        for p_ in problems:
            print(f"  REFUSED: {p_}")
        print("Patch refused." if problems else "Patch contains only changes the review job may make.")
        sys.exit(1 if problems else 0)
    if cmd == "accept":
        print(accept(args.item, args.id, args.why))
        return
    if cmd == "dismiss":
        print(dismiss(args.item, args.reason))
        return

    if cmd == "reviewed":
        print(reviewed(args.id, args.note, args.date or today().isoformat()))
    elif cmd == "add-candidate":
        print(add_candidate(args.id, args.name, args.url, args.why))
    elif cmd == "promote":
        print(promote(args.id, [s.strip() for s in args.shaped.split(",") if s.strip()]))


if __name__ == "__main__":
    main()
