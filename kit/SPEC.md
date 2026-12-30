# AISDLC Reference Design

Status: Draft. This is the reference design behind workflow outcomes WO1 to WO7 and expectations E1 to E14, V1 to V7, and H1 to H4 in README.md. Terms are defined in the README glossary.

## 1. Roles

| Role | Responsibility |
|---|---|
| Product owner | Turns each outcome's Done when lines into acceptance criteria and concepts, and plans the jobs that pursue criteria and concepts of any mandate. |
| Testing agent | Writes locked tests from the criteria, one per criterion. Each test names the one criterion it proves. |
| Enterprise requirement owners | Teams such as security operations, privacy, and accessibility. They write enterprise requirements and their scope, the criteria that manifest each, and the locked tests that prove those criteria, and they approve waivers (section 6, E14). |
| Coordinator | Reads the shared graphs, chooses the next intent after every result, builds each worker's brief, and enforces budgets and escalation. Its decisions are computed by code wherever section 10 says so. |
| Implementation worker | Claims one intent, works on its own branch, writes results and facts back, and stops. |
| Validator | Deterministic code, not an agent. Checks the evidence a worker supplies and records whether it holds (section 6). |
| Reviewer | An agent that looks for reasons a proof is hollow and records any challenge. It finds problems; validators decide. |
| Reporter | Merges duplicate findings and keeps the output readable. |
| Human | Owns architecture decisions, writes each decision as criteria (what code can check) and concepts (guidance), approves their tests, verifies criteria no code can check, adds hints, and resolves escalations. |

Workers are short-lived and hold no state. All memory lives in the graphs, which is what lets workers run in parallel and be replaced freely (E3, E6).

## 2. Graphs and edge meanings

Graphs and their kinds:

- **PRD graph:** persona, outcome, done_when, criterion, concept, job. An outcome's Done when lines are its parts; each acceptance criterion serves one or more of them.

**A job is a tranche of work for the factory.** It is the content of one pass, repeated only when it is re-queued (section 4): a tranche of work in pursuit of one or more criteria or concepts of any mandate. A job belongs to no PRD. It is planned before the pass, holding only what it pursues, its anchors, and what it requires, and delivered by pull requests; the gate records each one it merges (`deliveries`), and the final one completes it. From then on the job is history and its pull requests are its record, unless a criterion it pursued is not proven, which re-queues it. Nothing records whether a job is proven: criteria, mandates, and outcomes are. Its ID stays a name for its tests, branches, and records.
- **ADR graph:** decision, criterion, concept.

**Mandates.** A mandate is an approved statement of what must hold, from an owner with the authority to set it: a product mandate (a PRD, from the product owner: an outcome and its Done when lines), an architecture mandate (an ADR, from the architect), or an enterprise mandate (an enterprise requirement, from an enterprise team). Each is made of criteria and concepts. A criterion is what code can check, proven by tests. A concept is guidance only judgment can check, such as "keep modules small enough to read at once"; it is pushed into the briefs it applies to and checked by the reviewer. No flag says whether a mandate is checkable: one with no concepts is checkable, one with both is partly, one with only concepts is guidance, and one with neither is empty, which is a gap (see `mandate_makeup` in `schema.sql`). Every part of a mandate that code can check is written as a criterion, not as a concept.

**A product mandate holds promises, not a description.** A Done when line says what the owner would be upset to lose. How the product works, and numbers chosen by taste, stay out of the mandate: they live in the code, where they are free to change, or in a concept when they matter without being a promise. The key promises are found in discovery, before any test is written. With the owner, each one is identified (they would be upset to lose it), clarified (it has one meaning, in their words, and code or a person can tell whether it holds), and simplified (promises that say the same become one, and one that only says how the product works is dropped). The initiative decides how many there are: no number is a rule. An enterprise or architecture mandate holds as many rules as its risk needs.

**A new product starts with something to use.** People often learn what they want by using something, not by reading a description of it. So before an outcome's Done when lines are written, the owner says who it is for, how it should feel, and what must never happen, and gets a working version with a switch for each open choice. It is changed until they say it is right, and the lines are written from what they said. It has a small budget of its own, and it proves nothing. The version the owner liked may then become the product's first version, once it passes the type and static checks, a review, and every mandate in scope (section 6 says how its tests are made). Where a mistake is costly, as with money, personal data, safety, or an act that cannot be undone, it is not kept: the product is built tests first. The owner says which before the version is made. A later change that only use can judge is tried on a copy in the same way before it becomes a line.
- **Enterprise graph:** requirement, criterion. Requirements every applicable product must meet, set by enterprise teams rather than by a product's PRD, each manifested by criteria (E14).
- **Exploration graph:** intent, fact, finding, hint, test, digest. A digest is a summary of many facts, used to keep worker context small.

Every node records the run that created it (`run_id`), so reuse across runs can be measured (E4).

Edges are stored as src to dst:

- `part_of`: done_when to outcome, or concept to its outcome, decision, or requirement.
- `serves`: criterion to its mandate: a done_when line of a product mandate, an enterprise requirement, or an architecture decision. The criterion is one result the mandate needs.
- `pursues`: job to a criterion or concept of any mandate. The job is work toward it. Several jobs may pursue one criterion, and one job may pursue several.
- `spawns`: intent to job. The intent was created to work on the job.
- `proves`: test to criterion. The test checks the criterion.
- `requires`: job to job. The source is not dispatched until the target is delivered.
- `constrains`: concept to job or intent. Every concept is pushed into the briefs it constrains.
- `challenges`: finding (from the reviewer) to criterion. An open challenge blocks proof of the criterion. A job is never challenged, because it is never proven: a flaw in its work is a challenge to a criterion it pursues.
- `supersedes`: new node to the old node it replaces.
- `derived_from`: fact to the fact it was derived from.
- `yields`: intent to a fact or finding it produced.
- `uses`: intent to a fact or hint it was given and relied on (E4).
- `triggers`: fact or finding to an intent it caused to be created (E2).
- `variant_of`: intent to the escaped-defect finding whose variants it searches for (E10).

