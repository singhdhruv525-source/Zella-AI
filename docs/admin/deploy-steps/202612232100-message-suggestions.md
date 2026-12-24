# Suggested replies, and every text in its conversation (D-369, 23 Dec 2026)

One file, `sql/zella_message_suggestions.sql`, with the owner's approval (NN-4), after `sql/zella_crm_messages.sql`. It sends nothing. Two things change
at once when it is applied: customers' texts are filed as conversations for every business, and a number nobody knows becomes a new lead (one that looks like
spam waits under Spam instead).

1. Apply the file at read committed. It stops with `VERSION_MISMATCH`, changing nothing, if anything it replaces or calls has changed.
2. Check (reads): `select value from platform_settings where key = 'text_suggestions_live'` is false;
   `select tgenabled from pg_trigger where tgname = 'zella_kick_text_suggestions'` is D; `select active from cron.job where jobname = 'zella_text_suggestions'` is false.
3. No backfill: production had no inbound texts on 23 Dec 2026. Check it again: `select count(*) from sms_messages where direction = 'inbound' and conversation_id is null`
   should be 0. If it isn't, ask before going on.
4. Record it: the row to `docs/SCHEMA_STATUS.md`, the name to `sql/MANIFEST`, this order file deleted, production's fingerprint captured again, and `text_suggestion_jobs`
   added to the tables `tests/payment_stop_writes/run.sh` expects.

Later, each with its own approval, and only after the AI evaluation set covers suggestions (AI-15, AI-16):

5. Import `n8n/workflows/zella-text-suggestions.json`, inactive, and add the AI key to its one AI box by hand. Publish the Text Suggestions workflow.
6. `alter table public.text_suggestion_jobs enable trigger zella_kick_text_suggestions`, and turn the job `zella_text_suggestions` on.
7. Turn `text_suggestions_live` on (two people).

Rollback: `sql/rollback/zella_message_suggestions_rollback.sql` (exact, safe to run twice). It refuses once a suggestion exists (`ROLLBACK_DATA`): switch
`text_suggestions_live` off instead.

Before `text_suggestions_live` is switched on: health, dental, legal and financial businesses are included (D-369), so first a lawyer's check of
the privacy rules and any agreement needed with the AI company.
