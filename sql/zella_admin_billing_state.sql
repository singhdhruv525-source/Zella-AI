-- Zella Voice: plan and billing state on the admin's business page (run a business audit §2 #14; owner controls review B1).
-- Purpose: one read of a business's plan, subscription status, period, renewal, grace end and what happens next, from
-- data that already exists (BIL-6, UX-1); and the existing zella_admin_plan_change_start reachable from an edge action,
-- still behind its switch (payments_live) and billing.manage, recording a dry run while the switch is off (ARC-8).
-- No card data and no Stripe ids are read or returned (NN-9). Nothing here calls Stripe: a started change only queues
-- outbox rows, as before, for the billing worker.
--   zella_admin_billing_state(business) (billing.view): { business_id, payments_live,
--     plan: null | { id, version, tier, billing_interval, price_cents, currency, effective_from } (the version in effect,
--       as zella_plan_limits picks it), latest_saved_version,
--     subscription: null | { id, status, provider, billing_interval, current_period_start, current_period_end,
--       cancel_at_period_end, trial_end_at, past_due_since, grace_period_end_at, cancelled_at, expired_at } (the current
--       one, else the latest),
--     grace_ends_at, grace_end_source (computed | null): when the business becomes read only, always equal to
--       read_only.since (a grace end the provider recorded is subscription.grace_period_end_at),
--     next: [{ step, at, by: system | person, automatic }] in order, from the rules the database runs. Nonpayment is
--     warnings (past due), then read_only (sql/zella_billing_read_only.sql: worked out from billing data, so automatic
--     is true; listed while still ahead), then suspension:
--       Stripe (zella_billing_nonpayment_sweep): read_only after billing_rules.read_only_after_days (3) ->
--         paused_nonpayment after billing_rules.pause_after_days (5) -> person_decides at 30 days (nothing is cancelled
--         automatically); the pause's automatic = payments_live.
--       Other providers (zella_apply_payment_policy): read_only after payment_grace_days (7) -> suspended after
--         payment_suspend_after_days (14) when payment_auto_suspend, else person_decides; the suspension's automatic
--         is null (the scheduled job's state isn't stored in the database).
--       Otherwise: trial_ends, renews or cancels at the period end, first_payment, dispute_review; nothing when ended.
--     policy: { kind: stripe | manual, ...its days }, read_only_stage: true, read_only: { active, since },
--     plan_change: null | { id, direction, status, from_version, to_version,
--     created_at, preview_expires_at, reason } (the open one) }.
--   zella_admin_plan_change_request(business, plan version, reason, key) (billing.manage): KEY_REQUIRED,
--     REASON_REQUIRED (5 to 500 characters), NOT_FOUND (the version isn't this business's). The key makes it safe to
--     retry: the same key answers the first result (repeated: true); with another business or version, KEY_REUSED.
--     Switch off: records billing.plan_change_dry_run (version, reason) and answers { status: dry_run, change_id: null }.
--     Switch on: runs zella_admin_plan_change_start unchanged (its codes come through: NO_ACTIVE_SUBSCRIPTION,
--     INVALID_INPUT, INTERVAL_CHANGE_NOT_BUILT, SAME_PRICE, DOWNGRADE_SCHEDULED, NO_STRIPE_PRODUCT), records
--     billing.plan_change_requested with the change id, and answers { status: started, change_id, direction,
--     change_status }. Both rows use entity_type billing_plan_change_request and the key as entity_id.
-- Who: signed in platform admins with the permission and a two step sign in (zella_admin_require,
-- zella_mfa_satisfied); business members never pass; not callable signed out (SEC-5, SEC-6, SEC-9).
-- Version guard (DB-3): each function absent or exactly this file's version, and zella_admin_plan_change_start the
-- version this file was written against (md5 613fbf10…), otherwise VERSION_MISMATCH and nothing changes. Nothing
-- existing is replaced. Safe to run twice.
-- Verify: tests/admin_billing_state/run.sh. Rollback: sql/rollback/zella_admin_billing_state_rollback.sql (drops the two
-- functions; keeps every change and audit row).
-- Needs sql/zella_billing_read_only.sql first. Needs the owner's approval before it is applied to production.
begin;

do $$
declare s text;
  owned constant jsonb := '{
    "public.zella_admin_billing_state(uuid)": "e094e827dd023e623fb26daf10870ac2",
    "public.zella_admin_plan_change_request(uuid,uuid,text,uuid)": "a34fdc43f60a7e901a816578cf44e354"
  }';
