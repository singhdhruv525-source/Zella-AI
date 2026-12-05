-- Zella Voice: business members can't read plan save audit rows, and staff and viewers can't read any billing audit
-- row (CodeRabbit security fix, PR #211; owner decisions of 4 Dec 2026).
-- WHY (TEN-9, PRV-2, D-72): every billing.plan_saved row in audit_logs holds the plan's prices before and after and, on
-- production (zella_billing_allowances.sql), Zella Voice's own cost estimate and the margin warnings acknowledged when
-- saving. The member policy "business members can view audit logs" lets every active member of the business, staff
-- and viewers included, read those rows straight from the table. Staff and viewers never see money settings (TEN-9),
-- and costs and margins are for the two Zella Voice owners only (D-72). Business owners read their plan through Billing
-- (zella_billing_overview), which this doesn't touch.
-- Owner decision (4 Dec 2026, TEN-9): every other billing.* row (refunds, disputes, plan changes and the rest) is hidden
-- from staff and viewers too; the business's owners, admins and managers still read them.
-- WHAT CHANGES: two restrictive SELECT policies for signed-in people: zella_audit_hide_plan_saves (action is not
-- billing.plan_saved, for every member) and zella_audit_billing_roles (a billing.* row only for an active owner, admin
-- or manager of that business, through zella_has_role). Rows already written are covered too. No row is changed or deleted; the audit trail keeps every
-- snapshot. Server code (service role, the admin edge function) and security definer functions are not affected, so the
-- platform Audit logs and business Activity pages are unchanged. The member automation history (entity_type
-- automation) still reads as before.
-- GUARD (DB-3): audit_logs must have row security on and the member policy must be production's exact one; each new
-- policy must be absent or exactly this file's; otherwise VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2).
-- LOCK: read committed only (ISOLATION_REQUIRED), then the schema change lock hashtextextended('zella_schema_change', 0).
-- VERIFY: select pg_get_expr(polqual, polrelid), polpermissive from pg_policy
--           where polrelid = 'public.audit_logs'::regclass and polname = 'zella_audit_hide_plan_saves';
--         returns (action <> 'billing.plan_saved'::text) | f; the same query for zella_audit_billing_roles returns
--         the expression in this file and f.
-- TESTS: tests/plan_audit_access/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_plan_audit_member_reads_rollback.sql (drops both policies; refuses on drift).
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
  want jsonb := jsonb_build_object(
    'zella_audit_hide_plan_saves', '(action <> ''billing.plan_saved''::text)',
    'zella_audit_billing_roles', '((NOT starts_with(action, ''billing.''::text)) OR zella_has_role(business_id, ARRAY[''owner''::text, ''admin''::text, ''manager''::text]))');
  name text; p record;
begin
  if t is null or not (select relrowsecurity from pg_class where oid = t) then
    raise exception 'VERSION_MISMATCH: audit_logs is missing or its row security is off';
  end if;
  if to_regprocedure('public.zella_has_role(uuid,text[])') is null then
    raise exception 'VERSION_MISMATCH: zella_has_role is missing';
  end if;
  if not exists (select 1 from pg_policy where polrelid = t and polname = 'business members can view audit logs'
                   and polcmd = 'r' and polpermissive and polroles = array['authenticated'::regrole]::oid[]
                   and pg_get_expr(polqual, polrelid) = member_qual) then
    raise exception 'VERSION_MISMATCH: the member read policy on audit_logs is not the one this file was written for';
  end if;
  -- check both before creating either, so a mismatch changes nothing
  for name in select jsonb_object_keys(want) loop
    select * into p from pg_policy where polrelid = t and polname = name;
    if found and (p.polcmd <> 'r' or p.polpermissive or p.polroles <> array['authenticated'::regrole]::oid[]
                  or pg_get_expr(p.polqual, p.polrelid) is distinct from want ->> name or p.polwithcheck is not null) then
      raise exception 'VERSION_MISMATCH: % exists but is not this file''s policy', name;
    end if;
  end loop;
  if not exists (select 1 from pg_policy where polrelid = t and polname = 'zella_audit_hide_plan_saves') then
    create policy zella_audit_hide_plan_saves on public.audit_logs
      as restrictive for select to authenticated
      using (action <> 'billing.plan_saved');
  end if;
  if not exists (select 1 from pg_policy where polrelid = t and polname = 'zella_audit_billing_roles') then
    create policy zella_audit_billing_roles on public.audit_logs
      as restrictive for select to authenticated
      using (not starts_with(action, 'billing.') or public.zella_has_role(business_id, array['owner', 'admin', 'manager']));
  end if;
  for name in select jsonb_object_keys(want) loop
    if not exists (select 1 from pg_policy where polrelid = t and polname = name and not polpermissive
                     and pg_get_expr(polqual, polrelid) = want ->> name) then
      raise exception 'VERSION_MISMATCH: % was not created as expected', name;
    end if;
  end loop;
end $$;
commit;
