-- a planted fault for tests/lib/plant.sh (isolated copies only): the receptionist's instructions lose the rule that
-- card numbers are never taken
do $plant$
declare f regprocedure; d text; n text; hits int := 0;
begin
  for f in select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prosrc like '%PAYMENT DETAILS (a Zella Voice rule%' loop
    d := pg_get_functiondef(f); n := replace(d, 'PAYMENT DETAILS (a Zella Voice rule', 'PAYMENTS (a suggestion');
    execute n; hits := hits + 1;
  end loop;
  if hits = 0 then raise exception 'plant: no function carries the rule'; end if;
end $plant$;
