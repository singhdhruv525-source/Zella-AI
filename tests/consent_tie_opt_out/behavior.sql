-- An opt-out wins a tie (owner decision D-247, 6 Dec 2026; NN-8): when an opt-in and an opt-out for the same channel and
-- purpose carry the same recorded_at, every "latest consent" lookup reads the opt-out, whichever row was written first.
-- Run on an ISOLATED database only, through tests/consent_tie_opt_out/run.sh. Made up data (SEC-4); rolled back.
\set ON_ERROR_STOP on
begin;
create function pg_temp.check(p_ok boolean, p_name text) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FAILED: %', p_name; end if;
  return 'PASS ' || p_name;
end $$;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('0e510000-0000-0000-0000-0000000000a1', 'Tie A', 'UTC', true, 'active');
insert into auth.users (id, email, email_confirmed_at) values ('0e510000-0000-0000-0000-0000000000e1', 'owner@consenttie.test', now());
insert into auth.identities (user_id, provider, email, identity_data) values
  ('0e510000-0000-0000-0000-0000000000e1', 'email', 'owner@consenttie.test', '{"email": "owner@consenttie.test", "email_verified": true}');
insert into public.platform_admins (user_id, role, is_active) values ('0e510000-0000-0000-0000-0000000000e1', 'zella_owner', true);
-- one customer per case and insertion order; numbers and addresses differ so only each case's own rows decide
insert into public.customers (id, business_id, first_name, phone, email) values
  ('0e510000-0000-0000-0000-000000000101', '0e510000-0000-0000-0000-0000000000a1', 'T1', '+15555550901', null),
  ('0e510000-0000-0000-0000-000000000102', '0e510000-0000-0000-0000-0000000000a1', 'T2', '+15555550902', null),
  ('0e510000-0000-0000-0000-000000000201', '0e510000-0000-0000-0000-0000000000a1', 'T3', '+15555550903', null),
  ('0e510000-0000-0000-0000-000000000202', '0e510000-0000-0000-0000-0000000000a1', 'T4', '+15555550904', null),
  ('0e510000-0000-0000-0000-000000000301', '0e510000-0000-0000-0000-0000000000a1', 'T5', null, 't5@consenttie.test'),
  ('0e510000-0000-0000-0000-000000000302', '0e510000-0000-0000-0000-0000000000a1', 'T6', null, 't6@consenttie.test');
create function pg_temp.tie(p_cust uuid, p_digits text, p_mail text, p_channel text, p_purpose text, p_out_first boolean, p_at timestamptz)
returns void language plpgsql as $$
declare s text;
begin
  foreach s in array case when p_out_first then array['opted_out', 'opted_in'] else array['opted_in', 'opted_out'] end loop
    insert into public.contact_consents (business_id, customer_id, phone_digits, email_lower, channel, purpose, status, source, recorded_at)
    values ('0e510000-0000-0000-0000-0000000000a1', p_cust, p_digits, p_mail, p_channel, p_purpose, s, 'staff', p_at);
  end loop;
end $$;
-- 1. zella_can_contact, rows on the customer: an opt-out tying with an opt-in stops the text, in both write orders
select pg_temp.tie('0e510000-0000-0000-0000-000000000101', null, null, 'sms', 'transactional', true, '2026-12-01 10:00:00+00'),
       pg_temp.tie('0e510000-0000-0000-0000-000000000102', null, null, 'sms', 'transactional', false, '2026-12-01 10:00:00+00');
select pg_temp.check(not public.zella_can_contact('0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000101', 'sms', 'transactional')
                     and not public.zella_can_contact('0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000102', 'sms', 'transactional'),
                     'zella_can_contact: a tie on the customer reads as opted out, whichever row was written first');
-- 2. zella_can_contact, rows on the number only (no customer id), marketing
select pg_temp.tie(null, public.zella_digits('+15555550903'), null, 'call', 'marketing', true, '2026-12-01 10:00:00+00'),
       pg_temp.tie(null, public.zella_digits('+15555550904'), null, 'call', 'marketing', false, '2026-12-01 10:00:00+00');
select pg_temp.check(not public.zella_can_contact('0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000201', 'call', 'marketing')
                     and not public.zella_can_contact('0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000202', 'call', 'marketing'),
                     'zella_can_contact: a tie on the number reads as opted out, whichever row was written first');
