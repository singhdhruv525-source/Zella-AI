-- Zella Voice: an add-on paid for at sign-up switches on, and stopping it stops its bill (found with audit S1, 22 Dec 2026;
-- docs/PAYMENTS_ARCHITECTURE.md §6.1a). The first payment and every renewal charged for it, but nothing was written to business_addons,
-- the record its features and limits come from, so the customer paid and got nothing. This file:
--   1. When the first payment is captured (only after the approval), records each paid add-on once in business_addons, marked as
--      billed by Stripe (checkout_addon_id). The same capture again records nothing.
--   2. Stopping one (the business page, or a plan that includes it or doesn't offer it) takes its item off the Stripe subscription
--      without a refund: it is paid to the period's end. Our record gets its end only when Stripe confirms, so we never stop
--      something Stripe still bills. A definite refusal puts the record back with one alert; no clear answer is held with one
--      alert (sql/zella_stripe_retry_hold.sql) and the add-on goes on until a person, or Stripe's own next event, settles it.
--      A switch to a smaller plan waiting in a Stripe schedule: the schedule is sent again without the item. Anything else
--      changing the subscription, or a period paid for in advance: it waits for that.
--      Changing one's mind: a command not sent yet is taken back; one being sent is answered first, then the last choice is sent.
--      stripe_want is the choice and stripe_on what Stripe last confirmed; zella_addon_stripe_next sends the difference.
--   3. The first payment refunded in full, or the subscription ended: none is left.
--   4. The renewal page and the schedules (zella_renewal_stripe_items, zella_schedule_phases) leave out what was taken off.
-- Quantities of such an add-on can't be changed (ADDON_STRIPE_BILLED). Adds five columns to business_addons.
-- Needs sql/zella_stripe_retry_hold.sql (before this). Read committed only, under the zella_schema_change and
-- zella_billing_chain locks. Safe to run twice. Rollback: sql/rollback/zella_signup_addons_recorded_rollback.sql. Tests:
-- tests/signup_addons_recorded/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));

-- the version before this file first, this file's second; anything else is refused
do $$
declare s text; d text; a_txt text; a_md5 text; v_have boolean; m constant text := 'zella_signup_addons_recorded';
  known constant jsonb := '{
    "public.zella_stripe_grant_signup_capture(billing_events,jsonb,billing_stripe_links)": ["ff1def611d212df1c840b121bef6428b", "3823d2644aa112e3236efc6cd9bb6ddd"],
    "public.zella_stripe_after_signup_subscription(billing_outbox)": ["9d1fb05420fdc2de62bd370fb73af514", "7971b90062311d3838c43107206931a3"],
    "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": ["862950b5848204451a4823a0bee162ce", "ed3c1a776bb98a4cf765e0978f75f70a"],
    "public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)": ["d4f0058bd7d79070309a254d47420a46", "5a5117ddf8049d6ccfea99754e6deaae"],
    "public.zella_renewal_stripe_items(uuid)": ["c795c205e006fb53c7e627d8b9493e45", "0875117eda0632a562d8ee6fae912d3c"],
    "public.zella_schedule_phases(uuid,jsonb,text,text,text,text,boolean)": ["ef61a82f0a0a8512828e2bf8f951245d", "3cf976699a62a8886b52598de0402522"],
    "public.zella_admin_business_addons_set(uuid,jsonb,text,text)": ["0cdd4ee32d8493802cf3e155e8686fff", "c0788e2e97fed043a9eec80d38065a5c"],
    "public.zella_admin_setup_save_addons(uuid,jsonb,text)": ["7f16f8e4b06e980372abc48aa863ff61", "5eea378fee469f0b71dbc00c120317e0"],
    "public.zella_business_addons_plan_trg()": ["51a593c361f170a895aede4a1e3a7209", "c52ac7f49e4d1d2c5fe64c0f646b37af"],
    "public.zella_plan_change_restore(uuid)": ["9c5bdc3a89c305ca8d6504aa913befac", "bc2746a225c81356948da6b799daa726"]
  }';
  owned constant jsonb := '{
    "public.zella_addon_stripe_price(uuid)": "e30bf3178efaa132f55a2a01f7979459",
    "public.zella_addon_paid_until(uuid)": "3411fccc9334ddee316f26b22b5c6bfd",
    "public.zella_addon_paid_ahead(uuid,text)": "dfd626a4cad879c6ffcc1e0ce6846517",
    "public.zella_addon_leaving(uuid)": "b7826a8444b5d596fc7d16ff9fa12c58",
    "public.zella_addon_stripe_audit(business_addons,text,jsonb)": "e26ddff3ac80c8ad291085e92183b825",
    "public.zella_signup_addons_record(uuid)": "89c62712a0c2e49ac53357f6fad8ee6e",
    "public.zella_addon_stripe_next(uuid)": "dac13abf602336a2040c8a5c3ba2cd05",
    "public.zella_addon_stripe_want(uuid,boolean,text)": "3686cf49c6a74211e5870f4b9b0a783d",
    "public.zella_addon_billed_change(business_addons,integer)": "a97781d2cb0d579deb2519b85881a5f3",
    "public.zella_addon_stripe_off(uuid,jsonb)": "e60e2ac21288f252c79344c12070a550",
    "public.zella_addon_stripe_back(uuid,text)": "045e2d25eda773226c47baab06cc5bfa",
    "public.zella_stripe_after_addon_end(billing_outbox)": "8b4233808740a21fd4bfac1072b7687c",
    "public.zella_stripe_after_addon_schedule(billing_outbox)": "9e1e45b67adeb2258152c50d540601f7",
    "public.zella_stripe_after_addon_resume(billing_outbox)": "1b3ea15a3c8ff0fb78cb2744896dd1b2",
    "public.zella_addon_gone_already(billing_outbox)": "145a09c0bd9c5a72ad565d49a44f813e",
    "public.zella_stripe_failed_addon_end(billing_outbox)": "76a7d46eaaff66358b4379322638209a",
    "public.zella_stripe_failed_addon_schedule(billing_outbox)": "8ffcecfef2fd149ce1efb9e1d82604b4",
    "public.zella_stripe_failed_addon_resume(billing_outbox)": "ea54d07ef92b9d5057549766dd3e55c5",
    "public.zella_addon_items_seen(uuid,jsonb)": "369ea8dae935171cffdf5533f50a7fbf",
    "public.zella_signup_addons_refund_trg()": "b4b53709d35666ec38a92f668b17d448",
    "public.zella_signup_addons_ended_trg()": "928abc8753199f4b4a7395ebc3cdd1ae"
  }';
