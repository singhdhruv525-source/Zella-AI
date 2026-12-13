-- zella_call_answered checks on an ISOLATED copy of production (tests/call_answered/run.sh). Synthetic data only, made
-- with fake numbers (SEC-4) through the real call writers (zella_record_call_status, zella_record_inbound_call, the
-- calls triggers), so each case has the columns production really fills in. Everything is rolled back.
\set ON_ERROR_STOP on
\timing off
begin;
create or replace function pg_temp.as_user(u text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
-- the definition before this file: what the Overview counted (sql/zella_admin_industry_reads.sql)
create or replace function pg_temp.old_answered(c public.calls) returns boolean language sql as $$
  select c.direction = 'inbound' and (c.answered_at is not null or c.ai_handled) $$;
create or replace function pg_temp.answered(p_ext text) returns boolean language sql as $$
  select public.zella_call_answered(c.direction, c.status, c.ended_at, c.duration_seconds, c.transfer_status, c.ai_handled, c.metadata ->> 'ended_reason',
                                    public.zella_call_answered_min_seconds())
    from public.calls c where c.external_call_id = p_ext $$;

-- two businesses in two industries (UTC, so "today" is the UTC day), each with its own number; one platform admin
-- (zella_owner) and one member of A who is not an admin
insert into public.businesses (id, name, industry_id, onboarding_status, timezone) values
  ('aaaaaaaa-0000-4000-8000-0000000000a1', 'Answer A', (select id from public.industries order by slug limit 1), 'active', 'UTC'),
  ('bbbbbbbb-0000-4000-8000-0000000000b2', 'Answer B', (select id from public.industries order by slug offset 1 limit 1), 'active', 'UTC');
insert into public.business_phone_numbers (business_id, e164, vapi_phone_number_id, label) values
  ('aaaaaaaa-0000-4000-8000-0000000000a1', '+15550001000', 'vapi-pn-A', 'Main'),
  ('bbbbbbbb-0000-4000-8000-0000000000b2', '+15550002000', 'vapi-pn-B', 'Main');
insert into auth.users (id, email, invited_at) values
  ('c4000000-0000-0000-0000-000000000001', 'owner@example.com', now()), ('c4000000-0000-0000-0000-000000000002', 'staff@example.com', now());
insert into public.platform_admins (user_id, role) values ('c4000000-0000-0000-0000-000000000001', 'zella_owner');
insert into public.business_members (business_id, user_id, role, status) values ('aaaaaaaa-0000-4000-8000-0000000000a1', 'c4000000-0000-0000-0000-000000000002', 'owner', 'active');

do $$
declare
  t0 timestamptz := now() - interval '10 minutes';
  -- st: a provider status update; rep: the provider's end-of-call report (seconds, end reason, summary, transcript)
begin
  -- a1 a person took it: the AI forwarded the call to the business's transfer number (provider: assistant-forwarded-call)
  perform public.zella_record_call_status('a1', 'in-progress', '+15550001000', 'vapi-pn-A', '+15555550101', 'inbound', t0, null);
  perform public.zella_record_call_status('a1', 'forwarding', '+15550001000', 'vapi-pn-A', '+15555550101', 'inbound', t0 + interval '40 seconds', null);
  perform public.zella_record_inbound_call('a1', '+15550001000', 'vapi-pn-A', '+15555550101', t0, t0 + interval '60 seconds', 60, 'assistant-forwarded-call', 'Asked for the owner; put through.', null, 'AI: Thank you for calling.', false);
  -- a2 the AI really handled it: a 95 second conversation the caller ended
  perform public.zella_record_call_status('a2', 'in-progress', '+15550001000', 'vapi-pn-A', '+15555550102', 'inbound', t0, null);
  perform public.zella_record_inbound_call('a2', '+15550001000', 'vapi-pn-A', '+15555550102', t0, t0 + interval '95 seconds', 95, 'customer-ended-call', 'Asked about opening hours.', null, 'AI: Thank you for calling.', false);
  -- a3 the AI picked up, the caller hung up during the greeting (4 seconds; the greeting is in the transcript, so the
  -- missed-call rule leaves it "completed")
  perform public.zella_record_call_status('a3', 'in-progress', '+15550001000', 'vapi-pn-A', '+15555550103', 'inbound', t0, null);
  perform public.zella_record_inbound_call('a3', '+15550001000', 'vapi-pn-A', '+15555550103', t0, t0 + interval '4 seconds', 4, 'customer-ended-call', 'The caller hung up.', null, 'AI: Thank you for calling Answer A. How can I help you?', false);
  -- a4 a dropped call: the assistant failed 40 seconds in
  perform public.zella_record_call_status('a4', 'in-progress', '+15550001000', 'vapi-pn-A', '+15555550104', 'inbound', t0, null);
  perform public.zella_record_inbound_call('a4', '+15550001000', 'vapi-pn-A', '+15555550104', t0, t0 + interval '40 seconds', 40, 'pipeline-error-openai-llm-failed', 'Call dropped.', null, 'AI: Thank you for calling.', false);
  -- a5 a dropped call: the line closed 3 seconds in (provider closed the connection), no transcript
  perform public.zella_record_call_status('a5', 'in-progress', '+15550001000', 'vapi-pn-A', '+15555550105', 'inbound', t0, null);
  perform public.zella_record_inbound_call('a5', '+15550001000', 'vapi-pn-A', '+15555550105', t0, t0 + interval '3 seconds', 3, 'phone-call-provider-closed-websocket', null, null, null, false);
  -- a6 voicemail: the provider ended the call as voicemail
  perform public.zella_record_call_status('a6', 'in-progress', '+15550001000', 'vapi-pn-A', '+15555550106', 'inbound', t0, null);
  perform public.zella_record_inbound_call('a6', '+15550001000', 'vapi-pn-A', '+15555550106', t0, t0 + interval '30 seconds', 30, 'voicemail', null, null, 'AI: Thank you for calling.', false);
  -- a7 a failed transfer: the caller asked for a person, the transfer did not connect, the AI came back and the call
  -- went on (70 seconds)
  perform public.zella_record_call_status('a7', 'in-progress', '+15550001000', 'vapi-pn-A', '+15555550107', 'inbound', t0, null);
  perform public.zella_record_call_status('a7', 'forwarding', '+15550001000', 'vapi-pn-A', '+15555550107', 'inbound', t0 + interval '20 seconds', null);
  perform public.zella_record_inbound_call('a7', '+15550001000', 'vapi-pn-A', '+15555550107', t0, t0 + interval '70 seconds', 70, 'customer-ended-call', 'Transfer did not go through; took a callback.', null, 'AI: connecting', true);
  -- a8 a silent caller: the provider timed the line out for silence (65 seconds)
  perform public.zella_record_call_status('a8', 'in-progress', '+15550001000', 'vapi-pn-A', '+15555550108', 'inbound', t0, null);
  perform public.zella_record_inbound_call('a8', '+15550001000', 'vapi-pn-A', '+15555550108', t0, t0 + interval '65 seconds', 65, 'silence-timed-out', null, null, 'AI: Thank you for calling. AI: Are you still there?', false);
  -- a9 still in progress
  perform public.zella_record_call_status('a9', 'in-progress', '+15550001000', 'vapi-pn-A', '+15555550109', 'inbound', now() - interval '1 minute', null);
  -- a10 ended, the end-of-call report not in yet (no duration, waiting to be reconciled)
  perform public.zella_record_call_status('a10', 'in-progress', '+15550001000', 'vapi-pn-A', '+15555550110', 'inbound', t0, null);
  perform public.zella_record_call_status('a10', 'ended', '+15550001000', 'vapi-pn-A', '+15555550110', 'inbound', t0 + interval '80 seconds', 'customer-ended-call');
  -- a11 missed: rang, nobody answered (0 seconds, no-answer), then the caller sent a text
  perform public.zella_record_call_status('a11', 'ringing', '+15550001000', 'vapi-pn-A', '+15555550111', 'inbound', t0, null);
  perform public.zella_record_inbound_call('a11', '+15550001000', 'vapi-pn-A', '+15555550111', t0, t0, 0, 'customer-did-not-answer', null, null, null, false);
  -- a12 picked up, the report never came and the sweep closed it after two hours
  perform public.zella_record_call_status('a12', 'in-progress', '+15550001000', 'vapi-pn-A', '+15555550112', 'inbound', now() - interval '3 hours', null);
  perform public.zella_sweep_open_calls();
end $$;
-- a13 an outbound call (provider status updates for outbound calls are ignored, so the row is written directly)
insert into public.calls (business_id, direction, status, from_number, to_number, external_call_id, started_at, answered_at, ended_at, duration_seconds, ai_handled)
values ('aaaaaaaa-0000-4000-8000-0000000000a1', 'outbound', 'completed', '+15550001000', '+15555550113', 'a13', now() - interval '5 minutes', now() - interval '5 minutes', now() - interval '3 minutes', 120, true);
-- the text after the missed call a11
insert into public.sms_messages (business_id, direction, status, from_number, to_number, message_body, created_at)
values ('aaaaaaaa-0000-4000-8000-0000000000a1', 'inbound', 'received', '+15555550111', '+15550001000', 'Sorry I missed you', now());
-- Business B: one real conversation, one greeting hang-up
select public.zella_record_call_status('b1', 'in-progress', '+15550002000', 'vapi-pn-B', '+15555550201', 'inbound', now() - interval '10 minutes', null);
select public.zella_record_inbound_call('b1', '+15550002000', 'vapi-pn-B', '+15555550201', now() - interval '10 minutes', now() - interval '8 minutes', 120, 'assistant-ended-call', 'Booked a visit.', null, 'AI: Thank you for calling.', false);
select public.zella_record_call_status('b2', 'in-progress', '+15550002000', 'vapi-pn-B', '+15555550202', 'inbound', now() - interval '10 minutes', null);
select public.zella_record_inbound_call('b2', '+15550002000', 'vapi-pn-B', '+15555550202', now() - interval '10 minutes', now() - interval '10 minutes' + interval '2 seconds', 2, 'customer-ended-call', null, null, 'AI: Thank you', false);

-- each case, as the writers left it
do $$
declare r record; want constant jsonb := '{"a1": true, "a2": true, "a3": false, "a4": false, "a5": false, "a6": false, "a7": true,
  "a8": false, "a9": false, "a10": false, "a11": false, "a12": false, "a13": false, "b1": true, "b2": false}';
