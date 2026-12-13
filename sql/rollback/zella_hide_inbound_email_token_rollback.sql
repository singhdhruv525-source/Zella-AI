-- Exact rollback of sql/zella_hide_inbound_email_token.sql: app users read every column of public.businesses again
-- (a table-wide SELECT, the token included), as before. Safe to run twice; refuses an unexpected grant state. No data changes.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  v_table_privs text[];
  v_cols text;
begin
  select coalesce(array_agg(privilege_type::text order by privilege_type), '{}') into v_table_privs
    from information_schema.role_table_grants
   where table_schema = 'public' and table_name = 'businesses' and grantee = 'authenticated';
  -- no column write was ever granted by either file; one there means someone changed the grants by hand
  if exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name = 'businesses'
              and grantee = 'authenticated' and privilege_type <> 'SELECT') then
    raise exception 'VERSION_MISMATCH: authenticated holds a column write on public.businesses';
  end if;
  if v_table_privs = array['SELECT'] then return; end if;   -- already rolled back
  if v_table_privs <> '{}' or has_column_privilege('authenticated', 'public.businesses', 'inbound_email_token', 'select') then
    raise exception 'VERSION_MISMATCH: unexpected grants of authenticated on public.businesses (%)', v_table_privs;
  end if;
  -- drop the column grants first, so the table-wide grant is the only one, exactly as before
  select string_agg(quote_ident(attname), ', ' order by attnum) into v_cols from pg_attribute
   where attrelid = 'public.businesses'::regclass and attnum > 0 and not attisdropped;
  execute format('revoke select (%s) on public.businesses from authenticated', v_cols);
  grant select on public.businesses to authenticated;
end $$;
commit;
