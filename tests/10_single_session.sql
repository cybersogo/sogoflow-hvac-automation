\set ON_ERROR_STOP on
\echo N01 P01 single-session TEST ONLY
SELECT current_database()='hvacdb_n01_test'
  AND current_setting('server_version_num')::int BETWEEN 170000 AND 179999
  AND current_user=session_user
  AND EXISTS(SELECT 1 FROM pg_catalog.pg_roles WHERE rolname=session_user AND rolsuper)
  AS safe_to_test \gset
\if :safe_to_test
\else
  \echo STOP: requires hvacdb_n01_test PG17 and admin superuser for fixture session authorization
  SELECT 1/0;
\endif

-- All synthetic changes including fault-trigger are rolled back, with count check afterwards.
SELECT count(*) AS base_cases FROM hvac_domain.cases \gset
SELECT count(*) AS base_intake FROM hvac_domain.case_intake \gset
SELECT count(*) AS base_receipts FROM hvac_domain.case_create_receipts \gset
SELECT count(*) AS base_audit FROM hvac_domain.audit_events \gset
SELECT count(*) AS base_outbox FROM hvac_domain.outbox \gset
SELECT 'n01-test-' || pg_catalog.gen_random_uuid()::text AS test_key \gset

BEGIN ISOLATION LEVEL READ COMMITTED;
SET LOCAL search_path=pg_catalog,pg_temp;
CREATE TEMP TABLE n01_counts_before(cases bigint, intake bigint, receipts bigint, audit bigint, outbox bigint) ON COMMIT DROP;
CREATE FUNCTION pg_temp.n01_assert(p_actual boolean, p_name text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
 IF p_actual IS DISTINCT FROM TRUE THEN
   RAISE EXCEPTION 'N01 ASSERT FAILED: %', p_name;
 END IF;
END $$;
INSERT INTO n01_counts_before VALUES (:base_cases,:base_intake,:base_receipts,:base_audit,:base_outbox);
CREATE FUNCTION pg_temp.n01_assert_counts(p_delta bigint, p_name text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
 PERFORM pg_temp.n01_assert(
   (SELECT count(*) FROM hvac_domain.cases) = b.cases+p_delta AND
   (SELECT count(*) FROM hvac_domain.case_intake)=b.intake+p_delta AND
   (SELECT count(*) FROM hvac_domain.case_create_receipts)=b.receipts+p_delta AND
   (SELECT count(*) FROM hvac_domain.audit_events)=b.audit+p_delta AND
   (SELECT count(*) FROM hvac_domain.outbox)=b.outbox+p_delta, p_name)
 FROM pg_temp.n01_counts_before b;
END $$;

-- Catalog: no caller elevated roles, no role memberships, no direct DML.
SELECT pg_temp.n01_assert((SELECT count(*)=4 AND bool_and(NOT rolcanlogin AND NOT rolsuper AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication AND NOT rolbypassrls AND NOT rolinherit)
 FROM pg_catalog.pg_roles WHERE rolname IN ('hvac_n01_p01_owner','hvac_n01_p01_fixture_a','hvac_n01_p01_fixture_b','hvac_n01_p01_denied')),
 'four restricted test roles');
SELECT pg_temp.n01_assert(NOT EXISTS (
 SELECT FROM pg_catalog.pg_auth_members m
 JOIN pg_catalog.pg_roles r ON r.oid IN (m.member,m.roleid)
 WHERE r.rolname IN ('hvac_n01_p01_owner','hvac_n01_p01_fixture_a','hvac_n01_p01_fixture_b','hvac_n01_p01_denied')
), 'no role memberships for fixture roles/owner');
SELECT pg_temp.n01_assert((
 SELECT p.prosecdef AND p.provolatile='v' AND pg_catalog.pg_get_userbyid(p.proowner)='hvac_n01_p01_owner'
 AND p.prorettype = 'jsonb'::regtype AND NOT p.proretset
 AND 'search_path=pg_catalog, pg_temp'=ANY(p.proconfig)
 FROM pg_catalog.pg_proc p WHERE p.oid='hvac_domain.create_case_v1(text,text,text,jsonb,uuid)'::regprocedure
), 'security definer restricted owner fixed path and volatile command');
SELECT pg_temp.n01_assert((
 SELECT count(*)=2 AND bool_and(pg_catalog.has_schema_privilege(rolname,'hvac_domain','USAGE') AND
  pg_catalog.has_function_privilege(rolname,'hvac_domain.create_case_v1(text,text,text,jsonb,uuid)','EXECUTE') AND
  NOT pg_catalog.has_schema_privilege(rolname,'hvac_domain','CREATE') AND
  NOT pg_catalog.has_database_privilege(rolname,current_database(),'CREATE'))
 FROM pg_catalog.pg_roles WHERE rolname IN ('hvac_n01_p01_fixture_a','hvac_n01_p01_fixture_b')
), 'fixtures limited to use schema and command');
SELECT pg_temp.n01_assert(NOT pg_catalog.has_schema_privilege('hvac_n01_p01_denied','hvac_domain','USAGE')
 AND NOT pg_catalog.has_function_privilege('hvac_n01_p01_denied','hvac_domain.create_case_v1(text,text,text,jsonb,uuid)','EXECUTE'), 'denied role no schema usage/function execute');
SELECT pg_temp.n01_assert(NOT EXISTS (
 SELECT 1 FROM pg_catalog.pg_roles r CROSS JOIN pg_catalog.pg_class c
 JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
 WHERE r.rolname IN ('hvac_n01_p01_fixture_a','hvac_n01_p01_fixture_b','hvac_n01_p01_denied')
 AND n.nspname='hvac_domain' AND c.relkind='r'
 AND (pg_catalog.has_table_privilege(r.oid,c.oid,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') OR
 pg_catalog.has_any_column_privilege(r.oid,c.oid,'SELECT,INSERT,UPDATE,REFERENCES'))
), 'no direct table/column grants');
SELECT pg_temp.n01_assert((
 SELECT count(*)=6 AND bool_and(pg_catalog.pg_get_userbyid(c.relowner)='hvac_n01_p01_owner')
 FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid=c.relnamespace
 WHERE n.nspname='hvac_domain' AND c.relkind='r'
), 'six domain tables only, dedicated owner');
SELECT pg_temp.n01_assert(NOT EXISTS (
 SELECT FROM pg_catalog.pg_roles r WHERE r.rolname='hvac_app'
 AND (pg_catalog.has_schema_privilege(r.oid,'hvac_domain','USAGE') OR pg_catalog.has_function_privilege(r.oid,'hvac_domain.create_case_v1(text,text,text,jsonb,uuid)','EXECUTE'))
), 'existing hvac_app not authorized');
SELECT pg_temp.n01_assert((
 SELECT count(*)=2 AND count(*) FILTER(WHERE login_role='hvac_n01_p01_fixture_a' AND scope='fixture-a' AND account_ref='fixture-account-a')=1
 AND count(*) FILTER(WHERE login_role='hvac_n01_p01_fixture_b' AND scope='fixture-b' AND account_ref='fixture-account-b')=1
 FROM hvac_domain.command_scope_grants), 'exact synthetic grants');

-- Happy, canonical replay (order/whitespace and equivalent JSON number), conflict.
SET SESSION AUTHORIZATION hvac_n01_p01_fixture_a;
SELECT hvac_domain.create_case_v1('fixture-a','fixture-account-a',:'test_key',
 '{"schema_version":1,"description":"SYNTHETIC HVAC fixture"}'::jsonb,
 '00000000-0000-4000-8000-000000000001') AS happy \gset
SELECT hvac_domain.create_case_v1('fixture-a','fixture-account-a',:'test_key',
 '{ "description": "SYNTHETIC HVAC fixture", "schema_version": 1.0 }'::jsonb,
 '00000000-0000-4000-8000-000000000002') AS replay \gset
SELECT hvac_domain.create_case_v1('fixture-a','fixture-account-a',:'test_key',
 '{"schema_version":1,"description":"changed"}'::jsonb,
 '00000000-0000-4000-8000-000000000003') AS conflict \gset
RESET SESSION AUTHORIZATION;
SELECT pg_temp.n01_assert(:'happy'::jsonb = jsonb_build_object('ok',true,'case_id',(:'happy'::jsonb->>'case_id')::uuid,
 'version',1,'status','INTAKE','correlation_id','00000000-0000-4000-8000-000000000001'::uuid)
 AND :'happy'::jsonb->>'case_id' IS NOT NULL, 'exact success response');
SELECT pg_temp.n01_assert(:'replay'::jsonb=:'happy'::jsonb,'replay exact same ID/result/original correlation');
SELECT pg_temp.n01_assert(:'conflict'::jsonb=jsonb_build_object('ok',false,'code','IDEMPOTENCY_CONFLICT',
 'retryable',false,'correlation_id','00000000-0000-4000-8000-000000000003'::uuid),'exact conflict response');
SELECT pg_temp.n01_assert_counts(1,'happy/replay/conflict creates one of every entity');
SELECT pg_temp.n01_assert((
 SELECT count(*)=1 AND bool_and(c.scope='fixture-a' AND c.account_ref='fixture-account-a' AND c.kind IS NULL
 AND c.status='INTAKE' AND c.version=1 AND c.description='SYNTHETIC HVAC fixture'
 AND c.client_id IS NULL AND c.location_id IS NULL AND c.installation_id IS NULL
 AND c.created_at IS NOT NULL AND c.updated_at IS NOT NULL
 AND i.schema_version=1 AND i.answers='{}'::jsonb AND i.evaluation_state='NOT_EVALUATED'
 AND i.missing_fields IS NULL AND i.version=1 AND i.created_at IS NOT NULL AND i.updated_at IS NOT NULL
 AND r.scope=c.scope AND r.account_ref=c.account_ref AND r.idempotency_key=:'test_key'
 AND r.result=:'happy'::jsonb AND r.created_at IS NOT NULL AND octet_length(r.request_hash)=32
 AND r.request_hash=pg_catalog.sha256(pg_catalog.convert_to(jsonb_build_object('schema_version',1,'description','SYNTHETIC HVAC fixture')::text,'UTF8'))
 AND a.actor_type='DB_LOGIN' AND a.actor_id='hvac_n01_p01_fixture_a' AND a.action='CASE_CREATED'
 AND a.aggregate_version=1 AND a.correlation_id='00000000-0000-4000-8000-000000000001'::uuid
 AND a.audit_id IS NOT NULL AND a.created_at IS NOT NULL AND a.metadata=jsonb_build_object('version',1,'status','INTAKE')
 AND o.event_id IS NOT NULL AND o.aggregate_version=1 AND o.event_type='CASE_CREATED'
 AND o.status='PENDING' AND o.attempts=0 AND o.created_at IS NOT NULL AND o.available_at IS NOT NULL
 AND o.correlation_id=a.correlation_id AND o.payload=jsonb_build_object('case_id',c.case_id,'version',1,'schema_version',1))
 FROM hvac_domain.cases c JOIN hvac_domain.case_intake i USING(case_id)
 JOIN hvac_domain.case_create_receipts r USING(case_id) JOIN hvac_domain.audit_events a USING(case_id)
 JOIN hvac_domain.outbox o USING(case_id) WHERE c.case_id=(:'happy'::jsonb->>'case_id')::uuid
),'all rows linked; SHA256; exact audit/outbox minimized; original actor/correlation');
\echo PASS happy, canonical replay, conflict, actor, sanitized rows

-- Isolation: both different scope/account using same key; caller can't infer existence, even malformed body.
SET SESSION AUTHORIZATION hvac_n01_p01_fixture_b;
SELECT hvac_domain.create_case_v1('fixture-b','fixture-account-b',:'test_key','{"schema_version":1}',
 '00000000-0000-4000-8000-000000000004') AS other \gset
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION hvac_n01_p01_fixture_a;
SELECT hvac_domain.create_case_v1('fixture-b','fixture-account-b',:'test_key','{"schema_version":1}',
 '00000000-0000-4000-8000-000000000005') AS forbidden \gset
SELECT hvac_domain.create_case_v1('fixture-a','fixture-account-b',:'test_key',NULL,
 '00000000-0000-4000-8000-000000000005') AS forbidden2 \gset
SELECT hvac_domain.create_case_v1('fixture-b','fixture-account-b',:'test_key'||'-missing',NULL,
 '00000000-0000-4000-8000-000000000005') AS forbidden3 \gset
RESET SESSION AUTHORIZATION;
SELECT pg_temp.n01_assert(:'other'::jsonb = jsonb_build_object('ok',true,'case_id',(:'other'::jsonb->>'case_id')::uuid,'version',1,'status','INTAKE','correlation_id','00000000-0000-4000-8000-000000000004'::uuid)
 AND :'other'::jsonb->>'case_id' IS DISTINCT FROM :'happy'::jsonb->>'case_id','independent scope/account creates separate case');
SELECT pg_temp.n01_assert(:'forbidden'::jsonb = jsonb_build_object('ok',false,'code','FORBIDDEN','retryable',false,'correlation_id','00000000-0000-4000-8000-000000000005'::uuid)
 AND :'forbidden'::jsonb=:'forbidden2'::jsonb AND :'forbidden'::jsonb=:'forbidden3'::jsonb,'auth precedes validation, no existence leak');
SELECT pg_temp.n01_assert_counts(2,'scope/account isolation');
\echo PASS isolation/auth

-- Missing/null description canonical equivalence.
SET SESSION AUTHORIZATION hvac_n01_p01_fixture_a;
SELECT hvac_domain.create_case_v1('fixture-a','fixture-account-a',:'test_key'||'-null','{"schema_version":1}',
 '00000000-0000-4000-8000-000000000006') AS no_desc \gset
SELECT hvac_domain.create_case_v1('fixture-a','fixture-account-a',:'test_key'||'-null','{"schema_version":1,"description":null}',
 '00000000-0000-4000-8000-000000000007') AS null_desc \gset
RESET SESSION AUTHORIZATION;
SELECT pg_temp.n01_assert(:'no_desc'::jsonb->>'ok'='true' AND :'no_desc'::jsonb=:'null_desc'::jsonb,'missing/null description replay');
SELECT pg_temp.n01_assert_counts(3,'missing/null creates one case');

-- Validation matrix must exercise all rows. Forbidden wins for ungranted/malformed scope/account.
SET SESSION AUTHORIZATION hvac_n01_p01_fixture_a;
WITH samples(name, s, a, k, body, corr, code) AS (
 VALUES
 ('sql null','fixture-a','fixture-account-a', 'negative', NULL::jsonb,'00000000-0000-4000-8000-000000000008'::uuid,'INVALID_INPUT'),
 ('json null','fixture-a','fixture-account-a','negative','null', '00000000-0000-4000-8000-000000000008','INVALID_INPUT'),
 ('array','fixture-a','fixture-account-a','negative','[]', '00000000-0000-4000-8000-000000000008','INVALID_INPUT'),
 ('scalar','fixture-a','fixture-account-a','negative','1', '00000000-0000-4000-8000-000000000008','INVALID_INPUT'),
 ('no version','fixture-a','fixture-account-a','negative','{}', '00000000-0000-4000-8000-000000000008','INVALID_INPUT'),
 ('version string','fixture-a','fixture-account-a','negative','{"schema_version":"1"}', '00000000-0000-4000-8000-000000000008','INVALID_INPUT'),
 ('version other','fixture-a','fixture-account-a','negative','{"schema_version":2}', '00000000-0000-4000-8000-000000000008','INVALID_INPUT'),
 ('version null','fixture-a','fixture-account-a','negative','{"schema_version":null}', '00000000-0000-4000-8000-000000000008','INVALID_INPUT'),
 ('description number','fixture-a','fixture-account-a','negative','{"schema_version":1,"description":42}', '00000000-0000-4000-8000-000000000008','INVALID_INPUT'),
 ('description object','fixture-a','fixture-account-a','negative','{"schema_version":1,"description":{}}', '00000000-0000-4000-8000-000000000008','INVALID_INPUT'),
 ('description long','fixture-a','fixture-account-a','negative',jsonb_build_object('schema_version',1,'description',repeat('x',4001)), '00000000-0000-4000-8000-000000000008','INVALID_INPUT'),
 ('null key','fixture-a','fixture-account-a',NULL,'{"schema_version":1}', '00000000-0000-4000-8000-000000000008','INVALID_INPUT'),
 ('empty key','fixture-a','fixture-account-a','','{"schema_version":1}', '00000000-0000-4000-8000-000000000008','INVALID_INPUT'),
 ('space key','fixture-a','fixture-account-a',' key ','{"schema_version":1}', '00000000-0000-4000-8000-000000000008','INVALID_INPUT'),
 ('too long key','fixture-a','fixture-account-a',repeat('x',201),'{"schema_version":1}', '00000000-0000-4000-8000-000000000008','INVALID_INPUT'),
 ('null correlation','fixture-a','fixture-account-a','negative','{"schema_version":1}',NULL,'INVALID_INPUT'),
 ('null scope',NULL,'fixture-account-a','negative','{"schema_version":1}', '00000000-0000-4000-8000-000000000008','FORBIDDEN'),
 ('empty scope','','fixture-account-a','negative','{"schema_version":1}', '00000000-0000-4000-8000-000000000008','FORBIDDEN'),
 ('space scope',' fixture-a','fixture-account-a','negative','{"schema_version":1}', '00000000-0000-4000-8000-000000000008','FORBIDDEN'),
 ('long scope',repeat('x',65),'fixture-account-a','negative','{"schema_version":1}', '00000000-0000-4000-8000-000000000008','FORBIDDEN'),
 ('null account','fixture-a',NULL,'negative','{"schema_version":1}', '00000000-0000-4000-8000-000000000008','FORBIDDEN'),
 ('empty account','fixture-a','','negative','{"schema_version":1}', '00000000-0000-4000-8000-000000000008','FORBIDDEN'),
 ('space account','fixture-a','fixture-account-a ','negative','{"schema_version":1}', '00000000-0000-4000-8000-000000000008','FORBIDDEN'),
 ('long account','fixture-a',repeat('x',129),'negative','{"schema_version":1}', '00000000-0000-4000-8000-000000000008','FORBIDDEN')
 UNION ALL
 SELECT 'extra key '||extra, 'fixture-a','fixture-account-a','negative',
  jsonb_build_object('schema_version',1,extra,null), '00000000-0000-4000-8000-000000000008'::uuid,'INVALID_INPUT'
 FROM unnest(ARRAY['client_id','location_id','installation_id','status','version','actor','kind','ownership','unknown']) extra
), results AS MATERIALIZED (
 SELECT name, hvac_domain.create_case_v1(s,a,k,body,corr) actual,
 jsonb_build_object('ok',false,'code',code,'retryable',false,'correlation_id',corr) expected FROM samples
)
SELECT count(*) AS neg_total, count(*) FILTER(WHERE actual IS NOT DISTINCT FROM expected) AS neg_pass,
 coalesce(string_agg(name, ', ') FILTER(WHERE actual IS DISTINCT FROM expected),'NONE') AS neg_failed FROM results \gset
RESET SESSION AUTHORIZATION;
\echo validation total=:neg_total pass=:neg_pass failed=:neg_failed
SELECT pg_temp.n01_assert(:neg_total=33 AND :neg_pass=:neg_total,'33 validation negative cases');
SELECT pg_temp.n01_assert_counts(3,'all rejects zero effects');
\echo PASS validation and no writes

-- Injection as text; use adversarial string without real data/actual external side effects.
SET SESSION AUTHORIZATION hvac_n01_p01_fixture_a;
SELECT hvac_domain.create_case_v1('fixture-a','fixture-account-a',:'test_key'||'-text',
 jsonb_build_object('schema_version',1,'description',$txt$fixture'; SELECT 123; --$txt$),
 '00000000-0000-4000-8000-000000000009') AS injection \gset
RESET SESSION AUTHORIZATION;
SELECT pg_temp.n01_assert((
 SELECT count(*)=1 AND bool_and(description=$txt$fixture'; SELECT 123; --$txt$)
 FROM hvac_domain.cases WHERE case_id=(:'injection'::jsonb->>'case_id')::uuid
),'SQL-like text persisted literally');
SELECT pg_temp.n01_assert_counts(4,'one additional text fixture only');
\echo PASS injection literal storage

-- Expected SQLSTATE 42501 only; any missing failure or different SQLSTATE fails suite.
SET SESSION AUTHORIZATION hvac_n01_p01_fixture_a;
DO $$
BEGIN
 BEGIN
  PERFORM 1 FROM hvac_domain.case_create_receipts LIMIT 1;
  RAISE EXCEPTION 'unexpected SELECT receipt permission';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  UPDATE hvac_domain.audit_events SET actor_id='fixture_spoof' WHERE false;
  RAISE EXCEPTION 'unexpected UPDATE audit permission';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM 1 FROM hvac_domain.outbox LIMIT 1;
  RAISE EXCEPTION 'unexpected SELECT outbox permission';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  INSERT INTO hvac_domain.command_scope_grants(login_role,scope,account_ref)
  VALUES ('hvac_n01_p01_fixture_a','spoof','spoof');
  RAISE EXCEPTION 'unexpected grant-table INSERT permission';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  CREATE TABLE hvac_domain.n01_should_fail(id integer);
  RAISE EXCEPTION 'unexpected CREATE in domain schema permission';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  DROP SCHEMA hvac_domain;
  RAISE EXCEPTION 'unexpected DROP schema permission';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET SESSION AUTHORIZATION;
SET SESSION AUTHORIZATION hvac_n01_p01_denied;
DO $$
BEGIN
 BEGIN
  PERFORM hvac_domain.create_case_v1('fixture-a','fixture-account-a','blocked','{"schema_version":1}',
   '00000000-0000-4000-8000-000000000010');
  RAISE EXCEPTION 'unexpected EXECUTE permission';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM 1 FROM hvac_domain.cases LIMIT 1;
  RAISE EXCEPTION 'unexpected direct SELECT permission';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET SESSION AUTHORIZATION;
SELECT pg_temp.n01_assert_counts(4,'privilege checks no effects');
\echo PASS exact SQLSTATE 42501 for direct unauthorized actions

-- Simulate late outbox failure; expect deliberate SQLSTATE P0101, then rollback fixture trigger.
SAVEPOINT n01_fault;
CREATE FUNCTION hvac_domain.n01_test_fail_outbox() RETURNS trigger
LANGUAGE plpgsql SET search_path=pg_catalog,pg_temp AS $$
BEGIN RAISE EXCEPTION USING ERRCODE='P0101', MESSAGE='synthetic outbox failure'; END $$;
CREATE TRIGGER n01_test_fail_outbox BEFORE INSERT ON hvac_domain.outbox
 FOR EACH ROW EXECUTE FUNCTION hvac_domain.n01_test_fail_outbox();
SET SESSION AUTHORIZATION hvac_n01_p01_fixture_a;
SELECT set_config('n01.test_key',:'test_key'||'-fault',true);
DO $$
BEGIN
 BEGIN
  PERFORM hvac_domain.create_case_v1('fixture-a','fixture-account-a',current_setting('n01.test_key'),'{"schema_version":1}',
   '00000000-0000-4000-8000-000000000011');
  RAISE EXCEPTION 'expected failure was not propagated';
 EXCEPTION WHEN SQLSTATE 'P0101' THEN NULL; END;
END $$;
RESET SESSION AUTHORIZATION;
SELECT pg_temp.n01_assert_counts(4,'late outbox exception rolled back receipt, case, intake and audit');
SELECT pg_temp.n01_assert(NOT EXISTS(SELECT FROM hvac_domain.case_create_receipts WHERE idempotency_key=:'test_key'||'-fault'),
 'fault receipt absent');
ROLLBACK TO SAVEPOINT n01_fault;
RELEASE SAVEPOINT n01_fault;
SET SESSION AUTHORIZATION hvac_n01_p01_fixture_a;
SELECT hvac_domain.create_case_v1('fixture-a','fixture-account-a',:'test_key'||'-fault','{"schema_version":1}',
 '00000000-0000-4000-8000-000000000011') AS repaired \gset
RESET SESSION AUTHORIZATION;
SELECT pg_temp.n01_assert(:'repaired'::jsonb->>'ok'='true','same key succeeds after fault removed');
SELECT pg_temp.n01_assert_counts(5,'retry after failure exactly one additional entity group');
-- Validate deferred constraints before rolling back outer transaction.
SET CONSTRAINTS ALL IMMEDIATE;
\echo PASS atomic fault/rollback/retry, deferred FK
ROLLBACK;

SELECT (SELECT count(*) FROM hvac_domain.cases)=:base_cases AND
 (SELECT count(*) FROM hvac_domain.case_intake)=:base_intake AND
 (SELECT count(*) FROM hvac_domain.case_create_receipts)=:base_receipts AND
 (SELECT count(*) FROM hvac_domain.audit_events)=:base_audit AND
 (SELECT count(*) FROM hvac_domain.outbox)=:base_outbox AND
 NOT EXISTS(SELECT FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='hvac_domain' AND p.proname='n01_test_fail_outbox')
 AS outer_rollback_ok \gset
\if :outer_rollback_ok
 \echo N01_SINGLE_PASS (outer rollback verified, all fixture writes undone)
\else
 \echo N01_SINGLE_FAIL outer rollback residual rows or test function
 SELECT 1/0;
\endif
