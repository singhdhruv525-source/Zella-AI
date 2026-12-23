-- Undoes sql/zella_support_access_mask.sql exactly: zella_support_access_read comes back from zella_function_archive
-- (contact_details rows return the phone as recorded again). It refuses (ROLLBACK_DRIFT, nothing undone) when the
-- function changed after that file, and (ROLLBACK_ARCHIVE_MISSING, ROLLBACK_ARCHIVE_CHANGED) when the archived
-- definition is gone or changed. Safe to run twice.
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
declare a record; v text;
begin
  v := md5(pg_get_functiondef(to_regprocedure('public.zella_support_access_read(uuid,text,integer,integer)')));
  if v is null or v not in ('779b9cf0be6dae75f560882d8bbfe276', '5cbb085c944643888cf14931070fd6c0') then
    raise exception 'ROLLBACK_DRIFT: zella_support_access_read changed after zella_support_access_mask; nothing was undone';
  end if;
  if v = '779b9cf0be6dae75f560882d8bbfe276' then
    if (select count(*) from public.zella_function_archive where migration = 'zella_support_access_mask') <> 1 then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived zella_support_access_read is gone; nothing was undone';
    end if;
    select * into a from public.zella_function_archive where migration = 'zella_support_access_mask';
    if md5(a.definition) <> a.definition_md5 or a.definition_md5 <> '5cbb085c944643888cf14931070fd6c0' then
      raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived zella_support_access_read changed; nothing was undone';
    end if;
    execute a.definition;
  end if;
  delete from public.zella_function_archive where migration = 'zella_support_access_mask';
end $$;
commit;
