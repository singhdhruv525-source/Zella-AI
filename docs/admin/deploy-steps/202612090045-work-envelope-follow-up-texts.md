## Work envelope: follow-up texts (tenant isolation F-06, queue 2)

`sql/zella_envelope_followup_texts.sql` is built, not applied. It comes after "Work envelope: reminders" (the rebuilt
Follow-up Texts workflow uses the same Check finish box). The database change and the workflow import go together:
after the file, the old Follow-up Texts workflow can no longer claim. Each step needs the owner's approval (`NN-4`,
`DEC-1`); none of them turns a live switch on. Follow-up Emails and Follow-up Calls are not affected.

1. Switch off (deactivate) the n8n workflow `Zella Voice - Follow-up Texts`, then wait 5 minutes.
2. Read only, before applying: `select count(*) from public.followup_tasks where status = 'in_progress' and channel =
   'sms';` returns 0 (otherwise stop: the reapers return them within 30 minutes, then check again).
3. Apply `sql/zella_envelope_followup_texts.sql` (read committed; it takes the schema change lock). Verify:
   `select to_regprocedure('public.zella_claim_followup_texts_enveloped(integer,text[])') is not null,
   has_function_privilege('service_role', 'public.zella_claim_followup_texts(integer,text[])', 'execute'),
   has_function_privilege('service_role', 'public.zella_claim_followup_texts_base(integer,text[])', 'execute'),
   has_function_privilege('service_role', 'public.zella_claim_followup_tasks(integer,text[])', 'execute'),
   exists (select 1 from pg_trigger where tgname = 'zella_followup_envelope_guard');` returns `t`, `f`, `f`, `f`, `t`.
   No workflow calls the last two (the generic follow-up claim and the text claim's inner base).
4. Import the rebuilt `n8n/workflows/zella-followup-texts.json`, keeping its credentials and webhook IDs (`AUT-7`), and
   switch it on. Also import the rebuilt SMS Sender and Email Sender (their Check finish box only changed its wording).
   Verify with one dry run (`sms_live` off): Check finish reports `outcome: ok`.
5. Rollback, if needed: switch the workflow off, wait 5 minutes, run
   `sql/rollback/zella_envelope_followup_texts_rollback.sql` (it refuses with `ROWS_CLAIMED` while a task holds a
   claim), import the previous Follow-up Texts workflow, and switch it on.

`sql/zella_contact_window.sql` can be applied before or after this file: it replaces the claim base and both old
completions, which this file only wraps (tested both ways in `tests/envelope_followup_texts/run.sh`).
