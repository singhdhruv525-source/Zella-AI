-- A caller the spam check flagged gets no automatic contact until a person says Not spam. Real triggers, claims and check before dialing;
-- nothing is dialed or sent. Everything is rolled back; made up people and 555 numbers. Each check says pass or FAIL and the rest still run.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, email_confirmed_at) select ('5a110000-0000-4000-8000-00000000000' || n)::uuid, 'p' || n || '@hold.test', now() from generate_series(1, 3) n;
insert into public.profiles (id) select id from auth.users where email like '%@hold.test' on conflict do nothing;
-- a time zone where it is about noon now, so the calling hours never decide a check
insert into public.businesses (id, name, timezone, is_active, industry_id)
select ('5a110000-0000-4000-8000-0000000000' || b)::uuid, 'Hold ' || b, 'Etc/GMT' || case when h >= 0 then '+' else '' end || h, true, (select id from public.industries where slug = 'plumbing')
  from unnest(array['a1', 'b1']) b, lateral (select extract(hour from now() at time zone 'UTC')::int - 12 as h) z;
-- they go live as a real one does, with a fallback number (sql/zella_fallback_number_required.sql)
with a as (insert into public.ai_agents (business_id, name, is_default, agent_type) select id, 'Receptionist', true, 'receptionist' from public.businesses where name like 'Hold %' returning id, business_id)
insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) select id, business_id, '{"fallback_number": "+12125550111"}'::jsonb from a;
update public.businesses set onboarding_status = 'active' where name like 'Hold %';
insert into public.business_members (business_id, user_id, role, status) values
 ('5a110000-0000-4000-8000-0000000000a1', '5a110000-0000-4000-8000-000000000001', 'owner', 'active'), ('5a110000-0000-4000-8000-0000000000a1', '5a110000-0000-4000-8000-000000000002', 'staff', 'active'),
 ('5a110000-0000-4000-8000-0000000000b1', '5a110000-0000-4000-8000-000000000003', 'owner', 'active');
alter table public.automations disable trigger user;   -- which plan sells which automation isn't this suite's
insert into public.automations (business_id, name, trigger_type, status, trigger_config)
select b.id, t, t, 'active', c::jsonb from public.businesses b, (values ('missed_call_follow_up', '{"channel": "call", "minutes_after": 0, "max_attempts": 2, "fallback_sms": true}'),
 ('new_lead_callback', '{"channel": "call", "minutes_after": 0, "fallback_sms": true}'), ('lead_reactivation', '{"channel": "sms", "days_inactive": 60}')) x(t, c)
 where b.id::text like '5a110000%' on conflict do nothing;
alter table public.automations enable trigger user;
create function pg_temp.id(k text) returns uuid language sql as $$ select ('5a110000-0000-4000-8000-0000000000' || k)::uuid $$;
create function pg_temp.is(what text, got text, want text) returns text language sql as $$ select case when got is not distinct from want then 'PASS ' || what else 'FAIL ' || what || ': got ' || coalesce(got, 'nothing') || ', expected ' || coalesce(want, 'nothing') end $$;
create function pg_temp.me(n int) returns void language sql as $$ select set_config('request.jwt.claims', case when n = 0 then '' else json_build_object('sub', '5a110000-0000-4000-8000-00000000000' || n, 'role', 'authenticated', 'aal', 'aal1')::text end, true) $$;
-- a missed call. The check flags a number that calls too often (medium risk); here the limit is one call when the call should be flagged
alter table public.spam_settings drop constraint spam_settings_repeat_call_limit_check;
insert into public.spam_settings (business_id, repeat_call_limit) select id, 500 from public.businesses where id::text like '5a110000%';
create function pg_temp.call(k text, num text, flag boolean default false, biz text default 'a1', cust uuid default null, st text default 'missed') returns void language plpgsql as $$ begin
  update public.spam_settings set repeat_call_limit = case when flag then lim.low else 500 end from (select 1 + count(*) as low from public.calls where business_id = pg_temp.id(biz) and public.zella_digits(from_number) = public.zella_digits(num)) lim where business_id = pg_temp.id(biz);
  insert into public.calls (id, business_id, direction, status, from_number, customer_id, created_at, ended_at) values (pg_temp.id(k), pg_temp.id(biz), 'inbound', st, num, cust, now(), case when st = 'missed' then now() end); end $$;
