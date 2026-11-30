-- Keep private platform staff notes out of whole business exports. Apply after sql/zella_business_export.sql,
-- before applying sql/zella_business_staff_notes.sql. CREATE OR REPLACE preserves the existing grants.
-- Rollback: sql/rollback/zella_business_export_staff_notes_rollback.sql.

begin;
do $$
declare v text := md5(pg_get_functiondef(to_regprocedure('public.zella_export_tables()')));
begin
  if v is null or v not in ('aba79deaddde7257e17b778805caa099', 'a67d29b0f636ae8404abdbcfb543939d') then
    raise exception 'VERSION_MISMATCH: unexpected definition of public.zella_export_tables()';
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
     and c.table_name not in ('integration_secrets', 'crm_record_secrets', 'email_unsubscribe_tokens', 'business_export_jobs',
                              'business_staff_notes')
$function$;
commit;
