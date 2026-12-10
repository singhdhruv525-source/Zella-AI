-- The setup wizard's nine saves, each one database transaction (owner decision, 3 Dec 2026; PR #167).
-- Before this, each save was several separate writes from the owner-provision-business edge function, then its
-- saved-step marker and its audit row: a failure in between left part of a step saved, and the marker could be missing.
-- Now each save is one security definer function that authorizes first, writes the step's data, records the step's
-- marker (merging only its own key into businesses.setup_data.saved_steps) and writes the audit row, all or nothing:
--   zella_setup_save_business(p_actor, p_business_id, p_values, p_creation_key, p_context)   (p_business_id null: the
--                                   first save makes the draft, one business per creation key, BIZ-14; a retry with the
--                                   key of a draft returns it unchanged; a key of a business past the draft stage is
--                                   refused, CREATION_KEY_USED)
--   zella_setup_save_owner / _operations / _team / _receptionist / _integrations / _spam / _automations / _terminology
--                                   (p_actor, p_business_id, p_input, p_context)
-- p_input is what the edge function validated and built from the wizard's request (BE-1); p_context { ip, user_agent }
-- goes into the audit row. Each answers what the edge function answered before (BE-8). Refusals (DB-12): NOT_ALLOWED,
-- NOT_FOUND, INDUSTRY_NOT_FOUND, CREATION_KEY_USED, INDUSTRY_LOCKED, INVITE_EMAIL_LOCKED, INVITE_ELSEWHERE, NO_RECEPTIONIST,
-- PLAN_LANGUAGES (detail: the plan), VOICE_REFUSED (detail: the reason), INVALID_INPUT.
-- The Phone save writes its spam settings in the same transaction when the request carries them, and only then records
-- the Phone marker; a spam save alone records it only once the Phone choices are saved (owner decision, 4 Dec 2026).
-- The owner, Phone and receptionist saves mark their step in setup_data.live_sync_pending; a live sync with no warning
-- clears it, so a reopened draft goes back to a step whose live receptionist update isn't confirmed.
-- After a save commits, the edge function calls zella_setup_live_sync(p_business_id) (server only): the transfer and
-- fallback numbers (zella_setup_transfer_patch, zella_setup_fallback_patch: the only copy of that rule, moved here from
-- setup_sync.ts) and the language reach the live receptionist. Its problems are answered as warnings, never errors, so
-- a save that committed is never reported as failed.
-- zella_setup_automation_status(...) is the automation status rule (BIZ-07, moved here from live.ts savedStatus); the
-- edge function passes the switch ZELLA_AUTOMATIONS_START_ON_SAVE in as start_on_save (the switch itself is unchanged).
-- Who: the server only (owner decision, 3 Dec 2026: server-only setup saves). The saves are granted to service_role,
-- never to signed in users. The edge function (owner-provision-business setup_saves.ts) first checks the admin's own
-- session, businesses.manage and the two step sign in (MFA is enforced there, as before this pull request), then calls
-- the save with the service key and the admin's user id as p_actor. Each save re-checks p_actor by user id, failing
-- closed: an active platform admin whose role is zella_owner or super_admin or carries businesses.manage (TEN-3, SEC-5,
-- SEC-9). Nothing changes the request's claims: the functions a save calls see the server, as when the edge function
-- called them itself. The save sets the transaction local setting zella.actor = p_actor and clears it before it returns,
-- so the inner audit writers name the admin (sql/zella_setup_actor.sql). Each save's own audit row says what was saved
-- (read from the rows after the write, never from the request), with the request's IP and user agent marked as reported
-- by the client.
-- Prerequisites (applied in order before this file; the apply stops with VERSION_MISMATCH if one is missing):
--   zella_request_actor (sql/zella_setup_actor.sql, applied just before this file), zella_advance_onboarding,
--   zella_create_business_draft(jsonb) and (jsonb, uuid) from sql/zella_business_creation_key.sql,
--   zella_change_business_industry, zella_replace_business_hours (sql/zella_replace_business_hours.sql),
--   zella_setup_language_apply with its PLAN_LANGUAGES answer (sql/zella_setup_enforcement.sql then
--   sql/zella_admin_languages.sql), zella_setup_voice_apply (sql/zella_cartesia_voices.sql), zella_voice_choices,
--   zella_assistant_config, zella_set_report_schedule (sql/zella_report_schedules.sql), zella_industry_key_for,
--   zella_admin_mask, zella_strict_e164 (sql/zella_usage_enforcement.sql), and the tables spam_settings,
--   industry_automation_presets, business_report_schedules.
-- Version guard (DB-3): each function must be absent or exactly this file's version, otherwise VERSION_MISMATCH and
-- nothing changes. Safe to run twice (DB-2). Nothing existing is replaced; the edge function's older writes stop being
-- used once owner-provision-business is deployed from the same pull request (deploy this file first).
-- Needs the owner's approval before it is applied to production. Rollback: sql/rollback/zella_setup_saves_rollback.sql.
-- Tests: tests/setup_saves/run.sh.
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
  "public.zella_setup_save_authorize(uuid)": "98adef2a844c88a9d3b294312d7f7955",
  "public.zella_setup_spam_write(uuid,jsonb,uuid)": "7e86bab18754dde5373039ffbf2a6a44",
  "public.zella_setup_save_mark(uuid,text,text)": "6ce34de12a5836927e2a1d9dd9c2360a",
  "public.zella_setup_save_done(uuid,text,text,text,uuid,text,jsonb,jsonb,text)": "cdc3252134929807546440dd50b204e8",
  "public.zella_setup_transfer_patch(text,text,text,text,text,text)": "49f65ae95d4f25aa7ec9a0e357eda10c",
  "public.zella_setup_fallback_patch(text,text,text)": "5b7823a0df14c266d629f332b632a488",
  "public.zella_setup_automation_status(text,boolean,text,text,boolean,timestamp with time zone,timestamp with time zone,boolean)": "65c67f532bb7221f9343f9bc6a66ab01",
  "public.zella_setup_live_sync(uuid)": "c795bc0a87606628bc9f66276c226f8a",
  "public.zella_setup_save_business(uuid,uuid,jsonb,uuid,jsonb)": "ac9bc046f557b87537d2e3126b354e29",
  "public.zella_setup_save_owner(uuid,uuid,jsonb,jsonb)": "ef9ba5645acc3187c2e822596075fca3",
  "public.zella_setup_save_operations(uuid,uuid,jsonb,jsonb)": "e45c1bba3ccbbe1776b94e8d72c39a92",
  "public.zella_setup_save_team(uuid,uuid,jsonb,jsonb)": "a35631a984a4d95995a3470b5c9efa78",
  "public.zella_setup_save_receptionist(uuid,uuid,jsonb,jsonb)": "229ea87210bc4f55d7db7eadd643b18c",
  "public.zella_setup_save_integrations(uuid,uuid,jsonb,jsonb)": "b852610139b04c7654962b3a979e1a28",
  "public.zella_setup_save_spam(uuid,uuid,jsonb,jsonb)": "cc8dd3a2df0019f24b40ad3a6d2eb039",
  "public.zella_setup_save_automations(uuid,uuid,jsonb,jsonb)": "34a812614a62d8b42f375dc23a498ec5",
  "public.zella_setup_save_terminology(uuid,uuid,jsonb,jsonb)": "76c008ab2dadbed361d7530b1f2b1586"
}';
begin
  if to_regprocedure('public.zella_request_actor()') is null
     or to_regprocedure('public.zella_advance_onboarding(uuid,text)') is null
     or to_regprocedure('public.zella_create_business_draft(jsonb)') is null or to_regprocedure('public.zella_create_business_draft(jsonb,uuid)') is null
     or to_regprocedure('public.zella_change_business_industry(uuid,uuid)') is null or to_regprocedure('public.zella_replace_business_hours(uuid,jsonb)') is null
     or to_regprocedure('public.zella_setup_language_apply(uuid,text,text)') is null or to_regprocedure('public.zella_setup_voice_apply(uuid,text,uuid)') is null
     or to_regprocedure('public.zella_voice_choices()') is null or to_regprocedure('public.zella_assistant_config(uuid)') is null
     or to_regprocedure('public.zella_set_report_schedule(uuid,text,jsonb)') is null or to_regprocedure('public.zella_industry_key_for(uuid)') is null
     or to_regprocedure('public.zella_admin_mask(text)') is null or to_regprocedure('public.zella_strict_e164(text)') is null
     or to_regclass('public.spam_settings') is null or to_regclass('public.industry_automation_presets') is null
     or to_regclass('public.business_report_schedules') is null or to_regclass('public.business_languages') is null then
    raise exception 'VERSION_MISMATCH: a prerequisite of the setup saves is missing (see this file''s header)';
  end if;
  if position('PLAN_LANGUAGES' in (select prosrc from pg_proc where oid = 'public.zella_setup_language_apply(uuid,text,text)'::regprocedure)) = 0 then
    raise exception 'VERSION_MISMATCH: a prerequisite: zella_setup_language_apply does not check the plan (needs sql/zella_admin_languages.sql)';
  end if;
  if to_regprocedure('public.zella_setup_save_as_server()') is not null or to_regprocedure('public.zella_setup_save_spam(uuid,jsonb,jsonb)') is not null then
    raise exception 'VERSION_MISMATCH: an earlier draft of the setup saves is applied; roll it back first';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------- shared steps (server only)

