<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="assets/banner-dark.svg">
  <img alt="Machines That Learn: adversarial lessons for an effective AISDLC" src="assets/banner-light.svg" width="100%">
</picture>

<br>

<b>Make your AI software development lifecycle faster, more trustworthy, and harder to misdirect,<br>by borrowing what makes adversarial agent systems so effective.</b>

<br>

<a href="#the-idea">The idea</a> &nbsp;·&nbsp;
<a href="#how-the-loop-works">The loop</a> &nbsp;·&nbsp;
<a href="#code-decides-llms-propose">Code decides, LLMs propose</a> &nbsp;·&nbsp;
<a href="#what-a-good-agentic-workflow-delivers">Outcomes</a> &nbsp;·&nbsp;
<a href="#the-expectations">Expectations</a> &nbsp;·&nbsp;
<a href="#assess-your-workflow">Assess your workflow</a> &nbsp;·&nbsp;
<a href="#keeping-it-current">Keeping it current</a> &nbsp;·&nbsp;
<a href="#glossary">Glossary</a>

</div>

<br>

## The idea

An **AISDLC** is a workflow in which AI agents plan, build, test, and review software.

AI systems that find and prove weaknesses in software work against targets that do not cooperate, often with no person steering each step. The ones that succeed share a set of habits:

> **They break a goal into provable pieces, adapt to every result, build on what they have learned, refuse to call anything done without proof, and check that proof with code rather than with a model's opinion.**

Those are exactly the habits an AISDLC needs. This kit turns them into **7 workflow outcomes** that say what a good agentic workflow delivers, and **25 expectations** that say how it gets there, each with a question to ask, a measure to track, and a procedure for finding out where your workflow stands.

<table>
<tr>
<td width="25%" valign="top">
<h3>🎯 Outcomes</h3>
<b>WO1 – WO7</b>
<p>What the workflow delivers: speed, throughput, changes that hold, claims you can trust, cost, human time, and safety.</p>
</td>
<td width="25%" valign="top">
<h3>⚡ Effectiveness</h3>
<b>E1 – E14</b>
<p>How it makes progress: provable goals, adaptive planning, compounding knowledge, lean context, parallel work, traceable runs, focused human attention, and enterprise requirements on every job.</p>
</td>
<td width="25%" valign="top">
<h3>⚖️ Loop honesty</h3>
<b>V1 – V7</b>
<p>Whether its evidence and decisions can be trusted, whether code decides what is true, and whether the agents themselves are tested.</p>
</td>
<td width="25%" valign="top">
<h3>🛡️ Hardening</h3>
<b>H1 – H4</b>
<p>Whether it can be steered by content it reads, people it should not trust, or packages it should not install.</p>
</td>
</tr>
</table>

