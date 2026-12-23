-- a planted fault for tests/lib/plant.sh (isolated copies only): recordings are kept 90 days again, not 30
update public.data_retention_policies set days = 90 where data_class = 'call_recordings';
do $$ begin execute replace(pg_get_functiondef('public.zella_recording_period_days(uuid)'::regprocedure), '), 30);', '), 90);'); exception when undefined_function then null; end $$;