begin
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regprocedure('public.zella_payments_live()') is null or to_regprocedure('public.zella_setting(text,jsonb)') is null
     or to_regprocedure('public.zella_billing_period_bounds(uuid,timestamp with time zone)') is null
     or to_regprocedure('public.zella_billing_plan_at(uuid,timestamp with time zone)') is null
     or to_regprocedure('public.zella_billing_plan_current(uuid)') is null or to_regprocedure('public.zella_current_subscription(uuid)') is null
     or to_regclass('public.billing_plan_changes') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if to_regprocedure('public.zella_billing_read_only_at(uuid)') is null or to_regprocedure('public.zella_billing_read_only(uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_billing_read_only.sql first';
  end if;
  if to_regprocedure('public.zella_admin_plan_change_start(uuid,uuid,text)') is null
     or md5(pg_get_functiondef('public.zella_admin_plan_change_start(uuid,uuid,text)'::regprocedure)) <> '613fbf10d8d84d39afac99a905f21a5e' then
    raise exception 'VERSION_MISMATCH: zella_admin_plan_change_start is not the version this file was written against';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

create or replace function public.zella_admin_billing_state(p_business_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare s public.subscriptions; p public.business_plans; bnd jsonb; v_latest int; v_live boolean := public.zella_payments_live();
  v_stripe boolean; v_pause int; v_grace int; v_susp int; v_auto boolean; v_next jsonb := '[]'::jsonb; v_policy jsonb;
  v_grace_end timestamptz; v_grace_src text; v_change jsonb; v_end timestamptz; v_ro timestamptz;
begin
  perform public.zella_admin_require('billing.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;

  s := public.zella_current_subscription(p_business_id);
  if s.id is null then
    select * into s from public.subscriptions where business_id = p_business_id order by created_at desc, id desc limit 1;
  end if;
  -- the plan in effect, as zella_plan_limits picks it
  bnd := public.zella_billing_period_bounds(p_business_id, now());
  p := case when bnd is not null then public.zella_billing_plan_at(p_business_id, (bnd ->> 'from')::timestamptz)
            else public.zella_billing_plan_current(p_business_id) end;
  -- a draft made through Stripe (effective_from infinity, waiting for Change plan) is never "saved for later"
  select max(version) into v_latest from public.business_plans where business_id = p_business_id and effective_from < 'infinity'::timestamptz;

  -- the rules the database runs, with their defaults (zella_billing_nonpayment_sweep, zella_apply_payment_policy)
  v_stripe := coalesce(s.provider, '') = 'stripe';
  v_pause := coalesce((public.zella_setting('billing_rules', '{}'::jsonb) ->> 'pause_after_days')::int, 5);
  v_grace := (public.zella_setting('payment_grace_days', '7'))::text::integer;
  v_susp := (public.zella_setting('payment_suspend_after_days', '14'))::text::integer;
  v_auto := (public.zella_setting('payment_auto_suspend', 'false'))::text::boolean;
  v_policy := case when v_stripe then jsonb_build_object('kind', 'stripe', 'pause_after_days', v_pause, 'person_decides_after_days', 30, 'sweep_live', v_live)
                   else jsonb_build_object('kind', 'manual', 'grace_days', v_grace, 'suspend_after_days', v_susp, 'auto_suspend', v_auto) end;

  if s.id is not null then
    if s.status in ('past_due', 'grace_period', 'paused_nonpayment') and s.past_due_since is not null then
      -- warnings (past due), then read only (zella_billing_read_only.sql, BIL-6), then suspension
      v_ro := public.zella_billing_read_only_at(p_business_id);
      if v_ro is not null and v_ro > now() then
        v_next := v_next || jsonb_build_object('step', 'read_only', 'at', v_ro, 'by', 'system', 'automatic', true);
      end if;
      v_grace_end := v_ro;
      if v_stripe then
        if s.status = 'past_due' then
          v_next := v_next || jsonb_build_object('step', 'paused_nonpayment', 'at', s.past_due_since + make_interval(days => v_pause), 'by', 'system', 'automatic', v_live);
        end if;
        v_next := v_next || jsonb_build_object('step', 'person_decides', 'at', s.past_due_since + interval '30 days', 'by', 'person', 'automatic', false);
      else
        v_next := v_next || case when v_auto
          then jsonb_build_object('step', 'suspended', 'at', s.past_due_since + make_interval(days => v_susp), 'by', 'system', 'automatic', null)
          else jsonb_build_object('step', 'person_decides', 'at', s.past_due_since + make_interval(days => v_susp), 'by', 'person', 'automatic', false) end;
      end if;
      -- always the read only date, so the answer gives one date for it; a recorded grace end stays in subscription.grace_period_end_at
      v_grace_src := 'computed';
    elsif s.status = 'trial' then
      v_next := v_next || jsonb_build_object('step', 'trial_ends', 'at', s.trial_end_at, 'by', 'system', 'automatic', case when v_stripe then v_live end);
    elsif s.status in ('active', 'renewal_due') then
      v_end := s.current_period_end;
      v_next := v_next || jsonb_build_object('step', case when coalesce(s.desired_cancel_at_period_end, false) then 'cancels' else 'renews' end,
                                             'at', v_end, 'by', 'system', 'automatic', case when v_stripe then v_live end);
    elsif s.status = 'pending_payment' then
      v_next := v_next || jsonb_build_object('step', 'first_payment', 'at', null, 'by', 'person', 'automatic', false);
    elsif s.status = 'suspended_dispute' then
      v_next := v_next || jsonb_build_object('step', 'dispute_review', 'at', null, 'by', 'person', 'automatic', false);
    end if;
  end if;

  select jsonb_build_object('id', c.id, 'direction', c.direction, 'status', c.status, 'from_version', f.version, 'to_version', t.version,
           'created_at', c.created_at, 'preview_expires_at', c.preview_expires_at, 'reason', c.reason)
    into v_change
    from public.billing_plan_changes c
    left join public.business_plans f on f.id = c.from_plan_id
    left join public.business_plans t on t.id = c.to_plan_id
   where c.business_id = p_business_id and c.status in ('preparing', 'previewed', 'confirmed', 'scheduled')
   order by c.created_at desc limit 1;

  return jsonb_build_object(
    'business_id', p_business_id,
    'payments_live', v_live,
    'plan', case when p.id is null then null else jsonb_build_object('id', p.id, 'version', p.version, 'tier', p.tier,
              'billing_interval', p.billing_interval, 'price_cents', p.price_cents, 'currency', p.currency, 'effective_from', p.effective_from) end,
    'latest_saved_version', v_latest,
    'subscription', case when s.id is null then null else jsonb_build_object('id', s.id, 'status', s.status, 'provider', s.provider,
              'billing_interval', s.billing_interval, 'current_period_start', s.current_period_start, 'current_period_end', s.current_period_end,
              'cancel_at_period_end', coalesce(s.desired_cancel_at_period_end, false), 'trial_end_at', s.trial_end_at,
              'past_due_since', s.past_due_since, 'grace_period_end_at', s.grace_period_end_at, 'cancelled_at', s.cancelled_at,
              'expired_at', s.expired_at) end,
    'grace_ends_at', v_grace_end, 'grace_end_source', v_grace_src,
    'next', v_next,
    'policy', case when s.id is null then null else v_policy end,
    'read_only_stage', true,
    'read_only', jsonb_build_object('active', public.zella_billing_read_only(p_business_id), 'since', public.zella_billing_read_only_at(p_business_id)),
    'plan_change', v_change);
end $$;

create or replace function public.zella_admin_plan_change_request(p_business_id uuid, p_plan_id uuid, p_reason text, p_key uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid; v_reason text := btrim(coalesce(p_reason, '')); p public.business_plans; a public.audit_logs; r jsonb;
begin
  v_actor := public.zella_admin_require('billing.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_key is null then raise exception 'KEY_REQUIRED'; end if;
  if length(v_reason) < 5 or length(v_reason) > 500 then raise exception 'REASON_REQUIRED'; end if;
  select * into p from public.business_plans where id = p_plan_id and business_id = p_business_id;
  if p.id is null then raise exception 'NOT_FOUND'; end if;
  -- one request per key, even when two arrive at once
  perform pg_advisory_xact_lock(hashtextextended('zella_plan_change_request:' || p_key::text, 0));
  select * into a from public.audit_logs where entity_type = 'billing_plan_change_request' and entity_id = p_key order by created_at limit 1;
  if a.id is not null then
    if a.business_id is distinct from p_business_id or a.new_data ->> 'to_plan_id' is distinct from p_plan_id::text then raise exception 'KEY_REUSED'; end if;
    return (a.new_data -> 'answer') || jsonb_build_object('repeated', true);
  end if;
  if not public.zella_payments_live() then
    r := jsonb_build_object('status', 'dry_run', 'payments_live', false, 'change_id', null, 'to_version', p.version);
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
    values (p_business_id, v_actor, 'billing.plan_change_dry_run', 'billing_plan_change_request', p_key,
            jsonb_build_object('to_plan_id', p.id, 'to_version', p.version, 'reason', v_reason, 'answer', r));
    return r || jsonb_build_object('repeated', false);
  end if;
  r := public.zella_admin_plan_change_start(p_business_id, p_plan_id, v_reason);
  r := jsonb_build_object('status', 'started', 'payments_live', true, 'change_id', r ->> 'change_id', 'direction', r ->> 'direction',
                          'change_status', r ->> 'status', 'to_version', p.version);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, v_actor, 'billing.plan_change_requested', 'billing_plan_change_request', p_key,
          jsonb_build_object('to_plan_id', p.id, 'to_version', p.version, 'reason', v_reason, 'change_id', r ->> 'change_id', 'answer', r));
  return r || jsonb_build_object('repeated', false);
end $$;

revoke all on function public.zella_admin_billing_state(uuid), public.zella_admin_plan_change_request(uuid, uuid, text, uuid) from public, anon;
grant execute on function public.zella_admin_billing_state(uuid), public.zella_admin_plan_change_request(uuid, uuid, text, uuid) to authenticated, service_role;

commit;
