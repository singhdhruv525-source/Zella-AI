-- Zella Voice: minute, text and email packs last 90 days from purchase and never roll over (owner decision P9 on D-42,
-- 2 Dec 2026; price list v11 PRC p23). Only the plan's own minutes roll over (P7).
-- Before: a pack ended with the month it was granted in, and up to 20% of an unused minutes pack rolled into the next
-- month (so the total carried could pass the plan's cap).
-- After:
--   zella_billing_open_period (whole function): plan minutes roll over as before (lower plan's cap); a pack's unused part
--     continues into the next month as the same pack, ending 90 days after purchase; no pack rollover.
--   zella_billing_rollover_reconcile (whole function): the same, when late usage or a give-back changes the earlier month.
--   zella_admin_pack_grant, zella_stripe_on_payment_intent_succeeded: a new pack ends 90 days after purchase, and the
--     answer, audit row and owner notice say that date (exact text).
--   zella_usage_consume: a pack past its end is never used (exact text). zella_billing_balance: an ended pack's unused part
--     is not counted as included (exact text). zella_billing_overview: packs show valid_days 90 and roll over 0 (exact text).
-- Not changed (DB-5): no balance, bucket, pack or period that exists is rewritten. A pack granted before this file keeps
-- its recorded end (the end of its month), so it neither continues nor rolls over from the next month opened.
-- A pack continues month to month only while each month is opened in turn (as the plan rollover; the scheduled
-- zella_billing_open_current_periods opens them).
-- Who can do what: nothing new for any role.
-- Order (owner decision, 4 Dec 2026): after sql/zella_stripe_owner_pay.sql and sql/zella_rollover_minutes_cap.sql (both
-- built, not applied). owner-pay changes zella_stripe_on_payment_intent_succeeded too (a pack payment with no link is
-- held, BINDING); this file builds on owner-pay's version of it (md5 aa9d3e91554cb0a8286017c849a982c1) and keeps that
-- change. Production's version (e7a39b17547fe5eefda25aa12c7fc0d2, owner-pay not applied yet) is refused first, with
-- "VERSION_MISMATCH: apply sql/zella_stripe_owner_pay.sql first". Re-running owner-pay after this file refuses
-- (VERSION_MISMATCH), as does owner-pay's rollback (ROLLBACK_DRIFT): roll this file back first.
-- Version guard (DB-3): each function must be the version this file was written against (md5 below) or this file's;
-- originals archived in zella_function_archive; otherwise VERSION_MISMATCH and nothing changes. Safe to run twice.
-- Verify: tests/pack_90_days/run.sh and tests/billing_migration_order/run.sh. Rollback:
-- sql/rollback/zella_pack_90_days_rollback.sql (restores all seven exactly, zella_stripe_on_payment_intent_succeeded as
-- owner-pay made it; no balance is touched).
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock: one apply or rollback of the chain at a time (docs/admin/DEPLOY_ORDER.md)

create or replace function pg_temp.zella_pack_90_swap(p_sig text, p_old text, p_new text, p_n integer) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure);
begin
  if position(p_new in d) > 0 then return; end if;
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> p_n then raise exception 'VERSION_MISMATCH: % block not found % times', p_sig, p_n; end if;
  execute replace(d, p_old, p_new);
end $$;

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_billing_open_period(uuid,timestamp with time zone)": ["dce27cbd2cfe259a70a90efa90409cac", "e51672cac7a4010b975cd18a2dc9883b"],
    "public.zella_billing_rollover_reconcile(uuid)": ["8e20984cd47f0c0cbeefe3f5ad701bc3", "d804012329674f80e20933faabe5bfef"],
    "public.zella_usage_consume(uuid,text,numeric,text,text,uuid,text,timestamp with time zone)": ["9a331214b097b85959f52ce2101331b8", "522bc45f2434295ccbac3a5349ddfd63"],
    "public.zella_billing_balance(uuid,text,timestamp with time zone)": ["fdacda5d24f57e37a469b2914cc3d3cd", "4835317434f67e23be6e042bb3f5cb43"],
    "public.zella_admin_pack_grant(uuid,text,text,text)": ["2fda8ccffab3bf61fd3846e9a0087636", "a514d4797c0cf1d582ffb3ad71ed071b"],
    "public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)": ["aa9d3e91554cb0a8286017c849a982c1", "ae20513290c73158f4bf1f822edcc29f"],
    "public.zella_billing_overview(uuid)": ["60ff47ecb6c23b6bd7b82f0009096b34", "60ace1d47f5cf0701d64447deef81b87"]
  }';
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  -- the owner's order (4 Dec 2026): owner-pay first, then this file on top of its version of the shared function
  if to_regprocedure('public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)') is not null
     and md5(pg_get_functiondef('public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)'::regprocedure)) = 'e7a39b17547fe5eefda25aa12c7fc0d2' then
    raise exception 'VERSION_MISMATCH: apply sql/zella_stripe_owner_pay.sql first (this file builds on its version of zella_stripe_on_payment_intent_succeeded)';
  end if;
  for s in select jsonb_object_keys(known) loop   -- every function checked before any is changed
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_pack_90_days', s, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (apply % first)', s,
        case when s like 'public.zella_stripe_on_payment_intent_succeeded(%' then 'sql/zella_stripe_owner_pay.sql' else 'sql/zella_rollover_minutes_cap.sql' end;
    end if;
  end loop;
