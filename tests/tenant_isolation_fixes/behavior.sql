-- What the tenant isolation fixes of 22 Dec 2026 close, and what must go on working. Loaded by run.sh with every file
-- applied, over the three business fixture (tests/tenant_isolation/suite/fixture.sql). Rolled back at the end.
\set ON_ERROR_STOP on
begin;
\ir ../tenant_isolation/suite/fixture.sql
create temp table r (n serial, what text, ok boolean, got text) on commit drop;
grant all on r to public; grant all on sequence r_n_seq to public;
create function pg_temp.t(p_what text, p_ok boolean, p_got text default null) returns void language sql as $$ insert into r (what, ok, got) values (p_what, coalesce(p_ok, false), p_got) $$;
create function pg_temp.err(p_sql text) returns text language plpgsql as $$ begin execute p_sql; return 'no error'; exception when others then return sqlstate || ' ' || sqlerrm; end $$;
create function pg_temp.biz(b text) returns uuid language sql as $$ select ('7e000000-0000-4000-8000-00000000000' || b)::uuid $$;
create function pg_temp.outs(p_phone text) returns text language sql as $$
  select coalesce(string_agg(distinct right(business_id::text, 1), '' order by right(business_id::text, 1)), '-') from public.contact_consents
   where phone_digits = right(regexp_replace(p_phone, '\D', '', 'g'), 10) and channel = 'sms' and status = 'opted_out' $$;
create function pg_temp.text_in(b text, k text, p jsonb) returns jsonb language sql as $$
  select public.zella_ingest_event(pg_temp.biz(b), 'message.received', 'telnyx', k, '{"channel": "sms"}'::jsonb || p) $$;
-- a Zella Voice owner, who sets the shared number the one way it can be set
insert into auth.users (id, email, email_confirmed_at) values ('7e000000-0000-4000-8000-000000000801', 'zv-1@example.com', now());
insert into auth.identities (id, user_id, provider, email, identity_data) values (gen_random_uuid(), '7e000000-0000-4000-8000-000000000801', 'email', 'zv-1@example.com', '{"email":"zv-1@example.com","email_verified":true}');
insert into public.platform_admins (user_id, role, is_active) values ('7e000000-0000-4000-8000-000000000801', 'zella_owner', true);
select public.zella_admin_sender_setting_save('7e000000-0000-4000-8000-000000000801', 'sms_from_number', '+15555550199', 'tenant isolation test number') is not null;

