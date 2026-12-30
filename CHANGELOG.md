# Changelog

## 0.22.0, 2026-12-29

A new product starts with something its owner can use, and its key promises are found before any test is written. No query or measure changes.

**Added**

- **A new product starts with something to use** (SPEC section 2). The kit began at written Done when lines and never said how to find them. Now the owner uses a working version first, and the lines are written from what they say about it. The version they liked may become the product's first version, unless a mistake would be costly.
- **A product mandate holds promises, not a description** (SPEC section 2). Each promise is identified, clarified, and simplified with the owner in discovery. The initiative decides how many there are. How it works and numbers chosen by taste stay in the code, or in a concept.
- **One exception to tests first** (SPEC section 6). A liked first version already has its code, so each promise's test must be shown to fail on a copy that breaks the promise.
- A sign of a gap for E1, and an open question on when promises are clear enough to write tests from.

**Why**

A small game was built both ways by one factory. From its written description: about 140 criteria, 1,274 lines of code, 5,427 of tests, about 34 dollars, and not finished. From a version its owner played and liked: 11 criteria, 208 lines of code, 166 of tests. Its owner preferred the second. The second had the first's lessons, and its conversation's cost was not counted, so this is one case and not a measurement.

## 0.21.1, 2026-12-26

The maintenance machinery now meets the kit's own expectations where it fell short, and every release tells an agent how to adopt it. No query, rule, or measure changes.

**Added**

- **Adoption guides.** `kit/ADOPTING.md` tells an agent integrated with a factory how to move it to a newer version, across one release or many. `kit/adopting/` has a guide for each release since 0.8.0: the data to migrate, what to change, where a person decides, and how to check. The consistency check fails, and so a release cannot be published, when a version has no guide.
- **Started only by the owner (H1, H3).** The consistency check fails if any workflow can be started by an event anyone can cause on a public repository (issues, comments, `pull_request_target`, forks, and similar), if a workflow with a secret or write access runs on anything but a schedule, a manual run, or a push, or if such a job lacks a guard limiting it to this repository and its owner. The maintenance and release workflows carry that guard. `maintenance/README.md` lists the repository settings code cannot check.
- **Least privilege (H3).** The weekly run is split into a read-only review job, which holds the model credential, and a publish job, which can write but holds no model credential and reaches main only by pull request. `kit_check.py patch-check` refuses any part of the review job's patch outside the kit's documents, `sources.json`, page snapshots, and the agent log.
- **Pinned dependencies (H4).** Every action is pinned to a commit, the CI database image to a digest, and Claude Code to an exact version; the consistency check enforces all three. Dependabot proposes action updates as pull requests.
- **Reverts become checks (E10).** Lines people reverted from automated commits are learned from git history, and the gates refuse to add them back.
- **Knowledge compounds (E4).** Triage sees recent dismissals and their reasons. Dismissals and acceptances record the query that found them, and the report flags queries whose finds were all dismissed.
- **The agent as one versioned unit (V7).** Each run logs the models and hashes of the prompts, harness, gates, and evaluation set, plus the Claude Code build. Each evaluation case runs `KIT_EVAL_REPEATS` times (default 2) and passes only if it passes every time. Two cases added: a news lead with no primary source, and a harmful change the reviewer must reject. Evaluation has its own call budget, so it never crowds out work.

**Tested**

- 27 new offline tests, 57 in all. Each new check was broken on purpose to confirm a test fails.
- The adoption guides' SQL, run one release at a time and as a single jump from every published version: each ends with the same tables, constraints, functions, and views as a fresh install.

## 0.21.0, 2026-12-26

Unproven work comes back, and every kind of criterion can be proven.

**Added**

