-- Exact rollback of sql/zella_one_callback_per_transfer.sql (DB-4, NN-10): zella_create_callback goes back to the
-- version archived by that file (#235's with #725's callback key, on production's function or on
-- sql/zella_contact_window.sql's), and the archive rows of that file are removed. The archived text runs only when it
-- is exactly the original paired with the version found (its stored md5 and the md5 of its text both equal it); a
-- missing archive row stops it with ROLLBACK_ARCHIVE_MISSING, any other archived text with ROLLBACK_DRIFT. Safe to run
-- twice: with #235's version in place it changes nothing. Refuses any other version (ROLLBACK_DRIFT). No callback row
-- is changed or deleted: callbacks merged while the file was applied stay as they are. Run it before #235's and #725's
-- rollbacks (newest first).
begin;
-- one schema change at a time: read committed, then the project's schema change lock, before the version check
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s constant text := 'public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'; h text; i integer; a record;
  -- exact pairs, as in the file: v_from[i] became v_to[i]
  v_from constant text[] := array['9285ad0b3f7c8b23739b5e597fdc54fc', '8786da222d317e0da57ee11fd81ede69'];
  v_to constant text[] := array['b4101afb7bd7287d40e8f73e877719b4', '2390e0c9ea43b34471c738d53e7aa705'];
begin
  h := md5(pg_get_functiondef(s::regprocedure));
  i := array_position(v_to, h);
  if i is not null then
    select * into a from public.zella_function_archive where migration = 'zella_one_callback_per_transfer' and signature = s;
    if not found then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived zella_create_callback of zella_one_callback_per_transfer is missing';
    end if;
    if a.definition_md5 is distinct from v_from[i] or md5(a.definition) is distinct from v_from[i] then
      raise exception 'ROLLBACK_DRIFT: the archived zella_create_callback is not % (stored %, text %)', v_from[i], a.definition_md5, md5(a.definition);
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(s::regprocedure)) is distinct from v_from[i] then
      raise exception 'ROLLBACK_DRIFT: zella_create_callback was not restored exactly';
    end if;
  elsif array_position(v_from, h) is null then
    raise exception 'ROLLBACK_DRIFT: zella_create_callback has changed since the migration (%)', h;
  end if;
  delete from public.zella_function_archive where migration = 'zella_one_callback_per_transfer';
end $$;
commit;
