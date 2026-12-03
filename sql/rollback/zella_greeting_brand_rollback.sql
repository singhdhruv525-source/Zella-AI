-- Undoes sql/zella_greeting_brand.sql: puts the old "I'm Zella" default greetings back, exactly.
--   1. An industry the migration changed (its latest industry.greeting_rebranded audit row, not undone since) gets its
--      old text back, only while it still holds the new text. An industry that already had the new text before the
--      migration (the Hotels seed) was never changed by it and is left alone.
--   2. A business the migration changed (its latest receptionist.greeting_rebranded audit row, not undone since) that
--      is still a draft (locked, then checked by the migration's own test; one live since is left and named in a
--      notice, NN-3) gets the old text back in exactly the rows its rebrand audit rows since the last undo name (every
--      one of them, so a later apply that changed only the language row does not hide a receptionist config an earlier
--      apply changed), only where the greeting is still the new text: a greeting changed since, a greeting the migration
--      did not change and a configuration created since are left alone. The language row is keyed by business only,
--      so it is restored only while its updated_at is still the audit row's time (the migration wrote both in one
--      transaction); a language row written since, even one recreated by zella_config_migration_restore with the new
--      text, is left alone and named in a notice.
-- Each restore is audited (industry.greeting_rebrand_undone, receptionist.greeting_rebrand_undone). Safe to run twice.
-- Refuses (ROLLBACK_DRIFT) if its greeting list isn't the migration's (the same md5).
begin;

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
  if (select md5(string_agg(slug || '|' || old_text || '|' || new_text, E'\n' order by slug)) from zella_greeting_brand_map) <> 'ef12dd15bd79dafecd8829dc6d21a709' then
    raise exception 'ROLLBACK_DRIFT: the greeting list is not the migration''s';
  end if;
end $$;

with migrated as (
  select distinct on (a.entity_id) a.entity_id as industry_id, a.action, a.old_data ->> 'greeting' as old_text, a.new_data ->> 'greeting' as new_text
    from public.audit_logs a
   where a.action in ('industry.greeting_rebranded', 'industry.greeting_rebrand_undone') and a.business_id is null and a.entity_type = 'industry'
   order by a.entity_id, a.created_at desc, (a.action = 'industry.greeting_rebrand_undone') desc),
changed as (
  update public.industry_configurations c
     set terminology = jsonb_set(c.terminology, '{voice,greeting}', to_jsonb(m.old_text)), updated_at = now()
    from public.industries i, zella_greeting_brand_map m, migrated g
   where i.id = c.industry_id and m.slug = i.slug and c.terminology #>> '{voice,greeting}' = m.new_text
     and g.industry_id = c.industry_id and g.action = 'industry.greeting_rebranded' and g.old_text = m.old_text and g.new_text = m.new_text
  returning c.industry_id, m.old_text, m.new_text)
insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
select null, null, 'industry.greeting_rebrand_undone', 'industry', industry_id, jsonb_build_object('greeting', new_text),
       jsonb_build_object('greeting', old_text, 'source', 'sql/rollback/zella_greeting_brand_rollback.sql')
  from changed;

do $$
declare r record; ev record; v_status text; v_active boolean; v_cancelled timestamptz; v_since timestamptz; v_lang boolean;
begin
  for r in
    select distinct on (a.business_id) a.business_id, a.action, a.old_data ->> 'greeting' as old_text, a.new_data ->> 'greeting' as new_text
      from public.audit_logs a
     where a.action in ('receptionist.greeting_rebranded', 'receptionist.greeting_rebrand_undone') and a.business_id is not null
     order by a.business_id, a.created_at desc, (a.action = 'receptionist.greeting_rebrand_undone') desc
  loop
    continue when r.action <> 'receptionist.greeting_rebranded'
              or not exists (select 1 from zella_greeting_brand_map m where m.old_text = r.old_text and m.new_text = r.new_text);
    -- The audit proves the migration changed this draft; it does not allow changing a live assistant (NN-3). Lock the
    -- business first (an activation that commits meanwhile waits, then this reads the committed row) and restore only
    -- while it is still a draft, by the migration's own test. A business live since is left and named in a notice.
    select b.onboarding_status, b.is_active, b.cancelled_at into v_status, v_active, v_cancelled
      from public.businesses b where b.id = r.business_id for update;
    if not found then continue; end if;
    if not (v_status in ('started','business_info','owner_setup','industry_setup','ai_setup','communications_setup','automation_setup')
            and not coalesce(v_active, false) and v_cancelled is null) then
      raise notice 'business %: finished or live since the migration; its greetings were left as they are (needs the owner''s approval)', r.business_id;
      continue;
    end if;
    -- Every rebrand of this business since its last undo, not only the latest: a later apply that changed only the
    -- language row records no config ids, and must not hide a receptionist config an earlier apply changed.
    select max(created_at) into v_since from public.audit_logs
     where action = 'receptionist.greeting_rebrand_undone' and business_id = r.business_id;
    v_lang := false;
    for ev in
      select l.created_at, l.old_data ->> 'greeting' as old_text, l.new_data ->> 'greeting' as new_text,
             array(select jsonb_array_elements_text(coalesce(l.new_data -> 'config_ids', '[]'))::uuid) as config_ids,
             coalesce((l.new_data ->> 'language')::boolean, false) as language
        from public.audit_logs l
       where l.action = 'receptionist.greeting_rebranded' and l.business_id = r.business_id
         and l.created_at > coalesce(v_since, '-infinity'::timestamptz)
         and exists (select 1 from zella_greeting_brand_map m where m.old_text = l.old_data ->> 'greeting' and m.new_text = l.new_data ->> 'greeting')
       order by l.created_at
    loop
      update public.ai_agent_configs c set voice_config = jsonb_set(c.voice_config, '{greeting}', to_jsonb(ev.old_text)), updated_at = now()
        from public.ai_agents ag
       where ag.id = c.agent_id and ag.business_id = r.business_id and c.id = any(ev.config_ids) and c.voice_config ->> 'greeting' = ev.new_text;
      -- business_languages is keyed by business only, so a row replaced since (zella_config_migration_restore deletes it
      -- and inserts a snapshot copy, or setup writes it again) could hold the new text too. The migration's own write
      -- set updated_at = now() in the transaction that wrote this audit row, so only a row still carrying that time is
      -- the one it changed (a restored copy of that row keeps it); any other row is left and named in a notice.
      update public.business_languages set greeting = ev.old_text, updated_at = now()
       where ev.language and business_id = r.business_id and greeting = ev.new_text and updated_at = ev.created_at;
      v_lang := v_lang or ev.language;
    end loop;
    if v_lang and exists (select 1 from public.business_languages where business_id = r.business_id and greeting = r.new_text) then
      raise notice 'business %: its language row holds the new greeting but was written after the migration; left as it is', r.business_id;
    end if;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (r.business_id, null, 'receptionist.greeting_rebrand_undone', 'business', r.business_id,
            jsonb_build_object('greeting', r.new_text),
            jsonb_build_object('greeting', r.old_text, 'source', 'sql/rollback/zella_greeting_brand_rollback.sql'));
  end loop;
end $$;

commit;
