-- Zella Voice: the industry launch gate in the database (ADMIN_GAPS #8, gaps-A S-1, gaps-B I-3; BIZ-8, BIZ-10, owner
-- decisions I4, I5, L6).
-- Before: any active industry could be chosen when a business was created or its industry changed
-- (zella_create_business_draft and zella_change_business_industry check is_active only), so a healthcare business
-- could be created today.
-- Now:
--   industries.launch_state  not_launched (default) | pilot | launched, and industries.regulated (BIZ-8). The same
--                            names, types, default and check as claude/admin-industries-page's
--                            sql/zella_admin_industries.sql, created here only when absent, so the two files can be
--                            applied in either order (that file's "add column if not exists" then skips them; its key
--                            backfill sets regulated by preset key, which only adds to the slugs set here). When this
--                            file adds regulated, it sets it for the BIZ-8 industries by slug (I4): healthcare, dental,
--                            legal, financial-services, insurance, childcare. Owner decision L7: every other industry is
--                            launched when this file is applied (see below); later changes go through
--                            zella_admin_industry_status_set in that file.
--   businesses.industry_pilot  false by default; true marks a business chosen for an industry's pilot. Set at creation
--                            (zella_create_business_draft fields industry_pilot and industry_pilot_reason, 10 to 500
--                            characters, PILOT_REASON_REQUIRED otherwise; only for a signed in Zella Voice admin with
--                            platform.configure and two step sign in, NOT_ALLOWED or MFA_REQUIRED otherwise, so the
--                            service role alone can't set it) or later by zella_admin_business_pilot_set.
--                            Either way it is audited (business.industry_pilot_set, with the reason). Members of the
--                            business can read it (the table's select grant) and can't write it (no update grant).
--   trigger zella_business_industry_gate_trg (before insert, and before update of industry_id when it changes) refuses
--                            INDUSTRY_NOT_LAUNCHED unless the industry is launched, or in pilot and the business has
--                            industry_pilot. It covers every path: the two draft functions, zella_change_business_industry,
--                            create_business and any service role write from an edge function. Healthcare and dental stay
--                            closed because they stay not_launched (L6); nothing here names an industry (BIZ-10).
--   zella_admin_business_pilot_set(p_business_id, p_pilot, p_reason)   platform.configure and two step sign in.
-- Existing businesses are untouched (DB-5): a business already in a not launched industry keeps working; only choosing
-- or changing an industry is gated.
-- Merge order: either order with claude/admin-industries-page. Applying it launches every industry except the six
-- regulated ones (L7), so creating businesses keeps working for them. Once this file joins sql/MANIFEST, test fixtures that create businesses need launched industries.
-- One function changed by exact text replacement of production's version (md5 checked first, archived for the
-- rollback). Safe to run twice: a rerun launches nothing (L7 launches on the first application only). Needs the owner's approval before it is applied to production (NN-4).
-- Verify: select slug, launch_state, regulated from public.industries order by slug; creating a business in a not
-- launched industry answers INDUSTRY_NOT_LAUNCHED.
-- Rollback: sql/rollback/zella_industry_launch_gate_rollback.sql. Tests: tests/industry_launch_gate/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
begin
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: zella_admin_require, zella_mfa_satisfied or zella_function_archive is missing';
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries'
              and ((column_name = 'launch_state' and data_type <> 'text') or (column_name = 'regulated' and data_type <> 'boolean'))) then
    raise exception 'VERSION_MISMATCH: industries.launch_state or regulated exists with another type';
  end if;
  if to_regprocedure('public.zella_admin_business_pilot_set(uuid,boolean,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_admin_business_pilot_set(uuid,boolean,text)'))) <> 'a15fc0b87929f602a13c342522bf6707' then
    raise exception 'VERSION_MISMATCH: a different zella_admin_business_pilot_set already exists';
  end if;
end $$;

-- ---- expand: launch state and regulated (same as wt-ind's), the business's pilot flag
do $$
declare v_new_state boolean := not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'launch_state');
        v_new_reg boolean := not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'regulated');
