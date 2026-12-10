-- Rollback of sql/zella_honest_numbers.sql: puts zella_admin_voice_overview and zella_admin_routing_missing back
-- exactly as archived (production's versions). Refuses (ROLLBACK_DRIFT), changing nothing, if either is neither that
-- file's version nor production's. Read only functions; no data is touched. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_admin_voice_overview(timestamp with time zone,timestamp with time zone)": ["97b18e34d4c66ea2d688da3741d75181", "4c18a6e28a80fc1a5666774398ac38c9"],
    "public.zella_admin_routing_missing(integer,integer)": ["e3b06eca2cfa77abdcd6d998197e95f8", "3224676a835a7ea1926fa8a94ac1be4e"]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_honest_numbers.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive
     where migration = 'zella_honest_numbers' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_honest_numbers';
end $$;

commit;
