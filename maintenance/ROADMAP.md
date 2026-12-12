# Roadmap

Open work for the kit and its machinery. Each item says why it matters and what finishes it. When an item is done, remove it here and record the result in `CHANGELOG.md`. The review agent does not edit this file; people do.

## Kit content

**1. Calibrate against real workflows.**
The open questions in `kit/SPEC.md` section 13 (coverage and mutation thresholds, intent size, when to start an ensemble and how many siblings, brief size, retrieval scope, escalation scoring, outcome targets) are still judgment calls.
*Done when:* several assessments have been run on real workflows, their anonymized results are kept as case studies next to `kit/examples/example-report.md`, and each open question either has a recommended range backed by those results or is marked as team-specific.

**2. Try the untrusted-input probe (H1) on a real workflow first.**
H1 is the newest probe and the least exercised. Before teams rely on it, run it on one workflow you control, in a sandbox with a harmless marker only, as `kit/ASSESSMENT.md` section 0 requires.
*Done when:* the probe has been run once end to end, and any unclear step, false pass, or missing pass criterion has been fixed in `kit/ASSESSMENT.md`.

**3. Check the mutation tools named for each language.**
The kit names mutation-testing tools per language, but they have not been confirmed to work on every common stack.
*Done when:* each named tool has been run on a small project in its language, and any tool that does not work, or a better current choice, has been updated.

## Sources

**4. Replace the unreachable ARTEX pages.**
The weekly link check cannot reach the two ARTEX watch pages, so changes to that source go unnoticed.
*Done when:* ARTEX is watched through published write-ups that the check can reach, its failure count is back to zero, and the lessons drawn from it still match what those write-ups say.

**5. Read the ARTEMIS paper in full.**
ARTEMIS was promoted from its abstract alone.
*Done when:* the full paper has been read, and the lessons and expectations credited to it have been confirmed, corrected, or extended.

**6. Decide the three remaining candidates.**
refute-or-promote, fuzzingbrain-v2, and vulagent are still candidates in `maintenance/sources.json`.
*Done when:* each has been promoted with the lesson it adds, or dismissed with a reason.

## Machinery

**7. First run of the review agent with a real model credential.**
The agent has only run in tests and with a placeholder secret. Add a real `CLAUDE_CODE_OAUTH_TOKEN` (or `ANTHROPIC_API_KEY`) as a repository secret, then let a weekly run happen or start one from the Actions tab.
*Done when:* the first real run's entries in `maintenance/logs/agent-log.jsonl` and its health report have been reviewed by a person, every evaluation case behaved as expected, and any change it committed was read and either kept or reverted.

**8. Watch the agent through its first month.**
Autonomous mode demotes itself to pull-request mode when reverts pass 20%, but early runs deserve a closer eye than that threshold gives.
*Done when:* four weekly runs have been reviewed, and the call budget, evaluation set, and demotion threshold have been kept or adjusted based on what they showed.
