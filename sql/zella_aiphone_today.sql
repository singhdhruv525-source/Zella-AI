-- Zella Voice: the AI and phone Today view in one read (owner decisions AP1, AP4, AP9 and AA1, 2 Dec 2026; design
-- "Today: what needs me now"; rules UX-1, UX-8, NN-11, SCL-1, SCL-4). One server read answers "what needs me right now"
-- for the platform: what waits for the owner or the partner, four hero numbers with honest minimums, what needs
-- attention, and the switch strip.
--   zella_aiphone_today(actor): businesses.view. Returns
--   - me: 'owner', 'partner' or null (zella_platform_approver_kind);
--   - waiting: number orders, number moves, requests to switch on, asks to stop, AI rollouts at an approval, and (for the
--     owner and the partner) wrong fact verdicts, oldest first, at most 20, with can_decide (the owner or the partner,
--     never on their own request) and waiting_hours; a number order waiting 48 hours or more says reminded;
--   - hero: answer rate over the last 24 hours (inbound calls that ended; no rate under 20 calls, not_enough), the same
--     for the 24 hours before, calls that failed with the top reason, tool response p95 in ms against 800 (no p95 under
--     100 finished tool calls, the ones with a duration), tool calls that failed, and numbers needing attention;
--   - attention: at most 8 of: emergencies not acknowledged or resolved after 15 minutes (however old), numbers not linked to voice on a live
--     business, numbers still active on a closed business; plus the total;
--   - switches: how many listed, how many on, requests waiting, asks to stop open; as_of.
--   Tool calls are read per business through the existing (business_id, created_at) index, never a full scan.
--   No caller name, number, transcript or money appears.
-- Who can do what after it: any admin who can see businesses reads it. New function only: absent or exactly this file's
-- version, otherwise VERSION_MISMATCH. Needs sql/zella_platform_approvers.sql, zella_number_order_approvers.sql,
-- zella_number_moves.sql, zella_ai_rollouts.sql, zella_emergency_ack.sql (their tables). Safe to run twice.
-- Verify: tests/aiphone_today/run.sh. Rollback: sql/rollback/zella_aiphone_today_rollback.sql.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f record;
  mine constant jsonb := '{
    "public.zella_aiphone_today(uuid)": "490f56865f78881b9f26b09813bf41a0"
  }';
begin
  if to_regclass('public.number_moves') is null or to_regclass('public.ai_change_rollouts') is null or to_regclass('public.live_switch_stop_asks') is null
     or to_regclass('public.emergency_ack_alerts') is null or to_regprocedure('public.zella_number_orders_remind()') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply the AI and phone files before it)';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(mine) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

