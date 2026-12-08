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
-- automation) still reads as before. zella_security_log (the team screen's security log, security definer, owners and
-- admins only) leaves out plan save rows too, so no member sees them by any path; production's definition is archived
-- in zella_function_archive and edited exactly (md5 7a694e75d6baed82cb8760f094db0419 to ac7e2be9c71daec569586269d39a92d3);
-- the guard also refuses an archived copy that isn't production's definition, and an edited security log with no
-- archived original, so the rollback can always put production's back.
-- GUARD (DB-3): audit_logs must have row security on and the member policy must be production's exact one; each new
-- policy must be absent or exactly this file's; otherwise VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2).
-- LOCK: read committed only (ISOLATION_REQUIRED), then the schema change lock hashtextextended('zella_schema_change', 0).
-- Then lock_timeout 2s: a lock held on audit_logs stops it after 2 seconds, nothing changed; run it again.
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
-- CREATE and DROP POLICY on audit_logs take ACCESS EXCLUSIVE: wait at most 2 seconds for it, so a lock held elsewhere
-- stops this run with nothing changed instead of queueing every read of audit_logs behind it (reviewer P3 on #257)
set local lock_timeout = '2s';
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
  if to_regclass('public.zella_function_archive') is null
     or to_regprocedure('public.zella_security_log(uuid,integer,timestamp with time zone)') is null
     or md5(pg_get_functiondef('public.zella_security_log(uuid,integer,timestamp with time zone)'::regprocedure))
        not in ('7a694e75d6baed82cb8760f094db0419', 'ac7e2be9c71daec569586269d39a92d3') then
    raise exception 'VERSION_MISMATCH: zella_security_log is not the version this file was written for';
  end if;
  -- the archive the rollback restores from: absent, or production's definition exactly; and once the security log is
  -- this file's version, it must be there (otherwise the rollback couldn't put production's back)
  if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_plan_audit_member_reads'
               and a.signature = 'public.zella_security_log(uuid,integer,timestamp with time zone)'
               and (a.definition_md5 <> '7a694e75d6baed82cb8760f094db0419' or md5(a.definition) <> '7a694e75d6baed82cb8760f094db0419')) then
    raise exception 'VERSION_MISMATCH: the archived zella_security_log is not production''s definition';
  end if;
  -- this file archives the security log only, and its rollback removes only that row: a row under this file's name for
  -- any other function is not this file's, so nothing runs over it (CodeAnt P3 on #257)
  if exists (select 1 from public.zella_function_archive a where a.migration = 'zella_plan_audit_member_reads'
               and a.signature <> 'public.zella_security_log(uuid,integer,timestamp with time zone)') then
    raise exception 'VERSION_MISMATCH: zella_function_archive has a row under zella_plan_audit_member_reads for another function; this file archives only zella_security_log';
  end if;
  if md5(pg_get_functiondef('public.zella_security_log(uuid,integer,timestamp with time zone)'::regprocedure)) = 'ac7e2be9c71daec569586269d39a92d3'
     and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_plan_audit_member_reads'
                       and a.signature = 'public.zella_security_log(uuid,integer,timestamp with time zone)') then
    raise exception 'VERSION_MISMATCH: zella_security_log is this file''s version but production''s original is not archived';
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

-- The team screen's security log reads audit_logs as its owner (security definer), so the policies above don't reach
-- it: it leaves out plan save rows itself, the same rule as zella_audit_hide_plan_saves (D-72). It already admits only
-- owners and admins, who may read the other billing rows. An exact text edit of production's definition, archived
-- first for the rollback; grants and owner are kept (CodeAnt, PR #257).
do $$
declare
  s constant text := 'public.zella_security_log(uuid,integer,timestamp with time zone)';
  d text := pg_get_functiondef('public.zella_security_log(uuid,integer,timestamp with time zone)'::regprocedure);
  v_new text;
begin
  if md5(d) = 'ac7e2be9c71daec569586269d39a92d3' then return; end if;   -- already this file's version
  v_new := replace(d, 'where business_id = p_business_id and (p_before is null',
                      'where business_id = p_business_id and action <> ''billing.plan_saved'' and (p_before is null');
  if md5(v_new) <> 'ac7e2be9c71daec569586269d39a92d3' then
    raise exception 'VERSION_MISMATCH: zella_security_log did not edit to this file''s version';
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_plan_audit_member_reads', s, d, md5(d)) on conflict (migration, signature) do nothing;
  execute v_new;
end $$;
commit;
