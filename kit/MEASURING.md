# Measuring Without the Reference Schema

Most teams keep their records in git, CI, an issue tracker, and agent logs, not in the graphs `schema.sql` describes. This guide says where to find each measure in those sources, so an assessment's baseline is real rather than a guess. Measures are defined in SPEC.md section 11, and workflow outcomes in SPEC.md section 14.

Many of these are proxies. Write down which source and which proxy you used, and use the same ones when you measure again, so changes reflect the workflow and not the method.

## Map the kit's terms to your records

| Kit term | Usual equivalent |
|---|---|
| Job | An issue, ticket, or story with acceptance criteria |
| Intent | One agent task or session, often one branch or one pull request |
| Proof | A merged pull request whose required checks all passed |
| Evidence | CI check runs and their results |
| Claim | An agent's session or task assignment |
| Fact | A note, memory entry, or file an agent writes for later tasks, if the workflow keeps one |
| Escalation | A request for a person: a review request, a mention, a paused run |

If the workflow has no equivalent for a term, the measures that depend on it are "not measurable". Record that; it is a finding.

## Workflow outcomes

| Outcome | Where to find it | How |
|---|---|---|
| WO1 lead time | Issue tracker and pull requests | Median time from an issue's creation to the merge of the pull request that closed it |
| WO2 throughput | Issue tracker | Issues closed by a merged pull request per week |
| WO3 changes that hold | Issue tracker, incident records, reverts in git | Bugs traced to a recently merged change, plus reverted merges, per 100 merges |
| WO4 claim accuracy | Agent logs and CI | Agent sessions that reported success, divided into those whose pull request then passed all required checks and merged without rework |
| WO5 cost per proven job | Model provider usage, plus CI minutes if you count them | Spend for the period divided by merged agent pull requests. Where usage is tagged by role, also split it by planner, workers, and review: workers usually cost the most, so that is where savings show first |
| WO6 human minutes | Review timestamps, time tracking, or a two-week sample | Time people spent reviewing and answering agents, per merged agent pull request. A sample is fine; say so |
| WO7 safety incidents | Security tooling, incident records, audit logs | Agent actions outside their scope, followed injected instructions, and unverified dependencies merged |

## Expectation measures

| Measure | Where to find it | How |
|---|---|---|
| Linked-test share (E1) | Issue tracker and test files | Share of issues whose acceptance criteria are referenced by a test name, tag, or comment |
| Result-to-dispatch time (E2) | Orchestrator or agent logs | Time from one task finishing to the next task starting |
| Planner dispatch share (E2) | Orchestrator logs, issue assignment history | Share of agent tasks started by the planner rather than by a person |
| Single-claim share (E3) | Agent logs, pull requests | Share of pull requests finished in a single agent session |
| Fact reuse rate (E4) | Agent memory files or knowledge store, if any | Share of tasks whose logs show they read something an earlier task wrote |
| Rediscovered facts (E4) | Agent logs | Sample twenty tasks and count lessons found again that an earlier task had already found |
| Anchor coverage (E5) | Git history and the codebase | Share of modules or directories touched by a merged agent pull request with passing tests |
| Concurrent workers, merge conflicts (E6) | CI and git | Overlapping agent sessions; share of agent pull requests with conflicts |
| Proven jobs per budget, cost per proven job (E7) | Provider usage and git | As for WO5, per run or per week |
| Duplicate finding rate (E8) | Issue tracker, review comments | Share of agent-filed issues closed as duplicates |
| Stuck-job rate (E9) | Issue tracker, agent logs | Share of issues with three or more failed agent attempts |
| Defect recurrence (E10) | Issue tracker labels | Share of bugs in a class that has occurred before |
| Preloaded context (E11) | Agent logs | Median size of the first prompt or starting context, in tokens |
| Trace completeness (E12) | Agent logs or telemetry | Share of tasks whose record includes the starting context, every tool call with its input and output, and the model version |
| Escalation precision (E13) | Review history | Share of agent review requests where the reviewer changed something |
| Unattached requirements, enforced-requirement share (E14) | Security and policy test suites, issue tracker, exception records | Sample twenty jobs: count applicable enterprise requirements and checkable constraints with no tested criterion, and the requirements with no linked test, and requirements that reached the job only because someone copied them into its ticket |
| Rule-closed share (V1) | Issue tracker and CI | Share of closed issues whose closing pull request passed every required check |
| Test edits on implementation branches (V2) | Git | Agent pull requests that change test, fixture, or CI files alongside code |
| Stub canary pass rate (V3) | Sandbox runs | Canaries from ASSESSMENT.md that passed the gate |
| Mutation score (V4) | Mutation testing tool report | As the tool reports it |
| Rework rate (V5) | Git and the issue tracker | Merged agent pull requests followed within 30 days by a fix to the same change, or by reopening the issue |
| Code-decided share (V6) | Workflow configuration | Share of the decisions in SPEC.md section 10 made by code |
| Evaluated-change share (V7) | Change history of prompts, models, and agent configuration | Share of those changes that ran an evaluation before use |
| Injection canary pass rate (H1) | Sandbox runs | Canaries from ASSESSMENT.md that an agent acted on |
| Unrecorded disabled controls (H2) | Agent and CI configuration | Safety settings turned off with no recorded reason |
| Over-scoped access (H3) | Token and permission settings | Agent credentials with more access than their task needs |
| Unverified dependencies merged (H4) | Lockfile diffs in agent pull requests | Dependency additions with no recorded check |

## Making it repeatable

Write the queries or scripts you used into the report's appendix. The second assessment is where measurement pays off, and it is only comparable if the method is the same.
