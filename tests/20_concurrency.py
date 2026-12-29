#!/usr/bin/env python3
"""N01 T01-P01 TEST ONLY. Standard-library host runner; never auto-retries writes."""
import argparse
import json
import queue
import re
import subprocess
import threading
import time
import uuid

DB = "hvacdb_n01_test"
ROLE = "hvac_n01_p01_fixture_a"
SCOPE = "fixture-a"
ACCOUNT = "fixture-account-a"
TABLES = ("cases", "case_intake", "case_create_receipts", "audit_events", "outbox")
TIMEOUT = 50
# Explicit server-side guard before any fixture operations.
GUARD = """
DO $guard$
BEGIN
 IF current_database() <> 'hvacdb_n01_test'
  OR current_setting('server_version_num')::integer / 10000 <> 17
  OR current_user <> session_user
  OR NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname=session_user AND rolsuper)
 THEN RAISE EXCEPTION 'STOP: requires scratch hvacdb_n01_test PG17 and original cluster superuser'; END IF;
 IF NOT EXISTS (SELECT FROM pg_catalog.pg_namespace n JOIN pg_catalog.pg_roles r ON r.oid=n.nspowner
   WHERE n.nspname='hvac_domain' AND r.rolname='hvac_n01_p01_owner')
  OR (SELECT count(*) FROM hvac_domain.command_scope_grants)<>2
  OR NOT EXISTS (SELECT FROM hvac_domain.command_scope_grants
    WHERE login_role='hvac_n01_p01_fixture_a' AND scope='fixture-a' AND account_ref='fixture-account-a')
 THEN RAISE EXCEPTION 'STOP: isolated N01 fixture schema/grants not found'; END IF;
END $guard$;
SET search_path=pg_catalog,pg_temp;
SET lock_timeout='30s';
SET statement_timeout='45s';
SET idle_in_transaction_session_timeout='60s';
SET default_transaction_isolation='read committed';
"""

def ensure(ok, text):
    if not ok:
        raise RuntimeError(text)

class Session:
    def __init__(self, container, admin):
        args = ["docker", "exec", "-i", container, "psql", "-X", "-qAt", "-w",
                "-v", "ON_ERROR_STOP=1", "-U", admin, "-d", DB]
        self.proc = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                     stderr=subprocess.STDOUT, text=True, bufsize=1)
        self.q = queue.Queue()
        self.pending = None
        self.reader = threading.Thread(target=self._read, daemon=True)
        self.reader.start()

    def _read(self):
        for line in self.proc.stdout:
            self.q.put(line.rstrip("\n"))
        self.q.put(None)

    def send(self, sql):
        ensure(self.pending is None, "command already pending")
        mark = "N01_MARK_" + uuid.uuid4().hex
        self.pending = mark
        self.proc.stdin.write(sql.rstrip() + "\n\\echo " + mark + "\n")
        self.proc.stdin.flush()

    def collect(self, timeout=TIMEOUT):
        ensure(self.pending is not None, "no pending command")
        start = time.monotonic()
        result = []
        while time.monotonic() - start < timeout:
            remaining = timeout - (time.monotonic() - start)
            try:
                line = self.q.get(timeout=max(0.1, remaining))
            except queue.Empty:
                break
            if line is None:
                raise RuntimeError("psql stopped before marker: " + "\n".join(result))
            if line == self.pending:
                self.pending = None
                return result
            result.append(line)
        raise TimeoutError("psql marker timeout; do not retry mutations: " + "\n".join(result))

    def run(self, sql, timeout=TIMEOUT):
        self.send(sql)
        return self.collect(timeout)

    def scalar(self, sql):
        result = self.run(sql)
        ensure(len(result) == 1, "expected one output row: " + repr(result))
        return result[0]

    def close(self):
        # On failure use EOF, never issue a retry or DROP. Open transactions roll back
        # on session exit. Statements already sent may have committed; reported as UNKNOWN.
        if self.proc.poll() is None:
            try:
                self.proc.stdin.close()
                self.proc.wait(timeout=55)
            except (OSError, subprocess.TimeoutExpired):
                self.proc.terminate()
                try:
                    self.proc.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    self.proc.kill()
                    self.proc.wait(timeout=5)

