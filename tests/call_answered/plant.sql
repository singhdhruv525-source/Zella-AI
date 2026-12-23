-- a planted fault for tests/lib/plant.sh (isolated copies only): a silent caller counts as answered
do $$ declare f regprocedure := (select oid from pg_proc where proname = 'zella_call_answered' and pronamespace = 'public'::regnamespace); d text := pg_get_functiondef(f); begin
  execute replace(replace(d, 'and p_caller_spoke is not false', ''), 'p_ai_handled and p_caller_spoke and', 'p_ai_handled and'); if pg_get_functiondef(f) = d then raise exception 'the rule was not found'; end if; end $$;