end $$;

-- P9: whole function (open the month, grant balances, carry plan minutes and continue packs)
create or replace function public.zella_billing_open_period(p_business_id uuid, p_at timestamp with time zone)
 RETURNS billing_periods
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare bnd jsonb; pbnd jsonb; s jsonb := public.zella_billing_settings(); p public.billing_periods; b public.business_plans; prev public.billing_periods;
        r text; q numeric; x record; pb public.business_plans; v_from timestamptz;
begin
  if p_business_id is null or p_at is null then return null; end if;
  bnd := public.zella_billing_period_bounds(p_business_id, p_at);
  if bnd is null then
    -- not the current paid or trial window: an event that happened in an earlier period is counted in that period
    -- (for example a call that ended just before the monthly charge and was processed after it)
    select * into p from public.billing_periods where business_id = p_business_id and period_start <= p_at and p_at < period_end
     order by period_start desc limit 1 for update;
    return p;
  end if;
  v_from := (bnd ->> 'from')::timestamptz;
  select * into p from public.billing_periods where business_id = p_business_id and period_start = v_from for update;
  if p.id is not null then return p; end if;
  b := public.zella_billing_plan_at(p_business_id, v_from);
  if b.id is null then return null; end if;
  -- locks always go from the earlier period to the later one (here and in zella_usage_consume), so they never deadlock.
  -- The previous month is opened first when it was part of the same paid year but nothing happened in it, so its
  -- unused minutes still roll over; a gap between subscriptions has no previous window and gives no rollover.
  if not (bnd ->> 'trial')::boolean then
    select * into prev from public.billing_periods where business_id = p_business_id and period_end = v_from and not is_trial
     order by period_start desc limit 1 for update;
    if prev.id is null then
      pbnd := public.zella_billing_period_bounds(p_business_id, v_from - interval '1 microsecond');
      if pbnd is not null and (pbnd ->> 'to')::timestamptz = v_from and not (pbnd ->> 'trial')::boolean then
        prev := public.zella_billing_open_period(p_business_id, v_from - interval '1 microsecond');
      end if;
    end if;
  end if;
  insert into public.billing_periods (business_id, subscription_id, business_plan_id, period_start, period_end, is_trial)
  values (p_business_id, (bnd ->> 'subscription_id')::uuid, b.id, v_from, (bnd ->> 'to')::timestamptz, (bnd ->> 'trial')::boolean)
  on conflict (business_id, period_start) do nothing returning * into p;
  if p.id is null then
    select * into p from public.billing_periods where business_id = p_business_id and period_start = v_from for update;
    return p;
  end if;
  -- new period: grant its balances (only the transaction that created it gets here)
  foreach r in array array['minutes', 'texts', 'emails'] loop
    q := case when p.is_trial then (s ->> ('trial_' || r))::numeric
              else case r when 'minutes' then b.minutes when 'texts' then b.texts else b.emails end end;
    if q > 0 then
      insert into public.allowance_buckets (business_id, period_id, resource, kind, granted, expires_at) values (p_business_id, p.id, r, 'plan', q, p.period_end);
    end if;
    if not p.is_trial and r <> 'minutes' and floor(q * (s ->> 'buffer_percent')::numeric / 100) > 0 then
      insert into public.allowance_buckets (business_id, period_id, resource, kind, granted, expires_at)
      values (p_business_id, p.id, r, 'buffer', floor(q * (s ->> 'buffer_percent')::numeric / 100), p.period_end);
    end if;
  end loop;
  if not p.is_trial and prev.id is not null then
    select * into pb from public.business_plans where id = prev.business_plan_id;
    -- P7: only the plan's own minutes roll over: up to 20% of the lower plan's minutes, for one month
    for x in
      select k.granted - k.used as unused, floor(least(pb.minutes, b.minutes) * (s ->> 'rollover_percent')::numeric / 100) as cap
        from public.allowance_buckets k where k.period_id = prev.id and k.resource = 'minutes' and k.kind = 'plan'
    loop
      if least(x.unused, x.cap) > 0 then
        insert into public.allowance_buckets (business_id, period_id, resource, kind, pack_purchase_id, granted, expires_at)
        values (p_business_id, p.id, 'minutes', 'rollover', null, least(x.unused, x.cap), p.period_end);
      end if;
    end loop;
    -- P9: a pack lasts 90 days from purchase and never rolls over: what is left of it stays a pack, with the same end
    -- /* zella_pack_90_days */
    for x in
      select k.resource, k.pack_purchase_id, k.granted - k.used as unused, k.expires_at
        from public.allowance_buckets k where k.period_id = prev.id and k.kind = 'pack' and k.expires_at > p.period_start and k.granted > k.used
    loop
      insert into public.allowance_buckets (business_id, period_id, resource, kind, pack_purchase_id, granted, expires_at)
      values (p_business_id, p.id, x.resource, 'pack', x.pack_purchase_id, x.unused, x.expires_at);
    end loop;
  end if;
  return p;
