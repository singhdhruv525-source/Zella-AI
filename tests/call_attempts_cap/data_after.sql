-- After the migration: only values above 2 on call automations and open callbacks were lowered, each recorded.
\set ON_ERROR_STOP on
do $$ begin
  assert (select trigger_config from public.automations where id = 'cb500000-0000-0000-0000-000000000011') = '{"max_attempts":2,"minutes_after":0}', 'a saved 3 on a call automation reads 2';
  assert (select trigger_config ->> 'max_attempts' from public.automations where id = 'cb500000-0000-0000-0000-000000000012') = '3', 'quote follow-up untouched';
  assert (select trigger_config ->> 'max_attempts' from public.automations where id = 'cb500000-0000-0000-0000-000000000021') = '2', 'a saved 2 untouched';
  assert (select max_attempts from public.callbacks where id = 'cb500000-0000-0000-0000-000000000013') = 2, 'an open callback with 3 now has 2';
  assert (select max_attempts from public.callbacks where id = 'cb500000-0000-0000-0000-000000000014') = 3, 'a completed callback keeps its history';
  assert (select count(*) from public.audit_logs where action = 'automation.call_attempts_capped') = 1, 'one audit row, for the one business changed';
  assert (select old_data from public.audit_logs where action = 'automation.call_attempts_capped' and business_id = 'cb500000-0000-0000-0000-000000000010')
         = '{"automations": 1, "open_callbacks": 1, "max_call_attempts_above": 2, "exhausted_callbacks_ai_off": 1}', 'the audit row counts what changed';
  assert (select status || '/' || max_attempts from public.callbacks where id = 'cb500000-0000-0000-0000-000000000015') = 'contacted/3', 'a contacted callback keeps its history';
  -- an open callback already at 2 of 2 with auto_call on: the AI is turned off, no third call (CodeAnt review, PR #286)
  assert (select status || '/' || attempts || '/' || max_attempts || '/' || auto_call from public.callbacks where id = 'cb500000-0000-0000-0000-000000000018')
         = 'scheduled/2/2/false', 'an open callback already at its limit gets no third AI call';
  assert (select auto_call from public.callbacks where id = 'cb500000-0000-0000-0000-000000000019'), 'one whose final attempt is in progress keeps auto_call';
  -- scheduled again by staff: it tries at most 2 times (CodeAnt nitpick, PR #286)
  update public.callbacks set status = 'scheduled' where id = 'cb500000-0000-0000-0000-000000000015';
  assert (select max_attempts from public.callbacks where id = 'cb500000-0000-0000-0000-000000000015') = 2, 'a contacted callback scheduled again tries at most 2 times';
  assert (select auto_call from public.callbacks where id = 'cb500000-0000-0000-0000-000000000015'), 'with 1 attempt made, the AI still makes the second';
  -- one that already had its 2 attempts, scheduled again by a worker (no staff member, so no new sequence, D-192): the
  -- AI never makes a third call; staff call (CodeAnt review, PR #286)
  update public.callbacks set status = 'scheduled', due_at = now() - interval '1 minute' where id = 'cb500000-0000-0000-0000-000000000017';
  assert (select status || '/' || attempts || '/' || max_attempts || '/' || auto_call from public.callbacks where id = 'cb500000-0000-0000-0000-000000000017')
         = 'scheduled/2/2/false', 'an exhausted callback scheduled again is for staff, not a third AI call';
  assert not exists (select 1 from public.industry_configurations c, unnest(array['missed_call_follow_up', 'new_lead_callback']) t
                     where (c.automation_defaults #>> array[t, 'settings', 'max_attempts'])::numeric > 2), 'no industry starts call automations above 2';
  assert (select count(*) from public.zella_call_attempts_cap_industry_backup where source = 'configuration') > 0, 'the industries'' earlier values are kept';
  assert exists (select 1 from public.industry_configurations c where (c.automation_defaults #>> '{quote_follow_up,settings,max_attempts}') = '3'),
    'quote follow-ups (texts or emails) keep their 3';
end $$;
select 'PASS only call automations and open callbacks above 2 were lowered, each kept for the rollback, one audit row per business; industries start at 2';
