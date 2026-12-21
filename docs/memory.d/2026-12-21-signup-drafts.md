# Signup drafts built (21 Dec 2026, D-348)

- **What:** the owner asked that every business that starts signing up show in the admin dashboard so the team can
  continue it. Built on `claude/signup-drafts` (stacked on the Help assistant page): `sql/zella_signup_drafts.sql`
  (pending, after `zella_support_chat`), New signups' three tabs, Drafts, "Continue this signup", and the business's
  "Filled in by Zella Voice" banner. Nothing applied, deployed or switched on.
- **Decision recorded with defaults** (D-348): owners and support staff; any draft; reminders day 1 and 3 and removal
  after 30 days, restarted by any change; delete only with a reason, hold released first.
- **Lesson:** a team save reuses the business's own step functions by running them as the business (the request's
  claims set for the call and put back), so the rules live in one place; the version is checked again by a trigger
  under the business's own locks, which is what catches a save racing the business.
- **Honest gaps:** removing a draft closes the application and clears its answers but leaves the inactive draft
  business record (cancelling it would start the business lifecycle's own steps). A draft before the Business step gets
  no reminder: notifications and emails belong to a business. The W1 to W3 email words need the owner's approval
  before `email_live`.
- **Proof:** `tests/signup_drafts/run.sh` on the isolated database; `web/tests/signupDrafts.test.mjs`. No real
  provider was called.
