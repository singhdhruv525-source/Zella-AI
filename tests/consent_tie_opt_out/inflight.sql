-- Calls claimed before a tie file is applied (CodeAnt on #728; D-247, NN-8): a callback or a follow-up call the claim
-- handed to the Outbound Calls workflow under the old lookup is 'in_progress', and the workflow dials it with no
-- recheck. Each tie file checks those rows again, in its own transaction, with the new rule. Run on an ISOLATED
-- database only, through tests/consent_tie_opt_out/run.sh. Made up data (SEC-4); nothing is sent (NN-3). Not rolled
-- back: phase 'seed' writes the rows before a file is applied, and phase 'callbacks' or 'opt_out' checks them after.
--   psql -v phase=seed|callbacks|opt_out -f inflight.sql
\set ON_ERROR_STOP on
create or replace function pg_temp.check(p_ok boolean, p_name text) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FAILED: %', p_name; end if;
  return 'PASS ' || p_name;
end $$;
\if :{?phase}
\else
\echo 'FAILED: no phase given'
\quit
\endif
select :'phase' = 'seed' as is_seed \gset
\if :is_seed
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('0e530000-0000-0000-0000-0000000000a1', 'In-flight Calls', 'UTC', true, 'active'),
  ('0e530000-0000-0000-0000-0000000000b1', 'In-flight Calls B', 'UTC', true, 'active');
insert into public.customers (id, business_id, first_name, phone) values
  ('0e530000-0000-0000-0000-000000000201', '0e530000-0000-0000-0000-0000000000a1', 'K1', '+15555550923'),
  ('0e530000-0000-0000-0000-000000000202', '0e530000-0000-0000-0000-0000000000a1', 'K2', '+15555550924');
-- a STOP, then an opt-in dated in the future: the old lookups take the opt-in (latest by recorded_at), the new rule
-- the STOP (owner ruling on #728, option c). 921 is a caller not in the CRM, K1 (923) a customer; 922 and K2 (924)
-- opted in, and stay claimable
insert into public.contact_consents (business_id, customer_id, phone_digits, channel, purpose, status, source, recorded_at) values
  ('0e530000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550921'), 'call', 'transactional', 'opted_out', 'staff', now() - interval '2 days'),
  ('0e530000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550921'), 'call', 'transactional', 'opted_in', 'staff', now() + interval '30 days'),
  ('0e530000-0000-0000-0000-0000000000a1', null, public.zella_digits('+15555550922'), 'call', 'transactional', 'opted_in', 'staff', now() - interval '1 day'),
  ('0e530000-0000-0000-0000-0000000000a1', '0e530000-0000-0000-0000-000000000201', null, 'call', 'transactional', 'opted_out', 'staff', now() - interval '2 days'),
  ('0e530000-0000-0000-0000-0000000000a1', '0e530000-0000-0000-0000-000000000201', null, 'call', 'transactional', 'opted_in', 'staff', now() + interval '30 days'),
  ('0e530000-0000-0000-0000-0000000000a1', '0e530000-0000-0000-0000-000000000202', null, 'call', 'transactional', 'opted_in', 'staff', now() - interval '1 day');
-- what the old claim left: in progress, its attempt counted, handed to the workflow a moment ago
insert into public.callbacks (id, business_id, customer_id, reason, priority, status, contact_number, due_at, auto_call, attempts, locked_at) values
  ('0e530000-0000-0000-0000-000000000101', '0e530000-0000-0000-0000-0000000000a1', null, 'other', 'normal', 'scheduled', '+15555550921', now() - interval '1 minute', true, 0, null),
  ('0e530000-0000-0000-0000-000000000102', '0e530000-0000-0000-0000-0000000000a1', null, 'other', 'normal', 'scheduled', '+15555550922', now() - interval '1 minute', true, 0, null),
  ('0e530000-0000-0000-0000-000000000103', '0e530000-0000-0000-0000-0000000000a1', '0e530000-0000-0000-0000-000000000201', 'other', 'normal', 'scheduled', '+15555550923', now() - interval '1 minute', true, 0, null),
  ('0e530000-0000-0000-0000-000000000104', '0e530000-0000-0000-0000-0000000000a1', '0e530000-0000-0000-0000-000000000202', 'other', 'normal', 'scheduled', '+15555550924', now() - interval '1 minute', true, 0, null);