create function pg_temp.cb(k text) returns text language sql as $$ select string_agg(status || ' ' || case when auto_call then 'AI calls' else 'team calls' end || case when note like '%possible spam%' then ' said why' else '' end, ', ' order by reason, id) from public.callbacks where call_id = pg_temp.id(k) $$;
create function pg_temp.due() returns void language sql as $$ update public.callbacks set due_at = now() - interval '1 minute' where business_id in (pg_temp.id('a1'), pg_temp.id('b1')) and status = 'scheduled' $$;
create function pg_temp.claimed() returns text language sql as $$ select coalesce(string_agg(right(x ->> 'contact_number', 4), ' ' order by right(x ->> 'contact_number', 4)), 'nobody') from jsonb_array_elements(public.zella_claim_callbacks(50)) x where x #>> '{business,id}' like '5a110000%' $$;
create function pg_temp.incident(k text) returns uuid language sql as $$ select incident_id from public.spam_incident_events where source_table = 'calls' and source_id = pg_temp.id(k) limit 1 $$;
create function pg_temp.sent() returns text language sql as $$ select (select count(*) from public.callbacks) || ' ' || (select count(*) from public.followup_tasks where status = 'pending') || ' ' || (select count(*) from public.callbacks where auto_call) || ' ' || (select count(*) from public.calls) || ' ' || (select count(*) from public.sms_messages) $$;
delete from public.followup_tasks;

-- 1. made
select pg_temp.call('01', '+15555550201') \gset
select pg_temp.is('an ordinary missed call still gets its automatic callback', pg_temp.cb('01'), 'scheduled AI calls');
select pg_temp.call('02', '+15555550202', true) \gset
select pg_temp.is('the check flagged the second call, nobody has looked', (select risk_level || ' ' || action || ' ' || status from public.spam_incidents where id = pg_temp.incident('02')), 'medium flagged new');
select pg_temp.is('its callback is open for the team, no automatic calling, and says why', pg_temp.cb('02'), 'scheduled team calls said why');
select public.zella_capture_lead(pg_temp.id('a1'), null, null, '(555) 555-0202', null, 'phone_call', 'Wants a quote', null) lead \gset
select pg_temp.is('the lead made from the call has no call on it, and is held by the number', (select string_agg(coalesce(call_id::text, 'no call') || ' ' || auto_call, ',') from public.callbacks where reason = 'new_lead' and business_id = pg_temp.id('a1')), 'no call false');
select pg_temp.is('and gets no welcome text', (select string_agg(f.kind || ' ' || f.status || ' ' || f.outcome, ',') from public.followup_tasks f join public.customers c on c.id = f.customer_id where c.source = 'phone_call' and c.business_id = pg_temp.id('a1')), 'welcome_new_customer skipped spam_review');
select public.zella_create_callback(pg_temp.id('a1'), '+15555550299', 'requested', 'normal', 'Call my other number', null, null, pg_temp.id('02'), null, 'phone_assistant') c1 \gset
select pg_temp.is('another number the flagged caller gave is held by the call', (select auto_call::text from public.callbacks where id = :'c1'), 'false');
select pg_temp.call('03', '+15555550203', true, 'a1', null, 'answered') \gset
update public.calls set status = 'missed', ended_at = now() where id = pg_temp.id('03');
select pg_temp.is('flagged first, missed later: held too', pg_temp.cb('03'), 'scheduled team calls said why');
-- as the end of the call links it to the lead it made
update public.calls set customer_id = (select customer_id from public.callbacks where reason = 'new_lead' and business_id = pg_temp.id('a1')) where id = pg_temp.id('02');
select pg_temp.call('04', '+15555550202') \gset
select pg_temp.is('the same number calls again, an ordinary call: still nobody looked, still held, said once', pg_temp.cb('04') || ' ' || (select (length(note) - length(replace(note, 'possible spam', ''))) / 13 from public.callbacks where call_id = pg_temp.id('04')), 'scheduled team calls said why 1');
select pg_temp.call('05', '+15555550202', false, 'b1') \gset
select pg_temp.is('another business''s callback to the same number isn''t held by it', pg_temp.cb('05'), 'scheduled AI calls');
update public.callbacks set auto_call = true where call_id = pg_temp.id('03');
select pg_temp.is('nothing turns it back on while it waits', pg_temp.cb('03'), 'scheduled team calls said why');

