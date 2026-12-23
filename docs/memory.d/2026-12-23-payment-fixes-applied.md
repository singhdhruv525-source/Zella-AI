# 23 Dec 2026: cancelling with a schedule, unclear Stripe answers held, sign-up add-ons recorded (owner approved, #954, #955, #956)

Three database files went into production, from main `04b927972`:
1. `zella_stripe_cancel_with_schedule` (#954), pasted by the owner with no migration log row.
2. `zella_stripe_retry_hold` (#955), migration log 20261223192156.
3. `zella_signup_addons_recorded` (#956), pasted by the owner with no migration log row.

**Rehearsed first:**
- `tests/release_rehearsal/run.sh --keep-going`: 106 checks passed, 0 failed, every rollback exact.
- The three files alone on the isolated copy of production, without `zella_billing_stop_words`: each applied twice with the same result, and the rollbacks brought back production's state exactly.
- Every other pending file still applies after them. `zella_google_profile_token_kept` still needs `zella_google_profile_sign_in` first, as before.
- The billing code tests from main passed locally: 113 checks.

**Read only before:**
- Public functions 2292 `1fdfabd8`.
- 0 paid sign-ups.
- `payments_live` on; `payment_stop_live`, `self_signup_live` and `signup_auto_approve_live` off.
- Every database function the four billing and admin app functions call already existed, so owner-provision-business v45, deployed earlier the same day from main with this code, needed nothing more.

**Read only after each file:**
1. 2301 `dc3c52b6`, 11 functions archived, `zella_stripe_cancel_resume` present.
2. 2301 `809352f1`, 3 archived.
3. 2322 `428ccd37`, 10 archived, 0 paid sign-ups with add-ons.

Each equalled the isolated build. At the end, the fingerprint is 256 groups and 8,685 items (`418d4103`), and `tests/lib/live_check.sh` passes.

**Edge functions,** deployed by the owner from `04b927972`:
- billing-api v18.
- billing-webhook v21.
- billing-worker v16.

All 20 deployed files equal main, compared by md5 (read only).

No switch changed. The web app's parts wait for the first web build.

**Still to do:**
- `zella_merge_opt_out_backfill`, after a backup of the consent rows.
- `zella_business_purge_complete` (#958).
- The Google stack.
- business-export (#258).
- `zella_billing_stop_words` with `payment_stop_live`.
- The n8n content updates, kept unpublished.
- `zella_fk_delete_order` last.
