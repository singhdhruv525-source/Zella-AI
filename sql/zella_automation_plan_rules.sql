-- Zella Voice: automations follow the business's plan (Create Business, the automations step, D-309; owner, 15 Dec
-- 2026: "automation should work according to plans", "follow the price list", "own industry, every plan", "yes build it").
--   zella_automation_pack (new): the price list pack an automation belongs to (Essentials, Follow-up Plus, Win-back and
--     recall, Membership and package, an industry pack, AI call-back), 'not_listed' for quote follow up, waitlist offers
--     and team member unavailable (in no pack: hidden until the owner prices them), null for the business's own industry
--     automations and rules, which every plan includes.
--   zella_plan_includes_pack (new): whether the plan in effect includes a pack, from the price list it was saved with
--     (included; a paid pack once chosen or active as an add-on; an industry pack for the business's own industry).
--   zella_automation_plan_trg (new trigger on automations): every writer (Create Business, the CRM's switches and
--     industry rules, the industry defaults) may switch on only an automation the plan includes
--     (AUTOMATION_NOT_IN_PLAN, its name in the detail); one already on stays on (a downgrade's effect on running
--     automations is a separate decision).
--   zella_setup_automation_plan (new, server only, businesses.view): what the automations step shows by plan.
--   zella_clean_automation_config (replaced): AI call attempts are 1 or 2, never 3 (COM-4, D-103), as the screens offer.
--   zella_apply_industry_automations, zella_apply_industry_defaults (replaced): a default the plan doesn't include is
--     added switched off, so choosing an industry before a plan never fails.
--   zella_setup_save_automations (replaced): the timing and channel choices go through zella_clean_automation_config, the
--     CRM's one rule; a choice not offered is refused (AUTOMATION_SETTING_INVALID, the automation's kind in the detail).
-- Who can do what after it: unchanged for people; the new functions are server only. No data is changed (production,
-- read only, 15 Dec 2026: 0 automations with 3 call attempts; automations already on stay on).
-- Each replaced function must be exactly the version this file was written against, or already this file's; otherwise
-- VERSION_MISMATCH. They are archived first (zella_function_archive). Safe to run twice. Read committed, under the
-- zella_schema_change lock. Needs the owner's approval (NN-4), with the owner-provision-business deploy that puts the
-- refusals in words. Verify: tests/automation_plan_rules/run.sh.
-- Rollback: sql/rollback/zella_automation_plan_rules_rollback.sql (exact; ROLLBACK_DRIFT if anything changed after this file).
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
declare t text; f record;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  foreach t in array array['public.pricing_automations', 'public.pricing_automation_packs', 'public.pricing_automation_pack_plans',
                           'public.pricing_addon_plans', 'public.pricing_plan_limits', 'public.pricing_catalog_versions', 'public.business_addons'] loop
    if to_regclass(t) is null then raise exception 'VERSION_MISMATCH: % is missing', t; end if;
  end loop;
  for f in select * from (values
      ('public.zella_clean_automation_config(text, jsonb)', '2891d840b4fb6e53359fe8f9156094c1', 'd689c9b7cfc8d6c33ed82165dfd7c9f7'),
      ('public.zella_apply_industry_automations(uuid)', '7faa67fef4a15ffaf0f3b40f6ce466bf', '8b5228bbae723b50ae170088ac263dc5'),
      ('public.zella_apply_industry_defaults(uuid)', 'f75f6089d784c610fa12f5615b58f0be', 'f7cd462ecd62fce9b783d9d54b68f587'),
      ('public.zella_setup_save_automations(uuid, uuid, jsonb, jsonb)', '34a812614a62d8b42f375dc23a498ec5', '0c6b163dff673fc49bdc9ac7b6794423')) as x(sig, was, now) loop
    if to_regprocedure(f.sig) is null or md5(pg_get_functiondef(to_regprocedure(f.sig))) not in (f.was, f.now) then
      raise exception 'VERSION_MISMATCH: % is missing or not the version this file was written against', f.sig;
    end if;
  end loop;
  for f in select * from (values
      ('public.zella_automation_pack(uuid, text, text)', 'cb9933ef00c95fdd7986e2cedcc3dda9'), ('public.zella_plan_includes_pack(uuid, text)', '63fca80e75b1ef6aa02c7d59e85099b7'),
      ('public.zella_automation_plan_guard()', 'afe49b1c15447a8d00c19cf72abc2e13'), ('public.zella_setup_automation_plan(uuid, uuid)', '6d3c76cef11c3f83692ad896588d1722')) as x(sig, now) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.now then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s', f.sig;
    end if;
  end loop;
  if (select count(*) from public.automations where trigger_type in ('missed_call_follow_up', 'new_lead_callback') and trigger_config ->> 'max_attempts' = '3') > 0 then
    raise exception 'VERSION_MISMATCH: an automation has 3 call attempts; the owner decides what it becomes before this file';
  end if;
