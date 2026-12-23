# #681 brought up to date: the database enforces the fallback number (D-126, D-131, D-228, D-273)

- Built, not applied. Its SQL still fits production as it is: `zella_business_deletion_cancel` is unchanged there.
- The new Go live button (`zella_request_activation`) is refused without a valid number too, though its checklist can say
  everything is done ("A way for callers to reach a person" passes with any routing rule). The owner is told in words.
- Self sign-up saves no fallback number (`zella_signup_setup_inputs` writes an empty one), so a business that signs up itself
  can't go live until someone adds one. Creating it is allowed.
- Not covered: a location's own `transfers` setting (`zella_location_setting_check`) can still hold a Zella Voice number as its
  fallback. D-273 says a fallback is never one, so this needs a follow-up file.
- The admin words moved with the redesign: the "Asked for ..." message is in `web/src/admin/RolesAccess.jsx` now.
- **When it is recorded as applied (moved to `sql/MANIFEST`):** about 200 test files insert businesses that are already live, which its guard
  refuses. `tests/lib/live_business_fixtures.sql` makes a test copy accept that insert, as production keeps the businesses that were
  live before the file; every other check stays on. `tests/security/run.sh` runs it now (the rehearsal needs it); the pull request that
  records the file as applied must run it in the other suites' builds too, except this file's own suite.
