-- Rollback of sql/zella_owner_identity_upload_limit.sql: removes the one function it added. Nothing else was changed. Safe to run twice.
-- FIRST put back the owner-onboarding edge function that doesn't call it, or owners can't upload. The day's counts in rate_limits clear
-- themselves.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_owner_identity_upload_start(uuid,text)'))) <> 'b255a81e9e53d077a4b254958f7428e5' then
    raise exception 'VERSION_MISMATCH: zella_owner_identity_upload_start was changed after this file; roll that change back first';
  end if;
end $$;
drop function if exists public.zella_owner_identity_upload_start(uuid, text);
commit;