-- 2. what the team makes
select pg_temp.me(2) \gset
select public.zella_staff_create_callback(pg_temp.id('a1'), '+15555550203', 'I will ring them') s1 \gset
select public.zella_call_schedule_callback(pg_temp.id('02'), now() + interval '1 hour', 'They asked for tomorrow') s2 \gset
select pg_temp.me(0) \gset
select pg_temp.is('a callback a person makes works as before', (select status || ' ' || created_by || ' ' || auto_call from public.callbacks where id = :'s1'), 'scheduled staff true');
select pg_temp.is('also one made from the flagged call itself', (select status || ' ' || created_by || ' ' || auto_call from public.callbacks where id = :'s2'), 'scheduled staff true');

-- 3. claimed: a callback from before this change, or flagged a moment later
select pg_temp.call('06', '+15555550206') \gset
select pg_temp.call('07', '+15555550207') \gset
alter table public.callbacks disable trigger user;
update public.callbacks set auto_call = true where call_id in (pg_temp.id('02'), pg_temp.id('03'), pg_temp.id('04'));
alter table public.callbacks enable trigger user;
select pg_temp.due() \gset
select pg_temp.claimed() got \gset
select pg_temp.is('only callers nobody flagged, and the team''s own, are claimed', :'got', '0201 0202 0202 0203 0206 0207');
select pg_temp.is('the 0202 ones are the other business''s, and the one a person on the team asked for', (select string_agg(right(business_id::text, 2) || ' ' || created_by, ', ' order by business_id) from public.callbacks where status = 'in_progress' and contact_number like '%0202'), 'a1 staff, b1 system');
select pg_temp.is('the 0203 one is the team''s', (select string_agg(created_by, ',') from public.callbacks where status = 'in_progress' and contact_number like '%0203'), 'staff');
select pg_temp.is('one that was on is turned off at the claim, stays open and says why', pg_temp.cb('03'), 'scheduled team calls said why');
-- 4. the last check before dialing
select public.zella_spam_record(pg_temp.id('a1'), 'call', '+15555550206', null, '+15555550206', null, 'calls', pg_temp.id('06'), '{"score": 45, "level": "medium", "action": "flagged", "reasons": []}') i6 \gset
select public.zella_call_attempt_begin('callback', (select id from public.callbacks where call_id = pg_temp.id('06')), 'as', 'pn') b6 \gset
select pg_temp.is('flagged after the claim: not dialed', :'b6'::jsonb ->> 'ok' || ' ' || (:'b6'::jsonb ->> 'why'), 'false spam_review');
select pg_temp.is('no attempt was written down, and the team has it back with no try used', (select count(*)::text from public.outbound_call_attempts a join public.callbacks c on c.id = a.source_id where c.call_id = pg_temp.id('06')) || ' ' || pg_temp.cb('06') || ' ' || (select attempts from public.callbacks where call_id = pg_temp.id('06')), '0 scheduled team calls said why 0');
select public.zella_call_attempt_begin('callback', (select id from public.callbacks where call_id = pg_temp.id('07')), 'as', 'pn') b7 \gset
select pg_temp.is('an ordinary one is still dialed', :'b7'::jsonb ->> 'ok', 'true');

