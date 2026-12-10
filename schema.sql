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
