-- Rollback of sql/zella_plan_audit_member_reads.sql: drops the two policies it added, zella_audit_hide_plan_saves and
-- zella_audit_billing_roles. This reopens the exposure: every active member of a business, staff and viewers included,
-- can again read its plan save rows (prices and, on older rows, Zella Voice's costs) and every other billing row. Changes no audit rows. Safe to run twice. Refuses on drift (ROLLBACK_DRIFT).
-- It also puts zella_security_log back exactly as production had it (from zella_function_archive), so it lists plan
-- save rows to owners and admins again. Run with sql/rollback/run.sh.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  want jsonb := jsonb_build_object(
    'zella_audit_hide_plan_saves', '(action <> ''billing.plan_saved''::text)',
    'zella_audit_billing_roles', '((NOT starts_with(action, ''billing.''::text)) OR zella_has_role(business_id, ARRAY[''owner''::text, ''admin''::text, ''manager''::text]))');
  name text; p record; d text; cur text;
begin
  -- check both before dropping either, so a drifted policy changes nothing
  for name in select jsonb_object_keys(want) loop
    select * into p from pg_policy where polrelid = 'public.audit_logs'::regclass and polname = name;
    if found and (p.polcmd <> 'r' or p.polpermissive or p.polroles <> array['authenticated'::regrole]::oid[]
                  or pg_get_expr(p.polqual, p.polrelid) is distinct from want ->> name or p.polwithcheck is not null) then
      raise exception 'ROLLBACK_DRIFT: % is not the policy sql/zella_plan_audit_member_reads.sql created', name;
    end if;
  end loop;
  -- the security log: this file's version only (ROLLBACK_DRIFT otherwise), put back exactly from the archive
  select definition into d from public.zella_function_archive
   where migration = 'zella_plan_audit_member_reads' and signature = 'public.zella_security_log(uuid,integer,timestamp with time zone)';
  cur := md5(pg_get_functiondef('public.zella_security_log(uuid,integer,timestamp with time zone)'::regprocedure));
  if cur <> '7a694e75d6baed82cb8760f094db0419' then
    if cur <> 'ac7e2be9c71daec569586269d39a92d3' or d is null or md5(d) <> '7a694e75d6baed82cb8760f094db0419' then
      raise exception 'ROLLBACK_DRIFT: zella_security_log is not the version sql/zella_plan_audit_member_reads.sql made';
    end if;
  end if;
  drop policy if exists zella_audit_hide_plan_saves on public.audit_logs;
  drop policy if exists zella_audit_billing_roles on public.audit_logs;
  if cur <> '7a694e75d6baed82cb8760f094db0419' then execute d; end if;
  delete from public.zella_function_archive where migration = 'zella_plan_audit_member_reads';
end $$;
commit;
