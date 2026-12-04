-- Extend zella_viewer_read_only.sql to the call callback scheduler. Depends on zella_can_edit(uuid).
-- Only signed-in active owner, admin, manager and staff members of the call's business may schedule.
-- Keep the existing denial for calls without a user ID; zella_can_edit also supports server-side callers.
-- Guard the function body and preserve its signature and grants. Safe to run twice.
-- Verify with tests/security/viewer_test.sql on the isolated database.
-- Rollback: sql/rollback/zella_call_callback_edit_permission_rollback.sql.

do $$
declare
  target regprocedure := to_regprocedure('public.zella_call_schedule_callback(uuid,timestamptz,text,text)');
  body_hash text;
begin
  if to_regprocedure('public.zella_can_edit(uuid)') is null then
    raise exception 'MISSING_DEPENDENCY: apply zella_viewer_read_only.sql first';
  end if;
  select md5(prosrc) into body_hash from pg_proc where oid = target;
  if body_hash = '816ec745531d76eec23f3444a69fbc29' then return; end if;
  if body_hash is distinct from '3f9b624937ba13e0b62b6a7f974e4c58' then
    raise exception 'VERSION_MISMATCH: zella_call_schedule_callback has an unexpected body';
  end if;

  execute replace(pg_get_functiondef(target),
    'not public.zella_is_member(c.business_id)',
    'auth.uid() is null or not public.zella_can_edit(c.business_id)');
  if (select md5(prosrc) from pg_proc where oid = target) is distinct from '816ec745531d76eec23f3444a69fbc29' then
    raise exception 'VERSION_MISMATCH: zella_call_schedule_callback changed unexpectedly';
  end if;
end $$;
