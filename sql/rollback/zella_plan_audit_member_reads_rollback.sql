-- Rollback of sql/zella_plan_audit_member_reads.sql: drops the one policy it added, zella_audit_hide_plan_saves.
-- This reopens the exposure: every active member of a business can again read its plan save audit rows (prices and,
-- on older rows, Zella Voice's costs). Changes no audit rows. Safe to run twice. Refuses on drift (ROLLBACK_DRIFT).
-- Run with sql/rollback/run.sh.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  p record;
begin
  select * into p from pg_policy where polrelid = 'public.audit_logs'::regclass and polname = 'zella_audit_hide_plan_saves';
  if not found then return; end if;   -- never applied, or already rolled back
  if p.polcmd <> 'r' or p.polpermissive or p.polroles <> array['authenticated'::regrole]::oid[]
     or pg_get_expr(p.polqual, p.polrelid) is distinct from '(action <> ''billing.plan_saved''::text)' or p.polwithcheck is not null then
    raise exception 'ROLLBACK_DRIFT: zella_audit_hide_plan_saves is not the policy sql/zella_plan_audit_member_reads.sql created';
  end if;
  drop policy zella_audit_hide_plan_saves on public.audit_logs;
end $$;
commit;
