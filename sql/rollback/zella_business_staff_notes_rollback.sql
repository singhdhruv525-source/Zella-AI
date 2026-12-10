-- Rollback of sql/zella_business_staff_notes.sql: drops the three admin functions and restores zella_export_tables()
-- exactly. Every note is kept with its foreign key, row security and grants. To keep the notes out of business exports
-- once the exporter no longer names the table, their business_id column is renamed archived_business_id (the exporter
-- only picks up tables with a business_id column); applying the file again renames it back.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  d text := pg_get_functiondef('public.zella_export_tables()'::regprocedure);
begin
  if md5(d) not in ('aba79deaddde7257e17b778805caa099', '691dbf2a9de58f442eaad6e7c5a7c3b6') then
    raise exception 'VERSION_MISMATCH: unknown zella_export_tables()';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public'
      and table_name = 'business_staff_notes' and column_name = 'business_id') then
    alter table public.business_staff_notes rename column business_id to archived_business_id;
  end if;
  if md5(d) = '691dbf2a9de58f442eaad6e7c5a7c3b6' then
    execute replace(d, '''business_export_jobs'', ''business_staff_notes'')', '''business_export_jobs'')');
    if md5(pg_get_functiondef('public.zella_export_tables()'::regprocedure)) <> 'aba79deaddde7257e17b778805caa099' then
      raise exception 'ROLLBACK_FAILED: zella_export_tables() was not restored';
    end if;
  end if;
end $$;
drop function if exists public.zella_admin_business_notes(uuid, integer);
drop function if exists public.zella_admin_business_note_add(uuid, text);
drop function if exists public.zella_admin_business_note_remove(uuid, text);
commit;
