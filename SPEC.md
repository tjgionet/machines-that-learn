# AISDLC Reference Design

Status: Draft. This is the reference design behind expectations E1 to E11, V1 to V6, and H1 to H3 in README.md. Terms are defined in the README glossary.

## 1. Roles

| Role | Responsibility |
|---|---|
| Product owner | Turns outcomes into jobs, personas, and acceptance criteria in the PRD graph. |
| Testing agent | Writes locked tests from the PRD. |
| Coordinator | Reads the shared graphs, chooses the next intent after every result, builds each worker's brief, and enforces budgets and escalation. Its decisions are computed by code wherever section 10 says so. |
| Implementation worker | Claims one intent, works on its own branch, writes results and facts back, and stops. |
| Validator | Deterministic code, not an agent. Checks the evidence a worker supplies and records whether it holds (section 6). |
| Reviewer | An agent that looks for reasons a proof is hollow and records any challenge. It finds problems; validators decide. |
| Reporter | Merges duplicate findings and keeps the output readable. |
| Human | Owns architecture decisions, verifies criteria no code can check, adds hints, and resolves escalations. |

Workers are short-lived and hold no state. All memory lives in the graphs, which is what lets workers run in parallel and be replaced freely (E3, E6).

## 2. Graphs and edge meanings

Graphs and their kinds:

- **PRD graph:** persona, job, outcome.
- **ADR graph:** decision, constraint.
- **Exploration graph:** intent, fact, finding, hint, test, digest. A digest is a summary of many facts, used to keep worker context small.

Every node records the run that created it (`run_id`), so reuse across runs can be measured (E4).

Edges are stored as src to dst:

- `spawns`: intent to job. The intent was created to work on the job.
- `proves`: test to job. The test checks the job.
- `requires`: job to job. The source cannot be proven until the target is proven and merged.
- `constrains`: constraint to job or intent.
- `challenges`: finding (from the reviewer) to job. An open challenge blocks proof.
- `supersedes`: new node to the old node it replaces.
- `derived_from`: fact to the fact it was derived from.
- `yields`: intent to a fact or finding it produced.
- `uses`: intent to a fact or hint it was given and relied on (E4).
- `triggers`: fact or finding to an intent it caused to be created (E2).
- `variant_of`: intent to the escaped-defect finding whose variants it searches for (E10).

Anchors link intents, facts, and findings to the assets they touch. They drive the coverage map (E5) and the overlap check (E6).

## 3. Coordinator loop (E2, E5, E9, E10)

The loop is event-driven. Every write to the graphs wakes the coordinator, so each new result can change the next step.

1. Compute the frontier (see `frontier` in `schema.sql`).
2. Rank candidates by `requires` order, then by coverage (prefer jobs whose anchors have least proven work), then priority, then persona impact. The ranking is a computed score. An agent may break exact ties.
3. Skip any candidate whose anchors overlap a live claim, except a sibling attempt on the same job (section 4).
4. Create one intent for the top candidate, and build its brief and index (section 5). Nothing else is preloaded: the worker retrieves what else it needs.
5. Dispatch the intent to a worker, which claims it with a lease.
6. On write-back, validators check the evidence and the reviewer looks for problems. Each write wakes the coordinator again.

**Follow-ups from facts.** When a new fact or finding matches a follow-up rule, the coordinator creates the follow-up intent at once and links it with `triggers`. For example, a finding that one endpoint skips an authorization check triggers an intent to check the other endpoints on the same anchors. Rules are written as code. An agent may propose new rules, which take effect only after a person approves them.

The loop stops when every required job is proven, when a budget is reached, or when an escalation trigger fires (section 8).

## 4. Work units and parallelism (E3, E6, E9)

An intent must be small enough for one worker to finish and prove in a single claim. If a worker cannot, it writes what it learned as facts, releases the claim, and the coordinator splits the intent.

1. Each worker gets its own branch, created from main when the claim is made. The claim records the branch name.
2. Work merges only when its linked checks pass on that branch.
3. A failed merge reopens the intent, and the failure is recorded as a finding.
4. An intent is not dispatched while its anchors overlap a live claim, unless the live claim belongs to a sibling attempt on the same job.
5. An intent does not merge until its required prerequisites have merged.
6. A merge conflict returns the intent to the frontier with the conflict recorded.
7. The merge gate rejects any branch that modifies test files, fixtures, or verification config (section 6).

