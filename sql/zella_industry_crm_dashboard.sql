-- Zella Voice: the CRM an industry gets, chosen on its page in the admin dashboard (owner, 23 Dec 2026, D-366: the CRM
-- tab mock-up approved; D-354: every industry family uses its UI Kit dashboard; ARCHITECTURE 18.4a.3 and 18.4a.4,
-- REQ-ADM-17, REQ-CRM-IND-05; rules NN-3, NN-6, ARC-2, DB-12, DB-13).
-- Before: which dashboard an industry's CRM uses was written only in the architecture, and the parts of the CRM an
-- industry switches on (industry_configurations.features.capabilities, sql/zella_capabilities.sql) were changed only by SQL.
-- Now:
--   1. industry_configurations.crm_dashboard: one of nine (crm, real-estate, hotel, hospital, school, logistics, pos,
--      ecommerce, projects), a check constraint, never null, 'crm' for an industry nobody chose one for. Filled for the
--      28 industries as 18.4a.3 says, by slug; any other industry gets 'crm'.
--   2. zella_workspace_navigation (the CRM's own read of its industry, members only, unchanged otherwise) also answers
--      'crm_dashboard', so a business's CRM knows its family. No family's own pages are built yet: the CRM keeps today's
--      Home whatever the value (the admin page says so).
--   3. Four functions for the server only (the owner-provision-business edge function calls the first three with the
--      signed in admin as p_actor, after it checked the sign in, two step sign in, platform role and permission):
--      zella_admin_industry_crm(p_actor, p_industry_id): businesses.view. The dashboard, the parts with how many
--        businesses have each on now, which parts switching each one off takes from how many businesses (and on, gives
--        to how many), the version of the parts, how many businesses the industry has.
--      zella_admin_industry_dashboard_set(p_actor, p_industry_id, p_dashboard, p_expected, p_reason): platform.configure;
--        INVALID_DASHBOARD, REASON_REQUIRED (10 to 500 characters), STALE when it isn't the one the page showed.
--      zella_admin_industry_part_set(p_actor, p_industry_id, p_part, p_enabled, p_expected_version, p_expected_losing,
--        p_reason): platform.configure; UNKNOWN_PART, REASON_REQUIRED, STALE when the parts changed since the page read
--        them, PART_NEEDS when the part it needs is off, COUNT_CHANGED when more businesses would lose something than the
--        page said. Each change writes one audit row with before, after, the reason and how many businesses it reaches.
--      zella_admin_industry_part_counts(p_industry_id, p_def): how many of its businesses have each part on under p_def.
--   A part switched off for an industry stays optional, never unsupported, so a business that chose it itself
--   (business_capabilities) keeps it, and any business may still switch it on in its own Settings. business_capabilities
--   is only read here. Nothing already recorded is deleted.
--   4. US spelling in the industries' starting records (industry_crm_presets): 18 labels in British spelling (Colour
--      cards, Enrolments, Enquiries, Labour cost, Travellers, Fortnightly, Cancelled, ...) become US spelling, only where a
--      label is exactly the old one. Keys never change. A business's own records (crm_record_types) are its own copy and
--      are not touched: zella_apply_crm_preset never rewrites the name, status or option of a record type a business
--      already has. The presets before the change are kept in zella_text_archive.
-- Version guard: zella_workspace_navigation is production's (bd91ba9c832b5ac91080d8d63010149e, 23 Dec 2026) or this file's;
-- the four functions absent or this file's. Production's original in zella_function_archive. Read committed, the
-- zella_schema_change lock, at most 3 seconds waiting for a table. Safe to run twice: a second run changes no choice made since.
-- Tests: tests/industry_crm_dashboard/run.sh. Rollback: sql/rollback/zella_industry_crm_dashboard_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
set local lock_timeout = '3s';
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  v_nav constant text := 'public.zella_workspace_navigation(uuid)';
  f record; v_live text; d text;
  mine constant jsonb := '{
    "public.zella_admin_industry_part_counts(uuid,jsonb)": "9a65e933214d4668286846f5fd9cb72d",
    "public.zella_admin_industry_crm(uuid,uuid)": "947afada3ac04ac44a350ec386630fc0",
    "public.zella_admin_industry_dashboard_set(uuid,uuid,text,text,text)": "814b2e75f5040d0d2c8f3610b42d20b9",
    "public.zella_admin_industry_part_set(uuid,uuid,text,boolean,text,jsonb,text)": "dd67583c2c96fe2896881b6455c5f5ef"
  }';
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.zella_text_archive') is null
     or to_regclass('public.industry_configurations') is null or to_regclass('public.industry_crm_presets') is null
     or to_regclass('public.business_capabilities') is null or to_regprocedure('public.zella_capability_catalog()') is null
     or to_regprocedure('public.zella_actor_can(uuid,text)') is null
     or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null or to_regprocedure(v_nav) is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  d := pg_get_functiondef(v_nav::regprocedure); v_live := md5(d);
  if v_live not in ('bd91ba9c832b5ac91080d8d63010149e', 'd62b6e6527b9920c98d4928d3aea04e4') then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', v_nav, v_live;
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
  if v_live = 'bd91ba9c832b5ac91080d8d63010149e' then
    delete from public.zella_function_archive where migration = 'zella_industry_crm_dashboard' and signature = v_nav;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_industry_crm_dashboard', v_nav, d, v_live);
  end if;