-- ---- F-07 and F-11: texts
do $$ declare x jsonb; y jsonb; n int; begin
  x := pg_temp.text_in('a', 'zti-own-0001', '{"from": "+15555550301", "to": "+15555550111", "body": "STOP"}');
  perform pg_temp.t('F-07 a text to the business''s own number is stored for it as before', not (x ? 'quarantined')
    and exists (select 1 from public.automation_events where id = (x ->> 'id')::uuid and business_id = pg_temp.biz('a')), x::text);
  perform public.zella_route_inbound_sms_event((x ->> 'id')::uuid);
  perform pg_temp.t('F-07 and its STOP counts for that business only', pg_temp.outs('+15555550301') = 'a', pg_temp.outs('+15555550301'));

  x := pg_temp.text_in('b', 'zti-forged-0001', '{"from": "+15555550302", "to": "+15555550111", "body": "START"}');
  perform pg_temp.t('F-07 a START sent to A but named B''s is kept, and changes nobody', x ->> 'reason' = 'business_mismatch' and not exists (select 1 from public.contact_consents where phone_digits = '5555550302')
    and not exists (select 1 from public.automation_events where idempotency_key = 'zti-forged-0001'), x::text);
  perform pg_temp.t('F-07 the mismatch is recorded with A as the trusted business', exists (select 1 from public.tenant_mismatches where trusted_business_id = pg_temp.biz('a')
    and other_business_id = pg_temp.biz('b') and function_name = 'zella_ingest_event' and reason = 'provider_mapping_mismatch'));

  x := pg_temp.text_in('b', 'zti-forged-0002', '{"from": "+15555550303", "to": "+15555550111", "body": "Stop"}');
  y := pg_temp.text_in('b', 'zti-forged-0002', '{"from": "+15555550303", "to": "+15555550111", "body": "Stop"}');
  select count(*) into n from public.contact_consents where phone_digits = '5555550303';
  perform pg_temp.t('F-07 a STOP sent to A but named B''s counts for A, once', pg_temp.outs('+15555550303') = 'a' and n = 2 and (y ->> 'duplicate')::boolean, x::text || y::text || n);
  perform pg_temp.t('F-11 a STOP that was recorded is kept without the whole number', (select sender from public.quarantined_events where id = (x ->> 'id')::uuid) = '…0303');
  x := pg_temp.text_in('c', 'zti-forged-0002', '{"from": "+15555550304", "to": "+15555550111", "body": "STOP"}');
  perform pg_temp.t('F-07 the same key from another named business is another event', pg_temp.outs('+15555550304') = 'a', x::text);

  x := pg_temp.text_in('b', 'zti-unknown-001', '{"from": "+15555550305", "to": "+15555550998", "body": "STOP"}');
  perform pg_temp.t('F-11 a STOP to a number nobody owns is kept with its sender, for no business', x ->> 'reason' = 'unknown_number' and pg_temp.outs('+15555550305') = '-'
    and exists (select 1 from public.quarantined_events where id = (x ->> 'id')::uuid and sender = '+15555550305' and stop_keyword = 'STOP'), x::text);
  perform pg_temp.t('F-11 and it raises an urgent alert with no part of the number', exists (select 1 from public.platform_alerts where kind = 'event_quarantined' and severity = 'urgent'
    and meta ->> 'quarantine_id' = x ->> 'id' and to_jsonb(platform_alerts)::text not like '%0305%'));
  x := pg_temp.text_in('b', 'zti-unknown-002', '{"from": "+15555550306", "to": "+15555550998", "body": "my secret text"}');
  perform pg_temp.t('F-11 another text is kept with a masked sender and no message text', exists (select 1 from public.quarantined_events q where id = (x ->> 'id')::uuid
    and sender = '…0306' and to_jsonb(q)::text not like '%secret%'), x::text);
  x := pg_temp.text_in('b', 'zti-noto-0001', '{"from": "+15555550307", "body": "STOP"}');
  perform pg_temp.t('F-07 a STOP with no receiving number is kept and alerted', x ->> 'reason' = 'no_receiving_number'
    and exists (select 1 from public.platform_alerts where meta ->> 'quarantine_id' = x ->> 'id' and severity = 'urgent'), x::text);

  update public.businesses set cancelled_at = now(), is_active = false where id = pg_temp.biz('c');
  x := pg_temp.text_in('c', 'zti-closed-0001', '{"from": "+15555550308", "to": "+15555550113", "body": "STOP"}');
  perform pg_temp.t('F-07 a STOP to a closed business''s number still counts', pg_temp.outs('+15555550308') = 'c', x::text);
  perform pg_temp.t('F-07 any other text to it is refused as before', pg_temp.err($q$select pg_temp.text_in('c', 'zti-closed-0002', '{"from": "+15555550308", "to": "+15555550113", "body": "hello"}')$q$) like '%BUSINESS_NOT_AVAILABLE%');
  update public.businesses set cancelled_at = null, is_active = true where id = pg_temp.biz('c');
end $$;
-- the shared number
insert into public.customers (id, business_id, first_name, phone) values ('7e000000-0000-4000-8000-0000000009d1', pg_temp.biz('a'), 'Shared', '+15555550310');
insert into public.sms_messages (business_id, customer_id, direction, status, from_number, to_number, message_body, created_at)
values (pg_temp.biz('a'), '7e000000-0000-4000-8000-0000000009d1', 'outbound', 'sent', '+15555550199', '+15555550310', 'x', now() - interval '3 days');
do $$ declare x jsonb; begin
  x := pg_temp.text_in('a', 'zti-shared-0001', '{"from": "+15555550310", "to": "+15555550199", "body": "CONFIRM"}');
  perform pg_temp.t('F-07 a reply to the shared number goes to the business that texted the person, as before', not (x ? 'quarantined'), x::text);
  x := pg_temp.text_in('b', 'zti-shared-0002', '{"from": "+15555550310", "to": "+15555550199", "body": "START"}');
  perform pg_temp.t('F-07 not to a business that never texted them', x ->> 'reason' = 'shared_number' and not exists (select 1 from public.contact_consents where phone_digits = '5555550310'), x::text);
  x := pg_temp.text_in('b', 'zti-shared-0003', '{"from": "+15555550310", "to": "+15555550199", "body": "STOP"}');
  perform public.zella_route_inbound_sms_event((x ->> 'id')::uuid);
  perform pg_temp.t('F-07 a STOP to the shared number still reaches every business that texted them', position('a' in pg_temp.outs('+15555550310')) > 0, pg_temp.outs('+15555550310'));
  x := public.zella_ingest_event('7e000000-0000-4000-8000-0000000000ff', 'message.received', 'telnyx', 'zti-shared-0004', '{"channel": "sms", "from": "+15555550310", "to": "+15555550199", "body": "STOP"}');
  perform pg_temp.t('F-07 a STOP to the shared number naming an unknown business is not lost', x ->> 'action' = 'opted_out', x::text);
  x := public.zella_ingest_event(pg_temp.biz('b'), 'customer.created', 'website', 'zti-other-0001', '{}');
  perform pg_temp.t('other events are stored exactly as before', x = jsonb_build_object('id', x -> 'id', 'duplicate', false), x::text);
