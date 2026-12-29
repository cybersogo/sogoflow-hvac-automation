# sogoFlow | HVAC Automation

**AI-assisted workflow engineering · n8n · PostgreSQL · Docker · JavaScript · Python**

An automation system for a heating, ventilation and air-conditioning service business, designed to turn incoming requests into reliable, traceable cases and reduce repetitive administrative work.

This repository is a **sanitized engineering portfolio**, not the complete client installation. It contains executable extracts from the development project, fictional records, and a description of the broader architecture.

## Architecture

```mermaid
flowchart LR
    F[Web form] --> V[Validate and deduplicate]
    C[Chat] --> S[Collect and sanitize]
    S --> L[Local model]
    S --> A[Cloud AI: sanitized input only]
    L --> V
    A --> V
    G[Gmail] --> R[Owner review when uncertain]
    R --> V
    V --> P[(PostgreSQL case domain)]
    P --> O[Audit and outbox]
    P --> Q[Service qualification]
    Q --> H[Owner decision]
    H -. planned .-> T[Scheduling and notifications]
```

The diagram represents the target architecture. The demo below executes only the qualification logic and the initial transactional case-creation sample, independently.

## Engineering highlights

- Evolved an existing 250-node n8n workflow into smaller, independently testable components.
- Built PostgreSQL case creation with atomic writes, idempotency receipts, scoped authorization, audit and transactional outbox.
- Tested concurrent duplicate submissions, conflicting requests and rollback/retry behavior against an isolated PostgreSQL 17 instance.
- Implemented form intake and chat/Gmail intake components in development; retained human review for uncertain identity and service eligibility.
- Operated self-hosted n8n on Linux with Docker, PostgreSQL, local-model inference through Ollama and cloud AI via OpenAI. Sensitive data is intended to remain local; complete cloud-boundary regression remains pending.

## Run the demos

### 1. Service qualification workflow

Requires n8n (tested project version: 2.47.7). Import [workflows/service-qualification.json](workflows/service-qualification.json) into a local development instance and execute manually. No credentials, integrations or external network calls are required.

The three nodes provide synthetic inputs, invoke the extracted rule engine and return machine-readable decisions. The rules are a historical preliminary qualification component, **not an authorization to schedule actual work**.

Run the JavaScript regression tests with Node.js 20+:

```bash
npm test
```

No npm dependencies or install step needed.

### 2. Transactional intake and concurrency

Requires Python 3 and a running Docker engine. From this repository's root:

```bash
python3 scripts/run_db_demo.py
```

On Windows, use `python` instead of `python3` if needed.

This starts a fresh, disposable PostgreSQL 17 container with no network or published ports, applies test-only migrations, runs the SQL assertions and exercises three real concurrent transactions. It never uses an existing database or client credentials. Docker may need to download the public PostgreSQL image before creating the isolated container.

The container is kept for inspection. After reviewing the output, remove **only this disposable demo container** with:

```bash
docker stop sogoflow-portfolio-pg
```

Do not run the test migrations on a production database.

## Evidence and status

| Component | Evidence |
| --- | --- |
| Public qualification extract | 15/15 local JavaScript and graph tests passed |
| Original N01 SQL sample | 33/33 validation cases; 3/3 concurrent race scenarios passed on PostgreSQL 17 development test infrastructure |
| Original form integration | 24/24 isolated n8n runtime cases passed |
| Chat / Gmail | Development smoke tests reported successful; not full provider regression |
| New service qualification | SQL functional test passed on an isolated clone; DEV deployment not confirmed |

See [testing notes](docs/testing.md) and [engineering decisions](docs/engineering.md) for what was actually tested, and what remains open.

The public Docker runner has been adapted for this repository and syntax-checked, but has not been executed in the packaging environment. The original SQL and concurrent test suite were executed in the private project. There is no claim of a completed production deployment.

## Structure

```text
workflows/  Importable, credential-free n8n example
db/         Test-only SQL migrations and authorization fixtures
tests/      JavaScript, SQL and Python regression tests
scripts/    Isolated database demo runner
docs/       Engineering decisions and test evidence
```

## Next steps

Complete service qualification integration, owner approval interfaces, customer and installation records, scheduling, reminders and reporting. Extend privacy and end-to-end regression before production release.

**Author:** Wojciech Koniec — sogoFlow. Developed through an AI-assisted engineering workflow with architecture, implementation, testing and review stages, and hands-on server deployment and verification.
