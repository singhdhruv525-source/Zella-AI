-- Zella Voice: Create Business step 3 in parts (D-302; owner, 14 Dec 2026: "Divide step three in parts ... Like 4").
--   zella_setup_save_integrations (replaced): takes which part is saved. The Phone number part (part "phone") and the
--   Connections part (part "connections", with its spam settings) each save the whole choices the screen holds, with the
--   same checks as before (sql/zella_phone_save_rules.sql), and mark their own part saved: "integrations" and
--   "connections". A part Connections without spam settings, or an unknown part, is refused (INVALID_INPUT). A save with
--   no part (an older screen) works exactly as before. The ladder still moves only when the spam settings are saved.
--   The answer to "Will this business text its customers?" (texts_customers) is saved with the choices and must be a
--   yes or no (INVALID_INPUT), which the Phone number part must carry; a save without it (Connections, or an older
--   screen) keeps the saved answer. It decides whether step 3 shows Texting registration (owner, 14 Dec 2026).
--   Each part writes only its own keys and keeps the other part's saved ones, so a stale save of one part never
--   overwrites the other's newer settings.
-- Needs sql/zella_phone_save_rules.sql first (VERSION_MISMATCH otherwise). Who can do what after it: unchanged.
-- The replaced function must be exactly the version this file was written against, or already this file's; otherwise
-- VERSION_MISMATCH. It is archived first (zella_function_archive). Safe to run twice. Read committed, under the
-- zella_schema_change lock. Needs the owner's approval (NN-4), with the owner-provision-business deploy that sends the
-- part. No data is changed. Verify: tests/setup_parts/run.sh.
-- Rollback: sql/rollback/zella_setup_parts_rollback.sql (exact; ROLLBACK_DRIFT if the save changed after this file).
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$ begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if to_regprocedure('public.zella_us_destination_problem(text)') is null then raise exception 'VERSION_MISMATCH: zella_us_destination_problem is missing'; end if;
  if to_regprocedure('public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)') is null
     or md5(pg_get_functiondef('public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)'::regprocedure)) not in ('f76335c0bfb7d446928c4e8f7853ac08', '5e33ab4e660b0d84b8ebf66a3f5fb046') then
    raise exception 'VERSION_MISMATCH: zella_setup_save_integrations is missing or not the version this file was written against';
  end if;
end $$;

-- archive the replaced save (first run only: the archive keeps the original)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_setup_parts', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)']) s
 where md5(pg_get_functiondef(to_regprocedure(s))) = 'f76335c0bfb7d446928c4e8f7853ac08'
on conflict (migration, signature) do nothing;

