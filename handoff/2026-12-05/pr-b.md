## Merge #235 first

This branch is built on #235's head (`claude/voice-tool-policy`, d0657438). Until #235 merges, this PR also shows #235's commits; its own change is the last commit, 0fbd442c. The migration refuses to run without #235's `sql/zella_tool_policy_shared.sql`: its guard is on #235's `zella_ai_voice` (md5 a33d5962). If #235 changes that function, this file's guard and md5s must be recomputed. #235 itself is not changed here.

## Purpose

Owner decisions, 4 Dec 2026: an emergency on a call reaches the business's owners and admins by email from Zella Voice, always, and nobody can turn it off. The email gives the time on the business's clock and a link to the call, with no caller details. The CRM call view shows what really happened to the email.

Rules: `DB-10`, `PRV-3`, `COM-5`, `UX-1`, `UX-2`, `NN-11`, `ARC-10` (no new provider or service), `TEN-5`, `TEN-7`, `DB-3`, `DB-4`.

**What was already there** (applied, `sql/zella_email_delivery.sql`): every urgent notification, emergencies included, became a neutral N1 email ("A caller needs a person now") to the owners and admins through the platform outbox. It was keyed per notification and person and recorded as a dry run while `email_live` is off.

**What was missing:**
- which call the email is about;
- when it happened;
- the email could be turned off with a notification preference;
- the call view showed nothing about it.

## What changes

`sql/zella_emergency_alert_email.sql` (new migration, nothing applied):
- `zella_ai_voice` (#235's version, patched by checked exact text): the emergency notification names its call (`entity_id`), through `zella_notify`. Nothing else changes.
- `zella_claim_notification_emails` (patched by checked exact text):
  - An `emergency_call` notification is always emailed to the owners and admins. No preference stops it.
  - Other notifications keep respecting `notification_preferences`.
  - Emergency items also carry `call_id` and `reported_at`.
  - The patch works on production's version and on `sql/zella_business_clock.sql`'s (built, not applied). Apply that file first if it is wanted: it refuses after this one.
- `zella_emergency_email_facts(business, call, at)` (server only):
  - returns the call only when it belongs to that business;
  - returns the time in the house style on the business's clock ("Dec 4, 2026 at 8:05 AM, Chicago time"). Calls have no location yet, so the business's time zone is used, falling back to America/New_York if the zone is unknown.
- `zella_call_alert_email(call)` (active members of the call's business only; anyone else gets `NOT_ALLOWED`): counts of that call's emergency emails by outbox state, the number of people, and the last sent time. No addresses and no names.

Edge function `platform-emails` and the email catalogue:
- An emergency is written as the new email **N2**:
  - subject "Emergency reported on a call";
  - text "Emergency reported on a call at <time>. Open the CRM to see it.";
  - button "Open the call", linking to `/app/calls?business=<id>&call=<id>`, or to the calls list when there is no call;
  - footer: "Emergency emails are always sent to owners and admins."
- It is queued as mandatory with the key `email:N2:<notification>:<person>`, through the existing queue and live switch. Every other notification is still written as N1.
- The N2 row is added to `docs/BUSINESS_EMAILS.md`, and its snapshot to `web/tests/snapshots/businessEmails.snap.json` (the only snapshot change).

Web app (`web/src/BusinessCalls.jsx`, `web/src/emergencyEmailState.js`):
- A call handed over as an emergency shows an "Emergency email" section with its real state:
  - waiting to be queued;
  - queued (not sent yet);
  - not sent (email switched off, recorded as a dry run);
  - emailed (with the last sent time on the business's clock);
  - partly sent;
  - couldn't be sent;
  - checking, or couldn't check (with Try again).
- `/app/calls?call=<id>` opens that call, and the id is then removed from the address. A call of another business isn't opened, and the page says so.

Not in this PR:
- no texts: an emergency is never texted (#246);
- push notifications to phones (D-40);
- the 15 minute re-alert (`sql/zella_emergency_ack.sql`, not applied).

## Tests

All run on isolated Postgres and local stubs only. Every new test failed before its change.

| Check | Result |
|---|---|
| `tests/emergency_alert_email/run.sh` | 8 PASS (details below) |
| `web/tests/businessEmails.test.mjs` | 10 of 10 (new N2 case) |
| `web/tests/emailLayout.test.mjs` | 15 of 15 |
| `platform-emails` Deno tests | 18 of 18 (2 new) |
| `_shared` Deno tests | 43 of 43 |
| `web/src/emergencyEmailState.test.mjs` | 7 of 7 |
| `tests/browser/emergency-email.cjs` | 71 PASS (details below) |
| `tests/security/run.sh` | ALL PASSED (58 PASS) |
| Lint | exit 0 |
| Build | OK |
| Edge function type check | 22 ok |
| Unit test files in `web/src` | 18 of 18 |
| Files in `web/tests` | all pass |

`tests/emergency_alert_email/run.sh`, 8 PASS:
- The file refuses without #235.
- The test fails without the file.
- The test passes with the file applied twice. It covers:
  - exactly one email per owner and admin (not staff, not the other business);
  - sent even with the preference "off", both by kind and by email code;
  - an optional email turned off still isn't sent;
  - the call id, and the time in Chicago time;
  - queued, a retry queues no duplicate, and a dry run while email is off;
  - no text, and B unaffected;
  - the call view state for a member, refused for B's owner and for anonymous;
  - the grants.
- The rollback, run twice, restores the state exactly (fingerprint).
- The file applies again after the rollback.
- It also patches business_clock's claim, and rolls back to it.
- A changed function stops the rollback, and nothing changes.
- A changed function stops the file.

`tests/browser/emergency-email.cjs`, 71 PASS:
- the N2 email rendered at 1280 and 360;
- the email's button opens the call;
- the call view in 7 states at 1280 and 360, with no sideways scroll;
- a plain call shows nothing;
- another business's call isn't opened.
- Screenshots are at deviceScaleFactor 2.

## Production impact

None until the owner approves each step (`NN-4`); see `docs/admin/DEPLOY_ORDER.md`, "Emergency alert email". While `email_live` is off, as today, emergency emails are recorded as dry runs and nothing is sent.

## Rollback

`sql/rollback/zella_emergency_alert_email_rollback.sql` restores both functions exactly from the archive, refuses on drift, and drops the two new functions. Notifications and outbox rows are kept. Run it before #235's rollback. The web app and the edge function can stay.

## Docs

`docs/ARCHITECTURE.md` (§ notification emails), `docs/SCHEMA_STATUS.md`, `docs/admin/DEPLOY_ORDER.md`, `docs/MEMORY.md` §5, `docs/BUSINESS_EMAILS.md`, `tests/browser/README.md`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
