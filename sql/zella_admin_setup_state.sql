-- Zella Voice: the Setup builder's one read (admin redesign, screen 3; docs/admin/SETUP_BACKEND_MAP.md).
--   zella_admin_setup_state(p_business_id uuid): every setup step's saved values, the setup progress, the readiness
--     ladder and the go-live checks of one business, in one database read. Read only: it writes nothing, not even an
--     audit row (what setup_load reads today in 15 queries over 10 round trips, plus the separate plan and readiness reads). No file paths, links, prices, the
--     inbound email token or the creation key.
--     Answer (jsonb):
--       businessId, generatedAt,
--       business      { id, name, legal_name, industry_id, industry_name, industry_slug, email, phone, website,
--                       address_line_1, address_line_2, city, state, postal_code, country, timezone, description,
--                       onboarding_status, is_active, suspended_at, cancel_at, cancelled_at, created_at, updated_at }
--       progress      { status (onboarding_status), locked (testing, ready or active: the industry can't change),
--                       steps: [{ step, status, error, updated_at }] (provisioning_steps, by step) }
--       owner         { invitation: { id, email, owner_name, status, invited_at, accepted_at, expires_at, last_error }
--                       or null (the newest owner invitation that isn't revoked), phone (setup_data.owner.phone) }
--       documents     { rows: [{ id, kind, file_name, mime_type, size_bytes, status, review_note, review_checks,
--                       created_at, reviewed_at }] (replaced copies left out, newest first, at most 50),
--                       missing: [required kinds with no copy waiting or verified] }
--       hours         [{ weekday (0 = Sunday), opens, closes }]
--       operations    setup_data.operations or null
--       team          { total (active members), rows: [{ id, name, title, phone, email }] (at most 200, in order) }
--       terminology   { industry (industry_configurations.terminology), overrides (businesses.terminology_overrides) }
--       modules       [{ id, name, slug, description, enabled }] (the industry's active modules)
--       receptionist  { agentId, name, status ("missing" when none), personality, tone, capabilities, knowledgeBase,
--                       escalationRules, appointmentRules, voiceConfig }
--       integrations  setup_data.integrations or null
--       spam          the spam_settings row without business_id and updated_by, or null
--       automations   [{ id, trigger_type, name, description, status, trigger_config }] (by name, at most 200)
--       dailyReport   { enabled, local_hour, recipient_roles, period } or null
--       plan          { saved, version } (no price or allowance, as zella_setup_plan_saved)
--       readiness     zella_business_readiness(p_business_id) as it is ({ state, checks })
--       goLive        { ready, invitation (what finishing would do with the owner invitation: missing, expired,
--                       accepted, sent or send), checks: [{ key, ok, detail }] } with the keys not_cancelled,
--                       not_suspended, owner_invitation, name, industry, hours, documents, plan, fallback_number: the
--                       same checks setup_finish makes from saved data (owner_invite.ts finishSetupWith and
--                       setupProblems, index.ts finishSetup). The app address (ZELLA_APP_URL) is a server setting,
--                       checked only when setup is finished.
--     Refusals (DB-12): NOT_ALLOWED, MFA_REQUIRED, NOT_FOUND.
-- Who: signed in platform admins with businesses.view (the permission of setup_load) and a two step sign in
-- (zella_admin_require, and a session verified with a code checked here itself; SEC-5, SEC-9). Not callable signed out.
-- Business members never get it.
-- Needs zella_business_readiness (sql/zella_readiness.sql) and zella_admin_require. It checks the two step sign in
-- from the session itself (aal2 for every admin, as sql/zella_admin_mfa.sql requires), so it stays strict whatever
-- version of zella_mfa_satisfied is installed, including the older one a rollback of zella_admin_mfa.sql puts back. Nothing
-- existing is replaced; setup_load keeps working (DB-6). The function must be absent or exactly this file's version,
-- otherwise VERSION_MISMATCH and nothing changes. Safe to run twice.
-- Speed: every lookup is one business's rows through an existing index (business_id); tests/admin_setup_state/run.sh
-- times it among 1,000 businesses.
-- Needs the owner's approval before it is applied to production. Rollback: sql/rollback/zella_admin_setup_state_rollback.sql.
-- Tests: tests/admin_setup_state/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; known constant jsonb := '{
  "public.zella_admin_setup_state(uuid)": "79b7543c6844aa81db97abb6d56bad5e",
  "public.zella_admin_setup_resume(uuid[])": "2ef612d341bd6ceca97c4c1e2e63fa17"
}';
begin
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_business_readiness(uuid)') is null then
    raise exception 'VERSION_MISMATCH: zella_admin_require or zella_business_readiness is missing';
  end if;
  if to_regclass('public.business_verification_documents') is null or to_regclass('public.provisioning_steps') is null
     or to_regclass('public.business_plans') is null or to_regclass('public.spam_settings') is null
     or to_regclass('public.business_report_schedules') is null then
    raise exception 'VERSION_MISMATCH: a setup table is missing';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null then
      if md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
        raise exception 'VERSION_MISMATCH: a different % already exists', s;
      end if;
    end if;
  end loop;
end $$;

create or replace function public.zella_admin_setup_state(p_business_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  b public.businesses;
  v_industry public.industries;
  v_agent public.ai_agents;
  v_config public.ai_agent_configs;
  v_inv public.business_invitations;
  v_invitation text;
  v_missing text[];
  v_open_days int;
  v_plan int;
  v_fallback text;
  v_forward text;
  v_checks jsonb;
begin
  perform public.zella_admin_require('businesses.view');
  -- every admin needs a session verified with a code: checked here, never through a helper a rollback can weaken
  if coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2' then raise exception 'MFA_REQUIRED'; end if;
  select * into b from public.businesses where id = p_business_id;
  if b.id is null then raise exception 'NOT_FOUND'; end if;
  select * into v_industry from public.industries where id = b.industry_id;
  select * into v_agent from public.ai_agents where business_id = b.id and agent_type = 'receptionist'
   order by is_default desc, created_at limit 1;
  if v_agent.id is not null then select * into v_config from public.ai_agent_configs where agent_id = v_agent.id; end if;
  select * into v_inv from public.business_invitations where business_id = b.id and role = 'owner' and status <> 'revoked'
   order by created_at desc limit 1;

  -- the go-live facts, as setup_finish reads them
  v_invitation := case when v_inv.id is null then 'missing'
                       when v_inv.status = 'accepted' then 'accepted'
                       when v_inv.status = 'sent' and v_inv.expires_at is not null and v_inv.expires_at <= now() then 'expired'
                       when v_inv.status = 'sent' then 'sent'
                       else 'send' end;
  v_missing := array(select k from unnest(array['business_registration','owner_identity']) k
                      where not exists (select 1 from public.business_verification_documents d
                                         where d.business_id = b.id and d.kind = k and d.status in ('pending_review','verified'))
                      order by k);
  select count(distinct weekday) into v_open_days from public.business_hours where business_id = b.id;
  select max(version) into v_plan from public.business_plans where business_id = b.id;
  -- the fallback number calls are routed to (the receptionist's rules), dialable as written and not the forwarded line
  -- (setup_sync.ts toE164 and sameLine)
  select case when raw like '+%' then case when digits ~ '^[1-9][0-9]{7,14}$' then '+' || digits end
              when digits ~ '^[2-9][0-9]{9}$' then '+1' || digits
              when digits ~ '^1[2-9][0-9]{9}$' then '+' || digits end
    into v_fallback
    from (select btrim(v) as raw, regexp_replace(btrim(v), '\D', '', 'g') as digits
            from (select case when jsonb_typeof(v_config.escalation_rules -> 'fallback_number') = 'string'
                              then v_config.escalation_rules ->> 'fallback_number' end as v) x) y;
  select case when raw like '+%' then case when digits ~ '^[1-9][0-9]{7,14}$' then '+' || digits end
              when digits ~ '^[2-9][0-9]{9}$' then '+1' || digits
              when digits ~ '^1[2-9][0-9]{9}$' then '+' || digits end
    into v_forward
    from (select btrim(v) as raw, regexp_replace(btrim(v), '\D', '', 'g') as digits
            from (select case when jsonb_typeof(b.setup_data #> '{integrations,phone,forward_from}') = 'string'
                              then b.setup_data #>> '{integrations,phone,forward_from}' end as v) x) y;
  if v_fallback is not null and v_fallback is not distinct from v_forward then v_fallback := null; end if;

  v_checks := jsonb_build_array(
    jsonb_build_object('key', 'not_cancelled', 'ok', b.cancelled_at is null,
                       'detail', case when b.cancelled_at is null then 'Not cancelled' else 'This business has been cancelled' end),
    jsonb_build_object('key', 'not_suspended', 'ok', b.suspended_at is null,
                       'detail', case when b.suspended_at is null then 'Not suspended' else 'Suspended: reactivate it before finishing setup' end),
    jsonb_build_object('key', 'owner_invitation', 'ok', v_invitation not in ('missing', 'expired'),
                       'detail', case v_invitation when 'missing' then 'Add the business owner on the Owner step'
                                                   when 'expired' then 'The owner''s invitation link has expired: resend it'
                                                   when 'accepted' then 'The owner has joined'
                                                   when 'sent' then 'Invitation sent'
                                                   else 'The invitation is sent when setup is finished' end),
    jsonb_build_object('key', 'name', 'ok', coalesce(btrim(b.name), '') <> '', 'detail', case when coalesce(btrim(b.name), '') <> '' then 'Business name saved' else 'Save the business name' end),
    jsonb_build_object('key', 'industry', 'ok', b.industry_id is not null, 'detail', case when b.industry_id is not null then 'Industry saved' else 'Choose the industry' end),
    jsonb_build_object('key', 'hours', 'ok', v_open_days >= 1,
                       'detail', case when v_open_days >= 1 then 'Opening hours saved for ' || v_open_days || ' day' || case when v_open_days = 1 then '' else 's' end
                                      else 'Save opening hours for at least one day (Hours & services)' end),
    jsonb_build_object('key', 'documents', 'ok', cardinality(v_missing) = 0,
                       'detail', case when cardinality(v_missing) = 0 then 'Required documents uploaded'
                                      else 'Upload ' || array_to_string(v_missing, ', ') end, 'missing', to_jsonb(v_missing)),
    jsonb_build_object('key', 'plan', 'ok', v_plan is not null,
                       'detail', case when v_plan is not null then 'Plan saved (version ' || v_plan || ')' else 'A billing admin reviews and saves the plan (Plan & pricing)' end),
    jsonb_build_object('key', 'fallback_number', 'ok', v_fallback is not null,
                       'detail', case when v_fallback is not null then 'Fallback number saved'
                                      else 'Save the fallback number, where calls go when the AI receptionist can''t take them (Phone & integrations)' end));

  return jsonb_build_object(
    'businessId', b.id,
    'generatedAt', now(),
    'business', jsonb_build_object('id', b.id, 'name', b.name, 'legal_name', b.legal_name, 'industry_id', b.industry_id,
      'industry_name', v_industry.name, 'industry_slug', v_industry.slug, 'email', b.email, 'phone', b.phone, 'website', b.website,
      'address_line_1', b.address_line_1, 'address_line_2', b.address_line_2, 'city', b.city, 'state', b.state,
      'postal_code', b.postal_code, 'country', b.country, 'timezone', b.timezone, 'description', b.description,
      'onboarding_status', b.onboarding_status, 'is_active', b.is_active, 'suspended_at', b.suspended_at,
      'cancel_at', b.cancel_at, 'cancelled_at', b.cancelled_at, 'created_at', b.created_at, 'updated_at', b.updated_at),
    'progress', jsonb_build_object('status', b.onboarding_status, 'locked', coalesce(b.onboarding_status in ('testing', 'ready', 'active'), false),
      'steps', coalesce((select jsonb_agg(jsonb_build_object('step', p.step, 'status', p.status, 'error', p.error, 'updated_at', p.updated_at) order by p.step)
                           from public.provisioning_steps p where p.business_id = b.id), '[]'::jsonb)),
    'owner', jsonb_build_object(
      'invitation', case when v_inv.id is null then null else jsonb_build_object('id', v_inv.id, 'email', v_inv.email,
        'owner_name', v_inv.owner_name, 'status', v_inv.status, 'invited_at', v_inv.invited_at, 'accepted_at', v_inv.accepted_at,
        'expires_at', v_inv.expires_at, 'last_error', v_inv.last_error) end,
      'phone', case when jsonb_typeof(b.setup_data #> '{owner,phone}') = 'string' then b.setup_data #>> '{owner,phone}' end),
    'documents', jsonb_build_object(
      'rows', coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'kind', d.kind, 'file_name', d.file_name, 'mime_type', d.mime_type,
                 'size_bytes', d.size_bytes, 'status', d.status, 'review_note', d.review_note,
                 'review_checks', to_jsonb(d) -> 'review_checks', 'created_at', d.created_at, 'reviewed_at', d.reviewed_at)
                 order by d.created_at desc, d.id)
               from (select * from public.business_verification_documents x where x.business_id = b.id and x.status <> 'replaced'
                      order by x.created_at desc, x.id limit 50) d), '[]'::jsonb),
      'missing', to_jsonb(v_missing)),
    'hours', coalesce((select jsonb_agg(jsonb_build_object('weekday', h.weekday, 'opens', h.opens, 'closes', h.closes) order by h.weekday, h.opens)
                         from (select * from public.business_hours where business_id = b.id order by weekday, opens limit 100) h), '[]'::jsonb),
    'operations', case when jsonb_typeof(b.setup_data -> 'operations') = 'object' then b.setup_data -> 'operations' end,
    'team', jsonb_build_object(
      'total', (select count(*) from public.staff_members where business_id = b.id and is_active),
      'rows', coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'name', s.name, 'title', s.title, 'phone', s.phone, 'email', s.email)
                          order by s.sort_order, s.name, s.id)
                          from (select * from public.staff_members where business_id = b.id and is_active
                                 order by sort_order, name, id limit 200) s), '[]'::jsonb)),
    'terminology', jsonb_build_object(
      'industry', coalesce((select c.terminology from public.industry_configurations c where c.industry_id = b.industry_id), '{}'::jsonb),
      'overrides', coalesce(b.terminology_overrides, '{}'::jsonb)),
    'modules', coalesce((select jsonb_agg(jsonb_build_object('id', m.id, 'name', m.name, 'slug', m.slug, 'description', m.description,
                           'enabled', coalesce((select bm.enabled from public.business_modules bm where bm.business_id = b.id and bm.module_id = m.id), false))
                           order by m.name, m.id)
                           from (select * from public.industry_modules where industry_id = b.industry_id and is_active order by name, id limit 100) m), '[]'::jsonb),
    'receptionist', jsonb_build_object('agentId', v_agent.id, 'name', coalesce(v_agent.name, ''), 'status', coalesce(v_agent.status, 'missing'),
      'personality', coalesce(v_config.personality, ''), 'tone', coalesce(v_config.tone, ''),
      'capabilities', coalesce(to_jsonb(v_config.capabilities), '[]'::jsonb),
      'knowledgeBase', coalesce(v_config.knowledge_base, '{}'::jsonb), 'escalationRules', coalesce(v_config.escalation_rules, '{}'::jsonb),
      'appointmentRules', coalesce(v_config.appointment_rules, '{}'::jsonb), 'voiceConfig', coalesce(v_config.voice_config, '{}'::jsonb)),
    'integrations', case when jsonb_typeof(b.setup_data -> 'integrations') = 'object' then b.setup_data -> 'integrations' end,
    'spam', (select to_jsonb(s) - 'business_id' - 'updated_by' from public.spam_settings s where s.business_id = b.id),
    'automations', coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'trigger_type', a.trigger_type, 'name', a.name,
                               'description', a.description, 'status', a.status, 'trigger_config', a.trigger_config) order by a.name, a.id)
                               from (select * from public.automations where business_id = b.id order by name, id limit 200) a), '[]'::jsonb),
    'dailyReport', (select jsonb_build_object('enabled', r.enabled, 'local_hour', r.local_hour, 'recipient_roles', r.recipient_roles, 'period', r.period)
                      from public.business_report_schedules r where r.business_id = b.id and r.kind = 'daily_summary'),
    'plan', jsonb_build_object('saved', v_plan is not null, 'version', v_plan),
    'readiness', public.zella_business_readiness(b.id),
    'goLive', jsonb_build_object('ready', not exists (select 1 from jsonb_array_elements(v_checks) c where not (c ->> 'ok')::boolean),
                                 'invitation', v_invitation, 'checks', v_checks));