create or replace function public.zella_aiphone_today(p_actor uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_kind text := public.zella_platform_approver_kind(p_actor); v_app boolean := v_kind is not null;
        v_waiting jsonb; v_hero jsonb; v_attention jsonb; v_att_total integer; v_switches jsonb;
        v_total integer; v_answered integer; v_prev_total integer; v_prev_answered integer; v_failed integer; v_top text;
        v_tools integer; v_tool_failed integer; v_tool_timed integer; v_p95 numeric; v_numbers integer;
begin
  if not public.zella_actor_can(p_actor, 'businesses.view') then raise exception 'NOT_ALLOWED'; end if;

  with w as (
    select 'number_order' kind, o.id, o.created_at, b.name business_name, o.kind || ' of the number ending ' || right(o.e164, 4) what,
           o.requested_by asked_by, v_app and o.requested_by <> p_actor can_decide, o.created_at <= now() - interval '48 hours' reminded
      from public.number_orders o left join public.businesses b on b.id = o.business_id where o.status = 'requested'
    union all
    select 'number_move', m.id, m.created_at, fb.name, 'move the number ending ' || right(m.e164, 4) || ' to ' || tb.name, m.prepared_by,
           v_app and m.prepared_by <> p_actor, false
      from public.number_moves m join public.businesses fb on fb.id = m.from_business join public.businesses tb on tb.id = m.to_business where m.status = 'prepared'
    union all
    select 'switch_on', r.id, r.created_at, b.name, 'switch on ' || r.switch_key, r.requested_by,
           v_app and r.requested_by <> p_actor and not exists (select 1 from public.live_switch_approvals a where a.request_id = r.id and a.approver = p_actor), false
      from public.live_switch_requests r left join public.businesses b on b.id = r.business_id where r.status = 'requested' and r.expires_at >= now()
    union all
    select 'stop_ask', s.id, s.created_at, b.name, 'switch off ' || s.switch_key, s.asked_by, v_app, false
      from public.live_switch_stop_asks s left join public.businesses b on b.id = s.business_id where s.status = 'open'
    union all
    select 'ai_rollout', r.id, r.created_at, null, case when r.status = 'proposed' then 'approve for one pilot: ' else 'approve for every business: ' end || r.setting_key,
           r.proposed_by, v_app and r.proposed_by <> p_actor, false
      from public.ai_change_rollouts r where r.status in ('proposed', 'awaiting_owner')
    union all
    select 'wrong_fact', a.id, a.first_seen_at, b.name, 'a sampled call gave a wrong fact', null, v_app, false
      from public.platform_alerts a left join public.businesses b on b.id = a.business_id
     where v_app and a.kind = 'call_sample_wrong_fact' and a.status <> 'resolved')
  select jsonb_build_object('total', (select count(*) from w),
           'items', coalesce((select jsonb_agg(jsonb_build_object('kind', x.kind, 'id', x.id, 'business_name', x.business_name, 'what', x.what,
                       'asked_by_email', (select u.email from auth.users u where u.id = x.asked_by), 'mine', x.asked_by = p_actor,
                       'can_decide', x.can_decide, 'reminded', x.reminded, 'created_at', x.created_at,
                       'waiting_hours', floor(extract(epoch from now() - x.created_at) / 3600)::int) order by x.created_at)
                     from (select * from w order by created_at limit 20) x), '[]'::jsonb))
    into v_waiting;

  select count(*) filter (where c.created_at >= now() - interval '24 hours'),
         count(*) filter (where c.created_at >= now() - interval '24 hours' and c.status in ('answered', 'completed')),
         count(*) filter (where c.created_at < now() - interval '24 hours'),
         count(*) filter (where c.created_at < now() - interval '24 hours' and c.status in ('answered', 'completed')),
         count(*) filter (where c.created_at >= now() - interval '24 hours' and c.status in ('missed', 'failed'))
    into v_total, v_answered, v_prev_total, v_prev_answered, v_failed
    from public.calls c
   where c.direction = 'inbound' and c.created_at >= now() - interval '48 hours' and c.status in ('answered', 'completed', 'missed', 'failed');
  select c.failure_reason into v_top from public.calls c
   where c.direction = 'inbound' and c.created_at >= now() - interval '24 hours' and c.status in ('missed', 'failed') and c.failure_reason is not null
   group by c.failure_reason order by count(*) desc, c.failure_reason limit 1;
  select count(*), count(*) filter (where t.status = 'failed'), count(*) filter (where t.finished_at is not null),
         percentile_cont(0.95) within group (order by extract(epoch from t.finished_at - t.created_at) * 1000) filter (where t.finished_at is not null)
    into v_tools, v_tool_failed, v_tool_timed, v_p95
    from public.businesses b cross join lateral (
      select x.status, x.created_at, x.finished_at from public.ai_tool_calls x where x.business_id = b.id and x.created_at >= now() - interval '24 hours') t;

  with a as (
    select 'emergency_not_acknowledged' kind, b.name business_name, x.id ref, x.escalated_at at,
           floor(extract(epoch from now() - x.escalated_at) / 60)::int minutes
      from public.calls x join public.businesses b on b.id = x.business_id
     where x.escalation_reason = 'emergency' and x.escalation_acknowledged_at is null and x.escalation_resolved_at is null
       and x.escalated_at <= now() - interval '15 minutes'   -- however old: an emergency nobody handled stays here (partial index)
    union all
    select 'number_not_linked', b.name, n.id, n.created_at, null
      from public.business_phone_numbers n join public.businesses b on b.id = n.business_id
     where n.status = 'active' and n.vapi_phone_number_id is null and b.onboarding_status = 'active' and b.cancelled_at is null
    union all
    select 'number_on_closed_business', b.name, n.id, b.cancelled_at, null
      from public.business_phone_numbers n join public.businesses b on b.id = n.business_id
     where n.status = 'active' and b.cancelled_at is not null)
  select (select count(*) from a),
         coalesce((select jsonb_agg(jsonb_build_object('kind', y.kind, 'business_name', y.business_name, 'id', y.ref, 'since', y.at, 'minutes', y.minutes)
                    order by case y.kind when 'emergency_not_acknowledged' then 0 else 1 end, y.at)
                   from (select * from a order by case kind when 'emergency_not_acknowledged' then 0 else 1 end, at limit 8) y), '[]'::jsonb)
    into v_att_total, v_attention;
  select count(*) filter (where kind <> 'emergency_not_acknowledged') into v_numbers from (
    select 'number_not_linked' kind from public.business_phone_numbers n join public.businesses b on b.id = n.business_id
     where n.status = 'active' and n.vapi_phone_number_id is null and b.onboarding_status = 'active' and b.cancelled_at is null
    union all select 'number_on_closed_business' from public.business_phone_numbers n join public.businesses b on b.id = n.business_id
     where n.status = 'active' and b.cancelled_at is not null) z;

  v_hero := jsonb_build_object(
    'answer_rate', jsonb_build_object('calls', v_total, 'answered', v_answered, 'minimum', 20, 'not_enough', v_total < 20,
        'rate', case when v_total >= 20 then round(100.0 * v_answered / v_total, 1) end,
        'previous_rate', case when v_prev_total >= 20 then round(100.0 * v_prev_answered / v_prev_total, 1) end),
    'failed_calls', jsonb_build_object('count', v_failed, 'top_reason', v_top),
    -- the p95 needs 100 finished tool calls (each with a duration); tool_calls stays the count of every one
    'tool_p95', jsonb_build_object('tool_calls', v_tools, 'finished', v_tool_timed, 'failed', v_tool_failed, 'minimum', 100,
        'not_enough', v_tool_timed < 100, 'target_ms', 800,
        'p95_ms', case when v_tool_timed >= 100 then round(v_p95)::int end,
        'within_target', case when v_tool_timed >= 100 then v_p95 <= 800 end),
    'numbers_needing_attention', v_numbers);
  v_switches := jsonb_build_object(
    'listed', (select count(*) from public.live_switch_catalog),
    'on', (select count(*) from public.live_switch_catalog c join public.platform_settings s on s.key = c.key where s.value = 'true'::jsonb),
    'requests_waiting', (select count(*) from public.live_switch_requests where status = 'requested' and expires_at >= now()),
    'stop_asks_open', (select count(*) from public.live_switch_stop_asks where status = 'open'));
  return jsonb_build_object('as_of', now(), 'me', v_kind, 'waiting', v_waiting, 'hero', v_hero,
    'attention', jsonb_build_object('total', v_att_total, 'items', v_attention), 'switches', v_switches);
end $$;

revoke all on function public.zella_aiphone_today(uuid) from public, anon, authenticated;
grant execute on function public.zella_aiphone_today(uuid) to service_role;

commit;
