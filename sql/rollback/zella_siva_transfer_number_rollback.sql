-- Exact rollback of sql/zella_siva_transfer_number.sql: the three functions as before, from zella_function_archive. No row changes. After it a business whose transfer number is held
-- in the older transfer_to.phone can again publish nothing from the Siva page, and the page shows no transfer number for it: only for a fault in that file. Refuses, changing nothing:
-- ROLLBACK_DRIFT when a function isn't that file's version; ROLLBACK_ARCHIVE when an original is missing or altered. Read committed only, under the zella_schema_change lock. Safe to
-- run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
create or replace function pg_temp.zella_siva_transfer_number_fns() returns table (sig text, old text, new text) language sql as $$ values
  ('public.zella_validate_agent_config(uuid)', '2dcabc684d8bea8b1c4e44f532ace97e', '796e8bf628613db9a7ab3e6679eed969'), ('public.zella_siva_page(uuid)', '3724b40a6e1952c7572435433b6f4ef0', 'ace0c9b9a10b8261f87f74c6f587e758'),
  ('public.zella_siva_draft_save(uuid,jsonb,text)', 'ea849d26dfdb44185f01f41cf758fd49', '9f9a12076aab53366e11722a16863265') $$;
do $do$
declare r record; a public.zella_function_archive;
begin
  if not exists (select 1 from public.zella_function_archive where migration = 'zella_siva_transfer_number')
     and not exists (select 1 from pg_temp.zella_siva_transfer_number_fns() x where md5(pg_get_functiondef(to_regprocedure(x.sig))) is distinct from x.old) then return; end if;   -- rolled back already
  -- one transaction: a refusal at any of the three leaves all three as they were
  for r in select * from pg_temp.zella_siva_transfer_number_fns() loop
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.new then raise exception 'ROLLBACK_DRIFT: % is not the version that file made', r.sig; end if;
    select * into a from public.zella_function_archive where migration = 'zella_siva_transfer_number' and signature = r.sig;
    if a.signature is null or a.definition_md5 <> r.old or md5(a.definition) <> r.old then raise exception 'ROLLBACK_ARCHIVE: the original % is missing or altered', r.sig; end if;
    execute a.definition;
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.old then raise exception 'ROLLBACK_ARCHIVE: the original % did not come back exactly', r.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_siva_transfer_number';
end $do$;
drop function pg_temp.zella_siva_transfer_number_fns();
commit;
