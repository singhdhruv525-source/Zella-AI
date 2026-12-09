-- Exact rollback of sql/zella_resend_lock_order.sql: zella_staff_invite_resend back to the version that file archived
-- (main's, md5 315b080ec6b9ba43e0ddb1c5b4ebfc0b: day limit, then hour) and its archive row removed. A function neither
-- file made, or an archived text that isn't main's version exactly, is refused (ROLLBACK_DRIFT, nothing changes). Safe to
-- run twice. Read committed, under the schema change lock.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $do$
declare sig constant text := 'public.zella_staff_invite_resend(uuid,uuid,jsonb)'; a record; cur text;
begin
  if to_regprocedure(sig) is null then return; end if;
  cur := md5(pg_get_functiondef(to_regprocedure(sig)));
  select definition, definition_md5 into a from public.zella_function_archive where migration = 'zella_resend_lock_order' and signature = sig;
  if cur = '315b080ec6b9ba43e0ddb1c5b4ebfc0b' and a.definition is null then return; end if;   -- not applied, or rolled back
  if cur <> 'f75b284281cd3e9b2abaa5cd0bdd2ec5' or a.definition is null then
    raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_resend_lock_order.sql made', sig;
  end if;
  -- the archived text must be main's version, exactly (tenant review on #722, as #731's rollback): a changed definition
  -- or a changed definition_md5 is refused before anything runs
  if a.definition_md5 is distinct from '315b080ec6b9ba43e0ddb1c5b4ebfc0b' or md5(a.definition) <> a.definition_md5 then
    raise exception 'ROLLBACK_DRIFT: the archived % is not main''s version (md5 315b080e)', sig;
  end if;
  execute a.definition;
  if md5(pg_get_functiondef(to_regprocedure(sig))) <> a.definition_md5 then raise exception 'ROLLBACK_DRIFT: % did not come back exactly', sig; end if;
  delete from public.zella_function_archive where migration = 'zella_resend_lock_order' and signature = sig;
end $do$;
commit;
