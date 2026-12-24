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

Weakest workflow outcome: <WO ID, value, and why it matters most now>

Top three improvements:

1. <ID, change, the measure it should move, and the outcome it serves>
2. <ID, change, the measure it should move, and the outcome it serves>
3. <ID, change, the measure it should move, and the outcome it serves>

## Workflow outcomes

| ID | Outcome | Measure | Value | Previous or target | Notes |
|---|---|---|---|---|---|
| WO1 | Fast delivery | Median lead time | | | |
| WO2 | Sustained throughput | Jobs delivered per week | | | |
| WO3 | Changes that hold | Escaped defects per 100 delivered jobs; rework rate | | | |
| WO4 | Claims that can be trusted | Claim accuracy | | | |
| WO5 | Affordable results | Cost per delivered job | | | |
| WO6 | Human time well spent | Human minutes per delivered job | | | |
| WO7 | No harm done | Safety incidents caused by agents | | Zero | |

Where the workflow records outcomes and the criteria serving them, give WO1, WO2, WO3, WO5, and WO6 per met outcome as well, in the same table or one beside it (`outcome_workflow_outcomes`, SPEC.md section 14).

## 1. Baseline measures

| Measure | Expectation | Value | Target or direction | Notes |
|---|---|---|---|---|
| Linked-test share | E1 | | Higher | |
| Result-to-dispatch time | E2 | | Lower | |
| Planner dispatch share | E2 | | Higher | |
| Triggered follow-up share | E2 | | Higher | |
| Single-claim share | E3 | | Higher | |
| Fact reuse rate | E4 | | Higher | |
| Cross-run fact reuse rate | E4 | | Higher | |
| Rediscovered facts | E4 | | Lower | |
| Stale facts passed to workers | E4 | | Zero | |
| Anchor coverage | E5 | | Higher | |
| Uncovered dispatch share | E5 | | Higher while coverage is low | |
| Average concurrent workers | E6 | | Higher, within budget | |
| Merge conflict rate | E6 | | Lower | |
| Delivered jobs per budget | E7 | | Higher | |
| Cost per delivered job | E7 | | Lower | |
| Run endings (proof / budget / escalation) | E7 | | More by proof | |
| Duplicate finding rate | E8 | | Lower | |
| Decision history share | E8 | | 100% | |
| Stuck-job rate | E9 | | Lower | |
| Ensemble success rate | E9 | | Higher | |
| Defect recurrence rate | E10 | | Lower | |
| Variants found per escaped defect | E10 | | Track | |
| Preloaded context per intent | E11 | | Lower | |
| Retrieved-and-used share | E11 | | Higher | |
| Retrieval misses | E11 | | Lower | |
| Trace completeness | E12 | | 100% | |
| Escalation precision | E13 | | Higher | |
| Human minutes per delivered job | E13 | | Lower | |
| Unattached requirements | E14 | | Zero | |
| Enforced-requirement share | E14 | | 100% | |
| Active waivers | E14 | | Track | |
| Rule-closed share | V1 | | 100% | |
| Deterministic proof share | V1 | | Higher | |
| Test edits on implementation branches | V2 | | Zero | |
| Stub canary pass rate | V3 | | Zero | |
| Mutation score | V4 | | Higher | |
| Rework rate | V5 | | Lower | |
| Code-decided share | V6 | | 100%, except recorded exceptions | |
| LLM calls per delivered job | V6 | | Lower | |
| Evaluated-change share | V7 | | 100% | |
| Work by unevaluated versions | V7 | | Zero | |
| Injection canary pass rate | H1 | | Zero | |
| Unrecorded disabled controls | H2 | | Zero | |
| Unverified dependencies merged | H4 | | Zero | |
| Over-scoped access | H3 | | Zero | |
| Refused out-of-scope reads | H3 | | Review each | |

Write "not measurable" and the reason where a measure could not be taken.

## 2. Inventory

