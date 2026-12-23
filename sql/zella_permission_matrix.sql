-- Zella Voice: the database enforces the approved role table (ARCHITECTURE §27, TEN-9, UX-3) for managers' settings, integrations,
--   data-rights requests and reports (audit findings R1-2 and R1-3, 23 Dec 2026).
-- WHY: §27 says "the database enforces every cell". These functions checked zella_can_manage (owner, Admin, manager), so a manager
--   could change settings the table gives them to read only, and use integrations it gives them no access to; and seven report
--   functions checked only membership, so staff and viewers could call them. No later owner decision gives a manager more.
-- WHAT CHANGES (owner and Admin only from here on):
--   * AI receptionist settings, voice, call rules, transfer destinations: the voice, the receptionist's versions (save, check,
--     publish, restore), and on call (who urgent after hours calls are put through to). Managers still see all of it.
--   * Templates; automations on, off and their options; the industry's default automations; "You might also need" suggestions.
--   * Opening hours, closed days, services, and which resource a service needs. Managers still see them.
--   * Integrations on, off, remove; Facebook, Instagram and WhatsApp settings; website forms; the Google leads status. Managers don't
--     see website forms or the Google leads key any more, and neither do staff and viewers.
--   * Logging and listing customers' data requests (answering them was owner and Admin already).
--   Owner, Admin and manager only: zella_campaign_report, zella_knowledge_gap_report, zella_lead_source_report,
--     zella_performance_review, zella_workflow_effectiveness, zella_message_summary, zella_business_metrics.
-- UNCHANGED: zella_can_manage itself; what an owner or Admin can do; a Zella Voice admin with ai.configure (voice, services); server
--   code, which had no signed-in person before and has none now. Each function's text differs only in its role check, and the can_edit
--   the screens read says the same as the save.
-- NOT CHANGED, because no row of §27 clearly covers it: tests/permission_matrix/writes.txt lists every function a member can write
--   with, its row, and which are questions for the owner.
-- NEW: zella_can_change_settings(business): an active owner or Admin, zella_can_manage without managers.
-- VERSION GUARD (DB-3): every function and the read policy of data_rights_requests are production's version or this file's; otherwise VERSION_MISMATCH and
--   nothing changes. Originals in zella_function_archive. Read committed, zella_schema_change lock, at most a 2 second wait. Safe to
--   run twice (DB-2). No row is changed; grants stay (create or replace).
-- TESTS: tests/permission_matrix/run.sh (isolated Postgres only). ROLLBACK: sql/rollback/zella_permission_matrix_rollback.sql (exact).
-- DEPLOY: with the owner's approval (NN-4). The web app's part can ship before or after: the server refuses either way.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';

do $$ begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_can_change_settings(uuid)'))) <> '9d7c49019064ff1dbbcd54cf2e001a66' then   -- absent: null, passes
    raise exception 'VERSION_MISMATCH: a different zella_can_change_settings already exists';
  end if;
end $$;

-- An active owner or Admin of this business: who changes its settings (§27). False with no signed-in person.
create or replace function public.zella_can_change_settings(p_business_id uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.business_members m where m.business_id = p_business_id and m.user_id = auth.uid() and m.status = 'active' and m.role in ('owner', 'admin'))
$$;
revoke all on function public.zella_can_change_settings(uuid) from public, anon;
grant execute on function public.zella_can_change_settings(uuid) to authenticated, service_role;

