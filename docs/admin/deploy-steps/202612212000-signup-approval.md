# Self sign-up part 5, the admin approval (ARCHITECTURE §10.21.13; 21 Dec 2026)

Needs the owner's approval (NN-4). Applying it changes nothing anyone sees: sign-up stays behind `self_signup_live`
(off) and the decision emails behind `email_live` (off: recorded, not sent). Nothing is bought, called or texted: an
approval writes one provisioning job whose steps all wait (the runner is part 6). A decline queues the refunds and the
subscription's cancel in the billing outbox, which sends them to Stripe the way every refund is sent today.

1. Apply after `sql/zella_signup_checklist.sql`, at read committed (it refuses otherwise). It refuses with
   `VERSION_MISMATCH` if any of its functions exists in another version, or if `zella_signup_checklist_status()` or
   `zella_signup_gate(text,integer)` is not the version it replaces (it archives both first).
2. Check:
   - `select to_regclass('public.signup_provision_jobs');` is not null;
   - `select md5(pg_get_functiondef('public.zella_admin_signup_decide(uuid,text,text,jsonb,text)'::regprocedure));` is
     `6bd54a573b2b9eb6fedd2a12bf87381c`;
   - `select has_function_privilege('anon', 'public.zella_admin_signup_decide(uuid,text,text,jsonb,text)', 'execute');` is `false`;
   - `select count(*) from public.zella_function_archive where migration = 'zella_signup_approval';` is `2`.
3. Deploy the web app in the same window: the New sign-ups sidebar item (`/signups`) needs these functions; the
   applicant's checklist and Waiting screen read the new fields and keep working without them.
4. Before `self_signup_live` goes on (its own approval): the Zella Voice owners who decide need an authenticator app
   (every decision needs a code entered in the last 5 minutes).
5. Rollback: `sql/rollback/zella_signup_approval_rollback.sql` (exact: the two replaced functions come back from the
   archive; refuses while `self_signup_live` is on, while any provisioning job exists or while an application waits for
   changes asked here). Decisions, refunds and emails already recorded stay.