end $$;
set local role service_role;
do $$ begin
  perform pg_temp.t('F-07 the server''s key can''t hand a text to any business it names', pg_temp.err($q$select public.zella_handle_inbound_sms_keyword('7e000000-0000-4000-8000-00000000000b', '+15555550320', 'STOP')$q$) like '42501%');
  perform public.zella_receive_inbound_sms('+15555550112', '+15555550321', 'STOP', 'zti-rcv-1');
  perform public.zella_receive_inbound_sms('+15555550997', '+15555550322', 'STOP', 'zti-rcv-2');
end $$;
reset role;
select pg_temp.t('F-07 the number-bound entry still works for the server''s key', pg_temp.outs('+15555550321') = 'b', pg_temp.outs('+15555550321'));
select pg_temp.t('F-11 and a STOP it can''t place is kept', exists (select 1 from public.quarantined_events where raw_ref = 'zti-rcv-2' and sender = '+15555550322'));

-- ---- F-11: calls and email
do $$ declare x text; n int; begin
  x := public.zella_record_inbound_call('zti-call-1', '+15555550996', 'nobody', '+15555550330', now(), now(), 20, 'x', 's', null, null);
  perform pg_temp.t('F-11 a call to an unknown number is kept, caller masked', x = 'unknown_business' and exists (select 1 from public.quarantined_events where raw_ref = 'zti-call-1' and reason = 'unknown_number' and sender = '…0330'), x);
  update public.businesses set suspended_at = now() where id = pg_temp.biz('b');
  x := public.zella_record_inbound_call('zti-call-2', '+15555550112', null, '+15555550331', now(), now(), 20, 'x', 's', null, null);
  perform pg_temp.t('F-11 a call to a suspended business''s own number is refused as before, not quarantined', x = 'unknown_business' and not exists (select 1 from public.quarantined_events where raw_ref = 'zti-call-2'), x);
  update public.businesses set suspended_at = null where id = pg_temp.biz('b');
  x := public.zella_record_inbound_call('zti-call-3', '+15555550111', null, '+15555550332', now(), now(), 20, 'x', 's', null, null);
  perform pg_temp.t('F-11 a call to a known number is recorded as before', x = 'recorded', x);
  for i in 1..600 loop perform public.zella_quarantine_event('flood', 'message.received', 'zti-flood-' || i, 'unknown_number'); end loop;
  select count(*) into n from public.quarantined_events where provider = 'flood';
  perform public.zella_quarantine_event('flood', 'message.received', 'zti-flood-stop', 'unknown_number', null, '+15555550333', 'STOP');
  perform pg_temp.t('F-11 a flood is capped and counted, and a STOP still gets in', n = 500 and exists (select 1 from public.quarantined_events where raw_ref = 'zti-flood-stop')
    and (select occurrences from public.platform_alerts where kind = 'event_quarantined' and dedupe_key = 'flood:unknown_number') = 600, n::text);
end $$;
set local role authenticated; select pg_temp.zti_as('7e000000-0000-4000-8000-0000000000a1');
do $$ begin perform pg_temp.t('F-11 no signed in person reads the quarantine', pg_temp.err('select 1 from public.quarantined_events') like '42501%'); end $$;
reset role;
set local role service_role;
do $$ begin perform pg_temp.t('F-11 nor the server''s key', pg_temp.err('select 1 from public.quarantined_events') like '42501%'
  and pg_temp.err($q$select public.zella_quarantine_event('x', 'a.b', 'c', 'd')$q$) like '42501%'); end $$;
reset role;

