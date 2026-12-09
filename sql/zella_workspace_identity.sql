-- Zella Voice: industry themes, step 2 (owner, 9 Dec 2026): each business's workspace carries its industry's identity.
--
-- WHY: step 1 (sql/zella_industry_identity.sql, applied to production on 9 Dec 2026 as 20261209051404) gave every
-- industry an identity (industries.identity: { tint, deep, ink, art }). The CRM colours a business's identity places
-- from `workspace.industry_identity` (web/src/industryTheme.js), and the CRM's workspace object comes only from
-- zella_my_workspaces() (web/src/BusinessApp.jsx loadWorkspaces; the development preview builds its own sample).
-- Without this file the field is missing and every CRM shows the neutral identity.
-- WHAT: zella_my_workspaces() returns one more key in each workspace row, `industry_identity`: the identity of the
-- business's industry (industries.identity through businesses.industry_id, the join the function already makes for
-- `industry`). A business with no industry gets null (the CRM then shows the neutral identity). Nothing else changes:
-- the same rows (only the signed in person's active memberships, TEN-1), the same order, the same other keys, the same
-- owner, security definer, search path and grants. No table, row or policy is touched.
-- VERSION GUARD (DB-3, DB-7): zella_my_workspaces() must be sql/zella_business_app.sql's version as production has it
-- (md5 of pg_get_functiondef 9e59bccd03d0b2fb2898022dff298152; the isolated copy built by tests/lib/build_live.sh has
-- the same), and industries.identity must exist (step 1). Otherwise VERSION_MISMATCH and nothing changes. The version
-- replaced is archived first (zella_function_archive, migration 'zella_workspace_identity'); a re-run on this file's
-- version (2b914dcbd1d2380e396c09d68cf771dd) checks that its archived original is whole (its text matches its
-- checksum) and is 9e59bccd, or stops with VERSION_MISMATCH.
-- Runs at read committed only, under the schema change lock (docs/admin/DEPLOY_ORDER.md, "One schema change at a
-- time"), then waits at most 2 seconds for any other lock (lock_timeout), so a busy function never queues sign ins.
-- SAFE TO RUN TWICE (DB-2). WHO CAN DO WHAT AFTER: unchanged; signed in people (authenticated) and the server
-- (service_role) run it, signed out callers can't; it still shows a person only their own active workspaces.
-- VERIFY: select md5(pg_get_functiondef('public.zella_my_workspaces()'::regprocedure));  -- this file's md5 above
-- TESTS: tests/workspace_identity/run.sh (isolated local test database only, QA-1).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_workspace_identity_rollback.sql restores 9e59bccd exactly from the
--   archived copy, only when it is exactly that version (ROLLBACK_ARCHIVE_MISSING, ROLLBACK_DRIFT otherwise).
-- DEPENDS ON: sql/zella_industry_identity.sql (applied 9 Dec 2026). No pending file changes zella_my_workspaces().
-- DEPLOY: database only, with the owner's approval (NN-4). The web app needs no order: it reads the key when present.
-- Rules: ARC-6, BIZ-4, DB-1 to DB-4, DB-7, TEN-1, NN-6.
begin;
-- one schema change at a time: read committed, then the project's schema change lock, before the version check
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $$
declare s constant text := 'public.zella_my_workspaces()'; d text; h text; a record;
  v_from constant text := '9e59bccd03d0b2fb2898022dff298152';
  v_to constant text := '2b914dcbd1d2380e396c09d68cf771dd';
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure(s) is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if not exists (select 1 from pg_attribute where attrelid = 'public.industries'::regclass and attname = 'identity' and not attisdropped) then
    raise exception 'VERSION_MISMATCH: industries.identity is missing; apply sql/zella_industry_identity.sql first';
  end if;
  d := pg_get_functiondef(s::regprocedure); h := md5(d);
  -- the grants as they are now, checked again once the function is replaced (unchanged, as the header says)
  perform set_config('zella.workspace_identity_acl',
    (select p.proowner::regrole::text || ' ' || coalesce(p.proacl::text, '') from pg_proc p where p.oid = s::regprocedure), true);
  if h = v_to then
    -- already this file's: a re-run changes nothing, and only while the archived original is whole and is 9e59bccd,
    -- so the rollback can always put it back
    select * into a from public.zella_function_archive where migration = 'zella_workspace_identity' and signature = s;
    if not found or a.definition_md5 is distinct from v_from or md5(a.definition) is distinct from v_from then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or is not %', s, v_from;
    end if;
    return;
  end if;
  if h <> v_from then
    raise exception 'VERSION_MISMATCH: % is not the version this file was written for (%, expected %)', s, h, v_from;
  end if;
  if exists (select 1 from public.zella_function_archive where migration = 'zella_workspace_identity' and signature = s) then
    raise exception 'VERSION_MISMATCH: an archived copy of % from this file is already there, but the function is not this file''s version', s;
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_workspace_identity', s, d, h);
end $$;

-- The signed-in user's businesses, with the terminology and modules the
-- app needs. Terminology = industry defaults overlaid with the business's own words.
-- industry_identity (zella_workspace_identity): the industry's colors and picture, null without an industry.
create or replace function public.zella_my_workspaces()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(jsonb_agg(w order by w->>'name'), '[]'::jsonb)
  from (
    select jsonb_build_object(
      'id', b.id,
      'name', b.name,
      'timezone', coalesce(b.timezone, 'America/New_York'),
      'industry', i.name,
      'industry_identity', i.identity,
      'role', m.role,
      'is_active', b.is_active,
      'onboarding_status', b.onboarding_status,
      'suspended_at', b.suspended_at,
      'cancel_at', b.cancel_at,
      'cancelled_at', b.cancelled_at,
      'terminology', coalesce(ic.terminology, '{}'::jsonb)
                     || coalesce(b.terminology_overrides, '{}'::jsonb),
      'modules', coalesce((
        select jsonb_agg(im.slug order by im.slug)
        from business_modules bm
        join industry_modules im on im.id = bm.module_id
        where bm.business_id = b.id and bm.enabled
      ), '[]'::jsonb),
      'receptionist', (
        select jsonb_build_object('name', a.name, 'status', a.status)
        from ai_agents a
        where a.business_id = b.id and a.agent_type = 'receptionist'
        order by a.is_default desc, a.created_at
        limit 1
      ),
      'phone_connected', exists (
        select 1 from integrations x
        where x.business_id = b.id and lower(x.provider) = 'telnyx' and x.status = 'active'
      ),
      'voice_connected', exists (
        select 1 from integrations x
        where x.business_id = b.id and lower(x.provider) = 'vapi' and x.status = 'active'
      )
    ) as w
    from business_members m
    join businesses b on b.id = m.business_id
    left join industries i on i.id = b.industry_id
    left join industry_configurations ic on ic.industry_id = b.industry_id
    where m.user_id = auth.uid()
      and m.status = 'active'
  ) workspaces;
$$;

do $$
declare s constant text := 'public.zella_my_workspaces()'; v_to constant text := '2b914dcbd1d2380e396c09d68cf771dd';
begin
  if md5(pg_get_functiondef(s::regprocedure)) is distinct from v_to then
    raise exception 'PATCH_FAILED: % is not this file''s version (%)', s, md5(pg_get_functiondef(s::regprocedure));
  end if;
  -- create or replace keeps the owner and the grants; checked, never assumed
  if (select p.proowner::regrole::text || ' ' || coalesce(p.proacl::text, '') from pg_proc p where p.oid = s::regprocedure)
     is distinct from current_setting('zella.workspace_identity_acl', true) then
    raise exception 'PATCH_FAILED: the owner or grants of % changed', s;
  end if;
end $$;
commit;
