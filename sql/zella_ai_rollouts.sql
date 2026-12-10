-- Zella Voice: how a platform AI change reaches businesses, as states only (owner decisions AP11 and AA4, 2 Dec 2026;
-- rules AI-15, AI-16, ARC-8, Part 3 "one business first", NN-3). AA4: a platform AI change passes the evaluation set and
-- is approved by the owner, goes to one pilot business, then to 5% of live non-regulated businesses for 48 hours with
-- an automatic hold on a regression, then needs the owner's approval again before it reaches every business.
-- Nothing applies a model per business yet and there is no evaluation runner, so this file records the states and who
-- moved them; it changes no setting and no receptionist. With no passing evaluation recorded, approval stays blocked.
--   1. ai_change_rollouts: one row per proposed change (a model setting and an allowed value, ai_model_choices), its
--      state: proposed, approved_for_pilot, pilot, canary, held, awaiting_owner, approved_all, rejected or cancelled;
--      who did each step and when; the pilot business; the 48 hour window. One open rollout per setting. Server only.
--   2. zella_ai_rollout_propose(actor, key, value, reason): ai.configure, a value on the allowed list.
--   3. zella_ai_rollout_approve(actor, id, reason): the owner or the partner, never the proposer. From proposed it needs
--      the latest recorded evaluation run for that value (ai_model_eval_runs, written only by the future runner through
--      zella_ai_model_eval_record) to have passed, otherwise NEEDS_PASSING_EVAL; from awaiting_owner it moves to
--      approved_all. zella_ai_rollout_reject(actor, id, reason): the owner or the partner, at either approval.
--   4. zella_ai_rollout_pilot(actor, id, business): ai.configure or the owner or the partner; one live business that is
--      not in a sensitive industry (zella_sensitive_industry). zella_ai_rollout_widen(actor, id): from pilot to canary,
--      5% for 48 hours (canary_until).
--   5. zella_ai_rollout_report(id, regression, detail): server only, for the future monitor: a regression during the
--      pilot, the canary or while it waits for the owner's second approval (a late report after the tick) holds the
--      rollout (held) with an urgent platform alert. zella_ai_rollouts_tick(): a canary
--      past its 48 hours without a hold moves to awaiting_owner and alerts the owner and the partner. The pg_cron job
--      zella_ai_rollouts_tick, hourly, created switched OFF.
--   6. zella_ai_rollout_cancel(actor, id, reason): the proposer, the owner or the partner, before approved_all (no actor:
--      NOT_ALLOWED).
--      zella_ai_rollouts(actor): the list (businesses.view) with what this admin may do next (approve, choose the pilot,
--      widen, cancel): every open rollout first
--      (at most one per setting), then the latest 50 closed ones.
-- Every step is audited (ai.rollout_*). Who can do what after it: ai.configure proposes and moves pilot and canary; the
-- owner or the partner approve twice. Every function here is new: absent or exactly this file's version, otherwise
-- VERSION_MISMATCH. Needs sql/zella_ai_model_gate.sql and sql/zella_platform_approvers.sql. Safe to run twice.
-- Verify: tests/aiphone_ai_rollouts/run.sh. Rollback: sql/rollback/zella_ai_rollouts_rollback.sql.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_ai_rollout_propose(uuid,text,text,text)": "79631c2093ae76486f7d2c91bec10b6c",
    "public.zella_ai_rollout_approve(uuid,uuid,text)": "57e3be278c3598b59ca6e9a2c0fb2f13",
    "public.zella_ai_rollout_reject(uuid,uuid,text)": "b0bc6bb14d2f8386ad1fa2a0a004eb37",
    "public.zella_ai_rollout_pilot(uuid,uuid,uuid)": "099b06186803797c1a423125031facb6",
    "public.zella_ai_rollout_widen(uuid,uuid)": "4e457db3395a7d7a6132dfd381100254",
    "public.zella_ai_rollout_report(uuid,boolean,text)": "63bb661cf6439be54c22197ab46863c0",
    "public.zella_ai_rollouts_tick()": "6ee7822e9c3f2e36accea434e6c62222",
    "public.zella_ai_rollout_cancel(uuid,uuid,text)": "a0bab41b4a1841f8f95405c7e3689b09",
    "public.zella_ai_rollouts(uuid)": "c57277fc9b851dc51207d380fe2f7be3"
  }';
