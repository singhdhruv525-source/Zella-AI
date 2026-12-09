-- Zella Voice: the failed payment stop, part R12c, second step: the scan of assistant_deliveries' outcome check that
-- sql/zella_payment_stop_calls.sql adds NOT VALID (#679; CodeAnt round 5 and the reviewer's P1 on #679, 8 Dec 2026).
-- Why a file of its own: every pending file is one transaction (QA-5; sql/rollback/validate.py --migration, the release
-- rehearsal). Inside that file's transaction the check is changed under ACCESS EXCLUSIVE on assistant_deliveries, which
-- every call writes, so a scan there would hold up calls for as long as it runs (the voice-rules answer has a 4 second
-- budget). Here VALIDATE takes only SHARE UPDATE EXCLUSIVE: calls go on writing assistant_deliveries while it scans.
-- What it changes: the check is marked validated, nothing else. Every existing row already meets it (it is wider than
-- the check it replaced); until this runs, new rows are checked all the same.
-- Version guard: the check must be exactly sql/zella_payment_stop_calls.sql's (NOT VALID or already validated),
-- otherwise VERSION_MISMATCH and nothing changes (for example before that file, or after its rollback).
-- Read committed only, under the zella_schema_change lock. Gives up after a 2 second wait (lock_timeout, AI-12: another
-- schema change or a vacuum of the table), changing nothing: run it again. Safe to run twice.
-- Apply order: right after sql/zella_payment_stop_calls.sql (docs/admin/deploy-order.txt). Needs the owner's approval
-- before it is applied to production (NN-4). Rollback: sql/rollback/zella_payment_stop_calls_validate_rollback.sql.
-- Verify: tests/payment_stop_calls/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $$
declare
  want constant text := 'CHECK ((outcome = ANY (ARRAY[''served''::text, ''not_ready''::text, ''unknown_number''::text, ''forwarded_usage''::text, ''closed_usage''::text, ''over_call_limit''::text, ''forwarded_payment''::text, ''closed_payment''::text])))';
  d text;
begin
  select pg_get_constraintdef(c.oid) into d from pg_constraint c
   where c.conrelid = 'public.assistant_deliveries'::regclass and c.conname = 'assistant_deliveries_outcome_check';
  if d is null or d not in (want, want || ' NOT VALID') then
    raise exception 'VERSION_MISMATCH: assistant_deliveries_outcome_check is not sql/zella_payment_stop_calls.sql''s check (%); nothing was changed', coalesce(d, 'missing');
  end if;
end $$;
alter table public.assistant_deliveries validate constraint assistant_deliveries_outcome_check;
do $$ begin
  if not (select c.convalidated from pg_constraint c
           where c.conrelid = 'public.assistant_deliveries'::regclass and c.conname = 'assistant_deliveries_outcome_check') then
    raise exception 'VERSION_MISMATCH: assistant_deliveries_outcome_check is not validated after the scan';
  end if;
end $$;
commit;
