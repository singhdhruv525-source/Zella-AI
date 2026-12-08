-- Zella Voice: the default greetings say the brand in full (NN-12, BRD-1; owner approved preparing it, 1 Dec 2026).
-- Every industry's default greeting (industry_configurations.terminology.voice.greeting) said "I'm Zella, your virtual
-- ... receptionist". The brand phrase becomes "You're speaking with the Zella Voice AI receptionist"; each industry's
-- opening and closing words stay as they were. For example dental:
--   before  Thank you for calling. I'm Zella, your virtual dental receptionist. How can I help you today?
--   after   Thank you for calling. You're speaking with the Zella Voice AI receptionist. How can I help you today?
-- What changes:
--   1. An industry default, only while it is still exactly the old default for that industry (production's 28, from
--      tests/fixtures/reference_config.sql, plus Hotels from sql/zella_industry_hotels.sql). An industry greeting an
--      admin changed is left alone.
--   2. A draft business (not finished: onboarding_status before testing, not active, not cancelled) whose receptionist
--      greeting (ai_agent_configs.voice_config.greeting) or language greeting (business_languages.greeting) is still
--      exactly its own industry's old default. The setup wizard fills the greeting in from the industry default, and
--      setup_data holds no greeting. A greeting a business or admin wrote is never rewritten (DB-5).
--   Live businesses are not changed, even on the old default: changing a live assistant needs the owner's approval of
--   that change (NN-3). Their number is printed as a notice so the owner can decide.
-- Audit: one row per industry (industry.greeting_rebranded) and per draft business (receptionist.greeting_rebranded),
-- stamped with its write time (clock_timestamp), with the old and new text and exactly which rows changed (the
-- industry default's, each receptionist config's and the language row's updated_at as this left them, whether the language row
-- changed), so the rollback restores only those (DB-13, DB-4). Draft businesses are locked while they are changed, so
-- an activation that commits meanwhile waits and a business that went live is not changed.
-- Safe to run twice: a second run finds nothing still on the old text.
-- Version guard: the old to new list must be exactly this file's (md5 below, shared with the rollback), every new text
-- must differ from its old one and contain "Zella Voice"; otherwise VERSION_MISMATCH and nothing changes.
-- Needs the owner's approval before it is applied to production. Rollback: sql/rollback/zella_greeting_brand_rollback.sql.
-- Tests: tests/greeting_brand/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

