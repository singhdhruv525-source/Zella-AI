-- Undoes sql/zella_recording_per_plan.sql exactly: the trigger and the five new functions go, and the four replaced
-- functions come back from zella_function_archive. A replaced function changed after that file is not overwritten
-- (ROLLBACK_DRIFT, nothing undone). No business data is touched: transcripts already replaced by the "Not kept" line stay
-- as they are (nothing was kept to bring back). Safe to run twice.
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
  for a in select * from public.zella_function_archive where migration = 'zella_recording_per_plan' loop
    v_now := case when to_regprocedure(a.signature) is not null then md5(pg_get_functiondef(to_regprocedure(a.signature))) end;
    -- a function dropped since (v_now null) is drift too: never recreated by the loop below
    if v_now is distinct from a.definition_md5 and (v_now is null or v_now not in ('301092cc78be9856604ba2f2da3b03c8', 'c876d757898b0c6a37e2196e5a8fad40',
                                                                 '7de86d2928777381c5bc9f4758229541', '9d746ff5753567ebbbbe39e5f7f7f014')) then
      raise exception 'ROLLBACK_DRIFT: % changed after zella_recording_per_plan; nothing was undone', a.signature;
    end if;
  end loop;
  drop trigger if exists zella_calls_recording_plan on public.calls;
  for a in select * from public.zella_function_archive where migration = 'zella_recording_per_plan' loop
    execute a.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_recording_per_plan';
end $$;
drop trigger if exists zella_calls_recording_plan on public.calls;
drop function if exists public.zella_recording_status(uuid, uuid);
drop function if exists public.zella_business_recording_status(uuid);
drop function if exists public.zella_recording_status_body(uuid, boolean);
drop function if exists public.zella_recording_calls_trg();
do $$ begin
  if to_regprocedure('public.zella_recording_effective(uuid)') is not null
     and position('zella_recording_in_plan' in pg_get_functiondef('public.zella_recording_effective(uuid)'::regprocedure)) > 0 then
    raise exception 'ROLLBACK_DRIFT: zella_recording_effective still uses zella_recording_in_plan';
  end if;
end $$;
drop function if exists public.zella_recording_in_plan(uuid);
commit;