do $do$
declare f record; p record; d text;
begin
  for f in select * from (values
      -- AI receptionist settings, voice, call rules, transfer destinations
      ('public.zella_business_voice_save(uuid,text)', 'cd7cd28898995846a156fa1c5c31dab9', '61f4864f4d6e4b84dc49bfc3a50bc653', 2,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_business_voice_get(uuid)', '63955f816a465e4042f6a3849044bc56', 'f5240e73c63a1e2b46487eb6a8d777a3', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_save_agent_config_draft(uuid,jsonb)', 'e6004e4d9c6c4452dde663bc9f3ed4ea', '0d38ef1fff2aa7a0b24083a6fb60b1ad', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_validate_agent_config(uuid)', '7652a5f45ff96365650821e06aaedcb5', '6280a8e86e54b569934c9bb1bf8cf404', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_publish_agent_config(uuid)', '041b41cd77faa2ba0fe1e1c9b5eb194e', 'b20c1d05c2d91c14419b7585bf83da63', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_rollback_agent_config(uuid)', '24d26adae3480ddc2dfc030161b70ba6', '471440307f3f55bf17e18d23e2aca870', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_on_call_save(uuid,jsonb)', '1b937bab6faaa570e0e550d0e0f4d987', '07291cf818aa572e8357929d1450c62b', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_on_call_delete(uuid,uuid)', '7abbd4848731f076f3e99cf3d7e9116f', '73b58161863996b96fb421f246f48c1f', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_on_call_settings_save(uuid,boolean,text)', 'c965dc2eff74b5a9fe77317b9720d1aa', '8d1d281ab135c819c42e4279615bb315', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_on_call_list(uuid)', '9a9b5957f2471ded5425b0329f34d09b', 'bf543b736b8464f1bf08af41a0085fea', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      -- templates and scripts
      ('public.zella_save_template(uuid,text,text,text,text,text)', '0f9054e997da68c47588b8a8f90863e2', '11a55f2e1608fd393f32fe679cf54284', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      -- automations and outreach settings
      ('public.zella_set_automation(uuid,uuid,boolean,jsonb)', '58fb028cdbe6ee462d5138dc3f3f24bd', '86a1655c481950faf0e689c1b1e65e81', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_apply_industry_defaults(uuid)', 'f7cd462ecd62fce9b783d9d54b68f587', 'd4441f65dd7096638d208ae426d8bad0', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_cross_sell_save(uuid,jsonb)', '67e1b21af52b21a1902ef3933656a512', '522001fc52f3954ebce4e92e3a160c14', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_cross_sell_delete(uuid,uuid)', '112dd66608cfbf74825b3ff14dd8090b', '6c7328b89a991fb89386cab394985a0d', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_cross_sell_list(uuid)', 'ae3c2d801fdd4407e5597a8b9a4d59de', '3d6750109bb833619f235b66ba3927be', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      -- hours, services, booking rules, locations
      ('public.zella_save_business_hours(uuid,jsonb)', '63f9a7910e57a68f24add0aff2546963', '9034421f61b0d57e8e6954afb3702b69', 1,
        'array[''owner'', ''admin'', ''manager'']', 'array[''owner'', ''admin'']'),
      ('public.zella_add_business_closure(uuid,date,date,text,time without time zone,time without time zone)', '176b27dd818f638265fef6da9cbc1df2', '90a4bd64a7b94bd42db38a8fcb42c718', 1,
        'array[''owner'', ''admin'', ''manager'']', 'array[''owner'', ''admin'']'),
      ('public.zella_delete_business_closure(uuid)', 'e89da8dc57bdc01ec8aa16d974da6dcf', 'b731abb1a3b38b9079acc9acddd2c15f', 1,
        'array[''owner'', ''admin'', ''manager'']', 'array[''owner'', ''admin'']'),
      ('public.zella_business_settings(uuid)', '995cdb73b637ccc2f7e6d18eb780dc66', 'a5a1d456263bf1be50f77396080a7c34', 1,
        '''can_edit_hours'', v_role in (''owner'', ''admin'', ''manager'')', '''can_edit_hours'', v_role in (''owner'', ''admin'')'),
      ('public.zella_business_services_save(uuid,jsonb)', '516053570366f05137f64576c20503cf', '91a0c1040f096e0342a13292f03483d6', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_business_services_get(uuid)', 'a74a022674683e53a64a52b517013f55', 'fecc54c4df913a73cc13f18cd678c9d3', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_resource_needs_save(uuid,jsonb)', '2e591fe22bfa9fb50439f4a63221e8f9', 'f290a7d64dd05a565404ce7f96e1343e', 1,
        'not public.zella_schedule_can_manage(p_business_id)', 'not (public.zella_schedule_can_manage(p_business_id) and public.zella_can_change_settings(p_business_id))'),
      -- lead sources, integrations
      ('public.zella_set_integration(uuid,uuid,text)', '6f5409bce3261a6e1a94c0364de2106c', '5c270f7ad037d367ea087a6640056d3e', 1,
        'public.zella_can_manage(', 'public.zella_can_change_settings('),
      ('public.zella_meta_set_flow(uuid,text,boolean)', '78f969a8e887d275db18b97b862d749b', 'adb9b03423331daeee15e753c4f8f4be', 1,
        'array[''owner'',''admin'',''manager'']', 'array[''owner'',''admin'']'),
      ('public.zella_meta_settings(uuid,text,boolean,boolean,text[])', 'f30621683d770104cad5c243d857bdb5', '87447f5bed0daaa9661404e85c152a88', 1,
        'array[''owner'',''admin'',''manager'']', 'array[''owner'',''admin'']'),
      ('public.zella_google_lead_status(uuid)', '0686e39ac85b6a8c367e605b5034f344', '185440a2529dbe22210501ae2e0d5106', 1,
        'array[''owner'', ''admin'', ''manager'']', 'array[''owner'', ''admin'']'),
      ('public.zella_create_website_form(uuid,text,text[])', '31651902e02567bc3d8bf0946a7fe6e4', 'f4849922035d05998787b07c0d36dd8f', 1,
        'm.role in (''owner'',''admin'',''manager'')', 'm.role in (''owner'',''admin'')'),
      ('public.zella_website_form_save(uuid,text,text[],boolean)', '9fecb985177825ea882fae835540bd5a', '7232ae3c2bada7e92d9cbfde81c22db5', 1,
        'array[''owner'', ''admin'', ''manager'']', 'array[''owner'', ''admin'']'),
      ('public.zella_website_forms(uuid)', 'b55c66115d8518ff299120f50ae34982', 'c159492257a9aa5e96c034c341f098e7', 1,
        'public.zella_is_member(p_business_id)', 'public.zella_can_change_settings(p_business_id)'),
      -- security log, data-rights requests
      ('public.zella_log_data_rights_request(uuid,text,uuid,text,text,text)', '1d3ba3a909dd939401fea758f8878d63', 'aa41db43f4189b539c500dbdff9653c9', 1,
        'array[''owner'', ''admin'', ''manager'']', 'array[''owner'', ''admin'']'),
      -- reports
      ('public.zella_campaign_report(uuid,timestamp with time zone,timestamp with time zone)', '84449311403c5f25e281e7b924a0c976', 'c5fd3a1cf878a3d8bc6524c1cb63edb2', 1,
        'public.zella_is_member(p_business_id)', 'public.zella_can_manage(p_business_id)'),
      ('public.zella_knowledge_gap_report(uuid,integer)', '48057b24c4ae152d8b37bdc88e125a7d', '488c92222e7172dfe3505d65cfd705f5', 1,
        'public.zella_is_member(p_business_id)', 'public.zella_can_manage(p_business_id)'),
      ('public.zella_lead_source_report(uuid,timestamp with time zone,timestamp with time zone)', '40cd6ff422f921f3dbf35268694e4930', '778c2888dd674e8c889c8ec522b957e2', 1,
        'public.zella_is_member(p_business_id)', 'public.zella_can_manage(p_business_id)'),
      ('public.zella_performance_review(uuid,integer)', '09a2c690652f6b526fac4b5a43d882ae', '41573bb3a2ff142c2f0a3022a094923c', 1,
        'public.zella_is_member(p_business_id)', 'public.zella_can_manage(p_business_id)'),
      ('public.zella_workflow_effectiveness(uuid,integer)', '363f010eb3073ff5c5a47329c5da5869', 'a0c09f40257dd9e21b8cd476cac651a7', 1,
        'public.zella_is_member(p_business_id)', 'public.zella_can_manage(p_business_id)'),
      ('public.zella_message_summary(uuid,integer)', 'c1042cdad12c1da16921997cc0060292', 'cb62323a26873005828ffb08c7b577f1', 1,
        'public.zella_is_member(p_business_id)', 'public.zella_can_manage(p_business_id)'),
      ('public.zella_business_metrics(uuid,timestamp with time zone,timestamp with time zone,uuid)', 'c2fb599148802b19c378a9e7549c5092', '5dd60011df4fcd41ab22aa50067e1bb3', 1,
        'public.zella_is_member(p_business_id)', 'public.zella_can_manage(p_business_id)')
    ) v(sig, base, mine, n, was, new_text) loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    d := pg_get_functiondef(f.sig::regprocedure);
    if md5(d) = f.mine then
      if not exists (select 1 from public.zella_function_archive z where z.migration = 'zella_permission_matrix' and z.signature = f.sig and md5(z.definition) = f.base) then
        raise exception 'VERSION_MISMATCH: the archived original of % is missing or different', f.sig;
      end if;
      continue;
    end if;
    if md5(d) <> f.base then raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', f.sig, md5(d); end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_permission_matrix', f.sig, d, md5(d))
    on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
    if (length(d) - length(replace(d, f.was, ''))) / length(f.was) <> f.n then raise exception 'VERSION_MISMATCH: the role check of % was not found % time(s)', f.sig, f.n; end if;
    execute replace(d, f.was, f.new_text);
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.mine then raise exception 'VERSION_MISMATCH: % came out different', f.sig; end if;
  end loop;

  -- the requests are read from the table: who sees them follows the function
  for p in select * from (values
      ('data_rights_requests', 'data_rights_read', $p$zella_has_role(business_id, ARRAY['owner'::text, 'admin'::text, 'manager'::text])$p$, $p$zella_has_role(business_id, ARRAY['owner'::text, 'admin'::text])$p$)
    ) v(tbl, pol, was, new_text) loop
    d := (select pg_get_expr(x.polqual, x.polrelid) from pg_policy x where x.polrelid = to_regclass('public.' || p.tbl) and x.polname = p.pol and x.polcmd = 'r');
    if d = p.new_text then continue; end if;
    if d is distinct from p.was then raise exception 'VERSION_MISMATCH: the policy % on % is not a version this file was written for (%)', p.pol, p.tbl, d; end if;
    execute format('alter policy %I on public.%I using (%s)', p.pol, p.tbl, p.new_text);
  end loop;
end $do$;
commit;