end $function$;

create or replace function public.zella_billing_rollover_reconcile(p_period_id uuid) returns integer
language plpgsql security definer set search_path = public as $$
-- the next period's carried balances follow what is really unused in the earlier one, both ways: late usage there
-- lowers them (never below what was already used from them), a give-back raises them again (up to the cap), and a
-- bucket that went to zero comes back. Plan minutes roll over up to 20% of the lower plan's minutes (P7); what is left
-- of a pack continues as the same pack until its 90-day end (P9). Called with the earlier period locked; locks the next.
declare p public.billing_periods; n public.billing_periods; pb public.business_plans; nb public.business_plans;
        s jsonb := public.zella_billing_settings(); x record; v_new numeric; c integer := 0;
begin
  select * into p from public.billing_periods where id = p_period_id;
  if p.id is null or p.is_trial then return 0; end if;
  select * into n from public.billing_periods where business_id = p.business_id and period_start = p.period_end and not is_trial for update;
  if n.id is null then return 0; end if;
  select * into pb from public.business_plans where id = p.business_plan_id;
  select * into nb from public.business_plans where id = n.business_plan_id;
  for x in
    select k.kind, k.resource, k.pack_purchase_id, k.expires_at, rb.id as rid, rb.granted, rb.used,
           case when k.kind = 'plan' then greatest(0, least(k.granted - k.used, floor(least(pb.minutes, nb.minutes) * (s ->> 'rollover_percent')::numeric / 100)))
                when k.expires_at > n.period_start then greatest(0, k.granted - k.used) else 0 end as should
      from public.allowance_buckets k
      left join public.allowance_buckets rb on rb.period_id = n.id and rb.resource = k.resource
           and rb.kind = case when k.kind = 'plan' then 'rollover' else 'pack' end
           and rb.pack_purchase_id is not distinct from k.pack_purchase_id
     where k.period_id = p.id and ((k.kind = 'plan' and k.resource = 'minutes') or k.kind = 'pack')
     for update of k
  loop
    if x.rid is null then
      continue when x.should <= 0;
      insert into public.allowance_buckets (business_id, period_id, resource, kind, pack_purchase_id, granted, expires_at)
      values (p.business_id, n.id, x.resource, case when x.kind = 'plan' then 'rollover' else 'pack' end, x.pack_purchase_id, x.should,
              case when x.kind = 'plan' then n.period_end else x.expires_at end);
      c := c + 1;
      continue;
    end if;
    v_new := greatest(x.should, x.used);
    continue when v_new = x.granted;
    if v_new <= 0 then delete from public.allowance_buckets where id = x.rid;
    else update public.allowance_buckets set granted = v_new where id = x.rid; end if;
    c := c + 1;
  end loop;
  return c;
