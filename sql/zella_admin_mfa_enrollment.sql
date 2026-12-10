-- Zella Voice: a second admin authenticator needs a fresh code from one the admin already has (ACC-19, ACC-30,
-- SEC-17; CodeRabbit security fix, PR #226).
--
-- WHY: an active platform admin with a signed in two step session (it can be hours old, or stolen) could add a new
-- authenticator straight through Supabase Auth (enroll, then verify). Verifying it gives a token with a new "totp"
-- time, which passes every fresh code check in owner-provision-business (mfa_gate.ts FRESH_CODE_ACTIONS: inviting
-- admins, changing roles, deciding live switches). Removing an authenticator already needed a fresh code
-- (me_mfa_remove); adding one did not. Supabase Auth could also delete a verified admin authenticator directly,
-- around the audited zella_remove_mfa_factor, which keeps the last one (ACC-01).
--
-- WHAT:
--   1. admin_mfa_permits (server only; row security on, no policies, no API grants): one short lived permit per
--      pending authenticator.
--   2. zella_authorize_admin_mfa_add(p_user_id, p_factor_id, p_expires_at): server only (service_role). Writes a
--      permit when the person is an active platform admin, already has a verified TOTP authenticator, the factor is
--      theirs, TOTP and still pending, and the expiry is in the next 6 minutes. owner-provision-business
--      me_mfa_authorize_add calls it only after its fresh code check (a code entered in the last 5 minutes; the
--      expiry is that code's time plus 5 minutes). Answers true or false.
--   3. zella_admin_mfa_guard_trg() on auth.mfa_factors:
--      - zella_admin_mfa_verify (before insert or update of status): an active admin's authenticator becomes verified
--        only when it is the first one, or its permit is there and unexpired; the permit is used up in the same
--        transaction. Otherwise ADMIN_MFA_ADD_REQUIRES_FRESH_CODE and nothing changes.
--      - zella_admin_mfa_remove (before delete, only when Supabase Auth's own role deletes a verified factor):
--        refused for an active admin with ADMIN_MFA_REMOVE_REQUIRES_SERVER; the audited server removal is unchanged.
--        Deleting the whole user still removes the factors (the user row is gone by then).
--   Business members' authenticators are not touched. The existing zella_admin_mfa_added trigger still records
--   admin.mfa_added. Everything lives in public, so sql/live/fingerprint.sql sees it after an apply.
--
-- VERSION GUARD (DB-3): needs auth.mfa_factors, platform_admins, the role supabase_auth_admin and
-- zella_remove_mfa_factor (sql/zella_admin_sessions.sql). Each new function and trigger must be absent or exactly this
-- file's version, otherwise VERSION_MISMATCH and nothing changes.
-- SAFE TO RUN TWICE (DB-2): every statement is "if not exists" or "or replace" with the same body.
-- WHO CAN DO WHAT AFTER: the server (service_role) writes permits through the function; nobody signed in reads or
-- writes permits; first set up and business members unchanged.
-- VERIFY: the md5s in the guard below, and
--         select tgname from pg_trigger where tgrelid = 'auth.mfa_factors'::regclass and tgname like 'zella_admin_mfa_%';
-- TESTS: tests/admin_mfa_enrollment/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_admin_mfa_enrollment_rollback.sql, only after a Zella Voice owner approved it
-- (owner decision D-119, sql/zella_rollback_approvals.sql), drops what this file adds, refusing
-- if any of it changed since. Roll the web app and the edge function back first.
-- DEPLOY: database first, then owner-provision-business, then the web app, each with the owner's approval (NN-4).
-- Rules: ACC-01, ACC-19, ACC-30, SEC-5, SEC-7, SEC-17, TEN-2, DB-1 to DB-4, DB-12, QA-1.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local search_path = public;
do $$
declare item record;
begin
  if to_regprocedure('public.zella_remove_mfa_factor(uuid,uuid)') is null
     or to_regclass('auth.mfa_factors') is null or to_regclass('public.platform_admins') is null
     or not exists (select 1 from pg_roles where rolname = 'supabase_auth_admin') then
    raise exception 'VERSION_MISMATCH: requires Supabase Auth and zella_admin_sessions.sql';
  end if;
  for item in select * from (values
    ('public.zella_authorize_admin_mfa_add(uuid,uuid,timestamptz)', '689cb1d9cd6ea10326a6064be083f7dc'),
    ('public.zella_admin_mfa_guard_trg()', 'b402c6d6692fa89fe327aa0f051edf57')
  ) as expected(signature, checksum) loop
    if to_regprocedure(item.signature) is not null
       and md5(pg_get_functiondef(to_regprocedure(item.signature))) <> item.checksum then
      raise exception 'VERSION_MISMATCH: %', item.signature;
    end if;
  end loop;
  if exists (select from pg_trigger where tgrelid = 'auth.mfa_factors'::regclass and
    ((tgname = 'zella_admin_mfa_verify' and md5(pg_get_triggerdef(oid)) <> 'af78994a1ee911a3bc6bad6386a32c59')
      or (tgname = 'zella_admin_mfa_remove' and md5(pg_get_triggerdef(oid)) <> '4f1593899ecf5b87c5d78ad49cf99d48'))) then
    raise exception 'VERSION_MISMATCH: admin MFA factor trigger';
  end if;
end $$;

-- Only the security definer functions below write permits. An expired permit can't be used; it goes with its pending
-- factor (cascade) or is overwritten when that factor is approved again.
create table if not exists public.admin_mfa_permits (
  factor_id uuid primary key references auth.mfa_factors(id) on delete cascade,
  expires_at timestamptz not null
);
alter table public.admin_mfa_permits enable row level security;
revoke all on public.admin_mfa_permits from public, anon, authenticated, service_role, supabase_auth_admin;

create or replace function public.zella_authorize_admin_mfa_add(p_user_id uuid, p_factor_id uuid, p_expires_at timestamptz)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from auth.users where id = p_user_id for update;
  if not found or not exists (select 1 from public.platform_admins where user_id = p_user_id and is_active)
     or not exists (select 1 from auth.mfa_factors where user_id = p_user_id and status = 'verified' and factor_type = 'totp')
     or not exists (select 1 from auth.mfa_factors where id = p_factor_id and user_id = p_user_id
                    and status = 'unverified' and factor_type = 'totp')
     or p_expires_at is null or p_expires_at <= clock_timestamp()
     or p_expires_at > clock_timestamp() + interval '6 minutes' then
    return false;
  end if;
  insert into public.admin_mfa_permits(factor_id, expires_at) values (p_factor_id, p_expires_at)
  on conflict (factor_id) do update set expires_at = greatest(admin_mfa_permits.expires_at, excluded.expires_at);
  return true;
end $$;
revoke all on function public.zella_authorize_admin_mfa_add(uuid, uuid, timestamptz) from public, anon, authenticated, supabase_auth_admin;
grant execute on function public.zella_authorize_admin_mfa_add(uuid, uuid, timestamptz) to service_role;

create or replace function public.zella_admin_mfa_guard_trg() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then
    -- Skip a cascading delete of the entire user. The Auth role cannot remove a verified admin
    -- factor directly; the existing audited service RPC still performs authorized removals.
    if exists (select 1 from auth.users where id = old.user_id)
       and exists (select 1 from public.platform_admins where user_id = old.user_id and is_active) then
      raise exception 'ADMIN_MFA_REMOVE_REQUIRES_SERVER';
    end if;
    return old;
  end if;

  if new.status <> 'verified' then return new; end if;
  if tg_op = 'UPDATE' and old.status = 'verified' then return new; end if;
  if not exists (select 1 from public.platform_admins where user_id = new.user_id and is_active) then return new; end if;

  -- Match the removal RPC's per-user lock so concurrent first verifications cannot both see zero factors.
  perform 1 from auth.users where id = new.user_id for update;
  if exists (select 1 from auth.mfa_factors where user_id = new.user_id and status = 'verified' and id <> new.id) then
    delete from public.admin_mfa_permits where factor_id = new.id and expires_at > clock_timestamp();
    if not found then raise exception 'ADMIN_MFA_ADD_REQUIRES_FRESH_CODE'; end if;
  end if;
  return new;
end $$;
revoke all on function public.zella_admin_mfa_guard_trg() from public, anon, authenticated, service_role, supabase_auth_admin;

create or replace trigger zella_admin_mfa_verify before insert or update of status on auth.mfa_factors
  for each row execute function public.zella_admin_mfa_guard_trg();
create or replace trigger zella_admin_mfa_remove before delete on auth.mfa_factors
  for each row when (current_user = 'supabase_auth_admin' and old.status = 'verified')
  execute function public.zella_admin_mfa_guard_trg();
commit;
