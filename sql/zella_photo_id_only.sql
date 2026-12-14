-- Zella Voice: only the owner's photo ID is required; business registration is optional (owner, 14 Dec 2026, D-296;
-- "small business might not have business registration so for them we can do is only there government id").
--   1. zella_onboarding_identity (replaced, one line): the owner's identity needs only the photo ID (owner_identity).
--      A business registration, when uploaded, is still kept and checked in Verification, but nothing waits for it.
--   2. zella_onboarding_document_rejected_trg (replaced, one line): only a rejected photo ID counts as a failed identity
--      try; a rejected registration no longer uses up one of the owner's tries.
--   3. zella_admin_setup_state (replaced): finishing Create Business needs no document. The owner verifies their photo
--      ID after the invitation, in their own setup (Persona once it is switched on, a manual upload until then), and the
--      business can't go live before it is verified (zella_activation_checks, unchanged). The check keeps its key
--      ('documents', always done) and says so in words.
--   4. zella_admin_documents_page (replaced, two lines): the Verification page's "Missing" list counts a business as
--      missing only its photo ID.
--   5. tries already used up (owner, 14 Dec 2026): only photo ID tries count, so an owner whose tries went on rejected
--      registrations under the old rule is not left stuck in review. For each owner not yet through onboarding, the
--      tries are recounted from photo ID rejections (a rejected photo ID still on file, or one the audit log shows was
--      rejected) and the identity provider's declines (one per check), and lowered to that count; never raised. Each
--      lowered count is saved first in zella_migration_values so the rollback can put it back.
-- Every replaced function must be exactly the version this file was written against, or already this file's;
-- otherwise VERSION_MISMATCH. Each is archived first (zella_function_archive). Safe to run twice. Read committed,
-- under the zella_schema_change lock. Needs the owner's approval (NN-4), together with the owner-provision-business
-- deploy that stops requiring both documents at finish. Data: only step 5. Verify: tests/photo_id_only/run.sh.
-- Rollback: sql/rollback/zella_photo_id_only_rollback.sql (exact; ROLLBACK_DRIFT if a function changed after this file).
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$
declare f record;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.business_verification_documents') is null
     or to_regclass('public.zella_migration_values') is null or to_regclass('public.owner_onboarding') is null
     or to_regclass('public.identity_verification_events') is null or to_regclass('public.audit_logs') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  -- replaced functions: the version this file was written against, or already this file's
  for f in select * from (values
      ('public.zella_onboarding_identity(uuid)', '68ae4ae729e17ea782425786311af38c', '033898c435ded84e430e3eef873c3538'),
      ('public.zella_onboarding_document_rejected_trg()', '2145a330d66b94fa30386e137683b990', '41fd4136bb0612d68e977c131d6d86cf'),
      ('public.zella_admin_setup_state(uuid)', '79b7543c6844aa81db97abb6d56bad5e', '3bf3a840a35c59faa585dc0cf428f12f'),
      ('public.zella_admin_documents_page(jsonb)', 'f594edb6f48bd4812d7a54ec7bc6b95e', '48aecc481f0595098d257a987e28c5b0')) v(sig, was, want) loop
    if to_regprocedure(f.sig) is null or md5(pg_get_functiondef(to_regprocedure(f.sig))) not in (f.was, f.want) then
      raise exception 'VERSION_MISMATCH: % is missing or not the version this file was written against', f.sig;
    end if;
  end loop;
end $$;

-- archive the replaced functions (first run only: the archive keeps the original)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_photo_id_only', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_onboarding_identity(uuid)', 'public.zella_onboarding_document_rejected_trg()',
                    'public.zella_admin_setup_state(uuid)', 'public.zella_admin_documents_page(jsonb)']) s
 where md5(pg_get_functiondef(to_regprocedure(s))) in ('68ae4ae729e17ea782425786311af38c', '2145a330d66b94fa30386e137683b990',
                                                       '79b7543c6844aa81db97abb6d56bad5e', 'f594edb6f48bd4812d7a54ec7bc6b95e')
on conflict (migration, signature) do nothing;

