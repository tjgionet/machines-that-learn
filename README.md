# Software Development Factory: Expectations for Success

This repository describes the expectations a software development factory must meet to produce verified, working software with AI agents. It is a design specification, not a running implementation.

The expectations come from adversarial approaches that have been tested in practice, mainly:

- **Planner, worker, and proof loops** in agentic penetration testing systems such as ARTEX, where a planner decides what to attempt next, short-lived workers execute one unit of work, and a goal closes only when linked evidence proves it.
- **Mutation testing**, which checks whether tests actually detect changes in behavior rather than merely executing code.
- **Independent adversarial review**, where a reviewer's only job is to argue that a result is hollow, similar to the retester role in red-team tooling.
- **Branch isolation and merge gates**, which keep parallel work from colliding and block merges that fail verification.

The specific arrangement here, with a product owner agent, testing agent, implementation workers, a coordinator, and PRD, ADR, and exploration graphs, is a synthesis of these ideas applied to building software. The individual practices have track records. The combined arrangement has not been validated as a single standard. Treat it as a set of expectations to test against your own results.

## Core expectations

1. **Outcomes are defined before code.** A product owner process turns desired outcomes into jobs, personas, and acceptance criteria stored in a PRD graph.
2. **Tests come before implementation and are locked.** A testing agent writes tests from the PRD. Implementation branches may not modify tests, fixtures, or verification config.
3. **Completion is a query, not an opinion.** A job is proven only when linked evidence passes, and the product is complete when every required job is proven.
4. **Proof must survive adversarial checks.** Behavioral tests against real dependencies, mutation testing, coverage on touched code, and a skeptical reviewer must all pass. A green test run alone is not sufficient.
5. **Work is isolated.** Each worker uses its own branch. Intents with overlapping anchors (modules, files, or routes) are not dispatched at the same time.
6. **Merges are gated.** Work merges only when its linked checks pass. Conflicts return to the frontier as recorded findings.
7. **A coordinator decides what happens next.** It reads the frontier of unproven jobs, dispatches one intent at a time to each available worker, and respects budgets.
8. **Humans decide what is theirs to decide.** Escalation happens for constraint conflicts, suspect tests, repeated failures, and changes to architectural decisions.
9. **Decisions are recorded and superseded, not erased.** ADRs and PRD items are versioned, so the audit trail explains why the system behaves as it does.

## Using this to evaluate or improve another factory

The nine expectations above can serve as a benchmark. For any existing software factory, ask:

1. **Is the spec defined before code?** Where do outcomes live, and can each one be traced to a test?
2. **Can implementation change its own tests?** If yes, the proof is not independent.
3. **Is completion a query?** Can you point to the rule that marks a job done, or does a person decide?
4. **Would a stub pass?** Run a deliberately hollow implementation through the proof gate. If it passes, the gate is too weak.
5. **Are mutations checked?** Does the gate break the code on purpose and confirm the tests catch it?
6. **Is there an adversarial reviewer with a mandate to find hollow proof?** Who is that reviewer, and what happens when it objects?
7. **Can parallel work collide?** Is there isolation by branch, and a check on overlapping files or routes?
8. **Who decides what?** Are escalation rules explicit, and do they stop the run instead of guessing?
9. **Is history kept?** When a decision changes, is the old one superseded or deleted?

A factory that cannot answer several of these is a candidate for the practices here. Contributions that report results from applying this checklist to a real factory are the most useful kind of feedback.

## Scope and safety

This repository is design-level. It describes how agents should be coordinated and verified, not how to attack anything. The adversarial tools referenced here, such as ARTEX, have been used by threat actors against exposed systems. Keep any contribution at the level of architecture and verification, and do not add operational attack instructions.

## Contents

- `SPEC.md`: the full specification for the graphs, coordinator, branch isolation, and verification gates.
- `schema.sql`: a Postgres schema for nodes, edges, anchors, claims, evidence, and budgets, plus the frontier and dispatch queries.
- `AUDIT.md`: a runnable instruction set for an agent that audits an existing AI software factory against the nine expectations, with authorization and sandbox rules.
- `REPORT_TEMPLATE.md`: the report format an audit produces, including the canary and mutation logs.

## Status

Draft. Expect the schema and thresholds to change as they meet real workloads. Known weak points include static stub scanning, which is only a heuristic, and reviewer agents, which can be wrong in either direction.
