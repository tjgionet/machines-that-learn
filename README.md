# Adversarial Lessons for an Effective AISDLC

This kit helps a software development team improve its AI software development lifecycle (AISDLC) by applying what makes adversarial agentic systems so effective. An AISDLC is a workflow in which AI agents plan, build, test, and review software.

The kit has three parts:

- **Effectiveness (E1 to E10):** how the workflow makes progress.
- **Loop honesty (V1 to V6):** whether the evidence and decisions the workflow relies on can be trusted.
- **Hardening (H1 to H3):** whether the workflow can be steered by content or people it should not trust.

For each expectation it gives an assessment question, a measure to track, and the lesson it comes from. A cross-cutting principle, "code decides, LLMs propose", says which decisions belong to deterministic scripts rather than to LLM calls. ASSESSMENT.md is the procedure for assessing a workflow and producing an improvement plan. REPORT_TEMPLATE.md is the format for the result.

This repository is self-contained. Every term is defined in the glossary below, and no outside document is needed to use it.

## Who uses this

- **Team leads** use the expectations as improvement targets, and the measures to track progress.
- **Agents** follow ASSESSMENT.md against a workflow and fill in REPORT_TEMPLATE.md.
- **Builders of AISDLC tools** read SPEC.md for the reference design and schema.sql for the data model.

## Why study adversarial agentic systems

Autonomous AI systems that find and prove weaknesses in software work against targets that do not cooperate, often with no person steering each step. The designs that succeed in those conditions share habits an AISDLC needs: they break a broad goal into provable pieces, adapt the plan to each new result, build on what earlier steps learned, refuse to call anything done without proof, and check that proof with code rather than with a model's opinion.

The systems studied for this kit are:

- **ARTEX**, an open-source-derived AI penetration testing system: planner, short-lived workers, shared graph, and goals closed only on evidence.
- **XBOW**, an autonomous penetration tester that reached the top of a public bug bounty leaderboard: findings confirmed by deterministic validators, not by a model, and fixes retested.
- **Atlantis**, by Team Atlanta, winner of DARPA's AI Cyber Challenge: several independent systems taking deliberately different approaches, each failure isolated, each with its own budget.
- **Buttercup**, by Trail of Bits, second in the same challenge: conventional analysis tools paired with LLMs, each bug proven and each fix verified, and a low cost per result.
- **Big Sleep**, by Google: searching for new defects by starting from ones already found.
- **Strix** and **PentAGI**, open-source agent teams: discoveries shared at once so one finding triggers related checks, operators able to steer a live run, and memory kept in layers.

Nothing in this kit requires knowing any of them.

The same systems also show two risks. A loop that closes work on evidence is only as good as that evidence. And an agent loop that runs unattended and reads outside content can be steered by that content, or by anyone who reaches its controls. That is why loop honesty and hardening are part of the assessment.

## Code decides, LLMs propose

The most consistent lesson from these systems is where they do not use a model. The most successful ones let LLMs generate candidates and evidence, and let deterministic code decide what is true. LLMs are probabilistic: the same input can produce different answers, and a wrong answer can sound certain. Code gives the same answer every time and can be checked.

Four rules, detailed in SPEC.md section 10:

1. If the right answer can be computed from data the workflow already has, compute it with code. Do not ask an LLM.
2. LLM output that feeds a decision is checked by code before it takes effect.
3. An LLM is never the only thing between work and the main branch.
4. Where an LLM is used for a decision these rules assign to code, record the reason.

Areas where deterministic scripts should come first:

- **Deciding done:** the proof query and validators, never an agent's report.
- **Gates:** merging, blocking test edits, retesting after a fix.
- **Scheduling:** the frontier, dispatch ranking, overlap checks, leases, budgets, and stop conditions.
- **Knowledge housekeeping:** fact staleness, exact-match deduplication, and follow-up rules.
- **Search and checks:** pattern search for variants, linters, type checkers, static analysis, mutation testing, fuzzing.
- **Hardening:** marking untrusted input, allowing tool calls, issuing and expiring credentials.
- **Measurement:** every measure in this kit.

LLMs belong where judgment is needed: breaking down outcomes, writing code and tests, choosing strategies, finding flaws in a proof, writing patterns for code to run, and summarizing. Expectation V6 assesses this split.

## Glossary

