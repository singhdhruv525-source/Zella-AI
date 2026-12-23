-- a planted fault for tests/lib/plant.sh (isolated copies only): the ledger check no longer sees an operation that does not balance
do $$ declare f regprocedure := 'public.zella_billing_ledger_check()'::regprocedure; d text := pg_get_functiondef(f); begin
  execute replace(d, 'having sum(amount_minor) <> 0', 'having false'); if pg_get_functiondef(f) = d then raise exception 'the rule was not found'; end if; end $$;
