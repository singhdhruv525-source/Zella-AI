-- sql/zella_dispatch_destination.sql: an outgoing text or email goes only to the verified customer of the same business,
-- or, with no customer, to an active member of that business (tenant isolation audit F-05; TEN-3, TEN-5, TEN-13,
-- REQ-AUT-ISO-01/02, REQ-COM-ISO-02). Opt-out (NN-8) still wins. Two businesses with mixed records. Fake values only
-- (SEC-4). One transaction, rolled back. Prints "PASS <n> cases" or stops at the first failed assert.
\set ON_ERROR_STOP on
begin;
create temp table zt5_n (n int) on commit drop; insert into zt5_n values (0);
grant all on zt5_n to service_role, authenticated;

-- refused(sql, code): the statement must fail with an error containing code
create or replace function pg_temp.refused(p_sql text, p_code text, p_what text) returns void language plpgsql as $$
begin
  begin execute p_sql; exception when others then
    if position(p_code in sqlerrm) = 0 then raise exception 'Assert % : refused with % instead of %', p_what, sqlerrm, p_code; end if;
    update zt5_n set n = n + 1; return;
  end;
  raise exception 'Assert % : was accepted (must be refused with %)', p_what, p_code;
end $$;
create or replace function pg_temp.ok(p_cond boolean, p_what text) returns void language plpgsql as $$
begin
  if p_cond is not true then raise exception 'Assert % : failed', p_what; end if;
  update zt5_n set n = n + 1;
end $$;

insert into public.industries (id, name, slug) values ('7e000000-0000-4000-8000-000000000001', 'Dispatch test industry', 'zt5-dispatch') on conflict do nothing;
insert into auth.users (id, email, email_confirmed_at) values
 ('7e000000-0000-4000-8000-0000000000a1', 'owner-a@example.com', now()),
 ('7e000000-0000-4000-8000-0000000000a2', 'gone-a@example.com', now()),
 ('7e000000-0000-4000-8000-0000000000b1', 'owner-b@example.com', now());
insert into public.profiles (id, phone) values
 ('7e000000-0000-4000-8000-0000000000a1', '(555) 555-0111'), ('7e000000-0000-4000-8000-0000000000a2', '+15555550112'),
 ('7e000000-0000-4000-8000-0000000000b1', '+15555550121')
 on conflict (id) do update set phone = excluded.phone;
-- fixture: since sql/zella_industry_launch_gate.sql a business is created only in a launched industry (BIZ-10); the
-- test's own industries are launched inside this test's transaction (production's launch states are not touched)
do $$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'launch_state') then
    execute 'update public.industries set launch_state = ''launched'' where launch_state is distinct from ''launched''';
  end if;
end $$;
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) values
 ('7e000000-0000-4000-8000-00000000000a', 'Business A', 'UTC', true, 'active', '7e000000-0000-4000-8000-000000000001'),
 ('7e000000-0000-4000-8000-00000000000b', 'Business B', 'UTC', true, 'active', '7e000000-0000-4000-8000-000000000001');
insert into public.business_members (business_id, user_id, role, status) values
 ('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000a1', 'owner', 'active'),
 ('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000a2', 'staff', 'suspended'),
 ('7e000000-0000-4000-8000-00000000000b', '7e000000-0000-4000-8000-0000000000b1', 'owner', 'active');
-- Ann (A) has her number stored in a local format; Bea (B); Cal (B) shares Ann's number, for the per-business opt-out.
insert into public.customers (id, business_id, first_name, phone, email) values
 ('7e000000-0000-4000-8000-0000000000ca', '7e000000-0000-4000-8000-00000000000a', 'Ann', '(555) 555-0101', 'Ann@Example.com'),
 ('7e000000-0000-4000-8000-0000000000cb', '7e000000-0000-4000-8000-00000000000b', 'Bea', '+15555550102', 'bea@example.com'),
 ('7e000000-0000-4000-8000-0000000000cc', '7e000000-0000-4000-8000-00000000000b', 'Cal', '+15555550101', 'cal@example.com');
insert into public.conversations (id, business_id, customer_id, channel) values
 ('7e000000-0000-4000-8000-0000000008ca', '7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', 'sms'),
 ('7e000000-0000-4000-8000-0000000009ca', '7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', 'email');
