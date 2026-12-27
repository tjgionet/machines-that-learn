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
                'triggers', 'variant_of',
                'part_of', 'serves', 'pursues')),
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

-- Waivers (SPEC.md section 6, E14). One mandate in scope (an enterprise requirement or an architecture decision
-- with criteria), waived for this product by the mandate's owner, with a reason and an expiry. An expired waiver no
-- longer counts. Nothing holds another: a waiver excuses the mandate itself, never a criterion of another mandate.
CREATE TABLE waivers (
  id              UUID PRIMARY KEY,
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

-- Attempts (SPEC.md section 4). One row per pass at a job, written by the coordinator; an ensemble is one attempt.
-- When the pass ends, code records whether every live criterion the job pursues was proven. A job whose criteria are
-- not proven is re-queued, up to five times, with what failed and the strategies already tried (retry_brief).
CREATE TABLE attempts (
  id          UUID PRIMARY KEY,
  job_id      UUID NOT NULL REFERENCES nodes(id),
  strategy    TEXT NOT NULL,                 -- the approach taken, so the next attempt can choose another
  started_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  ended_at    TIMESTAMPTZ,
  succeeded   BOOLEAN,                       -- NULL until it ends; set from the proof query, never by the worker
  CHECK ((ended_at IS NULL) = (succeeded IS NULL))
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

-- The checks a criterion must pass depend on what kind of thing it states (SPEC.md section 6), in payload->>'proof':
--   'behavior' (the default): every required check type.
--   'static', a rule about the code itself, such as "only the standard library": static, and review where required.
--   'human', what no code can check: a person's recorded result.
-- Any other value is treated as behavior, so a mistake can only make proof stricter.
CREATE FUNCTION criterion_checks(payload JSONB, required_checks TEXT[]) RETURNS TEXT[]
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE payload->>'proof'
    WHEN 'human' THEN ARRAY['human']
    WHEN 'static' THEN CASE WHEN 'review' = ANY (required_checks) THEN ARRAY['static', 'review'] ELSE ARRAY['static'] END
    ELSE required_checks
  END;
$$;

-- Proof (SPEC.md section 7). A criterion is what is proven. First, tested: every live test proving it passed the
-- latest run of every check its kind requires, and no challenge on it is open.
CREATE FUNCTION tested_criterion_ids(required_checks TEXT[]) RETURNS SETOF UUID
LANGUAGE sql STABLE AS $$
  -- A criterion passes when all its tests pass: it has at least one live test, and every live test that proves it has
  -- a latest run of every required check that passes. A test with no run of a required check has not passed it.
  SELECT c.id
  FROM nodes c
  WHERE c.kind = 'criterion' AND c.status <> 'superseded'
    AND NOT EXISTS (
      SELECT 1 FROM edges ch JOIN nodes f ON f.id = ch.src
      WHERE ch.kind = 'challenges' AND ch.dst = c.id AND f.status = 'open')
    AND EXISTS (
      SELECT 1 FROM edges p JOIN nodes t ON t.id = p.src
      WHERE p.kind = 'proves' AND p.dst = c.id AND t.status <> 'superseded')
    AND NOT EXISTS (
      SELECT 1 FROM edges p JOIN nodes t ON t.id = p.src
      CROSS JOIN unnest(criterion_checks(c.payload, required_checks)) AS rq(check_type)
      WHERE p.kind = 'proves' AND p.dst = c.id AND t.status <> 'superseded'
        AND NOT EXISTS (
          SELECT 1 FROM latest_test_check l
          WHERE l.test_node = p.src AND l.check_type = rq.check_type AND l.passed));
$$;

-- Mandates (SPEC.md section 2). A product mandate (an outcome, through its Done when lines), an architecture
-- decision, and an enterprise requirement are each made of criteria, which code checks, and concepts, guidance only
-- judgment can check. A decision with at least one criterion, and a requirement that is not guidance only, are
-- proven through their criteria (an empty requirement is unserved until its criteria are written). Each is unserved
-- when no criterion serves it; replaced when every criterion serving it is superseded; met when at least one
-- criterion that is not superseded serves it and every such criterion is tested; otherwise unmet. An unmet or
-- unserved mandate with an active waiver is waived. Each mandate is proven only through its own criteria: nothing
-- holds another (0.20.0).
CREATE FUNCTION mandate_status(required_checks TEXT[])
RETURNS TABLE (mandate_id UUID, kind TEXT, status TEXT)
LANGUAGE sql STABLE AS $$
  SELECT d.id, d.kind,
    CASE
      WHEN EXISTS (SELECT 1 FROM waivers w WHERE w.mandate_id = d.id AND w.expires_at > now())
       AND (NOT EXISTS (SELECT 1 FROM edges s JOIN nodes c ON c.id = s.src
                        WHERE s.kind = 'serves' AND s.dst = d.id AND c.status <> 'superseded')
            OR EXISTS (SELECT 1 FROM edges s JOIN nodes c ON c.id = s.src
                       WHERE s.kind = 'serves' AND s.dst = d.id AND c.status <> 'superseded'
                         AND c.id NOT IN (SELECT tested_criterion_ids(required_checks)))) THEN 'waived'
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

-- A criterion is proven when it is tested. Nothing holds another (0.20.0): a criterion's proof never waits on another
-- mandate; an unmet enterprise requirement or decision is reported as itself (mandate_status), not through every
-- product criterion.
-- Example call: SELECT * FROM proven_criterion_ids('{integration,mutation,review}');
CREATE FUNCTION proven_criterion_ids(required_checks TEXT[]) RETURNS SETOF UUID
LANGUAGE sql STABLE AS $$
  SELECT t.id FROM tested_criterion_ids(required_checks) t(id);
$$;

-- A job is delivered when the gate has merged its final pull request. A job is not proven: what it pursued is.
CREATE FUNCTION delivered_job_ids() RETURNS SETOF UUID
LANGUAGE sql STABLE AS $$
  SELECT DISTINCT d.job_id FROM deliveries d WHERE d.final;
$$;

-- A line of an outcome's Done when is met when at least one criterion that is not superseded serves it, and every
-- such criterion is proven. A line whose every criterion is superseded was answered by a later outcome: it is
-- replaced, not met, and does not hold its outcome back. An outcome is met when it has a line and every line that is
-- not replaced is met. The product is complete when every required outcome is met and every mandate in scope is met
-- or waived (mandates_in_scope).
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
  AND NOT EXISTS (SELECT 1 FROM edges p WHERE p.kind = 'proves' AND p.dst = c.id);

CREATE VIEW tests_without_criteria AS
SELECT t.id FROM nodes t
WHERE t.graph = 'exploration' AND t.kind = 'test' AND t.status <> 'superseded'
  AND NOT EXISTS (SELECT 1 FROM edges p JOIN nodes c ON c.id = p.dst
                  WHERE p.kind = 'proves' AND p.src = t.id AND c.kind = 'criterion');

-- One test per criterion (0.19.0, SPEC section 6): the minimal covering set. A criterion proven by more than one live
-- test, and a live test proving more than one criterion, are findings; target zero for each. A criterion's cases are a
-- table inside its one test.
CREATE VIEW redundant_criterion_tests AS
SELECT c.id AS criterion_id, count(*) AS tests
FROM nodes c
JOIN edges p ON p.kind = 'proves' AND p.dst = c.id
JOIN nodes t ON t.id = p.src AND t.kind = 'test' AND t.status <> 'superseded'
WHERE c.kind = 'criterion' AND c.status <> 'superseded'
GROUP BY c.id
HAVING count(*) > 1;

CREATE VIEW tests_with_many_criteria AS
SELECT t.id AS test_id, count(*) AS criteria
FROM nodes t
JOIN edges p ON p.kind = 'proves' AND p.src = t.id
JOIN nodes c ON c.id = p.dst AND c.kind = 'criterion' AND c.status <> 'superseded'
WHERE t.graph = 'exploration' AND t.kind = 'test' AND t.status <> 'superseded'
GROUP BY t.id
HAVING count(*) > 1;

-- Mandates in scope for the product (E14): enterprise requirements, and architecture decisions with criteria, whose
-- scope (payload->>'applies_to') is 'all' or an asset prefix matching an anchor of a job or of an intent spawned for
-- one. Each is proven through its own criteria; the product is complete when every required outcome is met and every
-- mandate in scope is met or waived. A decision made only of concepts is guidance: its concepts are pushed into briefs.
CREATE FUNCTION mandates_in_scope(required_checks TEXT[])
RETURNS TABLE (mandate_id UUID, status TEXT)
LANGUAGE sql STABLE AS $$
  SELECT m.mandate_id, m.status
  FROM mandate_status(required_checks) m JOIN nodes r ON r.id = m.mandate_id
  WHERE r.payload->>'applies_to' = 'all'
     OR EXISTS (SELECT 1 FROM anchors a JOIN nodes j ON j.id = a.node_id
                WHERE (j.kind = 'job' OR j.kind = 'intent') AND a.asset_ref LIKE (r.payload->>'applies_to') || '%');
$$;

-- Served share and active waivers (E14): mandates in scope with at least one criterion, not superseded, that a test
-- proves, over all mandates in scope.
CREATE VIEW mandate_coverage AS
SELECT
  (SELECT count(*) FROM mandates_in_scope('{}')) AS in_scope,
  (SELECT count(*) FROM mandates_in_scope('{}') m
   WHERE EXISTS (SELECT 1 FROM edges s JOIN nodes c ON c.id = s.src AND c.status <> 'superseded'
                 JOIN edges p ON p.dst = c.id AND p.kind = 'proves'
                 WHERE s.kind = 'serves' AND s.dst = m.mandate_id))::numeric
  / NULLIF((SELECT count(*) FROM mandates_in_scope('{}')), 0) AS served_share,
  (SELECT count(*) FROM waivers WHERE expires_at > now()) AS active_waivers;

-- Criteria the product still needs proven: live, not proven, and serving a Done when line, a mandate in scope that is
-- unmet and not waived, or nothing yet.
CREATE FUNCTION open_criterion_ids(required_checks TEXT[]) RETURNS SETOF UUID
LANGUAGE sql STABLE AS $$
  SELECT c.id
  FROM nodes c
  WHERE c.kind = 'criterion' AND c.status <> 'superseded'
    AND c.id NOT IN (SELECT proven_criterion_ids(required_checks))
    AND (NOT EXISTS (SELECT 1 FROM edges s WHERE s.kind = 'serves' AND s.src = c.id)
         OR EXISTS (SELECT 1 FROM edges s JOIN nodes d ON d.id = s.dst AND d.kind = 'done_when'
                    WHERE s.kind = 'serves' AND s.src = c.id)
         OR EXISTS (SELECT 1 FROM edges s JOIN mandates_in_scope(required_checks) m ON m.mandate_id = s.dst
                    WHERE s.kind = 'serves' AND s.src = c.id AND m.status = 'unmet'));
$$;

-- Open criteria no job pursues, such as those of a requirement added after the product shipped. The product owner
-- plans a job for each; target zero.
CREATE FUNCTION unpursued_criteria(required_checks TEXT[]) RETURNS SETOF UUID
LANGUAGE sql STABLE AS $$
  SELECT c.id FROM open_criterion_ids(required_checks) c(id)
  WHERE NOT EXISTS (SELECT 1 FROM edges u WHERE u.kind = 'pursues' AND u.dst = c.id);
$$;

-- Jobs with work left: not yet delivered, or delivered with an open criterion. Where several jobs pursued an open
-- criterion, only one returns: none while a job not yet delivered pursues it, otherwise the one delivered last.
CREATE FUNCTION unfinished_job_ids(required_checks TEXT[]) RETURNS SETOF UUID
LANGUAGE sql STABLE AS $$
  SELECT j.id FROM nodes j
  WHERE j.graph = 'prd' AND j.kind = 'job' AND j.id NOT IN (SELECT delivered_job_ids())
  UNION
  SELECT last.job_id
  FROM open_criterion_ids(required_checks) c(id)
  CROSS JOIN LATERAL (
    SELECT d.job_id FROM edges u JOIN deliveries d ON d.job_id = u.src AND d.final
    WHERE u.kind = 'pursues' AND u.dst = c.id
    ORDER BY d.merged_at DESC, d.job_id LIMIT 1) last
  WHERE NOT EXISTS (
    SELECT 1 FROM edges u
    WHERE u.kind = 'pursues' AND u.dst = c.id AND u.src NOT IN (SELECT delivered_job_ids()));
$$;

-- Re-queues each job has used: failed attempts since it last succeeded. A job that has never succeeded had a first
-- pass, which is not a re-queue.
CREATE FUNCTION job_requeues() RETURNS TABLE (job_id UUID, requeues INT)
LANGUAGE sql STABLE AS $$
  SELECT j.id, greatest(count(a.id) - CASE WHEN s.at IS NULL THEN 1 ELSE 0 END, 0)::int
  FROM nodes j
  LEFT JOIN LATERAL (SELECT max(ended_at) AS at FROM attempts WHERE job_id = j.id AND succeeded) s ON true
  LEFT JOIN attempts a ON a.job_id = j.id AND NOT a.succeeded AND (s.at IS NULL OR a.ended_at > s.at)
  WHERE j.graph = 'prd' AND j.kind = 'job'
  GROUP BY j.id, s.at;
$$;

-- Frontier (SPEC.md section 3): unfinished jobs with re-queues left and no live claim on any intent spawned for them.
-- Example call: SELECT * FROM frontier('{integration,mutation,review}');
CREATE FUNCTION frontier(required_checks TEXT[], max_requeues INT DEFAULT 5)
RETURNS TABLE (id UUID, title TEXT)
LANGUAGE sql STABLE AS $$
  SELECT j.id, j.title
  FROM nodes j JOIN job_requeues() q ON q.job_id = j.id
  WHERE j.id IN (SELECT unfinished_job_ids(required_checks))
    AND q.requeues < max_requeues
    AND NOT EXISTS (
      SELECT 1 FROM edges s JOIN claims c ON c.intent_id = s.src
      WHERE s.kind = 'spawns' AND s.dst = j.id
        AND c.released_at IS NULL AND c.lease_until > now());
$$;

-- Unfinished jobs that have used every re-queue (SPEC.md section 8). Each is escalated to a person.
CREATE FUNCTION exhausted_job_ids(required_checks TEXT[], max_requeues INT DEFAULT 5) RETURNS SETOF UUID
LANGUAGE sql STABLE AS $$
  SELECT q.job_id FROM job_requeues() q
  WHERE q.requeues >= max_requeues AND q.job_id IN (SELECT unfinished_job_ids(required_checks));
$$;

-- What a re-queued job's brief adds (SPEC.md section 5): the instruction to choose another strategy, each strategy
-- tried, the last failure of each check in each attempt with its evidence, and open challenges. Covers the attempts
-- since the job last succeeded, and that success, whose strategy did not hold. Empty for a first attempt.
-- Example call: SELECT * FROM retry_brief('<job uuid>');
CREATE FUNCTION retry_brief(job UUID)
RETURNS TABLE (attempt INT, item TEXT, detail TEXT, artifact TEXT)
LANGUAGE sql STABLE AS $$
  WITH numbered AS (
    SELECT row_number() OVER (ORDER BY a.started_at, a.id)::int AS n, a.* FROM attempts a WHERE a.job_id = job),
  tried AS (
    SELECT * FROM numbered
    WHERE ended_at IS NOT NULL AND n >= coalesce((SELECT max(n) FROM numbered WHERE succeeded), 1)),
  crit AS (
    SELECT c.id, c.title FROM edges u JOIN nodes c ON c.id = u.dst AND c.kind = 'criterion' AND c.status <> 'superseded'
    WHERE u.kind = 'pursues' AND u.src = job),
  failures AS (
    SELECT DISTINCT ON (t.n, ev.test_node, ev.check_type)
           t.n, crit.title, ev.check_type, ev.summary, ev.artifact
    FROM crit
    JOIN edges p ON p.kind = 'proves' AND p.dst = crit.id
    JOIN nodes tn ON tn.id = p.src AND tn.status <> 'superseded'
    JOIN evidence ev ON ev.test_node = p.src AND NOT ev.passed
    CROSS JOIN LATERAL (SELECT x.n FROM numbered x WHERE x.started_at <= ev.run_at ORDER BY x.n DESC LIMIT 1) t
    WHERE t.n IN (SELECT n FROM tried)
    ORDER BY t.n, ev.test_node, ev.check_type, ev.run_at DESC)
  SELECT NULL::int, 'instruction',
         'Earlier attempts did not hold. Read what failed, then choose a strategy different from every one listed.', NULL::text
  WHERE EXISTS (SELECT 1 FROM tried)
  UNION ALL
  SELECT n, 'strategy', strategy, NULL FROM tried
  UNION ALL
  SELECT n, 'failure', concat_ws(': ', title, check_type, summary), artifact FROM failures
  UNION ALL
  SELECT NULL, 'challenge', concat_ws(': ', crit.title, f.title), NULL
  FROM crit JOIN edges ch ON ch.kind = 'challenges' AND ch.dst = crit.id
  JOIN nodes f ON f.id = ch.src AND f.status = 'open'
  WHERE EXISTS (SELECT 1 FROM tried);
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
-- any of them was spawned for a delivered job whose live criteria are all proven.
-- Example call: SELECT * FROM anchor_coverage('{integration,mutation,review}');
CREATE FUNCTION anchor_coverage(required_checks TEXT[])
RETURNS TABLE (asset_ref TEXT, intents BIGINT, covered BOOLEAN)
LANGUAGE sql STABLE AS $$
  SELECT a.asset_ref,
         count(DISTINCT a.node_id),
         coalesce(bool_or(s.dst IN (SELECT delivered_job_ids())
           AND NOT EXISTS (
             SELECT 1 FROM edges u JOIN nodes c ON c.id = u.dst AND c.kind = 'criterion' AND c.status <> 'superseded'
             WHERE u.kind = 'pursues' AND u.src = s.dst
               AND c.id NOT IN (SELECT proven_criterion_ids(required_checks)))), false)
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
-- concepts on the intent or its job, hints, and must-know facts. A re-queued job's brief adds retry_brief.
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
  JOIN evidence ev ON ev.test_node = p.src AND ev.check_type = ANY (criterion_checks(c.payload, required_checks))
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
-- WO4 judges a report by the live criteria its job pursues. Concepts and superseded criteria are not proven by the
-- query, so a job that pursues nothing else is left out rather than counted as a false claim.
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
         round((SELECT count(*) FILTER (WHERE g.live > 0 AND g.live = g.proven)::numeric / NULLIF(count(*), 0)
                FROM claims c JOIN edges s ON s.src = c.intent_id AND s.kind = 'spawns'
                CROSS JOIN LATERAL (
                  SELECT count(*) AS pursued,
                         count(*) FILTER (WHERE n.kind = 'criterion' AND n.status <> 'superseded') AS live,
                         count(*) FILTER (WHERE n.id IN (SELECT proven_criterion_ids(required_checks))) AS proven
                  FROM edges u JOIN nodes n ON n.id = u.dst
                  WHERE u.kind = 'pursues' AND u.src = s.dst) g
                WHERE c.reported_success AND c.claimed_at >= period_start AND c.claimed_at < period_end
                  AND (g.live > 0 OR g.pursued = 0)), 3)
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
