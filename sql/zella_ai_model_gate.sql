-- Zella Voice: an AI model changes only from an owner kept list, after a recorded passing evaluation, with the owner's
-- approval (owner decision E4, 2 Dec 2026; docs/admin/ADMIN_GAPS.md #9; reviews/gaps-B-configuration.md AI-1,
-- gaps-C-operations.md ST-4; rules AI-15, AI-16, AI-19). Before this file the model settings were free text that one
-- owner saved straight to platform_settings, live for every business at once, with no evaluation.
-- The model settings: voice_llm_provider, voice_llm_model, call_intel_model, knowledge_ai_model, review_ai_model and
-- spam_ai_model.
--   1. ai_model_choices: the allowed values for each setting. It starts with whatever value each setting holds when
--      this file runs (no model name is written here, AI-19). Only a Zella Voice owner adds a value, with a reason
--      (zella_ai_model_choice_add, audited platform.ai_model_choice_added).
--   2. ai_model_eval_runs: evaluation results for one setting and value. Written only by
--      zella_ai_model_eval_record, which the server's evaluation runner will call; there is no runner yet and no admin
--      action calls it, so today nothing can pass.
--   3. ai_model_change_requests: a change asked for by an admin with ai.configure (a value from the list and a reason,
--      zella_ai_model_request). It applies only when a Zella Voice owner who did not ask approves it
--      (zella_ai_model_decide) AND the latest evaluation run for that setting and value passed (otherwise
--      NEEDS_PASSING_EVAL and nothing changes). Rejecting needs a reason; a request is open for 7 days; the requester
--      or an owner cancels. Audited (platform.ai_model_change_requested, platform.ai_model_changed,
--      platform.ai_model_change_rejected, platform.ai_model_change_cancelled).
--   4. zella_ai_model_overview(actor): each setting with its value, its allowed list with each value's latest
--      evaluation, and the requests (businesses.view).
--   5. A guard on platform_settings: a write the API roles (service_role, authenticated, anon, authenticator) send
--      straight to one of these settings is refused (MODEL_CHANGE_NEEDS_APPROVAL). The edge action
--      platform_setting_save no longer offers them. A Zella Voice owner working directly in the database is not blocked;
--      zella_audit_privileged still records it.
-- No setting's value changes when this file runs. Needs the zella_actor_* helpers (sql/zella_number_orders.sql, applied).
-- Verify: tests/ai_model_gate/run.sh.
-- Rollback: sql/rollback/zella_ai_model_gate_rollback.sql. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- platform_settings carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_ai_model_keys()": "c1ec526de7721d5f89c86048742f1e8b",
    "public.zella_ai_model_guard()": "bc20c826c516d962bc6e6080b207024b",
    "public.zella_ai_model_choice_add(uuid,text,text,text)": "dbcb8f4231e766cc61336068a8565e76",
    "public.zella_ai_model_eval_record(text,text,boolean,integer,integer,text)": "d73b835c2040761348a41dba888b683c",
    "public.zella_ai_model_request(uuid,text,text,text)": "8f682fddee67c6da34162f84946ae4c9",
    "public.zella_ai_model_decide(uuid,uuid,boolean,text)": "a9e5296218c65e32741ea9c76684b4fb",
    "public.zella_ai_model_cancel(uuid,uuid)": "dcb9fd71e2cd6824574ed012f04085ba",
    "public.zella_ai_model_overview(uuid)": "f98fd30b664c327880e96277a88ebede"
  }';
begin
  if to_regprocedure('public.zella_actor_role(uuid)') is null or to_regprocedure('public.zella_actor_can(uuid,text)') is null
     or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null or to_regprocedure('public.zella_admin_reason(text)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if to_regclass('public.ai_model_change_requests') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.ai_model_change_requests') and objsubid = 0 and description like 'Zella Voice AI model change requests%') then
    raise exception 'VERSION_MISMATCH: a different ai_model_change_requests table already exists';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

