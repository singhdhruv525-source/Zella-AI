-- Zella Voice: a new plan version for a business already paying through Stripe (owner decision of 4 Dec 2026, option 1;
-- PR #169 review; BIL-1, NN-3, ARC-2, ARC-8, BE-4, DB-13).
-- Purpose: with sql/zella_stripe_plan_guard.sql, Plan & pricing refuses a new version for a business whose Stripe
-- subscription is live (STRIPE_PLAN_MANAGED), so its plan could only change to a version saved earlier. Now:
--   zella_admin_plan_version_stripe(business, changes, reason, key) (a Zella Voice owner, two step sign in; audited):
--     builds the new version from the version in effect (the one Stripe bills), with only price_cents, minutes, texts,
--     emails, team_seats, phone_numbers and locations changed (anything else INVALID_INPUT; the billing interval
--     can't change here), checked by zella_plan_evaluate (INVALID_PLAN), at another price (SAME_PRICE: Change plan
--     needs one). Each warning is recorded with the owner's reason as its acknowledgement (owner decision of 4 Dec 2026:
--     the typed reason acknowledges every price review warning). One request per key: the same
--     key and values answer again (repeated), other values KEY_REUSED.
--     Payments off (zella_payments_live false): a dry run, audited billing.plan_version_stripe_dry_run; nothing is
--     sent to Stripe and nothing is saved (NN-3, ARC-8).
--     Payments on: the request is kept (billing_plan_version_requests) and the version's Stripe Price is created FIRST,
--     through the billing outbox (kind version_price, idempotency key version_price:<key>, the business's own Stripe
--     product; audited billing.plan_version_stripe_requested). Codes: NOT_ALLOWED, MFA_REQUIRED, KEY_REQUIRED,
--     REASON_REQUIRED, INVALID_INPUT, NOT_FOUND, NOT_STRIPE_MANAGED, NO_ACTIVE_SUBSCRIPTION, INVALID_PLAN, SAME_PRICE,
--     KEY_REUSED, NO_STRIPE_PRODUCT.
--   zella_stripe_after_version_price (the outbox's after-send step): only Stripe's answer, at the amount asked
--     (BINDING otherwise), saves the version, tied to that Price (billing_stripe_links plan_price), as a DRAFT:
--     effective_from 'infinity'. Audited billing.plan_version_saved_draft. zella_stripe_failed_version_price: a refused
--     Price fails the request, audited billing.plan_version_stripe_failed, nothing saved.
--   A draft changes nothing by itself. Plan versions are never updated (zella_business_plans_immutable), so the time a
--     draft takes effect is kept on its request (billing_plan_version_requests.effective_from, null while a draft), and
--     zella_billing_plan_at and zella_billing_plan_current (patched here, one exact replacement each) read
--     coalesce(request.effective_from, version.effective_from): a draft is never the plan in effect or the current plan
--     while another version exists. Change plan offers it like any saved version, and its Price already exists. The
--     trigger zella_plan_version_draft_effect on billing_plan_changes dates it when a change to it is applied (an
--     upgrade: from now) or scheduled (a downgrade: from the period end), and makes it a draft again when a scheduled
--     downgrade is released before it started.
-- Who: the request, signed in Zella Voice owners only (checked here); the after-send steps and the trigger, the server.
-- Version guard (DB-3, DB-7): zella_billing_plan_current and zella_billing_plan_at must each be production's version or
-- this file's result; each new
-- function absent or exactly this file's version; otherwise VERSION_MISMATCH and nothing changes. Safe to run twice.
-- Verify: tests/stripe_plan_version/run.sh. Rollback: sql/rollback/zella_stripe_plan_version_rollback.sql (refuses while
-- a draft waits; restores zella_billing_plan_current exactly, drops the rest; keeps every request, version and audit
-- row). Needs the owner's approval before it is applied to production. Apply after zella_stripe_plan_guard.sql.
begin;

create temp table zella_spv_owned (sig text primary key, md5 text not null) on commit drop;
insert into zella_spv_owned values
  ('public.zella_admin_plan_version_stripe(uuid,jsonb,text,uuid)', '7e68c4692b4eed2bc6dc805314d6f048'),
  ('public.zella_stripe_after_version_price(billing_outbox)', '6bb168205c54eff3610e7cab2b9d7d5d'),
  ('public.zella_stripe_failed_version_price(billing_outbox)', 'b95f17ccc09768719bcbd531da6edd62'),
  ('public.zella_plan_version_draft_effect()', '0ad414b46913402043a8490bb712b2dc');

do $$
declare k record; h text;
begin
  if to_regclass('public.billing_plan_changes') is null or to_regprocedure('public.zella_billing_outbox_add(uuid,text,text,text,text,jsonb,text,uuid)') is null
     or to_regprocedure('public.zella_stripe_link_add(text,text,uuid,boolean,text,uuid,bigint)') is null or to_regprocedure('public.zella_plan_evaluate(jsonb)') is null
     or to_regprocedure('public.zella_payments_live()') is null or to_regprocedure('public.zella_admin_role()') is null or to_regprocedure('public.zella_mfa_satisfied()') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (sql/zella_stripe_plan_change.sql and the pipeline)';
  end if;
  h := md5(pg_get_functiondef('public.zella_billing_plan_current(uuid)'::regprocedure));
  if h not in ('5c7df01ae4b8677d8a9ba9c26ed6e1ff', '8ef78dd8323a75cb78f00afe4d12c0a5') then
    raise exception 'VERSION_MISMATCH: zella_billing_plan_current is not a version this file was written for';
  end if;
  h := md5(pg_get_functiondef('public.zella_billing_plan_at(uuid,timestamp with time zone)'::regprocedure));
  if h not in ('b690372ce8800a7f6f8cecd2c76bfbc6', '648d4c9b33a8abf29baea83bd90abc90') then
    raise exception 'VERSION_MISMATCH: zella_billing_plan_at is not a version this file was written for';
  end if;
  for k in select * from zella_spv_owned loop
    if to_regprocedure(k.sig) is not null and md5(pg_get_functiondef(to_regprocedure(k.sig))) <> k.md5 then
      raise exception 'VERSION_MISMATCH: a different % already exists', k.sig;
    end if;
  end loop;
end $$;

-- the requests, kept until Stripe answers (tenant-owned; read and written only by the functions below)
create table if not exists public.billing_plan_version_requests (
  id uuid primary key,   -- the request key
  business_id uuid not null references public.businesses(id) on delete restrict,
  from_plan_id uuid not null references public.business_plans(id) on delete restrict,
  values jsonb not null,
  values_hash text not null,
  estimate jsonb not null default '{}'::jsonb,
  warnings jsonb not null default '[]'::jsonb,
  reason text not null check (length(reason) between 5 and 300),
  requested_by uuid not null,
  status text not null default 'pricing' check (status in ('pricing', 'saved', 'failed')),
  plan_id uuid references public.business_plans(id) on delete restrict,
  effective_from timestamptz,   -- when the saved draft takes effect: set when a change to it is applied or scheduled
  error text check (error is null or length(error) <= 300),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists billing_plan_version_requests_business_idx on public.billing_plan_version_requests (business_id, created_at desc);
create index if not exists billing_plan_version_requests_plan_idx on public.billing_plan_version_requests (plan_id);
alter table public.billing_plan_version_requests enable row level security;
revoke all on table public.billing_plan_version_requests from public, anon, authenticated;
grant select, insert, update on table public.billing_plan_version_requests to service_role;

-- a version's time in effect: its request's, once a change to the draft was applied or scheduled, else its own
-- (drafts: infinity). A draft is never the current plan or the plan in effect while another version exists.
do $$
declare cur constant regprocedure := 'public.zella_billing_plan_current(uuid)'::regprocedure;
  pat constant regprocedure := 'public.zella_billing_plan_at(uuid,timestamp with time zone)'::regprocedure;
begin
  if md5(pg_get_functiondef(cur)) = '5c7df01ae4b8677d8a9ba9c26ed6e1ff' then
    execute replace(pg_get_functiondef(cur), $o$  select * from public.business_plans where business_id = p_business_id order by version desc limit 1;$o$,
      $n$  select b.* from public.business_plans b left join public.billing_plan_version_requests q on q.plan_id = b.id
   where b.business_id = p_business_id order by (coalesce(q.effective_from, b.effective_from) = 'infinity'::timestamptz), b.version desc limit 1;$n$);
    if md5(pg_get_functiondef(cur)) <> '8ef78dd8323a75cb78f00afe4d12c0a5' then raise exception 'PATCH_FAILED: %', cur; end if;
  end if;
  if md5(pg_get_functiondef(pat)) = 'b690372ce8800a7f6f8cecd2c76bfbc6' then
    execute replace(pg_get_functiondef(pat), $o$  select * from public.business_plans where business_id = p_business_id
   order by (effective_from <= p_at) desc, case when effective_from <= p_at then version else -version end desc limit 1;$o$,
      $n$  select b.* from public.business_plans b left join public.billing_plan_version_requests q on q.plan_id = b.id
   where b.business_id = p_business_id
   order by (coalesce(q.effective_from, b.effective_from) <= p_at) desc,
            case when coalesce(q.effective_from, b.effective_from) <= p_at then b.version else -b.version end desc limit 1;$n$);
    if md5(pg_get_functiondef(pat)) <> '648d4c9b33a8abf29baea83bd90abc90' then raise exception 'PATCH_FAILED: %', pat; end if;
  end if;
end $$;

create or replace function public.zella_admin_plan_version_stripe(p_business_id uuid, p_changes jsonb, p_reason text, p_key uuid)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_actor uuid := auth.uid(); v_reason text := btrim(coalesce(p_reason, '')); s public.subscriptions; cur public.billing_stripe_links;
  o public.business_plans; base jsonb; r jsonb; v jsonb; v_hash text; a public.audit_logs; v_prod text; ans jsonb;
begin
  if v_actor is null or public.zella_admin_role() is distinct from 'zella_owner' then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_key is null then raise exception 'KEY_REQUIRED'; end if;
  if length(v_reason) < 5 or length(v_reason) > 300 then raise exception 'REASON_REQUIRED'; end if;
  if p_changes is null or jsonb_typeof(p_changes) <> 'object' or exists (select 1 from jsonb_object_keys(p_changes) x
       where x not in ('price_cents', 'minutes', 'texts', 'emails', 'team_seats', 'phone_numbers', 'locations')) then
    raise exception 'INVALID_INPUT';
  end if;
  perform 1 from public.businesses where id = p_business_id;
  if not found then raise exception 'NOT_FOUND'; end if;
  select * into s from public.subscriptions where business_id = p_business_id and provider = 'stripe' and status not in ('cancelled', 'expired')
   order by created_at desc limit 1;
  if s.id is null then raise exception 'NOT_STRIPE_MANAGED'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_business_plan:' || p_business_id::text, 0));
  -- the version in effect is the one Stripe bills
  select * into cur from public.billing_stripe_links where stripe_id = s.metadata ->> 'stripe_price' and kind = 'price' and business_id = p_business_id;
  select * into o from public.business_plans where id = cur.local_id and business_id = p_business_id;
  if o.id is null then raise exception 'NO_ACTIVE_SUBSCRIPTION'; end if;
  base := jsonb_build_object('tier', o.tier, 'billing_interval', o.billing_interval, 'trial_enabled', o.trial_enabled, 'price_cents', o.price_cents,
    'setup_fee_cents', o.setup_fee_cents, 'minutes', o.minutes, 'texts', o.texts, 'emails', o.emails, 'team_seats', o.team_seats,
    'phone_numbers', o.phone_numbers, 'locations', o.locations, 'languages', to_jsonb(o.languages), 'contact_limits', coalesce(o.contact_limits, '{}'::jsonb),
    'overage_cents_per_minute', o.overage_cents_per_minute);
  r := public.zella_plan_evaluate(base || p_changes);
  if not (r ->> 'ok')::boolean then raise exception 'INVALID_PLAN' using detail = (r -> 'errors')::text; end if;
  v := r -> 'values'; v_hash := md5(v::text);
  if (v ->> 'price_cents')::bigint = o.price_cents then raise exception 'SAME_PRICE'; end if;
  -- one request per key, even when two arrive at once
  perform pg_advisory_xact_lock(hashtextextended('zella_plan_version_request:' || p_key::text, 0));
  select * into a from public.audit_logs where entity_type = 'billing_plan_version_request' and entity_id = p_key order by created_at limit 1;
  if a.id is not null then
    if a.business_id is distinct from p_business_id or a.new_data ->> 'values_hash' is distinct from v_hash then raise exception 'KEY_REUSED'; end if;
    return (a.new_data -> 'answer') || jsonb_build_object('repeated', true);
  end if;
  if not public.zella_payments_live() then
    ans := jsonb_build_object('status', 'dry_run', 'payments_live', false, 'request_id', null, 'price_cents', (v ->> 'price_cents')::bigint);
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
    values (p_business_id, v_actor, 'billing.plan_version_stripe_dry_run', 'billing_plan_version_request', p_key,
            jsonb_build_object('values', v, 'values_hash', v_hash, 'from_version', o.version, 'reason', v_reason, 'answer', ans));
    return ans || jsonb_build_object('repeated', false);
  end if;
  v_prod := (select stripe_id from public.billing_stripe_links where business_id = p_business_id and kind = 'product' order by created_at limit 1);
  if v_prod is null then raise exception 'NO_STRIPE_PRODUCT'; end if;
  insert into public.billing_plan_version_requests (id, business_id, from_plan_id, values, values_hash, estimate, warnings, reason, requested_by)
  values (p_key, p_business_id, o.id, v, v_hash, coalesce(r -> 'estimate', '{}'::jsonb), coalesce(r -> 'warnings', '[]'::jsonb), v_reason, v_actor);
  perform public.zella_billing_outbox_add(p_business_id, 'version_price', 'version_price:' || p_key, 'POST', '/v1/prices',
    jsonb_build_object('product', v_prod, 'currency', 'usd', 'unit_amount', (v ->> 'price_cents')::bigint,
      'recurring', jsonb_build_object('interval', case v ->> 'billing_interval' when 'yearly' then 'year' else 'month' end),
      'metadata', jsonb_build_object('business_id', p_business_id, 'plan_version_request_id', p_key, 'kind', 'plan_price')),
    'plan_version_request', p_key);
  ans := jsonb_build_object('status', 'pricing', 'payments_live', true, 'request_id', p_key, 'price_cents', (v ->> 'price_cents')::bigint);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, v_actor, 'billing.plan_version_stripe_requested', 'billing_plan_version_request', p_key,
          jsonb_build_object('values', v, 'values_hash', v_hash, 'from_version', o.version, 'reason', v_reason, 'answer', ans));
  return ans || jsonb_build_object('repeated', false);
end $$;

-- Stripe created the Price: save the version, tied to it, as a draft
create or replace function public.zella_stripe_after_version_price(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare q public.billing_plan_version_requests; p public.business_plans; v jsonb;
begin
  select * into q from public.billing_plan_version_requests where id = r.local_id for update;
  if q.id is null or q.business_id <> r.business_id then raise exception 'BINDING: a Price for no request of this business'; end if;
  if q.status <> 'pricing' then return; end if;
  if (r.response ->> 'unit_amount')::bigint is distinct from (r.body ->> 'unit_amount')::bigint then raise exception 'BINDING: Stripe price amount differs'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_business_plan:' || q.business_id::text, 0));
  v := q.values;
  insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats,
      phone_numbers, locations, languages, trial_enabled, overage_cents_per_minute, contact_limits, estimate, acknowledged_warnings, idempotency_key,
      values_hash, created_by, effective_from)
  values (q.business_id, coalesce((select max(version) from public.business_plans where business_id = q.business_id), 0) + 1,
      v ->> 'tier', v ->> 'billing_interval', (v ->> 'price_cents')::bigint, (v ->> 'setup_fee_cents')::bigint, (v ->> 'minutes')::int,
      (v ->> 'texts')::int, (v ->> 'emails')::int, (v ->> 'team_seats')::int, (v ->> 'phone_numbers')::int, (v ->> 'locations')::int,
      array(select jsonb_array_elements_text(v -> 'languages')), (v ->> 'trial_enabled')::boolean, (v ->> 'overage_cents_per_minute')::int,
      coalesce(v -> 'contact_limits', '{}'::jsonb), q.estimate,
      coalesce((select jsonb_agg(w || jsonb_build_object('reason', q.reason)) from jsonb_array_elements(q.warnings) w), '[]'::jsonb),
      'stripe-version:' || q.id, q.values_hash, q.requested_by, 'infinity')
  returning * into p;
  perform public.zella_stripe_link_add(r.stripe_id, 'price', q.business_id, (r.response ->> 'livemode')::boolean, 'plan_price', p.id, (r.body ->> 'unit_amount')::bigint);
  update public.billing_plan_version_requests set status = 'saved', plan_id = p.id, updated_at = now() where id = q.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (q.business_id, q.requested_by, 'billing.plan_version_saved_draft', 'business_plan', p.id,
          jsonb_build_object('version', p.version, 'values', v, 'stripe_price', r.stripe_id, 'request_id', q.id, 'draft', true));
end $$;

-- Stripe refused the Price: the request fails; nothing is saved
create or replace function public.zella_stripe_failed_version_price(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare q public.billing_plan_version_requests;
begin
  update public.billing_plan_version_requests set status = 'failed', error = left(coalesce(r.error, 'refused'), 300), updated_at = now()
   where id = r.local_id and business_id = r.business_id and status = 'pricing' returning * into q;
  if q.id is null then return; end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (q.business_id, q.requested_by, 'billing.plan_version_stripe_failed', 'billing_plan_version_request', q.id,
          jsonb_build_object('error', q.error));
end $$;

-- a change to a draft dates it: applied (an upgrade) from now; scheduled (a downgrade) from the period end; a scheduled
-- downgrade released before it started makes its version a draft again
create or replace function public.zella_plan_version_draft_effect() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_end timestamptz;
begin
  if new.status is not distinct from old.status then return new; end if;
  -- plan versions are never updated: the draft's time in effect is kept on its request
  if new.status = 'applied' then
    update public.billing_plan_version_requests set effective_from = now(), updated_at = now() where plan_id = new.to_plan_id and effective_from is null;
  elsif new.status = 'scheduled' then
    select current_period_end into v_end from public.subscriptions where id = new.subscription_id;
    update public.billing_plan_version_requests set effective_from = coalesce(v_end, now()), updated_at = now() where plan_id = new.to_plan_id and effective_from is null;
  elsif old.status = 'scheduled' and new.status in ('cancelled', 'failed') then
    update public.billing_plan_version_requests set effective_from = null, updated_at = now() where plan_id = new.to_plan_id and effective_from > now();
  end if;
  return new;
end $$;
drop trigger if exists zella_plan_version_draft_effect on public.billing_plan_changes;
create trigger zella_plan_version_draft_effect after update of status on public.billing_plan_changes
  for each row execute function public.zella_plan_version_draft_effect();

revoke all on function public.zella_admin_plan_version_stripe(uuid, jsonb, text, uuid), public.zella_stripe_after_version_price(public.billing_outbox),
  public.zella_stripe_failed_version_price(public.billing_outbox), public.zella_plan_version_draft_effect() from public, anon, authenticated;
grant execute on function public.zella_admin_plan_version_stripe(uuid, jsonb, text, uuid) to authenticated, service_role;
grant execute on function public.zella_stripe_after_version_price(public.billing_outbox), public.zella_stripe_failed_version_price(public.billing_outbox)
  to service_role;

commit;