begin
  if to_regprocedure('public.zella_stripe_cancel_resume(uuid)') is null
     or not exists (select 1 from public.zella_function_archive where migration = 'zella_stripe_retry_hold') or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_stripe_retry_hold.sql first';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    select md5(a.definition), a.definition_md5 into a_txt, a_md5 from public.zella_function_archive a where a.migration = m and a.signature = s;
    v_have := found;
    if md5(d) = known -> s ->> 0 then
      if v_have and (a_txt is distinct from md5(d) or a_md5 is distinct from md5(d)) then
        raise exception 'VERSION_MISMATCH: an archive row of % is already there and is not its live version (migration %)', s, m;
      end if;
      if not v_have then insert into public.zella_function_archive (migration, signature, definition, definition_md5) values (m, s, d, md5(d)); end if;
    elsif md5(d) = known -> s ->> 1 then
      if not v_have or a_txt is distinct from known -> s ->> 0 or a_md5 is distinct from known -> s ->> 0 then
        raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or changed', s;
      end if;
    else
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (md5 %)', s, md5(d);
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;
set local lock_timeout = '2s';

-- ---------------------------------------------------------------------------------------------------------------
-- 1. the marks
-- ---------------------------------------------------------------------------------------------------------------
alter table public.business_addons add column if not exists checkout_addon_id uuid references public.billing_checkout_plan_addons(id),
  add column if not exists stripe_on boolean, add column if not exists stripe_want boolean, add column if not exists stripe_item text,
  add column if not exists stripe_version integer not null default 0;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'business_addons_stripe_check' and conrelid = 'public.business_addons'::regclass) then
    alter table public.business_addons add constraint business_addons_stripe_check
      check ((checkout_addon_id is null) = (stripe_on is null) and (checkout_addon_id is null) = (stripe_want is null) and (stripe_item is null or stripe_item ~ '^si_[A-Za-z0-9_]{1,250}$'));
  end if;
end $$;
create unique index if not exists business_addons_checkout_addon_idx on public.business_addons (checkout_addon_id) where checkout_addon_id is not null;
comment on column public.business_addons.checkout_addon_id is 'Paid at sign-up and billed by Stripe with the plan: the line of the sign-up checkout. Empty: not billed by Stripe.';
comment on column public.business_addons.stripe_on is 'Billed by Stripe with the plan, as Stripe last confirmed (only with checkout_addon_id).';
comment on column public.business_addons.stripe_want is 'Whether it should be on the next Stripe bill; where it differs from stripe_on, a command is sent or waiting.';
comment on column public.business_addons.stripe_item is 'Its Stripe subscription item (si_...).';
comment on column public.business_addons.stripe_version is 'Counts the choices, one Stripe command for each.';

-- ---------------------------------------------------------------------------------------------------------------
-- 2. reading them (server only)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_addon_stripe_price(p_checkout_addon uuid) returns text
language sql stable security definer set search_path = public as $$
  select k.stripe_id from public.billing_stripe_links k where k.kind = 'price' and k.local_kind = 'plan_addon_price' and k.local_id = p_checkout_addon limit 1;
$$;
-- the end of what is paid for
create or replace function public.zella_addon_paid_until(p_business_id uuid) returns timestamptz
language sql stable security definer set search_path = public as $$
  select coalesce((select s.current_period_end from public.subscriptions s where s.business_id = p_business_id), public.zella_business_addons_period_end(p_business_id));
$$;
-- a renewal paid in advance that counted this price, not begun yet or its plan switch still on its way: Stripe's invoice for it
-- must come to what was paid, so the item stays until then
create or replace function public.zella_addon_paid_ahead(p_business_id uuid, p_price text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.renewal_checkouts r where r.business_id = p_business_id and r.status = 'paid'
                   and (r.period_start > now() or (r.plan_change and r.change_status = 'pending'))
                   and r.other_items @> jsonb_build_array(jsonb_build_object('price', p_price)));
$$;
-- taken off, or on its way off: not sold any more, never put back by a schedule
create or replace function public.zella_addon_leaving(p_checkout_addon uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.business_addons a where a.checkout_addon_id = p_checkout_addon and not a.stripe_want
                   and (not a.stripe_on or not public.zella_addon_paid_ahead(a.business_id, public.zella_addon_stripe_price(p_checkout_addon))));