-- 5. the text after failed tries, and the lead message
insert into public.customers (id, business_id, first_name, phone) values (pg_temp.id('c1'), pg_temp.id('a1'), 'Fine', '+15555550201') on conflict do nothing;
create temp table person as select (select id from public.customers where business_id = pg_temp.id('a1') and source = 'phone_call') as flagged, pg_temp.id('c1') as fine;
insert into public.contact_consents (business_id, customer_id, channel, purpose, status, phone_digits, recorded_at, source) select pg_temp.id('a1'), c, 'sms', p, 'opted_in', public.zella_digits((select phone from public.customers where id = c)), now() - interval '1 hour', 'staff' from person, unnest(array[flagged, fine]) c, unnest(array['transactional', 'marketing']) p on conflict do nothing;
insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts, entity_ref)
select pg_temp.id('a1'), c, k, ch, now() - interval '1 minute', 1, case when k = 'callback_sms' then (select id from public.callbacks where call_id = pg_temp.id('04') limit 1) end from person, unnest(array[flagged, fine]) c, (values ('callback_sms', 'sms'), ('lead_reactivation', 'sms')) k(k, ch);
select pg_temp.is('the text and the lead message are saved as skipped for the flagged caller', (select string_agg(kind || ' ' || status || ' ' || coalesce(outcome, '-'), ', ' order by kind) from public.followup_tasks, person where customer_id = flagged and kind <> 'welcome_new_customer'), 'callback_sms skipped spam_review, lead_reactivation skipped spam_review');
select pg_temp.is('and wait as usual for the other, held only by the flagged call''s own callback', (select string_agg(kind || ' ' || status, ', ' order by kind) from public.followup_tasks, person where customer_id = fine and kind <> 'welcome_new_customer'), 'callback_sms skipped, lead_reactivation pending');
insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts) select pg_temp.id('a1'), flagged, 'reply_help', 'sms', now() - interval '1 minute', 2 from person;
select pg_temp.is('an answer to the caller''s own text isn''t touched', (select status from public.followup_tasks, person where customer_id = flagged and kind = 'reply_help'), 'pending');
delete from public.followup_tasks;
alter table public.followup_tasks disable trigger user;
insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts) select pg_temp.id('a1'), flagged, 'lead_reactivation', ch, now() - interval '1 minute', 1 from person, unnest(array['sms', 'email', 'call']) ch;
alter table public.followup_tasks enable trigger user;
update public.customers set email = 'flagged@hold.test' where id = (select flagged from person);
insert into public.contact_consents (business_id, customer_id, channel, purpose, status, phone_digits, recorded_at, source) select pg_temp.id('a1'), flagged, ch, 'marketing', 'opted_in', '5555550202', now() - interval '1 hour', 'staff' from person, unnest(array['call', 'email']) ch on conflict do nothing;
select jsonb_array_length(public.zella_claim_followup_texts(10, null)) || ' ' || jsonb_array_length(public.zella_claim_followup_emails(10, null)) || ' ' || jsonb_array_length(public.zella_claim_followup_calls(10, null)) n1 \gset
select pg_temp.is('one from before this change isn''t handed out as a text, an email or a call', :'n1', '0 0 0');
select pg_temp.is('each is skipped for that reason', (select string_agg(status || ' ' || outcome, ', ' order by channel) from public.followup_tasks), 'skipped spam_review, skipped spam_review, skipped spam_review');
update public.followup_tasks set status = 'pending', outcome = null, completed_at = null where channel = 'sms';
select pg_temp.is('the older claim doesn''t hand it out either', jsonb_array_length(public.zella_claim_followup_tasks(10, null))::text, '0');
update public.followup_tasks set status = 'in_progress', claimed_at = now(), outcome = null where channel = 'call';
select public.zella_call_attempt_begin('task', (select id from public.followup_tasks where channel = 'call'), 'as', 'pn') bt \gset
select pg_temp.is('nor is its call dialed', :'bt'::jsonb ->> 'why', 'spam_review');

