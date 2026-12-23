-- Exact rollback of sql/zella_permission_matrix.sql: every function goes back to the version before it, from zella_function_archive, the read
-- policy of data_rights_requests to its own, and zella_can_change_settings is dropped. With it a manager can change those settings again, and staff and viewers
-- can call the seven report functions. Refuses, changing nothing: ROLLBACK_DRIFT when a function or a policy is neither that file's
-- version nor the earlier one, or something else uses zella_can_change_settings; ROLLBACK_ARCHIVE when an original is missing or
-- altered. No row is touched. Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';

do $do$
declare f record; p record; d text; v_users text;
begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_can_change_settings(uuid)'))) <> '9d7c49019064ff1dbbcd54cf2e001a66' then   -- absent: null, passes
    raise exception 'ROLLBACK_DRIFT: zella_can_change_settings changed since';
  end if;
  for f in select * from (values
      ('public.zella_business_voice_save(uuid,text)', 'cd7cd28898995846a156fa1c5c31dab9', '61f4864f4d6e4b84dc49bfc3a50bc653'),
      ('public.zella_business_voice_get(uuid)', '63955f816a465e4042f6a3849044bc56', 'f5240e73c63a1e2b46487eb6a8d777a3'),
      ('public.zella_save_agent_config_draft(uuid,jsonb)', 'e6004e4d9c6c4452dde663bc9f3ed4ea', '0d38ef1fff2aa7a0b24083a6fb60b1ad'),
      ('public.zella_validate_agent_config(uuid)', '7652a5f45ff96365650821e06aaedcb5', '6280a8e86e54b569934c9bb1bf8cf404'),
      ('public.zella_publish_agent_config(uuid)', '041b41cd77faa2ba0fe1e1c9b5eb194e', 'b20c1d05c2d91c14419b7585bf83da63'),
      ('public.zella_rollback_agent_config(uuid)', '24d26adae3480ddc2dfc030161b70ba6', '471440307f3f55bf17e18d23e2aca870'),
      ('public.zella_on_call_save(uuid,jsonb)', '1b937bab6faaa570e0e550d0e0f4d987', '07291cf818aa572e8357929d1450c62b'),
      ('public.zella_on_call_delete(uuid,uuid)', '7abbd4848731f076f3e99cf3d7e9116f', '73b58161863996b96fb421f246f48c1f'),
      ('public.zella_on_call_settings_save(uuid,boolean,text)', 'c965dc2eff74b5a9fe77317b9720d1aa', '8d1d281ab135c819c42e4279615bb315'),
      ('public.zella_on_call_list(uuid)', '9a9b5957f2471ded5425b0329f34d09b', 'bf543b736b8464f1bf08af41a0085fea'),
      ('public.zella_save_template(uuid,text,text,text,text,text)', '0f9054e997da68c47588b8a8f90863e2', '11a55f2e1608fd393f32fe679cf54284'),
      ('public.zella_set_automation(uuid,uuid,boolean,jsonb)', '58fb028cdbe6ee462d5138dc3f3f24bd', '86a1655c481950faf0e689c1b1e65e81'),
      ('public.zella_apply_industry_defaults(uuid)', 'f7cd462ecd62fce9b783d9d54b68f587', 'd4441f65dd7096638d208ae426d8bad0'),
      ('public.zella_cross_sell_save(uuid,jsonb)', '67e1b21af52b21a1902ef3933656a512', '522001fc52f3954ebce4e92e3a160c14'),
      ('public.zella_cross_sell_delete(uuid,uuid)', '112dd66608cfbf74825b3ff14dd8090b', '6c7328b89a991fb89386cab394985a0d'),
      ('public.zella_cross_sell_list(uuid)', 'ae3c2d801fdd4407e5597a8b9a4d59de', '3d6750109bb833619f235b66ba3927be'),
      ('public.zella_save_business_hours(uuid,jsonb)', '63f9a7910e57a68f24add0aff2546963', '9034421f61b0d57e8e6954afb3702b69'),
      ('public.zella_add_business_closure(uuid,date,date,text,time without time zone,time without time zone)', '176b27dd818f638265fef6da9cbc1df2', '90a4bd64a7b94bd42db38a8fcb42c718'),
      ('public.zella_delete_business_closure(uuid)', 'e89da8dc57bdc01ec8aa16d974da6dcf', 'b731abb1a3b38b9079acc9acddd2c15f'),
      ('public.zella_business_settings(uuid)', '995cdb73b637ccc2f7e6d18eb780dc66', 'a5a1d456263bf1be50f77396080a7c34'),
      ('public.zella_business_services_save(uuid,jsonb)', '516053570366f05137f64576c20503cf', '91a0c1040f096e0342a13292f03483d6'),
      ('public.zella_business_services_get(uuid)', 'a74a022674683e53a64a52b517013f55', 'fecc54c4df913a73cc13f18cd678c9d3'),
      ('public.zella_resource_needs_save(uuid,jsonb)', '2e591fe22bfa9fb50439f4a63221e8f9', 'f290a7d64dd05a565404ce7f96e1343e'),
      ('public.zella_set_integration(uuid,uuid,text)', '6f5409bce3261a6e1a94c0364de2106c', '5c270f7ad037d367ea087a6640056d3e'),
      ('public.zella_meta_set_flow(uuid,text,boolean)', '78f969a8e887d275db18b97b862d749b', 'adb9b03423331daeee15e753c4f8f4be'),
      ('public.zella_meta_settings(uuid,text,boolean,boolean,text[])', 'f30621683d770104cad5c243d857bdb5', '87447f5bed0daaa9661404e85c152a88'),
      ('public.zella_google_lead_status(uuid)', '0686e39ac85b6a8c367e605b5034f344', '185440a2529dbe22210501ae2e0d5106'),
      ('public.zella_create_website_form(uuid,text,text[])', '31651902e02567bc3d8bf0946a7fe6e4', 'f4849922035d05998787b07c0d36dd8f'),
      ('public.zella_website_form_save(uuid,text,text[],boolean)', '9fecb985177825ea882fae835540bd5a', '7232ae3c2bada7e92d9cbfde81c22db5'),
      ('public.zella_website_forms(uuid)', 'b55c66115d8518ff299120f50ae34982', 'c159492257a9aa5e96c034c341f098e7'),
      ('public.zella_log_data_rights_request(uuid,text,uuid,text,text,text)', '1d3ba3a909dd939401fea758f8878d63', 'aa41db43f4189b539c500dbdff9653c9'),
      ('public.zella_campaign_report(uuid,timestamp with time zone,timestamp with time zone)', '84449311403c5f25e281e7b924a0c976', 'c5fd3a1cf878a3d8bc6524c1cb63edb2'),
      ('public.zella_knowledge_gap_report(uuid,integer)', '48057b24c4ae152d8b37bdc88e125a7d', '488c92222e7172dfe3505d65cfd705f5'),
      ('public.zella_lead_source_report(uuid,timestamp with time zone,timestamp with time zone)', '40cd6ff422f921f3dbf35268694e4930', '778c2888dd674e8c889c8ec522b957e2'),
      ('public.zella_performance_review(uuid,integer)', '09a2c690652f6b526fac4b5a43d882ae', '41573bb3a2ff142c2f0a3022a094923c'),
      ('public.zella_workflow_effectiveness(uuid,integer)', '363f010eb3073ff5c5a47329c5da5869', 'a0c09f40257dd9e21b8cd476cac651a7'),
      ('public.zella_message_summary(uuid,integer)', 'c1042cdad12c1da16921997cc0060292', 'cb62323a26873005828ffb08c7b577f1'),
      ('public.zella_business_metrics(uuid,timestamp with time zone,timestamp with time zone,uuid)', 'c2fb599148802b19c378a9e7549c5092', '5dd60011df4fcd41ab22aa50067e1bb3')
    ) v(sig, base, mine) loop
    if to_regprocedure(f.sig) is null then raise exception 'ROLLBACK_DRIFT: % is missing', f.sig; end if;
    d := md5(pg_get_functiondef(f.sig::regprocedure));
    if d = f.base then continue; end if;
    if d <> f.mine then raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', f.sig, d; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_permission_matrix' and signature = f.sig;
    if d is null or md5(d) <> f.base then raise exception 'ROLLBACK_ARCHIVE: the archived original of % is missing or altered', f.sig; end if;
    execute d;
    if md5(pg_get_functiondef(f.sig::regprocedure)) <> f.base then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', f.sig; end if;
  end loop;
  for p in select * from (values
      ('data_rights_requests', 'data_rights_read', $p$zella_has_role(business_id, ARRAY['owner'::text, 'admin'::text, 'manager'::text])$p$, $p$zella_has_role(business_id, ARRAY['owner'::text, 'admin'::text])$p$)
    ) v(tbl, pol, was, new_text) loop
    d := (select pg_get_expr(x.polqual, x.polrelid) from pg_policy x where x.polrelid = to_regclass('public.' || p.tbl) and x.polname = p.pol and x.polcmd = 'r');
    if d = p.was then continue; end if;
    if d is distinct from p.new_text then raise exception 'ROLLBACK_DRIFT: the policy % on % changed since (%)', p.pol, p.tbl, d; end if;
    execute format('alter policy %I on public.%I using (%s)', p.pol, p.tbl, p.was);
  end loop;
  select string_agg(x.name, ', ') into v_users from (
    select oid::regprocedure::text as name from pg_proc where prosrc like '%zella_can_change_settings%' and proname <> 'zella_can_change_settings'
    union all select tablename || '.' || policyname from pg_policies where coalesce(qual, '') || coalesce(with_check, '') like '%zella_can_change_settings%') x;
  if v_users is not null then raise exception 'ROLLBACK_DRIFT: % use(s) zella_can_change_settings; roll that back first', v_users; end if;
  drop function if exists public.zella_can_change_settings(uuid);
  delete from public.zella_function_archive where migration = 'zella_permission_matrix';
end $do$;
commit;
