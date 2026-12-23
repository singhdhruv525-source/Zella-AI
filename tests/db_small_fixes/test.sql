-- zella_db_small_fixes checks on an ISOLATED copy of production (tests/db_small_fixes/run.sh). Synthetic data only: the
-- Batch 3 fixture (business Alpha with its owner; business Beta with its owner). Rolled back.
\set ON_ERROR_STOP on
\timing off
begin;
\ir ../batch3/fixture.sql
create or replace function pg_temp.as_user(u text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal1')::text, true) $$;
-- a module on for Alpha
insert into public.business_modules (business_id, module_id, enabled)
select 'b3000000-0000-0000-0000-0000000000a1', im.id, true from public.industry_modules im
 where im.industry_id = (select industry_id from public.businesses where id = 'b3000000-0000-0000-0000-0000000000a1') and im.is_active
 order by im.slug limit 1
on conflict do nothing;
create temp table zz_mod as select im.slug from public.business_modules bm join public.industry_modules im on im.id = bm.module_id
 where bm.business_id = 'b3000000-0000-0000-0000-0000000000a1' and bm.enabled limit 1;
grant select on zz_mod to authenticated;
do $$ begin if not public.zella_module_on('b3000000-0000-0000-0000-0000000000a1', (select slug from zz_mod)) then raise exception 'server: module not on'; end if; end $$;
set local role authenticated;
select pg_temp.as_user('b3000000-0000-0000-0000-00000000000a');
do $$ begin if not public.zella_module_on('b3000000-0000-0000-0000-0000000000a1', (select slug from zz_mod)) then raise exception 'Alpha owner: module not on'; end if; end $$;
select pg_temp.as_user('b3000000-0000-0000-0000-00000000000d');
do $$ begin if public.zella_module_on('b3000000-0000-0000-0000-0000000000a1', (select slug from zz_mod)) then raise exception 'Beta owner learned Alpha''s module'; end if; end $$;
reset role;
select 'PASS zella_module_on answers the server and the business''s members; another business gets false';
do $$ declare v_bare text; begin
  if not coalesce((select 'security_barrier=true' = any(reloptions) from pg_class where oid = 'public.calls_view'::regclass), false) then raise exception 'calls_view barrier'; end if;
  if (select proconfig from pg_proc where oid = 'public.zella_business_deletion_freeze_note()'::regprocedure) is distinct from '{search_path=public}' then raise exception 'search_path'; end if;
  if has_function_privilege('anon', 'public.zella_valid_email(text)', 'execute') or not has_function_privilege('authenticated', 'public.zella_valid_email(text)', 'execute')
     or not has_function_privilege('service_role', 'public.zella_valid_email(text)', 'execute') then raise exception 'helper grants'; end if;
  if exists (select 1 from public.zella_db_small_fixes_record r where r.kind = 'acl' and (has_function_privilege('anon', r.name::regprocedure, 'execute')
               or not has_function_privilege('authenticated', r.name::regprocedure, 'execute') or not has_function_privilege('service_role', r.name::regprocedure, 'execute'))) then
    raise exception 'a changed helper: anon still runs it, or signed-in users or the server lost it'; end if;
  if (select count(*) from public.zella_db_small_fixes_record where kind = 'acl') <> 15 then raise exception 'expected 15 helpers changed'; end if;
  -- all six policies must exist (a missing one would otherwise pass unseen) and each read auth.uid() once
  if (select count(*) from pg_policies where schemaname = 'public' and (tablename, policyname) in (('legal_acceptances', 'legal_acceptances_read'),
        ('ownership_transfers', 'ownership_transfers_people_read'), ('location_settings', 'location_settings_manager_read'), ('member_locations', 'member_locations_read'),
        ('support_access_grants', 'support_access_grants_owner_read'), ('billing_payment_consents', 'billing_payment_consents_owner_read'))
        and position('( SELECT auth.uid()' in qual) > 0) <> 6 then
    raise exception 'not all six policies exist and read auth.uid() once'; end if;
  select string_agg(c.conrelid::regclass || '.' || c.conname, ', ' order by c.conrelid::regclass::text, c.conname) into v_bare from pg_constraint c join pg_class cl on cl.oid = c.conrelid where c.contype = 'f' and cl.relnamespace = 'public'::regnamespace and cl.relkind in ('r', 'p') and c.conparentid = 0
              and not exists (select 1 from pg_index x where x.indrelid = c.conrelid and x.indisvalid
                                -- a partial index serves a key only when its whole condition is that one of the key's own columns is not null (tests/db_index_brand_fixes)
                                and (x.indpred is null or pg_get_expr(x.indpred, x.indrelid) in (select format('(%I IS NOT NULL)', a.attname) from pg_attribute a where a.attrelid = c.conrelid and a.attnum = any (c.conkey)))
                                and (x.indkey::int2[])[0:array_length(c.conkey, 1) - 1] @> c.conkey
                                and (x.indkey::int2[])[0:array_length(c.conkey, 1) - 1] <@ c.conkey);
  if v_bare is not null then raise exception 'foreign keys without an index (DB-15): %', v_bare; end if;
  if has_table_privilege('authenticated', 'public.zella_db_small_fixes_record', 'select') then raise exception 'record table readable'; end if;
end $$;
select 'PASS calls_view barrier, fixed search_path, helpers signed-in only, six policies read auth.uid() once, every foreign key indexed';
rollback;
