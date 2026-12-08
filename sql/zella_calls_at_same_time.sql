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
--     The plan is the one in force, read as zella_plan_limits reads it: the version the current billing period started
--     with (zella_billing_period_bounds, zella_billing_plan_at), so a change saved during a paid period applies from
--     the next one; before any period, the latest saved version (zella_billing_plan_current). The setter's Custom check
--     reads the same plan. Extra call lines (the add-on) are not counted: they are not sold until this limit acts
--     (owner decision, 4 Dec 2026).
--   zella_assistant_for_call  reads that function instead of its own expression (exact text replacement, md5 guarded,
--     archived in zella_function_archive). Everything else, the per business lock and the closed message included,
--     is unchanged. It applies whatever the usage switch, as before.
--   zella_admin_set_concurrent_calls(business, limit, reason)  new: a Zella Voice owner (either of the two owners, D-80;
--     before sql/zella_platform_approvers.sql is applied, platform role zella_owner) with two step sign in sets or
--     clears (null) a Custom business's limit, 1 to 100, with a reason. One audit row (billing.concurrent_calls_set,
--     before, after, reason_given: true) in the same transaction; every member of the business reads that row, so the
--     reason text is never in it (TEN-9). NOT_ALLOWED, MFA_REQUIRED, NOT_CUSTOM, REASON_REQUIRED, BAD_INPUT, NOT_FOUND.
--   concurrent_call_limit_reasons  new table: the reason, with its audit row, who set it and the old and new limit.
--     Row security on (not forced, so the functions that run as its owner work), no grant, and no permissive policy
--     (only the restrictive two step sign in policy every table has): no member of any business reads it.
--   zella_admin_concurrent_call_reasons(business, before, limit, before_id)  new: a Zella Voice owner with two step
--     sign in reads a business's reasons, newest first, 20 a page (at most 100); the next page starts after the last
--     row's time and id.
-- DATA: none changed. Read only count of businesses whose limit changes: docs/admin/DEPLOY_ORDER.md.
-- WHO CAN DO WHAT AFTER: callers are counted as before; only Zella Voice owners set a Custom business's limit; members
--   of a business can't read or set it (no grant to them, TEN-6).
-- VERSION GUARD (DB-3): zella_assistant_for_call must be production's version (md5 03ee44c36607ca56782820a30bffee82,
--   sql/zella_call_limits.sql) or this file's; the three new functions must be absent or exactly this file's. Otherwise
--   VERSION_MISMATCH and nothing changes. A concurrent_call_limit_reasons table of another shape, without row security,
--   with forced row security or with any policy but the restrictive zella_mfa_required is refused the same way. An
--   earlier draft's three argument reader (uuid, timestamptz, integer) is refused with OLD_REASONS_SIGNATURE (the
--   rollback removes it). Safe to run twice (DB-2). Works before or after sql/zella_pricing_v11.sql.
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
     or to_regprocedure('public.zella_billing_period_bounds(uuid,timestamptz)') is null or to_regprocedure('public.zella_billing_plan_current(uuid)') is null
     or to_regprocedure('public.zella_mfa_satisfied()') is null or to_regprocedure('public.zella_admin_role()') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  -- an earlier draft of this file had a three argument reader (before the id cursor): it is never left beside the new
  -- one, still granted to signed in users; roll that draft back first (its rollback, or this file's, removes it)
  if to_regprocedure('public.zella_admin_concurrent_call_reasons(uuid,timestamptz,integer)') is not null then
    raise exception 'OLD_REASONS_SIGNATURE: zella_admin_concurrent_call_reasons(uuid,timestamptz,integer) from an earlier draft exists; roll it back first';
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_concurrent_call_limit(uuid)'))) <> '570a103e34e8e3a30c4a11aa3b2de12d' then
    raise exception 'VERSION_MISMATCH: a different zella_concurrent_call_limit already exists';
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_admin_set_concurrent_calls(uuid,integer,text)'))) <> '6aa174e6af1e3ccf58acd7688fb0b7cb' then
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
declare p public.business_plans; bnd jsonb; v_cv text; v_lim bigint; v_own integer; v_platform integer;
begin
  select b.voice_max_concurrent_calls into v_own from public.businesses b where b.id = p_business_id;
  -- the plan in force: the version the current billing period started with (a change saved during a paid period applies
  -- from the next one), before any period the latest saved version, as zella_plan_limits reads it (CodeAnt on #287)
  bnd := public.zella_billing_period_bounds(p_business_id, now());
  p := case when bnd is not null then public.zella_billing_plan_at(p_business_id, (bnd ->> 'from')::timestamptz)
            else public.zella_billing_plan_current(p_business_id) end;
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

-- the reasons Zella Voice owners give for a Custom business's limit (TEN-9): one row per change, beside its audit row.
-- Row security on (not forced, like every table here: the two functions below run as its owner), no grant and no
-- permissive policy (only zella_mfa_required): members never read it; Zella
-- Voice owners read it only through zella_admin_concurrent_call_reasons (TEN-6).
do $$
-- the table's whole definition as this file creates it: columns (type, not null, default), constraints, indexes and
-- triggers, as one md5 (CodeAnt P2 on #287); any other table of that name is refused, never adopted
declare t regclass := to_regclass('public.concurrent_call_limit_reasons'); v_shape text; v_path text := current_setting('search_path');
begin
  if t is not null then
    perform set_config('search_path', 'public', true);   -- the definitions below print names the same way wherever it runs
    select md5(string_agg(x, ',' order by x)) into v_shape from (
      select a.attname || format_type(a.atttypid, a.atttypmod) || a.attnotnull || coalesce(pg_get_expr(d.adbin, d.adrelid), '') x
        from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
       where a.attrelid = t and a.attnum > 0 and not a.attisdropped
      union all select pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = t
      union all select pg_get_indexdef(i.indexrelid) from pg_index i where i.indrelid = t
      union all select g.tgname::text from pg_trigger g where g.tgrelid = t and not g.tgisinternal) s;
    perform set_config('search_path', v_path, true);
    if v_shape is distinct from '940805f2cc2850fd687a9db94086ea77'
       or not (select relrowsecurity and not relforcerowsecurity from pg_class where oid = t)
       or exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'concurrent_call_limit_reasons'
                    and not (policyname = 'zella_mfa_required' and permissive = 'RESTRICTIVE')) then
      raise exception 'VERSION_MISMATCH: a different concurrent_call_limit_reasons already exists';
    end if;
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_admin_concurrent_call_reasons(uuid,timestamptz,integer,uuid)'))) <> '8e80ca890d181d3664d99170c43ad7d8' then
    raise exception 'VERSION_MISMATCH: a different zella_admin_concurrent_call_reasons already exists';
  end if;
end $$;
create table if not exists public.concurrent_call_limit_reasons (
  id uuid not null default gen_random_uuid() primary key,
  business_id uuid not null references public.businesses (id) on delete cascade,
  audit_log_id uuid not null,
  set_by uuid not null,
  old_limit integer,
  new_limit integer,
  reason text not null check (length(reason) between 3 and 500),
  created_at timestamptz not null default now()
);
create index if not exists concurrent_call_limit_reasons_business_idx on public.concurrent_call_limit_reasons (business_id, created_at desc);
alter table public.concurrent_call_limit_reasons enable row level security;
revoke all on table public.concurrent_call_limit_reasons from public, anon, authenticated, service_role;
-- the platform's two step sign in policy, as on every table with row security (sql/zella_mfa_enforcement.sql); it is
-- restrictive, so it lets nobody read: there is no permissive policy
do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'concurrent_call_limit_reasons' and policyname = 'zella_mfa_required') then
    execute 'create policy zella_mfa_required on public.concurrent_call_limit_reasons as restrictive for all to authenticated using (public.zella_mfa_satisfied()) with check (public.zella_mfa_satisfied())';
  end if;
end $$;
comment on table public.concurrent_call_limit_reasons is
  'Reasons Zella Voice owners give for a Custom business''s calls at the same time (TEN-9): read only through zella_admin_concurrent_call_reasons';

create or replace function public.zella_admin_set_concurrent_calls(p_business_id uuid, p_limit integer, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_owner boolean; v_old integer; p public.business_plans; bnd jsonb; v_reason text := btrim(coalesce(p_reason, '')); v_audit uuid;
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
  -- the plan in force: the version the current billing period started with (a change saved during a paid period applies
  -- from the next one), before any period the latest saved version, as zella_plan_limits reads it (CodeAnt on #287)
  bnd := public.zella_billing_period_bounds(p_business_id, now());
  p := case when bnd is not null then public.zella_billing_plan_at(p_business_id, (bnd ->> 'from')::timestamptz)
            else public.zella_billing_plan_current(p_business_id) end;
  if p.tier is distinct from 'custom' then raise exception 'NOT_CUSTOM'; end if;   -- standard plans take the price list's value
  update public.businesses set voice_max_concurrent_calls = p_limit, updated_at = now() where id = p_business_id;
  -- every member of the business reads its audit rows (viewers too): the row says what changed and that a reason was
  -- given; the reason, the Zella Voice owner's own words, is kept beside it where only Zella Voice owners read it (TEN-9)
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business_id, v_uid, 'billing.concurrent_calls_set', 'business', p_business_id,
          jsonb_build_object('limit', v_old), jsonb_build_object('limit', p_limit, 'reason_given', true))
  returning id into v_audit;
  insert into public.concurrent_call_limit_reasons (business_id, audit_log_id, set_by, old_limit, new_limit, reason)
  values (p_business_id, v_audit, v_uid, v_old, p_limit, v_reason);
  return jsonb_build_object('result', 'saved', 'limit', public.zella_concurrent_call_limit(p_business_id));
end $$;
revoke execute on function public.zella_admin_set_concurrent_calls(uuid, integer, text) from public, anon;
grant execute on function public.zella_admin_set_concurrent_calls(uuid, integer, text) to authenticated, service_role;

-- a Zella Voice owner (the same check as setting it) with two step sign in reads a business's reasons, newest first,
-- 20 a page (at most 100). The next page starts after the last row shown: its time and id (p_before, p_before_id), a
-- cursor no two rows share, so rows with the same time are never skipped (SCL-1; CodeAnt on #287). p_before alone
-- (no id) gives the rows strictly before that time.
create or replace function public.zella_admin_concurrent_call_reasons(p_business_id uuid, p_before timestamptz default null, p_limit integer default 20,
  p_before_id uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_owner boolean;
begin
  if v_uid is null then raise exception 'NOT_ALLOWED'; end if;
  if to_regprocedure('public.zella_platform_approver_kind(uuid)') is not null then
    execute 'select public.zella_platform_approver_kind($1) in (''owner'', ''partner'')' into v_owner using v_uid;
  else
    v_owner := public.zella_admin_role() = 'zella_owner';
  end if;
  if not coalesce(v_owner, false) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'at', r.created_at, 'set_by', r.set_by, 'old_limit', r.old_limit,
                                                       'new_limit', r.new_limit, 'reason', r.reason) order by r.created_at desc, r.id desc)
                     from (select * from public.concurrent_call_limit_reasons c
                            where c.business_id = p_business_id
                              and (p_before is null or c.created_at < p_before or (p_before_id is not null and c.created_at = p_before and c.id < p_before_id))
                            order by c.created_at desc, c.id desc limit greatest(1, least(coalesce(p_limit, 20), 100))) r), '[]'::jsonb);
end $$;
revoke execute on function public.zella_admin_concurrent_call_reasons(uuid, timestamptz, integer, uuid) from public, anon;
grant execute on function public.zella_admin_concurrent_call_reasons(uuid, timestamptz, integer, uuid) to authenticated, service_role;
commit;
