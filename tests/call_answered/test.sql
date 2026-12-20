-- The shared "answered" definition (D-286) on an ISOLATED copy of production with sql/zella_call_answered.sql and
-- sql/zella_call_answered_readers.sql applied (tests/call_answered/run.sh). Synthetic data only, fake numbers (SEC-4),
-- made through the real writers (zella_record_call_status, zella_record_inbound_call, zella_reconcile_call, the sweep,
-- the calls triggers), so each case holds what production fills in. Everything is rolled back.
\set ON_ERROR_STOP on
\timing off
begin;
set local client_min_messages = warning;
create or replace function pg_temp.as_user(u text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
-- the rule before this change: what the Overview counted (sql/zella_admin_industry_reads.sql)
create or replace function pg_temp.old_answered(c public.calls) returns boolean language sql as $$
  select c.direction = 'inbound' and (c.answered_at is not null or c.ai_handled) $$;
create or replace function pg_temp.answered(p_ext text) returns boolean language sql as $$
  select public.zella_call_answered(c.direction, c.status, c.ended_at, c.duration_seconds, c.transfer_status, c.ai_handled,
           c.metadata ->> 'ended_reason', c.caller_spoke, public.zella_call_answered_min_seconds())
    from public.calls c where c.external_call_id = p_ext $$;
-- a provider status event and an end-of-call report as the edge function now sends it (with whether the caller spoke)
create or replace function pg_temp.picked(p_ext text, p_num text, p_pn text, p_from text, p_at timestamptz) returns void language sql as $$
  select null::void from (select public.zella_record_call_status(p_ext, 'in-progress', p_num, p_pn, p_from, 'inbound', p_at, null)) x $$;
create or replace function pg_temp.report(p_ext text, p_num text, p_pn text, p_from text, p_at timestamptz, p_secs int, p_reason text,
  p_summary text, p_transcript text, p_spoke boolean) returns text language sql as $$
  select public.zella_record_inbound_call(p_ext, p_num, p_pn, p_from, p_at, p_at + make_interval(secs => p_secs), p_secs, p_reason,
           p_summary, null, p_transcript, false, p_spoke) $$;

-- three businesses (UTC, so "today" is the UTC day) in three industries, each with its own number and its calls module
-- on; one platform admin (zella_owner); a member of A; a member of B and C
insert into public.businesses (id, name, industry_id, onboarding_status, timezone) values
  ('aaaaaaaa-0000-4000-8000-0000000000a1', 'Answer A', (select id from public.industries where launch_state = 'launched' order by slug limit 1), 'active', 'UTC'),
  ('bbbbbbbb-0000-4000-8000-0000000000b2', 'Answer B', (select id from public.industries where launch_state = 'launched' order by slug offset 1 limit 1), 'active', 'UTC'),
  ('cccccccc-0000-4000-8000-0000000000c3', 'Answer C', (select id from public.industries where launch_state = 'launched' order by slug offset 2 limit 1), 'active', 'UTC');
insert into public.business_phone_numbers (business_id, e164, vapi_phone_number_id, label) values
  ('aaaaaaaa-0000-4000-8000-0000000000a1', '+15550001000', 'vapi-pn-A', 'Main'),
  ('bbbbbbbb-0000-4000-8000-0000000000b2', '+15550002000', 'vapi-pn-B', 'Main'),
  ('cccccccc-0000-4000-8000-0000000000c3', '+15550003000', 'vapi-pn-C', 'Main');
insert into public.business_modules (business_id, module_id, enabled)
select b.id, m.id, true from public.businesses b join public.industry_modules m on m.industry_id = b.industry_id and m.slug = 'calls'
 where b.id in ('aaaaaaaa-0000-4000-8000-0000000000a1', 'bbbbbbbb-0000-4000-8000-0000000000b2', 'cccccccc-0000-4000-8000-0000000000c3');
insert into auth.users (id, email, invited_at) values
  ('c4000000-0000-0000-0000-000000000001', 'owner@example.com', now()), ('c4000000-0000-0000-0000-000000000002', 'staff@example.com', now()),
  ('c4000000-0000-0000-0000-000000000003', 'other@example.com', now());
insert into public.platform_admins (user_id, role) values ('c4000000-0000-0000-0000-000000000001', 'zella_owner');
insert into public.business_members (business_id, user_id, role, status) values
  ('aaaaaaaa-0000-4000-8000-0000000000a1', 'c4000000-0000-0000-0000-000000000002', 'owner', 'active'),
  ('bbbbbbbb-0000-4000-8000-0000000000b2', 'c4000000-0000-0000-0000-000000000003', 'owner', 'active'),
  ('cccccccc-0000-4000-8000-0000000000c3', 'c4000000-0000-0000-0000-000000000003', 'owner', 'active');

do $$
declare t0 timestamptz := now() - interval '20 minutes'; n text := '+15550001000'; pn text := 'vapi-pn-A';
begin
  -- a1 a person took it: forwarded to the business's transfer number (assistant-forwarded-call), the caller spoke
  perform pg_temp.picked('a1', n, pn, '+15555550101', t0);
  perform public.zella_record_call_status('a1', 'forwarding', n, pn, '+15555550101', 'inbound', t0 + interval '40 seconds', null);
  perform pg_temp.report('a1', n, pn, '+15555550101', t0, 60, 'assistant-forwarded-call', 'Asked for the owner; put through.', 'AI: Hi', true);
  -- a2 the AI really handled it: the caller spoke, 95 seconds, the caller ended it
  perform pg_temp.picked('a2', n, pn, '+15555550102', t0);
  perform pg_temp.report('a2', n, pn, '+15555550102', t0, 95, 'customer-ended-call', 'Asked about opening hours.', 'AI: Hi', true);
  -- a3 hung up during the greeting: 4 seconds, the caller never spoke (the greeting is in the transcript)
  perform pg_temp.picked('a3', n, pn, '+15555550103', t0);
  perform pg_temp.report('a3', n, pn, '+15555550103', t0, 4, 'customer-ended-call', 'The caller hung up.', 'AI: Thank you for calling.', false);
  -- a4 a real conversation (3 minutes, the caller spoke) dropped by a system error: not answered, it gets a callback
  perform pg_temp.picked('a4', n, pn, '+15555550104', t0);
  perform pg_temp.report('a4', n, pn, '+15555550104', t0, 180, 'pipeline-error-openai-llm-failed', 'Call dropped.', 'AI: Hi', true);
  -- a5 a dropped line: the provider closed the connection 40 seconds in, the caller had spoken
  perform pg_temp.picked('a5', n, pn, '+15555550105', t0);
  perform pg_temp.report('a5', n, pn, '+15555550105', t0, 40, 'phone-call-provider-closed-websocket', null, 'AI: Hi', true);
  -- a6 voicemail end reason, no message list
  perform pg_temp.picked('a6', n, pn, '+15555550106', t0);
  perform pg_temp.report('a6', n, pn, '+15555550106', t0, 30, 'voicemail', null, 'AI: Hi', null);
  -- a7 a failed transfer, then the AI carried on and took a callback (70 seconds, the caller spoke)
  perform pg_temp.picked('a7', n, pn, '+15555550107', t0);
  perform public.zella_record_call_status('a7', 'forwarding', n, pn, '+15555550107', 'inbound', t0 + interval '20 seconds', null);
  perform pg_temp.report('a7', n, pn, '+15555550107', t0, 70, 'customer-ended-call', 'Transfer did not go through; took a callback.', 'AI: connecting', true);
  -- a8 a silent caller ended by the assistant's own silence goodbye: an ordinary end reason, 66 seconds, never spoke
  perform pg_temp.picked('a8', n, pn, '+15555550108', t0);
  perform pg_temp.report('a8', n, pn, '+15555550108', t0, 66, 'assistant-ended-call', null, 'AI: Thank you for calling. AI: Are you still there?', false);
  -- a9 still in progress
  perform pg_temp.picked('a9', n, pn, '+15555550109', now() - interval '1 minute');
  -- a10 ended, report not in yet
  perform pg_temp.picked('a10', n, pn, '+15555550110', t0);
  perform public.zella_record_call_status('a10', 'ended', n, pn, '+15555550110', 'inbound', t0 + interval '80 seconds', 'customer-ended-call');
  -- a11 missed: rang, nobody answered, then the caller sent a text
  perform public.zella_record_call_status('a11', 'ringing', n, pn, '+15555550111', 'inbound', t0, null);
  perform pg_temp.report('a11', n, pn, '+15555550111', t0, 0, 'customer-did-not-answer', null, null, null);
  -- a12 picked up, the report never came, closed by the sweep
  perform pg_temp.picked('a12', n, pn, '+15555550112', now() - interval '3 hours');
  perform public.zella_sweep_open_calls();
  -- a14 a report from before this change (12 arguments, no fact): 95 seconds, normal end: unknown, so not answered
  perform pg_temp.picked('a14', n, pn, '+15555550114', t0);
  perform public.zella_record_inbound_call('a14', n, pn, '+15555550114', t0, t0 + interval '95 seconds', 95, 'customer-ended-call', 'Hours.', null, 'AI: Hi', false);
  -- a15 a report from before this change, a transfer put through: the provider's end reason proves it
  perform pg_temp.picked('a15', n, pn, '+15555550115', t0);
  perform public.zella_record_call_status('a15', 'forwarding', n, pn, '+15555550115', 'inbound', t0 + interval '30 seconds', null);
  perform public.zella_record_inbound_call('a15', n, pn, '+15555550115', t0, t0 + interval '60 seconds', 60, 'assistant-forwarded-call', 'Put through.', null, 'AI: Hi', false);
  -- a16 a lost report reconciled from the provider's call record: the record's message list has the caller's words
  perform pg_temp.picked('a16', n, pn, '+15555550116', t0);
  perform public.zella_record_call_status('a16', 'ended', n, pn, '+15555550116', 'inbound', t0 + interval '90 seconds', 'customer-ended-call');
  perform public.zella_reconcile_call('a16', 200, jsonb_build_object('id', 'a16', 'status', 'ended', 'startedAt', t0, 'endedAt', t0 + interval '90 seconds',
    'endedReason', 'customer-ended-call', 'phoneNumber', jsonb_build_object('number', n), 'customer', jsonb_build_object('number', '+15555550116'),
    'artifact', jsonb_build_object('messages', jsonb_build_array(jsonb_build_object('role', 'bot', 'message', 'Hello'), jsonb_build_object('role', 'user', 'message', 'Are you open today?')))));
  -- a17 no end reason, the caller spoke: answered; a17b no end reason, unknown: not answered
  perform pg_temp.picked('a17', n, pn, '+15555550117', t0);
  perform pg_temp.report('a17', n, pn, '+15555550117', t0, 90, '', 'Asked a question.', 'AI: Hi', true);
  perform pg_temp.picked('a17b', n, pn, '+15555550118', t0);
  perform pg_temp.report('a17b', n, pn, '+15555550118', t0, 90, '', 'Asked a question.', 'AI: Hi', null);
  -- a18 the provider's own silence timeout, no message list
  perform pg_temp.picked('a18', n, pn, '+15555550119', t0);
  perform pg_temp.report('a18', n, pn, '+15555550119', t0, 65, 'silence-timed-out', null, 'AI: Hi', null);
  -- Business B: one conversation, one greeting hang-up. Business C: only a greeting hang-up.
  perform pg_temp.picked('b1', '+15550002000', 'vapi-pn-B', '+15555550201', t0);
  perform pg_temp.report('b1', '+15550002000', 'vapi-pn-B', '+15555550201', t0, 120, 'assistant-ended-call', 'Booked a visit.', 'AI: Hi', true);
  perform pg_temp.picked('b2', '+15550002000', 'vapi-pn-B', '+15555550202', t0);
  perform pg_temp.report('b2', '+15550002000', 'vapi-pn-B', '+15555550202', t0, 2, 'customer-ended-call', null, 'AI: Thank you', false);
  perform pg_temp.picked('c1', '+15550003000', 'vapi-pn-C', '+15555550301', t0);
  perform pg_temp.report('c1', '+15550003000', 'vapi-pn-C', '+15555550301', t0, 3, 'customer-ended-call', null, 'AI: Thank you', false);
end $$;
-- a13 an outbound call (provider status events for outbound calls are ignored, so the row is written directly)
insert into public.calls (business_id, direction, status, from_number, to_number, external_call_id, started_at, answered_at, ended_at, duration_seconds, ai_handled, caller_spoke)
values ('aaaaaaaa-0000-4000-8000-0000000000a1', 'outbound', 'completed', '+15550001000', '+15555550113', 'a13', now() - interval '5 minutes', now() - interval '5 minutes', now() - interval '3 minutes', 120, true, true);
insert into public.sms_messages (business_id, direction, status, from_number, to_number, message_body, created_at)
values ('aaaaaaaa-0000-4000-8000-0000000000a1', 'inbound', 'received', '+15555550111', '+15550001000', 'Sorry I missed you', now());

do $$
declare r record; want constant jsonb := '{"a1": true, "a2": true, "a3": false, "a4": false, "a5": false, "a6": false, "a7": true, "a8": false,
  "a9": false, "a10": false, "a11": false, "a12": false, "a13": false, "a14": false, "a15": true, "a16": true, "a17": true, "a17b": false,
  "a18": false, "b1": true, "b2": false, "c1": false}';