-- Business A can text: its own active number and an approved texting registration. With the texting sender
-- (sql/zella_texting_sender.sql) a live text from a business without them is blocked before it is written
-- (no_own_number), so without this the live cases below would never reach the destination check they prove.
insert into public.business_phone_numbers (business_id, e164, status) values ('7e000000-0000-4000-8000-00000000000a', '+15555550131', 'active');
-- (the registrations table exists from sql/zella_texting_registration.sql on; this file's own suite builds an older base)
do $$ begin
  if to_regclass('public.texting_registrations') is not null then
    insert into public.texting_registrations (business_id, status, approved_at) values ('7e000000-0000-4000-8000-00000000000a', 'approved', now());
  end if;
end $$;

set local role service_role;
-- 1-4: Business A's text or email for A's customer, sent to Business B's customer (F-05), dry run and live.
select pg_temp.refused($q$select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca',
  '+15555550102', null, 'zt5 body. Reply STOP to opt out.', 'zt5-sms-mix-dry', 'dry_run', '{}')$q$, 'DESTINATION_MISMATCH', 'F-05 sms dry run to B''s customer');
select pg_temp.refused($q$select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca',
  '+15555550102', '+15555550131', 'zt5 body. Reply STOP to opt out.', 'zt5-sms-mix-live', 'queued', '{}')$q$, 'DESTINATION_MISMATCH', 'F-05 live sms to B''s customer');
select pg_temp.refused($q$select public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca',
  'bea@example.com', null, 's', 't', '<p>t</p>', 'zt5-email-mix-dry', 'dry_run', '{}')$q$, 'DESTINATION_MISMATCH', 'F-05 email dry run to B''s customer');
select pg_temp.refused($q$select public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca',
  'bea@example.com', null, 's', 't', '<p>t</p>', 'zt5-email-mix-live', 'queued', '{}')$q$, 'DESTINATION_MISMATCH', 'F-05 live email to B''s customer');
-- 5-6: no customer named: a number or address of Business B's owner is refused for Business A
select pg_temp.refused($q$select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', null,
  '+15555550121', '+15555550131', 'zt5 body. Reply STOP to opt out.', 'zt5-sms-nocust-b', 'queued', '{}')$q$, 'DESTINATION_MISMATCH', 'sms with no customer to B''s owner');
select pg_temp.refused($q$select public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', null,
  'owner-b@example.com', null, 's', 't', null, 'zt5-email-nocust-b', 'queued', '{"to_owner": true}')$q$, 'DESTINATION_MISMATCH', 'owner email to B''s owner');
-- 7-8: no customer, a member who is no longer active: refused
select pg_temp.refused($q$select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', null,
  '+15555550112', '+15555550131', 'zt5 body. Reply STOP to opt out.', 'zt5-sms-nocust-gone', 'queued', '{}')$q$, 'DESTINATION_MISMATCH', 'sms to a suspended member');
select pg_temp.refused($q$select public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', null,
  'gone-a@example.com', null, 's', 't', null, 'zt5-email-nocust-gone', 'queued', '{}')$q$, 'DESTINATION_MISMATCH', 'email to a suspended member');
-- 9: a customer of Business B under Business A is still refused (production's check)
select pg_temp.refused($q$select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000cb',
  '+15555550102', '+15555550131', 'zt5 body. Reply STOP to opt out.', 'zt5-sms-cust-b', 'queued', '{}')$q$, 'TENANT_MISMATCH', 'B''s customer under A');
-- 10-11: no destination at all is refused
select pg_temp.refused($q$select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca',
  null, '+15555550131', 'zt5 body. Reply STOP to opt out.', 'zt5-sms-null-to', 'queued', '{}')$q$, 'DESTINATION_MISMATCH', 'sms with no destination');
select pg_temp.refused($q$select public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca',
  '', null, 's', 't', null, 'zt5-email-null-to', 'queued', '{}')$q$, 'DESTINATION_MISMATCH', 'email with no destination');