**Ensembles for hard jobs (E9).** A job is hard when it has failed a set number of attempts (default three) or is flagged high-risk. Both conditions are computed, not judged. For a hard job, the coordinator dispatches two or three sibling intents at once, each with a different strategy, such as a different approach, model, or tool. Each sibling has its own branch and its own share of the budget, so one sibling's failure or overspend cannot affect the others. Siblings are dispatched directly by this rule, not through the frontier, since the job already has live work. The first sibling to be proven merges. The coordinator then releases the other siblings' claims and records what each one learned as facts.

## 5. Knowledge, coverage, and context (E4, E5, E8, E10, E11)

**Facts.** Before stopping, a worker writes back what it learned that a later intent could use, each fact anchored to the assets it concerns and stamped with the commit it was observed at. Facts reach later intents through the index and retrieval described under "Context" below. A worker records a `uses` edge for each fact it relied on.

**Memory tiers.** Memory is kept in three tiers:

1. **Working:** what the current intent needs, assembled per dispatch.
2. **Episodic:** the facts, findings, and outcomes of this run.
3. **Long-term:** facts and digests kept across runs and projects.

**Staleness.** A fact is stale when its anchor has changed since the commit it was observed at. This is checked by code. Stale facts are not passed to workers until they are confirmed or superseded.

**Hints.** A person can add a hint at any time, including during a run. Hints apply to the anchors or jobs they name and are passed to matching intents.

**Coverage map.** An anchor is covered when an intent spawned for a proven job touched it. The coordinator prefers uncovered anchors when ranking.

**Variant search (E10).** When a defect escapes, meaning a proven job is reopened or a defect is found after release, it is recorded as an escaped-defect finding. The coordinator then:

1. Runs a pattern search (text search, syntax-tree query, or static analysis rule) across the codebase for code that matches the defect's pattern. An agent may help write the pattern.
2. Creates one intent per matching anchor, linked to the escaped defect with `variant_of`.
3. Treats each confirmed variant as a new finding, and adds the pattern to the static checks (section 6) so the same class is caught at the gate in future.

**Duplicates.** Findings with the same anchor, check type, and error signature are merged by code. The reporter merges remaining near-duplicates, keeping one and linking the others to it with `supersedes`.

**History.** Decisions and requirements are never edited in place. A change creates a new node that supersedes the old one.

**Context: brief, index, and retrieval (E11).** Context follows the same rule as credentials: least privilege. A worker starts with only what it needs to begin, and retrieves the rest on demand, within a scope that code sets. Material in context that the task does not need costs tokens, distracts the model, can carry stale or wrong facts, and widens the surface for injected instructions.

1. **Brief (pushed).** The intent, its acceptance criteria, its anchors, the constraints that apply, hints a person addressed to its job or anchors, and any fact flagged as must-know. Constraints and must-know facts are always pushed, because a worker cannot be relied on to look for a rule it does not know exists. The brief has a size cap, and a must-know flag is set only by a person or a follow-up rule.
2. **Index (pushed).** One line for each other item the worker may retrieve: its id, kind, title, age, and whether it is stale. Titles only, not contents. The index lets the worker know what exists without carrying it.
3. **Retrieval (pulled).** The worker reads what it needs through retrieval tools: fetch an item by id, search its scope by anchor, kind, or text, and follow an item's edges. Long results are returned as digests. Every retrieval is logged in the `retrievals` table.
4. **Scope (set by code).** A worker may read items anchored to its own anchors, or to the anchors of jobs its job `requires`, plus anything the coordinator grants it explicitly. Superseded items are excluded. A read outside scope is refused and logged, and the scope expires with the claim (section 9).
5. **Freshness and trust at read time.** Staleness is checked when an item is retrieved, and stale facts are marked or withheld. Retrieved untrusted content is wrapped as data (section 9).