end $$;

do $$ begin
  perform pg_temp.zella_pack_90_swap('public.zella_usage_consume(uuid,text,numeric,text,text,uuid,text,timestamp with time zone)',
    E'       and (b.kind <> ''buffer'' or p_message_kind = ''appointment'')\n',
    E'       and (b.kind <> ''buffer'' or p_message_kind = ''appointment'')\n'
    || E'       and (b.kind <> ''pack'' or b.expires_at > coalesce(p_at, now()))   /* zella_pack_90_days: P9 */\n', 1);
  perform pg_temp.zella_pack_90_swap('public.zella_billing_balance(uuid,text,timestamp with time zone)',
    E'select coalesce(sum(granted) filter (where kind <> ''buffer''), 0),',
    E'select coalesce(sum(case when kind = ''pack'' and expires_at <= p_at then used else granted end) filter (where kind <> ''buffer''), 0) /* zella_pack_90_days */,', 1);
  perform pg_temp.zella_pack_90_swap('public.zella_admin_pack_grant(uuid,text,text,text)',
    E'p.period_end', E'(v.purchased_at + interval ''90 days'') /* P9 */', 3);
  perform pg_temp.zella_pack_90_swap('public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)',
    E'per.period_end', E'(p.purchased_at + interval ''90 days'') /* P9 */', 2);
  perform pg_temp.zella_pack_90_swap('public.zella_billing_overview(uuid)',
    E'''rollover_if_unused'', case when c.resource = ''minutes'' then floor(c.quantity * (public.zella_billing_settings() ->> ''rollover_percent'')::numeric / 100) else 0 end)',
    E'''rollover_if_unused'', 0, ''valid_days'', 90) /* zella_pack_90_days: P9 */', 1);
end $$;

do $$
declare s text;
  done constant jsonb := '{
    "public.zella_billing_open_period(uuid,timestamp with time zone)": "e51672cac7a4010b975cd18a2dc9883b",
    "public.zella_billing_rollover_reconcile(uuid)": "d804012329674f80e20933faabe5bfef",
    "public.zella_usage_consume(uuid,text,numeric,text,text,uuid,text,timestamp with time zone)": "522bc45f2434295ccbac3a5349ddfd63",
    "public.zella_billing_balance(uuid,text,timestamp with time zone)": "4835317434f67e23be6e042bb3f5cb43",
    "public.zella_admin_pack_grant(uuid,text,text,text)": "a514d4797c0cf1d582ffb3ad71ed071b",
    "public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)": "ae20513290c73158f4bf1f822edcc29f",
    "public.zella_billing_overview(uuid)": "60ace1d47f5cf0701d64447deef81b87"
  }';
begin
  for s in select jsonb_object_keys(done) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> done ->> s then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
  end loop;
end $$;

commit;
