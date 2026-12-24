# Nothing sends typed messages yet (24 Dec 2026)

- Found while building D-373: typed texts and emails (Messages) and the AI's own texts end as a `queued` row in `sms_messages` or
  `email_messages`, and no worker takes them. The n8n senders take reminders, follow ups and team alerts only. Nobody was affected: texting is off.
- **Before texting is switched on:** a worker for them, with the same care as the others: one at a time, the opt out read again just before the
  provider, an unclear answer held and never sent twice, the business's own number, the allowance, dry run, and never before `send_after`.
