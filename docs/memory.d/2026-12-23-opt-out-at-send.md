# 23 Dec 2026: an opt-out always wins at the moment of sending (audit R4-1 to R4-3)

- Consent was checked when a message was prepared, not at the last step before the provider, and n8n ran that step for a whole batch
  before sending the first. A STOP in between was recorded and the message still went. Proven on the isolated copy, with two sessions.
- Built, not applied: `sql/zella_opt_out_at_send.sql` (the last check, the lock and the ending of waiting work) and the six customer
  senders taking one item at a time. Built on `claude/n8n-provider-fixes`, which must land first.
- `sql/zella_template_scope.sql`: a template names a business or an industry, never both. `external_call_id` stays unique across
  businesses, a documented exception (ARCHITECTURE §6.4).
- **Lesson (locks):** a send that locks the customer first and an opt-out that touches two customers with one phone deadlock.
  What works: the send takes one lock on the person alone, in a fixed order; opt-outs share it and never wait for each other.
- **Lesson (n8n):** each box runs for every item before the next box. A check that must sit right before a send needs a loop of one.
- Open: Inbox and AI text replies are queued but no workflow sends them yet. Whichever one does must go through
  `zella_send_refused` in its last database step.
