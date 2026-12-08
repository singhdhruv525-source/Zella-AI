-- At most 2 call attempts per sequence (owner decision PL2, 5 Dec 2026, D-103; COM-4). Fake values only (SEC-4).
-- One transaction on an isolated database, rolled back at the end.
\set ON_ERROR_STOP on
begin;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('ca000000-0000-0000-0000-000000000010', 'Attempts A', 'UTC', true, 'active');

create function pg_temp.refused(p_sql text, p_code text) returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when others then
  return sqlerrm like p_code || '%';
end $$;

-- 1. the automation settings: a call automation saves at most 2 tries; messages keep their own choices
do $$ begin
  assert public.zella_clean_automation_config('missed_call_follow_up', '{"max_attempts":3}') = '{"max_attempts":2}', 'missed call: 3 is saved as 2';
  assert public.zella_clean_automation_config('new_lead_callback', '{"max_attempts":3}') = '{"max_attempts":2}', 'new lead: 3 is saved as 2';
  assert public.zella_clean_automation_config('missed_call_follow_up', '{"max_attempts":1}') = '{"max_attempts":1}', '1 stays 1';
  assert public.zella_clean_automation_config('new_lead_callback', '{"max_attempts":2}') = '{"max_attempts":2}', '2 stays 2';
  assert pg_temp.refused($q$select public.zella_clean_automation_config('missed_call_follow_up', '{"max_attempts":4}')$q$, 'BAD_FIELD:max_attempts'), '4 is refused as before';
  assert pg_temp.refused($q$select public.zella_clean_automation_config('missed_call_follow_up', '{"max_attempts":"2"}')$q$, 'BAD_FIELD:max_attempts'), 'text is refused as before';
  assert public.zella_clean_automation_config('quote_follow_up', '{"max_attempts":3}') = '{"max_attempts":3}', 'quote follow-ups (texts or emails) are not call attempts';
end $$;
select 'PASS call automations save at most 2 tries (3 is saved as 2, 4 still refused); quote follow-ups unchanged';

-- 2. every new callback tries at most 2 times, whoever writes it
do $$ declare v uuid; begin
  v := public.zella_create_callback('ca000000-0000-0000-0000-000000000010', '+15555550111', 'missed_call');
  assert (select max_attempts from public.callbacks where id = v) = 2, 'a callback with no automation setting tries at most 2 times (was 3)';
  insert into public.callbacks (id, business_id, contact_number, reason, status, max_attempts)
  values ('ca000000-0000-0000-0000-000000000021', 'ca000000-0000-0000-0000-000000000010', '+15555550112', 'other', 'scheduled', 3);
  assert (select max_attempts from public.callbacks where id = 'ca000000-0000-0000-0000-000000000021') = 2, 'a direct insert of 3 is kept at 2';
  update public.callbacks set max_attempts = 5 where id = 'ca000000-0000-0000-0000-000000000021';
  assert (select max_attempts from public.callbacks where id = 'ca000000-0000-0000-0000-000000000021') = 2, 'an update to 5 is kept at 2';
  update public.callbacks set max_attempts = 1 where id = 'ca000000-0000-0000-0000-000000000021';
  assert (select max_attempts from public.callbacks where id = 'ca000000-0000-0000-0000-000000000021') = 1, 'fewer is allowed';
end $$;
select 'PASS every new callback tries at most 2 times (default, insert and update)';