end $$;

-- archive the replaced functions (first run only: the archive keeps the originals)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_automation_plan_rules', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from (values ('public.zella_clean_automation_config(text, jsonb)', '2891d840b4fb6e53359fe8f9156094c1'),
               ('public.zella_apply_industry_automations(uuid)', '7faa67fef4a15ffaf0f3b40f6ce466bf'),
               ('public.zella_apply_industry_defaults(uuid)', 'f75f6089d784c610fa12f5615b58f0be'),
               ('public.zella_setup_save_automations(uuid, uuid, jsonb, jsonb)', '34a812614a62d8b42f375dc23a498ec5')) x(s, was)
 where md5(pg_get_functiondef(to_regprocedure(s))) = x.was
on conflict (migration, signature) do nothing;

-- the pack of the price list an automation belongs to (D-309): the setup wizard's own kinds by their kind, any other by
-- its name in the current published price list (hyphens as spaces, any case); 'not_listed' for a kind the price list
-- doesn't name (quote follow up, waitlist offers, team member unavailable: hidden until the owner prices them); null for
-- the business's own industry automations and its own rules, which every plan includes (owner, 15 Dec 2026)
CREATE OR REPLACE FUNCTION public.zella_automation_pack(p_business_id uuid, p_trigger_type text, p_name text)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text;
begin
  v := case p_trigger_type
         when 'appointment_reminder' then 'essentials' when 'appointment_confirmation' then 'essentials'
         when 'no_show_follow_up' then 'essentials' when 'post_appointment_follow_up' then 'essentials'
         when 'missed_call_follow_up' then 'essentials'
         when 'new_lead_callback' then 'ai_call_back'
         when 'lead_reactivation' then 'win_back_recall'
         when 'quote_follow_up' then 'not_listed' when 'waitlist_offer' then 'not_listed' when 'staff_unavailable' then 'not_listed'
       end;
  if v is not null then return v; end if;
  select a.pack_code into v from public.pricing_automations a
    join public.pricing_catalog_versions c on c.version = a.catalog_version and c.is_current
   where lower(replace(a.name, '-', ' ')) = lower(replace(btrim(coalesce(p_name, '')), '-', ' '))
   order by a.sort_order limit 1;
  return v;
end $function$;
revoke all on function public.zella_automation_pack(uuid, text, text) from public, anon, authenticated;
grant execute on function public.zella_automation_pack(uuid, text, text) to service_role;

-- whether the business's plan in effect includes a pack (D-309), from the price list it was saved with
-- (pricing_automation_pack_plans): Essentials and the business's own automations always; a pack the plan includes; a
-- paid pack once chosen or active as an add-on (business_addons); an industry pack when it is the business's own
-- industry, else as an add-on; nothing else, and no paid pack before a plan is saved
CREATE OR REPLACE FUNCTION public.zella_plan_includes_pack(p_business_id uuid, p_pack text)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare bp public.business_plans; bnd jsonb; v_inc text; v_addon text; v_key text;
begin
  if p_pack is null or p_pack = 'essentials' then return true; end if;
  if p_pack = 'not_listed' then return false; end if;
  -- the plan in effect, as zella_plan_limits reads it: the current period's plan, before the first period the latest saved
  bnd := public.zella_billing_period_bounds(p_business_id, now());
  bp := case when bnd is not null then public.zella_billing_plan_at(p_business_id, (bnd ->> 'from')::timestamptz) else public.zella_billing_plan_current(p_business_id) end;
  if bp.id is null then return false; end if;
  select pp.inclusion, k.addon_code into v_inc, v_addon from public.pricing_automation_pack_plans pp
    join public.pricing_automation_packs k on k.catalog_version = pp.catalog_version and k.pack_code = pp.pack_code
   where pp.catalog_version = bp.catalog_version and pp.pack_code = p_pack and pp.plan_code = 'plan_' || bp.tier;
  if v_inc = 'included' then return true; end if;
  if v_inc = 'if_own_industry' then
    v_key := public.zella_industry_key_for(p_business_id)::text;
    if (p_pack, v_key) in (('industry_events', 'photography_events'), ('industry_restaurants_walk_ins', 'restaurant'), ('industry_education_tours', 'education')) then
      return true;
    end if;
  end if;
  if v_inc in ('add_on', 'if_own_industry') and v_addon is not null then
    return exists (select 1 from public.business_addons a where a.business_id = p_business_id and a.addon_code = v_addon and a.status in ('chosen', 'active'));
  end if;
  return false;
