-- Zella Voice: undo sql/zella_payment_stop_calls_validate.sql exactly (#679): assistant_deliveries' outcome check goes
-- back to NOT VALID with the same definition, as sql/zella_payment_stop_calls.sql left it. PostgreSQL can't mark a
-- check not validated, so it is dropped and added again NOT VALID (no scan), in one transaction: no moment without
-- the check. No row is changed. Roll this back before sql/zella_payment_stop_calls.sql (newest first).
-- Refuses unless the check is exactly sql/zella_payment_stop_calls.sql's (ROLLBACK_DRIFT, nothing changed). Already NOT
-- VALID: nothing to do (safe to run twice). The drop and add take ACCESS EXCLUSIVE on assistant_deliveries, which every
-- call writes: a wait longer than 2 seconds stops the rollback with "lock timeout", nothing changed (AI-12; run it again
-- when calls are quiet). Read committed only, under the zella_schema_change lock. Verify: tests/payment_stop_calls/run.sh.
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
    raise exception 'ROLLBACK_DRIFT: assistant_deliveries_outcome_check is not sql/zella_payment_stop_calls.sql''s check (%); nothing was changed', coalesce(d, 'missing');
  end if;
  if d = want then
    alter table public.assistant_deliveries drop constraint assistant_deliveries_outcome_check;
    alter table public.assistant_deliveries add constraint assistant_deliveries_outcome_check
      check (outcome in ('served', 'not_ready', 'unknown_number', 'forwarded_usage', 'closed_usage', 'over_call_limit',
                         'forwarded_payment', 'closed_payment')) not valid;
  end if;
  select pg_get_constraintdef(c.oid) into d from pg_constraint c
   where c.conrelid = 'public.assistant_deliveries'::regclass and c.conname = 'assistant_deliveries_outcome_check';
  if d is distinct from want || ' NOT VALID' then
    raise exception 'ROLLBACK_DRIFT: assistant_deliveries_outcome_check is not back NOT VALID (%)', d;
  end if;
end $$;
commit;
