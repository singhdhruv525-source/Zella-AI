-- Rollback of sql/zella_transfer_numbers_us.sql: removes the routing guard trigger and its function, puts
-- zella_normalize_e164 and zella_config_migration_preview back exactly as archived (production's versions), then
-- removes zella_us_destination_problem, zella_nanp_digits and zella_nanp_area_not_us. Numbers saved while the rule was
-- on are left as they are (they are US numbers). Refuses (ROLLBACK_DRIFT), changing nothing, if any function is not
-- the version that file made or production's. Deletes no customer data. Safe to run twice.
begin;

do $$
declare s text; d text;
  known constant jsonb := '{
  "public.zella_nanp_area_not_us(text)": "a11498fa5b592b98367a0af2e94e324f",
  "public.zella_nanp_digits(text)": "b811fc658d42ef82fce50e39538387ab",
  "public.zella_us_destination_problem(text)": "4031d094060fd5f063105a67ee8bdad1",
  "public.zella_agent_routing_guard()": "fcfca0e93f867feb99a5dff4d5715d24"
}';
  replaced constant jsonb := '{
  "public.zella_normalize_e164(text)": ["2eeb6a25cf52c4e5472789792ced71e0", "508f907d45cebcd6032a0ea7de91273c"],
  "public.zella_config_migration_preview(uuid)": ["d26eb557c9c7eba9aad6b88051f0316b", "de057fbf144fc975defdff3bd36931eb"]
}';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_transfer_numbers_us.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(replaced) loop
    if md5(pg_get_functiondef(s::regprocedure)) not in (replaced -> s ->> 0, replaced -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_transfer_numbers_us.sql made', s;
    end if;
  end loop;
  drop trigger if exists zella_agent_routing_guard_trg on public.ai_agent_configs;
  drop function if exists public.zella_agent_routing_guard();
  for s in select jsonb_object_keys(replaced) loop
    if md5(pg_get_functiondef(s::regprocedure)) = replaced -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive
     where migration = 'zella_transfer_numbers_us' and signature = s and definition_md5 = replaced -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_transfer_numbers_us';
  drop function if exists public.zella_us_destination_problem(text);
  drop function if exists public.zella_nanp_digits(text);
  drop function if exists public.zella_nanp_area_not_us(text);
end $$;

commit;
