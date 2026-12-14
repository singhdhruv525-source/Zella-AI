-- Zella Voice: each business's own AI model for its receptionist, chosen from the admin dashboard (owner, 14 Dec 2026,
-- D-295: "every business should have their own AI model, we can select that from our admin dashboard"; AI-10, AI-15,
-- AI-19, DEC-1, NN-3).
--   1. business_ai_models: at most one row per business (business_id not null, TEN-1): the chosen model, why, who, when.
--      Row security on, no policies, no grants: only the functions below read or write it.
--   2. zella_business_model_effective(business) (server only): the business's own model while it is still on the
--      allowed list for voice_llm_model (ai_model_choices) and its latest recorded evaluation passed; otherwise the
--      platform's voice_llm_model. A model taken off the list or failing a later evaluation stops being used at the
--      next call, with no other step.
--   3. zella_business_model_get(business) (signed in Zella Voice admins with businesses.view, two step sign in through
--      zella_admin_can): the provider (voice_llm_provider), the platform default, the business's choice and whether it is in use, and the allowed list
--      with each model's latest evaluation; can_edit for the owner and the partner.
--   4. zella_business_model_save(business, model or null, reason) (the owner or the partner only, like every other AI
--      model change, zella_ai_model_gate): a model on the allowed list with a passing latest evaluation, or null for
--      the platform default; a reason; UNCHANGED when it is the same; audited (business.ai_model_set).
--   5. zella_assistant_config (one line): the receptionist's model is the business's effective model (2), so the next
--      call uses it (AI-10). Accepted at production's version or at sql/zella_recording_per_plan.sql's (both change
--      other lines of the same function).
-- Safe to run twice. Read committed, under the zella_schema_change lock. Needs the owner's approval (NN-4). Nothing is
-- chosen by this file: every business keeps the platform model until an owner chooses. Verify:
-- tests/business_ai_model/run.sh. Rollback: sql/rollback/zella_business_ai_model_rollback.sql (refuses while a
-- business has its own model: set it back to the default first, DB-4).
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
declare f record;
begin
  if to_regclass('public.ai_model_choices') is null or to_regclass('public.ai_model_eval_runs') is null or to_regclass('public.zella_function_archive') is null
     or to_regprocedure('public.zella_admin_can(text)') is null or to_regprocedure('public.zella_platform_is_approver(uuid)') is null
     or to_regprocedure('public.zella_admin_reason(text)') is null or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_setting(text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values
      ('public.zella_business_model_effective(uuid)', '93d2860f08c5edacaef2f6c7b7a2c5b1'),
      ('public.zella_business_model_get(uuid)', '37f71efe4be377828f00b6c8aad09965'),
      ('public.zella_business_model_save(uuid,text,text)', '92c8120a899fa64f4060705d2ffa7999')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
  -- production's version, sql/zella_recording_per_plan.sql's, or either one after this file
  if to_regprocedure('public.zella_assistant_config(uuid)') is null
     or md5(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure)) not in
        ('36ba71051bc6382c08e782d0a9754e20', '8855b416528f1a50618d982fb5ac77cf', 'c7a61f718834af4aa822f26e294d1f14', '6d603e06934a166a52d2d3be94b254ea') then
    raise exception 'VERSION_MISMATCH: zella_assistant_config is not a version this file was written against';
  end if;
end $$;

create table if not exists public.business_ai_models (
  business_id uuid primary key references public.businesses(id) on delete cascade,
  model text not null check (model ~ '^[A-Za-z0-9][A-Za-z0-9.:_/-]{1,79}$'),
  reason text not null check (length(reason) between 3 and 300),
  set_by uuid,
  set_at timestamptz not null default now()
);
comment on table public.business_ai_models is 'Each business''s own receptionist AI model, chosen by a Zella Voice owner (sql/zella_business_ai_model.sql): server only';
alter table public.business_ai_models enable row level security;
revoke all on table public.business_ai_models from public, anon, authenticated;
-- like ai_model_choices: the server key reads only; a choice is written only by zella_business_model_save (owner checked, audited)
revoke insert, update, delete, truncate, references, trigger on table public.business_ai_models from service_role;
grant select on table public.business_ai_models to service_role;

