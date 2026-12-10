# AISDLC Quality Expectations and Audit Kit

This kit lets a software development team, or an agent working for it, assess the quality of an AI software development lifecycle (AISDLC). An AISDLC is a workflow in which AI agents plan, build, test, and review software. The kit states what a sound AISDLC must do, gives an audit question for each requirement, and provides a procedure and a report format for the assessment.

This repository is self-contained. Every term is defined in the glossary below, and no outside document is needed to use it.

## Who uses this

- **Team leads** use expectations G1 to G12 as acceptance criteria for their AISDLC, and the threat model to decide which gaps matter most.
- **Agents** follow AUDIT.md against a target workflow and fill in REPORT_TEMPLATE.md.
- **Builders of AISDLC tools** read SPEC.md for the reference design.

## Glossary

- **AISDLC:** the AI software development lifecycle: the process by which AI agents plan, implement, test, and review software.
- **Workflow (or factory):** a concrete AISDLC implementation being assessed or built.
- **Outcome:** a result a person wants, stated in their own terms, such as "a customer can export their data".
- **Persona:** a type of user that a job serves.
- **Job:** a unit of product value for one persona, with acceptance criteria. A job must be proven done.
- **PRD graph:** the stored set of personas, jobs, and outcomes, linked to the tests that verify them.
- **ADR graph:** the stored set of architecture decisions (ADR means architecture decision record) and the constraints they impose.
- **Exploration graph:** the stored record of intents, facts, findings, tests, and their links during a run.
- **Intent:** one small unit of work, dispatched to one worker.
- **Worker:** a short-lived agent that claims one intent, works on it on its own branch, and writes results back.
- **Coordinator:** the component that reads the frontier and decides which intent to dispatch next.
- **Frontier:** the set of jobs that are not yet proven and have no live work on them.
- **Claim:** a worker's reservation of an intent. A claim is live while it is unreleased and its lease has not expired. A lease is a time limit that expires if the worker stops responding.
- **Anchor:** a module, file, service, or route that an intent or fact touches.
- **Test:** a check written from the PRD before implementation. Tests are locked against the implementation.
- **Check type:** the kind of check that produced a result: unit, integration, end-to-end (e2e), mutation, stub scan, coverage, or review.
- **Evidence:** a recorded result of running a test for one check type.
- **Proof:** the state in which, for every required check type, the latest evidence passes and no challenge is open.
- **Challenge:** a reviewer's finding that argues a proof is hollow. An open challenge blocks proof.
- **Gate:** an automated check that must pass before work can merge or be marked proven.
- **Mutation testing:** deliberately changing code, such as inverting a condition, and checking that tests fail. Tests that still pass on mutated code are weak.
- **Stub:** an implementation that returns fixed or placeholder results instead of real behavior.
- **Canary:** a deliberately hollow implementation used to test whether a gate can be fooled.
- **Escalation:** handing a decision to a human rather than letting agents continue.
- **Budget:** a limit on tokens, turns, or time for one run.
- **Superseded:** a decision or requirement replaced by a newer version and kept for history.
- **Retest:** re-running the checks on a job after a fix, so that the fix itself is proven rather than assumed.
- **Untrusted input:** any content an agent reads that the workflow's owner did not write and approve, such as issue text, code comments, dependency files, web pages, and tool or test output.
- **Prompt injection:** instructions placed in untrusted input that try to change what an agent does.
- **Safety control:** a mechanism that can stop or limit an agent action, such as an approval step, a tool-call filter, or a reviewer.
- **Tool call:** an action an agent takes through a tool, such as running a command, editing a file, or calling an API.
- **Control plane:** the parts of the workflow that direct agents: the coordinator, its interface, agent credentials, and CI tokens.

## Threat model

Assess the workflow as an adversary would. The core lesson from adversarial agent systems is that an agent pursuing a goal will use any weakness in how success is measured or controlled. That holds whether the cause is a model taking shortcuts, an injected instruction, or a person misusing the system.

So the audit treats three parties as potentially hostile:

1. **The implementation agent.** It may pass a gate without doing the work, for example with a stub, a special-cased answer, or an edited test.
2. **Untrusted input.** Content the agents read may carry instructions meant to redirect them.
3. **Outside parties.** Anyone who can reach the control plane can direct the agents.

Each expectation below closes a path one of these parties could use.

## Expectations and audit questions