-- The actor the server acts for: an active platform admin whose role is zella_owner or super_admin or carries
-- businesses.manage, by user id; anything else (none, unknown, inactive, another role) is refused (fail closed). A
-- signed in user never reaches a save (granted to service_role only); refused here too. Sets zella.actor for the
-- inner audit writers until zella_setup_save_done clears it.
create or replace function public.zella_setup_save_authorize(p_actor uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_role text;
begin
  if auth.uid() is not null then raise exception 'NOT_ALLOWED'; end if;
  select pa.role into v_role from public.platform_admins pa where pa.user_id = p_actor and pa.is_active;
  if p_actor is null or v_role is null
     or not (v_role in ('zella_owner', 'super_admin')
             or exists (select 1 from public.platform_role_permissions r where r.role = v_role and r.permission = 'businesses.manage')) then
    raise exception 'NOT_ALLOWED';
  end if;
  perform set_config('zella.actor', p_actor::text, true);
  return p_actor;
end $$;

-- The step's saved marker: setup_data.saved_steps.<step> = the save's time, merged in; every other key and step stays.
-- p_before: the ladder before this save; a draft's first marker keeps it once as saved_steps_from (stepProgress in
-- web/src/wizardProgress.js), null for a draft this save made.
create or replace function public.zella_setup_save_mark(p_business_id uuid, p_step text, p_before text) returns void
language plpgsql security definer set search_path = public as $$
declare v_at text := to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"');
begin
  update public.businesses b
     set setup_data = coalesce(b.setup_data, '{}'::jsonb)
           || case when p_before is not null
                     and jsonb_typeof(b.setup_data -> 'saved_steps_from') is distinct from 'string'
                     and (jsonb_typeof(b.setup_data -> 'saved_steps') is distinct from 'object' or b.setup_data -> 'saved_steps' = '{}'::jsonb)
                   then jsonb_build_object('saved_steps_from', p_before) else '{}'::jsonb end
           || jsonb_build_object('saved_steps',
                (case when jsonb_typeof(b.setup_data -> 'saved_steps') = 'object' then b.setup_data -> 'saved_steps' else '{}'::jsonb end)
                || jsonb_build_object(p_step, v_at)),
         updated_at = now()
   where b.id = p_business_id;
end $$;

-- The end of every save, in its transaction: the ladder (p_ladder, null to leave it), the marker, the audit row.
-- p_step null: no marker (the Phone choices saved without their spam settings). p_pending: the step whose live
-- receptionist update is now pending (setup_data.live_sync_pending), until zella_setup_live_sync reaches it.
create or replace function public.zella_setup_save_done(p_business_id uuid, p_step text, p_before text, p_ladder text,
  p_actor uuid, p_action text, p_audit jsonb, p_context jsonb, p_pending text default null) returns void
language plpgsql security definer set search_path = public as $$
declare v_ip inet;
begin
  if p_ladder is not null then perform public.zella_advance_onboarding(p_business_id, p_ladder); end if;
  if p_step is not null then perform public.zella_setup_save_mark(p_business_id, p_step, p_before); end if;
  if p_pending is not null then
    update public.businesses b
       set setup_data = coalesce(b.setup_data, '{}'::jsonb) || jsonb_build_object('live_sync_pending',
             (case when jsonb_typeof(b.setup_data -> 'live_sync_pending') = 'object' then b.setup_data -> 'live_sync_pending' else '{}'::jsonb end)
             || jsonb_build_object(p_pending, to_char(now() at time zone 'utc', 'YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'))),
           updated_at = now()
     where b.id = p_business_id;
  end if;
  begin v_ip := nullif(p_context ->> 'ip', '')::inet; exception when others then v_ip := null; end;
  -- the IP and user agent come from the edge function's request: stored, and marked as reported by the client
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data, ip_address, user_agent)
  values (p_business_id, p_actor, p_action, p_audit ->> 'entity_type', nullif(p_audit ->> 'entity_id', '')::uuid,
          case when jsonb_typeof(p_audit -> 'old_data') = 'object' then p_audit -> 'old_data' end,
          coalesce(case when jsonb_typeof(p_audit -> 'new_data') = 'object' then p_audit -> 'new_data' end, '{}'::jsonb)
            || case when v_ip is not null or nullif(p_context ->> 'user_agent', '') is not null
                    then jsonb_build_object('client_reported', jsonb_build_array('ip_address', 'user_agent')) else '{}'::jsonb end,
          v_ip, left(nullif(p_context ->> 'user_agent', ''), 300));
  perform set_config('zella.actor', '', true);   -- the save is done: nothing after it is written for this admin
end $$;

-- ---------------------------------------------------------------- rules

-- D4 transfer number (moved from setup_sync.ts transferPatch): the first that is set of the receptionist step's
-- transfer phone, the integrations step's transfer number, then for "Business owner" the owner's phone. A number set in
-- admin call routing (not by setup) is never replaced. Null: nothing changes; else the escalation_rules patch.
create or replace function public.zella_setup_transfer_patch(p_transfer_type text, p_transfer_phone text, p_integrations_number text,
  p_owner_phone text, p_current_number text, p_current_source text) returns jsonb
language plpgsql immutable set search_path = public as $$
declare v_current text := nullif(btrim(coalesce(p_current_number, '')), ''); v_pick text;
begin
  if v_current is not null and p_current_source is distinct from 'setup' then return null; end if;
  v_pick := coalesce(nullif(btrim(coalesce(p_transfer_phone, '')), ''), nullif(btrim(coalesce(p_integrations_number, '')), ''),
                     case when p_transfer_type = 'owner' then nullif(btrim(coalesce(p_owner_phone, '')), '') end);
  if v_pick is not distinct from v_current then return null; end if;
  return jsonb_build_object('transfer_number', v_pick, 'transfer_number_source', 'setup', 'transfer_number_from_setup', v_pick);
end $$;

