"""Run the original N01 fixture suite in a disposable, network-none PostgreSQL 17."""
import os
from pathlib import Path
import secrets
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[1]
NAME = "sogoflow-portfolio-pg"
ADMIN = "portfolio_admin"
DB = "hvacdb_n01_test"

def run(args, **kw):
    return subprocess.run(args, check=True, **kw)

def main():
    # A name collision is a hard stop, never replace an existing container.
    existing = run(["docker", "ps", "-a", "--filter", f"name=^{NAME}$",
                    "--format", "{{.Names}}"], capture_output=True, text=True)
    if existing.stdout.strip():
        raise RuntimeError("Demo container already exists; inspect it first. No retry.")
    env = dict(os.environ, POSTGRES_PASSWORD=secrets.token_urlsafe(32))
    cid = run(["docker", "run", "--rm", "-d", "--network", "none", "--name", NAME,
               "-e", "POSTGRES_PASSWORD", "-e", f"POSTGRES_USER={ADMIN}",
               "-e", f"POSTGRES_DB={DB}", "postgres:17"], env=env,
               capture_output=True, text=True).stdout.strip()
    info = run(["docker", "inspect", "--format", "{{.Name}}|{{.HostConfig.NetworkMode}}|{{.HostConfig.AutoRemove}}", cid],
               capture_output=True, text=True).stdout.strip()
    if info != f"/{NAME}|none|true":
        raise RuntimeError("Isolation guard failed.")
    for _ in range(90):
        ready = subprocess.run(["docker", "exec", cid, "sh", "-c",
             'test "$(cat /proc/1/comm)" = postgres && pg_isready -U "$POSTGRES_USER" -d "$POSTGRES_DB"'],
             capture_output=True)
        if ready.returncode == 0:
            break
        time.sleep(1)
    else:
        raise RuntimeError("PostgreSQL readiness timeout.")
    for path in [*sorted((ROOT/"db").glob("*.sql")), ROOT/"tests/10_single_session.sql"]:
        print(f"Running {path.name}", flush=True)
        result = run(["docker", "exec", "-i", cid, "psql", "-X", "-w",
                      "-v", "ON_ERROR_STOP=1", "-U", ADMIN, "-d", DB],
                      input=path.read_bytes(), capture_output=True)
        print(result.stdout.decode(errors="replace"), end="", flush=True)
        if path.name == "10_single_session.sql" and b"N01_SINGLE_PASS" not in result.stdout:
            raise RuntimeError("Expected single-session PASS marker missing.")
    run([sys.executable, str(ROOT/"tests/20_concurrency.py"), "--container", NAME, "--admin", ADMIN])
    print("DEMO PASS. Test container retained for inspection.")
    print("When finished: docker stop sogoflow-portfolio-pg")

if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        sys.exit(f"STOP: {exc}; no automatic retry or cleanup.")
