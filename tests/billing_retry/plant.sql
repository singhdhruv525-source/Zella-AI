-- a planted fault for tests/lib/plant.sh (isolated copies only): an uncharged text is never escalated
do $$ declare f regprocedure := (select oid from pg_proc where proname = 'zella_billing_retry_charges' and pronamespace = 'public'::regnamespace); d text := pg_get_functiondef(f); begin
  execute replace(d, 'status = case when attempts >= 4 then ''escalated'' else status end', 'status = status'); if pg_get_functiondef(f) = d then raise exception 'the rule was not found'; end if; end $$;
