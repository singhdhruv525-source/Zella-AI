## Team text alerts (owner decisions, 4 Dec 2026; branch `claude/staff-sms-dry-run`)

One migration, its own approval (`NN-4`): `sql/zella_staff_sms_dry_run.sql`. Once applied, while `sms_live` is off
each urgent alert that would be texted to the team is recorded as a dry run with its reason instead of waiting to
expire, and an emergency is never texted (email and the in-app pop-up only). Alerts already waiting are recorded by the
dispatcher (`zella_dispatch_n8n`) on its next runs; the `zella_dispatch` job that runs it is off in production (last
recorded in `docs/MEMORY.md`), so until the owner turns it on they stay waiting, and nothing wakes Staff Texts either.

**Order with `sql/zella_event_dispatch.sql` (built, not applied):** this file changes `zella_dispatch_n8n`
(48ebbf41 to 49cd9b00), and `zella_event_dispatch.sql` accepts only 48ebbf41. Apply `zella_event_dispatch.sql` first
(it leaves the dispatcher unchanged, so this file's guard still passes). Applied the other way round,
`zella_event_dispatch.sql` stops with `VERSION_MISMATCH` and changes nothing until its guard is updated.

Never re-run `sql/zella_notify_via.sql` or `sql/zella_staff_sms.sql` afterwards: they have no version guard and would
put the old functions back. Rollback: `sql/rollback/zella_staff_sms_dry_run_rollback.sql`.

**Before applying: nothing in flight (D-81).** The file stops new hand-offs, but it can't recall a text the old claim
already handed to n8n: an emergency handed out before it commits could still be texted. So, in order:

1. No new team text claims: `sms_live` is off (off as last recorded in `docs/MEMORY.md`; check it), or, if it is
   on, the owner first deactivates the n8n workflow "Zella Voice - Staff Texts" (its own approval, `NN-3`). Check:
   `select public.zella_setting('sms_live', 'false'::jsonb);`
2. Nothing in flight: n8n shows no running "Zella Voice - Staff Texts" execution, and this query returns no rows. A row
   is a team text handed to n8n for an emergency and not yet reported back: wait for its execution to end, or find its
   execution in n8n and record what happened; never apply while a row remains.

   ```sql
   select m.id, m.created_at, s.business_id
     from public.sms_messages m
     join public.staff_notifications s
       on s.business_id = m.business_id and s.id::text = split_part(m.metadata ->> 'dedupe_key', ':', 2)
    where m.metadata ->> 'staff_alert' = 'true' and m.direction = 'outbound' and m.status = 'queued'
      and s.kind = 'emergency_call';
   ```
3. Apply the file. Then, before saying emergencies are never texted: the query above still returns no rows, and this
   one returns 0. Only then turn Staff Texts back on, if step 1 turned it off.

   ```sql
   select count(*) from public.staff_notifications
    where kind = 'emergency_call' and sms_status in ('pending', 'sending');
   ```
