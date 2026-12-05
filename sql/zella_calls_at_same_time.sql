-- Zella Voice: calls at the same time come from the business's plan (owner decision PL3, 5 Dec 2026, D-105; BIL-8,
-- ARC-6, ARC-7, DB-3, DB-13, TEN-6, SEC-17, SEC-18).
-- WHY: docs/admin/PLAN_LIMITS_AUDIT.md (PR #280) section 4 row 1. zella_assistant_for_call (sql/zella_call_limits.sql)
-- took businesses.voice_max_concurrent_calls, else the platform setting voice_max_concurrent_calls (10), for every
-- business: a Core business got 10 instead of 2, and nothing could set a Custom business's own number.
-- WHAT CHANGES:
--   zella_concurrent_call_limit(business)  new, server only: the limit in force now.
--     core, nova, apex: the price list's concurrent_calls (pricing_plan_limits: 2, 5, 10 in v11), for the business's
--       own price list version when its plan records one, else the current version. A per business value is ignored.
--     custom: businesses.voice_max_concurrent_calls when a Zella Voice owner set it, else the price list's Custom value
--       (20 in v11).
--     any other tier (production's base and pro today), no plan, or a price list that isn't installed: today's rule,
--       unchanged: businesses.voice_max_concurrent_calls, else the platform setting, else 10.
--     The plan is the one in force now (zella_billing_plan_at). Extra call lines (the add-on) are not counted: they are
--     not sold until this limit acts (owner decision, 4 Dec 2026).
--   zella_assistant_for_call  reads that function instead of its own expression (exact text replacement, md5 guarded,
--     archived in zella_function_archive). Everything else, the per business lock and the closed message included,
--     is unchanged. It applies whatever the usage switch, as before.
--   zella_admin_set_concurrent_calls(business, limit, reason)  new: a Zella Voice owner (either of the two owners, D-80;
--     before sql/zella_platform_approvers.sql is applied, platform role zella_owner) with two step sign in sets or
--     clears (null) a Custom business's limit, 1 to 100, with a reason. One audit row (billing.concurrent_calls_set,
--     before, after, reason) in the same transaction. NOT_ALLOWED, MFA_REQUIRED, NOT_CUSTOM, REASON_REQUIRED,
--     BAD_INPUT, NOT_FOUND.
-- DATA: none changed. Read only count of businesses whose limit changes: docs/admin/DEPLOY_ORDER.md.
-- WHO CAN DO WHAT AFTER: callers are counted as before; only Zella Voice owners set a Custom business's limit; members
--   of a business can't read or set it (no grant to them, TEN-6).
-- VERSION GUARD (DB-3): zella_assistant_for_call must be production's version (md5 03ee44c36607ca56782820a30bffee82,
--   sql/zella_call_limits.sql) or this file's; the two new functions must be absent or exactly this file's. Otherwise
--   VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2). Works before or after sql/zella_pricing_v11.sql.
-- VERIFY: select md5(pg_get_functiondef('public.zella_assistant_for_call(text,text,text)'::regprocedure)); expected
--   c53f11fc73208b85bde7d9bc35ae0b87.
-- TESTS: tests/calls_at_same_time/run.sh. ROLLBACK: sql/rollback/zella_calls_at_same_time_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4): from then on a Core business's third call at
-- the same time hears the closed message (or is forwarded when the minutes check would forward it).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare d text; n text;
  sig constant text := 'public.zella_assistant_for_call(text,text,text)';
  old_text constant text := $o$  select coalesce(b.voice_max_concurrent_calls,
           case when (public.zella_setting('voice_max_concurrent_calls', '10'::jsonb) #>> '{}') ~ '^[0-9]{1,3}$'
                then greatest(1, (public.zella_setting('voice_max_concurrent_calls', '10'::jsonb) #>> '{}')::integer) else 10 end)
    into v_cap from businesses b where b.id = v_biz;$o$;
  new_text constant text := $n$  v_cap := public.zella_concurrent_call_limit(v_biz);   /* zella_calls_at_same_time: from the plan (D-105) */$n$;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_billing_plan_at(uuid,timestamptz)') is null
     or to_regprocedure('public.zella_mfa_satisfied()') is null or to_regprocedure('public.zella_admin_role()') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_concurrent_call_limit(uuid)'))) <> '51018a3fbfd66026dd8d16ba0bd304d0' then
    raise exception 'VERSION_MISMATCH: a different zella_concurrent_call_limit already exists';
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_admin_set_concurrent_calls(uuid,integer,text)'))) <> '0aaa2581ccc48bc74d7db8d97907a9bb' then
    raise exception 'VERSION_MISMATCH: a different zella_admin_set_concurrent_calls already exists';
  end if;
  d := pg_get_functiondef(sig::regprocedure);
  if md5(d) <> 'c53f11fc73208b85bde7d9bc35ae0b87' then
    n := replace(d, old_text, new_text);
    if md5(d) <> '03ee44c36607ca56782820a30bffee82' or md5(n) <> 'c53f11fc73208b85bde7d9bc35ae0b87' then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', sig;
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_calls_at_same_time', sig, d, md5(d)) on conflict (migration, signature) do nothing;
    execute n;   -- it calls zella_concurrent_call_limit, created next in this transaction
  end if;
end $$;

create or replace function public.zella_concurrent_call_limit(p_business_id uuid) returns integer
language plpgsql stable security definer set search_path = public as $$
declare p public.business_plans; v_cv text; v_lim bigint; v_own integer; v_platform integer;
begin
  select b.voice_max_concurrent_calls into v_own from public.businesses b where b.id = p_business_id;
  p := public.zella_billing_plan_at(p_business_id, now());
  if p.tier in ('core', 'nova', 'apex', 'custom') and to_regclass('public.pricing_plan_limits') is not null then
    if p.tier = 'custom' and v_own is not null then return v_own; end if;   -- set by a Zella Voice owner
    -- the plan's own price list version when it records one (a later file adds the column), else the current one
    v_cv := coalesce(to_jsonb(p) ->> 'catalog_version', (select c.version from public.pricing_catalog_versions c where c.is_current));
    select l.value into v_lim from public.pricing_plan_limits l
     where l.catalog_version = v_cv and l.plan_code = 'plan_' || p.tier and l.limit_key = 'concurrent_calls' and not l.unlimited;
    if v_lim is not null then return greatest(1, least(v_lim, 100))::integer; end if;
  end if;
  -- today's rule for every other tier (base and pro), no plan, or no price list value
  v_platform := case when (public.zella_setting('voice_max_concurrent_calls', '10'::jsonb) #>> '{}') ~ '^[0-9]{1,3}$'
                     then greatest(1, (public.zella_setting('voice_max_concurrent_calls', '10'::jsonb) #>> '{}')::integer) else 10 end;
  return coalesce(v_own, v_platform);
end $$;
comment on function public.zella_concurrent_call_limit(uuid) is
  'Calls the AI receptionist answers at the same time for a business: from its plan (owner decision PL3, D-105)';
revoke execute on function public.zella_concurrent_call_limit(uuid) from public, anon, authenticated;
grant execute on function public.zella_concurrent_call_limit(uuid) to service_role;

create or replace function public.zella_admin_set_concurrent_calls(p_business_id uuid, p_limit integer, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_owner boolean; v_old integer; p public.business_plans; v_reason text := btrim(coalesce(p_reason, ''));
begin
  if v_uid is null then raise exception 'NOT_ALLOWED'; end if;
  -- either of the two Zella Voice owners (D-80) once sql/zella_platform_approvers.sql is applied, else role zella_owner
  if to_regprocedure('public.zella_platform_approver_kind(uuid)') is not null then
    execute 'select public.zella_platform_approver_kind($1) in (''owner'', ''partner'')' into v_owner using v_uid;
  else
    v_owner := public.zella_admin_role() = 'zella_owner';
  end if;
  if not coalesce(v_owner, false) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_limit is not null and (p_limit < 1 or p_limit > 100) then raise exception 'BAD_INPUT' using detail = 'limit'; end if;
  if length(v_reason) < 3 or length(v_reason) > 500 then raise exception 'REASON_REQUIRED'; end if;
  select b.voice_max_concurrent_calls into v_old from public.businesses b where b.id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  p := public.zella_billing_plan_at(p_business_id, now());
  if p.tier is distinct from 'custom' then raise exception 'NOT_CUSTOM'; end if;   -- standard plans take the price list's value
  update public.businesses set voice_max_concurrent_calls = p_limit, updated_at = now() where id = p_business_id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business_id, v_uid, 'billing.concurrent_calls_set', 'business', p_business_id,
          jsonb_build_object('limit', v_old), jsonb_build_object('limit', p_limit, 'reason', v_reason));
  return jsonb_build_object('result', 'saved', 'limit', public.zella_concurrent_call_limit(p_business_id));
end $$;
revoke execute on function public.zella_admin_set_concurrent_calls(uuid, integer, text) from public, anon;
grant execute on function public.zella_admin_set_concurrent_calls(uuid, integer, text) to authenticated, service_role;
commit;
