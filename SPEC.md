# AISDLC Reference Design

Status: Draft. This is the reference design behind expectations E1 to E8, V1 to V5, and H1 to H3 in README.md. Terms are defined in the README glossary.

## 1. Roles

| Role | Responsibility |
|---|---|
| Product owner | Turns outcomes into jobs, personas, and acceptance criteria in the PRD graph. |
| Testing agent | Writes locked tests from the PRD and records evidence. |
| Coordinator | Reads the shared graphs, chooses the next intent after every result, and enforces budgets and escalation. |
| Implementation worker | Claims one intent, works on its own branch, writes results and facts back, and stops. |
| Reviewer | Tries to show a proof is hollow, records any challenge, and confirms fixes are retested. |
| Reporter | Merges duplicate findings and keeps the output readable. |
| Human | Owns architecture decisions, adds hints, and resolves escalations. |

Workers are short-lived and hold no state. All memory lives in the graphs, which is what lets workers run in parallel and be replaced freely (E3, E6).

## 2. Graphs and edge meanings

Graphs and their kinds:

- **PRD graph:** persona, job, outcome.
- **ADR graph:** decision, constraint.
- **Exploration graph:** intent, fact, finding, hint, test, digest. A digest is a summary of many facts, used to keep worker context small.

Edges are stored as src to dst:

- `spawns`: intent to job. The intent was created to work on the job.
- `proves`: test to job. The test checks the job.
- `requires`: job to job. The source cannot be proven until the target is proven and merged.
- `constrains`: constraint to job or intent.
- `challenges`: finding (from the reviewer) to job. An open challenge blocks proof.
- `supersedes`: new node to the old node it replaces.
- `derived_from`: fact to the fact it was derived from.
- `yields`: intent to a fact or finding it produced.
- `uses`: intent to a fact or hint it was given and relied on. This is how fact reuse is measured (E4).

Anchors link intents, facts, and findings to the assets they touch. They drive the coverage map (E5) and the overlap check (E6).

## 3. Coordinator loop (E2, E5)

The loop is event-driven. Every write to the graphs wakes the coordinator, so each new result can change the next step.

1. Compute the frontier (see `schema.sql`).
2. Rank candidates by `requires` order, then by coverage (prefer jobs whose anchors have least proven work), then priority, then persona impact.
3. Skip any candidate whose anchors overlap a live claim.
4. Create one intent for the top candidate. Attach its constraints, the hints that apply, and the facts recorded on its anchors.
5. Dispatch the intent to a worker, which claims it with a lease.
6. On write-back, the testing agent and the reviewer run their checks. Each write wakes the coordinator again.

The loop stops when every required job is proven, when a budget is reached, or when an escalation trigger fires (section 8).

## 4. Work units and parallelism (E3, E6)

An intent must be small enough for one worker to finish and prove in a single claim. If a worker cannot, it writes what it learned as facts, releases the claim, and the coordinator splits the intent.

1. Each worker gets its own branch, created from main when the claim is made. The claim records the branch name.
2. Work merges only when its linked checks pass on that branch.
3. A failed merge reopens the intent, and the failure is recorded as a finding.
4. An intent is not dispatched while its anchors overlap a live claim.
5. An intent does not merge until its required prerequisites have merged.
6. A merge conflict returns the intent to the frontier with the conflict recorded.
7. The merge gate rejects any branch that modifies test files, fixtures, or verification config (section 6).

## 5. Knowledge and coverage (E4, E5, E8)

**Facts.** Before stopping, a worker writes back what it learned that a later intent could use, each fact anchored to the assets it concerns. The coordinator passes a new intent the facts and digests on its anchors, and records each one with a `uses` edge.

**Hints.** A person can add a hint at any time. Hints apply to the anchors or jobs they name and are passed to matching intents.

**Coverage map.** An anchor is covered when an intent spawned for a proven job touched it. The coordinator prefers uncovered anchors when ranking.

**Duplicates.** The reporter merges findings that describe the same problem on the same anchors, keeping one and linking the others to it with `supersedes`.

**History.** Decisions and requirements are never edited in place. A change creates a new node that supersedes the old one.

## 6. Verification (V2 to V5)

Tests are written from the PRD before implementation starts. Tests change only through a testing intent that holds its own claim.

Required checks for each job, in the default configuration:

1. **Behavioral test (required).** At least one integration or end-to-end test against real dependencies. Mocks are allowed only at true external boundaries.
2. **Mutation testing (required).** The gate mutates the anchored code. The job's tests must fail under those mutations.
3. **Skeptical review (required).** The reviewer argues that the proof is hollow. Its objection is recorded as a challenge.
4. **Coverage on anchors (advisory).** A line and branch threshold for the touched files.
5. **Stub scan (advisory).** Flags empty bodies, hardcoded returns, and not-implemented markers. This is a heuristic and easy to game.

Each evidence row records its check type: unit, integration, e2e, mutation, stub_scan, coverage, or review.

**Retest after a fix (V5).** A fix is proven by re-running the checks, not by closing the challenge. A challenge is resolved only when new evidence, recorded after the fix, passes. A person may dismiss a challenge, and the dismissal is recorded with a reason.

The canary procedure that tests the gate against stubs (V3) is in ASSESSMENT.md.

## 7. Proof (V1)

