-- A merge never undoes an opt-out (owner decision D-247, 6 Dec 2026; NN-8): when two customers merge, any opt-out that is
-- either record's latest state for a channel and purpose stays the kept record's latest state, and do-not-contact flags
-- carry over. Run on an ISOLATED database only, through tests/merge_keeps_opt_out/run.sh. Made up data; rolled back.
\set ON_ERROR_STOP on
begin;
create function pg_temp.check(p_ok boolean, p_name text) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FAILED: %', p_name; end if;
  return 'PASS ' || p_name;
end $$;
-- a hand-built merge chain for a fixture, as a merge leaves it: the merge ledger's row (the one source of merge links,
-- ruling on #728) and the archived record with its informational merged_into, written the way the merge writes it
create function pg_temp.chain(p_cust uuid, p_into uuid) returns void language plpgsql as $$
begin
  perform set_config('zella.customer_merge', p_cust::text, true);
  update public.customers set status = 'archived', metadata = coalesce(metadata, '{}'::jsonb) || jsonb_build_object('merged_into', p_into) where id = p_cust;
  perform set_config('zella.customer_merge', '', true);
  insert into public.zella_customer_merges (business_id, dropped_id, kept_id, merged_at)
  select x.business_id, p_cust, p_into, clock_timestamp() from public.customers x where x.id = p_cust;
end $$;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('0e500000-0000-0000-0000-0000000000a1', 'Merge A', 'UTC', true, 'active'),
  ('0e500000-0000-0000-0000-0000000000a2', 'Merge B', 'UTC', true, 'active');
insert into auth.users (id, email, email_confirmed_at) values ('0e500000-0000-0000-0000-0000000000e1', 'owner@mergekeep.test', now());
insert into public.profiles (id) values ('0e500000-0000-0000-0000-0000000000e1') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values
  ('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-0000000000e1', 'owner', 'active');
create function pg_temp.merge(p_keep uuid, p_drop uuid) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '0e500000-0000-0000-0000-0000000000e1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  v := public.zella_merge_customers('0e500000-0000-0000-0000-0000000000a1', p_keep, p_drop);
  execute 'reset role';
  return v;
end $$;
create function pg_temp.can(p_cust uuid, p_channel text) returns boolean language sql as $$
  select public.zella_can_contact('0e500000-0000-0000-0000-0000000000a1', p_cust, p_channel, 'transactional');
$$;
-- pairs: (k, d) per case; numbers differ so only the customer's own rows decide
insert into public.customers (id, business_id, first_name, phone) values
  ('0e500000-0000-0000-0000-000000000101', '0e500000-0000-0000-0000-0000000000a1', 'K1', '+15555550801'),
  ('0e500000-0000-0000-0000-000000000102', '0e500000-0000-0000-0000-0000000000a1', 'D1', '+15555550802'),
  ('0e500000-0000-0000-0000-000000000201', '0e500000-0000-0000-0000-0000000000a1', 'K2', '+15555550803'),
  ('0e500000-0000-0000-0000-000000000202', '0e500000-0000-0000-0000-0000000000a1', 'D2', '+15555550804'),
  ('0e500000-0000-0000-0000-000000000301', '0e500000-0000-0000-0000-0000000000a1', 'K3', '+15555550805'),
  ('0e500000-0000-0000-0000-000000000302', '0e500000-0000-0000-0000-0000000000a1', 'D3', '+15555550806'),
  ('0e500000-0000-0000-0000-000000000401', '0e500000-0000-0000-0000-0000000000a1', 'K4', '+15555550807'),
  ('0e500000-0000-0000-0000-000000000402', '0e500000-0000-0000-0000-0000000000a1', 'D4', '+15555550808'),
  ('0e500000-0000-0000-0000-000000000501', '0e500000-0000-0000-0000-0000000000a1', 'K5', '+15555550809'),
  ('0e500000-0000-0000-0000-000000000502', '0e500000-0000-0000-0000-0000000000a1', 'D5', '+15555550810'),
  ('0e500000-0000-0000-0000-000000000601', '0e500000-0000-0000-0000-0000000000a1', 'K6', '+15555550811'),
  ('0e500000-0000-0000-0000-000000000602', '0e500000-0000-0000-0000-0000000000a1', 'D6', '+15555550812'),
  ('0e500000-0000-0000-0000-000000000901', '0e500000-0000-0000-0000-0000000000a2', 'Other', '+15555550819');
create function pg_temp.consent(p_cust uuid, p_channel text, p_status text, p_at timestamptz) returns void language sql as $$
  insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, recorded_at)
  values ('0e500000-0000-0000-0000-0000000000a1', p_cust, p_channel, 'transactional', p_status, 'staff', p_at);
$$;
-- 1. the dropped record opted out (earlier), the kept one opted in later
select pg_temp.consent('0e500000-0000-0000-0000-000000000102', 'sms', 'opted_out', now() - interval '3 days'),
       pg_temp.consent('0e500000-0000-0000-0000-000000000101', 'sms', 'opted_in', now() - interval '1 day');
select pg_temp.merge('0e500000-0000-0000-0000-000000000101', '0e500000-0000-0000-0000-000000000102');
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000101', 'sms'),
                     'the dropped record''s opt-out stays the kept record''s latest state, though the kept one opted in later');
-- 2. the other order: the kept record opted out, the dropped one opted in later
select pg_temp.consent('0e500000-0000-0000-0000-000000000201', 'sms', 'opted_out', now() - interval '3 days'),
       pg_temp.consent('0e500000-0000-0000-0000-000000000202', 'sms', 'opted_in', now() - interval '1 day');
select pg_temp.merge('0e500000-0000-0000-0000-000000000201', '0e500000-0000-0000-0000-000000000202');
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000201', 'sms'),
                     'the kept record''s opt-out stays its latest state, though the dropped one opted in later');
-- 3. a record that opted out and later opted back in is not opted out: nothing is carried
select pg_temp.consent('0e500000-0000-0000-0000-000000000302', 'sms', 'opted_out', now() - interval '5 days'),
       pg_temp.consent('0e500000-0000-0000-0000-000000000302', 'sms', 'opted_in', now() - interval '2 days');
select pg_temp.merge('0e500000-0000-0000-0000-000000000301', '0e500000-0000-0000-0000-000000000302');
select pg_temp.check(pg_temp.can('0e500000-0000-0000-0000-000000000301', 'sms')
                     and not exists (select 1 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-000000000301' and evidence ? 'carried_by_merge'),
                     'a record whose latest state is opted in again carries no opt-out');
-- 4. the same moment: an opt-out and an opt-in recorded at the same time on the two records
select pg_temp.consent('0e500000-0000-0000-0000-000000000401', 'sms', 'opted_in', '2026-12-01 10:00:00+00'),
       pg_temp.consent('0e500000-0000-0000-0000-000000000402', 'sms', 'opted_out', '2026-12-01 10:00:00+00');
select pg_temp.merge('0e500000-0000-0000-0000-000000000401', '0e500000-0000-0000-0000-000000000402');
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000401', 'sms'),
                     'an opt-out and an opt-in at the same moment: the opt-out wins');
-- 5. a future-dated opt-in (a clock or import error) can't outrank the carried opt-out
select pg_temp.consent('0e500000-0000-0000-0000-000000000501', 'call', 'opted_out', now() - interval '1 day'),
       pg_temp.consent('0e500000-0000-0000-0000-000000000502', 'call', 'opted_in', now() + interval '30 days');
select pg_temp.merge('0e500000-0000-0000-0000-000000000501', '0e500000-0000-0000-0000-000000000502');
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000501', 'call'),
                     'a future-dated opt-in moved by the merge doesn''t count now');
-- its time comes (moved to just now, after the merge): it still never counts (owner ruling on #728, option B)
update public.contact_consents set recorded_at = clock_timestamp() where customer_id = '0e500000-0000-0000-0000-000000000501' and channel = 'call' and status = 'opted_in';
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000501', 'call'),
                     'a future-dated opt-in moved by the merge never counts, also once its time has come');
-- 6. do-not-contact flags carry over, and other channels are untouched
update public.customers set do_not_call = true, do_not_email = true where id = '0e500000-0000-0000-0000-000000000602';
select pg_temp.consent('0e500000-0000-0000-0000-000000000601', 'email', 'opted_in', now() - interval '1 day');
select pg_temp.merge('0e500000-0000-0000-0000-000000000601', '0e500000-0000-0000-0000-000000000602');
select pg_temp.check((select do_not_call and do_not_email and not do_not_sms from public.customers where id = '0e500000-0000-0000-0000-000000000601')
                     and not pg_temp.can('0e500000-0000-0000-0000-000000000601', 'call') and pg_temp.can('0e500000-0000-0000-0000-000000000601', 'sms'),
                     'do-not-contact flags carry over to the kept record; other channels are untouched');
-- 7. an opt-out recorded on the dropped record's number or address alone (no customer id: a STOP before the customer
--    existed) counts, as it does for zella_can_contact; merged into a record with another number or address, it stays
--    the kept record's latest state (CodeAnt P1 on #728)
insert into public.customers (id, business_id, first_name, phone, email) values
  ('0e500000-0000-0000-0000-000000000701', '0e500000-0000-0000-0000-0000000000a1', 'K7', '+15555550821', 'k7@mergekeep.test'),
  ('0e500000-0000-0000-0000-000000000702', '0e500000-0000-0000-0000-0000000000a1', 'D7', '+15555550822', 'd7@mergekeep.test'),
  ('0e500000-0000-0000-0000-000000000801', '0e500000-0000-0000-0000-0000000000a1', 'K8', '+15555550823', 'k8@mergekeep.test'),
  ('0e500000-0000-0000-0000-000000000802', '0e500000-0000-0000-0000-0000000000a1', 'D8', '+15555550824', 'd8@mergekeep.test');
