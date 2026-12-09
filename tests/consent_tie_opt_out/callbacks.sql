-- An opt-out wins a tie when a callback to a caller not in the CRM is claimed (owner decision D-247; NN-8): an opt-in
-- and an opt-out for the number at the same moment cancel the callback, whichever was written first. Run on an
-- ISOLATED database only, through tests/consent_tie_opt_out/run.sh. Made up data (SEC-4); rolled back.
\set ON_ERROR_STOP on
begin;
create function pg_temp.check(p_ok boolean, p_name text) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FAILED: %', p_name; end if;
  return 'PASS ' || p_name;
end $$;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('0e520000-0000-0000-0000-0000000000a1', 'Tie Calls', 'UTC', true, 'active');
insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0e520000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550911'), 'call', 'transactional', 'opted_out', 'staff', '2026-12-01 10:00:00+00'),
  ('0e520000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550911'), 'call', 'transactional', 'opted_in', 'staff', '2026-12-01 10:00:00+00'),
  ('0e520000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550912'), 'call', 'transactional', 'opted_in', 'staff', '2026-12-01 10:00:00+00'),
  ('0e520000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550912'), 'call', 'transactional', 'opted_out', 'staff', '2026-12-01 10:00:00+00');
insert into public.callbacks (id, business_id, customer_id, reason, priority, status, contact_number, due_at, auto_call) values
  ('0e520000-0000-0000-0000-000000000101', '0e520000-0000-0000-0000-0000000000a1', null, 'other', 'normal', 'scheduled', '+15555550911', now() - interval '1 minute', true),
  ('0e520000-0000-0000-0000-000000000102', '0e520000-0000-0000-0000-0000000000a1', null, 'other', 'normal', 'scheduled', '+15555550912', now() - interval '1 minute', true);
-- and the date rule (owner ruling on #728, option c): a STOP, then an opt-in dated in the future, on a third number
insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0e520000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550913'), 'call', 'transactional', 'opted_out', 'staff', now() - interval '2 days'),
  ('0e520000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550913'), 'call', 'transactional', 'opted_in', 'staff', now() + interval '30 days');
insert into public.callbacks (id, business_id, customer_id, reason, priority, status, contact_number, due_at, auto_call) values
  ('0e520000-0000-0000-0000-000000000103', '0e520000-0000-0000-0000-0000000000a1', null, 'other', 'normal', 'scheduled', '+15555550913', now() - interval '1 minute', true);
-- and the purpose (CodeAnt P1 on #728): a call opt-out for service calls, then a call opt-in for marketing on a fourth
-- number; a callback is a service call, so the marketing opt-in never outranks the service opt-out
insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0e520000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550914'), 'call', 'transactional', 'opted_out', 'staff', now() - interval '2 days'),
  ('0e520000-0000-0000-0000-0000000000a1', public.zella_digits('+15555550914'), 'call', 'marketing', 'opted_in', 'staff', now() - interval '1 day');
insert into public.callbacks (id, business_id, customer_id, reason, priority, status, contact_number, due_at, auto_call) values
  ('0e520000-0000-0000-0000-000000000104', '0e520000-0000-0000-0000-0000000000a1', null, 'other', 'normal', 'scheduled', '+15555550914', now() - interval '1 minute', true);
-- due now (the insert moved them to the next calling time; the claim's consent check comes before that)
update public.callbacks set due_at = now() - interval '1 minute' where business_id = '0e520000-0000-0000-0000-0000000000a1';
select pg_temp.check((select bool_and(due_at <= now()) from public.callbacks where business_id = '0e520000-0000-0000-0000-0000000000a1'), 'the callbacks are due');
create temp table got as select public.zella_claim_callbacks(50) as v;
select pg_temp.check((select count(*) = 2 and bool_and(status = 'cancelled' and outcome = 'do_not_contact') from public.callbacks
                       where id in ('0e520000-0000-0000-0000-000000000101', '0e520000-0000-0000-0000-000000000102'))
                     and not exists (select 1 from got, jsonb_array_elements(got.v) x where x ->> 'callback_id' like '0e520000%'),
                     'zella_claim_callbacks: a tie on a caller''s number cancels the callback, whichever row was written first');
select pg_temp.check((select status = 'cancelled' and outcome = 'do_not_contact' from public.callbacks where id = '0e520000-0000-0000-0000-000000000103'),
                     'zella_claim_callbacks: an opt-in dated in the future does not outrank a STOP on a caller''s number; the callback is cancelled');
select pg_temp.check((select status = 'cancelled' and outcome = 'do_not_contact' from public.callbacks where id = '0e520000-0000-0000-0000-000000000104'),
                     'zella_claim_callbacks: a later marketing opt-in never outranks a service opt-out on a caller''s number; the callback is cancelled');
select 'ALL PASSED';
rollback;
