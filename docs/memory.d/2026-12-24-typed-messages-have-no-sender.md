# Nothing sent typed messages (24 Dec 2026; D-374)

- Found while building D-373, confirmed by the audit: typed texts and emails (Messages) and the AI's own texts ended as a `queued` row in
  `sms_messages` or `email_messages`, and no worker took them. Nobody was affected: texting is off. Built the same day: `sql/zella_typed_sends.sql`
  and `n8n/workflows/zella-message-sender.json` (not applied, not imported).
- **Lesson:** a suite that ends at "it is queued" proves half. `tests/typed_sends` runs the real workflow file (`tests/lib/n8n_run.mjs`) with the real
  database functions and pretend providers, from Send to Delivered; a new queue gets the same.
- **Lesson:** two messages of one conversation handed out together can overtake each other when the first has to wait: the last check looks again.
- **Lesson:** a safety check behind another one is only proven when the first is taken away: the opt out is tested once with only the consent record.
- Before texting is switched on: import and publish the workflow, put the Telnyx key on its box, and one real text each way with the owner's approval.
