-- a planted fault for tests/lib/plant.sh (isolated copies only): any signed in person reads the email triggers' state
do $$ declare f regprocedure := (select oid from pg_proc where proname = 'zella_admin_email_triggers' and pronamespace = 'public'::regnamespace); d text := pg_get_functiondef(f); begin
  execute regexp_replace(d, 'perform public\.zella_admin_require\([^)]*\);', ''); if pg_get_functiondef(f) = d then raise exception 'the check was not found'; end if; end $$;
