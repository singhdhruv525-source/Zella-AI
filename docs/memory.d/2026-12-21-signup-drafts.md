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

## Layout amended the same day: Signups under Businesses (D-348)

- **What:** the owner rejected the Drafts tab design ("there be a new Signups option that should be part of Business;
  whoever tries to signup comes there, then it will automatically show in business list") and approved the
  `signups2-*` mock-ups. Built on `claude/signups-under-business`: Signups is a sub item of Businesses in the sidebar
  (with how many wait for review); one list of every signup by status tab (`zella_admin_signups`); one signup opens
  with the business page's header and tabs, the review's pieces and decision dialogs moved onto them; All businesses
  lists a self signup only once approved, with "Came from" (`sql/zella_admin_businesses_signups.sql`, replacing the
  applied list function; archived, exact rollback). The Drafts tab and "Continue this signup" page are gone.
- **Lesson:** a page that reuses the business page's header must keep its grid to the screen width
  (`grid-cols-[minmax(0,1fr)]`): the tab row's own width otherwise widens the whole page on a phone.
- **Honest gaps:** the sidebar's sub items are proven by tests and the mock shell's screenshot, not a screenshot of the
  real signed in dashboard. Staff notes on a signup (in the mock-up) aren't built: there is no notes table for signups.
  The old `zella_admin_signup_drafts` list function stays (tested) but no screen calls it now.
- **Proof:** `tests/signup_drafts/run.sh` and `tests/admin_businesses_signups/run.sh` on the isolated database, the
  release rehearsal, and `web/tests/signupsUnderBusiness.test.mjs`. No real provider was called.

## Finished the same day (owner: "finish this")

- **Staff notes on a signup:** `signup_staff_notes` in `sql/zella_signup_drafts.sql` (changed in place, still pending),
  append only, never the business's (no applicant access). Read with businesses.view, added with support.manage; card
  numbers masked by the D-347 rule, keys refused; audited without the words; deleted when the signup is removed.
  16 database checks written first (all failed before the table existed), now part of `tests/signup_drafts/run.sh`.
- **The decision buttons appear once:** Approve, Ask for changes and Decline only in the signup page's header; the three
  checks and the AI model moved into the Approve dialog; Overview's decision card is read only.

**CodeAnt on PR 935 (21 Dec 2026, threads 5006434663, 5006438713, 5006438725).** A team plan change used to send no
add-ons, and `zella_signup_plan_choose` replaces the stored list, so the business's add-ons were silently deleted. Now
the team save keeps the stored add-ons when none are sent (`zella_admin_signup_draft_save`), the plan form sends them,
and an add-on the new plan doesn't offer is refused by name (`ADDON_NOT_OFFERED`, the business's own rule): the form
names it from the price list (`addon_names` in `_draft_get`) and drops it only after Remove and save. The Approved tab
folds its columns on a phone, and the compact chat history is a focusable, named log.