-- 1. the owner's identity: the photo ID only
CREATE OR REPLACE FUNCTION public.zella_onboarding_identity(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  o record; v_docs jsonb; v_status text; v_kinds text[] := '{}'; k text; d record;
  v_all_verified boolean := true; v_missing boolean := false; v_rejected boolean := false;
  v_allowed integer := (public.zella_onboarding_rules() ->> 'identity_attempts')::integer;
  required constant text[] := array['owner_identity'];  -- business registration is optional (D-296)
begin
  select * into o from public.owner_onboarding where business_id = p_business_id;
  foreach k in array required loop
    select * into d from public.business_verification_documents
     where business_id = p_business_id and kind = k and status <> 'replaced' order by created_at desc, id desc limit 1;
    if not found then v_missing := true; v_all_verified := false; v_kinds := v_kinds || k;
    elsif d.status = 'rejected' then v_rejected := true; v_all_verified := false; v_kinds := v_kinds || k;
    elsif d.status <> 'verified' then v_all_verified := false;
    end if;
  end loop;
  select coalesce(jsonb_agg(jsonb_build_object('kind', x.kind, 'status', x.status, 'review_note', x.review_note,
                                               'uploaded_at', x.created_at, 'reviewed_at', x.reviewed_at) order by x.kind), '[]'::jsonb)
    into v_docs
    from (select distinct on (kind) * from public.business_verification_documents
           where business_id = p_business_id and status <> 'replaced' order by kind, created_at desc, id desc) x;
  v_status := case
    when coalesce(o.identity_provider_status = 'approved', false) or v_all_verified then 'verified'
    when coalesce(o.identity_attempts, 0) >= v_allowed or coalesce(o.identity_provider_status = 'needs_review', false) then 'in_review'
    when v_rejected or coalesce(o.identity_provider_status = 'declined', false) then 'try_again'
    when v_missing then 'needed'
    else 'checking' end;
  return jsonb_build_object('status', v_status, 'attempts_used', coalesce(o.identity_attempts, 0), 'attempts_allowed', v_allowed,
    'can_upload', v_status in ('needed', 'try_again') and coalesce(o.current_step = 'identity', false) and cardinality(v_kinds) > 0,
    'upload_kinds', case when v_status in ('needed', 'try_again') and coalesce(o.current_step = 'identity', false) then to_jsonb(v_kinds) else '[]'::jsonb end,
    'documents', v_docs);
end $function$;

-- 2. only a rejected photo ID uses up a try
CREATE OR REPLACE FUNCTION public.zella_onboarding_document_rejected_trg()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_attempts integer; v_name text;
begin
  if new.status = 'rejected' and old.status is distinct from 'rejected' and new.kind = 'owner_identity' then
    update public.owner_onboarding set identity_attempts = identity_attempts + 1, updated_at = now()
     where business_id = new.business_id and current_step = 'identity'
    returning identity_attempts into v_attempts;
    if v_attempts = (public.zella_onboarding_rules() ->> 'identity_attempts')::integer then
      select name into v_name from public.businesses where id = new.business_id;
      perform public.zella_platform_alert('onboarding_identity_review', coalesce(v_name, 'A business') || ' needs a manual identity review',
        'The owner''s identity check failed ' || v_attempts || ' times. Review the documents in Verification.', 'warning',
        new.business_id, 'identity', jsonb_build_object('attempts', v_attempts));
    end if;
  elsif new.status = 'verified' and old.status is distinct from 'verified' and public.zella_onboarding_identity_passed(new.business_id) then
    perform public.zella_resolve_platform_alerts('onboarding_identity_review', new.business_id, 'identity', 'Identity verified');
  end if;
  return null;
end $function$;

-- 3. finishing Create Business needs no document
CREATE OR REPLACE FUNCTION public.zella_admin_setup_state(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  -- No document is needed to finish setup (owner, 14 Dec 2026, D-296): the owner verifies their photo ID after the
  -- invitation (zella_onboarding_identity), before the business can go live. Business registration is optional.
  v_missing := '{}'::text[];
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
                       'detail', case when cardinality(v_missing) = 0 then 'No documents needed now: the owner verifies their photo ID after the invitation'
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
end $function$;

-- 4. Verification's Missing list: the photo ID only
CREATE OR REPLACE FUNCTION public.zella_admin_documents_page(p jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_status text := coalesce(nullif(p ->> 'status', ''), 'pending_review');
  v_biz uuid;
  v_size int := case when p ->> 'size' in ('25','50','100') then (p ->> 'size')::int else 25 end;
  v_page int := 0;
  v_total int;
  v_totals jsonb;
  v_oldest timestamptz;
  v_rows jsonb;
begin
  perform public.zella_admin_require('businesses.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if v_status not in ('pending_review','rejected','verified','all','missing') then raise exception 'INVALID_INPUT'; end if;
  if nullif(p ->> 'businessId', '') is not null then
    if (p ->> 'businessId') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then raise exception 'INVALID_INPUT'; end if;
    v_biz := (p ->> 'businessId')::uuid;
  end if;
  if coalesce(p ->> 'page', '') ~ '^\d{1,9}(\.\d+)?$' then v_page := least(100000, floor((p ->> 'page')::numeric)::int); end if;

  with missing as (
    -- businesses lacking a required kind (none uploaded, or only rejected or replaced copies), canceled ones left out
    select b.id as business_id, b.created_at,
           array(select k from unnest(array['owner_identity']) k
                  where not exists (select 1 from public.business_verification_documents d
                                     where d.business_id = b.id and d.kind = k and d.status in ('pending_review','verified'))
                  order by k) as missing
      from public.businesses b
     where b.cancelled_at is null and (v_biz is null or b.id = v_biz)
  )
  select jsonb_build_object(
           'pending_review', count(*) filter (where d.status = 'pending_review'),
           'verified', count(*) filter (where d.status = 'verified'),
           'rejected', count(*) filter (where d.status = 'rejected'),
           'all', count(*),
           'missing', (select count(*) from missing m where cardinality(m.missing) > 0)),
         min(d.created_at) filter (where d.status = 'pending_review')
    into v_totals, v_oldest
    from public.business_verification_documents d
   where d.status <> 'replaced' and (v_biz is null or d.business_id = v_biz);

  v_total := (v_totals ->> case v_status when 'pending_review' then 'pending_review' else v_status end)::int;
  v_page := least(v_page, greatest(0, ceil(v_total::numeric / v_size)::int - 1));

  if v_status = 'missing' then
    with missing as (
      -- businesses lacking a required kind (none uploaded, or only rejected or replaced copies), canceled ones left out
      select b.id as business_id, b.created_at,
             array(select k from unnest(array['owner_identity']) k
                    where not exists (select 1 from public.business_verification_documents d
                                       where d.business_id = b.id and d.kind = k and d.status in ('pending_review','verified'))
                    order by k) as missing
        from public.businesses b
       where b.cancelled_at is null and (v_biz is null or b.id = v_biz)
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'business_id', b.id, 'business_name', b.name, 'business_status', b.onboarding_status,
             'live', coalesce(b.is_active, false) or b.onboarding_status = 'active',
             'industry_id', b.industry_id, 'industry_name', i.name, 'identity', i.identity,
             'missing', to_jsonb(m.missing), 'created_at', b.created_at,
             'age_seconds', floor(extract(epoch from now() - b.created_at))::bigint,
             'last_requested_at', (select max(a.created_at) from public.audit_logs a
                                    where a.business_id = b.id and a.action = 'business.documents_requested'))
             order by m.rn), '[]'::jsonb)
      into v_rows
      from (select zm.*, row_number() over (order by zm.created_at, zm.business_id) as rn from missing zm where cardinality(zm.missing) > 0
             order by zm.created_at, zm.business_id offset v_page * v_size limit v_size) m
      join public.businesses b on b.id = m.business_id
      left join public.industries i on i.id = b.industry_id;
  else
    select coalesce(jsonb_agg(jsonb_build_object(
             'id', d.id, 'business_id', d.business_id, 'business_name', b.name, 'business_status', b.onboarding_status,
             'industry_id', b.industry_id, 'industry_name', i.name, 'identity', i.identity,
             'kind', d.kind, 'file_name', d.file_name, 'mime_type', d.mime_type, 'size_bytes', d.size_bytes,
             'status', d.status, 'review_note', d.review_note, 'review_checks', d.review_checks,
             'created_at', d.created_at, 'reviewed_at', d.reviewed_at,
             'age_seconds', floor(extract(epoch from now() - d.created_at))::bigint,
             'last_requested_at', (select max(a.created_at) from public.audit_logs a
                                    where a.business_id = d.business_id and a.action = 'business.documents_requested'))
             order by d.rn), '[]'::jsonb)
      into v_rows
      from (select x.*, row_number() over (order by
                     case when v_status = 'pending_review' then x.created_at end asc,
                     case when v_status = 'pending_review' then x.id end asc,
                     case when v_status <> 'pending_review' then x.created_at end desc,
                     case when v_status <> 'pending_review' then x.id end desc) as rn
              from public.business_verification_documents x
             where x.status <> 'replaced' and (v_status = 'all' or x.status = v_status) and (v_biz is null or x.business_id = v_biz)
             order by
               case when v_status = 'pending_review' then x.created_at end asc,
               case when v_status = 'pending_review' then x.id end asc,
               case when v_status <> 'pending_review' then x.created_at end desc,
               case when v_status <> 'pending_review' then x.id end desc
             offset v_page * v_size limit v_size) d
      join public.businesses b on b.id = d.business_id
      left join public.industries i on i.id = b.industry_id;
  end if;

  return jsonb_build_object('status', v_status, 'businessId', v_biz, 'page', v_page, 'size', v_size, 'total', v_total,
                            'totals', v_totals, 'oldestPendingAt', v_oldest, 'rows', v_rows);
end $function$;

-- 5. tries recounted from photo IDs only (owner, 14 Dec 2026); a count is only ever lowered, and saved first (first run
-- only: a second run keeps the first saved value, and finds nothing more to lower).
-- Locked first (CodeAnt 4921741308): a rejection or decline committed while this file runs added a try the recount must
-- see, never a count read before it. The documents first, then the tries, the order a rejection takes them (its update,
-- then its trigger), so no deadlock; a rejection in flight is waited for (lock_timeout above), and one that starts later
-- waits until this file commits and then runs this file's trigger. Each statement below reads afresh (read committed).
lock table public.business_verification_documents in share row exclusive mode;
lock table public.owner_onboarding in share row exclusive mode;
create temp table _zpid_tries on commit drop as
select o.business_id, o.identity_attempts as was,
       least(o.identity_attempts,
             (select count(*) from (
                select d.id from public.business_verification_documents d
                 where d.business_id = o.business_id and d.kind = 'owner_identity' and d.status = 'rejected'
                union
                select l.entity_id from public.audit_logs l
                 where l.business_id = o.business_id and l.action = 'business.document_rejected'
                   and l.new_data ->> 'kind' = 'owner_identity' and l.entity_id is not null) r)
           + (select count(distinct e.subject) from public.identity_verification_events e
               where e.business_id = o.business_id and e.outcome = 'declined' and e.result = 'applied' and e.subject is not null))::integer as now_tries
  from public.owner_onboarding o
 where o.completed_at is null and o.identity_attempts > 0;
delete from _zpid_tries where now_tries >= was;
insert into public.zella_migration_values (migration, key, value)
select 'zella_photo_id_only', 'identity_attempts:' || t.business_id, jsonb_build_object('was', t.was, 'set', t.now_tries)
  from _zpid_tries t
on conflict (migration, key) do nothing;
update public.owner_onboarding o set identity_attempts = t.now_tries, updated_at = now()
  from _zpid_tries t where o.business_id = t.business_id;

-- every function is now exactly this file's (grants are unchanged: CREATE OR REPLACE keeps them)
do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_onboarding_identity(uuid)', '033898c435ded84e430e3eef873c3538'),
      ('public.zella_onboarding_document_rejected_trg()', '41fd4136bb0612d68e977c131d6d86cf'),
      ('public.zella_admin_setup_state(uuid)', '3bf3a840a35c59faa585dc0cf428f12f'),
      ('public.zella_admin_documents_page(jsonb)', '48aecc481f0595098d257a987e28c5b0')) v(sig, want) loop
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not this file''s version after applying it', f.sig;
    end if;
  end loop;
end $$;
commit;
