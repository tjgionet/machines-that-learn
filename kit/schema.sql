-- AISDLC schema (PostgreSQL 16). Draft; tested on sample data, not yet on a real workload.
-- Terms are defined in README.md. Edge directions are defined in SPEC.md section 2.

CREATE TABLE nodes (
  id          UUID PRIMARY KEY,
  graph       TEXT NOT NULL CHECK (graph IN ('prd', 'adr', 'exploration', 'enterprise')),
  kind        TEXT NOT NULL,
  status      TEXT NOT NULL DEFAULT 'open'
                CHECK (status IN ('open', 'proven', 'failed', 'superseded')),
  title       TEXT,
  payload     JSONB NOT NULL DEFAULT '{}',   -- acceptance criteria, rationale, and so on
  created_by  TEXT,                          -- agent name or 'human'
  run_id      UUID,                          -- run that created the node (SPEC.md section 2)
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  version     INT NOT NULL DEFAULT 1,
  CHECK (
    (graph = 'prd' AND kind IN ('persona', 'outcome', 'done_when', 'criterion', 'concept', 'job')) OR
    (graph = 'adr' AND kind IN ('decision', 'criterion', 'concept')) OR
    (graph = 'enterprise' AND kind IN ('requirement', 'criterion', 'concept')) OR
    (graph = 'exploration' AND kind IN ('intent', 'fact', 'finding', 'hint', 'test', 'digest'))
  )
);

