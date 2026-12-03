-- Zella Voice: the admin Industries page in database functions, with industry versions (admin redesign page 4; owner
-- decisions E3 and E5, 1 Dec 2026; industries owner controls review M1 to M6). Before: the edge action industry_save
-- wrote industries, industry_configurations and industry_modules directly (4 + N writes, no transaction, no version,
-- the audit row after the change; ARC-2, NN-6, DB-13), every change reached every business at once, safety lines
-- were edited only by SQL, and an industry's key came from its name.
-- Now:
--   industries.key            a stable key (automation presets, message policy). Backfilled once from today's
--                             mapping (the name match zella_industry_key_for uses); set once, never changed
--                             (KEY_LOCKED). zella_industry_key_for reads it first and keeps the name match as the
--                             fallback (DB-6), so a copied or renamed industry keeps those rules. CRM record
--                             type presets (zella_apply_crm_preset) still match the industry name (open decision).
--   industries.launch_state   not_launched (default) | pilot | launched, and industries.regulated (BIZ-8: healthcare,
--                             dental, legal, financial services, insurance, childcare are backfilled true), separate
--                             from "sensitive". Changed only by a Zella Voice owner with a reason, audited
--                             (zella_admin_industry_status_set). Nothing is gated on them yet.
--   industry_versions         drafts and published versions of an industry's configuration, one document per row:
--                             { details: { description, booking_model }, terminology, automation_defaults,
--                               modules: [{ slug, name, description, is_active }] (by slug), safety_rules }.
--                             Version 1 of every industry is the configuration in force when this file runs.
--                             At most one draft per industry; revision counts its saves (the expected version).
--   industry_version_evals    evaluation results recorded for a draft revision (server only).
--   business_industry_updates "update available" records: one per business of the industry when a version is
--                             published (business_id, from_version, to_version, status available | accepted |
--                             declined | superseded). Members of the business can read their own; writes are server
--                             only. Accepting is the next task: nothing here changes a business.
-- Functions (each one transaction, authorizes first, writes its audit row in the same transaction; DB-12 codes):
--   zella_admin_industries_page(p jsonb)                    businesses.view + two step sign in
--   zella_admin_industry_draft_diff(p_industry_id)          businesses.view + two step sign in
--   zella_admin_industry_draft_save(p_industry_id, p_changes, p_expected_revision)        platform.configure
--   zella_admin_industry_safety_lines(p_industry_id)       businesses.view + two step sign in: the current version's
--     safety lines (version 1: the lines in force), the live lines, and the draft's when there is one
--   zella_admin_industry_safety_lines_save(p_industry_id, p_safety_lines, p_expected_revision, p_expected_version,
--     p_reason, p_legal_review_confirmed)                   platform.configure and the zella_owner role (E5); STALE
--     unless the draft revision and the version the editor loaded are still current
--   zella_admin_industry_publish(p_industry_id, p_expected_revision, p_note)              platform.configure;
--     a draft that changes safety lines needs the zella_owner role; refused EVAL_REQUIRED unless an evaluation
--     result is recorded for that exact draft revision (EVAL_FAILED when it failed)
--   zella_admin_industry_status_set(p_industry_id, p_launch_state, p_regulated, p_expected_launch_state,
--     p_expected_regulated, p_reason)                       platform.configure and the zella_owner role
--   zella_industry_draft_eval_record(p_draft_id, p_revision, p_passed, p_summary)          server only (service
--     role). Not wired to a real evaluation run yet.
-- Accepting (owner decisions I1 to I4, 1 Dec 2026):
--   zella_business_industry_update_accept / _undo(p_update_id, p_expected_version)   the business's owner (business app)
--   zella_admin_industry_update_accept / _undo(p_update_id, p_expected_version, p_reason)   businesses.manage + reason
--     Accepting moves the business to the update's version (its newest accepted update is the version it runs) and
--     keeps the business's own changes on top; undo within 30 days (UNDO_EXPIRED after). STALE unless the update is
--     still waiting and the business still runs p_expected_version. Audited with the effective configuration before and
--     after. zella_business_industry(p_business_id) (members, or businesses.view) reads the version, updates, reminders
--     and the effective configuration (zella_industry_effective_config: version document, newer safety lines applied to
--     all, then the business's terminology_overrides, modules marked with the business's own switch). Nothing on the
--     call path reads the effective configuration yet (next task).
--   zella_admin_industry_safety_apply_all(p_industry_id, 'safety_rules', p_version, p_reason, 'APPLY TO ALL')   owner
--     only: the current version's safety lines into industry_configurations.safety_rules, the live lines every
--     business's receptionist reads, at once (I2); any other section is SAFETY_LINES_ONLY; recorded in
--     industry_safety_applications and audited.
--   zella_industry_updates_due_batch(p_limit) (server only) and the pg_cron job zella_industry_updates_due (hourly,
--     batches of 200, created switched OFF: a separate approval switches it on): reminder records at 30, 14 and 3 days
--     before an update is due (business_industry_update_reminders; never a message, NN-3), then overdue updates (90
--     days after publishing) are accepted automatically, keeping the business's own changes (I3).
--   industries.regulated is set for the BIZ-8 industries by stable key (I4), only when the column is added.
-- Publishing never writes the live tables (industries, industry_configurations, industry_modules) that every business
-- reads today, so a business's own customizations stay on top (ARC-6) and nothing changes until accepting is built.
-- Request and answer shapes: docs/admin/INDUSTRIES_BACKEND.md. The edge action industry_save keeps working (DB-6).
-- Needs sql/zella_industry_identity.sql, sql/zella_industry_data.sql, sql/zella_industry_rule_list.sql. Every
-- function must be absent or exactly this file's version; zella_industry_key_for must be production's version or
-- this file's (VERSION_MISMATCH otherwise, nothing changes). Safe to run twice. Needs the owner's approval before it
-- is applied to production. Rollback: sql/rollback/zella_admin_industries_rollback.sql.
-- Verify: select slug, key, launch_state, regulated from public.industries order by slug; select industry_id,
--   version_no from public.industry_versions; every industry has version 1.
-- Tests: tests/admin_industries/run.sh and scale.sh.
begin;
set local client_min_messages = warning;

do $$
declare s text; d text; known constant jsonb := '{
  "public.zella_industry_live_config(uuid)": "fecbd69a732445b32b59f5d23d4d385c",
  "public.zella_industry_version_baseline(uuid)": "dea83b2ded8e6d7ad8063e247f0d19bf",
  "public.zella_industry_section_valid(text,jsonb)": "aa0da4ceddbb8ee490ac3e5d43f837be",
  "public.zella_industry_config_diff(jsonb,jsonb)": "e20d2a4aded6f4beca5c76ce27d0985f",
  "public.zella_industry_business_versions(uuid)": "2f8ddd7511c733ade9ba56b1d4e76801",
  "public.zella_industry_draft_open(uuid,integer)": "3a307670b1e8e4965b8d17ad84394d45",
  "public.zella_industry_key_lock()": "2aba15487dc0cebdeecf4e2137792a67",
  "public.zella_admin_industries_page(jsonb)": "8353f56a6427d1f871c21af4ecf065e0",
  "public.zella_admin_industry_draft_diff(uuid)": "ab7c2393d747808ac98dffe97f7c3498",
  "public.zella_admin_industry_draft_save(uuid,jsonb,integer)": "7b4be2dc46ad9a791454cd76f8130dfa",
  "public.zella_admin_industry_safety_lines_save(uuid,text,integer,integer,text,boolean)": "432df617618960f30feccbab9a86f786",
  "public.zella_admin_industry_safety_lines(uuid)": "fc75025e43ea62c195e5c388be35e2b7",
  "public.zella_admin_industry_publish(uuid,integer,text)": "0fa170bfab8e0d7adeb6cb255e032f0c",
  "public.zella_admin_industry_status_set(uuid,text,boolean,text,boolean,text)": "37eb07ec12c1be127cf6c1318fb8d9c0",
  "public.zella_business_industry_version(uuid)": "6b69090316ae721482981fb010637ecc",
  "public.zella_industry_effective_config(uuid)": "91dbe96a9cc5a5c169ea0fb901e87529",
  "public.zella_industry_update_apply(uuid,integer,uuid,text,text)": "4c8b055b64ea02ea25e289f4b5f736ab",
  "public.zella_industry_update_undo_apply(uuid,integer,uuid,text,text)": "271a5733010fdc2f3cf858f7465f803b",
  "public.zella_business_industry_update_accept(uuid,integer)": "6bad34308aa27d615ef1d49e326a8524",
  "public.zella_business_industry_update_undo(uuid,integer)": "05c719bac0571f984a8d9a83ed770794",
  "public.zella_admin_industry_update_accept(uuid,integer,text)": "a558296a4fb130f1bd0d24afe222ae26",
  "public.zella_admin_industry_update_undo(uuid,integer,text)": "b433c5cdc8a989cea183e6989cd23d98",
  "public.zella_business_industry(uuid)": "57a89a5375fc604f7535890603007f47",
  "public.zella_admin_industry_safety_apply_all(uuid,text,integer,text,text)": "8d73991928bb5f6f1fe5fc3affa49cef",
  "public.zella_industry_updates_due_batch(integer)": "b77755580ff65bcc57fdbb38124e0ccf",
  "public.zella_industry_draft_eval_record(uuid,integer,boolean,jsonb)": "0a5d03501204630d351d167d4b44c767"
}';
begin
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regprocedure('public.zella_admin_role()') is null or to_regprocedure('public.is_business_member(uuid)') is null then
    raise exception 'VERSION_MISMATCH: zella_admin_require, zella_mfa_satisfied, zella_admin_role or is_business_member is missing';
  end if;
  if to_regclass('public.industry_crm_presets') is null or to_regclass('public.audit_logs') is null then
    raise exception 'VERSION_MISMATCH: industry_crm_presets or audit_logs is missing';
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'identity') then
    raise exception 'VERSION_MISMATCH: industries.identity is missing (apply sql/zella_industry_identity.sql first)';
  end if;
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industry_configurations' and column_name = 'safety_rules') then
    raise exception 'VERSION_MISMATCH: industry_configurations.safety_rules is missing (apply sql/zella_industry_data.sql first)';
  end if;
  if to_regprocedure('public.zella_industry_key_for(uuid)') is null then
    raise exception 'VERSION_MISMATCH: zella_industry_key_for is missing';
  end if;
  d := md5(pg_get_functiondef('public.zella_industry_key_for(uuid)'::regprocedure));
  if d not in ('dd3926fa5541a9023ba24f9faf58f262', '280c2240fd50e89b7a38e025b7c8eaaf') then
    raise exception 'VERSION_MISMATCH: zella_industry_key_for is not production''s version (dd3926fa...) nor this file''s';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