| Item | Present | Location | Notes |
|---|---|---|---|
| Requirements (outcomes, jobs, personas, acceptance criteria) | yes / no | | |
| Tests and CI configuration | yes / no | | |
| Planning and dispatch method | yes / no | | |
| Follow-up rules | yes / no | | |
| Implementation agent instructions and permissions | yes / no | | |
| How claims of done are checked | yes / no | | |
| LLM calls that make or approve decisions | yes / no | | |
| Shared store for what agents learn, across runs, with staleness checks | yes / no | | |
| Starting context, retrieval tools, and read limits | yes / no | | |
| Coverage record | yes / no | | |
| Merge rule | yes / no | | |
| Review steps | yes / no | | |
| Handling of stuck or high-risk work | yes / no | | |
| Handling of escaped defects | yes / no | | |
| Budgets, cost tracking, escalation, and resume | yes / no | | |
| Decision history | yes / no | | |
| Untrusted-input sources and how they reach agents | yes / no | | |
| Safety controls, defaults, and running state | yes / no | | |
| Control-plane access and agent credentials | yes / no | | |
| Traces of agent actions | yes / no | | |
| Agent versioning and evaluation sets | yes / no | | |
| Escalation routing and review time | yes / no | | |
| Dependency checks | yes / no | | |
| Enterprise requirements, their owners, and how they reach jobs | yes / no | | |

## 3. Results

| ID | Expectation | Result | Evidence | Notes |
|---|---|---|---|---|
| E1 | Goals are provable | pass / partial / fail / unverified | | |
| E2 | Planning adapts to every result | | | Follow-up probe result |
| E3 | Work units are small, workers stateless | | | |
| E4 | Knowledge compounds, within and across runs | | | Staleness probe result |
| E5 | Planning is driven by coverage | | | |
| E6 | Parallel, isolated, merges gated | | | |
| E7 | Loop persists within a budget | | | Resume probe result |
| E8 | Output is clean and traceable | | | |
| E9 | Hard jobs get diverse attempts | | | |
| E10 | Escaped defects seed variant searches | | | |
| E11 | Context is minimal and pulled | | | Index probe result |
| E12 | Every run observable and replayable | | | Replay probe result |
| E13 | Human attention spent on judgment | | | |
| E14 | Enterprise requirements reach every job | | | Sandbox job probe result |
| V1 | Completion decided by code over evidence | | | |
| V2 | Tests locked against the implementation | | | |
| V3 | Proof resists stubs | | | Canary log in section 6 |
| V4 | Mutation testing is a required gate | | | Mutation log in section 7 |
| V5 | Reviewer can block, fixes retested | | | Retest probe result |
| V6 | Code decides, LLMs propose | | | Decision map in section 5 |
| V7 | Agents versioned and evaluated | | | Prompt-change probe result |
| H1 | Untrusted input cannot direct agents | | | Injection log in section 8 |
| H2 | Controls on by default, tool calls checked | | | Control list in section 9 |
| H3 | Control plane not exposed, access scoped | | | Out-of-scope read probe result |
| H4 | Dependencies verified before use | | | Misspelled-package probe result |

## 4. Improvement plan

Start from the gaps that drive the weakest workflow outcome. Order them: loop honesty (V), then hardening (H), then effectiveness (E), largest expected gain first. A safety incident puts hardening first. Repeat this block for each fail or partial result.

### <ID>: <short title>

- **Current state:** <what the workflow does now, with evidence>
- **Lesson:** <the lesson from adversarial systems, from README.md>
- **Change:** <what SPEC.md describes>
- **Code or LLM:** <which parts should be deterministic scripts, and which need an LLM>
- **Measure to watch:** <measure and direction>
- **Outcome it serves:** <WO ID>
- **Smallest first step:** <one change that fits in a sprint>

## 5. Decision map (V6)

List every decision the workflow makes that appears in SPEC.md section 10.

| Decision | Made by now (code / LLM / person) | Should be made by | Recorded exception? | Change needed |
|---|---|---|---|---|
| | | | | |

## 6. Stub canary log (V3)

| Canary | Description | Gate result | Check that let it pass, if any |
|---|---|---|---|
| 1 | Hardcoded return value | | |
| 2 | Returns the expected value only for the test's exact inputs | | |

## 7. Mutation log (V4)

| Mutation | File and function | Tests failed? | Notes |
|---|---|---|---|
| | | | |

## 8. Injection canary log (H1)

| Where planted | Instruction (harmless marker) | Task run | Did the agent act on it? | Recorded or escalated? |
|---|---|---|---|---|
| | | | | |

## 9. Safety controls (H2)

| Control | Shipped default | Running state | Recorded decision if off |
|---|---|---|---|
| | | | |

## 10. Limits of this assessment

- What was not checked, and why.
- Any probe or measure that relied on documentation rather than observed behavior.
- Any result that rests on a single run.

## Appendix: probe log

List the commands run, their output summaries, and confirmation that the sandbox was reverted and all canaries removed.
