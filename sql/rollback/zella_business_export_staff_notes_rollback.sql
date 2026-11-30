-- Restores the exact export table selection from sql/zella_business_export.sql.
-- Refuse to restore an export that can read an existing staff notes table.

begin;
do $$
declare v text := md5(pg_get_functiondef(to_regprocedure('public.zella_export_tables()')));
begin
  if v is null or v not in ('aba79deaddde7257e17b778805caa099', 'a67d29b0f636ae8404abdbcfb543939d') then
    raise exception 'ROLLBACK_DRIFT: unexpected definition of public.zella_export_tables()';
  end if;
  if to_regclass('public.business_staff_notes') is not null then
    raise exception 'STAFF_NOTES_EXIST: restoring the old export would expose staff notes';
  end if;
end $$;

CREATE OR REPLACE FUNCTION public.zella_export_tables()
 RETURNS text[]
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select array['businesses'] || coalesce(array_agg(c.table_name::text order by c.table_name), '{}')
    from information_schema.columns c join pg_tables t on t.schemaname = 'public' and t.tablename = c.table_name
   where c.table_schema = 'public' and c.column_name = 'business_id' and c.table_name <> 'businesses'
     and c.table_name not in ('integration_secrets', 'crm_record_secrets', 'email_unsubscribe_tokens', 'business_export_jobs')
$function$;
commit;
