-- a planted fault for tests/lib/plant.sh (isolated copies only): a number of one business with the Vapi phone ID of
-- another is routed to the number's business again instead of to nobody
do $plant$
declare d text := pg_get_functiondef('public.zella_business_for_number(text,text,uuid)'::regprocedure); n text;
begin
  n := regexp_replace(d, '(routing conflict alert not raised.*?end;\s*)return null;', '\1return v_by_number.business_id;', 's');
  if n = d then raise exception 'plant: the refusal is not where it was'; end if;
  execute n;
end $plant$;
