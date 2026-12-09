-- Rollback of sql/zella_plan_audit_member_reads.sql: drops the two policies it added, zella_audit_hide_plan_saves and
-- zella_audit_billing_roles. This reopens the exposure: every active member of a business, staff and viewers included,
-- can again read its plan save rows (prices and, on older rows, Zella Voice's costs) and every other billing row.
-- Changes no audit rows. Safe to run twice. Refuses, changing nothing: ROLLBACK_DRIFT on a changed policy, a changed or
-- missing security log, an archived text that isn't production's (stored md5 and text md5 both 7a694e75; checked
-- whenever the row is there, even with the security log already production's), or an archive
-- row under this file's name for another function (kept); ROLLBACK_ARCHIVE_MISSING when the security log is this
-- file's version but its archive row is gone. It deletes only its own archive row.
-- It also puts zella_security_log back exactly as production had it (from zella_function_archive), so it lists plan
-- save rows to owners and admins again. Run with sql/rollback/run.sh.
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
  want jsonb := jsonb_build_object(
    'zella_audit_hide_plan_saves', '(action <> ''billing.plan_saved''::text)',
    'zella_audit_billing_roles', '((NOT starts_with(action, ''billing.''::text)) OR zella_has_role(business_id, ARRAY[''owner''::text, ''admin''::text, ''manager''::text]))');
  name text; p record; d text; dm text; cur text;
  sig constant text := 'public.zella_security_log(uuid,integer,timestamp with time zone)';
  prod constant text := '7a694e75d6baed82cb8760f094db0419';   -- production's
  mine constant text := 'ac7e2be9c71daec569586269d39a92d3';   -- this file's
begin
  -- check both before dropping either, so a drifted policy changes nothing
  for name in select jsonb_object_keys(want) loop
    select * into p from pg_policy where polrelid = 'public.audit_logs'::regclass and polname = name;
    if found and (p.polcmd <> 'r' or p.polpermissive or p.polroles <> array['authenticated'::regrole]::oid[]
                  or pg_get_expr(p.polqual, p.polrelid) is distinct from want ->> name or p.polwithcheck is not null) then
      raise exception 'ROLLBACK_DRIFT: % is not the policy sql/zella_plan_audit_member_reads.sql created', name;
    end if;
  end loop;
  -- the security log: this file's version only (ROLLBACK_DRIFT otherwise, a missing function included: running the
  -- archive would recreate it with the default grants), put back exactly from the archive. The archived text runs only
  -- when its stored md5 and the md5 of its text are both production's (as #687's and #722's rollbacks); this file's
  -- version with no archive row is ROLLBACK_ARCHIVE_MISSING. A row under this file's name for another function is not
  -- this file's: refused and kept (CodeAnt P3 on #257). Each refusal changes nothing.
  if exists (select 1 from public.zella_function_archive where migration = 'zella_plan_audit_member_reads' and signature <> sig) then
    raise exception 'ROLLBACK_DRIFT: zella_function_archive has a row under zella_plan_audit_member_reads for another function; nothing changed';
  end if;
  select definition, definition_md5 into d, dm from public.zella_function_archive
   where migration = 'zella_plan_audit_member_reads' and signature = sig;
  -- an archive row that is there is checked whatever the security log's current version (CodeAnt nitpick on #257):
  -- with the function already production's, a row that isn't exactly the paired original would otherwise be deleted
  -- unchecked, and the policies dropped
  if found and (dm is distinct from prod or d is null or md5(d) is distinct from prod) then
    raise exception 'ROLLBACK_DRIFT: the archived zella_security_log is not production''s version (md5 %); nothing changed', prod;
  end if;
  cur := md5(pg_get_functiondef(to_regprocedure(sig)));   -- null when the function is gone
  if cur is distinct from prod then
    if cur is distinct from mine then
      raise exception 'ROLLBACK_DRIFT: zella_security_log is not the version sql/zella_plan_audit_member_reads.sql made (md5 %)', coalesce(cur, 'none: it is gone');
    end if;
    if d is null then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: zella_security_log is this file''s version but no archived version of it from zella_plan_audit_member_reads is there; nothing changed';
    end if;
  end if;
  drop policy if exists zella_audit_hide_plan_saves on public.audit_logs;
  drop policy if exists zella_audit_billing_roles on public.audit_logs;
  if cur is distinct from prod then
    execute d;
    if md5(pg_get_functiondef(to_regprocedure(sig))) is distinct from prod then
      raise exception 'ROLLBACK_DRIFT: zella_security_log did not come back exactly';
    end if;
  end if;
  delete from public.zella_function_archive where migration = 'zella_plan_audit_member_reads' and signature = sig;
end $$;
commit;
