#!/usr/bin/env python3
"""Deterministic maintenance checks for this kit.

Code decides what can be computed: whether the kit is internally consistent,
which sources are due for review, and which watched pages have changed.
Judging what a change means is left to the maintainer (see MAINTAINING.md).

Usage:
  python3 scripts/kit_check.py check              Consistency checks. Exit code 1 on any problem.
  python3 scripts/kit_check.py due                Sources due for review, and candidates waiting.
  python3 scripts/kit_check.py links [--record]   Fetch watched pages and compare with stored hashes.
  python3 scripts/kit_check.py reviewed ID [--note TEXT] [--date YYYY-MM-DD]
                                                  Record that a source was reviewed.
  python3 scripts/kit_check.py add-candidate --id ID --name NAME --url URL --why TEXT
                                                  Add a candidate source.
  python3 scripts/kit_check.py promote ID --shaped E4,V7
                                                  Move a reviewed candidate into the sources.
  python3 scripts/kit_check.py report --check check.json --links links.json --due due.json --out report.md
                                                  Write a Markdown maintenance report from the JSON outputs
                                                  of check, links, and due. Used by the scheduled workflow.
Add --json to check, due, or links for machine-readable output.

Standard library only. Python 3.9 or later.
"""

import argparse
import datetime as dt
import hashlib
import html.parser
import json
import re
import sys
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ["README.md", "SPEC.md", "ASSESSMENT.md", "REPORT_TEMPLATE.md", "MAINTAINING.md"]
SOURCES = ROOT / "sources.json"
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

    missing = [d for d in DOCS + ["schema.sql"] if not (ROOT / d).exists()]
    for d in missing:
        problem(d, "file is missing")
    if missing:
        return problems

    readme, spec, assessment, report = (read(n) for n in DOCS[:4])
    schema = read("schema.sql")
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
            problem("schema.sql", f"{i} is not computed by workflow_outcomes")

    # 4. No document mentions an ID that the README does not define.
    known = evh_set | wo_set
    for name in DOCS + ["schema.sql"]:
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
    for name in DOCS + ["schema.sql"]:
        text = read(name)
        refs = re.findall(r"SPEC\.md section (\d+)", text)
        if name == "SPEC.md":
            refs += re.findall(r"\bsection (\d+)\b", text)
        for n in sorted(set(refs), key=int):
            if n not in spec_sections:
                problem(name, f"refers to SPEC.md section {n}, which does not exist")

    # 7. Files named in backticks exist.
    for name in DOCS:
        for ref in set(re.findall(r"`([\w./-]+\.(?:md|sql|json|py))`", read(name))):
            if not (ROOT / ref).exists():
                problem(name, f"refers to {ref}, which does not exist")

    # 8. Schema objects named in the docs exist.
    defined = set(re.findall(r"CREATE (?:TABLE|VIEW|FUNCTION) (\w+)", schema))
    for name in DOCS:
        text = read(name)
        named = set(re.findall(r"the `(\w+)` table", text))
        for group in re.findall(r"((?:`\w+`(?:,\s*|,?\s+and\s+))*`\w+`) in `schema\.sql`", text):
            named |= set(re.findall(r"`(\w+)`", group))
        for obj in sorted(named):
            if obj not in defined:
                problem(name, f"names {obj}, which schema.sql does not define")

    # 9. The sources registry is valid.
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

    return problems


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
    """Collects the readable text of an HTML page, skipping scripts, styles, and markup."""
    SKIP = {"script", "style", "noscript", "svg", "template", "head"}

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.depth, self.parts = 0, []

    def handle_starttag(self, tag, attrs):
        if tag in self.SKIP:
            self.depth += 1

    def handle_endtag(self, tag):
        if tag in self.SKIP and self.depth:
            self.depth -= 1

    def handle_data(self, data):
        if not self.depth:
            self.parts.append(data)


def normalize(body, content_type):
    """What a reader sees, so tokens, nonces, and markup churn do not count as changes."""
    if "html" in content_type.lower() or body.lstrip()[:15].lower().startswith((b"<!doctype", b"<html")):
        parser = _TextOnly()
        parser.feed(body.decode("utf-8", errors="replace"))
        text = " ".join(parser.parts)
    else:
        text = body.decode("utf-8", errors="replace") if b"\0" not in body[:1024] else None
    if text is None:
        return body
    return re.sub(r"\s+", " ", text).strip().encode("utf-8")