begin
  if (select count(*) from public.calls where external_call_id = any (array(select jsonb_object_keys(want)))) <> 22 then raise exception 'a case is missing'; end if;
  for r in select c.external_call_id k, pg_temp.answered(c.external_call_id) got, c.status, c.transfer_status, c.duration_seconds, c.caller_spoke,
                  c.metadata ->> 'ended_reason' why
             from public.calls c where c.external_call_id = any (array(select jsonb_object_keys(want))) loop
    if r.got is distinct from (want ->> r.k)::boolean then
      raise exception 'case %: answered = %, want % (status %, transfer %, % s, spoke %, %)', r.k, r.got, want ->> r.k, r.status, r.transfer_status, r.duration_seconds, r.caller_spoke, r.why;
    end if;
  end loop;
end $$;
select 'PASS answered: a transfer put through (also from an older report), a 95 s conversation, a failed transfer the AI carried on, a reconciled call whose record shows the caller spoke, a call with no end reason where the caller spoke';
select 'PASS not answered: greeting hang-up, a silent caller ended by the assistant''s goodbye (assistant-ended-call, 66 s), voicemail, the provider''s silence timeout, a missed call followed by a text';
select 'PASS not answered: a real 3 minute conversation dropped by a system error, a line the provider closed (phone-call-provider-closed-websocket), an unknown end reason left unknown';
select 'PASS not answered: in progress, ended without its report, closed by the sweep, an older report with no fact (unknown), an outbound call';

