-- Undoes sql/zella_setup_closures.sql exactly: the members' two closed-day functions come back from
-- zella_function_archive, and the five new functions go. A function changed or dropped after that file is not
-- overwritten (ROLLBACK_DRIFT, nothing undone). No rows are touched: closed days added meanwhile stay, with their audit
-- rows. Safe to run twice.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare a record; v_now text;
begin
  if to_regclass('public.zella_function_archive') is null then return; end if;
  for a in select * from public.zella_function_archive where migration = 'zella_setup_closures' loop
    v_now := case when to_regprocedure(a.signature) is not null then md5(pg_get_functiondef(to_regprocedure(a.signature))) end;
    -- a function dropped since (v_now null) is drift too: never recreated below
    if v_now is distinct from a.definition_md5 and (v_now is null or v_now not in ('176b27dd818f638265fef6da9cbc1df2', 'e89da8dc57bdc01ec8aa16d974da6dcf')) then
      raise exception 'ROLLBACK_DRIFT: % changed after zella_setup_closures; nothing was undone', a.signature;
    end if;
  end loop;
  for a in select * from public.zella_function_archive where migration = 'zella_setup_closures' loop
    execute a.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_setup_closures';
end $$;
drop function if exists public.zella_setup_closure_delete(uuid, uuid, uuid);
drop function if exists public.zella_setup_closure_add(uuid, uuid, date, date, text, time, time);
drop function if exists public.zella_setup_closures(uuid, uuid);
do $$ begin
  if to_regprocedure('public.zella_add_business_closure(uuid,date,date,text,time,time)') is not null
     and position('zella_closure_insert' in pg_get_functiondef('public.zella_add_business_closure(uuid,date,date,text,time,time)'::regprocedure)) > 0 then
    raise exception 'ROLLBACK_DRIFT: zella_add_business_closure still uses zella_closure_insert';
  end if;
end $$;
drop function if exists public.zella_closure_remove(public.business_closures, uuid);
drop function if exists public.zella_closure_insert(uuid, uuid, date, date, text, time, time);
commit;
