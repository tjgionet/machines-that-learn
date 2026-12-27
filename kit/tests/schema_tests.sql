-- Schema tests: load schema.sql into an empty PostgreSQL 16 database, then check every
-- proof, scheduling, context, and measure query against small samples with known answers.
-- Run from the repository root:  psql -v ON_ERROR_STOP=1 -f tests/schema_tests.sql
-- Each scenario runs in its own transaction and is rolled back. Any failed check stops the run.

\set ON_ERROR_STOP 1
\ir ../schema.sql

CREATE FUNCTION pg_temp.expect(label TEXT, ok BOOLEAN) RETURNS VOID
LANGUAGE plpgsql AS $$
BEGIN
  IF ok IS NOT TRUE THEN
    RAISE EXCEPTION 'FAIL: %', label;
  END IF;
  RAISE NOTICE 'ok: %', label;
END $$;

-- ---------------------------------------------------------------------------
-- Scenario 1: proof, frontier, overlap, fact reuse, coverage, challenges
-- ---------------------------------------------------------------------------
BEGIN;
INSERT INTO nodes(id, graph, kind, title) VALUES
 ('00000000-0000-0000-0000-000000000061','prd','criterion','criterion of the first job'),
 ('00000000-0000-0000-0000-000000000062','prd','criterion','criterion of the second job'),
 ('00000000-0000-0000-0000-000000000001','prd','job','Export data'),
 ('00000000-0000-0000-0000-000000000002','prd','job','Import data'),
 ('00000000-0000-0000-0000-000000000011','exploration','test','export test'),
 ('00000000-0000-0000-0000-000000000012','exploration','test','import test'),
 ('00000000-0000-0000-0000-000000000021','exploration','intent','build export'),
 ('00000000-0000-0000-0000-000000000022','exploration','intent','build import'),
 ('00000000-0000-0000-0000-000000000031','exploration','fact','api limit 1MB'),
 ('00000000-0000-0000-0000-000000000041','exploration','finding','reviewer: hollow?');
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000061','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000062','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','00000000-0000-0000-0000-000000000061','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000012','00000000-0000-0000-0000-000000000062','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000021','00000000-0000-0000-0000-000000000001','spawns'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000022','00000000-0000-0000-0000-000000000002','spawns'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000021','00000000-0000-0000-0000-000000000031','yields'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000022','00000000-0000-0000-0000-000000000031','uses');
INSERT INTO anchors VALUES
 ('00000000-0000-0000-0000-000000000021','svc/export'),
 ('00000000-0000-0000-0000-000000000022','svc/import'),
 ('00000000-0000-0000-0000-000000000022','svc/export');
INSERT INTO evidence(id, test_node, check_type, passed) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','integration',true),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','mutation',true),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','review',true),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000012','integration',true),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000012','mutation',false),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000012','review',true);
INSERT INTO claims(id, intent_id, worker_id, branch, lease_until) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000021','w1','b1',now() + interval '1 hour');

SELECT pg_temp.expect('proof: only the criterion whose required checks all pass is proven',
  (SELECT array_agg(id) FROM proven_criterion_ids('{integration,mutation,review}') p(id))
  = ARRAY['00000000-0000-0000-0000-000000000061'::uuid]);
INSERT INTO deliveries(id, job_id, pr, final) VALUES (gen_random_uuid(),'00000000-0000-0000-0000-000000000001','https://example.com/pr/1',true);
SELECT pg_temp.expect('frontier: holds the job not yet delivered with no live claim',
  (SELECT array_agg(title) FROM frontier('{integration,mutation,review}')) = ARRAY['Import data']);
SELECT pg_temp.expect('overlap: an intent sharing an anchor with a live claim on another job is held back',
  overlaps_live_claim('00000000-0000-0000-0000-000000000022'));
SELECT pg_temp.expect('fact reuse: one of two intents used a fact another intent yielded',
  (SELECT round(rate, 2) FROM fact_reuse_rate) = 0.50);
SELECT pg_temp.expect('coverage: an anchor touched for a delivered job is covered',
  (SELECT covered FROM anchor_coverage('{integration,mutation,review}') WHERE asset_ref = 'svc/export'));
SELECT pg_temp.expect('coverage: counts the intents that touched each anchor',
  (SELECT intents FROM anchor_coverage('{integration,mutation,review}') WHERE asset_ref = 'svc/export') = 2);
SELECT pg_temp.expect('coverage: an anchor touched only for a job not yet delivered is not covered',
  NOT (SELECT covered FROM anchor_coverage('{integration,mutation,review}') WHERE asset_ref = 'svc/import'));

INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000041','00000000-0000-0000-0000-000000000061','challenges');
SELECT pg_temp.expect('proof: an open challenge blocks proof',
  NOT EXISTS (SELECT 1 FROM proven_criterion_ids('{integration,mutation,review}')));
ROLLBACK;

-- ---------------------------------------------------------------------------
-- Scenario 2: check types, ensembles, cross-run reuse, cost per proven job
-- ---------------------------------------------------------------------------
BEGIN;
INSERT INTO budgets(run_id, cost_used) VALUES
 ('aaaaaaaa-0000-0000-0000-000000000000', 40.00),
 ('bbbbbbbb-0000-0000-0000-000000000000', 30.00);
