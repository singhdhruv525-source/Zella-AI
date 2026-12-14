-- Undoes sql/zella_setup_parts.sql exactly: Create Business's phone save comes back from zella_function_archive
-- (the version from sql/zella_phone_save_rules.sql: no parts). A save changed after that file is not overwritten (ROLLBACK_DRIFT,
-- nothing undone). It also stops when the archived save is missing while this file's save is live
-- (ROLLBACK_ARCHIVE_MISSING). No data is touched. Safe to run twice.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare a record; v_now text; v_gone boolean;
  v_live text := case when to_regprocedure('public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)') is not null
                      then md5(pg_get_functiondef(to_regprocedure('public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)'))) end;
begin
  -- this file's save is live but its archived original is gone: nothing to restore it from, so never look done
  -- (CodeAnt 4921304038)
  -- (two steps: one query naming a missing table fails before it runs, so the table is checked first)
  if to_regclass('public.zella_function_archive') is null then v_gone := true;
  else v_gone := not exists (select 1 from public.zella_function_archive where migration = 'zella_setup_parts'); end if;
  if v_gone and v_live = 'c55dd14a6a0ef5c3cd73348dcad0d353' then
    raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived save is missing; nothing was undone';
  end if;
  if to_regclass('public.zella_function_archive') is null then return; end if;
  for a in select * from public.zella_function_archive where migration = 'zella_setup_parts' loop
    -- the archived text is exactly what was archived, or it is never executed (CodeAnt 4921390861)
    if md5(a.definition) is distinct from a.definition_md5 then
      raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived % was changed; nothing was undone', a.signature;
    end if;
    v_now := case when to_regprocedure(a.signature) is not null then md5(pg_get_functiondef(to_regprocedure(a.signature))) end;
    if v_now is null or v_now not in (a.definition_md5, 'c55dd14a6a0ef5c3cd73348dcad0d353') then
      raise exception 'ROLLBACK_DRIFT: % changed after zella_setup_parts; nothing was undone', a.signature;
    end if;
  end loop;
  for a in select * from public.zella_function_archive where migration = 'zella_setup_parts' loop
    execute a.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_setup_parts';
end $$;
commit;
