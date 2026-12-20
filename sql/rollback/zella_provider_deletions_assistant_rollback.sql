-- Zella Voice: undo sql/zella_provider_deletions_assistant.sql exactly: production's two provider_deletions checks come
-- back, validated (object_kind 'call'; reason 'retention', 'customer_erasure', 'business_deletion', 'caller_opt_out',
-- 'opening_not_finished', as sql/zella_recording_per_plan.sql left them). Refuses:
--   ROLLBACK_BLOCKED  the validate step is still in place: run its rollback first (newest first)
--   ROWS_EXIST        an 'assistant' or 'orphan' row is queued: a rollback never deletes a queued deletion
--   ROLLBACK_DRIFT    a check is neither this file's nor production's
-- Already production's: nothing to do (safe to run twice). The added checks scan the table under ACCESS EXCLUSIVE (a
-- small queue); 2 second lock wait. Read committed only, under the zella_schema_change lock.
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
  if dk = ok_orig and dr = r_orig then return; end if;
  if dk is null or dr is null or dk not in (ok_wide, ok_wide || ' NOT VALID') or dr not in (r_wide, r_wide || ' NOT VALID') then
    raise exception 'ROLLBACK_DRIFT: provider_deletions checks are not sql/zella_provider_deletions_assistant.sql''s (%, %); nothing was changed', coalesce(dk, 'missing'), coalesce(dr, 'missing');
  end if;
  if dk = ok_wide or dr = r_wide then
    raise exception 'ROLLBACK_BLOCKED: roll back sql/zella_provider_deletions_assistant_validate.sql first; nothing was changed';
  end if;
  if exists (select 1 from public.provider_deletions where object_kind <> 'call' or reason = 'orphan') then
    raise exception 'ROWS_EXIST: an assistant or orphan deletion is queued; a rollback never deletes it. Nothing was changed';
  end if;
  alter table public.provider_deletions drop constraint provider_deletions_object_kind_check;
  alter table public.provider_deletions add constraint provider_deletions_object_kind_check check (object_kind = 'call');
  alter table public.provider_deletions drop constraint provider_deletions_reason_check;
  alter table public.provider_deletions add constraint provider_deletions_reason_check check (reason in ('retention', 'customer_erasure', 'business_deletion', 'caller_opt_out', 'opening_not_finished'));
end $$;
commit;
