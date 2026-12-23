-- a planted fault for tests/lib/plant.sh (isolated copies only): bookings the team made count as the receptionist's
do $$ declare f regprocedure := (select oid from pg_proc where proname = 'zella_check_business_moments' and pronamespace = 'public'::regnamespace); d text := pg_get_functiondef(f); begin
  execute replace(d, $x$in ('ai', 'phone', 'ai_call')$x$, $x$is not null$x$); if pg_get_functiondef(f) = d then raise exception 'the rule was not found'; end if; end $$;
