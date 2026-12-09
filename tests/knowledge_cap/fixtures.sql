-- Test data only (never production). After the three-business fixture: A on Core (5,000 words), B on Nova (20,000), C
-- on no plan yet (Custom is saved by the test). A Zella Voice owner and a support admin, both with two step sign in.
insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash) values
  ('7e000000-0000-4000-8000-00000000000a', 1, 'core', 'monthly', 1000, 100, 100, 100, 2, 1, 1, '{en}', 'kcap-a-core-1', 'h'),
  ('7e000000-0000-4000-8000-00000000000b', 1, 'nova', 'monthly', 1000, 100, 100, 100, 2, 1, 1, '{en}', 'kcap-b-nova-1', 'h');
insert into auth.users (id, email, email_confirmed_at, invited_at) values
  ('7e000000-0000-4000-8000-0000000000f1', 'kcapowner@zella.test', now(), now()),
  ('7e000000-0000-4000-8000-0000000000f2', 'kcapsupport@zella.test', now(), now());
insert into public.platform_admins (user_id, role) values ('7e000000-0000-4000-8000-0000000000f1', 'zella_owner'), ('7e000000-0000-4000-8000-0000000000f2', 'support_admin');
insert into auth.mfa_factors (id, user_id, factor_type, status)
  select gen_random_uuid(), id, 'totp', 'verified' from auth.users where email like 'kcap%@zella.test';
-- members of the suite fixture sign in with two step sign in too (the knowledge tables' restrictive policy)
insert into auth.mfa_factors (id, user_id, factor_type, status)
  select gen_random_uuid(), u.id, 'totp', 'verified' from auth.users u where u.email like 'user-%@example.com'
     and not exists (select 1 from auth.mfa_factors f where f.user_id = u.id);