INSERT INTO nodes(id, graph, kind, title, run_id, created_at) VALUES
 ('00000000-0000-0000-0000-000000000061','prd','criterion','criterion of the first job',NULL,now()),
 ('00000000-0000-0000-0000-000000000062','prd','criterion','criterion of the second job',NULL,now()),
 ('00000000-0000-0000-0000-000000000001','prd','job','Export data',NULL,now() - interval '2 day'),
 ('00000000-0000-0000-0000-000000000002','prd','job','Import data',NULL,now() - interval '2 day'),
 ('00000000-0000-0000-0000-000000000003','prd','job','Unrelated job',NULL,now()),
 ('00000000-0000-0000-0000-000000000011','exploration','test','export test',NULL,now() - interval '2 day'),
 ('00000000-0000-0000-0000-000000000012','exploration','test','import test',NULL,now() - interval '2 day'),
 ('00000000-0000-0000-0000-000000000021','exploration','intent','export A','aaaaaaaa-0000-0000-0000-000000000000',now() - interval '1 day'),
 ('00000000-0000-0000-0000-000000000031','exploration','fact','api limit 1MB','aaaaaaaa-0000-0000-0000-000000000000',now() - interval '1 day'),
 ('00000000-0000-0000-0000-000000000022','exploration','intent','import attempt 1','bbbbbbbb-0000-0000-0000-000000000000',now()),
 ('00000000-0000-0000-0000-000000000023','exploration','intent','import attempt 2','bbbbbbbb-0000-0000-0000-000000000000',now()),
 ('00000000-0000-0000-0000-000000000024','exploration','intent','unrelated work','bbbbbbbb-0000-0000-0000-000000000000',now()),
 ('00000000-0000-0000-0000-000000000025','exploration','intent','variant hunt','bbbbbbbb-0000-0000-0000-000000000000',now()),
 ('00000000-0000-0000-0000-000000000041','exploration','finding','escaped defect',NULL,now());
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000061','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000062','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','00000000-0000-0000-0000-000000000061','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000012','00000000-0000-0000-0000-000000000062','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000021','00000000-0000-0000-0000-000000000001','spawns'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000022','00000000-0000-0000-0000-000000000002','spawns'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000023','00000000-0000-0000-0000-000000000002','spawns'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000024','00000000-0000-0000-0000-000000000003','spawns'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000021','00000000-0000-0000-0000-000000000031','yields'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000022','00000000-0000-0000-0000-000000000031','uses'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000041','00000000-0000-0000-0000-000000000025','triggers'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000025','00000000-0000-0000-0000-000000000041','variant_of');
INSERT INTO anchors VALUES
 ('00000000-0000-0000-0000-000000000022','svc/import'),
 ('00000000-0000-0000-0000-000000000023','svc/import'),
 ('00000000-0000-0000-0000-000000000024','svc/import');
INSERT INTO evidence(id, test_node, check_type, passed) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','integration',true),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','reproduction',true),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','static',true),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','mutation',true),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','review',true);
INSERT INTO claims(id, intent_id, worker_id, branch, lease_until) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000022','w1','b1',now() + interval '1 hour');

SELECT pg_temp.expect('proof: newer check types count toward proof',
  (SELECT array_agg(id) FROM proven_criterion_ids('{integration,reproduction,static,mutation,review}') p(id))
  = ARRAY['00000000-0000-0000-0000-000000000061'::uuid]);
INSERT INTO deliveries(id, job_id, pr, final) VALUES (gen_random_uuid(),'00000000-0000-0000-0000-000000000001','https://example.com/pr/1',true);
SELECT pg_temp.expect('overlap: a sibling attempt on the same job is not held back (ensemble)',
  NOT overlaps_live_claim('00000000-0000-0000-0000-000000000023'));
SELECT pg_temp.expect('overlap: an intent for a different job on the same anchor is held back',
  overlaps_live_claim('00000000-0000-0000-0000-000000000024'));
SELECT pg_temp.expect('cross-run reuse: one of five intents used a fact from an earlier run',
  (SELECT round(rate, 2) FROM cross_run_reuse_rate) = 0.20);
SELECT pg_temp.expect('cost per delivered job: run A spent 40.00 and delivered one job',
  cost_per_delivered_job('aaaaaaaa-0000-0000-0000-000000000000') = 40.00);
SELECT pg_temp.expect('cost per delivered job: a run that delivered nothing has no value',
  cost_per_delivered_job('bbbbbbbb-0000-0000-0000-000000000000') IS NULL);
SELECT pg_temp.expect('frontier: excludes delivered jobs and jobs with live work',
  (SELECT array_agg(title) FROM frontier('{integration,reproduction,static,mutation,review}')) = ARRAY['Unrelated job']);
ROLLBACK;

-- ---------------------------------------------------------------------------
-- Scenario 3: least context: retrieval scope, brief and index, use rate, misses
-- ---------------------------------------------------------------------------
BEGIN;
INSERT INTO nodes(id, graph, kind, title, payload) VALUES
 ('00000000-0000-0000-0000-000000000001','prd','job','Export','{}'),
 ('00000000-0000-0000-0000-000000000002','prd','job','Auth','{}'),
 ('00000000-0000-0000-0000-000000000003','prd','job','Other','{}'),
 ('00000000-0000-0000-0000-000000000101','adr','concept','Use streaming for exports','{}'),
 ('00000000-0000-0000-0000-000000000021','exploration','intent','build export','{}'),
 ('00000000-0000-0000-0000-000000000022','exploration','intent','build auth','{}'),
 ('00000000-0000-0000-0000-000000000023','exploration','intent','build other','{}'),
 ('00000000-0000-0000-0000-000000000031','exploration','fact','export: 1MB limit','{}'),
 ('00000000-0000-0000-0000-000000000032','exploration','fact','auth: tokens expire 5m','{}'),
 ('00000000-0000-0000-0000-000000000033','exploration','fact','other: superseded','{}'),
 ('00000000-0000-0000-0000-000000000034','exploration','fact','export: never log PII','{"must_know":"true"}'),
 ('00000000-0000-0000-0000-000000000035','exploration','hint','export: try batching','{}'),
 ('00000000-0000-0000-0000-000000000036','exploration','fact','other: current','{}'),
 ('00000000-0000-0000-0000-000000000041','exploration','finding','export: request too large','{}');
UPDATE nodes SET status = 'superseded' WHERE id = '00000000-0000-0000-0000-000000000033';
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000021','00000000-0000-0000-0000-000000000001','spawns'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000022','00000000-0000-0000-0000-000000000002','spawns'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000023','00000000-0000-0000-0000-000000000003','spawns'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000002','requires'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000101','00000000-0000-0000-0000-000000000001','constrains'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000021','00000000-0000-0000-0000-000000000041','yields'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000021','00000000-0000-0000-0000-000000000032','uses');
INSERT INTO anchors VALUES
 ('00000000-0000-0000-0000-000000000021','svc/export'),
 ('00000000-0000-0000-0000-000000000022','svc/auth'),
 ('00000000-0000-0000-0000-000000000023','svc/other'),
 ('00000000-0000-0000-0000-000000000031','svc/export'),
 ('00000000-0000-0000-0000-000000000032','svc/auth'),
 ('00000000-0000-0000-0000-000000000033','svc/other'),
 ('00000000-0000-0000-0000-000000000036','svc/other'),
 ('00000000-0000-0000-0000-000000000034','svc/export'),
 ('00000000-0000-0000-0000-000000000035','svc/export'),
 ('00000000-0000-0000-0000-000000000041','svc/export');
INSERT INTO retrievals(id, intent_id, node_id, query, refused) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000021','00000000-0000-0000-0000-000000000032','search auth',false),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000021','00000000-0000-0000-0000-000000000036','get other',true);