begin
  for r in select c.external_call_id k, pg_temp.answered(c.external_call_id) got, c.status, c.transfer_status, c.duration_seconds, c.metadata ->> 'ended_reason' why
             from public.calls c where c.external_call_id = any (array(select jsonb_object_keys(want))) loop
    if r.got is distinct from (want ->> r.k)::boolean then
      raise exception 'case %: answered = %, want % (status %, transfer %, % s, %)', r.k, r.got, want ->> r.k, r.status, r.transfer_status, r.duration_seconds, r.why;
    end if;
  end loop;
  if (select count(*) from public.calls where external_call_id = any (array(select jsonb_object_keys(want)))) <> 15 then raise exception 'a case is missing'; end if;
end $$;
select 'PASS a person took it (transfer connected) and the AI handled it (95 s; a failed transfer the AI carried on) count as answered';
select 'PASS not answered: greeting hang-up (4 s), dropped calls (assistant failure; line closed at 3 s), voicemail, silent caller, missed call';
select 'PASS not answered: a call in progress, one ended without its report, one closed by the sweep with no report, an outbound call';
-- the columns are really filled in by the writers: the facts the definition reads
do $$ begin
  if (select transfer_status from public.calls where external_call_id = 'a1') <> 'connected' then raise exception 'a1 transfer_status'; end if;
  if (select transfer_status from public.calls where external_call_id = 'a7') <> 'failed' then raise exception 'a7 transfer_status'; end if;
  if (select status || '/' || duration_seconds || '/' || (ended_at is not null) || '/' || ai_handled || '/' || (answered_at is not null) from public.calls where external_call_id = 'a3') <> 'completed/4/true/true/true' then
    raise exception 'a3 is not what production writes for a greeting hang-up: %', (select row_to_json(c) from public.calls c where external_call_id = 'a3');
  end if;
  if (select status from public.calls where external_call_id = 'a11') <> 'missed' or (select status from public.calls where external_call_id = 'a9') <> 'answered'
     or (select duration_seconds from public.calls where external_call_id = 'a10') is not null
     or (select status || '/' || coalesce(duration_seconds::text, 'none') || '/' || (metadata ->> 'closed_by_sweep') from public.calls where external_call_id = 'a12') <> 'completed/none/true' then
    raise exception 'a writer did not leave the columns this test expects';
  end if;