-- the fact: from the writers, a boolean only; once true it stays true
do $$ begin
  if (select caller_spoke from public.calls where external_call_id = 'a16') is not true then raise exception 'reconcile did not record that the caller spoke'; end if;
  if (select caller_spoke from public.calls where external_call_id = 'a14') is not null then raise exception 'an older report must leave the fact unknown'; end if;
  if (select caller_spoke from public.calls where external_call_id = 'a8') is distinct from false then raise exception 'the silent caller must be false'; end if;
  if public.zella_caller_spoke('{"artifact": {"messagesOpenAIFormatted": [{"role": "assistant", "content": "Hi"}, {"role": "user", "content": "Hello"}]}}') is not true
     or public.zella_caller_spoke('{"messages": [{"role": "bot", "message": "Hi"}, {"role": "user", "message": "  "}]}') is distinct from false
     or public.zella_caller_spoke('{"artifact": {"transcript": "AI: Hi\nUser: Hello"}}') is not null
     or public.zella_caller_spoke('{"artifact": {"messages": []}}') is not null then
    raise exception 'zella_caller_spoke does not follow the parser''s rule';
  end if;
  -- a later report saying "silent" never turns a recorded true into false
  perform public.zella_record_inbound_call('a16', '+15550001000', 'vapi-pn-A', '+15555550116', now(), now(), 90, 'customer-ended-call', null, null, null, false, false);
  if (select caller_spoke from public.calls where external_call_id = 'a16') is not true then raise exception 'true was overwritten'; end if;
end $$;
select 'PASS whether the caller spoke is recorded by the report and by reconciliation, the same rule in both, never the words; unknown stays null; true stays true';
-- the system error after a real conversation gets its callback (the call-failure rule asks for a person)
do $$ begin
  if not exists (select 1 from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = 'a4') then
    raise exception 'the dropped conversation has no callback';
  end if;
end $$;
select 'PASS a conversation dropped by a system error is not answered and has a callback';
do $$ begin
  if (select count(*) from public.calls c where c.business_id = 'aaaaaaaa-0000-4000-8000-0000000000a1' and pg_temp.old_answered(c)) <> 18
     or (select count(*) from public.calls c where c.business_id = 'aaaaaaaa-0000-4000-8000-0000000000a1' and pg_temp.answered(c.external_call_id)) <> 6 then
    raise exception 'old rule %, new rule %', (select count(*) from public.calls c where c.business_id = 'aaaaaaaa-0000-4000-8000-0000000000a1' and pg_temp.old_answered(c)),
      (select count(*) from public.calls c where c.business_id = 'aaaaaaaa-0000-4000-8000-0000000000a1' and pg_temp.answered(c.external_call_id));
  end if;