-- 6. a person decides
select pg_temp.sent() before \gset
select pg_temp.me(1) \gset
select public.zella_spam_review(pg_temp.incident('03'), 'resolved') r \gset
select pg_temp.is('closing the review without saying Not spam keeps it held', public.zella_spam_hold(pg_temp.id('a1'), pg_temp.id('03'), null, null, 'missed_call'), 'review');
select public.zella_spam_review(pg_temp.incident('02'), 'false_positive') r \gset
select public.zella_spam_review(pg_temp.incident('03'), 'false_positive') r \gset
select pg_temp.me(0) \gset
select pg_temp.is('Not spam starts nothing: no callback, text or call, no automatic calling back on', pg_temp.sent(), :'before');
select pg_temp.is('the held callback stays open for the team', pg_temp.cb('03'), 'scheduled team calls said why');
select pg_temp.due() \gset
select pg_temp.claimed() got \gset
select pg_temp.is('and is never claimed by itself', (:'got' ~ '020[23]')::text, 'false');
update public.callbacks set status = 'completed' where call_id = pg_temp.id('03') or contact_number like '%0203';
select pg_temp.call('08', '+15555550203') \gset
select pg_temp.is('the next missed call of a cleared caller is handled as usual', pg_temp.cb('08'), 'scheduled AI calls');
select pg_temp.call('09', '+15555550203') \gset
insert into public.spam_incidents (id, business_id, channel, sender, risk_score, risk_level, action, dedupe_key, last_seen_at) values
 (pg_temp.id('d1'), pg_temp.id('a1'), 'call', '5555550203', 45, 'medium', 'flagged', 'call:5555550203:old', now() - interval '3 days'), (pg_temp.id('d2'), pg_temp.id('a1'), 'call', '5555550203', 45, 'medium', 'flagged', 'call:5555550203:next', now() + interval '1 day');
insert into public.spam_incident_events (incident_id, business_id, kind, source_table, source_id) values (pg_temp.id('d1'), pg_temp.id('a1'), 'detected', 'calls', pg_temp.id('08'));
select pg_temp.is('an older flag is covered by the later Not spam', public.zella_spam_hold(pg_temp.id('a1'), null, null, '+15555550203', 'missed_call'), null);
insert into public.spam_incident_events (incident_id, business_id, kind, source_table, source_id) values (pg_temp.id('d2'), pg_temp.id('a1'), 'detected', 'calls', pg_temp.id('09'));
select pg_temp.is('a flag after it holds again', public.zella_spam_hold(pg_temp.id('a1'), null, null, '+15555550203', 'missed_call'), 'review');
select pg_temp.me(1) \gset
select public.zella_spam_review(pg_temp.incident('06'), 'confirmed_spam') r \gset
select pg_temp.me(0) \gset
select pg_temp.is('confirmed spam is held, also a callback a person made on that call', public.zella_spam_hold(pg_temp.id('a1'), pg_temp.id('06'), null, '+15555550206', 'missed_call') || ' ' || public.zella_spam_hold(pg_temp.id('a1'), pg_temp.id('06'), null, '+15555550206', 'requested', 'staff'), 'spam spam');
select pg_temp.me(2) \gset
select public.zella_call_schedule_callback(pg_temp.id('06'), null, 'I want to ring them anyway') s3 \gset
select pg_temp.me(0) \gset
select pg_temp.is('that callback still opens, for the person to make', (select status || ' ' || created_by || ' ' || auto_call from public.callbacks where id = :'s3'), 'scheduled staff false');
insert into public.spam_list_entries (business_id, list, channel, value_type, value, reason, source) values (pg_temp.id('a1'), 'block', 'call', 'phone', '5555550220', 'Test', 'manual'), (pg_temp.id('a1'), 'allow', 'call', 'phone', '5555550221', 'Test', 'manual');
insert into public.spam_incidents (business_id, channel, sender, risk_score, risk_level, action, dedupe_key) values (pg_temp.id('a1'), 'call', '5555550221', 45, 'medium', 'flagged', 'call:5555550221:x');
select pg_temp.is('a blocked number is spam, an always allowed one isn''t held, a hidden one matches nobody', concat_ws(' ', public.zella_spam_hold(pg_temp.id('a1'), null, null, '+15555550220', 'missed_call'), coalesce(public.zella_spam_hold(pg_temp.id('a1'), null, null, '+15555550221', 'missed_call'), 'no'), coalesce(public.zella_spam_hold(pg_temp.id('a1'), null, null, null, 'missed_call'), 'no')), 'spam no no');
select pg_temp.is('the block of one business says nothing in another', public.zella_spam_hold(pg_temp.id('b1'), pg_temp.id('02'), null, '+15555550220', 'missed_call'), null);

