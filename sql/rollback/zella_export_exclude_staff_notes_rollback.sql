-- Restore the exact previous export selector. Refuse while the staff notes table exists, because the
-- previous selector would include it. The staff notes rollback keeps that table and its data.
begin;

do $$
declare
  v_hash text := md5(pg_get_functiondef(to_regprocedure('public.zella_export_tables()')));
begin
  if v_hash is null or v_hash not in ('aba79deaddde7257e17b778805caa099', '691dbf2a9de58f442eaad6e7c5a7c3b6') then
    raise exception 'ROLLBACK_DRIFT: zella_export_tables() is not a version this file can restore';
  end if;
  if v_hash = '691dbf2a9de58f442eaad6e7c5a7c3b6' and to_regclass('public.business_staff_notes') is not null then
    raise exception 'STAFF_NOTES_EXIST: restoring the previous selector would expose private staff notes';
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