-- 12-15: the right destinations are accepted: A's customer in prepare's form, A's owner, any case and spacing of email
select pg_temp.ok((public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca',
  '+15555550101', '+15555550131', 'zt5 body. Reply STOP to opt out.', 'zt5-sms-ok', 'queued', '{}') ->> 'duplicate') = 'false', 'sms to A''s own customer is logged');
select pg_temp.ok((public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca',
  'ann@example.com', null, 's', 't', null, 'zt5-email-ok', 'dry_run', '{}') ->> 'duplicate') = 'false', 'email to A''s own customer is logged');
select pg_temp.ok((public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', null,
  ' Owner-A@example.com', null, 's', 't', null, 'zt5-email-owner-ok', 'queued', '{"to_owner": true}') ->> 'duplicate') = 'false', 'owner email to A''s owner is logged');
select pg_temp.ok((public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', null,
  '+15555550111', '+15555550131', 'zt5 body. Reply STOP to opt out.', 'zt5-sms-owner-ok', 'queued', '{}') ->> 'duplicate') = 'false', 'text to A''s owner is logged');
-- 16: the same key again is still answered as a duplicate (never a second send)
select pg_temp.ok((public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca',
  '+15555550101', '+15555550131', 'zt5 body. Reply STOP to opt out.', 'zt5-sms-ok', 'queued', '{}') ->> 'duplicate') = 'true', 'a repeat is a duplicate');
-- 17-18: a logged row can't be pointed at another destination afterwards; a status update still works
select pg_temp.refused($q$update public.sms_messages set to_number = '+15555550102' where business_id = '7e000000-0000-4000-8000-00000000000a'
  and metadata ->> 'dedupe_key' = 'zt5-sms-ok'$q$, 'DESTINATION_MISMATCH', 'repointing a logged text at B''s customer');
update public.sms_messages set status = 'sent' where business_id = '7e000000-0000-4000-8000-00000000000a' and metadata ->> 'dedupe_key' = 'zt5-sms-ok';
select pg_temp.ok(exists (select 1 from public.sms_messages where metadata ->> 'dedupe_key' = 'zt5-sms-ok' and status = 'sent'), 'status update still works');
-- 19: a team alert written by the server to A's own owner (no customer) is accepted
insert into public.sms_messages (business_id, direction, status, from_number, to_number, message_body, metadata)
values ('7e000000-0000-4000-8000-00000000000a', 'outbound', 'queued', '+15555550199', '+15555550111', 'zt5 alert', '{"dedupe_key": "staffsms:zt5:a1", "staff_alert": "true"}');
select pg_temp.ok(true, 'team alert to A''s owner');
-- 20: the same alert to B's owner under A is refused
select pg_temp.refused($q$insert into public.sms_messages (business_id, direction, status, from_number, to_number, message_body, metadata)
values ('7e000000-0000-4000-8000-00000000000a', 'outbound', 'queued', '+15555550199', '+15555550121', 'zt5 alert', '{"dedupe_key": "staffsms:zt5:b1", "staff_alert": "true"}')$q$,
  'DESTINATION_MISMATCH', 'team alert of A to B''s owner');
-- 21: inbound rows are untouched (no destination check)
insert into public.sms_messages (business_id, customer_id, direction, status, from_number, message_body)
values ('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', 'inbound', 'received', '+15555550102', 'zt5 hello');
select pg_temp.ok(true, 'inbound text recorded');
reset role;

-- 22-23: a staff reply in A's inbox goes to A's customer, as before
select set_config('request.jwt.claims', json_build_object('sub', '7e000000-0000-4000-8000-0000000000a1', 'role', 'authenticated')::text, true);
set local role authenticated;
select public.zella_inbox_reply('7e000000-0000-4000-8000-0000000008ca', 'zt5 reply. Reply STOP to opt out.');
select public.zella_inbox_reply('7e000000-0000-4000-8000-0000000009ca', 'zt5 reply', 'Re: zt5');
reset role;
select pg_temp.ok((select count(*) from public.sms_messages where business_id = '7e000000-0000-4000-8000-00000000000a' and direction = 'outbound' and message_body = 'zt5 reply. Reply STOP to opt out.') = 1, 'inbox text reply');
select pg_temp.ok((select count(*) from public.email_messages where business_id = '7e000000-0000-4000-8000-00000000000a' and direction = 'outbound' and body_text = 'zt5 reply') = 1, 'inbox email reply');

