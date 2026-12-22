# 21 Dec 2026: the payments go-live batch applied, and its edge functions deployed (owner approved)

The owner chose one payments go-live with emails staying off. 17 database files were applied to production in this
order, all from main `f13573941`:

1. plan_step_next_steps
2. operations_save_rules
3. setup_finish_check
4. support_ticket_categories
5. renewal_checkout
6. custom_no_minimum
7. renewal_checkout_part2
8. payment_stop_renewal
9. autopay_consent
10. self_signup
11. signup_checkout
12. signup_checklist
13. signup_approval
14. signup_hold
15. support_chat
16. help_assistant_admin
17. renewal_change_invoice

The six large files (5, 10, 11, 13, 14 and 15) were pasted by the owner into the SQL editor, so they have no migration
log row. The other eleven went in through the migration log.

After the batch, `sql/seed/zella_help_articles_seed.sql` added the 16 starter help articles (migration log
20261221201700). It is listed in `sql/MANIFEST` as `seed/zella_help_articles_seed` so the isolated build has the same
rows.

**Left out on purpose:** `zella_billing_stop_words` (owner's choice). It goes in together with `payment_stop_live`
through the two-person path, and `email_live` stays off until then. It was tested to apply cleanly after this batch.

**Checked read only after each file:** production's public functions equalled an isolated build with the same files
(`ZPG_COLLATION=icu:und`). The final state is 2158 functions, `c76acc9f`.

**Checked read only at the end:**
- The live switches `payment_stop_live`, `self_signup_live`, `signup_auto_approve_live` and `support_chat_live` are off.
- The cron job `zella_renewal_link` was made inactive.
- The help articles (16, `2b019f92`) equal the isolated build.
- The fingerprint is 256 groups and 8,270 items. Production and the isolated build agree, and
  `tests/lib/live_check.sh` passes.

**Edge functions** were deployed by the owner from `f13573941` on 22 Dec 2026 (09:42 to 09:43 UTC):
- billing-api v15
- billing-worker v15
- owner-provision-business v40
- owner-onboarding v14
- signup-check v1 (new)
- support-assistant v1 (new)
- voice-sample v10
- business-email v9
- platform-emails v17

Five were compared byte for byte with git, and every file was equal:
- billing-api: 11 files.
- billing-worker: 6 files.
- owner-provision-business: 49 files.
- business-email: 9 files, including its import of `calendar-connect/logic.ts`.
- platform-emails: 7 files. It now runs the 2026-02-25.clover Stripe pin.

The other four (owner-onboarding, signup-check, support-assistant and voice-sample) came back inline from the tool.
They were checked by file names and content markers only, not byte for byte. billing-webhook is unchanged (v20).

**Still to do (owner):**
- **Stripe dashboard:**
  - Add the webhook events `payment_intent.amount_capturable_updated` and `payment_intent.canceled`.
  - Turn Stripe's customer receipt emails off.
  - Register the payment method domains.
- **Supabase:**
  - Auth: Google and Apple sign-in, the Turnstile keys and the signup-check keys.
  - Confirm `ANTHROPIC_API_KEY` is saved.
  - Set `support_chat_ai_model` from the approved list.
- **Approvals:** an authenticator app for each approving owner; the Terms, Privacy and help words.
- **Hosting:** for `app_base_url`.
- **Then:**
  - `zella_billing_stop_words` with `payment_stop_live`, through the two-person path.
  - The `zella_renewal_link` cron job.
  - Each sign-up and help-chat switch, as its own decision.

Not yet proven: the browser parts of Stripe.js (3DS, wallets) and the §16.8(b) check on the first real `invoice.paid`.

**22 Dec 2026, after the batch (owner approved, #935):** `zella_signup_drafts`, pasted by the owner with no migration
log row, then `zella_admin_businesses_signups`, migration log 20261222100008. Both were rehearsed first, with and
without `zella_billing_stop_words`, which still applies cleanly after them. Checked read only after:
- Public functions 2179 `31d65eae`, equal to the isolated build.
- The replaced Businesses list is archived.
- Both sign-up switches are off.
- The fingerprint is 256 groups and 8,311 items, and `tests/lib/live_check.sh` passes.

The admin screens for these ship with the first web hosting.
