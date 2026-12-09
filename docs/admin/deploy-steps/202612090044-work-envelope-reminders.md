## Work envelope: reminders (tenant isolation F-06, queue 1)

`sql/zella_envelope_reminders.sql` is built, not applied. The database change and the two workflow imports go
together: after the file, the old SMS Sender and Email Sender can no longer claim or finish a reminder. Each step needs
the owner's approval (`NN-4`, `DEC-1`); none of them turns a live switch on.

1. Switch off (deactivate) the n8n workflows `Zella Voice - SMS Sender` and `Zella Voice - Email Sender`, then wait
   5 minutes (their run time limit is 300 seconds), so no run is in the middle of a reminder.
2. Read only, before applying. Each must hold, otherwise stop and report:
   - `select count(*) from public.appointment_reminders where status = 'sending';` returns 0 (a reminder a run left in
     sending can't be finished after the change; a person checks whether it was sent first);
   - `select md5(pg_get_functiondef('public.zella_complete_reminder(uuid,boolean,text)'::regprocedure)),
     md5(pg_get_functiondef('public.zella_skip_reminder(uuid,text)'::regprocedure));` returns
     `d94c4eaa8b17c5d9320d98a8711efd98` and `1145a569071c989b66c511dbd0593016`.
3. Apply `sql/zella_envelope_reminders.sql` (read committed; it takes the schema change lock). Verify:
   `select to_regprocedure('public.zella_claim_reminders_enveloped(integer,text)') is not null,
   has_function_privilege('service_role', 'public.zella_claim_reminders(integer,text)', 'execute');` returns `t`, `f`.
4. Import the rebuilt `n8n/workflows/zella-sms-sender.json` and `n8n/workflows/zella-email-sender.json`, keeping each
   workflow's credentials and webhook IDs (`AUT-7`), then switch both on again. Verify with one run while `sms_live` and
   `email_live` stay off (dry run): its last node, Check finish, reports `outcome: ok`.
5. Rollback, if needed, in this order:
   1. Switch both workflows off and wait 5 minutes (their run time limit is 300 seconds).
   2. Run `sql/rollback/zella_envelope_reminders_rollback.sql`.
   3. Only if it succeeded: import the previous versions of the two workflows and switch them on.
   4. If it refused with `ROWS_CLAIMED`: the envelope is still installed, so never switch the previous workflows on
      (their claim and finish calls are refused). A reminder still in `sending` after the 5 minutes was left by a run
      that stopped. Stop and report it: a person checks whether it was sent (its message log entry
      `reminder:<id>`), and finishing it is a production data change for the owner to approve. Then run step 2
      again. Until then, switch the rebuilt workflows back on if reminders must keep going.

`sql/zella_contact_window.sql` can be applied before or after this file: it replaces the inner claim, which the
enveloped claim runs, and grants nothing on it (tested both ways in `tests/envelope_reminders/run.sh`).
