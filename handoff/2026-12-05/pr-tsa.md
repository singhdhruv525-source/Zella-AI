Owner decision D-93 (4 Dec 2026). Built on #272 (`claude/email-link-paths`) for the M10 link, so this draft targets that branch and shows only this change. Once #272 merges, change the base to `main`. Plan: #273.

## Purpose

M10's "Fix the registration" opened Messaging setup, which only said whether texts were on. Now owners **and admins** see what the carriers said and tap "Send it again". The Zella Voice team resubmits by hand. There is no provider integration, and nothing is called (D-93, COM-10).

## What changed

- `sql/zella_texting_registration_send_again.sql` (new, built, not applied):
  - `texting_registrations.fix_requested_at`, `fix_requested_by` and `fix_note` (up to 300 characters). Members already read their own row through its row security.
  - `zella_texting_registration_send_again(p_business, p_note)`:
    - Who: owners and admins of that business (TEN-3, TEN-9); two step sign in once it is set up (SEC-17).
    - When: only while the registration is rejected (else `NOT_REJECTED`). One open request per rejection; asking again gives `changed: false`.
    - Audited `comms.texting_registration_send_again` with the role (DB-13).
    - Raises a platform alert `texting_registration_send_again` for the team.
  - A request is open while the status is rejected and the request is newer than the rejection. The team's existing `submitted` record closes it, and a later rejection allows a new one. The admin function isn't changed.
  - Conventions: read committed check, `zella_schema_change` lock, md5 guard.
- `sql/rollback/zella_texting_registration_send_again_rollback.sql`: exact. Refused once a request is recorded (roll forward), and on drift.
- `_shared/catalog.json`: labels for the audit action and alert kind (the catalog drift check).
- Web: `web/src/settings/TextingRegistrationCard.jsx` at the top of Settings > SMS, email and messages > Messaging setup.
  - The state as a word: Not started, Waiting for the carriers, Approved or Needs a change.
  - For Needs a change: what the carriers said, three short steps, "Send it again", and "Check your business information".
  - Managers, staff and viewers see the state; the button is for owners and admins.
- `web/src/textingRegistration.js`:
  - The page says "Sent to Zella Voice..." only when the server answers `changed: true`. It never says resubmitted or approved (NN-11).
  - A failed load is never "Not started"; an unapplied database says so.
  - No email promise is made. The M9 and M10 emails aren't live yet, and on main they can't apply (see below).
- Docs: SCHEMA_STATUS row, ARCHITECTURE (REQ-COM-ISO-06 and file row), BUSINESS_EMAILS (M10), DEPLOY_ORDER section (with the manual resubmission step).

## Phone design (D-82)

UXKIN references studied as patterns only, nothing copied:
- Tinder "Learning about photo verification" (j_9BZCaowERtNA): how it works before the action, with a quieter second choice.
- Napper "Manage a subscription" (j_ayoyDk5Uvrdj): short dated steps.

On a phone, the carriers' words come first, then the steps. The primary action is full width and 44 px tall.

## Tests (TDD: each was run red first)

- `tests/texting_send_again/run.sh` (isolated Postgres): **23 passed, 0 failed**.
  - Before the file, the business can't ask (the gap).
  - Repeatable read refused. Apply, again, exact rollback, again, re-apply.
  - Manager, staff, viewer, and another business's owner and admin are refused, and nothing changes.
  - The admin asks; asking again doesn't change it. Who asked and the note are kept; the status stays rejected.
  - Business B's owner asks for B only.
  - Audit with the role; alert raised.
  - Members read their own request; another business's row stays hidden.
  - After `submitted`: NOT_REJECTED. A later rejection allows a new request. No row, or approved: NOT_REJECTED.
  - Two step sign in; anonymous refused; no provider call in the file; rollback blocked once recorded.
- `web/src/textingRegistration.test.mjs`: **6 passed**.
- All web unit tests from `web/`: passed, 0 failed (1186 dots).
- `npm run lint` (includes catalog drift) and `npm run build`: pass.
- `tests/browser/texting-send-again.cjs` (real browser, local stand in, isolated database, 360 and 1280, deviceScaleFactor 2): **12 passed**.
  - Owner (360) and admin (1280) send it again; the database records that person, and the status stays rejected.
  - The page never says resubmitted or approved, and the button goes while the request is open.
  - No page errors. A manager sees the state without the button.

Screenshots (scratchpad, not committed): `/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/ea-shots/texting-send-again` (360 and 1280: needs a change, confirm, sent, manager).

Not run: `tests/texting_sender/run.sh` and `tests/waiting_emails/run.sh` (they don't apply this file), `tests/security/run.sh`.

## Production impact

None until the owner approves (NN-4). Order: `zella_texting_registration.sql`, this file, then the web app. Each resubmission to the carriers is a manual live step the owner approves.

## Rollback

The web app first, then `sql/rollback/zella_texting_registration_send_again_rollback.sql`.

## Found while building (not fixed here)

On an isolated database (production's structure, the email dependencies, then main's files in order), `sql/zella_texting_registration.sql` applies and leaves `zella_admin_set_texting_registration` at md5 `cced591ac6007dddb26ec1ca02f9e0b2`. `sql/zella_email_texting_registration.sql` then stops with VERSION_MISMATCH, because it expects `b82b84cf59ce7ed4452505ab06bbdd7a` (the `claude/fix-texting-sender` version at 00521174).

The two versions differ in one line: whether an approval or rejection recorded without a submission fills in the submission date. So M9 and M10 can't be applied from main as they are. This PR doesn't need that file, and it's recorded in DEPLOY_ORDER (AGT-4).

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