-- ---- F-10: lists of ids and the links with no key
insert into public.restaurant_tables (id, business_id, name, max_party) select ('7e000000-0000-4000-8000-000000000e' || b || n)::uuid, pg_temp.biz(b), 'T' || n, 4 from unnest(array['a', 'b']) b, generate_series(1, 2) n;
insert into public.resources (id, business_id, name, kind) select ('7e000000-0000-4000-8000-000000000f' || b || '1')::uuid, pg_temp.biz(b), 'Room', 'room' from unnest(array['a', 'b']) b;
insert into public.staff_members (id, business_id, name) select ('7e000000-0000-4000-8000-0000000005f' || b)::uuid, pg_temp.biz(b), 'Staff' from unnest(array['a', 'b']) b;
do $$ declare e text; c text; begin
  foreach c in array array[
    'insert into public.table_combinations (business_id, table_ids, min_party, max_party) values (''7e000000-0000-4000-8000-00000000000a'', array[''7e000000-0000-4000-8000-000000000ea1'', ''7e000000-0000-4000-8000-000000000e%s2'']::uuid[], 2, 8)',
    'insert into public.recurring_plans (business_id, title, frequency, weekday, start_at, starts_on, resource_ids) values (''7e000000-0000-4000-8000-00000000000a'', ''x'', ''weekly'', 1, ''09:00'', current_date, array[''7e000000-0000-4000-8000-000000000f%s1'']::uuid[])',
    'insert into public.appointments (business_id, title, start_time, end_time, table_ids) values (''7e000000-0000-4000-8000-00000000000a'', ''x'', now() + interval ''9 days'', now() + interval ''9 days 1 hour'', array[''7e000000-0000-4000-8000-000000000e%s1'']::uuid[])',
    'insert into public.followup_tasks (business_id, customer_id, call_id, kind, channel, due_at) values (''7e000000-0000-4000-8000-00000000000a'', ''7e000000-0000-4000-8000-0000000000ca'', ''7e000000-0000-4000-8000-0000000001c%s'', ''reply_help'', ''sms'', now())'] loop
    e := pg_temp.err(format(c, 'b')); perform pg_temp.t('F-10 refused: ' || split_part(split_part(c, 'public.', 2), ' ', 1) || ' naming B''s', e like '23514 TENANT_MISMATCH%', e);
    e := pg_temp.err(format(c, 'a')); perform pg_temp.t('F-10 allowed: ' || split_part(split_part(c, 'public.', 2), ' ', 1) || ' naming its own', e = 'no error', e);
  end loop;
end $$;
select pg_temp.t('F-10 every link between two business tables has a key with the business in it, except keys on business_id itself and the guarded Help chat link',
  coalesce(string_agg(c.conrelid::regclass || '.' || a.attname, ',' order by c.conrelid::regclass::text, a.attname), '') = 'support_chats.application_id',
  string_agg(c.conrelid::regclass || '.' || a.attname, ',' order by c.conrelid::regclass::text, a.attname))
  from pg_constraint c join pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
 where c.contype = 'f' and cardinality(c.conkey) = 1 and c.conparentid = 0 and c.confrelid <> 'public.businesses'::regclass and a.attname <> 'business_id'
   and exists (select 1 from pg_attribute x where x.attrelid = c.conrelid and x.attname = 'business_id' and not x.attisdropped)
   and exists (select 1 from pg_attribute x where x.attrelid = c.confrelid and x.attname = 'business_id' and not x.attisdropped)
   and not exists (select 1 from pg_constraint d where d.contype = 'f' and d.conrelid = c.conrelid and d.confrelid = c.confrelid and d.convalidated
                     and cardinality(d.conkey) = 2 and a.attnum = any (d.conkey));

-- the server's links: another business's record is refused, its own kept; a deleted record empties the link or takes the marker
insert into public.website_forms (id, business_id, name, public_key) select ('7e000000-0000-4000-8000-000000000b1' || b)::uuid, pg_temp.biz(b), 'Form', 'zti-form-key-' || b from unnest(array['a', 'b']) b;
insert into public.on_call_shifts (id, business_id, staff_id, kind, weekday, starts, ends) select ('7e000000-0000-4000-8000-000000000b2' || b)::uuid, pg_temp.biz(b), ('7e000000-0000-4000-8000-0000000005f' || b)::uuid, 'weekly', 1, '09:00', '17:00' from unnest(array['a', 'b']) b;
insert into public.email_messages (id, business_id, direction, status, from_email, to_email, subject) values ('7e000000-0000-4000-8000-000000000b3b', pg_temp.biz('b'), 'inbound', 'received', 'x@example.com', 'y@example.com', 'x');
do $$ declare e text; begin
  e := pg_temp.err($q$insert into public.email_events (provider_event_id, type, business_id, email_message_id) values ('zti-ev', 'delivered', '7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-000000000b3b')$q$);
  perform pg_temp.t('F-10 the server can''t file B''s email under A', e like '23503%email_events_email_message_id_fkey_same_biz%', e);
  e := pg_temp.err($q$insert into public.email_events (provider_event_id, type, business_id, email_message_id) values ('zti-ev2', 'delivered', '7e000000-0000-4000-8000-00000000000b', '7e000000-0000-4000-8000-000000000b3b')$q$);
  perform pg_temp.t('F-10 but it can under B', e = 'no error', e);
  delete from public.email_messages where id = '7e000000-0000-4000-8000-000000000b3b';
  perform pg_temp.t('F-10 deleting the email empties the link and keeps the row', exists (select 1 from public.email_events where provider_event_id = 'zti-ev2' and email_message_id is null and business_id is not null));
  e := pg_temp.err($q$insert into public.lead_submissions (business_id, form_id, kind, channel, status) values ('7e000000-0000-4000-8000-00000000000a', '7e000000-0000-4000-8000-000000000b1b', 'lead', 'website', 'failed')$q$);
  perform pg_temp.t('F-10 A''s lead can''t name B''s form', e like '23503%lead_submissions_form_id_fkey_same_biz%', e);
  insert into public.on_call_reminders_sent (shift_id, starts_at) values ('7e000000-0000-4000-8000-000000000b2a', now());
  delete from public.on_call_shifts where id = '7e000000-0000-4000-8000-000000000b2a';
  perform pg_temp.t('F-10 a deleted shift takes its sent marker with it', not exists (select 1 from public.on_call_reminders_sent where shift_id = '7e000000-0000-4000-8000-000000000b2a'));
