-- Undoes sql/zella_hours_ranges.sql exactly: the opening hours save comes back from zella_function_archive (it no
-- longer limits a day's ranges or refuses overlaps). It refuses (ROLLBACK_DRIFT, nothing undone) when the function is
-- missing or changed after that file, and (ROLLBACK_ARCHIVE_MISSING) when the file's version is live but its archive is
-- gone. No data is touched. Safe to run twice.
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
declare a record; v_now text;
begin
  v_now := case when to_regprocedure('public.zella_replace_business_hours(uuid, jsonb)') is not null then md5(pg_get_functiondef('public.zella_replace_business_hours(uuid, jsonb)'::regprocedure)) end;
  if v_now is null or v_now not in ('4cb329dd5a346c89f3c4fbc9a188c265', '7354a4e94c5ec4084dd0ce84400b768b') then
    raise exception 'ROLLBACK_DRIFT: zella_replace_business_hours is missing or changed after zella_hours_ranges; nothing was undone';
  end if;
  if v_now = '4cb329dd5a346c89f3c4fbc9a188c265' then return; end if;   -- already undone
  select * into a from public.zella_function_archive where migration = 'zella_hours_ranges' and signature = 'public.zella_replace_business_hours(uuid, jsonb)';
  if not found then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived zella_replace_business_hours is gone; nothing was undone'; end if;
  if md5(a.definition) <> a.definition_md5 or a.definition_md5 <> '4cb329dd5a346c89f3c4fbc9a188c265' then
    raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived zella_replace_business_hours changed; nothing was undone';
  end if;
  execute a.definition;
  delete from public.zella_function_archive where migration = 'zella_hours_ranges';
end $$;
commit;