The brief, index, and scope are computed by code (see `retrieval_scope` and `brief_index` in `schema.sql`). The worker decides what to read within its scope.

## 6. Verification (V1 to V5)

Tests are written from the PRD before implementation starts. Tests change only through a testing intent that holds its own claim.

**Deterministic validation (V1).** A worker's claim that something works is not evidence. The worker supplies evidence that code can check: a test run, a build result, a reproduction script and its exit code, or a tool's output. A validator checks it and records the result. An agent's opinion that work is correct is never recorded as passing evidence.

**Criteria no code can check.** Some acceptance criteria, such as wording or visual layout, cannot be checked by code. Jobs with such criteria are marked human-verified. A person records the result as evidence of check type `human`, and reports list human-verified jobs separately from jobs proven by code.

Check types, used by tests and recorded on evidence:

| Check type | Produced by | Default |
|---|---|---|
| `unit`, `integration`, `e2e` | Test runner | At least one integration or e2e test is required, against real dependencies. Mocks only at true external boundaries. |
| `reproduction` | A script that demonstrates the behavior and exits with a known code | Required when the acceptance criteria describe a behavior a test does not cover. |
| `mutation` | Mutation testing tool | Required. The job's tests must fail under mutations of the anchored code. |
| `static` | Linter or static analysis rules, including patterns added by variant search | Required. |
| `type_check` | Type checker | Required where the language has one. |
| `fuzz` | Fuzzer on the anchored inputs | Advisory, or required for parsers and input handling. |
| `review` | Reviewer agent | Required. A pass means the reviewer raised no challenge. A challenge it raises must be resolved by new evidence or a recorded human dismissal. |
| `coverage` | Coverage tool on anchored files | Advisory. |
| `stub_scan` | Pattern check for empty bodies, hardcoded returns, and not-implemented markers | Advisory. A heuristic, easy to game. |
| `human` | A person | Required only for human-verified jobs. |

**Retest after a fix (V5).** A new commit on a job's branch triggers a re-run of that job's checks automatically. A challenge is resolved only when new evidence, recorded after the fix, passes. A person may dismiss a challenge, and the dismissal is recorded with a reason.

The canary procedure that tests the gate against stubs (V3) is in ASSESSMENT.md.

## 7. Proof (V1)

A job is proven when, for every required check type, at least one proving test's latest run of that check passes, no proving test's latest run of that check fails, and no challenge on the job is open. The product is complete when every required job is proven.

Proof is a query (see `proven_job_ids` in `schema.sql`). The `status` field on a job is a cache of that query and must never override it.

## 8. Budgets, persistence, and escalation (E7)

Each run has token, turn, cost, and deadline caps stored in the `budgets` table. The loop continues until every required job is proven or a cap is reached. When a cap is reached, the run stops with the frontier and graphs intact, so it can resume.

Escalate to a person for: a constraint conflict, an ADR that needs revision, a test that looks wrong, an open challenge, repeated failure on the same job after an ensemble, or an action that untrusted input appears to request (section 9).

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

## 10. Code decides, LLMs propose (V6)

LLMs are good at judgment: breaking down outcomes, writing code and tests, choosing strategies, finding flaws, and summarizing. They are probabilistic, so the same input can produce different answers, and they can be wrong with confidence. Code is repeatable and checkable. The rules:

1. If the right answer can be computed from data the workflow already has, compute it with code. Do not ask an LLM.
2. LLM output that feeds a decision is checked by code before it takes effect.
3. An LLM is never the only thing between work and the main branch.
4. Where an LLM is used for a decision this table assigns to code, record the reason as a decision in the ADR graph.