end $$;
select 'PASS the writers fill in what the definition reads: status, ended_at, provider duration, transfer_status, end reason';
-- the old definition counted the greeting hang-up, the dropped calls, the voicemail, the silent line, the missed call
do $$ begin
  if (select count(*) from public.calls c where c.business_id = 'aaaaaaaa-0000-4000-8000-0000000000a1' and pg_temp.old_answered(c)) <> 12 then
    raise exception 'old definition counted %', (select count(*) from public.calls c where c.business_id = 'aaaaaaaa-0000-4000-8000-0000000000a1' and pg_temp.old_answered(c));
  end if;
end $$;
select 'PASS the old Overview rule counted 12 of business A''s calls as answered; the shared definition counts 3';
-- a staff outcome edit changes nothing: answered is decided from provider facts, not from a note
update public.calls set outcome = 'resolved', outcome_note = 'Marked by staff', outcome_at = now() where external_call_id = 'a3';
do $$ begin if pg_temp.answered('a3') then raise exception 'a staff outcome made a greeting hang-up answered'; end if; end $$;
select 'PASS a staff outcome on a greeting hang-up does not make it answered';
-- null safety: unknown is never "answered", and never null
do $$ begin
  if public.zella_call_answered(null, null, null, null, null, null, null, null) is distinct from false
     or public.zella_call_answered('inbound', 'completed', now(), null, null, true, null, 6) is distinct from false
     or public.zella_call_answered('inbound', 'completed', now(), 30, null, true, null, null) is distinct from false
     or public.zella_call_answered('inbound', 'answered', null, 300, null, true, null, 6) is distinct from false
     or public.zella_call_answered('inbound', 'completed', now(), 7, null, true, null, 6) is distinct from true
     or public.zella_call_answered('inbound', 'completed', now(), 6, null, true, null, 6) is distinct from false
     or public.zella_call_answered('inbound', 'completed', now(), 5, 'connected', false, null, 6) is distinct from true
     or public.zella_call_answered('inbound', 'completed', now(), 500, null, false, null, 6) is distinct from false
     or public.zella_call_answered('outbound', 'completed', now(), 500, 'connected', true, null, 6) is distinct from false
     or public.zella_call_answered_min_seconds() <> 6 then
    raise exception 'boundary or null case wrong';
  end if;