$$;
create or replace function public.zella_addon_stripe_audit(a public.business_addons, p_action text, p_more jsonb default '{}'::jsonb) returns void
language sql security definer set search_path = public as $$
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (a.business_id, auth.uid(), p_action, 'business_addon', a.id, jsonb_build_object('code', a.addon_code, 'quantity', a.quantity, 'stop_at', a.stop_at) || coalesce(p_more, '{}'::jsonb));
$$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. recorded once, when the first payment is captured
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_signup_addons_record(p_checkout_id uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare x public.billing_checkout_plan_addons; a public.business_addons; n integer := 0;
begin
  for x in select * from public.billing_checkout_plan_addons where checkout_id = p_checkout_id order by addon_code loop
    if exists (select 1 from public.business_addons where checkout_addon_id = x.id) then continue; end if;   -- recorded already
    -- one current row per add-on: one an admin chose in setup becomes this one, never a second
    update public.business_addons set status = 'active', starts_at = coalesce(starts_at, now()), quantity = greatest(quantity, x.quantity), stop_at = null,
           quantity_after_stop = null, stop_reason = null, checkout_addon_id = x.id, stripe_on = true, stripe_want = true, updated_at = now()
     where business_id = x.business_id and addon_code = x.addon_code and status <> 'stopped' returning * into a;
    if not found then
      insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status, starts_at, checkout_addon_id, stripe_on, stripe_want)
      values (x.business_id, x.catalog_version, x.addon_code, x.quantity, 'active', now(), x.id, true, true) returning * into a;
    end if;
    perform public.zella_addon_stripe_audit(a, 'billing.addon_paid_recorded', jsonb_build_object('checkout_id', p_checkout_id));
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. taking it off, and putting it back
-- ---------------------------------------------------------------------------------------------------------------
-- Sends what differs between the choice and Stripe, one command per choice. Asked again after every Stripe answer and event of the
-- business, so whatever it waits for is picked up.
create or replace function public.zella_addon_stripe_next(p_business_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare a public.business_addons; s public.subscriptions; c public.billing_plan_changes; v_price text; v_phases jsonb;
begin
  if not exists (select 1 from public.business_addons where business_id = p_business_id and status = 'active' and stripe_on is distinct from stripe_want) then return; end if;
  select * into s from public.subscriptions where business_id = p_business_id and provider = 'stripe';
  if s.external_subscription_id is null or s.status in ('cancelled', 'expired', 'pending_payment') then return; end if;
  -- something else is changing the subscription, or a schedule's release is on its way: asked again when that is settled
  if exists (select 1 from public.billing_plan_changes p where p.subscription_id = s.id
               and (p.status = 'confirmed' or (p.status = 'preparing' and p.direction = 'down')
                    or (p.stripe_schedule_id is not null and p.status not in ('preparing', 'scheduled')
                        and coalesce(public.zella_schedule_release_state(array['release:' || p.id, 'schedule-done:' || p.id]),
                                     case when p.status = 'applied' and p.stripe_phase is not null then 'waiting' else 'done' end) <> 'done')))
     or exists (select 1 from public.renewal_checkouts r where r.business_id = p_business_id and r.stripe_schedule_id is not null
                  and coalesce(public.zella_schedule_release_state(array['renewal-release:' || r.id, 'schedule-done:' || r.id]), 'waiting') <> 'done')
     or exists (select 1 from public.billing_extra_lines x where x.business_id = p_business_id and x.status = 'confirmed') then return; end if;
  select * into c from public.billing_plan_changes p where p.subscription_id = s.id and p.status = 'scheduled' and p.stripe_schedule_id is not null order by p.created_at desc limit 1;
  for a in select * from public.business_addons where business_id = p_business_id and status = 'active' and stripe_on is distinct from stripe_want order by addon_code for update loop
    -- one on its way, or this choice's command is held for a person: never a second. Putting it back with no clear answer
    -- stops any later try too: it may be on the bill already, and a second would bill it twice
    if exists (select 1 from public.billing_outbox b where b.local_kind = 'business_addon' and b.local_id = a.id
                 and (b.status in ('pending', 'sending', 'retry_wait') or (b.status = 'held' and (b.idempotency_key ~ (':' || a.stripe_version || '$') or (b.kind = 'addon_resume' and not public.zella_stripe_refused(b)))))) then continue; end if;
    v_price := public.zella_addon_stripe_price(a.checkout_addon_id);
    if not a.stripe_want then
      if public.zella_addon_paid_ahead(p_business_id, v_price) then continue; end if;
      if c.id is not null then
        begin v_phases := public.zella_extra_schedule_phases(c);
        exception when raise_exception then
          if sqlerrm not like 'SCHEDULE_REFUSED:%' then raise; end if;
          if not exists (select 1 from public.platform_alerts where kind = 'signup_addon_stripe_failed' and dedupe_key = 'signup_addon:' || a.id and status <> 'resolved') then
            perform public.zella_platform_alert('signup_addon_stripe_failed', 'An add-on could not be taken off at Stripe',
              'A plan switch waits in a Stripe schedule and the add-on could not be taken out of it, so it still runs and is still billed. Not sent: ' || substr(sqlerrm, 19),
              'urgent', p_business_id, 'signup_addon:' || a.id, jsonb_build_object('business_addon_id', a.id));
          end if;
          continue;
        end;
        perform public.zella_billing_outbox_add(p_business_id, 'addon_schedule', 'addon_end:' || a.id || ':' || a.stripe_version, 'POST', '/v1/subscription_schedules/' || c.stripe_schedule_id,
          jsonb_build_object('end_behavior', 'release', 'proration_behavior', 'none', 'phases', v_phases), 'business_addon', a.id);
      elsif a.stripe_item is not null then   -- (not known yet: Stripe's next answer or event names it)
        -- paid to the period's end already: the item goes now, without a refund, and is on no later bill
        perform public.zella_billing_outbox_add(p_business_id, 'addon_end', 'addon_end:' || a.id || ':' || a.stripe_version, 'POST', '/v1/subscriptions/' || s.external_subscription_id,
          jsonb_build_object('items', jsonb_build_array(jsonb_build_object('id', a.stripe_item, 'deleted', true)), 'proration_behavior', 'none'), 'business_addon', a.id);
      end if;
    elsif c.id is null and v_price is not null and (a.stop_at is null or a.stop_at > now()) then
      -- back on before it ended: this period is paid, so nothing is charged now
      perform public.zella_billing_outbox_add(p_business_id, 'addon_resume', 'addon_resume:' || a.id || ':' || a.stripe_version, 'POST', '/v1/subscriptions/' || s.external_subscription_id,
        jsonb_build_object('items', jsonb_build_array(jsonb_build_object('price', v_price, 'quantity', (select x.quantity from public.billing_checkout_plan_addons x where x.id = a.checkout_addon_id))),
          'proration_behavior', 'none'), 'business_addon', a.id);
    end if;
  end loop;
end $$;

-- the choice: keep it (true) or take it off at the end of what is paid for (false)
create or replace function public.zella_addon_stripe_want(p_id uuid, p_want boolean, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare a public.business_addons;
begin
  select * into a from public.business_addons where id = p_id for update;
  if a.checkout_addon_id is null or a.status <> 'active' or a.stripe_want = p_want then return; end if;
  update public.business_addons set stripe_want = p_want, stripe_version = stripe_version + 1, stop_reason = case when p_want then null else p_reason end,
         updated_by = coalesce(auth.uid(), updated_by), updated_at = now() where id = a.id returning * into a;
  perform public.zella_addon_stripe_audit(a, case when p_want then 'billing.addon_keep_asked' else 'billing.addon_stop_asked' end,
    jsonb_strip_nulls(jsonb_build_object('reason', p_reason, 'paid_until', public.zella_addon_paid_until(a.business_id))));
  -- the other choice's command, if the worker hasn't taken it: never sent. One being sent is answered first, then followed
  update public.billing_outbox set status = 'cancelled', error = 'the choice changed before this was sent', updated_at = now()
   where local_kind = 'business_addon' and local_id = a.id and status = 'pending' and attempts = 0;
  perform public.zella_addon_stripe_next(a.business_id);
end $$;

-- a team member's change to an add-on Stripe bills: stop it, or keep it after all. Answers the change for the save's own list.
create or replace function public.zella_addon_billed_change(a public.business_addons, p_quantity integer) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_until timestamptz := public.zella_addon_paid_until(a.business_id);
begin
  if p_quantity = 0 then
    if not a.stripe_want then return '[]'::jsonb; end if;
    perform public.zella_addons_flag_limit(a.business_id, a.addon_code, a.quantity, 0, v_until);
    perform public.zella_addon_stripe_want(a.id, false, 'removed');
    return jsonb_build_array(jsonb_build_object('code', a.addon_code, 'from', a.quantity, 'to', 0, 'effective', 'period_end', 'at', v_until, 'billed_by_stripe', true));   -- so the page says when the paid period ends
  elsif p_quantity <> a.quantity then raise exception 'ADDON_STRIPE_BILLED' using detail = a.addon_code;
  elsif a.stripe_want then return '[]'::jsonb;
  end if;
  if exists (select 1 from public.billing_plan_changes c where c.business_id = a.business_id and c.status in ('preparing', 'confirmed', 'scheduled')) then
    raise exception 'ADDON_STOP_SENT' using detail = a.addon_code;
  end if;
  perform public.zella_addons_resolve_limit(a.business_id, a.addon_code, coalesce(a.stop_at, v_until));
  perform public.zella_addon_stripe_want(a.id, true);
  return jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('code', a.addon_code, 'from', a.quantity, 'to', a.quantity, 'effective', 'now', 'cancelled_stop_at', coalesce(a.stop_at, v_until))));
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. Stripe's answers
-- ---------------------------------------------------------------------------------------------------------------
-- taken off, as Stripe says (o: the subscription or the schedule it answered with): our record ends when what is paid for ends,
-- or now when the payment for this period was refunded in full
create or replace function public.zella_addon_stripe_off(p_id uuid, o jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a public.business_addons; s public.subscriptions; v_end timestamptz; v_unix numeric; v_refunded boolean;
begin
  select * into a from public.business_addons where id = p_id for update;
  if a.id is null or a.status <> 'active' or not a.stripe_on then return; end if;
  select * into s from public.subscriptions where business_id = a.business_id;
  v_unix := coalesce((select max((i ->> 'current_period_end')::numeric) from jsonb_array_elements(case when jsonb_typeof(o #> '{items,data}') = 'array' then o #> '{items,data}' else '[]'::jsonb end) i),
                     (o #>> '{current_phase,end_date}')::numeric);
  v_end := greatest(s.current_period_end, to_timestamp(v_unix));   -- the later: Stripe may have billed a new period meanwhile
  v_refunded := exists (select 1 from public.payments p where p.business_id = a.business_id and p.status = 'refunded' and p.metadata ->> 'kind' = 'signup_first_period'
                          and p.metadata ->> 'checkout_id' = (select x.checkout_id::text from public.billing_checkout_plan_addons x where x.id = a.checkout_addon_id)
                          and p.paid_at >= s.current_period_start);
  if v_refunded or v_end is null or v_end <= now() then
    update public.business_addons set stripe_on = false, stripe_item = null, status = 'stopped', stopped_at = now(), stop_at = null, quantity_after_stop = null,
           stop_reason = coalesce(stop_reason, 'removed'), updated_at = now() where id = a.id returning * into a;
  else
    update public.business_addons set stripe_on = false, stripe_item = null, stop_at = v_end, quantity_after_stop = 0, stop_reason = coalesce(stop_reason, 'removed'),
           updated_at = now() where id = a.id returning * into a;
  end if;
  perform public.zella_resolve_platform_alerts('signup_addon_stripe_failed', a.business_id, 'signup_addon:' || a.id, 'Taken off at Stripe');
  perform public.zella_addon_stripe_audit(a, 'billing.addon_off_at_stripe', jsonb_build_object('stopped', a.status = 'stopped', 'refunded', v_refunded));
end $$;
create or replace function public.zella_addon_stripe_back(p_id uuid, p_item text) returns void
language plpgsql security definer set search_path = public as $$
declare a public.business_addons;
begin
  select * into a from public.business_addons where id = p_id for update;
  if a.id is null or a.stripe_on then return; end if;
  if a.status <> 'active' or a.stop_at <= now() then   -- it ended while Stripe was answering
    perform public.zella_platform_alert('signup_addon_stripe_failed', 'Stripe bills an add-on that has ended',
      'It was put back at Stripe after it had ended here. Take it off the subscription in Stripe by hand, or add it again.', 'urgent', a.business_id, 'signup_addon:' || a.id,
      jsonb_build_object('business_addon_id', a.id));
    return;
  end if;
  update public.business_addons set stripe_on = true, stripe_item = case when p_item ~ '^si_[A-Za-z0-9_]{1,250}$' then p_item end, stop_at = null, quantity_after_stop = null,
         stop_reason = case when stripe_want then null else stop_reason end, updated_at = now() where id = a.id returning * into a;
  perform public.zella_resolve_platform_alerts('signup_addon_stripe_failed', a.business_id, 'signup_addon:' || a.id, 'Back on at Stripe');
  perform public.zella_addon_stripe_audit(a, 'billing.addon_back_at_stripe');
end $$;

create or replace function public.zella_stripe_after_addon_end(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$ select public.zella_addon_stripe_off(r.local_id, r.response); $$;
create or replace function public.zella_stripe_after_addon_schedule(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$ select public.zella_addon_stripe_off(r.local_id, r.response); $$;
create or replace function public.zella_stripe_after_addon_resume(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$
  select public.zella_addon_stripe_back(r.local_id, (select i ->> 'id' from jsonb_array_elements(coalesce(r.response #> '{items,data}', '[]'::jsonb)) i
    where i #>> '{price,id}' = r.body #>> '{items,0,price}' limit 1));
$$;

-- the item is gone already (a person took it off, or a schedule did): that is the end asked for. Stripe says "No subscription item
-- with this ID (si_...) on the subscription." (sandbox, 22 Dec 2026)
create or replace function public.zella_addon_gone_already(r public.billing_outbox) returns boolean
language sql immutable set search_path = public as $$
  select coalesce(r.kind = 'addon_end' and public.zella_stripe_refused(r) and r.error ~* '(no subscription item with this id|no such subscription.?item)', false);
$$;
-- a definite refusal: the record goes on as Stripe has it, and a person is told once. The choice changed while it was being
-- sent: the refusal no longer matters (settled, no alert), the latest choice goes on. No clear answer: nothing is assumed.
create or replace function public.zella_stripe_failed_addon_end(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare a public.business_addons; v_back boolean := r.kind = 'addon_resume';
begin
  if not public.zella_stripe_refused(r) then return; end if;
  if public.zella_addon_gone_already(r) then
    perform public.zella_addon_stripe_off(r.local_id, '{}'::jsonb);
    perform public.zella_addon_stripe_next(r.business_id);
    return;
  end if;
  if exists (select 1 from public.business_addons x where x.id = r.local_id and r.idempotency_key !~ (':' || x.stripe_version || '$')) then
    update public.billing_outbox set status = 'cancelled', updated_at = now() where id = r.id;
    perform public.zella_addon_stripe_next(r.business_id);
    return;
  end if;
  update public.business_addons set stripe_want = stripe_on, stop_reason = case when v_back then 'removed' end, updated_at = now()
   where id = r.local_id and status = 'active' and stripe_want is distinct from stripe_on returning * into a;
  perform public.zella_platform_alert('signup_addon_stripe_failed',
    case when v_back then 'An add-on could not be put back on at Stripe' else 'An add-on could not be taken off at Stripe' end,
    'Stripe refused it (' || coalesce(r.response ->> 'code', r.response ->> 'type', 'no code') || '). ' ||
      case when v_back then 'It still ends on the day set before and isn''t billed after it.' else 'It still runs and is still billed. Check the subscription in Stripe, then stop it again.' end,
    'urgent', r.business_id, 'signup_addon:' || r.local_id, jsonb_build_object('business_addon_id', r.local_id, 'outbox_id', r.id));
  if a.id is not null then perform public.zella_addon_stripe_audit(a, 'billing.addon_stripe_refused', jsonb_build_object('kind', r.kind)); end if;
end $$;
create or replace function public.zella_stripe_failed_addon_schedule(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$ select public.zella_stripe_failed_addon_end(r); $$;
create or replace function public.zella_stripe_failed_addon_resume(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$ select public.zella_stripe_failed_addon_end(r); $$;

-- the subscription as Stripe has it (its answer when made, and each of its events): the items' ids, and what a command with no clear
-- answer really did
create or replace function public.zella_addon_items_seen(p_business_id uuid, o jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare a public.business_addons; i jsonb; b record; v_end boolean; v_back boolean;
begin
  if jsonb_typeof(o #> '{items,data}') is distinct from 'array' or o #> '{items,data}' = '[]'::jsonb or o ->> 'status' in ('canceled', 'incomplete_expired') then return; end if;
  for a in select * from public.business_addons where business_id = p_business_id and checkout_addon_id is not null and status = 'active' order by addon_code for update loop
    i := (select it from jsonb_array_elements(o #> '{items,data}') it where coalesce(it #>> '{price,id}', it ->> 'price') = public.zella_addon_stripe_price(a.checkout_addon_id) limit 1);
    if i is not null and i ->> 'id' ~ '^si_[A-Za-z0-9_]{1,250}$' and a.stripe_item is distinct from i ->> 'id' then
      update public.business_addons set stripe_item = i ->> 'id', updated_at = now() where id = a.id;
    end if;
    if exists (select 1 from public.billing_outbox x where x.local_kind = 'business_addon' and x.local_id = a.id and x.status in ('pending', 'sending', 'retry_wait')) then continue; end if;
    if i is null and coalesce((o #>> '{items,has_more}')::boolean, false) then continue; end if;
    -- a command with no clear answer counts even when the choice changed since: zella_addon_stripe_next then sends the latest one
    select coalesce(bool_or(x.kind <> 'addon_resume'), false), coalesce(bool_or(x.kind = 'addon_resume'), false) into v_end, v_back
      from public.billing_outbox x where x.local_kind = 'business_addon' and x.local_id = a.id and x.status = 'held' and not public.zella_stripe_refused(x);
    if a.stripe_on and i is null and (not a.stripe_want or v_end) then perform public.zella_addon_stripe_off(a.id, o);
    elsif not a.stripe_on and i is not null and (a.stripe_want or v_back) then perform public.zella_addon_stripe_back(a.id, i ->> 'id');
    elsif a.stripe_want and a.stripe_on and i is null then
      if not exists (select 1 from public.platform_alerts where kind = 'signup_addon_stripe_failed' and dedupe_key = 'signup_addon:' || a.id and status <> 'resolved') then
        perform public.zella_platform_alert('signup_addon_stripe_failed', 'An add-on runs but Stripe doesn''t bill it',
          'It isn''t on the Stripe subscription any more, though nobody stopped it here. Put it back in Stripe, or stop it on the business page.', 'urgent', p_business_id,
          'signup_addon:' || a.id, jsonb_build_object('business_addon_id', a.id));
      end if;
      continue;
    else continue;
    end if;
    -- a held command of this add-on is answered now: settled, so it stops no later choice
    for b in select x.id from public.billing_outbox x where x.local_kind = 'business_addon' and x.local_id = a.id and x.status = 'held' loop
      update public.billing_outbox set status = 'cancelled', updated_at = now() where id = b.id;
      perform public.zella_resolve_platform_alerts('billing_outbox_held', p_business_id, 'billing_outbox:' || b.id, 'Stripe''s subscription shows it was done');
    end loop;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. refunded, or the subscription over: none is left
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_signup_addons_refund_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.zella_addon_stripe_want(a.id, false, 'removed') from public.business_addons a join public.billing_checkout_plan_addons x on x.id = a.checkout_addon_id
   where a.business_id = new.business_id and a.status = 'active' and x.checkout_id::text = new.metadata ->> 'checkout_id'
     and new.paid_at >= (select s.current_period_start from public.subscriptions s where s.business_id = new.business_id);
  return null;
end $$;
drop trigger if exists zella_signup_addons_refunded on public.payments;
create trigger zella_signup_addons_refunded after update of status on public.payments for each row
  when (new.status = 'refunded' and old.status is distinct from 'refunded' and new.metadata ->> 'kind' = 'signup_first_period') execute function public.zella_signup_addons_refund_trg();

create or replace function public.zella_signup_addons_ended_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare a public.business_addons;
begin
  for a in select * from public.business_addons where business_id = new.business_id and checkout_addon_id is not null and status <> 'stopped' for update loop
    update public.business_addons set status = 'stopped', stopped_at = now(), stop_at = null, quantity_after_stop = null, stop_reason = coalesce(stop_reason, 'removed'),
           stripe_on = false, stripe_want = false, stripe_item = null, updated_at = now() where id = a.id returning * into a;
    update public.billing_outbox set status = 'cancelled', updated_at = now() where local_kind = 'business_addon' and local_id = a.id and status = 'pending' and attempts = 0;
    perform public.zella_addon_stripe_audit(a, 'billing.addon_ended_with_plan', jsonb_build_object('subscription_status', new.status));
  end loop;
  return null;
end $$;
drop trigger if exists zella_signup_addons_ended on public.subscriptions;
create trigger zella_signup_addons_ended after update of status on public.subscriptions for each row
  when (new.status in ('cancelled', 'expired') and old.status is distinct from new.status) execute function public.zella_signup_addons_ended_trg();

-- ---------------------------------------------------------------------------------------------------------------
-- 7. where the rest of the billing code meets them (each text found exactly once, or the file stops)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function pg_temp.zella_patch(p_sig text, p_from text, variadic p_edits text[]) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure); n int := 1;
begin
  if md5(d) <> p_from then return; end if;   -- this file's version already (the guard above accepted nothing else)
  while n < array_length(p_edits, 1) loop
    if (length(d) - length(replace(d, p_edits[n], ''))) / length(p_edits[n]) <> 1 then
      raise exception 'VERSION_MISMATCH: % does not have the expected text once (edit %)', p_sig, (n + 1) / 2;
    end if;
    d := replace(d, p_edits[n], p_edits[n + 1]); n := n + 2;
  end loop;
  execute d;
end $$;
-- the capture: recorded in the same transaction as the payment
select pg_temp.zella_patch('public.zella_stripe_grant_signup_capture(billing_events,jsonb,billing_stripe_links)', 'ff1def611d212df1c840b121bef6428b',
  $a$update public.billing_checkouts set status = 'paid', updated_at = now() where id = c.id;
$a$,
  $b$update public.billing_checkouts set status = 'paid', updated_at = now() where id = c.id;
  perform public.zella_signup_addons_record(c.id);
$b$);
select pg_temp.zella_patch('public.zella_stripe_after_signup_subscription(billing_outbox)', '9d1fb05420fdc2de62bd370fb73af514',
  $a$  perform public.zella_signup_job_step(a.id, 'payment', 'done');
$a$,
  $b$  perform public.zella_addon_items_seen(r.business_id, r.response);
  perform public.zella_signup_job_step(a.id, 'payment', 'done');
$b$);
-- every event of the subscription, and every answer: what waited is looked at again
select pg_temp.zella_patch('public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)', '862950b5848204451a4823a0bee162ce',
  $a$update public.billing_events set business_id = l.business_id, subscription_id = s.id where id = e.id;
$a$,
  $b$perform public.zella_addon_items_seen(l.business_id, o);
  perform public.zella_addon_stripe_next(l.business_id);
  update public.billing_events set business_id = l.business_id, subscription_id = s.id where id = e.id;
$b$);
select pg_temp.zella_patch('public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)', 'd4f0058bd7d79070309a254d47420a46',
  $a$zella_stripe_cancel_resume(r.business_id); end if;   -- a paid plan change moved on
    return 'sent';$a$,
  $b$zella_stripe_cancel_resume(r.business_id); end if;   -- a paid plan change moved on
    perform public.zella_addon_stripe_next(r.business_id);
    return 'sent';$b$,
  $a$if public.zella_schedule_released_already(r) then return 'held'; end if;$a$,
  $b$if public.zella_schedule_released_already(r) or public.zella_addon_gone_already(r)
     or (r.local_kind = 'business_addon' and exists (select 1 from public.billing_outbox x where x.id = r.id and x.status = 'cancelled')) then return 'held'; end if;$b$);
-- what Stripe bills beside the plan, and the schedules: without what was taken off
select pg_temp.zella_patch('public.zella_renewal_stripe_items(uuid)', 'c795c205e006fb53c7e627d8b9493e45',
  $a$       where a.business_id = p_business_id
$a$,
  $b$       where a.business_id = p_business_id and not public.zella_addon_leaving(a.id)
$b$);
select pg_temp.zella_patch('public.zella_schedule_phases(uuid,jsonb,text,text,text,text,boolean)', 'ef61a82f0a0a8512828e2bf8f951245d',
  $a$    if k.local_kind in ('extra_location_price', 'extra_phone_number_price') then$a$,
  $b$    if k.local_kind = 'plan_addon_price' and public.zella_addon_leaving(k.local_id) then continue; end if;   -- taken off: never put back
    if k.local_kind in ('extra_location_price', 'extra_phone_number_price') then$b$);
-- the business page and the setup step
select pg_temp.zella_patch('public.zella_admin_business_addons_set(uuid,jsonb,text,text)', '0cdd4ee32d8493802cf3e155e8686fff',
  $a$    if r.id is null then
      if q = 0 then continue; end if;$a$,
  $b$    if r.checkout_addon_id is not null then v_changes := v_changes || public.zella_addon_billed_change(r, q); continue; end if;   -- billed by Stripe
    if r.id is null then
      if q = 0 then continue; end if;$b$);
-- (the setup step saves the whole list: one left out may only be an old tab, so nothing paid for is ever stopped there)
select pg_temp.zella_patch('public.zella_admin_setup_save_addons(uuid,jsonb,text)', '7f16f8e4b06e980372abc48aa863ff61',
  $a$not (v_target ? addon_code) order by addon_code loop
$a$,
  $b$not (v_target ? addon_code) order by addon_code loop
    if r.checkout_addon_id is not null and not r.stripe_want then continue; end if;   -- stopping already
    if r.checkout_addon_id is not null then raise exception 'ADDON_STRIPE_BILLED' using detail = r.addon_code; end if;
$b$,
  $a$    elsif r.quantity <> q or r.stop_at is not null then
$a$,
  $b$    elsif r.checkout_addon_id is not null then
      if r.quantity <> q then raise exception 'ADDON_STRIPE_BILLED' using detail = k; end if;
    elsif r.quantity <> q or r.stop_at is not null then
$b$);
-- another plan: one it includes, or does not offer, comes off the bill; a downgrade taken back keeps it
select pg_temp.zella_patch('public.zella_business_addons_plan_trg()', '51a593c361f170a895aede4a1e3a7209',
  $a$  -- included in the new plan
$a$,
  $b$  -- one Stripe bills that the new plan includes: off the next bill
  perform public.zella_addon_stripe_want(a.id, false, 'included_in_plan') from public.business_addons a
    join public.pricing_addon_plans ap on ap.catalog_version = a.catalog_version and ap.addon_code = a.addon_code and ap.plan_code = v_plan and ap.availability = 'included'
   where a.business_id = new.business_id and a.checkout_addon_id is not null and a.stripe_want;
  -- included in the new plan
$b$,
  $a$   where a.business_id = new.business_id and a.status <> 'stopped'
     and not (a.stop_at$a$,
  $b$   where a.business_id = new.business_id and a.status <> 'stopped' and a.checkout_addon_id is null
     and not (a.stop_at$b$,
  $a$a.status <> 'stopped' and not (pa.kind = 'pack' and a.status = 'active')
$a$,
  $b$a.status <> 'stopped' and not (pa.kind = 'pack' and a.status = 'active') and coalesce(a.stripe_want, true)
$b$,
  $a$    if v_now_too and x.target = 0 then$a$,
  $b$    if x.checkout_addon_id is not null and x.target = 0 then perform public.zella_addon_stripe_want(x.id, false, 'removed');
    elsif v_now_too and x.target = 0 then$b$,
  $a$values (new.business_id, 'downgrade_stop', x.addon_code, case when v_now_too$a$,
  $b$values (new.business_id, 'downgrade_stop', x.addon_code, case when x.checkout_addon_id is not null then public.zella_addon_paid_until(new.business_id) when v_now_too$b$);
select pg_temp.zella_patch('public.zella_plan_change_restore(uuid)', '9c5bdc3a89c305ca8d6504aa913befac',
  $a$and stop_at = n.effective_at;
$a$,
  $b$and stop_at = n.effective_at and checkout_addon_id is null;
    perform public.zella_addon_stripe_want(a.id, true) from public.business_addons a
     where a.business_id = c.business_id and a.addon_code = n.addon_code and a.checkout_addon_id is not null and not a.stripe_want;
$b$);
drop function pg_temp.zella_patch(text, text, text[]);

-- ---------------------------------------------------------------------------------------------------------------
-- 8. rights: every new part is server only; the replaced functions keep theirs
-- ---------------------------------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['zella_addon_stripe_price(uuid)',
    'zella_addon_paid_until(uuid)',
    'zella_addon_paid_ahead(uuid,text)',
    'zella_addon_leaving(uuid)',
    'zella_addon_stripe_audit(business_addons,text,jsonb)',
    'zella_signup_addons_record(uuid)',
    'zella_addon_stripe_next(uuid)',
    'zella_addon_stripe_want(uuid,boolean,text)',
    'zella_addon_billed_change(business_addons,integer)',
    'zella_addon_stripe_off(uuid,jsonb)',
    'zella_addon_stripe_back(uuid,text)',
    'zella_stripe_after_addon_end(billing_outbox)',
    'zella_stripe_after_addon_schedule(billing_outbox)',
    'zella_stripe_after_addon_resume(billing_outbox)',
    'zella_addon_gone_already(billing_outbox)',
    'zella_stripe_failed_addon_end(billing_outbox)',
    'zella_stripe_failed_addon_schedule(billing_outbox)',
    'zella_stripe_failed_addon_resume(billing_outbox)',
    'zella_addon_items_seen(uuid,jsonb)',
    'zella_signup_addons_refund_trg()',
    'zella_signup_addons_ended_trg()'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- this file's versions, checked after they are made (a partial apply never commits)
do $$
declare s text;
  mine constant jsonb := '{
    "public.zella_stripe_grant_signup_capture(billing_events,jsonb,billing_stripe_links)": "3823d2644aa112e3236efc6cd9bb6ddd",
    "public.zella_stripe_after_signup_subscription(billing_outbox)": "7971b90062311d3838c43107206931a3",
    "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": "ed3c1a776bb98a4cf765e0978f75f70a",
    "public.zella_billing_outbox_result(uuid,boolean,text,jsonb,text,boolean,boolean,integer)": "5a5117ddf8049d6ccfea99754e6deaae",
    "public.zella_renewal_stripe_items(uuid)": "0875117eda0632a562d8ee6fae912d3c",
    "public.zella_schedule_phases(uuid,jsonb,text,text,text,text,boolean)": "3cf976699a62a8886b52598de0402522",
    "public.zella_admin_business_addons_set(uuid,jsonb,text,text)": "c0788e2e97fed043a9eec80d38065a5c",
    "public.zella_admin_setup_save_addons(uuid,jsonb,text)": "5eea378fee469f0b71dbc00c120317e0",
    "public.zella_business_addons_plan_trg()": "c52ac7f49e4d1d2c5fe64c0f646b37af",
    "public.zella_plan_change_restore(uuid)": "bc2746a225c81356948da6b799daa726",
    "public.zella_addon_stripe_price(uuid)": "e30bf3178efaa132f55a2a01f7979459",
    "public.zella_addon_paid_until(uuid)": "3411fccc9334ddee316f26b22b5c6bfd",
    "public.zella_addon_paid_ahead(uuid,text)": "dfd626a4cad879c6ffcc1e0ce6846517",
    "public.zella_addon_leaving(uuid)": "b7826a8444b5d596fc7d16ff9fa12c58",
    "public.zella_addon_stripe_audit(business_addons,text,jsonb)": "e26ddff3ac80c8ad291085e92183b825",
    "public.zella_signup_addons_record(uuid)": "89c62712a0c2e49ac53357f6fad8ee6e",
    "public.zella_addon_stripe_next(uuid)": "dac13abf602336a2040c8a5c3ba2cd05",
    "public.zella_addon_stripe_want(uuid,boolean,text)": "3686cf49c6a74211e5870f4b9b0a783d",
    "public.zella_addon_billed_change(business_addons,integer)": "a97781d2cb0d579deb2519b85881a5f3",
    "public.zella_addon_stripe_off(uuid,jsonb)": "e60e2ac21288f252c79344c12070a550",
    "public.zella_addon_stripe_back(uuid,text)": "045e2d25eda773226c47baab06cc5bfa",
    "public.zella_stripe_after_addon_end(billing_outbox)": "8b4233808740a21fd4bfac1072b7687c",
    "public.zella_stripe_after_addon_schedule(billing_outbox)": "9e1e45b67adeb2258152c50d540601f7",
    "public.zella_stripe_after_addon_resume(billing_outbox)": "1b3ea15a3c8ff0fb78cb2744896dd1b2",
    "public.zella_addon_gone_already(billing_outbox)": "145a09c0bd9c5a72ad565d49a44f813e",
    "public.zella_stripe_failed_addon_end(billing_outbox)": "76a7d46eaaff66358b4379322638209a",
    "public.zella_stripe_failed_addon_schedule(billing_outbox)": "8ffcecfef2fd149ce1efb9e1d82604b4",
    "public.zella_stripe_failed_addon_resume(billing_outbox)": "ea54d07ef92b9d5057549766dd3e55c5",
    "public.zella_addon_items_seen(uuid,jsonb)": "369ea8dae935171cffdf5533f50a7fbf",
    "public.zella_signup_addons_refund_trg()": "b4b53709d35666ec38a92f668b17d448",
    "public.zella_signup_addons_ended_trg()": "928abc8753199f4b4a7395ebc3cdd1ae"
  }';
begin
  for s in select jsonb_object_keys(mine) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then raise exception 'PATCH_FAILED: % (md5 %)', s, md5(pg_get_functiondef(s::regprocedure)); end if;
  end loop;
end $$;
commit;