insert into public.contact_consents (business_id, customer_id, phone_digits, email_lower, channel, purpose, status, source, recorded_at) values
  ('0e500000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550822'), null, 'sms', 'transactional', 'opted_out', 'inbound_sms_keyword', now() - interval '3 days'),
  ('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000000701', null, null, 'sms', 'transactional', 'opted_in', 'staff', now() - interval '1 day'),
  ('0e500000-0000-0000-0000-0000000000a1', null, null, 'd8@mergekeep.test', 'email', 'transactional', 'opted_out', 'email_link', now() - interval '3 days'),
  ('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000000801', null, null, 'email', 'transactional', 'opted_in', 'staff', now() - interval '1 day');
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000702', 'sms') and not pg_temp.can('0e500000-0000-0000-0000-000000000802', 'email'),
                     'before the merge, the dropped records are opted out by their number and address alone');
select pg_temp.merge('0e500000-0000-0000-0000-000000000701', '0e500000-0000-0000-0000-000000000702');
select pg_temp.merge('0e500000-0000-0000-0000-000000000801', '0e500000-0000-0000-0000-000000000802');
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000701', 'sms'),
                     'a STOP on the dropped record''s number alone, merged into a record with another number: the kept record stays opted out');
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000801', 'email'),
                     'an opt-out on the dropped record''s address alone, merged into a record with another address: the kept record stays opted out');
-- 8. future-dated opt-ins (owner ruling on #728, option c): the kept record has no phone; the dropped one has a phone
--    with a STOP and a number-only opt-in dated in the future. Opted out before the merge and after it. And the other
--    way: the kept record opted out on its own row takes over a phone with a future-dated opt-in, and stays opted out
insert into public.customers (id, business_id, first_name, phone) values
  ('0e500000-0000-0000-0000-000000000a01', '0e500000-0000-0000-0000-0000000000a1', 'K9', null),
  ('0e500000-0000-0000-0000-000000000a02', '0e500000-0000-0000-0000-0000000000a1', 'D9', '+15555550825'),
  ('0e500000-0000-0000-0000-000000000b01', '0e500000-0000-0000-0000-0000000000a1', 'K10', null),
  ('0e500000-0000-0000-0000-000000000b02', '0e500000-0000-0000-0000-0000000000a1', 'D10', '+15555550826');
insert into public.contact_consents (business_id, customer_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0e500000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550825'), 'sms', 'transactional', 'opted_out', 'inbound_sms_keyword', now() - interval '2 days'),
  ('0e500000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550825'), 'sms', 'transactional', 'opted_in', 'staff', now() + interval '30 days'),
  ('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000000b01', null, 'sms', 'transactional', 'opted_out', 'staff', now() - interval '2 days'),
  ('0e500000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550826'), 'sms', 'transactional', 'opted_in', 'staff', now() + interval '30 days');
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000a02', 'sms'),
                     'before the merge: a STOP on the number with a future-dated opt-in after it reads as opted out');
select pg_temp.merge('0e500000-0000-0000-0000-000000000a01', '0e500000-0000-0000-0000-000000000a02');
select pg_temp.merge('0e500000-0000-0000-0000-000000000b01', '0e500000-0000-0000-0000-000000000b02');
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000a01', 'sms')
                     and (select phone = '+15555550825' from public.customers where id = '0e500000-0000-0000-0000-000000000a01'),
                     'after the merge the kept record has the dropped phone and still reads as opted out');
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000b01', 'sms')
                     and (select phone = '+15555550826' from public.customers where id = '0e500000-0000-0000-0000-000000000b01'),
                     'a kept record opted out on its own row takes over a phone with a future-dated opt-in and stays opted out');
update public.contact_consents set recorded_at = clock_timestamp() where customer_id is null and phone_digits = public.zella_digits('+15555550826') and status = 'opted_in';
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000b01', 'sms'),
                     'and stays opted out once that opt-in''s time has come: the merge marked it, so it never counts');
-- 9. a consent for a record merged away along a chain of any length lands on the end of the chain, never on an
--    archived record (CodeAnt P2 on #728): a chain of 12 merges; and a cycle (only possible by hand) is refused with a
--    stable code, nothing written
insert into public.customers (id, business_id, first_name, status)
select ('0e500000-0000-0000-0000-0000000c' || lpad(i::text, 4, '0'))::uuid, '0e500000-0000-0000-0000-0000000000a1', 'Chain ' || i, 'active'
  from generate_series(1, 13) i;
select pg_temp.chain(('0e500000-0000-0000-0000-0000000c' || lpad(i::text, 4, '0'))::uuid, ('0e500000-0000-0000-0000-0000000c' || lpad((i + 1)::text, 4, '0'))::uuid)
  from generate_series(1, 12) i;
insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source)
values ('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-0000000c0001', 'sms', 'transactional', 'opted_out', 'inbound_sms_keyword');
select pg_temp.check((select count(*) = 1 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-0000000c0013')
                     and not exists (select 1 from public.contact_consents c join public.customers x on x.id = c.customer_id
                                      where x.id::text like '0e500000-0000-0000-0000-0000000c%' and x.status = 'archived'),
                     'a STOP for the start of a chain of 12 merges lands on the customer at its end, never on an archived record');
insert into public.customers (id, business_id, first_name) values
  ('0e500000-0000-0000-0000-0000000d0001', '0e500000-0000-0000-0000-0000000000a1', 'Loop A'),
  ('0e500000-0000-0000-0000-0000000d0002', '0e500000-0000-0000-0000-0000000000a1', 'Loop B');
select pg_temp.chain('0e500000-0000-0000-0000-0000000d0001', '0e500000-0000-0000-0000-0000000d0002'),
       pg_temp.chain('0e500000-0000-0000-0000-0000000d0002', '0e500000-0000-0000-0000-0000000d0001');
create function pg_temp.try_insert() returns text language plpgsql as $$
begin
  insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source)
  values ('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-0000000d0001', 'sms', 'transactional', 'opted_out', 'inbound_sms_keyword');
  return 'inserted';
exception when others then return sqlerrm;
end $$;
select pg_temp.check(pg_temp.try_insert() = 'CONSENT_CUSTOMER_CYCLE'
                     and not exists (select 1 from public.contact_consents where customer_id::text like '0e500000-0000-0000-0000-0000000d%'),
                     'a merge cycle (only possible by hand) is refused with a stable code, nothing written');
