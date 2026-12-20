# 20 Dec 2026: group A (the plan change: on effect, the owner's change, upgrade limits now) applied (owner approved)

**Live now.** `zella_plan_change_on_effect` and `zella_owner_plan_change`, pasted by the owner into the SQL editor
(no log row; the first paste of the first file did not take effect, checked read only: nothing had changed, and the
second did), then `zella_plan_limits_upgrade_now` (migration log 20261220102927) through the Supabase connection after a
read-only check that the text sent hashed exactly as the file from `begin;`. Each was checked read only before and after
against an isolated build of the same queue (36, 65 and 2 objects; the md5s of the deploy steps:
`zella_plan_change_begin` `21a11af4`, `zella_billing_plan_current` `f43971ed`, `zella_admin_plan_change_code_send`
`d891abdc`, `zella_admin_platform_email_detail` `39eeef47`, `zella_plan_limits` `3949098d`). Production and that build
then had the same text for all 1,897 public functions (aggregate `07fee3c2...`) and the same fingerprint (7,359 items,
lines `c607d9fd...`). Archive rows 430 (14 more: 12, 1 and 1, as tested).

**Payments are on, and nobody was affected.** `payments_live` is on, so the deploy steps' "nothing calls Stripe while
payments stay off" no longer holds. Read only before: no plan change at all, no business with a plan version, no Stripe
link, invoice, checkout or billing period. Emails and texts are off, so plan change codes and links are dry runs.
`email_live`, `sms_live` and the other switches are unchanged.

**Still to do (the deploy steps' steps 4 and 5).** The web app's plan change page (not hosted yet), and before any real
change: the Stripe sandbox proofs, `app_base_url`, emails on, and one business first. The file refuses the start of a
change by plan version id (`OWNER_VERIFICATION_REQUIRED`), by design. The live `billing-api` (v8) was not redeployed
and was not checked against these files; check and redeploy it from `main` when billing is released.

**Tests** (isolated local test database): `plan_change_on_effect` 52 passed, 0 failed; `owner_plan_change` 99/0;
`plan_limits_upgrade_now` 18/0; `tests/lib/live_check.sh` PASS, 256 of 256 groups, 7,359 items. `zella_partition_monthly_1`
still applies after them.