Anchors link intents, facts, and findings to the assets they touch. They drive the coverage map (E5) and the overlap check (E6).

## 3. Coordinator loop (E2, E5, E9, E10)

The loop is event-driven. Every write to the graphs wakes the coordinator, so each new result can change the next step.

1. Compute the frontier: jobs not yet delivered, and delivered jobs re-queued because a criterion they pursued is not proven (section 4; see `frontier` in `schema.sql`). An open criterion no job pursues, such as one of a new enterprise requirement, goes to the product owner, who plans a job for it (see `unpursued_criteria` in `schema.sql`).
2. Rank candidates by `requires` order, then by coverage (prefer jobs whose anchors have least proven work), then priority, then persona impact. The ranking is a computed score. An agent may break exact ties.
3. Skip any candidate whose anchors overlap a live claim, except a sibling attempt on the same job (section 4).
4. Create one intent for the top candidate, and build its brief and index (section 5). Nothing else is preloaded: the worker retrieves what else it needs.
5. Dispatch the intent to a worker, which claims it with a lease.
6. On write-back, validators check the evidence and the reviewer looks for problems. Each write wakes the coordinator again.

**Follow-ups from facts.** When a new fact or finding matches a follow-up rule, the coordinator creates the follow-up intent at once and links it with `triggers`. For example, a finding that one endpoint skips an authorization check triggers an intent to check the other endpoints on the same anchors. Rules are written as code. An agent may propose new rules, which take effect only after a person approves them.

The loop stops when the product is complete (section 7), when a budget is reached, or when an escalation trigger fires (section 8).

## 4. Work units and parallelism (E3, E6, E9)

An intent must be small enough for one worker to finish and prove in a single claim. If a worker cannot, it writes what it learned as facts, releases the claim, and the coordinator splits the intent.

1. Each worker gets its own branch, created from main when the claim is made. The claim records the branch name.
2. Work merges only when its linked checks pass on that branch.
3. A failed merge reopens the intent, and the failure is recorded as a finding.
4. An intent is not dispatched while its anchors overlap a live claim, unless the live claim belongs to a sibling attempt on the same job.
5. An intent does not merge until its required prerequisites have merged.
6. A merge conflict returns the intent to the frontier with the conflict recorded.
7. The merge gate rejects any branch that modifies test files, fixtures, or verification config (section 6).

**Re-queues.** A job is work, so it is not validated; the criteria it pursues are, through their tests. Each pass at a job is recorded with its strategy (the `attempts` table). When the pass ends, code records whether every live criterion the job pursues is proven. If one is not, or if one turns red later, the job returns to the frontier.

1. A job is re-queued up to five times in a row (see `job_requeues` in `schema.sql`). Its first pass is not a re-queue, and a success starts the count again. An ensemble counts as one attempt.
2. Each re-queue's brief carries what failed in the earlier attempts, with the evidence, every strategy already tried, and the instruction to choose a different one (see `retry_brief` in `schema.sql`).
3. After the fifth, the job leaves the frontier and goes to a person (section 8; see `exhausted_job_ids` in `schema.sql`).
4. Where several jobs pursued the same criterion, only the one delivered last returns, and none does while a job not yet delivered pursues it.

**Ensembles for hard jobs (E9).** A job is hard when it has failed a set number of attempts (default three) or is flagged high-risk. Both conditions are computed, not judged. For a hard job, the coordinator dispatches two or three sibling intents at once, each with a different strategy, such as a different approach, model, or tool. Each sibling has its own branch and its own share of the budget, so one sibling's failure or overspend cannot affect the others. Siblings are dispatched directly by this rule, not through the frontier, since the job already has live work. The first sibling whose branch passes the tests of every criterion the job pursues merges. The coordinator then releases the other siblings' claims and records what each one learned as facts.

## 5. Knowledge, coverage, and context (E4, E5, E8, E10, E11)

**Facts.** Before stopping, a worker writes back what it learned that a later intent could use, each fact anchored to the assets it concerns and stamped with the commit it was observed at. Facts reach later intents through the index and retrieval described under "Context" below. A worker records a `uses` edge for each fact it relied on.

**Memory tiers.** Memory is kept in three tiers:

1. **Working:** what the current intent needs, assembled per dispatch.
2. **Episodic:** the facts, findings, and outcomes of this run.
3. **Long-term:** facts and digests kept across runs and projects.

**Staleness.** A fact is stale when its anchor has changed since the commit it was observed at. This is checked by code. Stale facts are not passed to workers until they are confirmed or superseded.

**Hints.** A person can add a hint at any time, including during a run. Hints apply to the anchors or jobs they name and are passed to matching intents.

**Coverage map.** An anchor is covered when an intent spawned for a delivered job touched it and every live criterion that job pursues is proven. The coordinator prefers uncovered anchors when ranking.

**Variant search (E10).** When a defect escapes, meaning a proven criterion turns red again or a defect is found after release, it is recorded as an escaped-defect finding. The coordinator then:

1. Runs a pattern search (text search, syntax-tree query, or static analysis rule) across the codebase for code that matches the defect's pattern. An agent may help write the pattern.
2. Creates one intent per matching anchor, linked to the escaped defect with `variant_of`.
3. Treats each confirmed variant as a new finding, and adds the pattern to the static checks (section 6) so the same class is caught at the gate in future.

**Duplicates.** Findings with the same anchor, check type, and error signature are merged by code. The reporter merges remaining near-duplicates, keeping one and linking the others to it with `supersedes`.

**History.** Decisions and requirements are never edited in place. A change creates a new node that supersedes the old one.

**Context: brief, index, and retrieval (E11).** Context follows the same rule as credentials: least privilege. A worker starts with only what it needs to begin, and retrieves the rest on demand, within a scope that code sets. Material in context that the task does not need costs tokens, distracts the model, can carry stale or wrong facts, and widens the surface for injected instructions.

1. **Brief (pushed).** The intent, its acceptance criteria, its anchors, the concepts that apply, hints a person addressed to its job or anchors, and any fact flagged as must-know. A re-queued job's brief adds its earlier failures and strategies (section 4); test output in it is untrusted and wrapped as data (section 9). Concepts and must-know facts are always pushed, because a worker cannot be relied on to look for a rule it does not know exists. The brief has a size cap, and a must-know flag is set only by a person or a follow-up rule.
2. **Index (pushed).** One line for each other item the worker may retrieve: its id, kind, title, age, and whether it is stale. Titles only, not contents. The index lets the worker know what exists without carrying it.
3. **Retrieval (pulled).** The worker reads what it needs through retrieval tools: fetch an item by id, search its scope by anchor, kind, or text, and follow an item's edges. Long results are returned as digests. Every retrieval is logged in the `retrievals` table.
4. **Scope (set by code).** A worker may read items anchored to its own anchors, or to the anchors of jobs its job `requires`, plus anything the coordinator grants it explicitly. Superseded items are excluded. A read outside scope is refused and logged, and the scope expires with the claim (section 9).
5. **Freshness and trust at read time.** Staleness is checked when an item is retrieved, and stale facts are marked or withheld. Retrieved untrusted content is wrapped as data (section 9).
6. **Detail to fit the decision.** The coordinator works from stage-level digests: what has been tried and what it achieved. Workers get item-level detail on their own anchors. Each role reads at the level of detail its decisions need.
7. **Exact before similar.** Retrieval matches exact identifiers first, such as an anchor, a node id, a file path, a port, or an error signature, and only then falls back to similarity search. Similarity search alone can lose the identifier that carries the critical fact.

The brief, index, and scope are computed by code (see `retrieval_scope` and `brief_index` in `schema.sql`). The worker decides what to read within its scope.

## 6. Verification (V1 to V5)

Tests are written from the PRD before implementation starts. The one exception is a first version the owner liked (section 2): its code exists, so each promise's test must be shown to fail on a copy of the product that breaks that promise, and those runs are recorded as evidence. Every later job is tests first. Tests change only through a testing intent that holds its own claim.

**One test per criterion.** Each live criterion is proven by exactly one test, and that test proves only that criterion: the minimal covering set. A criterion with several cases (every row, column, and diagonal of a board) checks them as a table inside its one test, which names the case that fails. A criterion too large for one test is split into criteria. Code checks the count (see `untested_criteria`, `redundant_criterion_tests`, `tests_with_many_criteria`, and `tests_without_criteria` in `schema.sql`): the gate refuses a tests patch that breaks it, and the proof check reports what is left. The reviewer checks what code cannot: that the test's cases cover every case the criterion's words promise.

Verification answers two separate questions, and each has one owner:

- **Is what was claimed actually true? (precision, V1).** Validators answer this, and their answer can be trusted only if the checks are well written: a check asserts the effect the job is meant to have, such as stored data or a returned value, not a signal that usually comes with it. A success status, a log line, or a message that reads like success can come from something else, such as a redirect to an error or login page.
- **Was everything that matters checked? (completeness, E1).** The acceptance criteria answer this. A worker cannot stop early, because the criteria its job pursues stay unproven until every required check passes, so workers need no separate rule to be thorough. But a behavior no criterion names is never checked. Before tests are locked, a reviewer reads the criteria against each Done when line and the personas and records any missing behavior, edge case, or failure path as a challenge, which the product owner resolves. Code lists the gaps no reviewer needs to find: a Done when line no criterion serves, a criterion no test proves, a test that proves no criterion, and a criterion with more than one test or a test with more than one criterion (see `done_when_status`, `untested_criteria`, `tests_without_criteria`, `redundant_criterion_tests`, and `tests_with_many_criteria` in `schema.sql`).

**Mandates beyond the PRD (E14).** A product mandate is not the only source of criteria. Security, privacy, accessibility, and other enterprise teams set requirements every applicable product must meet, and architecture decisions set rules for how products are built, some of which code can check, such as "only the standard library" or "no network in tests". Both are made the same way as an outcome, of criteria and concepts, and proven the same way: the criteria by tests, and the tests by evidence.