-- REQ-BIL-34 fallback number (moved from setup_sync.ts fallbackPatch): setup's number in E.164 goes into the
-- receptionist's rules only while the current number is still exactly the one setup wrote (or there is none).
create or replace function public.zella_setup_fallback_patch(p_setup_number text, p_current_number text, p_current_from_setup text) returns jsonb
language plpgsql immutable set search_path = public as $$
declare v_pick text := public.zella_strict_e164(p_setup_number); v_current text := nullif(btrim(coalesce(p_current_number, '')), '');
begin
  if v_pick is null then return null; end if;
  if v_current is not null and v_current is distinct from nullif(btrim(coalesce(p_current_from_setup, '')), '') then return null; end if;
  if v_pick = v_current then return null; end if;
  return jsonb_build_object('fallback_number', v_pick, 'fallback_number_source', 'setup', 'fallback_number_from_setup', v_pick);
end $$;

-- BIZ-07 (moved from live.ts savedStatus): the status a save gives one automation. kind 'standard' (the wizard's
-- standard automations) or 'rule' (the industry's rules). Switch off: as before the fix (a standard one stays active only
-- if it already was; a rule is active whenever the business is active). Switch on: active for a live business (active,
-- not suspended, not cancelled); paused and flagged for one that went live and is suspended; paused otherwise.
create or replace function public.zella_setup_automation_status(p_kind text, p_enabled boolean, p_current text, p_onboarding_status text,
  p_is_active boolean, p_suspended_at timestamptz, p_cancelled_at timestamptz, p_start_on_save boolean,
  out status text, out paused_by_suspension boolean)
language plpgsql immutable set search_path = public as $$
begin
  paused_by_suspension := false;
  if not coalesce(p_enabled, false) then status := 'disabled'; return; end if;
  if not coalesce(p_start_on_save, false) then
    status := case when p_kind = 'rule' then (case when p_is_active is true then 'active' else 'paused' end)
                   else (case when p_current = 'active' then 'active' else 'paused' end) end;
    return;
  end if;
  if p_onboarding_status = 'active' and p_suspended_at is null and p_cancelled_at is null then status := 'active'; return; end if;
  status := 'paused';
  paused_by_suspension := p_onboarding_status = 'active' and p_cancelled_at is null and p_suspended_at is not null;
end $$;

