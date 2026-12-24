-- Exact rollback of sql/zella_slot_seconds.sql: zella_available_slots as before, from zella_function_archive. Refuses, changing nothing:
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
declare sig constant text := 'public.zella_available_slots(uuid,timestamp with time zone,timestamp with time zone,integer,uuid,integer,integer,uuid)'; v text := md5(pg_get_functiondef(to_regprocedure('public.zella_available_slots(uuid,timestamp with time zone,timestamp with time zone,integer,uuid,integer,integer,uuid)'))); a public.zella_function_archive;
begin
  select * into a from public.zella_function_archive where migration = 'zella_slot_seconds' and signature = sig;
  if v = '54aa3481f964a58a50013767778bb2c7' and a.signature is null then return; end if;   -- rolled back already
  if v is distinct from '49c6a1e66052b9c5fb500fb652d2602b' then raise exception 'ROLLBACK_DRIFT: % is not the version that file made', sig; end if;
  if a.signature is null or a.definition_md5 <> '54aa3481f964a58a50013767778bb2c7' or md5(a.definition) <> '54aa3481f964a58a50013767778bb2c7' then raise exception 'ROLLBACK_ARCHIVE: the original % is missing or altered', sig; end if;
  execute a.definition;
  if md5(pg_get_functiondef(to_regprocedure(sig))) <> '54aa3481f964a58a50013767778bb2c7' then raise exception 'ROLLBACK_ARCHIVE: the original % did not come back exactly', sig; end if;
  delete from public.zella_function_archive where migration = 'zella_slot_seconds';
end $do$;
commit;
