-- Exact rollback of sql/zella_store_lookup_log_business.sql: both functions back from zella_function_archive (ROLLBACK_DRIFT when one changed since) and the
-- server's key may call them again. Safe to run twice.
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
      ('public.zella_store_lookup_log(uuid,text,uuid,text,boolean)', '3dbfd03739d75cf18a816eaf0e17efce', 'ae2f02a3bd853a58fb57eb7d757a6e66'),
      ('public.zella_store_lookup_log(uuid,text,uuid,text,boolean,text)', '6e2502a58d327746c659679cc93f1560', '87fb2655b84befa7fff3eb91d9a1a78b')) v(sig, base, want) loop
    if to_regprocedure(e.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', e.sig; end if;
    v_live := md5(pg_get_functiondef(e.sig::regprocedure));
    if v_live = e.base then continue; end if;   -- already production's
    if v_live <> e.want then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', e.sig, v_live; end if;
    select * into a from public.zella_function_archive where migration = 'zella_store_lookup_log_business' and signature = e.sig;
    if not found or a.definition_md5 <> e.base or md5(a.definition) <> e.base then
      raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', e.sig;
    end if;
    execute a.definition;
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.base then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', e.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_store_lookup_log_business';
end $do$;
grant execute on function public.zella_store_lookup_log(uuid,text,uuid,text,boolean), public.zella_store_lookup_log(uuid,text,uuid,text,boolean,text) to service_role;
commit;
