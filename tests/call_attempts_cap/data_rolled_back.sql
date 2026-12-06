\set ON_ERROR_STOP on
do $$ begin
  assert (select trigger_config ->> 'max_attempts' from public.automations where id = 'cb500000-0000-0000-0000-000000000011') = '3', 'the saved 3 is back';
  assert (select max_attempts from public.callbacks where id = 'cb500000-0000-0000-0000-000000000013') = 3, 'the open callback''s 3 is back';
  assert (select auto_call from public.callbacks where id = 'cb500000-0000-0000-0000-000000000018'), 'the AI is back on the callback the file turned off';
  assert (select column_default from information_schema.columns where table_schema = 'public' and table_name = 'callbacks' and column_name = 'max_attempts') = '3', 'default 3 again';
  assert (select count(*) from public.industry_configurations c, unnest(array['missed_call_follow_up', 'new_lead_callback']) t
           where (c.automation_defaults #>> array[t, 'settings', 'max_attempts']) = '3') = 12,   -- the 12 that sql/zella_industry_data.sql seeds
    'the industries'' 3s are back';
end $$;
select 'PASS the rollback restores every lowered value exactly and the default 3';