end $$;
select 'PASS unknown values (a missing line included) are not answered, false and never null; the line is "longer than 6 s"; ai_handled false needs a person';
-- one line, shared with the missed-call rule: raising missed_call_max_seconds raises it here too
insert into public.platform_settings (key, value) values ('missed_call_max_seconds', '100'::jsonb) on conflict (key) do update set value = excluded.value;
do $$ begin if pg_temp.answered('a2') or not pg_temp.answered('a1') then raise exception 'setting not followed'; end if; end $$;
update public.platform_settings set value = '"not a number"'::jsonb where key = 'missed_call_max_seconds';
do $$ begin if not pg_temp.answered('a2') or pg_temp.answered('a3') or public.zella_call_answered_min_seconds() <> 6 then raise exception 'a bad setting must fall back to 6'; end if; end $$;
update public.platform_settings set value = '-5'::jsonb where key = 'missed_call_max_seconds';
do $$ begin if public.zella_call_answered_min_seconds() <> 6 then raise exception 'a negative setting must fall back to 6'; end if; end $$;
delete from public.platform_settings where key = 'missed_call_max_seconds';
select 'PASS the seconds line is missed_call_max_seconds (the missed-call rule''s), 6 when unset or not a number';

-- the Overview: answered today per industry, each business only its own calls (TEN-7)
set local role authenticated;
select pg_temp.as_user('c4000000-0000-0000-0000-000000000001');
create temp table zz_sum on commit drop as select public.zella_admin_industry_summary() s;
reset role;
do $$
declare a int; b int;
begin
  select (e ->> 'calls_today')::int into a from zz_sum, jsonb_array_elements(s -> 'industries') e
   where (e ->> 'industry_id')::uuid = (select industry_id from public.businesses where id = 'aaaaaaaa-0000-4000-8000-0000000000a1');
  select (e ->> 'calls_today')::int into b from zz_sum, jsonb_array_elements(s -> 'industries') e
   where (e ->> 'industry_id')::uuid = (select industry_id from public.businesses where id = 'bbbbbbbb-0000-4000-8000-0000000000b2');
  if a is distinct from 3 or b is distinct from 1 then raise exception 'Overview answered today: A % (want 3), B % (want 1)', a, b; end if;
