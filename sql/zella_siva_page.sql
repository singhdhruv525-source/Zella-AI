-- Zella Voice: the Siva page (D-380; UX-3, AI-4, TEN-9). The receptionist's name, voice, greeting, tone and call rules are one draft, published together.
-- Rules DB-3 (version guards), NN-1 and TEN-5 (one business only), SEC-6 and SEC-7 (execute rights), NN-6 (the database decides).
--   1. ai_agents.answers_calls (true): switched off by an owner or admin, a call goes to the business's own number (its fallback number). It needs that
--      number to be switched off, and with none that works at the time of a call the receptionist answers: a call is never dropped for it.
--   2. Changed, each kept in zella_function_archive: zella_save_agent_config_draft (a version also holds name, voice_id and greeting),
--      zella_validate_agent_config (checks them), zella_publish_agent_config (applies them, keeps the newest number on what goes live, and never brings
--      back an old fallback number), zella_agent_config_current (reads them), zella_assistant_for_call (the switch, after the payment check).
--   3. New: zella_siva_page (all of it in one read), zella_siva_draft_save, _discard, _publish, zella_siva_restore, zella_siva_answering, zella_booking_rules_save
--      and zella_siva_week. Each save says which state it was made on; another person's change in between is refused (CHANGED_SINCE), never overwritten.
--   4. A receptionist's settings and versions are read by the business's owners, admins and managers only. Every member could read them, with the
--      instructions and the transfer number.
-- Who: owners, admins and managers read; owners and admins change (zella_can_change_settings). Texts: only a business whose plan has AI texting,
-- while Zella Voice texting is live, never a regulated industry (the same rules as zella_setup_save_ai_texting); switching off always works.
-- Verify: tests/siva_page/run.sh (isolated database only). Rollback: sql/rollback/zella_siva_page_rollback.sql. Needs the owner's approval (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;

create or replace function pg_temp.olds() returns table (sig text, want text, mine text) language sql as $$ values
/*olds*/
  ('public.zella_save_agent_config_draft(uuid,jsonb)', '0d38ef1fff2aa7a0b24083a6fb60b1ad', 'c7e5b537ffc19d8cf6a1e5375331a1e2'),
  ('public.zella_validate_agent_config(uuid)', '6280a8e86e54b569934c9bb1bf8cf404', '2dcabc684d8bea8b1c4e44f532ace97e'),
  ('public.zella_publish_agent_config(uuid)', 'b20c1d05c2d91c14419b7585bf83da63', '11902398c643a98ec958a3edd39711f4'),
  ('public.zella_agent_config_current(uuid)', '3437c0329f387ba93d32e105a4e947d8', '3a331e394717316338acc820ded89429'),
  ('public.zella_assistant_for_call(text,text,text)', 'e4ca56fd5136e16e2b1aebdf871e69e6', 'f8a408cc8bbdb13bfd2934815be094d2')
