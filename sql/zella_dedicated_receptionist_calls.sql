-- Zella Voice: a dedicated receptionist for every business, step 2c part 3: calls use the business's own saved
-- assistant (owner decision D-276, 9 Dec 2026; spec docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md
-- §3.3, §5.1, §5.2; NN-6, AI-10, REQ-VOX-ISO-02, SEC-21). Needs sql/zella_assistant_sync_queue.sql.
--   zella_assistant_parts(business)   server only: { stable, variables, ready_to_send, problems }. stable is today's
--       assistant (zella_assistant_config, unchanged) with the per-call parts of its prompt taken out: the upcoming
--       closures (a window that moves with the date), the TODAY section (the business's own date and time,
--       sql/zella_ai_dates.sql; read from the prompt itself) and the live notices (they end by the clock) become the
--       Liquid placeholders {{ zella_closures }}, {{ zella_today }} and {{ zella_notices }}, exactly where that text
--       was (rebuilt on production's prompt of 20 Dec 2026, which gained TODAY on 15 Dec), so the prompt Vapi
--       renders with variables is today's prompt to the character. Every other piece of the prompt sits inside
--       {% raw %} ... {% endraw %} (any endraw inside is removed), so business-written text such as
--       {{ customer.number }} is never rendered by Vapi; the saved greeting has its "{{" and "{%" split. When the prompt
--       can't be split exactly (its text changed shape), ready_to_send is false: no saved assistant is made or used.
--   zella_assistant_desired(business) (replaces part 2's, md5 guarded, archived): the hash is md5 of the stable
--       assistant, so the same settings give the same hash on every date (no daily update), and a real settings change
--       still changes it.
--   zella_assistant_saved_answer(business, provider call id)   server only: the saved answer, or null. Only when
--       dedicated_receptionist_live is on, the business is in scope, its row is active and in_sync, and its synced hash
--       is the hash of the current settings; then it records served with delivery_mode 'saved', the synced hash and the
--       row, and answers { ok, outcome 'served', version_id, config_hash, assistant_id, variables }. A row whose hash no
--       longer matches is marked dirty at once (catch-up without waiting for the sweep).
--   zella_assistant_for_call (production's 86d2f66d, exact text replacement, archived): after every gate, in the
--       ready_to_send branch, it asks zella_assistant_saved_answer first; otherwise today's per-call answer, unchanged,
--       recorded with delivery_mode 'built'. Every gate before it is untouched; not_ready and unknown numbers unchanged.
--   assistant_deliveries gains delivery_mode (saved, built; null for older rows; check NOT VALID, so no scan) and
--   assistant_row (expand only). The outcome stays served, so calls at the same time, the delivery summaries and
--   zella_assistant_delivery_status are unchanged.
-- While dedicated_receptionist_live is off every call gets exactly today's answer. Read committed only, under the
-- zella_schema_change lock; 2 second lock wait (assistant_deliveries is written on every call). Version guard: the new
-- functions absent or exactly this file's; zella_assistant_desired part 2's or this file's; zella_assistant_for_call
-- production's (86d2f66d, with sql/zella_payment_stop_calls.sql applied; rebuilt on it 14 Dec 2026, the same two text
-- changes) or this file's, otherwise VERSION_MISMATCH. Safe to run twice. Needs the owner's approval (NN-4).
-- Verify: tests/dedicated_receptionist_calls/run.sh. Rollback: sql/rollback/zella_dedicated_receptionist_calls_rollback.sql.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';

do $$
declare f record; d text;
begin
  for f in select * from (values
      ('public.zella_assistant_parts(uuid)', 'a97ce8901fc806923bb79e5a3751ae5a'),
      ('public.zella_assistant_raw(text)', 'd7ac0c20b98ac6e092a68e392b779361'),
      ('public.zella_assistant_saved_answer(uuid,text)', 'a06d55f71cfccf769efbe37adcc1127f')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % already exists and is not this file''s version', f.sig;
    end if;
  end loop;
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_assistant_sync_claim(integer)') is null
     or to_regprocedure('public.zella_brain_prompt_base(uuid)') is null or to_regprocedure('public.zella_brain_context(uuid)') is null
     or to_regclass('public.live_notices') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_assistant_sync_queue.sql first (or the prompt builders are missing)';
  end if;
  for f in select * from (values
      ('public.zella_assistant_desired(uuid)', '85bf30f415748d011f2934dbcb5c3a49', '23980fb8a6b6d84399ef06cb1d43f940'),
      ('public.zella_assistant_for_call(text,text,text)', '86d2f66d46f0626718765e594c87ff5c', 'e4ca56fd5136e16e2b1aebdf871e69e6')) v(sig, base, mine) loop
    if to_regprocedure(f.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', f.sig; end if;
    d := pg_get_functiondef(f.sig::regprocedure);
    if md5(d) = f.base then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_dedicated_receptionist_calls', f.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> f.mine then
      raise exception 'VERSION_MISMATCH: % is neither the version this file builds on (%) nor this file''s', f.sig, f.base;
    end if;
  end loop;
end $$;

alter table public.assistant_deliveries add column if not exists delivery_mode text;
alter table public.assistant_deliveries add column if not exists assistant_row uuid;
comment on column public.assistant_deliveries.delivery_mode is 'saved (the business''s own saved Vapi assistant) or built (assembled for this call); null before sql/zella_dedicated_receptionist_calls.sql';
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.assistant_deliveries'::regclass and conname = 'assistant_deliveries_delivery_mode_check') then
    -- NOT VALID: no scan of the call history under the lock; every new row is checked
    alter table public.assistant_deliveries add constraint assistant_deliveries_delivery_mode_check
      check (delivery_mode is null or delivery_mode in ('saved', 'built')) not valid;
  end if;
end $$;

CREATE OR REPLACE FUNCTION public.zella_assistant_raw(p_text text)
 RETURNS text
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO ''
AS $function$
declare t text := coalesce(p_text, ''); n text;
begin
  if t = '' then return ''; end if;
  -- remove every endraw (also one formed by a removal), so nothing inside can close the block early
  loop
    n := regexp_replace(t, '\{%-?\s*endraw\s*-?%\}', '', 'gi');
    exit when n = t;
    t := n;
  end loop;
  return '{% raw %}' || t || '{% endraw %}';
end $function$;
revoke all on function public.zella_assistant_raw(text) from public, anon, authenticated;
grant execute on function public.zella_assistant_raw(text) to service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_parts(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  ZELLA_MARKER constant text := E'\nThe business can answer questions about: ';
  c jsonb := public.zella_assistant_config(p_business_id);
  a jsonb := c -> 'assistant';
  p text := c #>> '{assistant,model,messages,0,content}';
  v_base text := public.zella_brain_prompt_base(p_business_id);
  v_ctx jsonb := public.zella_brain_context(p_business_id);
  -- zella_brain_prompt's TODAY section (sql/zella_ai_dates.sql): its first words and its fixed last line; the line between
  -- them (the business's own date and time) is read from the prompt itself, never built again, so a minute that turns
  -- between the two reads can't make the split fail
  ZELLA_TODAY_HEAD constant text := E'\nTODAY\n- It is ';
  ZELLA_TODAY_END constant text := E'- "Today", "tomorrow" and days of the week mean this business''s days. Give check_availability dates as YYYY-MM-DD for those days, and give start exactly as check_availability returned it (for a large party, as its instruction says).\n';
  v_clo text := ''; v_not text := ''; v_today text; v_after text; j int; n text; v_head text; v_tail text; v_rest text; i int; v_prompt text; v_problems jsonb := coalesce(c -> 'problems', '[]'::jsonb);
begin
  if a is null or p is null or v_base is null then
    return jsonb_build_object('stable', null, 'variables', '{}'::jsonb, 'ready_to_send', false, 'problems', v_problems);
  end if;
  -- two of the per-call texts, built exactly as zella_brain_prompt_base and zella_brain_prompt build them
  if jsonb_array_length(coalesce(v_ctx -> 'closures', '[]'::jsonb)) > 0 then
    v_clo := E'\nUpcoming closures: ' || (select string_agg((x ->> 'label') || ' (' || (x ->> 'from') || ' to ' || (x ->> 'to') || ')', ', ')
                                            from jsonb_array_elements(v_ctx -> 'closures') x) || E'\n';
  end if;
  select string_agg('- ' || message, E'\n' order by created_at) into n
    from public.live_notices where business_id = p_business_id and cleared_at is null and ends_at > now();
  if n is not null then
    v_not := E'\nRIGHT NOW (this overrides anything above about availability; tell callers when it matters)\n' || n
             || E'\nDo not offer or confirm a booking or table that conflicts with this. Offer another day, a callback, or take a message.\n';
  end if;
  -- the prompt is the base, then TODAY (the business's date and time), then the notices, then the rest (the payment
  -- rule, the language notes); the closures sit right before the last "The business can answer questions about" line
  -- of the base
  v_after := substr(p, length(v_base) + 1);
  j := position(ZELLA_TODAY_END in v_after);
  if j > 0 then v_today := left(v_after, j - 1 + length(ZELLA_TODAY_END)); end if;
  i := length(v_base) - position(reverse(ZELLA_MARKER) in reverse(v_base)) - length(ZELLA_MARKER) + 2;
  if left(p, length(v_base)) is distinct from v_base or v_today is null or left(v_today, length(ZELLA_TODAY_HEAD)) is distinct from ZELLA_TODAY_HEAD
     or position(E'\n' in substr(v_today, length(ZELLA_TODAY_HEAD) + 1, length(v_today) - length(ZELLA_TODAY_HEAD) - length(ZELLA_TODAY_END) - 1)) > 0
     or right(left(v_today, length(v_today) - length(ZELLA_TODAY_END)), 2) is distinct from E'.\n'
     or substr(v_after, length(v_today) + 1, length(v_not)) is distinct from v_not
     or position(ZELLA_MARKER in v_base) = 0 or right(left(v_base, i - 1), length(v_clo)) is distinct from v_clo then
    return jsonb_build_object('stable', null, 'variables', '{}'::jsonb, 'ready_to_send', false,
      'problems', v_problems || '["the receptionist prompt could not be split into its saved and per-call parts"]'::jsonb);
  end if;
  v_head := left(v_base, i - 1 - length(v_clo));
  v_tail := substr(v_base, i);
  v_rest := substr(v_after, length(v_today) + length(v_not) + 1);
  v_prompt := public.zella_assistant_raw(v_head) || '{{ zella_closures }}' || public.zella_assistant_raw(v_tail)
              || '{{ zella_today }}' || '{{ zella_notices }}' || public.zella_assistant_raw(v_rest);
  a := jsonb_set(a, '{model,messages,0,content}', to_jsonb(v_prompt));
  if a ? 'firstMessage' then
    a := jsonb_set(a, '{firstMessage}', to_jsonb(replace(replace(a ->> 'firstMessage', '{{', '{ {'), '{%', '{ %')));
  end if;
  return jsonb_build_object('stable', a, 'variables', jsonb_build_object('zella_closures', v_clo, 'zella_today', v_today, 'zella_notices', v_not),
    'ready_to_send', coalesce((c ->> 'ready_to_send')::boolean, false), 'problems', v_problems);
end $function$;
revoke all on function public.zella_assistant_parts(uuid) from public, anon, authenticated;
grant execute on function public.zella_assistant_parts(uuid) to service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_desired(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare pr jsonb := public.zella_assistant_parts(p_business_id);   /* zella_dedicated_receptionist_calls: nothing that changes by date */
begin
  return jsonb_build_object('ready', coalesce((pr ->> 'ready_to_send')::boolean, false), 'hash', md5((pr -> 'stable')::text),
    'assistant', pr -> 'stable',
    'version_id', (select v.id from public.agent_config_versions v where v.business_id = p_business_id and v.status = 'published'
                    order by v.published_at desc nulls last, v.version desc limit 1));
end $function$;
revoke all on function public.zella_assistant_desired(uuid) from public, anon, authenticated;
grant execute on function public.zella_assistant_desired(uuid) to service_role;

CREATE OR REPLACE FUNCTION public.zella_assistant_saved_answer(p_business_id uuid, p_provider_call_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.business_assistants; pr jsonb;
begin
  if not public.zella_dedicated_receptionist_live() or not public.zella_assistant_in_scope(p_business_id) then return null; end if;
  select * into r from public.business_assistants a where a.business_id = p_business_id;
  if not found or r.lifecycle <> 'active' or r.vapi_assistant_id is null then return null; end if;
  pr := public.zella_assistant_parts(p_business_id);
  if not coalesce((pr ->> 'ready_to_send')::boolean, false) then return null; end if;
  if r.synced_hash is distinct from md5((pr -> 'stable')::text) then
    -- the settings moved on: this call gets them built, and the saved copy catches up now
    perform public.zella_assistant_mark_dirty(p_business_id, 'call');
    return null;
  end if;
  if r.sync <> 'in_sync' then return null; end if;
  update public.agent_config_versions set sync_status = 'live', sync_error = null
   where id = r.synced_version_id and (sync_status <> 'live' or sync_error is not null);
  insert into public.assistant_deliveries (business_id, version_id, provider_call_id, outcome, config_hash, delivery_mode, assistant_row)
  values (p_business_id, r.synced_version_id, left(p_provider_call_id, 120), 'served', r.synced_hash, 'saved', r.id);
  return jsonb_build_object('ok', true, 'outcome', 'served', 'version_id', r.synced_version_id, 'config_hash', r.synced_hash,
    'assistant_id', r.vapi_assistant_id, 'variables', pr -> 'variables');
end $function$;
revoke all on function public.zella_assistant_saved_answer(uuid, text) from public, anon, authenticated;
grant execute on function public.zella_assistant_saved_answer(uuid, text) to service_role;

-- zella_assistant_for_call: two exact text changes on production's version (86d2f66d); each old text must be there
-- exactly once and the result must be this file's version, otherwise nothing changes
do $$
declare d text; n text;
  sig constant text := 'public.zella_assistant_for_call(text,text,text)';
  old1 constant text := $o$  v_cfg jsonb; v_version uuid; v_gate jsonb; v_cap integer; v_live integer;$o$;
  new1 constant text := $n$  v_cfg jsonb; v_version uuid; v_gate jsonb; v_cap integer; v_live integer; v_saved jsonb;$n$;
  old2 constant text := $o$  if coalesce((v_cfg ->> 'ready_to_send')::boolean, false) then
    update agent_config_versions set sync_status = 'live', sync_error = null where id = v_version and (sync_status <> 'live' or sync_error is not null);
    insert into assistant_deliveries (business_id, version_id, provider_call_id, outcome, config_hash)   /* zella_delivery_evidence */
    values (v_biz, v_version, left(p_provider_call_id, 120), 'served', md5((v_cfg -> 'assistant')::text));$o$;
  new2 constant text := $n$  if coalesce((v_cfg ->> 'ready_to_send')::boolean, false) then
    /* zella_dedicated_receptionist_calls: the business's own saved assistant, only while it holds exactly these settings (D-276) */
    v_saved := public.zella_assistant_saved_answer(v_biz, p_provider_call_id);
    if v_saved is not null then return v_saved; end if;
    update agent_config_versions set sync_status = 'live', sync_error = null where id = v_version and (sync_status <> 'live' or sync_error is not null);
    insert into assistant_deliveries (business_id, version_id, provider_call_id, outcome, config_hash, delivery_mode)   /* zella_delivery_evidence */
    values (v_biz, v_version, left(p_provider_call_id, 120), 'served', md5((v_cfg -> 'assistant')::text), 'built');$n$;
begin
  d := pg_get_functiondef(sig::regprocedure);
  if md5(d) = '86d2f66d46f0626718765e594c87ff5c' then
    if (length(d) - length(replace(d, old1, ''))) <> length(old1) or (length(d) - length(replace(d, old2, ''))) <> length(old2) then
      raise exception 'VERSION_MISMATCH: the text this file changes is not in % exactly once', sig;
    end if;
    n := replace(replace(d, old1, new1), old2, new2);
    if md5(n) <> 'e4ca56fd5136e16e2b1aebdf871e69e6' then raise exception 'VERSION_MISMATCH: % would not be this file''s version', sig; end if;
    execute n;
  end if;
  if md5(pg_get_functiondef(sig::regprocedure)) <> 'e4ca56fd5136e16e2b1aebdf871e69e6' then
    raise exception 'VERSION_MISMATCH: % is not this file''s version', sig;
  end if;
  if md5(pg_get_functiondef('public.zella_assistant_desired(uuid)'::regprocedure)) <> '23980fb8a6b6d84399ef06cb1d43f940' then
    raise exception 'VERSION_MISMATCH: zella_assistant_desired is not this file''s version';
  end if;
end $$;

commit;
