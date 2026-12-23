-- a planted fault for tests/lib/plant.sh (isolated copies only): phone numbers in texts and summaries are no longer hidden
do $$ declare f regprocedure := (select oid from pg_proc where proname = 'zella_hide_phone_numbers' and pronamespace = 'public'::regnamespace); d text := pg_get_functiondef(f); begin
  execute regexp_replace(d, '\[number hidden\]', '\\\&', 'g'); if pg_get_functiondef(f) = d then raise exception 'the rule was not found'; end if; end $$;
