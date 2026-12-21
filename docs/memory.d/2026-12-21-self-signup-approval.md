# 21 Dec 2026: self sign-up, the admin approval built (not applied, not deployed)

- Build step 5 of ARCHITECTURE §10.21.13, from the approved mock-ups (KitSignupAdmin: the queue, the review, approve with
  the authenticator code, ask for changes, decline with the full refund, the AI model select, the provisioning panel):
  the New signups sidebar item `/signups` (`web/src/admin/signups/SignupsPage.jsx`) and the review `/signups/<id>`
  (`SignupReview.jsx`), against the new pending migration `sql/zella_signup_approval.sql` (rollback in `sql/rollback/`).
- Kit patterns followed: the queue is the UI Kit's list with status tabs (tables14 and tables11: tabs, a select on a
  phone, a card over the table, stacked rows on a phone, Empty); the review is a detail page with a side panel (sheet1)
  for changes and for decline; Approve is the kit's verification dialog (dashboard-modal26: a six digit code; the repo
  has no code slot component, so one numeric field); the decline panel states the refund like alert-dialog1. Only the kit
  components in `web/src/components/ui` (and the zv wrappers built on them).
- Decisions made while building (worth the owner's look):
  - Who decides: a Zella Voice owner (`zella_platform_is_approver`, D-80, D-320), not a new permission; reading needs
    businesses.view. Every decision needs a code from the authenticator app in the last 5 minutes, checked in the
    database from the session (aal2 and a totp sign-in no older than 300 seconds), so the screen asks for a code each
    time, also for changes and decline.
  - The AI model at approval: the platform default (follows the platform) or a model from the approved list with
    passing test calls (kept even when it is today's default); recorded in `business_ai_models` and on the job.
  - The provisioning job is its own table, `signup_provision_jobs`, one per approval, every step waiting; part 6 runs it
    and may mirror the steps into `provisioning_steps` (the admin setup's table, which this part leaves alone).
  - Decline refunds every succeeded Stripe payment in full as an `error` refund through the existing refund outbox, one
    key per payment, and cancels the subscription at once (the existing cancel path, DELETE). A trigger moves the
    application to refunded when every refund is processed.
  - Ask for changes may name the business, Teach Ava or the receptionist: while changes are asked only those steps
    reopen (D-338, decided by the owner 21 Dec 2026, narrowing D-339 for that state; before Submit D-339's editing stays). `zella_signup_gate` and
    `zella_signup_checklist_status` are replaced from their audit fix versions and archived; after saving, a step returns
    to the checklist. The plan and payment stay closed.
  - The ID photo's Open needs `businesses.manage`: the edge action `document_view` requires it (as on the Verification
    desk). The review says so to a businesses.view admin instead of offering a button that would be refused.
  - Emails J1 (approved), J2 (changes) and J3 (declined) are recorded as mandatory platform emails and sent only while
    `email_live` is on; the in-app notice goes to the applicant's own user.
  - Reasons are picked from a list, never typed (owner, 21 Dec 2026, D-338 point 4): eight changes, each reopening its
    place, and six decline reasons, kept in the server function `zella_signup_reasons()` that the decision validates;
    notes are optional (up to 500 characters), required only for the decline reason "Other". The audit keeps the codes.
  - Screen text says "signup" without a hyphen (the no dashes rule; the mock-up's own word).
- Tests (isolated copy, `ZPG_COLLATION=icu:und`): `tests/signup_approval/run.sh` 100 passed (24 of them failed first against the typed reasons version);
  `load.sh` 50 decisions at once and 30 clicks on one signup, all passed; web `tests/signupsAdmin.test.mjs` 12, the web
  suite 2435; the sign-up suites self_signup 101, signup_checkout 78, signup_checklist 60 (after the audit fixes).
- Lesson: a STABLE plpgsql function can't write to a temporary table; page with a window function instead.
- #928 review fixes (21 Dec 2026):
  - While changes are asked, the checklist rows follow the same rule as the draft steps: `zella_signup_checklist_gate`
    is replaced (archived) so the ID photo reopens only for an "id" item, the phone only for a "phone" item, and the test
    call only for a Teach Ava or receptionist item; notifications are never a reason and stay closed; Submit stays open.
    Before, a business only request let the applicant replace the ID photo and the phone.
  - The decision emails were G1 to G3, the codes of the refund emails in `docs/BUSINESS_EMAILS.md`, so one
    notification preference would have covered both. They are J1 to J3 now (J was unused); a test checks the sign-up
    codes against both email catalogues.
  - The admin queue's "Show more" uses the list's request guard: a page answering after a tab change or refresh is
    dropped. With no platform default model set, the "Platform default" row can't be picked, so Approve stays off
    instead of the server refusing MODEL_REQUIRED.
  - Tests: `tests/signup_approval/run.sh` 113 passed (the 9 new checks failed first against the old gate), `load.sh` all
    passed; web 2649 passed (isolated copy, unit).