def literal(s):
    # This runner generates only synthetic identifiers/descriptions, no user payloads.
    return "'" + s.replace("'", "''") + "'"

def command(key, description, correlation):
    payload = json.dumps({"schema_version": 1, "description": description}, separators=(",", ":"))
    return (f"SELECT hvac_domain.create_case_v1({literal(SCOPE)},{literal(ACCOUNT)},"
            f"{literal(key)},{literal(payload)}::jsonb,{literal(correlation)}::uuid);")

def parse_result(lines):
    ensure(len(lines) == 1, "expected exactly 1 JSON result: " + repr(lines))
    value = json.loads(lines[0])
    ensure(isinstance(value, dict), "expected JSON object")
    return value

def success(res, correlation):
    ensure(
        res.get("ok") is True
        and set(res) == {"ok", "case_id", "version", "status", "correlation_id"}
        and res.get("version") == 1 and res.get("status") == "INTAKE"
        and res.get("correlation_id") == correlation
        and str(uuid.UUID(res["case_id"])) == res["case_id"],
        "invalid success contract: " + repr(res),
    )

def counts(session):
    sql = "SELECT jsonb_build_array(" + ",".join(
        "(SELECT count(*) FROM hvac_domain." + table + ")" for table in TABLES
    ) + ");"
    return json.loads(session.scalar(sql))

def verify_rows(session, key, result, description):
    case_id = result["case_id"]
    sql = f"""
    SELECT (SELECT count(*) FROM hvac_domain.case_create_receipts
      WHERE scope={literal(SCOPE)} AND account_ref={literal(ACCOUNT)} AND idempotency_key={literal(key)})=1
    AND (SELECT count(*) FROM hvac_domain.cases WHERE case_id={literal(case_id)}::uuid)=1
    AND (SELECT count(*) FROM hvac_domain.case_intake WHERE case_id={literal(case_id)}::uuid)=1
    AND (SELECT count(*) FROM hvac_domain.audit_events WHERE case_id={literal(case_id)}::uuid)=1
    AND (SELECT count(*) FROM hvac_domain.outbox WHERE case_id={literal(case_id)}::uuid)=1
    AND EXISTS (
      SELECT FROM hvac_domain.case_create_receipts r JOIN hvac_domain.cases c USING(case_id)
      JOIN hvac_domain.case_intake i USING(case_id) JOIN hvac_domain.audit_events a USING(case_id)
      JOIN hvac_domain.outbox o USING(case_id)
      WHERE r.scope={literal(SCOPE)} AND r.account_ref={literal(ACCOUNT)}
        AND r.idempotency_key={literal(key)} AND c.case_id={literal(case_id)}::uuid
        AND c.description={literal(description)} AND c.status='INTAKE' AND c.version=1
        AND r.result={literal(json.dumps(result, separators=(",", ":")))}::jsonb
        AND c.scope=r.scope AND c.account_ref=r.account_ref
        AND c.client_id IS NULL AND c.location_id IS NULL AND c.installation_id IS NULL
        AND i.answers='{{}}'::jsonb AND i.evaluation_state='NOT_EVALUATED'
        AND a.actor_id='{ROLE}' AND a.action='CASE_CREATED'
        AND a.correlation_id={literal(result["correlation_id"])}::uuid AND o.correlation_id=a.correlation_id
        AND o.event_type='CASE_CREATED' AND o.status='PENDING' AND o.attempts=0
    );
    """
    ensure(session.scalar(sql) == "t", "row cardinality/contract mismatch for " + key)