-- 10. a consent recorded with a merged-away customer's id reaches the kept customer: both the consent row and its
--     do-not-contact flag (CodeAnt P2 on #728). An opt-in by START with the old id clears the kept customer's flag; an
--     opt-out with the old id sets it; staff preferences with the old id change the kept customer; another business
--     can't use the id at all
insert into public.customers (id, business_id, first_name, phone) values
  ('0e500000-0000-0000-0000-0000000e0001', '0e500000-0000-0000-0000-0000000000a1', 'KeepE', '+15555550871'),
  ('0e500000-0000-0000-0000-0000000e0002', '0e500000-0000-0000-0000-0000000000a1', 'DropE', '+15555550872'),
  ('0e500000-0000-0000-0000-0000000e0003', '0e500000-0000-0000-0000-0000000000a1', 'KeepF', '+15555550873'),
  ('0e500000-0000-0000-0000-0000000e0004', '0e500000-0000-0000-0000-0000000000a1', 'DropF', '+15555550874');
select pg_temp.merge('0e500000-0000-0000-0000-0000000e0001', '0e500000-0000-0000-0000-0000000e0002');
select pg_temp.merge('0e500000-0000-0000-0000-0000000e0003', '0e500000-0000-0000-0000-0000000e0004');
select set_config('request.jwt.claims', '', true);   -- the text and email paths are the server, not a signed-in person
select public.zella_record_consent('0e500000-0000-0000-0000-0000000000a1', 'sms', 'opted_out', 'inbound_sms_keyword', '0e500000-0000-0000-0000-0000000e0001', null, null, 'transactional', 'STOP', '{}'::jsonb);
select public.zella_record_consent('0e500000-0000-0000-0000-0000000000a1', 'sms', 'opted_in', 'inbound_sms_keyword', '0e500000-0000-0000-0000-0000000e0002', null, null, 'transactional', 'START', '{}'::jsonb);
select pg_temp.check((select not do_not_sms from public.customers where id = '0e500000-0000-0000-0000-0000000e0001')
                     and pg_temp.can('0e500000-0000-0000-0000-0000000e0001', 'sms'),
                     'START with the merged-away id clears the kept customer''s do-not-text, and it can be texted again');
select public.zella_record_consent('0e500000-0000-0000-0000-0000000000a1', 'call', 'opted_out', 'inbound_sms_keyword', '0e500000-0000-0000-0000-0000000e0004', null, null, 'transactional', 'STOP', '{}'::jsonb);
select pg_temp.check((select do_not_call from public.customers where id = '0e500000-0000-0000-0000-0000000e0003')
                     and not pg_temp.can('0e500000-0000-0000-0000-0000000e0003', 'call')
                     and not exists (select 1 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-0000000e0004'),
                     'an opt-out with the merged-away id sets the kept customer''s do-not-call, and the consent row is the kept customer''s');
create function pg_temp.prefs(p_cust uuid, p_sms boolean) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '0e500000-0000-0000-0000-0000000000e1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  v := public.zella_set_contact_preferences('0e500000-0000-0000-0000-0000000000a1', p_cust, null, p_sms, null, null);
  execute 'reset role';
  return v;
end $$;
select pg_temp.prefs('0e500000-0000-0000-0000-0000000e0004', true);
create temp table pref_on as select do_not_sms v from public.customers where id = '0e500000-0000-0000-0000-0000000e0003';
select pg_temp.prefs('0e500000-0000-0000-0000-0000000e0004', false);
select set_config('request.jwt.claims', '', true);
select pg_temp.check((select v from pref_on) and (select not do_not_sms from public.customers where id = '0e500000-0000-0000-0000-0000000e0003'),
                     'staff preferences with the merged-away id change the kept customer, on and off');
create function pg_temp.try_other() returns text language plpgsql as $$
begin
  perform public.zella_record_consent('0e500000-0000-0000-0000-0000000000a2', 'sms', 'opted_in', 'inbound_sms_keyword', '0e500000-0000-0000-0000-0000000e0002', null, null, 'transactional', 'START', '{}'::jsonb);
  return 'recorded';
exception when others then return sqlerrm;
end $$;
select pg_temp.check(pg_temp.try_other() = 'TENANT_MISMATCH'
                     and not exists (select 1 from public.contact_consents where business_id = '0e500000-0000-0000-0000-0000000000a2'),
                     'another business can''t record consent with this business''s merged-away id (TENANT_MISMATCH), nothing written');
select pg_temp.check(not exists (select 1 from public.contact_consents where business_id = '0e500000-0000-0000-0000-0000000000a2'),
                     'another business is untouched');
-- 11. a do-not-contact flag set straight on a merged-away record (a writer holding an old id, such as an email bounce) is
--     carried to the kept customer and audited; never cleared there
insert into public.customers (id, business_id, first_name, email) values
  ('0e500000-0000-0000-0000-0000000f0001', '0e500000-0000-0000-0000-0000000000a1', 'KeepG', 'keepg@mergekeep.test'),
  ('0e500000-0000-0000-0000-0000000f0002', '0e500000-0000-0000-0000-0000000000a1', 'DropG', 'dropg@mergekeep.test');
select pg_temp.merge('0e500000-0000-0000-0000-0000000f0001', '0e500000-0000-0000-0000-0000000f0002');
update public.customers set do_not_email = true where id = '0e500000-0000-0000-0000-0000000f0002';
select pg_temp.check((select do_not_email from public.customers where id = '0e500000-0000-0000-0000-0000000f0001')
                     and exists (select 1 from public.audit_logs where business_id = '0e500000-0000-0000-0000-0000000000a1'
                                   and action = 'customer.merged_flag_carried' and entity_id = '0e500000-0000-0000-0000-0000000f0001'),
                     'a flag set on a merged-away record with its old id is carried to the kept customer, audited');
-- 12. a chain D -> M -> K (CodeAnt P2 on #728): M already has do-not-text and K's was cleared since; a flag set straight on
--     D reaches K, the customer at the end of the chain, not only M
insert into public.customers (id, business_id, first_name, phone) values
  ('0e500000-0000-0000-0000-0000000f0011', '0e500000-0000-0000-0000-0000000000a1', 'KeepH', '+15555550891'),
  ('0e500000-0000-0000-0000-0000000f0012', '0e500000-0000-0000-0000-0000000000a1', 'MidH', '+15555550892'),
  ('0e500000-0000-0000-0000-0000000f0013', '0e500000-0000-0000-0000-0000000000a1', 'DropH', '+15555550893');
select pg_temp.merge('0e500000-0000-0000-0000-0000000f0012', '0e500000-0000-0000-0000-0000000f0013');
update public.customers set do_not_sms = true where id = '0e500000-0000-0000-0000-0000000f0012';
select pg_temp.merge('0e500000-0000-0000-0000-0000000f0011', '0e500000-0000-0000-0000-0000000f0012');
update public.customers set do_not_sms = false where id = '0e500000-0000-0000-0000-0000000f0011';
update public.customers set do_not_sms = true where id = '0e500000-0000-0000-0000-0000000f0013';
select pg_temp.check((select do_not_sms from public.customers where id = '0e500000-0000-0000-0000-0000000f0011')
                     and exists (select 1 from public.audit_logs where action = 'customer.merged_flag_carried' and entity_id = '0e500000-0000-0000-0000-0000000f0011'
                                   and new_data ->> 'from' = '0e500000-0000-0000-0000-0000000f0013'),
                     'a flag set on D in a chain D -> M -> K, with M already flagged and K cleared, reaches K (audited)');
-- 12b. the flag is already set on the merged-away record (CodeAnt on #728; NN-8): D had do-not-call when it was merged
--      into K, K's was cleared since, and a writer holding D's old id sets it again (no change on D): it still reaches K
insert into public.customers (id, business_id, first_name, phone, do_not_call) values
  ('0e500000-0000-0000-0000-0000000f0021', '0e500000-0000-0000-0000-0000000000a1', 'KeepJ', '+15555550894', false),
  ('0e500000-0000-0000-0000-0000000f0022', '0e500000-0000-0000-0000-0000000000a1', 'DropJ', '+15555550895', true);
select pg_temp.merge('0e500000-0000-0000-0000-0000000f0021', '0e500000-0000-0000-0000-0000000f0022');
update public.customers set do_not_call = false where id = '0e500000-0000-0000-0000-0000000f0021';
update public.customers set do_not_call = true where id = '0e500000-0000-0000-0000-0000000f0022';
select pg_temp.check((select do_not_call from public.customers where id = '0e500000-0000-0000-0000-0000000f0021')
                     and exists (select 1 from public.audit_logs where action = 'customer.merged_flag_carried' and entity_id = '0e500000-0000-0000-0000-0000000f0021'
                                   and new_data ->> 'from' = '0e500000-0000-0000-0000-0000000f0022'),
                     'a flag set again on a merged-away record that already had it reaches the kept customer whose flag was cleared (audited)');
-- 12c. a START after the merge is kept (option B; the reviewer's case on #728, NN-8): D had do-not-text when it was
--      merged into K, the customer texts START (K can be texted again), then a member's write on D that names only
--      do_not_email must not set K's do-not-text again. A flag D gets newly (false to true) still reaches K
create function pg_temp.member_sql(p_sql text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '0e500000-0000-0000-0000-0000000000e1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  execute p_sql;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;
create function pg_temp.try_member_sql(p_sql text) returns text language plpgsql as $$
begin
  perform pg_temp.member_sql(p_sql);
  return 'ok';
exception when others then
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return sqlerrm;
end $$;
insert into public.customers (id, business_id, first_name, phone, do_not_sms) values
  ('0e500000-0000-0000-0000-0000000f0031', '0e500000-0000-0000-0000-0000000000a1', 'KeepS', '+15555550896', false),
  ('0e500000-0000-0000-0000-0000000f0032', '0e500000-0000-0000-0000-0000000000a1', 'DropS', '+15555550897', true);
select pg_temp.merge('0e500000-0000-0000-0000-0000000f0031', '0e500000-0000-0000-0000-0000000f0032');
select set_config('request.jwt.claims', '', true);
select public.zella_record_consent('0e500000-0000-0000-0000-0000000000a1', 'sms', 'opted_in', 'inbound_sms_keyword', null, '+15555550896', null, 'transactional', 'START', '{}'::jsonb);
select pg_temp.check(pg_temp.can('0e500000-0000-0000-0000-0000000f0031', 'sms'), 'a START after the merge makes the kept customer textable again');
select pg_temp.member_sql($s$update public.customers set do_not_email = false where id = '0e500000-0000-0000-0000-0000000f0032'$s$);
select pg_temp.check(pg_temp.can('0e500000-0000-0000-0000-0000000f0031', 'sms')
                     and not (select do_not_sms from public.customers where id = '0e500000-0000-0000-0000-0000000f0031'),
                     'a member''s write naming only another flag on the merged-away record doesn''t undo a START recorded after the merge');
select pg_temp.member_sql($s$update public.customers set do_not_call = true where id = '0e500000-0000-0000-0000-0000000f0032'$s$);
select pg_temp.check((select do_not_call and not do_not_sms from public.customers where id = '0e500000-0000-0000-0000-0000000f0031'),
                     'a flag newly set on the merged-away record (false to true) reaches the kept customer, and only that flag');
-- 12f. a deliberate re-assert after the START (the tenant reviewer's case C on #728; NN-8): a member sets do_not_sms to
--      true again on D, which already had it. It reaches K, with an audit record
select pg_temp.member_sql($s$update public.customers set do_not_sms = true where id = '0e500000-0000-0000-0000-0000000f0032'$s$);
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-0000000f0031', 'sms')
                     and (select do_not_sms from public.customers where id = '0e500000-0000-0000-0000-0000000f0031')
                     and exists (select 1 from public.audit_logs where action = 'customer.merged_flag_carried' and entity_id = '0e500000-0000-0000-0000-0000000f0031'
                                   and new_data ->> 'from' = '0e500000-0000-0000-0000-0000000f0032' and (new_data ->> 'do_not_sms')::boolean),
                     'do-not-text set again on a merged-away record that already had it reaches the kept customer after a START, audited');
-- 12d. staff cleared it on K: they recorded the customer's opt-in (zella_record_consent, source staff) and cleared
--      do-not-text (zella_set_contact_preferences). A write on D that clears a different flag is refused
--      (CUSTOMER_MERGED) and changes nothing; one that names another flag without clearing it leaves K's do-not-text clear
insert into public.customers (id, business_id, first_name, phone, do_not_sms) values
  ('0e500000-0000-0000-0000-0000000f0041', '0e500000-0000-0000-0000-0000000000a1', 'KeepT', '+15555550898', false),
  ('0e500000-0000-0000-0000-0000000f0042', '0e500000-0000-0000-0000-0000000000a1', 'DropT', '+15555550899', true);
update public.customers set do_not_email = true where id = '0e500000-0000-0000-0000-0000000f0042';
select pg_temp.merge('0e500000-0000-0000-0000-0000000f0041', '0e500000-0000-0000-0000-0000000f0042');
select pg_temp.member_sql($s$select public.zella_record_consent('0e500000-0000-0000-0000-0000000000a1', 'sms', 'opted_in', 'staff', '0e500000-0000-0000-0000-0000000f0041', null, null, 'transactional', null, '{}'::jsonb)$s$);
select pg_temp.member_sql($s$select public.zella_set_contact_preferences('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-0000000f0041', null, false, null, null)$s$);
select pg_temp.check(not (select do_not_sms from public.customers where id = '0e500000-0000-0000-0000-0000000f0041'), 'staff recorded an opt-in on the kept customer and cleared its do-not-text');
create temp table snap_12d as select c.id, md5(c::text) h from public.customers c where id in ('0e500000-0000-0000-0000-0000000f0041', '0e500000-0000-0000-0000-0000000f0042') order by id;
select pg_temp.check(pg_temp.try_member_sql($s$update public.customers set do_not_email = false where id = '0e500000-0000-0000-0000-0000000f0042'$s$) = 'CUSTOMER_MERGED'
                     and (select array_agg(h order by id) from snap_12d) = (select array_agg(md5(c::text) order by id) from public.customers c where id in ('0e500000-0000-0000-0000-0000000f0041', '0e500000-0000-0000-0000-0000000f0042')),
                     'clearing a flag on the merged-away record is refused (CUSTOMER_MERGED) and changes nothing on either record');
select pg_temp.member_sql($s$update public.customers set do_not_call = false where id = '0e500000-0000-0000-0000-0000000f0042'$s$);
select pg_temp.check(not (select do_not_sms from public.customers where id = '0e500000-0000-0000-0000-0000000f0041')
                     and pg_temp.can('0e500000-0000-0000-0000-0000000f0041', 'sms'),
                     'a write on the merged-away record naming only another flag, unchanged, doesn''t set the kept customer''s do-not-text again after staff cleared it');
select pg_temp.check(pg_temp.try_member_sql($s$update public.customers set do_not_sms = false, do_not_email = false where id = '0e500000-0000-0000-0000-0000000f0042'$s$) = 'CUSTOMER_MERGED'
                     and (select do_not_sms and do_not_email from public.customers where id = '0e500000-0000-0000-0000-0000000f0042'),
                     'clearing several flags on the merged-away record at once is refused too; they stay set');
-- 12e. never across businesses (TEN-3, NN-8): K's do-not-text was cleared, and a customer of another business with K's
--      number texts START there. Do-not-text set again on D reaches K only; the other business's customer is untouched
insert into public.customers (id, business_id, first_name, phone, do_not_sms) values
  ('0e500000-0000-0000-0000-0000000f0051', '0e500000-0000-0000-0000-0000000000a1', 'KeepU', '+15555550881', false),
  ('0e500000-0000-0000-0000-0000000f0052', '0e500000-0000-0000-0000-0000000000a1', 'DropU', '+15555550882', true),
  ('0e500000-0000-0000-0000-0000000f0053', '0e500000-0000-0000-0000-0000000000a2', 'OtherU', '+15555550881', true);
select pg_temp.merge('0e500000-0000-0000-0000-0000000f0051', '0e500000-0000-0000-0000-0000000f0052');
update public.customers set do_not_sms = false where id = '0e500000-0000-0000-0000-0000000f0051';
select set_config('request.jwt.claims', '', true);
select public.zella_record_consent('0e500000-0000-0000-0000-0000000000a2', 'sms', 'opted_in', 'inbound_sms_keyword', null, '+15555550881', null, 'transactional', 'START', '{}'::jsonb);
select pg_temp.member_sql($s$update public.customers set do_not_sms = true where id = '0e500000-0000-0000-0000-0000000f0052'$s$);
select pg_temp.check((select do_not_sms from public.customers where id = '0e500000-0000-0000-0000-0000000f0051')
                     and not (select do_not_sms from public.customers where id = '0e500000-0000-0000-0000-0000000f0053')
                     and not exists (select 1 from public.audit_logs where business_id = '0e500000-0000-0000-0000-0000000000a2' and action = 'customer.merged_flag_carried'),
                     'a flag set again on the merged-away record reaches the kept customer in its business only; another business''s customer on that number is untouched');
-- 12g. no exemption for an opt-in of another purpose (the tenant reviewer's case G on #728): a marketing opt-in recorded
--      on K after the merge, K's do-not-text cleared, and do-not-text set again on D: it reaches K, so service texts
--      stop too. Do-not-contact set again on D reaches K the same way
insert into public.customers (id, business_id, first_name, phone, do_not_sms, do_not_contact) values
  ('0e500000-0000-0000-0000-0000000f0061', '0e500000-0000-0000-0000-0000000000a1', 'KeepV', '+15555550883', false, false),
  ('0e500000-0000-0000-0000-0000000f0062', '0e500000-0000-0000-0000-0000000000a1', 'DropV', '+15555550884', true, true);
select pg_temp.merge('0e500000-0000-0000-0000-0000000f0061', '0e500000-0000-0000-0000-0000000f0062');
select pg_temp.member_sql($s$select public.zella_record_consent('0e500000-0000-0000-0000-0000000000a1', 'sms', 'opted_in', 'staff', '0e500000-0000-0000-0000-0000000f0061', null, null, 'marketing', null, '{}'::jsonb)$s$);
update public.customers set do_not_sms = false, do_not_contact = false where id = '0e500000-0000-0000-0000-0000000f0061';
select pg_temp.member_sql($s$update public.customers set do_not_sms = true where id = '0e500000-0000-0000-0000-0000000f0062'$s$);
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-0000000f0061', 'sms')
                     and (select do_not_sms and not do_not_contact from public.customers where id = '0e500000-0000-0000-0000-0000000f0061'),
                     'a marketing opt-in on the kept customer doesn''t stop do-not-text set again on the merged-away record from reaching it (service texts stop)');
select pg_temp.member_sql($s$update public.customers set do_not_contact = true where id = '0e500000-0000-0000-0000-0000000f0062'$s$);
select pg_temp.check((select do_not_contact from public.customers where id = '0e500000-0000-0000-0000-0000000f0061'),
                     'do-not-contact set again on the merged-away record reaches the kept customer');
-- 12h. zella_record_consent given the merged-away record's id: an opt-out and an opt-in both land on K (its row and its
--      flag), never refused, and D is unchanged
insert into public.customers (id, business_id, first_name, phone, do_not_sms) values
  ('0e500000-0000-0000-0000-0000000f0071', '0e500000-0000-0000-0000-0000000000a1', 'KeepW', '+15555550885', false),
  ('0e500000-0000-0000-0000-0000000f0072', '0e500000-0000-0000-0000-0000000000a1', 'DropW', '+15555550886', true);
select pg_temp.merge('0e500000-0000-0000-0000-0000000f0071', '0e500000-0000-0000-0000-0000000f0072');
select set_config('request.jwt.claims', '', true);
select public.zella_record_consent('0e500000-0000-0000-0000-0000000000a1', 'sms', 'opted_in', 'inbound_sms_keyword', '0e500000-0000-0000-0000-0000000f0072', null, null, 'transactional', 'START', '{}'::jsonb);
select pg_temp.check(pg_temp.can('0e500000-0000-0000-0000-0000000f0071', 'sms')
                     and (select do_not_sms from public.customers where id = '0e500000-0000-0000-0000-0000000f0072')
                     and exists (select 1 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-0000000f0071' and status = 'opted_in' and keyword = 'START'),
                     'an opt-in recorded with the merged-away record''s id lands on the kept customer and clears its flag; the merged-away record is unchanged, nothing refused');
select public.zella_record_consent('0e500000-0000-0000-0000-0000000000a1', 'email', 'opted_out', 'inbound_sms_keyword', '0e500000-0000-0000-0000-0000000f0072', null, null, 'transactional', 'STOP', '{}'::jsonb);
select pg_temp.check((select do_not_email from public.customers where id = '0e500000-0000-0000-0000-0000000f0071')
                     and exists (select 1 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-0000000f0071' and channel = 'email' and status = 'opted_out'),
                     'an opt-out recorded with the merged-away record''s id lands on the kept customer, row and flag');
-- 12i. an unsubscribe link sent to the merged-away record, clicked twice after the merge (CodeAnt on #728; DB-8, NN-8):
--      the link is still checked as it was issued, the opt-out lands on K, and the second click writes nothing more.
--      A link that was never issued writes nothing
insert into public.customers (id, business_id, first_name, email) values
  ('0e500000-0000-0000-0000-0000000f0081', '0e500000-0000-0000-0000-0000000000a1', 'KeepX', 'keepx@mergekeep.test'),
  ('0e500000-0000-0000-0000-0000000f0082', '0e500000-0000-0000-0000-0000000000a1', 'DropX', 'dropx@mergekeep.test');
create temp table unsub_12i as select public.zella_unsubscribe_token('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-0000000f0082') tok;
select pg_temp.merge('0e500000-0000-0000-0000-0000000f0081', '0e500000-0000-0000-0000-0000000f0082');
select set_config('request.jwt.claims', '', true);
create temp table clicks_12i (n integer, r jsonb);
insert into clicks_12i select 1, public.zella_unsubscribe_email(tok) from unsub_12i;
insert into clicks_12i select 2, public.zella_unsubscribe_email(tok) from unsub_12i;
select pg_temp.check((select bool_and((r ->> 'ok')::boolean) and count(*) = 2 from clicks_12i)
                     and (select count(*) from public.contact_consents where business_id = '0e500000-0000-0000-0000-0000000000a1' and source = 'email_link'
                            and customer_id in ('0e500000-0000-0000-0000-0000000f0081', '0e500000-0000-0000-0000-0000000f0082')) = 1
                     and exists (select 1 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-0000000f0081' and source = 'email_link'
                                   and channel = 'email' and purpose = 'marketing' and status = 'opted_out'),
                     'the merged-away record''s unsubscribe link clicked twice after the merge writes one opt-out, on the kept customer');
insert into clicks_12i select 3, public.zella_unsubscribe_email(md5('not a link this business issued'));
select pg_temp.check(not (select (r ->> 'ok')::boolean from clicks_12i where n = 3)
                     and (select count(*) from public.contact_consents where business_id = '0e500000-0000-0000-0000-0000000000a1' and source = 'email_link'
                            and customer_id in ('0e500000-0000-0000-0000-0000000f0081', '0e500000-0000-0000-0000-0000000f0082')) = 1,
                     'a link that was never issued is refused and writes nothing');
-- 13. a record already merged away can't be merged again: a stable code the app translates for staff (DB-12),
--     nothing changed; an archived kept record is still refused (KEEP_ARCHIVED)
create function pg_temp.try_merge(p_keep uuid, p_drop uuid) returns text language plpgsql as $$
begin
  perform pg_temp.merge(p_keep, p_drop);
  return 'merged';
exception when others then
  execute 'reset role';
  return sqlerrm;
end $$;
create temp table remerge_snap as select c.id, md5(c::text) h from public.customers c where id in ('0e500000-0000-0000-0000-000000000101', '0e500000-0000-0000-0000-000000000102') order by id;
select pg_temp.check(pg_temp.try_merge('0e500000-0000-0000-0000-000000000101', '0e500000-0000-0000-0000-000000000102') = 'MERGE_ALREADY_MERGED'
                     and pg_temp.try_merge('0e500000-0000-0000-0000-000000000201', '0e500000-0000-0000-0000-000000000102') = 'MERGE_ALREADY_MERGED'
                     and (select array_agg(h order by id) from remerge_snap) = (select array_agg(md5(c::text) order by id) from public.customers c where id in ('0e500000-0000-0000-0000-000000000101', '0e500000-0000-0000-0000-000000000102')),
                     'merging a record already merged away is refused with the stable code MERGE_ALREADY_MERGED (into its kept customer or another), nothing changed');
select pg_temp.check(pg_temp.try_merge('0e500000-0000-0000-0000-000000000102', '0e500000-0000-0000-0000-000000000201') = 'KEEP_ARCHIVED',
                     'an archived kept record is still refused (KEEP_ARCHIVED)');
-- 12 to 15. the carried opt-out is dated at the merge, and an opt-in the merge brings in that is dated after the merge
--    never counts (CodeAnt P2 on #728, owner ruling, option B): a START recorded after the merge wins; the future opt-in's
--    time passes and the customer stays opted out; an opt-in moved by the merge and dated before it counts as usual; the
--    kept record's own future-dated opt-in never undoes the dropped record's opt-out either
insert into public.customers (id, business_id, first_name, phone) values
  ('0e500000-0000-0000-0000-000000000c01', '0e500000-0000-0000-0000-0000000000a1', 'K12', '+15555550831'),
  ('0e500000-0000-0000-0000-000000000c02', '0e500000-0000-0000-0000-0000000000a1', 'D12', '+15555550832'),
  ('0e500000-0000-0000-0000-000000000d01', '0e500000-0000-0000-0000-0000000000a1', 'K13', '+15555550833'),
  ('0e500000-0000-0000-0000-000000000d02', '0e500000-0000-0000-0000-0000000000a1', 'D13', '+15555550834'),
  ('0e500000-0000-0000-0000-000000000e01', '0e500000-0000-0000-0000-0000000000a1', 'K14', '+15555550835'),
  ('0e500000-0000-0000-0000-000000000e02', '0e500000-0000-0000-0000-0000000000a1', 'D14', '+15555550836'),
  ('0e500000-0000-0000-0000-000000000f71', '0e500000-0000-0000-0000-0000000000a1', 'K15', '+15555550837'),
  ('0e500000-0000-0000-0000-000000000f72', '0e500000-0000-0000-0000-0000000000a1', 'D15', '+15555550838');
select pg_temp.consent('0e500000-0000-0000-0000-000000000c02', 'sms', 'opted_out', now() - interval '2 days'),
       pg_temp.consent('0e500000-0000-0000-0000-000000000c02', 'sms', 'opted_in', now() + interval '30 days');
select pg_temp.merge('0e500000-0000-0000-0000-000000000c01', '0e500000-0000-0000-0000-000000000c02');
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000c01', 'sms'), 'right after the merge the kept customer reads opted out');
insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, keyword, recorded_at)
values ('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000000c01', 'sms', 'transactional', 'opted_in', 'inbound_sms_keyword', 'START', clock_timestamp());
select pg_temp.check(pg_temp.can('0e500000-0000-0000-0000-000000000c01', 'sms'),
                     'a START recorded after the merge wins under the normal rules, though the dropped record had a future-dated opt-in');
select pg_temp.consent('0e500000-0000-0000-0000-000000000d02', 'sms', 'opted_out', now() - interval '2 days'),
       pg_temp.consent('0e500000-0000-0000-0000-000000000d02', 'sms', 'opted_in', now() + interval '30 days');
select pg_temp.merge('0e500000-0000-0000-0000-000000000d01', '0e500000-0000-0000-0000-000000000d02');
update public.contact_consents set recorded_at = clock_timestamp() where customer_id = '0e500000-0000-0000-0000-000000000d01' and status = 'opted_in';
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000d01', 'sms')
                     and exists (select 1 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-000000000d01' and status = 'opted_in'
                                   and evidence ? 'merged_at' and evidence ->> 'merged_from' = '0e500000-0000-0000-0000-000000000d02'),
                     'the dropped record''s future-dated opt-in, moved and marked with the merge time, never counts once its time has passed');
select pg_temp.consent('0e500000-0000-0000-0000-000000000e02', 'sms', 'opted_in', now() - interval '1 day');
select pg_temp.merge('0e500000-0000-0000-0000-000000000e01', '0e500000-0000-0000-0000-000000000e02');
select pg_temp.check(pg_temp.can('0e500000-0000-0000-0000-000000000e01', 'sms')
                     and exists (select 1 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-000000000e01' and status = 'opted_in'
                                   and evidence ? 'merged_at' and recorded_at < (evidence ->> 'merged_at')::timestamptz),
                     'an opt-in moved by the merge and dated before it counts as usual');
select pg_temp.consent('0e500000-0000-0000-0000-000000000f72', 'sms', 'opted_out', now() - interval '2 days'),
       pg_temp.consent('0e500000-0000-0000-0000-000000000f71', 'sms', 'opted_in', now() + interval '30 days');
select pg_temp.merge('0e500000-0000-0000-0000-000000000f71', '0e500000-0000-0000-0000-000000000f72');
update public.contact_consents set recorded_at = clock_timestamp() where customer_id = '0e500000-0000-0000-0000-000000000f71' and status = 'opted_in';
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000000f71', 'sms'),
                     'the kept record''s own future-dated opt-in never undoes the dropped record''s opt-out, also once its time has passed');
-- 16. the merge's consent changes are audited (DB-13; tenant review on #728): the customer.merged record lists the ids of
--     the consent rows it gave a merge time (every row moved from the dropped record, the kept record's own future
--     opt-in, and a number- or address-only one) and of the opt-out it carried (the kept record opted in after the
--     dropped one opted out), and no phone, email or other personal data (PRV-7)
insert into public.customers (id, business_id, first_name, phone, email) values
  ('0e500000-0000-0000-0000-000000001601', '0e500000-0000-0000-0000-0000000000a1', 'K16', '+15555550841', null),
  ('0e500000-0000-0000-0000-000000001602', '0e500000-0000-0000-0000-0000000000a1', 'D16', '+15555550842', 'd16@mergekeep.test');
insert into public.contact_consents (id, business_id, customer_id, phone_digits, email_lower, channel, purpose, status, source, recorded_at) values
  ('0e500000-0000-0000-0000-00000000c161', '0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000001602', null, null, 'sms', 'transactional', 'opted_out', 'staff', now() - interval '2 days'),
  ('0e500000-0000-0000-0000-00000000c162', '0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000001602', null, null, 'sms', 'transactional', 'opted_in', 'staff', now() + interval '30 days'),
  ('0e500000-0000-0000-0000-00000000c163', '0e500000-0000-0000-0000-0000000000a1', null, null, 'd16@mergekeep.test', 'email', 'transactional', 'opted_in', 'staff', now() + interval '30 days'),
  ('0e500000-0000-0000-0000-00000000c164', '0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000001601', null, null, 'call', 'transactional', 'opted_in', 'staff', now() + interval '30 days'),
  ('0e500000-0000-0000-0000-00000000c165', '0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000001601', null, null, 'sms', 'transactional', 'opted_in', 'staff', now() - interval '1 day');
select pg_temp.merge('0e500000-0000-0000-0000-000000001601', '0e500000-0000-0000-0000-000000001602');
create temp table a16 as select a.new_data from public.audit_logs a
 where a.action = 'customer.merged' and a.entity_id = '0e500000-0000-0000-0000-000000001601' and a.new_data ? 'merged_from';
select pg_temp.check((select count(*) = 1 from a16)
                     and (select new_data -> 'consent_moved_marked' = '["0e500000-0000-0000-0000-00000000c161", "0e500000-0000-0000-0000-00000000c162"]'::jsonb
                             and new_data -> 'consent_kept_marked' = '["0e500000-0000-0000-0000-00000000c164"]'::jsonb
                             and new_data -> 'consent_detail_marked' = '["0e500000-0000-0000-0000-00000000c163"]'::jsonb
                             and new_data -> 'consent_carried' = (select coalesce(jsonb_agg(c.id order by c.id), '[]'::jsonb) from public.contact_consents c
                                                                   where c.customer_id = '0e500000-0000-0000-0000-000000001601' and c.evidence ? 'carried_by_merge')
                             and jsonb_array_length(new_data -> 'consent_carried') = 1
                        from a16),
                     'the merge''s audit record lists the consent rows it marked (moved, the kept record''s own, number or address only) and the opt-out it carried, by id');
select pg_temp.check((select new_data::text !~ '(5555550841|5555550842|d16@mergekeep|15555550841|15555550842)' from a16),
                     'and holds no phone number or email address');
-- 17. a callback to a caller's number, claimed on contact window's zella_claim_callbacks with the tie file's edit (the
--     messaging safety base, ruling on #728; backend review on #728): the dropped record stopped calls on that number
--     and had a future-dated call opt-in on it; the merge moved and marked it. Once its time has passed it still never
--     counts: the callback is cancelled, not dialed
insert into public.customers (id, business_id, first_name, phone) values
  ('0e500000-0000-0000-0000-000000001701', '0e500000-0000-0000-0000-0000000000a1', 'K17', null),
  ('0e500000-0000-0000-0000-000000001702', '0e500000-0000-0000-0000-0000000000a1', 'D17', '+15555550851');
insert into public.contact_consents (business_id, customer_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000001702', public.zella_digits('+15555550851'), 'call', 'transactional', 'opted_out', 'staff', now() - interval '2 days'),
  ('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000001702', public.zella_digits('+15555550851'), 'call', 'transactional', 'opted_in', 'staff', now() + interval '30 days');
select pg_temp.merge('0e500000-0000-0000-0000-000000001701', '0e500000-0000-0000-0000-000000001702');
update public.contact_consents set recorded_at = clock_timestamp()
 where customer_id = '0e500000-0000-0000-0000-000000001701' and channel = 'call' and status = 'opted_in';
insert into public.callbacks (id, business_id, customer_id, reason, priority, status, contact_number, due_at, auto_call) values
  ('0e500000-0000-0000-0000-000000001703', '0e500000-0000-0000-0000-0000000000a1', null, 'other', 'normal', 'scheduled', '+15555550851', now() - interval '1 minute', true);
update public.callbacks set due_at = now() - interval '1 minute' where id = '0e500000-0000-0000-0000-000000001703';
create temp table got17 as select public.zella_claim_callbacks(50) as v;
select pg_temp.check((select status = 'cancelled' and outcome = 'do_not_contact' from public.callbacks where id = '0e500000-0000-0000-0000-000000001703')
                     and not exists (select 1 from got17, jsonb_array_elements(got17.v) x where x ->> 'callback_id' = '0e500000-0000-0000-0000-000000001703'),
                     'a callback to the number is not claimable once a future-dated call opt-in the merge brought in has had its time: cancelled as do-not-contact');
-- 18. a third customer of the same business shares the dropped record's phone and holds a future-dated opt-in on it
--     (CodeAnt P1 on #728): the kept customer reads that number's rows too, so the merge marks it as well (fail-safe:
--     that customer's own future opt-in is then ignored too, NN-8), and audits it as consent_shared_marked. Once its
--     time has come the kept customer stays opted out. A row on the same digits in another business is never touched
insert into public.customers (id, business_id, first_name, phone) values
  ('0e500000-0000-0000-0000-000000001801', '0e500000-0000-0000-0000-0000000000a1', 'K18', null),
  ('0e500000-0000-0000-0000-000000001802', '0e500000-0000-0000-0000-0000000000a1', 'D18', '+15555550853'),
  ('0e500000-0000-0000-0000-000000001803', '0e500000-0000-0000-0000-0000000000a1', 'T18', '+15555550853'),
  ('0e500000-0000-0000-0000-000000001804', '0e500000-0000-0000-0000-0000000000a2', 'X18', '+15555550853');
insert into public.contact_consents (id, business_id, customer_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0e500000-0000-0000-0000-00000000c181', '0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000001802', public.zella_digits('+15555550853'), 'sms', 'transactional', 'opted_out', 'staff', now() - interval '2 days'),
  ('0e500000-0000-0000-0000-00000000c182', '0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000001803', public.zella_digits('+15555550853'), 'sms', 'transactional', 'opted_in', 'staff', now() + interval '30 days'),
  ('0e500000-0000-0000-0000-00000000c183', '0e500000-0000-0000-0000-0000000000a2', '0e500000-0000-0000-0000-000000001804', public.zella_digits('+15555550853'), 'sms', 'transactional', 'opted_in', 'staff', now() + interval '30 days');
select pg_temp.merge('0e500000-0000-0000-0000-000000001801', '0e500000-0000-0000-0000-000000001802');
update public.contact_consents set recorded_at = clock_timestamp() where id = '0e500000-0000-0000-0000-00000000c182';
select pg_temp.check(not pg_temp.can('0e500000-0000-0000-0000-000000001801', 'sms')
                     and (select evidence ? 'merged_at' from public.contact_consents where id = '0e500000-0000-0000-0000-00000000c182'),
                     'a third customer''s future-dated opt-in on the shared phone is marked by the merge: once its time comes the kept customer stays opted out');
select pg_temp.check((select a.new_data -> 'consent_shared_marked' = '["0e500000-0000-0000-0000-00000000c182"]'::jsonb from public.audit_logs a
                       where a.action = 'customer.merged' and a.entity_id = '0e500000-0000-0000-0000-000000001801' and a.new_data ? 'merged_from'),
                     'the merge''s audit lists the third customer''s marked row as consent_shared_marked, by id');
select pg_temp.check((select not (evidence ? 'merged_at') and recorded_at > now() + interval '29 days' from public.contact_consents where id = '0e500000-0000-0000-0000-00000000c183'),
                     'a row on the same digits in another business is never touched');
-- 19. reserved evidence keys (the tenant specialist's probe on #728; NN-8, SEC-13, TEN-3): merged_at, merge_of,
--     carried_by_merge, received_at and redirected_from_merged are written only by the merge and the consent write
--     guard. A STAFF member who records an opt-out with evidence {"merged_at": "x"} (and the other reserved keys) gets
--     them stripped; any other evidence is kept. Before, every later consent insert for that customer failed in the
--     guard's cast, the server STOP included, so the opt-out was lost (0 rows, do_not_sms false)
insert into auth.users (id, email, email_confirmed_at) values ('0e500000-0000-0000-0000-0000000000e2', 'staff@mergekeep.test', now());
insert into public.profiles (id) values ('0e500000-0000-0000-0000-0000000000e2') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values
  ('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-0000000000e2', 'staff', 'active');
create function pg_temp.member_consent(p_user uuid, p_cust uuid, p_status text, p_evidence jsonb) returns uuid language plpgsql as $$
declare v uuid;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  v := public.zella_record_consent('0e500000-0000-0000-0000-0000000000a1', 'sms', p_status, 'staff', p_cust, null, null, 'transactional', null, p_evidence);
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return v;
end $$;
insert into public.customers (id, business_id, first_name, phone) values
  ('0e500000-0000-0000-0000-000000001901', '0e500000-0000-0000-0000-0000000000a1', 'C19', '+15555550861'),
  ('0e500000-0000-0000-0000-000000002101', '0e500000-0000-0000-0000-0000000000a1', 'C21', '+15555550863'),
  ('0e500000-0000-0000-0000-000000002201', '0e500000-0000-0000-0000-0000000000a1', 'K22', '+15555550864'),
  ('0e500000-0000-0000-0000-000000002202', '0e500000-0000-0000-0000-0000000000a1', 'D22', '+15555550865');
create temp table planted19 as select pg_temp.member_consent('0e500000-0000-0000-0000-0000000000e2', '0e500000-0000-0000-0000-000000001901', 'opted_out',
  '{"merged_at": "x", "merge_of": "x", "carried_by_merge": true, "received_at": "x", "redirected_from_merged": "x", "note": "kept"}'::jsonb) as id;
select pg_temp.check((select not (evidence ?| array['merged_at', 'merge_of', 'carried_by_merge', 'received_at', 'redirected_from_merged']) and evidence ->> 'note' = 'kept'
                        from public.contact_consents where id = (select id from planted19)),
                     'a member''s reserved evidence keys (merged_at, merge_of, carried_by_merge, received_at, redirected_from_merged) are stripped on insert; other evidence is kept');
select public.zella_handle_inbound_sms_keyword('0e500000-0000-0000-0000-0000000000a1', '+15555550861', 'STOP');
select pg_temp.check((select count(*) = 2 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-000000001901' and source = 'inbound_sms_keyword' and status = 'opted_out')
                     and (select do_not_sms from public.customers where id = '0e500000-0000-0000-0000-000000001901'),
                     'after a member planted merged_at "x", the server STOP still records both opt-outs and sets do_not_sms (NN-8)');
-- a value already stored (from before this file, or a bad server write): written as the merge writes, the one path
-- the customer key trigger lets through (ruling on #728, option A), so these cases still prove the readers are safe
create function pg_temp.stored(p_cust uuid, p_sql text) returns void language plpgsql as $$
begin
  perform set_config('zella.customer_merge', p_cust::text, true);
  execute p_sql;
  perform set_config('zella.customer_merge', '', true);
end $$;
-- 20. a bad merge time already stored (a row from before this file, or written around the guard) never breaks a write
--     or a read: every reader and the guard parse it with zella_evidence_time, which gives NULL for anything that is not
--     an ISO time with its offset, and never throws. That row then counts as an ordinary row
update public.contact_consents set evidence = coalesce(evidence, '{}'::jsonb) || '{"merged_at": "x", "carried_by_merge": "x"}'::jsonb
 where id = (select id from planted19);
select pg_temp.stored('0e500000-0000-0000-0000-000000001901', $q$update public.customers set metadata = coalesce(metadata, '{}'::jsonb) || '{"merged_at": "not a time"}'::jsonb where id = '0e500000-0000-0000-0000-000000001901'$q$);
select pg_temp.check(public.zella_consent_latest('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000001901', public.zella_digits('+15555550861'), null, 'sms', 'transactional') = 'opted_out'
                     and not pg_temp.can('0e500000-0000-0000-0000-000000001901', 'sms'),
                     'consent reads (zella_consent_latest, zella_can_contact) with a bad stored merged_at do not error and still read the opt-out');
select public.zella_handle_inbound_sms_keyword('0e500000-0000-0000-0000-0000000000a1', '+15555550861', 'STOP');
select pg_temp.check((select count(*) = 4 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-000000001901' and source = 'inbound_sms_keyword' and status = 'opted_out'),
                     'a STOP for a customer with a bad stored merged_at (on a consent row and on the customer) still records');
select pg_temp.check(public.zella_evidence_time('{"merged_at": "2026-12-06T12:00:00.5+00:00"}', 'merged_at') = '2026-12-06 12:00:00.5+00'
                     and public.zella_evidence_time('{"merged_at": "2026-12-06T12:00:00Z"}', 'merged_at') = '2026-12-06 12:00:00+00'
                     and public.zella_evidence_time('{"merged_at": "x"}', 'merged_at') is null
                     and public.zella_evidence_time('{"merged_at": "2026-13-45T99:00:00+00:00"}', 'merged_at') is null
                     and public.zella_evidence_time('{"merged_at": "2026-12-06 12:00:00"}', 'merged_at') is null
                     and public.zella_evidence_time('{"merged_at": "infinity"}', 'merged_at') is null
                     and public.zella_evidence_time('{"merged_at": 5}', 'merged_at') is null
                     and public.zella_evidence_time('"x"', 'merged_at') is null
                     and public.zella_evidence_time(null, 'merged_at') is null,
                     'zella_evidence_time reads an ISO time with its offset and gives NULL, never an error, for anything else');
-- 21. a member plants a real-looking merge time on an opt-in: stripped, so it can't make the opt-in count as one a
--     merge brought in (which the rule never counts) and so suppress it
insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, recorded_at)
values ('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000002101', 'sms', 'transactional', 'opted_out', 'staff', now() - interval '2 days');
create temp table planted21 as select pg_temp.member_consent('0e500000-0000-0000-0000-0000000000e1', '0e500000-0000-0000-0000-000000002101', 'opted_in',
  jsonb_build_object('merged_at', now() - interval '1 hour', 'merge_of', '0e500000-0000-0000-0000-000000002101')) as id;
select pg_temp.check((select not (evidence ? 'merged_at') and not (evidence ? 'merge_of') from public.contact_consents where id = (select id from planted21))
                     and pg_temp.can('0e500000-0000-0000-0000-000000002101', 'sms'),
                     'a real-looking merged_at a member plants on an opt-in is stripped: the opt-in counts (it can''t be suppressed)');
-- 22. the merge's own carried opt-out keeps its carried_by_merge (the merge alone sets the transaction-local signal,
--     and clears it before it returns), so a member's insert later in the same transaction is stripped again
select pg_temp.consent('0e500000-0000-0000-0000-000000002202', 'sms', 'opted_out', now() - interval '3 days'),
       pg_temp.consent('0e500000-0000-0000-0000-000000002201', 'sms', 'opted_in', now() - interval '1 day');
select pg_temp.merge('0e500000-0000-0000-0000-000000002201', '0e500000-0000-0000-0000-000000002202');
create temp table planted22 as select pg_temp.member_consent('0e500000-0000-0000-0000-0000000000e2', '0e500000-0000-0000-0000-000000002201', 'opted_out',
  '{"carried_by_merge": true}'::jsonb) as id;
select pg_temp.check((select count(*) = 1 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-000000002201' and evidence ? 'carried_by_merge')
                     and (select not (evidence ? 'carried_by_merge') from public.contact_consents where id = (select id from planted22))
                     and coalesce(current_setting('zella.consent_merge', true), '') = '',
                     'the merge''s carried opt-out keeps carried_by_merge; the merge clears its signal, so a member''s insert after it in the same transaction is stripped');
-- 23. a bad merged_into on customers.metadata, the same class (ruling on #728; NN-8, SEC-13): one already stored on an
--     archived record (before this file, members could write it: the table grants them update). The merge chain read
--     cast it to uuid, so every consent write for that customer failed, a STOP included. Now zella_evidence_uuid reads
--     it: a bad value means "not merged" for that step, never an error (case 25: a member can no longer write it)
create function pg_temp.member_write(p_user uuid, p_sql text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  execute p_sql;
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
end $$;
insert into public.customers (id, business_id, first_name, phone) values
  ('0e500000-0000-0000-0000-000000002301', '0e500000-0000-0000-0000-0000000000a1', 'C23', '+15555550866'),
  ('0e500000-0000-0000-0000-000000002401', '0e500000-0000-0000-0000-0000000000a1', 'K24', '+15555550867'),
  ('0e500000-0000-0000-0000-000000002402', '0e500000-0000-0000-0000-0000000000a1', 'D24', '+15555550868');
select pg_temp.stored('0e500000-0000-0000-0000-000000002301',
  $q$update public.customers set status = 'archived', metadata = coalesce(metadata, '{}'::jsonb) || '{"merged_into": "x", "merged_at": "x"}'::jsonb
      where id = '0e500000-0000-0000-0000-000000002301'$q$);
select public.zella_handle_inbound_sms_keyword('0e500000-0000-0000-0000-0000000000a1', '+15555550866', 'STOP');
select pg_temp.check((select count(*) = 2 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-000000002301' and source = 'inbound_sms_keyword' and status = 'opted_out')
                     and (select do_not_sms from public.customers where id = '0e500000-0000-0000-0000-000000002301'),
                     'with a bad merged_into "x" stored on an archived record, a STOP for it still records both opt-outs and sets do_not_sms (a bad merged_into reads as not merged)');
-- 24. and a merge still works: the kept record carries a stored merged_into "x"; the merge moves the dropped record's
--     rows to it, and a later write with the dropped record's id follows the real merged_into to the kept one, whose
--     bad key reads as not merged
select pg_temp.stored('0e500000-0000-0000-0000-000000002401',
  $q$update public.customers set metadata = coalesce(metadata, '{}'::jsonb) || '{"merged_into": "x"}'::jsonb where id = '0e500000-0000-0000-0000-000000002401'$q$);
select pg_temp.consent('0e500000-0000-0000-0000-000000002402', 'sms', 'opted_out', now() - interval '3 days');
select pg_temp.merge('0e500000-0000-0000-0000-000000002401', '0e500000-0000-0000-0000-000000002402');
select set_config('request.jwt.claims', '', true);   -- the server's STOP, no session
select public.zella_record_consent('0e500000-0000-0000-0000-0000000000a1', 'call', 'opted_out', 'inbound_sms_keyword', '0e500000-0000-0000-0000-000000002402', null, null, 'transactional', 'STOP', '{}'::jsonb);
select pg_temp.check((select status = 'archived' from public.customers where id = '0e500000-0000-0000-0000-000000002402')
                     and not exists (select 1 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-000000002402')
                     and (select count(*) = 1 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-000000002401' and channel = 'call' and keyword = 'STOP')
                     and not pg_temp.can('0e500000-0000-0000-0000-000000002401', 'sms'),
                     'a merge into a record with a stored merged_into "x" still works, and a STOP with the dropped id lands on the kept record');
select pg_temp.check(public.zella_evidence_uuid('{"merged_into": "0e500000-0000-0000-0000-000000002401"}', 'merged_into') = '0e500000-0000-0000-0000-000000002401'
                     and public.zella_evidence_uuid('{"merged_into": "x"}', 'merged_into') is null
                     and public.zella_evidence_uuid('{"merged_into": 5}', 'merged_into') is null
                     and public.zella_evidence_uuid('"x"', 'merged_into') is null
                     and public.zella_evidence_uuid(null, 'merged_into') is null,
                     'zella_evidence_uuid reads a uuid and gives NULL, never an error, for anything else');
-- 25. merged_into and merged_at on customers.metadata are reserved (ruling on #728, option A; NN-8, TEN-3): only the
--     merge writes them. A member's own write (here a direct table update, which the grants allow) can't set them, nor
--     archive or unarchive a record that carries merged_into. A member points C25 at K25, a VALID id of another customer,
--     and archives it: the keys are not taken, so a STOP for C25's number lands on C25, not on K25
insert into public.customers (id, business_id, first_name, phone) values
  ('0e500000-0000-0000-0000-000000002501', '0e500000-0000-0000-0000-0000000000a1', 'C25', '+15555550869'),
  ('0e500000-0000-0000-0000-000000002502', '0e500000-0000-0000-0000-0000000000a1', 'K25', '+15555550870'),
  ('0e500000-0000-0000-0000-000000002601', '0e500000-0000-0000-0000-0000000000a1', 'K26', '+15555550871'),
  ('0e500000-0000-0000-0000-000000002602', '0e500000-0000-0000-0000-0000000000a1', 'D26', '+15555550872');
select pg_temp.member_write('0e500000-0000-0000-0000-0000000000e2',
  $q$update public.customers set status = 'archived', metadata = coalesce(metadata, '{}'::jsonb)
        || '{"merged_into": "0e500000-0000-0000-0000-000000002502", "merged_at": "2026-12-01T00:00:00+00:00", "note": "kept"}'::jsonb
      where id = '0e500000-0000-0000-0000-000000002501'$q$);
select set_config('request.jwt.claims', '', true);
select public.zella_handle_inbound_sms_keyword('0e500000-0000-0000-0000-0000000000a1', '+15555550869', 'STOP');
select pg_temp.check((select not (metadata ? 'merged_into') and not (metadata ? 'merged_at') and metadata ->> 'note' = 'kept' from public.customers where id = '0e500000-0000-0000-0000-000000002501')
                     and (select count(*) = 2 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-000000002501' and source = 'inbound_sms_keyword')
                     and not exists (select 1 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-000000002502'),
                     'a member can''t point a record at another customer (merged_into, merged_at not taken, other metadata kept): the STOP lands on the real customer');
-- 26. a real merge still sets both keys; update_customer with a metadata that leaves them out keeps them; a member
--     can't unarchive the merged-away record (CUSTOMER_MERGED, nothing changes)
select pg_temp.merge('0e500000-0000-0000-0000-000000002601', '0e500000-0000-0000-0000-000000002602');
select set_config('request.jwt.claims', '', true);
select pg_temp.check((select status = 'archived' and public.zella_evidence_uuid(metadata, 'merged_into') = '0e500000-0000-0000-0000-000000002601'
                             and public.zella_evidence_time(metadata, 'merged_at') is not null from public.customers where id = '0e500000-0000-0000-0000-000000002602'),
                     'a real merge still sets merged_into and merged_at on the dropped record');
create temp table keys26 as select metadata -> 'merged_into' mi, metadata -> 'merged_at' ma from public.customers where id = '0e500000-0000-0000-0000-000000002602';
select pg_temp.member_write('0e500000-0000-0000-0000-0000000000e2',
  $q$select public.update_customer('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000002602', p_metadata => '{"note": "replaced"}'::jsonb)$q$);
select pg_temp.check((select c.metadata -> 'merged_into' = k.mi and c.metadata -> 'merged_at' = k.ma and c.metadata ->> 'note' = 'replaced' and c.status = 'archived'
                        from public.customers c, keys26 k where c.id = '0e500000-0000-0000-0000-000000002602'),
                     'update_customer with a metadata that leaves out merged_into and merged_at keeps them (the rest is replaced)');
do $$ begin
  perform pg_temp.member_write('0e500000-0000-0000-0000-0000000000e2',
    $q$update public.customers set status = 'active' where id = '0e500000-0000-0000-0000-000000002602'$q$);
  raise exception 'UNARCHIVED';
exception when raise_exception then
  if sqlerrm <> 'CUSTOMER_MERGED' then raise exception 'FAILED: a member unarchived a merged-away record (%)', sqlerrm; end if;
end $$;
select set_config('request.jwt.claims', '', true);
select pg_temp.check((select status = 'archived' from public.customers where id = '0e500000-0000-0000-0000-000000002602'),
                     'a member can''t unarchive a merged-away record: CUSTOMER_MERGED, it stays archived');
-- 26b. the same when the merged-away record's metadata no longer holds the keys (CodeAnt on #728): the ledger alone
--      decides. Tried with metadata empty, not an object and NULL, by a direct update and by update_customer; the reverse
--      (such a record found live, then archived) is refused too. The keys are taken out around the key trigger
insert into public.customers (id, business_id, first_name, phone) values
  ('0e500000-0000-0000-0000-000000002651', '0e500000-0000-0000-0000-0000000000a1', 'K26b', '+15555550881'),
  ('0e500000-0000-0000-0000-000000002652', '0e500000-0000-0000-0000-0000000000a1', 'D26b', '+15555550882');
select pg_temp.merge('0e500000-0000-0000-0000-000000002651', '0e500000-0000-0000-0000-000000002652');
select set_config('request.jwt.claims', '', true);
do $$
declare m jsonb; q text; s text; bad text := '';
begin
  foreach s in array array['archived', 'active'] loop
    foreach m in array array['{}'::jsonb, '"text"'::jsonb, null] loop
      alter table public.customers disable trigger zella_customer_merge_keys;
      begin
        update public.customers set metadata = m, status = s where id = '0e500000-0000-0000-0000-000000002652';
      exception when not_null_violation then alter table public.customers enable trigger zella_customer_merge_keys; continue; end;
      alter table public.customers enable trigger zella_customer_merge_keys;
      foreach q in array array[
        format($q$update public.customers set status = %L where id = '0e500000-0000-0000-0000-000000002652'$q$, case s when 'archived' then 'active' else 'archived' end),
        format($q$select public.update_customer('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000002652', p_status => %L)$q$, case s when 'archived' then 'active' else 'archived' end)] loop
        begin
          perform pg_temp.member_write('0e500000-0000-0000-0000-0000000000e2', q);
          bad := bad || format(' [%s from %s, metadata %s]', left(q, 6), s, coalesce(m::text, 'null'));
        exception when raise_exception then if sqlerrm <> 'CUSTOMER_MERGED' then raise; end if; end;
        perform set_config('request.jwt.claims', '', true);
        if (select status from public.customers where id = '0e500000-0000-0000-0000-000000002652') <> s then exit; end if;
      end loop;
    end loop;
  end loop;
  if bad <> '' then raise exception 'FAILED: a merged-away record with no keys in its metadata was archived or unarchived:%', bad; end if;
end $$;
select pg_temp.check(true, 'a merged-away record with no merge keys left in its metadata still can''t be archived or unarchived (the merge ledger decides)');
-- 27. an insert with planted keys has them stripped (other metadata kept)
select pg_temp.member_write('0e500000-0000-0000-0000-0000000000e2',
  $q$insert into public.customers (id, business_id, first_name, metadata) values ('0e500000-0000-0000-0000-000000002701', '0e500000-0000-0000-0000-0000000000a1', 'C27',
       '{"merged_into": "0e500000-0000-0000-0000-000000002502", "merged_at": "2026-12-01T00:00:00+00:00", "note": "kept"}')$q$);
select set_config('request.jwt.claims', '', true);
select pg_temp.check((select not (metadata ? 'merged_into') and not (metadata ? 'merged_at') and metadata ->> 'note' = 'kept' from public.customers where id = '0e500000-0000-0000-0000-000000002701'),
                     'a customer inserted with merged_into and merged_at has them stripped; other metadata kept');
-- 28. merge provenance comes only from the merge ledger (CodeAnt P1 and P2 on #728, ruling): a legacy archived record
--     whose metadata carries a VALID merged_into of another customer (written around the key trigger, as before this
--     file) is not followed, so a STOP for its number lands on that record itself; and a legacy opt-in whose evidence
--     carries a valid-looking merged_at (and merge_of) that no ledger merge confirms counts as an ordinary opt-in
insert into public.customers (id, business_id, first_name, phone) values
  ('0e500000-0000-0000-0000-000000002801', '0e500000-0000-0000-0000-0000000000a1', 'L28', '+15555550876'),
  ('0e500000-0000-0000-0000-000000002802', '0e500000-0000-0000-0000-0000000000a1', 'T28', '+15555550877'),
  ('0e500000-0000-0000-0000-000000002901', '0e500000-0000-0000-0000-0000000000a1', 'C29', '+15555550878');
alter table public.customers disable trigger zella_customer_merge_keys;
update public.customers set status = 'archived', metadata = coalesce(metadata, '{}'::jsonb)
       || '{"merged_into": "0e500000-0000-0000-0000-000000002802", "merged_at": "2026-12-01T00:00:00+00:00"}'::jsonb
 where id = '0e500000-0000-0000-0000-000000002801';
alter table public.customers enable trigger zella_customer_merge_keys;
select set_config('request.jwt.claims', '', true);
select public.zella_handle_inbound_sms_keyword('0e500000-0000-0000-0000-0000000000a1', '+15555550876', 'STOP');
select pg_temp.check((select count(*) = 2 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-000000002801' and keyword = 'STOP')
                     and not exists (select 1 from public.contact_consents where customer_id = '0e500000-0000-0000-0000-000000002802')
                     and public.zella_customer_resolve_merged('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000002801') = '0e500000-0000-0000-0000-000000002801'
                     and not public.zella_customer_merged_away('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000002801'),
                     'a legacy merged_into of another customer (not in the merge ledger) is never followed: the STOP lands on that record itself');
insert into public.contact_consents (id, business_id, customer_id, channel, purpose, status, source, recorded_at) values
  ('0e500000-0000-0000-0000-00000000c291', '0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000002901', 'sms', 'transactional', 'opted_out', 'staff', now() - interval '3 days'),
  ('0e500000-0000-0000-0000-00000000c292', '0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000002901', 'sms', 'transactional', 'opted_in', 'staff', now() - interval '1 day');
update public.contact_consents set evidence = jsonb_build_object('merged_at', now() - interval '2 days', 'merge_of', '0e500000-0000-0000-0000-000000002802')
 where id = '0e500000-0000-0000-0000-00000000c292';
select pg_temp.check(pg_temp.can('0e500000-0000-0000-0000-000000002901', 'sms')
                     and public.zella_consent_latest('0e500000-0000-0000-0000-0000000000a1', '0e500000-0000-0000-0000-000000002901', null, null, 'sms', 'transactional') = 'opted_in',
                     'a legacy opt-in whose merged_at no merge in the ledger confirms counts as an ordinary opt-in');
-- 29. a real merge writes the ledger (the dropped and the kept record, the merge time on the dropped record and on the
--     rows it moved), and its markers are trusted
select pg_temp.check((select count(*) = 1 from public.zella_customer_merges m join public.customers d on d.id = m.dropped_id
                       where m.business_id = '0e500000-0000-0000-0000-0000000000a1' and m.dropped_id = '0e500000-0000-0000-0000-000000002602'
                         and m.kept_id = '0e500000-0000-0000-0000-000000002601' and public.zella_evidence_time(d.metadata, 'merged_at') = m.merged_at)
                     and not exists (select 1 from public.contact_consents k where k.customer_id = '0e500000-0000-0000-0000-000000000101' and k.evidence ? 'merge_of'
                                       and public.zella_merge_marker_time(k.business_id, k.evidence) is null),
                     'a real merge writes the merge ledger, and every marker it leaves on consent rows is confirmed by it');
select 'ALL PASSED';
rollback;