-- Opt-out still wins (NN-8), for the business the person opted out of only.
-- 24-26: Ann texts STOP to Business A: recorded; A may no longer text her; B's customer with the same number is untouched
-- (run as the database's owner, as the two number-bound paths that call the handler do: the server's key can no longer call
-- it with a business of its choice, sql/zella_inbound_text_binding.sql, F-07)
select set_config('request.jwt.claims', '', true);
select public.zella_handle_inbound_sms_keyword('7e000000-0000-4000-8000-00000000000a', '+15555550101', 'STOP');
select pg_temp.ok(exists (select 1 from public.sms_messages where business_id = '7e000000-0000-4000-8000-00000000000a' and direction = 'inbound' and message_body = 'STOP'), 'STOP is recorded');
select pg_temp.ok(not public.zella_can_contact('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', 'sms', 'transactional'), 'A may not text Ann after STOP');
select pg_temp.ok(public.zella_can_contact('7e000000-0000-4000-8000-00000000000b', '7e000000-0000-4000-8000-0000000000cc', 'sms', 'transactional'), 'B''s customer with the same number is not opted out');
-- 27: prepare refuses the opted-out customer, so no destination is ever handed out for her
set local role service_role;
select pg_temp.ok((public.zella_prepare_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', 'appointment_reminder', '{}') ->> 'allowed') = 'false', 'prepare refuses after STOP');
reset role;
-- 28: a staff reply to her text is refused (OPTED_OUT), and her email reply still goes
select set_config('request.jwt.claims', json_build_object('sub', '7e000000-0000-4000-8000-0000000000a1', 'role', 'authenticated')::text, true);
set local role authenticated;
select pg_temp.refused($q$select public.zella_inbox_reply('7e000000-0000-4000-8000-0000000008ca', 'zt5 after stop')$q$, 'OPTED_OUT', 'inbox text reply after STOP');
reset role;
select set_config('request.jwt.claims', '', true);
-- 29: do not contact stops email too
update public.customers set do_not_contact = true where id = '7e000000-0000-4000-8000-0000000000ca';
select pg_temp.ok(not public.zella_can_contact('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', 'email', 'transactional'), 'do not contact stops email');
-- 30: a correct destination for a matched customer never overrides the opt-out at prepare
set local role service_role;
select pg_temp.ok((public.zella_prepare_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ca', 'appointment_reminder', '{}') ->> 'allowed') = 'false', 'prepare email refuses do not contact');
reset role;


-- 31-32: one normalization (ARC-7): what prepare hands the worker is what the guard accepts, for a phone stored as
-- 1-555-555-0103 and an email stored with capitals and spaces
insert into public.customers (id, business_id, first_name, phone, email) values
 ('7e000000-0000-4000-8000-0000000000cd', '7e000000-0000-4000-8000-00000000000a', 'Dan', '1-555-555-0103', ' Dan@Example.COM ');
insert into public.message_templates (business_id, key, channel, subject, body) values
 ('7e000000-0000-4000-8000-00000000000a', 'zt_dispatch_note', 'sms', null, 'Hi {{first_name}}, a note from {{business}}. Reply STOP to opt out.'),
 ('7e000000-0000-4000-8000-00000000000a', 'zt_dispatch_note', 'email', 'A note from {{business}}', 'Hi {{first_name}}, a note from {{business}}.');
set local role service_role;
do $$ declare r jsonb; begin
  r := public.zella_prepare_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000cd', 'zt_dispatch_note', '{}');
  if (r ->> 'allowed') is distinct from 'true' or r ->> 'to' is distinct from '+15555550103' then raise exception 'Assert prepare sms: %', r; end if;
  perform public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000cd', r ->> 'to', null, 'zt5. Reply STOP to opt out.', 'zt5-sms-dan', 'dry_run', '{}');
  update zt5_n set n = n + 1;
  r := public.zella_prepare_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000cd', 'zt_dispatch_note', '{}');
  if (r ->> 'allowed') is distinct from 'true' or r ->> 'to' is distinct from 'dan@example.com' then raise exception 'Assert prepare email: %', r; end if;
  perform public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000cd', r ->> 'to', null, 's', 't', null, 'zt5-email-dan', 'dry_run', '{}');
  update zt5_n set n = n + 1;
end $$;
reset role;
-- 33: deleting a customer keeps the history of what was sent to them (customer_id set to null is not refused)
delete from public.customers where id = '7e000000-0000-4000-8000-0000000000cd';
select pg_temp.ok((select count(*) from public.sms_messages where metadata ->> 'dedupe_key' = 'zt5-sms-dan' and customer_id is null) = 1, 'deleting a customer keeps their text history');
-- 34: clearing a destination (erasure) is allowed
update public.email_messages set to_email = null where metadata ->> 'dedupe_key' = 'zt5-email-dan';
select pg_temp.ok(true, 'clearing a destination is allowed');
-- 35: moving a logged row to Business B is refused
select pg_temp.refused($q$update public.sms_messages set business_id = '7e000000-0000-4000-8000-00000000000b', customer_id = null
  where metadata ->> 'dedupe_key' = 'zt5-sms-owner-ok'$q$, 'DESTINATION_MISMATCH', 'moving A''s owner text to B');

-- 36-37: a failed text tried again under the same key: the log function only requeues the stored row, but the guard
-- runs on the attempted insert first, so a retry naming another destination is refused; the same destination requeues
update public.sms_messages set status = 'failed' where metadata ->> 'dedupe_key' = 'zt5-sms-owner-ok';
set local role service_role;
select pg_temp.refused($q$select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', null,
  '+15555550121', '+15555550131', 'zt5 body. Reply STOP to opt out.', 'zt5-sms-owner-ok', 'queued', '{}')$q$, 'DESTINATION_MISMATCH', 'a retry to B''s owner');
select pg_temp.ok((public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', null,
  '+15555550111', '+15555550131', 'zt5 body. Reply STOP to opt out.', 'zt5-sms-owner-ok', 'queued', '{}') ->> 'status') = 'queued', 'a retry to A''s owner is requeued');
reset role;

-- 38-40: exactly one address (zella_valid_email): a stored value holding two addresses matches itself but is refused,
-- for a customer and for a member's sign in email; the customer's one valid address still goes
insert into public.customers (id, business_id, first_name, email) values
 ('7e000000-0000-4000-8000-0000000000ce', '7e000000-0000-4000-8000-00000000000a', 'Eve', 'eve@example.com,mallory@example.test');
insert into auth.users (id, email, email_confirmed_at) values ('7e000000-0000-4000-8000-0000000000a3', 'two-a@example.com;x@example.test', now());
insert into public.business_members (business_id, user_id, role, status) values
 ('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000a3', 'admin', 'active');
set local role service_role;
select pg_temp.refused($q$select public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ce',
  'eve@example.com,mallory@example.test', null, 's', 't', null, 'zt5-email-two', 'dry_run', '{}')$q$, 'DESTINATION_MISMATCH', 'a customer email holding two addresses');
select pg_temp.refused($q$select public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', null,
  'two-a@example.com;x@example.test', null, 's', 't', null, 'zt5-email-two-member', 'queued', '{"to_owner": true}')$q$, 'DESTINATION_MISMATCH', 'a member sign in email holding two addresses');
