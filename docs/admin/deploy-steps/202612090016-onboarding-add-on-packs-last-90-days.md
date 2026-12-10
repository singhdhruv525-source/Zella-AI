## Onboarding add-on packs last 90 days (owner decision P9, owner-approved fix 4 Dec 2026)

`sql/zella_onboarding_pack_90_days.sql` is built, not applied. It needs the owner's approval on its own, with a backup
before and proof after (`NN-4`, `DEC-1`). It changes one expression of `zella_billing_checkout_addons_grant`, so a pack
ticked at the onboarding Pay step ends 90 days after purchase instead of with the first period.

1. The owner-pay chain: `sql/zella_billing_email_fixes.sql` on its prerequisites, `sql/zella_stripe_embedded_checkout.sql`,
   then `sql/zella_stripe_owner_pay.sql` (it creates the grant this file changes; owner decisions, 4 Dec 2026, full
   billing chain in pull request #233).
2. `sql/zella_rollover_minutes_cap.sql`, then `sql/zella_pack_90_days.sql` (it carries a pack into each month opened
   before its 90-day end and never uses it after).
3. `sql/zella_onboarding_pack_90_days.sql`. It refuses (`VERSION_MISMATCH`) until steps 1 and 2 are applied, so a 90-day
   end is never recorded for a pack that would not be carried into the next month.

**Builds on pull request #233 (merged 4 Dec 2026).** #233 makes the billing chain apply in the owner's order (email_fixes,
owner-pay, the rollover cap, `zella_pack_90_days.sql` on owner-pay's `zella_stripe_on_payment_intent_succeeded`).
`tests/onboarding_pack_90_days/run.sh` passes on those files and uses the real `zella_pack_90_days.sql` (its stand-in
fallback stays for a state without #233).

Apply and rollback of this file take the billing chain's shared advisory lock (`zella_billing_chain`, the one every file of
the chain takes), so neither sees this file's or another chain file's change half done; while the 90-day grant is active
its saved original must be exact (a second apply rebuilds it, the rollback refuses without it).

Rollback, newest first: `sql/rollback/zella_onboarding_pack_90_days_rollback.sql` before the rollbacks of
`sql/zella_pack_90_days.sql` and `sql/zella_stripe_owner_pay.sql` (the owner-pay rollback refuses while this file is
applied, `ROLLBACK_DRIFT`; the pack-90-days rollback does not check, so keep the order). Packs granted meanwhile keep
their recorded 90-day end. Re-running `sql/zella_stripe_owner_pay.sql` after this file refuses (`VERSION_MISMATCH`), so
it can't silently put the period-end version back.
