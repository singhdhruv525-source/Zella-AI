# 23 Dec 2026: every opt out word, unanswered texts and emails held, usage as charged, and 3 smaller fixes applied, and owner-provision-business v43 deployed (owner approved)

Eight database files went into production through the migration log, in this order, all from main `8c3be90c9`:
1. `zella_sms_stop_words` (#950, audit T1).
2. `zella_text_unknown` (#950).
3. `zella_email_same_key` (#950, R1).
4. `zella_business_request_viewer` (#959).
5. `zella_usage_as_charged` (#972, R5-1).
6. `zella_checkin_ends_reminders` (#972).
7. `zella_ledgers_append_only` (#972).
8. `zella_followup_cancel_roles` (#972).

The logs run from 20261223112824 to 20261223113607.

**Rehearsed first:**
- All 9 pending files together: rollbacks exact, security suite 101.
- The 8 without `zella_billing_stop_words`: it still applies cleanly after them, and stays held for `payment_stop_live`.

**Read only before:**
- Public functions 2243 `aa3ece1f`.
- 0 messaging profiles.
- `sms_live`, `email_live` and `number_orders_enabled` off.

**Read only after each file:** the functions equalled the isolated build at every step.

**Read only at the end:**
- Public functions 2257 `951f9980`.
- The fingerprint is 256 groups and 8,570 items, equal to the isolated build. `tests/lib/live_check.sh` passes.
- The switches are still off.

**Edge function:** the owner deployed owner-provision-business v43 from `8c3be90c9` (11:50 UTC). A first attempt didn't land, and the rerun did. All 51 files are md5-equal to git, including `_shared/stopWords.ts` and `providers.ts`, the Telnyx stop rule with every opt out word. verify_jwt is false. `providers_test.ts` passed 75 of 75 (local).

**Lifted:** T1 (the STOP-only Telnyx rule) is fixed in code and live before any messaging profile exists, and R1's database part is in. `sms_live` and `email_live` stay off: the n8n workflow updates (SMS Sender, Follow-up Texts, Staff Texts, Email Sender, Follow-up Emails, Admin Alerts, Owner Emails) are their own step, kept unpublished. Activating any workflow is a separate owner decision.

**Watch:** five edge deploys in a row needed a second run before they landed. Always check the version after an owner says "done", and ask for the command's output.