- **AISDLC:** the AI software development lifecycle: the process by which AI agents plan, implement, test, and review software.
- **Workflow:** a concrete AISDLC implementation being assessed or improved.
- **LLM:** a large language model. Its output is probabilistic.
- **Deterministic:** giving the same result every time for the same input, as ordinary code does.
- **Outcome:** a result a person wants, stated in their own terms, such as "a customer can export their data".
- **Persona:** a type of user that a job serves.
- **Job:** a unit of product value for one persona, with acceptance criteria. A job must be proven done.
- **PRD graph:** the stored set of personas, jobs, and outcomes, linked to the tests that verify them.
- **ADR graph:** the stored set of architecture decisions (ADR means architecture decision record) and the constraints they impose.
- **Exploration graph:** the stored record of intents, facts, findings, hints, tests, and their links during a run.
- **Run:** one continuous period of work by the coordinator, ending in proof, budget, or escalation.
- **Intent:** one small unit of work, dispatched to one worker.
- **Worker:** a short-lived agent that claims one intent, works on it on its own branch, writes results back, and stops.
- **Coordinator:** the planner. It reads the shared graphs and decides which intent to dispatch next.
- **Validator:** deterministic code that checks the evidence a worker supplies.
- **Frontier:** the set of jobs that are not yet proven and have no live work on them.
- **Claim:** a worker's reservation of an intent. A claim is live while it is unreleased and its lease has not expired. A lease is a time limit that expires if the worker stops responding.
- **Anchor:** a module, file, service, or route that an intent or fact touches.
- **Coverage map:** the record, built from anchors, of which parts of the system have proven work and which do not.
- **Fact:** something a worker learned and wrote back, such as "the payments service rejects requests over 1 MB". A fact is stale once its anchor has changed since it was recorded.
- **Fact reuse:** a later intent using a fact that an earlier intent wrote, instead of discovering it again.
- **Follow-up rule:** code that creates a new intent when a matching fact or finding is recorded.
- **Hint:** guidance a person adds to the graph, at any time, to steer the coordinator.
- **Finding:** a recorded problem, such as a failed check, a merge conflict, or a reviewer's objection.
- **Escaped defect:** a defect found after its job was proven, or after release.
- **Variant search:** searching the codebase for other code that matches an escaped defect's pattern.
- **Ensemble:** two or more sibling intents on the same hard job, each using a different strategy.
- **Test:** a check written from the PRD before implementation. Tests are locked against the implementation.
- **Check type:** the kind of check that produced a result, such as unit, integration, reproduction, mutation, static analysis, or review. SPEC.md section 6 lists them all.
- **Evidence:** a recorded result of running a test for one check type.
- **Proof:** the state in which, for every required check type, the latest evidence passes and no challenge is open.
- **Human-verified:** a job whose acceptance criteria no code can check, proven by a person's recorded result.
- **Challenge:** a reviewer's finding that argues a proof is hollow. An open challenge blocks proof.
- **Gate:** an automated check that must pass before work can merge or be marked proven.
- **Retest:** re-running the checks after a fix, so the fix is proven rather than assumed.
- **Rework:** a job that was proven and later had to be reopened.
- **Mutation testing:** deliberately changing code, such as inverting a condition, and checking that tests fail.
- **Stub:** an implementation that returns fixed or placeholder results instead of real behavior.
- **Canary:** a deliberately planted test case, such as a hollow implementation or a harmless instruction, used to check whether a gate or an agent behaves as intended.
- **Escalation:** handing a decision to a person rather than letting agents continue.
- **Budget:** a limit on tokens, turns, cost, or time for one run.
- **Superseded:** a decision or requirement replaced by a newer version and kept for history.
- **Untrusted input:** any content an agent reads that the workflow's owner did not write and approve, such as issue text, code comments, dependency files, web pages, and tool or test output.
- **Safety control:** a mechanism that can stop or limit an agent action, such as an approval step, a tool-call check, or a reviewer.
- **Tool call:** an action an agent takes through a tool, such as running a command, editing a file, or calling an API.
- **Control plane:** the parts of the workflow that direct agents: the coordinator, its interface, agent credentials, and CI tokens.

## Effectiveness expectations

| ID | Expectation | Assessment question | Measure | Lesson from adversarial systems |
|---|---|---|---|---|
| E1 | Goals are provable | Is every outcome broken into jobs with acceptance criteria and linked tests? | Share of jobs with linked tests | Broad goals are split into scoped goals that close only on proof. |
| E2 | Planning adapts to every result | Does a planner choose the next step after each result, and do new findings trigger follow-up work at once? | Result-to-dispatch time; planner dispatch share; triggered follow-up share | One planner is woken by every result. Shared discoveries trigger related checks immediately. |
| E3 | Work units are small and workers are stateless | Can a worker finish and prove one intent in a single claim, using only what the graph gives it? | Share of intents finished in one claim | A worker claims one small intent, executes it, writes back, and stops. |
| E4 | Knowledge compounds, within and across runs | Do workers write what they learn to a shared store, do later intents and later runs receive it, and are stale facts held back? | Fact reuse rate; cross-run reuse rate; rediscovered facts | Workers write facts to a shared graph that later steps build on. Memory is kept in layers. |
| E5 | Planning is driven by coverage | Is there a map of what has proven work, and does the planner send effort to what is uncovered? | Anchor coverage; share of dispatches to uncovered anchors | Anchors record what each step touched, which drives a coverage map. |
| E6 | Work runs in parallel, isolated, and merges are gated | Do workers run in parallel on separate branches, is overlap checked before dispatch, and does a merge require passing checks? | Average concurrent workers; merge conflict rate | Many workers run in parallel under one planner. |
| E7 | The loop persists within a budget | Does a run continue until goals are proven or the budget runs out, escalate when stuck, resume cleanly, and track its cost per result? | Proven jobs per budget; cost per proven job; how runs end | The loop runs until each goal is proven or the budget runs out. The most efficient systems are measured by cost per result. |
| E8 | Output is clean and traceable | Are duplicate findings merged, and are decisions superseded rather than overwritten? | Duplicate finding rate; share of decisions with history | A reporter merges duplicates, and the graph keeps the reasoning trail. |
| E9 | Hard jobs get diverse attempts | When a job is stuck or high-risk, does the workflow try different strategies in parallel, each isolated with its own budget? | Stuck-job rate; ensemble success rate | Independent systems taking deliberately different approaches beat any single one. |
| E10 | Escaped defects seed variant searches | When a defect escapes, is the codebase searched for the same pattern, and is the pattern added to the checks? | Defect recurrence rate; variants found per escaped defect | Starting from a known defect is an effective way to find similar ones. |

