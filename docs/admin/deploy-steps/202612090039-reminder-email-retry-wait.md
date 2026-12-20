## Reminder email retry wait (D-129)

`sql/zella_reminder_retry_wait.sql` is built, not applied. It goes with two workflow changes, node `After send`
only in each: the Email Sender (`n8n/workflows/zella-email-sender.json`) and the SMS Sender
(`n8n/workflows/zella-sms-sender.json`). Each step needs the owner's approval on its own, with
a backup before and proof after (`NN-4`, `DEC-1`):

1. After `sql/zella_envelope_reminders.sql` (the work envelope for reminders; this file builds on its completion,
   CodeAnt on #672). Read only, before applying:
   `select md5(pg_get_functiondef('public.zella_complete_reminder(uuid,uuid,text,boolean,text)'::regprocedure));` must be
   `2e2ebb809de474f6d3a08eb94311081d`. Any other value: stop and report (the file refuses anyway).
2. Apply `sql/zella_reminder_retry_wait.sql` (read committed; it takes the `zella_schema_change` lock). Verify: the five
   argument envelope completion is `7025088afd7ce58a262d91bd63a69960` and
   `zella_complete_reminder(uuid,uuid,text,boolean,text,integer)` is `25b476c429805101d0a146629cbc4e73`. Nothing calls the
   new version yet, so nothing changes for anyone.
3. Then update the Email Sender workflow's `After send` node from the repository (only that node; credentials,
   webhook ids and published state kept, `AUT-7`). From then on a reminder email's 429 is worded as a rate limit and
   waits 30 minutes.
4. Before the SMS Sender, apply `sql/zella_reminder_unknown.sql` (after `sql/zella_envelope_reminders.sql`; read
   committed, schema change lock). Verify: `select md5(pg_get_functiondef('public.zella_hold_reminder(uuid,uuid,text,text)'::regprocedure));`
   is `4e79415c5342acb84ab4b112f45b7a6d`, `zella_reminder_reconcile(uuid,boolean,text)`'s is `87d1fed406bbe36449f643aa1652fef5`,
   `zella_admin_messaging_overview(timestamptz,timestamptz)`'s is `b9f11dc598915131f450eaaa2fc7a02a` (from production's
   `c845850aab5be0ca467bfb44a9a1eb76`), `appointment_reminders_status_check` lists `'unknown'`, and
   `select pg_get_indexdef('public.appointment_reminders_one_live_idx'::regclass);` ends with
   `ARRAY['pending'::text, 'sending'::text, 'unknown'::text]))` (an unknown reminder keeps its slot, so no replan adds a
   second reminder beside it). `zella_schedule_reminders(uuid,jsonb,text)`'s md5 is `3250ea4b46151f99c74bcf3d41aa2858`
   (from production's `373e5586e6e45137b6a05b153f64f0ad`, archived first): a time a replan records as `skipped` is never
   written beside an unknown reminder either (owner, 20 Dec 2026). `zella_claim_reminders` (production's `dc0b1d2d...`, `sql/zella_reminder_times.sql`'s
   `cbe05693...` or `sql/zella_contact_window.sql`'s `f43db5ae...`, archived first) gains one check. Apply order: the only
   pending files that replace this claim are `zella_reminder_times` and `zella_contact_window`, both before
   `zella_envelope_reminders` in the deploy order (`docs/admin/deploy-order.d/`), so this file meets one of those three versions; a file
   applied after it that replaces the claim would refuse on its own version check, never silently drop this one. The
   check: a reminder on a channel its automation no longer sends with is skipped
   (`channel_changed`), through the new server-only `zella_reminder_channel_stale(uuid)` (md5
   `8095280e7ac228c5bd82bc62aa09a3c1`). Rebuilding that index blocks reminder writes for the moment it takes (the table is
   small); apply outside the reminder burst.
5. Then, as its own step, the SMS Sender workflow from the repository: its `After send` node, the `Send via Telnyx`
   node's error output (now on), the new node `Provider answered` and the `Finish reminder` node (it now also passes
   the envelope to `zella_hold_reminder`) (credentials, webhook ids and published state kept, `AUT-7`). From then on a
   reminder text's 429 is worded as a rate limit and waits 30 minutes, and a Telnyx request that gets no answer holds
   the reminder as `unknown` in the database: no message update, never retried, never freed by the stuck-work sweep,
   and one urgent `reminder_unknown` alert naming it (ARC-4). Until the booking screen has an approved line for
   `unknown` (D-227), do not deploy this step: the screen would read "Not sent" for a text that may have gone out.
6. Rollback if needed, in reverse: both workflows' changed nodes first (the SMS Sender's error output and its new
   node too), then `sql/rollback/zella_reminder_unknown_rollback.sql` (refuses while a reminder is `unknown`: resolve
   those first), then
   `sql/rollback/run.sh sql/rollback/zella_reminder_retry_wait_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file; refuses if either function changed
   since; restores the envelope's five argument version exactly and drops the new one).
