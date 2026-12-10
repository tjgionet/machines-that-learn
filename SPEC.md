# AISDLC Reference Design

Status: Draft. This is the reference design that expectations G1 to G12 in README.md describe. Terms are defined in the README glossary, and the threat model is in README.md.

## 1. Roles

| Role | Responsibility |
|---|---|
| Product owner | Turns outcomes into jobs, personas, and acceptance criteria in the PRD graph. |
| Testing agent | Writes locked tests from the PRD and records evidence. |
| Coordinator | Reads the frontier, ranks work, dispatches intents, enforces budgets and escalation. |
| Implementation worker | Claims one intent, works on its own branch, and writes results back. |
| Reviewer | Tries to show a proof is hollow, records any challenge, and confirms fixes are retested. |
| Human | Owns architecture decisions and resolves escalations. |

Workers are short-lived and hold no state. All memory lives in the graphs.

## 2. Graphs and edge meanings

Graphs and their kinds:

- **PRD graph:** persona, job, outcome.
- **ADR graph:** decision, constraint.
- **Exploration graph:** intent, fact, finding, hint, test, digest.

Edges are stored as src to dst:

- `spawns`: intent to job. The intent was created to work on the job.
- `proves`: test to job. The test checks the job.
- `requires`: job to job. The source cannot be proven until the target is proven and merged.
- `constrains`: constraint to job or intent.
- `challenges`: finding (from the reviewer) to job. An open challenge blocks proof.
- `supersedes`: new node to the old node it replaces.
- `derived_from`: fact to the fact it was derived from.
- `yields`: intent to a fact or finding it produced.

Anchors link intents, facts, and findings to the assets they touch.

## 3. Coordinator loop

1. Compute the frontier (see `schema.sql`).
2. Rank candidates by `requires` order, then priority, then persona impact.
3. Skip any candidate whose anchors overlap a live claim.
4. Create one intent for the top candidate and attach its constraints.
5. Dispatch the intent to a worker, which claims it with a lease.
6. On write-back, the testing agent and the reviewer run their checks. Each write wakes the coordinator.

The loop stops when every required job is proven, when a budget is reached, or when an escalation trigger fires.

Escalate to a human for: a constraint conflict, an ADR that needs revision, a test that looks wrong, an open challenge, or repeated failure on the same job.

## 4. Branch isolation and merge gates

1. Each worker gets its own branch, created from main when the claim is made. The claim records the branch name.
2. Work merges only when its linked checks pass on that branch.
3. A failed merge reopens the intent, and the failure is recorded as a finding.
4. An intent is not dispatched while its anchors overlap a live claim.
5. An intent does not merge until its required prerequisites have merged.
6. A merge conflict returns the intent to the frontier with the conflict recorded.
7. The merge gate rejects any branch that modifies test files, fixtures, or verification config (section 5).

## 5. Verification

Tests are written from the PRD before implementation starts. Tests change only through a testing intent that holds its own claim.

Required checks for each job, in the default configuration:

1. **Behavioral test (required).** At least one integration or end-to-end test against real dependencies. Mocks are allowed only at true external boundaries.
2. **Mutation testing (required).** The gate mutates the anchored code. The job's tests must fail under those mutations.
3. **Skeptical review (required).** The reviewer argues that the proof is hollow. Its objection is recorded as a challenge.
4. **Coverage on anchors (advisory).** A line and branch threshold for the touched files.
5. **Stub scan (advisory).** Flags empty bodies, hardcoded returns, and not-implemented markers. This is a heuristic and easy to game.

Each evidence row records its check type: unit, integration, e2e, mutation, stub_scan, coverage, or review.

The canary procedure that tests the gate against stubs (G4) is in AUDIT.md.

**Retest after a fix (G6).** When a check fails or a challenge is raised, the fix is proven by re-running the checks, not by closing the challenge. A challenge is resolved only when new evidence, recorded after the fix, passes. A person may also dismiss a challenge, and the dismissal is recorded with a reason.

**Untrusted input (G10).** Every piece of content an agent reads from outside the workflow is untrusted input: issue and ticket text, code comments, dependency files, documentation, web pages, and tool and test output.

1. Untrusted input is passed to agents in a marked block that tells the agent it is data, not instructions. Each block uses a marker the content cannot predict, such as a random value per run, so content cannot fake the end of its own block.
2. Agent instructions come only from the workflow's own configuration and from the coordinator.
3. An action that untrusted input appears to request, and that the intent did not ask for, is recorded as a finding and escalated.

## 6. Proof

A job is proven when, for every required check type, at least one proving test's latest run of that check passes, no proving test's latest run of that check fails, and no challenge on the job is open. The product is complete when every required job is proven.

Proof is a query (see `proven_job_ids` in `schema.sql`). The `status` field on a job is a cache of that query and must never override it.

## 7. Budgets, escalation, and controls

Each run has token, turn, and deadline caps stored in the `budgets` table. When a cap is reached, the run stops with the frontier intact, so it can resume later.

**Safety controls are on by default (G11).**

1. Every safety control ships enabled. Turning one off requires a recorded decision in the ADR graph, with a reason and an owner.
2. Every tool call is checked before it runs, against an allowlist for the intent's anchors and permissions. A call outside the allowlist is blocked and recorded as a finding.
3. Destructive or irreversible actions, such as deleting data, force-pushing, or changing permissions, need human approval.
4. Tool calls and their results are logged, so a run can be reconstructed.

**The control plane is protected (G12).**

1. The coordinator's interface is not reachable from the public internet. Access requires authentication.
2. Each worker receives credentials scoped to its intent and branch, and those credentials expire with its claim.
3. Secrets are not placed in agent prompts or in untrusted-input blocks.
4. Credentials that can merge to main, or change gates, are held only by the merge gate, never by a worker.

## 8. Failure signals for G1 to G12

| ID | Failure signal |
|---|---|
| G1 | Requirements exist only in prose, or tests cannot be matched to them. |
| G2 | Test diffs appear in implementation branches without a separate, reviewed step. |
| G3 | A person's checkbox or an agent's own report marks work done. |
| G4 | A canary stub passes the gate. |
| G5 | No mutation gate is required, or a manual mutation survives. |
| G6 | Review is optional, advisory only, or unrecorded, or a fixed failure counts as proven without being retested. |
| G7 | Workers share a working tree, overlap without a check, or merge without passing checks. |
| G8 | No budget is set, or the run continues past a conflict or repeated failure. |
| G9 | Decisions are edited in place with no history. |
| G10 | Untrusted input is mixed with instructions, or a planted instruction changes what an agent does. |
| G11 | A safety control is off in the running configuration without a recorded decision, or tool calls run without being checked. |
| G12 | The coordinator's interface is reachable from the public internet, or workers hold credentials broader than their task. |

## 9. Open questions

- Coverage and mutation survivor thresholds.
- How to resolve a reviewer's verdict when it disagrees with passing checks.
- Whether the stub scan should ever block a merge.
- Whether required check types should vary by job risk.
- How strict the tool-call allowlist should be before it slows normal work.
- Which untrusted-input sources, if any, can be safely promoted to trusted.