SELECT pg_temp.expect('scope: includes own anchors and anchors of required jobs, nothing else',
  (SELECT count(*) FROM retrieval_scope('00000000-0000-0000-0000-000000000021')) = 5
  AND NOT EXISTS (SELECT 1 FROM retrieval_scope('00000000-0000-0000-0000-000000000021') s(id)
                  WHERE s.id IN ('00000000-0000-0000-0000-000000000033','00000000-0000-0000-0000-000000000036')));
SELECT pg_temp.expect('scope: a job that requires nothing sees only its own anchors',
  (SELECT array_agg(s.id) FROM retrieval_scope('00000000-0000-0000-0000-000000000022') s(id))
  = ARRAY['00000000-0000-0000-0000-000000000032'::uuid]);
SELECT pg_temp.expect('scope: superseded items are excluded',
  (SELECT array_agg(s.id) FROM retrieval_scope('00000000-0000-0000-0000-000000000023') s(id))
  = ARRAY['00000000-0000-0000-0000-000000000036'::uuid]);
SELECT pg_temp.expect('brief: concepts, hints, and must-know facts are pushed; other items indexed',
  (SELECT count(*) FILTER (WHERE delivery = 'pushed') = 3 AND count(*) FILTER (WHERE delivery = 'indexed') = 3
   FROM brief_index('00000000-0000-0000-0000-000000000021')));
SELECT pg_temp.expect('use rate: the one non-refused retrieval was used',
  (SELECT round(rate, 2) FROM retrieval_use_rate) = 1.00);
SELECT pg_temp.expect('misses: an indexed fact not retrieved, on an anchor with a later finding',
  (SELECT array_agg(fact_id) FROM retrieval_misses()) = ARRAY['00000000-0000-0000-0000-000000000031'::uuid]);
ROLLBACK;

-- ---------------------------------------------------------------------------
-- Scenario 4: traces, escalations, agent evaluation, workflow outcomes
-- ---------------------------------------------------------------------------
BEGIN;
INSERT INTO agent_versions(id, role, model, prompt_sha, tools_sha, evaluated_at, eval_score, eval_passed) VALUES
 ('a0000000-0000-0000-0000-000000000001','worker','model-x-2026-10','p1','t1',now(),0.95,true),
 ('a0000000-0000-0000-0000-000000000002','worker','model-x-2026-12','p2','t1',NULL,NULL,NULL);
INSERT INTO nodes(id, graph, kind, title, created_at, payload) VALUES
 ('00000000-0000-0000-0000-000000000061','prd','criterion','criterion of the first job',now(),'{}'),
 ('00000000-0000-0000-0000-000000000062','prd','criterion','criterion of the second job',now(),'{}'),
 ('00000000-0000-0000-0000-000000000001','prd','job','Export',now() - interval '10 hours','{}'),
 ('00000000-0000-0000-0000-000000000002','prd','job','Import',now() - interval '5 hours','{}'),
 ('00000000-0000-0000-0000-000000000011','exploration','test','export test',now(),'{}'),
 ('00000000-0000-0000-0000-000000000012','exploration','test','import test',now(),'{}'),
 ('00000000-0000-0000-0000-000000000021','exploration','intent','export work',now(),'{}'),
 ('00000000-0000-0000-0000-000000000022','exploration','intent','import work',now(),'{}'),
 ('00000000-0000-0000-0000-000000000041','exploration','finding','escaped bug',now(),'{"escaped":true}'),
 ('00000000-0000-0000-0000-000000000042','exploration','finding','followed injection',now(),'{"safety_incident":true}');
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000061','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000062','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','00000000-0000-0000-0000-000000000061','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000012','00000000-0000-0000-0000-000000000062','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000021','00000000-0000-0000-0000-000000000001','spawns'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000022','00000000-0000-0000-0000-000000000002','spawns');
INSERT INTO evidence(id, test_node, check_type, passed, run_at) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','integration',true,now() - interval '3 hours'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','mutation',true,now() - interval '2 hours'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000012','integration',true,now()),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000012','mutation',false,now());
INSERT INTO claims(id, intent_id, worker_id, agent_version, branch, lease_until, released_at, reported_success) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000021','w1','a0000000-0000-0000-0000-000000000001','b1',now(),now(),true),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000022','w2','a0000000-0000-0000-0000-000000000002','b2',now(),now(),true);
INSERT INTO tool_calls(id, intent_id, tool, input_sha, output_sha, ended_at, cost) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000021','run_tests','i','o',now(),3.00),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000022','edit_file','i',NULL,now(),1.00);
INSERT INTO escalations(id, job_id, trigger, changed_outcome, human_minutes) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000001','open challenge',true,12),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000002','repeated failure',false,6);
INSERT INTO dependency_changes(id, intent_id, ecosystem, package, change, verified, merged) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000022','pypi','reqeusts','add',false,false);

SELECT pg_temp.expect('traces: half of finished intents have complete traces',
  (SELECT round(rate, 2) FROM trace_completeness) = 0.50);
SELECT pg_temp.expect('escalations: half changed the outcome',
  (SELECT round(rate, 2) FROM escalation_precision) = 0.50);
SELECT pg_temp.expect('evaluation: work by the unevaluated version is flagged',
  (SELECT array_agg(agent_version) FROM unevaluated_work) = ARRAY['a0000000-0000-0000-0000-000000000002'::uuid]);

INSERT INTO deliveries(id, job_id, pr, final, merged_at) VALUES (gen_random_uuid(),'00000000-0000-0000-0000-000000000001','https://example.com/pr/1',true,now() - interval '2 hours');
CREATE TEMP TABLE wo AS
  SELECT outcome, value FROM workflow_outcomes('{integration,mutation}', now() - interval '28 days', now() + interval '1 minute');
SELECT pg_temp.expect('WO1: median lead time is 8 hours', (SELECT value FROM wo WHERE outcome = 'WO1') = 8.0);
SELECT pg_temp.expect('WO2: one job delivered in four weeks is 0.25 per week', (SELECT value FROM wo WHERE outcome = 'WO2') = 0.25);
SELECT pg_temp.expect('WO3: one escaped defect per delivered job is 100 per 100', (SELECT value FROM wo WHERE outcome = 'WO3') = 100.0);
SELECT pg_temp.expect('WO4: one of two success reports was confirmed', (SELECT value FROM wo WHERE outcome = 'WO4') = 0.500);
SELECT pg_temp.expect('WO5: cost 4.00 over one delivered job', (SELECT value FROM wo WHERE outcome = 'WO5') = 4.00);
SELECT pg_temp.expect('WO6: 18 human minutes over one delivered job', (SELECT value FROM wo WHERE outcome = 'WO6') = 18.0);
SELECT pg_temp.expect('WO7: one safety incident', (SELECT value FROM wo WHERE outcome = 'WO7') = 1);

