-- Exact rollback of sql/zella_shared_opt_outs.sql: zella_can_contact and zella_send_refused as before, from zella_function_archive; zella_shared_opt_out and the two indexes on
-- customers dropped. No row changes. After it a switch counts for its own record only, so a duplicate record can be texted, called or emailed again (NN-8): only for a fault in that file.
-- Refuses, changing nothing: ROLLBACK_DRIFT when something isn't that file's version; ROLLBACK_ARCHIVE when an original is missing or altered. Read committed only, under the
-- zella_schema_change lock. Safe to run twice.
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
declare r record; a public.zella_function_archive; v text; mine text := md5(pg_get_functiondef(to_regprocedure('public.zella_shared_opt_out(uuid,uuid,text,text,text,text)')));
begin
  if mine is null and not exists (select 1 from public.zella_function_archive where migration = 'zella_shared_opt_outs')
     and md5(pg_get_functiondef(to_regprocedure('public.zella_can_contact(uuid,uuid,text,text)'))) = 'afa07dc5f588757d45e9e7dfccae6f4b' and md5(pg_get_functiondef(to_regprocedure('public.zella_send_refused(uuid,uuid,text,text,jsonb,text)'))) = 'c7765390c1e6c1e6b084fb84a76f00a1' then return; end if;   -- rolled back already
  if mine is distinct from '3f53c635d1bfdd7d6d060d47629edae6' then raise exception 'ROLLBACK_DRIFT: zella_shared_opt_out is not the version that file made'; end if;
  for r in select * from (values ('customers_business_digits_idx', 'CREATE INDEX customers_business_digits_idx ON public.customers USING btree (business_id, zella_digits(phone))'), ('customers_business_mail_idx', 'CREATE INDEX customers_business_mail_idx ON public.customers USING btree (business_id, lower(email))')) x(name, def) loop
    if pg_get_indexdef(to_regclass('public.' || r.name)) is distinct from r.def then raise exception 'ROLLBACK_DRIFT: % is not the index that file made', r.name; end if;
  end loop;
  for r in select * from (values ('public.zella_can_contact(uuid,uuid,text,text)', 'afa07dc5f588757d45e9e7dfccae6f4b', 'e36f0d64222e2b6829feb9842bdc3865'), ('public.zella_send_refused(uuid,uuid,text,text,jsonb,text)', 'c7765390c1e6c1e6b084fb84a76f00a1', 'a6547510e7a092a20fb7724f73822033')) x(sig, old, new) loop
    v := md5(pg_get_functiondef(to_regprocedure(r.sig)));
    if v is distinct from r.new then raise exception 'ROLLBACK_DRIFT: % is not the version that file made', r.sig; end if;
    select * into a from public.zella_function_archive where migration = 'zella_shared_opt_outs' and signature = r.sig;
    if a.signature is null or a.definition_md5 <> r.old or md5(a.definition) <> r.old then raise exception 'ROLLBACK_ARCHIVE: the original % is missing or altered', r.sig; end if;
    execute a.definition;
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.old then raise exception 'ROLLBACK_ARCHIVE: the original % did not come back exactly', r.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_shared_opt_outs';
  drop function public.zella_shared_opt_out(uuid,uuid,text,text,text,text);
  drop index public.customers_business_digits_idx, public.customers_business_mail_idx;
end $do$;
commit;
