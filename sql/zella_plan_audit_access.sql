-- Keep business plan snapshots out of direct client reads, including historical rows.
-- The member policy still governs other audit rows (the automation history uses it).
-- Platform audit readers use the service role and redact plan payloads without billing.view.
-- Rollback: sql/rollback/zella_plan_audit_access_rollback.sql (reopens the exposure).
begin;
do $$
begin
  if not exists (
    select 1 from pg_class where oid = to_regclass('public.audit_logs') and relrowsecurity
  ) then
    raise exception 'VERSION_MISMATCH: audit_logs must have row security enabled';
  end if;
  if not exists (
    select 1 from pg_policies where schemaname = 'public' and tablename = 'audit_logs'
      and policyname = 'zella_audit_hide_plan_saves'
  ) then
    create policy zella_audit_hide_plan_saves on public.audit_logs
      as restrictive for select to authenticated
      using (action <> 'billing.plan_saved');
  end if;
  if not exists (
    select 1 from pg_policies where schemaname = 'public' and tablename = 'audit_logs'
      and policyname = 'zella_audit_hide_plan_saves' and permissive = 'RESTRICTIVE'
      and cmd = 'SELECT' and roles = array['authenticated'::name]
      and qual = $qual$(action <> 'billing.plan_saved'::text)$qual$
  ) then
    raise exception 'VERSION_MISMATCH: zella_audit_hide_plan_saves has changed';
  end if;
end $$;
commit;
