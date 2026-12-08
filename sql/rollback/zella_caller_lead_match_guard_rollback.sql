-- Undoes sql/zella_caller_lead_match_guard.sql exactly: zella_ai_tool comes back from zella_function_archive (the version
-- the migration edited: production's, or PR #235's). This reopens the finding: details an unrecognized caller says can
-- again change and link an existing customer. No data changes: leads saved and calls linked meanwhile stay.
-- Refuses (ROLLBACK_DRIFT) when the live function is not this migration's version, or its archived definition is missing,
-- changed or not the one that edit was made from. Safe to run twice. Run with sql/rollback/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s constant text := 'public.zella_ai_tool(text,uuid,text,jsonb,text)'; d text; v_base text; a record;
begin
  d := md5(pg_get_functiondef(to_regprocedure(s)));
  if d in ('292cb59edd14074f69b90a74572ac16b', '37fffd49bbc55c118fd5afd38aa9d464') then return; end if;   -- already rolled back
  v_base := case d when '21a2b3204066d002304eb282cdccea10' then '292cb59edd14074f69b90a74572ac16b'
                   when '6de80e5f1af8537c9192fdf2290735e2' then '37fffd49bbc55c118fd5afd38aa9d464' end;
  if v_base is null then raise exception 'ROLLBACK_DRIFT: % is not this migration''s version', s; end if;
  select definition, definition_md5 into a from public.zella_function_archive
   where migration = 'zella_caller_lead_match_guard' and signature = s;
  if not found or a.definition_md5 <> v_base or md5(a.definition) <> a.definition_md5 then
    raise exception 'ROLLBACK_DRIFT: the archived definition of % is missing or changed', s;
  end if;
  execute a.definition;
  if md5(pg_get_functiondef(s::regprocedure)) <> v_base then
    raise exception 'ROLLBACK_DRIFT: % did not come back as the archived version', s;
  end if;
  delete from public.zella_function_archive where migration = 'zella_caller_lead_match_guard';
end $$;
commit;
