-- Zella Voice: a claimed offer is confirmed only by the plan invoice that carried it (owner controls audit for Offers,
-- 2 Dec 2026, Must 2; NN-11, BIZ-5, BIL-2).
-- Purpose: zella_offer_on_payment (the trigger on payments, in production) marked EVERY pending claim of a business
--   "confirmed" on ANY succeeded payment, a minute pack included, and worked out a discount from the shared plan's
--   dollar price, although no charge carried any discount (nothing sends offers to Stripe). After this file a claim is
--   confirmed only when a payment comes from a plan invoice (billing reason subscription_create, subscription_cycle or
--   subscription_update) whose metadata names the Stripe invoice (stripe_invoice), that claim (offer_redemption_id, a
--   claim of the same business) and the discount the invoice took off the plan fee (discount_minor, integer cents,
--   more than 0). That one claim is confirmed,
--   with that amount and the invoice id in its event. No code writes those two fields yet (the Stripe discount adapter is
--   not built: docs/admin/OFFERS_BACKEND_MAP.md section 5), so every claim stays pending: recorded, not applied to a
--   charge. A refund still reverses the claim its payment confirmed. Claims confirmed before this file are left as they
--   are (no data is rewritten, DB-5).
-- Dependencies: production's zella_offer_on_payment (md5 below; sql/baseline) and zella_function_archive (live).
-- Who can do what after it: nothing new; the function runs only as the payments trigger.
-- Version guard (DB-3): the function must be production's version or this file's, otherwise VERSION_MISMATCH and
-- nothing changes. Safe to run twice (DB-2).
-- Verify: tests/offer_payment_confirm/run.sh. Rollback: sql/rollback/zella_offer_payment_confirm_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4). Nothing here calls Stripe or charges anyone.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare d text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_offer_on_payment()') is null then
    raise exception 'VERSION_MISMATCH: zella_function_archive or zella_offer_on_payment is missing';
  end if;
  d := pg_get_functiondef('public.zella_offer_on_payment()'::regprocedure);
  if md5(d) not in ('931a3274cc7cd69ab1e532eb4fa878a8', 'fd58d2ee4b0af82932d6149cd41398f2') then
    raise exception 'VERSION_MISMATCH: zella_offer_on_payment is not a version this file was written for';
  end if;
  if md5(d) = '931a3274cc7cd69ab1e532eb4fa878a8' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_offer_payment_confirm', 'public.zella_offer_on_payment()', d, md5(d)) on conflict (migration, signature) do nothing;
  end if;
end $$;

CREATE OR REPLACE FUNCTION public.zella_offer_on_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.offer_redemptions; v_rid text := new.metadata ->> 'offer_redemption_id'; v_off text := new.metadata ->> 'discount_minor';
begin
  if new.status = 'succeeded' and (tg_op = 'INSERT' or old.status is distinct from 'succeeded') then
    -- Only the plan invoice that carried this claim's discount confirms it (zella_offer_payment_confirm; NN-11). Packs,
    -- setup fees, usage and plan invoices without a discount never do. Nothing writes these fields yet, so claims stay
    -- pending: recorded, not applied to a charge.
    if new.metadata ->> 'billing_reason' in ('subscription_create', 'subscription_cycle', 'subscription_update')
       and coalesce(v_rid, '') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       and coalesce(v_off, '') ~ '^[0-9]{1,12}$' and v_off::bigint > 0
       -- the Stripe invoice that carried the discount (zella_stripe_pipeline writes it), so the event names the invoice
       and coalesce(new.metadata ->> 'stripe_invoice', '') ~ '^in_[A-Za-z0-9_]{1,250}$' then
      select * into r from public.offer_redemptions
       where id = v_rid::uuid and business_id = new.business_id and status = 'pending' for update;
      if found then
        update public.offer_redemptions set status = 'confirmed', payment_id = new.id, confirmed_at = now(), discount_cents = v_off::bigint,
               updated_at = now() where id = r.id;
        insert into public.offer_events (offer_id, business_id, kind, from_status, to_status, detail)
        values (r.offer_id, r.business_id, 'claim_confirmed', 'pending', 'confirmed', jsonb_build_object('redemption_id', r.id,
                'payment_id', new.id, 'stripe_invoice', new.metadata ->> 'stripe_invoice', 'discount_minor', v_off::bigint));
      end if;
    end if;
  elsif new.status = 'refunded' and tg_op = 'UPDATE' and old.status is distinct from 'refunded' then
    for r in select * from public.offer_redemptions where payment_id = new.id and status = 'confirmed' for update loop
      update public.offer_redemptions set status = 'reversed', ended_at = now(), updated_at = now() where id = r.id;
      insert into public.offer_events (offer_id, business_id, kind, from_status, to_status, detail)
      values (r.offer_id, r.business_id, 'claim_reversed', 'confirmed', 'reversed', jsonb_build_object('redemption_id', r.id, 'payment_id', new.id));
    end loop;
  end if;
  return new;
end $function$;

do $$ begin
  if md5(pg_get_functiondef('public.zella_offer_on_payment()'::regprocedure)) <> 'fd58d2ee4b0af82932d6149cd41398f2' then
    raise exception 'VERSION_MISMATCH: zella_offer_on_payment after the change is not this file''s version';
  end if;
end $$;

commit;