-- 3. zella_unsubscribe_email: a fresh opt-out tying with an opt-in is the latest choice, so a second click writes nothing
--    (and over the limit it is told so without writing)
insert into public.email_unsubscribe_tokens (token, business_id, customer_id) values
  (repeat('d', 32), '0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000301'),
  (repeat('e', 32), '0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000302');
select pg_temp.tie('0e510000-0000-0000-0000-000000000301', null, 't5@consenttie.test', 'email', 'marketing', true, now()),
       pg_temp.tie('0e510000-0000-0000-0000-000000000302', null, 't6@consenttie.test', 'email', 'marketing', false, now());
select public.zella_unsubscribe_email(repeat('d', 32)), public.zella_unsubscribe_email(repeat('e', 32));
select pg_temp.check((select count(*) from public.contact_consents where customer_id in ('0e510000-0000-0000-0000-000000000301', '0e510000-0000-0000-0000-000000000302')) = 4,
                     'zella_unsubscribe_email: a tie reads as already opted out, whichever row was written first');
-- 4. zella_admin_contact_lookup shows the opt-out for a tie, whichever row was written first
create function pg_temp.lookup(p_q text) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '0e510000-0000-0000-0000-0000000000e1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  v := public.zella_admin_contact_lookup('0e510000-0000-0000-0000-0000000000a1', p_q, 'Checking why texts stopped');
  execute 'reset role';
  return v;
end $$;
create temp table got as select pg_temp.lookup('5555550903') as a, pg_temp.lookup('5555550904') as b;
select pg_temp.check((select bool_and(c ->> 'status' = 'opted_out') and count(*) = 2
                        from got, jsonb_array_elements((got.a -> 'consents') || (got.b -> 'consents')) c where c ->> 'channel' = 'call'),
                     'zella_admin_contact_lookup: a tie shows as opted out, whichever row was written first');
-- 5. future-dated rows (owner ruling on #728, option c; NN-8): an opt-in dated in the future does not count until its
--    time; an opt-out counts whatever its date; a later opt-in after an opt-out still re-subscribes
insert into public.customers (id, business_id, first_name, phone) values
  ('0e510000-0000-0000-0000-000000000401', '0e510000-0000-0000-0000-0000000000a1', 'F1', '+15555550905'),
  ('0e510000-0000-0000-0000-000000000402', '0e510000-0000-0000-0000-0000000000a1', 'F2', '+15555550906'),
  ('0e510000-0000-0000-0000-000000000403', '0e510000-0000-0000-0000-0000000000a1', 'F3', '+15555550907');
insert into public.contact_consents (business_id, customer_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0e510000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550905'), 'sms', 'marketing', 'opted_out', 'inbound_sms_keyword', now() - interval '2 days'),
  ('0e510000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550905'), 'sms', 'marketing', 'opted_in', 'staff', now() + interval '30 days'),
  ('0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000402', null, 'sms', 'marketing', 'opted_in', 'staff', now() - interval '2 days'),
  ('0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000402', null, 'sms', 'marketing', 'opted_out', 'staff', now() + interval '30 days'),
  ('0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000403', null, 'sms', 'marketing', 'opted_out', 'staff', now() - interval '3 days'),
  ('0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000403', null, 'sms', 'marketing', 'opted_in', 'staff', now() - interval '1 day');
select pg_temp.check(not public.zella_can_contact('0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000401', 'sms', 'marketing'),
                     'zella_can_contact: an opt-in dated in the future does not outrank a STOP until its time');
select pg_temp.check(not public.zella_can_contact('0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000402', 'sms', 'marketing'),
                     'zella_can_contact: an opt-out counts at once, whatever its date');
select pg_temp.check(public.zella_can_contact('0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000403', 'sms', 'marketing'),
                     'zella_can_contact: a past opt-in after a past opt-out still re-subscribes');
-- 6. the same date rule in every other reader (owner ruling on #728, option c; ARC-7): an opt-out, then an opt-in dated
--    in the future. The unsubscribe link's "already unsubscribed?" check sees the opt-out, so a second click writes
--    nothing; the admin lookup shows the opt-out
insert into public.customers (id, business_id, first_name, phone, email) values
  ('0e510000-0000-0000-0000-000000000501', '0e510000-0000-0000-0000-0000000000a1', 'G1', null, 'g1@consenttie.test'),
  ('0e510000-0000-0000-0000-000000000502', '0e510000-0000-0000-0000-0000000000a1', 'G2', '+15555550908', null);
insert into public.email_unsubscribe_tokens (token, business_id, customer_id) values (repeat('f', 32), '0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000501');
insert into public.contact_consents (business_id, customer_id, phone_digits, email_lower, channel, purpose, status, source, recorded_at) values
  ('0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000501', null, 'g1@consenttie.test', 'email', 'marketing', 'opted_out', 'email_link', now()),
  ('0e510000-0000-0000-0000-0000000000a1', '0e510000-0000-0000-0000-000000000501', null, 'g1@consenttie.test', 'email', 'marketing', 'opted_in', 'staff', now() + interval '30 days'),
  ('0e510000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550908'), null, 'call', 'marketing', 'opted_out', 'staff', now() - interval '2 days'),
  ('0e510000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550908'), null, 'call', 'marketing', 'opted_in', 'staff', now() + interval '30 days');
