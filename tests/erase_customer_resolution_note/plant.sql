-- a planted fault for tests/lib/plant.sh (isolated copies only): erasing a customer leaves the resolution note. Two places
-- clear it on production now, this function and zella_erase_customer_records, so both forget it
do $$ declare f regprocedure := 'public.zella_erase_customer(uuid,uuid)'; d text := pg_get_functiondef(f); begin
  d := replace(replace(d, '''resolution_note'',', ''), 'perform public.zella_erase_customer_records(p_business_id, p_customer_id);', '');
  if position('resolution_note' in d) > 0 or position('zella_erase_customer_records' in d) > 0 then raise exception 'the rule was not found'; end if;
  execute d; end $$;
