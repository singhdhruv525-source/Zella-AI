-- Zella Voice release rehearsal: sample data (owner decision D-134, 5 Dec 2026). Loaded by tests/release_rehearsal/run.sh
-- into its own disposable copy only (never a template, a shared database or production; QA-1, BIZ-9), and removed with
-- that copy at the end of every run. Two businesses (cross tenant), with customers, bookings, text messages, consent and
-- an opt-out (STOP). Obviously fake values only (SEC-4): +1555555xxxx numbers, example.com addresses, fixed dates.
-- After each apply and each rollback every row of these two businesses must still exist with every value it had.
-- sample businesses: 5a5a0000-0000-4000-8000-00000000000a 5a5a0000-0000-4000-8000-00000000000b
-- sample rows: public.businesses=2 public.customers=3 public.appointments=2 public.sms_messages=3 public.contact_consents=3
-- sample row ids: public.businesses=5a5a0000-0000-4000-8000-00000000000a public.businesses=5a5a0000-0000-4000-8000-00000000000b public.customers=5a5a0000-0000-4000-8000-0000000000a1 public.customers=5a5a0000-0000-4000-8000-0000000000a2 public.customers=5a5a0000-0000-4000-8000-0000000000b1 public.appointments=5a5a0000-0000-4000-8000-0000000000a3 public.appointments=5a5a0000-0000-4000-8000-0000000000b3 public.sms_messages=5a5a0000-0000-4000-8000-0000000000a4 public.sms_messages=5a5a0000-0000-4000-8000-0000000000a5 public.sms_messages=5a5a0000-0000-4000-8000-0000000000b4 public.contact_consents=5a5a0000-0000-4000-8000-0000000000a6 public.contact_consents=5a5a0000-0000-4000-8000-0000000000a7 public.contact_consents=5a5a0000-0000-4000-8000-0000000000b6
insert into public.businesses (id, name, timezone) values
  ('5a5a0000-0000-4000-8000-00000000000a', 'Sample Salon A', 'America/New_York'),
  ('5a5a0000-0000-4000-8000-00000000000b', 'Sample Plumbing B', 'America/Los_Angeles');
-- a business goes live only with a fallback number, as a real one does (sql/zella_fallback_number_required.sql)
with a as (insert into public.ai_agents (business_id, name, is_default, agent_type)
           select id, 'Receptionist', true, 'receptionist' from public.businesses where id::text like '5a5a0000-%' returning id, business_id)
insert into public.ai_agent_configs (agent_id, business_id, escalation_rules)
select id, business_id, '{"fallback_number": "+12125550111"}'::jsonb from a;
update public.businesses set onboarding_status = 'active' where id::text like '5a5a0000-%';
insert into public.customers (id, business_id, first_name, last_name, email, phone, do_not_sms) values
  ('5a5a0000-0000-4000-8000-0000000000a1', '5a5a0000-0000-4000-8000-00000000000a', 'Ana', 'Sample', 'ana@example.com', '+15555550111', false),
  ('5a5a0000-0000-4000-8000-0000000000a2', '5a5a0000-0000-4000-8000-00000000000a', 'Cal', 'Sample', 'cal@example.com', '+15555550112', true),
  ('5a5a0000-0000-4000-8000-0000000000b1', '5a5a0000-0000-4000-8000-00000000000b', 'Ben', 'Sample', 'ben@example.com', '+15555550121', false);
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status) values
  ('5a5a0000-0000-4000-8000-0000000000a3', '5a5a0000-0000-4000-8000-00000000000a', '5a5a0000-0000-4000-8000-0000000000a1',
   'Haircut', '2027-01-12 15:00+00', '2027-01-12 16:00+00', 'confirmed'),
  ('5a5a0000-0000-4000-8000-0000000000b3', '5a5a0000-0000-4000-8000-00000000000b', '5a5a0000-0000-4000-8000-0000000000b1',
   'Leak repair', '2027-01-13 18:00+00', '2027-01-13 20:00+00', 'scheduled');
insert into public.sms_messages (id, business_id, customer_id, direction, status, from_number, to_number, message_body, created_at, updated_at) values
  ('5a5a0000-0000-4000-8000-0000000000a4', '5a5a0000-0000-4000-8000-00000000000a', '5a5a0000-0000-4000-8000-0000000000a1', 'outbound', 'dry_run',
   '+15555550100', '+15555550111', 'Sample: your haircut is confirmed.', '2027-01-10 15:00+00', '2027-01-10 15:00+00'),
  ('5a5a0000-0000-4000-8000-0000000000a5', '5a5a0000-0000-4000-8000-00000000000a', '5a5a0000-0000-4000-8000-0000000000a2', 'inbound', 'received',
   '+15555550112', '+15555550100', 'STOP', '2027-01-10 16:00+00', '2027-01-10 16:00+00'),
  ('5a5a0000-0000-4000-8000-0000000000b4', '5a5a0000-0000-4000-8000-00000000000b', '5a5a0000-0000-4000-8000-0000000000b1', 'outbound', 'dry_run',
   '+15555550101', '+15555550121', 'Sample: we will be there at 10.', '2027-01-11 15:00+00', '2027-01-11 15:00+00');
insert into public.contact_consents (id, business_id, customer_id, phone_digits, channel, purpose, status, source, keyword, recorded_at) values
  ('5a5a0000-0000-4000-8000-0000000000a6', '5a5a0000-0000-4000-8000-00000000000a', '5a5a0000-0000-4000-8000-0000000000a1', '15555550111',
   'sms', 'transactional', 'opted_in', 'web_form', null, '2027-01-09 15:00+00'),
  ('5a5a0000-0000-4000-8000-0000000000a7', '5a5a0000-0000-4000-8000-00000000000a', '5a5a0000-0000-4000-8000-0000000000a2', '15555550112',
   'sms', 'transactional', 'opted_out', 'inbound_sms_keyword', 'STOP', '2027-01-10 16:00+00'),
  ('5a5a0000-0000-4000-8000-0000000000b6', '5a5a0000-0000-4000-8000-00000000000b', '5a5a0000-0000-4000-8000-0000000000b1', null,
   'email', 'transactional', 'opted_in', 'staff', null, '2027-01-09 16:00+00');