select public.zella_unsubscribe_email(repeat('f', 32));
select pg_temp.check((select count(*) from public.contact_consents where customer_id = '0e510000-0000-0000-0000-000000000501') = 2,
                     'zella_unsubscribe_email: an opt-in dated in the future does not hide a fresh opt-out, so a second click writes nothing');
create temp table got2 as select pg_temp.lookup('5555550908') as a;
select pg_temp.check((select count(*) = 1 and bool_and(c ->> 'status' = 'opted_out') from got2, jsonb_array_elements(got2.a -> 'consents') c where c ->> 'channel' = 'call'),
                     'zella_admin_contact_lookup: an opt-in dated in the future does not show over an earlier opt-out');
-- 7. a text the carrier blocked (zella_update_outbound_sms, sql/zella_sms_stop_words.sql, on production now): it asks whether
--    the person is opted out already by the same rule. Opted out, with an opt-in at the same moment or dated in the future: they
--    are, so nothing is recorded; only opted in: the opt-out is recorded, for both purposes
select pg_get_functiondef('public.zella_update_outbound_sms(uuid,text,text,text)'::regprocedure) ~ 'contact_consents' as blocked_known \gset
\if :blocked_known
select set_config('request.jwt.claims', '', true);   -- as the server, which is what records a blocked text
insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source, recorded_at)
select '0e510000-0000-0000-0000-0000000000a1', public.zella_digits(v.phone), 'sms', u.p, v.status, 'staff', v.at
  from (values ('+15555550921', 'opted_out', now() - interval '2 days'), ('+15555550921', 'opted_in', now() - interval '2 days'),
               ('+15555550922', 'opted_out', now() - interval '2 days'), ('+15555550922', 'opted_in', now() + interval '30 days'),
               ('+15555550923', 'opted_in', now() - interval '2 days')) v(phone, status, at), (values ('marketing'), ('transactional')) u(p);
alter table public.sms_messages disable trigger user;
insert into public.sms_messages (id, business_id, direction, from_number, to_number, message_body, status)
select ('0e510000-0000-0000-0000-0000000007' || right(n, 2))::uuid, '0e510000-0000-0000-0000-0000000000a1', 'outbound', '+15555550900', n, 'Hello', 'queued'
  from unnest(array['+15555550921', '+15555550922', '+15555550923']) n;
alter table public.sms_messages enable trigger user;
select public.zella_update_outbound_sms(id, 'blocked') from public.sms_messages where business_id = '0e510000-0000-0000-0000-0000000000a1' and id::text like '0e510000-0000-0000-0000-0000000007%';
select pg_temp.check((select bool_and(n = 2) from (select count(*) filter (where k.status = 'opted_out') n from public.contact_consents k
                       where k.business_id = '0e510000-0000-0000-0000-0000000000a1' and k.channel = 'sms' and k.phone_digits in (public.zella_digits('+15555550921'), public.zella_digits('+15555550922')) group by k.phone_digits) x),
                     'zella_update_outbound_sms: a blocked text to someone already opted out records nothing, whatever opt-in ties with it or is dated in the future');
select pg_temp.check((select count(*) = 2 from public.contact_consents k where k.business_id = '0e510000-0000-0000-0000-0000000000a1' and k.channel = 'sms' and k.status = 'opted_out'
                       and k.phone_digits = public.zella_digits('+15555550923')), 'zella_update_outbound_sms: a blocked text to someone opted in records the opt-out');
\endif
select 'ALL PASSED';
rollback;
