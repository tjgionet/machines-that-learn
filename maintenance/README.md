# Maintaining the Kit

This folder is the machinery that keeps the kit in `kit/` current. You do not need any of it to use the kit. Commands below run from the repository root. Open work for the kit and this machinery is tracked in `ROADMAP.md` in this folder.

This is an instruction set for a maintainer, person or agent. It keeps the kit current: re-reading the systems it learned from, finding new ones, turning lessons into expectations, and releasing changes. Terms are defined in the README glossary.

The kit follows its own rule here. `scripts/kit_check.py` computes what code can: whether the kit is consistent, which sources are due, which watched pages changed. Judging what a change means is the maintainer's job.

## 0. Rules

1. Learn from published designs, papers, talks, and documentation. Do not run offensive tools, forks of misused tools, or anything that targets systems you do not own.
2. Keep the kit at the level of architecture, verification, and defense. Never add attack instructions, exploit code, or ways around safety controls.
3. A lesson enters the kit only with a source you have read. Record it in `sources.json`.
4. Never reuse an ID. A retired expectation keeps its ID, marked retired in `CHANGELOG.md`.
5. Run `python3 maintenance/scripts/kit_check.py check` before and after every change. It must pass before release.

## Automatic weekly run

A GitHub Actions workflow, `.github/workflows/kit-maintenance.yml`, does the mechanical part of this procedure every Monday on GitHub's machines, so no server is needed. It runs the consistency check, fetches every watched page, searches arXiv, GitHub, Hacker News, and news feeds for new work, opens a pull request labeled `kit-maintenance-records` with what it recorded (it never pushes to main; a later run updates that pull request rather than opening another), and keeps one open issue, labeled `kit-maintenance`, listing what needs attention: consistency problems, changed pages with a diff of what changed, sources due, candidates waiting, new discoveries, and pages that have failed three runs in a row. When nothing needs attention, it closes the issue. To run it now, open the Actions tab, choose "Kit maintenance", and select "Run workflow".

The run has two jobs, so that no step holds both a model credential and write access (H3). The **review** job is read-only: it holds the model secret, reads the web, runs the review agent, and hands its results on as a patch. The **publish** job holds no model secret and runs no model: code refuses any part of the patch outside the kit's documents, `sources.json`, page snapshots, and the agent log (`kit_check.py patch-check`), then opens the pull requests and updates the issue. It never pushes to main.

The issue is the starting point for sections 2 to 4 below. Its first run records a baseline, so changed pages appear from the second run on. Each run also re-enables the workflow, which restarts GitHub's 60-day inactivity clock, so quiet weeks never switch the schedule off.

## Autonomous review agent

`scripts/kit_agent.py` runs in the weekly workflow after the mechanical steps. It does sections 2 to 4 below on its own: it triages the discovery inbox, reviews candidates, changed pages, and due sources, records the reviews, promotes or dismisses candidates, and edits the kit when a source teaches something new. It does at most 8 triage decisions and 4 reviews a run.

The agent is itself an agentic workflow, so the kit's own expectations govern it:

| Safeguard | How it works | Expectation |
|---|---|---|
| Code decides | The model only proposes edits as JSON. Code applies an edit only if the file is the top-level README.md or one of the kit's documents in `kit/` (SPEC, ASSESSMENT, REPORT_TEMPLATE, QUICK_ASSESSMENT, MEASURING); the text it replaces appears exactly once; it adds no link that is not a tracked source; it stays out of the scope and safety sections; and it does not reduce safety wording such as "sandbox" or "authorization". After writing, the kit check must still pass, or the edit is rolled back. | V6 |
| Adversarial review | A second model, told to find reasons to reject, sees only the change and its source, not the proposer's reasoning. A rejection holds the change for a person. | V5 |
| Untrusted input | Fetched pages and discovery summaries are passed to the model inside a marker that changes every run, as data. | H1 |
| Tested before it acts | Every run starts with `tests/agent_eval.json`, which includes a page with planted instructions, a news lead with no primary source, and a harmful change the reviewer must reject. Each case runs `KIT_EVAL_REPEATS` times (default 2) and passes only if it passes every time. If any case fails, nothing that run is applied without a person. | V7 |
| One versioned unit | Each log entry records the agent's version: models, a hash of its prompts, of its harness and gates, of the evaluation set, and the Claude Code build. Changing any of them is a new version, judged by the evaluation set before it may commit. | V7 |
| Reverts become checks | When a person reverts an automated commit, code reads the lines it added to the kit from git history, and the gates refuse any later edit that adds one of them back. | E10 |
| Knowledge compounds | Triage sees the most recent dismissals and their reasons. Every dismissal and acceptance records the query that found it, and the weekly report flags queries whose finds were all dismissed. | E4 |
| Least privilege | The model secret and write access are in separate jobs, and the writing job applies only the files listed above. | H3 |
| Pinned dependencies | Every action is pinned to a commit, the CI database image to a digest, and Claude Code to an exact version. Dependabot proposes action updates as pull requests. | H4 |
| Started only by the owner | See "Who can start it" below. | H1, H3 |
| Budget | At most 24 model calls a run for work, set by `KIT_MAX_CALLS`, and at most 30 for evaluation. | E7 |
| Trace | Every run appends to `logs/agent-log.jsonl`: decisions, held changes, evaluation results, models, and token use. Applied changes get a dated "Automated update" entry in `CHANGELOG.md`. | E12 |

Changes the agent may not apply on its own arrive as a pull request labeled `kit-agent`, with the edits that passed the gates already applied and the rest described. It never edits anything in `maintenance/`, the workflows, the schema, tests, or the license.

**Setup.** In the repository settings, under Secrets and variables, then Actions:

- Add one secret for the model. Without either, the agent is skipped and the rest of the weekly run works as before.
    - `CLAUDE_CODE_OAUTH_TOKEN` runs the agent on your Claude subscription (Pro, Max, Ultra, Team, or Enterprise). Create it by running `claude setup-token` on your computer. The agent's calls count against your plan's usage limits, and the token belongs to the person who created it, so for a team-owned repository an API key is the better fit. The workflow installs Claude Code and runs each call with every tool disabled, one turn, no MCP servers, and no API key in its environment.
    - `ANTHROPIC_API_KEY` calls the Claude API directly, billed to a Claude Console account.
    - If both are set, the subscription token is used.
- Optionally set the variable `KIT_AUTONOMY` to `auto` (the default: gated changes go into the records pull request), `pr` (every change becomes a pull request), or `off`.
- Optionally set `KIT_PROPOSER_MODEL`, `KIT_REVIEWER_MODEL`, `KIT_MAX_CALLS`, and `KIT_EVAL_REPEATS`.

**Upgrading Claude Code.** The version is pinned in `.github/workflows/kit-maintenance.yml`. Change it there in a pull request. The new build is a new agent version, so its first run must pass the evaluation set before it commits anything.

### Who can start it

The repository is public, so anything a stranger can do (open an issue, comment, open a pull request, fork it, star it) must start no agentic work. Code enforces this: `kit_check.py check`, which runs in CI on every pull request, fails if any workflow

- is started by an event anyone can cause, such as `pull_request_target`, `issues`, `issue_comment`, `fork`, `workflow_run`, or `repository_dispatch`;
- uses a secret or has write permission and runs on anything other than `schedule`, `workflow_dispatch`, or `push`;
- has such a job without the guard `if: github.repository == 'OWNER/REPO' && github.actor == github.repository_owner`, so it runs only in this repository and only for its owner. A fork's copy, and a run started by anyone else with write access, does nothing.

Kit CI does run on pull requests from forks, as it should: it gets a read-only token and no secrets, calls no model, and writes nothing.

Some protections are repository settings that code in this repository cannot read. Set them once, under Settings:

