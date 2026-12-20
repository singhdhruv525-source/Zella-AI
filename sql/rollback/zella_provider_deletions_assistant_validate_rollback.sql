-- Zella Voice: undo sql/zella_provider_deletions_assistant_validate.sql exactly: both checks go back to NOT VALID with
-- the same definitions. PostgreSQL can't mark a check not validated, so each is dropped and added again NOT VALID (no
-- scan) in one transaction. No row is changed. Already NOT VALID: nothing to do (safe to run twice). Refuses unless
-- both are exactly sql/zella_provider_deletions_assistant.sql's (ROLLBACK_DRIFT). Roll this back first, then that file.
-- Read committed only, under the zella_schema_change lock; 2 second lock wait. Verify: tests/provider_deletions_assistant/run.sh.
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
    raise exception 'ROLLBACK_DRIFT: provider_deletions checks are not sql/zella_provider_deletions_assistant.sql''s (%, %); nothing was changed', coalesce(dk, 'missing'), coalesce(dr, 'missing');
  end if;
  if dk = ok_wide then
    alter table public.provider_deletions drop constraint provider_deletions_object_kind_check;
    alter table public.provider_deletions add constraint provider_deletions_object_kind_check check (object_kind in ('call', 'assistant')) not valid;
  end if;
  if dr = r_wide then
    alter table public.provider_deletions drop constraint provider_deletions_reason_check;
    alter table public.provider_deletions add constraint provider_deletions_reason_check
      check (reason in ('retention', 'customer_erasure', 'business_deletion', 'caller_opt_out', 'opening_not_finished', 'orphan')) not valid;
  end if;
end $$;
commit;