CREATE OR REPLACE FUNCTION public.zella_setup_save_integrations(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_actor uuid := public.zella_setup_save_authorize(p_actor); b public.businesses; v_prior jsonb; v_spam jsonb; v_ip inet;
  v_part text := coalesce(p_input ->> 'part', ''); v_c jsonb; v_mode text; v_from text; v_fallback text; v_us constant text := '^\+1[0-9]{10}$';
begin
  if jsonb_typeof(p_input -> 'choices') is distinct from 'object' then raise exception 'INVALID_INPUT'; end if;
  -- step 3 in parts (D-302; owner, 14 Dec 2026: "Divide step three in parts ... Like 4"): the Phone number part and the
  -- Connections part each save the whole choices the screen holds and mark their own part saved; Connections carries
  -- the spam settings. A save with no part (an older screen) works as before.
  if v_part not in ('', 'phone', 'connections') or (v_part = 'connections' and jsonb_typeof(p_input -> 'spam') is distinct from 'object') then
    raise exception 'INVALID_INPUT';
  end if;
  -- "Will this business text its customers?" (owner, 14 Dec 2026): a yes or no, saved with the phone choices; it decides
  -- whether step 3 shows Texting registration (zella_setup_save_texting refuses to ask for a business that said no)
  -- the Phone number part asks it, so it must carry it (4921233143); a save without it (Connections, or an older
  -- screen) keeps the saved answer (4921312405)
  if ((p_input -> 'choices') ? 'texts_customers' or v_part = 'phone') and jsonb_typeof(p_input #> '{choices,texts_customers}') is distinct from 'boolean' then
    raise exception 'INVALID_INPUT';
  end if;
  -- step 3's choices are checked here, before anything is written (D-300; ARC-2: they were in the edge function only).
  -- A US number is +1 and ten digits and a US number by the one rule every US check uses (zella_us_destination_problem:
  -- not Canada or the Caribbean, not premium, not N11; BIZ-8, ARC-7); every number is optional to save except the forwarded one when forwarding
  -- (the fallback number is required to finish setup, not to save).
  v_c := p_input -> 'choices';
  v_mode := coalesce(v_c #>> '{phone,mode}', '');
  v_from := coalesce(v_c #>> '{phone,forward_from}', '');
  v_fallback := coalesce(v_c ->> 'fallback_number', '');
  if v_mode not in ('new_number', 'call_forwarding') then raise exception 'PHONE_CHOICE_INVALID'; end if;
  if coalesce(v_c #>> '{phone,area_code}', '') !~ '^([2-9][0-9]{2})?$' then raise exception 'AREA_CODE_INVALID'; end if;
  if v_mode = 'call_forwarding' then
    if v_from = '' then raise exception 'FORWARD_NUMBER_REQUIRED'; end if;
    if v_from !~ v_us or public.zella_us_destination_problem(v_from) is not null then raise exception 'FORWARD_NUMBER_NOT_US'; end if;
    if coalesce(v_c #>> '{phone,forward_when}', '') not in ('always', 'no_answer', 'busy_or_no_answer', 'after_hours') then
      raise exception 'PHONE_CHOICE_INVALID';
    end if;
  elsif v_from <> '' or coalesce(v_c #>> '{phone,forward_when}', '') <> '' then
    raise exception 'PHONE_CHOICE_INVALID';
  end if;
  if v_fallback <> '' and (v_fallback !~ v_us or public.zella_us_destination_problem(v_fallback) is not null) then raise exception 'FALLBACK_NOT_US'; end if;
  if v_fallback <> '' and v_fallback = v_from then raise exception 'FALLBACK_SAME_LINE'; end if;
  if coalesce(v_c ->> 'transfer_number', '') <> ''
     and (v_c ->> 'transfer_number' !~ v_us or public.zella_us_destination_problem(v_c ->> 'transfer_number') is not null) then
    raise exception 'TRANSFER_NOT_US';
  end if;
  if coalesce(v_c ->> 'calendar', '') not in ('google', 'outlook', 'none') or coalesce(v_c ->> 'email', '') not in ('gmail', 'outlook', 'none')
     or jsonb_typeof(v_c -> 'lead_sources') is distinct from 'object'
     or exists (select 1 from jsonb_each(v_c -> 'lead_sources') e where e.key not in ('meta', 'website', 'google') or jsonb_typeof(e.value) <> 'boolean') then
    raise exception 'INVALID_INPUT';
  end if;
  select * into b from public.businesses where id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  v_prior := case when jsonb_typeof(b.setup_data -> 'integrations') = 'object' then b.setup_data -> 'integrations' else '{}'::jsonb end;
  if not v_c ? 'texts_customers' and jsonb_typeof(v_prior -> 'texts_customers') = 'boolean' then
    v_c := v_c || jsonb_build_object('texts_customers', v_prior -> 'texts_customers');
  end if;
  -- a part writes only its own keys; the other part's keys keep what is saved (where something is), so a stale save of
  -- one part (another admin's open tab) never overwrites the other part's newer settings (CodeAnt 4922148316). The
  -- Phone number part: phone, transfer_number, fallback_number, texts_customers; Connections: calendar, email,
  -- lead_sources (its spam settings are written apart, below). A save with no part: as before
  if v_part = 'phone' then
    v_c := v_c || coalesce((select jsonb_object_agg(e.key, e.value) from jsonb_each(v_prior) e
                             where e.key in ('calendar', 'email', 'lead_sources')), '{}'::jsonb);
  elsif v_part = 'connections' then
    v_c := v_c || coalesce((select jsonb_object_agg(e.key, e.value) from jsonb_each(v_prior) e
                             where e.key in ('phone', 'transfer_number', 'fallback_number', 'texts_customers')), '{}'::jsonb);
  end if;
  update public.businesses set setup_data = coalesce(setup_data, '{}'::jsonb) || jsonb_build_object('integrations', v_c), updated_at = now()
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
  -- the mark: the part saved (Phone number: integrations; Connections: connections); with no part, as before
  perform public.zella_setup_save_done(p_business_id,
    case v_part when 'phone' then 'integrations' when 'connections' then 'connections' else case when v_spam is not null then 'integrations' end end,
    b.onboarding_status,
    case when v_spam is not null then 'communications_setup' end, v_actor, 'integrations.preferences_updated',
    jsonb_build_object('entity_type', 'business', 'entity_id', p_business_id,
      'old_data', jsonb_build_object('phone_mode', v_prior #> '{phone,mode}', 'calendar', v_prior -> 'calendar', 'email', v_prior -> 'email', 'lead_sources', v_prior -> 'lead_sources'),
      'new_data', (select jsonb_build_object('phone_mode', i #> '{phone,mode}', 'calendar', i -> 'calendar', 'email', i -> 'email', 'lead_sources', i -> 'lead_sources')
                   from (select setup_data -> 'integrations' as i from public.businesses where id = p_business_id) x)), p_context, 'integrations');
  return jsonb_build_object('businessId', p_business_id);
end $function$;

-- the save is now exactly this file's (grants are unchanged: CREATE OR REPLACE keeps them)
do $$ begin
  if md5(pg_get_functiondef('public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)'::regprocedure)) <> '5e33ab4e660b0d84b8ebf66a3f5fb046' then
    raise exception 'VERSION_MISMATCH: zella_setup_save_integrations is not this file''s version after applying it';
  end if;
end $$;
commit;
