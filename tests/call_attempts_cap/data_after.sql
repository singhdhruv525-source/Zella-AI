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
         = '{"automations": 1, "open_callbacks": 1, "max_call_attempts_above": 2}', 'the audit row counts what changed';
end $$;
select 'PASS only call automations and open callbacks above 2 were lowered, each kept for the rollback, one audit row per business';