create or replace function public.zella_ai_model_keys()
returns text[] language sql immutable set search_path = '' as $$
  select array['voice_llm_provider', 'voice_llm_model', 'call_intel_model', 'knowledge_ai_model', 'review_ai_model', 'spam_ai_model'];
$$;

-- 1
create table if not exists public.ai_model_choices (
  setting_key text not null check (setting_key in ('voice_llm_provider', 'voice_llm_model', 'call_intel_model', 'knowledge_ai_model', 'review_ai_model', 'spam_ai_model')),
  value text not null check (value ~ '^[A-Za-z0-9][A-Za-z0-9.:_/-]{1,79}$'),
  reason text not null check (length(reason) between 3 and 300),
  added_by uuid,
  added_at timestamptz not null default now(),
  primary key (setting_key, value)
);
comment on table public.ai_model_choices is 'Zella Voice allowed values for each AI model setting, kept by the owner (sql/zella_ai_model_gate.sql)';
alter table public.ai_model_choices enable row level security;
revoke all on table public.ai_model_choices from public, anon, authenticated, service_role;
grant select on table public.ai_model_choices to service_role;
insert into public.ai_model_choices (setting_key, value, reason)
select s.key, s.value #>> '{}', 'The value stored when the allowed list began'
  from public.platform_settings s
 where s.key = any (public.zella_ai_model_keys()) and jsonb_typeof(s.value) = 'string' and (s.value #>> '{}') ~ '^[A-Za-z0-9][A-Za-z0-9.:_/-]{1,79}$'
on conflict do nothing;

-- 2
create table if not exists public.ai_model_eval_runs (
  id uuid primary key default gen_random_uuid(),
  setting_key text not null check (setting_key in ('voice_llm_provider', 'voice_llm_model', 'call_intel_model', 'knowledge_ai_model', 'review_ai_model', 'spam_ai_model')),
  value text not null,
  passed boolean not null,
  cases integer not null check (cases > 0),
  failed integer not null check (failed >= 0 and failed <= cases),
  detail text check (detail is null or length(detail) <= 1000),
  recorded_at timestamptz not null default now(),
  -- the order the runs were recorded in: two runs in one transaction share recorded_at (now()), so "latest" is by seq,
  -- never by a random id (review 6182355085)
  seq bigint generated always as identity,
  constraint ai_model_eval_runs_pass check (not passed or failed = 0)
);
alter table public.ai_model_eval_runs add column if not exists seq bigint generated always as identity;
comment on table public.ai_model_eval_runs is 'Zella Voice evaluation results per AI model setting and value, from the server''s evaluation runner (sql/zella_ai_model_gate.sql)';
create index if not exists ai_model_eval_runs_latest_idx on public.ai_model_eval_runs (setting_key, value, seq desc);
alter table public.ai_model_eval_runs enable row level security;
revoke all on table public.ai_model_eval_runs from public, anon, authenticated, service_role;
grant select on table public.ai_model_eval_runs to service_role;

-- 3
create table if not exists public.ai_model_change_requests (
  id uuid primary key default gen_random_uuid(),
  setting_key text not null check (setting_key in ('voice_llm_provider', 'voice_llm_model', 'call_intel_model', 'knowledge_ai_model', 'review_ai_model', 'spam_ai_model')),
  value text not null,
  previous jsonb,
  reason text not null check (length(reason) between 3 and 300),
  requested_by uuid not null,
  status text not null default 'requested' check (status in ('requested', 'applied', 'rejected', 'cancelled', 'expired')),
  decided_by uuid,
  decided_at timestamptz,
  decision_reason text check (decision_reason is null or length(decision_reason) <= 300),
  eval_run_id uuid references public.ai_model_eval_runs (id),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days'
);
comment on table public.ai_model_change_requests is 'Zella Voice AI model change requests: an evaluation and the owner''s approval first (sql/zella_ai_model_gate.sql)';
create unique index if not exists ai_model_change_requests_one_open on public.ai_model_change_requests (setting_key) where status = 'requested';
create index if not exists ai_model_change_requests_recent_idx on public.ai_model_change_requests (created_at desc);
create index if not exists ai_model_change_requests_eval_idx on public.ai_model_change_requests (eval_run_id) where eval_run_id is not null;
alter table public.ai_model_change_requests enable row level security;
revoke all on table public.ai_model_change_requests from public, anon, authenticated, service_role;
grant select on table public.ai_model_change_requests to service_role;

-- 5
create or replace function public.zella_ai_model_guard()
returns trigger language plpgsql set search_path = public as $$
begin
  if current_user in ('service_role', 'authenticated', 'anon', 'authenticator')
     and (coalesce(new.key, old.key) = any (public.zella_ai_model_keys()) or (tg_op = 'UPDATE' and old.key = any (public.zella_ai_model_keys()))) then
    raise exception 'MODEL_CHANGE_NEEDS_APPROVAL: an AI model changes only from the allowed list, after a passing evaluation and the owner''s approval';
  end if;
  return coalesce(new, old);
end $$;
drop trigger if exists zella_ai_model_guard on public.platform_settings;
create trigger zella_ai_model_guard before insert or update or delete on public.platform_settings
  for each row execute function public.zella_ai_model_guard();

create or replace function public.zella_ai_model_choice_add(p_actor uuid, p_key text, p_value text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_reason text; v_value text := btrim(coalesce(p_value, ''));
begin
  if public.zella_actor_role(p_actor) is distinct from 'zella_owner' then raise exception 'OWNER_REQUIRED'; end if;
  if p_key is null or not (p_key = any (public.zella_ai_model_keys())) then raise exception 'UNKNOWN_SETTING'; end if;
  if v_value !~ '^[A-Za-z0-9][A-Za-z0-9.:_/-]{1,79}$' then raise exception 'INVALID_VALUE'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  insert into public.ai_model_choices (setting_key, value, reason, added_by) values (p_key, v_value, v_reason, p_actor) on conflict do nothing;
  if not found then raise exception 'ALREADY_LISTED'; end if;
  perform public.zella_actor_audit(p_actor, 'platform.ai_model_choice_added', 'platform_setting', null, null, null,
    jsonb_build_object('key', p_key, 'value', v_value, 'reason', v_reason));
  return jsonb_build_object('key', p_key, 'value', v_value);
end $$;

-- For the server's evaluation runner only (none exists yet). No admin action calls it.
create or replace function public.zella_ai_model_eval_record(p_key text, p_value text, p_passed boolean, p_cases integer, p_failed integer, p_detail text default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid;
begin
  if p_key is null or not (p_key = any (public.zella_ai_model_keys())) then raise exception 'UNKNOWN_SETTING'; end if;
  if not exists (select 1 from public.ai_model_choices where setting_key = p_key and value = p_value) then raise exception 'NOT_IN_ALLOWED_LIST'; end if;
  if p_passed is null or coalesce(p_cases, 0) < 1 or p_failed is null or p_failed < 0 or p_failed > p_cases or (p_passed and p_failed <> 0) then
    raise exception 'INVALID_RESULT';
  end if;
  insert into public.ai_model_eval_runs (setting_key, value, passed, cases, failed, detail) values (p_key, p_value, p_passed, p_cases, p_failed, left(p_detail, 1000))
  returning id into v_id;
  perform public.zella_actor_audit(null, 'platform.ai_model_eval_recorded', 'ai_model_eval_run', v_id, null, null,
    jsonb_build_object('key', p_key, 'value', p_value, 'passed', p_passed, 'cases', p_cases, 'failed', p_failed));
  return v_id;
end $$;

create or replace function public.zella_ai_model_request(p_actor uuid, p_key text, p_value text, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_reason text; v_now jsonb; v_id uuid;
begin
  if not public.zella_actor_can(p_actor, 'ai.configure') then raise exception 'NOT_ALLOWED'; end if;
  if p_key is null or not (p_key = any (public.zella_ai_model_keys())) then raise exception 'UNKNOWN_SETTING'; end if;
  if not exists (select 1 from public.ai_model_choices where setting_key = p_key and value = p_value) then raise exception 'NOT_IN_ALLOWED_LIST'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  select value into v_now from public.platform_settings where key = p_key;
  if v_now = to_jsonb(p_value) then raise exception 'UNCHANGED'; end if;
  update public.ai_model_change_requests set status = 'expired' where setting_key = p_key and status = 'requested' and expires_at < now();
  if exists (select 1 from public.ai_model_change_requests where setting_key = p_key and status = 'requested') then raise exception 'REQUEST_OPEN'; end if;
  insert into public.ai_model_change_requests (setting_key, value, previous, reason, requested_by) values (p_key, p_value, v_now, v_reason, p_actor) returning id into v_id;
  perform public.zella_actor_audit(p_actor, 'platform.ai_model_change_requested', 'ai_model_change_request', v_id, null,
    jsonb_build_object('key', p_key, 'value', v_now), jsonb_build_object('key', p_key, 'value', p_value, 'reason', v_reason));
  return v_id;
end $$;

create or replace function public.zella_ai_model_decide(p_actor uuid, p_id uuid, p_approve boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.ai_model_change_requests; e public.ai_model_eval_runs; v_reason text := nullif(left(btrim(coalesce(p_reason, '')), 300), ''); v_before jsonb;
begin
  if public.zella_actor_role(p_actor) is distinct from 'zella_owner' then raise exception 'OWNER_REQUIRED'; end if;
  if p_approve is null then raise exception 'DECISION_REQUIRED'; end if;
  select * into r from public.ai_model_change_requests where id = p_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.status <> 'requested' then raise exception 'NOT_REQUESTED'; end if;
  if r.requested_by = p_actor then raise exception 'OWN_REQUEST'; end if;
  if r.expires_at < now() then
    update public.ai_model_change_requests set status = 'expired' where id = r.id;
    return jsonb_build_object('id', r.id, 'status', 'expired');
  end if;
  if not p_approve then
    v_reason := public.zella_admin_reason(p_reason);
    update public.ai_model_change_requests set status = 'rejected', decided_by = p_actor, decided_at = now(), decision_reason = v_reason where id = r.id;
    perform public.zella_actor_audit(p_actor, 'platform.ai_model_change_rejected', 'ai_model_change_request', r.id, null, null,
      jsonb_build_object('key', r.setting_key, 'value', r.value, 'reason', v_reason));
    return jsonb_build_object('id', r.id, 'status', 'rejected');
  end if;
  if not exists (select 1 from public.ai_model_choices where setting_key = r.setting_key and value = r.value) then raise exception 'NOT_IN_ALLOWED_LIST'; end if;
  select * into e from public.ai_model_eval_runs where setting_key = r.setting_key and value = r.value order by seq desc limit 1;
  if e.id is null or not e.passed then raise exception 'NEEDS_PASSING_EVAL'; end if;
  select value into v_before from public.platform_settings where key = r.setting_key for update;
  insert into public.platform_settings (key, value, updated_at) values (r.setting_key, to_jsonb(r.value), now())
  on conflict (key) do update set value = excluded.value, updated_at = now();
  update public.ai_model_change_requests set status = 'applied', decided_by = p_actor, decided_at = now(), decision_reason = v_reason, eval_run_id = e.id where id = r.id;
  perform public.zella_actor_audit(p_actor, 'platform.ai_model_changed', 'platform_setting', null, null,
    jsonb_build_object('key', r.setting_key, 'value', v_before),
    jsonb_build_object('key', r.setting_key, 'value', r.value, 'request', r.id, 'requested_by', r.requested_by, 'eval_run', e.id, 'reason', v_reason));
  return jsonb_build_object('id', r.id, 'status', 'applied', 'key', r.setting_key, 'value', r.value, 'previous', v_before);
end $$;

create or replace function public.zella_ai_model_cancel(p_actor uuid, p_id uuid)
returns text language plpgsql security definer set search_path = public as $$
declare r public.ai_model_change_requests;
begin
  select * into r from public.ai_model_change_requests where id = p_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  -- null safe: no actor (or an unknown one) is never the requester and never an owner, so it is refused
  if r.requested_by is distinct from p_actor and public.zella_actor_role(p_actor) is distinct from 'zella_owner' then raise exception 'NOT_ALLOWED'; end if;
  if r.status <> 'requested' then raise exception 'NOT_REQUESTED'; end if;
  update public.ai_model_change_requests set status = 'cancelled', decided_by = p_actor, decided_at = now() where id = r.id;
  perform public.zella_actor_audit(p_actor, 'platform.ai_model_change_cancelled', 'ai_model_change_request', r.id, null, null,
    jsonb_build_object('key', r.setting_key, 'value', r.value));
  return 'cancelled';
end $$;

-- 4. eval_state: passed, failed or none (no recorded run), for each listed value and each request.
create or replace function public.zella_ai_model_overview(p_actor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_owner boolean := public.zella_actor_role(p_actor) = 'zella_owner';
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object('can_request', public.zella_actor_can(p_actor, 'ai.configure'), 'owner', coalesce(v_owner, false),
    'settings', (select jsonb_agg(jsonb_build_object('key', k.key, 'value', s.value, 'updated_at', s.updated_at,
        'choices', coalesce((select jsonb_agg(jsonb_build_object('value', c.value, 'added_at', c.added_at,
            'eval_state', coalesce((select case when e.passed then 'passed' else 'failed' end from public.ai_model_eval_runs e
                                     where e.setting_key = c.setting_key and e.value = c.value order by e.seq desc limit 1), 'none'),
            'eval_at', (select max(e.recorded_at) from public.ai_model_eval_runs e where e.setting_key = c.setting_key and e.value = c.value))
          order by c.added_at, c.value) from public.ai_model_choices c where c.setting_key = k.key), '[]'::jsonb)) order by k.n)
      from unnest(public.zella_ai_model_keys()) with ordinality k(key, n) left join public.platform_settings s on s.key = k.key),
    'requests', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'key', r.setting_key, 'value', r.value, 'previous', r.previous, 'reason', r.reason,
        'status', case when r.status = 'requested' and r.expires_at < now() then 'expired' else r.status end,
        'eval_state', coalesce((select case when e.passed then 'passed' else 'failed' end from public.ai_model_eval_runs e
                                 where e.setting_key = r.setting_key and e.value = r.value order by e.seq desc limit 1), 'none'),
        'requested_by_email', (select u.email from auth.users u where u.id = r.requested_by),
        'decided_by_email', (select u.email from auth.users u where u.id = r.decided_by), 'decision_reason', r.decision_reason,
        'created_at', r.created_at, 'decided_at', r.decided_at, 'expires_at', r.expires_at, 'mine', r.requested_by = p_actor,
        'can_decide', coalesce(v_owner, false) and r.status = 'requested' and r.expires_at >= now() and r.requested_by <> p_actor)
      order by (r.status = 'requested') desc, case when r.status = 'requested' then r.created_at end, coalesce(r.decided_at, r.created_at) desc)
      from (select * from public.ai_model_change_requests where status = 'requested'
            union all
            (select * from public.ai_model_change_requests where status <> 'requested' order by coalesce(decided_at, created_at) desc limit 20)) r), '[]'::jsonb));
end $$;

revoke all on function public.zella_ai_model_keys(), public.zella_ai_model_guard(), public.zella_ai_model_choice_add(uuid, text, text, text),
  public.zella_ai_model_eval_record(text, text, boolean, integer, integer, text), public.zella_ai_model_request(uuid, text, text, text),
  public.zella_ai_model_decide(uuid, uuid, boolean, text), public.zella_ai_model_cancel(uuid, uuid), public.zella_ai_model_overview(uuid)
  from public, anon, authenticated;
grant execute on function public.zella_ai_model_keys(), public.zella_ai_model_choice_add(uuid, text, text, text),
  public.zella_ai_model_eval_record(text, text, boolean, integer, integer, text), public.zella_ai_model_request(uuid, text, text, text),
  public.zella_ai_model_decide(uuid, uuid, boolean, text), public.zella_ai_model_cancel(uuid, uuid), public.zella_ai_model_overview(uuid) to service_role;

commit;