end $$;
revoke all on function public.zella_admin_setup_state(uuid) from public, anon;
grant execute on function public.zella_admin_setup_state(uuid) to authenticated, service_role;

-- The Businesses list's resume read (owner decision, 4 Dec 2026): for one page of businesses (at most 100), what the
-- wizard's resume step is computed from (web/src/wizardProgress.js savedResume), so each card names the step the wizard
-- opens: the status, the saved-step markers, the ladder kept with the first marker, the steps whose live receptionist
-- update isn't confirmed, and whether a plan is saved. Nothing else of setup_data (no tokens, keys or answers).
-- businesses.view and a two step sign in, as the read above. Stable; writes nothing.
create or replace function public.zella_admin_setup_resume(p_ids uuid[]) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.zella_admin_require('businesses.view');
  if coalesce(auth.jwt() ->> 'aal', 'aal1') <> 'aal2' then raise exception 'MFA_REQUIRED'; end if;
  if p_ids is null or cardinality(p_ids) > 100 then raise exception 'INVALID_INPUT'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', b.id, 'status', b.onboarding_status,
             'savedSteps', case when jsonb_typeof(b.setup_data -> 'saved_steps') = 'object' then b.setup_data -> 'saved_steps' else '{}'::jsonb end,
             'savedFrom', case when jsonb_typeof(b.setup_data -> 'saved_steps_from') = 'string' then b.setup_data ->> 'saved_steps_from' end,
             'liveSyncPending', case when jsonb_typeof(b.setup_data -> 'live_sync_pending') = 'object' then b.setup_data -> 'live_sync_pending' else '{}'::jsonb end,
             'planSaved', exists (select 1 from public.business_plans p where p.business_id = b.id)) order by b.id)
      from public.businesses b where b.id = any (p_ids)), '[]'::jsonb);
end $$;
revoke all on function public.zella_admin_setup_resume(uuid[]) from public, anon;
grant execute on function public.zella_admin_setup_resume(uuid[]) to authenticated, service_role;

commit;
