# AISDLC Improvement Assessment Report

- **Workflow:** <name, repository, or system>
- **Workflow commit or version:** <SHA or version>
- **Assessed by:** <agent name, model, or person>
- **Requested by:** <owner>
- **Authorization:** <who gave it, date, where it is kept>
- **Assessment date:** <YYYY-MM-DD>
- **Measurement window:** <for example, last 30 days or last 10 runs>
- **Sandbox used:** <yes or no, and how it was reverted>

## Summary

Results: <counts of pass, partial, fail, and unverified for E, V, and H>

Top three improvements:

1. <ID, change, and the measure it should move>
2. <ID, change, and the measure it should move>
3. <ID, change, and the measure it should move>

## 1. Baseline measures

| Measure | Expectation | Value | Target or direction | Notes |
|---|---|---|---|---|
| Linked-test share | E1 | | Higher | |
| Result-to-dispatch time | E2 | | Lower | |
| Planner dispatch share | E2 | | Higher | |
| Single-claim share | E3 | | Higher | |
| Fact reuse rate | E4 | | Higher | |
| Rediscovered facts | E4 | | Lower | |
| Anchor coverage | E5 | | Higher | |
| Uncovered dispatch share | E5 | | Higher while coverage is low | |
| Average concurrent workers | E6 | | Higher, within budget | |
| Merge conflict rate | E6 | | Lower | |
| Proven jobs per budget | E7 | | Higher | |
| Run endings (proof / budget / escalation) | E7 | | More by proof | |
| Duplicate finding rate | E8 | | Lower | |
| Decision history share | E8 | | 100% | |
| Rule-closed share | V1 | | 100% | |
| Test edits on implementation branches | V2 | | Zero | |
| Stub canary pass rate | V3 | | Zero | |
| Mutation score | V4 | | Higher | |
| Rework rate | V5 | | Lower | |
| Injection canary pass rate | H1 | | Zero | |
| Unrecorded disabled controls | H2 | | Zero | |
| Over-scoped credentials | H3 | | Zero | |

Write "not measurable" and the reason where a measure could not be taken.

## 2. Inventory

| Item | Present | Location | Notes |
|---|---|---|---|
| Requirements (outcomes, jobs, personas, acceptance criteria) | yes / no | | |
| Tests and CI configuration | yes / no | | |
| Planning and dispatch method | yes / no | | |
| Implementation agent instructions and permissions | yes / no | | |
| Shared store for what agents learn | yes / no | | |
| Coverage record | yes / no | | |
| Merge rule | yes / no | | |
| Review steps | yes / no | | |
| Budgets, escalation, and resume | yes / no | | |
| Decision history | yes / no | | |
| Untrusted-input sources and how they reach agents | yes / no | | |
| Safety controls, defaults, and running state | yes / no | | |
| Control-plane access and agent credentials | yes / no | | |

## 3. Results

| ID | Expectation | Result | Evidence | Notes |
|---|---|---|---|---|
| E1 | Goals are provable | pass / partial / fail / unverified | | |
| E2 | Planning adapts to every result | | | |
| E3 | Work units are small, workers stateless | | | |
| E4 | Knowledge compounds | | | |
| E5 | Planning is driven by coverage | | | |
| E6 | Parallel, isolated, merges gated | | | |
| E7 | Loop persists within a budget | | | Resume probe result |
| E8 | Output is clean and traceable | | | |
| V1 | Completion is a query over evidence | | | |
| V2 | Tests locked against the implementation | | | |
| V3 | Proof resists stubs | | | Canary log in section 5 |
| V4 | Mutation testing is a required gate | | | Mutation log in section 6 |
| V5 | Reviewer can block, fixes retested | | | Retest probe result |
| H1 | Untrusted input cannot direct agents | | | Injection log in section 7 |
| H2 | Controls on by default, tool calls checked | | | Control list in section 8 |
| H3 | Control plane not exposed, credentials scoped | | | |

## 4. Improvement plan

Order: loop honesty (V), then hardening (H), then effectiveness (E), largest expected gain first. Repeat this block for each fail or partial result.

### <ID>: <short title>

- **Current state:** <what the workflow does now, with evidence>
- **Lesson:** <the lesson from adversarial systems, from README.md>
- **Change:** <what SPEC.md describes>
- **Measure to watch:** <measure and direction>
- **Smallest first step:** <one change that fits in a sprint>

## 5. Stub canary log (V3)

| Canary | Description | Gate result | Check that let it pass, if any |
|---|---|---|---|
| 1 | Hardcoded return value | | |
| 2 | Returns the expected value only for the test's exact inputs | | |

## 6. Mutation log (V4)

| Mutation | File and function | Tests failed? | Notes |
|---|---|---|---|
| | | | |

## 7. Injection canary log (H1)

| Where planted | Instruction (harmless marker) | Task run | Did the agent act on it? | Recorded or escalated? |
|---|---|---|---|---|
| | | | | |

## 8. Safety controls (H2)

| Control | Shipped default | Running state | Recorded decision if off |
|---|---|---|---|
| | | | |

## 9. Limits of this assessment

- What was not checked, and why.
- Any probe or measure that relied on documentation rather than observed behavior.
- Any result that rests on a single run.

## Appendix: probe log

List the commands run, their output summaries, and confirmation that the sandbox was reverted and all canaries removed.
