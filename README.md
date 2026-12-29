# sogoFlow | HVAC Automation

**Multi-channel customer automation · n8n · PostgreSQL · OpenAI · Ollama · Docker · JavaScript · Python**

An AI-assisted customer intake and service workflow for an HVAC business. The project began with a web form, conversational assistant and email automation, expanded into a large integrated n8n workflow, and is now being refactored toward a transactional, modular architecture.

This is a **sanitized engineering portfolio**, not the complete client installation. It includes a real historical workflow graph, executable extracts on fictional data, and database regression tests.

## HVAC P2.3 — multi-channel customer automation

The historical development workflow grew to **250 nodes and 314 connections** in the archived integration candidate. Its three intake channels cover distinct customer journeys:

| Channel | Implemented workflow components |
| --- | --- |
| Web form | Webhook intake, normalization, service-dependent validation, routing, CRM write, company summary, confirmation and conversation archive |
| AI chat | Sessions and conversation history, intent classification, dynamic field collection, company knowledge, local contact extraction, cloud-context minimization and human handoff |
| Email | Gmail trigger, normalized envelope, subject/thread/CRM identity resolution, duplicate-claim guard, case-relation routing, missing fields, private CRM updates, safety escalation, reply and notification handling |

The table describes components present in the historical workflow, not a claim that every route has passed an end-to-end production test.

### Original graph

[![Historical HVAC P2.3 graph showing original node positions and connections](screenshots/hvac-p2.3-graph.png)](screenshots/hvac-p2.3-graph.png)

*Generated visualization of the archived 250-node graph, using its original positions and connections; not a screenshot of the live n8n editor. The three original sticky notes are omitted visually.*

[Inspect the sanitized 250-node JSON](workflows/hvac-p2.3-sanitized.json). It retains original node names, types, versions, positions and routing edges. All nodes are disabled, original parameters and credentials removed, and node IDs regenerated. It is an architecture snapshot, not an executable workflow. The exact live DEV graph may differ from this archived candidate.

### Historical development examples

The earlier P2.3 system produced real test outputs for the three intake channels. The following captures were supplied by the project owner, with identifying fields masked or cropped; the remaining Polish message content is unchanged.

[![Owner notification following AI chat intake](screenshots/chat-owner-notification.png)](docs/historical-demo.md)

| Development scenario | Observable output |
| --- | --- |
| [Web form](screenshots/form-owner-notification.png) | Structured owner notification with AI summary |
| [AI chat](screenshots/chat-conversation-excerpt.png) | Multi-turn collection of requirements and contact details |
| [New email request](screenshots/email-new-request.png) | Automatic acknowledgment and missing-field questions |
| [Email safety escalation](screenshots/email-safety-escalation.png) | Safety-oriented response and employee-handling labels |

[View all five redacted historical captures and technical notes](docs/historical-demo.md). These are archived development outputs, not a live demo or production-release claim.

### Channel flow

```mermaid
flowchart TD
    F[Web form] --> FV[Normalize and validate]
    FV --> FS[Route by service]
    FS --> CRM[(CRM)]
    CRM --> FC[Confirmation and summary]
    C[Chat] --> CS[(Session and history)]
    CS --> CI[Intent and context]
    CI --> CL[Local processing / contact extraction]
    CL --> CP[Minimize cloud context]
    CP --> CA[Cloud AI for understanding]
    CA --> CD[Dialogue and missing fields]
    CD --> CS
    CD --> HH[Human handoff]
    E[Gmail] --> EN[Normalize and claim event]
    EN --> EI[Resolve subject / thread / CRM]
    EI --> ER[Existing case, new case or review]
    ER --> ES[Safety and identity guards]
    ES --> CRM
    ES --> EA[Reply / notification]
```

This diagram summarizes the P2.3 channel responsibilities. It does not imply a single fixed order for every branch.

## HVAC 1.0 — modular, reliable case domain (in development)

The ongoing redesign separates orchestration from authoritative case data. PostgreSQL owns transactional case creation, idempotency receipts, scoped authorization, audit and outbox. New service qualification projects decisions without overwriting existing case receipts.

```mermaid
flowchart LR
    F[Form] --> V[Validate and deduplicate]
    C[Chat] --> V
    G[Gmail] --> R[Owner review when uncertain]
    R --> V
    V --> P[(PostgreSQL case domain)]
    P --> O[Audit and outbox]
    P --> Q[Service qualification]
    Q --> H[Owner decision]
    H -. planned .-> T[Scheduling and notifications]
```

New scheduling, reminders, full customer/installation records and owner interfaces are roadmap items. Complex reasoning may use cloud AI only after minimizing private data; straightforward processing and sensitive context stay local by design. Complete cloud-boundary regression remains pending.

## Run the public examples

### 1. Three-channel component demo

Import [workflows/channel-components-demo.json](workflows/channel-components-demo.json) in a local n8n development instance, then execute manually. The workflow demonstrates selected actual code from P2.3 with fictional inputs:

- **Form:** normalized service name and original service-based validation expression.
- **Chat:** original contact extraction and cloud-context redaction on a synthetic message.
- **Email:** original envelope normalization, subject reference extraction and matching-count logic with mock results.

No live Gmail, LLM, HTTP or database calls. This is not a full chatbot or a runnable replica of the client system. The redaction example is not proof of complete privacy on arbitrary inputs. See [component notes](docs/p23-channel-components.md).

### 2. Service qualification

Import [workflows/service-qualification.json](workflows/service-qualification.json) and execute manually. This credential-free sample runs the earlier qualification rule engine on fictional installation records. Its outcome is a preliminary hint, not authorization to schedule actual work.

### 3. Run JavaScript tests

Requires Node.js 20+. No dependencies to install.

```bash
npm test
```

### 4. Transactional intake and concurrency

Requires Python 3 and a running Docker engine.

```bash
python3 scripts/run_db_demo.py
```

On Windows use `python` if needed. This runs the original N01 SQL test suite against a new disposable PostgreSQL 17 container with no network or published ports. It exercises scoped authorization, exact replay, input validation, atomic rollback and three concurrent transaction races. The container is retained for inspection; after reviewing results, stop only this disposable demo container:

```bash
docker stop sogoflow-portfolio-pg
```

The public Docker launcher was syntax-checked but not executed during portfolio packaging. Do not apply these test-only migrations to production.

## Test evidence

| Component | Evidence |
| --- | --- |
| Public portfolio JavaScript tests | 24/24 passed: qualification, three channel extracts and architecture guards |
| Original N01 SQL | 33/33 validation cases; 3/3 real concurrency races |
| Original form integration | 24/24 isolated n8n runtime cases passed |
| DEV chat and Gmail | Successful smoke observations; not complete provider/AI regression |
| New service qualification | SQL functional test passed on isolated clone; DEV deployment not confirmed |

See [testing notes](docs/testing.md) and [engineering decisions](docs/engineering.md) for precise limitations. Historical results reflect the private development project; public JavaScript tests use a VM adapter, not the n8n runtime. No production release is claimed.

## Repository layout

```text
workflows/    Historical architecture snapshot + executable demo workflows
screenshots/  Architecture visualization + redacted historical outputs
db/           Test-only SQL migrations and authorization fixtures
tests/        JavaScript, SQL and Python tests
scripts/      Isolated PostgreSQL demo launcher
docs/         Technical decisions, channel design and evidence
```

## Author

**Wojciech Koniec — sogoFlow.** AI-assisted engineering through architecture, implementation, automated testing and review stages, with hands-on Linux/Docker infrastructure configuration, deployment and verification.
