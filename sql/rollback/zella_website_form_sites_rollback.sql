-- Exact rollback of sql/zella_website_form_sites.sql: both functions as before, from zella_function_archive. No row changes. After it the database again accepts a form with no website,
-- which takes submissions from any: only for a fault in that file. Refuses, changing nothing: ROLLBACK_DRIFT when a function isn't that file's version; ROLLBACK_ARCHIVE when an original
-- is missing or altered. Read committed only, under the zella_schema_change lock. Safe to run twice.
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
declare r record; a public.zella_function_archive;
begin
  if not exists (select 1 from public.zella_function_archive where migration = 'zella_website_form_sites')
     and md5(pg_get_functiondef(to_regprocedure('public.zella_create_website_form(uuid,text,text[])'))) = 'f4849922035d05998787b07c0d36dd8f' and md5(pg_get_functiondef(to_regprocedure('public.zella_website_form_save(uuid,text,text[],boolean)'))) = '7232ae3c2bada7e92d9cbfde81c22db5' then return; end if;   -- rolled back already
  for r in select * from (values ('public.zella_create_website_form(uuid,text,text[])', 'f4849922035d05998787b07c0d36dd8f', 'ebea1d6148b9cc0c6e9192993a850744'), ('public.zella_website_form_save(uuid,text,text[],boolean)', '7232ae3c2bada7e92d9cbfde81c22db5', '9f1bc478c1ce364e48b9bd6c82c8b9ef')) x(sig, old, new) loop
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.new then raise exception 'ROLLBACK_DRIFT: % is not the version that file made', r.sig; end if;
    select * into a from public.zella_function_archive where migration = 'zella_website_form_sites' and signature = r.sig;
    if a.signature is null or a.definition_md5 <> r.old or md5(a.definition) <> r.old then raise exception 'ROLLBACK_ARCHIVE: the original % is missing or altered', r.sig; end if;
    execute a.definition;
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.old then raise exception 'ROLLBACK_ARCHIVE: the original % did not come back exactly', r.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_website_form_sites';
end $do$;
commit;