/*end*/ $$;
do $$
declare r record; v_old integer; v_mine integer; v_new integer;
begin
  for r in select * from (values
/*deps*/
  ('public.zella_rollback_agent_config(uuid)', '471440307f3f55bf17e18d23e2aca870'),
  ('public.zella_fallback_number(uuid,text)', '2a6a5a660dde0e3347a6be53efd3ce16'),
  ('public.zella_can_change_settings(uuid)', '9d7c49019064ff1dbbcd54cf2e001a66'),
  ('public.zella_can_manage(uuid)', '3a5ca2b345a16470e6bff8a5f7bd4a28'),
  ('public.zella_mfa_satisfied()', '2a448f1e76356f4cf38478127cc83ce3'),
  ('public.zella_ai_texting_offer(uuid)', '97ece46ca1492a8e3275e8cdc4559e7d'),
  ('public.zella_ai_texting_state(uuid)', 'a88674a1ba3f2b115fe5e3a948fe6f8e'),
  ('public.zella_business_voice_get(uuid)', 'f5240e73c63a1e2b46487eb6a8d777a3'),
  ('public.zella_voice_fits(uuid,jsonb)', '6ff082285be410417c2a22bba2add081'),
  ('public.zella_ai_disclosure(text)', '69684bfaae2d59ae0a58d3ac9c1fd26e'),
  ('public.zella_us_destination_problem(text)', 'fbb10fbf9e0660953403dfc643b93bcc')
/*end*/) x(sig, want) loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then
      raise exception 'VERSION_MISMATCH: % is not the version this file relies on', r.sig;
    end if;
  end loop;
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want), count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = mine) into v_old, v_mine from pg_temp.olds();
  select count(*) into v_new from pg_proc where pronamespace = 'public'::regnamespace and (proname like 'zella\_siva\_%' or proname = 'zella_booking_rules_save');
  if v_old = 5 and v_new = 0 and not exists (select 1 from pg_attribute where attrelid = 'public.ai_agents'::regclass and attname = 'answers_calls' and not attisdropped) then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    select 'zella_siva_page', sig, pg_get_functiondef(to_regprocedure(sig)), want from pg_temp.olds();
  elsif v_mine = 5 and v_new = 14 and (select md5(string_agg(md5(pg_get_functiondef(oid)), ',' order by oid::regprocedure::text collate "C")) from pg_proc
         where pronamespace = 'public'::regnamespace and (proname like 'zella\_siva\_%' or proname = 'zella_booking_rules_save')) = '488d5570430b32aa799fc39135efafc8' then
    if (select count(*) from pg_temp.olds() o join public.zella_function_archive z on z.migration = 'zella_siva_page' and z.signature = o.sig and z.definition_md5 = o.want and md5(z.definition) = o.want) <> 5 then
      raise exception 'VERSION_MISMATCH: an archived original is missing';
    end if;
  else
    raise exception 'VERSION_MISMATCH: a function is neither the version this file replaces nor this file''s';
  end if;
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 1. The switch, and the record of a call it sent on
alter table public.ai_agents add column if not exists answers_calls boolean not null default true;
comment on column public.ai_agents.answers_calls is 'The receptionist answers this business''s calls (D-380). False: a call goes to the business''s own number; written only by zella_siva_answering';
do $$ begin
  if (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.assistant_deliveries'::regclass and conname = 'assistant_deliveries_outcome_check') not like '%forwarded_off%' then
    alter table public.assistant_deliveries drop constraint assistant_deliveries_outcome_check;
    alter table public.assistant_deliveries add constraint assistant_deliveries_outcome_check check (outcome in ('served', 'not_ready', 'unknown_number', 'forwarded_usage', 'closed_usage',
      'over_call_limit', 'forwarded_payment', 'closed_payment', 'forwarded_off'));
  end if;
end $$;
-- the settings and their versions: owners, admins and managers
drop policy if exists agent_config_versions_read on public.agent_config_versions;
drop policy if exists agent_config_versions_select on public.agent_config_versions;
create policy agent_config_versions_select on public.agent_config_versions for select to authenticated using (public.zella_can_manage(business_id));
drop policy if exists "business members can view ai agent configs" on public.ai_agent_configs;
drop policy if exists ai_agent_configs_select on public.ai_agent_configs;
create policy ai_agent_configs_select on public.ai_agent_configs for select to authenticated using (exists (select 1 from public.ai_agents a where a.id = agent_id and public.zella_can_manage(a.business_id)));

---------------------------------------------------------------------------------------------------------------------
-- 2. The five functions there already were
CREATE OR REPLACE FUNCTION public.zella_save_agent_config_draft(p_agent_id uuid, p_config jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_b uuid; v_v integer; v_id uuid; v_allowed text[] := array['system_prompt','personality','tone','goals','capabilities','knowledge_base','escalation_rules','appointment_rules','voice_config','business_context','name','voice_id','greeting'];   -- zella_siva_page: the name, voice and greeting are part of a version
begin
  select business_id into v_b from public.ai_agents where id = p_agent_id;
  if v_b is null or not public.zella_can_change_settings(v_b) then raise exception 'NOT_ALLOWED'; end if;
  select coalesce(max(version), 0) + 1 into v_v from public.agent_config_versions where agent_id = p_agent_id;
  insert into public.agent_config_versions (business_id, agent_id, version, config, created_by)
  values (v_b, p_agent_id, v_v, (select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) from jsonb_each(p_config) e where e.key = any (v_allowed)), auth.uid()) returning id into v_id;
  return v_id;
end $function$
;

CREATE OR REPLACE FUNCTION public.zella_validate_agent_config(p_version_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v record; v_errs jsonb := '[]'::jsonb; c jsonb; v_g text;
begin
  select * into v from public.agent_config_versions where id = p_version_id for update;
  if not found or (auth.uid() is not null and not public.zella_can_change_settings(v.business_id)) then raise exception 'NOT_ALLOWED'; end if;
  if v.status in ('published', 'superseded') then raise exception 'ALREADY_PUBLISHED'; end if;
  c := v.config;
  if length(coalesce(trim(c ->> 'system_prompt'), '')) < 20 then v_errs := v_errs || '["The instructions are missing or too short."]'::jsonb; end if;
  if coalesce(c ->> 'system_prompt', '') ~* '(sk-[a-z0-9]{16,}|api[_-]?key|password\s*[:=])' then v_errs := v_errs || '["The instructions contain what looks like a secret key or password. Remove it."]'::jsonb; end if;
  if c ? 'capabilities' and jsonb_typeof(c -> 'capabilities') not in ('object', 'array') then v_errs := v_errs || '["Capabilities are not in a valid format."]'::jsonb; end if;
  if c ? 'escalation_rules' and jsonb_typeof(c -> 'escalation_rules') <> 'object' then v_errs := v_errs || '["Escalation rules are not in a valid format."]'::jsonb; end if;
  if not (c ? 'escalation_rules') or coalesce(c -> 'escalation_rules', '{}'::jsonb) = '{}'::jsonb then v_errs := v_errs || '["Say how callers reach a person (escalation rules)."]'::jsonb; end if;
  -- zella_siva_page: what else a version holds, checked the way each is checked when it is saved on its own
  if c ? 'name' and (jsonb_typeof(c -> 'name') <> 'string' or length(btrim(c ->> 'name')) not between 1 and 80) then v_errs := v_errs || '["The name needs 1 to 80 characters."]'::jsonb; end if;
  if nullif(c ->> 'greeting', '') is not null then
    v_g := btrim(regexp_replace(c ->> 'greeting', '\s+', ' ', 'g'));
    if length(v_g) not between 5 and 200 then v_errs := v_errs || '["The greeting needs 5 to 200 characters."]'::jsonb;
    elsif v_g ~ '(https?://|www\.|[<>\[\]`]|\{(?!name\}))' then v_errs := v_errs || '["The greeting can''t have links or symbols such as < or [."]'::jsonb;
    elsif coalesce((select l.primary_language from public.business_languages l where l.business_id = v.business_id), 'en-US') like 'en%' and v_g !~* (public.zella_ai_disclosure('en-US') ->> 'marker') then
      v_errs := v_errs || '["The greeting has to say that the caller is speaking with an AI."]'::jsonb; end if;
  end if;
  if nullif(c ->> 'voice_id', '') is not null and not exists (select 1 from jsonb_array_elements(public.zella_voice_choices()) x where x ->> 'id' = c ->> 'voice_id' and public.zella_voice_fits(v.business_id, x)) then
    v_errs := v_errs || '["The voice isn''t offered any more. Choose another one."]'::jsonb; end if;
  if jsonb_typeof(c -> 'escalation_rules') = 'object' then
    if c #>> '{escalation_rules,transfer_enabled}' = 'true' and nullif(c #>> '{escalation_rules,transfer_number}', '') is null then v_errs := v_errs || '["Enter the number calls are transferred to."]'::jsonb;
    elsif nullif(c #>> '{escalation_rules,transfer_number}', '') is not null and c #>> '{escalation_rules,transfer_number}' is distinct from (select a.escalation_rules ->> 'transfer_number' from public.ai_agent_configs a where a.agent_id = v.agent_id)
      and public.zella_us_destination_problem(c #>> '{escalation_rules,transfer_number}') is not null then v_errs := v_errs || '["Calls can be transferred only to a US phone number."]'::jsonb; end if;
    if c #>> '{escalation_rules,after_hours_mode}' not in ('take_message', 'book_only', 'info_only') then v_errs := v_errs || '["Choose what happens after hours."]'::jsonb; end if;
  end if;
  update public.agent_config_versions set status = case when jsonb_array_length(v_errs) = 0 then 'valid' else 'invalid' end, validation_errors = v_errs where id = p_version_id;
  return v_errs;
end $function$
;

CREATE OR REPLACE FUNCTION public.zella_publish_agent_config(p_version_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v record; c jsonb; v_n integer; v_g text; v_voice text; v_old public.business_languages;
begin
  select * into v from public.agent_config_versions where id = p_version_id for update;
  if not found or not public.zella_can_change_settings(v.business_id) then raise exception 'NOT_ALLOWED'; end if;
  if v.status <> 'valid' then raise exception 'NOT_VALID'; end if;   -- only a validated version can go live
  c := v.config;
  -- zella_siva_page: one publish at a time per receptionist, and the version that goes live always has the newest number
  perform 1 from public.ai_agents where id = v.agent_id for update;
  select max(version) into v_n from public.agent_config_versions where agent_id = v.agent_id;
  if v.version < v_n then update public.agent_config_versions set version = v_n + 1 where id = p_version_id; v.version := v_n + 1; end if;
  -- the number calls go to when the receptionist doesn't answer is set on its own (zella_owner_set_fallback_number): a version never brings back an old one
  if jsonb_typeof(c -> 'escalation_rules') = 'object' then
    c := jsonb_set(c, '{escalation_rules}', ((c -> 'escalation_rules') - 'fallback_number')
      || coalesce((select jsonb_build_object('fallback_number', a.escalation_rules -> 'fallback_number') from public.ai_agent_configs a where a.agent_id = v.agent_id and a.escalation_rules ? 'fallback_number'), '{}'::jsonb));
  end if;
  -- the name, voice and greeting, only when this version holds them (one saved before zella_siva_page doesn't)
  if c ? 'name' then update public.ai_agents set name = btrim(c ->> 'name'), updated_at = now() where id = v.agent_id and name is distinct from btrim(c ->> 'name'); end if;
  if c ? 'voice_id' then
    v_voice := nullif(c ->> 'voice_id', '');
    if v_voice is distinct from (select b.voice_id from public.business_voice b where b.business_id = v.business_id) then perform public.zella_business_voice_save(v.business_id, v_voice); end if;
  end if;
  if c ? 'greeting' then
    v_g := nullif(btrim(regexp_replace(coalesce(c ->> 'greeting', ''), '\s+', ' ', 'g')), '');
    select * into v_old from public.business_languages where business_id = v.business_id for update;
    if v_g is distinct from v_old.greeting then
      insert into public.business_languages (business_id, greeting, updated_by, updated_at) values (v.business_id, v_g, auth.uid(), now())
      on conflict (business_id) do update set greeting = excluded.greeting, updated_by = excluded.updated_by, updated_at = now();
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
      values (v.business_id, auth.uid(), 'receptionist.greeting_changed', 'business', v.business_id, jsonb_build_object('greeting', v_old.greeting), jsonb_build_object('greeting', v_g, 'version', v.version));
    end if;
  end if;
  update public.ai_agent_configs set system_prompt = coalesce(c ->> 'system_prompt', system_prompt), personality = coalesce(c ->> 'personality', personality), tone = coalesce(c ->> 'tone', tone),
         goals = coalesce(c -> 'goals', goals), capabilities = coalesce(c -> 'capabilities', capabilities), knowledge_base = coalesce(c -> 'knowledge_base', knowledge_base),
         escalation_rules = coalesce(c -> 'escalation_rules', escalation_rules), appointment_rules = coalesce(c -> 'appointment_rules', appointment_rules),
         voice_config = coalesce(c -> 'voice_config', voice_config), business_context = coalesce(c -> 'business_context', business_context), updated_at = now()
   where agent_id = v.agent_id;
  update public.agent_config_versions set status = 'superseded' where agent_id = v.agent_id and status = 'published';
  update public.agent_config_versions set status = 'published', published_by = auth.uid(), published_at = now(), sync_status = 'pending' where id = p_version_id;
  perform public.zella_notify_owners(v.business_id, 'agent_config_published', 'AI receptionist updated', 'Version ' || v.version || ' was published. It goes live once it has synced.', 'info', 'receptionist');
  return v.version;
end $function$
;

CREATE OR REPLACE FUNCTION public.zella_agent_config_current(p_agent_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_b uuid; c record;
begin
  select business_id into v_b from public.ai_agents where id = p_agent_id;
  if v_b is null or not public.zella_can_manage(v_b) then raise exception 'NOT_ALLOWED'; end if;
  select * into c from public.ai_agent_configs where agent_id = p_agent_id;
  if not found then return '{}'::jsonb; end if;
  return jsonb_strip_nulls(jsonb_build_object(
    'system_prompt', c.system_prompt, 'personality', c.personality, 'tone', c.tone, 'goals', c.goals,
    'capabilities', c.capabilities, 'knowledge_base', c.knowledge_base, 'escalation_rules', c.escalation_rules,
    'appointment_rules', c.appointment_rules, 'voice_config', c.voice_config, 'business_context', c.business_context,
    -- zella_siva_page: the name, voice and greeting are part of a version
    'name', (select a.name from public.ai_agents a where a.id = p_agent_id), 'voice_id', (select b.voice_id from public.business_voice b where b.business_id = v_b),
    'greeting', (select l.greeting from public.business_languages l where l.business_id = v_b)));
end $function$
;

CREATE OR REPLACE FUNCTION public.zella_assistant_for_call(p_called_number text, p_vapi_phone_number_id text, p_provider_call_id text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_biz uuid := public.zella_business_for_number(p_called_number, p_vapi_phone_number_id, null);   -- no fallback: the number decides
  v_cfg jsonb; v_version uuid; v_gate jsonb; v_cap integer; v_live integer; v_saved jsonb; v_own text;
  v_fallback text := nullif(public.zella_setting('assistant_fallback_id', 'null'::jsonb) #>> '{}', '');
begin
  if v_fallback is not null and v_fallback !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then v_fallback := null; end if;
  if v_biz is null then
    insert into assistant_deliveries (business_id, provider_call_id, outcome) values (null, left(p_provider_call_id, 120), 'unknown_number');
    return jsonb_build_object('ok', false, 'outcome', 'unknown_number', 'fallback_assistant_id', v_fallback);
  end if;
  /* zella_call_limits: calls at the same time, counted one call start at a time per business */
  perform pg_advisory_xact_lock(hashtextextended('zella_call_limit:' || v_biz::text, 0));
  v_cap := public.zella_concurrent_call_limit(v_biz);   /* zella_calls_at_same_time: from the plan (D-105) */
  -- a call with a record counts until it ends; one whose record never arrived (a lost report) only for 10 minutes
  select count(distinct d.provider_call_id) into v_live from assistant_deliveries d
   left join calls c on c.external_call_id = d.provider_call_id
   where d.business_id = v_biz and d.outcome = 'served' and d.created_at > now() - interval '2 hours' and d.provider_call_id is not null
     and d.provider_call_id <> coalesce(left(p_provider_call_id, 120), '')
     and case when c.id is null then d.created_at > now() - interval '10 minutes'
              else c.ended_at is null and c.status not in ('completed', 'missed', 'failed') end;
  /* zella_payment_stop_calls: every call to a business stopped for a failed payment is recorded (a dry run while
     payment_stop_live is off, D-125). The record and the routing below read the stop separately, so the business's
     subscription and the stop switch are held for this call's transaction first: neither can change between the two
     reads, and the record always matches what the call did (CodeAnt on #679) */
  perform 1 from public.subscriptions where business_id = v_biz for share;
  perform 1 from public.platform_settings where key = 'payment_stop_live' for share;
  perform public.zella_payment_stop_note(v_biz, 'calls');
  v_gate := public.zella_call_gate(v_biz);   /* zella_usage_enforcement */
  /* zella_payment_stop_calls: stopped for a failed payment (D-76, D-123): forward to the business's own number, else
     end politely and tell Zella Voice (D-126); never a minutes reminder, which would be untrue */
  if coalesce((v_gate ->> 'payment_enforced')::boolean, false) then
    insert into assistant_deliveries (business_id, provider_call_id, outcome)
    values (v_biz, left(p_provider_call_id, 120), case when v_gate ->> 'action' = 'forward' then 'forwarded_payment' else 'closed_payment' end);
    if v_gate ->> 'action' = 'forward' then
      return jsonb_build_object('ok', false, 'outcome', 'forward', 'reason', 'payment_stopped', 'forward_number', v_gate ->> 'number');
    end if;
    begin
      -- once a day per business, also after a person resolved that day's alert (the alert function only folds open ones;
      -- CodeAnt on #679)
      if not exists (select 1 from public.platform_alerts a where a.kind = 'payment_stop_no_number' and a.business_id = v_biz
                       and a.dedupe_key = to_char(now(), 'YYYYMMDD') and a.status = 'resolved') then
        perform public.zella_platform_alert('payment_stop_no_number', 'Calls ended: paused for payment, no number to forward to',
          'A call to this business was ended politely because the business is paused for a failed payment and has no valid fallback number to forward callers to. Add its fallback number.',
          'urgent', v_biz, to_char(now(), 'YYYYMMDD'), jsonb_build_object('reason', 'no_number_to_forward_to'));
      end if;
    exception when others then null;   -- an alert never stops the call decision
    end;
    return jsonb_build_object('ok', false, 'outcome', 'closed', 'reason', 'payment_stopped');
  end if;
  /* zella_siva_page: an owner or admin switched answering off, so the call goes to the business's own number. With no number that can take
     it (removed since, or one that rings back here) the receptionist answers: a call is never dropped for this switch */
  if exists (select 1 from public.ai_agents a where a.business_id = v_biz and a.is_default and not a.answers_calls) then
    v_own := public.zella_fallback_number(v_biz);
    if v_own is not null then
      insert into assistant_deliveries (business_id, provider_call_id, outcome) values (v_biz, left(p_provider_call_id, 120), 'forwarded_off');
      return jsonb_build_object('ok', false, 'outcome', 'forward', 'reason', 'switched_off', 'forward_number', v_own);
    end if;
  end if;
  if v_live >= coalesce(v_cap, 10) and v_gate ->> 'action' <> 'forward' then
    insert into assistant_deliveries (business_id, provider_call_id, outcome) values (v_biz, left(p_provider_call_id, 120), 'over_call_limit');
    return jsonb_build_object('ok', false, 'outcome', 'closed', 'reason', 'over_call_limit');
  end if;
  if v_gate ->> 'action' in ('forward', 'closed') then
    insert into assistant_deliveries (business_id, provider_call_id, outcome)
    values (v_biz, left(p_provider_call_id, 120), case when v_gate ->> 'action' = 'forward' then 'forwarded_usage' else 'closed_usage' end);
    -- reminders, at most once every 6 hours: the owners (in app, and email once email is live), or Zella Voice when
    -- the allowance can't be read
    begin
      if v_gate ->> 'usage_status' <> 'exhausted' then   -- unknown allowance or a subscription that isn't active
        perform public.zella_platform_alert('usage_allowance_unknown', case when v_gate ->> 'usage_status' = 'inactive'
            then 'Calls stopped: subscription not active' else 'Calls stopped: minutes allowance unknown' end,
          case when v_gate ->> 'usage_status' = 'inactive' then 'A call to this business was not answered by the AI receptionist because its subscription is not active.'
               else 'A call to this business was not answered by the AI receptionist because its minutes allowance is not set up or could not be read.' end,
          'warning', v_biz, to_char(now(), 'YYYYMMDD'), jsonb_build_object('status', v_gate ->> 'usage_status'));
      elsif not exists (select 1 from staff_notifications n where n.business_id = v_biz and n.kind = 'minutes_used_up' and n.created_at > now() - interval '6 hours') then
        perform public.zella_notify_owners(v_biz, 'minutes_used_up', 'Your receptionist minutes are used up',
          'Calls are ' || case when v_gate ->> 'action' = 'forward' then 'being forwarded to your own number' else 'not being answered' end
          || '. Buy more minutes or turn on auto reload in Billing to start answering again.', 'warning', 'billing');
      end if;
    exception when others then null;   -- a reminder never stops the call decision
    end;
    if v_gate ->> 'action' = 'forward' then
      return jsonb_build_object('ok', false, 'outcome', 'forward', 'reason', v_gate ->> 'reason', 'forward_number', v_gate ->> 'number');
    end if;
    return jsonb_build_object('ok', false, 'outcome', 'closed', 'reason', v_gate ->> 'usage_reason');
  end if;
  v_cfg := public.zella_assistant_config(v_biz);
  select v.id into v_version from agent_config_versions v where v.business_id = v_biz and v.status = 'published' order by v.published_at desc nulls last limit 1;
  if coalesce((v_cfg ->> 'ready_to_send')::boolean, false) then
    /* zella_dedicated_receptionist_calls: the business's own saved assistant, only while it holds exactly these settings (D-276) */
    v_saved := public.zella_assistant_saved_answer(v_biz, p_provider_call_id);
    if v_saved is not null then return v_saved; end if;
    update agent_config_versions set sync_status = 'live', sync_error = null where id = v_version and (sync_status <> 'live' or sync_error is not null);
    insert into assistant_deliveries (business_id, version_id, provider_call_id, outcome, config_hash, delivery_mode)   /* zella_delivery_evidence */
    values (v_biz, v_version, left(p_provider_call_id, 120), 'served', md5((v_cfg -> 'assistant')::text), 'built');
    return jsonb_build_object('ok', true, 'outcome', 'served', 'version_id', v_version, 'config_hash', md5((v_cfg -> 'assistant')::text), 'assistant', v_cfg -> 'assistant');
  end if;
  update agent_config_versions set sync_status = 'failed', sync_error = left(array_to_string(array(select jsonb_array_elements_text(v_cfg -> 'problems')), '; '), 500)
   where id = v_version and sync_status <> 'failed';
  insert into assistant_deliveries (business_id, version_id, provider_call_id, outcome, problems)
  values (v_biz, v_version, left(p_provider_call_id, 120), 'not_ready', coalesce(v_cfg -> 'problems', '[]'));
  -- the owners hear about it once a day at most; the problems are platform settings the Zella Voice team fixes
  if not exists (select 1 from staff_notifications n where n.business_id = v_biz and n.kind = 'assistant_not_ready' and n.created_at > now() - interval '24 hours') then
    begin
      perform public.zella_notify_owners(v_biz, 'assistant_not_ready', 'A call could not use your receptionist settings',
        'The Zella Voice team has been told what to fix. Calls are ' || case when v_fallback is null then 'not being answered by the AI receptionist' else 'using the standby receptionist' end || ' until then.', 'warning', 'receptionist');
    exception when others then null;
    end;
  end if;
  return jsonb_build_object('ok', false, 'outcome', 'not_ready', 'problems', coalesce(v_cfg -> 'problems', '[]'), 'fallback_assistant_id', v_fallback);
end $function$
;

---------------------------------------------------------------------------------------------------------------------
-- 3. What the page's functions share
-- who may read (p_change: change) this business's receptionist, with their second step done. Answers the receptionist
create or replace function public.zella_siva_agent(p_business_id uuid, p_change boolean) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare v uuid;
begin
  if p_business_id is null or not (case when p_change then public.zella_can_change_settings(p_business_id) else public.zella_can_manage(p_business_id) end) then raise exception 'NOT_ALLOWED' using errcode = '42501'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED' using errcode = '42501'; end if;
  select id into v from public.ai_agents where business_id = p_business_id order by is_default desc nulls last, created_at, id limit 1;
  return v;
end $$;

-- the draft: the newest version nobody published, saved after what is live now
create or replace function public.zella_siva_draft(p_agent_id uuid) returns public.agent_config_versions
language sql stable security definer set search_path = public as $$
  select d from public.agent_config_versions d where d.agent_id = p_agent_id and d.status in ('draft', 'valid', 'invalid')
     and d.version > coalesce((select max(l.version) from public.agent_config_versions l where l.agent_id = p_agent_id and l.status in ('published', 'superseded')), 0) order by d.version desc limit 1
$$;

-- what the page was showing when it saves: the draft and what is live. Any change to either gives another one
create or replace function public.zella_siva_state(p_agent_id uuid) returns text
language sql stable security definer set search_path = public as $$
  select md5(coalesce((select d.id::text || d.config::text from public.zella_siva_draft(p_agent_id) d where d.id is not null), '-') || '|' || public.zella_agent_config_current(p_agent_id)::text)
$$;

-- the settings that differ between two versions, by name: "tone", "escalation_rules.triggers". Nothing, an empty text and an empty list are the same.
-- One an older version doesn't hold isn't a change
create or replace function public.zella_siva_changes(p_was jsonb, p_now jsonb) returns text[]
language sql immutable set search_path = public as $$
  with leaf(k, was, now) as (
    select t.k, p_was -> t.k, p_now -> t.k from jsonb_object_keys(p_now) t(k) where jsonb_typeof(p_now -> t.k) is distinct from 'object'
    union all
    select t.k || '.' || s.k, p_was #> array[t.k, s.k], p_now #> array[t.k, s.k] from jsonb_object_keys(p_now) t(k),
      lateral (select jsonb_object_keys(p_now -> t.k) union select jsonb_object_keys(case when jsonb_typeof(p_was -> t.k) = 'object' then p_was -> t.k else '{}'::jsonb end)) s(k)
     where jsonb_typeof(p_now -> t.k) = 'object')
  select coalesce(array_agg(k order by k collate "C"), '{}') from leaf
   where case when was in ('null', '""', '[]', '{}') then null else was end is distinct from case when now in ('null', '""', '[]', '{}') then null else now end
     and k <> 'escalation_rules.fallback_number'
$$;

---------------------------------------------------------------------------------------------------------------------
-- 4. The page, in one read
create or replace function public.zella_siva_page(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_agent uuid := public.zella_siva_agent(p_business_id, false); a public.ai_agents; d public.agent_config_versions; v_live jsonb; t jsonb;
begin
  if v_agent is null then return jsonb_build_object('agent', null, 'can_change', public.zella_can_change_settings(p_business_id)); end if;
  select * into a from public.ai_agents where id = v_agent;
  d := public.zella_siva_draft(v_agent); v_live := public.zella_agent_config_current(v_agent); t := public.zella_ai_texting_state(p_business_id);
  return jsonb_build_object(
    'agent', jsonb_build_object('id', a.id, 'name', a.name, 'status', a.status), 'can_change', public.zella_can_change_settings(p_business_id),
    'own_number_can_change', public.zella_has_role(p_business_id, array['owner']),
    'live', v_live, 'state', public.zella_siva_state(v_agent),
    'draft', case when d.id is not null then jsonb_build_object('id', d.id, 'config', d.config, 'changes', to_jsonb(public.zella_siva_changes(v_live, d.config)), 'errors', d.validation_errors, 'saved_at', d.created_at) end,
    'answering', jsonb_build_object('calls', a.answers_calls, 'own_number', public.zella_fallback_number(p_business_id),
      'texts', (t ->> 'enabled')::boolean, 'texts_ready', (t ->> 'platformLive')::boolean and not (t ->> 'regulated')::boolean and coalesce((public.zella_ai_texting_offer(p_business_id) ->> 'allowed')::boolean, false),
      'texts_why', case when (t ->> 'regulated')::boolean then 'regulated' when not (t ->> 'platformLive')::boolean then 'not_live' when not coalesce((public.zella_ai_texting_offer(p_business_id) ->> 'allowed')::boolean, false) then 'plan' end),
    'voice', public.zella_business_voice_get(p_business_id) - 'can_edit',
    'greeting_standard', (select g ->> 'greeting' from jsonb_array_elements(public.zella_language_catalog()) g
                           where g ->> 'code' = coalesce((select l.primary_language from public.business_languages l where l.business_id = p_business_id), 'en-US') limit 1),
    'alerts_to', (select coalesce(jsonb_agg(n order by n), '[]'::jsonb) from (select coalesce(nullif(btrim(concat_ws(' ', p.first_name, p.last_name)), ''), 'Owner') n from public.business_members m left join public.profiles p on p.id = m.user_id
                   where m.business_id = p_business_id and m.role = 'owner' and m.status = 'active' limit 5) o),
    'versions', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'version', v.version, 'live', v.status = 'published', 'sync', case when v.status = 'published' then v.sync_status end, 'at', v.published_at, 'by', v.who, 'changes', to_jsonb(v.ch)) order by v.version desc), '[]'::jsonb)
      from (select x.id, x.version, x.status, x.sync_status, x.published_at, case when exists (select 1 from public.business_members m where m.business_id = p_business_id and m.user_id = x.published_by)
                     then coalesce((select nullif(btrim(concat_ws(' ', p.first_name, p.last_name)), '') from public.profiles p where p.id = x.published_by), 'Your team') else 'Zella Voice' end who,
                   case when x.was is null then null else public.zella_siva_changes(x.was, x.config) end ch
              from (select y.*, lag(y.config) over (order by y.version) was from public.agent_config_versions y where y.agent_id = v_agent and y.status in ('published', 'superseded') and y.published_at is not null) x
             order by x.version desc limit 20) v));
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 5. Saving. Each takes the state the page was showing; the receptionist's row is held, so two people never save over each other
create or replace function public.zella_siva_hold(p_business_id uuid, p_state text) returns uuid
language plpgsql security definer set search_path = public as $$
declare v uuid := public.zella_siva_agent(p_business_id, true);
begin
  if v is null then raise exception 'NO_RECEPTIONIST'; end if;
  perform 1 from public.ai_agents where id = v for update;
  if p_state is distinct from public.zella_siva_state(v) then raise exception 'CHANGED_SINCE' using errcode = '40001'; end if;
  return v;
end $$;

-- the whole draft as the page holds it. The same as what is live: the draft goes
create or replace function public.zella_siva_draft_save(p_business_id uuid, p_config jsonb, p_state text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_agent uuid := public.zella_siva_hold(p_business_id, p_state); d public.agent_config_versions; v_live jsonb; c jsonb; v uuid;
begin
  if jsonb_typeof(p_config) is distinct from 'object' or length(p_config::text) > 200000 then raise exception 'INVALID_INPUT' using errcode = '22023'; end if;
  v_live := public.zella_agent_config_current(v_agent); d := public.zella_siva_draft(v_agent);
  -- a setting the page doesn't send stays as it is; the voice and greeting are always held, so "the standard one" is a choice a version keeps
  c := '{"voice_id": null, "greeting": null}'::jsonb || v_live || p_config;
  if cardinality(public.zella_siva_changes(v_live, c)) = 0 and cardinality(public.zella_siva_changes(c, v_live)) = 0 then
    if d.id is not null then delete from public.agent_config_versions where id = d.id; end if;
    return public.zella_siva_page(p_business_id);
  end if;
  v := public.zella_save_agent_config_draft(v_agent, c);
  -- one draft at a time: the one before it goes, and the new one takes its number
  if d.id is not null then
    delete from public.agent_config_versions where id = d.id;
    update public.agent_config_versions set version = d.version where id = v;
  end if;
  perform public.zella_validate_agent_config(v);
  return public.zella_siva_page(p_business_id);
end $$;

create or replace function public.zella_siva_draft_discard(p_business_id uuid, p_state text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_agent uuid := public.zella_siva_hold(p_business_id, p_state);
begin
  delete from public.agent_config_versions d where d.agent_id = v_agent and d.status in ('draft', 'valid', 'invalid')
     and d.version > coalesce((select max(l.version) from public.agent_config_versions l where l.agent_id = v_agent and l.status in ('published', 'superseded')), 0);
  return public.zella_siva_page(p_business_id);
end $$;

-- checked again as it goes live: what a voice or a number may be can have changed since it was saved
create or replace function public.zella_siva_publish(p_business_id uuid, p_state text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_agent uuid := public.zella_siva_hold(p_business_id, p_state); d public.agent_config_versions := public.zella_siva_draft(v_agent);
begin
  if d.id is null then raise exception 'NOTHING_TO_PUBLISH'; end if;
  if jsonb_array_length(public.zella_validate_agent_config(d.id)) > 0 then return public.zella_siva_page(p_business_id); end if;   -- the draft says what to fix
  perform public.zella_publish_agent_config(d.id);
  return public.zella_siva_page(p_business_id);
end $$;

-- a draft waiting while something else is published (a restore, the booking rules) stays the draft: it steps aside first (p_back false), so what is
-- published takes the next number, and comes after it (p_back true)
create or replace function public.zella_siva_draft_move(p_draft uuid, p_back boolean) returns void
language sql security definer set search_path = public as $$
  update public.agent_config_versions d set version = case when p_back then (select greatest(max(x.version), 0) + 1 from public.agent_config_versions x where x.agent_id = d.agent_id) else -d.version end
   where d.id = p_draft and d.status in ('draft', 'valid', 'invalid')
$$;

create or replace function public.zella_siva_restore(p_business_id uuid, p_version_id uuid, p_state text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_agent uuid := public.zella_siva_hold(p_business_id, p_state); d public.agent_config_versions := public.zella_siva_draft(v_agent);
begin
  if not exists (select 1 from public.agent_config_versions v where v.id = p_version_id and v.agent_id = v_agent and v.status = 'superseded' and v.published_at is not null) then raise exception 'NOT_FOUND'; end if;
  perform public.zella_siva_draft_move(d.id, false);
  perform public.zella_rollback_agent_config(p_version_id);
  perform public.zella_siva_draft_move(d.id, true);
  return public.zella_siva_page(p_business_id);
end $$;

-- which channels it answers, at once and not part of the draft. A null leaves that one as it is
create or replace function public.zella_siva_answering(p_business_id uuid, p_calls boolean, p_texts boolean) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_agent uuid := public.zella_siva_agent(p_business_id, true); v_was boolean; v_texts boolean;
begin
  if v_agent is null then raise exception 'NO_RECEPTIONIST'; end if;
  select answers_calls into v_was from public.ai_agents where id = v_agent for update;
  if p_calls is not null and p_calls <> v_was then
    if not p_calls and public.zella_fallback_number(p_business_id) is null then raise exception 'OWN_NUMBER_NEEDED'; end if;
    update public.ai_agents set answers_calls = p_calls, updated_at = now() where id = v_agent;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (p_business_id, auth.uid(), 'receptionist.answers_calls_changed', 'ai_agent', v_agent, jsonb_build_object('answers_calls', v_was), jsonb_build_object('answers_calls', p_calls));
    perform public.zella_notify_owners(p_business_id, 'receptionist_answering', case when p_calls then 'Your AI receptionist answers calls again' else 'Your AI receptionist stopped answering calls' end,
      case when p_calls then 'Calls are answered by your AI receptionist from now on.' else 'Calls go to your own number until it is switched on again.' end, 'info', 'receptionist');
  end if;
  if p_texts is not null then
    select enabled into v_texts from public.business_ai_texting where business_id = p_business_id for update;
    if p_texts <> coalesce(v_texts, false) then
      if p_texts then
        if coalesce((select i.regulated from public.businesses b join public.industries i on i.id = b.industry_id where b.id = p_business_id), false) then raise exception 'REGULATED_STAFF_ONLY'; end if;
        if not coalesce(public.zella_setting('ai_texting_live', 'false'::jsonb) = 'true'::jsonb, false) then raise exception 'TEXTING_NOT_LIVE'; end if;
        if not coalesce((public.zella_ai_texting_offer(p_business_id) ->> 'allowed')::boolean, false) then raise exception 'PLAN_NOT_INCLUDED'; end if;
      end if;
      insert into public.business_ai_texting as s (business_id, enabled, updated_by, updated_at) values (p_business_id, p_texts, auth.uid(), now())
      on conflict (business_id) do update set enabled = excluded.enabled, updated_by = excluded.updated_by, updated_at = now();
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
      values (p_business_id, auth.uid(), 'ai_texting.settings_updated', 'business', p_business_id, jsonb_build_object('enabled', coalesce(v_texts, false)), jsonb_build_object('enabled', p_texts));
    end if;
  end if;
  return public.zella_siva_page(p_business_id);
end $$;

-- Settings, Booking rules: live at once, as a version of its own; a draft waiting on the Siva page keeps the rest and takes these rules
create or replace function public.zella_booking_rules_save(p_business_id uuid, p_rules jsonb, p_state text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_agent uuid := public.zella_siva_hold(p_business_id, p_state); d public.agent_config_versions := public.zella_siva_draft(v_agent); v_live jsonb; c jsonb; v uuid; r record; v_errs jsonb;
begin
  if jsonb_typeof(p_rules) is distinct from 'object' or exists (select 1 from jsonb_object_keys(p_rules) k where k not in ('default_minutes', 'min_notice_hours', 'max_days_ahead', 'buffer_minutes', 'arrival_window_minutes', 'notes')) then
    raise exception 'INVALID_INPUT' using errcode = '22023';
  end if;
  for r in select * from (values ('default_minutes', 5, 480), ('min_notice_hours', 0, 720), ('max_days_ahead', 1, 365), ('buffer_minutes', 0, 120), ('arrival_window_minutes', 0, 480)) x(k, lo, hi) loop
    if p_rules ? r.k and p_rules -> r.k <> 'null' and (jsonb_typeof(p_rules -> r.k) <> 'number' or (p_rules ->> r.k) !~ '^[0-9]{1,4}$' or (p_rules ->> r.k)::int not between r.lo and r.hi) then
      raise exception 'INVALID_INPUT' using errcode = '22023', detail = r.k;
    end if;
  end loop;
  if jsonb_typeof(coalesce(p_rules -> 'notes', '""')) <> 'string' or length(p_rules ->> 'notes') > 2000 then raise exception 'INVALID_INPUT' using errcode = '22023', detail = 'notes'; end if;
  v_live := public.zella_agent_config_current(v_agent);
  c := '{"voice_id": null, "greeting": null}'::jsonb || jsonb_set(v_live, '{appointment_rules}', coalesce(v_live -> 'appointment_rules', '{}'::jsonb) || p_rules);
  if cardinality(public.zella_siva_changes(v_live, c)) = 0 then return public.zella_siva_page(p_business_id); end if;
  perform public.zella_siva_draft_move(d.id, false);
  v := public.zella_save_agent_config_draft(v_agent, c); v_errs := public.zella_validate_agent_config(v);
  if jsonb_array_length(v_errs) > 0 then raise exception 'NOT_VALID' using detail = v_errs::text; end if;
  perform public.zella_publish_agent_config(v);
  if d.id is not null then
    update public.agent_config_versions x set config = jsonb_set(x.config, '{appointment_rules}', coalesce(x.config -> 'appointment_rules', '{}'::jsonb) || p_rules) where x.id = d.id;
    perform public.zella_siva_draft_move(d.id, true);
  end if;
  return public.zella_siva_page(p_business_id);
end $$;

---------------------------------------------------------------------------------------------------------------------
-- 6. The last 7 days, and the 7 before them, in the business's own days
create or replace function public.zella_siva_week(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_agent uuid := public.zella_siva_agent(p_business_id, false); v_tz text := public.zella_subject_time_zone(p_business_id, null); v_from timestamptz; v_before timestamptz;
begin
  v_from := (((now() at time zone v_tz)::date - 6)::timestamp) at time zone v_tz; v_before := (((now() at time zone v_tz)::date - 13)::timestamp) at time zone v_tz;
  return (select jsonb_build_object('calls', count(*) filter (where w), 'answered', count(*) filter (where w and ai), 'answered_before', count(*) filter (where not w and ai),
        'transferred', count(*) filter (where w and moved), 'transferred_before', count(*) filter (where not w and moved),
        'average_seconds', round(avg(secs) filter (where w and ai and secs > 0)))
      from (select c.created_at >= v_from w, coalesce(c.ai_handled, false) and c.status in ('answered', 'completed') ai, c.transfer_status = 'connected' moved, c.duration_seconds secs
              from public.calls c where c.business_id = p_business_id and c.direction = 'inbound' and c.created_at >= v_before and c.outcome is distinct from 'spam') x)
    || (select jsonb_build_object('texts', count(*) filter (where r.finished_at >= v_from), 'texts_before', count(*) filter (where r.finished_at < v_from))
          from public.ai_text_replies r where r.business_id = p_business_id and r.status = 'done' and r.finished_at >= v_before)
    || (select jsonb_build_object('booked', count(*) filter (where p.created_at >= v_from), 'booked_before', count(*) filter (where p.created_at < v_from))
          from public.appointments p where p.business_id = p_business_id and p.created_at >= v_before and coalesce(p.metadata ->> 'source', '') in ('zella', 'ai_receptionist', 'ai_call'));
end $$;

revoke all on function public.zella_siva_agent(uuid, boolean), public.zella_siva_draft(uuid), public.zella_siva_state(uuid), public.zella_siva_changes(jsonb, jsonb), public.zella_siva_hold(uuid, text),
  public.zella_siva_draft_move(uuid, boolean), public.zella_siva_page(uuid), public.zella_siva_draft_save(uuid, jsonb, text), public.zella_siva_draft_discard(uuid, text), public.zella_siva_publish(uuid, text),
  public.zella_siva_restore(uuid, uuid, text), public.zella_siva_answering(uuid, boolean, boolean), public.zella_booking_rules_save(uuid, jsonb, text), public.zella_siva_week(uuid) from public, anon, authenticated, service_role;
grant execute on function public.zella_siva_page(uuid), public.zella_siva_draft_save(uuid, jsonb, text), public.zella_siva_draft_discard(uuid, text), public.zella_siva_publish(uuid, text),
  public.zella_siva_restore(uuid, uuid, text), public.zella_siva_answering(uuid, boolean, boolean), public.zella_booking_rules_save(uuid, jsonb, text), public.zella_siva_week(uuid) to authenticated;
commit;
