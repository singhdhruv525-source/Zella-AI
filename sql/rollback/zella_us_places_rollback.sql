-- Undoes sql/zella_us_places.sql exactly: Create Business's save comes back from zella_function_archive (it no longer
-- checks the country, state or time zone), and the list of places (zella_launch_place_problem) is dropped. A save
-- changed after that file is not overwritten, and the list is never dropped while a function still calls it
-- (ROLLBACK_DRIFT, nothing undone). No data is touched. Safe to run twice.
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
      ('public.zella_setup_save_business(uuid, uuid, jsonb, uuid, jsonb)', array['ac9bc046f557b87537d2e3126b354e29'], array['b5af95c4f26a61702793069324b2bc20'])) v(sig, was, want) loop
    v_live := case when to_regprocedure(f.sig) is not null then md5(pg_get_functiondef(to_regprocedure(f.sig))) end;
    if v_live = any (f.was) then continue; end if;
    if v_live = any (f.want) then
      v_row := false;
      if to_regclass('public.zella_function_archive') is not null then
        v_row := exists (select 1 from public.zella_function_archive where migration = 'zella_us_places' and signature = f.sig);
      end if;
      if not v_row then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is missing; nothing was undone', f.sig; end if;
      continue;
    end if;
    raise exception 'ROLLBACK_DRIFT: % changed after zella_us_places; nothing was undone', f.sig;
  end loop;
end $$;
do $$
declare a record; v_now text;
begin
  if to_regclass('public.zella_function_archive') is not null then
    for a in select * from public.zella_function_archive where migration = 'zella_us_places' loop
      -- the archived text is exactly what was archived, or it is never executed (CodeAnt 4921390861)
      if md5(a.definition) is distinct from a.definition_md5 then
        raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived % was changed; nothing was undone', a.signature;
      end if;
      v_now := case when to_regprocedure(a.signature) is not null then md5(pg_get_functiondef(to_regprocedure(a.signature))) end;
      if v_now is null or v_now not in (a.definition_md5, 'b5af95c4f26a61702793069324b2bc20') then
        raise exception 'ROLLBACK_DRIFT: % changed after zella_us_places; nothing was undone', a.signature;
      end if;
    end loop;
    for a in select * from public.zella_function_archive where migration = 'zella_us_places' loop
      execute a.definition;
    end loop;
    delete from public.zella_function_archive where migration = 'zella_us_places';
  end if;
  -- the list is dropped only once nothing uses it (the save above no longer does)
  if to_regprocedure('public.zella_setup_save_business(uuid, uuid, jsonb, uuid, jsonb)') is not null
     and md5(pg_get_functiondef('public.zella_setup_save_business(uuid, uuid, jsonb, uuid, jsonb)'::regprocedure)) = 'b5af95c4f26a61702793069324b2bc20' then
    raise exception 'ROLLBACK_DRIFT: the save still uses the list (its original is not archived); nothing was undone';
  end if;
  -- nor while any other function still calls it, such as a save edited since whose archived original is gone (CodeAnt on
  -- #831): dropping the list would break it
  if exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
              where n.nspname = 'public' and p.proname <> 'zella_launch_place_problem'
                and p.prosrc like '%zella_launch_place_problem%') then
    raise exception 'ROLLBACK_DRIFT: a function still calls zella_launch_place_problem; nothing was undone';
  end if;
  drop function if exists public.zella_launch_place_problem(text, text, text);
end $$;
commit;
