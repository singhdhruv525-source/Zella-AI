-- Offer codes: previews and claims with a code share one limit of 10 rejected codes per business in a rolling hour
-- (SEC-12). Run on an ISOLATED database only, through tests/security/run.sh or tests/offer_code_attempts/run.sh.
-- Everything is rolled back at the end. Prints one PASS line per check.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, email_confirmed_at) values
  ('0c000000-0000-0000-0000-000000000001', 'owner-a@oca.test', now()),
  ('0c000000-0000-0000-0000-000000000002', 'admin-a@oca.test', now()),
  ('0c000000-0000-0000-0000-000000000003', 'owner-b@oca.test', now()),
  ('0c000000-0000-0000-0000-000000000004', 'staff-a@oca.test', now()),
  ('0c000000-0000-0000-0000-000000000005', 'owner-c@oca.test', now()),
  ('0c000000-0000-0000-0000-000000000006', 'admin-c@oca.test', now());
insert into public.profiles (id) select id from auth.users where email like '%@oca.test' on conflict do nothing;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('0c000000-0000-0000-0000-0000000000a1', 'Codes A', 'UTC', true, 'active'),
  ('0c000000-0000-0000-0000-0000000000a2', 'Codes B', 'UTC', true, 'active'),
  ('0c000000-0000-0000-0000-0000000000a3', 'Codes C', 'UTC', true, 'active');
insert into public.business_members (business_id, user_id, role, status) values
  ('0c000000-0000-0000-0000-0000000000a1', '0c000000-0000-0000-0000-000000000001', 'owner', 'active'),
  ('0c000000-0000-0000-0000-0000000000a1', '0c000000-0000-0000-0000-000000000002', 'admin', 'active'),
  ('0c000000-0000-0000-0000-0000000000a2', '0c000000-0000-0000-0000-000000000003', 'owner', 'active'),
  ('0c000000-0000-0000-0000-0000000000a1', '0c000000-0000-0000-0000-000000000004', 'staff', 'active'),
  ('0c000000-0000-0000-0000-0000000000a3', '0c000000-0000-0000-0000-000000000005', 'owner', 'active'),
  ('0c000000-0000-0000-0000-0000000000a3', '0c000000-0000-0000-0000-000000000006', 'admin', 'active');
insert into public.offers (id, name, status, percent_off_bp, starts_at, ends_at, code, channels, max_per_business, stackable) values
  ('0c000000-0000-0000-0000-0000000000c1', 'Spring code', 'active', 1000, now() - interval '1 day', now() + interval '30 days', 'OCA-SPRING', array['dashboard'], 5, true),
  ('0c000000-0000-0000-0000-0000000000c2', 'No code needed', 'active', 500, now() - interval '1 day', now() + interval '30 days', null, array['dashboard'], 5, true);