> [!NOTE]
> Everything here is self-contained. Every term is defined in the [glossary](#glossary), and no outside document is needed to use the kit. Outside sources matter only when [keeping it current](#keeping-it-current).

<br>

## How the loop works

The reference design in `kit/SPEC.md` is a loop: outcomes become provable criteria, pursued by jobs, a coordinator dispatches small units of work with a lean brief, workers pull what else they need from shared memory, and nothing counts as done until code has checked the evidence.

```mermaid
flowchart TB
    O([Outcomes]) --> PO[Product owner<br/>breaks down goals]
    PO --> PRD[(PRD graph)]
    PRD --> C[Coordinator<br/>ranks and dispatches]
    C --> W[Workers<br/>write code]
    W --> V[Validators<br/>check evidence]
    V --> P{Proof query}
    P -- proven --> M[Merge gate]
    PRD --> TA[Testing agent<br/>writes locked tests]
    TA --> V
    RV[Reviewer<br/>looks for flaws] --> P
    W -. writes .-> F[(Facts)]
    F -. retrieved on demand .-> W
    P -. not yet .-> C

    classDef code fill:#dafbe1,stroke:#1a7f37,color:#0f2e17,stroke-width:1.5px
    classDef llm fill:#efe9ff,stroke:#6f42c1,color:#24123f,stroke-width:1.5px
    classDef store fill:#ddf4ff,stroke:#0969da,color:#0a2540,stroke-width:1.5px
    classDef start fill:#fff8c5,stroke:#9a6700,color:#3b2300,stroke-width:1.5px
    class C,V,P,M code
    class PO,TA,W,RV llm
    class PRD,F store
    class O start
```

<p align="center">
🟩 <b>decided by code</b> &nbsp;&nbsp; 🟪 <b>proposed by an LLM</b> &nbsp;&nbsp; 🟦 <b>shared memory</b>
</p>

<br>

## Code decides, LLMs propose

The most consistent lesson from the systems studied is **where they do not use a model**. They let LLMs generate candidates and evidence, and let deterministic code decide what is true.

LLMs are probabilistic: the same input can produce different answers, and a wrong answer can sound certain. Code gives the same answer every time, and anyone can check it.

<table>
<tr>
<th width="50%">🟩 Code decides</th>
<th width="50%">🟪 LLMs propose</th>
</tr>
<tr>
<td valign="top">
<ul>
<li><b>Done:</b> the proof query and validators, never an agent's report</li>
<li><b>Gates:</b> merging, blocking test edits, retesting after a fix</li>
<li><b>Scheduling:</b> frontier, ranking, overlap, leases, budgets, stop conditions</li>
<li><b>Context:</b> each worker's brief, index, and read scope</li>
<li><b>Housekeeping:</b> stale facts, exact duplicates, follow-up rules</li>
<li><b>Checks:</b> linters, type checkers, static analysis, mutation testing, fuzzing, pattern search</li>
<li><b>Hardening:</b> marking untrusted input, allowing tool calls, issuing credentials, enforcing read scope, verifying dependencies</li>
<li><b>Traces:</b> recording every agent action as it happens</li>
<li><b>Agent evaluation:</b> scoring new agent versions on fixed tasks</li>
<li><b>Measurement:</b> every measure and outcome in this kit</li>
</ul>
</td>
<td valign="top">
<ul>
<li>Breaking outcomes into jobs</li>
<li>Writing code and tests</li>
<li>Choosing strategies for hard problems</li>
<li>Choosing what to retrieve, within its scope</li>
<li>Finding flaws in a proof</li>
<li>Writing patterns for code to search with</li>
<li>Summarizing facts, escalations, and results for people</li>
</ul>
</td>
</tr>
</table>

**Four rules** (in full in `kit/SPEC.md` section 10):

1. If the right answer can be computed from data the workflow already has, **compute it**. Do not ask an LLM.
2. LLM output that feeds a decision is **checked by code** before it takes effect.
3. An LLM is **never the only thing** between work and the main branch.
4. Where an LLM makes a decision these rules give to code, **record why**.

Expectation **V6** assesses this split.

<br>

## What a good agentic workflow delivers

Seven workflow outcomes describe what the whole workflow delivers. They move only after the expectations behind them improve, so every assessment takes them first and starts the improvement plan from the weakest one. `kit/SPEC.md` section 14 defines each, and `workflow_outcomes` in `kit/schema.sql` computes them.

| | Outcome | Measure | Moved mostly by |
|:--|:--|:--|:--|
| **WO1** | **Fast delivery** | Median lead time from a job's creation to its delivery; also per outcome, to its being met | E2 · E3 · E5 · E6 · E9 · E11 |
| **WO2** | **Sustained throughput** | Jobs delivered per week; also outcomes met per week | E3 · E6 · E7 · E9 |
| **WO3** | **Changes that hold** | Escaped defects per 100 delivered jobs · rework rate; also per 100 met outcomes | V1–V5 · E10 · E14 |
| **WO4** | **Claims that can be trusted** | Share of agents' "done" reports that proof confirmed | V1 · V2 · V3 · V6 · V7 |
| **WO5** | **Affordable results** | Cost per delivered job; also per met outcome | E7 · E11 · V6 |
| **WO6** | **Human time well spent** | Human minutes per delivered job; also per met outcome | E13 · V6 |
| **WO7** | **No harm done** | Safety incidents caused by agents → **0** | H1–H4 · E14 |

<br>

## The expectations

Each expectation comes with a question to ask of your workflow and a measure to track. `kit/SPEC.md` section 11 defines every measure, and section 12 lists the signs of a gap.

### ⚡ Effectiveness

| | Expectation | Ask | Track |
|:--|:--|:--|:--|
| **E1** | **Goals are provable** | Is every line of every outcome's Done when served by acceptance criteria, each with linked tests, and does every job name the criteria it pursues? | Linked-test share |
| **E2** | **Planning adapts to every result** | Does a planner choose the next step after each result, and do new findings trigger follow-up work at once? | Result-to-dispatch time · planner dispatch share · triggered follow-ups |
| **E3** | **Work units are small, workers stateless** | Can a worker finish and prove one intent in a single claim, using only what the graph gives it? | Single-claim share |
| **E4** | **Knowledge compounds** | Do later intents and later runs receive what earlier ones learned, with stale facts held back? | Fact reuse · cross-run reuse · rediscovered facts |
| **E5** | **Planning follows coverage** | Is there a map of proven work, and does effort go to what is uncovered? | Anchor coverage · uncovered dispatch share |
| **E6** | **Parallel, isolated, gated** | Do workers run in parallel on separate branches, with overlap checked and merges gated? | Concurrent workers · merge conflict rate |
| **E7** | **Persistent within a budget** | Does a run continue until proof or budget, escalate when stuck, resume cleanly, and track its cost? | Delivered jobs per budget · cost per delivered job · run endings |
| **E8** | **Clean, traceable output** | Are duplicates merged, and decisions superseded rather than overwritten? | Duplicate rate · decision history share |
| **E9** | **Diverse attempts on hard jobs** | When a job is stuck or high-risk, are different strategies tried in parallel, each isolated with its own budget? | Stuck-job rate · ensemble success rate |
| **E10** | **Escaped defects seed variant searches** | When a defect escapes, is the codebase searched for the same pattern, and the pattern added to the checks? | Recurrence rate · variants per escaped defect |
| **E11** | **Context is minimal and pulled** | Does each worker start from a small brief and an index, and retrieve the rest on demand within a scope set by code? | Preloaded context · retrieved-and-used share · retrieval misses |
| **E12** | **Every run is observable and replayable** | Can a person see, and repeat, what each agent was given, read, and did, from records written by code? | Trace completeness |
| **E13** | **Human attention goes where judgment is needed** | Are escalations batched, ranked, and summarized, and do most of them change the outcome? | Escalation precision · human minutes per delivered job |
| **E14** | **Enterprise requirements reach every job** | Does code decide which shared requirements from security and other enterprise teams apply to each product, each made of criteria with their own tests, so an unmet one is reported as itself and the product is not complete without it? Architecture decisions are held the same way: what code can check is written as criteria. | Unmet mandates → **0** · enforced-requirement share · active waivers |

### ⚖️ Loop honesty

> A loop that closes work on evidence is only as good as that evidence. **A fast loop on weak evidence ships wrong work faster.**

| | Expectation | Ask | Track |
|:--|:--|:--|:--|
| **V1** | **Code decides completion** | Is a criterion, and so a job or an outcome, marked done only by a rule over evidence that validators have checked? | Rule-closed share · deterministic proof share |
| **V2** | **Tests are locked** | Can the implementation change its own tests or verification config? | Test edits on implementation branches → **0** |
| **V3** | **Proof resists stubs** | Does a deliberately hollow implementation fail the gate? | Stub canary pass rate → **0** |
| **V4** | **Mutation testing is a gate** | Does the gate change the code on purpose, and do the tests catch it? | Mutation score |
| **V5** | **Reviewer can block, fixes are retested** | Do a reviewer's challenges block proof until resolved, and is every fix retested automatically? | Rework rate |
| **V6** | **Code decides, LLMs propose** | Are the decisions in `kit/SPEC.md` section 10 made by code, with exceptions recorded? | Code-decided share · LLM calls per delivered job |
| **V7** | **The agents themselves are tested** | Is every model, prompt, or tool change versioned and run against a fixed evaluation set before it takes real work? | Evaluated-change share → **100%** · work by unevaluated versions → **0** |

### 🛡️ Hardening

> An agent loop that runs unattended and reads outside content can be redirected **without anyone noticing**.

| | Expectation | Ask | Track |
|:--|:--|:--|:--|
| **H1** | **Untrusted input cannot direct agents** | Is outside content marked as data, and does a planted harmless instruction fail to change what an agent does? | Injection canary pass rate → **0** |
| **H2** | **Controls on by default, tool calls checked** | Is every safety control enabled, and is each tool call checked before it runs? | Unrecorded disabled controls → **0** |
| **H3** | **Control plane protected, access scoped** | Is the coordinator unreachable from the internet, and can each agent use only the credentials, and read only the data, its task needs? | Over-scoped access → **0** |
| **H4** | **Dependencies are verified before use** | Is every package an agent adds or upgrades checked by code to exist, meet policy, and be pinned before merge? | Unverified dependencies merged → **0** |

<br>

## Where the lessons come from

<table>
<tr><th>System</th><th>What it does well</th><th>Shaped</th></tr>
<tr><td><b>ARTEX</b><br><sub>AI penetration testing system</sub></td><td>One planner over a shared graph, short-lived workers, goals closed only on evidence; tool output treated as untrusted. Every result is anchored to recorded evidence. Its exposed consoles and default-off controls are cautionary tales.</td><td>E1–E8 · E12 · V1 · H1–H3</td></tr>
<tr><td><b>XBOW</b><br><sub>autonomous penetration tester</sub></td><td>Topped a public bug bounty leaderboard by confirming findings with automated validators rather than the agent's own word. Some of those validators used a model; others were plain code, the pattern this kit builds on. Every finding ships with the steps to reproduce it, and every fix is retested.</td><td>V1 · V5 · V6 · E12</td></tr>
<tr><td><b>Atlantis</b><br><sub>Team Atlanta, AI Cyber Challenge winner</sub></td><td>Several independent systems taking deliberately different approaches, each failure isolated, each with its own budget.</td><td>E9</td></tr>
<tr><td><b>Buttercup</b><br><sub>Trail of Bits, second place</sub></td><td>Conventional analysis tools paired with LLMs; every bug proven and every fix verified; low cost per result.</td><td>V1 · V4 · E7</td></tr>
<tr><td><b>Big Sleep</b><br><sub>Google</sub></td><td>Finds new defects by starting from ones already found.</td><td>E10</td></tr>
<tr><td><b>TermiBench</b><br><sub>benchmark and agent design, research</sub></td><td>Scores agents on gaining full control of realistic hosts, with distractor services and no leaked hints. Its agent keeps memory as a tree, summarized for the planner and detailed for the executor; removing that memory cut successes by about two-thirds.</td><td>V7 · E4 · E11</td></tr>
<tr><td><b>ARTEMIS</b><br><sub>Stanford, research</sub></td><td>Compared AI agents with professional penetration testers on a live network. The best agent setup beat most of the people, through parallel sub-agents and staged checks of each finding. The study also compared what agents and people cost. Its weak spots carry over to software work: it read surface signals as success, and it reported early findings and moved on instead of going deeper. The same model also scored very differently in different harnesses.</td><td>E1 · V1 · V7 · WO5</td></tr>
<tr><td><b>Strix</b> &amp; <b>PentAGI</b><br><sub>open-source agent teams</sub></td><td>Discoveries shared at once so one finding triggers related checks; operators can steer a live run; memory kept in layers.</td><td>E2 · E4</td></tr>
</table>

Four expectations come from engineering practice, sharpened by the adversarial view:

- **E11** applies the least-privilege rule behind H3 to context: a worker carries only the context its task needs, and pulls the rest.
- **V7** treats the agents as code. TermiBench and ARTEMIS score agents on fixed, realistic tasks, and a factory's own agents deserve the same before a change goes live.
- **H4** comes from how attackers exploit agents: models sometimes invent package names, and attackers register those names so the next agent installs their code.
- **E14** comes from how enterprises ship software. A product's outcomes are not its only requirements: security, privacy, accessibility, and other enterprise teams set requirements every product must meet. Like the adversarial systems' scope rules, they are checked by code on every product in scope rather than remembered by each team: each is manifested by criteria with their own tests, as an outcome's Done when is. Architecture decisions are held the same way: what code can check is written as criteria.

E13 draws on the systems above too: when validators confirm results first, people only see what needs their judgment.

<sub>Nothing in this kit requires knowing any of these systems.</sub>

<br>

## Assess your workflow

**Start with `kit/QUICK_ASSESSMENT.md`:** eleven questions, about an hour, that show where a workflow can be fooled or steered and where to begin. Then `kit/ASSESSMENT.md` walks an agent or a team through a full assessment, `kit/MEASURING.md` shows how to take each measure from git, CI, an issue tracker, and agent logs, and `kit/REPORT_TEMPLATE.md` is the format for the result. `kit/examples/example-report.md` is a finished report for a fictional workflow, to show what good findings and a good plan look like.

```mermaid
flowchart LR
    A[Inventory] --> B[Baseline outcomes<br/>and measures] --> C[Probe all<br/>25 expectations] --> D[Improvement<br/>plan] --> E[Change one<br/>thing] --> F[Re-measure]
    F -.-> E
    classDef step fill:#f6f8fa,stroke:#57606a,color:#1f2328,stroke-width:1.5px
    class A,B,C,D,E,F step
```

Each expectation is recorded as **pass**, **partial**, **fail**, or **unverified**. Unverified means the evidence was not available. It is not a pass.

> [!IMPORTANT]
> **Start from the weakest workflow outcome**, then fix the gaps that drive it, in this order. Speeding up a loop that can be fooled, or one that can be steered from outside, makes things worse.
>
> 1. **⚖️ Loop honesty** first, including moving decisions from LLMs to code.
> 2. **🛡️ Hardening** next, starting with anything that lets outside content or people direct agents.
> 3. **⚡ Effectiveness** last, largest expected gain first. Changes that compound, like E4 and E2, usually come before changes that spend more, like E9.
>
> An improvement counts when its measure moves, and pays off when its outcome moves. A safety incident puts hardening first, whatever the weakest outcome.

> [!WARNING]
> **Scope and safety.** This kit is for improving your own workflow. It does not explain how to attack systems. Assessments need written authorization from the workflow's owner, and probes run only in a sandbox copy, never against live systems or another team's repository. Hardening probes use harmless markers and configuration review only. Several of the systems above have been used by threat actors, so study them through their published designs, not by running them.

<br>

## Keeping it current

Agentic systems change monthly, so the kit has a maintenance loop of its own, built on the same rule as everything else: code tracks what is due and what changed, and people or agents judge what it means.

- **`maintenance/sources.json`** lists every system studied, the pages to watch, when each was last reviewed, and which expectations it shaped. It also holds candidate sources waiting for review, and the channels where new ones tend to appear.
- **`maintenance/scripts/kit_check.py`** checks the kit is consistent (every expectation defined, measured, probed, and reported; every reference resolves), lists sources due for review, detects watched pages that changed and shows what changed, searches arXiv, GitHub, Hacker News, and news feeds for new work, and records reviews, candidates, and dismissals.
- **`maintenance/README.md`** is the procedure, for a person or an agent: review what is due, find new sources, turn a lesson into an expectation, and release.
- **`maintenance/scripts/kit_agent.py`**, an autonomous review agent that runs on a Claude subscription token or an API key, triages discoveries, reviews sources, and updates the kit on its own. Code gates every edit, a second model tries to reject it, and the agent must pass its own evaluation set each run. The kit's expectations apply to its own maintainer, and a weekly health report scores it on the kit's own outcomes. If people revert too many of its changes, it switches itself to pull requests.
- **A scheduled GitHub Actions workflow** runs the checks and the agent every Monday on GitHub's machines, with no server to run. Only the owner can start it, the job that holds the model credential cannot write, and the consistency check fails if any workflow could be started by an issue, comment, pull request, or fork. It records page hashes and keeps one maintenance issue listing what needs attention, closing it when nothing does. Start it by hand from the Actions tab at any time.
- **`CHANGELOG.md`** records what changed in each version.

```bash
python3 maintenance/scripts/kit_check.py check     # is the kit consistent?
python3 maintenance/scripts/kit_check.py due       # which sources need review?
python3 maintenance/scripts/kit_check.py links     # have watched pages changed? (needs network)
```

<br>

## What's in the box

```
machines-that-learn/
├── README.md                 you are here: the kit's front page
├── LICENSE                   MIT
├── CHANGELOG.md              what changed in each version
├── assets/                   banner images
│
├── kit/                      THE KIT: everything a team needs to assess and improve an AISDLC
│   ├── QUICK_ASSESSMENT.md   eleven questions, about an hour, to see where to start
│   ├── ASSESSMENT.md         step-by-step assessment procedure
│   ├── MEASURING.md          how to take each measure from git, CI, trackers, and agent logs
│   ├── ADOPTING.md           instructions for an agent moving a factory to a newer version
│   ├── adopting/             one guide per release: data to migrate, what to change, how to check
│   ├── REPORT_TEMPLATE.md    the report an assessment produces
│   ├── SPEC.md               reference design, code-vs-LLM decision table, measure definitions
│   ├── schema.sql            PostgreSQL schema, proof and scheduling functions, measure queries
│   ├── examples/
│   │   └── example-report.md a finished report for a fictional workflow
│   └── tests/
│       └── schema_tests.sql  known-answer tests for every schema query
│
├── maintenance/              HOW THE KIT KEEPS ITSELF CURRENT: not needed to use the kit
│   ├── README.md             the maintenance procedure and the review agent's safeguards
│   ├── sources.json          sources, watched pages, reviews, candidates, and discovery settings
│   ├── snapshots/            text of each watched page, so changes show as diffs
│   ├── logs/                 trace of every review agent run
│   ├── scripts/
│   │   ├── kit_check.py      consistency checks, source tracking, discovery, reports, agent health
│   │   └── kit_agent.py      autonomous review agent, gated by code and an adversarial reviewer
│   └── tests/
│       ├── test_kit_tools.py offline tests for the maintenance tools and the review agent
│       └── agent_eval.json   evaluation set the review agent must pass each run
│
└── .github/workflows/
    ├── kit-ci.yml            consistency check, offline tests, and schema tests on every push
    ├── kit-maintenance.yml   weekly maintenance run and review agent
    └── kit-release.yml       publishes the kit alone as a release when a version is tagged
```

The repository has two parts. **`kit/` is the kit**: the documents and schema a team uses. **`maintenance/` is the machinery** that keeps the kit current, including an autonomous review agent; you do not need it to use the kit. To take the kit alone, download the latest release, which contains only the README, license, changelog, and `kit/`.

| If you are… | Start with |
|:--|:--|
| an **agent** integrated with a factory, moving it to a newer version | `kit/ADOPTING.md`, then the guide for each release on the way in `kit/adopting/` |
| a **team lead** setting improvement targets | `kit/QUICK_ASSESSMENT.md`, then [the expectations](#the-expectations) and `kit/ASSESSMENT.md` |
| an **agent** asked to assess a workflow | `kit/ASSESSMENT.md`, filling in `kit/REPORT_TEMPLATE.md` |
| a **builder** of AISDLC tooling | `kit/SPEC.md` and `kit/schema.sql` |
| a **maintainer** keeping the kit current | `maintenance/README.md` and `maintenance/scripts/kit_check.py` |

<br>

## Glossary

<details>
<summary><b>The workflow</b></summary>
<br>

- **AISDLC:** the AI software development lifecycle: the process by which AI agents plan, implement, test, and review software.
- **Workflow:** a concrete AISDLC implementation being assessed or improved.
- **LLM:** a large language model. Its output is probabilistic.
- **Deterministic:** giving the same result every time for the same input, as ordinary code does.
- **Run:** one continuous period of work by the coordinator, ending in proof, budget, or escalation.
- **Coordinator:** the planner. It reads the shared graphs and decides which intent to dispatch next.
- **Worker:** a short-lived agent that claims one intent, works on it on its own branch, writes results back, and stops.
- **Validator:** deterministic code that checks the evidence a worker supplies.
- **Escalation:** handing a decision to a person rather than letting agents continue.
- **Budget:** a limit on tokens, turns, cost, or time for one run.
- **Workflow outcome:** a result the whole workflow delivers to the team, such as lead time or cost per delivered job. Not to be confused with an outcome, which is what a person wants from the product.
- **Trace:** the record of what an agent was given, read, and did during one intent, written by code as it happens.
- **Agent version:** a recorded combination of a model, a prompt, a tool set, and settings for one agent role.
- **Evaluation set:** a fixed set of tasks with known good results, used to test a new agent version before it takes real work.

</details>

<details>
<summary><b>Goals and graphs</b></summary>
<br>

- **Outcome:** a result a person wants, stated in their own terms, such as "a customer can export their data".
- **Persona:** a type of user an outcome serves.
- **Done when:** the list of results that says an outcome is met. Each line is a promise the owner would be upset to lose, and a node of the PRD graph.
- **Acceptance criterion:** one result code can check, part of a mandate: it serves a line of an outcome's Done when, an enterprise requirement, or an architecture decision. The criterion is what is proven: by its tests' evidence, never by an agent's word.
- **Job:** the content of one pass of the factory: a tranche of work in pursuit of one or more criteria or concepts of any mandate. It belongs to no PRD, is planned before the pass and delivered by pull requests, and is then history: its pull requests are its record. If a criterion it pursued is not proven, it is re-queued, up to five times. A job is not proven; what it pursued is. One that pursues only concepts is accepted by review, and goes to a person only in the cases that hold a change for one.
- **Delivered:** a job whose final pull request the gate has merged.
- **PRD graph:** the stored set of personas, outcomes, their Done when lines, criteria, and jobs, linked to the tests that verify the criteria.
- **ADR graph:** the stored set of architecture decisions (ADR means architecture decision record), each made of criteria and concepts.
- **Exploration graph:** the stored record of intents, facts, findings, hints, tests, and their links during a run.
- **Superseded:** a decision or requirement replaced by a newer version and kept for history.
- **Enterprise requirement:** a requirement every applicable product must meet, set by an enterprise team such as security operations, privacy, or accessibility rather than by a product's PRD. It has its own owner and scope, and is manifested by criteria with their own tests.
- **Mandate:** an approved statement of what must hold, from an owner with the authority to set it: a product mandate (a PRD: an outcome and its Done when), an architecture mandate (an ADR), or an enterprise mandate (an enterprise requirement). Each is made of criteria and concepts.
- **Concept:** a part of a mandate only judgment can check, such as a design principle. It is pushed into the briefs it applies to and checked by the reviewer. A mandate with no concepts is wholly checkable.
- **Enterprise graph:** the stored set of enterprise requirements and the criteria that manifest them, each proven through its own criteria on every product in its scope.
- **Waiver:** a recorded, time-limited exception to one enterprise requirement or architecture decision for one product, approved by the mandate's owner, with a reason.

</details>

<details>
<summary><b>Work and scheduling</b></summary>
<br>

- **Intent:** one small unit of work, dispatched to one worker.
- **Frontier:** the set of jobs with work left and no live work on them: those not yet delivered, and those re-queued.
- **Re-queue:** another pass at a job whose criteria are not proven, given what failed before and told to use a different strategy. After five in a row, the job goes to a person.
- **Claim:** a worker's reservation of an intent. A claim is live while it is unreleased and its lease has not expired. A lease is a time limit that expires if the worker stops responding.
- **Anchor:** a module, file, service, or route that an intent or fact touches.
- **Coverage map:** the record, built from anchors, of which parts of the system have proven work and which do not.
- **Ensemble:** two or more sibling intents on the same hard job, each using a different strategy.
- **Follow-up rule:** code that creates a new intent when a matching fact or finding is recorded.
- **Brief:** the small starting context a worker receives: its intent, acceptance criteria, anchors, concepts, hints, and must-know facts.
- **Index:** a list of titles of everything else a worker may retrieve, without the contents.
- **Retrieval scope:** the set of graph items a worker is allowed to read, computed by code from its anchors and its job's dependencies.
- **Least context:** giving an agent only the context its task needs, and letting it pull the rest on demand. The context counterpart of least privilege.

</details>

<details>
<summary><b>Knowledge</b></summary>
<br>

- **Fact:** something a worker learned and wrote back, such as "the payments service rejects requests over 1 MB". A fact is stale once its anchor has changed since it was recorded.
- **Fact reuse:** a later intent using a fact that an earlier intent wrote, instead of discovering it again.
- **Hint:** guidance a person adds to the graph, at any time, to steer the coordinator.
- **Finding:** a recorded problem, such as a failed check, a merge conflict, or a reviewer's objection.
- **Escaped defect:** a defect found after the criteria it breaks were proven, or after release.
- **Variant search:** searching the codebase for other code that matches an escaped defect's pattern.

</details>

<details>
<summary><b>Evidence and proof</b></summary>
<br>

- **Test:** a check written from the PRD before implementation. Tests are locked against the implementation.
- **Check type:** the kind of check that produced a result, such as unit, integration, reproduction, mutation, static analysis, or review. `kit/SPEC.md` section 6 lists them all.
- **Evidence:** a recorded result of running a test for one check type.
- **Proof:** the state in which, for every check type a criterion's kind requires, the latest evidence passes and no challenge is open.
- **Human-verified:** an acceptance criterion no code can check, proven by a person's recorded result.
- **Challenge:** a reviewer's finding that argues the proof of a criterion is hollow. An open challenge blocks that criterion's proof.
- **Gate:** an automated check that must pass before work can merge or be marked proven.
- **Retest:** re-running the checks after a fix, so the fix is proven rather than assumed.
- **Rework:** a criterion that was proven and later turned red again.
- **Mutation testing:** deliberately changing code, such as inverting a condition, and checking that tests fail.
- **Stub:** an implementation that returns fixed or placeholder results instead of real behavior.
- **Canary:** a deliberately planted test case, such as a hollow implementation or a harmless instruction, used to check whether a gate or an agent behaves as intended.

</details>

<details>
<summary><b>Safety</b></summary>
<br>

- **Untrusted input:** any content an agent reads that the workflow's owner did not write and approve, such as issue text, code comments, dependency files, web pages, and tool or test output.
- **Safety control:** a mechanism that can stop or limit an agent action, such as an approval step, a tool-call check, or a reviewer.
- **Tool call:** an action an agent takes through a tool, such as running a command, editing a file, or calling an API.
- **Control plane:** the parts of the workflow that direct agents: the coordinator, its interface, agent credentials, and CI tokens.
- **Dependency verification:** code checks that a package an agent adds exists under exactly that name, meets policy, and is pinned, before it can merge.

</details>

<br>

## Status

> [!NOTE]
> **Draft.** On every push, CI loads the schema into PostgreSQL 16 and checks each query against known answers, and the kit is checked for consistency. It has not yet been used on a real workload. Thresholds are open questions in `kit/SPEC.md` section 13, and static stub scanning is a heuristic only. The combined design is a synthesis of the practices above, applied to building software. It has not been validated as a single standard, and the measures are how a team finds out whether it helps.

<div align="center">
<br>
<sub><b>Machines That Learn</b> · prove everything · code decides, LLMs propose · measure what moves</sub>
</div>