begin
  alter table public.industries add column if not exists launch_state text not null default 'not_launched';
  alter table public.industries add column if not exists regulated boolean not null default false;
  if not exists (select 1 from pg_constraint where conname = 'industries_launch_state_check' and conrelid = 'public.industries'::regclass) then
    alter table public.industries add constraint industries_launch_state_check check (launch_state in ('not_launched','pilot','launched'));
  end if;
  -- marks for the rollback: only a column this file added may be removed by it
  if v_new_state then comment on column public.industries.launch_state is 'zella_industry_launch_gate'; end if;
  if v_new_reg then
    comment on column public.industries.regulated is 'zella_industry_launch_gate';
    update public.industries set regulated = true
     where slug in ('healthcare','dental','legal','financial-services','insurance','childcare');   -- owner decision I4 (BIZ-8)
  end if;
end $$;
do $$
begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'businesses' and column_name = 'industry_pilot') then
    alter table public.businesses add column industry_pilot boolean not null default false;
    comment on column public.businesses.industry_pilot is 'zella_industry_launch_gate';   -- the rollback's mark, as above
  end if;
end $$;

-- ---- owner decision L7 (2 Dec 2026): launch every industry except the regulated ones, once, by stable key
-- (industries.key when claude/admin-industries-page set it, else the slug in the same form). Healthcare and dental stay
-- not launched until HIPAA is solved; legal, financial services, insurance and childcare until legal review. A launch
-- state someone already chose is never overwritten: only industries still not_launched with no
-- industry.status_changed audit row of a person's are launched. Each launch is audited with the migration's name, so
-- the rollback undoes exactly these and nothing else.
-- Reruns: the launch happens on the first application only (the gate trigger isn't installed yet). A rerun launches
-- nothing, so an industry added after the first run is never launched implicitly; it waits for a person's decision in
-- zella_admin_industry_status_set. After the rollback (which undoes these launches) a fresh application is a first run again.
do $$
declare r record; v_regulated constant text[] := array['healthcare','dental','legal','financial_services','insurance','childcare'];
begin
  if exists (select 1 from pg_trigger where tgname = 'zella_business_industry_gate_trg' and tgrelid = 'public.businesses'::regclass) then
    return;   -- already applied: the reviewed set was launched on the first run
  end if;
  for r in select i.id from public.industries i
            where i.launch_state = 'not_launched' and not i.regulated
              and coalesce(nullif(to_jsonb(i) ->> 'key', ''), replace(i.slug, '-', '_')) <> all (v_regulated)
              and not exists (select 1 from public.audit_logs a where a.action = 'industry.status_changed' and a.entity_id = i.id
                                and coalesce(a.new_data ->> 'migration', '') not in ('zella_industry_launch_gate', 'zella_industry_launch_gate_rollback'))
            order by i.slug for update loop
    update public.industries set launch_state = 'launched' where id = r.id;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (null, null, 'industry.status_changed', 'industry', r.id, jsonb_build_object('launch_state', 'not_launched'),
            jsonb_build_object('launch_state', 'launched', 'reason', 'Owner decision L7: every industry except the regulated ones is launched with the launch gate',
                               'migration', 'zella_industry_launch_gate'));
  end loop;
end $$;

-- ---- the gate
create or replace function public.zella_business_industry_gate() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_state text;
begin
  if new.industry_id is null then return new; end if;
  if tg_op = 'UPDATE' and new.industry_id is not distinct from old.industry_id then return new; end if;
  select i.launch_state into v_state from public.industries i where i.id = new.industry_id;
  if v_state = 'launched' or (v_state = 'pilot' and new.industry_pilot) then return new; end if;
  raise exception 'INDUSTRY_NOT_LAUNCHED';
end $$;
revoke all on function public.zella_business_industry_gate() from public, anon, authenticated;
drop trigger if exists zella_business_industry_gate_trg on public.businesses;
create trigger zella_business_industry_gate_trg before insert or update of industry_id on public.businesses
  for each row execute function public.zella_business_industry_gate();

-- ---- the pilot flag on an existing business
create or replace function public.zella_admin_business_pilot_set(p_business_id uuid, p_pilot boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_reason text := nullif(btrim(coalesce(p_reason, '')), ''); b public.businesses;
begin
  v_actor := public.zella_admin_require('platform.configure');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_business_id is null or p_pilot is null then raise exception 'INVALID_INPUT'; end if;
  if v_reason is null or length(v_reason) not between 10 and 500 then raise exception 'REASON_REQUIRED'; end if;
  select * into b from public.businesses where id = p_business_id for update;
  if b.id is null then raise exception 'NOT_FOUND'; end if;
  if b.industry_pilot = p_pilot then raise exception 'NO_CHANGE'; end if;
  update public.businesses set industry_pilot = p_pilot, updated_at = now() where id = b.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (b.id, v_actor, 'business.industry_pilot_set', 'business', b.id, jsonb_build_object('industry_pilot', b.industry_pilot),
          jsonb_build_object('industry_pilot', p_pilot, 'industry_id', b.industry_id, 'reason', v_reason));
  return jsonb_build_object('business_id', b.id, 'industry_pilot', p_pilot, 'before', b.industry_pilot);
end $$;
revoke all on function public.zella_admin_business_pilot_set(uuid, boolean, text) from public, anon;
grant execute on function public.zella_admin_business_pilot_set(uuid, boolean, text) to authenticated;

-- ---- zella_create_business_draft: the pilot flag at creation, with its reason and audit row
do $$
declare s text; d text; r jsonb;
  known constant jsonb := '{
    "public.zella_create_business_draft(jsonb)": ["83a944fdfe10d614387fafbaaaf395cb", "4b9c955a0ff429bd6eeb9faf11dfcd07",
      ["    raise exception ''INDUSTRY_NOT_FOUND'';\n  end if;\n",
       "    raise exception ''INDUSTRY_NOT_FOUND'';\n  end if;\n  -- zella_industry_launch_gate: a pilot business is marked on purpose, with a reason (BIZ-8); the gate itself is\n  -- the trigger zella_business_industry_gate_trg on businesses. Only a Zella Voice admin with platform.configure and\n  -- two step sign in may set it, as in zella_admin_business_pilot_set\n  if coalesce((p_fields->>''industry_pilot'')::boolean, false) then\n    perform public.zella_admin_require(''platform.configure'');\n    if not public.zella_mfa_satisfied() then raise exception ''MFA_REQUIRED''; end if;\n    if length(btrim(coalesce(p_fields->>''industry_pilot_reason'', ''''))) not between 10 and 500 then\n      raise exception ''PILOT_REASON_REQUIRED'';\n    end if;\n  end if;\n"],
      ["    timezone, onboarding_status, is_active\n  )",
       "    timezone, onboarding_status, is_active, industry_pilot\n  )"],
      ["    false            -- workspace stays inactive until setup is finished\n  )",
       "    false,           -- workspace stays inactive until setup is finished\n    coalesce((p_fields->>''industry_pilot'')::boolean, false)\n  )"],
      ["  returning id into v_business_id;\n",
       "  returning id into v_business_id;\n  if coalesce((p_fields->>''industry_pilot'')::boolean, false) then\n    insert into audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)\n    values (v_business_id, auth.uid(), ''business.industry_pilot_set'', ''business'', v_business_id, jsonb_build_object(''industry_pilot'', false),\n            jsonb_build_object(''industry_pilot'', true, ''industry_id'', v_industry, ''reason'', btrim(p_fields->>''industry_pilot_reason'')));\n  end if;\n"]]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 1 then continue; end if;   -- already this file's version
    if md5(d) <> known -> s ->> 0 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s; end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_industry_launch_gate', s, d, md5(d)) on conflict (migration, signature) do nothing;
    for r in select value from jsonb_array_elements(known -> s) with ordinality x(value, n) where n > 2 loop
      if position(r ->> 0 in d) = 0 then raise exception 'VERSION_MISMATCH: % lacks the text this file changes', s; end if;
      d := replace(d, r ->> 0, r ->> 1);
    end loop;
    execute d;
    if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 1 then raise exception 'VERSION_MISMATCH: % did not come out as expected', s; end if;
  end loop;
end $$;

commit;
