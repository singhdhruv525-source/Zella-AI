-- Undoes sql/zella_receptionist_save_rules.sql exactly: Create Business's receptionist save comes back from zella_function_archive
-- (it no longer checks the step's choices). A save changed after that file is not overwritten (ROLLBACK_DRIFT,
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
-- each function that file replaced (its fixed list, not only the rows the archive holds), before anything is
-- restored or dropped (CodeAnt 4921774385, 4922103340, 4922103760): the version before that file is already rolled
-- back; that file's version needs its archived original (ROLLBACK_ARCHIVE_MISSING); anything else, dropped included, is
-- a change made since and is never overwritten (ROLLBACK_DRIFT), archive or not
do $$
declare f record; v_live text; v_row boolean;
begin
  for f in select * from (values
      ('public.zella_setup_save_receptionist(uuid, uuid, jsonb, jsonb)', array['229ea87210bc4f55d7db7eadd643b18c'], array['6149bb30edd2741db54425a83354cae9'])) v(sig, was, want) loop
    v_live := case when to_regprocedure(f.sig) is not null then md5(pg_get_functiondef(to_regprocedure(f.sig))) end;
    if v_live = any (f.was) then continue; end if;
    if v_live = any (f.want) then
      v_row := false;
      if to_regclass('public.zella_function_archive') is not null then
        v_row := exists (select 1 from public.zella_function_archive where migration = 'zella_receptionist_save_rules' and signature = f.sig);
      end if;
      if not v_row then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is missing; nothing was undone', f.sig; end if;
      continue;
    end if;
    raise exception 'ROLLBACK_DRIFT: % changed after zella_receptionist_save_rules; nothing was undone', f.sig;
  end loop;
end $$;
do $$
declare a record; v_now text; v_gone boolean;
  v_live text := case when to_regprocedure('public.zella_setup_save_receptionist(uuid, uuid, jsonb, jsonb)') is not null
                      then md5(pg_get_functiondef(to_regprocedure('public.zella_setup_save_receptionist(uuid, uuid, jsonb, jsonb)'))) end;
begin
  -- this file's receptionist save is live but its archived original is gone: nothing to restore it from, so never look done
  -- (CodeAnt 4921304038)
  -- (two steps: one query naming a missing table fails before it runs, so the table is checked first)
  if to_regclass('public.zella_function_archive') is null then v_gone := true;
  else v_gone := not exists (select 1 from public.zella_function_archive where migration = 'zella_receptionist_save_rules'); end if;
  if v_gone and v_live = '6149bb30edd2741db54425a83354cae9' then
    raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived receptionist save is missing; nothing was undone';
  end if;
  if to_regclass('public.zella_function_archive') is null then return; end if;
  for a in select * from public.zella_function_archive where migration = 'zella_receptionist_save_rules' loop
    -- the archived text is exactly what was archived, or it is never executed (CodeAnt 4921390861)
    if md5(a.definition) is distinct from a.definition_md5 then
      raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived % was changed; nothing was undone', a.signature;
    end if;
    v_now := case when to_regprocedure(a.signature) is not null then md5(pg_get_functiondef(to_regprocedure(a.signature))) end;
    if v_now is null or v_now not in (a.definition_md5, '6149bb30edd2741db54425a83354cae9') then
      raise exception 'ROLLBACK_DRIFT: % changed after zella_receptionist_save_rules; nothing was undone', a.signature;
    end if;
  end loop;
  for a in select * from public.zella_function_archive where migration = 'zella_receptionist_save_rules' loop
    execute a.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_receptionist_save_rules';
end $$;
commit;