end $$;

-- ===================================================== 1. the dashboard, filled from ARCHITECTURE 18.4a.3 (first run only)
do $$
begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industry_configurations' and column_name = 'crm_dashboard') then
    if not exists (select 1 from pg_constraint where conrelid = 'public.industry_configurations'::regclass and conname = 'industry_configurations_crm_dashboard_check') then
      raise exception 'VERSION_MISMATCH: industry_configurations.crm_dashboard exists without this file''s check';
    end if;
    return;
  end if;
  alter table public.industry_configurations add column crm_dashboard text not null default 'crm'
    constraint industry_configurations_crm_dashboard_check
    check (crm_dashboard in ('crm', 'real-estate', 'hotel', 'hospital', 'school', 'logistics', 'pos', 'ecommerce', 'projects'));
  comment on column public.industry_configurations.crm_dashboard is
    'The UI Kit dashboard this industry''s CRM uses (D-354, ARCHITECTURE 18.4a.4). Changed only by zella_admin_industry_dashboard_set.';
  update public.industry_configurations c set crm_dashboard = d.dashboard
    from public.industries i join (values
      ('plumbing', 'logistics'), ('electrical', 'logistics'), ('hvac', 'logistics'), ('home-services', 'logistics'),
      ('pest-control', 'logistics'), ('landscaping-lawn-care', 'logistics'), ('cleaning-services', 'logistics'), ('automotive', 'logistics'),
      ('real-estate', 'real-estate'), ('property-management', 'real-estate'),
      ('hospitality', 'hotel'), ('travel', 'hotel'),
      ('healthcare', 'hospital'), ('dental', 'hospital'), ('pet-care-veterinary', 'hospital'),
      ('education', 'school'), ('childcare', 'school'), ('fitness', 'school'),
      ('restaurant', 'pos'), ('ecommerce', 'ecommerce'),
      ('legal', 'projects'), ('financial-services', 'projects'), ('insurance', 'projects'), ('professional-services', 'projects'),
      ('beauty-salon', 'crm'), ('spa-wellness', 'crm'), ('photography-events', 'crm'), ('other', 'crm')) d(slug, dashboard) on d.slug = i.slug
   where c.industry_id = i.id;
end $$;

