-- App users no longer read a business's inbound email token (backend check, 13 Dec 2026, item 2). Safe to run twice;
-- refuses an unexpected grant state. Rollback: sql/rollback/zella_hide_inbound_email_token_rollback.sql. No data changes.
-- Verify: tests/hide_inbound_email_token/run.sh on an ISOLATED copy of production (tests/lib/build_live.sh). Never production.
-- WHY (SEC-1, PRV-1, TEN-8): businesses.inbound_email_token is the secret part of the business's inbound email address
-- (<token>@<inbound domain>). Mail sent to that address lands in the business's inbox (zella_email_inbound). Every member
-- could read it through the API, viewers and staff included, and it stays known after someone leaves the team. No screen
-- uses it: the web app reads named columns only, and the address is built server side (zella_inbound_email_address,
-- service role only, and the reply-to of outgoing mail, security definer). So app users simply stop seeing it.
-- HOW: Postgres cannot hide one column while a table-wide SELECT grant exists, so the table-wide SELECT of `authenticated`
-- becomes a column list: every column except inbound_email_token. `anon` keeps no access. Writes are unchanged (app users
-- had none). Security definer functions, the service role and row security are unaffected.
-- AFTER THIS, a new column on public.businesses is NOT readable by app users until a migration grants it
-- (grant select (new_column) on public.businesses to authenticated). docs/ARCHITECTURE.md says so too.
-- VERSION GUARD (DB-3): runs only from production's state (authenticated holds exactly a table-wide SELECT on
-- public.businesses and no other table privilege) or this file's (no table-wide grant, every column but the token
-- granted). Anything else stops with VERSION_MISMATCH.
-- WHO CAN DO WHAT AFTER: members still read their own business row (row security unchanged) without the token; a request
-- for the token, or select=*, is refused (42501). Owners and admins have no screen that needs it.
-- VERIFY: select has_column_privilege('authenticated', 'public.businesses', 'inbound_email_token', 'select'); -- false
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
  v_missing int;
begin
  select coalesce(array_agg(privilege_type::text order by privilege_type), '{}') into v_table_privs
    from information_schema.role_table_grants
   where table_schema = 'public' and table_name = 'businesses' and grantee = 'authenticated';
  -- already applied: no table-wide grant, the token hidden, every other column readable
  if v_table_privs = '{}' and not has_column_privilege('authenticated', 'public.businesses', 'inbound_email_token', 'select')
     and not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name = 'businesses'
                      and grantee = 'authenticated' and privilege_type <> 'SELECT') then
    select count(*) into v_missing from pg_attribute
     where attrelid = 'public.businesses'::regclass and attnum > 0 and not attisdropped and attname <> 'inbound_email_token'
       and not has_column_privilege('authenticated', 'public.businesses', attname, 'select');
    if v_missing = 0 then return; end if;
    raise exception 'VERSION_MISMATCH: public.businesses has % column(s) app users cannot read', v_missing;
  end if;
  if v_table_privs is distinct from array['SELECT'] then
    raise exception 'VERSION_MISMATCH: authenticated holds % on public.businesses, expected only SELECT', v_table_privs;
  end if;
  -- and no column grant other than reading (production has none)
  if exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name = 'businesses'
              and grantee = 'authenticated' and privilege_type <> 'SELECT') then
    raise exception 'VERSION_MISMATCH: authenticated holds a column write on public.businesses';
  end if;
  select string_agg(quote_ident(attname), ', ' order by attnum) into v_cols from pg_attribute
   where attrelid = 'public.businesses'::regclass and attnum > 0 and not attisdropped and attname <> 'inbound_email_token';
  revoke select on public.businesses from authenticated;
  execute format('grant select (%s) on public.businesses to authenticated', v_cols);
end $$;
commit;
