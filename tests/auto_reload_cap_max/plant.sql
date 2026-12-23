-- a planted fault for tests/lib/plant.sh (isolated copies only): a save above the plan's highest is no longer refused
do $$ declare f regprocedure := (select oid from pg_proc where proname = 'zella_auto_reload_save' and pronamespace = 'public'::regnamespace); d text := pg_get_functiondef(f); begin
  execute replace(d, 'raise exception ''CAP_ABOVE_PLAN''', 'raise debug ''CAP_ABOVE_PLAN'''); if pg_get_functiondef(f) = d then raise exception 'the rule was not found'; end if; end $$;
