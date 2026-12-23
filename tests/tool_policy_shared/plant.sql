-- a planted fault for tests/lib/plant.sh (isolated copies only): a business's settings can turn emergencies off
do $$ declare f regprocedure := (select oid from pg_proc where proname = 'zella_tool_refusal' and pronamespace = 'public'::regnamespace); d text := pg_get_functiondef(f); begin
  execute replace(d, 'if p_tool = ''report_emergency'' then return null; end if;', ''); if pg_get_functiondef(f) = d then raise exception 'the rule was not found'; end if; end $$;