end $function$;
revoke all on function public.zella_plan_includes_pack(uuid, text) from public, anon, authenticated;
grant execute on function public.zella_plan_includes_pack(uuid, text) to service_role;

-- every writer of automations (Create Business, the CRM's switches and industry rules, the industry defaults): an
-- automation switched on, or renamed or retyped while on, must be in the business's plan; one already on stays on
CREATE OR REPLACE FUNCTION public.zella_automation_plan_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.status = 'disabled' then return new; end if;
  if tg_op = 'UPDATE' and old.status <> 'disabled' and new.name is not distinct from old.name
     and new.trigger_type is not distinct from old.trigger_type then
    return new;
  end if;
  if not public.zella_plan_includes_pack(new.business_id, public.zella_automation_pack(new.business_id, new.trigger_type, new.name)) then
    raise exception 'AUTOMATION_NOT_IN_PLAN' using detail = new.name;
  end if;
  return new;
end $function$;
revoke all on function public.zella_automation_plan_guard() from public, anon, authenticated;

drop trigger if exists zella_automation_plan_trg on public.automations;
create trigger zella_automation_plan_trg before insert or update of status, name, trigger_type on public.automations
  for each row execute function public.zella_automation_plan_guard();

-- what the Create Business automations step shows (D-309): the plan in effect, each pack with whether the plan
-- includes it (or its price as an add-on, or not available), each automation's pack, and call recordings by plan.
-- Server only, for an admin with businesses.view; no customer data
CREATE OR REPLACE FUNCTION public.zella_setup_automation_plan(p_actor uuid, p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare bp public.business_plans; bnd jsonb; v_packs jsonb; v_autos jsonb; v_rec record; v_runs record; v_ret record;
begin
  if not coalesce(public.zella_actor_can(p_actor, 'businesses.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  bnd := public.zella_billing_period_bounds(p_business_id, now());
  bp := case when bnd is not null then public.zella_billing_plan_at(p_business_id, (bnd ->> 'from')::timestamptz) else public.zella_billing_plan_current(p_business_id) end;
  if bp.id is null then
    return jsonb_build_object('plan', null);
  end if;
  select coalesce(jsonb_agg(jsonb_build_object('code', k.pack_code, 'name', k.name,
           'included', public.zella_plan_includes_pack(p_business_id, k.pack_code),
           'availability', pp.inclusion, 'priceCents', ap.price_cents) order by k.sort_order), '[]'::jsonb)
    into v_packs
    from public.pricing_automation_packs k
    left join public.pricing_automation_pack_plans pp on pp.catalog_version = k.catalog_version and pp.pack_code = k.pack_code and pp.plan_code = 'plan_' || bp.tier
    left join public.pricing_addon_plans ap on ap.catalog_version = k.catalog_version and ap.addon_code = k.addon_code and ap.plan_code = 'plan_' || bp.tier
   where k.catalog_version = bp.catalog_version;
  -- the wizard's own kinds and the business's industry automations, each with its pack (null: every plan)
  select coalesce(jsonb_object_agg(x.k, public.zella_automation_pack(p_business_id, x.t, x.k)), '{}'::jsonb) into v_autos
    from (select t as k, t from unnest(array['appointment_reminder', 'appointment_confirmation', 'no_show_follow_up', 'post_appointment_follow_up',
                   'missed_call_follow_up', 'new_lead_callback', 'lead_reactivation', 'quote_follow_up', 'waitlist_offer', 'staff_unavailable']) t
          union select p.name, p.trigger_type from public.industry_automation_presets p
           where p.industry_key in (coalesce(public.zella_industry_key_for(p_business_id)::text, 'other'), 'general')) x;
  select ap.availability, ap.price_cents into v_rec from public.pricing_addon_plans ap
   where ap.catalog_version = bp.catalog_version and ap.addon_code = 'call_recordings' and ap.plan_code = 'plan_' || bp.tier;
  select l.value, l.unlimited into v_runs from public.pricing_plan_limits l
   where l.catalog_version = bp.catalog_version and l.plan_code = 'plan_' || bp.tier and l.limit_key = 'automation_runs';
  select l.value into v_ret from public.pricing_plan_limits l
   where l.catalog_version = bp.catalog_version and l.plan_code = 'plan_' || bp.tier and l.limit_key = 'recording_retention_days';
  return jsonb_build_object(
    'plan', jsonb_build_object('tier', bp.tier, 'name', initcap(bp.tier), 'priceCents', bp.price_cents, 'interval', bp.billing_interval,
                               'automationRuns', v_runs.value, 'unlimitedRuns', coalesce(v_runs.unlimited, false)),
    'packs', v_packs, 'automations', v_autos,
    'recordings', jsonb_build_object('availability', v_rec.availability, 'priceCents', v_rec.price_cents, 'retentionDays', v_ret.value,
      'added', exists (select 1 from public.business_addons a where a.business_id = p_business_id and a.addon_code = 'call_recordings' and a.status in ('chosen', 'active'))));
end $function$;
revoke all on function public.zella_setup_automation_plan(uuid, uuid) from public, anon, authenticated;
grant execute on function public.zella_setup_automation_plan(uuid, uuid) to service_role;

CREATE OR REPLACE FUNCTION public.zella_clean_automation_config(p_type text, p_cfg jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
declare
  v_out jsonb := '{}'::jsonb;
  k text; v jsonb;
  v_nums text[]; v_text text[];
begin
  if p_cfg is null or jsonb_typeof(p_cfg) <> 'object' then return '{}'::jsonb; end if;
  for k, v in select * from jsonb_each(p_cfg) loop
    v_nums := null; v_text := null;
    case
      when k = 'hours_before' and p_type = 'appointment_reminder' then
        if jsonb_typeof(v) <> 'array' or jsonb_array_length(v) = 0 then raise exception 'BAD_FIELD:hours_before'; end if;
        if exists (select 1 from jsonb_array_elements_text(v) e where e not in ('0.25','0.5','1','2','4','24','48')) then raise exception 'BAD_FIELD:hours_before'; end if;
        v_out := v_out || jsonb_build_object(k, (select jsonb_agg(distinct e::numeric order by e::numeric) from jsonb_array_elements_text(v) e));
        continue;
      when k = 'hours_before' and p_type = 'appointment_confirmation' then v_nums := array['24','48','72'];
      when k = 'minutes_after' and p_type = 'no_show_follow_up' then v_nums := array['10','15','30','60'];
      when k = 'minutes_after' and p_type = 'missed_call_follow_up' then v_nums := array['0','5','15','30'];
      when k = 'minutes_after' and p_type = 'new_lead_callback' then v_nums := array['0','5','15','60'];
      when k = 'max_attempts' and p_type in ('missed_call_follow_up','new_lead_callback') then v_nums := array['1','2'];   -- COM-4: at most 2 call attempts
      when k = 'max_attempts' and p_type = 'quote_follow_up' then v_nums := array['1','2','3'];
      when k = 'contact_within_minutes' and p_type = 'new_lead_callback' then v_nums := array['5','15','30','60'];
      when k = 'escalate_after_minutes' and p_type = 'new_lead_callback' then v_nums := array['30','60','120','240'];
      when k = 'retry_after_hours' and p_type = 'new_lead_callback' then v_nums := array['1','4','24'];
      when k = 'hours_after' and p_type = 'post_appointment_follow_up' then v_nums := array['2','24','72'];
      when k = 'hours_after' and p_type = 'quote_follow_up' then v_nums := array['24','48','72'];
      when k = 'days_inactive' and p_type = 'lead_reactivation' then v_nums := array['14','30','60','90'];
      when k = 'offers' and p_type = 'waitlist_offer' then v_nums := array['1','2','3','5'];
      when k = 'offer_minutes' and p_type = 'waitlist_offer' then v_nums := array['15','30','60'];
      when k = 'fallback_sms' and p_type in ('missed_call_follow_up','new_lead_callback') then
        if jsonb_typeof(v) <> 'boolean' then raise exception 'BAD_FIELD:fallback_sms'; end if;
        v_out := v_out || jsonb_build_object(k, v);
        continue;
      when k = 'notify_via' then v_text := array['sms','email','both'];
      when k = 'channel' and p_type in ('appointment_reminder', 'appointment_confirmation') then v_text := array['sms','email']; /* zella_channel_review */
      when k = 'channel' and p_type = 'waitlist_offer' then v_text := array['sms'];
      when k = 'channel' and p_type in ('no_show_follow_up','staff_unavailable') then v_text := array['sms','call'];
      when k = 'channel' and p_type in ('post_appointment_follow_up','quote_follow_up','lead_reactivation') then v_text := array['sms','email'];
      else raise exception 'BAD_FIELD:%', k;
    end case;
    if v_nums is not null then
      if jsonb_typeof(v) <> 'number' or not ((v #>> '{}') = any (v_nums)) then raise exception 'BAD_FIELD:%', k; end if;
      v_out := v_out || jsonb_build_object(k, (v #>> '{}')::int);
    else
      if jsonb_typeof(v) <> 'string' or not ((v #>> '{}') = any (v_text)) then raise exception 'BAD_FIELD:%', k; end if;
      v_out := v_out || jsonb_build_object(k, v);
    end if;
  end loop;
  return v_out;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_apply_industry_automations(p_business_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
declare v_name text; v_key text; n integer := 0; v_rows integer; p record;
begin
  select regexp_replace(lower(coalesce(ind.name, '')), '[^a-z]', '', 'g') into v_name
    from public.businesses b left join public.industries ind on ind.id = b.industry_id where b.id = p_business_id;
  if not found then return 0; end if;
  select k.key into v_key from public.industry_crm_presets k where v_name = any (k.match) order by k.key limit 1;
  if v_key is null then v_key := 'other'; end if;
  for p in select * from public.industry_automation_presets
            where industry_key = v_key
               or (industry_key = 'general' and v_key not in ('healthcare', 'dental', 'legal', 'financial_services', 'childcare')) loop
    insert into public.automations (business_id, name, description, trigger_type, status, trigger_config, actions, conditions)
    select p_business_id, p.name, p.description, p.trigger_type, case when not public.zella_plan_includes_pack(p_business_id, public.zella_automation_pack(p_business_id, p.trigger_type, p.name)) then 'disabled'
                 when p.industry_key = 'general' then 'paused' else 'active' end, p.trigger_config, '[]'::jsonb, '{}'::jsonb
     where not exists (select 1 from public.automations x where x.business_id = p_business_id and x.name = p.name);
    get diagnostics v_rows = row_count;
    n := n + v_rows;
  end loop;
  return n;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_apply_industry_defaults(p_business_id uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b public.businesses; d record; v_n int := 0; v_name text; v_desc text; v_actions jsonb; v_uid uuid := auth.uid();
begin
  if v_uid is not null and not public.zella_can_manage(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  select * into b from public.businesses where id = p_business_id;
  if not found or b.cancelled_at is not null then raise exception 'BUSINESS_NOT_AVAILABLE'; end if;
  for d in select * from public.industry_automation_defaults where industry_id = b.industry_id loop
    if exists (select 1 from public.automations where business_id = p_business_id and trigger_type = d.trigger_type) then continue; end if;
    select name, descr, acts into v_name, v_desc, v_actions from (values
      ('appointment_reminder','Appointment reminders','Reminds customers before their appointment.','[{"type":"send_reminder"}]'::jsonb),
      ('appointment_confirmation','Appointment confirmation','Asks customers to confirm or check in for their appointment.','[{"type":"request_confirmation"}]'::jsonb),
      ('no_show_follow_up','No show follow up','Reaches out after a missed appointment to offer a new time.','[{"type":"follow_up"}]'::jsonb),
      ('missed_call_follow_up','Missed call follow up','Calls back or texts when a call is missed.','[{"type":"call_back"}]'::jsonb),
      ('new_lead_callback','New lead callback','Contacts new leads quickly.','[{"type":"call_back"}]'::jsonb),
      ('post_appointment_follow_up','Follow up after the appointment','Thanks the customer after their visit.','[{"type":"follow_up"}]'::jsonb),
      ('quote_follow_up','Quote follow up','Follows up on quotes that have not been answered.','[{"type":"follow_up"}]'::jsonb),
      ('lead_reactivation','Lead reactivation','Reaches out to leads that went quiet.','[{"type":"follow_up"}]'::jsonb),
      ('waitlist_offer','Waitlist offers','Offers open slots to people on the waitlist.','[{"type":"offer_slot"}]'::jsonb),
      ('staff_unavailable','Staff unavailable','Contacts customers when a team member becomes unavailable.','[{"type":"rebook"}]'::jsonb)
    ) as t(kind, name, descr, acts) where kind = d.trigger_type;
    if v_name is null then continue; end if;
    insert into public.automations (business_id, name, description, trigger_type, status, trigger_config, actions, conditions, created_by)
    values (p_business_id, v_name, v_desc, d.trigger_type, case when d.enabled and public.zella_plan_includes_pack(p_business_id, public.zella_automation_pack(p_business_id, d.trigger_type, v_name)) then 'paused' else 'disabled' end,
            public.zella_clean_automation_config(d.trigger_type, d.config), v_actions, '{}'::jsonb, v_uid);
    v_n := v_n + 1;
  end loop;
  if v_n > 0 then
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (p_business_id, v_uid, 'automation.defaults_applied', 'business', p_business_id, '{}'::jsonb, jsonb_build_object('created', v_n));
  end if;
  return v_n;
end $function$;

CREATE OR REPLACE FUNCTION public.zella_setup_save_automations(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
    -- the timing and channel choices are the one rule the CRM uses too (zella_clean_automation_config, D-309): a choice
    -- that isn't offered is refused, naming the automation, never changed
    begin
      a := jsonb_set(a, '{trigger_config}', public.zella_clean_automation_config(a ->> 'trigger_type', a -> 'trigger_config'));
    exception when raise_exception then
      if sqlerrm like 'BAD\_FIELD:%' then raise exception 'AUTOMATION_SETTING_INVALID' using detail = a ->> 'trigger_type'; end if;
      raise;
    end;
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
end $function$;

-- each function is now exactly this file's (CREATE OR REPLACE keeps the replaced functions' grants)
do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_clean_automation_config(text, jsonb)', 'd689c9b7cfc8d6c33ed82165dfd7c9f7'), ('public.zella_apply_industry_automations(uuid)', '8b5228bbae723b50ae170088ac263dc5'),
      ('public.zella_apply_industry_defaults(uuid)', 'f7cd462ecd62fce9b783d9d54b68f587'), ('public.zella_setup_save_automations(uuid, uuid, jsonb, jsonb)', '0c6b163dff673fc49bdc9ac7b6794423'),
      ('public.zella_automation_pack(uuid, text, text)', 'cb9933ef00c95fdd7986e2cedcc3dda9'), ('public.zella_plan_includes_pack(uuid, text)', '63fca80e75b1ef6aa02c7d59e85099b7'),
      ('public.zella_automation_plan_guard()', 'afe49b1c15447a8d00c19cf72abc2e13'), ('public.zella_setup_automation_plan(uuid, uuid)', '6d3c76cef11c3f83692ad896588d1722')) as x(sig, now) loop
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.now then raise exception 'VERSION_MISMATCH: % is not this file''s after applying it', f.sig; end if;
  end loop;
  if not exists (select 1 from pg_trigger where tgname = 'zella_automation_plan_trg' and tgrelid = 'public.automations'::regclass and tgenabled = 'O') then
    raise exception 'VERSION_MISMATCH: zella_automation_plan_trg is missing';
  end if;
end $$;
commit;
