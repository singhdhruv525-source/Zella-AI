-- Rollback of sql/zella_tenant_mismatch_log.sql: removes the table, its trigger and policy, and the four functions it
-- added. Nothing else existed before, so this restores the previous state exactly. The tenant_mismatch alerts already
-- raised stay in platform_alerts (alert history is kept).
-- Security records are never thrown away silently: while tenant_mismatches holds any row this stops (ROWS_PRESENT).
-- It locks the table before counting, so a record written while it runs is counted too.
-- To discard them anyway, the owner first exports them, then runs this with
--   set zella.discard_tenant_mismatches = 'yes';   (in the same session, before this file)
-- Refuses on drift (ROLLBACK_DRIFT): an object that is not this file's version is never dropped, the table included
-- (its columns with types, not null and defaults, its append only trigger and its row security). Safe to run twice.
-- Callers (G1, G3, G6 functions and adapters) must be rolled back first: the file refuses while another function's
-- body still names zella_record_tenant_mismatch or zella_refuse_tenant_mismatch (IN_USE).
-- Run with sql/rollback/run.sh.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record; n bigint; users text;
begin
  for f in select * from (values
      ('public.zella_tenant_mismatch_clean(jsonb)', '7478bd81da2e8896a3bb33aa1c7007bc'),
      ('public.zella_record_tenant_mismatch(jsonb)', '671cb4f5fd591199e643af3e71a9ff57'),
      ('public.zella_refuse_tenant_mismatch(jsonb)', '22cd6366ebbc608ec80aaddfc176e306'),
      ('public.zella_tenant_mismatches_append_only()', '752943699c4cccad80d6af8dbba03891')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % is not the version this migration installed', f.sig;
    end if;
  end loop;
  select string_agg(p.oid::regprocedure::text, ', ') into users from pg_proc p
   where p.pronamespace = 'public'::regnamespace
     and p.proname not in ('zella_tenant_mismatch_clean', 'zella_record_tenant_mismatch', 'zella_refuse_tenant_mismatch', 'zella_tenant_mismatches_append_only')
     and p.prosrc ~ 'zella_(record|refuse)_tenant_mismatch';
  if users is not null then
    raise exception 'IN_USE: roll back the functions that call the mismatch log first: %', users;
  end if;
  if to_regclass('public.tenant_mismatches') is not null then
    -- the table must be exactly this migration's: columns (name, type, not null, default, as the apply guard checks),
    -- its append only trigger (enabled) and row security; a changed or different table is never dropped
    if (select string_agg(column_name || ':' || data_type || ':' || is_nullable || ':' || coalesce(column_default, '-'), ',' order by ordinal_position)
          from information_schema.columns where table_schema = 'public' and table_name = 'tenant_mismatches')
         is distinct from 'id:uuid:NO:gen_random_uuid(),occurred_at:timestamp with time zone:NO:now(),scope:text:NO:-,trusted_business_id:uuid:YES:-,other_business_id:uuid:YES:-,actor_kind:text:NO:-,function_name:text:NO:-,reason:text:NO:-,ids:jsonb:NO:''{}''::jsonb,alert_id:uuid:YES:-'
       or not exists (select 1 from pg_trigger t where t.tgrelid = 'public.tenant_mismatches'::regclass and t.tgname = 'zella_tenant_mismatches_append_only'
                        and t.tgenabled = 'O' and t.tgfoid = to_regprocedure('public.zella_tenant_mismatches_append_only()'))
       or not (select c.relrowsecurity from pg_class c where c.oid = 'public.tenant_mismatches'::regclass) then
      raise exception 'ROLLBACK_DRIFT: public.tenant_mismatches is not the table this migration created';
    end if;
    -- lock first, then count: a record being written now is waited for and counted, never dropped unseen
    execute 'lock table public.tenant_mismatches in access exclusive mode';
    execute 'select count(*) from public.tenant_mismatches' into n;
    if n > 0 and coalesce(current_setting('zella.discard_tenant_mismatches', true), '') <> 'yes' then
      raise exception 'ROWS_PRESENT: tenant_mismatches holds % security records; export them, then set zella.discard_tenant_mismatches = ''yes''', n;
    end if;
  end if;
end $$;
drop table if exists public.tenant_mismatches;
drop function if exists public.zella_tenant_mismatches_append_only();
drop function if exists public.zella_record_tenant_mismatch(jsonb);
drop function if exists public.zella_refuse_tenant_mismatch(jsonb);
drop function if exists public.zella_tenant_mismatch_clean(jsonb);
commit;
