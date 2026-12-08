-- Undoes sql/zella_rollback_approvals.sql: drops zella_rollback_approve, zella_rollback_approval_use and
-- zella_rollback_owner, and the table rollback_approvals while it has no rows. A table with rows is kept with every row
-- (an approval is part of the record, like platform_partner in sql/zella_platform_approvers.sql; the audit trail stays
-- in audit_logs either way), so applying the file again uses it.
-- It refuses (ROLLBACK_BLOCKED) while a guarded file is still installed: sql/zella_admin_mfa_enrollment.sql or
-- sql/zella_platform_approvers.sql, or any part of one: any of their functions or triggers, or a function the approvers
-- file replaced and hasn't restored (its archived definition, or the replaced function still at that file's md5). Their rollbacks need this file, so roll those back first
-- (each with an owner's approval), or their undo would be lost (NN-10). It refuses (ROLLBACK_DRIFT) when a function changed since.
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
  -- any part of a guarded file still installed (never one marker: a partial install would lose its undo too)
  if to_regclass('public.zella_function_archive') is not null then
    execute 'select exists (select 1 from public.zella_function_archive where migration = ''zella_platform_approvers'')' into v_rows;
  end if;
  if to_regclass('public.admin_mfa_permits') is not null or to_regprocedure('public.zella_admin_mfa_guard_trg()') is not null
     or to_regprocedure('public.zella_authorize_admin_mfa_add(uuid,uuid,timestamptz)') is not null
     or exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_platform_approver_kind',
          'zella_platform_is_approver', 'zella_platform_partner_set', 'zella_platform_approvers', 'zella_live_switch_ask_stop',
          'zella_live_switch_stop_dismiss', 'zella_platform_vote_counts', 'zella_platform_partner_named', 'zella_platform_partner_guard',
          'zella_live_switch_direct_off_trg'))
     or exists (select 1 from pg_trigger where not tgisinternal and tgname in ('zella_admin_mfa_verify', 'zella_admin_mfa_remove',
          'zella_platform_partner_guard', 'zella_live_switch_direct_off'))
     or coalesce(v_rows, false)
     -- a function sql/zella_platform_approvers.sql replaced, still as that file made it (its archive row may be gone)
     or exists (select 1 from (values
          ('public.zella_actor_is_approver(uuid)', '4a4e3b6de0051cdc1086a097e8162cc2'),
          ('public.zella_admin_access_set(uuid,uuid,text,boolean,text,boolean,text,boolean)', 'e89b14b3cc486389828446775f0a7d92'),
          ('public.zella_live_switch_off(uuid,text,uuid,text,text)', '9b4b56a56de1ded957a81eeaba0dea90'),
          ('public.zella_live_switch_request_on(uuid,text,uuid,text)', 'b824d2db878752c0b21849b62680cb49'),
          ('public.zella_live_switch_decide(uuid,uuid,boolean,text,text)', '1625bccb0750bff3bb843a8c94b9d714'),
          ('public.zella_live_switches(uuid)', 'c9ffe0b83917c6a3e375c6be5f4cad94')) r(sig, patched)
                where to_regprocedure(r.sig) is not null and md5(pg_get_functiondef(to_regprocedure(r.sig))) = r.patched) then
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
