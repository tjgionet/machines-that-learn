# Changelog

## 0.2.0, 2026-12-11

**Added**

- Workflow outcomes WO1 to WO7: what a good agentic workflow delivers, from lead time to safety incidents. Assessments take them first and start the improvement plan from the weakest one. Defined in SPEC.md section 14 and computed by `workflow_outcomes` in `schema.sql`.
- E12, every run is observable and replayable. Shaped by XBOW (findings ship with reproduction steps) and ARTEX (results anchored to recorded evidence).
- E13, human attention goes where judgment is needed.
- V7, the agents themselves are versioned and evaluated before a change takes real work.
- H4, dependencies are verified before use, against invented and look-alike package names.
- Maintenance loop: `MAINTAINING.md`, the `sources.json` registry, and `scripts/kit_check.py` for consistency checks, review scheduling, and change detection on watched pages.
- Candidate sources ARTEMIS and TermiBench, found while building the maintenance loop.

**Schema**

- New tables `agent_versions`, `tool_calls`, `escalations`, and `dependency_changes`. Claims record the agent version and the worker's own report of success.
- New measures `trace_completeness`, `escalation_precision`, `unevaluated_work`, `job_proven_at`, and `workflow_outcomes`.

**Tested** on PostgreSQL 16 against sample data with known answers. `kit_check.py check` passes.

## 0.1.0, 2026-12-10

First version: expectations E1 to E11, V1 to V6, and H1 to H3; the reference design, schema, assessment procedure, and report template. Drawn from ARTEX, XBOW, Atlantis, Buttercup, Big Sleep, Strix, and PentAGI.
