-- Software factory schema (Postgres). Draft.
-- Node and edge kinds follow ARTEX's exploration graph; PRD and ADR kinds are additions.

CREATE TABLE nodes (
  id          UUID PRIMARY KEY,
  graph       TEXT NOT NULL CHECK (graph IN ('prd', 'adr', 'exploration')),
  kind        TEXT NOT NULL,
    -- prd:         persona, job, outcome
    -- adr:         decision, constraint
    -- exploration: intent, fact, finding, hint, test, digest
  status      TEXT NOT NULL DEFAULT 'open',  -- open, proven, failed, superseded
  title       TEXT,
  payload     JSONB NOT NULL DEFAULT '{}',   -- acceptance criteria, rationale, etc.
  created_by  TEXT,                          -- agent name or 'human'
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  version     INT NOT NULL DEFAULT 1
);

CREATE TABLE edges (
  id          UUID PRIMARY KEY,
  graph       TEXT NOT NULL,
  src         UUID NOT NULL REFERENCES nodes(id),
  dst         UUID NOT NULL REFERENCES nodes(id),
  kind        TEXT NOT NULL CHECK (kind IN (
                'spawns', 'derived_from', 'yields', 'proves',
                'constrains', 'requires', 'verifies', 'challenges', 'supersedes')),
  created_by  TEXT,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Anchors tie nodes to the artifacts they touch (module, file, service, or route).
CREATE TABLE anchors (
  node_id     UUID NOT NULL REFERENCES nodes(id),
  asset_ref   TEXT NOT NULL,
  PRIMARY KEY (node_id, asset_ref)
);

-- Worker claims with leases. A crashed worker's lease expires and the intent returns to the frontier.
CREATE TABLE claims (
  intent_id   UUID NOT NULL REFERENCES nodes(id),
  worker_id   TEXT NOT NULL,
  branch      TEXT NOT NULL,
  claimed_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  lease_until TIMESTAMPTZ NOT NULL,
  PRIMARY KEY (intent_id, worker_id)
);

-- Evidence: the proof trail. Each run records which kind of check produced it.
CREATE TABLE evidence (
  id          UUID PRIMARY KEY,
  test_node   UUID REFERENCES nodes(id),
  check_type  TEXT NOT NULL CHECK (check_type IN (
                'unit', 'integration', 'e2e', 'mutation',
                'stub_scan', 'coverage', 'review')),
  run_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  passed      BOOLEAN NOT NULL,
  artifact    TEXT,                          -- log, report, or commit SHA
  summary     TEXT
);

-- Budgets per run.
CREATE TABLE budgets (
  run_id        UUID PRIMARY KEY,
  token_cap     BIGINT,
  tokens_used   BIGINT NOT NULL DEFAULT 0,
  turn_cap      INT,
  turns_used    INT NOT NULL DEFAULT 0,
  deadline      TIMESTAMPTZ
);

-- Frontier: jobs with no passing proof for every required check and no live claim.
-- Required check types are listed in the parameter array $required_checks.
-- Simplified: a job is frontier if it is not yet proven by the proof rule in SPEC section 6.
SELECT j.id, j.title
FROM nodes j
WHERE j.graph = 'prd'
  AND j.kind = 'job'
  AND j.status <> 'proven'
  AND NOT EXISTS (
    SELECT 1 FROM edges e
    JOIN nodes t ON t.id = e.src
    WHERE e.dst = j.id AND e.kind = 'challenges' AND t.status <> 'superseded'
  )
  AND NOT EXISTS (
    SELECT 1 FROM edges e
    JOIN nodes i ON i.id = e.src
    JOIN claims c ON c.intent_id = i.id
    WHERE e.dst = j.id AND e.kind = 'spawns' AND c.lease_until > now()
  );

-- Dispatch check: a candidate intent is skipped if any live claim touches the same anchors.
SELECT 1
FROM anchors candidate
JOIN anchors live ON live.asset_ref = candidate.asset_ref
JOIN claims c ON c.intent_id = live.node_id
WHERE candidate.node_id = $1          -- candidate intent id
  AND c.lease_until > now();

-- Proof: a job is proven when, for every required check type, the latest evidence passes
-- and no unresolved challenges edge exists.
WITH required(check_type) AS (SELECT unnest($2::text[]))  -- e.g. '{integration,mutation,review}'
SELECT j.id
FROM nodes j
WHERE j.graph = 'prd' AND j.kind = 'job'
  AND NOT EXISTS (
    SELECT 1 FROM edges e
    JOIN nodes t ON t.id = e.src
    WHERE e.dst = j.id AND e.kind = 'challenges' AND t.status = 'open'
  )
  AND NOT EXISTS (
    SELECT 1 FROM required r
    WHERE NOT EXISTS (
      SELECT 1 FROM edges e
      JOIN evidence ev ON ev.test_node = e.src
      WHERE e.dst = j.id AND e.kind = 'proves'
        AND ev.check_type = r.check_type
        AND ev.passed
        AND ev.run_at = (
          SELECT max(ev2.run_at) FROM evidence ev2
          WHERE ev2.test_node = e.src AND ev2.check_type = r.check_type)
    )
  );