-- ---- industries: stable key, launch state, regulated (expand only)
do $$
declare v_new boolean := not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'key');
begin
  alter table public.industries add column if not exists key text;
  alter table public.industries add column if not exists launch_state text not null default 'not_launched';
  alter table public.industries add column if not exists regulated boolean not null default false;
  if not exists (select 1 from pg_constraint where conname = 'industries_key_check' and conrelid = 'public.industries'::regclass) then
    alter table public.industries add constraint industries_key_check check (key is null or key ~ '^[a-z][a-z0-9_]{0,39}$');
  end if;
  if not exists (select 1 from pg_constraint where conname = 'industries_launch_state_check' and conrelid = 'public.industries'::regclass) then
    alter table public.industries add constraint industries_launch_state_check check (launch_state in ('not_launched','pilot','launched'));
  end if;
  if v_new then
    -- today's mapping, exactly as zella_industry_key_for works it out (the name, letters only, in a preset's match list)
    update public.industries i
       set key = (select k.key from public.industry_crm_presets k
                   where regexp_replace(lower(coalesce(i.name, '')), '[^a-z]', '', 'g') = any (k.match) order by k.key limit 1);
    -- owner decision I4 (BIZ-8): healthcare, dental, legal, financial services, insurance, childcare, by stable key
    update public.industries set regulated = true
     where key in ('healthcare','dental','legal','financial_services','insurance','childcare');
  end if;
end $$;

create or replace function public.zella_industry_key_lock() returns trigger
language plpgsql set search_path = public as $$
begin
  if old.key is not null and new.key is distinct from old.key then raise exception 'KEY_LOCKED'; end if;
  return new;
end $$;
revoke all on function public.zella_industry_key_lock() from public, anon, authenticated;
drop trigger if exists industries_key_set_once on public.industries;
create trigger industries_key_set_once before update of key on public.industries
  for each row execute function public.zella_industry_key_lock();

-- the stable key first; the old name match stays as the fallback for an industry without one (DB-6)
create or replace function public.zella_industry_key_for(p_business_id uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare v_name text; v_key text; v_stable text;
begin
  select ind.key, regexp_replace(lower(coalesce(ind.name, '')), '[^a-z]', '', 'g') into v_stable, v_name
    from public.businesses b left join public.industries ind on ind.id = b.industry_id where b.id = p_business_id;
  if v_stable is not null then return v_stable; end if;
  select k.key into v_key from public.industry_crm_presets k where v_name = any (k.match) order by k.key limit 1;
  return coalesce(v_key, 'other');
end $$;
revoke all on function public.zella_industry_key_for(uuid) from public, anon, authenticated;
grant execute on function public.zella_industry_key_for(uuid) to service_role;

-- ---- tables
create table if not exists public.industry_versions (
  id uuid primary key default gen_random_uuid(),
  industry_id uuid not null references public.industries(id) on delete cascade,
  status text not null check (status in ('draft','published')),
  version_no integer check (version_no > 0),
  base_version integer,
  revision integer not null default 1 check (revision > 0),
  config jsonb not null check (jsonb_typeof(config) = 'object'),
  note text check (note is null or length(note) <= 500),
  safety_review jsonb,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz not null default now(),
  published_by uuid,
  published_at timestamptz,
  constraint industry_versions_state_check check ((status = 'draft') = (version_no is null) and (status = 'published') = (published_at is not null))
);
create unique index if not exists industry_versions_number_key on public.industry_versions (industry_id, version_no) where version_no is not null;
create unique index if not exists industry_versions_one_draft on public.industry_versions (industry_id) where status = 'draft';
alter table public.industry_versions enable row level security;
revoke all on public.industry_versions from anon, authenticated;
comment on table public.industry_versions is 'Drafts and published versions of an industry''s configuration (E3). Platform owned; written only by the zella_admin_industry_* functions.';

create table if not exists public.industry_version_evals (
  id uuid primary key default gen_random_uuid(),
  version_id uuid not null references public.industry_versions(id) on delete cascade,
  revision integer not null check (revision > 0),
  passed boolean not null,
  summary jsonb not null default '{}'::jsonb check (jsonb_typeof(summary) = 'object'),
  recorded_at timestamptz not null default now(),
  -- the order results were recorded in: taken after the draft lock, so it follows commit order for each draft
  -- (recorded_at is the start of the recording transaction, which can be earlier than a result committed before it)
  seq bigint generated always as identity
);
alter table public.industry_version_evals add column if not exists seq bigint generated always as identity;
create index if not exists industry_version_evals_version_seq_idx on public.industry_version_evals (version_id, revision, seq desc);
alter table public.industry_version_evals enable row level security;
revoke all on public.industry_version_evals from anon, authenticated;
comment on table public.industry_version_evals is 'Evaluation results recorded for an industry draft revision (zella_industry_draft_eval_record). Server only.';

create table if not exists public.business_industry_updates (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  industry_id uuid not null references public.industries(id) on delete cascade,
  version_id uuid not null references public.industry_versions(id) on delete cascade,
  from_version integer not null check (from_version > 0),
  to_version integer not null check (to_version > 0),
  status text not null default 'available' check (status in ('available','accepted','declined','superseded')),
  created_at timestamptz not null default now(),
  due_at timestamptz not null default now() + interval '90 days',
  decided_at timestamptz,
  decided_by uuid,
  decided_via text check (decided_via is null or decided_via in ('owner','admin','automatic')),
  reason text check (reason is null or length(reason) <= 500),
  undo_until timestamptz,
  undone_at timestamptz,
  undone_by uuid,
  constraint business_industry_updates_once unique (business_id, version_id)
);
create unique index if not exists business_industry_updates_one_available on public.business_industry_updates (business_id) where status = 'available';
create index if not exists business_industry_updates_industry_idx on public.business_industry_updates (industry_id, status);
create index if not exists business_industry_updates_version_idx on public.business_industry_updates (version_id);
create index if not exists business_industry_updates_due_idx on public.business_industry_updates (due_at, id) where status = 'available';
alter table public.business_industry_updates enable row level security;
revoke all on public.business_industry_updates from anon, authenticated;
grant select on public.business_industry_updates to authenticated;
drop policy if exists "members read their industry updates" on public.business_industry_updates;
create policy "members read their industry updates" on public.business_industry_updates for select to authenticated
  using (public.is_business_member(business_id));
comment on table public.business_industry_updates is 'An industry version available to a business (E3): published versions never change a business until accepted. Tenant owned.';

-- reminders that an update applies on its own soon (I3): records only, never a message (NN-3)
create table if not exists public.business_industry_update_reminders (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  update_id uuid not null references public.business_industry_updates(id) on delete cascade,
  days_left integer not null check (days_left in (30, 14, 3)),
  created_at timestamptz not null default now(),
  constraint business_industry_update_reminders_once unique (update_id, days_left)
);
create index if not exists business_industry_update_reminders_business_idx on public.business_industry_update_reminders (business_id, created_at desc);
alter table public.business_industry_update_reminders enable row level security;
revoke all on public.business_industry_update_reminders from anon, authenticated;
grant select on public.business_industry_update_reminders to authenticated;
drop policy if exists "members read their industry update reminders" on public.business_industry_update_reminders;
create policy "members read their industry update reminders" on public.business_industry_update_reminders for select to authenticated
  using (public.is_business_member(business_id));

-- safety lines applied to every business of an industry at once (I2), with the lines before and after
create table if not exists public.industry_safety_applications (
  id uuid primary key default gen_random_uuid(),
  industry_id uuid not null references public.industries(id) on delete cascade,
  version_no integer not null check (version_no > 0),
  before_lines text,
  after_lines text,
  reason text not null check (length(reason) between 10 and 500),
  applied_by uuid,
  applied_at timestamptz not null default now()
);
create index if not exists industry_safety_applications_industry_idx on public.industry_safety_applications (industry_id, version_no desc);
alter table public.industry_safety_applications enable row level security;
revoke all on public.industry_safety_applications from anon, authenticated;
do $$
declare t text;
begin
  foreach t in array array['industry_versions','industry_version_evals','business_industry_updates',
                           'business_industry_update_reminders','industry_safety_applications'] loop
    if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = t and policyname = 'zella_mfa_required') then
      execute format('create policy zella_mfa_required on public.%I as restrictive for all to authenticated using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()))', t);
    end if;
  end loop;
