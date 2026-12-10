# Software Factory Specification

Status: Draft

## 1. Roles

| Role | Responsibility | ARTEX analogue |
|---|---|---|
| Product owner agent | Turns desired outcomes into jobs, personas, and acceptance criteria in the PRD graph | Goals agent |
| Testing agent | Writes locked tests from the PRD and runs them against evidence | Proof layer (prove_goal, retester) |
| Coordinator | Reads the frontier, ranks work, dispatches intents, enforces budgets and escalation | Planner |
| Implementation worker | Claims one intent, works on its own branch, writes results back | Worker |
| Reviewer agent | Argues that a proof is hollow and records challenges | Retester (adversarial) |
| Human | Owns architectural decisions, resolves escalations | Operator |

Workers are short-lived and stateless. All memory lives in the graphs.

## 2. Graphs

Three graphs share one node and edge store, distinguished by a `graph` column.

- **PRD graph:** `persona`, `job`, `outcome`. A job has acceptance criteria in its payload.
- **ADR graph:** `decision`, `constraint`. Constraints are attached to jobs or intents and must be respected by workers.
- **Exploration graph:** `intent`, `fact`, `finding`, `hint`, `test`, `digest`. Records what was attempted, what was learned, and what proved or disproved a job.

Edge kinds: `spawns`, `derived_from`, `yields`, `proves`, `constrains`, `requires`, `verifies`, `challenges`, `supersedes`.

Anchors link intents, facts, and findings to the assets they touch (module, file, service, or route).

## 3. Coordinator loop

1. Read the frontier: jobs whose required checks are missing or failing and that have no live claim.
2. Rank by `requires` dependency order, then priority, then persona impact.
3. For the top candidate, skip it if its anchors overlap a live claim (see section 4).
4. Turn it into one intent. Attach the relevant ADR constraints.
5. Dispatch to an available worker, which claims the intent with a lease.
6. On write-back, the testing agent and reviewer run the checks. Each write wakes the coordinator.

**Stop conditions**

- Done: every required job is proven (section 6).
- Budget: token, turn, or deadline cap reached.
- Escalate to a human: constraint conflict, an ADR that needs revisiting, a suspect test, or repeated failure on the same job.

## 4. Branch isolation

1. One branch per worker, created from current main when the claim is made. The claim records the branch name.
2. An intent merges only when its linked checks pass on its branch.
3. A failed merge reopens the intent, and the failure is written as a finding.
4. The coordinator does not dispatch an intent whose anchors overlap a live claim.
5. A dependent intent waits until its `requires` prerequisite has merged.
6. A merge conflict returns the intent to the frontier with the conflict recorded. The coordinator re-dispatches it against updated main.

## 5. Test independence and verification

Tests are written from the PRD before implementation starts. The merge gate rejects any implementation branch that modifies test files, fixtures, or verification config. Tests change only through a testing-agent intent with its own claim.

Required checks for each job:

1. **Behavioral test.** At least one integration or end-to-end test against real dependencies. Mocks are allowed only at true external boundaries.
2. **Mutation testing (required gate).** The gate mutates anchored code (flip conditions, remove branches, return defaults). The job's tests must fail under those mutations.
3. **Skeptical review (required gate).** The reviewer receives the PRD criteria, the diff, and the evidence, and tries to show the proof is hollow. Its verdict is written as a `challenges` edge. An open challenge blocks the proof.
4. **Coverage on anchors (advisory).** Line and branch coverage threshold for the touched files, not the whole repo.
5. **Stub scan (advisory).** Flags empty bodies, hardcoded returns, and not-implemented markers. A heuristic and easy to game, so it is an early warning only.

Each evidence row records its `check_type`: `unit`, `integration`, `e2e`, `mutation`, `stub_scan`, `coverage`, or `review`.

## 6. Proof

A job is proven when, for each required check type, the latest evidence passes and no `challenges` edge on the job is unresolved. The product is complete when every required job is proven. Completion is a query over the graph.

## 7. Budgets and escalation

Each run has token, turn, and deadline caps tracked in the `budgets` table. Reaching a cap stops the run with its frontier intact, so it can resume later.

## 8. Gap-check checklist for another factory

Use these as pass/fail questions. Each failed question names a specific place to improve.

| # | Question | Failure signal |
|---|---|---|
| G1 | Are outcomes stored as traceable nodes linked to tests? | Requirements exist only in chat or docs |
| G2 | Can implementation edit tests or verification config? | Test diffs appear in implementation branches |
| G3 | Is the done rule a query over evidence? | A person marks work complete |
| G4 | Does a hollow stub fail the gate? | Stub passes the proof |
| G5 | Does mutation testing run as a required gate? | No mutation step, or survivors are ignored |
| G6 | Is there an adversarial reviewer with recorded verdicts? | Review is optional or unrecorded |
| G7 | Is parallel work isolated by branch and anchor? | Workers share a working tree or overlap silently |
| G8 | Are escalation triggers explicit and bounded? | The run continues past a conflict or budget |
| G9 | Are decisions superseded, not overwritten? | Old decisions disappear from history |

## 9. Open questions

- Thresholds for coverage and mutation survival rate.
- How the reviewer's verdict is resolved when it disagrees with passing checks.
- Whether the stub scan should ever become a blocking gate.
