\set ON_ERROR_STOP on
-- T01-P01 TEST ONLY. Approved local candidate; not for recovered hvacdb.
-- New domain schema and one atomic case CREATE command, no integration.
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
        RAISE EXCEPTION 'STOP: expected an empty scratch database; schema must not exist';
    END IF;
    IF (
        SELECT pg_catalog.count(*) FROM pg_catalog.pg_roles AS r
        WHERE r.rolname IN ('hvac_n01_p01_owner', 'hvac_n01_p01_fixture_a',
                            'hvac_n01_p01_fixture_b', 'hvac_n01_p01_denied')
          AND NOT (r.rolcanlogin OR r.rolsuper OR r.rolcreatedb OR r.rolcreaterole
                   OR r.rolreplication OR r.rolbypassrls OR r.rolinherit)
    ) <> 4 OR EXISTS (
        SELECT 1 FROM pg_catalog.pg_auth_members AS m
        JOIN pg_catalog.pg_roles AS r ON r.oid IN (m.roleid, m.member)
        WHERE r.rolname IN ('hvac_n01_p01_owner', 'hvac_n01_p01_fixture_a',
                            'hvac_n01_p01_fixture_b', 'hvac_n01_p01_denied')
    ) THEN
        RAISE EXCEPTION 'STOP: role bootstrap missing/changed, or unexpected role membership';
    END IF;
END;
$guard$;

CREATE SCHEMA hvac_domain AUTHORIZATION hvac_n01_p01_owner;
-- Make all new objects owner-owned without granting the role any membership.
SET LOCAL ROLE hvac_n01_p01_owner;

CREATE TABLE hvac_domain.cases (
    case_id uuid PRIMARY KEY,
    scope text NOT NULL CHECK (pg_catalog.char_length(scope) BETWEEN 1 AND 64
                               AND scope !~ '^[[:space:]]|[[:space:]]$'),
    account_ref text NOT NULL CHECK (pg_catalog.char_length(account_ref) BETWEEN 1 AND 128
                                     AND account_ref !~ '^[[:space:]]|[[:space:]]$'),
    kind text NULL CHECK (kind IS NULL),
    status text NOT NULL CHECK (status = 'INTAKE'),
    version integer NOT NULL CHECK (version = 1),
    description text NULL CHECK (pg_catalog.char_length(description) <= 4000),
    client_id uuid NULL,
    location_id uuid NULL,
    installation_id uuid NULL,
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL,
    CHECK (client_id IS NULL AND location_id IS NULL AND installation_id IS NULL)
);

CREATE TABLE hvac_domain.case_intake (
    case_id uuid PRIMARY KEY REFERENCES hvac_domain.cases (case_id),
    schema_version integer NOT NULL CHECK (schema_version = 1),
    answers jsonb NOT NULL CHECK (pg_catalog.jsonb_typeof(answers) = 'object'
                                  AND answers = '{}'::jsonb),
    evaluation_state text NOT NULL CHECK (evaluation_state = 'NOT_EVALUATED'),
    missing_fields jsonb NULL CHECK (missing_fields IS NULL),
    version integer NOT NULL CHECK (version = 1),
    created_at timestamptz NOT NULL,
    updated_at timestamptz NOT NULL
);

CREATE TABLE hvac_domain.case_create_receipts (
    scope text NOT NULL CHECK (pg_catalog.char_length(scope) BETWEEN 1 AND 64
                               AND scope !~ '^[[:space:]]|[[:space:]]$'),
    account_ref text NOT NULL CHECK (pg_catalog.char_length(account_ref) BETWEEN 1 AND 128
                                     AND account_ref !~ '^[[:space:]]|[[:space:]]$'),
    idempotency_key text NOT NULL CHECK (pg_catalog.char_length(idempotency_key) BETWEEN 1 AND 200
                                        AND idempotency_key !~ '^[[:space:]]|[[:space:]]$'),
    request_hash bytea NOT NULL CHECK (pg_catalog.octet_length(request_hash) = 32),
    case_id uuid NOT NULL UNIQUE,
    result jsonb NOT NULL CHECK (pg_catalog.jsonb_typeof(result) = 'object'),
    created_at timestamptz NOT NULL,
    PRIMARY KEY (scope, account_ref, idempotency_key),
    FOREIGN KEY (case_id) REFERENCES hvac_domain.cases (case_id)
        DEFERRABLE INITIALLY DEFERRED
);

CREATE TABLE hvac_domain.audit_events (
    audit_id uuid PRIMARY KEY,
    case_id uuid NOT NULL REFERENCES hvac_domain.cases (case_id),
    aggregate_version integer NOT NULL CHECK (aggregate_version = 1),
    actor_type text NOT NULL CHECK (actor_type = 'DB_LOGIN'),
    actor_id text NOT NULL,
    action text NOT NULL CHECK (action = 'CASE_CREATED'),
    created_at timestamptz NOT NULL,
    correlation_id uuid NOT NULL,
    metadata jsonb NOT NULL CHECK (metadata = '{"status":"INTAKE","version":1}'::jsonb),
    UNIQUE (case_id, aggregate_version, action)
);