end $$;

-- sign-up rows that may have no business yet
insert into public.signup_applications (id, user_id, business_id, status) values
  ('7e000000-0000-4000-8000-00000000aa01', '7e000000-0000-4000-8000-0000000000a1', pg_temp.biz('a'), 'declined'), ('7e000000-0000-4000-8000-00000000aa0b', '7e000000-0000-4000-8000-0000000000b1', pg_temp.biz('b'), 'started');
set local session_replication_role = replica;   -- only for this one made up row: B's checkout, without building B a whole plan
insert into public.billing_checkouts (id, business_id, business_plan_id, mode, first_amount_minor, setup_fee_minor, idempotency_key)
values ('7e000000-0000-4000-8000-00000000ab0b', pg_temp.biz('b'), gen_random_uuid(), 'pay', 100, 0, 'zti-checkout-b');
set local session_replication_role = origin;
do $$ declare e text; c text; begin
  foreach c in array array['''7e000000-0000-4000-8000-00000000000a''', 'null'] loop
    e := pg_temp.err(format('insert into public.support_chats (user_id, business_id, application_id) values (%L, %s, %L)', '7e000000-0000-4000-8000-0000000000a1', c, '7e000000-0000-4000-8000-00000000aa0b'));
    perform pg_temp.t('F-10 a Help chat can''t name another person''s application (its business: ' || c || ')', e like '23514 TENANT_MISMATCH%', e);
  end loop;
  insert into public.support_chats (id, user_id, application_id, business_id) values ('7e000000-0000-4000-8000-00000000aa0c', '7e000000-0000-4000-8000-0000000000a1', '7e000000-0000-4000-8000-00000000aa01', pg_temp.biz('a'));
  insert into public.signup_applications (id, user_id, status) values ('7e000000-0000-4000-8000-00000000aa02', '7e000000-0000-4000-8000-0000000000a1', 'started');
  e := pg_temp.err($q$select public.zella_support_chat_bind('7e000000-0000-4000-8000-00000000aa0c')$q$);
  perform pg_temp.t('F-10 a chat still follows its person to a new application that has no business yet', e = 'no error'
    and (select application_id = '7e000000-0000-4000-8000-00000000aa02' and business_id = pg_temp.biz('a') from public.support_chats where id = '7e000000-0000-4000-8000-00000000aa0c'), e);
  e := pg_temp.err($q$update public.signup_applications set hold_checkout_id = '7e000000-0000-4000-8000-00000000ab0b' where id = '7e000000-0000-4000-8000-00000000aa02'$q$);
  perform pg_temp.t('F-10 an application with no business can''t hold a card on anyone''s checkout', e like '23514%signup_applications_hold_has_business%', e);
  e := pg_temp.err($q$update public.signup_applications set business_id = '7e000000-0000-4000-8000-00000000000a', hold_checkout_id = '7e000000-0000-4000-8000-00000000ab0b' where id = '7e000000-0000-4000-8000-00000000aa01'$q$);
  perform pg_temp.t('F-10 nor one with a business on another''s', e like '23503%signup_applications_hold_checkout_id_fkey_same_biz%', e);
  e := pg_temp.err($q$insert into public.signup_provision_jobs (application_id, business_id, steps, approved_by) values ('7e000000-0000-4000-8000-00000000aa02', '7e000000-0000-4000-8000-00000000000b', '[]', '7e000000-0000-4000-8000-000000000801')$q$);
  perform pg_temp.t('F-10 a set up job can''t name an application of no business or another''s', e like '23503%signup_provision_jobs_application_id_fkey_same_biz%', e);
end $$;

