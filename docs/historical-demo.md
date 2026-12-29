# Historical P2.3 development examples

These are original development-test email captures supplied by the project owner. They show outputs from the earlier HVAC P2.3 system. Personal/contact data, location values, mailbox identifiers, case/session IDs and identifying company text were masked or cropped. The remaining message text is unchanged. The examples are in Polish because that was the target customer language.

They are historical output evidence, not a live runtime replay or proof of a production deployment.

## Web form — structured lead notification

The owner-facing email identifies the source as the web form, shows request status, service requirements and the AI-generated summary.

![Redacted form lead notification](../screenshots/form-owner-notification.png)

## AI chat — multi-turn intake and owner notification

The chat transcript shows the assistant resolving the total floor area, asking for timing and budget, collecting contact details and preparing the submission for user review.

![Redacted chat conversation excerpt](../screenshots/chat-conversation-excerpt.png)

The owner-facing notification contains structured fields, the source channel, priority, status and a generated summary. The transcript beginning was cropped because it contained identifying client text.

![Redacted chat owner notification](../screenshots/chat-owner-notification.png)

## Email — new request and missing information

A short inbound request results in an automatic acknowledgment identifying the requested service, a reference number (masked) and a tailored list of missing information.

![Redacted new email request and response](../screenshots/email-new-request.png)

## Email — safety escalation to an employee

A simulated equipment-fault report involving smoke produces a safety-oriented response rather than troubleshooting instructions. The visible Gmail labels indicate a new request, review and employee handling. The response communicates that the request will be passed to staff; it does not demonstrate that a technician actually attended.

![Redacted safety escalation response](../screenshots/email-safety-escalation.png)

## Interpretation

These examples demonstrate the user-visible outputs of the prior development system and complement the archived workflow graph and runnable component extracts. They do not prove every branch worked, full privacy compliance, real client deployment or current HVAC 1.0 readiness. Historical AI wording has not been polished or rewritten.