create temp table zella_greeting_brand_map (slug text primary key, old_text text not null, new_text text not null) on commit drop;
insert into zella_greeting_brand_map (slug, old_text, new_text) values
    ('automotive', 'Thank you for calling. I''m Zella, your virtual service receptionist. How can I help you with your vehicle today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you with your vehicle today?'),
    ('beauty-salon', 'Thank you for calling. I''m Zella, your virtual salon receptionist. How can I help you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('childcare', 'Thank you for calling. I''m Zella, your virtual childcare receptionist. How can I help you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('cleaning-services', 'Thank you for calling. I''m Zella, your virtual cleaning services receptionist. How can I help you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('dental', 'Thank you for calling. I''m Zella, your virtual dental receptionist. How can I help you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('ecommerce', 'Thank you for contacting us. I''m Zella, your virtual customer support receptionist. How can I help with your order today?', 'Thank you for contacting us. You''re speaking with the Zella Voice AI receptionist. How can I help with your order today?'),
    ('education', 'Thank you for contacting us. I''m Zella, your virtual education receptionist. How can I help you today?', 'Thank you for contacting us. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('electrical', 'Thank you for calling. I''m Zella, your virtual electrical service receptionist. How can I help you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('financial-services', 'Thank you for contacting us. I''m Zella, your virtual financial services receptionist. How can I assist you today?', 'Thank you for contacting us. You''re speaking with the Zella Voice AI receptionist. How can I assist you today?'),
    ('fitness', 'Thanks for calling. I''m Zella, your virtual fitness receptionist. How can I help you today?', 'Thanks for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('healthcare', 'Thank you for calling. I''m Zella, your virtual healthcare receptionist. How can I assist you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I assist you today?'),
    ('home-services', 'Thank you for calling. I''m Zella, your virtual home services receptionist. How can I help you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('hospitality', 'Thank you for contacting us. I''m Zella, your virtual hospitality receptionist. How can I assist you today?', 'Thank you for contacting us. You''re speaking with the Zella Voice AI receptionist. How can I assist you today?'),
    ('hvac', 'Thank you for calling. I''m Zella, your virtual HVAC receptionist. How can I help you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('insurance', 'Thank you for calling. I''m Zella, your virtual insurance office receptionist. How can I help you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('landscaping-lawn-care', 'Thank you for calling. I''m Zella, your virtual receptionist for lawn and landscape care. How can I help?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help?'),
    ('legal', 'Thank you for contacting our office. I''m Zella, your virtual legal receptionist. How can I assist you today?', 'Thank you for contacting our office. You''re speaking with the Zella Voice AI receptionist. How can I assist you today?'),
    ('other', 'Thank you for contacting us. I''m Zella, your virtual receptionist. How can I help you today?', 'Thank you for contacting us. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('pest-control', 'Thank you for calling. I''m Zella, your virtual pest control receptionist. How can I help you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('pet-care-veterinary', 'Thank you for calling. I''m Zella, your virtual pet care receptionist. How can I help you and your pet today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you and your pet today?'),
    ('photography-events', 'Thank you for calling. I''m Zella, your virtual studio receptionist. How can I help you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('plumbing', 'Thank you for calling. I''m Zella, your virtual plumbing receptionist. How can I help you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('professional-services', 'Thank you for contacting us. I''m Zella, your virtual professional services receptionist. How can I assist you today?', 'Thank you for contacting us. You''re speaking with the Zella Voice AI receptionist. How can I assist you today?'),
    ('property-management', 'Thank you for calling. I''m Zella, your virtual property management receptionist. How can I help you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('real-estate', 'Thank you for contacting us. I''m Zella, your virtual real estate receptionist. How can I help you today?', 'Thank you for contacting us. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('restaurant', 'Thank you for calling. I''m Zella, your virtual restaurant receptionist. How can I help you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('spa-wellness', 'Thank you for calling. I''m Zella, your virtual spa receptionist. How can I help you today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('travel', 'Thank you for contacting us. I''m Zella, your virtual travel receptionist. How can I help you today?', 'Thank you for contacting us. You''re speaking with the Zella Voice AI receptionist. How can I help you today?'),
    ('hotels', 'Thank you for calling. I''m Zella, your virtual hotel receptionist. How can I help with your stay today?', 'Thank you for calling. You''re speaking with the Zella Voice AI receptionist. How can I help with your stay today?');

do $$
begin
  if to_regclass('public.industry_configurations') is null or to_regclass('public.ai_agent_configs') is null
     or to_regclass('public.business_languages') is null or to_regclass('public.audit_logs') is null then
    raise exception 'VERSION_MISMATCH: a greeting table is missing';
  end if;
  if (select md5(string_agg(slug || '|' || old_text || '|' || new_text, E'\n' order by slug)) from zella_greeting_brand_map) <> 'ef12dd15bd79dafecd8829dc6d21a709' then
    raise exception 'VERSION_MISMATCH: the greeting list is not the one this file was written with';
  end if;
  if exists (select 1 from zella_greeting_brand_map where old_text = new_text or new_text not like '%Zella Voice%' or new_text ~ 'I''m Zella') then
    raise exception 'VERSION_MISMATCH: a new greeting is not branded in full';
  end if;
end $$;

-- 1. industry defaults still on the old text
with changed as (
  update public.industry_configurations c
     set terminology = jsonb_set(c.terminology, '{voice,greeting}', to_jsonb(m.new_text)), updated_at = now()
    from public.industries i, zella_greeting_brand_map m
   where i.id = c.industry_id and m.slug = i.slug and c.terminology #>> '{voice,greeting}' = m.old_text
  returning c.industry_id, c.updated_at, m.old_text, m.new_text)
-- created_at is the write time (clock_timestamp), not the transaction start, so audit order follows the order of the
-- writes even against a rollback that commits while this runs; updated_at is what the rollback checks the row against
insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data, created_at)
select null, null, 'industry.greeting_rebranded', 'industry', industry_id, jsonb_build_object('greeting', old_text),
       jsonb_build_object('greeting', new_text, 'updated_at', updated_at, 'source', 'sql/zella_greeting_brand.sql'), clock_timestamp()
  from changed;

-- 2. draft businesses still on their own industry's old default
do $$
declare r record; v_cfg uuid[]; v_cfg_at jsonb; v_lang int; v_lang_at timestamptz; v_live int;
begin
  for r in
    select b.id as business_id, m.old_text, m.new_text
      from public.businesses b
      join public.industries i on i.id = b.industry_id
      join zella_greeting_brand_map m on m.slug = i.slug
     where b.onboarding_status in ('started','business_info','owner_setup','industry_setup','ai_setup','communications_setup','automation_setup')
       and not coalesce(b.is_active, false) and b.cancelled_at is null
       and (exists (select 1 from public.ai_agents a join public.ai_agent_configs c on c.agent_id = a.id
                     where a.business_id = b.id and c.voice_config ->> 'greeting' = m.old_text)
            or exists (select 1 from public.business_languages l where l.business_id = b.id and l.greeting = m.old_text))
       for update of b   -- an activation that commits meanwhile waits; the draft-only test then reads the committed row
  loop
    -- the same lifecycle test again on the locked row, right before it changes (NN-3)
    continue when not exists (select 1 from public.businesses b where b.id = r.business_id
                                  and b.onboarding_status in ('started','business_info','owner_setup','industry_setup','ai_setup','communications_setup','automation_setup')
                                  and not coalesce(b.is_active, false) and b.cancelled_at is null);
    with changed as (
      update public.ai_agent_configs c set voice_config = jsonb_set(c.voice_config, '{greeting}', to_jsonb(r.new_text)), updated_at = now()
        from public.ai_agents a
       where a.id = c.agent_id and a.business_id = r.business_id and c.voice_config ->> 'greeting' = r.old_text
      returning c.id, c.updated_at)
    select coalesce(array_agg(id order by id), '{}'), coalesce(jsonb_object_agg(id, updated_at), '{}')
      into v_cfg, v_cfg_at from changed;
    with lang as (
      update public.business_languages set greeting = r.new_text, updated_at = now()
       where business_id = r.business_id and greeting = r.old_text
      returning updated_at)
    select count(*), max(updated_at) into v_lang, v_lang_at from lang;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data, created_at)
    values (r.business_id, null, 'receptionist.greeting_rebranded', 'business', r.business_id,
            jsonb_build_object('greeting', r.old_text),
            jsonb_build_object('greeting', r.new_text, 'receptionist', cardinality(v_cfg) > 0, 'config_ids', to_jsonb(v_cfg),
                               'config_updated_at', v_cfg_at,
                               'language', v_lang > 0, 'language_updated_at', v_lang_at, 'source', 'sql/zella_greeting_brand.sql'),
            clock_timestamp());
  end loop;

  select count(distinct b.id) into v_live
    from public.businesses b join public.industries i on i.id = b.industry_id join zella_greeting_brand_map m on m.slug = i.slug
   where not (b.onboarding_status in ('started','business_info','owner_setup','industry_setup','ai_setup','communications_setup','automation_setup')
              and not coalesce(b.is_active, false) and b.cancelled_at is null)
     and (exists (select 1 from public.ai_agents a join public.ai_agent_configs c on c.agent_id = a.id
                   where a.business_id = b.id and c.voice_config ->> 'greeting' = m.old_text)
          or exists (select 1 from public.business_languages l where l.business_id = b.id and l.greeting = m.old_text));
  if v_live > 0 then
    raise notice '% finished or live business(es) still greet with an old default; not changed here (needs the owner''s approval per business)', v_live;
  end if;
end $$;

commit;
