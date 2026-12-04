-- Enforce the business's Brain tool policy on the legacy call_rules actions before any writes.
-- Requires the zella_ai_voice version from zella_review_sql_fixes in the live manifest.
-- Existing grants and the rules action are unchanged. Verify with tests/voice_tool_policy/run.sh.
-- Rollback: sql/rollback/zella_voice_tool_policy_rollback.sql.
begin;
do $$
declare
  v_def text := pg_get_functiondef('public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure);
  v_anchor constant text := $anchor$  if v_call.id is null and nullif(p_provider_call_id, '') is not null then$anchor$;
  v_guarded constant text := $guard$  -- Legacy call_rules actions share the Brain's business tool policy.
  if p_action in ('message', 'emergency', 'transfer') and (
    select jsonb_typeof(c.business_context -> 'disabled_tools') = 'array'
       and (c.business_context -> 'disabled_tools') ? (case p_action
         when 'message' then 'take_message'
         when 'emergency' then 'report_emergency'
         when 'transfer' then 'transfer_to_human' end)
      from public.ai_agents a join public.ai_agent_configs c on c.agent_id = a.id
     where a.business_id = v_biz and a.is_default limit 1
  ) then
    return jsonb_build_object('ok', false, 'status', 'not_available',
      'say', 'This business does not offer that service. Say it is not available and do not promise any action.');
  end if;

$guard$ || v_anchor;
begin
  if md5(v_def) = '9cb57378ac8e0245f348982bcf519fa8' then return; end if;
  if md5(v_def) is distinct from '923639e65151324cdeb431e26367fea1' then
    raise exception 'VERSION_MISMATCH: zella_ai_voice definition has changed';
  end if;
  v_def := replace(v_def, v_anchor, v_guarded);
  if md5(v_def) is distinct from '9cb57378ac8e0245f348982bcf519fa8' then
    raise exception 'VERSION_MISMATCH: unexpected zella_ai_voice result';
  end if;
  execute v_def;
end $$;
commit;
