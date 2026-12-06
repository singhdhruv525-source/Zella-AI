-- Undoes sql/zella_rollback_approvals.sql: drops zella_rollback_approve, zella_rollback_approval_use and
-- zella_rollback_owner, and the table rollback_approvals while it has no rows. A table with rows is kept with every row
-- (an approval is part of the record, like platform_partner in sql/zella_platform_approvers.sql; the audit trail stays
-- in audit_logs either way), so applying the file again uses it.
-- It refuses (ROLLBACK_BLOCKED) while a guarded file is still installed: sql/zella_admin_mfa_enrollment.sql or
-- sql/zella_platform_approvers.sql. Their rollbacks need this file, so roll those back first (each with an owner's
-- approval), or their undo would be lost (NN-10). It refuses (ROLLBACK_DRIFT) when a function changed since.
-- Read committed only (ISOLATION_REQUIRED), under the zella_schema_change lock. Safe to run twice. Run with
-- sql/rollback/run.sh, with the owner's approval.
begin;
do $$
begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed (it is %)', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  mine constant jsonb := '{
    "public.zella_rollback_approve(uuid,text,text)": "4772fd23298a0083112cbf8ecff1853f",
    "public.zella_rollback_approval_use(text)": "b28d1dba915e99f66593172dee551935",
    "public.zella_rollback_owner(uuid)": "1f8da0f78f63a610dfcf2f8bf419c681"
  }';
  s text; v_rows boolean;
begin
  for s in select jsonb_object_keys(mine) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since the migration', s;
    end if;
  end loop;
  if to_regclass('public.admin_mfa_permits') is not null or to_regprocedure('public.zella_admin_mfa_guard_trg()') is not null
     or to_regprocedure('public.zella_platform_approver_kind(uuid)') is not null then
    raise exception 'ROLLBACK_BLOCKED: a guarded file is still installed (sql/zella_admin_mfa_enrollment.sql or sql/zella_platform_approvers.sql); roll it back first, with an owner''s approval, or its undo would be lost';
  end if;
  drop function if exists public.zella_rollback_approval_use(text);
  drop function if exists public.zella_rollback_approve(uuid, text, text);
  drop function if exists public.zella_rollback_owner(uuid);
  if to_regclass('public.rollback_approvals') is not null then
    execute 'lock table public.rollback_approvals in access exclusive mode';
    execute 'select exists (select 1 from public.rollback_approvals)' into v_rows;
    if not v_rows then drop table public.rollback_approvals; end if;
  end if;
end $$;
commit;