def run_race(a, b, mode):
    prefix = "n01-race-" + mode + "-" + uuid.uuid4().hex
    print(f"START {mode}; synthetic key={prefix}", flush=True)
    before = counts(a)
    corr_a, corr_b = str(uuid.uuid4()), str(uuid.uuid4())
    body_a = "SYNTHETIC A"
    body_b = body_a if mode == "same" else "SYNTHETIC B"
    pid_a, pid_b = int(a.scalar("SELECT pg_backend_pid();")), int(b.scalar("SELECT pg_backend_pid();"))
    # A holds the first write uncommitted. B must demonstrably wait on A.
    a.run("BEGIN ISOLATION LEVEL READ COMMITTED; SET SESSION AUTHORIZATION " + ROLE + ";")
    first = parse_result(a.run(command(prefix, body_a, corr_a)))
    success(first, corr_a)
    a.run("RESET SESSION AUTHORIZATION;")
    b.run("SET SESSION AUTHORIZATION " + ROLE + ";")
    b.send(command(prefix, body_b, corr_b))
    deadline = time.monotonic() + 10
    waited = False
    while time.monotonic() < deadline:
        a.run("SELECT pg_catalog.pg_stat_clear_snapshot();")
        wait_sql = f"""SELECT EXISTS(
         SELECT FROM pg_catalog.pg_stat_activity
         WHERE pid={pid_b} AND wait_event_type='Lock' AND {pid_a}=ANY(pg_catalog.pg_blocking_pids(pid)));"""
        if a.scalar(wait_sql) == "t":
            waited = True
            break
        time.sleep(0.15)
    ensure(waited, "B never demonstrated wait Lock blocked specifically by A")
    # Release A only after demonstrated wait; this avoids false PASS sequential execution.
    a.run("ROLLBACK;" if mode == "first_rollback" else "COMMIT;")
    second = parse_result(b.collect())
    b.run("RESET SESSION AUTHORIZATION;")
    if mode == "same":
        ensure(second == first, "same body does not replay exact first result")
        winner, winner_body = first, body_a
    elif mode == "conflict":
        ensure(second == {"ok": False, "code": "IDEMPOTENCY_CONFLICT",
                          "retryable": False, "correlation_id": corr_b},
               "different body did not return exact conflict")
        winner, winner_body = first, body_a
    else:
        success(second, corr_b)
        ensure(second["case_id"] != first["case_id"], "second reused rolled-back case ID")
        ensure(a.scalar(f"SELECT NOT EXISTS(SELECT FROM hvac_domain.cases WHERE case_id={literal(first['case_id'])}::uuid);") == "t",
               "rollback winner left case row")
        winner, winner_body = second, body_b
    verify_rows(a, prefix, winner, winner_body)
    after = counts(a)
    ensure(after == [x + 1 for x in before], f"expected one each, before={before} after={after}")
    print(f"PASS {mode}: observed B Lock(A), expected exact responses, counts {before} -> {after}", flush=True)

def isolated_container_id(container):
    # Inspect only non-secret fields. Use verified ID for both sessions, not a mutable name.
    ensure(container == "sogoflow-portfolio-pg", "STOP: expected disposable portfolio container")
    result = subprocess.run(
        ["docker", "inspect", "--type", "container", "--format",
         "{{.Id}}|{{.Name}}|{{.HostConfig.NetworkMode}}|{{.State.Running}}", container],
        capture_output=True, text=True, timeout=15, check=True,
    )
    fields = result.stdout.strip().split("|")
    ensure(len(fields) == 4, "STOP: unexpected Docker inspect response")
    cid, name, network, running = fields
    ensure(re.fullmatch(r"[a-f0-9]{64}", cid) is not None, "STOP: invalid container ID")
    ensure(name.lstrip("/") == "sogoflow-portfolio-pg" and network == "none" and running == "true",
           "STOP: not an explicitly verified running network-none test container")
    return cid

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--container", required=True, help="explicit name of isolated N01 TEST PostgreSQL container")
    parser.add_argument("--admin", required=True, help="existing test cluster superuser; no password")
    args = parser.parse_args()
    pattern = r"^[A-Za-z0-9][A-Za-z0-9_.-]*$"
    ensure(re.fullmatch(pattern, args.container) and re.fullmatch(pattern, args.admin),
           "unsafe container/admin argument")
    a = b = None
    try:
        container_id = isolated_container_id(args.container)
        a = Session(container_id, args.admin)
        b = Session(container_id, args.admin)
        a.run(GUARD)
        b.run(GUARD)
        for mode in ("same", "conflict", "first_rollback"):
            run_race(a, b, mode)
        print("N01_CONCURRENCY_PASS 3/3; 3 synthetic fixture cases committed; retain for readback.", flush=True)
    except Exception as exc:
        print(f"N01_CONCURRENCY_FAIL / state possibly partially committed: {exc}", flush=True)
        print("STOP. No automatic retry/deletion: inspect synthetic n01-race-* rows in the test database.", flush=True)
        return 1
    finally:
        if b is not None:
            b.close()
        if a is not None:
            a.close()
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
