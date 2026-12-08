-- Zella Voice: billing emails say what Stripe will really do about automatic payment (owner decision D-136, 5 Dec 2026;
-- docs/PAYMENTS_ARCHITECTURE.md A17 G-05; rules NN-11, BIZ-5, ARC-7).
-- Purpose: the email catalogue already has the automatic-payment-off wordings for A2, A3, B1 and C1 ("we will email your
-- invoice", "You can pay it in Zella Voice"), but no trigger passed autoPayOn, so a business that pays its invoices
-- itself and has a card on file was told "Automatic payment is on ... We'll charge your card". The one place that
-- gives every billing email its common facts, zella_billing_email_common, now adds autoPayOn from the Stripe
-- subscription's own collection_method, as Stripe reported it (customer.subscription.updated): send_invoice is off;
-- charge_automatically, or a mode not reported yet, is on (Checkout always charges automatically; the same rule as
-- sql/zella_extra_line_money_rules.sql R4 and sql/zella_stripe_owner_pay.sql). The recorded mode counts only once a
-- customer.subscription.updated for the row's current Stripe subscription was applied: Checkout reuses a cancelled
-- business's row and sets only its subscription id, so the old subscription's mode would otherwise be read for the new
-- one (CodeAnt on #687, thread 4839467556); until then the new subscription is "not reported yet". No Stripe subscription: no autoPayOn
-- (the wordings then follow the card fact, as before). An email's own data still wins (zella_billing_email merges the
-- common facts first), so H1 keeps saying what the owner switched.
-- Who can do what after it: unchanged; server only (the function keeps its grants).
-- Dependencies: sql/zella_billing_email_fixes.sql (billing chain step 1; built, not applied). Apply after it, any time
-- in the chain; no later chain file changes this function.
-- Version guard (DB-3): zella_billing_email_common must be email fixes' version (archived first) or this file's,
-- otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the billing chain lock. Safe to run twice.
-- Verify: tests/billing_email_autopay/run.sh. Rollback: sql/rollback/zella_billing_email_autopay_rollback.sql (exact).
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock (docs/admin/DEPLOY_ORDER.md)

do $$
declare d text;
  sig constant text := 'public.zella_billing_email_common(uuid)';
  was constant text := '6ce5944587f224dfceefb5b3e9406e7c';    -- sql/zella_billing_email_fixes.sql
  mine constant text := '4b91f65565211bbae0a16c576553738a';   -- this file's version
begin
  if to_regprocedure(sig) is null then raise exception 'VERSION_MISMATCH: apply sql/zella_billing_email_fixes.sql first'; end if;
  d := pg_get_functiondef(sig::regprocedure);
  if md5(d) = was then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_billing_email_autopay', sig, d, md5(d))
    on conflict (migration, signature) do nothing;
  elsif md5(d) <> mine then
    raise exception 'VERSION_MISMATCH: % is not the version this file was written for (apply sql/zella_billing_email_fixes.sql first)', sig;
  end if;
end $$;

create or replace function public.zella_billing_email_common(p_business_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_strip_nulls(jsonb_build_object('business', b.name, 'plan', initcap(p.tier),
    'card', c ->> 'last4', 'cardBrand', c ->> 'brand', 'fallbackPhone', f.n,
    -- automatic payment as Stripe has it (D-136): send_invoice is off; anything else, or not reported yet, is on. The
    -- recorded mode counts only once Stripe reported it for this row's current subscription (its
    -- customer.subscription.updated applied): Checkout can put a new subscription on a cancelled business's row and
    -- leave the old one's mode in metadata (CodeAnt on #687)
    'autoPayOn', case when s.id is not null then
      coalesce(case when exists (select 1 from public.billing_events ev
                                  where ev.ordering_key = s.external_subscription_id and ev.pipeline = 'stripe_v2'
                                    and ev.type = 'customer.subscription.updated' and ev.status = 'processed' and ev.error is null)
                    then s.metadata ->> 'collection_method' end, 'charge_automatically') <> 'send_invoice' end))
    || jsonb_build_object('hasCard', (c ->> 'has_card')::boolean, 'hasFallback', f.n is not null)
    from public.businesses b left join lateral (select * from public.business_plans x where x.business_id = b.id order by x.version desc limit 1) p on true
    cross join lateral (select public.zella_billing_card(b.id) c) k
    left join lateral (select nullif(cfg.escalation_rules ->> 'fallback_number', '') as n from public.ai_agents ag join public.ai_agent_configs cfg on cfg.agent_id = ag.id
                        where ag.business_id = b.id and ag.is_default limit 1) f on true
    left join public.subscriptions s on s.business_id = b.id and s.provider = 'stripe'
   where b.id = p_business_id;
$$;
commit;
