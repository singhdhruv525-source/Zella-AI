# 21 Dec 2026: self sign-up, the setup checklist, Submit and Waiting built (not applied, not deployed)

- Step 9 of the approved mock-ups (SuChecklist, SuPhone, SuNotifications, SuWaiting): `/signup/checklist`
  (`web/src/signup/SignupChecklist.jsx`) and `/signup/status` (`SignupWaiting.jsx`), against the new pending migration
  `sql/zella_signup_checklist.sql` (rollback in `sql/rollback/`). Only a paid applicant reaches it (paid, checklist_done,
  changes_requested); after Submit every sign-up address opens Waiting.
- Reused: the owner-onboarding edge function's private upload path for the ID photo (a new `signup: true` mode calls
  `zella_signup_identity_upload_check` and `zella_signup_identity_document_add` instead of the owner functions; the
  photo lands in `business_verification_documents` as owner_identity, pending_review, in the admin Verification queue);
  `CARRIERS` from `web/src/wizard/forwardingCodes.js`; the forwarding choices (always, no answer, busy or no answer);
  `zella_rate_limit`, `zella_platform_alert`, `zella_signup_audit`, `zella_signup_norm_phone`; the sign-up frame.
- Decisions made while building (worth the owner's look):
  - No applicant number search exists (the number search is admin only), so a new number holds the area code only,
    "Number search opens soon", and the number is picked and bought at approval (D-320). No numbers are made up.
  - The forwarding guide needs the Zella Voice number, which exists only after approval, so keep my number stores the
    number, phone company and when to forward now, and the steps show after approval (the mock-up's own words).
  - One ID photo, not front and back: the server keeps one owner_identity document per business (a new one replaces
    the old). A back side would need its own document kind.
  - Notifications gained `urgent_call` to match the mock-up's "Urgent calls". They live in the draft
    (`draft.checklist.notifications`) because an applicant has no business membership yet; approval copies them into
    `notification_preferences` (part 6).
  - The test call only records the request (3 a day, behind `setup_test_calls_live`). Keep that switch off for sign-up
    until the part that places the call exists. No transcript is ever shown before a real call.
  - The Waiting screen sees the decision after the application closes: `zella_signup_checklist_status` returns the latest
    decision of the last 30 days, its status only.
- Tests (isolated copy, `ZPG_COLLATION=icu:und`): `tests/signup_checklist/run.sh` 54 passed, `BEFORE=1` 9 of 54;
  `load.sh` 301 applicants plus 50 parallel Submits from one applicant, all passed; owner-onboarding Deno 35 passed (9
  of the 10 new ones fail on the old handler); web `tests/selfSignupChecklist.test.mjs` 13 passed, the web suite 2613.
- Lesson: `zella_signup_norm_phone` returns the last 10 digits, not E.164; check the 10 digits, then store `+1` and
  the digits.