select pg_temp.refused($q$select public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000ce',
  'eve@example.com', null, 's', 't', null, 'zt5-email-two-part', 'dry_run', '{}')$q$, 'DESTINATION_MISMATCH', 'one part of a two-address customer email');
reset role;

-- 41-43: only the foreign key's own cleanup (the customer row is gone) may clear customer_id; clearing it by hand on a
-- text to a customer is refused, also together with clearing the destination, and moving a row to another customer
-- while clearing the destination is refused
select pg_temp.refused($q$update public.sms_messages set customer_id = null where business_id = '7e000000-0000-4000-8000-00000000000a'
  and metadata ->> 'dedupe_key' = 'zt5-sms-ok'$q$, 'DESTINATION_MISMATCH', 'clearing the customer of a text by hand');
select pg_temp.refused($q$update public.sms_messages set customer_id = null, to_number = null where business_id = '7e000000-0000-4000-8000-00000000000a'
  and metadata ->> 'dedupe_key' = 'zt5-sms-ok'$q$, 'DESTINATION_MISMATCH', 'clearing the customer and the destination by hand');
select pg_temp.refused($q$update public.email_messages set to_email = null, customer_id = '7e000000-0000-4000-8000-0000000000ce'
  where business_id = '7e000000-0000-4000-8000-00000000000a' and metadata ->> 'dedupe_key' = 'zt5-email-ok'$q$, 'DESTINATION_MISMATCH', 'moving an email to another customer while clearing its destination');