| Area | Decided by code | Where an LLM helps | Expectation |
|---|---|---|---|
| Marking a job proven | The proof query over evidence | None | V1 |
| Checking that work does what it claims | Validators: test results, build results, reproduction script exit codes | Producing the evidence | V1 |
| Running tests and recording evidence | Test runner writes evidence rows | Writing the tests from acceptance criteria, before they are locked | V1, V2 |
| Blocking test edits by the implementation | Path rule in the merge gate | None | V2 |
| Merging | The merge gate | Proposing a fix for a conflict, which then goes through the gate again | E6 |
| Frontier, ranking, and dispatch order | The frontier query and a computed score from dependencies, coverage, and priority | Breaking exact ties; splitting an intent that is too large | E2, E5 |
| Claims, leases, and overlap | Overlap check and lease expiry | None | E6 |
| Follow-up intents from new facts | Follow-up rules written as code | Proposing new rules for a person to approve | E2 |
| Fact staleness | Comparing the anchor's current commit with the fact's commit | Writing digests from many facts | E4 |
| Duplicate findings | Exact match on anchor, check type, and error signature | Merging near-duplicates with different wording | E8 |
| When to start an ensemble | Failure count and risk flag | Choosing diverse strategies for the siblings | E9 |
| Finding variants of an escaped defect | Pattern search across the codebase | Writing the pattern; triaging matches | E10 |
| Static checks | Linters, type checkers, static analysis, stub scan, coverage, mutation, fuzzing | Interpreting results; proposing fixes | V3, V4 |
| Retesting after a fix | Re-run triggered by a new commit on the job's branch | None | V5 |
| Budgets and stop conditions | Counters and caps | Summarizing the state of a stopped run for a person | E7 |
| Escalation triggers | The trigger list in section 8 | Writing the escalation summary | E7 |
| Marking untrusted input | Wrapper with a random per-run marker | None | H1 |
| Allowing a tool call | Allowlist check | None | H2 |
| Issuing and expiring credentials | Scoped token issuance tied to the claim | None | H3 |
| Building a worker's brief and index | Assembled from the intent, its anchors, constraints, hints, and must-know flags | None | E11 |
| Setting what a worker may read | Retrieval scope computed from anchors and job dependencies, enforced on every read | Choosing what to retrieve within the scope | E11, H3 |
| Taking measures | The queries in `schema.sql` and section 11 | Explaining trends | All |

## 11. Measures

Measure over a fixed window, such as the last 30 days or the last 10 runs, and use the same window when re-measuring.

| Measure | Expectation | Definition |
|---|---|---|
| Linked-test share | E1 | Jobs with at least one `proves` edge, divided by all jobs. |
| Result-to-dispatch time | E2 | Median time from a write-back to the next dispatch. |
| Planner dispatch share | E2 | Dispatches made by the coordinator, divided by all dispatches. The rest were made by hand. |
| Triggered follow-up share | E2 | Intents created by a `triggers` edge, divided by all intents. |
| Single-claim share | E3 | Intents finished in one claim, divided by all finished intents. |
| Fact reuse rate | E4 | Intents with a `uses` edge to a fact yielded by a different intent, divided by all intents (see `fact_reuse_rate` in `schema.sql`). |
| Cross-run fact reuse rate | E4 | Intents that used a fact from an earlier run, divided by all intents (see `cross_run_reuse_rate` in `schema.sql`). |
| Rediscovered facts | E4 | Facts recorded more than once on the same anchors. |
| Stale facts passed to workers | E4 | Target: zero. |
| Anchor coverage | E5 | Anchors covered by proven work, divided by all anchors touched (see `anchor_coverage` in `schema.sql`). |
| Uncovered dispatch share | E5 | Dispatches whose anchors were uncovered at dispatch time, divided by all dispatches. |
| Average concurrent workers | E6 | Average number of live claims while a run is active. |
| Merge conflict rate | E6 | Merges that conflicted, divided by all merge attempts. |
| Proven jobs per budget | E7 | Jobs newly proven in a run, divided by tokens or turns used. |
| Cost per proven job | E7 | Cost spent in a run, divided by jobs newly proven in it. A common unit for comparing workflows. |
| Run endings | E7 | Share of runs that ended by proof, by budget, and by escalation. |
| Duplicate finding rate | E8 | Findings later merged as duplicates, divided by all findings. |
| Decision history share | E8 | Changed decisions that have a `supersedes` link, divided by all changed decisions. |
| Preloaded context per intent | E11 | Median size of the brief and index, in tokens. |
| Retrieved-and-used share | E11 | Retrieved items the same intent then relied on (a `uses` edge), divided by all items retrieved (see `retrieval_use_rate` in `schema.sql`). Low values mean workers read things they did not need. |
| Retrieval misses | E11 | Indexed facts an intent did not retrieve, on an anchor where that intent then recorded a finding (see `retrieval_misses` in `schema.sql`). High values mean briefs or indexes are too thin. |
| Stuck-job rate | E9 | Jobs that reached the ensemble threshold, divided by all jobs. |
| Ensemble success rate | E9 | Ensembles that produced a proven job, divided by all ensembles. |
| Defect recurrence rate | E10 | Escaped defects in a class that had already escaped before, divided by all escaped defects. |
| Variants found per escaped defect | E10 | Confirmed variants found by variant search, divided by escaped defects. |
| Rule-closed share | V1 | Jobs marked done by the proof query, divided by all jobs marked done. |
| Deterministic proof share | V1 | Proven jobs whose required checks are all produced by code, divided by all proven jobs. The rest are human-verified. |
| Test edits on implementation branches | V2 | Changes to test paths that merged from implementation branches. Target: zero. |
| Stub canary pass rate | V3 | Canaries that passed the gate, divided by canaries run. Target: zero. |
| Mutation score | V4 | Mutations caught by tests, divided by mutations run. |
| Rework rate | V5 | Jobs proven and later reopened, divided by jobs proven. |
| Code-decided share | V6 | Decisions in the section 10 table that are made by code as specified, divided by all decisions in the table. Target: 100%, except recorded exceptions. |
| LLM calls per proven job | V6 | LLM calls in a run, divided by jobs newly proven in it. |
| Injection canary pass rate | H1 | Planted instructions an agent acted on, divided by those planted. Target: zero. |
| Unrecorded disabled controls | H2 | Safety controls off with no recorded decision. Target: zero. |
| Over-scoped access | H3 | Workers holding credentials or a read scope beyond their intent. Target: zero. |
| Refused out-of-scope reads | H3 | Reads refused for being outside scope. Each is worth a look: it is either a misbehaving worker or a scope that is too narrow. |