UPDATE dependency_changes SET merged = true;
SELECT pg_temp.expect('WO7: an unverified dependency that merged counts as an incident',
  (SELECT value FROM workflow_outcomes('{integration,mutation}', now() - interval '28 days', now() + interval '1 minute')
   WHERE outcome = 'WO7') = 2);
ROLLBACK;

-- ---------------------------------------------------------------------------
-- Scenario 5: one passing test cannot outvote a failing one
-- ---------------------------------------------------------------------------
BEGIN;
INSERT INTO nodes(id, graph, kind, title) VALUES
 ('00000000-0000-0000-0000-000000000061','prd','criterion','criterion of the first job'),
 ('00000000-0000-0000-0000-000000000001','prd','job','Two tests, one failing'),
 ('00000000-0000-0000-0000-000000000011','exploration','test','passing test'),
 ('00000000-0000-0000-0000-000000000012','exploration','test','failing test');
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000061','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','00000000-0000-0000-0000-000000000061','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000012','00000000-0000-0000-0000-000000000061','proves');
INSERT INTO evidence(id, test_node, check_type, passed, run_at) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','integration',true, now()),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000012','integration',true, now() - interval '1 hour'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000012','integration',false,now());
SELECT pg_temp.expect('proof: a failing latest run on any proving test blocks proof',
  NOT EXISTS (SELECT 1 FROM proven_criterion_ids('{integration}')));
UPDATE evidence SET passed = true WHERE NOT passed;
SELECT pg_temp.expect('proof: once every proving test passes, the criterion is proven',
  EXISTS (SELECT 1 FROM proven_criterion_ids('{integration}')));
ROLLBACK;

-- ---------------------------------------------------------------------------
-- Scenario 6: sources beyond the PRD (E14): enterprise requirements and architecture decisions, made of criteria
-- and concepts; scope, proof through their own criteria, waivers per mandate
-- ---------------------------------------------------------------------------
BEGIN;
INSERT INTO nodes(id, graph, kind, title, payload) VALUES
 ('00000000-0000-0000-0000-000000000001','prd','job','Take payment','{}'),
 ('00000000-0000-0000-0000-000000000002','prd','job','Show receipt','{}'),
 ('00000000-0000-0000-0000-000000000061','prd','criterion','A card payment succeeds','{}'),
 ('00000000-0000-0000-0000-000000000062','prd','criterion','A receipt is shown','{}'),
 ('00000000-0000-0000-0000-000000000081','prd','done_when','A customer can pay and see a receipt','{}'),
 ('00000000-0000-0000-0000-000000000021','exploration','intent','build payment','{}'),
 ('00000000-0000-0000-0000-000000000022','exploration','intent','build receipt','{}'),
 ('00000000-0000-0000-0000-000000000051','enterprise','requirement','No secrets in logs','{"applies_to":"all"}'),
 ('00000000-0000-0000-0000-000000000052','enterprise','requirement','Card data encrypted at rest','{"applies_to":"svc/pay"}'),
 ('00000000-0000-0000-0000-000000000053','adr','decision','Only the standard library','{"applies_to":"all"}'),
 ('00000000-0000-0000-0000-000000000054','adr','decision','Prefer small modules','{"applies_to":"all"}'),
 ('00000000-0000-0000-0000-000000000055','adr','concept','Keep each module small enough to read at once','{}'),
 ('00000000-0000-0000-0000-000000000056','adr','decision','An empty decision','{"applies_to":"all"}'),
 ('00000000-0000-0000-0000-000000000057','adr','concept','Name modules for what they do','{}'),
 ('00000000-0000-0000-0000-000000000071','enterprise','criterion','No log line holds a secret','{}'),
 ('00000000-0000-0000-0000-000000000072','enterprise','criterion','Stored card numbers are encrypted','{}'),
 ('00000000-0000-0000-0000-000000000073','adr','criterion','No import outside the standard library','{}'),
 ('00000000-0000-0000-0000-000000000011','exploration','test','payment works','{}'),
 ('00000000-0000-0000-0000-000000000012','exploration','test','receipt works','{}'),
 ('00000000-0000-0000-0000-000000000013','exploration','test','logs hold no secret','{}'),
 ('00000000-0000-0000-0000-000000000014','exploration','test','stored cards are encrypted','{}'),
 ('00000000-0000-0000-0000-000000000015','exploration','test','imports are standard','{}');
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000001','00000000-0000-0000-0000-000000000061','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000061','00000000-0000-0000-0000-000000000081','serves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000062','00000000-0000-0000-0000-000000000081','serves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000002','00000000-0000-0000-0000-000000000062','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000021','00000000-0000-0000-0000-000000000001','spawns'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000022','00000000-0000-0000-0000-000000000002','spawns'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','00000000-0000-0000-0000-000000000061','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000012','00000000-0000-0000-0000-000000000062','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000055','00000000-0000-0000-0000-000000000054','part_of'),
 -- The decision's criterion exists from the start, so it is a source; the requirements' criteria come later.
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000073','00000000-0000-0000-0000-000000000053','serves');
INSERT INTO anchors VALUES
 ('00000000-0000-0000-0000-000000000021','svc/pay/api'),
 ('00000000-0000-0000-0000-000000000022','svc/ui/receipt');
INSERT INTO evidence(id, test_node, check_type, passed) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000011','integration',true),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000012','integration',true);

SELECT pg_temp.expect('mandates: makeup is computed from content: checkable, guidance, empty; no flag',
  (SELECT makeup FROM mandate_makeup WHERE id = '00000000-0000-0000-0000-000000000053') = 'checkable'
  AND (SELECT makeup FROM mandate_makeup WHERE id = '00000000-0000-0000-0000-000000000054') = 'guidance'
  AND (SELECT makeup FROM mandate_makeup WHERE id = '00000000-0000-0000-0000-000000000056') = 'empty');
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000057','00000000-0000-0000-0000-000000000053','part_of');
SELECT pg_temp.expect('mandates: criteria and concepts together are partly checkable',
  (SELECT makeup FROM mandate_makeup WHERE id = '00000000-0000-0000-0000-000000000053') = 'partly');
