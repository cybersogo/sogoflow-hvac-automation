# P2.3 channel design and public extracts

The 250-node architecture snapshot is derived from the archived P2.3 integration candidate, rather than a newly exported live instance. It preserves graph structure and labels. All original parameters (including prompts, URLs, SQL, webhook paths, credentials, spreadsheet IDs, sticky notes and client configurations) were removed. UUIDs were regenerated. This intentionally cannot be used to execute the original system, and the n8n editor may not render all configured branch slots when the parameters are absent.

The separately importable channel-components-demo workflow contains selected original JavaScript logic and adapters, all driven by synthetic data.

## Form

A request reaches a webhook and normalizes its service key. Validation depends on the service type (air conditioning, ventilation, heat recovery, or service). Complete requests enter the appropriate downstream routing branch; an incomplete request or unknown category receives a controlled outcome. Subsequent original graph nodes perform CRM updates, summaries and confirmation.

The demo exercises the original normalization and the original validation expression, adapted to the Code node. It checks a complete form, an incomplete form and an unknown service. That historical truthiness-based validation is shown as an extract, not recommended as a complete production input validator.

## Chat

The original workflow persists sessions and conversation state, prepares context, classifies intent, collects required data, selects company knowledge and constructs a reply or owner handoff. Selected known contact values are handled locally; cloud payload construction is designed to minimize them.

The demo combines the original local handoff-contact extractor and cloud-context sanitizer. It verifies a fictional email and known name are absent from the sample cloud context. The example uses explicit known data and one synthetic message; it does not prove that the sanitizer catches unknown names, every phone format, free-text secrets or all private history. No LLM is executed.

## Email

The historical workflow ingests Gmail events, normalizes provider fields, claims inbound events before processing, resolves potential case references and thread mappings, validates ownership, and routes safe actions or owner review. CRM updates, case safety, replies and company-notification handling are present in the graph.

The demo uses the original normalization function, subject-ID regex and match-counting function against zero, one and two mock lookup results. Case identity is not verified by these functions alone; no Gmail, CRM update or real identity lookup occurs.

## Why preserve both versions?

P2.3 demonstrates the scale and integration complexity of the original project. HVAC 1.0 development moves business invariants into database commands with idempotent and transactional behavior, shrinking the responsibilities of the orchestration layer. The earlier graph and the independently testable extracts explain both the starting point and the engineering motivation for the redesign.