-- ---- kept events: erasure and age (PRV-4, PRV-5)
insert into public.customers (id, business_id, first_name, phone, email) values ('7e000000-0000-4000-8000-000000000c0a', pg_temp.biz('a'), 'Erin', '+1 (555) 555-0340', 'erin@example.com');
do $$ declare x jsonb; y jsonb; z jsonb; n int; begin
  x := pg_temp.text_in('a', 'zti-erase-0001', '{"from": "+15555550340", "to": "+15555550998", "body": "STOP"}');
  y := pg_temp.text_in('b', 'zti-erase-0002', '{"from": "+15555550340", "to": "+15555550998", "body": "STOP"}');
  insert into public.sensitive_approvals (business_id, action, entity_id, status, requested_by, decided_by, decided_at, expires_at)
  values (pg_temp.biz('a'), 'erase_customer', '7e000000-0000-4000-8000-000000000c0a', 'approved', '7e000000-0000-4000-8000-0000000000a2', '7e000000-0000-4000-8000-0000000000a1', now(), now() + interval '1 day');
  perform pg_temp.zti_as('7e000000-0000-4000-8000-0000000000a1');
  perform public.zella_erase_customer(pg_temp.biz('a'), '7e000000-0000-4000-8000-000000000c0a');
  perform set_config('request.jwt.claims', '', true);
  perform pg_temp.t('F-11 erasing a person clears their number from A''s kept events', (select sender from public.quarantined_events where id = (x ->> 'id')::uuid) is null);
  perform pg_temp.t('F-11 and their waiting STOP counts for A first', pg_temp.outs('+15555550340') = 'a', pg_temp.outs('+15555550340'));
  perform pg_temp.t('F-11 what they sent about B is not A''s to erase', (select sender from public.quarantined_events where id = (y ->> 'id')::uuid) = '+15555550340');
  update public.quarantined_events set last_seen_at = now() - interval '91 days' where id in ((x ->> 'id')::uuid, (y ->> 'id')::uuid);
  insert into public.legal_holds (business_id, reason, placed_by) values (pg_temp.biz('b'), 'zti hold for the test', '7e000000-0000-4000-8000-000000000801');
  select count(*) into n from public.quarantined_events;
  x := to_jsonb(public.zella_quarantine_sweep());
  perform pg_temp.t('F-11 a kept event goes after 90 days, a newer one and one on a legal hold stay', x = '1' and (select count(*) from public.quarantined_events) = n - 1
    and exists (select 1 from public.quarantined_events where id = (y ->> 'id')::uuid), n::text);
end $$;

-- ---- F-20
insert into public.integrations (id, business_id, provider, integration_type, status) select ('7e000000-0000-4000-8000-0000000008d' || b)::uuid, pg_temp.biz(b), 'shopify', 'store', 'active' from unnest(array['a', 'b']) b;
do $$ declare e text; begin
  e := pg_temp.err($q$select public.zella_store_lookup_log('7e000000-0000-4000-8000-00000000000a', 'zti', '7e000000-0000-4000-8000-0000000008db', 'store_unauthorized', false, 'x')$q$);
  perform pg_temp.t('F-20 A''s lookup can''t touch B''s connection, and logs nothing', e like '%INTEGRATION_BUSINESS_MISMATCH' and not exists (select 1 from public.ai_tool_calls where provider_call_id = 'zti'), e);
  insert into public.store_lookup_guards (business_id, provider_call_id, reservation_id) values (pg_temp.biz('a'), 'zti-l', '7e000000-0000-4000-8000-0000000008e1');
end $$;
set local role service_role;
do $$ begin perform public.zella_store_lookup_finish('7e000000-0000-4000-8000-00000000000a', 'zti-l', '7e000000-0000-4000-8000-0000000008da', 'store_error', false, 'x', '7e000000-0000-4000-8000-0000000008e1'); end $$;
reset role;
select pg_temp.t('F-20 the server''s own path still logs A''s lookup on A''s connection', (select error_count from public.integrations where id = '7e000000-0000-4000-8000-0000000008da') = 1);

-- ---- F-23
insert into auth.users (id, email, email_confirmed_at) select ('7e000000-0000-4000-8000-0000000007' || n)::uuid, 'role-' || n || '@example.com', now() from unnest(array['01', '02', '03', '04']) n;
insert into auth.identities (id, user_id, provider, email, identity_data) select gen_random_uuid(), id, 'email', email, jsonb_build_object('email', email, 'email_verified', true) from auth.users where email like 'role-%';
insert into auth.sessions (id, user_id, created_at, updated_at) select ('7e000000-0000-4000-8000-0000000017' || right(id::text, 2))::uuid, id, now(), now() from auth.users where email like 'role-%';
insert into public.business_members (business_id, user_id, role, status) values (pg_temp.biz('a'), '7e000000-0000-4000-8000-000000000701', 'owner', 'suspended'),
  (pg_temp.biz('a'), '7e000000-0000-4000-8000-000000000702', 'admin', 'suspended'), (pg_temp.biz('a'), '7e000000-0000-4000-8000-000000000703', 'staff', 'suspended');
