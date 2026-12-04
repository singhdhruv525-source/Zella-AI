-- Enforce TEN-9 at the two signed-in callback entry points. The service-only writer stays unchanged.
-- Require a signed-in user as before: zella_can_edit also permits server contexts without a user.
-- Requires zella_viewer_read_only.sql. Contact-window apply and rollback do not touch either entry point.
-- Verify on an isolated database: bash tests/staff_callback_authorization/run.sh
-- Rollback: sql/rollback/zella_staff_callback_authorization_rollback.sql
begin;

do $$
declare r record; v_definition text;
begin
  if to_regprocedure('public.zella_can_edit(uuid)') is null then
    raise exception 'VERSION_MISMATCH: public.zella_can_edit(uuid) is missing';
  end if;
  for r in select * from (values
      ('public.zella_staff_create_callback(uuid,text,text,timestamptz,uuid,text)', '3511683904b5cf75d65ca63b07efae72', '3fb0f7981e5684cbacd63baa3fef460b', 'not public.zella_is_member(p_business_id)', 'auth.uid() is null or not public.zella_can_edit(p_business_id)'),
      ('public.zella_call_schedule_callback(uuid,timestamptz,text,text)', '08f757b503ee26ff5051bf70519efbc2', '2eadd8da2fb42f5899fc4572e4719995', 'not public.zella_is_member(c.business_id)', 'auth.uid() is null or not public.zella_can_edit(c.business_id)')
  ) as versions(signature, before_md5, after_md5, old_check, new_check)
  loop
    v_definition := pg_get_functiondef(to_regprocedure(r.signature));
    if md5(v_definition) = r.after_md5 then continue; end if;
    if md5(v_definition) is distinct from r.before_md5 then
      raise exception 'VERSION_MISMATCH: % has an unexpected definition', r.signature;
    end if;
    execute replace(v_definition, r.old_check, r.new_check);
  end loop;
end $$;

commit;