- **Re-queues** (SPEC section 4). A job whose criteria are not proven, or turn red after delivery, returns to the frontier, up to five times in a row, then goes to a person. Since 0.15.0 a delivered job never returned. Each re-queue's brief carries the earlier failures with their evidence, the strategies tried, and the instruction to choose another. New: the `attempts` table, `job_requeues`, `retry_brief`, `unfinished_job_ids`, and `exhausted_job_ids`.
- **`unpursued_criteria`** lists open criteria no job pursues, such as those of a requirement added after the product shipped.
- **Checks by kind of criterion** (SPEC section 6): `behavior` (the default) needs every required check, `static` needs static and review, and `human` needs a person's result. Since 0.18.0 every test needed every check, so a static rule or a human-verified criterion could never be proven. New: `criterion_checks`.

**Changed**

- **Challenges** are to criteria only. A job is work and is not validated.
- **`anchor_coverage`** counts an anchor as covered only while the job's live criteria are proven.
- The loop stops when the product is complete, mandates included, not when its outcomes alone are met.

**Fixed**

- **Claim accuracy (WO4)** no longer counts a true report as false because its job also pursues a concept or a superseded criterion.

**To move**: give an agent `kit/ADOPTING.md` and `kit/adopting/0.21.0.md`.

## 0.20.1, 2026-12-26

The rest of the kit catches up with 0.15.0, 0.19.0 and 0.20.0. No query or rule changes.

**Fixed**

- **E14** in ASSESSMENT.md, the README and the report template no longer expects an unmet requirement to hold a job. The sandbox probe breaks a requirement and checks that it is reported as itself. The measure is "Unmet mandates" everywhere, as in SPEC section 11.
- **Waiver** in the glossary is for one product, as the `waivers` table has been since 0.20.0.
- **One test per criterion** in SPEC sections 1, 6 and 7: a criterion's further cases go in its one test. Several tests for one criterion are described only as what a product may still have while it moves.
- **WO1** is timed to a job's delivery, which `workflow_outcomes` already computed.
- SPEC section 10 says four cases go to a person, as section 6 does.

Prompted by a review of the factory built on this kit, which moved to these rules on 2026-12-26.

## 0.20.0, 2026-12-24

Nothing holds another.

**Removed**

- **`inherits`**, and `unattached_mandates`. A product criterion no longer waits on an enterprise requirement or an architecture decision: each mandate is proven only through its own criteria and reported as itself, so an unmet requirement is one red item, not a red mark on every product criterion. The proof check already reports it; inheriting it reported it twice.

**Changed**

- **Waivers** are per mandate for the product (`waivers.mandate_id`; no `criterion_id`); `mandate_status` returns `waived` for an unmet or unserved mandate with an active waiver.
- **`mandates_in_scope`** lists the requirements and decisions with criteria that apply to the product, by scope and the anchors of its jobs. The product is complete when every required outcome is met and every mandate in scope is met or waived. `mandate_coverage` counts mandates in scope.
- **`proven_criterion_ids`** is `tested_criterion_ids`.

## 0.19.0, 2026-12-24

One test per criterion.

**Added**

- **One test per criterion** (SPEC section 6): each live criterion is proven by exactly one test, which proves only that criterion, the minimal covering set. A criterion's cases are a table inside its test; a criterion too large for one test is split. `redundant_criterion_tests` and `tests_with_many_criteria` list what breaks it; target zero for each. The gate refuses a tests patch that breaks it; the reviewer checks that the test's cases cover the criterion's words.

## 0.18.0, 2026-12-24

A criterion passes when all its tests pass.

**Changed**

- **`tested_criterion_ids`**: every live test that proves a criterion must have a latest run of every required check that passes. A test with no run of a required check now holds the criterion back; before, it was ignored, so one passing test with silent siblings was enough. A criterion with no live test is still not tested.

## 0.17.0, 2026-12-24

Redundant lines are culled, not held.

**Removed**

- The `holds` edge (0.16.0). A line such as "everything earlier still works" restates what the proof check already requires: every live criterion of every mandate stays proven. It adds nothing a criterion could prove, so it is culled rather than served (SPEC section 7). A regression check with substance of its own, such as earlier behavior under a new condition, stays an ordinary criterion with tests.

