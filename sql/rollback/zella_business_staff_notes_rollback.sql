-- Restore the original exporter and retain every note, its foreign key, RLS and grants.
begin;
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
  end if;
end $$;
drop function if exists public.zella_admin_business_notes(uuid, integer);
drop function if exists public.zella_admin_business_note_add(uuid, text);
drop function if exists public.zella_admin_business_note_remove(uuid, text);
commit;