CREATE TABLE hvac_domain.outbox (
    event_id uuid PRIMARY KEY,
    case_id uuid NOT NULL REFERENCES hvac_domain.cases (case_id),
    aggregate_version integer NOT NULL CHECK (aggregate_version = 1),
    event_type text NOT NULL CHECK (event_type = 'CASE_CREATED'),
    payload jsonb NOT NULL CHECK (pg_catalog.jsonb_typeof(payload) = 'object'),
    status text NOT NULL CHECK (status = 'PENDING'),
    available_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL,
    attempts integer NOT NULL CHECK (attempts = 0),
    correlation_id uuid NOT NULL,
    UNIQUE (case_id, aggregate_version, event_type)
);

CREATE TABLE hvac_domain.command_scope_grants (
    login_role text NOT NULL,
    scope text NOT NULL CHECK (pg_catalog.char_length(scope) BETWEEN 1 AND 64
                               AND scope !~ '^[[:space:]]|[[:space:]]$'),
    account_ref text NOT NULL CHECK (pg_catalog.char_length(account_ref) BETWEEN 1 AND 128
                                     AND account_ref !~ '^[[:space:]]|[[:space:]]$'),
    PRIMARY KEY (login_role, scope, account_ref)
);

CREATE FUNCTION hvac_domain.create_case_v1(
    p_scope text,
    p_account_ref text,
    p_idempotency_key text,
    p_payload jsonb,
    p_correlation_id uuid
) RETURNS jsonb
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, pg_temp
AS $function$
DECLARE
    v_actor text := session_user::text;
    v_description text;
    v_canonical_payload jsonb;
    v_hash bytea;
    v_existing_hash bytea;
    v_existing_result jsonb;
    v_case_id uuid;
    v_reserved_id uuid;
    v_result jsonb;
    v_now timestamptz;
