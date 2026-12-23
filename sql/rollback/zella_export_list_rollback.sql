-- Exact rollback of sql/zella_export_list.sql: the three functions back from zella_function_archive (ROLLBACK_DRIFT when one changed since), the two
-- new ones dropped. After it the F-18 gap is back. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $do$
declare e record; a record; v_live text;
begin
  for e in select * from (values
      ('public.zella_export_platform_only(text)', 'ceb37621a9d32f499a42650c77d5183b', 'f8098ce2eb4847bec454aa314fce6f31'),
      ('public.zella_export_rows(uuid,uuid,text,text,integer)', 'c35c7bc3e6fccea14805b970a03dd3b1', '6f9bd54e71466fb35f0187bbaa44f068'),
      ('public.zella_export_tables()', '691dbf2a9de58f442eaad6e7c5a7c3b6', '46ff4df534dcf7c13563687da657d0cd')) v(sig, base, want) loop
    if to_regprocedure(e.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', e.sig; end if;
    v_live := md5(pg_get_functiondef(e.sig::regprocedure));
    if v_live = e.base then continue; end if;   -- already production's
    if v_live <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', e.sig, v_live; end if;
    select * into a from public.zella_function_archive where migration = 'zella_export_list' and signature = e.sig;
    if not found or a.definition_md5 <> e.base or md5(a.definition) <> e.base then
      raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', e.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.base then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', e.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_export_list';
end $do$;
do $do$
declare e record;
begin
  for e in select * from (values
      ('public.zella_export_row_filter(text)', '3dde0fa2f00702645fe80e5a9c0efb9f'),
      ('public.zella_export_left_out()', '5ccd91c7ae5c29c98d1f3147a3a3729c')) v(sig, want) loop
    continue when to_regprocedure(e.sig) is null;
    if md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since', e.sig; end if;
    execute format('drop function %s', e.sig);
  end loop;
end $do$;
commit;
