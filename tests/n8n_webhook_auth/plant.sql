-- a planted fault for tests/lib/plant.sh (isolated copies only): an old signed event is accepted again
do $$ declare f regprocedure := (select oid from pg_proc where proname = 'zella_n8n_resend_auth' and pronamespace = 'public'::regnamespace); d text := pg_get_functiondef(f); begin
  execute replace(d, '> 300 then', '> 300000000 then'); if pg_get_functiondef(f) = d then raise exception 'the rule was not found'; end if; end $$;
