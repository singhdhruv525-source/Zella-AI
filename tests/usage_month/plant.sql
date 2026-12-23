-- a planted fault for tests/lib/plant.sh (isolated copies only): the usage month is the UTC month again
do $$ declare f regprocedure := (select oid from pg_proc where proname = 'zella_business_month' and pronamespace = 'public'::regnamespace); d text := pg_get_functiondef(f); begin
  execute replace(d, 'nullif(trim(b.timezone), '''')', '''UTC''::text'); if pg_get_functiondef(f) = d then raise exception 'the zone was not found'; end if; end $$;