-- another business's callback to the same number (921), where only business A has the opt-out (TEN-3; the tenant
-- review of fec5eaa4): the recheck must leave it alone
insert into public.callbacks (id, business_id, customer_id, reason, priority, status, contact_number, due_at, auto_call, attempts, locked_at) values
  ('0e530000-0000-0000-0000-0000000001b1', '0e530000-0000-0000-0000-0000000000b1', null, 'other', 'normal', 'scheduled', '+15555550921', now() - interval '1 minute', true, 0, null);
update public.callbacks set status = 'in_progress', attempts = 1, locked_at = now(), due_at = now() - interval '1 minute'
 where business_id in ('0e530000-0000-0000-0000-0000000000a1', '0e530000-0000-0000-0000-0000000000b1');
insert into public.followup_tasks (id, business_id, customer_id, kind, channel, due_at, status, attempts, claimed_at) values
  ('0e530000-0000-0000-0000-000000000301', '0e530000-0000-0000-0000-0000000000a1', '0e530000-0000-0000-0000-000000000201', 'post_visit', 'call', now() - interval '1 minute', 'in_progress', 1, now()),
  ('0e530000-0000-0000-0000-000000000302', '0e530000-0000-0000-0000-0000000000a1', '0e530000-0000-0000-0000-000000000202', 'post_visit', 'call', now() - interval '1 minute', 'in_progress', 1, now());
select pg_temp.check((select count(*) = 5 and bool_and(status = 'in_progress') from public.callbacks where business_id in ('0e530000-0000-0000-0000-0000000000a1', '0e530000-0000-0000-0000-0000000000b1'))
                     and (select count(*) = 2 and bool_and(status = 'in_progress') from public.followup_tasks where id in ('0e530000-0000-0000-0000-000000000301', '0e530000-0000-0000-0000-000000000302')),
                     'seed: four callbacks and two follow-up calls in progress, as a claim before the file left them');
\else
-- after sql/zella_consent_tie_callbacks.sql: the caller not in the CRM whose STOP now wins is cancelled, as the claim
-- would (do_not_contact); the one who opted in is still in progress (it may be on the phone: never dialed twice)
select pg_temp.check((select status = 'cancelled' and outcome = 'do_not_contact' and completed_at is not null from public.callbacks where id = '0e530000-0000-0000-0000-000000000101'),
                     :'phase' || ': a callback to a caller not in the CRM, in progress under the old lookup, is cancelled once the STOP wins');
select pg_temp.check((select status = 'in_progress' and attempts = 1 from public.callbacks where id = '0e530000-0000-0000-0000-000000000102')
                     and (select status = 'in_progress' and attempts = 1 from public.callbacks where id = '0e530000-0000-0000-0000-000000000104')
                     and (select status = 'in_progress' and attempts = 1 from public.followup_tasks where id = '0e530000-0000-0000-0000-000000000302'),
                     :'phase' || ': callbacks and follow-up calls to people who opted in stay in progress, untouched');
select pg_temp.check((select status = 'in_progress' and attempts = 1 and outcome is null from public.callbacks where id = '0e530000-0000-0000-0000-0000000001b1'),
                     :'phase' || ': another business''s callback to the same number, where only this business has the opt-out, is left alone');
select :'phase' = 'opt_out' as is_opt_out \gset
\if :is_opt_out
-- after sql/zella_consent_tie_opt_out.sql (zella_can_contact's rule too): the customer's callback is cancelled, and the
-- customer's follow-up call goes back to the queue, its attempt given back, so the claim routes it by its own rules
-- (a text or an email when those are allowed, else skipped)
select pg_temp.check((select status = 'cancelled' and outcome = 'do_not_contact' and completed_at is not null from public.callbacks where id = '0e530000-0000-0000-0000-000000000103'),
                     'opt_out: a customer''s callback in progress under the old zella_can_contact is cancelled once the STOP wins');
select pg_temp.check((select status = 'pending' and attempts = 0 and due_at <= now() from public.followup_tasks where id = '0e530000-0000-0000-0000-000000000301'),
                     'opt_out: a customer''s follow-up call in progress under the old zella_can_contact goes back to the queue, its attempt given back');
\else
-- the callbacks file changes only the number read: a customer's callback follows zella_can_contact, not this file
select pg_temp.check((select status = 'in_progress' from public.callbacks where id = '0e530000-0000-0000-0000-000000000103'),
                     'callbacks: a customer''s callback is left to zella_can_contact (this file changes only the number read)');
\endif
\endif
select 'ALL PASSED';
