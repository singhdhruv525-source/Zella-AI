\set ON_ERROR_STOP on
do $$ begin
  assert (select trigger_config ->> 'max_attempts' from public.automations where id = 'cb500000-0000-0000-0000-000000000011') = '3', 'the saved 3 is back';
  assert (select max_attempts from public.callbacks where id = 'cb500000-0000-0000-0000-000000000013') = 3, 'the open callback''s 3 is back';
  assert (select column_default from information_schema.columns where table_schema = 'public' and table_name = 'callbacks' and column_name = 'max_attempts') = '3', 'default 3 again';
end $$;
select 'PASS the rollback restores every lowered value exactly and the default 3';