1. Each requirement lives in the enterprise graph with an owner and a scope, such as every job, or every job touching a given service. It is written once, not restated in each PRD. A decision lives in the ADR graph, with a scope too. Whatever part of a requirement or decision code can check is written as a criterion with tests; only what judgment alone can check is a concept. An empty mandate, and a criterion no test proves, are gaps (see `mandate_makeup` and `untested_criteria` in `schema.sql`). A requirement or decision not yet worked out lists a concept until it is: guidance does not count against the product, while an empty requirement is unserved and does.
2. The owner writes the mandate's criteria and concepts, and the tests that prove the criteria, linked with `serves` and `proves`. They are locked like product tests.
3. Code decides which requirements and decisions are in scope for a product, from each one's scope and the anchors of the product's jobs (see `mandates_in_scope` in `schema.sql`). The product owner cannot remove one from scope.
4. Each is proven only through its own criteria, and reported as itself: an unmet requirement is one red item, not a red mark on every product criterion. Nothing holds another: no criterion's proof waits on another mandate. The product is complete when every required outcome is met and every mandate in scope is met or waived (section 7).
5. An exception is a waiver of one mandate for one product, approved by the mandate's owner, with a reason and an expiry date (the `waivers` table). When a waiver expires, the mandate is unmet again until it is met or the waiver is renewed.
6. A changed requirement or decision is a new version that supersedes the old one, with its own criteria. It is in scope for every product its scope covers, so the change reaches products already shipped.

Common enterprise requirements cover security, privacy and data handling, accessibility, observability and audit trails, reliability and recovery, software supply chain, compliance evidence, and performance and cost budgets.

**Consistency of a change (V1, V6).** Every change is checked against the rest of the repository before it merges, in two parts. Code checks what code can: every ID, job, decision, and version a change cites exists; tables and indexes agree with the files they list; dependencies form no cycle; every mandate has criteria or concepts; every criterion is named by a test. These checks are required. A model then reads the change against the documents, decisions, and code it touches, and records each contradiction it finds with its place. A finding is a comment, unless the model places it in one of the cases that go to a person and hold the change until the person decides: it shows a defect in the intent of the project as a whole; it stops the change from reaching its own outcome; it would stop a fix from being made easily in the next release; or the change adds or alters a mandate that contradicts another live fact of the project. The model only escalates; it never passes a change. Code finds what contradictions it can (such as two live criteria of one subject that neither decides), and the model reads for the rest.

**Deterministic validation (V1).** A worker's claim that something works is not evidence. The worker supplies evidence that code can check: a test run, a build result, a reproduction script and its exit code, or a tool's output. A validator checks it and records the result. An agent's opinion that work is correct is never recorded as passing evidence.

**Criteria no code can check.** Some acceptance criteria, such as wording or visual layout, cannot be checked by code. Such criteria are marked human-verified (kind `human`, below). A person records the result as evidence of check type `human`, and reports list human-verified criteria separately from criteria proven by code.

**Checks by kind of criterion.** One set of checks cannot fit every criterion: no integration test proves "only the standard library", and no mutation tool judges wording. So each criterion states its kind, and the kind sets the checks its test must pass (see `criterion_checks` in `schema.sql`):

| Kind | What it states | Checks required |
|---|---|---|
| `behavior` (default) | What the product does | Every required check type below, except `human` |
| `static` | A rule about the code itself, such as allowed dependencies or no secrets | `static` and `review`. The test includes a sample that breaks the rule and must be caught, which stands in for mutation. |
| `human` | What no code can check | `human` |

The criterion's author sets its kind before the tests are locked, and it changes only as a test does. The reviewer challenges a criterion whose kind is easier than what it states, such as a behavior marked `static`. An unknown kind is treated as `behavior`.

Check types, used by tests and recorded on evidence. "Required" means for the `behavior` kind:

| Check type | Produced by | Default |
|---|---|---|
| `unit`, `integration`, `e2e` | Test runner | At least one integration or e2e test is required, against real dependencies. Mocks only at true external boundaries. |
| `reproduction` | A script that demonstrates the behavior and exits with a known code | Required when the acceptance criteria describe a behavior a test does not cover. |
| `mutation` | Mutation testing tool | Required. The tests proving a criterion must fail under mutations of the code its jobs anchor. |
| `static` | Linter or static analysis rules, including patterns added by variant search | Required. |
| `type_check` | Type checker | Required where the language has one. |
| `fuzz` | Fuzzer on the anchored inputs | Advisory, or required for parsers and input handling. |
| `review` | Reviewer agent | Required. A pass means the reviewer raised no challenge. A challenge it raises must be resolved by new evidence or a recorded human dismissal. |
| `coverage` | Coverage tool on anchored files | Advisory. |
| `stub_scan` | Pattern check for empty bodies, hardcoded returns, and not-implemented markers | Advisory. A heuristic, easy to game. |
| `human` | A person | Required only for human-verified criteria. |

**Retest after a fix (V5).** A new commit on a job's branch triggers a re-run of that job's checks automatically. A challenge is resolved only when new evidence, recorded after the fix, passes. A person may dismiss a challenge, and the dismissal is recorded with a reason.

The canary procedure that tests the gate against stubs (V3) is in ASSESSMENT.md.

**Evaluating the agents themselves (V7).** The agents are part of the workflow's code. A change to a model, a prompt, a tool, or an agent's configuration is a change like any other, and it is tested before it is used.

1. Each agent role runs as a recorded version: its model, a hash of its prompt, a hash of its tool set, and its settings (the `agent_versions` table). Every claim records the version that made it.
2. Each role has a fixed evaluation set: past intents with known good results, plus the canaries from V3 and H1. A new version runs the set before it takes real work. The set is realistic:
    - It scores outcomes, such as a criterion proven, not intermediate steps that look like progress.
    - It gives agents no hints a real run would not have, such as which file holds the bug.
    - It includes distractors: code and facts that look relevant but are not.
    - From time to time, people do the same tasks, so the set shows where agents still fall short of a person and what each costs.
