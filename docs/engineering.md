# Engineering decisions

## Reliability before orchestration

n8n coordinates the channels and business steps, while PostgreSQL owns case identity, idempotency and transactional state. Retried requests must replay an existing receipt rather than create duplicate cases. Changes in case data, audit records and outbox events belong in the same transaction.

## Human approval and durable evidence

A chat is not automatically a new case. A submitted form can request new intake; uncertain identity, an ambiguous email thread or unverified installation evidence requires owner review. A service eligibility hint is not permission to schedule.

The next qualification layer is designed as an additive projection with durable decisions and attested evidence, rather than rewriting the existing case-creation receipt.

## Hybrid AI and privacy

The architectural policy is to keep straightforward generation and private-data processing local; complex reasoning may use cloud AI only after minimizing and sanitizing the input. Deterministic identity, permissions and durable business decisions must not depend on generative model output alone.

This policy describes the intended boundary. A completed all-branch privacy regression has not yet been established.

## Operational workflow

- Design a narrowly scoped change and its acceptance criteria.
- Build an isolated candidate, with additive migrations where possible.
- Run automated functional, authorization and concurrency tests.
- Review expected and actual effects before deployment.
- Back up development state and compare post-change readback.
- Preserve evidence on failure instead of blindly rerunning mutations.

Architecture, building, testing and review were supported by AI agents. The project owner selected requirements, configured Linux/Docker infrastructure and n8n credentials, executed target-system tests and approved changes.

## Public repository boundary

Only selected reusable components and fictional test data are included. No raw client workflow, actual data dump, client configuration, live credentials, provider IDs, server addresses or deployment secrets are included. This demonstration does not attempt to reproduce the complete commercial application.
