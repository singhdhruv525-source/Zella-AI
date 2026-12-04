-- Restore the previous callback RPC definitions exactly (reopens viewer writes through them).
-- Reverts sql/zella_staff_callback_authorization.sql.
begin;

do $$
declare r record; v_definition text;
begin
  for r in select * from (values
      ('public.zella_staff_create_callback(uuid,text,text,timestamptz,uuid,text)', '3fb0f7981e5684cbacd63baa3fef460b', '3511683904b5cf75d65ca63b07efae72', 'auth.uid() is null or not public.zella_can_edit(p_business_id)', 'not public.zella_is_member(p_business_id)'),
      ('public.zella_call_schedule_callback(uuid,timestamptz,text,text)', '2eadd8da2fb42f5899fc4572e4719995', '08f757b503ee26ff5051bf70519efbc2', 'auth.uid() is null or not public.zella_can_edit(c.business_id)', 'not public.zella_is_member(c.business_id)')
  ) as versions(signature, before_md5, after_md5, old_check, new_check)
  loop
    v_definition := pg_get_functiondef(to_regprocedure(r.signature));
    if md5(v_definition) = r.after_md5 then continue; end if;
    if md5(v_definition) is distinct from r.before_md5 then
      raise exception 'ROLLBACK_DRIFT: % has an unexpected definition', r.signature;
    end if;
    execute replace(v_definition, r.old_check, r.new_check);
  end loop;
end $$;

commit;
