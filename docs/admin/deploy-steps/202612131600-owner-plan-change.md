## The owner's plan change (owner decisions, 13 Dec 2026, D-290): deploy steps, NOT run

Two database files, then the web app. Nothing here has been applied, deployed or switched on. Each numbered step needs
the owner's approval of that exact step (`NN-4`, `DEC-1`), a backup of what it replaces first, and the check after it.
Nothing calls Stripe, charges anyone or sends a message while `payments_live`, `email_live` and `sms_live` stay off:
with them off, every owner or phone change is a recorded dry run (`billing.plan_change_dry_run`).

1. **`sql/zella_plan_change_on_effect.sql`** (deploy order `202612131600`). Replaces 12 production functions (each
   archived first in `zella_function_archive`, migration `zella_plan_change_on_effect`) and adds 8 server-only ones and
   columns on `billing_plan_changes`. Before: `select count(*) from public.billing_plan_changes where status in
   ('preparing', 'previewed', 'confirmed', 'scheduled');` is 0 (payments have never been on, so it should be; a change
   in flight would keep running on the new functions, but check first). Apply at read committed (the file refuses
   otherwise, `ISOLATION_REQUIRED`). Verify:
   `select md5(pg_get_functiondef('public.zella_plan_change_begin(uuid,text,text,text,uuid)'::regprocedure));` is
   `21a11af44806c6f33327e7ed3cf9293a` and
   `select md5(pg_get_functiondef('public.zella_billing_plan_current(uuid)'::regprocedure));` is
   `f43971ed6a43fadfef9c775609be3137`. Record it in `sql/MANIFEST` and `docs/SCHEMA_STATUS.md`; refresh
   `sql/live/production.fingerprint` read only.
2. **`sql/zella_owner_plan_change.sql`** (deploy order `202612131601`, after step 1). Adds `plan_change_verifications`,
   four columns on `billing_plan_changes`, 22 functions, three triggers (platform emails, text messages, team
   notifications) and one restrictive row rule on `platform_emails` (code emails V1 hidden from business members), and
   replaces `zella_admin_platform_email_detail` (archived first). Verify:
   `select md5(pg_get_functiondef('public.zella_admin_plan_change_code_send(uuid,uuid,text,boolean)'::regprocedure));`
   is `d891abdcc0487c96f1371c2e31c3ca7d` and
   `select md5(pg_get_functiondef('public.zella_admin_platform_email_detail(uuid)'::regprocedure));` is
   `39eeef47063fc7ebc41e11457d794dc8`. Record as in step 1.
3. **`sql/zella_plan_limits_upgrade_now.sql`** (deploy order `202612131602`, after step 1; owner decision on CodeAnt
   thread 4905926826, D-290): a paid upgrade raises the seat, phone number and location limits at once. Replaces
   production's `zella_plan_limits` (md5 `e4eeff5513172db1ace23dfec64ecfc8`, archived first) and adds one index.
   Verify: `select md5(pg_get_functiondef('public.zella_plan_limits(uuid)'::regprocedure));` is `3949098db2b0d6d130baa1e554685d39`.
   Record as in step 1.
4. **The web app** (Cloudflare), only after step 2: the CRM's Settings, Billing, Plan changes page calls the owner's new
   functions, and the admin's Billing tab opens the phone dialog. Deploy the reviewed build only (`REL-7`). Before step
   2 the page would show "That didn't work" (the functions don't exist yet), never a wrong amount.
5. **Before any real change (not part of this deploy; each its own approval):**
   - the Stripe sandbox proofs (`docs/PAYMENTS_ARCHITECTURE.md` §16.8) for this flow, on the test business only (D-280),
     including the length of Stripe's pending update window (§6.6b: it could not be read here);
   - `app_base_url` set (the phone link refuses without it, `APP_URL_MISSING`);
   - `email_live` on (the codes and links are emailed; off, they are dry runs) and, for codes by text, `sms_live` and
     `sms_from_number` with US texting registration done (`COM-10`);
   - `payments_live` on through `zella_payments_switch`, one business first.
6. **Rollback** (`NN-10`), newest first, web app first: `sql/rollback/zella_owner_plan_change_rollback.sql` and
   `sql/rollback/zella_plan_limits_upgrade_now_rollback.sql` (either order), then
   `sql/rollback/zella_plan_change_on_effect_rollback.sql`, which refuses while either is still applied (`ROLLBACK_ORDER`). Each restores production's functions exactly and
   refuses (`ROLLBACK_HAS_DATA`) once a verification, a change by tier or a plan version written by this flow exists,
   so no customer data is deleted (`DB-4`); refused, a person decides what to keep. The first rollback checks the
   second's data too, at its start (CodeAnt on #811), so the two roll back together or not at all: a release is never
   left with the owner's change rolled back and the plan change flow still in place. Rehearsed: apply, apply again, roll back
   twice, apply again on an isolated copy, identical function, column, policy and trigger fingerprints.