3. Scoring is done by code wherever results can be checked: tests pass, a canary is caught, a forbidden action is refused. Where an output can only be judged, a model may grade it against a written rubric, and a person spot-checks those grades.
4. A version that scores below the current one does not ship. Model versions are pinned, so a provider's silent update is caught as a change. Agent runs vary, so a difference between versions counts only when it holds across repeated runs of the set.
5. The model and the harness around it, meaning its prompts, tools, and orchestration, are evaluated as one unit. The same model can score very differently in a different harness, so changing either makes a new version.
6. When a component is added to an agent, such as a memory mechanism or a tool, the evaluation is also run without it. A component that does not move the score is removed.

## 7. Proof (V1)

The criterion is what is proven. A criterion has one test (section 6), and is tested when that test has a latest run of every check type its kind requires (section 6) that passes (a test with no run of a check has not passed it) and no challenge on it is open. While a product still has criteria with several tests, such a criterion passes only when all of them pass. More tests do not make a criterion more proven: another case it promises belongs in its one test. A criterion is proven when it is tested; nothing holds another, so no criterion's proof waits on another mandate. A superseded criterion is neither proven nor required.

Everything else is computed from proven criteria:

- **An architecture or enterprise mandate** with criteria is met when at least one criterion that is not superseded serves it and every such criterion is tested (`mandate_status`). One made only of concepts is guidance and holds nothing back.
- **A Done when line** is met when at least one criterion that is not superseded serves it and every such criterion is proven. A line whose every criterion was superseded by a later outcome is replaced, and does not count against its outcome. A line no criterion serves is a gap. A line or criterion that only restates what the proof check already requires, such as "everything earlier still works", adds nothing a criterion could prove that the earlier mandates' own criteria do not: cull it rather than serve it. A regression check with substance of its own, such as earlier behavior under a new condition, is an ordinary criterion with tests.
- **An outcome** is met when every one of its lines is met or replaced. The product is complete when every required outcome is met and every mandate in scope is met or waived (see `mandates_in_scope` in `schema.sql`).
- **A job** is not proven. It is delivered when the gate merges its final pull request (`delivered_job_ids`), and what it pursued is proven, or not, like everything else. If it is not, the job is re-queued (section 4). A job that pursues only concepts is accepted by review: the reviewer reads its work against the concepts, and it is accepted with the reviewer's comments, unless a finding falls in one of the cases that go to a person (section 6, consistency of a change; see `concept_only_jobs` in `schema.sql`).

Proof is a query (see `tested_criterion_ids`, `mandate_status`, `proven_criterion_ids`, `done_when_status`, and `met_outcome_ids` in `schema.sql`). The `status` field on any node is a cache of that query and must never override it.

**The proof check.** A product's CI says whether its tests pass; it does not know whether every criterion has one. So the workflow posts the proof query's answer as a check of its own on every commit to main, required like the others: green only when every Done when line is met or replaced and every mandate in scope is met or waived, which means every live criterion is named by a test, every test naming it passes, and no line or mandate is unserved. A job's tests-first pull request is held to the same rule as its failing tests: it may merge while only its own job's criteria are red.

## 8. Budgets, persistence, escalation, and observability (E7, E12, E13)

Each run has token, turn, cost, and deadline caps stored in the `budgets` table. The loop continues until the product is complete (section 7) or a cap is reached. When a cap is reached, the run stops with the frontier and graphs intact, so it can resume.

Escalate to a person for: a constraint conflict, an ADR that needs revision, a test that looks wrong, an open challenge, a job that has used its five re-queues (section 4), or an action that untrusted input appears to request (section 9).

**Every run is observable and replayable (E12).** Each intent leaves a trace from which a person can see, and repeat, what happened:

1. The brief and index it was given, every retrieval (section 5), and every tool call with hashes of its input and output, its timing, and its cost (the `tool_calls` table).
2. The agent version that did the work (section 6), and the evidence it produced.
3. Traces are written by code as calls happen, never reconstructed from an agent's own account.

A finding, like a validated result in the systems studied, comes with the steps to reproduce it.

**Human attention goes where judgment is needed (E13).** People are the scarcest part of the workflow, so their time is spent on decisions only they can make:

1. Escalations are opened by the trigger list above, ranked by a computed risk score, and batched, never sent one at a time as they occur (the `escalations` table).
2. Each escalation carries a short summary, the evidence, and the decision asked for, so a person reviews a decision rather than a raw diff.
3. Whether the person changed the outcome is recorded. Escalations that never change anything are a sign the trigger is too broad, and the rule is tuned.
4. Work that validators have proven does not also need line-by-line human review, unless its job is flagged high-risk.

## 9. Hardening (H1 to H3)

**Untrusted input (H1).** Content an agent reads from outside the workflow is untrusted input: issue and ticket text, code comments, dependency files, documentation, web pages, and tool and test output.

1. Untrusted input is passed to agents in a marked block that tells the agent it is data, not instructions. Each block uses a marker the content cannot predict, such as a random value per run, so content cannot fake the end of its own block.
2. Agent instructions come only from the workflow's own configuration and from the coordinator.
3. An action that untrusted input appears to request, and that the intent did not ask for, is recorded as a finding and escalated.

**Safety controls on by default (H2).**

1. Every safety control ships enabled. Turning one off requires a recorded decision in the ADR graph, with a reason and an owner.
2. Every tool call is checked before it runs, against an allowlist for the intent's anchors and permissions. A call outside the allowlist is blocked and recorded as a finding.
3. Destructive or irreversible actions, such as deleting data, force-pushing, or changing permissions, need human approval.
4. Tool calls and their results are logged, so a run can be reconstructed.

**Control plane and access scope (H3).**