-- 44: deleting a customer still keeps their message history (customer_id set to null by the foreign key)
insert into public.customers (id, business_id, first_name, phone) values
 ('7e000000-0000-4000-8000-0000000000cf', '7e000000-0000-4000-8000-00000000000a', 'Fay', '+15555550104');
set local role service_role;
select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000cf', '+15555550104', '+15555550131', 'zt5. Reply STOP to opt out.', 'zt5-sms-fay', 'queued', '{}');
reset role;
delete from public.customers where id = '7e000000-0000-4000-8000-0000000000cf';
select pg_temp.ok((select count(*) from public.sms_messages where metadata ->> 'dedupe_key' = 'zt5-sms-fay' and customer_id is null and to_number = '+15555550104') = 1,
  'deleting a customer keeps the text, customer cleared by the foreign key');

-- 45-49: a retry under an existing dedupe key is bound to that row's customer and destination: another customer of
-- the same business with their own number, the same customer with no customer named, and another active member's
-- number for a member text are each refused, and the stored row is unchanged; the exact retry is requeued
insert into public.customers (id, business_id, first_name, phone) values
 ('7e000000-0000-4000-8000-0000000000c1', '7e000000-0000-4000-8000-00000000000a', 'Gus', '+15555550105'),
 ('7e000000-0000-4000-8000-0000000000c2', '7e000000-0000-4000-8000-00000000000a', 'Hal', '+15555550106');
insert into auth.users (id, email, email_confirmed_at) values ('7e000000-0000-4000-8000-0000000000a4', 'admin-a@example.com', now());
insert into public.profiles (id, phone) values ('7e000000-0000-4000-8000-0000000000a4', '+15555550113') on conflict (id) do update set phone = excluded.phone;
insert into public.business_members (business_id, user_id, role, status) values
 ('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000a4', 'admin', 'active');
set local role service_role;
select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000c1', '+15555550105', '+15555550131', 'zt5. Reply STOP to opt out.', 'zt5-sms-retry-gus', 'queued', '{}');
select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', null, '+15555550111', '+15555550131', 'zt5. Reply STOP to opt out.', 'zt5-sms-retry-owner', 'queued', '{}');
reset role;
update public.sms_messages set status = 'failed' where metadata ->> 'dedupe_key' in ('zt5-sms-retry-gus', 'zt5-sms-retry-owner');
set local role service_role;
select pg_temp.refused($q$select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000c2',
  '+15555550106', '+15555550131', 'zt5. Reply STOP to opt out.', 'zt5-sms-retry-gus', 'queued', '{}')$q$, 'DESTINATION_MISMATCH', 'a retry for another customer of the business');
select pg_temp.refused($q$select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', null,
  '+15555550111', '+15555550131', 'zt5. Reply STOP to opt out.', 'zt5-sms-retry-gus', 'queued', '{}')$q$, 'DESTINATION_MISMATCH', 'a retry of a customer text with no customer, to a member');
select pg_temp.refused($q$select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', null,
  '+15555550113', '+15555550131', 'zt5. Reply STOP to opt out.', 'zt5-sms-retry-owner', 'queued', '{}')$q$, 'DESTINATION_MISMATCH', 'a retry of a member text to another member');
reset role;
select pg_temp.ok((select string_agg(coalesce(customer_id::text, '-') || ' ' || to_number || ' ' || status, ',' order by metadata ->> 'dedupe_key')
   from public.sms_messages where metadata ->> 'dedupe_key' in ('zt5-sms-retry-gus', 'zt5-sms-retry-owner'))
  = '7e000000-0000-4000-8000-0000000000c1 +15555550105 failed,- +15555550111 failed', 'the stored rows are unchanged after the refused retries');