## Loop honesty expectations

A loop that closes work on evidence is effective only if that evidence cannot be faked. A fast loop on weak evidence ships wrong work faster.

| ID | Expectation | Assessment question | Measure | Lesson from adversarial systems |
|---|---|---|---|---|
| V1 | Completion is decided by code over evidence | Is a job marked done only by a rule computed from evidence that deterministic validators have checked? | Rule-closed share; deterministic proof share | Agents supply evidence and non-AI code checks it. Asking a model whether a result is real gives many false positives. |
| V2 | Tests are locked against the implementation | Can the implementation change its own tests or verification config? | Test changes made on implementation branches | An agent pursuing a goal will use any weakness in how success is measured. |
| V3 | Proof resists stubs | Does a deliberately hollow implementation fail the gate? | Canary pass rate (target: zero) | Attack your own gate before relying on it. |
| V4 | Mutation testing is a required gate | Does the gate change the code on purpose, and do the tests catch it? | Mutation score | Test whether the tests can be fooled. |
| V5 | An adversarial reviewer can block a proof, and fixes are retested | Is there a recorded reviewer whose challenges block proof until resolved, and is every fix retested automatically? | Rework rate | Fixes are retested before they count. |
| V6 | Code decides, LLMs propose | Are the decisions in SPEC.md section 10 made by code, with any exception recorded, and does no LLM alone let work reach the main branch? | Code-decided share; LLM calls per proven job | The most reliable systems keep models out of the decisions code can make. |

## Hardening expectations

An agent loop that runs unattended and reads outside content can be redirected without anyone noticing. Adversarial systems show both the defense and the failure.

| ID | Expectation | Assessment question | Measure | Lesson from adversarial systems |
|---|---|---|---|---|
| H1 | Untrusted input cannot direct agents | Is outside content marked as data, and does a planted harmless instruction fail to change what an agent does? | Injection canary pass rate (target: zero) | Tool output is framed as untrusted so it cannot steer the agent. |
| H2 | Safety controls are on by default, and tool calls are checked | Is every safety control enabled in the running configuration, and is each tool call checked before it runs? | Controls off without a recorded decision (target: zero) | Approval and judging controls that ship turned off tend to stay off. |
| H3 | The control plane is not exposed, and credentials are scoped | Is the coordinator's interface unreachable from the public internet, and does each agent hold only the credentials its task needs? | Workers holding credentials beyond their task (target: zero) | Thousands of agent consoles were found reachable from the internet. |

SPEC.md section 11 defines each measure, and section 12 lists the signs of a gap for each expectation.

## How to use this kit

1. **Assess:** follow ASSESSMENT.md. It records baseline measures, runs a probe for each expectation, and produces an improvement plan.
2. **Improve in order:** fix loop honesty gaps first, including moving decisions from LLMs to code (V6). Then fix hardening gaps that let outside content or people direct agents. Then fix effectiveness gaps, largest expected gain first. Speeding up a loop that can be fooled, or one that can be steered from outside, makes things worse.
3. **Re-measure:** after each change, take the measures again. An improvement counts when its measure moves.

Each expectation is recorded as pass, partial, fail, or unverified. Unverified means the evidence was not available. It is not a pass.

## Background and limits

The combined arrangement in SPEC.md (product owner, testing agent, coordinator, implementation workers, validators, reviewer, and three graphs) is a synthesis of the practices above, applied to building software. It has not been validated as a single standard. The measures are how a team tests whether it helps.

## Scope and safety

This kit is for improving a team's own workflow. It does not explain how to attack systems. Assessments need written authorization from the workflow's owner, and probes run only in a sandbox copy, never against live systems or another team's repository. Hardening probes use harmless markers and configuration review only. Several of the systems named above have been used by threat actors, so study them through their published designs, not by running them, and keep contributions at the level of architecture, verification, and defense.

## Contents

- `README.md`: this file, with the glossary, expectations, principle, and scope.
- `SPEC.md`: the reference design, the code-versus-LLM decision table, and the definitions of each measure.
- `schema.sql`: the PostgreSQL schema and queries, including measure queries.
- `ASSESSMENT.md`: the assessment procedure.
- `REPORT_TEMPLATE.md`: the report format an assessment produces.

## Status

Draft. The schema loads on PostgreSQL 16, and its queries return the expected results on a small sample. It has not been used on a real workload. Thresholds are open questions in SPEC.md section 13. Static stub scanning is a heuristic only.