end $$;
select 'PASS the old Overview rule counted 18 of business A''s calls as answered; the shared definition counts 6';
update public.calls set outcome = 'resolved', outcome_note = 'Marked by staff', outcome_at = now() where external_call_id = 'a3';
do $$ begin if pg_temp.answered('a3') then raise exception 'a staff outcome made a greeting hang-up answered'; end if; end $$;
select 'PASS a staff outcome on a greeting hang-up does not make it answered';
do $$ begin
  if public.zella_call_answered(null, null, null, null, null, null, null, null, null) is distinct from false
     or public.zella_call_answered('inbound', 'completed', now(), 30, null, true, 'customer-ended-call', true, null) is distinct from false
     or public.zella_call_answered('inbound', 'completed', now(), 7, null, true, 'customer-ended-call', true, 6) is distinct from true
     or public.zella_call_answered('inbound', 'completed', now(), 6, null, true, 'customer-ended-call', true, 6) is distinct from false
     or public.zella_call_answered('inbound', 'completed', now(), 90, null, true, null, true, 6) is distinct from true
     or public.zella_call_answered('inbound', 'completed', now(), 90, null, true, null, null, 6) is distinct from false
     or public.zella_call_answered('inbound', 'completed', now(), 90, null, true, 'some-new-provider-reason', true, 6) is distinct from false
     or public.zella_call_answered('inbound', 'completed', now(), 90, null, true, 'Customer-Ended-Call', true, 6) is distinct from false
     or public.zella_call_answered('inbound', 'completed', now(), 5, 'connected', false, 'assistant-forwarded-call', null, 6) is distinct from true
     or public.zella_call_answered('inbound', 'completed', now(), 60, 'connected', true, 'assistant-forwarded-call', false, 6) is distinct from false
     or public.zella_call_answered('outbound', 'completed', now(), 500, 'connected', true, null, true, 6) is distinct from false then
    raise exception 'boundary or unknown case wrong';
  end if;
end $$;
select 'PASS unknown is never answered and never null; an end reason not on the list is not answered; a silent caller is never answered, even with a transfer';
insert into public.platform_settings (key, value) values ('missed_call_max_seconds', '100'::jsonb) on conflict (key) do update set value = excluded.value;
do $$ begin if pg_temp.answered('a2') or not pg_temp.answered('a1') then raise exception 'setting not followed'; end if; end $$;
update public.platform_settings set value = '"not a number"'::jsonb where key = 'missed_call_max_seconds';
do $$ begin if public.zella_call_answered_min_seconds() <> 6 or not pg_temp.answered('a2') then raise exception 'a bad setting must fall back to 6'; end if; end $$;
delete from public.platform_settings where key = 'missed_call_max_seconds';
select 'PASS the seconds line is missed_call_max_seconds (the missed-call rule''s), 6 when unset or not a number';

-- members: calls_view's "answered" is the definition; the CRM's "Answered" filter reads it; another business sees none (TEN-7)
set local role authenticated;
select pg_temp.as_user('c4000000-0000-0000-0000-000000000002');
create temp table zz_member on commit drop as
  select (select count(*) from public.calls_view where answered) v_answered, (select count(*) from public.calls_view) v_all,
         public.zella_calls_page('aaaaaaaa-0000-4000-8000-0000000000a1', 'answered', false, 100, null) page;
reset role;
do $$
declare z record;
begin
  select * into z from zz_member;
  if z.v_answered <> 6 or z.v_all <> 19 then raise exception 'member of A: % answered of % in calls_view (want 6 of 19)', z.v_answered, z.v_all; end if;
  if (z.page ->> 'total')::int <> 6 or exists (select 1 from jsonb_array_elements(z.page -> 'rows') e where (e ->> 'answered')::boolean is not true) then
    raise exception 'CRM Answered filter: %', z.page ->> 'total';
  end if;
end $$;
set local role authenticated;
select pg_temp.as_user('c4000000-0000-0000-0000-000000000003');
create temp table zz_other on commit drop as select (select count(*) from public.calls_view where business_id = 'aaaaaaaa-0000-4000-8000-0000000000a1') a_rows;
reset role;
do $$ begin if (select a_rows from zz_other) <> 0 then raise exception 'B''s member sees A''s calls'; end if; end $$;
select 'PASS calls_view.answered is the definition (6 of A''s 19 calls), the CRM Answered filter returns exactly those with answered true, B''s member sees none of A''s (TEN-7)';
do $$ begin
  if exists (select 1 from public.calls c join public.calls_view v on v.id = c.id
              where v.answered is distinct from pg_temp.answered(c.external_call_id)) then raise exception 'calls_view.answered differs from the definition'; end if;
end $$;
select 'PASS calls_view.answered agrees with the definition on every row';

-- admin reads: the answered flag on lists, the detail and the search; the answer rate counts with the definition
select (select id from public.calls where external_call_id = 'a8') as id8, (select id from public.calls where external_call_id = 'a2') as id2 \gset
set local role authenticated;
select pg_temp.as_user('c4000000-0000-0000-0000-000000000001');
create temp table zz_admin on commit drop as
  select public.zella_admin_industry_summary() summary, public.zella_admin_voice_overview(now() - interval '1 day', now() + interval '1 minute') voice,
         public.zella_admin_calls(now() - interval '1 day', null, 'aaaaaaaa-0000-4000-8000-0000000000a1', null, null, null, false, null, 100, 0) calls,
         public.zella_admin_call_detail(:'id8', false) detail8,
         public.zella_admin_call_detail(:'id2', false) detail2;
