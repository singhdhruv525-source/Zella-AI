-- a planted fault for tests/lib/plant.sh (isolated copies only): a missed call from a hidden number gets a callback again (D-286)
do $$ declare f regprocedure := 'public.zella_calls_to_callbacks()'; d text := pg_get_functiondef(f); begin
  execute replace(d, 'public.zella_digits(v_phone) is null and new.customer_id is null', 'false'); if pg_get_functiondef(f) = d then raise exception 'the rule was not found'; end if; end $$;