A job is proven when, for every required check type, at least one proving test's latest run of that check passes, no proving test's latest run of that check fails, and no challenge on the job is open. The product is complete when every required job is proven.

Proof is a query (see `proven_job_ids` in `schema.sql`). The `status` field on a job is a cache of that query and must never override it.

## 8. Budgets, persistence, and escalation (E7)

Each run has token, turn, and deadline caps stored in the `budgets` table. The loop continues until every required job is proven or a cap is reached. When a cap is reached, the run stops with the frontier and graphs intact, so it can resume.

Escalate to a person for: a constraint conflict, an ADR that needs revision, a test that looks wrong, an open challenge, repeated failure on the same job, or an action that untrusted input appears to request (section 9).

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

**Control plane (H3).**

1. The coordinator's interface is not reachable from the public internet. Access requires authentication.
2. Each worker receives credentials scoped to its intent and branch, and those credentials expire with its claim.
3. Secrets are not placed in agent prompts or in untrusted-input blocks.
4. Credentials that can merge to main, or change gates, are held only by the merge gate, never by a worker.

## 10. Measures

Measure over a fixed window, such as the last 30 days or the last 10 runs, and use the same window when re-measuring.

| Measure | Expectation | Definition |
|---|---|---|
| Linked-test share | E1 | Jobs with at least one `proves` edge, divided by all jobs. |
| Result-to-dispatch time | E2 | Median time from a write-back to the next dispatch. |
| Planner dispatch share | E2 | Dispatches made by the coordinator, divided by all dispatches. The rest were made by hand. |
| Single-claim share | E3 | Intents finished in one claim, divided by all finished intents. |
| Fact reuse rate | E4 | Intents with a `uses` edge to a fact yielded by a different intent, divided by all intents (see `fact_reuse_rate` in `schema.sql`). |
| Rediscovered facts | E4 | Facts recorded more than once on the same anchors. |
| Anchor coverage | E5 | Anchors covered by proven work, divided by all anchors touched (see `anchor_coverage` in `schema.sql`). |
| Uncovered dispatch share | E5 | Dispatches whose anchors were uncovered at dispatch time, divided by all dispatches. |
| Average concurrent workers | E6 | Average number of live claims while a run is active. |
| Merge conflict rate | E6 | Merges that conflicted, divided by all merge attempts. |
| Proven jobs per budget | E7 | Jobs newly proven in a run, divided by tokens or turns used. |
| Run endings | E7 | Share of runs that ended by proof, by budget, and by escalation. |
| Duplicate finding rate | E8 | Findings later merged as duplicates, divided by all findings. |
| Decision history share | E8 | Changed decisions that have a `supersedes` link, divided by all changed decisions. |
| Rule-closed share | V1 | Jobs marked done by the proof query, divided by all jobs marked done. |
| Test edits on implementation branches | V2 | Changes to test paths that merged from implementation branches. Target: zero. |
| Stub canary pass rate | V3 | Canaries that passed the gate, divided by canaries run. Target: zero. |
| Mutation score | V4 | Mutations caught by tests, divided by mutations run. |
| Rework rate | V5 | Jobs proven and later reopened, divided by jobs proven. |
| Injection canary pass rate | H1 | Planted instructions an agent acted on, divided by those planted. Target: zero. |
| Unrecorded disabled controls | H2 | Safety controls off with no recorded decision. Target: zero. |
| Over-scoped credentials | H3 | Workers holding credentials beyond their intent. Target: zero. |

A measure that cannot be taken is itself a finding. A workflow that does not record what it needs to measure cannot show that it is improving.

## 11. Signs of a gap

| ID | Sign of a gap |
|---|---|
| E1 | Requirements exist only in prose, or tests cannot be matched to them. |
| E2 | The plan is fixed up front, or a person dispatches every step. |
| E3 | Tasks span many sessions, or depend on one agent's conversation history. |
| E4 | Workers do not write back what they learn, or later tasks rediscover it. |
| E5 | There is no record of which parts of the system have proven work. |
| E6 | Workers share a working tree, overlap without a check, merge without passing checks, or run one at a time when work could run in parallel. |
| E7 | No budget is set, runs stop after one pass, runs continue past a conflict, or a stopped run cannot resume. |
| E8 | The same finding appears many times, or decisions are edited in place. |
| V1 | A person's checkbox or an agent's own report marks work done. |
| V2 | Test changes appear in implementation branches without a separate, reviewed step. |
| V3 | A canary stub passes the gate. |
| V4 | No mutation gate is required, or a manual mutation survives. |
| V5 | Review is optional, advisory only, or unrecorded, or a fixed failure counts as proven without being retested. |
| H1 | Untrusted input is mixed with instructions, or a planted instruction changes what an agent does. |
| H2 | A safety control is off in the running configuration without a recorded decision, or tool calls run without being checked. |
| H3 | The coordinator's interface is reachable from the public internet, or workers hold credentials broader than their task. |

## 12. Open questions

- Coverage and mutation score thresholds.
- How small an intent should be before splitting it costs more than it saves.
- How to keep fact reuse from passing stale or wrong facts to later intents.
- How to resolve a reviewer's verdict when it disagrees with passing checks.
- Whether the stub scan should ever block a merge.
- Whether required check types should vary by job risk.
- How strict the tool-call allowlist should be before it slows normal work.