reset role;
do $$
declare z record; a int; b int; c int;
begin
  select * into z from zz_admin;
  select (e ->> 'calls_today')::int into a from jsonb_array_elements(z.summary -> 'industries') e where (e ->> 'industry_id')::uuid = (select industry_id from public.businesses where id = 'aaaaaaaa-0000-4000-8000-0000000000a1');
  select (e ->> 'calls_today')::int into b from jsonb_array_elements(z.summary -> 'industries') e where (e ->> 'industry_id')::uuid = (select industry_id from public.businesses where id = 'bbbbbbbb-0000-4000-8000-0000000000b2');
  select (e ->> 'calls_today')::int into c from jsonb_array_elements(z.summary -> 'industries') e where (e ->> 'industry_id')::uuid = (select industry_id from public.businesses where id = 'cccccccc-0000-4000-8000-0000000000c3');
  if a is distinct from 6 or b is distinct from 1 or c is distinct from 0 then raise exception 'Overview answered today: A %, B %, C % (want 6, 1, 0)', a, b, c; end if;
  if (z.voice ->> 'answered')::int <> 7 then raise exception 'voice overview answered %', z.voice ->> 'answered'; end if;
  -- the rate is answered out of ended calls (owner, 13 Dec 2026): the call still in progress (a9) is left out
  if (z.voice ->> 'inbound_ended')::int <> (select count(*) from public.calls where direction = 'inbound' and ended_at is not null)
     or (z.voice ->> 'inbound_ended')::int >= (z.voice ->> 'inbound')::int
     or (z.voice ->> 'answer_rate')::numeric <> round(100.0 * 7 / (select count(*) from public.calls where direction = 'inbound' and ended_at is not null), 1) then raise exception 'answer rate %', z.voice ->> 'answer_rate'; end if;
  if exists (select 1 from jsonb_array_elements(z.calls -> 'rows') e where (e ->> 'answered')::boolean is distinct from pg_temp.answered((select external_call_id from public.calls where id = (e ->> 'id')::uuid))) then
    raise exception 'zella_admin_calls answered flag wrong';
  end if;
  -- the list says when each call started (beside when it was recorded), and keeps every earlier field (BE-8)
  if exists (select 1 from jsonb_array_elements(z.calls -> 'rows') e
              where (e ->> 'started_at')::timestamptz is distinct from (select started_at from public.calls where id = (e ->> 'id')::uuid)
                 or not (e ? 'created_at' and e ? 'status' and e ? 'caller' and e ? 'duration_seconds' and e ? 'outcome' and e ? 'needs_human'))
     or not exists (select 1 from jsonb_array_elements(z.calls -> 'rows') e where e ->> 'started_at' is not null and e ->> 'started_at' <> e ->> 'created_at') then
    raise exception 'zella_admin_calls started_at';
  end if;
  if (z.detail8 #>> '{call,answered}')::boolean is not false or (z.detail2 #>> '{call,answered}')::boolean is not true then raise exception 'call detail answered flag'; end if;
end $$;
select 'PASS admin: Overview answered today A 6, B 1, C 0; AI and phone answered 7 and the answer rate from it, out of ended calls only; the call list and detail carry the definition''s answered flag; the list also says when each call started';
do $$
declare s jsonb; h jsonb;
begin
  s := public.zella_aiphone_call_search('c4000000-0000-0000-0000-000000000001', 'Answer A', null, now() - interval '1 day', now() + interval '1 minute', 'test of the answered flag');
  if exists (select 1 from jsonb_array_elements(s -> 'calls') e where (e ->> 'answered')::boolean is distinct from pg_temp.answered((select external_call_id from public.calls where id = (e ->> 'call_id')::uuid))) then
    raise exception 'call search answered flag';
  end if;
  h := public.zella_aiphone_today('c4000000-0000-0000-0000-000000000001');
  if (h #>> '{hero,answer_rate,answered}')::int <> 7 then raise exception 'aiphone today answered %', h #>> '{hero,answer_rate,answered}'; end if;
  -- its denominator: ended calls only; a9 (still in progress) is not one of them
  if (h #>> '{hero,answer_rate,calls}')::int <> (select count(*) from public.calls where direction = 'inbound' and created_at >= now() - interval '24 hours'
                                                    and ended_at is not null and status in ('answered', 'completed', 'missed', 'failed'))
     or exists (select 1 from public.calls where external_call_id = 'a9' and ended_at is not null) then
    raise exception 'aiphone today calls %', h #>> '{hero,answer_rate,calls}';
  end if;
end $$;
select 'PASS AI and phone Today counts 7 answered in the last 24 hours out of ended calls only, and the call search carries the flag';

-- the business page's Calls tabs: zella_admin_calls(..., p_filter) answered, transferred or missed; the earlier
-- argument list still works unchanged (BE-8)
set local role authenticated;
select pg_temp.as_user('c4000000-0000-0000-0000-000000000001');
create temp table zz_tabs on commit drop as select
  public.zella_admin_calls(now() - interval '1 day', null, 'aaaaaaaa-0000-4000-8000-0000000000a1', null, null, null, false, null, 100, 0, 'answered') answered,
  public.zella_admin_calls(now() - interval '1 day', null, 'aaaaaaaa-0000-4000-8000-0000000000a1', null, null, null, false, null, 100, 0, 'transferred') transferred,
  public.zella_admin_calls(now() - interval '1 day', null, 'aaaaaaaa-0000-4000-8000-0000000000a1', null, null, null, false, null, 100, 0, 'missed') missed,
  public.zella_admin_calls(now() - interval '1 day', null, 'bbbbbbbb-0000-4000-8000-0000000000b2', null, null, null, false, null, 100, 0, 'answered') b_answered,
  public.zella_admin_calls(now() - interval '1 day', null, null, null, null, null, false, null, 100, 0, 'answered') all_answered,
  public.zella_admin_calls(now() - interval '1 day', null, 'aaaaaaaa-0000-4000-8000-0000000000a1', 'outbound', null, null, false, null, 100, 0, 'answered') outbound_answered,
  public.zella_admin_calls(now() - interval '1 day', null, 'aaaaaaaa-0000-4000-8000-0000000000a1', null, null, null, false, null, 100, 0) ten_args,
  public.zella_admin_calls(p_from => now() - interval '1 day', p_business => 'aaaaaaaa-0000-4000-8000-0000000000a1') named;
do $$ begin
  perform public.zella_admin_calls(null, null, null, null, null, null, false, null, 25, 0, 'everything');
  raise exception 'an unknown filter was accepted';
exception when others then if sqlerrm !~ 'BAD_FILTER' then raise; end if;
end $$;
reset role;
do $$
declare z record; ids_ans uuid[]; ids_mis uuid[];
begin
  select * into z from zz_tabs;
  ids_ans := array(select (e ->> 'id')::uuid from jsonb_array_elements(z.answered -> 'rows') e);
  ids_mis := array(select (e ->> 'id')::uuid from jsonb_array_elements(z.missed -> 'rows') e);
  if (z.answered ->> 'total')::int <> 6 or exists (select 1 from jsonb_array_elements(z.answered -> 'rows') e where (e ->> 'answered')::boolean is not true) then
    raise exception 'Answered tab: %', z.answered ->> 'total';
  end if;
  if (z.transferred ->> 'total')::int <> (select count(*) from public.calls where business_id = 'aaaaaaaa-0000-4000-8000-0000000000a1' and transfer_status = 'connected')
     or (z.transferred ->> 'total')::int <> 2 or exists (select 1 from jsonb_array_elements(z.transferred -> 'rows') e where e ->> 'transfer_status' <> 'connected') then
    raise exception 'Transferred tab: %', z.transferred ->> 'total';
  end if;
  if (z.missed ->> 'total')::int <> (select count(*) from public.calls where business_id = 'aaaaaaaa-0000-4000-8000-0000000000a1' and status = 'missed' and created_at >= now() - interval '1 day')
     or (z.missed ->> 'total')::int < 1 or exists (select 1 from jsonb_array_elements(z.missed -> 'rows') e where e ->> 'status' <> 'missed') then
    raise exception 'Missed tab: %', z.missed ->> 'total';
  end if;
  if ids_ans && ids_mis then raise exception 'a call is both Answered and Missed'; end if;
  if (z.b_answered ->> 'total')::int <> 1 or exists (select 1 from jsonb_array_elements(z.b_answered -> 'rows') e where (e ->> 'business_id')::uuid <> 'bbbbbbbb-0000-4000-8000-0000000000b2') then
    raise exception 'B''s Answered tab shows another business''s calls';
  end if;
  if (z.all_answered ->> 'total')::int <> 7 or (z.outbound_answered ->> 'total')::int <> 0 then raise exception 'filters combined: % and %', z.all_answered ->> 'total', z.outbound_answered ->> 'total'; end if;
  if (z.ten_args ->> 'total')::int <> (select count(*) from public.calls where business_id = 'aaaaaaaa-0000-4000-8000-0000000000a1' and created_at >= now() - interval '1 day')
     or z.named ->> 'total' <> z.ten_args ->> 'total' then raise exception 'the earlier argument list: % and %', z.ten_args ->> 'total', z.named ->> 'total'; end if;
  if (select count(*) from pg_proc where proname = 'zella_admin_calls' and pronamespace = 'public'::regnamespace) <> 1 then raise exception 'two zella_admin_calls'; end if;
  if has_function_privilege('anon', 'public.zella_admin_calls(timestamptz,timestamptz,uuid,text,text,text,boolean,text,integer,integer,text)', 'execute')
     or not has_function_privilege('authenticated', 'public.zella_admin_calls(timestamptz,timestamptz,uuid,text,text,text,boolean,text,integer,integer,text)', 'execute') then
    raise exception 'zella_admin_calls grants';
  end if;
end $$;
select 'PASS the Calls tabs: Answered 6 (each answered), Transferred 2 (each put through), Missed only missed-status calls and never one also Answered; B''s tab shows only B''s calls (TEN-7)';
select 'PASS the filter combines with the other arguments; the earlier ten argument and named calls return the same as before; an unknown filter is refused (BAD_FILTER); one zella_admin_calls, with its grants';

-- health and KPIs: missed is the missed status, "handled by AI" and milestones count answered calls
select set_config('request.jwt.claims', '', true);   -- the server from here on, as the scheduled jobs run
do $$
declare m jsonb; p jsonb;
begin
  m := public.zella_business_metrics('aaaaaaaa-0000-4000-8000-0000000000a1', now() - interval '1 day', now() + interval '1 minute');
  if (m #>> '{calls,missed}')::int <> (select count(*) from public.calls where business_id = 'aaaaaaaa-0000-4000-8000-0000000000a1' and direction = 'inbound' and status = 'missed')
     or (m #>> '{calls,missed}')::int < 1 or (m #>> '{calls,handled_by_ai}')::int <> 6 then
    raise exception 'metrics: missed %, handled by AI %', m #>> '{calls,missed}', m #>> '{calls,handled_by_ai}';
  end if;
  p := public.zella_performance_review('aaaaaaaa-0000-4000-8000-0000000000a1', 7);
  if (p ->> 'ai_handled')::int <> 6 then raise exception 'performance review ai_handled %', p ->> 'ai_handled'; end if;
end $$;
select 'PASS business metrics: missed is the missed-status count (it never counted any before), handled by AI is 6; the performance review''s AI handled is 6';
-- five missed calls for B yesterday and none the week before: the "missed calls are up" alert fires (it never could)
-- zella_check_kpis acts for a business only at 08:00 on its own clock (zella_business_clock), so for this check B gets a
-- fixed offset zone where it is 08:00 now, whatever hour the test runs, and its calls go on B's own yesterday at noon
do $$ declare h int := extract(hour from now() at time zone 'UTC')::int; o int; begin
  o := 8 - h; if o < -12 then o := o + 24; end if;   -- Etc/GMT names are sign-inverted: Etc/GMT-3 is UTC+3
  update public.businesses set timezone = 'Etc/GMT' || case when o > 0 then '-' || o when o < 0 then '+' || (-o) else '' end
   where id = 'bbbbbbbb-0000-4000-8000-0000000000b2';
  if extract(hour from public.zella_business_local_now('bbbbbbbb-0000-4000-8000-0000000000b2')) <> 8 then
    raise exception 'B is not at 08:00 on its own clock';
  end if;
end $$;
insert into public.calls (business_id, direction, status, from_number, ended_at, ai_handled, created_at)
select 'bbbbbbbb-0000-4000-8000-0000000000b2', 'inbound', 'missed', '+1555555030' || g, t, true, t
  from generate_series(1, 5) g,
       lateral (select public.zella_business_moment('bbbbbbbb-0000-4000-8000-0000000000b2',
                  date_trunc('day', public.zella_business_local_now('bbbbbbbb-0000-4000-8000-0000000000b2')) - interval '12 hours') t) x;
select public.zella_check_kpis();
update public.businesses set timezone = 'UTC' where id = 'bbbbbbbb-0000-4000-8000-0000000000b2';
do $$ begin
  if not exists (select 1 from public.staff_notifications where business_id = 'bbbbbbbb-0000-4000-8000-0000000000b2' and kind = 'kpi_missed_calls') then
    raise exception 'the missed calls alert did not fire';
  end if;
  if exists (select 1 from public.staff_notifications where business_id = 'aaaaaaaa-0000-4000-8000-0000000000a1' and kind = 'kpi_missed_calls') then
    raise exception 'A has no missed calls yesterday, yet was alerted';
  end if;
end $$;
select 'PASS the missed calls alert fires for B''s five missed calls yesterday, not for A';
select public.zella_check_milestones();
do $$ begin
  if not exists (select 1 from public.zella_milestones where business_id = 'aaaaaaaa-0000-4000-8000-0000000000a1' and key = 'calls_1')
     or exists (select 1 from public.zella_milestones where business_id = 'cccccccc-0000-4000-8000-0000000000c3' and key = 'calls_1') then
    raise exception 'first answered call milestone';
  end if;
end $$;
select 'PASS "answered its first call" is for a business with an answered call (A), not one whose only call was a greeting hang-up (C)';

-- greeting hang-ups are missed (owner, 13 Dec 2026) and take the usual missed-call path; silent calls are not
select set_config('request.jwt.claims', '', true);
do $$
declare greet int; silent int;
begin
  -- the fixture's greeting hang-ups (a3 4 s, b2 2 s, c1 3 s: caller ended, never spoke) are missed now, with a callback
  if exists (select 1 from public.calls where external_call_id in ('a3', 'b2', 'c1') and status <> 'missed') then
    raise exception 'a greeting hang-up is not missed: %', (select string_agg(external_call_id || '=' || status, ', ') from public.calls where external_call_id in ('a3', 'b2', 'c1'));
  end if;
  if (select count(*) from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id in ('a3', 'b2', 'c1') and b.reason = 'missed_call' and b.created_by = 'system') <> 3 then
    raise exception 'greeting hang-ups without their missed-call callback';
  end if;
  -- the silent caller ended by the assistant (a8) and the provider's silence timeout (a18) are not missed and get nothing
  if exists (select 1 from public.calls c where c.external_call_id in ('a8', 'a18') and (c.status = 'missed' or exists (select 1 from public.callbacks b where b.call_id = c.id))) then
    raise exception 'a silent call was made missed or got a callback';
  end if;
  -- the change in counts on the fixture: missed calls with the old rule (nothing spoken, at most 6 s, no transcript) and now
  select count(*) into greet from public.calls where status = 'missed' and caller_spoke is false and metadata ->> 'ended_reason' = 'customer-ended-call';
  if greet <> 3 then raise exception 'greeting hang-ups made missed: %', greet; end if;
end $$;
select 'PASS greeting hang-ups (a3, b2, c1) are missed with their missed-call callback; silent calls (a8 assistant goodbye, a18 provider timeout) are not and get nothing';
select 'PASS fixture counts: missed ' || (select count(*) from public.calls where status = 'missed' and direction = 'inbound') || ' (was '
       || (select count(*) from public.calls where status = 'missed' and direction = 'inbound') - 3 || ' before the greeting rule: + a3, b2, c1); answered unchanged at 7';
-- the checks still apply: a new greeting hang-up from a caller who opted out of calls, one from a hidden number, one in range
insert into public.automations (business_id, name, trigger_type, status, trigger_config) values
  ('aaaaaaaa-0000-4000-8000-0000000000a1', 'Missed-call follow-up', 'missed_call_follow_up', 'active', '{"channel": "call"}');
insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source)
values ('aaaaaaaa-0000-4000-8000-0000000000a1', public.zella_digits('+15555550190'), 'call', 'transactional', 'opted_out', 'staff');
do $$
declare t0 timestamptz := now() - interval '3 minutes'; n text := '+15550001000'; pn text := 'vapi-pn-A'; v jsonb; sms_before int := (select count(*) from public.sms_messages);
begin
  perform pg_temp.picked('g1', n, pn, '+15555550190', t0);   -- opted out of calls
  perform pg_temp.report('g1', n, pn, '+15555550190', t0, 5, 'customer-ended-call', null, 'AI: Thank you for calling.', false);
  perform pg_temp.picked('g2', n, pn, '+15555550191', t0);   -- may be called
  perform pg_temp.report('g2', n, pn, '+15555550191', t0, 9, 'customer-ended-call', null, 'AI: Thank you for calling.', false);
  perform pg_temp.picked('g3', n, pn, null, t0);   -- hidden number
  perform pg_temp.report('g3', n, pn, null, t0, 4, 'customer-ended-call', null, 'AI: Thank you for calling.', false);
  perform pg_temp.picked('g4', n, pn, '+15555550192', t0);   -- 30 s: not a greeting hang-up, the caller just never spoke
  perform pg_temp.report('g4', n, pn, '+15555550192', t0, 30, 'customer-ended-call', null, 'AI: Thank you for calling.', false);
  if exists (select 1 from public.calls where external_call_id in ('g1', 'g2', 'g3') and status <> 'missed')
     or (select status from public.calls where external_call_id = 'g4') = 'missed' then
    raise exception 'greeting hang-ups: %', (select string_agg(external_call_id || '=' || status, ', ') from public.calls where external_call_id like 'g_');
  end if;
  -- the hidden number: no callback, a staff note only, and the report recorded (before, the callback refused and took it down)
  if exists (select 1 from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = 'g3')
     or not exists (select 1 from public.staff_notifications x join public.calls c on c.id = x.entity_id where c.external_call_id = 'g3' and x.kind = 'missed_call_hidden_number') then
    raise exception 'hidden number: a callback or no staff note';
  end if;
  -- the callbacks are the usual work items, scheduled through the contact window (never "now"), and the claim checks consent
  update public.callbacks b set due_at = now() - interval '1 minute' from public.calls c where c.id = b.call_id and c.external_call_id in ('g1', 'g2');
  v := public.zella_claim_callbacks(10);
  if (select b.status || '/' || b.outcome from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = 'g1') <> 'cancelled/do_not_contact'
     or exists (select 1 from jsonb_array_elements(v) e where e ->> 'contact_number' = '+15555550190') then
    raise exception 'the opted-out caller was not stopped: %', (select b.status || '/' || coalesce(b.outcome, '') from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = 'g1');
  end if;
  if (select b.status from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = 'g2') = 'cancelled' then
    raise exception 'the caller who may be called was cancelled';
  end if;
  if (select count(*) from public.sms_messages) <> sms_before then raise exception 'a text was sent outside the usual path'; end if;
end $$;
select 'PASS a greeting hang-up (5 s, 9 s) is missed and gets the usual missed-call work item; 30 s without a word is not a greeting hang-up';
select 'PASS the checks still apply: the opted-out caller''s callback is cancelled at claim (do_not_contact, never dialled; NN-8), the other is kept for the contact window; no text outside the usual path';
select 'PASS a hidden number''s hang-up: no callback, a staff note only, and its report is recorded (it used to fail with NO_CONTACT)';

-- who may run what
set local role authenticated;
select pg_temp.as_user('c4000000-0000-0000-0000-000000000002');
do $$ begin
  begin perform public.zella_admin_industry_summary(); raise exception 'a business member read the platform summary';
  exception when others then if sqlerrm !~ 'NOT_ALLOWED' then raise; end if; end;
  begin perform public.zella_caller_spoke('{}'); raise exception 'a signed in user ran zella_caller_spoke';
  exception when insufficient_privilege then null; end;
  begin perform public.zella_record_inbound_call('x', null, null, null, null, null, 1, null, null, null, null, false, true); raise exception 'a signed in user ran the writer';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$
declare f regprocedure;
begin
  for f in select unnest(array['public.zella_caller_spoke(jsonb)'::regprocedure,
             'public.zella_record_inbound_call(text,text,text,text,timestamptz,timestamptz,integer,text,text,text,text,boolean,boolean)'::regprocedure]) loop
    if has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute') or not has_function_privilege('service_role', f, 'execute') then
      raise exception '% grants', f;
    end if;
  end loop;
  for f in select unnest(array['public.zella_call_answered(text,text,timestamptz,integer,text,boolean,text,boolean,integer)'::regprocedure,
             'public.zella_call_answered_min_seconds()'::regprocedure]) loop
    if has_function_privilege('anon', f, 'execute') or not has_function_privilege('authenticated', f, 'execute') then raise exception '% grants', f; end if;
  end loop;
  if (select proconfig from pg_proc where oid = 'public.zella_call_answered_min_seconds()'::regprocedure) is distinct from array['search_path=""']
     or (select proconfig from pg_proc where oid = 'public.zella_caller_spoke(jsonb)'::regprocedure) is distinct from array['search_path=""']
     or (select proconfig from pg_proc where oid = 'public.zella_record_inbound_call(text,text,text,text,timestamptz,timestamptz,integer,text,text,text,text,boolean,boolean)'::regprocedure) is distinct from array['search_path=""']
     or (select provolatile from pg_proc where oid = 'public.zella_call_answered(text,text,timestamptz,integer,text,boolean,text,boolean,integer)'::regprocedure) <> 'i'
     or (select prosecdef from pg_proc where oid = 'public.zella_call_answered(text,text,timestamptz,integer,text,boolean,text,boolean,integer)'::regprocedure) then
    raise exception 'function settings';
  end if;
  if (select reloptions from pg_class where oid = 'public.calls_view'::regclass) is distinct from array['security_invoker=false', 'security_barrier=true'] then raise exception 'calls_view options lost'; end if;   -- production's since sql/zella_db_small_fixes.sql (13 Dec 2026)
end $$;
select 'PASS the writer and zella_caller_spoke are server only; signed-in users (not anon) can run the definition and its line, which calls_view needs; search_path pinned where a function reads anything; calls_view keeps its options';
rollback;
