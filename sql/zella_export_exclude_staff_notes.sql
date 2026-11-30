-- Keep private staff notes out of whole business exports. Apply before zella_business_staff_notes.sql.
-- Rollback: sql/rollback/zella_export_exclude_staff_notes_rollback.sql
begin;

do $$
declare
  v_hash text := md5(pg_get_functiondef(to_regprocedure('public.zella_export_tables()')));
begin
  if v_hash is null or v_hash not in ('aba79deaddde7257e17b778805caa099', '691dbf2a9de58f442eaad6e7c5a7c3b6') then
    raise exception 'VERSION_MISMATCH: zella_export_tables() is not a version this file was written for';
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
     and c.table_name not in ('integration_secrets', 'crm_record_secrets', 'email_unsubscribe_tokens', 'business_export_jobs', 'business_staff_notes')
$function$;

commit;