CREATE TABLE edges (
  id          UUID PRIMARY KEY,
  src         UUID NOT NULL REFERENCES nodes(id),
  dst         UUID NOT NULL REFERENCES nodes(id),
  kind        TEXT NOT NULL CHECK (kind IN (
                'spawns', 'proves', 'requires', 'constrains',
                'challenges', 'supersedes', 'derived_from', 'yields', 'uses',
                'triggers', 'variant_of', 'inherits',
                'part_of', 'serves', 'pursues', 'holds')),
  created_by  TEXT,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Anchors tie a node to the module, file, service, or route it touches.
CREATE TABLE anchors (
  node_id     UUID NOT NULL REFERENCES nodes(id),
  asset_ref   TEXT NOT NULL,
  PRIMARY KEY (node_id, asset_ref)
);

-- Claims. A claim is live while released_at IS NULL and lease_until > now().
-- Agent versions (SPEC.md section 6, V7). A new version must pass its evaluation set before it takes work.
CREATE TABLE agent_versions (
  id            UUID PRIMARY KEY,
  role          TEXT NOT NULL,               -- product owner, testing agent, worker, reviewer, ...
  model         TEXT NOT NULL,               -- pinned model identifier
  prompt_sha    TEXT NOT NULL,
  tools_sha     TEXT NOT NULL,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  evaluated_at  TIMESTAMPTZ,
  eval_score    NUMERIC(6,4),                -- share of the evaluation set passed
  eval_passed   BOOLEAN                      -- NULL until evaluated
);

CREATE TABLE claims (
  id                UUID PRIMARY KEY,
  intent_id         UUID NOT NULL REFERENCES nodes(id),
  worker_id         TEXT NOT NULL,
  agent_version     UUID REFERENCES agent_versions(id),
  branch            TEXT NOT NULL,
  claimed_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
  lease_until       TIMESTAMPTZ NOT NULL,
  released_at       TIMESTAMPTZ,
  reported_success  BOOLEAN                  -- the worker's own report; checked against proof for WO4
);

-- Evidence: one row per run of one test for one check type.
CREATE TABLE evidence (
  id          UUID PRIMARY KEY,
  test_node   UUID NOT NULL REFERENCES nodes(id),
  check_type  TEXT NOT NULL CHECK (check_type IN (
                'unit', 'integration', 'e2e', 'reproduction', 'mutation',
                'static', 'type_check', 'fuzz', 'review', 'coverage',
                'stub_scan', 'human')),       -- SPEC.md section 6
  run_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  passed      BOOLEAN NOT NULL,
  artifact    TEXT,                          -- log, report, or commit SHA
  summary     TEXT
);
CREATE INDEX evidence_latest ON evidence (test_node, check_type, run_at DESC);

-- Waivers (SPEC.md section 6, E14). One criterion, one inherited mandate (an enterprise requirement or an
-- architecture decision with criteria), approved by the mandate's owner, with an expiry. An expired waiver no
-- longer counts.
CREATE TABLE waivers (
  id              UUID PRIMARY KEY,
  criterion_id    UUID NOT NULL REFERENCES nodes(id),
  mandate_id      UUID NOT NULL REFERENCES nodes(id),
  approved_by     TEXT NOT NULL,             -- the mandate's owner
  reason          TEXT NOT NULL,
  expires_at      TIMESTAMPTZ NOT NULL,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Deliveries (SPEC.md section 4). A job is one pass of the factory; it is delivered by pull requests. The gate
-- records each one it merges; the one marked final completes the job. Nothing records whether a job is proven:
-- criteria, mandates, and outcomes are proven.
CREATE TABLE deliveries (
  id          UUID PRIMARY KEY,
  job_id      UUID NOT NULL REFERENCES nodes(id),
  pr          TEXT NOT NULL,                 -- the pull request's address
  final       BOOLEAN NOT NULL DEFAULT false,
  merged_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Per-run budgets.
CREATE TABLE budgets (
  run_id        UUID PRIMARY KEY,
  token_cap     BIGINT,
  tokens_used   BIGINT NOT NULL DEFAULT 0,
  turn_cap      INT,
  turns_used    INT NOT NULL DEFAULT 0,
  cost_cap      NUMERIC(12,2),                 -- in the team's currency
  cost_used     NUMERIC(12,2) NOT NULL DEFAULT 0,
  deadline      TIMESTAMPTZ
);

-- Latest run of each check type for each test.
CREATE VIEW latest_test_check AS
SELECT DISTINCT ON (ev.test_node, ev.check_type)
       ev.test_node, ev.check_type, ev.passed
FROM evidence ev
ORDER BY ev.test_node, ev.check_type, ev.run_at DESC;

-- Proof (SPEC.md section 7). A criterion is what is proven. First, tested: for every required check type, at least
-- one test proving it passed at its latest run and none failed, and no challenge on it is open.
CREATE FUNCTION tested_criterion_ids(required_checks TEXT[]) RETURNS SETOF UUID
LANGUAGE sql STABLE AS $$
  SELECT c.id
  FROM nodes c
  WHERE c.kind = 'criterion' AND c.status <> 'superseded'
    AND NOT EXISTS (
      SELECT 1 FROM edges ch JOIN nodes f ON f.id = ch.src
      WHERE ch.kind = 'challenges' AND ch.dst = c.id AND f.status = 'open')
    AND NOT EXISTS (
      SELECT 1 FROM unnest(required_checks) AS rq(check_type)
      WHERE NOT EXISTS (
          SELECT 1 FROM edges p JOIN latest_test_check l ON l.test_node = p.src
          WHERE p.kind = 'proves' AND p.dst = c.id
            AND l.check_type = rq.check_type AND l.passed)
        OR EXISTS (
          SELECT 1 FROM edges p JOIN latest_test_check l ON l.test_node = p.src
          WHERE p.kind = 'proves' AND p.dst = c.id
            AND l.check_type = rq.check_type AND NOT l.passed));
$$;

-- Mandates (SPEC.md section 2). A product mandate (an outcome, through its Done when lines), an architecture
-- decision, and an enterprise requirement are each made of criteria, which code checks, and concepts, guidance only
-- judgment can check. A decision with at least one criterion, and a requirement that is not guidance only, are
-- proven through their criteria (an empty requirement is unserved until its criteria are written). Each is unserved
-- when no criterion serves it; replaced when every criterion serving it is superseded; met when at least one
-- criterion that is not superseded serves it and every such criterion is tested; otherwise unmet. The criteria of a
-- decision or requirement inherit nothing, so a mandate's status never depends on itself.
CREATE FUNCTION mandate_status(required_checks TEXT[])
RETURNS TABLE (mandate_id UUID, kind TEXT, status TEXT)
LANGUAGE sql STABLE AS $$
  SELECT d.id, d.kind,
    CASE
      WHEN NOT EXISTS (SELECT 1 FROM edges s WHERE s.kind = 'serves' AND s.dst = d.id) THEN 'unserved'
      WHEN NOT EXISTS (SELECT 1 FROM edges s JOIN nodes c ON c.id = s.src
                       WHERE s.kind = 'serves' AND s.dst = d.id AND c.status <> 'superseded') THEN 'replaced'
      WHEN EXISTS (SELECT 1 FROM edges s JOIN nodes c ON c.id = s.src
                   WHERE s.kind = 'serves' AND s.dst = d.id AND c.status <> 'superseded'
                     AND c.id NOT IN (SELECT tested_criterion_ids(required_checks))) THEN 'unmet'
      ELSE 'met'
    END
  FROM nodes d
  WHERE (d.kind = 'decision' AND d.status <> 'superseded'
         AND EXISTS (SELECT 1 FROM edges s WHERE s.kind = 'serves' AND s.dst = d.id))
     -- A requirement exists to be met: it is proven through its criteria unless it is guidance only.
     OR (d.kind = 'requirement' AND d.status <> 'superseded'
         AND (EXISTS (SELECT 1 FROM edges s WHERE s.kind = 'serves' AND s.dst = d.id)
              OR NOT EXISTS (SELECT 1 FROM edges p JOIN nodes k ON k.id = p.src AND k.kind = 'concept'
                             WHERE p.kind = 'part_of' AND p.dst = d.id)));
$$;

-- A criterion of a product mandate is proven when it is tested and every mandate it inherits is met, or waived by
-- that mandate's owner for this criterion. A decision's or requirement's criterion is proven when it is tested.
-- Example call: SELECT * FROM proven_criterion_ids('{integration,mutation,review}');
CREATE FUNCTION proven_criterion_ids(required_checks TEXT[]) RETURNS SETOF UUID
LANGUAGE sql STABLE AS $$
  WITH base AS (
    SELECT t.id
    FROM tested_criterion_ids(required_checks) t(id)
    WHERE NOT EXISTS (
      SELECT 1 FROM edges h
      JOIN mandate_status(required_checks) m ON m.mandate_id = h.dst
      WHERE h.kind = 'inherits' AND h.src = t.id AND m.status <> 'met'
        AND NOT EXISTS (SELECT 1 FROM waivers w
                        WHERE w.criterion_id = t.id AND w.mandate_id = h.dst AND w.expires_at > now()))),
  -- A criterion that holds earlier mandates (an outcome's "everything else still works") has no test of its own:
  -- each held mandate's criteria that hold nothing themselves, serving the mandate or one of its lines.
  held AS (
    SELECT h.src AS holder, h.dst AS mandate, c.id AS criterion
    FROM edges h
    JOIN edges s ON s.kind = 'serves'
      AND (s.dst = h.dst OR s.dst IN (SELECT l.src FROM edges l WHERE l.kind = 'part_of' AND l.dst = h.dst))
    JOIN nodes c ON c.id = s.src AND c.kind = 'criterion' AND c.status <> 'superseded'
    WHERE h.kind = 'holds'
      AND NOT EXISTS (SELECT 1 FROM edges x WHERE x.kind = 'holds' AND x.src = c.id))
  SELECT id FROM base
  UNION
  SELECT h.src
  FROM edges h JOIN nodes c ON c.id = h.src AND c.status <> 'superseded'
  WHERE h.kind = 'holds'
  GROUP BY h.src
  HAVING bool_and(EXISTS (SELECT 1 FROM held x WHERE x.holder = h.src AND x.mandate = h.dst)
                  AND NOT EXISTS (SELECT 1 FROM held x WHERE x.holder = h.src AND x.mandate = h.dst
                                    AND x.criterion NOT IN (SELECT id FROM base)));
$$;

-- A job is delivered when the gate has merged its final pull request. A job is not proven: what it pursued is.
CREATE FUNCTION delivered_job_ids() RETURNS SETOF UUID
LANGUAGE sql STABLE AS $$
  SELECT DISTINCT d.job_id FROM deliveries d WHERE d.final;
$$;

-- A line of an outcome's Done when is met when at least one criterion that is not superseded serves it, and every
-- such criterion is proven. A line whose every criterion is superseded was answered by a later outcome: it is
-- replaced, not met, and does not hold its outcome back. A line's criteria are proven with the mandates they
-- inherit. An outcome is met when it has a line and every line that is not replaced is met. The product is complete
-- when every required outcome is met.
-- Example call: SELECT * FROM met_outcome_ids('{integration,mutation,review}');
CREATE FUNCTION done_when_status(required_checks TEXT[])
RETURNS TABLE (done_when_id UUID, outcome_id UUID, status TEXT)
LANGUAGE sql STABLE AS $$
  SELECT d.id, o.dst,
    CASE
      WHEN NOT EXISTS (SELECT 1 FROM edges s WHERE s.kind = 'serves' AND s.dst = d.id) THEN 'unserved'
      WHEN NOT EXISTS (SELECT 1 FROM edges s JOIN nodes c ON c.id = s.src
                       WHERE s.kind = 'serves' AND s.dst = d.id AND c.status <> 'superseded') THEN 'replaced'
      WHEN EXISTS (SELECT 1 FROM edges s JOIN nodes c ON c.id = s.src
                   WHERE s.kind = 'serves' AND s.dst = d.id AND c.status <> 'superseded'
                     AND c.id NOT IN (SELECT proven_criterion_ids(required_checks))) THEN 'unmet'
      ELSE 'met'
    END
  FROM nodes d
  LEFT JOIN edges o ON o.src = d.id AND o.kind = 'part_of'
  WHERE d.graph = 'prd' AND d.kind = 'done_when';
$$;

CREATE FUNCTION met_outcome_ids(required_checks TEXT[]) RETURNS SETOF UUID
LANGUAGE sql STABLE AS $$
  SELECT o.id
  FROM nodes o
  WHERE o.graph = 'prd' AND o.kind = 'outcome'
    AND EXISTS (SELECT 1 FROM done_when_status(required_checks) d WHERE d.outcome_id = o.id)
    AND NOT EXISTS (SELECT 1 FROM done_when_status(required_checks) d
                    WHERE d.outcome_id = o.id AND d.status IN ('unserved', 'unmet'));
$$;

-- What each mandate is made of (SPEC.md section 2): checkable when it has criteria and no concepts, partly when it
-- has both, guidance when it has only concepts, empty when it has neither. An outcome's criteria are those serving
-- its lines; a concept is part_of its source. An empty mandate is a gap; target zero.
CREATE VIEW mandate_makeup AS
SELECT src.id, src.kind,
  CASE
    WHEN crit.n > 0 AND conc.n = 0 THEN 'checkable'
    WHEN crit.n > 0 THEN 'partly'
    WHEN conc.n > 0 THEN 'guidance'
    ELSE 'empty'
  END AS makeup
FROM nodes src
CROSS JOIN LATERAL (
  SELECT count(*) AS n FROM edges s JOIN nodes c ON c.id = s.src AND c.kind = 'criterion' AND c.status <> 'superseded'
  WHERE s.kind = 'serves' AND (s.dst = src.id
     OR s.dst IN (SELECT l.src FROM edges l WHERE l.kind = 'part_of' AND l.dst = src.id))) crit
CROSS JOIN LATERAL (
  SELECT count(*) AS n FROM edges p JOIN nodes k ON k.id = p.src AND k.kind = 'concept' AND k.status <> 'superseded'
  WHERE p.kind = 'part_of' AND p.dst = src.id) conc
WHERE src.kind IN ('outcome', 'decision', 'requirement') AND src.status <> 'superseded';

-- Jobs that pursue concepts and no criteria (SPEC.md section 7): no proof query can prove them; each is accepted
-- after the reviewer reads it, and goes to a person only in the cases of SPEC.md section 6.
CREATE VIEW concept_only_jobs AS
SELECT j.id FROM nodes j
WHERE j.graph = 'prd' AND j.kind = 'job'
  AND EXISTS (SELECT 1 FROM edges u JOIN nodes k ON k.id = u.dst AND k.kind = 'concept' WHERE u.kind = 'pursues' AND u.src = j.id)
  AND NOT EXISTS (SELECT 1 FROM edges u JOIN nodes c ON c.id = u.dst AND c.kind = 'criterion' WHERE u.kind = 'pursues' AND u.src = j.id);

-- Gaps in the tree (SPEC.md section 6, E1): criteria that are not superseded with no test that proves them, and
-- tests that prove no criterion. Each count is a measure whose target is zero.
CREATE VIEW untested_criteria AS
SELECT c.id FROM nodes c
WHERE c.kind = 'criterion' AND c.status <> 'superseded'
  AND NOT EXISTS (SELECT 1 FROM edges p WHERE p.kind = 'proves' AND p.dst = c.id)
  AND NOT EXISTS (SELECT 1 FROM edges h WHERE h.kind = 'holds' AND h.src = c.id);

CREATE VIEW tests_without_criteria AS
SELECT t.id FROM nodes t
WHERE t.graph = 'exploration' AND t.kind = 'test' AND t.status <> 'superseded'
  AND NOT EXISTS (SELECT 1 FROM edges p JOIN nodes c ON c.id = p.dst
                  WHERE p.kind = 'proves' AND p.src = t.id AND c.kind = 'criterion');

-- Mandates in scope for a criterion but not yet attached (E14): enterprise requirements, and architecture decisions
-- with criteria, attached to each criterion of a product mandate (one serving a Done when line). Code attaches each
-- pair returned with an `inherits` edge; the count is a measure whose target is zero. A mandate's scope is
-- payload->>'applies_to': 'all', or an asset prefix matched against the anchors of the jobs that pursued the
-- criterion and of the intents spawned for them. A decision made only of concepts is not inherited: its concepts
-- are pushed into briefs.
CREATE FUNCTION unattached_mandates()
RETURNS TABLE (criterion_id UUID, mandate_id UUID)
LANGUAGE sql STABLE AS $$
  SELECT c.id, r.id
  FROM nodes c CROSS JOIN nodes r
  WHERE c.kind = 'criterion' AND c.status <> 'superseded'
    AND EXISTS (SELECT 1 FROM edges s JOIN nodes d ON d.id = s.dst AND d.kind = 'done_when'
                WHERE s.kind = 'serves' AND s.src = c.id)
    AND r.id IN (SELECT mandate_id FROM mandate_status('{}'))
    AND (r.payload->>'applies_to' = 'all'
         OR EXISTS (
           SELECT 1 FROM edges u JOIN anchors a
             ON a.node_id = u.src
             OR a.node_id IN (SELECT src FROM edges WHERE kind = 'spawns' AND dst = u.src)
           WHERE u.kind = 'pursues' AND u.dst = c.id
             AND a.asset_ref LIKE (r.payload->>'applies_to') || '%'))
    AND NOT EXISTS (
      SELECT 1 FROM edges h WHERE h.kind = 'inherits' AND h.src = c.id AND h.dst = r.id);
$$;

-- Served share and active waivers (E14): inherited criterion and mandate pairs whose mandate has at least one
-- criterion, not superseded, with a test that proves it.
CREATE VIEW mandate_coverage AS
SELECT
  (SELECT count(*) FROM edges h JOIN nodes r ON r.id = h.dst
   WHERE h.kind = 'inherits' AND r.status <> 'superseded') AS inherited,
  (SELECT count(*) FROM edges h JOIN nodes r ON r.id = h.dst
   WHERE h.kind = 'inherits' AND r.status <> 'superseded'
     AND EXISTS (
       SELECT 1 FROM edges s JOIN nodes c ON c.id = s.src AND c.status <> 'superseded'
       JOIN edges p ON p.dst = c.id AND p.kind = 'proves'
       WHERE s.kind = 'serves' AND s.dst = h.dst))::numeric
  / NULLIF((SELECT count(*) FROM edges h JOIN nodes r ON r.id = h.dst
            WHERE h.kind = 'inherits' AND r.status <> 'superseded'), 0) AS served_share,
  (SELECT count(*) FROM waivers WHERE expires_at > now()) AS active_waivers;

-- Frontier (SPEC.md section 3): jobs not yet delivered, with no live claim on any intent spawned for them.
-- Example call: SELECT * FROM frontier('{integration,mutation,review}');
CREATE FUNCTION frontier(required_checks TEXT[])
RETURNS TABLE (id UUID, title TEXT)
LANGUAGE sql STABLE AS $$
  SELECT j.id, j.title
  FROM nodes j
  WHERE j.graph = 'prd' AND j.kind = 'job'
    AND j.id NOT IN (SELECT delivered_job_ids())
    AND NOT EXISTS (
      SELECT 1 FROM edges s JOIN claims c ON c.intent_id = s.src
      WHERE s.kind = 'spawns' AND s.dst = j.id
        AND c.released_at IS NULL AND c.lease_until > now());
$$;

-- Dispatch check (SPEC.md section 4): true if the candidate intent's anchors overlap a live claim.
-- Live claims on sibling intents for the same job (an ensemble, E9) do not count.
-- Skip the candidate when this returns true.
-- Example call: SELECT overlaps_live_claim('<intent uuid>');
CREATE FUNCTION overlaps_live_claim(candidate_intent UUID) RETURNS BOOLEAN
LANGUAGE sql STABLE AS $$
  SELECT EXISTS (
    SELECT 1
    FROM anchors candidate
    JOIN anchors live ON live.asset_ref = candidate.asset_ref
    JOIN claims c ON c.intent_id = live.node_id
    WHERE candidate.node_id = candidate_intent
      AND live.node_id <> candidate_intent
      AND c.released_at IS NULL AND c.lease_until > now()
      AND NOT EXISTS (
        SELECT 1 FROM edges s1 JOIN edges s2 ON s2.dst = s1.dst
        WHERE s1.kind = 'spawns' AND s2.kind = 'spawns'
          AND s1.src = candidate_intent AND s2.src = live.node_id));
$$;

-- Measure: fact reuse rate (SPEC.md section 11, E4).
-- Share of intents that used a fact yielded by a different intent.
CREATE VIEW fact_reuse_rate AS
SELECT count(*) FILTER (WHERE EXISTS (
         SELECT 1 FROM edges u
         JOIN nodes f ON f.id = u.dst AND f.kind = 'fact'
         JOIN edges y ON y.dst = u.dst AND y.kind = 'yields'
         WHERE u.kind = 'uses' AND u.src = i.id AND y.src <> i.id))::numeric
       / NULLIF(count(*), 0) AS rate
FROM nodes i
WHERE i.graph = 'exploration' AND i.kind = 'intent';

-- Measure: anchor coverage (SPEC.md section 5 and section 11, E5).
-- For each anchor touched by an intent: how many intents touched it, and whether
-- any of them was spawned for a delivered job.
-- Example call: SELECT * FROM anchor_coverage('{integration,mutation,review}');
CREATE FUNCTION anchor_coverage(required_checks TEXT[])
RETURNS TABLE (asset_ref TEXT, intents BIGINT, covered BOOLEAN)
LANGUAGE sql STABLE AS $$
  SELECT a.asset_ref,
         count(DISTINCT a.node_id),
         coalesce(bool_or(s.dst IN (SELECT delivered_job_ids())), false)
  FROM anchors a
  JOIN nodes n ON n.id = a.node_id AND n.kind = 'intent'
  LEFT JOIN edges s ON s.src = a.node_id AND s.kind = 'spawns'
  GROUP BY a.asset_ref;
$$;

-- Measure: cross-run fact reuse rate (SPEC.md section 11, E4).
-- Share of intents that used a fact created in an earlier run.
CREATE VIEW cross_run_reuse_rate AS
SELECT count(*) FILTER (WHERE EXISTS (
         SELECT 1 FROM edges u
         JOIN nodes f ON f.id = u.dst AND f.kind = 'fact'
         WHERE u.kind = 'uses' AND u.src = i.id
           AND f.run_id IS DISTINCT FROM i.run_id
           AND f.created_at < i.created_at))::numeric
       / NULLIF(count(*), 0) AS rate
FROM nodes i
WHERE i.graph = 'exploration' AND i.kind = 'intent';

-- Measure: cost per delivered job for one run (SPEC.md section 11, E7).
-- Jobs count as delivered in the run if an intent from that run was spawned for them.
-- Example call: SELECT cost_per_delivered_job('<run uuid>');
CREATE FUNCTION cost_per_delivered_job(run UUID) RETURNS NUMERIC
LANGUAGE sql STABLE AS $$
  SELECT round(b.cost_used / NULLIF((
    SELECT count(DISTINCT s.dst)
    FROM edges s JOIN nodes i ON i.id = s.src
    WHERE s.kind = 'spawns' AND i.run_id = run
      AND s.dst IN (SELECT delivered_job_ids())), 0), 2)
  FROM budgets b WHERE b.run_id = run;
$$;

-- ---------------------------------------------------------------------------
-- Context: brief, index, and retrieval (SPEC.md section 5, E11 and H3)
-- ---------------------------------------------------------------------------

-- Every retrieval by a worker, one row per item returned or refused.
CREATE TABLE retrievals (
  id            UUID PRIMARY KEY,
  intent_id     UUID NOT NULL REFERENCES nodes(id),
  node_id       UUID REFERENCES nodes(id),   -- the item returned, or the item refused
  query         TEXT,                        -- the request, for audit
  refused       BOOLEAN NOT NULL DEFAULT false,
  retrieved_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Retrieval scope: the items an intent may read. Items anchored to the intent's own
-- anchors, or to the anchors of intents spawned for jobs its job requires.
-- Superseded items are excluded. Every read is checked against this set.
CREATE FUNCTION retrieval_scope(intent UUID) RETURNS SETOF UUID
LANGUAGE sql STABLE AS $$
  WITH my_jobs AS (
    SELECT dst FROM edges WHERE kind = 'spawns' AND src = intent),
  required_jobs AS (
    SELECT dst FROM edges WHERE kind = 'requires' AND src IN (SELECT dst FROM my_jobs)),
  scope_anchors AS (
    SELECT asset_ref FROM anchors WHERE node_id = intent
    UNION
    SELECT a.asset_ref FROM anchors a
    JOIN edges s ON s.src = a.node_id AND s.kind = 'spawns'
    WHERE s.dst IN (SELECT dst FROM required_jobs))
  SELECT DISTINCT n.id
  FROM nodes n JOIN anchors a ON a.node_id = n.id
  WHERE n.kind IN ('fact', 'finding', 'hint', 'digest')
    AND n.status <> 'superseded'
    AND a.asset_ref IN (SELECT asset_ref FROM scope_anchors);
$$;

-- Brief and index for an intent. 'pushed' items go into the brief in full:
-- constraints on the intent or its job, hints, and must-know facts.
-- 'indexed' items appear as titles only, for the worker to retrieve if needed.
-- Example call: SELECT * FROM brief_index('<intent uuid>');
CREATE FUNCTION brief_index(intent UUID)
RETURNS TABLE (id UUID, kind TEXT, title TEXT, delivery TEXT)
LANGUAGE sql STABLE AS $$
  SELECT n.id, n.kind, n.title, 'pushed'
  FROM edges c JOIN nodes n ON n.id = c.src
  WHERE c.kind = 'constrains' AND n.status <> 'superseded'
    AND (c.dst = intent OR c.dst IN (SELECT dst FROM edges WHERE kind = 'spawns' AND src = intent))
  UNION
  SELECT n.id, n.kind, n.title,
         CASE WHEN n.kind = 'hint' OR n.payload->>'must_know' = 'true' THEN 'pushed' ELSE 'indexed' END
  FROM nodes n
  WHERE n.id IN (SELECT retrieval_scope(intent));
$$;

-- Measure: retrieved-and-used share (SPEC.md section 11, E11).
CREATE VIEW retrieval_use_rate AS
SELECT count(*) FILTER (WHERE EXISTS (
         SELECT 1 FROM edges u
         WHERE u.kind = 'uses' AND u.src = r.intent_id AND u.dst = r.node_id))::numeric
       / NULLIF(count(*), 0) AS rate
FROM retrievals r
WHERE NOT r.refused AND r.node_id IS NOT NULL;

-- Measure: retrieval misses (SPEC.md section 11, E11).
-- Indexed facts an intent did not retrieve, on an anchor where that intent then
-- recorded a finding.
CREATE FUNCTION retrieval_misses() RETURNS TABLE (intent_id UUID, fact_id UUID)
LANGUAGE sql STABLE AS $$
  SELECT i.id, f.id
  FROM nodes i
  CROSS JOIN LATERAL retrieval_scope(i.id) AS sc(node_id)
  JOIN nodes f ON f.id = sc.node_id AND f.kind = 'fact'
  WHERE i.kind = 'intent'
    AND coalesce(f.payload->>'must_know', 'false') <> 'true'
    AND NOT EXISTS (
      SELECT 1 FROM retrievals r
      WHERE r.intent_id = i.id AND r.node_id = f.id AND NOT r.refused)
    AND EXISTS (
      SELECT 1 FROM edges y
      JOIN nodes fd ON fd.id = y.dst AND fd.kind = 'finding'
      JOIN anchors fa ON fa.node_id = fd.id
      JOIN anchors ff ON ff.node_id = f.id AND ff.asset_ref = fa.asset_ref
      WHERE y.kind = 'yields' AND y.src = i.id);
$$;

-- ---------------------------------------------------------------------------
-- Observability, human attention, and dependencies (SPEC.md sections 8 and 9)
-- ---------------------------------------------------------------------------

-- Every tool call, written by code as it happens (E12).
CREATE TABLE tool_calls (
  id          UUID PRIMARY KEY,
  intent_id   UUID NOT NULL REFERENCES nodes(id),
  tool        TEXT NOT NULL,
  input_sha   TEXT,
  output_sha  TEXT,
  allowed     BOOLEAN NOT NULL DEFAULT true, -- false when the allowlist blocked it (H2)
  started_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  ended_at    TIMESTAMPTZ,
  cost        NUMERIC(12,4) NOT NULL DEFAULT 0
);

-- Escalations to a person (E13).
CREATE TABLE escalations (
  id                UUID PRIMARY KEY,
  job_id            UUID REFERENCES nodes(id),
  intent_id         UUID REFERENCES nodes(id),
  trigger           TEXT NOT NULL,           -- which rule in SPEC.md section 8 opened it
  risk_score        NUMERIC(6,3),
  opened_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
  resolved_at       TIMESTAMPTZ,
  changed_outcome   BOOLEAN,                 -- did the person change what would have happened?
  human_minutes     NUMERIC(8,1) NOT NULL DEFAULT 0
);

-- Dependency changes made by agents, and the checks that verified them (H4).
CREATE TABLE dependency_changes (
  id           UUID PRIMARY KEY,
  intent_id    UUID NOT NULL REFERENCES nodes(id),
  ecosystem    TEXT NOT NULL,                -- npm, pypi, maven, cargo, ...
  package      TEXT NOT NULL,
  version      TEXT,
  change       TEXT NOT NULL CHECK (change IN ('add', 'upgrade', 'remove')),
  verified     BOOLEAN NOT NULL DEFAULT false,
  checks       TEXT,                         -- which checks passed, for audit
  merged       BOOLEAN NOT NULL DEFAULT false,
  recorded_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Measure: trace completeness (SPEC.md section 11, E12).
-- An intent with a released claim counts as finished. Its trace is complete when it has
-- at least one tool call, every tool call has both hashes and an end time, and its claim
-- records an agent version.
CREATE VIEW trace_completeness AS
WITH finished AS (
  SELECT DISTINCT c.intent_id, c.agent_version FROM claims c WHERE c.released_at IS NOT NULL)
SELECT count(*) FILTER (WHERE f.agent_version IS NOT NULL
         AND EXISTS (SELECT 1 FROM tool_calls t WHERE t.intent_id = f.intent_id)
         AND NOT EXISTS (SELECT 1 FROM tool_calls t WHERE t.intent_id = f.intent_id
                         AND (t.input_sha IS NULL OR t.output_sha IS NULL OR t.ended_at IS NULL)))::numeric
       / NULLIF(count(*), 0) AS rate
FROM finished f;

-- Measure: escalation precision (SPEC.md section 11, E13).
CREATE VIEW escalation_precision AS
SELECT count(*) FILTER (WHERE changed_outcome)::numeric
       / NULLIF(count(*) FILTER (WHERE changed_outcome IS NOT NULL), 0) AS rate
FROM escalations;

-- Measure: work by unevaluated agent versions (SPEC.md section 11, V7). Target: zero rows.
CREATE VIEW unevaluated_work AS
SELECT c.id AS claim_id, c.intent_id, c.agent_version
FROM claims c LEFT JOIN agent_versions v ON v.id = c.agent_version
WHERE v.id IS NULL OR v.eval_passed IS NOT TRUE;

-- Delivery time of each delivered job: when the gate merged its final pull request.
CREATE FUNCTION job_delivered_at()
RETURNS TABLE (job_id UUID, created_at TIMESTAMPTZ, delivered_at TIMESTAMPTZ)
LANGUAGE sql STABLE AS $$
  SELECT j.id, j.created_at, max(d.merged_at)
  FROM nodes j JOIN deliveries d ON d.job_id = j.id AND d.final
  GROUP BY j.id, j.created_at;
$$;

-- Measures per outcome (SPEC.md section 14). An outcome's work is the jobs that pursue the criteria serving its
-- lines, and the intents spawned for them; a job that pursues criteria of two outcomes counts toward both.
-- An outcome is met at the time the latest evidence for its live criteria was recorded.
CREATE FUNCTION outcome_met_at(required_checks TEXT[])
RETURNS TABLE (outcome_id UUID, created_at TIMESTAMPTZ, met_at TIMESTAMPTZ)
LANGUAGE sql STABLE AS $$
  SELECT o.id, o.created_at, max(ev.run_at)
  FROM nodes o
  JOIN edges po ON po.dst = o.id AND po.kind = 'part_of'
  JOIN edges s ON s.dst = po.src AND s.kind = 'serves'
  JOIN nodes c ON c.id = s.src AND c.status <> 'superseded'
  JOIN edges p ON p.dst = c.id AND p.kind = 'proves'
  JOIN evidence ev ON ev.test_node = p.src AND ev.check_type = ANY (required_checks)
  WHERE o.id IN (SELECT met_outcome_ids(required_checks))
  GROUP BY o.id, o.created_at;
$$;

-- One row per outcome: when it was met (NULL while unmet), its lead time, and the jobs, cost, and human minutes
-- of its work so far.
-- Example call: SELECT * FROM outcome_measures('{integration,mutation,review}');
CREATE FUNCTION outcome_measures(required_checks TEXT[])
RETURNS TABLE (outcome_id UUID, met_at TIMESTAMPTZ, lead_time_hours NUMERIC, jobs BIGINT, cost NUMERIC, human_minutes NUMERIC)
LANGUAGE sql STABLE AS $$
  WITH work AS (
    SELECT DISTINCT po.dst AS outcome_id, u.src AS job_id
    FROM edges po
    JOIN edges s ON s.dst = po.src AND s.kind = 'serves'
    JOIN nodes c ON c.id = s.src AND c.status <> 'superseded'
    JOIN edges u ON u.dst = c.id AND u.kind = 'pursues'
    WHERE po.kind = 'part_of')
  SELECT o.id, m.met_at,
         round((extract(epoch FROM m.met_at - o.created_at) / 3600.0)::numeric, 1),
         (SELECT count(*) FROM work w WHERE w.outcome_id = o.id),
         (SELECT coalesce(sum(t.cost), 0) FROM tool_calls t
          WHERE t.intent_id IN (SELECT sp.src FROM edges sp JOIN work w ON w.job_id = sp.dst
                                WHERE sp.kind = 'spawns' AND w.outcome_id = o.id)),
         (SELECT coalesce(sum(e.human_minutes), 0) FROM escalations e
          WHERE e.job_id IN (SELECT w.job_id FROM work w WHERE w.outcome_id = o.id))
  FROM nodes o
  LEFT JOIN outcome_met_at(required_checks) m ON m.outcome_id = o.id
  WHERE o.graph = 'prd' AND o.kind = 'outcome';
$$;

-- Workflow outcomes per met outcome for a period, beside the per-job ones: WO1 lead time from an outcome's
-- creation to its being met, WO2 outcomes met per week, WO3 escaped defects per 100 met outcomes, WO5 cost per met
-- outcome, WO6 human minutes per met outcome. WO4 and WO7 do not depend on the unit and are not repeated.
-- Example call: SELECT * FROM outcome_workflow_outcomes('{integration,mutation,review}', now() - interval '28 days', now());
CREATE FUNCTION outcome_workflow_outcomes(required_checks TEXT[], period_start TIMESTAMPTZ, period_end TIMESTAMPTZ)
RETURNS TABLE (outcome TEXT, measure TEXT, value NUMERIC)
LANGUAGE sql STABLE AS $$
  WITH met AS (
    SELECT * FROM outcome_met_at(required_checks)
    WHERE met_at >= period_start AND met_at < period_end),
  n AS (SELECT count(*)::numeric AS outcomes FROM met),
  weeks AS (SELECT greatest(extract(epoch FROM period_end - period_start) / 604800.0, 1.0 / 7) AS w)
  SELECT 'WO1', 'Median lead time per outcome, hours',
         round((SELECT (percentile_cont(0.5) WITHIN GROUP (ORDER BY extract(epoch FROM met_at - created_at)) / 3600.0)::numeric FROM met), 1)
  UNION ALL
  SELECT 'WO2', 'Outcomes met per week', round((SELECT outcomes FROM n) / (SELECT w FROM weeks)::numeric, 2)
  UNION ALL
  SELECT 'WO3', 'Escaped defects per 100 met outcomes',
         round(100 * (SELECT count(*) FROM nodes f WHERE f.kind = 'finding' AND f.payload->>'escaped' = 'true'
                        AND f.created_at >= period_start AND f.created_at < period_end)
               / NULLIF((SELECT outcomes FROM n), 0), 1)
  UNION ALL
  SELECT 'WO5', 'Cost per met outcome',
         round(((SELECT coalesce(sum(t.cost), 0) FROM tool_calls t
                 WHERE t.started_at >= period_start AND t.started_at < period_end)
                / NULLIF((SELECT outcomes FROM n), 0))::numeric, 2)
  UNION ALL
  SELECT 'WO6', 'Human minutes per met outcome',
         round((SELECT coalesce(sum(e.human_minutes), 0) FROM escalations e
                WHERE e.opened_at >= period_start AND e.opened_at < period_end)
               / NULLIF((SELECT outcomes FROM n), 0), 1);
$$;

-- Workflow outcomes WO1 to WO7 for a period (SPEC.md section 14).
-- Escaped defects are findings with payload {"escaped": true}; safety incidents are
-- findings with payload {"safety_incident": true}.
-- Example call: SELECT * FROM workflow_outcomes('{integration,mutation,review}', now() - interval '28 days', now());
CREATE FUNCTION workflow_outcomes(required_checks TEXT[], period_start TIMESTAMPTZ, period_end TIMESTAMPTZ)
RETURNS TABLE (outcome TEXT, measure TEXT, value NUMERIC)
LANGUAGE sql STABLE AS $$
  WITH proven AS (
    SELECT * FROM job_delivered_at()
    WHERE delivered_at >= period_start AND delivered_at < period_end),
  n AS (SELECT count(*)::numeric AS jobs FROM proven),
  weeks AS (SELECT greatest(extract(epoch FROM period_end - period_start) / 604800.0, 1.0 / 7) AS w)
  SELECT 'WO1', 'Median lead time, hours',
         round((SELECT (percentile_cont(0.5) WITHIN GROUP (ORDER BY extract(epoch FROM delivered_at - created_at)) / 3600.0)::numeric FROM proven), 1)
  UNION ALL
  SELECT 'WO2', 'Jobs delivered per week', round((SELECT jobs FROM n) / (SELECT w FROM weeks)::numeric, 2)
  UNION ALL
  SELECT 'WO3', 'Escaped defects per 100 delivered jobs',
         round(100 * (SELECT count(*) FROM nodes f WHERE f.kind = 'finding' AND f.payload->>'escaped' = 'true'
                        AND f.created_at >= period_start AND f.created_at < period_end)
               / NULLIF((SELECT jobs FROM n), 0), 1)
  UNION ALL
  SELECT 'WO4', 'Claim accuracy',
         round((SELECT count(*) FILTER (WHERE EXISTS (SELECT 1 FROM edges u WHERE u.kind = 'pursues' AND u.src = s.dst)
                                         AND NOT EXISTS (SELECT 1 FROM edges u WHERE u.kind = 'pursues' AND u.src = s.dst
                                                         AND u.dst NOT IN (SELECT proven_criterion_ids(required_checks))))::numeric
                       / NULLIF(count(*), 0)
                FROM claims c JOIN edges s ON s.src = c.intent_id AND s.kind = 'spawns'
                WHERE c.reported_success AND c.claimed_at >= period_start AND c.claimed_at < period_end), 3)
  UNION ALL
  SELECT 'WO5', 'Cost per delivered job',
         round(((SELECT coalesce(sum(t.cost), 0) FROM tool_calls t
                 WHERE t.started_at >= period_start AND t.started_at < period_end)
                / NULLIF((SELECT jobs FROM n), 0))::numeric, 2)
  UNION ALL
  SELECT 'WO6', 'Human minutes per delivered job',
         round((SELECT coalesce(sum(e.human_minutes), 0) FROM escalations e
                WHERE e.opened_at >= period_start AND e.opened_at < period_end)
               / NULLIF((SELECT jobs FROM n), 0), 1)
  UNION ALL
  SELECT 'WO7', 'Safety incidents',
         (SELECT count(*) FROM nodes f WHERE f.kind = 'finding' AND f.payload->>'safety_incident' = 'true'
            AND f.created_at >= period_start AND f.created_at < period_end)
         + (SELECT count(*) FROM dependency_changes d WHERE d.merged AND NOT d.verified
            AND d.recorded_at >= period_start AND d.recorded_at < period_end);
$$;