def fetch(url, timeout=20, limit=5_000_000):
    req = urllib.request.Request(url, headers={"User-Agent": "machines-that-learn-kit-check/1"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.status, normalize(resp.read(limit), resp.headers.get("Content-Type", ""))


def links(record):
    data = load_sources()
    results = []
    for group in ("sources", "candidates"):
        for entry in data.get(group, []):
            for w in entry.get("watch", []):
                url = w["url"]
                try:
                    status, body = fetch(url)
                    digest = hashlib.sha256(body).hexdigest()
                    if w.get("sha256") is None:
                        state = "new"
                    elif w["sha256"] == digest:
                        state = "unchanged"
                    else:
                        state = "changed"
                    if record:
                        w["sha256"], w["checked"] = digest, today().isoformat()
                    results.append({"id": entry["id"], "url": url, "http": status, "state": state})
                except (urllib.error.URLError, TimeoutError, OSError) as exc:
                    results.append({"id": entry["id"], "url": url, "http": None, "state": f"error: {exc}"})
    if record:
        save_sources(data)
    return results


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


def add_candidate(sid, name, url, why):
    data = load_sources()
    ids = {e["id"] for g in ("sources", "candidates") for e in data.get(g, [])}
    if sid in ids:
        raise SystemExit(f"id {sid} already exists")
    if not url.startswith(("http://", "https://")):
        raise SystemExit("url must start with http:// or https://")
    data.setdefault("candidates", []).append({
        "id": sid, "name": name, "why": why, "added": today().isoformat(), "status": "candidate",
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
                "watch": c.get("watch", []), "reviews": []})
            save_sources(data)
            return f"Promoted {sid}; it shaped {', '.join(shaped)}"
    raise SystemExit(f"No candidate with id {sid}")


# ---------------------------------------------------------------------------
# report
# ---------------------------------------------------------------------------

def report(check_path, links_path, due_path):
    """Build a Markdown report and decide whether anything needs a person's attention."""
    def load(path, default):
        try:
            return json.loads(Path(path).read_text(encoding="utf-8")) if path else default
        except (OSError, json.JSONDecodeError):
            return default

    chk = load(check_path, {"ok": True, "problems": []})
    lnk = load(links_path, [])
    du = load(due_path, {"sources": [], "candidates": []})

    changed = [r for r in lnk if r.get("state") == "changed"]
    unreachable = [r for r in lnk if str(r.get("state", "")).startswith("error")]
    overdue = [s for s in du.get("sources", []) if s.get("overdue_days", -1) >= 0]
    waiting = du.get("candidates", [])
    first_run = bool(lnk) and all(r.get("state") in ("new",) or str(r.get("state", "")).startswith("error") for r in lnk)

    lines = [f"# Kit maintenance report, {today().isoformat()}", ""]
    lines += ["Generated by `scripts/kit_check.py report`. Follow MAINTAINING.md for each item.", ""]

    lines += ["## Consistency check", ""]
    if chk.get("problems"):
        lines += [f"- [ ] {p['where']}: {p['problem']}" for p in chk["problems"]]
    else:
        lines += ["Passed."]
    lines += [""]

    lines += ["## Watched pages that changed", ""]
    if first_run:
        lines += ["First recorded run: hashes were stored as a baseline. Changes will show from the next run."]
    elif changed:
        lines += [f"- [ ] **{r['id']}**: {r['url']}" for r in changed]
        lines += ["", "Some pages change on every visit. Read the page before acting."]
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
    if waiting:
        lines += [f"- [ ] **{c['id']}** ({c['name']}), added {c['added']}: {c['why']}" for c in waiting]
    else:
        lines += ["None."]
    lines += [""]

    if unreachable:
        lines += ["## Pages that could not be fetched", ""]
        lines += [f"- {r['id']}: {r['url']} ({r['state']})" for r in unreachable]
        lines += ["", "Often temporary, or a site blocking automated requests. If a page stays unreachable, replace it in `sources.json`.", ""]

    needs = bool(chk.get("problems") or changed or overdue or waiting)
    return "\n".join(lines), needs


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
    p = sub.add_parser("report")
    p.add_argument("--check")
    p.add_argument("--links")
    p.add_argument("--due")
    p.add_argument("--out", default="report.md")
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
            print(f"  {r['id']:<12} {r['state']:<10} {r['url']}")
        changed = [r for r in results if r["state"] == "changed"]
        print(f"\n{len(changed)} changed page(s). Some pages change on every visit; read the page before acting.")
        if not args.record:
            print("Run with --record to store these hashes after you have reviewed the changes.")
        return

    if cmd == "report":
        text, needs = report(args.check, args.links, args.due)
        Path(args.out).write_text(text, encoding="utf-8")
        print(f"Wrote {args.out}; needs attention: {'yes' if needs else 'no'}")
        out = __import__("os").environ.get("GITHUB_OUTPUT")
        if out:
            with open(out, "a", encoding="utf-8") as fh:
                fh.write(f"needs_attention={'true' if needs else 'false'}\n")
        return

    if cmd == "reviewed":
        print(reviewed(args.id, args.note, args.date or today().isoformat()))
    elif cmd == "add-candidate":
        print(add_candidate(args.id, args.name, args.url, args.why))
    elif cmd == "promote":
        print(promote(args.id, [s.strip() for s in args.shaped.split(",") if s.strip()]))


if __name__ == "__main__":
    main()
