-- Callback scheduling requires an active owner, admin, manager or staff member (TEN-9).
-- Run after sql/zella_viewer_read_only.sql. Retain membership and contact checks, tenant link triggers,
-- and the shared callback writer used by automation. Safe to run twice; refuses unexpected function bodies.
-- Verify: tests/security/callback_scheduling_test.sql. Rollback: sql/rollback/zella_callback_scheduling_edit_rollback.sql.
-- No data or grant changes. Requires owner approval before production apply.
begin;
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
