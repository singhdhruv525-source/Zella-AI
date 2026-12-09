-- Test data only (never production). After the three-business fixture: a Zella Voice owner (f1), a support admin
-- with businesses.view (f2), an admin with ai.configure (f3) and an admin with no permission (f4), all with two step
-- sign in (roles support_admin, platform_operations and read_only_admin; the permissions are granted here); the suite's members sign in with two step sign in too (the new tables' restrictive policy).
insert into auth.users (id, email, email_confirmed_at, invited_at) values
  ('7e000000-0000-4000-8000-0000000000f1', 'drowner@zella.test', now(), now()),
  ('7e000000-0000-4000-8000-0000000000f2', 'drsupport@zella.test', now(), now()),
  ('7e000000-0000-4000-8000-0000000000f3', 'draiconf@zella.test', now(), now()),
  ('7e000000-0000-4000-8000-0000000000f4', 'drnoperm@zella.test', now(), now());
insert into public.platform_admins (user_id, role) values
  ('7e000000-0000-4000-8000-0000000000f1', 'zella_owner'), ('7e000000-0000-4000-8000-0000000000f2', 'support_admin'),
  ('7e000000-0000-4000-8000-0000000000f3', 'platform_operations'), ('7e000000-0000-4000-8000-0000000000f4', 'read_only_admin');
insert into public.platform_role_permissions (role, permission) values
  ('support_admin', 'businesses.view'), ('platform_operations', 'businesses.view'), ('platform_operations', 'ai.configure');
insert into auth.mfa_factors (id, user_id, factor_type, status)
  select gen_random_uuid(), u.id, 'totp', 'verified' from auth.users u
   where (u.email like 'dr%@zella.test' or u.email like 'user-%@example.com')
     and not exists (select 1 from auth.mfa_factors f where f.user_id = u.id);