set local role authenticated; select pg_temp.zti_as('7e000000-0000-4000-8000-0000000000a1');
do $$ declare c text; begin
  foreach c in array array['01:viewer', '01:admin', '02:viewer'] loop
    perform pg_temp.t('F-23 can''t invite ' || c, pg_temp.err(format('select public.zella_invite_staff(%L, %L, %L, %L)', pg_temp.biz('a'), 'role-' || split_part(c, ':', 1) || '@example.com', 'x', split_part(c, ':', 2))) like '%MEMBER_ROLE_PROTECTED');
  end loop;
  foreach c in array array['02:admin', '03:manager', '04:viewer'] loop
    perform pg_temp.t('F-23 can still invite ' || c, pg_temp.err(format('select public.zella_invite_staff(%L, %L, %L, %L)', pg_temp.biz('a'), 'role-' || split_part(c, ':', 1) || '@example.com', 'x', split_part(c, ':', 2))) = 'no error');
  end loop;
end $$;
reset role;
-- invitations that were already out before the fix
insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, invited_at, expires_at) values
  (pg_temp.biz('a'), 'role-01@example.com', 'x', '7e000000-0000-4000-8000-0000000000a1', 'sent', 'viewer', now(), now() + interval '5 days');
update public.business_invitations i set status = 'sent', auth_user_id = u.id from auth.users u where lower(u.email) = lower(i.email) and i.email like 'role-%';
create function pg_temp.accept(n text) returns jsonb language plpgsql as $$ begin
  perform set_config('request.jwt.claims', format('{"sub":"7e000000-0000-4000-8000-0000000007%s","role":"authenticated","email":"role-%s@example.com","session_id":"7e000000-0000-4000-8000-0000000017%s","amr":[{"method":"magiclink"}]}', n, n, n), true);
  return public.zella_accept_staff_invitations_v2(); end $$;
set local role authenticated;
do $$ declare a jsonb; b jsonb; c jsonb; d jsonb; begin
  a := pg_temp.accept('01'); b := pg_temp.accept('02'); c := pg_temp.accept('03'); d := pg_temp.accept('04');
  perform pg_temp.t('F-23 an older invitation can''t change the owner''s role, and says so', a ->> 'accepted' = '0' and a::text like '%MEMBER_ROLE_PROTECTED%', a::text);
  perform pg_temp.t('F-23 a suspended Admin invited as Admin, a staff member and a new person can accept', b ->> 'accepted' = '1' and c ->> 'accepted' = '1' and d ->> 'accepted' = '1', b::text || c::text || d::text);
end $$;
reset role;
select pg_temp.t('F-23 the roles are right', string_agg(right(user_id::text, 1) || role || ':' || status, ',' order by user_id) = '1owner:suspended,2admin:active,3manager:active,4viewer:active', string_agg(role || ':' || status, ',' order by user_id))
  from public.business_members where user_id::text like '7e000000-0000-4000-8000-00000000070%';

-- ---- F-18
insert into auth.users (id, email, email_confirmed_at) values ('7e000000-0000-4000-8000-000000000802', 'left@example.com', now());
insert into public.business_members (business_id, user_id, role, status) values (pg_temp.biz('a'), '7e000000-0000-4000-8000-000000000802', 'staff', 'active');
delete from public.business_members where user_id = '7e000000-0000-4000-8000-000000000802';
insert into public.audit_logs (business_id, user_id, action, entity_type, new_data) values
  (pg_temp.biz('a'), '7e000000-0000-4000-8000-000000000801', 'zti.staff', 'zti', '{"m": "MARK-STAFF"}'), (pg_temp.biz('a'), null, 'platform.alert_open', 'zti', '{"m": "MARK-PLATFORM"}'),
  (pg_temp.biz('a'), '7e000000-0000-4000-8000-0000000000a1', 'zti.owner', 'zti', '{"m": "MARK-OWNER"}'), (pg_temp.biz('a'), null, 'zti.system', 'zti', '{"m": "MARK-SYSTEM"}'),
  (pg_temp.biz('a'), '7e000000-0000-4000-8000-000000000802', 'zti.left', 'zti', '{"m": "MARK-LEFT"}'), (pg_temp.biz('b'), '7e000000-0000-4000-8000-0000000000b1', 'zti.b', 'zti', '{"m": "MARK-B"}');
insert into public.business_export_jobs (id, business_id, business_name, status, requested_by, request_reason, claim_token) values
  ('7e000000-0000-4000-8000-0000000008f1', pg_temp.biz('a'), 'Business A', 'running', '7e000000-0000-4000-8000-000000000801', 'zti', '7e000000-0000-4000-8000-0000000008f2');