-- After a save commits (server only): the transfer and fallback numbers and the language reach the live receptionist.
-- Never raises: every problem is a warning in the answer { warnings: [...] }, and the save stands.
create or replace function public.zella_setup_live_sync(p_business_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare b public.businesses; c public.ai_agent_configs; v_rules jsonb; v_patch jsonb; v_fb jsonb; v_lang jsonb; v_warn text[] := '{}';
begin
  -- the business row first, as every save takes it: a sync started during a save waits for it, then reads what it
  -- committed, so it never writes an older language or number back (and two syncs never cross)
  select * into b from public.businesses where id = p_business_id for update;
  if not found then return jsonb_build_object('warnings', jsonb_build_array('business not found')); end if;
  select cfg.* into c from public.ai_agents a join public.ai_agent_configs cfg on cfg.agent_id = a.id
   where a.business_id = p_business_id and a.agent_type = 'receptionist' order by a.is_default desc nulls last, a.created_at limit 1
     for update of cfg;
  if not found then return jsonb_build_object('warnings', jsonb_build_array('no receptionist')); end if;
  v_rules := coalesce(c.escalation_rules, '{}'::jsonb);
  begin
    v_patch := public.zella_setup_transfer_patch(v_rules #>> '{transfer_to,type}', v_rules #>> '{transfer_to,phone}',
      b.setup_data #>> '{integrations,transfer_number}', b.setup_data #>> '{owner,phone}', v_rules ->> 'transfer_number',
      -- setup's own only while the number is still exactly the one setup wrote: admin call routing changes the number and
      -- leaves the source, so a number changed there is never replaced (4794949688); an older row with no record of
      -- what setup wrote is kept too
      case when v_rules ->> 'transfer_number_source' = 'setup' and v_rules ->> 'transfer_number' is not distinct from v_rules ->> 'transfer_number_from_setup'
           then 'setup' else 'call_routing' end);
    v_fb := public.zella_setup_fallback_patch(b.setup_data #>> '{integrations,fallback_number}', v_rules ->> 'fallback_number', v_rules ->> 'fallback_number_from_setup');
    if v_patch is not null or v_fb is not null then
      update public.ai_agent_configs set escalation_rules = v_rules || coalesce(v_patch, '{}'::jsonb) || coalesce(v_fb, '{}'::jsonb), updated_at = now() where id = c.id;
    end if;
  exception when others then v_warn := v_warn || ('transfer and fallback numbers: ' || sqlerrm);
  end;
  if jsonb_typeof(c.voice_config -> 'language') = 'string' then
    begin
      v_lang := public.zella_setup_language_apply(p_business_id, c.voice_config ->> 'language',
                  case when jsonb_typeof(c.voice_config -> 'greeting') = 'string' then c.voice_config ->> 'greeting' end);
      if v_lang ->> 'ok' = 'false' then v_warn := v_warn || ('language: ' || coalesce(v_lang ->> 'reason', 'refused')); end if;
    exception when others then v_warn := v_warn || ('language: ' || sqlerrm);
    end;
  end if;
  -- the live receptionist has everything saved: nothing is pending any more (a warning leaves it pending)
  if cardinality(v_warn) = 0 then
    update public.businesses set setup_data = setup_data - 'live_sync_pending', updated_at = now()
     where id = p_business_id and setup_data ? 'live_sync_pending';
  end if;
  return jsonb_build_object('warnings', to_jsonb(v_warn));
end $$;

-- ---------------------------------------------------------------- the nine saves

-- Business. p_values: name, legal_name, industry_id, email, phone, website, address_line_1, address_line_2, city, state,
-- postal_code, country, timezone (cleaned by the edge function). Answer { businessId, created, industryChanged, values }.
create or replace function public.zella_setup_save_business(p_actor uuid, p_business_id uuid, p_values jsonb, p_creation_key uuid, p_context jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid := public.zella_setup_save_authorize(p_actor);
  v_id uuid := p_business_id; v_before text; b public.businesses; v_draft jsonb; v_industry uuid; v_changed boolean;
  v_old jsonb := '{}'; v_new jsonb := '{}'; v_contacts text[] := '{}'; k text; v_was jsonb; v_now jsonb;
  -- named only in the audit, never their values (DB-13, PRV-2); the website too, since a URL can carry credentials (CWE-532)
  v_contact constant text[] := array['email', 'phone', 'website', 'address_line_1', 'address_line_2', 'postal_code'];
  v_cols constant text[] := array['name', 'legal_name', 'industry_id', 'email', 'phone', 'website', 'address_line_1', 'address_line_2',
                                  'city', 'state', 'postal_code', 'country', 'timezone'];
begin
  if jsonb_typeof(p_values) is distinct from 'object' or nullif(p_values ->> 'name', '') is null then raise exception 'INVALID_INPUT'; end if;
  begin v_industry := (p_values ->> 'industry_id')::uuid; exception when others then raise exception 'INDUSTRY_NOT_FOUND'; end;
  if v_id is null then
    begin
      v_draft := case when p_creation_key is null then public.zella_create_business_draft(p_values) || jsonb_build_object('existing', false)
                      else public.zella_create_business_draft(p_values, p_creation_key) end;
    exception when others then
      if sqlerrm like '%INDUSTRY_NOT_FOUND%' then raise exception 'INDUSTRY_NOT_FOUND'; end if;
      raise;
    end;
    v_id := (v_draft ->> 'business_id')::uuid;
    if coalesce((v_draft ->> 'existing')::boolean, false) then
      -- a retry of the first save (BIZ-14): a draft made with this key is returned as it is, nothing written; a key whose
      -- business is past the draft stage is never used to change it (CREATION_KEY_USED)
      select * into b from public.businesses where id = v_id;
      if not found or b.cancelled_at is not null or coalesce(b.is_active, false)
         or b.onboarding_status not in ('started', 'business_info', 'owner_setup', 'industry_setup', 'ai_setup', 'communications_setup', 'automation_setup') then
        raise exception 'CREATION_KEY_USED';
      end if;
      perform set_config('zella.actor', '', true);
      return jsonb_build_object('businessId', v_id, 'created', false, 'industryChanged', false,
        'values', (select jsonb_object_agg(c.col, coalesce(to_jsonb(b) ->> c.col, '')) from unnest(v_cols) as c(col)));   -- as stored, read only
    else
      select * into b from public.businesses where id = v_id for update;
      foreach k in array v_cols loop
        v_now := nullif(p_values -> k, '""'::jsonb);
        if k = any (v_contact) then if v_now is not null then v_contacts := v_contacts || k; end if; continue; end if;
        v_new := v_new || jsonb_build_object(k, v_now);
      end loop;
      if cardinality(v_contacts) > 0 then v_new := v_new || jsonb_build_object('contact_fields_changed', to_jsonb(v_contacts)); end if;
      perform public.zella_setup_save_done(v_id, 'business', null, null, v_actor, 'business.draft_created',
        jsonb_build_object('entity_type', 'business', 'entity_id', v_id, 'new_data', v_new), p_context);
      return jsonb_build_object('businessId', v_id, 'created', true, 'industryChanged', false, 'values', p_values);
    end if;
  end if;

  select * into b from public.businesses where id = v_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  v_before := case when p_business_id is null then null else b.onboarding_status end;
  v_changed := b.industry_id is distinct from v_industry;
  if v_changed then
    if b.onboarding_status in ('testing', 'ready', 'active') then raise exception 'INDUSTRY_LOCKED'; end if;
    begin
      perform public.zella_change_business_industry(v_id, v_industry);
    exception when others then
      if sqlerrm like '%INDUSTRY_NOT_FOUND%' then raise exception 'INDUSTRY_NOT_FOUND'; end if;
      raise;
    end;
  end if;
  update public.businesses set
    name = nullif(p_values ->> 'name', ''), legal_name = nullif(p_values ->> 'legal_name', ''), email = nullif(p_values ->> 'email', ''),
    phone = nullif(p_values ->> 'phone', ''), website = nullif(p_values ->> 'website', ''), address_line_1 = nullif(p_values ->> 'address_line_1', ''),
    address_line_2 = nullif(p_values ->> 'address_line_2', ''), city = nullif(p_values ->> 'city', ''), state = nullif(p_values ->> 'state', ''),
    postal_code = nullif(p_values ->> 'postal_code', ''), country = nullif(p_values ->> 'country', ''), timezone = nullif(p_values ->> 'timezone', ''),
    updated_at = now()
   where id = v_id;
  -- what changed (BIZ-17): before and after of each field, a contact field named only (DB-13, PRV-2)
  foreach k in array v_cols loop
    v_was := coalesce(to_jsonb(b) -> k, 'null'::jsonb);
    v_now := coalesce(nullif(p_values -> k, '""'::jsonb), 'null'::jsonb);
    if v_was = v_now or (jsonb_typeof(v_was) = 'string' and jsonb_typeof(v_now) = 'string' and v_was #>> '{}' = v_now #>> '{}') then continue; end if;
    if k = any (v_contact) then v_contacts := v_contacts || k; continue; end if;
    v_old := v_old || jsonb_build_object(k, v_was); v_new := v_new || jsonb_build_object(k, v_now);
  end loop;
  if cardinality(v_contacts) > 0 then v_new := v_new || jsonb_build_object('contact_fields_changed', to_jsonb(v_contacts)); end if;
  perform public.zella_setup_save_done(v_id, 'business', v_before, null, v_actor, case when v_changed then 'business.industry_changed' else 'business.updated' end,
    jsonb_build_object('entity_type', 'business', 'entity_id', v_id, 'old_data', v_old, 'new_data', v_new), p_context);
  return jsonb_build_object('businessId', v_id, 'created', false, 'industryChanged', v_changed, 'values', p_values);
end $$;

-- Owner. p_input: name, email (lower case), phone. The owner's invitation (pending until setup finishes) and their phone.
create or replace function public.zella_setup_save_owner(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses; v_inv record;
  v_name text := nullif(btrim(coalesce(p_input ->> 'name', '')), ''); v_email text := lower(nullif(btrim(coalesce(p_input ->> 'email', '')), ''));
begin
  if v_name is null or v_email is null then raise exception 'INVALID_INPUT'; end if;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  -- a revoked invitation is left as it is: the save then makes a new pending one
  select id, email, status into v_inv from public.business_invitations
   where business_id = p_business_id and role = 'owner' and status <> 'revoked' order by created_at desc limit 1 for update;
  if found and v_inv.status in ('sent', 'accepted') and v_inv.email is distinct from v_email then raise exception 'INVITE_EMAIL_LOCKED'; end if;
  -- one owner email at a time across businesses: a second save for the same email waits here, then sees the first
  perform pg_advisory_xact_lock(hashtextextended('zella_owner_invite:' || v_email, 0));
  if exists (select 1 from public.business_invitations i where i.email = v_email and i.role = 'owner' and i.business_id <> p_business_id
               and i.status in ('pending', 'sent')) then
    raise exception 'INVITE_ELSEWHERE';
  end if;
  if v_inv.id is not null and v_inv.status not in ('sent', 'accepted') then
    update public.business_invitations set email = v_email, owner_name = v_name, status = 'pending', last_error = null, updated_at = now() where id = v_inv.id;
  elsif v_inv.id is not null then
    update public.business_invitations set owner_name = v_name, updated_at = now() where id = v_inv.id;
  else
    insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role) values (p_business_id, v_email, v_name, v_actor, 'pending', 'owner');
  end if;
  update public.businesses set setup_data = coalesce(setup_data, '{}'::jsonb) || jsonb_build_object('owner', jsonb_build_object('phone', coalesce(p_input ->> 'phone', ''))),
         updated_at = now() where id = p_business_id;
  perform public.zella_setup_save_done(p_business_id, 'owner', b.onboarding_status, 'owner_setup', v_actor, 'owner.saved',
    jsonb_build_object('entity_type', 'business_invitation',
      'old_data', jsonb_build_object('email', public.zella_admin_mask(v_inv.email), 'invitation_status', v_inv.status),
      'new_data', jsonb_build_object('name', v_name, 'email', public.zella_admin_mask(v_email), 'email_changed', v_inv.email is distinct from v_email)), p_context, 'owner');
  return jsonb_build_object('businessId', p_business_id);
end $$;

-- Hours and services. p_input: hours [{weekday, opens, closes}], setup (setup_data.operations), about, knowledge (merged
-- into the receptionist's knowledge_base), booking (the booking rules, or null when the business takes no bookings).
create or replace function public.zella_setup_save_operations(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses; v_agent uuid; c public.ai_agent_configs;
  v_booking jsonb := case when jsonb_typeof(p_input -> 'booking') = 'object' then p_input -> 'booking' end;
begin
  if jsonb_typeof(p_input -> 'hours') is distinct from 'array' or jsonb_typeof(p_input -> 'knowledge') is distinct from 'object' then raise exception 'INVALID_INPUT'; end if;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select a.id into v_agent from public.ai_agents a where a.business_id = p_business_id and a.agent_type = 'receptionist'
   order by a.is_default desc nulls last, a.created_at limit 1;
  if v_agent is null then raise exception 'NO_RECEPTIONIST'; end if;
  select * into c from public.ai_agent_configs where agent_id = v_agent;
  perform public.zella_replace_business_hours(p_business_id, p_input -> 'hours');
  update public.businesses set description = nullif(p_input ->> 'about', ''),
         setup_data = coalesce(setup_data, '{}'::jsonb) || jsonb_build_object('operations', coalesce(p_input -> 'setup', '{}'::jsonb)), updated_at = now()
   where id = p_business_id;
  if c.id is not null then
    update public.ai_agent_configs set knowledge_base = coalesce(knowledge_base, '{}'::jsonb) || (p_input -> 'knowledge'),
           appointment_rules = coalesce(appointment_rules, '{}'::jsonb) || coalesce(v_booking, '{}'::jsonb) || jsonb_build_object('takes_bookings', v_booking is not null),
           updated_at = now() where id = c.id;
  else
    insert into public.ai_agent_configs (agent_id, business_id, business_context, knowledge_base, appointment_rules, updated_at)
    values (v_agent, p_business_id, jsonb_build_object('business_name', b.name, 'industry_id', b.industry_id, 'timezone', b.timezone),
            p_input -> 'knowledge', coalesce(v_booking, '{}'::jsonb) || jsonb_build_object('takes_bookings', v_booking is not null), now());
  end if;
  perform public.zella_setup_save_done(p_business_id, 'operations', b.onboarding_status, 'industry_setup', v_actor, 'business.operations_updated',
    jsonb_build_object('entity_type', 'business', 'entity_id', p_business_id,
      'new_data', jsonb_build_object('hours', jsonb_array_length(p_input -> 'hours'),
        'services', coalesce(jsonb_array_length(case when jsonb_typeof(p_input #> '{knowledge,services}') = 'array' then p_input #> '{knowledge,services}' end), 0),
        'details', coalesce(jsonb_array_length(case when jsonb_typeof(p_input #> '{setup,details}') = 'array' then p_input #> '{setup,details}' end), 0))), p_context);
  return jsonb_build_object('businessId', p_business_id, 'hours', jsonb_array_length(p_input -> 'hours'),
    'services', coalesce(jsonb_array_length(case when jsonb_typeof(p_input #> '{knowledge,services}') = 'array' then p_input #> '{knowledge,services}' end), 0),
    'details', coalesce(jsonb_array_length(case when jsonb_typeof(p_input #> '{setup,details}') = 'array' then p_input #> '{setup,details}' end), 0));
end $$;

-- Team. p_input: team [{id, name, title, phone, email}] in order, colors (the staff palette), days (business_hours.weekday
-- names, Sunday first). A member removed in the wizard is switched off, never deleted. A new member works the opening
-- hours until their own are set. An id that isn't one of this business's active members is a new member (TEN-5).
create or replace function public.zella_setup_save_team(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses; m jsonb; n int := 0; v_id uuid;
  v_kept uuid[] := '{}'; v_reserved uuid[] := '{}'; v_named uuid[] := '{}'; v_added int := 0; v_removed int; v_working jsonb := '{}'; v_has_hours boolean;
  d int; v_day text; h record; v_colors jsonb := coalesce(p_input -> 'colors', '[]'::jsonb); v_key text; v_keys jsonb; v_new_keys jsonb := '{}'; v_try uuid;
begin
  if jsonb_typeof(p_input -> 'team') is distinct from 'array' or jsonb_array_length(p_input -> 'team') > 50
     or jsonb_typeof(p_input -> 'days') is distinct from 'array' or jsonb_array_length(p_input -> 'days') <> 7
     or jsonb_typeof(v_colors) <> 'array' or jsonb_array_length(v_colors) = 0 then
    raise exception 'INVALID_INPUT';
  end if;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  v_has_hours := exists (select 1 from public.business_hours where business_id = p_business_id);
  for d in 0..6 loop
    v_day := p_input -> 'days' ->> d;
    select min(opens) as start, max(closes) as finish into h from public.business_hours where business_id = p_business_id and weekday = d;
    v_working := v_working || jsonb_build_object(v_day, case when h.start is null then jsonb_build_object('on', false)
                   else jsonb_build_object('on', true, 'start', to_char(h.start, 'HH24:MI'), 'end', to_char(h.finish, 'HH24:MI')) end);
  end loop;
  -- each entry's id is read once, as a UUID (any letter case): an id named twice is refused; every id that names one of
  -- this business's active members is that entry's own, so no other entry takes that row (4794912719, 4794912724)
  for m in select x from jsonb_array_elements(p_input -> 'team') x loop
    continue when nullif(btrim(coalesce(m ->> 'name', '')), '') is null;
    v_try := null;
    begin v_try := nullif(m ->> 'id', '')::uuid; exception when others then v_try := null; end;
    if v_try is not null then
      if v_try = any (v_named) then raise exception 'INVALID_INPUT' using detail = 'a team member is named twice'; end if;
      v_named := v_named || v_try;
    end if;
    if nullif(m ->> 'key', '') is not null then
      begin perform (m ->> 'key')::uuid; exception when others then raise exception 'INVALID_INPUT' using detail = 'a team key is not a UUID'; end;
    end if;
  end loop;
  select coalesce(array_agg(s.id), '{}') into v_reserved from public.staff_members s
   where s.business_id = p_business_id and s.is_active and s.id = any (v_named);
  -- a new member is known again only by the client key it was first saved with (setup_data.team_keys), never by its name
  -- and email: a retry whose first answer was lost finds its row; a different person with the same name is a new member
  v_keys := case when jsonb_typeof(b.setup_data -> 'team_keys') = 'object' then b.setup_data -> 'team_keys' else '{}'::jsonb end;
  for m in select x from jsonb_array_elements(p_input -> 'team') x loop
    continue when nullif(btrim(coalesce(m ->> 'name', '')), '') is null;
    v_id := null;
    begin v_id := nullif(m ->> 'id', '')::uuid; exception when others then v_id := null; end;
    v_key := lower(nullif(m ->> 'key', ''));
    if v_id is null or not exists (select 1 from public.staff_members where id = v_id and business_id = p_business_id and is_active) then
      v_id := null;
      if v_key is not null and v_keys ? v_key then
        begin v_try := (v_keys ->> v_key)::uuid; exception when others then v_try := null; end;
        select id into v_id from public.staff_members
         where id = v_try and business_id = p_business_id and is_active and id <> all (v_kept) and id <> all (v_reserved);
      end if;
    end if;
    if v_id is not null then
      update public.staff_members set name = m ->> 'name', title = nullif(m ->> 'title', ''), phone = nullif(m ->> 'phone', ''),
             email = nullif(m ->> 'email', ''), sort_order = n, updated_at = now()
       where id = v_id and business_id = p_business_id;
      v_kept := v_kept || v_id;
    else
      insert into public.staff_members (business_id, name, title, phone, email, sort_order, is_active, color, working_hours, updated_at)
      values (p_business_id, m ->> 'name', nullif(m ->> 'title', ''), nullif(m ->> 'phone', ''), nullif(m ->> 'email', ''), n, true,
              v_colors ->> (n % jsonb_array_length(v_colors)), case when v_has_hours then v_working else '{}'::jsonb end, now())
      returning id into v_id;
      v_kept := v_kept || v_id;
      v_added := v_added + 1;
    end if;
    if v_key is not null then v_new_keys := v_new_keys || jsonb_build_object(v_key, v_id); end if;
    n := n + 1;
  end loop;
  -- the keys of the members still on the team (an earlier key of a member named by id this time stays), for a retry;
  -- a removed member's key goes, so the map stays the size of the team
  v_new_keys := coalesce((select jsonb_object_agg(k.key, k.value) from jsonb_each_text(v_keys) k
                           where k.value ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' and k.value::uuid = any (v_kept)), '{}'::jsonb) || v_new_keys;
  update public.businesses set setup_data = coalesce(setup_data, '{}'::jsonb) || jsonb_build_object('team_keys', v_new_keys), updated_at = now()
   where id = p_business_id;
  update public.staff_members set is_active = false, updated_at = now()
   where business_id = p_business_id and is_active and id <> all (v_kept);
  get diagnostics v_removed = row_count;
  perform public.zella_setup_save_done(p_business_id, 'team', b.onboarding_status, null, v_actor, 'business.team_updated',
    jsonb_build_object('entity_type', 'staff_member',
      'new_data', jsonb_build_object('team', n, 'added', v_added, 'removed', v_removed)), p_context);
  return jsonb_build_object('businessId', p_business_id, 'team', n, 'added', v_added, 'removed', v_removed);
end $$;

-- AI receptionist. p_input: agent_name, personality, tone, capabilities, knowledge / escalation / appointment / voice_config
-- (merged into the configuration, so other steps' answers stay), language (null: not chosen in this request), greeting,
-- voice { changed, voice_id }, audit { personality }. The languages are applied first (the plan decides), then the voice
-- (checked against the approved list and the languages); a refusal of either rolls the whole save back.
create or replace function public.zella_setup_save_receptionist(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses; v_agent uuid; c public.ai_agent_configs;
  v_hash_before text; v_hash_after text; v_r jsonb; v_kb jsonb;
begin
  if jsonb_typeof(p_input -> 'knowledge') is distinct from 'object' or jsonb_typeof(p_input -> 'voice_config') is distinct from 'object' then raise exception 'INVALID_INPUT'; end if;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select a.id into v_agent from public.ai_agents a where a.business_id = p_business_id and a.agent_type = 'receptionist'
   order by a.is_default desc nulls last, a.created_at limit 1;
  if v_agent is null then raise exception 'NO_RECEPTIONIST'; end if;
  select * into c from public.ai_agent_configs where agent_id = v_agent;
  -- what calls get now (zella_assistant_delivery_status's hash), before and after, for the audit row (COM-04)
  begin v_hash_before := md5((public.zella_assistant_config(p_business_id) -> 'assistant')::text); exception when others then v_hash_before := null; end;
  if jsonb_typeof(p_input -> 'language') = 'string' then
    v_r := public.zella_setup_language_apply(p_business_id, p_input ->> 'language', nullif(p_input ->> 'greeting', ''));
    if v_r ->> 'ok' = 'false' and v_r ->> 'reason' = 'PLAN_LANGUAGES' then
      raise exception 'PLAN_LANGUAGES' using detail = coalesce(v_r -> 'plan', 'null'::jsonb)::text;
    end if;   -- other refusals (the greeting) stay warnings of the live sync, as before
  end if;
  if coalesce((p_input #>> '{voice,changed}')::boolean, false) then
    v_r := public.zella_setup_voice_apply(p_business_id, nullif(p_input #>> '{voice,voice_id}', ''), v_actor);
    if v_r ->> 'ok' = 'false' then raise exception 'VOICE_REFUSED' using detail = coalesce(v_r ->> 'reason', 'UNKNOWN_VOICE'); end if;
  end if;
  update public.ai_agents set name = coalesce(nullif(p_input ->> 'agent_name', ''), 'AI Receptionist'), updated_at = now() where id = v_agent;
  if c.id is not null then
    update public.ai_agent_configs set personality = p_input ->> 'personality', tone = coalesce(p_input ->> 'tone', ''),
           capabilities = coalesce(p_input -> 'capabilities', '[]'::jsonb),
           knowledge_base = coalesce(knowledge_base, '{}'::jsonb) || (p_input -> 'knowledge'),
           escalation_rules = coalesce(escalation_rules, '{}'::jsonb) || coalesce(p_input -> 'escalation', '{}'::jsonb),
           appointment_rules = coalesce(appointment_rules, '{}'::jsonb) || coalesce(p_input -> 'appointment', '{}'::jsonb),
           voice_config = coalesce(voice_config, '{}'::jsonb) || (p_input -> 'voice_config'),
           business_context = coalesce(business_context, '{}'::jsonb) || jsonb_build_object('business_name', b.name, 'industry_id', b.industry_id, 'timezone', b.timezone),
           updated_at = now()
     where id = c.id
    returning knowledge_base into v_kb;
  else
    insert into public.ai_agent_configs (agent_id, business_id, personality, tone, capabilities, knowledge_base, escalation_rules, appointment_rules,
                                         voice_config, business_context, updated_at)
    values (v_agent, p_business_id, p_input ->> 'personality', coalesce(p_input ->> 'tone', ''), coalesce(p_input -> 'capabilities', '[]'::jsonb),
            p_input -> 'knowledge', coalesce(p_input -> 'escalation', '{}'::jsonb), coalesce(p_input -> 'appointment', '{}'::jsonb), p_input -> 'voice_config',
            jsonb_build_object('business_name', b.name, 'industry_id', b.industry_id, 'timezone', b.timezone), now())
    returning knowledge_base into v_kb;
  end if;
  begin v_hash_after := md5((public.zella_assistant_config(p_business_id) -> 'assistant')::text); exception when others then v_hash_after := null; end;
  perform public.zella_setup_save_done(p_business_id, 'receptionist', b.onboarding_status, 'ai_setup', v_actor, 'ai_receptionist.updated',
    jsonb_build_object('entity_type', 'ai_agent',
      'old_data', jsonb_build_object(
        'services', coalesce(jsonb_array_length(case when jsonb_typeof(c.knowledge_base -> 'services') = 'array' then c.knowledge_base -> 'services' end), 0),
        'faqs', coalesce(jsonb_array_length(case when jsonb_typeof(c.knowledge_base -> 'faqs') = 'array' then c.knowledge_base -> 'faqs' end), 0),
        'personality', c.personality, 'config_hash', v_hash_before),
      'new_data', jsonb_build_object(
        'services', coalesce(jsonb_array_length(case when jsonb_typeof(v_kb -> 'services') = 'array' then v_kb -> 'services' end), 0),
        'faqs', coalesce(jsonb_array_length(case when jsonb_typeof(v_kb -> 'faqs') = 'array' then v_kb -> 'faqs' end), 0),
        'personality', (select personality from public.ai_agent_configs where agent_id = v_agent), 'config_hash', v_hash_after)), p_context, 'receptionist');
  return jsonb_build_object('businessId', p_business_id,
    'services', coalesce(jsonb_array_length(case when jsonb_typeof(v_kb -> 'services') = 'array' then v_kb -> 'services' end), 0),
    'faqs', coalesce(jsonb_array_length(case when jsonb_typeof(v_kb -> 'faqs') = 'array' then v_kb -> 'faqs' end), 0),
    'configHash', v_hash_after);
end $$;

-- Phone and integrations. p_input: choices (setup_data.integrations, built and checked by the edge function), audit
-- { phone_mode, calendar, email, lead_sources } as the request gave them.
create or replace function public.zella_setup_save_integrations(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses; v_prior jsonb; v_spam jsonb; v_ip inet;
begin
  if jsonb_typeof(p_input -> 'choices') is distinct from 'object' then raise exception 'INVALID_INPUT'; end if;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  v_prior := case when jsonb_typeof(b.setup_data -> 'integrations') = 'object' then b.setup_data -> 'integrations' else '{}'::jsonb end;
  update public.businesses set setup_data = coalesce(setup_data, '{}'::jsonb) || jsonb_build_object('integrations', p_input -> 'choices'), updated_at = now()
   where id = p_business_id;
  -- its spam settings in the same transaction, when the request carries them: then the Phone step is complete (owner
  -- decision, 4 Dec 2026); without them it gets no marker, and the spam save records it once it has run
  if jsonb_typeof(p_input -> 'spam') = 'object' then
    v_spam := public.zella_setup_spam_write(p_business_id, p_input -> 'spam', v_actor);
    begin v_ip := nullif(p_context ->> 'ip', '')::inet; exception when others then v_ip := null; end;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data, ip_address, user_agent)
    values (p_business_id, v_actor, 'spam.settings_updated', 'business', p_business_id,
            v_spam || case when v_ip is not null or nullif(p_context ->> 'user_agent', '') is not null
                           then jsonb_build_object('client_reported', jsonb_build_array('ip_address', 'user_agent')) else '{}'::jsonb end,
            v_ip, left(nullif(p_context ->> 'user_agent', ''), 300));
  end if;
  -- choices alone record no marker and leave the ladder (4794949543): communications_setup would read as the receptionist
  -- saved on resume; the spam save that completes Phone moves it
  perform public.zella_setup_save_done(p_business_id, case when v_spam is not null then 'integrations' end, b.onboarding_status,
    case when v_spam is not null then 'communications_setup' end, v_actor, 'integrations.preferences_updated',
    jsonb_build_object('entity_type', 'business', 'entity_id', p_business_id,
      'old_data', jsonb_build_object('phone_mode', v_prior #> '{phone,mode}', 'calendar', v_prior -> 'calendar', 'email', v_prior -> 'email', 'lead_sources', v_prior -> 'lead_sources'),
      'new_data', (select jsonb_build_object('phone_mode', i #> '{phone,mode}', 'calendar', i -> 'calendar', 'email', i -> 'email', 'lead_sources', i -> 'lead_sources')
                   from (select setup_data -> 'integrations' as i from public.businesses where id = p_business_id) x)), p_context, 'integrations');
  return jsonb_build_object('businessId', p_business_id);
end $$;

-- Spam protection. p_input: the settings, clamped by the edge function to the table's own limits (one row per business).
-- The spam settings row of a business (one per business), written for p_actor; answers the settings as saved, under the
-- keys p_input gave. Used by the Phone save and the spam save, inside their transactions.
create or replace function public.zella_setup_spam_write(p_business_id uuid, p_input jsonb, p_actor uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.spam_settings; v_settings jsonb;
begin
  if jsonb_typeof(p_input) is distinct from 'object' then raise exception 'INVALID_INPUT'; end if;
  s := jsonb_populate_record(null::public.spam_settings, p_input || jsonb_build_object('business_id', p_business_id, 'updated_by', p_actor, 'updated_at', now()));
  insert into public.spam_settings (business_id, enabled, call_screening, ai_spam_handling, repeat_call_limit, repeat_window_minutes, sms_monitoring,
    sms_flood_limit, email_monitoring, email_flood_limit, booking_protection, booking_daily_limit, auto_restrict, notify_high_risk, updated_at, updated_by)
  values (p_business_id, s.enabled, s.call_screening, s.ai_spam_handling, s.repeat_call_limit, s.repeat_window_minutes, s.sms_monitoring,
    s.sms_flood_limit, s.email_monitoring, s.email_flood_limit, s.booking_protection, s.booking_daily_limit, s.auto_restrict, s.notify_high_risk, now(), p_actor)
  on conflict (business_id) do update set enabled = excluded.enabled, call_screening = excluded.call_screening, ai_spam_handling = excluded.ai_spam_handling,
    repeat_call_limit = excluded.repeat_call_limit, repeat_window_minutes = excluded.repeat_window_minutes, sms_monitoring = excluded.sms_monitoring,
    sms_flood_limit = excluded.sms_flood_limit, email_monitoring = excluded.email_monitoring, email_flood_limit = excluded.email_flood_limit,
    booking_protection = excluded.booking_protection, booking_daily_limit = excluded.booking_daily_limit, auto_restrict = excluded.auto_restrict,
    notify_high_risk = excluded.notify_high_risk, updated_at = excluded.updated_at, updated_by = excluded.updated_by;
  select jsonb_object_agg(k, to_jsonb(x) -> k) into v_settings from public.spam_settings x, jsonb_object_keys(p_input) k
   where x.business_id = p_business_id and to_jsonb(x) ? k;
  return v_settings;
end $$;

-- Spam protection on its own (an older wizard's second Phone call). The Phone marker only when the Phone choices are
-- saved too (owner decision, 4 Dec 2026): a spam save before them records none.
create or replace function public.zella_setup_save_spam(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses; v_settings jsonb;
begin
  if jsonb_typeof(p_input) is distinct from 'object' then raise exception 'INVALID_INPUT'; end if;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  v_settings := public.zella_setup_spam_write(p_business_id, p_input, v_actor);
  perform public.zella_setup_save_done(p_business_id, case when b.setup_data ? 'integrations' then 'integrations' end, b.onboarding_status,
    case when b.setup_data ? 'integrations' then 'communications_setup' end, v_actor,
    'spam.settings_updated', jsonb_build_object('entity_type', 'business', 'entity_id', p_business_id, 'new_data', v_settings), p_context);
  return jsonb_build_object('businessId', p_business_id, 'saved', true, 'settings', v_settings);
end $$;

-- Automations. p_input: standard [{trigger_type, enabled, name, description, trigger_config, actions}] (built by the edge
-- function from its definitions), rules [{name, enabled, notify_via}] or null (the industry's rules; a name that isn't
-- one of this business's industry rules is skipped), daily_report (absent: not in the request) { enabled, hour, roles,
-- period }, early (true: the early on/off step, the ladder doesn't move), start_on_save (ZELLA_AUTOMATIONS_START_ON_SAVE),
-- audit { enabled }. Each status comes from zella_setup_automation_status.
create or replace function public.zella_setup_save_automations(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses; a jsonb; v_cur record; v_st record;
  v_on boolean; v_prior jsonb; v_key text; v_preset record; v_report jsonb;
  v_hour int; v_roles jsonb;
begin
  -- the server's rows are still checked: the switch is a real true or false; a trigger is a plain kind name; an action is
  -- only {type}, so no destination, body or other field can be stored through this save (F3)
  if jsonb_typeof(p_input -> 'start_on_save') is distinct from 'boolean'
     or jsonb_typeof(p_input -> 'standard') is distinct from 'array'
     or exists (select 1 from jsonb_array_elements(p_input -> 'standard') x
                 where coalesce(x ->> 'trigger_type', '') !~ '^[a-z][a-z_]{1,39}$' or nullif(x ->> 'name', '') is null
                    or jsonb_typeof(x -> 'enabled') is distinct from 'boolean'
                    or jsonb_typeof(x -> 'trigger_config') is distinct from 'object' or jsonb_typeof(x -> 'actions') is distinct from 'array'
                    or jsonb_array_length(x -> 'actions') > 10
                    or exists (select 1 from jsonb_array_elements(x -> 'actions') y
                                where jsonb_typeof(y) <> 'object' or (select array_agg(k) from jsonb_object_keys(y) k) <> array['type']
                                   or coalesce(y ->> 'type', '') !~ '^[a-z][a-z_]{1,39}$'))
     or (select count(*) <> count(distinct x ->> 'trigger_type') from jsonb_array_elements(p_input -> 'standard') x) then
    raise exception 'INVALID_INPUT';
  end if;
  v_on := (p_input ->> 'start_on_save')::boolean;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select coalesce(jsonb_agg(t.trigger_type order by t.trigger_type), '[]'::jsonb) into v_prior from public.automations t
   where t.business_id = p_business_id and t.status <> 'disabled' and t.trigger_type in (select x ->> 'trigger_type' from jsonb_array_elements(p_input -> 'standard') x);
  for a in select x from jsonb_array_elements(p_input -> 'standard') x loop
    select id, status into v_cur from public.automations where business_id = p_business_id and trigger_type = a ->> 'trigger_type' order by created_at limit 1;
    v_st := public.zella_setup_automation_status('standard', coalesce((a ->> 'enabled')::boolean, false), v_cur.status, b.onboarding_status,
                                                 b.is_active, b.suspended_at, b.cancelled_at, v_on);
    if v_cur.id is not null then
      update public.automations set name = a ->> 'name', description = a ->> 'description', status = v_st.status, trigger_config = a -> 'trigger_config',
             actions = a -> 'actions', conditions = '{}'::jsonb, updated_at = now(),
             paused_by_suspension = case when v_on then v_st.paused_by_suspension else paused_by_suspension end
       where id = v_cur.id;
    else
      insert into public.automations (business_id, name, description, trigger_type, status, trigger_config, actions, conditions, created_by, paused_by_suspension)
      values (p_business_id, a ->> 'name', a ->> 'description', a ->> 'trigger_type', v_st.status, a -> 'trigger_config', a -> 'actions', '{}'::jsonb, v_actor,
              case when v_on then v_st.paused_by_suspension else false end);
    end if;
  end loop;
  if jsonb_typeof(p_input -> 'rules') = 'array' then
    v_key := coalesce(public.zella_industry_key_for(p_business_id)::text, 'other');
    for a in select x from jsonb_array_elements(p_input -> 'rules') x loop
      select p.name, p.description, p.trigger_type, p.trigger_config into v_preset from public.industry_automation_presets p
       where p.name = a ->> 'name' and (v_key = 'other' or p.industry_key in (v_key, 'general')) limit 1;
      continue when v_preset.name is null;
      v_st := public.zella_setup_automation_status('rule', coalesce((a ->> 'enabled')::boolean, false), null, b.onboarding_status,
                                                   b.is_active, b.suspended_at, b.cancelled_at, v_on);
      select id, trigger_config into v_cur from public.automations where business_id = p_business_id and name = v_preset.name limit 1;
      if v_cur.id is not null then
        update public.automations set status = v_st.status, updated_at = now(),
               trigger_config = coalesce(v_cur.trigger_config, '{}'::jsonb) || jsonb_build_object('notify_via', coalesce(nullif(a ->> 'notify_via', ''), 'both')),
               paused_by_suspension = case when v_on then v_st.paused_by_suspension else paused_by_suspension end
         where id = v_cur.id;
      else
        insert into public.automations (business_id, name, description, trigger_type, status, trigger_config, actions, conditions, paused_by_suspension)
        values (p_business_id, v_preset.name, v_preset.description, v_preset.trigger_type, v_st.status,
                coalesce(v_preset.trigger_config, '{}'::jsonb) || jsonb_build_object('notify_via', coalesce(nullif(a ->> 'notify_via', ''), 'both')),
                '[]'::jsonb, '{}'::jsonb, case when v_on then v_st.paused_by_suspension else false end);
      end if;
      v_cur := null; v_preset := null;
    end loop;
  end if;
  -- the daily report, only when the request carries the choice: sent at the hour chosen here, never an assumed one
  if p_input ? 'daily_report' and jsonb_typeof(p_input -> 'daily_report') = 'object' then
    v_report := p_input -> 'daily_report';
    if coalesce((v_report ->> 'enabled')::boolean, false) then
      v_hour := (v_report ->> 'hour')::int;
      v_roles := coalesce(v_report -> 'roles', '[]'::jsonb);
      perform public.zella_set_report_schedule(p_business_id, 'daily_summary', jsonb_build_object('enabled', true, 'local_hour', v_hour,
        'recipient_roles', case when jsonb_array_length(v_roles) > 0 then v_roles else '["owner"]'::jsonb end,
        'period', coalesce(nullif(v_report ->> 'period', ''), 'yesterday')));
    else
      begin
        perform public.zella_set_report_schedule(p_business_id, 'daily_summary', '{"enabled": false}'::jsonb);
      exception when others then
        if sqlerrm not like '%HOUR_REQUIRED%' then raise; end if;   -- no schedule yet: nothing to switch off
      end;
    end if;
  end if;
  perform public.zella_setup_save_done(p_business_id, 'automations', b.onboarding_status,
    case when coalesce((p_input ->> 'early')::boolean, false) then null else 'automation_setup' end, v_actor, 'automations.updated',
    jsonb_build_object('entity_type', 'automations',
      'old_data', jsonb_build_object('enabled', v_prior),
      'new_data', jsonb_build_object('enabled', (select coalesce(jsonb_agg(t.trigger_type order by t.trigger_type), '[]'::jsonb) from public.automations t
                    where t.business_id = p_business_id and t.status <> 'disabled'
                      and t.trigger_type in (select x ->> 'trigger_type' from jsonb_array_elements(p_input -> 'standard') x)))), p_context);
  return jsonb_build_object('businessId', p_business_id);
end $$;

-- CRM words. p_input: overrides (cleaned). The CRM step's marker. The audit row says the words as saved.
create or replace function public.zella_setup_save_terminology(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses;
begin
  if jsonb_typeof(p_input -> 'overrides') is distinct from 'object' then raise exception 'INVALID_INPUT'; end if;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  update public.businesses set terminology_overrides = p_input -> 'overrides', updated_at = now() where id = p_business_id;
  perform public.zella_setup_save_done(p_business_id, 'crm', b.onboarding_status, 'industry_setup', v_actor, 'terminology.updated',
    jsonb_build_object('entity_type', 'business', 'entity_id', p_business_id,
      'old_data', jsonb_build_object('overrides', coalesce(b.terminology_overrides, '{}'::jsonb)),
      'new_data', jsonb_build_object('overrides', (select terminology_overrides from public.businesses where id = p_business_id))), p_context);
  return jsonb_build_object('businessId', p_business_id);
end $$;

-- Execute rights (SEC-6, SEC-7): the nine saves, the helpers, the rules and the live sync are server only.
do $$
declare s text;
begin
  for s in select unnest(array['zella_setup_save_authorize(uuid)', 'zella_setup_save_mark(uuid,text,text)', 'zella_setup_spam_write(uuid,jsonb,uuid)',
           'zella_setup_save_done(uuid,text,text,text,uuid,text,jsonb,jsonb,text)', 'zella_setup_transfer_patch(text,text,text,text,text,text)',
           'zella_setup_fallback_patch(text,text,text)',
           'zella_setup_automation_status(text,boolean,text,text,boolean,timestamp with time zone,timestamp with time zone,boolean)',
           'zella_setup_live_sync(uuid)']) loop
    execute format('revoke all on function public.%s from public, anon, authenticated', s);
  end loop;
  grant execute on function public.zella_setup_live_sync(uuid) to service_role;
  for s in select unnest(array['zella_setup_save_business(uuid,uuid,jsonb,uuid,jsonb)', 'zella_setup_save_owner(uuid,uuid,jsonb,jsonb)',
           'zella_setup_save_operations(uuid,uuid,jsonb,jsonb)', 'zella_setup_save_team(uuid,uuid,jsonb,jsonb)', 'zella_setup_save_receptionist(uuid,uuid,jsonb,jsonb)',
           'zella_setup_save_integrations(uuid,uuid,jsonb,jsonb)', 'zella_setup_save_spam(uuid,uuid,jsonb,jsonb)', 'zella_setup_save_automations(uuid,uuid,jsonb,jsonb)',
           'zella_setup_save_terminology(uuid,uuid,jsonb,jsonb)']) loop
    execute format('revoke all on function public.%s from public, anon, authenticated', s);
    execute format('grant execute on function public.%s to service_role', s);
  end loop;
end $$;

commit;
