-- Undoes sql/zella_admin_mfa_enrollment.sql exactly: drops the two triggers on auth.mfa_factors
-- (zella_admin_mfa_verify, zella_admin_mfa_remove), zella_admin_mfa_guard_trg(), zella_authorize_admin_mfa_add and the
-- server only admin_mfa_permits table (short lived permits only, never customer data). After it, an admin can again add
-- an authenticator through Supabase Auth without a fresh code from an existing one.
-- Each object (the permits table's definition too) must be absent or exactly the migration's version, otherwise
-- ROLLBACK_DRIFT and nothing changes.
-- Safe to run twice. Roll the web app and owner-provision-business back first (their me_mfa_authorize_add calls the
-- function dropped here). Run with sql/rollback/run.sh, with the owner's approval.
begin;
do $$
declare item record;
begin
  for item in select * from (values
    ('public.zella_authorize_admin_mfa_add(uuid,uuid,timestamptz)', '689cb1d9cd6ea10326a6064be083f7dc'),
    ('public.zella_admin_mfa_guard_trg()', 'b402c6d6692fa89fe327aa0f051edf57')
  ) as expected(signature, checksum) loop
    if to_regprocedure(item.signature) is not null
       and md5(pg_get_functiondef(to_regprocedure(item.signature))) <> item.checksum then
      raise exception 'ROLLBACK_DRIFT: % has changed since the migration', item.signature;
    end if;
  end loop;
  if to_regclass('auth.mfa_factors') is not null and exists (select from pg_trigger where tgrelid = 'auth.mfa_factors'::regclass and
    ((tgname = 'zella_admin_mfa_verify' and md5(pg_get_triggerdef(oid)) <> 'af78994a1ee911a3bc6bad6386a32c59')
      or (tgname = 'zella_admin_mfa_remove' and md5(pg_get_triggerdef(oid)) <> '4f1593899ecf5b87c5d78ad49cf99d48'))) then
    raise exception 'ROLLBACK_DRIFT: an admin MFA factor trigger has changed since the migration';
  end if;
  -- the permits table must be exactly the migration's (columns, defaults, constraints, index definitions, row security
    -- and whether it is forced, policies, and the tablespace of the table and of each index):
  -- a table changed since (for example a column added) is never dropped with what it gained
  if to_regclass('public.admin_mfa_permits') is not null then
    if md5(concat_ws('|',
       (select string_agg(a.attname || ':' || format_type(a.atttypid, a.atttypmod) || ':' || a.attnotnull || ':' || coalesce(pg_get_expr(d.adbin, d.adrelid), ''), ',' order by a.attnum)
          from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
         where a.attrelid = 'public.admin_mfa_permits'::regclass and a.attnum > 0 and not a.attisdropped),
       (select string_agg(conname || ':' || pg_get_constraintdef(oid), ',' order by conname) from pg_constraint where conrelid = 'public.admin_mfa_permits'::regclass),
       (select string_agg(pg_get_indexdef(indexrelid), ',' order by pg_get_indexdef(indexrelid)) from pg_index where indrelid = 'public.admin_mfa_permits'::regclass),
       (select relrowsecurity::text || ':' || relforcerowsecurity::text from pg_class where oid = 'public.admin_mfa_permits'::regclass),
       (select string_agg(polname || ':' || polcmd::text || ':' || polpermissive::text || ':' || polroles::text || ':' || coalesce(pg_get_expr(polqual, polrelid), '')
                          || ':' || coalesce(pg_get_expr(polwithcheck, polrelid), ''), ',' order by polname) from pg_policy where polrelid = 'public.admin_mfa_permits'::regclass),
       (select string_agg(c.relname || ':' || coalesce(t.spcname, 'default'), ',' order by c.relname) from pg_class c left join pg_tablespace t on t.oid = c.reltablespace
         where c.oid = 'public.admin_mfa_permits'::regclass or c.oid in (select indexrelid from pg_index where indrelid = 'public.admin_mfa_permits'::regclass)))) <> '329bcf9ea783d678f620e28ca3d7a873' then
      raise exception 'ROLLBACK_DRIFT: admin_mfa_permits has changed since the migration';
    end if;
  end if;
end $$;
drop trigger if exists zella_admin_mfa_remove on auth.mfa_factors;
drop trigger if exists zella_admin_mfa_verify on auth.mfa_factors;
drop function if exists public.zella_admin_mfa_guard_trg();
drop function if exists public.zella_authorize_admin_mfa_add(uuid, uuid, timestamptz);
drop table if exists public.admin_mfa_permits;
commit;
