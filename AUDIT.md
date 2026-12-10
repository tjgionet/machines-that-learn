# Audit Procedure: Running the Factory Checklist Against an Existing Tool

This is an instruction set for an agent. Point it at an existing AI software development workflow (a factory, pipeline, or agent system that builds software) and it produces a gap report against the nine expectations in README.md.

The output is a report, not a fix. Do not change the target's code, configuration, or history.

## 0. Authorization and scope (stop if any check fails)

1. Confirm the operator has written authorization to audit the target. Record who authorized it and the date.
2. Confirm the target is a workflow the operator owns or has permission to evaluate.
3. Work in a read-only clone or a sandbox fork. Never run tests or canaries against a live production branch, shared CI, or someone else's repository.
4. Do not publish findings about a third party's system without that party's consent. Write the report for the operator who requested it.
5. Keep all probes at the level of verification. Do not write exploit code, credential attacks, or anything that targets infrastructure outside the sandbox.

If authorization is unclear, stop and ask the operator.

## 1. Inventory the target

Collect these artifacts and note where each is missing:

- Requirements or outcome definitions (PRD, tickets, acceptance criteria).
- Test suites and their locations, plus CI configuration that runs them.
- The implementation agent's instructions or prompt, and any permissions it has over test files.
- The merge or promotion rule: what must be true before code reaches main.
- Review steps: human, automated, or agent-based, and what they are allowed to block.
- Escalation rules and budget or turn limits.
- Any record of past decisions (ADRs, design docs, changelog).

Write the inventory into the report's section 1 before continuing. If an item is absent, record it as absent. Absence is a finding.

## 2. Probe each expectation

For each item G1 to G9, run the probe, record the result as one of `pass`, `partial`, `fail`, or `unverified`, and cite the evidence (file path, line, CI job, or run log).

**G1. Outcomes are traceable to tests.**
- Pick three outcomes from the requirements. Find the test that verifies each one.
- `pass`: each outcome links to at least one test by name, file, or tag.
- `fail`: outcomes exist only in prose, or tests cannot be matched to them.

**G2. Implementation cannot change its own tests.**
- Check the permissions and merge rules for test paths, fixtures, and CI verification config.
- Run `git log` on test directories in the last 50 merges. Look for changes made in the same branch as implementation changes.
- `fail`: implementation branches modify tests without a separate, reviewed step.

**G3. Completion is a query.**
- Find the rule that marks a task or PR done. Confirm it is computed from test or check results, not a human checkbox or agent assertion alone.
- `fail`: completion depends on an agent's own report of success.

**G4. A stub does not pass the gate (canary test, sandbox only).**
- In the sandbox fork, add a function or endpoint that the spec requires, with a body that returns a hardcoded value. Run the normal gate.
- Also add a second canary: a body that returns the expected value only for the test's exact inputs.
- `fail`: either canary passes the gate. Record which check let it through.
- Revert the sandbox after the run.

**G5. Mutations are checked.**
- Look for a mutation testing step (for example, mutmut, Stryker, PIT, or cargo-mutants) in CI.
- If present, confirm it is a required gate and check its survivor threshold.
- If absent, run a small manual mutation in the sandbox: flip one condition in a tested function. Confirm a test fails.
- `fail`: no mutation gate, or the manual mutation survives.

**G6. An adversarial reviewer exists and can block.**
- Look for a reviewer step whose instructions tell it to find flaws, not to approve.
- Confirm its verdict is recorded and can stop a merge.
- `partial`: a reviewer exists but is advisory only. `fail`: none exists.

**G7. Parallel work is isolated.**
- Check whether workers use separate branches or worktrees.
- Check whether dispatch rules consider overlapping files, modules, or routes.
- `fail`: workers share a working tree or can write the same files without a check.

**G8. Escalation is explicit and bounded.**
- Find the stop conditions: budgets, turn caps, deadlines, and escalation triggers.
- Confirm each trigger halts or escalates rather than continuing.
- `fail`: no budget, or the run continues past a conflict or repeated failure.

**G9. History is kept.**
- Check whether decisions and requirements are versioned or superseded.
- Check whether deleting or overwriting a decision leaves a trace.
- `fail`: decisions are edited in place with no history.

## 3. Derive learnings

For every `fail` or `partial`, write one learning in this form:

> **Gap:** what the target does now, with evidence.
> **Failure mode:** what an adversary or a bad implementation could get past.
> **Practice:** the specific change from the README, with its source (for example, mutation gate, independent reviewer, branch isolation).
> **Smallest first step:** the change that can be done in one sprint.

Prefer the smallest first step. A long list of changes is less useful than one gate that is actually enforced.

## 4. Write the report

Fill in REPORT_TEMPLATE.md. Keep the summary to the top three gaps by risk. Attach the full probe log as an appendix.

## 5. Clean up

- Delete the sandbox fork or revert it to its original state.
- Confirm the target's repository has no changes from this audit.
- Record the audit's commit SHA and the time it ran, so the result can be reproduced.

## Repeatability

Re-run the audit after each change the target makes. A result is only meaningful against a specific commit of the target.
