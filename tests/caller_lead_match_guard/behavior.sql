-- Phone assistant update_caller (zella_ai_tool): contact details spoken by a caller the system did not recognize never
-- change, annotate or link an existing customer (TEN-3, SEC-21, NN-6). Run on an ISOLATED database only, through
-- tests/caller_lead_match_guard/run.sh (not the security suite: its schema baseline predates the voice tool this
-- edits). Everything is rolled back. One PASS line per check.
\set ON_ERROR_STOP on
begin;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('0e000000-0000-0000-0000-0000000000a1', 'Lead Guard A', 'UTC', true, 'active'),
  ('0e000000-0000-0000-0000-0000000000a2', 'Lead Guard B', 'UTC', true, 'active');
insert into public.customers (id, business_id, first_name, last_name, phone, email, preferred_contact_method, preferred_channel, notes, updated_at) values
  ('0e000000-0000-0000-0000-0000000000c1', '0e000000-0000-0000-0000-0000000000a1', 'Ann', 'Onfile', '+15555550101', 'ann@lead-guard.test', 'voice', null, null, '2026-01-01'),
  ('0e000000-0000-0000-0000-0000000000c2', '0e000000-0000-0000-0000-0000000000a1', 'Bea', 'Onfile', '+15555550102', 'bea@lead-guard.test', 'voice', null, null, '2026-01-01'),
  ('0e000000-0000-0000-0000-0000000000c3', '0e000000-0000-0000-0000-0000000000a1', 'Cal', 'Known', '+15555550103', null, 'voice', null, null, '2026-01-01'),
  -- the same phone at another business: never touched by business A's calls
  ('0e000000-0000-0000-0000-0000000000c9', '0e000000-0000-0000-0000-0000000000a2', 'Ann', 'Elsewhere', '+15555550199', null, 'voice', null, null, '2026-01-01');
insert into public.calls (id, business_id, direction, status, from_number, external_call_id) values
  ('0e000000-0000-0000-0000-0000000000d1', '0e000000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550188', 'lead-guard-call-1'),
  ('0e000000-0000-0000-0000-0000000000d2', '0e000000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550187', 'lead-guard-call-2'),
  ('0e000000-0000-0000-0000-0000000000d3', '0e000000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550186', 'lead-guard-call-3'),
  ('0e000000-0000-0000-0000-0000000000d4', '0e000000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550199', 'lead-guard-call-4'),
  ('0e000000-0000-0000-0000-0000000000d5', '0e000000-0000-0000-0000-0000000000a1', 'inbound', 'answered', '+15555550103', 'lead-guard-call-5');

create function pg_temp.check(p_ok boolean, p_name text) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FAILED: %', p_name; end if;
  return 'PASS ' || p_name;
end $$;
create function pg_temp.untouched(p_id text) returns boolean language sql as $$
  select preferred_contact_method = 'voice' and preferred_channel is null and notes is null and updated_at = '2026-01-01'
    from public.customers where id = p_id::uuid;
$$;
create temp table r (k text primary key, v jsonb);

-- 1. an unrecognized caller says an existing customer's phone number (the finding)
insert into r values ('phone', public.zella_ai_tool('lead-guard-call-1', '0e000000-0000-0000-0000-0000000000a1', 'update_caller',
  '{"first_name": "Ann", "phone": "+15555550101", "preferred_contact_method": "text"}'));
select pg_temp.check(pg_temp.untouched('0e000000-0000-0000-0000-0000000000c1'), 'a spoken phone number does not change, annotate or touch the matching customer');
select pg_temp.check((select customer_id is null from public.calls where id = '0e000000-0000-0000-0000-0000000000d1'), 'the call is not linked to the matching customer');
select pg_temp.check((select v ->> 'status' = 'needs_follow_up' and v ->> 'say' not ilike 'saved%' from r where k = 'phone'), 'the assistant is told not to say it was saved, and to offer a message');

-- 2. the same with an existing customer's email
insert into r values ('email', public.zella_ai_tool('lead-guard-call-2', '0e000000-0000-0000-0000-0000000000a1', 'update_caller',
  '{"first_name": "Bea", "email": "bea@lead-guard.test", "preferred_contact_method": "email"}'));
select pg_temp.check(pg_temp.untouched('0e000000-0000-0000-0000-0000000000c2'), 'a spoken email does not change, annotate or touch the matching customer');
select pg_temp.check((select customer_id is null from public.calls where id = '0e000000-0000-0000-0000-0000000000d2'), 'the call is not linked to the email''s customer');

-- 3. phone matches one customer, email another: the duplicate review stays, neither candidate is changed or linked
insert into r values ('unsure', public.zella_ai_tool('lead-guard-call-3', '0e000000-0000-0000-0000-0000000000a1', 'update_caller',
  '{"first_name": "Ann", "phone": "+15555550101", "email": "bea@lead-guard.test", "preferred_contact_method": "text"}'));
select pg_temp.check(pg_temp.untouched('0e000000-0000-0000-0000-0000000000c1') and pg_temp.untouched('0e000000-0000-0000-0000-0000000000c2'), 'an uncertain match changes neither candidate');
select pg_temp.check((select count(*) = 1 from public.duplicate_reviews where business_id = '0e000000-0000-0000-0000-0000000000a1'), 'an uncertain match still goes to duplicate review');
select pg_temp.check((select customer_id is null from public.calls where id = '0e000000-0000-0000-0000-0000000000d3'), 'an uncertain match does not link the call');
select pg_temp.check((select v ->> 'status' = 'needs_follow_up' from r where k = 'unsure'), 'an uncertain match is not reported as saved');

-- 4. a new caller's details still create a lead with their preference, and link the call
insert into r values ('new', public.zella_ai_tool('lead-guard-call-4', '0e000000-0000-0000-0000-0000000000a1', 'update_caller',
  '{"first_name": "Dee", "last_name": "New", "email": "dee@lead-guard.test", "preferred_contact_method": "email"}'));
select pg_temp.check((select v ->> 'status' = 'saved' from r where k = 'new'), 'a new lead is saved');
select pg_temp.check((select c.preferred_channel = 'email' and c.preferred_contact_method = 'email' and c.business_id = '0e000000-0000-0000-0000-0000000000a1'
                        from public.calls k join public.customers c on c.id = k.customer_id where k.id = '0e000000-0000-0000-0000-0000000000d4'),
                     'the new lead keeps its preference and the call is linked to it');
select pg_temp.check(pg_temp.untouched('0e000000-0000-0000-0000-0000000000c9'), 'the other business''s customer with the caller''s number is untouched');

-- 5. a caller recognized by caller ID is unchanged: saved, preference updated, call linked
insert into r values ('known', public.zella_ai_tool('lead-guard-call-5', '0e000000-0000-0000-0000-0000000000a1', 'update_caller',
  '{"first_name": "Cal", "preferred_contact_method": "text"}'));
select pg_temp.check((select v ->> 'status' = 'saved' from r where k = 'known')
                     and (select preferred_contact_method = 'sms' from public.customers where id = '0e000000-0000-0000-0000-0000000000c3')
                     and (select customer_id = '0e000000-0000-0000-0000-0000000000c3' from public.calls where id = '0e000000-0000-0000-0000-0000000000d5'),
                     'a recognized caller still updates their own record');
rollback;