CREATE OR REPLACE FUNCTION public.zella_business_model_effective(p_business uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  -- the business's own model while it is on the allowed list and its latest evaluation passed, else the platform's
  select coalesce(
    (select m.model from public.business_ai_models m
      where m.business_id = p_business
        and exists (select 1 from public.ai_model_choices c where c.setting_key = 'voice_llm_model' and c.value = m.model)
        and coalesce((select e.passed from public.ai_model_eval_runs e where e.setting_key = 'voice_llm_model' and e.value = m.model
                       order by e.seq desc limit 1), false)),
    nullif(trim(public.zella_setting('voice_llm_model', 'null'::jsonb) #>> '{}'), ''));
$function$;

CREATE OR REPLACE FUNCTION public.zella_business_model_get(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare m public.business_ai_models; v_default text; v_effective text;
begin
  if auth.uid() is null or not coalesce(public.zella_admin_can('businesses.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'BUSINESS_NOT_FOUND'; end if;
  select * into m from public.business_ai_models where business_id = p_business_id;
  v_default := nullif(trim(public.zella_setting('voice_llm_model', 'null'::jsonb) #>> '{}'), '');
  v_effective := public.zella_business_model_effective(p_business_id);
  return jsonb_build_object(
    'provider', coalesce(nullif(trim(public.zella_setting('voice_llm_provider', '"anthropic"'::jsonb) #>> '{}'), ''), 'anthropic'),
    'default', v_default, 'chosen', m.model, 'effective', v_effective,
    'chosen_in_use', m.model is not null and m.model is not distinct from v_effective
                     and exists (select 1 from public.ai_model_choices c where c.setting_key = 'voice_llm_model' and c.value = m.model)
                     and coalesce((select e.passed from public.ai_model_eval_runs e where e.setting_key = 'voice_llm_model' and e.value = m.model order by e.seq desc limit 1), false),
    'reason', m.reason, 'updated_at', m.set_at,
    'can_edit', coalesce(public.zella_platform_is_approver(auth.uid()), false),
    'choices', coalesce((select jsonb_agg(jsonb_build_object('value', c.value, 'is_default', c.value is not distinct from v_default,
        'eval_state', coalesce((select case when e.passed then 'passed' else 'failed' end from public.ai_model_eval_runs e
                                 where e.setting_key = c.setting_key and e.value = c.value order by e.seq desc limit 1), 'none'),
        'eval_at', (select max(e.recorded_at) from public.ai_model_eval_runs e where e.setting_key = c.setting_key and e.value = c.value))
      order by c.added_at, c.value) from public.ai_model_choices c where c.setting_key = 'voice_llm_model'), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.zella_business_model_save(p_business_id uuid, p_model text, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_actor uuid := auth.uid(); v_model text := nullif(btrim(coalesce(p_model, '')), ''); v_reason text; v_before text;
begin
  if v_actor is null or not coalesce(public.zella_admin_can('businesses.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  -- like every AI model change (zella_ai_model_gate): only the owner or the partner
  if not coalesce(public.zella_platform_is_approver(v_actor), false) then raise exception 'OWNER_REQUIRED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'BUSINESS_NOT_FOUND'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_business_ai_model:' || p_business_id::text, 0));
  select model into v_before from public.business_ai_models where business_id = p_business_id for update;
  if v_model is not distinct from v_before then raise exception 'UNCHANGED'; end if;
  if v_model is null then
    delete from public.business_ai_models where business_id = p_business_id;
  else
    if not exists (select 1 from public.ai_model_choices where setting_key = 'voice_llm_model' and value = v_model) then raise exception 'NOT_IN_ALLOWED_LIST'; end if;
    if not coalesce((select e.passed from public.ai_model_eval_runs e where e.setting_key = 'voice_llm_model' and e.value = v_model
                      order by e.seq desc limit 1), false) then raise exception 'NEEDS_PASSING_EVAL'; end if;
    insert into public.business_ai_models (business_id, model, reason, set_by, set_at) values (p_business_id, v_model, v_reason, v_actor, now())
    on conflict (business_id) do update set model = excluded.model, reason = excluded.reason, set_by = excluded.set_by, set_at = excluded.set_at;
  end if;
  perform public.zella_actor_audit(v_actor, 'business.ai_model_set', 'business', p_business_id, p_business_id,
    jsonb_build_object('model', v_before), jsonb_build_object('model', v_model, 'reason', v_reason));
  return jsonb_build_object('business_id', p_business_id, 'chosen', v_model, 'effective', public.zella_business_model_effective(p_business_id));
end $function$;

revoke all on function public.zella_business_model_effective(uuid) from public, anon, authenticated;
revoke all on function public.zella_business_model_get(uuid) from public, anon;
revoke all on function public.zella_business_model_save(uuid, text, text) from public, anon;
grant execute on function public.zella_business_model_effective(uuid) to service_role;
grant execute on function public.zella_business_model_get(uuid) to authenticated, service_role;
grant execute on function public.zella_business_model_save(uuid, text, text) to authenticated, service_role;

-- 5. the next call uses the business's model (archived first)
do $$
declare d text;
  v_old constant text := $o$  v_model text := nullif(trim(public.zella_setting('voice_llm_model', 'null'::jsonb) #>> '{}'), '');$o$;
  v_new constant text := $n$  v_model text := public.zella_business_model_effective(p_business_id);   /* zella_business_ai_model: the business's own approved model, else the platform's */$n$;
begin
  d := pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure);
  if position(v_old in d) > 0 then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_business_ai_model', 'public.zella_assistant_config(uuid)', d, md5(d))
    on conflict (migration, signature) do update set definition = excluded.definition, definition_md5 = excluded.definition_md5, saved_at = now();
    execute replace(d, v_old, v_new);
  elsif position(v_new in d) = 0 then
    raise exception 'VERSION_MISMATCH: zella_assistant_config does not hold the line this file replaces';
  end if;
end $$;

do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_business_model_effective(uuid)', '93d2860f08c5edacaef2f6c7b7a2c5b1'), ('public.zella_business_model_get(uuid)', '37f71efe4be377828f00b6c8aad09965'),
      ('public.zella_business_model_save(uuid,text,text)', '92c8120a899fa64f4060705d2ffa7999')) v(sig, want) loop
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not this file''s version after applying it', f.sig;
    end if;
  end loop;
  if md5(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure)) not in ('c7a61f718834af4aa822f26e294d1f14', '6d603e06934a166a52d2d3be94b254ea') then
    raise exception 'VERSION_MISMATCH: zella_assistant_config is not this file''s version after applying it';
  end if;
end $$;
commit;
