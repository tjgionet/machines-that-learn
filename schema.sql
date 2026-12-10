-- AISDLC schema (PostgreSQL). Draft; not yet run against a live database.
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
                'challenges', 'supersedes', 'derived_from', 'yields')),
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
                'unit', 'integration', 'e2e', 'mutation',
                'stub_scan', 'coverage', 'review')),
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
  deadline      TIMESTAMPTZ
);

-- Latest run of each check type for each test.
CREATE VIEW latest_test_check AS
SELECT DISTINCT ON (ev.test_node, ev.check_type)
       ev.test_node, ev.check_type, ev.passed
FROM evidence ev
ORDER BY ev.test_node, ev.check_type, ev.run_at DESC;

-- Proof (SPEC.md section 6). Returns the ids of jobs proven under the given required check types.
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
-- Example call: parameter is the required check types, e.g. '{integration,mutation,review}'.
SELECT j.id, j.title
FROM nodes j
WHERE j.graph = 'prd' AND j.kind = 'job'
  AND j.id NOT IN (SELECT proven_job_ids($1))
  AND NOT EXISTS (
    SELECT 1 FROM edges s JOIN claims c ON c.intent_id = s.src
    WHERE s.kind = 'spawns' AND s.dst = j.id
      AND c.released_at IS NULL AND c.lease_until > now());

-- Dispatch check (SPEC.md section 4): returns a row if the candidate intent overlaps a live claim.
-- Skip the candidate when this query returns a row.
SELECT 1
FROM anchors candidate
JOIN anchors live ON live.asset_ref = candidate.asset_ref
JOIN claims c ON c.intent_id = live.node_id
WHERE candidate.node_id = $1
  AND c.released_at IS NULL AND c.lease_until > now();
