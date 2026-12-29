# Testing and evidence

## Reproducible in this repository

The qualification workflow contains an unchanged JavaScript decision function extracted from an earlier development component. The surrounding trigger, fixtures, node identities and graph are new, sanitized demo material. The tests execute the actual Code node source in a JavaScript VM with an n8n-style input adapter. This is a unit/graph test, not an n8n-engine execution.

Local result: **15 passed, 0 failed** (14 input cases and one inactive/credential-free graph check).

The SQL files and SQL assertions are the original N01 isolated-test scripts. The Python race runner is adapted to allow only the portfolio container name. The new Docker launcher and adjusted Python code passed syntax checks. No Docker or PostgreSQL executable was available during public-package validation; rerun the documented command to reproduce the database tests.

## Selected private-project observations

The following are summarized from actual development test outputs shared during the project. They are historical evidence, not a new CI run of this repository.

| Test | Reported result |
| --- | --- |
| Input validation | 33/33 passed |
| Single-session SQL | N01_SINGLE_PASS |
| Concurrent identical requests | Exact replay, one durable result |
| Concurrent conflicting requests | Conflict, one durable result |
| First transaction rolls back | Second commits, no first-writer residue |
| Concurrency suite | N01_CONCURRENCY_PASS 3/3 |
| Isolated n8n form runtime | N01_T02_P05_RUNTIME_PASS 24/24 |
| Frontend form runtime | Real loopback HTTP; database receipts verified |
| Isolated chat and Gmail fixture runtime | Both PASS; provider/AI excluded in that suite |
| DEV chat smoke | Two turns with collected fields and same session |
| DEV Gmail smoke | PENDING_OWNER_REVIEW |
| N02 isolated-clone SQL | N02_SQL_FUNCTIONAL_PASS; baseline matched |

## Why the concurrency tests matter

Each test uses two independent database sessions. Session B must demonstrably wait for session A's lock before A commits or rolls back. The suite inspects exact response contracts and row-count changes, avoiding a misleading sequential replay test.

Input checks, role denials, injection-as-literal storage, late-fault rollback, and unchanged row counts are covered by the SQL regression.

## Limitations

There is no full production deployment, external provider credential, customer record or confidential infrastructure configuration in this repository. Historical markers are not a substitute for a fresh local test run. The public example does not exercise AI calls, actual customer identity, Gmail delivery, scheduling or the owner UI.

## Portfolio v0.2 update

Nine additional local VM/graph tests pass: form normalization and validation, local contact extraction, synthetic cloud-context minimization, email envelope normalization and mock match counts, manual-only demo graph, and structural validation of the disabled 250-node / 314-edge snapshot. Together with the original 15 tests, the portfolio contains 24 passing JavaScript tests. The new n8n demos have not been independently executed inside the n8n runtime.
