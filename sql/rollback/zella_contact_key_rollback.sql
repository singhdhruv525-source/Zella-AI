-- Rollback of sql/zella_contact_key.sql (owner decision D-249): drops zella_contact_key, but only when that file created
-- it (its "created" record in zella_function_archive) and no other function still calls it (sql/zella_sms_stop_line.sql
-- or #726's held lead key: roll those back first, else HELPER_IN_USE). A helper the file found already there is kept.
-- The vault secret 'zella_contact_hash_key' is the owner's and is never read or touched here.
-- Refuses (ROLLBACK_DRIFT), changing nothing, when the helper is there but not exactly that file's version. Read
-- committed only (ISOLATION_REQUIRED), under the zella_schema_change lock. Safe to run twice. Run with
-- sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare v_fn regprocedure := to_regprocedure('public.zella_contact_key(uuid,text)'); v_users text;
begin
  if v_fn is null then
    delete from public.zella_function_archive where migration = 'zella_contact_key';   -- already rolled back
    return;
  end if;
  if md5(pg_get_functiondef(v_fn)) <> '1672d9ff20360aff0a7a7c11d1418cfd' then
    raise exception 'ROLLBACK_DRIFT: zella_contact_key is not the version sql/zella_contact_key.sql made. Nothing was changed.';
  end if;
  if not exists (select 1 from public.zella_function_archive
                  where migration = 'zella_contact_key' and signature = 'created: public.zella_contact_key(uuid,text)') then
    return;   -- the file found it already there: kept
  end if;
  select string_agg(p.oid::regprocedure::text, ', ' order by p.oid::regprocedure::text) into v_users
    from pg_proc p where p.oid <> v_fn and p.prokind in ('f', 'p') and p.prosrc ~ 'zella_contact_key';
  if v_users is not null then
    raise exception 'HELPER_IN_USE: zella_contact_key is still called by % (roll those back first). Nothing was changed.', v_users;
  end if;
  drop function public.zella_contact_key(uuid, text);
  delete from public.zella_function_archive where migration = 'zella_contact_key';
end $$;
commit;