-- ===================================================== 2. the CRM's own read says which dashboard
create or replace function public.zella_workspace_navigation(p_business_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $function$
declare b public.businesses; v_role text;
begin
  select m.role into v_role from public.business_members m
   where m.business_id = p_business_id and m.user_id = auth.uid() and m.status = 'active';
  if auth.uid() is null or v_role is null then raise exception 'NOT_ALLOWED'; end if;
  select * into b from public.businesses where id = p_business_id;

  return jsonb_build_object(
    'business_id', b.id,
    'role', v_role,
    'industry', (select jsonb_build_object('id', i.id, 'slug', i.slug, 'name', i.name) from public.industries i where i.id = b.industry_id),
    'configured', exists (select 1 from public.industries i join public.industry_configurations ic on ic.industry_id = i.id where i.id = b.industry_id),
    -- the UI Kit dashboard of its industry (D-354); 'crm' without a configuration
    'crm_dashboard', coalesce((select ic.crm_dashboard from public.industry_configurations ic where ic.industry_id = b.industry_id), 'crm'),
    'operations_label', (select coalesce(nullif(ic.features ->> 'operations_label', ''), i.name || ' operations')
                           from public.industries i left join public.industry_configurations ic on ic.industry_id = i.id where i.id = b.industry_id),
    'terminology', coalesce((select ic.terminology from public.industry_configurations ic where ic.industry_id = b.industry_id), '{}'::jsonb)
                   || coalesce(b.terminology_overrides, '{}'::jsonb),
    'modules', coalesce((
        select jsonb_agg(jsonb_build_object('slug', im.slug, 'name', im.name, 'available', im.is_active,
                 'enabled', coalesce(bm.enabled, false) and im.is_active) order by im.slug)
          from public.industry_modules im
          left join public.business_modules bm on bm.module_id = im.id and bm.business_id = b.id
         where im.industry_id = b.industry_id), '[]'::jsonb),
    'record_types', coalesce((
        select jsonb_agg(jsonb_build_object('key', t.key, 'singular', t.singular, 'plural', t.plural, 'icon', t.icon,
                 'enabled', t.enabled, 'position', t.position, 'preset', t.preset_key) order by t.position, t.plural)
          from public.crm_record_types t where t.business_id = b.id), '[]'::jsonb),
    'capabilities', public.zella_capabilities(b.id),
    'location', nullif(concat_ws(', ', nullif(b.city, ''), nullif(b.state, ''), nullif(b.country, '')), ''),
    'logo_url', b.logo_url,
    'phone', (select p.e164 from public.business_phone_numbers p where p.business_id = b.id and p.status = 'active' order by p.created_at limit 1)
  );
end $function$;

-- ===================================================== 3. read and change it from the admin dashboard
-- How many of the industry's businesses have each part on under a definition {on, optional}: the same rule as
-- zella_capability_on (supported, the business's own choice before the industry's, the part it needs on too).
create or replace function public.zella_admin_industry_part_counts(p_industry_id uuid, p_def jsonb)
returns jsonb language sql stable security definer set search_path = public as $fn$
  with part as (
    select c.key as part, c.value ->> 'needs' as needs, coalesce(p_def -> 'on', '[]') ? c.key as is_on,
           coalesce(p_def -> 'on', '[]') ? c.key or coalesce(p_def -> 'optional', '[]') ? c.key as supported
      from jsonb_each(public.zella_capability_catalog()) c),
  one as (
    select b.id, p.part, p.needs, p.supported and coalesce(bc.enabled, p.is_on) as enabled
      from public.businesses b cross join part p
      left join public.business_capabilities bc on bc.business_id = b.id and bc.capability = p.part
     where b.industry_id = p_industry_id)
  select coalesce((select jsonb_object_agg(p.part, (select count(*) from one o left join one n on n.id = o.id and n.part = o.needs
                      where o.part = p.part and o.enabled and (o.needs is null or n.enabled))) from part p), '{}'::jsonb);
$fn$;

create or replace function public.zella_admin_industry_crm(p_actor uuid, p_industry_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $fn$
declare v_dash text; v_features jsonb; v_def jsonb; v_now jsonb; v_then jsonb; v_parts jsonb := '[]'; v_name text; c record; v_on boolean;
begin
  if p_actor is null or not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  select i.name, coalesce(ic.crm_dashboard, 'crm'), coalesce(ic.features, '{}') into v_name, v_dash, v_features
    from public.industries i left join public.industry_configurations ic on ic.industry_id = i.id where i.id = p_industry_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  -- without its own list an industry has the standard one (zella_capabilities)
  v_def := coalesce(v_features -> 'capabilities', '{"on": ["scheduling","checkins","waitlist","money"], "optional": []}'::jsonb);
  v_now := public.zella_admin_industry_part_counts(p_industry_id, v_def);
  for c in select e.key, e.value from jsonb_each(public.zella_capability_catalog()) e order by (e.value ->> 'order')::int loop
    v_on := coalesce(v_def -> 'on', '[]') ? c.key;
    v_then := public.zella_admin_industry_part_counts(p_industry_id, jsonb_build_object(
      'on', case when v_on then (v_def -> 'on') - c.key else coalesce(v_def -> 'on', '[]') || to_jsonb(c.key) end,
      'optional', case when v_on then (coalesce(v_def -> 'optional', '[]') - c.key) || to_jsonb(c.key) else coalesce(v_def -> 'optional', '[]') - c.key end));
    v_parts := v_parts || jsonb_build_object('key', c.key, 'needs', c.value ->> 'needs', 'on', v_on, 'businesses', (v_now ->> c.key)::int,
      -- what switching this part changes: part -> how many businesses lose it (when on now) or get it (when off now)
      'change', coalesce((select jsonb_object_agg(k, abs((v_then ->> k)::int - (v_now ->> k)::int)) from jsonb_object_keys(v_now) k
                           where v_then ->> k <> v_now ->> k), '{}'::jsonb));
  end loop;
  return jsonb_build_object('industry_id', p_industry_id, 'dashboard', v_dash, 'parts', v_parts, 'version', md5(v_def::text),
    'operations_label', coalesce(nullif(v_features ->> 'operations_label', ''), v_name || ' operations'),
    'businesses', (select count(*) from public.businesses b where b.industry_id = p_industry_id),
    'can_edit', public.zella_actor_can(p_actor, 'platform.configure'));
end $fn$;

create or replace function public.zella_admin_industry_dashboard_set(p_actor uuid, p_industry_id uuid, p_dashboard text, p_expected text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $fn$
declare v_cfg uuid; v_old text; v_n integer; v_reason text := btrim(coalesce(p_reason, ''));
begin
  if p_actor is null or not public.zella_actor_can(p_actor, 'platform.configure') then raise exception 'NOT_ALLOWED'; end if;
  if p_dashboard is null or p_dashboard not in ('crm', 'real-estate', 'hotel', 'hospital', 'school', 'logistics', 'pos', 'ecommerce', 'projects') then
    raise exception 'INVALID_DASHBOARD';
  end if;
  if length(v_reason) not between 10 and 500 then raise exception 'REASON_REQUIRED'; end if;
  select id, crm_dashboard into v_cfg, v_old from public.industry_configurations where industry_id = p_industry_id for update;
  if v_cfg is null then raise exception 'NOT_FOUND'; end if;
  if v_old is distinct from p_expected then raise exception 'STALE'; end if;
  select count(*) into v_n from public.businesses where industry_id = p_industry_id;
  if v_old = p_dashboard then
    return jsonb_build_object('industry_id', p_industry_id, 'dashboard', v_old, 'previous', v_old, 'businesses', v_n, 'changed', false);
  end if;
  update public.industry_configurations set crm_dashboard = p_dashboard, updated_at = now() where id = v_cfg;
  perform public.zella_actor_audit(p_actor, 'industry.crm_dashboard_set', 'industry', p_industry_id, null,
    jsonb_build_object('crm_dashboard', v_old), jsonb_build_object('crm_dashboard', p_dashboard, 'reason', v_reason, 'businesses', v_n));
  return jsonb_build_object('industry_id', p_industry_id, 'dashboard', p_dashboard, 'previous', v_old, 'businesses', v_n, 'changed', true);
end $fn$;

create or replace function public.zella_admin_industry_part_set(p_actor uuid, p_industry_id uuid, p_part text, p_enabled boolean,
  p_expected_version text, p_expected_losing jsonb, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $fn$
declare v_cfg uuid; v_features jsonb; v_def jsonb; v_new jsonb; v_now jsonb; v_then jsonb; v_change jsonb; v_needs text;
        v_reason text := btrim(coalesce(p_reason, ''));
begin
  if p_actor is null or not public.zella_actor_can(p_actor, 'platform.configure') then raise exception 'NOT_ALLOWED'; end if;
  if p_part is null or not public.zella_capability_catalog() ? p_part or p_enabled is null then raise exception 'UNKNOWN_PART'; end if;
  if length(v_reason) not between 10 and 500 then raise exception 'REASON_REQUIRED'; end if;
  select id, coalesce(features, '{}') into v_cfg, v_features from public.industry_configurations where industry_id = p_industry_id for update;
  if v_cfg is null then raise exception 'NOT_FOUND'; end if;
  v_def := coalesce(v_features -> 'capabilities', '{"on": ["scheduling","checkins","waitlist","money"], "optional": []}'::jsonb);
  if md5(v_def::text) is distinct from p_expected_version then raise exception 'STALE'; end if;
  if (coalesce(v_def -> 'on', '[]') ? p_part) = p_enabled then
    return jsonb_build_object('industry_id', p_industry_id, 'part', p_part, 'on', p_enabled, 'version', md5(v_def::text), 'change', '{}'::jsonb, 'changed', false);
  end if;
  v_needs := public.zella_capability_catalog() #>> array[p_part, 'needs'];
  if p_enabled and v_needs is not null and not coalesce(v_def -> 'on', '[]') ? v_needs then raise exception 'PART_NEEDS'; end if;
  -- off is optional, never unsupported: a business that chose it itself keeps it
  v_new := v_def || case when p_enabled
    then jsonb_build_object('on', coalesce(v_def -> 'on', '[]') || to_jsonb(p_part), 'optional', coalesce(v_def -> 'optional', '[]') - p_part)
    else jsonb_build_object('on', (v_def -> 'on') - p_part, 'optional', (coalesce(v_def -> 'optional', '[]') - p_part) || to_jsonb(p_part)) end;
  v_now := public.zella_admin_industry_part_counts(p_industry_id, v_def);
  v_then := public.zella_admin_industry_part_counts(p_industry_id, v_new);
  select coalesce(jsonb_object_agg(k, abs((v_then ->> k)::int - (v_now ->> k)::int)), '{}'::jsonb) into v_change
    from jsonb_object_keys(v_now) k where v_then ->> k <> v_now ->> k;
  -- never more than the admin was shown (as Modules does, CFG-01)
  if not p_enabled and exists (select 1 from jsonb_each_text(v_change) x
       where x.value::int > case when p_expected_losing ->> x.key ~ '^[0-9]{1,9}$' then (p_expected_losing ->> x.key)::int else 0 end) then
    raise exception 'COUNT_CHANGED';
  end if;
  update public.industry_configurations set features = v_features || jsonb_build_object('capabilities', v_new), updated_at = now() where id = v_cfg;
  perform public.zella_actor_audit(p_actor, 'industry.crm_part_set', 'industry', p_industry_id, null,
    jsonb_build_object('part', p_part, 'capabilities', v_def),
    jsonb_build_object('part', p_part, 'on', p_enabled, 'capabilities', v_new, 'reason', v_reason,
      case when p_enabled then 'businesses_getting' else 'businesses_losing' end, v_change));
  return jsonb_build_object('industry_id', p_industry_id, 'part', p_part, 'on', p_enabled, 'version', md5(v_new::text), 'change', v_change, 'changed', true);
end $fn$;

revoke all on function public.zella_admin_industry_part_counts(uuid,jsonb) from public, anon, authenticated;
revoke all on function public.zella_admin_industry_crm(uuid,uuid) from public, anon, authenticated;
revoke all on function public.zella_admin_industry_dashboard_set(uuid,uuid,text,text,text) from public, anon, authenticated;
revoke all on function public.zella_admin_industry_part_set(uuid,uuid,text,boolean,text,jsonb,text) from public, anon, authenticated;
grant execute on function public.zella_admin_industry_part_counts(uuid,jsonb) to service_role;
grant execute on function public.zella_admin_industry_crm(uuid,uuid) to service_role;
grant execute on function public.zella_admin_industry_dashboard_set(uuid,uuid,text,text,text) to service_role;
grant execute on function public.zella_admin_industry_part_set(uuid,uuid,text,boolean,text,jsonb,text) to service_role;

-- ===================================================== 4. US spelling in the industries' starting records
create function pg_temp.us(p text) returns text language sql immutable as $fn$
  select coalesce('{"Colour card": "Color card", "Colour cards": "Color cards", "Enrolment": "Enrollment", "Enrolments": "Enrollments",
    "Enquiry": "Inquiry", "Enquiries": "Inquiries", "Administrative enquiry": "Administrative inquiry", "Administrative enquiries": "Administrative inquiries",
    "Trial or enquiry": "Trial or inquiry", "Trials and enquiries": "Trials and inquiries", "Group or event enquiry": "Group or event inquiry",
    "Group and event enquiries": "Group and event inquiries", "Event or catering enquiry": "Event or catering inquiry",
    "Open for enquiries": "Open for inquiries", "Labour cost": "Labor cost", "Travellers": "Travelers", "Fortnightly": "Every 2 weeks",
    "Cancelled": "Canceled"}'::jsonb ->> p, p);
$fn$;
-- one label of an object, only when it is there
create function pg_temp.us_key(p jsonb, k text) returns jsonb language sql immutable as $fn$
  select case when jsonb_typeof(p -> k) = 'string' then jsonb_set(p, array[k], to_jsonb(pg_temp.us(p ->> k))) else p end;
$fn$;
create function pg_temp.us_config(p jsonb) returns jsonb language sql immutable as $fn$
  select case when jsonb_typeof(p -> 'types') <> 'array' or p -> 'types' is null then p else jsonb_set(p, '{types}', coalesce((
    select jsonb_agg(
      pg_temp.us_key(pg_temp.us_key(pg_temp.us_key(t, 'singular'), 'plural'), 'title_label')
      || case when jsonb_typeof(t -> 'fields') = 'array' then jsonb_build_object('fields', coalesce((
           select jsonb_agg(pg_temp.us_key(f, 'label') || case when jsonb_typeof(f -> 'options') = 'array' then jsonb_build_object('options', coalesce((
             select jsonb_agg(case when jsonb_typeof(o) = 'string' then to_jsonb(pg_temp.us(o #>> '{}')) else o end order by oi) from jsonb_array_elements(f -> 'options') with ordinality x(o, oi)), '[]')) else '{}' end order by fi)
             from jsonb_array_elements(t -> 'fields') with ordinality y(f, fi)), '[]')) else '{}' end
      || case when jsonb_typeof(t -> 'statuses') = 'array' then jsonb_build_object('statuses', coalesce((
           select jsonb_agg(pg_temp.us_key(s, 'label') order by si) from jsonb_array_elements(t -> 'statuses') with ordinality z(s, si)), '[]')) else '{}' end
      order by ti) from jsonb_array_elements(p -> 'types') with ordinality w(t, ti)), '[]')) end;
$fn$;
do $$
begin
  -- once: a second run leaves whatever an admin wrote since
  if exists (select 1 from public.zella_text_archive where migration = 'zella_industry_crm_dashboard') then return; end if;
  lock table public.industry_crm_presets in share row exclusive mode;
  insert into public.zella_text_archive (migration, tbl, row_key, col, old_value)
  select 'zella_industry_crm_dashboard', 'industry_crm_presets', p.key, 'config', p.config::text
    from public.industry_crm_presets p where p.config is distinct from pg_temp.us_config(p.config);
  update public.industry_crm_presets p set config = pg_temp.us_config(p.config), updated_at = clock_timestamp()
   where p.config is distinct from pg_temp.us_config(p.config);
  -- and as this file left them, so the rollback can tell a preset an admin has saved since
  insert into public.zella_text_archive (migration, tbl, row_key, col, old_value)
  select a.migration, a.tbl, a.row_key, 'config_after', p.config::text
    from public.zella_text_archive a join public.industry_crm_presets p on p.key = a.row_key
   where a.migration = 'zella_industry_crm_dashboard' and a.tbl = 'industry_crm_presets' and a.col = 'config';
end $$;
drop function pg_temp.us_config(jsonb); drop function pg_temp.us_key(jsonb, text); drop function pg_temp.us(text);

do $$
declare f record;
  mine constant jsonb := '{
    "public.zella_workspace_navigation(uuid)": "d62b6e6527b9920c98d4928d3aea04e4",
    "public.zella_admin_industry_part_counts(uuid,jsonb)": "9a65e933214d4668286846f5fd9cb72d",
    "public.zella_admin_industry_crm(uuid,uuid)": "947afada3ac04ac44a350ec386630fc0",
    "public.zella_admin_industry_dashboard_set(uuid,uuid,text,text,text)": "814b2e75f5040d0d2c8f3610b42d20b9",
    "public.zella_admin_industry_part_set(uuid,uuid,text,boolean,text,jsonb,text)": "dd67583c2c96fe2896881b6455c5f5ef"
  }';
begin
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then raise exception 'VERSION_MISMATCH: % isn''t what this file means to create (%)', f.sig, md5(pg_get_functiondef(f.sig::regprocedure)); end if;
  end loop;
end $$;
commit;