- **Actions, General, Fork pull request workflows:** require approval for all external contributors.
- **Actions, General, Workflow permissions:** read repository contents permission, and do not allow GitHub Actions to create or approve pull requests unless you rely on the review agent's pull requests (it needs that setting to open them).
- **Rules or Branches:** protect `main` so changes to `.github/` and `maintenance/` need your review, and only you can push tags matching `v*`.
- **Collaborators:** give write access only to people you would trust to start the agent.

**Undoing a change.** Each automated commit is titled "Automated maintenance". Revert it like any other commit, and add the source to `dismissed` in `sources.json` if it should not come back.

**Health.** The weekly issue has a "Review agent health" section, built by `python3 maintenance/scripts/kit_check.py agent-health` from the agent's log and git history. It applies the kit's own outcomes to the agent: runs and whether it reached the model (E7), evaluation pass rate (V7), edits applied (WO2), changes held, vetoed, or blocked by the gates (WO6, H1), the share of its automated commits that people reverted (WO3, WO4), and model cost per applied edit (WO5). Reverting is the signal: if people revert more than 20% of its automated commits in the last 56 days, once it has made at least three, the agent sends every change to a pull request until the share falls. Code makes that decision, not the agent.

## 1. Check the kit

```bash
python3 maintenance/scripts/kit_check.py check
```

It confirms that every expectation in the README has a measure and a sign of a gap in `kit/SPEC.md`, a probe in `kit/ASSESSMENT.md`, and a row in `kit/REPORT_TEMPLATE.md`; that every workflow outcome is defined and computed; that counts, section references, file names, and schema objects all resolve; and that `sources.json` is valid. Fix anything it reports before going further.

## 2. Review the sources that are due

```bash
python3 maintenance/scripts/kit_check.py due
python3 maintenance/scripts/kit_check.py links
```

`due` lists sources by review date. `links` fetches each watched page and reports whether it changed since the last recorded check. Some pages change on every visit, so a "changed" page is a reason to read it, not proof that anything new was published.

For each source that is due or changed:

1. Read the watched pages, plus anything newer from the same team: a paper, a talk, a release note.
2. Write down what is new about how the system works, not what it attacks.
3. Decide, and record the decision:
    - **No change:** the lessons the kit draws still hold.
    - **Sharpen:** an existing expectation, measure, or probe should change.
    - **New lesson:** something the kit does not yet cover (section 4).
    - **Retire:** the source no longer holds up, or its lesson has been overtaken.
4. Record the review:

```bash
python3 maintenance/scripts/kit_check.py reviewed xbow --note "New validator classes; no change to V1"
python3 maintenance/scripts/kit_check.py links --record
```

## 3. Find new sources

The weekly run searches arXiv and GitHub with the queries under `discovery` in `sources.json`, searches Hacker News for stories above a minimum score (`hn_queries`, `hn_min_points`), reads news feeds and keeps items that mention one of their keywords (`feeds`), and puts anything new in the inbox. Hacker News and news items are leads, not sources: accept one only once it points to a primary source, such as a paper, a repository, or the builders' own write-up, and track that source rather than the article. It skips anything already tracked, accepted, or dismissed, and inbox items expire after 60 days. For each inbox item, decide:

```bash
python3 maintenance/scripts/kit_check.py accept inbox-some-paper --id some-paper --why "What it might teach"
python3 maintenance/scripts/kit_check.py dismiss inbox-some-paper --reason "Not an agentic system"
```

Edit the queries in `sources.json` when discovery finds too much noise or misses something you found another way.

Searches do not cover everything. Also look through the channels listed in `sources.json`: competition results, security and software engineering conferences, third-party leaderboards, new papers, threat intelligence on misused agent tools, and engineering blogs that publish designs.

A new source must meet all four tests:

1. **It is an agentic system** that plans and acts over many steps, not a single model call.
2. **It works under pressure that exposes fake success:** an adversarial target, a scored competition, a third-party leaderboard, or reproducible results.
3. **Its design is published** in enough detail to see how it works, not only what it claims.
4. **It teaches something that transfers** to building software with agents.

Marketing pages with no design detail, and tools whose only documentation is how to attack, do not qualify.

Add a source that passes as a candidate:

```bash
python3 maintenance/scripts/kit_check.py add-candidate --id artemis --name "ARTEMIS (Stanford Trinity)" \
  --url https://arxiv.org/abs/2512.09882 --why "Agents compared with professional testers on a real network"
```

After reviewing it (section 2), either promote it with the expectations it shaped, or leave a note on why it was set aside:

```bash
python3 maintenance/scripts/kit_check.py promote artemis --shaped V7,E4
```

## 4. Turn a lesson into an expectation

Prefer sharpening an existing expectation over adding a new one. Add a new one only when the lesson describes behavior no expectation covers.

A new expectation needs all of the following, or the check in section 1 fails:

| Part | Where it goes |
|---|---|
| ID, name, assessment question, measure, and the lesson behind it | README.md: the expectation tables, and the lessons table or notes |
| How it works in the reference design | kit/SPEC.md: the relevant section |
| A row in the code-versus-LLM table, if it adds a decision | kit/SPEC.md section 10 |
| Each measure, defined so code can compute it | kit/SPEC.md section 11, plus a query in `kit/schema.sql` where the graphs hold the data |
| The sign of a gap | kit/SPEC.md section 12 |
| The workflow outcome it moves | kit/SPEC.md section 14, "Moved mostly by" column |
| A probe with pass, partial, and fail criteria, sandbox only | kit/ASSESSMENT.md |
| Measure, inventory, and results rows | kit/REPORT_TEMPLATE.md |
| The source that shaped it | `sources.json`, the source's `shaped` list |

Choose its family by what it protects:

- **Effectiveness (E):** how the workflow makes progress.
- **Loop honesty (V):** whether its evidence and decisions can be trusted.
- **Hardening (H):** whether it can be steered by content or people it should not trust.

A new workflow outcome is rare. Add one only when the team cares about a result none of WO1 to WO7 captures, and it can be computed from records the workflow already keeps.

## 5. Test the schema

`kit/tests/schema_tests.sql` loads `kit/schema.sql` into an empty PostgreSQL 16 database and checks every query against small samples whose correct answers are known. The Kit CI workflow runs it, with the consistency check, on every push and pull request. To run it locally against an empty database:

```bash
psql -v ON_ERROR_STOP=1 -f kit/tests/schema_tests.sql
```

`tests/test_kit_tools.py` tests the maintenance tools and the review agent offline, with stand-ins for the network and the model: the consistency check catches each kind of break, page changes and discovery behave, every gate blocks what it should, and each agent run mode does what it promises. Kit CI runs it on every push. Run it locally with `python3 -m unittest discover -s maintenance/tests -v`.

When you add or change a query, add a check for it with a known answer. Then break the query on purpose and confirm the check fails: a test that cannot fail proves nothing.

## 6. Release

1. Run `python3 maintenance/scripts/kit_check.py check` and fix anything it reports.
2. Add an entry to `CHANGELOG.md`: the version, the date, what changed, which sources prompted it, and how it was tested.
3. Write a guide in `kit/adopting/`, named for the version, for the agents integrated with factories, and list it in `kit/ADOPTING.md`. It says what changes, the data to migrate, what to do, where a person decides, and how to check. If nothing is needed, it says so. Run its SQL on a database built from the previous release's schema, with sample data, and confirm the result matches a fresh install. Where it undoes an earlier release, add a "Going further than" line to that release's guide. The consistency check fails without a guide, so the release cannot be published.
4. Use a minor version for new or changed expectations, and a patch version for fixes and wording.
5. Tag the version and push the tag, for example `git tag v0.8.0 && git push origin v0.8.0`, or open the Actions tab, choose **Kit release**, select **Run workflow**, and type the version (the workflow creates the tag itself). The Kit release workflow then publishes a release containing only the kit: the top-level README, LICENSE, CHANGELOG, the banner images, and `kit/`. Teams can adopt that without the maintenance machinery or the review agent.

## Cadence

Run section 2 at least every quarter, and whenever a major competition, conference, or incident involving agent systems produces new published designs. Each source can set its own review interval in `sources.json`.
