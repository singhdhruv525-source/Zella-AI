# The security suite runs every check on production's state again (audit Q1, 22 Dec 2026)

- `tests/security/run.sh` had 10 tests that stopped in their fixtures on production's state, before the check they were
  written for, and 1 (`staff_add_lead`) that did so on the baseline. Fixed in the fixtures only: every guard stays on.
- **The claim that all 10 were only outdated fixtures was wrong for one.** Once `mfa` ran it found tables without the two
  step sign in policy: `sql/zella_mfa_policy_gap_2.sql` (built, not applied, its own branch). `mfa` stays red on
  production's state until that file is applied. Don't change the test.
- What stopped the others, each a rule that is meant to be there: the double booking guard (`SLOT_TAKEN`), the industry
  launch gate, a verified email for admins, a real session for accepting an invitation, one discount a year, an admin's
  session needing the code, and transcripts kept only when recording is on.
- `tests/security/lib/fixtures.sql` makes what those rules ask for (a verified address, a stored session, an open
  industry, a plan, kept transcripts). Use it in a new test.
- **No booking or pet can be linked to another business's customer, and no booking to another business's or another
  customer's pet.** Proven on production's state, for server writes and staff. Two or more layers refuse each.
- **Lesson:** a refusal test must name the exact refusal, and show that the same call works for someone allowed. The
  loose ones now do; none was hiding a hole. In the cross business probe 7 functions stopped before asking who was
  calling. Six now get a real value and refuse correctly; the seventh (`zella_signup_identity_upload_check`) needs
  sign-up on, and `tests/signup_checklist/run.sh` covers it. The probe fails on any other call that never reaches that
  check.
