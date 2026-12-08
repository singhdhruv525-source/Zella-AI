-- Undoes sql/zella_greeting_brand.sql: puts the old "I'm Zella" default greetings back, exactly.
--   1. An industry the migration changed (its latest industry.greeting_rebranded audit row, not undone since) gets its
--      old text back, only while it still holds the new text and its updated_at is still the one the migration recorded
--      (an operator's write since, even of the same text, is left and named in a notice). An industry that already had the new text before the
--      migration (the Hotels seed) was never changed by it and is left alone.
--   2. A business the migration changed (its receptionist.greeting_rebranded audit rows since its last undo: every
--      run, not only the latest) gets the old text back in exactly the rows those audit rows name (their receptionist
--      config ids, the language row a run changed), only where the greeting is still the new text: a greeting changed since, a greeting the migration
--      did not change and a configuration created since are left alone. A receptionist configuration is restored only
--      while its updated_at is still the one the migration recorded for it (config_updated_at in the audit row), so a
--      setup save since, even of the same text, is the draft's own and is left and named in a notice. The language row is keyed by business only,
--      so it is restored only while its updated_at is still the one the migration recorded (language_updated_at; the
--      audit row's time for a run that recorded none); a language row written since, even one recreated by zella_config_migration_restore with the new
--      text, is left alone and named in a notice. A business that finished setup or went live since the migration is
--      rechecked on its locked row and left as it is (its live assistant needs the owner's approval, NN-3); it is
--      named in a notice and no undo is recorded for it.
-- Each restore is audited (industry.greeting_rebrand_undone, receptionist.greeting_rebrand_undone, the latter with the
-- counts of rows restored and rows left), stamped with its write time (clock_timestamp), so audit order follows the
-- writes; a business with nothing restored gets no undo row, only a notice. Safe to run twice.
-- Refuses (ROLLBACK_DRIFT) if its greeting list isn't the migration's (the same md5).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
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
  if (select md5(string_agg(slug || '|' || old_text || '|' || new_text, E'\n' order by slug)) from zella_greeting_brand_map) <> 'ef12dd15bd79dafecd8829dc6d21a709' then
    raise exception 'ROLLBACK_DRIFT: the greeting list is not the migration''s';
  end if;
end $$;

with migrated as (
  select distinct on (a.entity_id) a.entity_id as industry_id, a.action, a.old_data ->> 'greeting' as old_text, a.new_data ->> 'greeting' as new_text,
         coalesce((a.new_data ->> 'updated_at')::timestamptz, a.created_at) as left_at
    from public.audit_logs a
   where a.action in ('industry.greeting_rebranded', 'industry.greeting_rebrand_undone') and a.business_id is null and a.entity_type = 'industry'
   order by a.entity_id, a.created_at desc, (a.action = 'industry.greeting_rebrand_undone') desc),
changed as (
  update public.industry_configurations c
     set terminology = jsonb_set(c.terminology, '{voice,greeting}', to_jsonb(m.old_text)), updated_at = now()
    from public.industries i, zella_greeting_brand_map m, migrated g
   where i.id = c.industry_id and m.slug = i.slug and c.terminology #>> '{voice,greeting}' = m.new_text
     and g.industry_id = c.industry_id and g.action = 'industry.greeting_rebranded' and g.old_text = m.old_text and g.new_text = m.new_text
     -- only while the row is still as the migration left it: an operator's write since, even of the same text, stays
     and c.updated_at = g.left_at
  returning c.industry_id, m.old_text, m.new_text)
insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data, created_at)
select null, null, 'industry.greeting_rebrand_undone', 'industry', industry_id, jsonb_build_object('greeting', new_text),
       jsonb_build_object('greeting', old_text, 'source', 'sql/rollback/zella_greeting_brand_rollback.sql'), clock_timestamp()
  from changed;

-- industries the migration changed whose default was written since (still the new text, not undone): left and named
do $$
declare v text;
begin
  select string_agg(i.slug, ', ' order by i.slug) into v
    from public.industry_configurations c join public.industries i on i.id = c.industry_id join zella_greeting_brand_map m on m.slug = i.slug
   where c.terminology #>> '{voice,greeting}' = m.new_text
     and (select a.action from public.audit_logs a
           where a.action in ('industry.greeting_rebranded', 'industry.greeting_rebrand_undone') and a.business_id is null
             and a.entity_type = 'industry' and a.entity_id = c.industry_id
           order by a.created_at desc, (a.action = 'industry.greeting_rebrand_undone') desc limit 1) = 'industry.greeting_rebranded';
  if v is not null then
    raise notice 'industry defaults written after the migration, left as they are: %', v;
  end if;
end $$;

do $$
declare r record; g record; v_runs int; v_lang boolean; v_cfg boolean; v_n int; v_restored int; v_skipped int;
  v_cfg_named uuid[]; v_cfg_done uuid[]; v_ids uuid[]; v_lang_named boolean; v_lang_done boolean;
begin
  -- each business whose latest greeting audit row is a rebrand (not undone since)
  for r in
    select distinct on (a.business_id) a.business_id, a.action, a.old_data ->> 'greeting' as old_text, a.new_data ->> 'greeting' as new_text
      from public.audit_logs a
     where a.action in ('receptionist.greeting_rebranded', 'receptionist.greeting_rebrand_undone') and a.business_id is not null
     order by a.business_id, a.created_at desc, (a.action = 'receptionist.greeting_rebrand_undone') desc
  loop
    continue when r.action <> 'receptionist.greeting_rebranded';
    -- the business must still be a draft, checked on its locked row: one that finished setup or went live since has a
    -- live assistant, which changes only with the owner's approval (NN-3). It is named and left, with no undo recorded.
    perform 1 from public.businesses b
     where b.id = r.business_id
       and b.onboarding_status in ('started','business_info','owner_setup','industry_setup','ai_setup','communications_setup','automation_setup')
       and not coalesce(b.is_active, false) and b.cancelled_at is null
       for update of b;
    if not found then
      raise notice 'business %: finished setup or went live since the migration; its greeting is left (needs the owner''s approval)', r.business_id;
      continue;
    end if;
    -- every run of the migration since the last undo, not only the latest: a run that found nothing new on rows an
    -- earlier run changed (run 1 the receptionist, run 2 only a language row added since) names only its own rows
    v_runs := 0; v_lang := false; v_cfg := false; v_restored := 0; v_skipped := 0;
    v_cfg_named := '{}'; v_cfg_done := '{}'; v_lang_named := false; v_lang_done := false;
    for g in
      select a.created_at, a.old_data ->> 'greeting' as old_text, a.new_data ->> 'greeting' as new_text,
             array(select jsonb_array_elements_text(coalesce(a.new_data -> 'config_ids', '[]'))::uuid) as config_ids,
             coalesce(a.new_data -> 'config_updated_at', '{}') as config_at,
             coalesce((a.new_data ->> 'language_updated_at')::timestamptz, a.created_at) as language_at,
             coalesce((a.new_data ->> 'language')::boolean, false) as language
        from public.audit_logs a
       where a.action = 'receptionist.greeting_rebranded' and a.business_id = r.business_id
         and a.created_at > coalesce((select max(u.created_at) from public.audit_logs u
                                       where u.action = 'receptionist.greeting_rebrand_undone' and u.business_id = r.business_id), '-infinity')
         and exists (select 1 from zella_greeting_brand_map m where m.old_text = a.old_data ->> 'greeting' and m.new_text = a.new_data ->> 'greeting')
       order by a.created_at
    loop
      v_runs := v_runs + 1;
      with u as (
        update public.ai_agent_configs c set voice_config = jsonb_set(c.voice_config, '{greeting}', to_jsonb(g.old_text)), updated_at = now()
          from public.ai_agents ag
         where ag.id = c.agent_id and ag.business_id = r.business_id and c.id = any(g.config_ids) and c.voice_config ->> 'greeting' = g.new_text
           -- only while the configuration is still as the migration left it: its updated_at is the one the audit row
           -- recorded (the audit row's own time for a run that recorded none). A setup save since, even of the same text,
           -- wrote updated_at and is the draft's own; it is left and named in a notice
           and c.updated_at = coalesce((g.config_at ->> c.id::text)::timestamptz, g.created_at)
        returning c.id)
      select coalesce(array_agg(id), '{}') into v_ids from u;
      v_cfg_named := v_cfg_named || g.config_ids; v_cfg_done := v_cfg_done || v_ids;
      -- business_languages is keyed by business only, so a row replaced since (zella_config_migration_restore deletes it
      -- and inserts a snapshot copy, or setup writes it again) could hold the new text too. The migration recorded the
      -- row's updated_at as it left it, so only a row still carrying that time is the one it changed (a restored copy of
      -- that row keeps it); any other row is left and named in a notice.
      update public.business_languages set greeting = g.old_text, updated_at = now()
       where g.language and business_id = r.business_id and greeting = g.new_text and updated_at = g.language_at;
      get diagnostics v_n = row_count;
      v_lang_named := v_lang_named or g.language; v_lang_done := v_lang_done or v_n > 0;
    end loop;
    -- each row counted once, by its outcome after every run (a row one run couldn't restore and a later run did is
    -- restored, not skipped; #182 4794949514)
    v_restored := (select count(distinct x) from unnest(v_cfg_done) x) + case when v_lang_done then 1 else 0 end;
    v_skipped := (select count(distinct x) from unnest(v_cfg_named) x where x <> all (v_cfg_done))
                 + case when v_lang_named and not v_lang_done then 1 else 0 end;
    v_cfg := exists (select 1 from public.ai_agent_configs c where c.id = any(v_cfg_named) and c.id <> all (v_cfg_done) and c.voice_config ->> 'greeting' = r.new_text);
    v_lang := v_lang_named and not v_lang_done and exists (select 1 from public.business_languages where business_id = r.business_id and greeting = r.new_text);
    continue when v_runs = 0;   -- its greeting list isn't this file's: not this migration's change
    if v_cfg then
      raise notice 'business %: its receptionist greeting was saved again after the migration; left as it is', r.business_id;
    end if;
    if v_lang then
      raise notice 'business %: its language row holds the new greeting but was written after the migration; left as it is', r.business_id;
    end if;
    -- nothing restored: no undo row (it would read as a restoration and hide the runs from a later rollback); named
    if v_restored = 0 then
      raise notice 'business %: nothing restored (% rows written since); no undo recorded', r.business_id, v_skipped;
      continue;
    end if;
    -- the undo row says what it did: rows restored and rows left because they were written since
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data, created_at)
    values (r.business_id, null, 'receptionist.greeting_rebrand_undone', 'business', r.business_id,
            jsonb_build_object('greeting', r.new_text),
            jsonb_build_object('greeting', r.old_text, 'runs', v_runs, 'restored', v_restored, 'skipped', v_skipped,
                               'source', 'sql/rollback/zella_greeting_brand_rollback.sql'),
            clock_timestamp());
  end loop;
end $$;

commit;