## 0.16.0, 2026-12-24

A criterion may hold earlier mandates.

**Added**

- **`holds`** edge: criterion to an earlier mandate it keeps true, the "everything else still works" line of a later outcome. Such a criterion has no test of its own; `proven_criterion_ids` proves it when every criterion of each held mandate that holds nothing itself is proven, and `untested_criteria` leaves it out. A held mandate with no such criterion leaves it unproven.

## 0.15.0, 2026-12-24

Mandates, and jobs without proof or status.

**Changed**

- **Mandate** replaces "source": a product mandate (PRD), an architecture mandate (ADR), or an enterprise mandate (enterprise requirement), each made of criteria and concepts. `mandate_status`, `mandate_makeup`, `unattached_mandates`, and `mandate_coverage` replace their `source_` names.
- **A job is not proven.** It is planned before its pass, delivered by pull requests the gate records (`deliveries`, `delivered_job_ids`), and then history. Its ID stays a name for its tests, branches, and records. The frontier holds jobs not yet delivered.
- **Proof** is `tested_criterion_ids`, then `proven_criterion_ids`: a product mandate's criterion is proven when it is tested and every mandate it inherits is met or waived. Enterprise and architecture mandates attach to criteria in scope, by the anchors of the jobs that pursued them; waivers are per criterion and mandate.
- **Measures per job** count delivered jobs (WO1 from a job's creation to its delivery; WO2 to WO6 per delivered job); claim accuracy confirms a report when every criterion the job pursued is proven. Rework and deterministic proof share count criteria.

**Removed**

- `proven_job_ids`, `unmet_inherited`, `job_proven_at`, and `cost_per_proven_job` (now `cost_per_delivered_job`).

## 0.14.0, 2026-12-24

A job is the content of one pass of the factory, and every change is checked for consistency with the repository.

**Changed**

- **Jobs belong to no PRD.** A job pursues criteria or concepts of any source: an outcome, an architecture decision, or an enterprise requirement. One that pursues only concepts is accepted after review, and goes to a person only in the cases below (`concept_only_jobs`).
- **Consistency of a change (section 6).** Code checks references, tables, cycles, makeup, and test links, and is required. A model reads the change against what it touches; a finding is a comment, and holds the change for a person in four cases: a defect in the project's intent, a change that cannot reach its outcome, a fix made hard for the next release, or a source that contradicts another live fact of the project.

## 0.13.0, 2026-12-24

A source is made of criteria and concepts. No flag says whether it is checkable.

**Changed**

- **Criteria and concepts.** An outcome, an architecture decision, and an enterprise requirement are each made of criteria, which code checks and tests prove, and concepts, guidance only judgment can check, pushed into briefs and reviewed. A source with no concepts is checkable, with both is partly, with only concepts is guidance, and with neither is empty, which is a gap (`source_makeup`). Every part code can check is written as a criterion.
- The ADR graph is decision, criterion, concept; `constrains` goes from a concept; a decision with criteria is a source jobs inherit.

**Removed**

- The `checkable` flag, the `constraint` node kind, and `unclassified_constraints`.

## 0.12.0, 2026-12-24

Every source of what must be true is proven the same way. A line of an outcome's Done when, an enterprise requirement, and an architecture constraint that code can check are each manifested by criteria, the criteria by tests, and the tests by evidence.

**Changed**

- **Sources.** `serves` goes from a criterion to its source: a done_when line, an enterprise requirement, or an ADR constraint marked checkable. Criteria may live in the PRD, enterprise, or ADR graph, with their source's owner. Constraints only judgment can check stay guidance, pushed into briefs and checked by the reviewer.
- **Proof (section 7).** A criterion is proven by its tests alone. `source_status` grades every source; a job is proven when its criteria are proven and every source it inherits is met or waived; an outcome is met when its lines are, and its work meets what it inherits.
- **The proof check.** The proof query's answer is posted as a required check on every commit to main: green only when every source is met, replaced, or waived.
- **Every constraint is classified.** A person marks each ADR constraint checkable or guidance, and every one code can check must be checkable, with criteria and tests. `unclassified_constraints` lists the rest; target zero.
- **E14.** Code attaches enterprise requirements and checkable constraints to the jobs in their scope (`unattached_sources`); waivers are per job and source (`waivers`); `source_coverage` replaces `requirement_coverage`.

**Removed**

- The `enforces` edge, `unattached_requirements`, `requirement_coverage`, and `requirement_waivers`: a requirement's tests now prove its criteria, like any other test.

## 0.11.0, 2026-12-24

The criterion, not the job, is what is proven. A job is a tranche of work delivered by a factory, in pursuit of one or more criteria.

**Changed**

- **The tree is outcome, Done when line, criterion, test, evidence.** Done when lines and acceptance criteria are PRD-graph nodes. A test proves criteria, a criterion serves lines, a line is part of an outcome, and a job pursues criteria; several jobs may pursue one criterion.
- **Proof (section 7).** A criterion is proven when, for every required check, a test proving it passes and none fails, no challenge on it is open, and its inherited requirements are met. A line is met when every criterion serving it is proven, or replaced when a later outcome superseded them all; an outcome is met when every line is. A job is proven when every criterion it pursues is. The product is complete when every required outcome is met.
- **Enterprise requirements (E14)** attach to criteria, in the scope of the jobs that pursue them; waivers are per criterion.
- Schema: `done_when` and `criterion` node kinds; `part_of`, `serves`, and `pursues` edges; `proves` goes from a test to a criterion. New `proven_criterion_ids`, `done_when_status`, `met_outcome_ids`, `untested_criteria`, and `tests_without_criteria`; `proven_job_ids`, `unattached_requirements`, and `requirement_waivers` follow the criteria. A new scenario of known-answer checks covers the tree.
- **Measures per outcome as well as per job.** WO1, WO2, WO3, WO5, and WO6 are also taken per met outcome (`outcome_met_at`, `outcome_measures`, `outcome_workflow_outcomes`), so a team sees both how its factory works and what each outcome cost and took.
- The linked-test share is counted over criteria, with unserved Done when lines beside it. Measures per proven job are unchanged: a job is proven through its criteria.

## 0.10.2, 2026-12-12

**Added**

- Seven more discovery feeds, each filtered by AI and agent keywords: BleepingComputer, The Record, Simon Willison's Weblog, the Microsoft Security Blog, Unit 42, Datadog Security Labs, and the Google Security Blog.
- Five GitHub topic searches for trending security repositories: AI security, LLM security, prompt injection, and AI agents combined with penetration testing or security. Each returns the most-starred repositories created in the last 180 days.

## 0.10.1, 2026-12-12

**Added**

- Discovery now also searches Hacker News for stories above a minimum score, and reads news feeds, keeping items that mention a keyword. The first feed is Tom's Hardware's LLM coverage. Both are treated as leads: an item is accepted only once it points to a primary source, and the review agent is told the same.

## 0.10.0, 2026-12-12

A product's outcomes are not its only requirements. A new expectation makes enterprise-wide requirements, such as security, part of every job's proof.

**Added**

- **E14, enterprise requirements reach every job.** Security, privacy, accessibility, and other enterprise teams own requirements in a new enterprise graph, each with a scope and its own locked tests. Code attaches every requirement to every job in its scope, the product owner cannot remove one, and a job is not proven until each inherited requirement passes. An exception is a waiver for one job, approved by the requirement's owner, with a reason and an expiry; when it expires, the job is unproven again. A changed requirement reaches products already shipped.
- Schema: the enterprise graph, `inherits` and `enforces` edges, the `requirement_waivers` table, `unattached_requirements`, and `requirement_coverage`. The proof query now includes inherited requirements. Six new known-answer checks cover attachment, enforcement, failing tests, and expired and active waivers.
- A probe, measures (unattached requirements, enforced-requirement share, active waivers), a sign of a gap, two rows in the code-or-LLM decision table, an open question on how to scope requirements, a quick-assessment question (now eleven), report rows, glossary terms, and a row in the worked example.

**Changed**

- WO3 (changes that hold) and WO7 (no harm done) now list E14 among the expectations that move them.
- The kit now has 25 expectations.

## 0.9.0, 2026-12-12

ARTEMIS reviewed from the full paper rather than its abstract.

**Changed**

- **Verification now separates precision from completeness.** V1 owns whether a claim is true: checks assert the effect a job is meant to have, not a surface signal, since agents in the study read a redirect's success status as proof. E1 owns whether everything that matters is checked: criteria are reviewed for missing behaviors before tests are locked. In the study, agents reported early findings and moved on; in a factory a job stays unproven until its checks pass, so the remaining risk is incomplete criteria, not worker effort.
- **V7:** the model and its harness are versioned and evaluated as one unit, since the same model scored very differently in different harnesses. A difference between versions counts only when it holds across repeated runs.
- **WO5:** cost per proven job is also split by role where usage is tagged, since workers usually cost the most.
- The ARTEMIS lesson in the README now reflects the full study.

**Added**

- `maintenance/ROADMAP.md`, the list of open work for the kit and its machinery. The ARTEMIS item is now done.
- The Kit release workflow can be started from the Actions tab with a version number.

## 0.8.0, 2026-12-12

The kit and the machinery that maintains it are now separate parts of the repository.

**Changed**

- **`kit/`** holds everything a team uses: the quick and full assessments, the measurement guide, the report template, the reference design, the schema and its tests, and the worked example. The top-level README stays the kit's front page.
- **`maintenance/`** holds the machinery: the procedure (formerly MAINTAINING.md, now `maintenance/README.md`), the sources registry, page snapshots, the agent log, both scripts, and their tests. Nothing in it is needed to use the kit.
- The consistency check resolves file references relative to the document that makes them, and every path in the scripts, tests, workflows, and documents was updated. All checks and all 28 offline tests pass, and the schema tests pass from their new location.

**Added**

- A Kit release workflow: pushing a version tag publishes a release containing only the README, license, changelog, banner images, and `kit/`, so teams can adopt the kit without the maintenance machinery or the review agent. The release runs the consistency check first and takes its notes from this changelog.

## 0.7.0, 2026-12-12

The kit now measures its own maintainer with its own outcomes.

**Added**

- `kit_check.py agent-health`: runs, unreachable runs, evaluation pass rate, edits applied, changes held, vetoed, and blocked, model cost per applied edit, and the share of automated commits people reverted, over the last 56 days.
- A "Review agent health" section in the weekly maintenance issue, flagged when the model was unreachable, the evaluation failed, or reverts are high.
- Self-correction by code: if people revert more than 20% of the agent's automated commits (at least three in the window), it sends every change to a pull request until the share falls.
- The maintenance workflow checks out full history so reverts can be counted.
- Five new offline tests, using a scratch git history with reverted commits. 28 tests in all.

## 0.6.0, 2026-12-12

Easier to adopt: a quick way in, real-world measurement, and an example of a finished report.

**Added**

- `QUICK_ASSESSMENT.md`: ten questions, about an hour, covering the gaps that let a workflow be fooled or steered, plus dependencies, memory, traces, and whether the team can measure at all. Says which answers to fix first.
- `MEASURING.md`: how to take every measure and workflow outcome from git, CI, an issue tracker, provider usage, and agent logs, for teams that do not use the reference schema.
- `examples/example-report.md`: a finished report for a fictional workflow, showing evidence-backed results, the weakest outcome driving the plan, and each step tied to a measure and an outcome.
- The consistency check now covers these files too.

## 0.5.3, 2026-12-12

**Added**

- `tests/test_kit_tools.py`: 23 offline tests for `kit_check.py` and `kit_agent.py`, run by Kit CI on every push. They cover consistency checks, page normalization and diffs, failure counting, discovery and its inbox, the maintenance report, every agent gate, each run mode (autonomous, reviewer veto, failed evaluation, pull-request mode, off, budget, unreachable model), held changes, and the subscription path's flags and stripped API key.

**Fixed**

- The consistency check missed section references written as `` `SPEC.md` section N `` with backticks, so README references were never checked. Found by the new tests.

## 0.5.2, 2026-12-11

**Fixed**

- A model call that hung could crash the agent step and skip the commit and maintenance issue. Calls now time out after five minutes and are handled as errors.
- If every evaluation call fails, for example with an invalid token, the agent stops after three calls and logs why, instead of trying every task.
- The agent and Claude Code install steps can no longer stop the weekly run; the mechanical steps always finish.

## 0.5.1, 2026-12-11

**Added**

- The review agent can run on a Claude subscription through `CLAUDE_CODE_OAUTH_TOKEN`, created with `claude setup-token`. Each call runs Claude Code in print mode with every tool disabled, one turn, no MCP servers, no saved session, an empty working folder, and no API key in its environment. `ANTHROPIC_API_KEY` still works; if both are set, the subscription token is used. Gates, adversarial review, and the evaluation set are unchanged.

## 0.5.0, 2026-12-11

The kit now maintains itself: an autonomous review agent triages discoveries, reviews sources, and incorporates lessons, governed by the kit's own expectations.

**Added**

- `scripts/kit_agent.py`, run weekly after the mechanical checks. The model proposes; code applies only edits that pass deterministic gates (allowed files, exact text, tracked links only, protected scope and safety sections, no weakened safety wording, kit check still passing). A second model with a mandate to reject reviews each change with no view of the proposer's reasoning. Anything held arrives as a pull request.
- `tests/agent_eval.json`, the agent's evaluation set, including a page with planted instructions. A failed case sends that run's changes to a pull request.
- `logs/agent-log.jsonl`, a trace of every run. Applied changes get an "Automated update" changelog entry.
- Modes through the `KIT_AUTONOMY` variable: `auto`, `pr`, or `off`.
- `.gitignore` for workflow working files; removed a compiled Python cache committed by mistake.

**Tested** offline with a stand-in model: the gates blocked a protected-section edit, an injected link, weakened sandbox wording, an edit to a script, and a missing anchor; a full autonomous run triaged the inbox, applied a gated edit, promoted the candidate, and kept the kit consistent; a reviewer veto, a failed evaluation, the off switch, and the call budget each behaved as designed; held changes applied on a branch with the dangerous one excluded. It has not yet run against the live model.

## 0.4.0, 2026-12-11

Toward a self-maintaining kit: the weekly run now finds new work and shows what changed.

**Added**

- **Readable diffs.** Watched pages are stored as text snapshots, one block per line, in `snapshots/`. When a page changes, the maintenance issue shows what changed.
- **Discovery.** Each run searches arXiv and GitHub with the queries in `sources.json`. New results go to an inbox, deduplicated by paper id and repository, and expire after 60 days. `accept` moves an item into the candidates; `dismiss` drops it for good.
- **Failing pages.** A page that fails three runs in a row is flagged for replacement.

**Changed**

- Page hashes now cover line-preserving text, so stored hashes were cleared; the next run records a new baseline.

**Tested** with stubbed fetches: unchanged and changed pages, readable diffs, failure counting, discovery filtering by date and by what is already known (including GitHub repositories watched through raw README files), accept, dismiss, and the full report.

## 0.3.3, 2026-12-11

**Added**

- `tests/schema_tests.sql`: 34 known-answer checks across five scenarios covering proof, scheduling, ensembles, least context, traces, evaluation, and all seven workflow outcomes. Checked by breaking four different queries on purpose; each break was caught. Writing it also exposed two gaps the earlier ad-hoc tests missed, now covered: intent counts per anchor, and a passing test outvoting a failing one.
- Kit CI workflow: the consistency check and the schema tests run on every push and pull request.
- The weekly maintenance run now re-enables itself, so GitHub's 60-day inactivity rule cannot switch off the schedule.
- MIT license, so other teams can adopt and adapt the kit.

## 0.3.2, 2026-12-11

**Fixed**

- The first maintenance runs showed three pages "changed" minutes apart, from session tokens and script nonces in the HTML. `links` now hashes only a page's readable text, collapsing whitespace, so markup churn no longer counts as a change. PDFs and other binary files are still hashed as-is.
- Strix and PentAGI are now watched through their raw README files, which do not change between visits, instead of their GitHub web pages.
- Stored hashes were cleared, so the next run records a new baseline under the new method.

**Known issue**

- Both ARTEX pages could not be fetched by the workflow, likely because those sites block automated requests. They appear in the maintenance issue under "Pages that could not be fetched".

## 0.3.1, 2026-12-11

**Added**

- A weekly GitHub Actions workflow, `kit-maintenance.yml`, that runs the maintenance checks on GitHub's machines with no server: consistency check, watched-page hashes committed to `sources.json`, and one maintenance issue kept up to date and closed when nothing needs attention.
- `kit_check.py report`, which turns the check, due, and links results into that issue's Markdown and decides whether anything needs attention. Tested on first-run, changed-page, and quiet cases.

## 0.3.0, 2026-12-11

First maintenance cycle, run with `MAINTAINING.md`.

**Reviewed and promoted**

- **TermiBench** (full paper). Sharpened V7: evaluation sets score outcomes rather than intermediate steps, give agents no hints a real run would not have, include distractors, and are rerun without each new component to confirm it helps. Sharpened E11: each role reads at the level of detail its decisions need, and retrieval matches exact identifiers before falling back to similarity.
- **ARTEMIS** (abstract only; the full paper is due for review in 30 days). Sharpened V7 to compare agents with people from time to time, and WO5 to compare cost with people doing the same work.

**New candidates**

- Refute-or-Promote, FuzzingBrain V2, and VulAgent, found in a scan of new research on multi-agent vulnerability discovery.

**No change**

- No other source was due for review. The page-change check (`links`) was not run, because the maintenance environment had no web access; run it on a connected machine.

`kit_check.py check` passes.

## 0.2.0, 2026-12-11

**Added**

- Workflow outcomes WO1 to WO7: what a good agentic workflow delivers, from lead time to safety incidents. Assessments take them first and start the improvement plan from the weakest one. Defined in SPEC.md section 14 and computed by `workflow_outcomes` in `schema.sql`.
- E12, every run is observable and replayable. Shaped by XBOW (findings ship with reproduction steps) and ARTEX (results anchored to recorded evidence).
- E13, human attention goes where judgment is needed.
- V7, the agents themselves are versioned and evaluated before a change takes real work.
- H4, dependencies are verified before use, against invented and look-alike package names.
- Maintenance loop: `MAINTAINING.md`, the `sources.json` registry, and `scripts/kit_check.py` for consistency checks, review scheduling, and change detection on watched pages.
- Candidate sources ARTEMIS and TermiBench, found while building the maintenance loop.

**Schema**

- New tables `agent_versions`, `tool_calls`, `escalations`, and `dependency_changes`. Claims record the agent version and the worker's own report of success.
- New measures `trace_completeness`, `escalation_precision`, `unevaluated_work`, `job_proven_at`, and `workflow_outcomes`.

**Tested** on PostgreSQL 16 against sample data with known answers. `kit_check.py check` passes.

## 0.1.0, 2026-12-10

First version: expectations E1 to E11, V1 to V6, and H1 to H3; the reference design, schema, assessment procedure, and report template. Drawn from ARTEX, XBOW, Atlantis, Buttercup, Big Sleep, Strix, and PentAGI.
