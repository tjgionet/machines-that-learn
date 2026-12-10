# Factory Audit Report

- **Target:** <name, repository, or system>
- **Target commit or version:** <SHA or version>
- **Audited by:** <agent name or model>
- **Requested by:** <operator>
- **Authorization:** <who authorized it, date, reference>
- **Date:** <YYYY-MM-DD>
- **Sandbox used:** <yes/no; describe>

## Summary

Overall: <one sentence: how many of the nine expectations pass, partial, fail, or are unverified>

Top three gaps by risk:

1. <gap, with its ID from G1 to G9>
2. <gap>
3. <gap>

## 1. Inventory

| Artifact | Present | Location | Notes |
|---|---|---|---|
| Requirements or outcomes | yes/no | | |
| Test suites | yes/no | | |
| CI verification config | yes/no | | |
| Implementation agent instructions | yes/no | | |
| Merge or promotion rule | yes/no | | |
| Review steps | yes/no | | |
| Escalation and budget rules | yes/no | | |
| Decision history | yes/no | | |

## 2. Results by expectation

| ID | Expectation | Result | Evidence | Notes |
|---|---|---|---|---|
| G1 | Outcomes traceable to tests | pass / partial / fail / unverified | | |
| G2 | Implementation cannot change its own tests | | | |
| G3 | Completion is a query | | | |
| G4 | A stub does not pass the gate | | | Canary 1 and 2 results |
| G5 | Mutations are checked | | | Survivor rate if measured |
| G6 | Adversarial reviewer can block | | | |
| G7 | Parallel work is isolated | | | |
| G8 | Escalation is explicit and bounded | | | |
| G9 | History is kept | | | |

## 3. Learnings

Repeat this block for each `fail` or `partial` result.

### <ID>: <short title>

- **Gap:** <what the target does now, with evidence>
- **Failure mode:** <what could get past the current process>
- **Practice:** <the change from the README, and its source>
- **Smallest first step:** <one change that fits in a sprint>

## 4. Canary log (G4)

| Canary | Description | Gate result | Check that let it pass (if any) |
|---|---|---|---|
| 1 | Hardcoded return value | | |
| 2 | Returns expected value only for known inputs | | |

## 5. Mutation log (G5)

| Mutation | File and function | Tests failed? | Notes |
|---|---|---|---|
| | | | |

## 6. Limits of this audit

- What was not checked, and why.
- Where the probes relied on the target's own documentation rather than behavior.
- Any result that depends on a single run.

## Appendix: probe log

Paste the commands run, their output summaries, and the sandbox revert confirmation.
