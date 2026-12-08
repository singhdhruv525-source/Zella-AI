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
-- one (CodeAnt on #687, thread 4839467556); until then the new subscription is "not reported yet". And the recorded mode
-- is trusted only when it was recorded for the row's current subscription (CodeAnt nitpick on #687): Stripe's handlers
-- record no subscription id beside the mode, and a value written again unchanged can't be told from one left behind,
-- so the one place the two subscriptions can be told apart is the moment the row's subscription id changes. A trigger
-- this file adds, zella_billing_mode_new_subscription, removes the replaced subscription's collection_method there,
-- so a mode on the row is always one recorded under its current subscription id. The exact rule: in an update that
-- changes the row's Stripe subscription id, collection_method is removed when its value after the statement equals
-- its value before (absent counts as a value); a statement that writes a different value keeps it. A BEFORE trigger
-- sees only the row before and after, so a statement that writes the same value again can't be told from one that
-- left it alone: that value is removed too, and the next customer.subscription.updated records it again (no writer
-- changes the subscription id and the mode in one statement today; Checkout sets only the id). A new subscription whose applied update recorded no mode (a handler before owner-pay's) is then
-- not known: neutral words, never the old subscription's mode. The other readers of collection_method
-- (sql/zella_stripe_owner_pay.sql, sql/zella_extra_line_money_rules.sql R4) read the new subscription as "not
-- reported yet", which is their own rule (Checkout always charges automatically). No Stripe subscription: no autoPayOn
-- (the wordings then follow the card fact, as before). An email's own data still wins (zella_billing_email merges the
-- common facts first), so H1 keeps saying what the owner switched.
-- Who can do what after it: unchanged; server only (the function keeps its grants; the trigger function is run by no role).
-- Index: billing_events_subscription_reported_idx (applied customer.subscription.updated events by subscription), so
-- each email's "reported" lookup never scans billing_events (CodeAnt on #687).
-- An applied update that recorded no mode (one applied before owner-pay's handler recorded collection_method) is not
-- known: no autoPayOn, and autoPayUnknown true, so A2, A3, B1 and C1 use neutral words that never promise a charge.
-- Dependencies: sql/zella_billing_email_fixes.sql (billing chain step 1) and the customer.subscription.updated handler
-- that records collection_method: sql/zella_stripe_owner_pay.sql's (9042c946, step 3) or
-- sql/zella_extra_line_money_rules.sql's on it (e6430626, step 3a); before it, VERSION_MISMATCH (CodeAnt on #687). No
-- later chain file changes zella_billing_email_common.
-- Version guard (DB-3): zella_billing_email_common must be email fixes' version (archived first) or this file's,
-- otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the schema change lock and then the billing
-- chain lock (one lock order, PR #742). Safe to run twice.
-- Verify: tests/billing_email_autopay/run.sh. Rollback: sql/rollback/zella_billing_email_autopay_rollback.sql (exact).
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
-- one lock order for every file (PR #742): the schema change lock first, then the billing chain lock
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock (docs/admin/DEPLOY_ORDER.md)

do $$
declare d text;
  sig constant text := 'public.zella_billing_email_common(uuid)';
  h constant text := 'public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)';
  was constant text := '6ce5944587f224dfceefb5b3e9406e7c';    -- sql/zella_billing_email_fixes.sql
  mine constant text := 'f90bf2663623a381bb1c281cb0564d90';   -- this file's version
  t constant text := 'public.zella_billing_mode_new_subscription()';
  t_mine constant text := 'a432439e7988d0081119cc4638d99a0f';   -- this file's trigger function
  i_def constant text := $i$CREATE INDEX billing_events_subscription_reported_idx ON public.billing_events USING btree (ordering_key) WHERE ((pipeline = 'stripe_v2'::text) AND (type = 'customer.subscription.updated'::text) AND (status = 'processed'::text) AND (error IS NULL))$i$;   -- this file's index
begin
  -- the index is this file's own: absent, or exactly this file's definition (DB-3)
  if to_regclass('public.billing_events_subscription_reported_idx') is not null
     and pg_get_indexdef(to_regclass('public.billing_events_subscription_reported_idx')) <> i_def then
    raise exception 'VERSION_MISMATCH: public.billing_events_subscription_reported_idx is not the index this file makes';
  end if;
  -- the trigger function is this file's own: absent, or this file's version exactly (DB-3)
  if to_regprocedure(t) is not null and md5(pg_get_functiondef(t::regprocedure)) <> t_mine then
    raise exception 'VERSION_MISMATCH: % is not the version this file makes', t;
  end if;
  if to_regprocedure(sig) is null then raise exception 'VERSION_MISMATCH: apply sql/zella_billing_email_fixes.sql first'; end if;
  d := pg_get_functiondef(sig::regprocedure);
  if md5(d) = was then
    -- the first apply needs the handler that records collection_method (CodeAnt on #687): owner-pay's
    -- customer.subscription.updated (sql/zella_stripe_owner_pay.sql) or extra-line money rules' on it. With an earlier
    -- handler an applied update records no mode, and an auto-pay-off business would read as "on" and be promised a charge
    if to_regprocedure(h) is null or md5(pg_get_functiondef(h::regprocedure)) not in ('9042c946437586ef1d83865854cb3221', 'e64306267ea6a37c57961973e2575d95') then
      raise exception 'VERSION_MISMATCH: % does not record collection_method yet (apply sql/zella_stripe_owner_pay.sql first)', h;
    end if;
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
    -- An applied update that recorded no mode (one applied before owner-pay's handler recorded collection_method) is
    -- not known: no autoPayOn, and autoPayUnknown, so the emails use neutral words and never promise a charge (CodeAnt
    -- on #687)
    'autoPayOn', case when s.id is not null then
      case when not r.reported then true
           when s.metadata ->> 'collection_method' is null then null
           else s.metadata ->> 'collection_method' <> 'send_invoice' end end,
    'autoPayUnknown', case when s.id is not null and r.reported and s.metadata ->> 'collection_method' is null then true end))
    || jsonb_build_object('hasCard', (c ->> 'has_card')::boolean, 'hasFallback', f.n is not null)
    from public.businesses b left join lateral (select * from public.business_plans x where x.business_id = b.id order by x.version desc limit 1) p on true
    cross join lateral (select public.zella_billing_card(b.id) c) k
    left join lateral (select nullif(cfg.escalation_rules ->> 'fallback_number', '') as n from public.ai_agents ag join public.ai_agent_configs cfg on cfg.agent_id = ag.id
                        where ag.business_id = b.id and ag.is_default limit 1) f on true
    left join public.subscriptions s on s.business_id = b.id and s.provider = 'stripe'
    left join lateral (select exists (select 1 from public.billing_events ev
                                       where ev.ordering_key = s.external_subscription_id and ev.pipeline = 'stripe_v2'
                                         and ev.type = 'customer.subscription.updated' and ev.status = 'processed' and ev.error is null) as reported) r on true
   where b.id = p_business_id;
$$;

-- the mode on a subscription row is its current Stripe subscription's (CodeAnt nitpick on #687): when the row's Stripe
-- subscription id changes (Checkout puts a new subscription on a cancelled business's row), the replaced
-- subscription's collection_method is removed when the statement leaves it at the value it had (written again unchanged
-- included: a BEFORE trigger can't tell the two apart); a different value it writes is kept. The next
-- customer.subscription.updated that records a mode writes the new subscription's own
create or replace function public.zella_billing_mode_new_subscription() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.external_subscription_id is distinct from old.external_subscription_id
     and (new.metadata -> 'collection_method') is not distinct from (old.metadata -> 'collection_method') then
    new.metadata := new.metadata - 'collection_method';
  end if;
  return new;
end $$;
revoke all on function public.zella_billing_mode_new_subscription() from public, anon, authenticated;
-- CREATE OR REPLACE TRIGGER, first run or second: SHARE ROW EXCLUSIVE on subscriptions, never ACCESS EXCLUSIVE (no
-- DROP TRIGGER), so the call gate's reads of subscriptions on every call (sql/zella_call_limits.sql) never wait behind
-- it. It still waits for a Stripe webhook's open update and, queued, holds up later writes: at most 2 seconds, the
-- value of the other call-path files (AI-12, backend review on #687); on a timeout nothing changes, run it again
set local lock_timeout = '2s';
create or replace trigger zella_billing_mode_new_subscription before update of external_subscription_id on public.subscriptions
  for each row execute function public.zella_billing_mode_new_subscription();
-- every billing email asks whether the subscription's customer.subscription.updated was applied: an index of exactly
-- those events (applied, no error), so the question reads a few rows, never the whole, growing billing_events table
-- (CodeAnt on #687). Built in this transaction, so the webhook's writes to billing_events wait for the whole build (a
-- share lock: at most 2 seconds to get it, above). lock_timeout bounds only that wait, so the build itself runs under a
-- statement_timeout of 5 seconds (CodeAnt nitpick on #687): a build that runs longer fails the file, nothing changes,
-- and the index is then built apart, with CREATE INDEX CONCURRENTLY, with the owner's approval. The partial index holds
-- only applied subscription updates
set local statement_timeout = '5s';
create index if not exists billing_events_subscription_reported_idx on public.billing_events (ordering_key)
  where pipeline = 'stripe_v2' and type = 'customer.subscription.updated' and status = 'processed' and error is null;
commit;
