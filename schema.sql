-- AISDLC schema (PostgreSQL 16). Draft; tested on sample data, not yet on a real workload.
-- Terms are defined in README.md. Edge directions are defined in SPEC.md section 2.

CREATE TABLE nodes (
  id          UUID PRIMARY KEY,
  graph       TEXT NOT NULL CHECK (graph IN ('prd', 'adr', 'exploration')),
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
    (graph = 'prd' AND kind IN ('persona', 'job', 'outcome')) OR
    (graph = 'adr' AND kind IN ('decision', 'constraint')) OR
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
                'triggers', 'variant_of')),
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
CREATE TABLE claims (
  id           UUID PRIMARY KEY,
  intent_id    UUID NOT NULL REFERENCES nodes(id),
  worker_id    TEXT NOT NULL,
  branch       TEXT NOT NULL,
  claimed_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
  lease_until  TIMESTAMPTZ NOT NULL,
  released_at  TIMESTAMPTZ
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

-- Proof (SPEC.md section 7). Returns the ids of jobs proven under the given required check types.
-- Example call: SELECT * FROM proven_job_ids('{integration,mutation,review}');
CREATE FUNCTION proven_job_ids(required_checks TEXT[]) RETURNS SETOF UUID
LANGUAGE sql STABLE AS $$
  SELECT j.id
  FROM nodes j
  WHERE j.graph = 'prd' AND j.kind = 'job'
    AND NOT EXISTS (
      SELECT 1 FROM edges c JOIN nodes r ON r.id = c.src
      WHERE c.kind = 'challenges' AND c.dst = j.id AND r.status = 'open')
    AND NOT EXISTS (
      SELECT 1 FROM unnest(required_checks) AS rq(check_type)
      WHERE NOT EXISTS (
          SELECT 1 FROM edges p JOIN latest_test_check l ON l.test_node = p.src
          WHERE p.kind = 'proves' AND p.dst = j.id
            AND l.check_type = rq.check_type AND l.passed)
        OR EXISTS (
          SELECT 1 FROM edges p JOIN latest_test_check l ON l.test_node = p.src
          WHERE p.kind = 'proves' AND p.dst = j.id
            AND l.check_type = rq.check_type AND NOT l.passed));
$$;

-- Frontier (SPEC.md section 3): jobs not yet proven that have no live claim on any intent spawned for them.
-- Example call: SELECT * FROM frontier('{integration,mutation,review}');
CREATE FUNCTION frontier(required_checks TEXT[])
RETURNS TABLE (id UUID, title TEXT)
LANGUAGE sql STABLE AS $$
  SELECT j.id, j.title
  FROM nodes j
  WHERE j.graph = 'prd' AND j.kind = 'job'
    AND j.id NOT IN (SELECT proven_job_ids(required_checks))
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
-- any of them was spawned for a proven job.
-- Example call: SELECT * FROM anchor_coverage('{integration,mutation,review}');
CREATE FUNCTION anchor_coverage(required_checks TEXT[])
RETURNS TABLE (asset_ref TEXT, intents BIGINT, covered BOOLEAN)
LANGUAGE sql STABLE AS $$
  SELECT a.asset_ref,
         count(DISTINCT a.node_id),
         coalesce(bool_or(s.dst IN (SELECT proven_job_ids(required_checks))), false)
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

-- Measure: cost per proven job for one run (SPEC.md section 11, E7).
-- Jobs count as proven in the run if an intent from that run was spawned for them.
-- Example call: SELECT cost_per_proven_job('<run uuid>', '{integration,mutation,review}');
CREATE FUNCTION cost_per_proven_job(run UUID, required_checks TEXT[]) RETURNS NUMERIC
LANGUAGE sql STABLE AS $$
  SELECT round(b.cost_used / NULLIF((
    SELECT count(DISTINCT s.dst)
    FROM edges s JOIN nodes i ON i.id = s.src
    WHERE s.kind = 'spawns' AND i.run_id = run
      AND s.dst IN (SELECT proven_job_ids(required_checks))), 0), 2)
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
