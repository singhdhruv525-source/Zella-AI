-- Callback scheduling requires an active owner, admin, manager or staff member (TEN-9).
-- Run after sql/zella_viewer_read_only.sql. Retain membership and contact checks, tenant link triggers,
-- and the shared callback writer used by automation. Safe to run twice; refuses unexpected function bodies.
-- Verify: tests/security/callback_scheduling_test.sql and tests/callback_scheduling_edit/run.sh. Rollback: sql/rollback/zella_callback_scheduling_edit_rollback.sql.
-- No data or grant changes. Requires owner approval before production apply.
-- WHY (CodeRabbit security fix, PR #204; TEN-9): both functions checked only zella_is_member, so an active viewer could
-- create callbacks (and their staff notifications) although viewers never write.
-- VERSION GUARD (DB-3): md5(prosrc) must be production's (0d312980f0c26537f4929002c528cec3 and
-- 3f9b624937ba13e0b62b6a7f974e4c58) or this file's (fcd4d5c0bb04f14ce5a00c24f44bb7d2, 576590b4cefe489630608a05673c709b).
-- WHO CAN DO WHAT AFTER: owners, admins, managers and staff of the business schedule callbacks; viewers, other
-- businesses' members and callers with no signed in member get NOT_ALLOWED.
-- VERIFY: select md5(prosrc) from pg_proc where proname in ('zella_staff_create_callback', 'zella_call_schedule_callback');
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  r record;
  v_source text;
begin
  for r in select * from (values
      ('public.zella_staff_create_callback(uuid,text,text,timestamptz,uuid,text)'::regprocedure,
       '0d312980f0c26537f4929002c528cec3', 'fcd4d5c0bb04f14ce5a00c24f44bb7d2',
       'public.zella_is_member(p_business_id)',
       'public.zella_is_member(p_business_id) or not public.zella_can_edit(p_business_id)'),
      ('public.zella_call_schedule_callback(uuid,timestamptz,text,text)'::regprocedure,
       '3f9b624937ba13e0b62b6a7f974e4c58', '576590b4cefe489630608a05673c709b',
       'public.zella_is_member(c.business_id)',
       'public.zella_is_member(c.business_id) or not public.zella_can_edit(c.business_id)')
  ) v(fn, source_hash, target_hash, source_check, target_check)
  loop
    select prosrc into v_source from pg_proc where oid = r.fn;
    if md5(v_source) = r.target_hash then continue; end if;
    if md5(v_source) is distinct from r.source_hash
       or md5(replace(v_source, r.source_check, r.target_check)) is distinct from r.target_hash then
      raise exception 'VERSION_MISMATCH: %', r.fn;
    end if;
    execute replace(pg_get_functiondef(r.fn), r.source_check, r.target_check);
  end loop;
end $$;
commit;
