-- Exact rollback of sql/zella_sms_stop_words.sql: production's four functions back from zella_function_archive, and only
-- over that file's version (ROLLBACK_DRIFT otherwise, nothing changes; ROLLBACK_ARCHIVE when an archived original is
-- missing or altered). Opt outs recorded meanwhile stay (NN-8, DB-4): REVOKE and OPT OUT stop being opt outs here again.
-- Roll the three texting workflows back first: they send the status 'blocked', which production's version refuses.
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare e record; a record; v_live text;
begin
  for e in select * from (values
      ('public.zella_sms_stop_keyword(text)', '0276cafa78919152e37bccd086becb50', 'f059fab185429dc542d3ac4df456113a'),
      ('public.zella_handle_inbound_sms_keyword(uuid,text,text)', '8edd6d1e4963e5c3e1bbb7474b543e00', '5cf991db95930c55abe90e5e864412a0'),
      ('public.zella_check_response_times()', '203013818b77ca5c03ba76b1677a410f', 'f8c168a107dfd50b1f49f6147404ad8f'),
      ('public.zella_update_outbound_sms(uuid,text,text,text)', '52e332108d42d3d9e56c893544c90278', '64f9c7230632fd1f46b9f5dab4e0eb2b')) v(sig, base, want) loop
    if to_regprocedure(e.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', e.sig; end if;
    v_live := md5(pg_get_functiondef(e.sig::regprocedure));
    if v_live = e.base then continue; end if;   -- already production's
    if v_live <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', e.sig, v_live; end if;
    select * into a from public.zella_function_archive where migration = 'zella_sms_stop_words' and signature = e.sig;
    if not found or a.definition_md5 <> e.base or md5(a.definition) <> e.base then
      raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', e.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.base then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', e.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_sms_stop_words';
end $$;
commit;
