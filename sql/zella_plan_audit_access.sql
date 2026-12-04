-- Keep business plan snapshots out of direct client reads, including historical rows.
-- The member policy still governs other audit rows (the automation history uses it).
-- Platform audit readers use the service role and redact plan payloads without billing.view.
-- Rollback: sql/rollback/zella_plan_audit_access_rollback.sql (reopens the exposure).
-- WHY (CodeRabbit security fix, PR #211; TEN-9, PRV-2): billing.plan_saved audit rows carry the business's previous and
-- new plan values, estimates and warning reasons; the member read policy on audit_logs let any active member, staff
-- and viewers included, read them straight from the table.
-- WHAT: one restrictive SELECT policy for authenticated, action <> 'billing.plan_saved'. No rows change; the service
-- role (edge functions, Billing readers) is not subject to it. VERSION GUARD (DB-3): row security must be on, and the
-- policy absent or exactly this one. SAFE TO RUN TWICE (DB-2).
-- VERIFY: select qual from pg_policies where policyname = 'zella_audit_hide_plan_saves';  -- (action <> 'billing.plan_saved'::text)
-- TESTS: tests/plan_audit_access/run.sh. Rules: TEN-2, TEN-9, SEC-8, DB-1 to DB-4, QA-3.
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
