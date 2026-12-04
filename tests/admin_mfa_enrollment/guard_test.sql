begin;
grant usage on schema auth to supabase_auth_admin;
grant select, delete on auth.users to supabase_auth_admin;
grant select, insert, update, delete on auth.mfa_factors to supabase_auth_admin;

do $$
declare
  actor uuid := gen_random_uuid();
  member_id uuid := gen_random_uuid();
  first_id uuid := gen_random_uuid();
  approved_id uuid := gen_random_uuid();
  pending_id uuid := gen_random_uuid();
  member_factor uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, invited_at) values (actor, 'mfa-admin@example.com', now()), (member_id, 'mfa-member@example.com', now());
  insert into public.platform_admins (user_id, role, is_active) values (actor, 'super_admin', true);
  set local role supabase_auth_admin;
  insert into auth.mfa_factors (id, user_id) values
    (first_id, actor), (approved_id, actor), (pending_id, actor), (member_factor, member_id);

  -- First setup never needs a permit. Verification of an additional pending factor does.
  update auth.mfa_factors set status = 'verified' where id = first_id;
  begin
    update auth.mfa_factors set status = 'verified' where id = pending_id;
    raise exception 'additional factor was verified without approval';
  exception when raise_exception then
    if sqlerrm <> 'ADMIN_MFA_ADD_REQUIRES_FRESH_CODE' then raise; end if;
  end;
  begin
    delete from auth.mfa_factors where id = first_id;
    raise exception 'Auth removed an enrolled admin factor directly';
  exception when raise_exception then
    if sqlerrm <> 'ADMIN_MFA_REMOVE_REQUIRES_SERVER' then raise; end if;
  end;
  -- The guard does not block member changes or Auth cleanup for pending factors.
  update auth.mfa_factors set status = 'verified' where id = member_factor;
  delete from auth.mfa_factors where id = member_factor;
  reset role;

  set local role authenticated;
  begin
    perform public.zella_authorize_admin_mfa_add(actor, pending_id, now() + interval '1 minute');
    raise exception 'a browser minted an approval directly';
  exception when insufficient_privilege then null;
  end;
  reset role;
  set local role service_role;
  if public.zella_authorize_admin_mfa_add(member_id, approved_id, now() + interval '1 minute')
     or public.zella_authorize_admin_mfa_add(actor, pending_id, now() - interval '1 second')
     or not public.zella_authorize_admin_mfa_add(actor, approved_id, now() + interval '1 minute') then
    raise exception 'approval did not validate the owner and proof expiry';
  end if;
  reset role;
  insert into public.admin_mfa_permits values (pending_id, now() - interval '1 second');

  set local role supabase_auth_admin;
  begin
    update auth.mfa_factors set status = 'verified' where id = pending_id;
    raise exception 'an expired or different factor approval was accepted';
  exception when raise_exception then
    if sqlerrm <> 'ADMIN_MFA_ADD_REQUIRES_FRESH_CODE' then raise; end if;
  end;
  update auth.mfa_factors set status = 'verified' where id = approved_id;
  delete from auth.mfa_factors where id = pending_id;
  reset role;
  if exists (select from public.admin_mfa_permits) then
    raise exception 'approved verification must consume its permit; pending cleanup must remove old permits';
  end if;
  set local role service_role;
  if public.zella_remove_mfa_factor(actor, first_id) <> 1 then
    raise exception 'authorized rotation did not preserve one verified factor';
  end if;
  reset role;
  -- Deleting the whole user (Supabase Auth's admin delete) still removes a verified admin factor by cascade.
  set local role supabase_auth_admin;
  delete from auth.users where id = actor;
  reset role;
  if exists (select from auth.mfa_factors where user_id = actor) then
    raise exception 'deleting the user did not remove its authenticators';
  end if;
  -- Signed in people never read permits directly.
  set local role authenticated;
  begin
    perform 1 from public.admin_mfa_permits;
    raise exception 'a browser read the permits table';
  exception when insufficient_privilege then null;
  end;
  reset role;
end $$;
rollback;
