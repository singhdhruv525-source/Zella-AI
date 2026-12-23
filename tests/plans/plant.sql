-- a planted fault for tests/lib/plant.sh (isolated copies only): the plan no longer limits languages
do $$ declare f regprocedure := (select oid from pg_proc where proname = 'zella_language_plan_refusal' and pronamespace = 'public'::regnamespace); d text := pg_get_functiondef(f); begin
  execute replace(d, 'return ''PLAN_LANGUAGES''', 'return null'); if pg_get_functiondef(f) = d then raise exception 'the rule was not found'; end if; end $$;