-- 7. one phone, two people (D-235): Kid's own requests and calls aren't the flagged caller's
insert into public.customers (id, business_id, first_name, phone, source) values (pg_temp.id('f1'), pg_temp.id('a1'), 'Kid', '+15555550230', 'website'), (pg_temp.id('f2'), pg_temp.id('a1'), 'Parent', '+15555550230', 'manual');
select pg_temp.call('30', '+15555550230', true, 'a1', pg_temp.id('f2')) \gset
select public.zella_create_callback(pg_temp.id('a1'), '+15555550230', 'new_lead', 'normal', 'Web form', null, pg_temp.id('f1'), null, null, 'system', 'new_lead_callback') k1 \gset
select public.zella_create_callback(pg_temp.id('a1'), '+15555550230', 'requested', 'normal', 'Asked by text', null, pg_temp.id('f1'), null, null, 'customer_reply') k2 \gset
select pg_temp.call('31', '+15555550230', false, 'a1', pg_temp.id('f1')) \gset
select pg_temp.is('the flagged caller''s callback is held', pg_temp.cb('30'), 'scheduled team calls said why');
select pg_temp.is('the other person''s form request, text request and missed call aren''t', (select string_agg(reason || ' ' || auto_call, ', ' order by reason) from public.callbacks where customer_id = pg_temp.id('f1')), 'missed_call true, new_lead true, requested true');
select pg_temp.call('32', '+15555550230', true, 'a1', pg_temp.id('f2')) \gset
select pg_temp.due() \gset
select pg_temp.claimed() got \gset
select pg_temp.is('a second flagged call leaves them alone too, and all three are claimed', :'got', '0230 0230 0230');
select pg_temp.is('no lead message to Kid is held', public.zella_task_spam_hold(pg_temp.id('a1'), 'lead_reactivation', pg_temp.id('f1'), null), null);
select pg_temp.me(1) \gset
select public.zella_spam_review(pg_temp.incident('30'), 'confirmed_spam') r \gset
select pg_temp.me(0) \gset
select pg_temp.is('and confirming the flagged caller as spam holds nothing of Kid''s', (select coalesce(string_agg(public.zella_spam_hold(business_id, call_id, customer_id, contact_number, reason, created_by), ','), 'nothing') from public.callbacks where customer_id = pg_temp.id('f1')), 'nothing');

-- 8. who may ask
select pg_temp.is('nobody signed in, and no visitor, may run any of it', (select count(*)::text from pg_proc p, unnest(array['anon', 'authenticated']) r where p.pronamespace = 'public'::regnamespace and p.proname ~ 'spam_hold' and has_function_privilege(r, p.oid, 'execute')), '0');
rollback;
