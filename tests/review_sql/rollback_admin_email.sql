-- Run after rollback on the isolated test database.
begin;
do $$
declare
  existing_user constant uuid := 'fa000000-0000-0000-0000-0000000000e1';
  invited_user constant uuid := 'fa000000-0000-0000-0000-0000000000e2';
begin
  insert into auth.users (id, email, email_confirmed_at, last_sign_in_at)
    values (existing_user, 'current@rf.test', now(), now());
  insert into auth.identities (user_id, provider, email, identity_data)
    values (existing_user, 'email', 'current@rf.test', '{"email":"current@rf.test","email_verified":false}');

  begin
    insert into public.platform_admins (user_id, role, is_active) values (existing_user, 'super_admin', true);
    raise exception 'Timestamp alone allowed an active admin grant';
  exception when insufficient_privilege then
    if sqlerrm <> 'ADMIN_EMAIL_NOT_CONFIRMED' then raise; end if;
  end;

  insert into public.platform_admins (user_id, role, is_active) values (existing_user, 'super_admin', false);
  update auth.identities set email = 'old@rf.test', identity_data = '{"email":"old@rf.test","email_verified":true}'
    where user_id = existing_user;
  begin
    update public.platform_admins set is_active = true where user_id = existing_user;
    raise exception 'Verification of a different address allowed admin reactivation';
  exception when insufficient_privilege then
    if sqlerrm <> 'ADMIN_EMAIL_NOT_CONFIRMED' then raise; end if;
  end;

  update auth.identities set email = 'current@rf.test', identity_data = '{"email":"current@rf.test","email_verified":true}'
    where user_id = existing_user;
  update public.platform_admins set is_active = true where user_id = existing_user;
  insert into auth.users (id, email, invited_at) values (invited_user, 'invited@rf.test', now());
  insert into public.platform_admins (user_id, role, is_active) values (invited_user, 'super_admin', true);
end $$;
rollback;
select 'PASS rollback requires verification of the current address for an existing admin and allows a fresh invitation';