set local role service_role;
select pg_temp.ok((public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000c1',
  '(555) 555-0105', '+15555550131', 'zt5. Reply STOP to opt out.', 'zt5-sms-retry-gus', 'queued', '{}') ->> 'status') = 'queued', 'the same customer and number (another format) is requeued');
-- 50: the same binding for email: a retry for another customer of the business is refused
insert into public.customers (id, business_id, first_name, email) values
 ('7e000000-0000-4000-8000-0000000000c3', '7e000000-0000-4000-8000-00000000000a', 'Ida', 'ida@example.com');
select pg_temp.refused($q$select public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000c3',
  'ida@example.com', null, 's', 't', null, 'zt5-email-ok', 'queued', '{}')$q$, 'DESTINATION_MISMATCH', 'an email retry for another customer of the business');
reset role;

-- 51-54: a stored message keeps its recipient. An email retried by update (sql/zella_business_email_send.sql writes
-- to_email = p_to on a failed row) to another valid recipient is refused, also in two steps; moving a text to another
-- customer of the business with the same number is refused; the exact same recipient still requeues
update public.email_messages set status = 'failed' where metadata ->> 'dedupe_key' = 'zt5-email-owner-ok';
select pg_temp.refused($q$update public.email_messages set to_email = 'admin-a@example.com', status = 'queued'
  where metadata ->> 'dedupe_key' = 'zt5-email-owner-ok'$q$, 'DESTINATION_MISMATCH', 'an owner email retried by update to another active member');
select pg_temp.refused($q$update public.email_messages set to_email = 'admin-a@example.com'
  where metadata ->> 'dedupe_key' = 'zt5-email-owner-ok'$q$, 'DESTINATION_MISMATCH', 'a failed owner email pointed at another member before its requeue');
insert into public.customers (id, business_id, first_name, phone) values
 ('7e000000-0000-4000-8000-0000000000c4', '7e000000-0000-4000-8000-00000000000a', 'Jo', '+15555550107'),
 ('7e000000-0000-4000-8000-0000000000c5', '7e000000-0000-4000-8000-00000000000a', 'Kim', '(555) 555-0107');
set local role service_role;
select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000c4', '+15555550107', '+15555550131', 'zt5. Reply STOP to opt out.', 'zt5-sms-jo', 'queued', '{}');
reset role;
select pg_temp.refused($q$update public.sms_messages set customer_id = '7e000000-0000-4000-8000-0000000000c5'
  where metadata ->> 'dedupe_key' = 'zt5-sms-jo'$q$, 'DESTINATION_MISMATCH', 'a text moved to another customer with the same number');
update public.email_messages set to_email = ' Owner-A@example.com', status = 'queued' where metadata ->> 'dedupe_key' = 'zt5-email-owner-ok';
select pg_temp.ok((select status from public.email_messages where metadata ->> 'dedupe_key' = 'zt5-email-owner-ok') = 'queued',
  'the same recipient (another case and spacing) still requeues by update');

-- 55-59: deleting a customer makes their still-queued messages unsendable: the foreign key clears customer_id and the
-- guard turns queued into blocked with the reason, destination kept; a sent message stays sent; requeueing the blocked
-- row is refused
insert into public.customers (id, business_id, first_name, phone, email) values
 ('7e000000-0000-4000-8000-0000000000c6', '7e000000-0000-4000-8000-00000000000a', 'Lee', '+15555550108', 'lee@example.com');
set local role service_role;
select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000c6', '+15555550108', '+15555550131', 'zt5. Reply STOP to opt out.', 'zt5-sms-lee-queued', 'queued', '{}');
select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000c6', '+15555550108', '+15555550131', 'zt5. Reply STOP to opt out.', 'zt5-sms-lee-sent', 'queued', '{}');
select public.zella_log_outbound_email('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-0000000000c6', 'lee@example.com', null, 's', 't', null, 'zt5-email-lee-queued', 'queued', '{}');
reset role;
update public.sms_messages set status = 'sent' where metadata ->> 'dedupe_key' = 'zt5-sms-lee-sent';
delete from public.customers where id = '7e000000-0000-4000-8000-0000000000c6';
select pg_temp.ok((select status || ' ' || coalesce(customer_id::text, '-') || ' ' || to_number || ' ' || coalesce(metadata ->> 'blocked_reason', '-')
   from public.sms_messages where metadata ->> 'dedupe_key' = 'zt5-sms-lee-queued') = 'blocked - +15555550108 customer_deleted',
  'a queued text of a deleted customer is blocked, reason kept, destination kept');
