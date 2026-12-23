-- An owner's identity uploads get a daily limit (audit R1-4, 23 Dec 2026; SEC-12, §10.3). Built, not applied.
--
-- WHY: an applicant in self sign-up gets a limited number of identity uploads a day (zella_signup_identity_upload_check, 10 a day). The owner's
--   onboarding asked for upload links for the same private bucket with no limit at all.
-- WHAT: one new function, zella_owner_identity_upload_start(business, kind): every check of zella_owner_identity_upload_check, which it calls,
--   then at most 10 upload links a day (UTC) for each owner and business, after that UPLOAD_LIMIT. owner-onboarding asks it before it hands
--   out a link. Confirming a file still asks zella_owner_identity_upload_check, so the tenth file can always be finished.
-- Nothing that exists is changed. VERSION GUARD (DB-3): the check must be production's, and the new name free or this file's, otherwise
--   VERSION_MISMATCH. Read committed, zella_schema_change lock, at most a 2 second wait. Safe to run twice (DB-2).
-- TESTS: tests/identity_upload_limit/run.sh (isolated Postgres only). ROLLBACK: sql/rollback/zella_owner_identity_upload_limit_rollback.sql
-- DEPLOY: with the owner's approval (NN-4), BEFORE the owner-onboarding edge function that calls it.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';

do $$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_owner_identity_upload_check(uuid,text)'))) is distinct from '4af667482ca7da26167ef54a0dac973a' then
    raise exception 'VERSION_MISMATCH: zella_owner_identity_upload_check is not the version this file was written for';
  end if;
  if to_regprocedure('public.zella_rate_limit(text,integer,integer)') is null then raise exception 'VERSION_MISMATCH: zella_rate_limit is missing'; end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_owner_identity_upload_start(uuid,text)'))) <> 'b255a81e9e53d077a4b254958f7428e5' then   -- absent: null, passes
    raise exception 'VERSION_MISMATCH: a different zella_owner_identity_upload_start already exists';
  end if;
end $$;

-- May this owner send one more document now? Counts it. The checks come first, so a refused request is never counted.
create or replace function public.zella_owner_identity_upload_start(p_business_id uuid, p_kind text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v jsonb := public.zella_owner_identity_upload_check(p_business_id, p_kind);
begin
  if not public.zella_rate_limit('onboarding:idup:' || auth.uid() || ':' || p_business_id, 10, 86400) then raise exception 'UPLOAD_LIMIT'; end if;
  return v;
end $$;
revoke all on function public.zella_owner_identity_upload_start(uuid, text) from public, anon, service_role;
grant execute on function public.zella_owner_identity_upload_start(uuid, text) to authenticated;
commit;