do $$ declare x text; n int := 0; tb text; bad text := ''; begin
  x := public.zella_export_rows('7e000000-0000-4000-8000-0000000008f1', '7e000000-0000-4000-8000-0000000008f2', 'audit_logs', null, 1000)::text;
  perform pg_temp.t('F-18 the export''s audit log has the business''s own entries, also of someone who left, and none of ours or of B', x like '%MARK-OWNER%' and x like '%MARK-SYSTEM%' and x like '%MARK-LEFT%'
    and x not like '%MARK-STAFF%' and x not like '%MARK-PLATFORM%' and x not like '%MARK-B%', left(x, 300));
  foreach tb in array public.zella_export_tables() loop
    begin perform public.zella_export_rows('7e000000-0000-4000-8000-0000000008f1', '7e000000-0000-4000-8000-0000000008f2', tb, null, 10); n := n + 1;
    exception when others then bad := bad || tb || ': ' || sqlerrm || '; '; end;
  end loop;
  perform pg_temp.t('F-18 every table on the list can be read for an export', bad = '' and n > 100, n || ' ' || bad);
end $$;

-- ---- F-19
create function pg_temp.reads() returns text language sql security definer as $$ select coalesce(string_agg(coalesce(right(business_id::text, 1), '-') || ':' || (new_data ->> 'view') || coalesce(':' || (new_data ->> 'searched_by'), ''), ',' order by created_at, new_data ->> 'view'), '')
  from public.audit_logs where action = 'platform.business_data_viewed' $$;
set local role authenticated; select pg_temp.zti_as('7e000000-0000-4000-8000-000000000801');
do $$ declare s text; begin
  perform public.zella_admin_calls(null, null, null);
  perform pg_temp.t('F-19 a list over every business writes nothing', pg_temp.reads() = '', pg_temp.reads());
  perform public.zella_admin_calls(null, null, pg_temp.biz('a')); perform public.zella_admin_calls(null, null, pg_temp.biz('a'), p_offset => 25);
  perform public.zella_admin_messages('sms', null, null, pg_temp.biz('b')); perform public.zella_admin_runs(null, pg_temp.biz('a')); perform public.zella_admin_automations(p_business => pg_temp.biz('a'));
  perform public.zella_admin_platform_emails(pg_temp.biz('a')); perform public.zella_admin_call_usage(pg_temp.biz('a'));
  perform public.zella_admin_messages('email', p_q => 'ann.private@example.com'); perform public.zella_admin_calls(p_q => '555-0101');
  s := pg_temp.reads();
  perform pg_temp.t('F-19 one business''s calls, messages, runs, automations, emails and usage, and a search by a number or email, each leave one entry',
    (select count(*) from unnest(string_to_array(s, ',')) x) = 8 and s like '%a:calls%' and s like '%b:messages%' and s like '%a:automation_runs%' and s like '%a:automations%' and s like '%a:platform_emails%'
      and s like '%a:call_usage%' and s like '%-:messages:email%' and s like '%-:calls:number%', s);
end $$;
do $$ begin
  perform public.zella_admin_calls(null, null, pg_temp.biz('a'), p_q => 'x'); perform public.zella_admin_calls(null, null, pg_temp.biz('a'), p_direction => 'inbound');
  perform pg_temp.t('F-19 opening the same list again the same day adds nothing', (select count(*) from unnest(string_to_array(pg_temp.reads(), ',')) x) = 8, pg_temp.reads());
end $$;
select pg_temp.zti_as('7e000000-0000-4000-8000-0000000000a1');
do $$ declare l jsonb; begin
  select jsonb_agg(e) into l from jsonb_array_elements(public.zella_security_log(pg_temp.biz('a'))) e where e ->> 'action' = 'platform.business_data_viewed';
  perform pg_temp.t('F-19 A''s owner sees that Zella Voice looked, at which list, without a staff email', jsonb_array_length(l) = 5 and l::text not like '%zv-1@%'
    and exists (select 1 from jsonb_array_elements(l) e where e ->> 'who' = 'Zella Voice' and e ->> 'view' = 'calls'), l::text);
end $$;
do $$ begin perform pg_temp.t('F-19 a member who isn''t Zella Voice staff is refused, and nothing is written', pg_temp.err($q$select public.zella_admin_calls(null, null, '7e000000-0000-4000-8000-00000000000b')$q$) like '%NOT_ALLOWED' and pg_temp.reads() not like '%b:calls%'); end $$;
reset role;
select pg_temp.t('F-19 what was searched for is not kept', not exists (select 1 from public.audit_logs where action = 'platform.business_data_viewed' and (new_data::text like '%ann.private%' or new_data::text like '%0101%')));

select case when ok then 'PASS ' else 'FAIL ' end || what || case when ok then '' else ' | ' || coalesce(got, '-') end from r order by n;
rollback;
