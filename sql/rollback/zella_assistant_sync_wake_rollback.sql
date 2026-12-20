-- Zella Voice: rollback of sql/zella_assistant_sync_wake.sql. Puts back part 2's zella_assistant_mark_wanted (1e0d7b7d)
-- and zella_assistant_mark_dirty (0e63d89c) from zella_function_archive, each only when it is this file's version now and
-- its archived text is exactly the original (ROLLBACK_DRIFT, ROLLBACK_ARCHIVE_MISSING otherwise); removes the four
-- functions (each only when it is this file's version: VERSION_MISMATCH), the two cron jobs, the two indexes, the
-- assistant_sync_url setting and the Vault secret when this file made them, and assistant_sync_wakes (a log of calls,
-- no business data). Every check comes before any change. Read committed only, under the zella_schema_change lock;
-- 3 second lock wait. Safe to run twice. Verify: tests/assistant_sync_wake/run.sh.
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
declare f record; d text; a record;
begin
  for f in select * from (values
      ('public.zella_assistant_sync_wake(timestamp with time zone,text)', 'a3be735e5921218ff73eb713f08e81bb'),
      ('public.zella_assistant_sync_kick(timestamp with time zone)', 'ca9870af1ca2c069b08e8a53a5abe50c'),
      ('public.zella_assistant_sync_check(text)', '9933448bdacb3fcdf9f14484bcf1e698'),
      ('public.zella_dispatch_assistant_sync(text)', '5c15454e06914e8b2447d54795962358')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not sql/zella_assistant_sync_wake.sql''s version; nothing was rolled back', f.sig;
    end if;
  end loop;
  for f in select * from (values
      ('public.zella_assistant_mark_wanted(uuid)', '1e0d7b7de888af6b721dc5fa263ab16e', 'f55da172fc3b68096a298335a77d7f50'),
      ('public.zella_assistant_mark_dirty(uuid,text)', '0e63d89c5a849d46a6d08adf404a0d3f', '0f50335d915e9923e95710e0715a5ca5')) v(sig, base, mine) loop
    d := md5(pg_get_functiondef(f.sig::regprocedure));
    if d = f.mine then
      select * into a from public.zella_function_archive z where z.migration = 'zella_assistant_sync_wake' and z.signature = f.sig;
      if not found then raise exception 'ROLLBACK_ARCHIVE_MISSING: % has no archived original; nothing was rolled back', f.sig; end if;
      if a.definition_md5 <> f.base or md5(a.definition) <> f.base then
        raise exception 'ROLLBACK_DRIFT: the archived % is not the original; nothing was rolled back', f.sig;
      end if;
    elsif d <> f.base then
      raise exception 'ROLLBACK_DRIFT: % changed since this file; nothing was rolled back', f.sig;
    end if;
  end loop;
  for f in select * from (values
      ('public.zella_assistant_mark_wanted(uuid)', 'f55da172fc3b68096a298335a77d7f50'),
      ('public.zella_assistant_mark_dirty(uuid,text)', '0f50335d915e9923e95710e0715a5ca5')) v(sig, mine) loop
    if md5(pg_get_functiondef(f.sig::regprocedure)) = f.mine then
      execute (select z.definition from public.zella_function_archive z where z.migration = 'zella_assistant_sync_wake' and z.signature = f.sig);
    end if;
  end loop;
  -- only the jobs this file made (recorded when it made them), through cron.unschedule: Supabase refuses a delete from
  -- cron.job, and a job of the same name that was there before the file stays (CodeAnt on #772)
  if to_regnamespace('cron') is not null then
    for f in select substr(z.signature, length('created: cron ') + 1) as name from public.zella_function_archive z
              where z.migration = 'zella_assistant_sync_wake' and z.signature like 'created: cron %' loop
      if exists (select 1 from cron.job where jobname = f.name) then perform cron.unschedule(f.name); end if;
    end loop;
  end if;
  if exists (select 1 from public.zella_function_archive where migration = 'zella_assistant_sync_wake' and signature = 'created: vault zella_assistant_sync_secret') then
    delete from vault.secrets where name = 'zella_assistant_sync_secret';
  end if;
  delete from public.platform_settings where key in (select key from public.zella_migration_settings where migration = 'zella_assistant_sync_wake');
  delete from public.zella_migration_settings where migration = 'zella_assistant_sync_wake';
  delete from public.zella_function_archive where migration = 'zella_assistant_sync_wake';
end $$;
drop function if exists public.zella_dispatch_assistant_sync(text);
drop function if exists public.zella_assistant_sync_check(text);
drop function if exists public.zella_assistant_sync_kick(timestamp with time zone);
drop function if exists public.zella_assistant_sync_wake(timestamp with time zone, text);
drop index if exists public.business_assistants_verify_due_idx;
drop index if exists public.business_assistants_in_flight_idx;
drop table if exists public.assistant_sync_wakes;
commit;
