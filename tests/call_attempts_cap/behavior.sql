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
rollback;
