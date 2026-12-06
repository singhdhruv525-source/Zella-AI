-- Exact rollback of sql/zella_one_callback_per_transfer.sql (DB-4, NN-10): zella_create_callback goes back to the
-- version archived by that file (#235's, on production's function or on sql/zella_contact_window.sql's), and the
-- archive rows of that file are removed. Safe to run twice: with #235's version in place it changes nothing. Refuses
-- any other version (ROLLBACK_DRIFT). No callback row is changed or deleted: callbacks merged while the file was
-- applied stay as they are. Run it before #235's rollback (newest first).
begin;
-- one schema change at a time: read committed, then the project's schema change lock, before the version check
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s constant text := 'public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'; h text; a text;
begin
  h := md5(pg_get_functiondef(s::regprocedure));
  if h in ('601ba49683ccdc4a02ce4d74b2826589', '320b40c91c06d41ecd164f6c3ba1e0fc') then
    select definition into a from public.zella_function_archive where migration = 'zella_one_callback_per_transfer' and signature = s;
    if a is null or md5(a) not in ('0e45263acc10c0b8fbbee012f15d9f5f', 'dc595ffe39f620c988125a160e835403') then
      raise exception 'ROLLBACK_DRIFT: the archived zella_create_callback is missing or changed';
    end if;
    execute a;
    if md5(pg_get_functiondef(s::regprocedure)) <> md5(a) then
      raise exception 'ROLLBACK_DRIFT: zella_create_callback was not restored exactly';
    end if;
  elsif h not in ('0e45263acc10c0b8fbbee012f15d9f5f', 'dc595ffe39f620c988125a160e835403') then
    raise exception 'ROLLBACK_DRIFT: zella_create_callback has changed since the migration (%)', h;
  end if;
  delete from public.zella_function_archive where migration = 'zella_one_callback_per_transfer';
end $$;
commit;
