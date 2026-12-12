# 12 Dec 2026: the held set is live (16 files, 4 parts, owner pasted each in the SQL editor)

- **What went live:** `zella_admin_attention`, `zella_mfa_policy_gap`, `zella_texting_sender`, `zella_texting_range_guard`,
  `zella_texting_inbound`, `zella_stripe_embedded_checkout` (part 1); `zella_stripe_owner_pay`,
  `zella_business_number_moves`, `zella_display_timezone` (part 2); `zella_extra_line_money_rules`,
  `zella_billing_email_autopay`, `zella_record_suggestion_tenant`, `zella_payment_stop_calls`,
  `zella_payment_stop_calls_validate`, `zella_owner_invitation_acceptance` (04c) (part 3);
  `zella_erase_customer_everything` (part 4). Merged in #776; each part approved by the owner separately.
- **Checked read only after each part:** production's fingerprint equalled the rehearsal's exactly: part 1
  `80c9ad7a`, part 2 `68b83ac7`, part 3 `4aa9d5a6`, part 4 `256 / 6,841 / b9ad7401`. Every `*_live` switch stayed off.
  After part 4: no table with row security lacks `zella_mfa_required`; `zella_accept_my_invitations` is 04c's
  (`c1b95472`).
- **Part 1 had 10 more items than the first rehearsal:** production's three `backup_20261104_*` tables (owner decision
  S1), which the MFA file protected as designed (the policy on each, plus its record table
  `zella_mfa_policy_gap_prior`). Confirmed read only: row security on, no client grants, each recorded. Full test builds
  now carry stand-ins for them (`sql/live/production_backups.sql`), so `tests/lib/live_check.sh` passes again
  (256 of 256 groups, 6,841 items).
- **Nothing changes for anyone yet:** texting, payments and the payment stop stay off until the owner turns each switch
  on. With these files live, `billing-api`, `billing-webhook` and `billing-worker` have every database function they
  call (D-280: Stripe practice next, on production with a test business only).
- **Still not deployed:** `zella_business_clock` and the date files behind it (rebuild needed: production's
  `zella_brain_context` changed on 9 Dec), the files waiting on owner decisions (D1 to D6, #746, the industry launch gate,
  the shared tool policy), and the stuck-send index and `zella_export_no_model` (their own steps).
