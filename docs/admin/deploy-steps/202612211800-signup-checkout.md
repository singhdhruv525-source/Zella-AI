# Self sign-up part 3, payment (ARCHITECTURE §10.21 step 8; D-329, D-323, D-321; 21 Dec 2026)

Needs the owner's approval (NN-4). Applying it charges nobody: sign-up stays behind `self_signup_live` (off).

1. Apply after `sql/zella_self_signup.sql`, `sql/zella_renewal_checkout.sql` and `sql/zella_autopay_consent.sql`, at
   read committed (it refuses otherwise). It checks `zella_stripe_grant_subscription_create(jsonb,jsonb)` is
   production's `29290a1596d10b6e9bd9a83acc886ef9` (archived for the rollback) and leaves it at
   `9f700502f42e37fcdfd92e5b4995d83a`.
2. Check:
   - `select to_regclass('public.signup_checkouts') is not null, to_regclass('public.billing_checkout_plan_addons') is not null;`
     is `true, true`;
   - `select md5(pg_get_functiondef('public.zella_stripe_grant_subscription_create(jsonb,jsonb)'::regprocedure));` is
     `9f700502f42e37fcdfd92e5b4995d83a`.
3. Deploy billing-api in the same window (its `signup_checkout_start` and `signup_checkout_return` need this file; the
   onboarding and renewal actions are unchanged).
4. Before `self_signup_live` goes on (each its own approval): run the Stripe test-mode checks in
   `docs/PAYMENTS_ARCHITECTURE.md` ("Self sign-up's payment"); register the app's domain for Apple Pay and Google Pay in
   Stripe's payment method domains (test and live); confirm `app_base_url` is the https app address (the session's return
   address is `/signup/pay?checkout=return`).
5. Rollback: `sql/rollback/zella_signup_checkout_rollback.sql` (exact; refuses while any sign-up checkout exists or
   `self_signup_live` is on).