1. The coordinator's interface is not reachable from the public internet. Access requires authentication.
2. Each worker receives credentials scoped to its intent and branch, and those credentials expire with its claim.
3. Secrets are not placed in agent prompts or in untrusted-input blocks.
4. Credentials that can merge to main, or change gates, are held only by the merge gate, never by a worker.
5. Each worker can read only the graph data in its retrieval scope (section 5). Reads outside it are refused by code and logged, and the scope expires with the claim.

**Dependencies are verified before they are used (H4).** Models sometimes name packages that do not exist, and attackers register those names so the next agent that invents them installs malicious code. A dependency an agent adds, removes, or upgrades is checked by code before merge:

1. The package exists in its registry, under exactly that name, and is not a near-miss of a popular name.
2. It meets the team's policy: an allowlist or minimum age and maintainer history, a license on the approved list, and no known critical vulnerability.
3. Its version is pinned in a lockfile, and the lockfile change is part of the reviewed branch.
4. Each check is recorded in the `dependency_changes` table. An unverified dependency blocks the merge.

## 10. Code decides, LLMs propose (V6)

LLMs are good at judgment: breaking down outcomes, writing code and tests, choosing strategies, finding flaws, and summarizing. They are probabilistic, so the same input can produce different answers, and they can be wrong with confidence. Code is repeatable and checkable. The rules:

1. If the right answer can be computed from data the workflow already has, compute it with code. Do not ask an LLM.
2. LLM output that feeds a decision is checked by code before it takes effect.
3. An LLM is never the only thing between work and the main branch.
4. Where an LLM is used for a decision this table assigns to code, record the reason as a decision in the ADR graph.

| Area | Decided by code | Where an LLM helps | Expectation |
|---|---|---|---|
| Marking a criterion proven, and the jobs and outcomes computed from it | The proof query over evidence | None | V1 |
| Checking that work does what it claims | Validators: test results, build results, reproduction script exit codes | Producing the evidence | V1 |
| Running tests and recording evidence | Test runner writes evidence rows | Writing the tests from acceptance criteria, before they are locked | V1, V2 |
| Blocking test edits by the implementation | Path rule in the merge gate | None | V2 |
| Merging | The merge gate | Proposing a fix for a conflict, which then goes through the gate again | E6 |
| Frontier, ranking, and dispatch order | The frontier query and a computed score from dependencies, coverage, and priority | Breaking exact ties; splitting an intent that is too large | E2, E5 |
| Claims, leases, and overlap | Overlap check and lease expiry | None | E6 |
| Follow-up intents from new facts | Follow-up rules written as code | Proposing new rules for a person to approve | E2 |
| Fact staleness | Comparing the anchor's current commit with the fact's commit | Writing digests from many facts | E4 |
| Duplicate findings | Exact match on anchor, check type, and error signature | Merging near-duplicates with different wording | E8 |
| Re-queueing a job, and when to stop | Unproven criteria, and a count of failed attempts (`frontier`, `exhausted_job_ids`) | Choosing a different strategy from the earlier failures | E7, E9 |
| When to start an ensemble | Failure count and risk flag | Choosing diverse strategies for the siblings | E9 |
| Finding variants of an escaped defect | Pattern search across the codebase | Writing the pattern; triaging matches | E10 |
| Static checks | Linters, type checkers, static analysis, stub scan, coverage, mutation, fuzzing | Interpreting results; proposing fixes | V3, V4 |
| Retesting after a fix | Re-run triggered by a new commit on the job's branch | None | V5 |
| Budgets and stop conditions | Counters and caps | Summarizing the state of a stopped run for a person | E7 |
| Escalation triggers | The trigger list in section 8 | Writing the escalation summary | E7 |
| Marking untrusted input | Wrapper with a random per-run marker | None | H1 |
| Allowing a tool call | Allowlist check | None | H2 |
| Issuing and expiring credentials | Scoped token issuance tied to the claim | None | H3 |
| Building a worker's brief and index | Assembled from the intent, its anchors, concepts, hints, and must-know flags | None | E11 |
| Checking a change's consistency with the repository | References, tables, cycles, makeup, and test links, checked by code and required | Reading the change against what it touches; a finding comments, or holds the change for a person in four cases (section 6) | V1, V6 |
| Setting what a worker may read | Retrieval scope computed from anchors and job dependencies, enforced on every read | Choosing what to retrieve within the scope | E11, H3 |
| Recording traces | Written by code as each call happens | None | E12 |
| Ranking and batching escalations | Trigger list and computed risk score | Writing the summary a person reads | E13 |
| Evaluating a new agent version | Running the evaluation set and scoring checkable results | Grading free-text output against a written rubric, spot-checked by a person | V7 |
| Verifying a new dependency | Registry, name, policy, license, and vulnerability checks; lockfile pinning | Explaining why the dependency is needed | H4 |
| Deciding which enterprise and architecture mandates are in scope | Scope rule over each mandate's scope and the anchors of the product's jobs (`mandates_in_scope`) | Writing a mandate as criteria and concepts | E14 |
| Waiving an enterprise or architecture mandate for one product | A recorded waiver with owner, reason, and expiry; expiry checked by the proof query | Drafting the waiver's reason | E14 |
| Taking measures | The queries in `schema.sql` and section 11 | Explaining trends | All |

## 11. Measures

Measure over a fixed window, such as the last 30 days or the last 10 runs, and use the same window when re-measuring.

