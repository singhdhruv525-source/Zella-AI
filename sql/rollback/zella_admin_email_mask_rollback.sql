-- Undoes sql/zella_admin_email_mask.sql exactly: zella_admin_messages and zella_admin_message_detail come back from
-- zella_function_archive, so an inbound email's sender address shows in full again. It refuses (ROLLBACK_DRIFT, nothing
-- undone) when either function changed after that file, and (ROLLBACK_ARCHIVE_MISSING, ROLLBACK_ARCHIVE_CHANGED) when an
-- archived function is gone or changed. No data is touched. Safe to run twice.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare a record; v_m text; v_d text;
begin
  v_m := md5(pg_get_functiondef(to_regprocedure('public.zella_admin_messages(text,timestamp with time zone,timestamp with time zone,uuid,text,text,text,text,integer,integer)')));
  v_d := md5(pg_get_functiondef(to_regprocedure('public.zella_admin_message_detail(text,uuid,boolean)')));
  if not ((v_m = '635312e6c2838ac061b2db52b80e503a' and v_d = 'f137128d2c4311eb4955df23c86edbf0') or (v_m = '7c56b4760c327f354b240c6b6057dc6d' and v_d = '6ec257ac84400ea3af7626c1f5d66ced')) then
    raise exception 'ROLLBACK_DRIFT: the message reads changed after zella_admin_email_mask; nothing was undone';
  end if;
  if v_m = '635312e6c2838ac061b2db52b80e503a' then
    if (select count(*) from public.zella_function_archive where migration = 'zella_admin_email_mask') <> 2 then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: an archived message read is gone; nothing was undone';
    end if;
    for a in select * from public.zella_function_archive where migration = 'zella_admin_email_mask' loop
      if md5(a.definition) <> a.definition_md5 or a.definition_md5 not in ('7c56b4760c327f354b240c6b6057dc6d', '6ec257ac84400ea3af7626c1f5d66ced') then
        raise exception 'ROLLBACK_ARCHIVE_CHANGED: an archived message read changed; nothing was undone';
      end if;
    end loop;
    for a in select * from public.zella_function_archive where migration = 'zella_admin_email_mask' loop
      execute a.definition;
    end loop;
  end if;
  delete from public.zella_function_archive where migration = 'zella_admin_email_mask';
end $$;
commit;
