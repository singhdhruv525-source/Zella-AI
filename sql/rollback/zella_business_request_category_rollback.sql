-- Zella Voice: undo sql/zella_business_request_category.sql exactly: zella_business_request comes back from
-- zella_function_archive as it was. While support_tickets_category_check is in place, the four kinds of help request
-- from the CRM's Settings then fail again. No row is changed: requests sent meanwhile stay, with their kind.
-- Refuses, changing nothing:
--   ROLLBACK_DRIFT   the function is neither this file's version nor the one it replaced, or its grants changed
--   ROLLBACK_ARCHIVE the archived original is missing or doesn't come back exactly
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Verify: tests/business_request_category/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare fn oid := to_regprocedure('public.zella_business_request(uuid,text,text,text,jsonb)'); arch record;
  old_md5 constant text := 'a97c44632f067fdd219abcc3fa5ba5a7';
  new_md5 constant text := 'ce376822f4c6e37db38e0df02f3f62de';
begin
  if fn is null then raise exception 'ROLLBACK_DRIFT: zella_business_request is missing'; end if;
  -- the grants are part of the version: signed in people and the server, nobody else
  if (select array_agg(distinct a.grantee::regrole::text order by a.grantee::regrole::text) from pg_proc p, aclexplode(p.proacl) a
        where p.oid = fn and a.privilege_type = 'EXECUTE' and a.grantee <> 0) is distinct from array['authenticated', 'postgres', 'service_role']
     or exists (select 1 from pg_proc p, aclexplode(p.proacl) a where p.oid = fn and a.grantee = 0) then
    raise exception 'ROLLBACK_DRIFT: zella_business_request can be run by other roles than expected';
  end if;
  if md5(pg_get_functiondef(fn)) not in (old_md5, new_md5) then
    raise exception 'ROLLBACK_DRIFT: zella_business_request is not this file''s version (md5 %)', md5(pg_get_functiondef(fn));
  end if;
  select * into arch from public.zella_function_archive z where z.migration = 'zella_business_request_category' and z.signature = 'public.zella_business_request(uuid,text,text,text,jsonb)';
  if md5(pg_get_functiondef(fn)) = old_md5 then
    if found then raise exception 'ROLLBACK_DRIFT: the old version is already there, but the archive says this file is applied'; end if;
    return;   -- never applied, or already rolled back
  end if;
  if not found or arch.definition_md5 <> old_md5 then raise exception 'ROLLBACK_ARCHIVE: the archived original is missing'; end if;
  execute arch.definition;
  if md5(pg_get_functiondef(fn)) <> old_md5 then raise exception 'ROLLBACK_ARCHIVE: zella_business_request did not come back as archived'; end if;
  delete from public.zella_function_archive where migration = 'zella_business_request_category';
end $$;
commit;
