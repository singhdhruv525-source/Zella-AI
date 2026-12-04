-- Zella Voice: business members can't read plan save audit rows from the table (CodeRabbit security fix, PR #211).
-- WHY (TEN-9, PRV-2, D-72): every billing.plan_saved row in audit_logs holds the plan's prices before and after and, on
-- production (zella_billing_allowances.sql), Zella Voice's own cost estimate and the margin warnings acknowledged when
-- saving. The member policy "business members can view audit logs" lets every active member of the business, staff
-- and viewers included, read those rows straight from the table. Staff and viewers never see money settings (TEN-9),
-- and costs and margins are for the two Zella Voice owners only (D-72). Business owners read their plan through Billing
-- (zella_billing_overview), which this doesn't touch.
-- WHAT CHANGES: one restrictive SELECT policy for signed-in people, zella_audit_hide_plan_saves (action is not
-- billing.plan_saved). Rows already written are covered too. No row is changed or deleted; the audit trail keeps every
-- snapshot. Server code (service role, the admin edge function) and security definer functions are not affected, so the
-- platform Audit logs and business Activity pages are unchanged. The member automation history (entity_type
-- automation) still reads as before.
-- GUARD (DB-3): audit_logs must have row security on and the member policy must be production's exact one; the new
-- policy must be absent or exactly this one; otherwise VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2).
-- LOCK: read committed only (ISOLATION_REQUIRED), then the schema change lock hashtextextended('zella_schema_change', 0).
-- VERIFY: select pg_get_expr(polqual, polrelid), polpermissive from pg_policy
--           where polrelid = 'public.audit_logs'::regclass and polname = 'zella_audit_hide_plan_saves';
--         returns (action <> 'billing.plan_saved'::text) | f
-- TESTS: tests/plan_audit_access/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_plan_audit_member_reads_rollback.sql (drops this one policy; refuses on drift).
-- Rules: TEN-2, TEN-7, TEN-9, PRV-2, SEC-8, DB-1 to DB-4, QA-3.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  t constant regclass := to_regclass('public.audit_logs');
  member_qual constant text := '((business_id IS NOT NULL) AND is_business_member(business_id))';
  hide_qual constant text := '(action <> ''billing.plan_saved''::text)';
  p record;
begin
  if t is null or not (select relrowsecurity from pg_class where oid = t) then
    raise exception 'VERSION_MISMATCH: audit_logs is missing or its row security is off';
  end if;
  if not exists (select 1 from pg_policy where polrelid = t and polname = 'business members can view audit logs'
                   and polcmd = 'r' and polpermissive and polroles = array['authenticated'::regrole]::oid[]
                   and pg_get_expr(polqual, polrelid) = member_qual) then
    raise exception 'VERSION_MISMATCH: the member read policy on audit_logs is not the one this file was written for';
  end if;
  select * into p from pg_policy where polrelid = t and polname = 'zella_audit_hide_plan_saves';
  if not found then
    create policy zella_audit_hide_plan_saves on public.audit_logs
      as restrictive for select to authenticated
      using (action <> 'billing.plan_saved');
  elsif p.polcmd <> 'r' or p.polpermissive or p.polroles <> array['authenticated'::regrole]::oid[]
        or pg_get_expr(p.polqual, p.polrelid) is distinct from hide_qual or p.polwithcheck is not null then
    raise exception 'VERSION_MISMATCH: zella_audit_hide_plan_saves exists but is not this file''s policy';
  end if;
  if not exists (select 1 from pg_policy where polrelid = t and polname = 'zella_audit_hide_plan_saves'
                   and pg_get_expr(polqual, polrelid) = hide_qual and not polpermissive) then
    raise exception 'VERSION_MISMATCH: zella_audit_hide_plan_saves was not created as expected';
  end if;
end $$;
commit;