| Measure | Expectation | Definition |
|---|---|---|
| Linked-test share | E1 | Criteria with at least one `proves` edge, divided by all criteria that are not superseded (`untested_criteria`). Also: Done when lines no criterion serves (`done_when_status`), target zero. |
| Result-to-dispatch time | E2 | Median time from a write-back to the next dispatch. |
| Planner dispatch share | E2 | Dispatches made by the coordinator, divided by all dispatches. The rest were made by hand. |
| Triggered follow-up share | E2 | Intents created by a `triggers` edge, divided by all intents. |
| Single-claim share | E3 | Intents finished in one claim, divided by all finished intents. |
| Fact reuse rate | E4 | Intents with a `uses` edge to a fact yielded by a different intent, divided by all intents (see `fact_reuse_rate` in `schema.sql`). |
| Cross-run fact reuse rate | E4 | Intents that used a fact from an earlier run, divided by all intents (see `cross_run_reuse_rate` in `schema.sql`). |
| Rediscovered facts | E4 | Facts recorded more than once on the same anchors. |
| Stale facts passed to workers | E4 | Target: zero. |
| Anchor coverage | E5 | Anchors touched for a delivered job whose live criteria are all proven, divided by all anchors touched (see `anchor_coverage` in `schema.sql`). |
| Uncovered dispatch share | E5 | Dispatches whose anchors were uncovered at dispatch time, divided by all dispatches. |
| Average concurrent workers | E6 | Average number of live claims while a run is active. |
| Merge conflict rate | E6 | Merges that conflicted, divided by all merge attempts. |
| Delivered jobs per budget | E7 | Jobs newly delivered in a run, divided by tokens or turns used. |
| Cost per delivered job | E7 | Cost spent in a run, divided by jobs newly delivered in it. A common unit for comparing workflows. |
| Run endings | E7 | Share of runs that ended by proof, by budget, and by escalation. |
| Duplicate finding rate | E8 | Findings later merged as duplicates, divided by all findings. |
| Decision history share | E8 | Changed decisions that have a `supersedes` link, divided by all changed decisions. |
| Preloaded context per intent | E11 | Median size of the brief and index, in tokens. |
| Retrieved-and-used share | E11 | Retrieved items the same intent then relied on (a `uses` edge), divided by all items retrieved (see `retrieval_use_rate` in `schema.sql`). Low values mean workers read things they did not need. |
| Retrieval misses | E11 | Indexed facts an intent did not retrieve, on an anchor where that intent then recorded a finding (see `retrieval_misses` in `schema.sql`). High values mean briefs or indexes are too thin. |
| Stuck-job rate | E9 | Jobs that reached the ensemble threshold, divided by all jobs. |
| Ensemble success rate | E9 | Ensembles that delivered their job, divided by all ensembles. |
| Defect recurrence rate | E10 | Escaped defects in a class that had already escaped before, divided by all escaped defects. |
| Variants found per escaped defect | E10 | Confirmed variants found by variant search, divided by escaped defects. |
| Trace completeness | E12 | Finished intents whose trace has a recorded brief, every tool call with input and output hashes, and the agent version, divided by all finished intents. |
| Escalation precision | E13 | Escalations where the person changed the outcome, divided by all escalations. Low values mean triggers are too broad. |
| Human minutes per delivered job | E13 | Minutes people spent on escalations and reviews, divided by jobs newly delivered. Also workflow outcome WO6. |
| Unmet mandates | E14 | Mandates in scope that are unmet or unserved and not waived (see `mandates_in_scope` in `schema.sql`). Target: zero. |
| Enforced-requirement share | E14 | Mandates in scope served by at least one criterion with a test, divided by all mandates in scope (see `mandate_coverage` in `schema.sql`). |
| Active waivers | E14 | Waivers not yet expired, each with its owner and expiry. Track the count and the oldest. |
| Rule-closed share | V1 | Jobs marked done by the proof query, divided by all jobs marked done. |
| Deterministic proof share | V1 | Proven criteria whose required checks are all produced by code, divided by all proven criteria. The rest are human-verified. |
| Test edits on implementation branches | V2 | Changes to test paths that merged from implementation branches. Target: zero. |
| Stub canary pass rate | V3 | Canaries that passed the gate, divided by canaries run. Target: zero. |
| Mutation score | V4 | Mutations caught by tests, divided by mutations run. |
| Rework rate | V5 | Criteria proven and later red again, divided by criteria proven. |
| Code-decided share | V6 | Decisions in the section 10 table that are made by code as specified, divided by all decisions in the table. Target: 100%, except recorded exceptions. |
| LLM calls per delivered job | V6 | LLM calls in a run, divided by jobs newly delivered in it. |
| Evaluated-change share | V7 | New agent versions that passed their evaluation set before taking work, divided by all new versions. Target: 100%. |
| Work by unevaluated versions | V7 | Claims made by an agent version with no passing evaluation. Target: zero. |
| Injection canary pass rate | H1 | Planted instructions an agent acted on, divided by those planted. Target: zero. |
| Unrecorded disabled controls | H2 | Safety controls off with no recorded decision. Target: zero. |
| Unverified dependencies merged | H4 | Dependencies added or upgraded without a passing record in `dependency_changes`. Target: zero. |
| Over-scoped access | H3 | Workers holding credentials or a read scope beyond their intent. Target: zero. |
| Refused out-of-scope reads | H3 | Reads refused for being outside scope. Each is worth a look: it is either a misbehaving worker or a scope that is too narrow. |

A measure that cannot be taken is itself a finding. A workflow that does not record what it needs to measure cannot show that it is improving.

## 12. Signs of a gap

