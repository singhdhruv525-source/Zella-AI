-- Exact rollback of sql/zella_inbound_text_binding.sql: zella_ingest_event back from zella_function_archive (ROLLBACK_DRIFT when it changed since),
-- the check dropped, and the server's key may call the keyword handler again. Opt outs and kept events stay (NN-8). After
-- it the F-07 gap is back. Safe to run twice.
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
      ('public.zella_ingest_event(uuid,text,text,text,jsonb,text,uuid,uuid)', '1c415e9d9d1667bf946ece17793e73d5', '982f9b3fc70bf71f573c30c568065db1')) v(sig, base, want) loop
    if to_regprocedure(e.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', e.sig; end if;
    v_live := md5(pg_get_functiondef(e.sig::regprocedure));
    if v_live = e.base then continue; end if;   -- already production's
    if v_live <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', e.sig, v_live; end if;
    select * into a from public.zella_function_archive where migration = 'zella_inbound_text_binding' and signature = e.sig;
    if not found or a.definition_md5 <> e.base or md5(a.definition) <> e.base then
      raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', e.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.base then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', e.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_inbound_text_binding';
end $do$;
do $do$
declare e record;
begin
  for e in select * from (values
      ('public.zella_inbound_text_check(uuid,text,text,jsonb,text)', 'bbc697a17de5c9fd4bb66d1a5f077d4a')) v(sig, want) loop
    continue when to_regprocedure(e.sig) is null;
    if md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since', e.sig; end if;
    execute format('drop function %s', e.sig);
  end loop;
end $do$;
grant execute on function public.zella_handle_inbound_sms_keyword(uuid,text,text) to service_role;
commit;
