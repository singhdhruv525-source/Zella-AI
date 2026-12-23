-- The admin dashboard never shows a customer's phone number (D-292), on an ISOLATED copy of production with
-- sql/zella_call_answered.sql, sql/zella_call_answered_readers.sql and sql/zella_admin_no_caller_numbers.sql applied
-- (tests/admin_no_caller_numbers/run.sh). Fake numbers only (SEC-4). Everything is rolled back.
\set ON_ERROR_STOP on
\timing off
begin;
set local client_min_messages = warning;
create or replace function pg_temp.as_user(u text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal2')::text, true) $$;
-- a customer number in any written form (separators removed: +1 (555) 555-0101 is 15555550101), the local form
-- 5550102, or the old masked form (…0101); timestamps and ids never hold these runs
create or replace function pg_temp.leaks(doc jsonb) returns text language sql as $$
  select string_agg(distinct m[1], ', ') from regexp_matches(regexp_replace(doc::text, '[ ().+-]', '', 'g'), '(55555501\d\d|5550102|…010\d)', 'g') m $$;

insert into public.businesses (id, name, industry_id, onboarding_status, timezone) values
  ('aaaaaaaa-0000-4000-8000-00000000d292', 'Numbers Test', (select id from public.industries order by slug limit 1), 'active', 'UTC');
insert into auth.users (id, email, invited_at) values ('c4000000-0000-0000-0000-00000000d292', 'owner@example.com', now());
insert into public.platform_admins (user_id, role) values ('c4000000-0000-0000-0000-00000000d292', 'zella_owner');

-- calls: inbound with a number, outbound to a customer, inbound with no number; the customer's number is also written
-- in the summary, transcript, note, escalation reason, failure details, a tool error and a callback.
-- A transcript is first stored only for a business that records (zella_recording_per_plan, applied 20 Dec 2026, tested
-- in tests/recording_per_plan); these calls stand for one that does, so its trigger is off for this insert only, in
-- this transaction, which is rolled back. What is checked is how the admin reads show what is stored.
alter table public.calls disable trigger zella_calls_recording_plan;
insert into public.calls (id, business_id, direction, status, from_number, to_number, external_call_id, created_at, started_at,
                          summary, transcript, outcome_note, escalation_reason, failure_context, failure_reason) values
  ('aaaaaaaa-1111-4000-8000-000000000001', 'aaaaaaaa-0000-4000-8000-00000000d292', 'inbound', 'completed', '+15555550101', '+15550009000', 'nn-1',
   now() - interval '1 hour', now() - interval '1 hour',
   'Caller asked to be called back on (555) 555-0101 after 2026-12-14 10:30.', 'Caller: my number is +1 555 555 0101, or 555-0102 at work.',
   'Call 555.555.0101 back', 'Wants a person at 5555550101', '{"provider": {"from": "+15555550101", "code": 42}}',
   'Provider error: could not reach +15555550101'),
  ('aaaaaaaa-1111-4000-8000-000000000002', 'aaaaaaaa-0000-4000-8000-00000000d292', 'outbound', 'completed', '+15550009000', '+15555550104', 'nn-2',
   now() - interval '2 hours', now() - interval '2 hours', null, null, null, null, null, null),
  ('aaaaaaaa-1111-4000-8000-000000000003', 'aaaaaaaa-0000-4000-8000-00000000d292', 'inbound', 'completed', null, '+15550009000', 'nn-3',
   now() - interval '3 hours', now() - interval '3 hours', null, null, null, null, null, null);
alter table public.calls enable trigger zella_calls_recording_plan;
insert into public.ai_tool_calls (business_id, provider_call_id, tool, status, error)
values ('aaaaaaaa-0000-4000-8000-00000000d292', 'nn-1', 'book', 'failed', 'Could not text +15555550101: refused');
insert into public.callbacks (business_id, call_id, status, reason, outcome)
values ('aaaaaaaa-0000-4000-8000-00000000d292', 'aaaaaaaa-1111-4000-8000-000000000001', 'new', 'missed_call', 'Left a message at 5555550101');
insert into public.customers (id, business_id, first_name, phone) values
  ('aaaaaaaa-4444-4000-8000-000000000001', 'aaaaaaaa-0000-4000-8000-00000000d292', 'Pat', '+15555550106');
-- texts: inbound from a customer, outbound to a customer; an email with a number in its subject and body
insert into public.sms_messages (id, business_id, direction, status, from_number, to_number, message_body, metadata, created_at, customer_id) values
  ('aaaaaaaa-2222-4000-8000-000000000001', 'aaaaaaaa-0000-4000-8000-00000000d292', 'inbound', 'received', '+15555550105', '+15550009000',
   'Text me at 555 555 0105 please', '{"raw": {"from": "+15555550105"}, "error": "none"}', now() - interval '1 hour', null),
  ('aaaaaaaa-2222-4000-8000-000000000002', 'aaaaaaaa-0000-4000-8000-00000000d292', 'outbound', 'failed', '+15550009000', '+15555550106',
   'Your booking is confirmed', '{"error": "Number +15555550106 is not reachable"}', now() - interval '1 hour', 'aaaaaaaa-4444-4000-8000-000000000001');
insert into public.email_messages (id, business_id, direction, status, to_email, from_email, subject, body_text, created_at) values
  ('aaaaaaaa-3333-4000-8000-000000000001', 'aaaaaaaa-0000-4000-8000-00000000d292', 'inbound', 'received', 'shop@example.com', 'pat@example.com',
   'Call me on 555-555-0107', 'Hi, my cell is +1 (555) 555-0107. Thanks', now() - interval '1 hour');

select pg_temp.as_user('c4000000-0000-0000-0000-00000000d292');
set local role authenticated;
do $$
declare calls jsonb; d1 jsonb; d2 jsonb; d3 jsonb; byq jsonb; sms jsonb; sd1 jsonb; sd2 jsonb; em jsonb; ed jsonb; l text;
begin
  calls := public.zella_admin_calls(now() - interval '1 day', null, 'aaaaaaaa-0000-4000-8000-00000000d292', null, null, null, false, null, 100, 0);
  d1 := public.zella_admin_call_detail('aaaaaaaa-1111-4000-8000-000000000001', true);
  d2 := public.zella_admin_call_detail('aaaaaaaa-1111-4000-8000-000000000002', true);
  d3 := public.zella_admin_call_detail('aaaaaaaa-1111-4000-8000-000000000003', true);
  byq := public.zella_admin_calls(now() - interval '1 day', null, null, null, null, null, false, '5555550101', 100, 0);
  sms := public.zella_admin_messages('sms', now() - interval '1 day', null, 'aaaaaaaa-0000-4000-8000-00000000d292', null, null, null, null, 100, 0);
  sd1 := public.zella_admin_message_detail('sms', 'aaaaaaaa-2222-4000-8000-000000000001', true);
  sd2 := public.zella_admin_message_detail('sms', 'aaaaaaaa-2222-4000-8000-000000000002', true);
  em := public.zella_admin_messages('email', now() - interval '1 day', null, 'aaaaaaaa-0000-4000-8000-00000000d292', null, null, null, null, 100, 0);
  ed := public.zella_admin_message_detail('email', 'aaaaaaaa-3333-4000-8000-000000000001', true);

  l := pg_temp.leaks(calls); if l is not null then raise exception 'zella_admin_calls shows customer digits: %', l; end if;
  raise warning 'PASS the calls list shows no customer digits';
  if (select count(*) from jsonb_array_elements(calls -> 'rows') r where r ? 'caller' and r -> 'caller' = 'null'::jsonb) <> 3 then
    raise exception 'the calls list should keep the caller key, empty: %', calls -> 'rows';
  end if;
  if (select string_agg((r ->> 'caller_withheld'), ',' order by r ->> 'created_at') from jsonb_array_elements(calls -> 'rows') r) <> 'true,false,false' then
    raise exception 'caller_withheld wrong: %', calls -> 'rows';
  end if;
  raise warning 'PASS the calls list says only whether the caller gave a number (caller_withheld), the caller key kept and empty';
  if (select count(*) from jsonb_array_elements(byq -> 'rows') r where r ->> 'id' = 'aaaaaaaa-1111-4000-8000-000000000001') <> 1 or pg_temp.leaks(byq) is not null then
    raise exception 'searching by the number should still find the call, without showing it: %', byq;
  end if;
  raise warning 'PASS support still finds a call by the number the customer reads out, and the answer shows no digits';

  l := pg_temp.leaks(d1); if l is not null then raise exception 'call detail (inbound) shows customer digits: % in %', l, d1; end if;
  l := pg_temp.leaks(d2); if l is not null then raise exception 'call detail (outbound) shows customer digits: % in %', l, d2; end if;
  raise warning 'PASS call details show no customer digits: summary, transcript, note, escalation, failure reason and details, tool error, callback';
  if d1 #>> '{call,from}' is not null or d2 #>> '{call,to}' is not null then raise exception 'the customer side of a call should be empty'; end if;
  if d1 #>> '{call,to}' is null or d2 #>> '{call,from}' is null or d1 #>> '{call,number}' <> '+15550009000' then
    raise exception 'the business side of a call should stay: %', d1 -> 'call';
  end if;
  if (d1 #>> '{call,caller_withheld}')::boolean or not (d3 #>> '{call,caller_withheld}')::boolean then raise exception 'detail caller_withheld wrong'; end if;
  raise warning 'PASS the business''s own number stays; the customer''s side is empty; caller_withheld is right';
  if d1 #>> '{content,summary}' not like '%[number hidden]%' or d1 #>> '{content,summary}' not like '%2026-12-14 10:30%'
     or d1 #>> '{content,transcript}' <> 'Caller: my number is [number hidden], or [number hidden] at work.' then
    raise exception 'the summary or transcript was not hidden as expected: %', d1 -> 'content';
  end if;
  if d1 #>> '{call,failure_context,provider,code}' <> '42' then raise exception 'failure details lost a non number value'; end if;
  raise warning 'PASS numbers in the text become [number hidden]; dates and other values are kept';

  l := pg_temp.leaks(sms); if l is not null then raise exception 'the texts list shows customer digits: %', l; end if;
  l := pg_temp.leaks(sd1); if l is not null then raise exception 'text detail (inbound) shows customer digits: % in %', l, sd1; end if;
  l := pg_temp.leaks(sd2); if l is not null then raise exception 'text detail (outbound) shows customer digits: % in %', l, sd2; end if;
  if sd1 #>> '{message,to}' is null or sd2 #>> '{message,from}' is null then raise exception 'the business side of a text should stay'; end if;
  if sd1 #>> '{content,body}' <> 'Text me at [number hidden] please' then raise exception 'text body not hidden: %', sd1 -> 'content'; end if;
  raise warning 'PASS texts: lists, details, bodies, errors and metadata show no customer digits; the business side stays';
  l := pg_temp.leaks(em) || pg_temp.leaks(ed);
  if pg_temp.leaks(em) is not null or pg_temp.leaks(ed) is not null then raise exception 'email shows customer digits: % %', em, ed; end if;
  -- (on production now sql/zella_admin_email_mask.sql masks the address too: never the whole of it, never a digit)
  if ed #>> '{message,from}' <> (case when current_setting('zt.now', true) = '1' then 'p…@example.com' else 'pat@example.com' end) then raise exception 'email address: %', ed #>> '{message,from}'; end if;
  raise warning 'PASS emails: subject and body show no phone digits; addresses unchanged';
end $$;
reset role;

-- Find a call: the last 4 digits still find it; the answer never shows them
do $$
declare s jsonb;
begin
  s := public.zella_aiphone_call_search('c4000000-0000-0000-0000-00000000d292', null, '0101', now() - interval '1 day', now() + interval '1 minute', 'test of hidden numbers');
  -- the answer's list is "calls" (sql/zella_call_search.sql); a missing list fails here rather than passing unchecked
  if (s ->> 'total')::int <> 1 or jsonb_typeof(s -> 'calls') <> 'array' or jsonb_array_length(s -> 'calls') <> 1
     or pg_temp.leaks(s -> 'calls') is not null or not (s -> 'calls' -> 0 ? 'caller') or s #> '{calls,0,caller}' <> 'null'::jsonb
     or (s #>> '{calls,0,caller_withheld}')::boolean is distinct from false then
    raise exception 'Find a call: %', s;
  end if;
  raise warning 'PASS Find a call still finds a call by the last 4 digits and shows none';
end $$;

-- the helpers: server only, and no data
do $$ begin
  if has_function_privilege('authenticated', 'public.zella_hide_phone_numbers(text)', 'execute')
     or has_function_privilege('anon', 'public.zella_hide_phone_numbers_json(jsonb)', 'execute') then
    raise exception 'the helpers should not be callable by signed-in users or the public';
  end if;
  -- a date right before a number, two numbers in a row, a +1 number with spaces, a local number with a space (CodeAnt on #818)
  if public.zella_hide_phone_numbers('Booked 2026-12-14 555-123-4567 tomorrow') <> 'Booked 2026-12-14 [number hidden] tomorrow'
     or public.zella_hide_phone_numbers('Try 555-555-0101 555-555-0102 please') <> 'Try [number hidden] [number hidden] please'
     or public.zella_hide_phone_numbers('Call +1 555 555 0101 now') <> 'Call [number hidden] now'
     or public.zella_hide_phone_numbers('Desk 555 0142 or 555-0143') <> 'Desk [number hidden] or [number hidden]'
     or public.zella_hide_phone_numbers('555-555-0101 2026-12-14') <> '[number hidden] 2026-12-14'
     or public.zella_hide_phone_numbers('Booked 2026-12-14 10:30 for 2 people') <> 'Booked 2026-12-14 10:30 for 2 people'
     -- a number read out digit by digit, as a transcript can write it (CodeAnt on #818)
     or public.zella_hide_phone_numbers('It is 5 5 5 5 5 5 0 1 0 1 thanks') <> 'It is [number hidden] thanks' then
    raise exception 'numbers next to dates or each other: %, %, %, %, %, %', public.zella_hide_phone_numbers('Booked 2026-12-14 555-123-4567 tomorrow'),
      public.zella_hide_phone_numbers('Try 555-555-0101 555-555-0102 please'), public.zella_hide_phone_numbers('Call +1 555 555 0101 now'),
      public.zella_hide_phone_numbers('Desk 555 0142 or 555-0143'), public.zella_hide_phone_numbers('555-555-0101 2026-12-14'),
      public.zella_hide_phone_numbers('Booked 2026-12-14 10:30 for 2 people');
  end if;
  raise warning 'PASS a number next to a date or another number is hidden on its own; the date stays';
  -- CodeAnt on #818: a number split across transcript lines, or written with slashes, is hidden too; a date with slashes stays
  if public.zella_hide_phone_numbers(E'Call me at 555-555\n0101 thanks') <> 'Call me at [number hidden] thanks'
     or public.zella_hide_phone_numbers(E'Number is 555\r\n555\r\n0101.') <> 'Number is [number hidden].'
     or public.zella_hide_phone_numbers('Fax 555/123/4567 today') <> 'Fax [number hidden] today'
     or public.zella_hide_phone_numbers('Booked 12/14/2026 at 10:30') <> 'Booked 12/14/2026 at 10:30' then
    raise exception 'numbers across lines or with slashes: %, %, %, %', public.zella_hide_phone_numbers(E'Call me at 555-555\n0101 thanks'),
      public.zella_hide_phone_numbers(E'Number is 555\r\n555\r\n0101.'), public.zella_hide_phone_numbers('Fax 555/123/4567 today'),
      public.zella_hide_phone_numbers('Booked 12/14/2026 at 10:30');
  end if;
  raise warning 'PASS a number split across lines or written with slashes is hidden; a date with slashes stays';
  if public.zella_hide_phone_numbers('Order 42, total $1,234.56, ref 2026, room 12') <> 'Order 42, total $1,234.56, ref 2026, room 12'
     or public.zella_hide_phone_numbers(null) is not null then
    raise exception 'text without a phone number must come back unchanged';
  end if;
  raise warning 'PASS the helpers are server only and leave text without a phone number unchanged';
end $$;
rollback;
