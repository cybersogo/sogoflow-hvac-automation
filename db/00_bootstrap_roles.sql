\set ON_ERROR_STOP on
-- T01-P01 TEST ONLY. Creates four cluster-global NOLOGIN roles; no passwords.
-- Run on a newly-created, empty hvacdb_n01_test as the cluster superuser.
-- This is intentionally a separate, explicit operator step.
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
    IF EXISTS (
        SELECT 1 FROM pg_catalog.pg_namespace AS n
        WHERE n.nspname NOT IN ('pg_catalog', 'information_schema', 'public', 'pg_toast')
          AND n.nspname !~ '^pg_(temp|toast_temp)_[0-9]+$'
    ) OR EXISTS (
        SELECT 1 FROM pg_catalog.pg_class AS c
        JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
        WHERE n.nspname = 'public'
    ) OR EXISTS (
        SELECT 1 FROM pg_catalog.pg_proc AS p
        JOIN pg_catalog.pg_namespace AS n ON n.oid = p.pronamespace
        WHERE n.nspname = 'public'
    ) OR EXISTS (
        SELECT 1 FROM pg_catalog.pg_type AS t
        JOIN pg_catalog.pg_namespace AS n ON n.oid = t.typnamespace
        WHERE n.nspname = 'public'
    ) OR EXISTS (
        SELECT 1 FROM pg_catalog.pg_extension AS e WHERE e.extname <> 'plpgsql'
    ) OR EXISTS (
        SELECT 1 FROM pg_catalog.pg_foreign_server
    ) THEN
        RAISE EXCEPTION 'STOP: expected an empty scratch database';
    END IF;
    IF EXISTS (
        SELECT 1 FROM pg_catalog.pg_roles AS r
        WHERE r.rolname IN ('hvac_n01_p01_owner', 'hvac_n01_p01_fixture_a',
                            'hvac_n01_p01_fixture_b', 'hvac_n01_p01_denied')
    ) THEN
        RAISE EXCEPTION 'STOP: fixture role name collision; do not reuse existing roles';
    END IF;
END;
$guard$;
CREATE ROLE hvac_n01_p01_owner
    NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
CREATE ROLE hvac_n01_p01_fixture_a
    NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
CREATE ROLE hvac_n01_p01_fixture_b
    NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
CREATE ROLE hvac_n01_p01_denied
    NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS NOINHERIT;
COMMIT;
