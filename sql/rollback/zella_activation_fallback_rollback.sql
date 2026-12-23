-- Exact rollback of sql/zella_activation_fallback.sql: zella_activation_checks(uuid) as before, from zella_function_archive. Refuses, changing nothing:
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
declare sig constant text := 'public.zella_activation_checks(uuid)'; v text := md5(pg_get_functiondef(to_regprocedure('public.zella_activation_checks(uuid)'))); a public.zella_function_archive;
begin
  select * into a from public.zella_function_archive where migration = 'zella_activation_fallback' and signature = sig;
  if v = '695095b914c7022f1ce4c965dccd4662' and a.signature is null then return; end if;   -- rolled back already
  if v is distinct from '06b35b46f32f33d52688605420265167' then raise exception 'ROLLBACK_DRIFT: % is not the version that file made', sig; end if;
  if a.signature is null or a.definition_md5 <> '695095b914c7022f1ce4c965dccd4662' or md5(a.definition) <> '695095b914c7022f1ce4c965dccd4662' then raise exception 'ROLLBACK_ARCHIVE: the original % is missing or altered', sig; end if;
  execute a.definition;
  if md5(pg_get_functiondef(to_regprocedure(sig))) <> '695095b914c7022f1ce4c965dccd4662' then raise exception 'ROLLBACK_ARCHIVE: the original % did not come back exactly', sig; end if;
  delete from public.zella_function_archive where migration = 'zella_activation_fallback';
end $do$;
commit;
