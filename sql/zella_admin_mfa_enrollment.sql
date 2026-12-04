-- ACC-19 / ACC-30: approval for a second factor must precede verification at the Auth boundary.
-- Requires zella_admin_sessions.sql and Supabase Auth's database role. Only the server may approve
-- activation; Auth can verify the first factor and remove pending ones, while admins remove verified
-- factors through the existing server RPC. Verify: tests/admin_mfa_enrollment/run.sh.
-- Rollback: rollback/zella_admin_mfa_enrollment_rollback.sql.
begin;
set local search_path = public;
do $$
declare item record;
begin
  if to_regprocedure('public.zella_remove_mfa_factor(uuid,uuid)') is null
     or to_regclass('auth.mfa_factors') is null
     or not exists (select 1 from pg_roles where rolname = 'supabase_auth_admin') then
    raise exception 'VERSION_MISMATCH: requires Supabase Auth and zella_admin_sessions.sql';
  end if;
  for item in select * from (values
    ('public.zella_authorize_admin_mfa_add(uuid,uuid,timestamptz)', '505afa02b2f407f55b7cde1821055d1a'),
    ('zella_mfa_private.guard_admin_mfa()', 'f14a14687f3588d9620114ec8d005e13')
  ) as expected(signature, checksum) loop
    if to_regprocedure(item.signature) is not null
       and md5(pg_get_functiondef(to_regprocedure(item.signature))) <> item.checksum then
      raise exception 'VERSION_MISMATCH: %', item.signature;
    end if;
  end loop;
  if exists (select from pg_trigger where tgrelid = 'auth.mfa_factors'::regclass and
    ((tgname = 'zella_admin_mfa_verify' and md5(pg_get_triggerdef(oid)) <> '09aff9c150fbeb919f6a9f77e0c7bc0f')
      or (tgname = 'zella_admin_mfa_remove' and md5(pg_get_triggerdef(oid)) <> '2aa9f99637b0248db4ac99eab5a1b817'))) then
    raise exception 'VERSION_MISMATCH: admin MFA factor trigger';
  end if;
end $$;

-- Only the security definer functions below write permits. Expired permits cannot be used and are
-- deleted with their pending factor by Auth (or overwritten when that factor is approved again).
create schema if not exists zella_mfa_private;
revoke all on schema zella_mfa_private from public, anon, authenticated, service_role, supabase_auth_admin;
create table if not exists zella_mfa_private.permits (
  factor_id uuid primary key references auth.mfa_factors(id) on delete cascade,
  expires_at timestamptz not null
);
revoke all on zella_mfa_private.permits from public, anon, authenticated, service_role, supabase_auth_admin;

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
  insert into zella_mfa_private.permits(factor_id, expires_at) values (p_factor_id, p_expires_at)
  on conflict (factor_id) do update set expires_at = greatest(permits.expires_at, excluded.expires_at);
  return true;
end $$;
revoke all on function public.zella_authorize_admin_mfa_add(uuid, uuid, timestamptz) from public, anon, authenticated, supabase_auth_admin;
grant execute on function public.zella_authorize_admin_mfa_add(uuid, uuid, timestamptz) to service_role;

create or replace function zella_mfa_private.guard_admin_mfa() returns trigger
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
    delete from zella_mfa_private.permits where factor_id = new.id and expires_at > clock_timestamp();
    if not found then raise exception 'ADMIN_MFA_ADD_REQUIRES_FRESH_CODE'; end if;
  end if;
  return new;
end $$;
revoke all on function zella_mfa_private.guard_admin_mfa() from public, anon, authenticated, service_role, supabase_auth_admin;

create or replace trigger zella_admin_mfa_verify before insert or update of status on auth.mfa_factors
  for each row execute function zella_mfa_private.guard_admin_mfa();
create or replace trigger zella_admin_mfa_remove before delete on auth.mfa_factors
  for each row when (current_user = 'supabase_auth_admin' and old.status = 'verified')
  execute function zella_mfa_private.guard_admin_mfa();
commit;