select pg_temp.ok((select status || ' ' || coalesce(customer_id::text, '-') || ' ' || to_email || ' ' || coalesce(metadata ->> 'blocked_reason', '-')
   from public.email_messages where metadata ->> 'dedupe_key' = 'zt5-email-lee-queued') = 'blocked - lee@example.com customer_deleted',
  'a queued email of a deleted customer is blocked, reason kept, destination kept');
select pg_temp.ok((select status || ' ' || coalesce(metadata ->> 'blocked_reason', '-') from public.sms_messages
   where metadata ->> 'dedupe_key' = 'zt5-sms-lee-sent') = 'sent -', 'a sent text of the deleted customer stays sent');
select pg_temp.refused($q$update public.sms_messages set status = 'queued' where metadata ->> 'dedupe_key' = 'zt5-sms-lee-queued'$q$,
  'DESTINATION_MISMATCH', 'requeueing the blocked text of a deleted customer');
select pg_temp.refused($q$update public.email_messages set status = 'queued' where metadata ->> 'dedupe_key' = 'zt5-email-lee-queued'$q$,
  'DESTINATION_MISMATCH', 'requeueing the blocked email of a deleted customer');

-- 60-63: a message's direction never changes: flipping an outgoing row to inbound (to move it to Business B and flip
-- it back) is refused at the first update and the row is unchanged; a direction flip alone is refused too; an inbound
-- row's own updates (receipts, notes) still pass
set local role service_role;
select public.zella_log_outbound_sms('7e000000-0000-4000-8000-00000000000a', null, '+15555550111', '+15555550131', 'zt5. Reply STOP to opt out.', 'zt5-sms-flip', 'queued', '{}');
reset role;
select pg_temp.refused($q$update public.sms_messages set direction = 'inbound', business_id = '7e000000-0000-4000-8000-00000000000b', to_number = '+15555550121'
  where metadata ->> 'dedupe_key' = 'zt5-sms-flip'$q$, 'DESTINATION_MISMATCH', 'an outgoing text flipped to inbound and moved to B');
select pg_temp.ok((select direction || ' ' || business_id || ' ' || to_number || ' ' || status from public.sms_messages where metadata ->> 'dedupe_key' = 'zt5-sms-flip')
  = 'outbound 7e000000-0000-4000-8000-00000000000a +15555550111 queued', 'the flipped row is unchanged');
select pg_temp.refused($q$update public.email_messages set direction = 'inbound' where metadata ->> 'dedupe_key' = 'zt5-email-ok'$q$,
  'DESTINATION_MISMATCH', 'an outgoing email flipped to inbound');
update public.sms_messages set metadata = coalesce(metadata, '{}'::jsonb) || '{"note": "zt5"}', updated_at = now()
 where business_id = '7e000000-0000-4000-8000-00000000000a' and direction = 'inbound' and message_body = 'STOP';
select pg_temp.ok((select metadata ->> 'note' from public.sms_messages where business_id = '7e000000-0000-4000-8000-00000000000a'
   and direction = 'inbound' and message_body = 'STOP') = 'zt5', 'an inbound row''s own update still passes');

-- 64: a message's business never changes: even when Business B's owner has the same number as A's owner, A's text
-- can't be moved to B (its content would become B's)
update public.profiles set phone = '+15555550111' where id = '7e000000-0000-4000-8000-0000000000b1';
select pg_temp.refused($q$update public.sms_messages set business_id = '7e000000-0000-4000-8000-00000000000b'
  where metadata ->> 'dedupe_key' = 'zt5-sms-flip'$q$, 'DESTINATION_MISMATCH', 'A''s text moved to B, whose owner shares the number');

select 'PASS ' || n || ' cases' from zt5_n;
rollback;
