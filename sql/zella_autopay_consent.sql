-- Zella Voice: automatic payment changes only with the owner's consent (owner, 20 Dec 2026, D-329). Automatic payment is
-- on by default for every business (it already is: the onboarding checkout and Stripe Checkout's subscriptions charge
-- automatically unless the owner turns it off); turning it off, or back on, happens only through a consent pop up the
-- owner agrees to. Until now the owner's switch (zella_owner_autopay_set(uuid,boolean,text), production 839958f5...)
-- took no words. This file:
--   1. zella_billing_autopay_consent_text(on): the exact words of the pop up, one sentence for each direction (the same
--      words as web/supabase/functions/_shared/paymentConsent.js autopayConsentText; tests/autopay_consent checks both).
--   2. zella_owner_autopay_set_consent(business, on, key, consent sha256): the active owner only (code verified
--      session), the words rebuilt here and checked against the sha256 (CONSENT_REQUIRED, CONSENT_MISMATCH), the consent
--      recorded once per request (audit billing.autopay_consent: who, when, the direction, the words and their sha256,
--      the key), then the existing switch runs unchanged (its own audit, email and one Stripe command). The same key again
--      records nothing new.
--   3. The old switch is no longer callable by signed in people (revoked from authenticated); it is unchanged and stays
--      the server's (billing-api's Pay now path calls the consent version too). Its definition is md5 guarded.
--   4. zella_billing_customer_email(business) (server only; Stripe sandbox, 21 Dec 2026, check 11): Stripe refuses
--      send_invoice for a customer with no email, and our Stripe customers are made with metadata only, so billing-api
--      sets the customer's email before automatic payment goes off: the business's billing email, which is its active
--      owner's sign in email (the address billing emails go to, docs/PAYMENTS_ARCHITECTURE.md), the earliest owner when
--      there are several. Stripe is the listed payments sub-processor that receives billing details (PRV-8).
-- Read committed only, under the zella_schema_change lock. Rollback: sql/rollback/zella_autopay_consent_rollback.sql.
-- Tests: tests/autopay_consent/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $$ begin
  if to_regprocedure('public.zella_owner_autopay_set(uuid,boolean,text)') is null
     or md5(pg_get_functiondef('public.zella_owner_autopay_set(uuid,boolean,text)'::regprocedure)) <> '839958f51e1bb5f12edbec80ddd1bbd9' then
    raise exception 'VERSION_MISMATCH: zella_owner_autopay_set(uuid,boolean,text) is not production''s version this file was written for';
  end if;
  if to_regprocedure('public.zella_billing_consent_check(text,text)') is null then raise exception 'VERSION_MISMATCH: zella_billing_consent_check is missing'; end if;
end $$;

-- 1. the words (no figures: the plan's price is on the same page and can change; the words never promise an amount)
create or replace function public.zella_billing_autopay_consent_text(p_on boolean) returns text
language sql immutable set search_path = '' as $$
  select case when p_on
    then 'I agree to the Terms and Privacy Policy and authorize Zella Voice to charge my saved card for my plan on each renewal date, until I turn automatic payment off or cancel.'
    when not p_on
    then 'I agree to turn automatic payment off. I will renew my plan myself before each renewal date, and if I don''t, my service stops until I pay.'
  end;
$$;

-- 2. the owner's switch, with consent
create or replace function public.zella_owner_autopay_set_consent(p_business_id uuid, p_on boolean, p_idempotency_key text, p_consent_hash text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_text text; v_repeat boolean;
begin
  perform public.zella_onboarding_authorize(p_business_id, true, true);   -- the active owner of THIS business, code verified session
  if p_on is null or p_idempotency_key is null or p_idempotency_key !~ '^[A-Za-z0-9_-]{8,100}$' then raise exception 'INVALID_INPUT'; end if;
  v_text := public.zella_billing_autopay_consent_text(p_on);
  perform public.zella_billing_consent_check(v_text, p_consent_hash);
  v_repeat := exists (select 1 from public.billing_owner_requests where operation = 'autopay' and idempotency_key = p_idempotency_key);
  -- the switch first: anything it refuses (payments not live, no subscription, no saved card, the same key with the other
  -- value) records no consent
  perform public.zella_owner_autopay_set(p_business_id, p_on, p_idempotency_key);
  if not v_repeat then
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
    values (p_business_id, auth.uid(), 'billing.autopay_consent', 'business', p_business_id,
            jsonb_build_object('direction', case when p_on then 'on' else 'off' end, 'words', v_text, 'consent_sha256', p_consent_hash,
                               'key', p_idempotency_key, 'agreed_at', now()));
  end if;
  return public.zella_owner_autopay_status(p_business_id);
end $$;

-- 4. the email Stripe's customer needs before invoices are sent instead of charged (server only)
create or replace function public.zella_billing_customer_email(p_business_id uuid) returns text
language sql stable security definer set search_path = public as $$
  select u.email from public.business_members m join auth.users u on u.id = m.user_id
   where m.business_id = p_business_id and m.role = 'owner' and m.status = 'active' and u.email is not null and u.email <> ''
   order by m.created_at, m.user_id limit 1;
$$;
revoke all on function public.zella_billing_customer_email(uuid) from public, anon, authenticated;

-- 3. grants: the consent version to signed in people (it checks the owner itself); the old switch to the server only
revoke all on function public.zella_billing_autopay_consent_text(boolean) from public, anon, authenticated;
revoke all on function public.zella_owner_autopay_set_consent(uuid,boolean,text,text) from public, anon;
grant execute on function public.zella_owner_autopay_set_consent(uuid,boolean,text,text) to authenticated;
revoke execute on function public.zella_owner_autopay_set(uuid,boolean,text) from authenticated;
commit;
