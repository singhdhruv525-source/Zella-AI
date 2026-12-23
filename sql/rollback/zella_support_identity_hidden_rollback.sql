-- Rollback of sql/zella_support_identity_hidden.sql: exact. The four functions go back to what that file found
-- (zella_function_archive), its three new ones are dropped, and signed-in people can read audit_logs and support_access_grants
-- directly again (their policies never changed). After it a business can see a Zella Voice person's email again (D-363).
-- Deploy the earlier web build only after this. No row changes. Safe to run twice.
-- Refuses (ROLLBACK_DRIFT), changing nothing, unless everything is exactly that file's, or exactly as before it. Read committed,
-- under the zella_schema_change lock, at most 2 seconds for each table. Run with sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $$
declare e record; a record; cur text; n int := 0; m int := 0; t text; g text;
begin
  for e in select * from (values
      ('public.zella_audit_by_zella(text,text,jsonb,text)', null, '7721805782418dc047f01708886267ba'), ('public.zella_audit_person(uuid,uuid)', null, '9bf5ae9d996c8f2e23c5a788acd2937f'),
      ('public.zella_automation_history(uuid)', null, '3c85c6853f9037ecfb679a4643825af2'),
      ('public.zella_security_log(uuid,integer,timestamp with time zone)', 'e4fcfaf76e290c84668320badd06680c', '1284c4e9d288558bee8cc674353e84fe'),
      ('public.zella_location_history(uuid,integer,timestamp with time zone,uuid)', 'f96704ac8a0364218001aad49b5ef736', 'e57541612776f86fca3d2cbe195a276e'),
      ('public.zella_export_row_filter(text)', '3dde0fa2f00702645fe80e5a9c0efb9f', 'f036a92b9eb581fa5e28425e43c97694'),
      ('public.zella_export_platform_only(text)', 'f8098ce2eb4847bec454aa314fce6f31', '18876902050e8b0ea8e5e2747ec8653d')) v(sig, base, mine) loop
    cur := md5(pg_get_functiondef(to_regprocedure(e.sig)));
    select * into a from public.zella_function_archive x where x.migration = 'zella_support_identity_hidden' and x.signature = e.sig;
    if cur is not distinct from e.base and a.signature is null then m := m + 1;
    elsif cur = e.mine and (e.base is null or (a.definition_md5 = e.base and md5(a.definition) = e.base)) then n := n + 1;
    else raise exception 'ROLLBACK_DRIFT: % or its archived original is not what zella_support_identity_hidden.sql made or found. Nothing was changed.', e.sig; end if;
  end loop;
  foreach t in array array['public.audit_logs', 'public.support_access_grants'] loop
    select string_agg(coalesce(r.rolname, 'public') || ':' || x.privilege_type || ':' || x.is_grantable, ',' order by x.privilege_type, r.rolname) into g
      from pg_class c, aclexplode(c.relacl) x left join pg_roles r on r.oid = x.grantee
     where c.oid = t::regclass and coalesce(r.rolname, 'public') in ('public', 'anon', 'authenticated');
    if g is distinct from (case when n = 7 then null
         when t = 'public.audit_logs' and current_setting('server_version_num')::int >= 170000 then 'authenticated:MAINTAIN:false,authenticated:SELECT:false'
         else 'authenticated:SELECT:false' end) then
      raise exception 'ROLLBACK_DRIFT: the grants on % are not what zella_support_identity_hidden.sql made or found. Nothing was changed.', t;
    end if;
  end loop;
  if m = 7 then return; end if;   -- already rolled back
  if n <> 7 then raise exception 'ROLLBACK_DRIFT: only part of zella_support_identity_hidden.sql is there. Nothing was changed.'; end if;
  for a in select definition from public.zella_function_archive where migration = 'zella_support_identity_hidden' loop execute a.definition; end loop;
  delete from public.zella_function_archive where migration = 'zella_support_identity_hidden';
  drop function public.zella_automation_history(uuid);
  drop function public.zella_audit_by_zella(text, text, jsonb, text);
  drop function public.zella_audit_person(uuid, uuid);
  grant select on public.audit_logs to authenticated;
  -- production's version 17 also gave them MAINTAIN on it; version 16 has no such right (nor the word, so it is not parsed there)
  if current_setting('server_version_num')::int >= 170000 then execute 'grant maintain on public.audit_logs to authenticated'; end if;
  -- the server's own read is granted again after it, in this one transaction, so the list of grants is in its old order too
  if has_table_privilege('service_role', 'public.support_access_grants', 'select') then
    revoke select on public.support_access_grants from service_role;
    grant select on public.support_access_grants to authenticated;
    grant select on public.support_access_grants to service_role;
  else grant select on public.support_access_grants to authenticated; end if;
end $$;
commit;
