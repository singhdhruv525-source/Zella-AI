-- Rollback of sql/zella_tenant_mismatch_log.sql: removes the table, its trigger and policy, and the four functions it
-- added. Nothing else existed before, so this restores the previous state exactly. The tenant_mismatch alerts already
-- raised stay in platform_alerts (alert history is kept).
-- Security records are never thrown away silently: while tenant_mismatches holds any row this stops (ROWS_PRESENT).
-- It locks the table before counting, so a record written while it runs is counted too; it waits at most 5 seconds for
-- that lock, then stops (LOCK_BUSY).
-- To discard them anyway, the owner first exports them, then runs this with
--   set zella.discard_tenant_mismatches = 'yes';   (in the same session, before this file)
-- Refuses on drift (ROLLBACK_DRIFT): an object that is not this file's version is never dropped (a function: its
-- definition and who may execute it), the table included
-- (its columns with types, not null and defaults, constraints, indexes, policies, grants, its append only trigger and
-- its row security). Safe to run twice.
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
      -- each function's definition and who may execute it (an added grant changes who may call a definer, SEC-6)
      ('public.zella_tenant_mismatch_clean(jsonb)', '4cc72ceeafd01a7478399f20ae7a7122', 'anon:false,authenticated:false,public:false,service_role:true'),
      ('public.zella_record_tenant_mismatch(jsonb)', '671cb4f5fd591199e643af3e71a9ff57', 'anon:false,authenticated:false,public:false,service_role:true'),
      ('public.zella_refuse_tenant_mismatch(jsonb)', '9ab084906168b11eabba64577148c18a', 'anon:false,authenticated:false,public:false,service_role:true'),
      ('public.zella_tenant_mismatches_append_only()', '752943699c4cccad80d6af8dbba03891', 'anon:false,authenticated:false,public:false,service_role:false')) v(sig, want, grants) loop
    if to_regprocedure(f.sig) is not null and (md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want
        or (select string_agg(r || ':' || has_function_privilege(r, to_regprocedure(f.sig), 'execute'), ',' order by r)
              from unnest(array['anon', 'authenticated', 'public', 'service_role']) r) <> f.grants) then
      raise exception 'ROLLBACK_DRIFT: % is not the version this migration installed (definition or grants)', f.sig;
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
    -- lock first, then check and count: nothing can change or add to the table between the checks and the drop;
    -- waiting at most 5 seconds: a writer holding the table longer stops this with LOCK_BUSY, nothing changed
    perform set_config('lock_timeout', '5s', true);
    begin
      execute 'lock table public.tenant_mismatches in access exclusive mode';
    exception when lock_not_available then
      raise exception 'LOCK_BUSY: tenant_mismatches is in use; run this again when no refusal is being recorded';
    end;
    -- the table must be exactly this migration's: columns (name, type, not null, default), constraints, indexes,
    -- policies, grants, the append only trigger and row security (the apply guard's fingerprint); a changed or different
    -- table is never dropped
    if (select md5(concat_ws('|',
                (select string_agg(column_name || ':' || data_type || ':' || is_nullable || ':' || coalesce(column_default, '-'), ',' order by ordinal_position)
                   from information_schema.columns where table_schema = 'public' and table_name = 'tenant_mismatches'),
                (select string_agg(conname || ':' || pg_get_constraintdef(oid), ',' order by conname) from pg_constraint where conrelid = to_regclass('public.tenant_mismatches')),
                (select string_agg(pg_get_indexdef(indexrelid), ',' order by pg_get_indexdef(indexrelid)) from pg_index where indrelid = to_regclass('public.tenant_mismatches')),
                (select string_agg(policyname || ':' || permissive || ':' || array_to_string(roles, ' ') || ':' || cmd || ':' || coalesce(qual, '') || ':' || coalesce(with_check, ''), ',' order by policyname)
                   from pg_policies where schemaname = 'public' and tablename = 'tenant_mismatches'),
                (select string_agg(r || ':' || x || ':' || has_table_privilege(r, to_regclass('public.tenant_mismatches')::oid, x), ',' order by r, x)
                   from unnest(array['anon', 'authenticated', 'service_role']) r, unnest(array['select', 'insert', 'update', 'delete', 'truncate', 'references', 'trigger']) x),
                (select string_agg(tgname || ':' || tgenabled::text || ':' || tgtype::text || ':' || tgfoid::regprocedure::text, ',' order by tgname)
                   from pg_trigger where tgrelid = to_regclass('public.tenant_mismatches') and not tgisinternal),
                (select relrowsecurity::text || relforcerowsecurity::text from pg_class where oid = to_regclass('public.tenant_mismatches'))))) is distinct from '8a35c7e22aa9aaa637e18ea94aed59cb' then
      raise exception 'ROLLBACK_DRIFT: public.tenant_mismatches is not the table this migration created';
    end if;
    -- counted under the lock: a record written while this ran was waited for and is counted, never dropped unseen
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
