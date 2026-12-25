-- Zella Voice: the Siva page accepts, and shows, the number calls are really transferred to (NN-6, UX-3). Found by the audit of 25 Dec 2026.
-- WHY: zella_transfer_destination transfers a call to escalation_rules.transfer_number, else to the older escalation_rules.transfer_to.phone, and to the fallback number instead
--   while the route is "fallback" and there is one. zella_validate_agent_config (sql/zella_siva_page.sql) looked at transfer_number only and refused transfers that are on without
--   it: "Enter the number calls are transferred to." zella_admin_routing_save writes exactly that (transfer_enabled true, transfer_number '') when an admin saves call routing
--   without changing the number it shows, and accepts the route "fallback" with no transfer number at all. Such a business could publish nothing from the Siva page, not even the
--   receptionist's name, nor save its booking rules, and the page showed an empty "Transfer to" while calls were transferred.
-- WHAT: 1. zella_validate_agent_config refuses transfers that are on only when a call would have no number to go to, by zella_transfer_destination's rule and order, copied (that
--          function answers for a call in progress from what is live, and marks the call): transfer_number, else transfer_to.phone, and while the route is "fallback" the live
--          fallback number when there is one. With none of them, the same sentence. The US number check is as before: on the business's own transfer number, only when it changed
--          from what is live.
--       2. zella_siva_page shows the business's own transfer number (transfer_number, else transfer_to.phone) as the transfer number, in what is live and in the draft, as
--          zella_admin_routing_get does for an admin.
--       3. zella_siva_draft_save keeps a number shown that way where it is when it comes back unchanged (as zella_admin_routing_save does): the settings calls use are not rewritten,
--          and no "transfer number changed" email goes out for a number nobody changed. A number the owner types is saved as transfer_number, which calls use first.
--   Who may call them and what they answer otherwise stay as they are. No table and no row changes.
-- NOT CHANGED: the fallback number is never shown as the transfer number: an admin's own screen shows the two apart, with the route, and a number typed into that field would
--   not move calls off the fallback route. The web app says where calls go. Emptying the field on the page while transfer_to.phone holds the number changes nothing: calls still
--   use it and the page shows it again. The switch stops transfers.
-- VERSION GUARD (DB-3): each function is production's version (kept in zella_function_archive) or this file's, and the three it relies on are production's; otherwise
--   VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2). TESTS: tests/siva_transfer_number/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_siva_transfer_number_rollback.sql (exact). DEPLOY: with the owner's approval (NN-4), before or after the web app: neither needs the other.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
do $do$
declare r record; v text;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  -- what this file relies on: the rule it copies, the check it calls, and the settings the page and its save read
  for r in select * from (values ('public.zella_transfer_destination(text,text,text,text)', '0ea3527d90777272974bb2d83ec7eec6'), ('public.zella_us_destination_problem(text)', 'fbb10fbf9e0660953403dfc643b93bcc'),
    ('public.zella_agent_config_current(uuid)', '3a331e394717316338acc820ded89429')) x(sig, want) loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then raise exception 'VERSION_MISMATCH: % is not the version this file relies on', r.sig; end if;
  end loop;
  for r in select * from (values ('public.zella_validate_agent_config(uuid)', '2dcabc684d8bea8b1c4e44f532ace97e', '796e8bf628613db9a7ab3e6679eed969'), ('public.zella_siva_page(uuid)', '3724b40a6e1952c7572435433b6f4ef0', 'ace0c9b9a10b8261f87f74c6f587e758'),
    ('public.zella_siva_draft_save(uuid,jsonb,text)', 'ea849d26dfdb44185f01f41cf758fd49', '9f9a12076aab53366e11722a16863265')) x(sig, old, new) loop
    v := md5(pg_get_functiondef(to_regprocedure(r.sig)));
    if v is null or v not in (r.old, r.new) then raise exception 'VERSION_MISMATCH: % is not the version this file replaces', r.sig; end if;
    if v = r.new and not exists (select 1 from public.zella_function_archive where migration = 'zella_siva_transfer_number' and signature = r.sig and definition_md5 = r.old) then
      raise exception 'VERSION_MISMATCH: % is this file''s version, but its original is missing', r.sig; end if;
    if v = r.old then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_siva_transfer_number', r.sig, pg_get_functiondef(to_regprocedure(r.sig)), v) on conflict do nothing;
      if not exists (select 1 from public.zella_function_archive where migration = 'zella_siva_transfer_number' and signature = r.sig and definition_md5 = r.old) then raise exception 'VERSION_MISMATCH: the archive holds another original of %', r.sig; end if;
    end if;
  end loop;
end $do$;

