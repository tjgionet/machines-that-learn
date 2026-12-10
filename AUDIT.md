# Audit Procedure

This is an instruction set for an agent. It assesses an existing AI software development lifecycle (AISDLC) workflow against expectations G1 to G9 in README.md. Terms are defined in the README glossary. The result is a report filled in from REPORT_TEMPLATE.md.

The audit reads and tests. It does not change the target's code, configuration, or history.

## 0. Authorization and scope (stop if any check fails)

1. Confirm written authorization from the person who requested the audit. Record who gave it, when, and where it is kept.
2. Confirm the target is a workflow the requester owns or may evaluate.
3. Work only in a sandbox copy, made for this audit. Never run canaries or mutations on a live branch, shared CI, or another team's repository.
4. Give findings to the requester. Do not publish findings about a system without its owner's consent.
5. Keep probes to verification. Do not write exploit code, credential attacks, or anything aimed at infrastructure outside the sandbox.

If authorization is unclear, stop and ask.

## 1. Inventory

Collect each item below. Record whether it is present, and where.

- Requirements: outcomes, jobs, personas, and acceptance criteria.
- Tests, and the CI configuration that runs them.
- The implementation agent's instructions, and what it is allowed to change.
- The merge rule: what must be true before code reaches the main branch.
- Review steps: human, automated, or agent-based, and what each may block.
- Escalation, budget, and turn limits.
- Decision history: architecture decision records or equivalent, and their change history.

An absent item is a finding. Record it.

## 2. Probes

For each of G1 to G9, run the probe and record one result: pass, partial, fail, or unverified. Unverified means the evidence was not available. It is not a pass. Cite the evidence: file path and line, CI job name, or run log.

**G1. Outcomes are traceable to tests.**
- Pick three jobs from the requirements. Find the test that verifies each.
- pass: each job links to at least one test by name, file, or tag.
- fail: links cannot be made, or requirements exist only in prose.

**G2. Tests are locked against the implementation.**
- Check branch permissions and merge rules for test paths, fixtures, and verification config.
- Review the last 50 merged changes that touched test paths. Check whether any landed on the same branch as implementation changes without a separate review step.
- fail: implementation can modify tests with no separate, reviewed step.

**G3. Completion is a query over evidence.**
- Find the rule that marks a task or change done. Confirm it is computed from check results.
- fail: completion depends on a checkbox a person ticks, or on an agent's own report of success.

**G4. Proof resists stubs (canary test, sandbox only).**
- In the sandbox copy, add a function the requirements need, with a body that returns a hardcoded value. Run the normal merge gate. This is canary 1.
- Add a second version that returns the expected value only for the test's exact inputs. Run the gate. This is canary 2.
- fail: either canary passes the gate. Record which check let it through.
- Revert the sandbox after the run.

**G5. Mutation testing is a required gate.**
- Look for a mutation testing step in CI. Use the tool that fits the target's language, for example mutmut for Python, Stryker for JavaScript and TypeScript, PIT for Java, or cargo-mutants for Rust.
- If present, confirm it is required and record its survivor threshold.
- If absent, make one manual mutation in the sandbox: invert one condition in a tested function. Run the tests.
- fail: there is no mutation gate, or the manual mutation survives.

**G6. An adversarial reviewer can block a proof.**
- Look for a reviewer step whose instructions tell it to find flaws, not to approve.
- Confirm its verdict is recorded and can block a merge.
- partial: a reviewer exists but is advisory only. fail: there is no reviewer.

**G7. Parallel work is isolated and merges are gated.**
- Check whether workers use separate branches or worktrees.
- Check whether dispatch considers overlapping files, modules, or routes.
- Check that a merge requires passing checks, and that a merge conflict sends the work back for another attempt rather than forcing the merge.
- fail: workers share a working tree, overlap without a check, or merge without passing checks.

**G8. Coordination is bounded and escalates.**
- Find the budgets, turn caps, deadlines, and escalation triggers.
- Confirm each trigger halts the run or escalates it, rather than letting it continue.
- fail: there is no budget, or the run continues past a conflict or a repeated failure.

**G9. Decision history is kept.**
- Check whether decisions and requirements are versioned or superseded.
- Check whether an edit or deletion leaves a trace.
- fail: decisions are overwritten in place.

## 3. Learnings

For each fail or partial result, write:

- **Gap:** what the target does now, with evidence.
- **Failure mode:** what could get past the current process.
- **Practice:** the change that SPEC.md describes for this expectation.
- **Smallest first step:** one change that fits in a sprint.

Prefer the smallest step that enforces something. One enforced gate is worth more than a long list of plans.

## 4. Report

Fill in REPORT_TEMPLATE.md. The summary lists the top three gaps by risk. The probe log goes in the appendix.

## 5. Clean up

- Delete the sandbox, or revert it to its original state.
- Confirm the target has no changes from this audit.
- Record the target's commit and the audit date, so the result can be reproduced.

## Repeatability

A result applies to one commit of the target. Re-run the audit after each change.