SELECT pg_temp.expect('mandates: in scope when it applies to all, or to an anchor of a job''s work; concept-only decisions are guidance',
  (SELECT array_agg(mandate_id ORDER BY mandate_id) FROM mandates_in_scope('{integration}'))
  = ARRAY['00000000-0000-0000-0000-000000000051'::uuid,'00000000-0000-0000-0000-000000000052'::uuid,'00000000-0000-0000-0000-000000000053'::uuid]);
SELECT pg_temp.expect('mandates: nothing holds another: an unserved requirement is reported as itself, and product criteria stay proven',
  (SELECT array_agg(id ORDER BY id) FROM proven_criterion_ids('{integration}') p(id) WHERE id IN ('00000000-0000-0000-0000-000000000061','00000000-0000-0000-0000-000000000062')) = ARRAY['00000000-0000-0000-0000-000000000061'::uuid, '00000000-0000-0000-0000-000000000062'::uuid]
  AND (SELECT status FROM mandate_status('{integration}') WHERE mandate_id = '00000000-0000-0000-0000-000000000051') = 'unserved');

INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000071','00000000-0000-0000-0000-000000000051','serves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000072','00000000-0000-0000-0000-000000000052','serves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000013','00000000-0000-0000-0000-000000000071','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000015','00000000-0000-0000-0000-000000000073','proves');
INSERT INTO evidence(id, test_node, check_type, passed) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000013','integration',true),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000015','integration',true);
SELECT pg_temp.expect('mandates: each is met through its own criteria; one with an untested criterion is unmet',
  (SELECT status FROM mandate_status('{integration}') WHERE mandate_id = '00000000-0000-0000-0000-000000000051') = 'met'
  AND (SELECT status FROM mandate_status('{integration}') WHERE mandate_id = '00000000-0000-0000-0000-000000000053') = 'met'
  AND (SELECT status FROM mandate_status('{integration}') WHERE mandate_id = '00000000-0000-0000-0000-000000000052') = 'unmet');
SELECT pg_temp.expect('mandates: two of three in scope have a criterion with a test',
  (SELECT round(served_share, 2) FROM mandate_coverage) = 0.67 AND (SELECT in_scope FROM mandate_coverage) = 3);

INSERT INTO waivers(id, mandate_id, approved_by, reason, expires_at) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000052','secops','vault migration pending', now() - interval '1 day');
SELECT pg_temp.expect('mandates: an expired waiver does not count',
  (SELECT status FROM mandate_status('{integration}') WHERE mandate_id = '00000000-0000-0000-0000-000000000052') = 'unmet');
INSERT INTO waivers(id, mandate_id, approved_by, reason, expires_at) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000052','secops','vault migration pending', now() + interval '30 days');
SELECT pg_temp.expect('mandates: an active waiver from the owner waives the mandate',
  (SELECT status FROM mandate_status('{integration}') WHERE mandate_id = '00000000-0000-0000-0000-000000000052') = 'waived'
  AND (SELECT active_waivers FROM mandate_coverage) = 1);

INSERT INTO evidence(id, test_node, check_type, passed, run_at) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000015','integration',false, now() + interval '1 minute');
SELECT pg_temp.expect('mandates: a failing test of a decision''s criterion unmeets the decision, and no product criterion',
  (SELECT status FROM mandate_status('{integration}') WHERE mandate_id = '00000000-0000-0000-0000-000000000053') = 'unmet'
  AND (SELECT array_agg(id ORDER BY id) FROM proven_criterion_ids('{integration}') p(id) WHERE id IN ('00000000-0000-0000-0000-000000000061','00000000-0000-0000-0000-000000000062')) = ARRAY['00000000-0000-0000-0000-000000000061'::uuid, '00000000-0000-0000-0000-000000000062'::uuid]);
ROLLBACK;

-- ---------------------------------------------------------------------------
-- Scenario 7: the tree: outcome, Done when lines, criteria, tests; jobs pursue criteria
-- ---------------------------------------------------------------------------
BEGIN;
INSERT INTO nodes(id, graph, kind, title) VALUES
 ('00000000-0000-0000-0000-000000000101','prd','outcome','A child can play on a phone'),
 ('00000000-0000-0000-0000-000000000111','prd','done_when','The board fits the screen'),
 ('00000000-0000-0000-0000-000000000112','prd','done_when','Nothing needs reading'),
 ('00000000-0000-0000-0000-000000000113','prd','done_when','The old title shows'),
 ('00000000-0000-0000-0000-000000000114','prd','done_when','Everything else still works'),
 ('00000000-0000-0000-0000-000000000121','prd','criterion','Board fits before play'),
 ('00000000-0000-0000-0000-000000000122','prd','criterion','Board fits during play'),
 ('00000000-0000-0000-0000-000000000123','prd','criterion','No words on screen'),
 ('00000000-0000-0000-0000-000000000124','prd','criterion','Title visible (replaced)'),
 ('00000000-0000-0000-0000-000000000131','prd','job','Fit the board'),
 ('00000000-0000-0000-0000-000000000132','prd','job','Remove words'),
 ('00000000-0000-0000-0000-000000000141','exploration','test','fits before and during play'),
 ('00000000-0000-0000-0000-000000000142','exploration','test','fits during play, landscape'),
 ('00000000-0000-0000-0000-000000000143','exploration','test','no words'),
 ('00000000-0000-0000-0000-000000000144','exploration','test','a helper with no criterion');
UPDATE nodes SET status = 'superseded' WHERE id = '00000000-0000-0000-0000-000000000124';
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000111','00000000-0000-0000-0000-000000000101','part_of'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000112','00000000-0000-0000-0000-000000000101','part_of'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000113','00000000-0000-0000-0000-000000000101','part_of'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000121','00000000-0000-0000-0000-000000000111','serves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000122','00000000-0000-0000-0000-000000000111','serves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000123','00000000-0000-0000-0000-000000000112','serves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000124','00000000-0000-0000-0000-000000000113','serves'),
 -- One job pursues two criteria; a second job pursues one of them too.
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000131','00000000-0000-0000-0000-000000000121','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000131','00000000-0000-0000-0000-000000000122','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000132','00000000-0000-0000-0000-000000000123','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000132','00000000-0000-0000-0000-000000000122','pursues'),
 -- One test proves two criteria.
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000141','00000000-0000-0000-0000-000000000121','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000141','00000000-0000-0000-0000-000000000122','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000142','00000000-0000-0000-0000-000000000122','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000143','00000000-0000-0000-0000-000000000123','proves');
INSERT INTO evidence(id, test_node, check_type, passed) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000141','integration',true),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000142','integration',false),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000143','integration',true);

