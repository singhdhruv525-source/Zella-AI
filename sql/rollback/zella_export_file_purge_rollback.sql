-- Zella Voice: undoes sql/zella_export_file_purge.sql: drops zella_export_files_purge_claim, zella_export_files_purge_result,
-- the export_file_purges queue and the export_file_purge_live setting. Files already deleted stay deleted; exports the
-- claim marked expired stay expired (their end had passed). Refuses (ROLLBACK_DRIFT) if a function changed since, or
-- while the switch is on (turn it off first). Safe to run twice. Runs at read committed only and takes the schema
-- change lock first. With the owner's approval (NN-4, NN-10). Rules: DB-4, NN-10.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_export_files_purge_claim(integer)', '3ca766e9226dcfa6d84f31e97dfe54bd'),
      ('public.zella_export_files_purge_result(uuid,uuid,boolean,text)', '2965ac804bac0b183be709180d6ef3fa')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % changed since', f.sig;
    end if;
  end loop;
  if exists (select 1 from public.platform_settings where key = 'export_file_purge_live' and value = 'true'::jsonb) then
    raise exception 'ROLLBACK_DRIFT: export_file_purge_live is on; turn it off first';
  end if;
end $$;
set local client_min_messages = warning;
drop function if exists public.zella_export_files_purge_claim(integer);
drop function if exists public.zella_export_files_purge_result(uuid, uuid, boolean, text);
drop table if exists public.export_file_purges;
delete from public.platform_settings where key = 'export_file_purge_live';
commit;
