-- Zella Voice: the scan of the two provider_deletions checks sql/zella_provider_deletions_assistant.sql widens NOT VALID
-- (D-276). Its own file so the scan takes only SHARE UPDATE EXCLUSIVE: the deletion worker and the privacy jobs go on
-- writing while it runs (as sql/zella_payment_stop_calls_validate.sql). Every existing row already meets the wider
-- checks. Version guard: both checks must be exactly that file's (NOT VALID or validated), otherwise VERSION_MISMATCH.
-- Read committed only, under the zella_schema_change lock; 2 second lock wait. Safe to run twice. Needs the owner's
-- approval before it is applied (NN-4). Rollback: sql/rollback/zella_provider_deletions_assistant_validate_rollback.sql.
-- Verify: tests/provider_deletions_assistant/run.sh.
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
  ok_orig constant text := 'CHECK ((object_kind = ''call''::text))';
  ok_wide constant text := 'CHECK ((object_kind = ANY (ARRAY[''call''::text, ''assistant''::text])))';
  r_orig constant text := 'CHECK ((reason = ANY (ARRAY[''retention''::text, ''customer_erasure''::text, ''business_deletion''::text, ''caller_opt_out''::text, ''opening_not_finished''::text])))';
  r_wide constant text := 'CHECK ((reason = ANY (ARRAY[''retention''::text, ''customer_erasure''::text, ''business_deletion''::text, ''caller_opt_out''::text, ''opening_not_finished''::text, ''orphan''::text])))';
  dk text; dr text;
begin
  select pg_get_constraintdef(oid) into dk from pg_constraint where conrelid = 'public.provider_deletions'::regclass and conname = 'provider_deletions_object_kind_check';
  select pg_get_constraintdef(oid) into dr from pg_constraint where conrelid = 'public.provider_deletions'::regclass and conname = 'provider_deletions_reason_check';
  if dk is null or dr is null or dk not in (ok_wide, ok_wide || ' NOT VALID') or dr not in (r_wide, r_wide || ' NOT VALID') then
    raise exception 'VERSION_MISMATCH: provider_deletions checks are not sql/zella_provider_deletions_assistant.sql''s (%, %); nothing was changed', coalesce(dk, 'missing'), coalesce(dr, 'missing');
  end if;
end $$;
alter table public.provider_deletions validate constraint provider_deletions_object_kind_check;
alter table public.provider_deletions validate constraint provider_deletions_reason_check;
commit;
