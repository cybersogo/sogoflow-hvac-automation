\set ON_ERROR_STOP on
-- TEST ONLY: two fictional role/scope/account grants, nothing from real clients.
BEGIN;
SET LOCAL search_path = pg_catalog, pg_temp;
DO $guard$
BEGIN
    IF pg_catalog.current_database() <> 'hvacdb_n01_test'
       OR pg_catalog.current_setting('server_version_num')::integer / 10000 <> 17 THEN
        RAISE EXCEPTION 'STOP: requires hvacdb_n01_test on PostgreSQL 17';
    END IF;
    IF current_user <> session_user OR NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_roles AS r
        WHERE r.rolname = session_user AND r.rolsuper
    ) THEN
        RAISE EXCEPTION 'STOP: requires original cluster superuser session';
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM pg_catalog.pg_namespace AS n
        JOIN pg_catalog.pg_roles AS r ON r.oid = n.nspowner
        WHERE n.nspname = 'hvac_domain' AND r.rolname = 'hvac_n01_p01_owner'
    ) THEN
        RAISE EXCEPTION 'STOP: expected isolated migration and schema owner';
    END IF;
    IF EXISTS (SELECT 1 FROM hvac_domain.command_scope_grants)
       OR EXISTS (SELECT 1 FROM hvac_domain.cases)
       OR EXISTS (SELECT 1 FROM hvac_domain.case_intake)
       OR EXISTS (SELECT 1 FROM hvac_domain.case_create_receipts)
       OR EXISTS (SELECT 1 FROM hvac_domain.audit_events)
       OR EXISTS (SELECT 1 FROM hvac_domain.outbox) THEN
        RAISE EXCEPTION 'STOP: fixture grants require freshly migrated empty tables';
    END IF;
END;
$guard$;
SET LOCAL ROLE hvac_n01_p01_owner;
INSERT INTO hvac_domain.command_scope_grants (login_role, scope, account_ref)
VALUES
    ('hvac_n01_p01_fixture_a', 'fixture-a', 'fixture-account-a'),
    ('hvac_n01_p01_fixture_b', 'fixture-b', 'fixture-account-b');
COMMIT;