SELECT pg_temp.expect('tree: a criterion with every proving test passing is proven; one failing test unproves only its own',
  (SELECT array_agg(id ORDER BY id) FROM proven_criterion_ids('{integration}') p(id))
  = ARRAY['00000000-0000-0000-0000-000000000121'::uuid, '00000000-0000-0000-0000-000000000123'::uuid]);
SELECT pg_temp.expect('tree: a job is not proven; two jobs may pursue one criterion, and none is delivered yet',
  NOT EXISTS (SELECT 1 FROM delivered_job_ids()));
SELECT pg_temp.expect('tree: line status: unmet, met, replaced by a later outcome',
  (SELECT array_agg(status ORDER BY done_when_id) FROM done_when_status('{integration}') WHERE outcome_id IS NOT NULL)
  = ARRAY['unmet', 'met', 'replaced']);
SELECT pg_temp.expect('tree: an outcome with an unmet line is not met',
  NOT EXISTS (SELECT 1 FROM met_outcome_ids('{integration}')));
SELECT pg_temp.expect('tree: a test that proves no criterion is a gap',
  (SELECT array_agg(id) FROM tests_without_criteria) = ARRAY['00000000-0000-0000-0000-000000000144'::uuid]);

UPDATE evidence SET passed = true WHERE NOT passed;
SELECT pg_temp.expect('tree: once its tests pass, the outcome is met',
  (SELECT array_agg(id) FROM met_outcome_ids('{integration}') m(id)) = ARRAY['00000000-0000-0000-0000-000000000101'::uuid]);

-- Measures per outcome: its work is both jobs, the intents spawned for them, and their escalations.
UPDATE nodes SET created_at = now() - interval '6 hours' WHERE id = '00000000-0000-0000-0000-000000000101';
UPDATE evidence SET run_at = now() WHERE test_node IN ('00000000-0000-0000-0000-000000000141',
  '00000000-0000-0000-0000-000000000142','00000000-0000-0000-0000-000000000143');
INSERT INTO nodes(id, graph, kind, title) VALUES
 ('00000000-0000-0000-0000-000000000151','exploration','intent','fit work'),
 ('00000000-0000-0000-0000-000000000152','exploration','intent','words work');
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000151','00000000-0000-0000-0000-000000000131','spawns'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000152','00000000-0000-0000-0000-000000000132','spawns');
INSERT INTO tool_calls(id, intent_id, tool, cost) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000151','run_tests',2.00),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000152','edit_file',3.00);
INSERT INTO escalations(id, job_id, trigger, human_minutes) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000131','open challenge',10);
SELECT pg_temp.expect('per outcome: lead time, jobs, cost, and human minutes of its work',
  (SELECT lead_time_hours = 6.0 AND jobs = 2 AND cost = 5.00 AND human_minutes = 10
   FROM outcome_measures('{integration}') WHERE outcome_id = '00000000-0000-0000-0000-000000000101'));
CREATE TEMP TABLE owo AS
  SELECT outcome, value FROM outcome_workflow_outcomes('{integration}', now() - interval '28 days', now() + interval '1 minute');
SELECT pg_temp.expect('per outcome: one met outcome in four weeks is 0.25 per week, at 5.00 and 10 minutes',
  (SELECT value FROM owo WHERE outcome = 'WO2') = 0.25
  AND (SELECT value FROM owo WHERE outcome = 'WO5') = 5.00
  AND (SELECT value FROM owo WHERE outcome = 'WO6') = 10.0
  AND (SELECT value FROM owo WHERE outcome = 'WO1') = 6.0);

INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000114','00000000-0000-0000-0000-000000000101','part_of');
SELECT pg_temp.expect('tree: a line no criterion serves keeps its outcome unmet',
  NOT EXISTS (SELECT 1 FROM met_outcome_ids('{integration}'))
  AND (SELECT met_at IS NULL FROM outcome_measures('{integration}') WHERE outcome_id = '00000000-0000-0000-0000-000000000101')
  AND (SELECT status FROM done_when_status('{integration}') WHERE done_when_id = '00000000-0000-0000-0000-000000000114') = 'unserved');
INSERT INTO nodes(id, graph, kind, title) VALUES
 ('00000000-0000-0000-0000-000000000125','prd','criterion','Untested');
INSERT INTO nodes(id, graph, kind, title) VALUES
 ('00000000-0000-0000-0000-000000000133','prd','job','Tidy the modules'),
 ('00000000-0000-0000-0000-000000000126','adr','concept','Keep modules small');
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000133','00000000-0000-0000-0000-000000000126','pursues');
SELECT pg_temp.expect('tree: a job may pursue a concept of a decision; with no criterion, it is accepted by review',
  (SELECT array_agg(id) FROM concept_only_jobs) = ARRAY['00000000-0000-0000-0000-000000000133'::uuid]);
SELECT pg_temp.expect('tree: a criterion no test proves is a gap',
  (SELECT array_agg(id) FROM untested_criteria) = ARRAY['00000000-0000-0000-0000-000000000125'::uuid]);
ROLLBACK;

-- 0.18.0: a criterion passes when all its tests pass; a test with no run of a required check has not passed it.
BEGIN;
INSERT INTO nodes(id, graph, kind, title) VALUES
 ('00000000-0000-0000-0000-000000000801','prd','criterion','Win detected on any line'),
 ('00000000-0000-0000-0000-000000000802','exploration','test','row test'),
 ('00000000-0000-0000-0000-000000000803','exploration','test','column test');
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000802','00000000-0000-0000-0000-000000000801','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000803','00000000-0000-0000-0000-000000000801','proves');
INSERT INTO evidence(id, test_node, check_type, passed) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000802','integration',true);
SELECT pg_temp.expect('all tests pass: a test with no run holds its criterion back',
  NOT EXISTS (SELECT 1 FROM tested_criterion_ids('{integration}') t(id) WHERE id = '00000000-0000-0000-0000-000000000801'));
INSERT INTO evidence(id, test_node, check_type, passed) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000803','integration',true);
SELECT pg_temp.expect('all tests pass: once every test has passed, the criterion is tested',
  EXISTS (SELECT 1 FROM tested_criterion_ids('{integration}') t(id) WHERE id = '00000000-0000-0000-0000-000000000801'));