begin
  if to_regclass('public.ai_model_eval_runs') is null or to_regclass('public.ai_model_choices') is null
     or to_regprocedure('public.zella_platform_is_approver(uuid)') is null or to_regprocedure('public.zella_sensitive_industry(uuid)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply sql/zella_ai_model_gate.sql and sql/zella_platform_approvers.sql first)';
  end if;
  if to_regclass('public.ai_change_rollouts') is not null and not exists (
       select 1 from pg_description where objoid = to_regclass('public.ai_change_rollouts') and objsubid = 0 and description like 'Zella Voice platform AI change rollouts%') then
    raise exception 'VERSION_MISMATCH: a different ai_change_rollouts table already exists';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

-- 1
create table if not exists public.ai_change_rollouts (
  id uuid primary key default gen_random_uuid(),
  setting_key text not null,
  value text not null,
  reason text not null check (length(reason) between 3 and 300),
  status text not null default 'proposed'
    check (status in ('proposed', 'approved_for_pilot', 'pilot', 'canary', 'held', 'awaiting_owner', 'approved_all', 'rejected', 'cancelled')),
  proposed_by uuid not null,
  eval_run_id uuid references public.ai_model_eval_runs (id),
  approved_by uuid,
  approved_at timestamptz,
  pilot_business_id uuid references public.businesses (id) on delete set null,
  pilot_started_at timestamptz,
  canary_percent smallint not null default 5 check (canary_percent between 1 and 100),
  canary_started_at timestamptz,
  canary_until timestamptz,
  hold_reason text check (hold_reason is null or length(hold_reason) <= 500),
  held_at timestamptz,
  final_approved_by uuid,
  final_approved_at timestamptz,
  closed_by uuid,
  closed_reason text check (closed_reason is null or length(closed_reason) <= 300),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint ai_change_rollouts_choice foreign key (setting_key, value) references public.ai_model_choices (setting_key, value)
);
comment on table public.ai_change_rollouts is 'Zella Voice platform AI change rollouts, as states only: evaluation, owner, pilot, 5% for 48 hours, owner again (sql/zella_ai_rollouts.sql)';
create unique index if not exists ai_change_rollouts_one_open on public.ai_change_rollouts (setting_key)
  where status in ('proposed', 'approved_for_pilot', 'pilot', 'canary', 'held', 'awaiting_owner');
create index if not exists ai_change_rollouts_recent_idx on public.ai_change_rollouts (created_at desc);
create index if not exists ai_change_rollouts_pilot_idx on public.ai_change_rollouts (pilot_business_id) where pilot_business_id is not null;
alter table public.ai_change_rollouts enable row level security;
revoke all on table public.ai_change_rollouts from public, anon, authenticated, service_role;
grant select on table public.ai_change_rollouts to service_role;

-- 2
create or replace function public.zella_ai_rollout_propose(p_actor uuid, p_key text, p_value text, p_reason text)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_reason text; v_id uuid;
begin
  if not public.zella_actor_can(p_actor, 'ai.configure') then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  if not exists (select 1 from public.ai_model_choices where setting_key = p_key and value = p_value) then raise exception 'NOT_IN_ALLOWED_LIST'; end if;
  if exists (select 1 from public.ai_change_rollouts where setting_key = p_key
              and status in ('proposed', 'approved_for_pilot', 'pilot', 'canary', 'held', 'awaiting_owner')) then raise exception 'ROLLOUT_OPEN'; end if;
  insert into public.ai_change_rollouts (setting_key, value, reason, proposed_by) values (p_key, p_value, v_reason, p_actor) returning id into v_id;
  perform public.zella_actor_audit(p_actor, 'ai.rollout_proposed', 'ai_change_rollout', v_id, null, null,
    jsonb_build_object('key', p_key, 'value', p_value, 'reason', v_reason));
  return v_id;
end $$;

-- 3
create or replace function public.zella_ai_rollout_approve(p_actor uuid, p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.ai_change_rollouts; v_reason text; e public.ai_model_eval_runs;
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  select * into r from public.ai_change_rollouts where id = p_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.proposed_by = p_actor then raise exception 'OWN_REQUEST'; end if;
  if r.status = 'proposed' then
    select * into e from public.ai_model_eval_runs where setting_key = r.setting_key and value = r.value order by recorded_at desc, id desc limit 1;
    if e.id is null or not e.passed then raise exception 'NEEDS_PASSING_EVAL'; end if;
    update public.ai_change_rollouts set status = 'approved_for_pilot', eval_run_id = e.id, approved_by = p_actor, approved_at = now(), updated_at = now()
     where id = r.id returning * into r;
  elsif r.status = 'awaiting_owner' then
    update public.ai_change_rollouts set status = 'approved_all', final_approved_by = p_actor, final_approved_at = now(), updated_at = now()
     where id = r.id returning * into r;
  else
    raise exception 'NOT_WAITING_FOR_APPROVAL';
  end if;
  perform public.zella_actor_audit(p_actor, 'ai.rollout_approved', 'ai_change_rollout', r.id, null, null,
    jsonb_build_object('status', r.status, 'key', r.setting_key, 'value', r.value, 'eval_run', r.eval_run_id, 'reason', v_reason));
  return jsonb_build_object('id', r.id, 'status', r.status);
end $$;

create or replace function public.zella_ai_rollout_reject(p_actor uuid, p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.ai_change_rollouts; v_reason text;
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  select * into r from public.ai_change_rollouts where id = p_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.status not in ('proposed', 'awaiting_owner') then raise exception 'NOT_WAITING_FOR_APPROVAL'; end if;
  update public.ai_change_rollouts set status = 'rejected', closed_by = p_actor, closed_reason = v_reason, updated_at = now() where id = r.id returning * into r;
  perform public.zella_actor_audit(p_actor, 'ai.rollout_rejected', 'ai_change_rollout', r.id, null, null, jsonb_build_object('reason', v_reason));
  return jsonb_build_object('id', r.id, 'status', r.status);
end $$;

-- 4
create or replace function public.zella_ai_rollout_pilot(p_actor uuid, p_id uuid, p_business uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.ai_change_rollouts; b public.businesses;
begin
  if not (public.zella_actor_can(p_actor, 'ai.configure') or public.zella_platform_is_approver(p_actor)) then raise exception 'NOT_ALLOWED'; end if;
  select * into r from public.ai_change_rollouts where id = p_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.status <> 'approved_for_pilot' then raise exception 'NOT_APPROVED'; end if;
  select * into b from public.businesses where id = p_business;
  if b.id is null then raise exception 'BUSINESS_NOT_FOUND'; end if;
  if b.onboarding_status <> 'active' or not b.is_active or b.suspended_at is not null or b.cancelled_at is not null then raise exception 'NOT_LIVE'; end if;
  if public.zella_sensitive_industry(b.id) then raise exception 'REGULATED_INDUSTRY'; end if;
  update public.ai_change_rollouts set status = 'pilot', pilot_business_id = b.id, pilot_started_at = now(), updated_at = now() where id = r.id returning * into r;
  perform public.zella_actor_audit(p_actor, 'ai.rollout_pilot_started', 'ai_change_rollout', r.id, b.id, null, jsonb_build_object('key', r.setting_key, 'value', r.value));
  return jsonb_build_object('id', r.id, 'status', r.status, 'pilot_business_id', b.id);
end $$;

create or replace function public.zella_ai_rollout_widen(p_actor uuid, p_id uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.ai_change_rollouts;
begin
  if not (public.zella_actor_can(p_actor, 'ai.configure') or public.zella_platform_is_approver(p_actor)) then raise exception 'NOT_ALLOWED'; end if;
  select * into r from public.ai_change_rollouts where id = p_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.status <> 'pilot' then raise exception 'NOT_IN_PILOT'; end if;
  update public.ai_change_rollouts set status = 'canary', canary_started_at = now(), canary_until = now() + interval '48 hours', updated_at = now()
   where id = r.id returning * into r;
  perform public.zella_actor_audit(p_actor, 'ai.rollout_canary_started', 'ai_change_rollout', r.id, null, null,
    jsonb_build_object('percent', r.canary_percent, 'until', r.canary_until));
  return jsonb_build_object('id', r.id, 'status', r.status, 'percent', r.canary_percent, 'until', r.canary_until);
end $$;

-- 5
create or replace function public.zella_ai_rollout_report(p_id uuid, p_regression boolean, p_detail text)
returns text language plpgsql security definer set search_path = public as $$
declare r public.ai_change_rollouts;
begin
  if p_regression is null then raise exception 'INVALID_RESULT'; end if;
  select * into r from public.ai_change_rollouts where id = p_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.status not in ('pilot', 'canary', 'awaiting_owner') or not p_regression then return r.status; end if;
  update public.ai_change_rollouts set status = 'held', hold_reason = left(coalesce(nullif(btrim(p_detail), ''), 'Regression reported'), 500), held_at = now(), updated_at = now()
   where id = r.id returning * into r;
  perform public.zella_platform_alert('ai_rollout_held', 'A platform AI change was held automatically', r.hold_reason, 'urgent', null, r.id::text,
    jsonb_build_object('rollout', r.id, 'for', 'owner_and_partner'));
  perform public.zella_actor_audit(null, 'ai.rollout_held', 'ai_change_rollout', r.id, null, null, jsonb_build_object('reason', r.hold_reason));
  return r.status;
end $$;

create or replace function public.zella_ai_rollouts_tick()
returns integer language plpgsql security definer set search_path = public as $$
declare r record; n integer := 0;
begin
  for r in select id from public.ai_change_rollouts where status = 'canary' and canary_until <= now() order by canary_until limit 20 for update skip locked loop
    update public.ai_change_rollouts set status = 'awaiting_owner', updated_at = now() where id = r.id;
    perform public.zella_platform_alert('ai_rollout_waiting', 'A platform AI change finished 48 hours at 5% and waits for the owner',
      'Approve it for every business, or reject it.', 'warning', null, r.id::text, jsonb_build_object('rollout', r.id, 'for', 'owner_and_partner'));
    perform public.zella_actor_audit(null, 'ai.rollout_awaiting_owner', 'ai_change_rollout', r.id, null, null, null);
    n := n + 1;
  end loop;
  return n;
end $$;

-- 6
create or replace function public.zella_ai_rollout_cancel(p_actor uuid, p_id uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.ai_change_rollouts; v_reason text;
begin
  if p_actor is null then raise exception 'NOT_ALLOWED'; end if;   -- fails closed: with no actor the check below would be null
  select * into r from public.ai_change_rollouts where id = p_id for update;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  if r.proposed_by <> p_actor and not public.zella_platform_is_approver(p_actor) then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  if r.status not in ('proposed', 'approved_for_pilot', 'pilot', 'canary', 'held', 'awaiting_owner') then raise exception 'NOT_OPEN'; end if;
  update public.ai_change_rollouts set status = 'cancelled', closed_by = p_actor, closed_reason = v_reason, updated_at = now() where id = r.id returning * into r;
  perform public.zella_actor_audit(p_actor, 'ai.rollout_cancelled', 'ai_change_rollout', r.id, null, null, jsonb_build_object('reason', v_reason));
  return jsonb_build_object('id', r.id, 'status', r.status);
end $$;

create or replace function public.zella_ai_rollouts(p_actor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_approver boolean := public.zella_platform_is_approver(p_actor); v_ai boolean := public.zella_actor_can(p_actor, 'ai.configure');
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object('evaluation_runner', false, 'can_propose', v_ai,
    'rollouts', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'key', r.setting_key, 'value', r.value, 'reason', r.reason, 'status', r.status,
        'proposed_by_email', (select u.email from auth.users u where u.id = r.proposed_by), 'created_at', r.created_at,
        'evaluation', (select jsonb_build_object('passed', e.passed, 'cases', e.cases, 'failed', e.failed, 'recorded_at', e.recorded_at)
                         from public.ai_model_eval_runs e where e.setting_key = r.setting_key and e.value = r.value order by e.recorded_at desc, e.id desc limit 1),
        'approved_by_email', (select u.email from auth.users u where u.id = r.approved_by), 'approved_at', r.approved_at,
        'pilot_business_id', r.pilot_business_id, 'pilot_business_name', (select b.name from public.businesses b where b.id = r.pilot_business_id),
        'canary_percent', r.canary_percent, 'canary_until', r.canary_until, 'hold_reason', r.hold_reason, 'held_at', r.held_at,
        'final_approved_by_email', (select u.email from auth.users u where u.id = r.final_approved_by), 'final_approved_at', r.final_approved_at,
        'closed_reason', r.closed_reason,
        'can_approve', v_approver and r.proposed_by <> p_actor and r.status in ('proposed', 'awaiting_owner'),
        'can_choose_pilot', (v_ai or v_approver) and r.status = 'approved_for_pilot',
        'can_widen', (v_ai or v_approver) and r.status = 'pilot',
        'can_cancel', r.open and (r.proposed_by = p_actor or v_approver)) order by r.open desc, r.created_at desc)
      from (select x.*, true as open from public.ai_change_rollouts x
             where x.status in ('proposed', 'approved_for_pilot', 'pilot', 'canary', 'held', 'awaiting_owner')
            union all
            (select x.*, false from public.ai_change_rollouts x
              where x.status not in ('proposed', 'approved_for_pilot', 'pilot', 'canary', 'held', 'awaiting_owner')
              order by x.created_at desc limit 50)) r), '[]'::jsonb));
end $$;

revoke all on function public.zella_ai_rollout_propose(uuid, text, text, text), public.zella_ai_rollout_approve(uuid, uuid, text),
  public.zella_ai_rollout_reject(uuid, uuid, text), public.zella_ai_rollout_pilot(uuid, uuid, uuid), public.zella_ai_rollout_widen(uuid, uuid),
  public.zella_ai_rollout_report(uuid, boolean, text), public.zella_ai_rollouts_tick(), public.zella_ai_rollout_cancel(uuid, uuid, text),
  public.zella_ai_rollouts(uuid) from public, anon, authenticated;
grant execute on function public.zella_ai_rollout_propose(uuid, text, text, text), public.zella_ai_rollout_approve(uuid, uuid, text),
  public.zella_ai_rollout_reject(uuid, uuid, text), public.zella_ai_rollout_pilot(uuid, uuid, uuid), public.zella_ai_rollout_widen(uuid, uuid),
  public.zella_ai_rollout_report(uuid, boolean, text), public.zella_ai_rollouts_tick(), public.zella_ai_rollout_cancel(uuid, uuid, text),
  public.zella_ai_rollouts(uuid) to service_role;

do $$ declare v_id bigint; begin
  -- two steps: cron.job is only named once the cron schema is known to exist (a database without pg_cron skips this)
  if to_regnamespace('cron') is not null then
    if not exists (select 1 from cron.job where jobname = 'zella_ai_rollouts_tick') then
      v_id := cron.schedule('zella_ai_rollouts_tick', '43 * * * *', 'select public.zella_ai_rollouts_tick()');
      if to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then
        perform cron.alter_job(job_id := v_id, active := false);
      else
        update cron.job set active = false where jobid = v_id;
      end if;
    end if;
  end if;
end $$;

commit;