BEGIN
    -- Authorize the DB login and scope/account pair before payload or
    -- receipt access. No actor, scope grant or verified identity from JSON.
    IF NOT EXISTS (
        SELECT 1 FROM hvac_domain.command_scope_grants AS g
        WHERE g.login_role = v_actor
          AND g.scope = p_scope
          AND g.account_ref = p_account_ref
    ) THEN
        RETURN pg_catalog.jsonb_build_object(
            'ok', false, 'code', 'FORBIDDEN', 'retryable', false,
            'correlation_id', p_correlation_id
        );
    END IF;

    IF p_scope IS NULL OR pg_catalog.char_length(p_scope) NOT BETWEEN 1 AND 64
       OR p_scope ~ '^[[:space:]]|[[:space:]]$'
       OR p_account_ref IS NULL OR pg_catalog.char_length(p_account_ref) NOT BETWEEN 1 AND 128
       OR p_account_ref ~ '^[[:space:]]|[[:space:]]$'
       OR p_idempotency_key IS NULL OR pg_catalog.char_length(p_idempotency_key) NOT BETWEEN 1 AND 200
       OR p_idempotency_key ~ '^[[:space:]]|[[:space:]]$'
       OR p_correlation_id IS NULL
       OR pg_catalog.jsonb_typeof(p_payload) IS DISTINCT FROM 'object' THEN
        RETURN pg_catalog.jsonb_build_object(
            'ok', false, 'code', 'INVALID_INPUT', 'retryable', false,
            'correlation_id', p_correlation_id
        );
    END IF;

    -- Only evaluate JSON-object operators after the shape check.
    IF pg_catalog.jsonb_typeof(p_payload -> 'schema_version') IS DISTINCT FROM 'number'
       OR (p_payload -> 'schema_version') IS DISTINCT FROM '1'::jsonb
       OR (p_payload - ARRAY['schema_version', 'description']::text[]) <> '{}'::jsonb
       OR (p_payload ? 'description'
           AND pg_catalog.jsonb_typeof(p_payload -> 'description') NOT IN ('string', 'null'))
       OR pg_catalog.char_length(p_payload ->> 'description') > 4000 THEN
        RETURN pg_catalog.jsonb_build_object(
            'ok', false, 'code', 'INVALID_INPUT', 'retryable', false,
            'correlation_id', p_correlation_id
        );
    END IF;

    v_description := p_payload ->> 'description';
    v_canonical_payload := pg_catalog.jsonb_build_object(
        'schema_version', 1, 'description', v_description
    );
    v_hash := pg_catalog.sha256(pg_catalog.convert_to(v_canonical_payload::text, 'UTF8'));
    v_case_id := pg_catalog.gen_random_uuid();
    v_now := pg_catalog.statement_timestamp();
    v_result := pg_catalog.jsonb_build_object(
        'ok', true, 'case_id', v_case_id, 'version', 1, 'status', 'INTAKE',
        'correlation_id', p_correlation_id
    );

    -- Reserve exactly one key. The receipt-to-case FK is initially deferred,
    -- so the winning insert can precede the case insert in this transaction.
    INSERT INTO hvac_domain.case_create_receipts AS r
        (scope, account_ref, idempotency_key, request_hash, case_id, result, created_at)
    VALUES
        (p_scope, p_account_ref, p_idempotency_key, v_hash, v_case_id, v_result, v_now)
    ON CONFLICT (scope, account_ref, idempotency_key) DO NOTHING
    RETURNING r.case_id INTO v_reserved_id;

    IF NOT FOUND THEN
        -- Separate statement in a VOLATILE function: fresh READ COMMITTED
        -- snapshot after the concurrent winner committed its entire write.
        SELECT r.request_hash, r.result
          INTO v_existing_hash, v_existing_result
          FROM hvac_domain.case_create_receipts AS r
         WHERE r.scope = p_scope
           AND r.account_ref = p_account_ref
           AND r.idempotency_key = p_idempotency_key;
        IF NOT FOUND THEN
            RAISE EXCEPTION USING ERRCODE = '40001',
                MESSAGE = 'Receipt not visible; retry the entire transaction';
        END IF;
        IF v_existing_hash = v_hash THEN
            RETURN v_existing_result;
        END IF;
        RETURN pg_catalog.jsonb_build_object(
            'ok', false, 'code', 'IDEMPOTENCY_CONFLICT', 'retryable', false,
            'correlation_id', p_correlation_id
        );
    END IF;

    INSERT INTO hvac_domain.cases
        (case_id, scope, account_ref, kind, status, version, description,
         client_id, location_id, installation_id, created_at, updated_at)
    VALUES
        (v_reserved_id, p_scope, p_account_ref, NULL, 'INTAKE', 1, v_description,
         NULL, NULL, NULL, v_now, v_now);

    INSERT INTO hvac_domain.case_intake
        (case_id, schema_version, answers, evaluation_state, missing_fields,
         version, created_at, updated_at)
    VALUES
        (v_reserved_id, 1, '{}'::jsonb, 'NOT_EVALUATED', NULL, 1, v_now, v_now);

    INSERT INTO hvac_domain.audit_events
        (audit_id, case_id, aggregate_version, actor_type, actor_id, action,
         created_at, correlation_id, metadata)
    VALUES
        (pg_catalog.gen_random_uuid(), v_reserved_id, 1, 'DB_LOGIN', v_actor,
         'CASE_CREATED', v_now, p_correlation_id,
         pg_catalog.jsonb_build_object('status', 'INTAKE', 'version', 1));

    INSERT INTO hvac_domain.outbox
        (event_id, case_id, aggregate_version, event_type, payload, status,
         available_at, created_at, attempts, correlation_id)
    VALUES
        (pg_catalog.gen_random_uuid(), v_reserved_id, 1, 'CASE_CREATED',
         pg_catalog.jsonb_build_object('case_id', v_reserved_id, 'version', 1,
                                       'schema_version', 1),
         'PENDING', v_now, v_now, 0, p_correlation_id);

    -- No COMMIT and no exception swallowing: any unexpected error aborts
    -- the statement, including the reserved receipt and other inserts.
    RETURN v_result;
END;
$function$;

-- No exposure window: creation and privilege restriction share one transaction.
REVOKE ALL ON SCHEMA hvac_domain FROM PUBLIC, hvac_n01_p01_fixture_a,
    hvac_n01_p01_fixture_b, hvac_n01_p01_denied;
REVOKE ALL ON ALL TABLES IN SCHEMA hvac_domain FROM PUBLIC, hvac_n01_p01_fixture_a,
    hvac_n01_p01_fixture_b, hvac_n01_p01_denied;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA hvac_domain FROM PUBLIC, hvac_n01_p01_fixture_a,
    hvac_n01_p01_fixture_b, hvac_n01_p01_denied;
REVOKE ALL ON FUNCTION hvac_domain.create_case_v1(text, text, text, jsonb, uuid)
    FROM PUBLIC, hvac_n01_p01_fixture_a, hvac_n01_p01_fixture_b, hvac_n01_p01_denied;
GRANT USAGE ON SCHEMA hvac_domain TO hvac_n01_p01_fixture_a, hvac_n01_p01_fixture_b;
GRANT EXECUTE ON FUNCTION hvac_domain.create_case_v1(text, text, text, jsonb, uuid)
    TO hvac_n01_p01_fixture_a, hvac_n01_p01_fixture_b;
COMMIT;