create function pg_temp.as_user(p_user text) returns void language sql as $$
  select set_config('request.jwt.claims', jsonb_build_object('sub', p_user, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
create function pg_temp.check(p_ok boolean, p_name text) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FAILED: %', p_name; end if;
  return 'PASS ' || p_name;
end $$;
create function pg_temp.raises(p_sql text, p_error text) returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when raise_exception then
  return sqlerrm = p_error;
end $$;

set local role authenticated;

-- 1. claims with a code are limited (the finding): ten wrong codes, then even the right code is refused
select pg_temp.as_user('0c000000-0000-0000-0000-000000000001');
select pg_temp.check((select bool_and(public.zella_offer_claim('0c000000-0000-0000-0000-0000000000a1', null, 'OCA-GUESS-' || n, 'oca-key-guess-' || n) ->> 'reason' = 'not_found')
                        from generate_series(1, 10) n), 'ten wrong codes in claims are each refused as not_found');
select pg_temp.check(public.zella_offer_claim('0c000000-0000-0000-0000-0000000000a1', null, 'OCA-SPRING', 'oca-key-right-1') ->> 'reason' = 'too_many_attempts',
                     'the eleventh claim with a code is refused (too_many_attempts), even with the right code');

-- 2. the limit is shared: the preview is now refused too, for owners and admins of that business
select pg_temp.check(public.zella_offer_check_code('0c000000-0000-0000-0000-0000000000a1', 'OCA-SPRING') ->> 'reason' = 'too_many_attempts', 'the owner''s preview shares the limit');
select pg_temp.as_user('0c000000-0000-0000-0000-000000000002');
select pg_temp.check(public.zella_offer_check_code('0c000000-0000-0000-0000-0000000000a1', 'OCA-SPRING') ->> 'reason' = 'too_many_attempts', 'the admin''s preview shares the limit');

-- 3. a claim without a code is not limited
select pg_temp.as_user('0c000000-0000-0000-0000-000000000001');
select pg_temp.check((public.zella_offer_claim('0c000000-0000-0000-0000-0000000000a1', '0c000000-0000-0000-0000-0000000000c2', null, 'oca-key-nocode-1') ->> 'ok')::boolean,
                     'a claim without a code still works at the limit');

-- 4. another business has its own allowance (no cross-business effect)
select pg_temp.as_user('0c000000-0000-0000-0000-000000000003');
select pg_temp.check((public.zella_offer_claim('0c000000-0000-0000-0000-0000000000a2', null, 'OCA-SPRING', 'oca-key-b-1') ->> 'ok')::boolean,
                     'another business''s owner still claims with the right code');
select pg_temp.check(public.zella_offer_claim('0c000000-0000-0000-0000-0000000000a2', null, 'OCA-SPRING', 'oca-key-b-1') ->> 'repeat' = 'true',
                     'a repeated claim with the same key returns the first result');
-- at the limit, a retry of that claim (same code, same key, for example after a lost answer) still gets its first
-- result; a new key, or the same key with a wrong code, is refused (CodeAnt, PR #261)
select pg_temp.check((select bool_and(public.zella_offer_claim('0c000000-0000-0000-0000-0000000000a2', null, 'OCA-B-GUESS-' || n, 'oca-key-b-guess-' || n) ->> 'reason' = 'not_found')
                        from generate_series(1, 10) n), 'ten wrong codes for the other business are each refused');
select pg_temp.check(public.zella_offer_claim('0c000000-0000-0000-0000-0000000000a2', null, 'OCA-SPRING', 'oca-key-b-1') ->> 'repeat' = 'true',
                     'at the limit, a retry of a claim that already succeeded returns its first result');
select pg_temp.check(public.zella_offer_claim('0c000000-0000-0000-0000-0000000000a2', null, 'OCA-SPRING', 'oca-key-b-2') ->> 'reason' = 'too_many_attempts',
                     'at the limit, the right code with a new key is refused');
select pg_temp.check(public.zella_offer_claim('0c000000-0000-0000-0000-0000000000a2', null, 'OCA-B-GUESS-11', 'oca-key-b-1') ->> 'reason' = 'too_many_attempts',
                     'at the limit, the first claim''s key with a wrong code is refused');

-- 5. preview rejections count toward claims
select pg_temp.as_user('0c000000-0000-0000-0000-000000000006');
select pg_temp.check((select bool_and(public.zella_offer_check_code('0c000000-0000-0000-0000-0000000000a3', 'OCA-PEEK-' || n) ->> 'reason' = 'not_found')
                        from generate_series(1, 10) n), 'ten wrong codes in previews are each refused');
select pg_temp.as_user('0c000000-0000-0000-0000-000000000005');
select pg_temp.check(public.zella_offer_claim('0c000000-0000-0000-0000-0000000000a3', null, 'OCA-SPRING', 'oca-key-c-1') ->> 'reason' = 'too_many_attempts',
                     'after ten wrong previews a claim with a code is refused');

-- 6. roles are unchanged
select pg_temp.as_user('0c000000-0000-0000-0000-000000000002');
select pg_temp.check(pg_temp.raises($q$select public.zella_offer_claim('0c000000-0000-0000-0000-0000000000a2', null, 'OCA-SPRING', 'oca-key-x-1')$q$, 'OWNER_ONLY'),
                     'an admin can''t claim (OWNER_ONLY)');
select pg_temp.as_user('0c000000-0000-0000-0000-000000000004');
select pg_temp.check(pg_temp.raises($q$select public.zella_offer_check_code('0c000000-0000-0000-0000-0000000000a1', 'OCA-SPRING')$q$, 'NOT_ALLOWED'),
                     'staff can''t preview (NOT_ALLOWED)');
-- (business A's offer events counted first, as the database owner: the refused claim adds none, review on #261)
reset role;
select count(*) as oca_a_events from public.offer_events where business_id = '0c000000-0000-0000-0000-0000000000a1' \gset
set local role authenticated;
select pg_temp.as_user('0c000000-0000-0000-0000-000000000003');
select pg_temp.check(pg_temp.raises($q$select public.zella_offer_claim('0c000000-0000-0000-0000-0000000000a1', null, 'OCA-SPRING', 'oca-key-x-2')$q$, 'OWNER_ONLY'),
                     'another business''s owner can''t claim for this one (OWNER_ONLY)');
reset role;
select pg_temp.check((select count(*) from public.offer_events where business_id = '0c000000-0000-0000-0000-0000000000a1') = :oca_a_events,
                     'the refused claim by another business''s owner added no offer event for this business');
set local role authenticated;

-- 7. the window rolls: an hour later the business can try again
reset role;
update public.offer_events set created_at = created_at - interval '61 minutes' where business_id = '0c000000-0000-0000-0000-0000000000a1';
-- its claim without a code (3 above) is its one discount of the year (REQ-BIL-27): made over a year ago here, so only the
-- code limit is tested
update public.offer_redemptions set created_at = created_at - interval '13 months' where business_id = '0c000000-0000-0000-0000-0000000000a1';
set local role authenticated;
select pg_temp.as_user('0c000000-0000-0000-0000-000000000001');
select pg_temp.check((public.zella_offer_claim('0c000000-0000-0000-0000-0000000000a1', null, 'OCA-SPRING', 'oca-key-right-2') ->> 'ok')::boolean,
                     'an hour later the right code is claimed');

reset role;
select pg_temp.check((select count(*) = 10 from public.offer_events where business_id = '0c000000-0000-0000-0000-0000000000a1'
                        and kind = 'code_rejected' and created_at < now() - interval '1 hour'), 'each refused claim code left one rejection record');
select pg_temp.check((select count(*) = 0 from public.offer_redemptions where business_id = '0c000000-0000-0000-0000-0000000000a3'),
                     'nothing was claimed past the limit');
rollback;