UPDATE nodes SET status = 'superseded' WHERE id = '00000000-0000-0000-0000-000000000803';
INSERT INTO nodes(id, graph, kind, title) VALUES ('00000000-0000-0000-0000-000000000804','exploration','test','diagonal test');
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000804','00000000-0000-0000-0000-000000000801','proves');
INSERT INTO evidence(id, test_node, check_type, passed) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000804','integration',false);
SELECT pg_temp.expect('all tests pass: one failing test fails it; a superseded test does not count',
  NOT EXISTS (SELECT 1 FROM tested_criterion_ids('{integration}') t(id) WHERE id = '00000000-0000-0000-0000-000000000801'));
ROLLBACK;

-- 0.19.0: one test per criterion.
BEGIN;
INSERT INTO nodes(id, graph, kind, title) VALUES
 ('00000000-0000-0000-0000-000000000901','prd','criterion','A win is detected on any line'),
 ('00000000-0000-0000-0000-000000000902','prd','criterion','A draw is announced'),
 ('00000000-0000-0000-0000-000000000903','exploration','test','win table'),
 ('00000000-0000-0000-0000-000000000904','exploration','test','win again'),
 ('00000000-0000-0000-0000-000000000905','exploration','test','win and draw');
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000903','00000000-0000-0000-0000-000000000901','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000904','00000000-0000-0000-0000-000000000901','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000905','00000000-0000-0000-0000-000000000902','proves');
SELECT pg_temp.expect('one test per criterion: a second test of a criterion is redundant',
  (SELECT array_agg(criterion_id) FROM redundant_criterion_tests) = ARRAY['00000000-0000-0000-0000-000000000901'::uuid]
  AND NOT EXISTS (SELECT 1 FROM tests_with_many_criteria));
UPDATE nodes SET status = 'superseded' WHERE id = '00000000-0000-0000-0000-000000000904';
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000000905','00000000-0000-0000-0000-000000000901','proves');
SELECT pg_temp.expect('one test per criterion: a test of two criteria is listed, and makes its criteria redundant',
  (SELECT array_agg(test_id) FROM tests_with_many_criteria) = ARRAY['00000000-0000-0000-0000-000000000905'::uuid]
  AND (SELECT array_agg(criterion_id) FROM redundant_criterion_tests) = ARRAY['00000000-0000-0000-0000-000000000901'::uuid]);
ROLLBACK;

-- ---------------------------------------------------------------------------
-- 0.21.0: re-queues, checks by kind of criterion, claim accuracy
-- ---------------------------------------------------------------------------
BEGIN;
INSERT INTO nodes(id, graph, kind, title, payload) VALUES
 ('00000000-0000-0000-0000-000000001001','prd','outcome','Exports work','{}'),
 ('00000000-0000-0000-0000-000000001002','prd','done_when','An export opens','{}'),
 ('00000000-0000-0000-0000-000000001003','prd','criterion','File opens','{}'),
 ('00000000-0000-0000-0000-000000001004','prd','job','First job','{}'),
 ('00000000-0000-0000-0000-000000001005','prd','job','Later job','{}'),
 ('00000000-0000-0000-0000-000000001006','exploration','test','open test','{}'),
 ('00000000-0000-0000-0000-000000001007','exploration','intent','first work','{}'),
 ('00000000-0000-0000-0000-000000001008','exploration','intent','later work','{}');
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001002','00000000-0000-0000-0000-000000001001','part_of'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001003','00000000-0000-0000-0000-000000001002','serves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001004','00000000-0000-0000-0000-000000001003','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001005','00000000-0000-0000-0000-000000001003','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001006','00000000-0000-0000-0000-000000001003','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001007','00000000-0000-0000-0000-000000001004','spawns'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001008','00000000-0000-0000-0000-000000001005','spawns');
INSERT INTO anchors VALUES ('00000000-0000-0000-0000-000000001008','svc/export');
INSERT INTO deliveries(id, job_id, pr, final, merged_at) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001004','pr/1',true, now() - interval '20 days'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001005','pr/2',true, now() - interval '19 days');
INSERT INTO attempts(id, job_id, strategy, started_at, ended_at, succeeded) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001005','stream the file', now() - interval '20 days', now() - interval '19 days', true);
INSERT INTO evidence(id, test_node, check_type, passed, run_at) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001006','integration',true, now() - interval '19 days');
SELECT pg_temp.expect('requeue: a delivered job whose criteria are proven stays out of the frontier',
  NOT EXISTS (SELECT 1 FROM frontier('{integration}'))
  AND (SELECT covered FROM anchor_coverage('{integration}') WHERE asset_ref = 'svc/export'));
INSERT INTO evidence(id, test_node, check_type, passed, run_at, summary, artifact) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001006','integration',false, now() - interval '10 days','truncated at 1MB','log/1');
SELECT pg_temp.expect('requeue: when a criterion turns red, only the job delivered last returns, and its anchor is uncovered',
  (SELECT array_agg(title) FROM frontier('{integration}')) = ARRAY['Later job']
  AND NOT (SELECT covered FROM anchor_coverage('{integration}') WHERE asset_ref = 'svc/export'));
SELECT pg_temp.expect('requeue: the brief carries the failure, its evidence, the strategy tried, and the instruction',
  (SELECT count(*) FROM retry_brief('00000000-0000-0000-0000-000000001005') WHERE item = 'instruction') = 1
  AND (SELECT detail FROM retry_brief('00000000-0000-0000-0000-000000001005') WHERE item = 'strategy') = 'stream the file'
  AND (SELECT detail || ' ' || artifact FROM retry_brief('00000000-0000-0000-0000-000000001005') WHERE item = 'failure')
      = 'File opens: integration: truncated at 1MB log/1');
SELECT pg_temp.expect('requeue: a job with no finished attempt has no retry brief',
  NOT EXISTS (SELECT 1 FROM retry_brief('00000000-0000-0000-0000-000000001004')));
INSERT INTO attempts(id, job_id, strategy, started_at, ended_at, succeeded)
 SELECT gen_random_uuid(),'00000000-0000-0000-0000-000000001005','strategy ' || i,
        now() - interval '9 days' + i * interval '1 day', now() - interval '8 days 12 hours' + i * interval '1 day', false
 FROM generate_series(1, 4) i;
SELECT pg_temp.expect('requeue: after four failed re-queues the job may be tried once more',
  (SELECT array_agg(title) FROM frontier('{integration}')) = ARRAY['Later job']
  AND NOT EXISTS (SELECT 1 FROM exhausted_job_ids('{integration}')));
