-- Zella Voice: the 7 day delivery summary on the admin AI agents page counts every outcome a call can get (CodeAnt
-- round 3 on #679). zella_admin_agent_deliveries_summary (sql/zella_agent_delivery_admin.sql, applied) counts served,
-- not_ready, unknown_number and forwarded_usage only, so calls recorded as closed_usage and over_call_limit
-- (sql/zella_call_limits.sql) and forwarded_payment and closed_payment (sql/zella_payment_stop_calls.sql, #679) were in
-- no total. This file gives it four more columns, at the end so every existing column keeps its place:
-- closed_usage_7d, over_call_limit_7d, forwarded_payment_7d, closed_payment_7d. Nothing else in it changes.
-- A new column changes the function's result type, which CREATE OR REPLACE can't, so it is dropped and made again in
-- one transaction, and its grants are put back exactly as they were (every grantee, privilege and grant option, read
-- before the drop) and checked; the earlier definition and the grants are kept (zella_function_archive and
-- zella_migration_values, migration 'zella_delivery_summary_outcomes') for the rollback.
-- It only counts outcomes, so it does not need #679's outcome check; it is ordered after zella_payment_stop_calls.
-- Version guard (DB-3, DB-7): the function must be the applied file's (md5 39670a0a9cf1cc2c70d8002f30bd5e98) or this
-- file's (with its archive rows exactly the paired ones: a re-run changes nothing); otherwise VERSION_MISMATCH and
-- nothing changes. Read committed only, under the zella_schema_change lock. Safe to run twice (DB-2).
-- Who can do what after it: unchanged (the same grants; businesses.view admins and server code, checked inside).
-- Verify: tests/delivery_summary_outcomes/run.sh;
--   select md5(pg_get_functiondef('public.zella_admin_agent_deliveries_summary(uuid[])'::regprocedure));
-- Rollback: sql/rollback/zella_delivery_summary_outcomes_rollback.sql (the archived definition and grants, exactly).
-- Needs the owner's approval before it is applied to production (NN-4). The edge (owner-provision-business) reads the
-- new columns when they are there and works without them.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  sig constant text := 'public.zella_admin_agent_deliveries_summary(uuid[])';
  old_md5 constant text := '39670a0a9cf1cc2c70d8002f30bd5e98';
  new_md5 constant text := 'ad61819d3985ebf03d1bac3df36ea7a8';
  f regprocedure; d text; a record; v_acl jsonb;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.zella_migration_values') is null then
    raise exception 'VERSION_MISMATCH: zella_function_archive or zella_migration_values is missing';
  end if;
  f := to_regprocedure(sig);
  if f is null then raise exception 'VERSION_MISMATCH: % is missing (apply sql/zella_agent_delivery_admin.sql first)', sig; end if;
  d := pg_get_functiondef(f);
  select definition, definition_md5 into a from public.zella_function_archive where migration = 'zella_delivery_summary_outcomes' and signature = sig;
  if md5(d) = new_md5 then
    -- already this file's: only while the archived original and its grants are there and exact
    if not found or a.definition_md5 is distinct from old_md5 or md5(a.definition) is distinct from old_md5
       or not exists (select 1 from public.zella_migration_values where migration = 'zella_delivery_summary_outcomes' and key = 'acl') then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original or grants are missing or not %', sig, old_md5;
    end if;
    perform set_config('zella.delivery_summary_outcomes', 'done', true);
    return;
  end if;
  if md5(d) <> old_md5 then raise exception 'VERSION_MISMATCH: % is not the version this file was written for (md5 %)', sig, md5(d); end if;
  if found or exists (select 1 from public.zella_migration_values where migration = 'zella_delivery_summary_outcomes') then
    raise exception 'VERSION_MISMATCH: an archived copy from this file is already there, but % is not this file''s version', sig;
  end if;
  -- the grants as they are, every entry (the owner's too): put back exactly after the function is made again
  select coalesce(jsonb_agg(jsonb_build_object('grantee', x.grantee::regrole::text, 'grantee_oid', x.grantee, 'privilege', x.privilege_type,
                                               'grantable', x.is_grantable) order by x.grantee, x.privilege_type), '[]')
    into v_acl from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x where p.oid = f;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_delivery_summary_outcomes', sig, d, md5(d));
  insert into public.zella_migration_values (migration, key, value) values ('zella_delivery_summary_outcomes', 'acl', v_acl);
  perform set_config('zella.delivery_summary_outcomes', 'replace', true);
end $$;

-- the replacement, only when the block above said so (a re-run with this file's version in place skips it)
do $$
begin
  if current_setting('zella.delivery_summary_outcomes', true) = 'replace' then
    drop function public.zella_admin_agent_deliveries_summary(uuid[]);
  end if;
end $$;

do $replace$
begin
  if current_setting('zella.delivery_summary_outcomes', true) = 'replace' then
    execute $create$
CREATE FUNCTION public.zella_admin_agent_deliveries_summary(p_business_ids uuid[])
 RETURNS TABLE(business_id uuid, last_outcome text, last_at timestamp with time zone, served_7d integer,
   not_ready_7d integer, unknown_number_7d integer, forwarded_usage_7d integer, last_problems jsonb,
   last_problem_at timestamp with time zone, served_version integer, published_version integer,
   published_sync_status text, published_sync_error text, closed_usage_7d integer, over_call_limit_7d integer,
   forwarded_payment_7d integer, closed_payment_7d integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if coalesce(auth.role(), '') <> 'service_role' and not public.zella_admin_can('businesses.view') then
    raise exception 'NOT_ALLOWED' using errcode = '42501';
  end if;
  if p_business_ids is null then raise exception 'BUSINESS_IDS_REQUIRED' using errcode = '22023'; end if;
  if cardinality(p_business_ids) > 1000 then raise exception 'TOO_MANY_BUSINESSES' using errcode = '22023'; end if;
  return query
  select b.id,
         last_d.outcome, last_d.created_at,
         coalesce(w.served, 0)::int, coalesce(w.not_ready, 0)::int, coalesce(w.unknown_number, 0)::int, coalesce(w.forwarded_usage, 0)::int,
         prob.problems, prob.created_at,
         (select v.version from public.assistant_deliveries d join public.agent_config_versions v on v.id = d.version_id
           where d.business_id = b.id and d.outcome = 'served' order by d.created_at desc, d.id desc limit 1),
         pub.version, pub.sync_status, pub.sync_error,
         coalesce(w.closed_usage, 0)::int, coalesce(w.over_call_limit, 0)::int, coalesce(w.forwarded_payment, 0)::int, coalesce(w.closed_payment, 0)::int
    from public.businesses b
    left join lateral (select d.outcome, d.created_at from public.assistant_deliveries d
                        where d.business_id = b.id order by d.created_at desc, d.id desc limit 1) last_d on true
    left join lateral (select count(*) filter (where d.outcome = 'served') served,
                              count(*) filter (where d.outcome = 'not_ready') not_ready,
                              count(*) filter (where d.outcome = 'unknown_number') unknown_number,
                              count(*) filter (where d.outcome = 'forwarded_usage') forwarded_usage,
                              count(*) filter (where d.outcome = 'closed_usage') closed_usage,
                              count(*) filter (where d.outcome = 'over_call_limit') over_call_limit,
                              count(*) filter (where d.outcome = 'forwarded_payment') forwarded_payment,
                              count(*) filter (where d.outcome = 'closed_payment') closed_payment
                         from public.assistant_deliveries d
                        where d.business_id = b.id and d.created_at > now() - interval '7 days') w on true
    left join lateral (select d.problems, d.created_at from public.assistant_deliveries d
                        where d.business_id = b.id and d.outcome = 'not_ready' order by d.created_at desc, d.id desc limit 1) prob on true
    left join lateral (select v.version, v.sync_status, v.sync_error from public.agent_config_versions v
                        where v.business_id = b.id and v.status = 'published' order by v.published_at desc nulls last, v.version desc limit 1) pub on true
   where b.id = any (p_business_ids);
end $function$;
$create$;
  end if;
end $replace$;

-- the grants exactly as recorded, then checked; and the result is this file's version
do $$
declare
  sig constant text := 'public.zella_admin_agent_deliveries_summary(uuid[])';
  new_md5 constant text := 'ad61819d3985ebf03d1bac3df36ea7a8';
  f regprocedure := to_regprocedure(sig); e jsonb; want jsonb; got jsonb;
begin
  if current_setting('zella.delivery_summary_outcomes', true) = 'replace' then
    select value into want from public.zella_migration_values where migration = 'zella_delivery_summary_outcomes' and key = 'acl';
    -- whatever the new function was given (PUBLIC by default, and any default privileges) goes first
    for e in select jsonb_build_object('oid', x.grantee) from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x
              where p.oid = f and x.grantee <> p.proowner loop
      execute format('revoke all on function %s from %s', f, case when (e ->> 'oid')::oid = 0 then 'public' else quote_ident((e ->> 'oid')::oid::regrole::text) end);
    end loop;
    for e in select * from jsonb_array_elements(want) loop
      if (e ->> 'grantee_oid')::oid = (select proowner from pg_proc where oid = f) then continue; end if;
      execute format('grant %s on function %s to %s%s', e ->> 'privilege', f,
                     case when (e ->> 'grantee_oid')::oid = 0 then 'public' else quote_ident(e ->> 'grantee') end,
                     case when (e ->> 'grantable')::boolean then ' with grant option' else '' end);
    end loop;
    select coalesce(jsonb_agg(jsonb_build_object('grantee', x.grantee::regrole::text, 'grantee_oid', x.grantee, 'privilege', x.privilege_type,
                                                 'grantable', x.is_grantable) order by x.grantee, x.privilege_type), '[]')
      into got from pg_proc p, aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x where p.oid = f;
    if got is distinct from want then
      raise exception 'VERSION_MISMATCH: the grants on % did not come back as they were (% instead of %); nothing was changed', sig, got, want;
    end if;
  end if;
  if md5(pg_get_functiondef(f)) <> new_md5 then
    raise exception 'PATCH_FAILED: % (md5 % after the change, not %)', sig, md5(pg_get_functiondef(f)), new_md5;
  end if;
end $$;
commit;
