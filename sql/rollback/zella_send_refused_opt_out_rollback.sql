-- Exact rollback of sql/zella_send_refused_opt_out.sql: zella_send_refused(uuid,uuid,text,text,jsonb,text) as before, from zella_function_archive. Refuses, changing nothing:
-- ROLLBACK_DRIFT when it is not that file's version; ROLLBACK_ARCHIVE when the original is missing or altered. Read committed only, under
-- the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
do $do$
declare sig constant text := 'public.zella_send_refused(uuid,uuid,text,text,jsonb,text)'; v text := md5(pg_get_functiondef(to_regprocedure('public.zella_send_refused(uuid,uuid,text,text,jsonb,text)'))); a public.zella_function_archive;
begin
  select * into a from public.zella_function_archive where migration = 'zella_send_refused_opt_out' and signature = sig;
  if v = '7acbfad3da949b9e64eb44ee17bd4105' and a.signature is null then return; end if;   -- rolled back already
  if v is distinct from 'c7765390c1e6c1e6b084fb84a76f00a1' then raise exception 'ROLLBACK_DRIFT: % is not the version that file made', sig; end if;
  if a.signature is null or a.definition_md5 <> '7acbfad3da949b9e64eb44ee17bd4105' or md5(a.definition) <> '7acbfad3da949b9e64eb44ee17bd4105' then raise exception 'ROLLBACK_ARCHIVE: the original % is missing or altered', sig; end if;
  execute a.definition;
  if md5(pg_get_functiondef(to_regprocedure(sig))) <> '7acbfad3da949b9e64eb44ee17bd4105' then raise exception 'ROLLBACK_ARCHIVE: the original % did not come back exactly', sig; end if;
  delete from public.zella_function_archive where migration = 'zella_send_refused_opt_out';
end $do$;
commit;
