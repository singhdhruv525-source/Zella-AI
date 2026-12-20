-- Zella Voice: the provider deletion queue learns Vapi assistants (owner decision D-276, 9 Dec 2026; spec
-- docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md §3.5, §4.3). Expand only: production's
-- provider_deletions checks (sql/zella_privacy_retention.sql; the reasons as sql/zella_recording_per_plan.sql left them,
-- applied to production by 20 Dec 2026, so this file comes after it) are widened:
--   object_kind  'call'                                                  -> 'call', 'assistant'
--   reason       'retention', 'customer_erasure', 'business_deletion',
--                'caller_opt_out', 'opening_not_finished'                -> the same plus 'orphan'
-- (closing a business and the purge use the existing 'business_deletion'; 'orphan' is the daily sweep's, §3.6).
-- Nothing is queued or sent by this file, and no worker sends an assistant deletion yet: provider-deletions learns
-- object_kind 'assistant' in a later pull request, behind vapi_deletion_live (off).
-- Each check is dropped and added again NOT VALID in this one transaction (no moment without a check, no scan under
-- the ACCESS EXCLUSIVE lock); sql/zella_provider_deletions_assistant_validate.sql scans it afterwards under a weaker lock.
-- Version guard: each check must be exactly production's (then it is widened) or exactly this file's (nothing to do),
-- otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change lock; gives up
-- after a 2 second wait (lock_timeout), changing nothing. Safe to run twice.
-- Needs the owner's approval before it is applied to production (NN-4). Then:
-- sql/zella_provider_deletions_assistant_validate.sql. Rollback: sql/rollback/zella_provider_deletions_assistant_rollback.sql.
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
  if dk is null or dr is null or not ((dk = ok_orig and dr = r_orig)
       or (dk in (ok_wide, ok_wide || ' NOT VALID') and dr in (r_wide, r_wide || ' NOT VALID'))) then
    raise exception 'VERSION_MISMATCH: provider_deletions checks are neither production''s nor this file''s (%, %); nothing was changed', coalesce(dk, 'missing'), coalesce(dr, 'missing');
  end if;
  if dk = ok_orig then
    alter table public.provider_deletions drop constraint provider_deletions_object_kind_check;
    alter table public.provider_deletions add constraint provider_deletions_object_kind_check check (object_kind in ('call', 'assistant')) not valid;
    alter table public.provider_deletions drop constraint provider_deletions_reason_check;
    alter table public.provider_deletions add constraint provider_deletions_reason_check
      check (reason in ('retention', 'customer_erasure', 'business_deletion', 'caller_opt_out', 'opening_not_finished', 'orphan')) not valid;
  end if;
end $$;
commit;