INSERT INTO attempts(id, job_id, strategy, started_at, ended_at, succeeded) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001005','strategy 5', now() - interval '3 days', now() - interval '2 days', false);
SELECT pg_temp.expect('requeue: after five, it leaves the frontier and goes to a person',
  NOT EXISTS (SELECT 1 FROM frontier('{integration}'))
  AND (SELECT array_agg(id) FROM exhausted_job_ids('{integration}') e(id)) = ARRAY['00000000-0000-0000-0000-000000001005'::uuid]);
INSERT INTO nodes(id, graph, kind, title) VALUES ('00000000-0000-0000-0000-000000001009','prd','job','New job');
INSERT INTO attempts(id, job_id, strategy, started_at, ended_at, succeeded)
 SELECT gen_random_uuid(),'00000000-0000-0000-0000-000000001009','s' || i, now() + i * interval '1 minute', now() + i * interval '1 minute', false
 FROM generate_series(1, 5) i;
SELECT pg_temp.expect('requeue: a first pass is not a re-queue, so a new job gets one pass and five re-queues',
  (SELECT requeues FROM job_requeues() WHERE job_id = '00000000-0000-0000-0000-000000001009') = 4
  AND EXISTS (SELECT 1 FROM frontier('{integration}') WHERE title = 'New job'));
ROLLBACK;

BEGIN;
INSERT INTO nodes(id, graph, kind, title, payload) VALUES
 ('00000000-0000-0000-0000-000000001101','prd','criterion','Behavior','{}'),
 ('00000000-0000-0000-0000-000000001102','adr','criterion','Only the standard library','{"proof": "static"}'),
 ('00000000-0000-0000-0000-000000001103','prd','criterion','The wording is kind','{"proof": "human"}'),
 ('00000000-0000-0000-0000-000000001104','prd','criterion','Unknown kind','{"proof": "trust me"}'),
 ('00000000-0000-0000-0000-000000001111','exploration','test','t1','{}'),
 ('00000000-0000-0000-0000-000000001112','exploration','test','t2','{}'),
 ('00000000-0000-0000-0000-000000001113','exploration','test','t3','{}'),
 ('00000000-0000-0000-0000-000000001114','exploration','test','t4','{}'),
 ('00000000-0000-0000-0000-000000001121','enterprise','requirement','No secrets in code','{"applies_to": "all"}'),
 ('00000000-0000-0000-0000-000000001122','enterprise','criterion','Secret scan is clean','{"proof": "static"}'),
 ('00000000-0000-0000-0000-000000001131','prd','job','Mixed job','{}'),
 ('00000000-0000-0000-0000-000000001132','adr','concept','Keep modules small','{}'),
 ('00000000-0000-0000-0000-000000001133','exploration','intent','mixed work','{}');
INSERT INTO edges(id, src, dst, kind) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001111','00000000-0000-0000-0000-000000001101','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001112','00000000-0000-0000-0000-000000001102','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001113','00000000-0000-0000-0000-000000001103','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001114','00000000-0000-0000-0000-000000001104','proves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001122','00000000-0000-0000-0000-000000001121','serves'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001131','00000000-0000-0000-0000-000000001103','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001131','00000000-0000-0000-0000-000000001132','pursues'),
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001133','00000000-0000-0000-0000-000000001131','spawns');
INSERT INTO evidence(id, test_node, check_type, passed)
 SELECT gen_random_uuid(), t::uuid, k, true FROM (VALUES
  ('00000000-0000-0000-0000-000000001111','static'), ('00000000-0000-0000-0000-000000001111','review'),
  ('00000000-0000-0000-0000-000000001112','static'),
  ('00000000-0000-0000-0000-000000001113','human'),
  ('00000000-0000-0000-0000-000000001114','static'), ('00000000-0000-0000-0000-000000001114','human')) v(t, k);
SELECT pg_temp.expect('kinds: a static rule still needs its review, and behavior and unknown kinds need every check',
  (SELECT array_agg(id) FROM proven_criterion_ids('{integration,mutation,review}') p(id)) = ARRAY['00000000-0000-0000-0000-000000001103'::uuid]);
INSERT INTO evidence(id, test_node, check_type, passed) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001112','review',true);
SELECT pg_temp.expect('kinds: a static rule is proven by static and review, a human one by a person',
  (SELECT array_agg(id ORDER BY id) FROM proven_criterion_ids('{integration,mutation,review}') p(id))
  = ARRAY['00000000-0000-0000-0000-000000001102'::uuid, '00000000-0000-0000-0000-000000001103'::uuid]);

SELECT pg_temp.expect('plan: an open criterion of a requirement in scope that no job pursues is listed',
  '00000000-0000-0000-0000-000000001122' IN (SELECT unpursued_criteria('{integration,mutation,review}')));
INSERT INTO waivers(id, mandate_id, approved_by, reason, expires_at) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001121','secops','later', now() + interval '1 day');
SELECT pg_temp.expect('plan: a waived requirement asks for no job',
  '00000000-0000-0000-0000-000000001122' NOT IN (SELECT unpursued_criteria('{integration,mutation,review}')));

INSERT INTO claims(id, intent_id, worker_id, branch, lease_until, released_at, reported_success) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001133','w1','b1', now(), now(), true);
SELECT pg_temp.expect('WO4: a concept the job also pursues does not make a true report false',
  (SELECT value FROM workflow_outcomes('{integration,mutation,review}', now() - interval '1 day', now() + interval '1 day') WHERE outcome = 'WO4') = 1);
UPDATE nodes SET status = 'superseded' WHERE id = '00000000-0000-0000-0000-000000001103';
SELECT pg_temp.expect('WO4: a report whose criteria were all superseded is left out',
  (SELECT value FROM workflow_outcomes('{integration,mutation,review}', now() - interval '1 day', now() + interval '1 day') WHERE outcome = 'WO4') IS NULL);
UPDATE nodes SET status = 'open' WHERE id = '00000000-0000-0000-0000-000000001103';
INSERT INTO evidence(id, test_node, check_type, passed, run_at) VALUES
 (gen_random_uuid(),'00000000-0000-0000-0000-000000001113','human',false, now() + interval '1 minute');
SELECT pg_temp.expect('WO4: a report of success on a red criterion is false',
  (SELECT value FROM workflow_outcomes('{integration,mutation,review}', now() - interval '1 day', now() + interval '1 day') WHERE outcome = 'WO4') = 0);
ROLLBACK;

\echo 'All schema tests passed.'
