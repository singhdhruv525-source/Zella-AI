-- a planted fault for tests/lib/plant.sh (isolated copies only): a call is rounded down to whole minutes
do $$ declare f regprocedure := (select oid from pg_proc where proname = 'zella_billing_charge_call' and pronamespace = 'public'::regnamespace); d text := pg_get_functiondef(f); begin
  execute replace(d, 'ceil(v_secs / 60.0)', 'floor(v_secs / 60.0)'); if pg_get_functiondef(f) = d then raise exception 'the rule was not found'; end if; end $$;
