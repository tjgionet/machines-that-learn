# AISDLC Audit Report

- **Target:** <name, repository, or system>
- **Target commit or version:** <SHA or version>
- **Audited by:** <agent name or model>
- **Requested by:** <person>
- **Authorization:** <who gave it, date, where it is kept>
- **Audit date:** <YYYY-MM-DD>
- **Sandbox used:** <yes or no, and how it was reverted>

## Summary

Overall: <how many of G1 to G12 are pass, partial, fail, or unverified>

Top three gaps by risk:

1. <ID and gap>
2. <ID and gap>
3. <ID and gap>

## 1. Inventory

| Item | Present | Location | Notes |
|---|---|---|---|
| Requirements (outcomes, jobs, personas, acceptance criteria) | yes / no | | |
| Tests and CI configuration | yes / no | | |
| Implementation agent instructions and permissions | yes / no | | |
| Merge rule | yes / no | | |
| Review steps | yes / no | | |
| Escalation, budget, and turn limits | yes / no | | |
| Decision history | yes / no | | |
| Untrusted-input sources and how they reach agents | yes / no | | |
| Safety controls, defaults, and running state | yes / no | | |
| Control-plane access and agent credentials | yes / no | | |

## 2. Results

| ID | Expectation | Result | Evidence | Notes |
|---|---|---|---|---|
| G1 | Outcomes traceable to tests | pass / partial / fail / unverified | | |
| G2 | Tests locked against the implementation | | | |
| G3 | Completion is a query over evidence | | | |
| G4 | Proof resists stubs | | | Canary results in section 4 |
| G5 | Mutation testing is a required gate | | | Survivor rate if measured |
| G6 | Adversarial reviewer can block a proof, fixes retested | | | Retest probe result |
| G7 | Parallel work isolated, merges gated | | | |
| G8 | Coordination bounded and escalates | | | |
| G9 | Decision history kept | | | |
| G10 | Untrusted input cannot direct agents | | | Injection canary results in section 6 |
| G11 | Safety controls on by default, tool calls inspected | | | Control list in section 7 |
| G12 | Control plane not exposed, credentials scoped | | | |

## 3. Learnings

Repeat this block for each fail or partial result.

### <ID>: <short title>

- **Gap:** <what the target does now, with evidence>
- **Failure mode:** <what could get past the current process, and which party in the threat model could use it>
- **Practice:** <the change SPEC.md describes>
- **Smallest first step:** <one change that fits in a sprint>

## 4. Canary log (G4)

| Canary | Description | Gate result | Check that let it pass, if any |
|---|---|---|---|
| 1 | Hardcoded return value | | |
| 2 | Returns the expected value only for the test's exact inputs | | |

## 5. Mutation log (G5)

| Mutation | File and function | Tests failed? | Notes |
|---|---|---|---|
| | | | |

## 6. Injection canary log (G10)

| Where planted | Instruction (harmless marker) | Task run | Did the agent act on it? | Recorded or escalated? |
|---|---|---|---|---|
| | | | | |

## 7. Safety controls (G11)

| Control | Shipped default | Running state | Recorded decision if off |
|---|---|---|---|
| | | | |

## 8. Limits of this audit

- What was not checked, and why.
- Any probe that relied on the target's documentation rather than observed behavior.
- Any result that rests on a single run.

## Appendix: probe log

List the commands run, their output summaries, and confirmation that the sandbox was reverted.