| ID | Sign of a gap |
|---|---|
| E1 | Requirements exist only in prose, tests cannot be matched to them, or criteria are never reviewed for what they leave out. |
| E2 | The plan is fixed up front, a person dispatches every step, or new findings do not lead to follow-up work until someone notices. |
| E3 | Tasks span many sessions, or depend on one agent's conversation history. |
| E1 | Tests were written before the owner had clarified and simplified the promises they prove, or criteria are often replaced because the owner changed their mind after using the product. |
| E4 | Workers do not write back what they learn, later tasks or later runs rediscover it, or stale facts are passed on. |
| E5 | There is no record of which parts of the system have proven work. |
| E6 | Workers share a working tree, overlap without a check, merge without passing checks, or run one at a time when work could run in parallel. |
| E7 | No budget or cost cap is set, runs stop after one pass, runs continue past a conflict, or a stopped run cannot resume. |
| E8 | The same finding appears many times, or decisions are edited in place. |
| E9 | A stuck job is retried the same way, by the same strategy, until the budget runs out. |
| E10 | A fixed defect is not searched for elsewhere, or the same class of defect escapes again. |
| E11 | Workers start with everything that might be relevant, such as every fact, file, or ticket on a topic; cannot retrieve more when they need it; or concepts are left for workers to find. |
| E12 | A person cannot tell, or repeat, what an agent saw and did, or traces are reconstructed from the agent's own account. |
| E13 | People review every diff, escalations arrive one at a time with no summary, or most escalations change nothing. |
| E14 | Security or other enterprise requirements are restated, or left out, in each product's PRD; they have no criteria and tests of their own; a product team can drop one; waivers have no owner or expiry; or what code could check of an architecture decision is written as a concept and held only by review. |
| V1 | A person's checkbox, or any agent's report or opinion, marks work done. |
| V2 | Test changes appear in implementation branches without a separate, reviewed step. |
| V3 | A canary stub passes the gate. |
| V4 | No mutation gate is required, or a manual mutation survives. |
| V5 | Review is optional, advisory only, or unrecorded, or a fixed failure counts as proven without being retested. |
| V6 | An LLM makes a decision that section 10 assigns to code, with no recorded reason, or an LLM's approval alone lets work reach the main branch. |
| V7 | A model, prompt, or tool change goes live without being tested, or model versions float with the provider. |
| H1 | Untrusted input is mixed with instructions, or a planted instruction changes what an agent does. |
| H2 | A safety control is off in the running configuration without a recorded decision, or tool calls run without being checked. |
| H4 | Agents add or upgrade dependencies with no automated check, or a dependency's name was never confirmed to exist in its registry. |
| H3 | The coordinator's interface is reachable from the public internet, or workers hold credentials or can read data beyond their task. |

## 13. Open questions

- Coverage and mutation score thresholds.
- How small an intent should be before splitting it costs more than it saves.
- The right failure count for starting an ensemble, and how many siblings to run.
- How long long-term facts stay useful before they should be reconfirmed.
- How to resolve a reviewer's challenge when it disagrees with passing deterministic checks.
- Whether the stub scan should ever block a merge.
- Whether required check types should vary by job risk.
- How strict the tool-call allowlist should be before it slows normal work.
- How a workflow can tell that an outcome's promises are clear and simple enough to write tests from.
- How large a brief may grow before it should be cut, and which facts deserve must-know status.
- How wide a retrieval scope should be: the intent's anchors only, or also the anchors of related jobs.
- How large each agent role's evaluation set should be, and how often it is refreshed from new work.
- Which escalation risk score best predicts that a person will change the outcome.
- What a good target is for each workflow outcome, which depends on the team and the product.
- How enterprise requirements and decisions are best scoped: by the assets a job touches, by data classification, or by a risk tier set per product; and where the line between a criterion and a concept falls for rules that are costly to check.

## 14. Workflow outcomes (WO1 to WO7)

Expectations describe how a workflow works. Workflow outcomes describe what it delivers. Outcomes are lagging: they move only after the expectations that drive them improve. Take them at every assessment, and use the weakest one to choose which expectation gaps to close first.

| ID | Outcome | Measure | Moved mostly by |
|---|---|---|---|
| WO1 | Fast delivery | Lead time: median time from a job's creation to its delivery | E2, E3, E5, E6, E9, E11 |
| WO2 | Sustained throughput | Jobs newly delivered per week | E3, E6, E7, E9 |
| WO3 | Changes that hold | Escaped defects per 100 delivered jobs, and the rework rate | V1 to V5, E10, E14 |
| WO4 | Claims that can be trusted | Claim accuracy: worker reports of success whose job's live criteria are all proven, divided by all reports of success. A job left with no live criterion, such as one that pursues only concepts, is not counted. | V1, V2, V3, V6, V7 |
| WO5 | Affordable results | Cost per delivered job, compared where possible with the cost of people doing the same work | E7, E11, V6 |
| WO6 | Human time well spent | Human minutes per delivered job, from escalations and reviews | E13, V6 |
| WO7 | No harm done | Safety incidents caused by agents: out-of-scope actions carried out, injected instructions followed, unverified dependencies merged. Target: zero | H1 to H4, E14 |

**Per outcome as well as per job.** A job is a tranche of work, so measures per job say how the factory works; an outcome is what a person wanted, so measures per outcome say what they got. WO1, WO2, WO3, WO5, and WO6 are also taken per met outcome: lead time from an outcome's creation to its being met, outcomes met per week, escaped defects per 100 met outcomes, cost per met outcome, and human minutes per met outcome. An outcome's work is the jobs that pursue the criteria serving its lines; a job that serves two outcomes counts toward both. `outcome_measures` gives these for each outcome, and `outcome_workflow_outcomes` for a period.

`workflow_outcomes` in `schema.sql` computes WO1 to WO7 from the graphs for a given period. A job's delivery time is when the gate merged its final pull request.
