-- Exact rollback of sql/zella_client_files.sql: brings the four replaced functions back from zella_function_archive and drops what it made.
-- Files on a person are lost from the app with it (their rows go; the clean up deletes what is stored a day later); files on records stay.
-- Export them first if they matter. Roll the web app back first, and this before sql/zella_clients.sql.
-- Refuses, changing nothing: ROLLBACK_DRIFT when a function isn't that file's version; ROLLBACK_ARCHIVE when an archived original is missing
-- or altered. Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;
create function pg_temp.mine() returns table (sig text, want text) language sql as $$ values
/*mine*/
  ('public.zella_can_see_record_file(public.crm_record_files)', 'd6433b428d0f8ff7fd8c6873f0484401'),
  ('public.zella_record_file_checked(uuid,boolean,text,text,bigint)', 'f89eb6b24d0a25bcb63c137203cd2ede'),
  ('public.zella_remove_record_file(uuid)', '80d6453c136079411d90ddc75abe45d7'),
  ('public.zella_client_files(uuid,uuid)', '8da6611d28f75223cab1c74ef3e251ca'),
  ('public.zella_client_files_erased()', '0e5aa8d02465abe1daac5bbad174ed45'),
  ('public.zella_begin_client_file(uuid,text,text,bigint,text,boolean)', '18284bb8fd06eb324dd42ce71c2527f7')
/*end*/ $$;
create function pg_temp.olds() returns table (sig text, want text) language sql as $$ values
/*olds*/
  ('public.zella_can_see_record_file(public.crm_record_files)', '6599c0f4e24fa8c5cc51c3722a34ab25'),
  ('public.zella_record_file_checked(uuid,boolean,text,text,bigint)', 'd536f9df58549f19867dcc6cd0c4f055'),
  ('public.zella_remove_record_file(uuid)', 'e5c6d07d85fea9989fb7f3d168969ef7'),
  ('public.zella_client_files(uuid,uuid)', '04127732408a7d7eafbfd70e9eef614c')
/*end*/ $$;
do $$
declare a public.zella_function_archive; r record;
begin
  if not exists (select 1 from pg_temp.olds() o where md5(pg_get_functiondef(to_regprocedure(o.sig))) is distinct from o.want) and to_regprocedure('public.zella_client_files_erased()') is null then return; end if;
  for r in select * from pg_temp.mine() loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then raise exception 'ROLLBACK_DRIFT: % is not the version this file made', r.sig; end if;
  end loop;
  for r in select * from pg_temp.olds() loop
    select * into a from public.zella_function_archive z where z.migration = 'zella_client_files' and z.signature = r.sig;
    if not found or a.definition_md5 <> r.want or md5(a.definition) <> r.want then raise exception 'ROLLBACK_ARCHIVE: the original % is missing or altered', r.sig; end if;
    execute a.definition;
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then raise exception 'ROLLBACK_ARCHIVE: the original % did not come back exactly', r.sig; end if;
  end loop;
  drop trigger zella_client_files_erased on public.audit_logs;
  drop trigger zella_erased_customer_link_guard on public.crm_record_files;
  drop function public.zella_client_files_erased();
  drop function public.zella_begin_client_file(uuid, text, text, bigint, text, boolean);
  delete from public.crm_record_files where customer_id is not null;
  drop index public.crm_record_files_customer_idx;
  alter table public.crm_record_files drop constraint crm_record_files_one_owner, drop constraint crm_record_files_customer_same_biz, drop column customer_id, alter column record_id set not null;
  delete from public.zella_function_archive where migration = 'zella_client_files';
end $$;
commit;
