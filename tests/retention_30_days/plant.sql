-- a planted fault for tests/lib/plant.sh (isolated copies only): a closed business's 30 days are 90 again
do $$ declare f text; begin
  foreach f in array array['public.zella_business_before_trigger()', 'public.zella_business_lifecycle_trigger()'] loop
    execute replace(replace(pg_get_functiondef(f::regprocedure), '), 30);', '), 90);'), 'interval ''30 days''', 'interval ''90 days'''); end loop;
end $$;
update public.platform_settings set value = '90' where key = 'retention_days';
