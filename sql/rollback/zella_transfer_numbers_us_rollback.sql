-- Rollback of sql/zella_transfer_numbers_us.sql: removes the routing guard trigger and its function, puts
-- zella_config_migration_preview, zella_config_migration_apply, zella_admin_routing_save and zella_transfer_destination
-- back exactly as archived (production's versions), then removes zella_us_destination_problem, zella_us_e164,
-- zella_nanp_digits and zella_nanp_area_not_us. zella_normalize_e164 was never changed. Numbers saved while the rule was
-- on are left as they are (they are US numbers). Refuses (ROLLBACK_DRIFT), changing nothing, if any function is not
-- the version that file made or production's. Deletes no customer data. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- ai_agent_configs carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text; d text;
  known constant jsonb := '{
  "public.zella_nanp_area_not_us(text)": "a11498fa5b592b98367a0af2e94e324f",
  "public.zella_nanp_digits(text)": "fc429f6ee95e3dff88179da065d764ef",
  "public.zella_us_e164(text)": "54d94af16fdcd82d659555029766e22c",
  "public.zella_us_destination_problem(text)": "fbb10fbf9e0660953403dfc643b93bcc",
  "public.zella_agent_routing_guard()": "fcfca0e93f867feb99a5dff4d5715d24"
}';
  replaced constant jsonb := '{
  "public.zella_config_migration_preview(uuid)": ["d26eb557c9c7eba9aad6b88051f0316b", "281d35c434635897b73a6f6bd91c39b0"],
  "public.zella_config_migration_apply(uuid)": ["0e3657452f967fca3d57aae6a31043e5", "edd0318b1634a2ac89bfeb3214d6977a"],
  "public.zella_admin_routing_save(uuid,jsonb,text)": ["481212ddb7e82c833347b276ae5110cd", "73926182e0ff0a8c3432ca64a5aa511d"],
  "public.zella_transfer_destination(text,text,text,text)": ["fdf4a4dabb2e55b1d82237c6be2deb9f", "9d3e7323b6afb696564d1fbad550ed9d"]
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
  drop function if exists public.zella_us_e164(text);
  drop function if exists public.zella_nanp_digits(text);
  drop function if exists public.zella_nanp_area_not_us(text);
end $$;

commit;