CREATE OR REPLACE FUNCTION public.zella_validate_agent_config(p_version_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v record; v_errs jsonb := '[]'::jsonb; c jsonb; v_g text; v_to text; v_goes text;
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
    -- zella_siva_transfer_number: where a call would really be transferred, by zella_transfer_destination's own rule and order, copied here because that function answers for a
    -- call in progress from what is live (the hours, the caller, the person on call) and marks the call, and a draft is not live yet: transfer_number, else the older
    -- transfer_to.phone (what zella_admin_routing_save leaves when the number it shows comes back unchanged); and while the route is "fallback" and there is a fallback number,
    -- that number instead. A version never changes the fallback number (zella_publish_agent_config keeps the live one), so the live one is read. Transfers that are on are
    -- refused only when that leaves no number at all. The business's own transfer number is checked as a US number only when it changed from what is live, in the place it is
    -- held, as zella_agent_routing_guard does on the row
    v_to := coalesce(nullif(c #>> '{escalation_rules,transfer_number}', ''), nullif(c #>> '{escalation_rules,transfer_to,phone}', ''));
    v_goes := v_to;
    if coalesce(c #>> '{escalation_rules,transfer_route}', '') = 'fallback' then
      v_goes := coalesce((select nullif(a.escalation_rules ->> 'fallback_number', '') from public.ai_agent_configs a where a.agent_id = v.agent_id), v_to);
    end if;
    if c #>> '{escalation_rules,transfer_enabled}' = 'true' and v_goes is null then v_errs := v_errs || '["Enter the number calls are transferred to."]'::jsonb;
    elsif v_to is not null and v_to is distinct from (select case when nullif(c #>> '{escalation_rules,transfer_number}', '') is not null then a.escalation_rules ->> 'transfer_number' else a.escalation_rules #>> '{transfer_to,phone}' end
                                                        from public.ai_agent_configs a where a.agent_id = v.agent_id)
      and public.zella_us_destination_problem(v_to) is not null then v_errs := v_errs || '["Calls can be transferred only to a US phone number."]'::jsonb; end if;
    if c #>> '{escalation_rules,after_hours_mode}' not in ('take_message', 'book_only', 'info_only') then v_errs := v_errs || '["Choose what happens after hours."]'::jsonb; end if;
  end if;
  update public.agent_config_versions set status = case when jsonb_array_length(v_errs) = 0 then 'valid' else 'invalid' end, validation_errors = v_errs where id = p_version_id;
  return v_errs;
end $function$
;

CREATE OR REPLACE FUNCTION public.zella_siva_page(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_agent uuid := public.zella_siva_agent(p_business_id, false); a public.ai_agents; d public.agent_config_versions; v_live jsonb; t jsonb; v_shown jsonb[];
begin
  if v_agent is null then return jsonb_build_object('agent', null, 'can_change', public.zella_can_change_settings(p_business_id)); end if;
  select * into a from public.ai_agents where id = v_agent;
  d := public.zella_siva_draft(v_agent); v_live := public.zella_agent_config_current(v_agent); t := public.zella_ai_texting_state(p_business_id);
  -- zella_siva_transfer_number: the page shows the number calls are transferred to. While transfer_number is empty that is the older transfer_to.phone (zella_transfer_destination's
  -- rule and order, as zella_admin_routing_get shows it), in what is live and in the draft. zella_siva_draft_save keeps it where it is when it comes back unchanged
  v_shown := array[v_live, d.config];
  for i in 1 .. 2 loop
    if nullif(v_shown[i] #>> '{escalation_rules,transfer_number}', '') is null and nullif(v_shown[i] #>> '{escalation_rules,transfer_to,phone}', '') is not null then
      v_shown[i] := jsonb_set(v_shown[i], '{escalation_rules,transfer_number}', v_shown[i] #> '{escalation_rules,transfer_to,phone}');
    end if;
  end loop;
  v_live := v_shown[1]; d.config := v_shown[2];
  return jsonb_build_object(
    'agent', jsonb_build_object('id', a.id, 'name', a.name, 'status', a.status), 'can_change', public.zella_can_change_settings(p_business_id),
    'own_number_can_change', public.zella_has_role(p_business_id, array['owner']),
    'live', v_live, 'state', public.zella_siva_state(v_agent),
    'draft', case when d.id is not null then jsonb_build_object('id', d.id, 'config', d.config, 'changes', to_jsonb(public.zella_siva_changes(v_live, d.config)), 'errors', d.validation_errors, 'saved_at', d.created_at) end,
    'answering', jsonb_build_object('calls', a.answers_calls, 'own_number', public.zella_fallback_number(p_business_id),
      'texts', (t ->> 'enabled')::boolean, 'texts_ready', (t ->> 'platformLive')::boolean and not (t ->> 'regulated')::boolean and coalesce((public.zella_ai_texting_offer(p_business_id) ->> 'allowed')::boolean, false),
      'texts_why', case when (t ->> 'regulated')::boolean then 'regulated' when not (t ->> 'platformLive')::boolean then 'not_live' when not coalesce((public.zella_ai_texting_offer(p_business_id) ->> 'allowed')::boolean, false) then 'plan' end),
    'voice', public.zella_business_voice_get(p_business_id) - 'can_edit',
    'greeting_standard', public.zella_call_greeting(p_business_id, null),   -- what callers hear while no greeting is saved
    'alerts_to', (select coalesce(jsonb_agg(n order by n), '[]'::jsonb) from (select coalesce(nullif(btrim(concat_ws(' ', p.first_name, p.last_name)), ''), 'Owner') n from public.business_members m left join public.profiles p on p.id = m.user_id
                   where m.business_id = p_business_id and m.role = 'owner' and m.status = 'active' limit 5) o),
    'versions', (select coalesce(jsonb_agg(jsonb_build_object('id', v.id, 'version', v.version, 'live', v.status = 'published', 'sync', case when v.status = 'published' then v.sync_status end, 'at', v.published_at, 'by', v.who, 'changes', to_jsonb(v.ch)) order by v.version desc), '[]'::jsonb)
      from (select x.id, x.version, x.status, x.sync_status, x.published_at, case when exists (select 1 from public.business_members m where m.business_id = p_business_id and m.user_id = x.published_by)
                     then coalesce((select nullif(btrim(concat_ws(' ', p.first_name, p.last_name)), '') from public.profiles p where p.id = x.published_by), 'Your team') else 'Zella Voice' end who,
                   case when x.was is null then null else public.zella_siva_changes(x.was, x.config) end ch
              from (select y.*, lag(y.config) over (order by y.version) was from public.agent_config_versions y where y.agent_id = v_agent and y.status in ('published', 'superseded') and y.published_at is not null) x
             order by x.version desc limit 20) v));
end $function$
;

CREATE OR REPLACE FUNCTION public.zella_siva_draft_save(p_business_id uuid, p_config jsonb, p_state text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_agent uuid := public.zella_siva_hold(p_business_id, p_state); d public.agent_config_versions; v_live jsonb; c jsonb; v uuid;
begin
  if jsonb_typeof(p_config) is distinct from 'object' or length(p_config::text) > 200000 then raise exception 'INVALID_INPUT' using errcode = '22023'; end if;
  v_live := public.zella_agent_config_current(v_agent); d := public.zella_siva_draft(v_agent);
  -- a setting the page doesn't send stays as it is; the voice and greeting are always held, so "the standard one" is a choice a version keeps
  c := '{"voice_id": null, "greeting": null}'::jsonb || v_live || p_config;
  -- zella_siva_transfer_number: the number the page shows while transfer_number is empty (the older transfer_to.phone, zella_siva_page) stays where it is when it comes back
  -- unchanged, as in zella_admin_routing_save. Nothing is written for it, so nobody is told that a transfer number changed which nobody changed
  if nullif(v_live #>> '{escalation_rules,transfer_number}', '') is null and nullif(c #>> '{escalation_rules,transfer_number}', '') is not null
     and c #>> '{escalation_rules,transfer_number}' = v_live #>> '{escalation_rules,transfer_to,phone}' and c #>> '{escalation_rules,transfer_to,phone}' = v_live #>> '{escalation_rules,transfer_to,phone}' then
    c := jsonb_set(c, '{escalation_rules}', ((c -> 'escalation_rules') - 'transfer_number')
      || case when v_live -> 'escalation_rules' ? 'transfer_number' then jsonb_build_object('transfer_number', v_live #> '{escalation_rules,transfer_number}') else '{}'::jsonb end);
  end if;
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
end $function$
;

do $do$ declare r record; begin
  for r in select * from (values ('public.zella_validate_agent_config(uuid)', '2dcabc684d8bea8b1c4e44f532ace97e', '796e8bf628613db9a7ab3e6679eed969'), ('public.zella_siva_page(uuid)', '3724b40a6e1952c7572435433b6f4ef0', 'ace0c9b9a10b8261f87f74c6f587e758'),
    ('public.zella_siva_draft_save(uuid,jsonb,text)', 'ea849d26dfdb44185f01f41cf758fd49', '9f9a12076aab53366e11722a16863265')) x(sig, old, new) loop
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.new then raise exception 'VERSION_MISMATCH: % is not this file''s version', r.sig; end if;
  end loop;
end $do$;
commit;