-- 2b. a write that skips the cleaner (an older setter still running while the file applies) is kept at 2 too; quote
-- follow-ups keep theirs (CodeAnt nitpick, PR #286)
do $$ declare v uuid; begin
  insert into public.automations (business_id, name, trigger_type, status, trigger_config, actions)
  values ('ca000000-0000-0000-0000-000000000010', 'Missed', 'missed_call_follow_up', 'active', '{"max_attempts":3,"minutes_after":0}', '[]') returning id into v;
  assert (select trigger_config from public.automations where id = v) = '{"max_attempts":2,"minutes_after":0}', 'an automation written with 3 is kept at 2';
  update public.automations set trigger_config = '{"max_attempts":3}' where id = v;
  assert (select trigger_config ->> 'max_attempts' from public.automations where id = v) = '2', 'an update to 3 is kept at 2';
  insert into public.automations (business_id, name, trigger_type, status, trigger_config, actions)
  values ('ca000000-0000-0000-0000-000000000010', 'Quote', 'quote_follow_up', 'active', '{"max_attempts":3}', '[]') returning id into v;
  assert (select trigger_config ->> 'max_attempts' from public.automations where id = v) = '3', 'a quote follow-up keeps 3';
end $$;
select 'PASS an automation written without the cleaner keeps at most 2 call tries';

-- 3. the sequence: after the second unanswered attempt the callback goes to a person, no third call
do $$ declare v uuid; begin
  v := public.zella_create_callback('ca000000-0000-0000-0000-000000000010', '+15555550113', 'missed_call');
  update public.callbacks set status = 'in_progress', attempts = 1 where id = v;   -- what the claim does
  assert public.zella_record_callback_attempt(v, 'no_answer') = 'retry_scheduled', 'first unanswered attempt: tried again';
  update public.callbacks set status = 'in_progress', attempts = 2 where id = v;
  assert public.zella_record_callback_attempt(v, 'no_answer') = 'needs_review', 'second unanswered attempt: to a person, no third call';
end $$;
select 'PASS a callback stops after 2 unanswered attempts and goes to a person';

-- 3b. the final allowed attempt released before it was made (a dry run, or call settings missing): the callback goes
-- back to the AI with that attempt still to make, never stranded with auto_call off (CodeAnt review, PR #286)
do $$ declare v uuid; begin
  v := public.zella_create_callback('ca000000-0000-0000-0000-000000000010', '+15555550114', 'missed_call');
  assert (select auto_call from public.callbacks where id = v), 'the AI calls it (the missed-call automation is on)';
  update public.callbacks set status = 'in_progress', attempts = 1 where id = v;   -- what the claim does
  assert public.zella_record_callback_attempt(v, 'no_answer') = 'retry_scheduled', 'first unanswered attempt: tried again';
  update public.callbacks set status = 'in_progress', attempts = 2 where id = v;   -- the claim takes the final attempt
  assert (select auto_call from public.callbacks where id = v), 'the final attempt in progress keeps auto_call';
  assert public.zella_release_call('callback', v, 'dry_run') = 'released', 'released before it was made';
  assert (select status || '/' || attempts || '/' || auto_call from public.callbacks where id = v) = 'scheduled/1/true',
    'a released final attempt goes back to the AI, not stranded';
end $$;
select 'PASS a released final attempt goes back to the AI with that attempt still to make';

-- 4. a new sequence (owner decision D-192, 5 Dec 2026, "AI tries again"; COM-4 counts attempts per sequence): a staff
-- member who moves a callback whose 2 AI attempts are used up to a new time starts a new sequence of up to 2 AI calls,
-- recorded in the audit. A reschedule by the AI or a worker (no signed-in member) never resets the attempts.
insert into auth.users (id, email) values ('ca000000-0000-0000-0000-0000000000a1', 'staff@example.com');
insert into public.business_members (business_id, user_id, role, status)
values ('ca000000-0000-0000-0000-000000000010', 'ca000000-0000-0000-0000-0000000000a1', 'staff', 'active');
-- the AI's two unanswered attempts on four callbacks, and two by hand on a fifth (fake values, SEC-4)
do $$ declare i int; v uuid; begin
  for i in 1..5 loop
    v := ('ca000000-0000-0000-0000-00000000003' || i)::uuid;
    insert into public.callbacks (id, business_id, contact_number, reason, status, attempts, max_attempts, auto_call)
    values (v, 'ca000000-0000-0000-0000-000000000010', '+1555555014' || i, 'missed_call', 'needs_review', 2, 2, false);
    insert into public.callback_attempts (callback_id, business_id, attempt_no, outcome, initiated_by)
    select v, 'ca000000-0000-0000-0000-000000000010', n, 'no_answer',
           case when i = 5 then 'ca000000-0000-0000-0000-0000000000a1' else 'system' end from generate_series(1, 2) n;
  end loop;
  update public.callbacks set status = 'contacted', outcome = 'connected' where id = 'ca000000-0000-0000-0000-000000000032';
end $$;

-- the AI or a worker reschedules (no signed-in member): the attempts stay used up, no third AI call
do $$ begin
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claim.role', 'service_role', true);
  perform public.zella_reschedule_callback('ca000000-0000-0000-0000-000000000033', now() + interval '1 day');
  assert (select status || '/' || attempts || '/' || auto_call from public.callbacks where id = 'ca000000-0000-0000-0000-000000000033')
         = 'scheduled/2/false', 'a reschedule by the AI or a worker keeps the attempts used up and the AI off';
  update public.callbacks set preferred_at = now() + interval '2 days', status = 'scheduled' where id = 'ca000000-0000-0000-0000-000000000034';
  assert (select attempts || '/' || auto_call from public.callbacks where id = 'ca000000-0000-0000-0000-000000000034') = '2/false',
    'a worker write moving the time keeps the attempts used up';
  assert not exists (select 1 from public.audit_logs where action = 'callback.new_sequence'), 'no new sequence recorded for them';
end $$;
select 'PASS a reschedule by the AI or a worker never resets the attempts: no third AI call';

-- a staff member moves them to a new time: a new sequence, recorded in the audit
do $$ declare v uuid := 'ca000000-0000-0000-0000-000000000031'; begin
  perform set_config('request.jwt.claim.sub', 'ca000000-0000-0000-0000-0000000000a1', true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
  assert public.zella_update_callback(v, p_preferred_at => now() + interval '1 day') = 'scheduled', 'moved by staff';
  assert (select status || '/' || attempts || '/' || max_attempts || '/' || auto_call from public.callbacks where id = v)
         = 'scheduled/0/2/true', 'staff moving a used-up callback starts a new sequence: 0 of 2, the AI calls';
  perform public.zella_reschedule_callback('ca000000-0000-0000-0000-000000000032', now() + interval '1 day');
  assert (select status || '/' || attempts || '/' || auto_call from public.callbacks where id = 'ca000000-0000-0000-0000-000000000032')
         = 'scheduled/0/true', 'a contacted callback staff schedule again starts a new sequence too';
  assert (select count(*) from public.audit_logs where action = 'callback.new_sequence') = 2, 'one audit row for each new sequence';
  assert (select user_id || '|' || entity_type || '|' || (old_data ->> 'attempts') || '|' || (new_data ->> 'attempts') || '|' || (new_data ->> 'decision')
            from public.audit_logs where action = 'callback.new_sequence' and entity_id = v)
         = 'ca000000-0000-0000-0000-0000000000a1|callback|2|0|D-192', 'the audit row names the staff member and the attempts before and after';
  -- the AI gets up to 2 more calls, then the callback goes to a person again (what the claim and the worker do)
  perform set_config('request.jwt.claim.sub', '', true);
  perform set_config('request.jwt.claim.role', 'service_role', true);
  update public.callbacks set status = 'in_progress', attempts = 1 where id = v;
  assert public.zella_record_callback_attempt(v, 'no_answer') = 'retry_scheduled', 'the new sequence''s first AI call: tried again';
  update public.callbacks set status = 'in_progress', attempts = 2 where id = v;
  assert public.zella_record_callback_attempt(v, 'no_answer') = 'needs_review', 'its second: to a person, no third call';
  assert (select attempts || '/' || auto_call from public.callbacks where id = v) = '2/false', 'used up again';
end $$;
select 'PASS a staff member moving a used-up callback starts a new sequence of up to 2 AI calls, recorded in the audit';

-- a callback the AI never called (staff called it by hand) stays with staff; and with the business's call automation
-- off, the AI doesn't call again
do $$ begin
  perform set_config('request.jwt.claim.sub', 'ca000000-0000-0000-0000-0000000000a1', true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
  perform public.zella_update_callback('ca000000-0000-0000-0000-000000000035', p_preferred_at => now() + interval '1 day');
  assert (select attempts || '/' || auto_call from public.callbacks where id = 'ca000000-0000-0000-0000-000000000035') = '2/false',
    'a callback staff called by hand stays with staff';
  update public.automations set status = 'paused' where business_id = 'ca000000-0000-0000-0000-000000000010' and trigger_type = 'missed_call_follow_up';
  perform public.zella_update_callback('ca000000-0000-0000-0000-000000000034', p_preferred_at => now() + interval '3 days');
  assert (select attempts || '/' || auto_call from public.callbacks where id = 'ca000000-0000-0000-0000-000000000034') = '2/false',
    'with the call automation off, the AI does not call again';
  assert (select count(*) from public.audit_logs where action = 'callback.new_sequence') = 2, 'no new sequence for them';
end $$;
select 'PASS a callback the AI never called, or with the call automation off, stays with staff';
rollback;
