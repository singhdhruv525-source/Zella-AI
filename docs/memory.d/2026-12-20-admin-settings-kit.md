# Admin Settings in the UI Kit (20 Dec 2026)

The owner asked for the admin dashboard's Settings screen, reviewed for what an admin panel's Settings should hold,
then built in the owner's UI Kit. Built on `claude/settings-kit-build`, not deployed; no database change.

## Owner decisions (20 Dec 2026)

- Settings keeps only what is platform wide. The 13 categories and about 45 pages became six sections: Platform,
  Rules, Data and privacy, Legal, System, Your account. Every page that repeated a menu section left Settings, and its
  old address opens that section (`web/src/settings/moved.js`).
- Admin roles, permissions and the sign in policy moved to Security, Users and access, beside the list of admins.
- Legal is one section: each document with its versions, status and next step, plus the call recording wording.
- System is one read only section, in plain words: no key names, switch names or project ids on screen; vendors are
  named with their role.
- The first mock-up (tabs) was not approved: "there is a setting page in shadcnui kit use that". The built page
  follows the kit's dashboard page `pages/settings` (side menu, settings cards, Reset and Save changes).
- Unpaid bills and calling usage rules moved to Plans and offers.
- The platform numbers (six months of businesses, subscriptions and AI calls, and data quality) moved to Overview.

## What was found

- Every value Settings saves is already checked on the server (owner-provision-business: `EDITABLE_SETTINGS` ranges,
  `platform_profile_save`, `maintenance_save`, `legal_save`, `legal_transition`; alert rules, retention and recording
  in their database functions), so no migration was needed.
- The maintenance notice blocks nothing (the code says so); the first mock-up's "pages are read only" was wrong and the
  built page says "Calls are still answered, and nothing is blocked."
- Business onboarding (its Delete draft and retries) existed only in Settings; it moved to the Businesses page, below
  the list, rather than being lost.
- Still in the old look inside the new cards (follow ups): alert rules, data retention and exports, recording policy,
  the personal panels, Business onboarding, and the calling usage ledger.