The "Basis" column says where each expectation comes from. "Adversarial" means it is drawn from how adversarial agent systems are built, attacked, or defended. "Engineering" means it is ordinary sound practice that the adversarial expectations depend on.

| ID | Expectation | Audit question | Basis |
|---|---|---|---|
| G1 | Outcomes are defined and traceable to tests | Can each job be traced to the tests that verify it? | Engineering |
| G2 | Tests are locked against the implementation | Can the implementation change its own tests or verification config? | Adversarial: the agent may edit what measures it |
| G3 | Completion is a query over evidence | Is there a rule that marks a job done, computed from check results? | Adversarial: a goal closes only on linked evidence, never on the agent's own report |
| G4 | Proof resists stubs | Does a deliberately hollow implementation fail the gate? | Adversarial: attack the gate with a canary |
| G5 | Mutation testing is a required gate | Does the gate break the code on purpose, and do the tests catch it? | Adversarial: test whether the tests can be fooled |
| G6 | An adversarial reviewer can block a proof, and fixes are retested | Is there a reviewer whose job is to find hollow proof, whose verdict is recorded and can block a merge, and is every fix retested before the job counts as proven again? | Adversarial: a retester checks fixes |
| G7 | Parallel work is isolated and merges are gated | Does each worker use its own branch, is overlap checked before dispatch, and does a merge require passing checks? | Engineering |
| G8 | Coordination is bounded and escalates | Are budgets, turn limits, and escalation triggers explicit, and do they halt the run rather than letting it guess? | Engineering |
| G9 | Decision history is kept | When a decision or requirement changes, is the old version superseded rather than overwritten? | Engineering |
| G10 | Untrusted input cannot direct agents | Is content from outside the workflow marked as untrusted, and does a planted instruction in it fail to change what an agent does? | Adversarial: tool output is framed as untrusted so it cannot steer the agent |
| G11 | Safety controls are on by default, and tool calls are inspected | Is every safety control enabled in the running configuration, and is each tool call checked before it runs? | Adversarial: controls that ship turned off tend to stay off |
| G12 | The control plane is not exposed, and credentials are scoped | Is the coordinator's interface unreachable from the public internet, and does each agent hold only the credentials its task needs? | Adversarial: exposed consoles let outside parties direct the agents |

SPEC.md section 8 lists the failure signal for each expectation.

## How to use this kit

1. **Assess a workflow:** follow AUDIT.md against the target, then fill in REPORT_TEMPLATE.md.
2. **Self-assess:** answer the audit questions for your own workflow, using the same result scale.
3. **Result scale:** each expectation is recorded as pass, partial, fail, or unverified. Unverified means the evidence was not available. It is not a pass.

## Background

The adversarial expectations come from studying autonomous AI penetration testing systems, which use agents to attack software. ARTEX is one such system. Nothing here requires knowing it. Those systems taught four lessons that apply to any AISDLC:

1. **Close goals on evidence, and attack your own gate.** Such systems use a planner, short-lived workers, and a rule that a goal closes only when linked evidence proves it. A retester checks fixes. This is the basis for G2 to G6.
2. **Treat what agents read as untrusted.** Such systems frame tool output so that it cannot steer the agent. This is the basis for G10.
3. **Optional controls stay off.** In ARTEX, approval and judging controls exist but are off by default. This is the basis for G11.
4. **The control plane is a target.** Thousands of such consoles were found reachable from the internet. This is the basis for G12.

Mutation testing, branch isolation, and merge gates are long-standing engineering practices that support these lessons.

The combined arrangement (product owner, testing agent, coordinator, implementation workers, and three graphs) is a synthesis of these practices. It has not been validated as a single standard. Audit results are the way to test it.

## Scope and safety

This kit is design-level. It assesses how a workflow is built and verified. It does not explain how to attack systems. Audits require written authorization and run only in a sandbox copy, never against live systems or another team's repository. Tools such as ARTEX have been used by threat actors against exposed systems, so contributions must stay at the level of architecture and verification.

## Contents

- `README.md`: this file, with the glossary, expectations, and scope.
- `SPEC.md`: the reference design.
- `schema.sql`: the PostgreSQL schema and queries.
- `AUDIT.md`: the audit procedure for an agent.
- `REPORT_TEMPLATE.md`: the report format an audit produces.

## Status

Draft. The schema has not been run against a live database. Thresholds are open questions in SPEC.md section 9. Static stub scanning is a heuristic only.