end $$;

-- the industry's changes in the audit log, newest first (last changed at and by on the page)
create index if not exists audit_logs_industry_changes_idx on public.audit_logs (entity_id, created_at desc) where entity_type = 'industry';

-- ---- helpers (not callable by signed in people)
create or replace function public.zella_industry_live_config(p_industry_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
           'details', jsonb_build_object('description', i.description, 'booking_model', i.booking_model),
           'terminology', coalesce(c.terminology, '{}'::jsonb),
           'automation_defaults', c.automation_defaults,
           'modules', coalesce((select jsonb_agg(jsonb_build_object('slug', m.slug, 'name', m.name, 'description', m.description,
                                                                    'is_active', m.is_active) order by m.slug)
                                  from public.industry_modules m where m.industry_id = i.id), '[]'::jsonb),
           'safety_rules', c.safety_rules)
    from public.industries i left join public.industry_configurations c on c.industry_id = i.id
   where i.id = p_industry_id
$$;
revoke all on function public.zella_industry_live_config(uuid) from public, anon, authenticated;

-- version 1 from the live tables when the industry has no published version yet; the latest published number
create or replace function public.zella_industry_version_baseline(p_industry_id uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare v integer;
begin
  select max(version_no) into v from public.industry_versions where industry_id = p_industry_id and status = 'published';
  if v is null then
    insert into public.industry_versions (industry_id, status, version_no, config, note, published_at)
    values (p_industry_id, 'published', 1, public.zella_industry_live_config(p_industry_id),
            'Baseline: the configuration in force when versions began', now())
    on conflict (industry_id, version_no) where version_no is not null do nothing;
    v := 1;
  end if;
  return v;
end $$;
revoke all on function public.zella_industry_version_baseline(uuid) from public, anon, authenticated;

-- one section of a change, checked against an allow-list (SEC-13)
create or replace function public.zella_industry_section_valid(p_section text, p_value jsonb) returns boolean
language plpgsql immutable set search_path = public as $$
declare e record; s record; m jsonb; v_slugs text[] := '{}';
begin
  if p_value is null then return false; end if;
  if p_section = 'details' then
    if jsonb_typeof(p_value) <> 'object' or p_value = '{}'::jsonb or p_value - array['description','booking_model'] <> '{}'::jsonb then return false; end if;
    if p_value ? 'description' and jsonb_typeof(p_value -> 'description') not in ('null','string') then return false; end if;
    if length(coalesce(p_value ->> 'description', '')) > 500 then return false; end if;
    if p_value ? 'booking_model' and jsonb_typeof(p_value -> 'booking_model') <> 'null'
       and coalesce(p_value ->> 'booking_model', '') not in ('staff_appointment','class','table','stay','consultation','viewing','field_job','none','general') then
      return false;
    end if;
    return true;
  elsif p_section = 'terminology' then
    if jsonb_typeof(p_value) <> 'object' or (select count(*) from jsonb_object_keys(p_value)) > 40 then return false; end if;
    for e in select * from jsonb_each(p_value) loop
      if e.key !~ '^[a-z][a-z0-9_]{0,39}$' then return false; end if;
      if e.key = 'voice' then
        if jsonb_typeof(e.value) <> 'object' or (select count(*) from jsonb_object_keys(e.value)) > 20 then return false; end if;
        for s in select * from jsonb_each(e.value) loop
          if s.key !~ '^[a-z][a-z0-9_]{0,39}$' or jsonb_typeof(s.value) <> 'string' or length(s.value #>> '{}') not between 1 and 500 then return false; end if;
        end loop;
      elsif jsonb_typeof(e.value) <> 'string' or length(e.value #>> '{}') not between 1 and 60 then
        return false;
      end if;
    end loop;
    return true;
  elsif p_section = 'automation_defaults' then
    if jsonb_typeof(p_value) = 'null' then return true; end if;
    if jsonb_typeof(p_value) <> 'object' or (select count(*) from jsonb_object_keys(p_value)) > 40 then return false; end if;
    for e in select * from jsonb_each(p_value) loop
      if e.key !~ '^[a-z][a-z0-9_]{0,39}$' or jsonb_typeof(e.value) <> 'object' or e.value - array['enabled','settings'] <> '{}'::jsonb
         or jsonb_typeof(e.value -> 'enabled') is distinct from 'boolean' then
        return false;
      end if;
      if e.value ? 'settings' then
        if jsonb_typeof(e.value -> 'settings') <> 'object' then return false; end if;
        for s in select * from jsonb_each(e.value -> 'settings') loop
          if s.key !~ '^[a-z][a-z0-9_]{0,39}$' then return false; end if;
          if jsonb_typeof(s.value) = 'string' and length(s.value #>> '{}') > 200 then return false; end if;
          if jsonb_typeof(s.value) = 'array' and exists (select 1 from jsonb_array_elements(s.value) x where jsonb_typeof(x) <> 'number') then return false; end if;
          if jsonb_typeof(s.value) not in ('string','number','boolean','array') then return false; end if;
        end loop;
      end if;
    end loop;
    return true;
  elsif p_section = 'modules' then
    if jsonb_typeof(p_value) <> 'array' or jsonb_array_length(p_value) > 60 then return false; end if;
    for m in select * from jsonb_array_elements(p_value) loop
      if jsonb_typeof(m) <> 'object' or m - array['slug','name','description','is_active'] <> '{}'::jsonb then return false; end if;
      if jsonb_typeof(m -> 'slug') is distinct from 'string' or (m ->> 'slug') !~ '^[a-z0-9][a-z0-9_-]{0,59}$' then return false; end if;
      if (m ->> 'slug') = any (v_slugs) then return false; end if;
      v_slugs := v_slugs || (m ->> 'slug');
      if jsonb_typeof(m -> 'name') is distinct from 'string' or length(btrim(m ->> 'name')) not between 1 and 80 then return false; end if;
      if m ? 'description' and (jsonb_typeof(m -> 'description') not in ('null','string') or length(coalesce(m ->> 'description', '')) > 300) then return false; end if;
      if m ? 'is_active' and jsonb_typeof(m -> 'is_active') <> 'boolean' then return false; end if;
    end loop;
    return true;
  end if;
  return false;
end $$;
revoke all on function public.zella_industry_section_valid(text, jsonb) from public, anon, authenticated;

-- what changes between two configurations, by section
create or replace function public.zella_industry_config_diff(p_before jsonb, p_after jsonb) returns jsonb
language sql immutable set search_path = public as $$
  with sec(o, s) as (values (1,'details'),(2,'terminology'),(3,'automation_defaults'),(4,'modules'),(5,'safety_rules')),
  pair as (select o, s, p_before -> s as b, p_after -> s as a from sec),
  obj as (select o, s, b, a,
                 case when jsonb_typeof(b) = 'object' then b else '{}'::jsonb end as bo,
                 case when jsonb_typeof(a) = 'object' then a else '{}'::jsonb end as ao,
                 coalesce((select jsonb_object_agg(x ->> 'slug', x) from jsonb_array_elements(case when jsonb_typeof(b) = 'array' then b else '[]'::jsonb end) x), '{}'::jsonb) as bm,
                 coalesce((select jsonb_object_agg(x ->> 'slug', x) from jsonb_array_elements(case when jsonb_typeof(a) = 'array' then a else '[]'::jsonb end) x), '{}'::jsonb) as am
            from pair)
  select coalesce(jsonb_agg(
           case when s = 'safety_rules' then
                  jsonb_build_object('section', s, 'changed', b is distinct from a, 'before', b, 'after', a)
                when s = 'modules' then
                  jsonb_build_object('section', s, 'changed', b is distinct from a, 'before', b, 'after', a,
                    'added', (select coalesce(jsonb_agg(k order by k), '[]'::jsonb) from jsonb_object_keys(am) k where not bm ? k),
                    'removed', (select coalesce(jsonb_agg(k order by k), '[]'::jsonb) from jsonb_object_keys(bm) k where not am ? k),
                    'changed_keys', (select coalesce(jsonb_agg(k order by k), '[]'::jsonb) from jsonb_object_keys(am) k where bm ? k and bm -> k <> am -> k),
                    'switched_off', (select coalesce(jsonb_agg(k order by k), '[]'::jsonb) from jsonb_object_keys(am) k
                                      where bm ? k and (bm -> k ->> 'is_active')::boolean and not (am -> k ->> 'is_active')::boolean),
                    'switched_on', (select coalesce(jsonb_agg(k order by k), '[]'::jsonb) from jsonb_object_keys(am) k
                                     where bm ? k and not (bm -> k ->> 'is_active')::boolean and (am -> k ->> 'is_active')::boolean))
                else
                  jsonb_build_object('section', s, 'changed', b is distinct from a, 'before', b, 'after', a,
                    'added', (select coalesce(jsonb_agg(k order by k), '[]'::jsonb) from jsonb_object_keys(ao) k where not bo ? k),
                    'removed', (select coalesce(jsonb_agg(k order by k), '[]'::jsonb) from jsonb_object_keys(bo) k where not ao ? k),
                    'changed_keys', (select coalesce(jsonb_agg(k order by k), '[]'::jsonb) from jsonb_object_keys(ao) k where bo ? k and bo -> k <> ao -> k))
           end order by o), '[]'::jsonb)
    from obj
$$;
revoke all on function public.zella_industry_config_diff(jsonb, jsonb) from public, anon, authenticated;

-- businesses of an industry (not canceled) per version they run: the newest accepted update, else version 1
create or replace function public.zella_industry_business_versions(p_industry_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object('version', v, 'businesses', n) order by v), '[]'::jsonb)
    from (select coalesce((select max(u.to_version) from public.business_industry_updates u
                            where u.business_id = b.id and u.industry_id = b.industry_id and u.status = 'accepted'), 1) as v, count(*) as n
            from public.businesses b where b.industry_id = p_industry_id and b.cancelled_at is null group by 1) x
$$;
revoke all on function public.zella_industry_business_versions(uuid) from public, anon, authenticated;

-- the industry's open draft, locked, checked against the revision the person saw (STALE); or, when there is none and
-- they saw none (0), an unsaved draft (id null, revision 0) copied from the latest published version
create or replace function public.zella_industry_draft_open(p_industry_id uuid, p_expected_revision integer)
returns public.industry_versions language plpgsql security definer set search_path = public as $$
declare d public.industry_versions; v_base integer;
begin
  perform 1 from public.industries where id = p_industry_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select * into d from public.industry_versions where industry_id = p_industry_id and status = 'draft' for update;
  if d.id is not null then
    if p_expected_revision is distinct from d.revision then raise exception 'STALE'; end if;
    return d;
  end if;
  if p_expected_revision is distinct from 0 then raise exception 'STALE'; end if;
  v_base := public.zella_industry_version_baseline(p_industry_id);
  d.industry_id := p_industry_id; d.status := 'draft'; d.base_version := v_base; d.revision := 0;
  select v.config into d.config from public.industry_versions v where v.industry_id = p_industry_id and v.version_no = v_base;
  return d;
end $$;
revoke all on function public.zella_industry_draft_open(uuid, integer) from public, anon, authenticated;

-- every industry gets its version 1 now (the configuration in force)
do $$
declare r record;
begin
  for r in select id from public.industries loop perform public.zella_industry_version_baseline(r.id); end loop;
end $$;

-- ---- the Industries page
create or replace function public.zella_admin_industries_page(p jsonb default '{}'::jsonb)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  v_state text := coalesce(nullif(p ->> 'launchState', ''), 'all');
  v_search text := nullif(btrim(coalesce(p ->> 'search', '')), '');
  v_like text;
  v_size int := case when p ->> 'size' in ('25','50','100') then (p ->> 'size')::int else 25 end;
  v_page int := 0;
  v_totals jsonb;
  v_total int;
  v_rows jsonb;
begin
  perform public.zella_admin_require('businesses.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if jsonb_typeof(coalesce(p, '{}'::jsonb)) <> 'object' then raise exception 'INVALID_INPUT'; end if;
  if v_state not in ('all','not_launched','pilot','launched') then raise exception 'INVALID_INPUT'; end if;
  if length(coalesce(v_search, '')) > 80 then raise exception 'INVALID_INPUT'; end if;
  if coalesce(p ->> 'page', '') ~ '^\d{1,9}(\.\d+)?$' then v_page := least(100000, floor((p ->> 'page')::numeric)::int); end if;
  v_like := '%' || replace(replace(replace(coalesce(v_search, ''), '\', '\\'), '%', '\%'), '_', '\_') || '%';

  select jsonb_build_object('all', count(*),
           'not_launched', count(*) filter (where i.launch_state = 'not_launched'),
           'pilot', count(*) filter (where i.launch_state = 'pilot'),
           'launched', count(*) filter (where i.launch_state = 'launched'))
    into v_totals
    from public.industries i
   where v_search is null or i.name ilike v_like or i.slug ilike v_like;
  v_total := (v_totals ->> v_state)::int;
  v_page := least(v_page, greatest(0, ceil(v_total::numeric / v_size)::int - 1));

  with pick as (
    select i.* from public.industries i
     where (v_search is null or i.name ilike v_like or i.slug ilike v_like) and (v_state = 'all' or i.launch_state = v_state)
     order by i.name, i.id offset v_page * v_size limit v_size
  ),
  biz as (
    select b.industry_id, b.id, (b.suspended_at is null and b.onboarding_status = 'active') as live,
           coalesce((select max(u.to_version) from public.business_industry_updates u
                      where u.business_id = b.id and u.industry_id = b.industry_id and u.status = 'accepted'), 1) as on_version
      from public.businesses b where b.cancelled_at is null and b.industry_id in (select id from pick)
  ),
  counts as (
    select industry_id, count(*) as businesses, count(*) filter (where live) as live from biz group by industry_id
  ),
  per_version as (
    select industry_id, jsonb_agg(jsonb_build_object('version', on_version, 'businesses', n) order by on_version) as versions
      from (select industry_id, on_version, count(*) as n from biz group by 1, 2) x group by industry_id
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'industry_id', k.id, 'name', k.name, 'slug', k.slug, 'key', k.key, 'identity', k.identity,
           'is_active', k.is_active, 'sensitive', k.sensitive, 'regulated', k.regulated, 'launch_state', k.launch_state,
           'booking_model', k.booking_model,
           'businesses', coalesce(c.businesses, 0), 'live', coalesce(c.live, 0),
           'businesses_by_version', coalesce(pv.versions, '[]'::jsonb),
           'current_version', (select max(v.version_no) from public.industry_versions v where v.industry_id = k.id and v.status = 'published'),
           'draft_pending', d.id is not null, 'draft_revision', d.revision, 'draft_updated_at', d.updated_at,
           'updates_waiting', (select count(*) from public.business_industry_updates u where u.industry_id = k.id and u.status = 'available'),
           'last_changed_at', lc.created_at,
           'last_changed_by', case when lc.user_id is null then null
                                   else jsonb_build_object('id', lc.user_id, 'email', (select au.email from auth.users au where au.id = lc.user_id)) end)
           order by k.name, k.id), '[]'::jsonb)
    into v_rows
    from pick k
    left join counts c on c.industry_id = k.id
    left join per_version pv on pv.industry_id = k.id
    left join public.industry_versions d on d.industry_id = k.id and d.status = 'draft'
    left join lateral (select a.created_at, a.user_id from public.audit_logs a
                        where a.entity_type = 'industry' and a.entity_id = k.id order by a.created_at desc limit 1) lc on true;

  return jsonb_build_object('launchState', v_state, 'search', v_search, 'page', v_page, 'size', v_size,
                            'total', v_total, 'totals', v_totals, 'rows', v_rows);
end $$;
revoke all on function public.zella_admin_industries_page(jsonb) from public, anon;
grant execute on function public.zella_admin_industries_page(jsonb) to authenticated, service_role;

-- ---- what a draft changes, for a person to review
create or replace function public.zella_admin_industry_draft_diff(p_industry_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  i public.industries;
  d public.industry_versions;
  pub public.industry_versions;
  ev public.industry_version_evals;
  v_sections jsonb := '[]'::jsonb;
  v_safety boolean := false;
  v_changed boolean := false;
  v_usage jsonb := '[]'::jsonb;
begin
  perform public.zella_admin_require('businesses.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_industry_id is null then raise exception 'INVALID_INPUT'; end if;
  select * into i from public.industries where id = p_industry_id;
  if i.id is null then raise exception 'NOT_FOUND'; end if;
  select * into pub from public.industry_versions where industry_id = i.id and status = 'published' order by version_no desc limit 1;
  select * into d from public.industry_versions where industry_id = i.id and status = 'draft';
  if d.id is not null then
    v_sections := public.zella_industry_config_diff(pub.config, d.config);
    v_safety := exists (select 1 from jsonb_array_elements(v_sections) x where x ->> 'section' = 'safety_rules' and (x ->> 'changed')::boolean);
    v_changed := exists (select 1 from jsonb_array_elements(v_sections) x where (x ->> 'changed')::boolean);
    select * into ev from public.industry_version_evals where version_id = d.id and revision = d.revision order by seq desc limit 1;
    -- businesses using each module the draft switches off (what they would lose on accepting it)
    select coalesce(jsonb_agg(jsonb_build_object('slug', s.slug, 'businesses',
             (select count(distinct bm.business_id) from public.business_modules bm
                join public.industry_modules m on m.id = bm.module_id and m.industry_id = i.id and m.slug = s.slug
                join public.businesses b on b.id = bm.business_id and b.cancelled_at is null
               where bm.enabled)) order by s.slug), '[]'::jsonb)
      into v_usage
      from (select jsonb_array_elements_text(x -> 'switched_off') as slug from jsonb_array_elements(v_sections) x where x ->> 'section' = 'modules') s;
  end if;
  return jsonb_build_object(
    'industry_id', i.id, 'name', i.name, 'slug', i.slug, 'regulated', i.regulated, 'launch_state', i.launch_state,
    'current_version', pub.version_no,
    'draft', case when d.id is null then null else jsonb_build_object(
               'id', d.id, 'revision', d.revision, 'base_version', d.base_version, 'created_at', d.created_at,
               'created_by', d.created_by, 'updated_at', d.updated_at, 'updated_by', d.updated_by, 'safety_review', d.safety_review) end,
    'sections', v_sections,
    'changed', v_changed,
    'safety_lines_changed', v_safety,
    'module_usage', v_usage,
    'businesses_affected', jsonb_build_object(
      'total', (select count(*) from public.businesses b where b.industry_id = i.id and b.cancelled_at is null),
      'live', (select count(*) from public.businesses b where b.industry_id = i.id and b.cancelled_at is null
                and b.suspended_at is null and b.onboarding_status = 'active')),
    'businesses_by_version', public.zella_industry_business_versions(i.id),
    'eval', case when d.id is null then null else jsonb_build_object(
              'required', true, 'recorded', ev.id is not null, 'passed', ev.passed, 'revision', d.revision,
              'recorded_at', ev.recorded_at, 'summary', ev.summary) end,
    'can_publish', d.id is not null and v_changed and coalesce(ev.passed, false),
    'publish_needs_owner', v_safety);
end $$;
revoke all on function public.zella_admin_industry_draft_diff(uuid) from public, anon;
grant execute on function public.zella_admin_industry_draft_diff(uuid) to authenticated, service_role;

-- ---- save a draft (never the live tables)
create or replace function public.zella_admin_industry_draft_save(p_industry_id uuid, p_changes jsonb, p_expected_revision integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid;
  d public.industry_versions;
  v_old jsonb;
  v_new jsonb;
  v_pub jsonb;
  v_changed text[];
  v_before jsonb := '{}'::jsonb;
  v_after jsonb := '{}'::jsonb;
  s text;
  v_id uuid;
  v_rev integer;
begin
  v_actor := public.zella_admin_require('platform.configure');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_industry_id is null or p_changes is null or jsonb_typeof(p_changes) <> 'object' or p_changes = '{}'::jsonb
     or p_changes - array['details','terminology','automation_defaults','modules'] <> '{}'::jsonb
     or p_expected_revision is null or p_expected_revision < 0 then
    raise exception 'INVALID_INPUT';
  end if;
  for s in select jsonb_object_keys(p_changes) loop
    if not public.zella_industry_section_valid(s, p_changes -> s) then raise exception 'INVALID_INPUT'; end if;
  end loop;

  d := public.zella_industry_draft_open(p_industry_id, p_expected_revision);
  v_old := d.config;
  v_new := d.config;
  if p_changes ? 'details' then
    v_new := jsonb_set(v_new, '{details}', coalesce(v_new -> 'details', '{}'::jsonb)
             || (select jsonb_object_agg(e.key, case when jsonb_typeof(e.value) = 'string' and btrim(e.value #>> '{}') = '' then 'null'::jsonb
                                                    when jsonb_typeof(e.value) = 'string' then to_jsonb(btrim(e.value #>> '{}')) else e.value end)
                   from jsonb_each(p_changes -> 'details') e));
  end if;
  if p_changes ? 'terminology' then v_new := jsonb_set(v_new, '{terminology}', p_changes -> 'terminology'); end if;
  if p_changes ? 'automation_defaults' then v_new := jsonb_set(v_new, '{automation_defaults}', p_changes -> 'automation_defaults'); end if;
  if p_changes ? 'modules' then
    v_new := jsonb_set(v_new, '{modules}', coalesce((
      select jsonb_agg(jsonb_build_object('slug', m ->> 'slug', 'name', btrim(m ->> 'name'),
                                          'description', nullif(btrim(coalesce(m ->> 'description', '')), ''),
                                          'is_active', coalesce((m ->> 'is_active')::boolean, true)) order by m ->> 'slug')
        from jsonb_array_elements(p_changes -> 'modules') m), '[]'::jsonb));
    -- a module of the published version is switched off, never removed: removing would take it from businesses
    select v.config into v_pub from public.industry_versions v
     where v.industry_id = p_industry_id and v.status = 'published' order by v.version_no desc limit 1;
    if exists (select 1 from jsonb_array_elements(coalesce(v_pub -> 'modules', '[]'::jsonb)) o
                where not exists (select 1 from jsonb_array_elements(v_new -> 'modules') n where n ->> 'slug' = o ->> 'slug')) then
      raise exception 'MODULE_REMOVED';
    end if;
  end if;
  if v_new = v_old then raise exception 'NO_CHANGE'; end if;

  select array_agg(k order by k) into v_changed from jsonb_object_keys(v_new) k where v_new -> k is distinct from v_old -> k;
  foreach s in array v_changed loop
    v_before := v_before || jsonb_build_object(s, v_old -> s);
    v_after := v_after || jsonb_build_object(s, v_new -> s);
  end loop;

  if d.id is null then
    insert into public.industry_versions (industry_id, status, base_version, revision, config, created_by, updated_by)
    values (p_industry_id, 'draft', d.base_version, 1, v_new, v_actor, v_actor)
    returning id, revision into v_id, v_rev;
  else
    update public.industry_versions set config = v_new, revision = revision + 1, updated_by = v_actor, updated_at = now()
     where id = d.id returning id, revision into v_id, v_rev;
  end if;

  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (null, v_actor, 'industry.draft_saved', 'industry', p_industry_id,
          jsonb_build_object('draft_id', d.id, 'revision', d.revision, 'base_version', d.base_version, 'sections', v_before),
          jsonb_build_object('draft_id', v_id, 'revision', v_rev, 'base_version', d.base_version, 'sections', v_after));

  return jsonb_build_object('industry_id', p_industry_id, 'draft_id', v_id, 'revision', v_rev, 'base_version', d.base_version,
                            'changed', to_jsonb(v_changed), 'created', d.id is null);
end $$;
revoke all on function public.zella_admin_industry_draft_save(uuid, jsonb, integer) from public, anon;
grant execute on function public.zella_admin_industry_draft_save(uuid, jsonb, integer) to authenticated, service_role;

-- ---- safety lines inside a draft: Zella Voice owner only (E5), audited
create or replace function public.zella_admin_industry_safety_lines_save(p_industry_id uuid, p_safety_lines text,
  p_expected_revision integer, p_expected_version integer, p_reason text, p_legal_review_confirmed boolean)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid;
  v_text text := nullif(btrim(coalesce(p_safety_lines, '')), '');
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_regulated boolean;
  d public.industry_versions;
  v_new jsonb;
  v_review jsonb;
  v_id uuid;
  v_rev integer;
begin
  v_actor := public.zella_admin_require('platform.configure');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if public.zella_admin_role() is distinct from 'zella_owner' then raise exception 'OWNER_ONLY'; end if;
  if p_industry_id is null or p_expected_revision is null or p_expected_revision < 0 or p_expected_version is null
     or p_expected_version < 1 or length(coalesce(v_text, '')) > 4000 then
    raise exception 'INVALID_INPUT';
  end if;
  if v_reason is null or length(v_reason) not between 10 and 500 then raise exception 'REASON_REQUIRED'; end if;
  -- locked here (zella_industry_draft_open keeps the lock), so a status change can't make it regulated after the check
  select regulated into v_regulated from public.industries where id = p_industry_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if v_regulated and p_legal_review_confirmed is not true then raise exception 'LEGAL_REVIEW_REQUIRED'; end if;

  d := public.zella_industry_draft_open(p_industry_id, p_expected_revision);
  -- the version the editor loaded (zella_admin_industry_safety_lines) must still be the one the draft is based on
  if d.base_version is distinct from p_expected_version then raise exception 'STALE'; end if;
  if (d.config ->> 'safety_rules') is not distinct from v_text then raise exception 'NO_CHANGE'; end if;
  v_new := jsonb_set(d.config, '{safety_rules}', coalesce(to_jsonb(v_text), 'null'::jsonb));
  v_review := jsonb_build_object('by', v_actor, 'at', now(), 'reason', v_reason, 'legal_review_confirmed', coalesce(p_legal_review_confirmed, false));

  if d.id is null then
    insert into public.industry_versions (industry_id, status, base_version, revision, config, safety_review, created_by, updated_by)
    values (p_industry_id, 'draft', d.base_version, 1, v_new, v_review, v_actor, v_actor)
    returning id, revision into v_id, v_rev;
  else
    update public.industry_versions set config = v_new, safety_review = v_review, revision = revision + 1, updated_by = v_actor, updated_at = now()
     where id = d.id returning id, revision into v_id, v_rev;
  end if;

  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (null, v_actor, 'industry.safety_lines_edited', 'industry', p_industry_id,
          jsonb_build_object('draft_id', d.id, 'revision', d.revision, 'safety_rules', d.config -> 'safety_rules'),
          jsonb_build_object('draft_id', v_id, 'revision', v_rev, 'safety_rules', v_new -> 'safety_rules', 'reason', v_reason,
                             'legal_review_confirmed', coalesce(p_legal_review_confirmed, false)));

  return jsonb_build_object('industry_id', p_industry_id, 'draft_id', v_id, 'revision', v_rev, 'base_version', d.base_version,
                            'changed', jsonb_build_array('safety_rules'), 'created', d.id is null);
end $$;
revoke all on function public.zella_admin_industry_safety_lines_save(uuid, text, integer, integer, text, boolean) from public, anon;
grant execute on function public.zella_admin_industry_safety_lines_save(uuid, text, integer, integer, text, boolean) to authenticated, service_role;

-- ---- an industry's safety lines, to show before anyone edits them
create or replace function public.zella_admin_industry_safety_lines(p_industry_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare i public.industries; pub public.industry_versions; d public.industry_versions; v_live text;
begin
  perform public.zella_admin_require('businesses.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_industry_id is null then raise exception 'INVALID_INPUT'; end if;
  select * into i from public.industries where id = p_industry_id;
  if i.id is null then raise exception 'NOT_FOUND'; end if;
  select c.safety_rules into v_live from public.industry_configurations c where c.industry_id = i.id;
  select * into pub from public.industry_versions where industry_id = i.id and status = 'published' order by version_no desc limit 1;
  select * into d from public.industry_versions where industry_id = i.id and status = 'draft';
  -- an industry without a version yet (created after this file) runs its live lines, which become its version 1
  return jsonb_build_object(
    'industry_id', i.id, 'name', i.name, 'regulated', i.regulated,
    'current_version', coalesce(pub.version_no, 1),
    'current_safety_lines', case when pub.id is null then v_live else pub.config ->> 'safety_rules' end,
    'live_safety_lines', v_live,
    'draft', case when d.id is null then null else jsonb_build_object(
               'id', d.id, 'revision', d.revision, 'base_version', d.base_version,
               'safety_lines', d.config ->> 'safety_rules', 'safety_review', d.safety_review) end);
end $$;
revoke all on function public.zella_admin_industry_safety_lines(uuid) from public, anon;
grant execute on function public.zella_admin_industry_safety_lines(uuid) to authenticated, service_role;

-- ---- an evaluation result for one draft revision (server only; not wired to a real run yet)
create or replace function public.zella_industry_draft_eval_record(p_draft_id uuid, p_revision integer, p_passed boolean, p_summary jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare d public.industry_versions; v_id uuid; v_at timestamptz;
begin
  if p_draft_id is null or p_revision is null or p_passed is null
     or (p_summary is not null and (jsonb_typeof(p_summary) <> 'object' or length(p_summary::text) > 4000)) then
    raise exception 'INVALID_INPUT';
  end if;
  select * into d from public.industry_versions where id = p_draft_id and status = 'draft' for update;
  if d.id is null then raise exception 'NOT_FOUND'; end if;
  if d.revision <> p_revision then raise exception 'STALE'; end if;
  insert into public.industry_version_evals (version_id, revision, passed, summary)
  values (d.id, d.revision, p_passed, coalesce(p_summary, '{}'::jsonb)) returning id, recorded_at into v_id, v_at;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (null, auth.uid(), 'industry.draft_eval_recorded', 'industry', d.industry_id, null,
          jsonb_build_object('draft_id', d.id, 'revision', d.revision, 'passed', p_passed, 'summary', coalesce(p_summary, '{}'::jsonb)));
  return jsonb_build_object('eval_id', v_id, 'draft_id', d.id, 'revision', d.revision, 'passed', p_passed, 'recorded_at', v_at);
end $$;
revoke all on function public.zella_industry_draft_eval_record(uuid, integer, boolean, jsonb) from public, anon, authenticated;
grant execute on function public.zella_industry_draft_eval_record(uuid, integer, boolean, jsonb) to service_role;

-- ---- publish: a new version, and an "update available" record for each business; no business changes
create or replace function public.zella_admin_industry_publish(p_industry_id uuid, p_expected_revision integer, p_note text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
  d public.industry_versions;
  pub public.industry_versions;
  ev public.industry_version_evals;
  v_sections jsonb;
  v_changed jsonb;
  v_no integer;
  v_superseded integer;
  v_notified integer;
  v_live integer;
begin
  v_actor := public.zella_admin_require('platform.configure');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_industry_id is null or p_expected_revision is null or p_expected_revision < 1 or length(coalesce(v_note, '')) > 500 then
    raise exception 'INVALID_INPUT';
  end if;
  perform 1 from public.industries where id = p_industry_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select * into d from public.industry_versions where industry_id = p_industry_id and status = 'draft' for update;
  if d.id is null then raise exception 'NO_DRAFT'; end if;
  if d.revision <> p_expected_revision then raise exception 'STALE'; end if;
  select * into pub from public.industry_versions where industry_id = p_industry_id and status = 'published' order by version_no desc limit 1;
  v_sections := public.zella_industry_config_diff(pub.config, d.config);
  select coalesce(jsonb_agg(x ->> 'section'), '[]'::jsonb) into v_changed from jsonb_array_elements(v_sections) x where (x ->> 'changed')::boolean;
  if v_changed = '[]'::jsonb then raise exception 'NO_CHANGE'; end if;
  if v_changed ? 'safety_rules' and public.zella_admin_role() is distinct from 'zella_owner' then raise exception 'OWNER_ONLY'; end if;
  select * into ev from public.industry_version_evals where version_id = d.id and revision = d.revision order by seq desc limit 1;
  if ev.id is null then raise exception 'EVAL_REQUIRED'; end if;
  if not ev.passed then raise exception 'EVAL_FAILED'; end if;

  v_no := coalesce(pub.version_no, 0) + 1;
  update public.industry_versions
     set status = 'published', version_no = v_no, note = v_note, published_by = v_actor, published_at = now(), updated_at = now()
   where id = d.id;

  -- every waiting update of this industry, and of any business now in it that still waits on its old industry's
  -- version (it moved): one waiting update per business (business_industry_updates_one_available)
  update public.business_industry_updates set status = 'superseded', decided_at = now()
   where status = 'available'
     and (industry_id = p_industry_id
          or business_id in (select b.id from public.businesses b where b.industry_id = p_industry_id and b.cancelled_at is null));
  get diagnostics v_superseded = row_count;
  insert into public.business_industry_updates (business_id, industry_id, version_id, from_version, to_version)
  select b.id, p_industry_id, d.id,
         coalesce((select max(u.to_version) from public.business_industry_updates u
                    where u.business_id = b.id and u.industry_id = p_industry_id and u.status = 'accepted'), 1), v_no
    from public.businesses b where b.industry_id = p_industry_id and b.cancelled_at is null;
  get diagnostics v_notified = row_count;
  select count(*) into v_live from public.businesses b
   where b.industry_id = p_industry_id and b.cancelled_at is null and b.suspended_at is null and b.onboarding_status = 'active';

  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (null, v_actor, 'industry.version_published', 'industry', p_industry_id,
          jsonb_build_object('version', pub.version_no, 'config', pub.config),
          jsonb_build_object('version', v_no, 'version_id', d.id, 'config', d.config, 'changed', v_changed, 'note', v_note,
                             'eval', jsonb_build_object('id', ev.id, 'passed', ev.passed, 'revision', ev.revision),
                             'businesses_notified', v_notified, 'updates_superseded', v_superseded));

  return jsonb_build_object('industry_id', p_industry_id, 'version', v_no, 'version_id', d.id, 'changed', v_changed,
                            'businesses_notified', v_notified, 'live_businesses', v_live, 'updates_superseded', v_superseded);
end $$;
revoke all on function public.zella_admin_industry_publish(uuid, integer, text) from public, anon;
grant execute on function public.zella_admin_industry_publish(uuid, integer, text) to authenticated, service_role;

-- ---- launch state and regulated: Zella Voice owner only, with a reason, against the values the owner saw
create or replace function public.zella_admin_industry_status_set(p_industry_id uuid, p_launch_state text, p_regulated boolean,
  p_expected_launch_state text, p_expected_regulated boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_reason text := nullif(btrim(coalesce(p_reason, '')), ''); i public.industries;
begin
  v_actor := public.zella_admin_require('platform.configure');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if public.zella_admin_role() is distinct from 'zella_owner' then raise exception 'OWNER_ONLY'; end if;
  if p_industry_id is null or p_launch_state is null or p_regulated is null or p_expected_launch_state is null or p_expected_regulated is null
     or p_launch_state not in ('not_launched','pilot','launched') or p_expected_launch_state not in ('not_launched','pilot','launched') then
    raise exception 'INVALID_INPUT';
  end if;
  if v_reason is null or length(v_reason) not between 10 and 500 then raise exception 'REASON_REQUIRED'; end if;
  select * into i from public.industries where id = p_industry_id for update;
  if i.id is null then raise exception 'NOT_FOUND'; end if;
  if i.launch_state <> p_expected_launch_state or i.regulated <> p_expected_regulated then raise exception 'STALE'; end if;
  if i.launch_state = p_launch_state and i.regulated = p_regulated then raise exception 'NO_CHANGE'; end if;
  update public.industries set launch_state = p_launch_state, regulated = p_regulated where id = i.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (null, v_actor, 'industry.status_changed', 'industry', i.id,
          jsonb_build_object('launch_state', i.launch_state, 'regulated', i.regulated),
          jsonb_build_object('launch_state', p_launch_state, 'regulated', p_regulated, 'reason', v_reason));
  return jsonb_build_object('industry_id', i.id, 'launch_state', p_launch_state, 'regulated', p_regulated,
                            'before', jsonb_build_object('launch_state', i.launch_state, 'regulated', i.regulated));
end $$;
revoke all on function public.zella_admin_industry_status_set(uuid, text, boolean, text, boolean, text) from public, anon;
grant execute on function public.zella_admin_industry_status_set(uuid, text, boolean, text, boolean, text) to authenticated, service_role;

-- ---- I1: a business on its accepted version, with its own changes on top (ARC-6)
-- the version a business runs: its newest accepted update for its industry, else version 1
create or replace function public.zella_business_industry_version(p_business_id uuid) returns integer
language sql stable security definer set search_path = public as $$
  select coalesce((select max(u.to_version) from public.business_industry_updates u
                     join public.businesses b on b.id = u.business_id and b.industry_id = u.industry_id
                    where u.business_id = p_business_id and u.status = 'accepted'), 1)
$$;
revoke all on function public.zella_business_industry_version(uuid) from public, anon, authenticated;

-- the business's effective industry configuration for the sections versions cover: its version's document, safety
-- lines applied to every business at once when newer (I2), then the business's own words on top, and each module
-- marked with whether the business has it on (record level). Nothing here is read by the call path yet.
create or replace function public.zella_industry_effective_config(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare b public.businesses; v integer; v_safety integer; cfg jsonb; v_over jsonb;
begin
  select * into b from public.businesses where id = p_business_id;
  if b.id is null or b.industry_id is null then return null; end if;
  v := public.zella_business_industry_version(b.id);
  select x.config into cfg from public.industry_versions x where x.industry_id = b.industry_id and x.version_no = v;
  if cfg is null then cfg := public.zella_industry_live_config(b.industry_id); end if;
  select max(a.version_no) into v_safety from public.industry_safety_applications a where a.industry_id = b.industry_id and a.version_no > v;
  if v_safety is not null then
    cfg := jsonb_set(cfg, '{safety_rules}', coalesce((select x.config -> 'safety_rules' from public.industry_versions x
                                                      where x.industry_id = b.industry_id and x.version_no = v_safety), 'null'::jsonb));
  end if;
  v_over := case when jsonb_typeof(b.terminology_overrides) = 'object' then b.terminology_overrides else '{}'::jsonb end;
  cfg := jsonb_set(cfg, '{terminology}', coalesce(cfg -> 'terminology', '{}'::jsonb) || v_over);
  cfg := jsonb_set(cfg, '{modules}', (select coalesce(jsonb_agg(m || jsonb_build_object('business_enabled', exists (
            select 1 from public.business_modules bm join public.industry_modules im on im.id = bm.module_id
             where bm.business_id = b.id and im.industry_id = b.industry_id and im.slug = m ->> 'slug' and bm.enabled)) order by m ->> 'slug'), '[]'::jsonb)
          from jsonb_array_elements(coalesce(cfg -> 'modules', '[]'::jsonb)) m));
  return jsonb_build_object('version', v, 'safety_version', coalesce(v_safety, v), 'config', cfg,
                            'customized', jsonb_build_object('terminology', (select coalesce(jsonb_agg(k order by k), '[]'::jsonb) from jsonb_object_keys(v_over) k)));
end $$;
revoke all on function public.zella_industry_effective_config(uuid) from public, anon, authenticated;

-- accept one update (internal): the record is locked, still waiting, for the business's industry, and the business
-- still runs the version the person saw (STALE otherwise). Only the version moves: the business's own changes stay.
create or replace function public.zella_industry_update_apply(p_update_id uuid, p_expected_version integer, p_actor uuid, p_via text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u public.business_industry_updates; v_cur integer; v_before jsonb; v_after jsonb; v_until timestamptz := now() + interval '30 days';
begin
  select * into u from public.business_industry_updates where id = p_update_id for update;
  if u.id is null then raise exception 'NOT_FOUND'; end if;
  perform 1 from public.businesses where id = u.business_id and industry_id = u.industry_id and cancelled_at is null for update;
  if not found then raise exception 'STALE'; end if;
  if u.status <> 'available' then raise exception 'STALE'; end if;
  v_cur := public.zella_business_industry_version(u.business_id);
  if p_expected_version is distinct from v_cur then raise exception 'STALE'; end if;
  v_before := public.zella_industry_effective_config(u.business_id);
  update public.business_industry_updates
     set status = 'accepted', decided_at = now(), decided_by = p_actor, decided_via = p_via, reason = p_reason, undo_until = v_until
   where id = u.id;
  v_after := public.zella_industry_effective_config(u.business_id);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (u.business_id, p_actor, 'business.industry_update_accepted', 'business_industry_update', u.id,
          jsonb_build_object('version', v_cur, 'config', v_before -> 'config'),
          jsonb_build_object('version', u.to_version, 'config', v_after -> 'config', 'via', p_via, 'reason', p_reason, 'undo_until', v_until));
  return jsonb_build_object('update_id', u.id, 'business_id', u.business_id, 'version', u.to_version, 'before_version', v_cur,
                            'via', p_via, 'undo_until', v_until);
end $$;
revoke all on function public.zella_industry_update_apply(uuid, integer, uuid, text, text) from public, anon, authenticated;

-- undo one accepted update within 30 days (internal): the business goes back to the version before it
create or replace function public.zella_industry_update_undo_apply(p_update_id uuid, p_expected_version integer, p_actor uuid, p_via text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare u public.business_industry_updates; v_cur integer; v_new integer; v_before jsonb; v_after jsonb; v_status text;
begin
  select * into u from public.business_industry_updates where id = p_update_id for update;
  if u.id is null then raise exception 'NOT_FOUND'; end if;
  perform 1 from public.businesses where id = u.business_id for update;
  if u.status <> 'accepted' then raise exception 'STALE'; end if;
  if u.undo_until is null or u.undo_until <= now() then raise exception 'UNDO_EXPIRED'; end if;
  v_cur := public.zella_business_industry_version(u.business_id);
  if p_expected_version is distinct from v_cur or v_cur <> u.to_version then raise exception 'STALE'; end if;
  v_before := public.zella_industry_effective_config(u.business_id);
  v_status := case when exists (select 1 from public.business_industry_updates o where o.business_id = u.business_id and o.status = 'available')
                   then 'superseded' else 'available' end;
  -- waiting again, and not applied on its own for at least 30 more days (no back and forth with the job)
  update public.business_industry_updates
     set status = v_status, undone_at = now(), undone_by = p_actor, undo_until = null, due_at = greatest(due_at, now() + interval '30 days')
   where id = u.id;
  v_new := public.zella_business_industry_version(u.business_id);
  v_after := public.zella_industry_effective_config(u.business_id);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (u.business_id, p_actor, 'business.industry_update_undone', 'business_industry_update', u.id,
          jsonb_build_object('version', v_cur, 'config', v_before -> 'config'),
          jsonb_build_object('version', v_new, 'config', v_after -> 'config', 'via', p_via, 'reason', p_reason, 'status', v_status));
  return jsonb_build_object('update_id', u.id, 'business_id', u.business_id, 'version', v_new, 'before_version', v_cur, 'status', v_status);
end $$;
revoke all on function public.zella_industry_update_undo_apply(uuid, integer, uuid, text, text) from public, anon, authenticated;

-- the business app: its owner accepts or undoes (authorized against the business that owns the record, TEN-3)
create or replace function public.zella_business_industry_update_accept(p_update_id uuid, p_expected_version integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_biz uuid;
begin
  if auth.uid() is null then raise exception 'NOT_ALLOWED'; end if;
  if p_update_id is null or p_expected_version is null then raise exception 'INVALID_INPUT'; end if;
  select business_id into v_biz from public.business_industry_updates where id = p_update_id;
  if v_biz is null or not public.zella_has_role(v_biz, array['owner']) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  return public.zella_industry_update_apply(p_update_id, p_expected_version, auth.uid(), 'owner', null);
end $$;
revoke all on function public.zella_business_industry_update_accept(uuid, integer) from public, anon;
grant execute on function public.zella_business_industry_update_accept(uuid, integer) to authenticated, service_role;

create or replace function public.zella_business_industry_update_undo(p_update_id uuid, p_expected_version integer)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_biz uuid;
begin
  if auth.uid() is null then raise exception 'NOT_ALLOWED'; end if;
  if p_update_id is null or p_expected_version is null then raise exception 'INVALID_INPUT'; end if;
  select business_id into v_biz from public.business_industry_updates where id = p_update_id;
  if v_biz is null or not public.zella_has_role(v_biz, array['owner']) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  return public.zella_industry_update_undo_apply(p_update_id, p_expected_version, auth.uid(), 'owner', null);
end $$;
revoke all on function public.zella_business_industry_update_undo(uuid, integer) from public, anon;
grant execute on function public.zella_business_industry_update_undo(uuid, integer) to authenticated, service_role;

-- a Zella Voice admin on the business's behalf, with a written reason (I1)
create or replace function public.zella_admin_industry_update_accept(p_update_id uuid, p_expected_version integer, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  v_actor := public.zella_admin_require('businesses.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_update_id is null or p_expected_version is null then raise exception 'INVALID_INPUT'; end if;
  if v_reason is null or length(v_reason) not between 10 and 500 then raise exception 'REASON_REQUIRED'; end if;
  return public.zella_industry_update_apply(p_update_id, p_expected_version, v_actor, 'admin', v_reason);
end $$;
revoke all on function public.zella_admin_industry_update_accept(uuid, integer, text) from public, anon;
grant execute on function public.zella_admin_industry_update_accept(uuid, integer, text) to authenticated, service_role;

create or replace function public.zella_admin_industry_update_undo(p_update_id uuid, p_expected_version integer, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  v_actor := public.zella_admin_require('businesses.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_update_id is null or p_expected_version is null then raise exception 'INVALID_INPUT'; end if;
  if v_reason is null or length(v_reason) not between 10 and 500 then raise exception 'REASON_REQUIRED'; end if;
  return public.zella_industry_update_undo_apply(p_update_id, p_expected_version, v_actor, 'admin', v_reason);
end $$;
revoke all on function public.zella_admin_industry_update_undo(uuid, integer, text) from public, anon;
grant execute on function public.zella_admin_industry_update_undo(uuid, integer, text) to authenticated, service_role;

-- one business's industry version, updates, reminders and effective configuration: its members, or admins with
-- businesses.view
create or replace function public.zella_business_industry(p_business_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare b public.businesses; v_eff jsonb;
begin
  if p_business_id is null then raise exception 'INVALID_INPUT'; end if;
  if not public.is_business_member(p_business_id) then
    perform public.zella_admin_require('businesses.view');
  end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select * into b from public.businesses where id = p_business_id;
  if b.id is null then raise exception 'NOT_FOUND'; end if;
  v_eff := public.zella_industry_effective_config(b.id);
  return jsonb_build_object(
    'business_id', b.id, 'industry_id', b.industry_id,
    'version', v_eff -> 'version', 'safety_version', v_eff -> 'safety_version',
    'latest_version', (select max(x.version_no) from public.industry_versions x where x.industry_id = b.industry_id and x.status = 'published'),
    'config', v_eff -> 'config', 'customized', v_eff -> 'customized',
    'updates', coalesce((select jsonb_agg(jsonb_build_object(
                 'id', u.id, 'from_version', u.from_version, 'to_version', u.to_version, 'status', u.status, 'created_at', u.created_at,
                 'due_at', u.due_at, 'decided_at', u.decided_at, 'decided_via', u.decided_via, 'undo_until', u.undo_until, 'undone_at', u.undone_at,
                 'reminders', (select coalesce(jsonb_agg(r.days_left order by r.days_left desc), '[]'::jsonb)
                                 from public.business_industry_update_reminders r where r.update_id = u.id)) order by u.to_version desc)
                 from public.business_industry_updates u where u.business_id = b.id and u.industry_id = b.industry_id), '[]'::jsonb));
end $$;
revoke all on function public.zella_business_industry(uuid) from public, anon;
grant execute on function public.zella_business_industry(uuid) to authenticated, service_role;

-- ---- I2: a published version's safety lines to every business of the industry at once (owner only)
create or replace function public.zella_admin_industry_safety_apply_all(p_industry_id uuid, p_section text, p_version integer, p_reason text, p_confirm text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_reason text := nullif(btrim(coalesce(p_reason, '')), ''); pub public.industry_versions; v_live text; v_lines text; v_n integer;
begin
  v_actor := public.zella_admin_require('platform.configure');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if public.zella_admin_role() is distinct from 'zella_owner' then raise exception 'OWNER_ONLY'; end if;
  if p_industry_id is null or p_section is null or p_version is null then raise exception 'INVALID_INPUT'; end if;
  if p_section <> 'safety_rules' then raise exception 'SAFETY_LINES_ONLY'; end if;
  if v_reason is null or length(v_reason) not between 10 and 500 then raise exception 'REASON_REQUIRED'; end if;
  if p_confirm is distinct from 'APPLY TO ALL' then raise exception 'CONFIRMATION_REQUIRED'; end if;
  perform 1 from public.industries where id = p_industry_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select * into pub from public.industry_versions where industry_id = p_industry_id and status = 'published' order by version_no desc limit 1;
  if pub.id is null or pub.version_no <> p_version then raise exception 'STALE'; end if;
  v_lines := pub.config ->> 'safety_rules';
  select c.safety_rules into v_live from public.industry_configurations c where c.industry_id = p_industry_id for update;
  if v_live is not distinct from v_lines then raise exception 'NO_CHANGE'; end if;
  update public.industry_configurations set safety_rules = v_lines, updated_at = now() where industry_id = p_industry_id;
  if not found then insert into public.industry_configurations (industry_id, safety_rules) values (p_industry_id, v_lines); end if;
  insert into public.industry_safety_applications (industry_id, version_no, before_lines, after_lines, reason, applied_by)
  values (p_industry_id, pub.version_no, v_live, v_lines, v_reason, v_actor);
  select count(*) into v_n from public.businesses b where b.industry_id = p_industry_id and b.cancelled_at is null;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (null, v_actor, 'industry.safety_lines_applied_to_all', 'industry', p_industry_id,
          jsonb_build_object('safety_rules', v_live),
          jsonb_build_object('safety_rules', v_lines, 'version', pub.version_no, 'reason', v_reason, 'businesses', v_n));
  return jsonb_build_object('industry_id', p_industry_id, 'version', pub.version_no, 'businesses', v_n, 'live_safety_lines', v_lines);
end $$;
revoke all on function public.zella_admin_industry_safety_apply_all(uuid, text, integer, text, text) from public, anon;
grant execute on function public.zella_admin_industry_safety_apply_all(uuid, text, integer, text, text) to authenticated, service_role;

-- ---- I3: reminders at 30, 14 and 3 days left, then the update applies on its own after 90 days (server only)
create or replace function public.zella_industry_updates_due_batch(p_limit integer) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_lim integer; v_rem integer := 0; v_app integer := 0; r record;
begin
  if p_limit is null or p_limit < 1 then return jsonb_build_object('reminders', 0, 'applied', 0); end if;
  v_lim := least(p_limit, 1000);
  -- one reminder record per band reached (a late run records only the current band); never a message (NN-3)
  with due as (
    select u.id, u.business_id,
           case when u.due_at - now() <= interval '3 days' then 3 when u.due_at - now() <= interval '14 days' then 14 else 30 end as days
      from public.business_industry_updates u
     where u.status = 'available' and u.due_at > now() and u.due_at - now() <= interval '30 days'
     order by u.due_at, u.id
     for update of u skip locked
  )
  insert into public.business_industry_update_reminders (business_id, update_id, days_left)
  select d.business_id, d.id, d.days from due d
   where not exists (select 1 from public.business_industry_update_reminders x where x.update_id = d.id and x.days_left = d.days)
   limit v_lim
  on conflict (update_id, days_left) do nothing;
  get diagnostics v_rem = row_count;
  -- overdue: applied as the business's owner would, keeping its own changes (one transaction each in this batch)
  for r in select u.id, u.business_id from public.business_industry_updates u
             join public.businesses b on b.id = u.business_id and b.industry_id = u.industry_id and b.cancelled_at is null
            where u.status = 'available' and u.due_at <= now()
            order by u.due_at, u.id limit v_lim
            for update of u skip locked loop
    perform public.zella_industry_update_apply(r.id, public.zella_business_industry_version(r.business_id), null, 'automatic', null);
    v_app := v_app + 1;
  end loop;
  return jsonb_build_object('reminders', v_rem, 'applied', v_app);
end $$;
revoke all on function public.zella_industry_updates_due_batch(integer) from public, anon, authenticated;
grant execute on function public.zella_industry_updates_due_batch(integer) to service_role;

-- the timed job, created switched OFF (a separate owner approval switches it on); a re-run never touches it again
do $$ declare v_id bigint; begin
  if to_regnamespace('cron') is not null and not exists (select 1 from cron.job where jobname = 'zella_industry_updates_due') then
    v_id := cron.schedule('zella_industry_updates_due', '23 * * * *', 'select public.zella_industry_updates_due_batch(200)');
    if to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then
      perform cron.alter_job(job_id := v_id, active := false);
    else
      update cron.job set active = false where jobid = v_id;
    end if;
  end if;
end $$;

commit;