end $$;
select 'PASS the Overview counts business A''s 3 answered calls and business B''s 1, never each other''s (TEN-7)';
-- who may run what
set local role authenticated;
select pg_temp.as_user('c4000000-0000-0000-0000-000000000002');
do $$ begin
  begin perform public.zella_admin_industry_summary(); raise exception 'a business member read the platform summary';
  exception when others then if sqlerrm !~ 'NOT_ALLOWED' then raise; end if; end;
  begin perform public.zella_call_answered('inbound', 'completed', now(), 30, null, true, null, 6); raise exception 'a signed in user ran zella_call_answered';
  exception when insufficient_privilege then null; end;
  begin perform public.zella_call_answered_min_seconds(); raise exception 'a signed in user ran zella_call_answered_min_seconds';
  exception when insufficient_privilege then null; end;
end $$;
reset role;
do $$
declare f regprocedure; vol constant jsonb := '{"zella_call_answered": "i", "zella_call_answered_min_seconds": "s"}';
begin
  for f in select unnest(array['public.zella_call_answered(text,text,timestamp with time zone,integer,text,boolean,text,integer)'::regprocedure,
                               'public.zella_call_answered_min_seconds()'::regprocedure]) loop
    if has_function_privilege('anon', f, 'execute') or has_function_privilege('authenticated', f, 'execute') or not has_function_privilege('service_role', f, 'execute') then
      raise exception '% grants', f;
    end if;
    if (select proconfig from pg_proc where oid = f) is distinct from array['search_path=""'] or (select prosecdef from pg_proc where oid = f)
       or (select provolatile::text from pg_proc where oid = f) <> vol ->> (select proname::text from pg_proc where oid = f) then
      raise exception '%: search_path %, definer %, volatility %', f, (select proconfig from pg_proc where oid = f), (select prosecdef from pg_proc where oid = f), (select provolatile from pg_proc where oid = f);
    end if;
  end loop;
  if has_function_privilege('anon', 'public.zella_admin_industry_summary()', 'execute') then raise exception 'summary anon grant'; end if;
end $$;
select 'PASS a business member is refused the platform summary (NOT_ALLOWED) and can''t run either new function; only the server role can (SEC-6, SEC-7)';
select 'PASS both new functions pin search_path to empty and run as the caller; the definition is immutable, its line stable (SEC-5)';
rollback;