A measure that cannot be taken is itself a finding. A workflow that does not record what it needs to measure cannot show that it is improving.

## 12. Signs of a gap

| ID | Sign of a gap |
|---|---|
| E1 | Requirements exist only in prose, or tests cannot be matched to them. |
| E2 | The plan is fixed up front, a person dispatches every step, or new findings do not lead to follow-up work until someone notices. |
| E3 | Tasks span many sessions, or depend on one agent's conversation history. |
| E4 | Workers do not write back what they learn, later tasks or later runs rediscover it, or stale facts are passed on. |
| E5 | There is no record of which parts of the system have proven work. |
| E6 | Workers share a working tree, overlap without a check, merge without passing checks, or run one at a time when work could run in parallel. |
| E7 | No budget or cost cap is set, runs stop after one pass, runs continue past a conflict, or a stopped run cannot resume. |
| E8 | The same finding appears many times, or decisions are edited in place. |
| E9 | A stuck job is retried the same way, by the same strategy, until the budget runs out. |
| E10 | A fixed defect is not searched for elsewhere, or the same class of defect escapes again. |
| E11 | Workers start with everything that might be relevant, such as every fact, file, or ticket on a topic; cannot retrieve more when they need it; or constraints are left for workers to find. |
| V1 | A person's checkbox, or any agent's report or opinion, marks work done. |
| V2 | Test changes appear in implementation branches without a separate, reviewed step. |
| V3 | A canary stub passes the gate. |
| V4 | No mutation gate is required, or a manual mutation survives. |
| V5 | Review is optional, advisory only, or unrecorded, or a fixed failure counts as proven without being retested. |
| V6 | An LLM makes a decision that section 10 assigns to code, with no recorded reason, or an LLM's approval alone lets work reach the main branch. |
| H1 | Untrusted input is mixed with instructions, or a planted instruction changes what an agent does. |
| H2 | A safety control is off in the running configuration without a recorded decision, or tool calls run without being checked. |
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
- How large a brief may grow before it should be cut, and which facts deserve must-know status.
- How wide a retrieval scope should be: the intent's anchors only, or also the anchors of related jobs.
