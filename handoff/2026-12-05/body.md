## Purpose

`sql/zella_live_switches.sql` (message only, `ARC-8`, `NN-3`) and `sql/zella_contact_window.sql` (contact hours, `COM-3`) are both unapplied. Both replaced the same functions starting from production's version, so whichever went second refused (`VERSION_MISMATCH`). That meant the two sets of rules could not both be in force. This PR stacks them so both apply together. Owner-approved task, 4 Dec 2026.

The overlap is **three** functions, not two: `zella_prepare_sms`, `zella_claim_callbacks` **and** `zella_claim_followup_calls`.

Neither file is in `sql/MANIFEST`, so neither is applied in production (`DB-7` check done first).

## Order, and why

1. `sql/zella_admin_access_safety.sql`, then `sql/zella_live_switches.sql` (unchanged)
2. PR #168 prerequisites, if not applied yet (`zella_customer_timezone`, `zella_reminder_times`, `zella_usage_month`)
3. `sql/zella_contact_window.sql` (changed: now stacks on live switches)
4. `zella_business_clock`, `zella_ai_dates` and the rest of the date list, unchanged

**Why live switches goes first:** three other chains already build on it unchanged: `zella_platform_approvers`, the AI and phone files (`tests/lib/aiphone_fixtures.sh`) and the locations files (`tests/locations/lib.sh`). Contact window is applied only by its own tests and the date and time zone tests. With contact window on top, this PR changes one migration and its rollback. The other order would change live switches, its rollback and every chain built on it. It would also need new anchors, because live switches' `zella_claim_callbacks` anchor is not in contact window's body.

## What changed

- `sql/zella_contact_window.sql`
  - The guard accepts only live switches' post-apply md5 for each of the three functions.
  - On production's version, or when `zella_message_only` is missing, it stops with `VERSION_MISMATCH ... (apply sql/zella_live_switches.sql first)` and changes nothing.
  - Each new body keeps live switches' message only check, unchanged and in the same place. No new product rule was needed.
- `sql/rollback/zella_contact_window_rollback.sql`
  - Restores live switches' version of the three, byte for byte.
  - Checks the md5 of each after the restore.
  - Refuses on drift (`ROLLBACK_DRIFT`).
- Downstream files (`zella_business_clock`, `zella_ai_dates`, `zella_money_dates` and the rest of the date list) don't touch the three functions, so none changes.
- Test prerequisites: `tests/contact_window`, `tests/business_clock`, `tests/datetime`, `tests/timezones` and `tests/owner_scenarios/reminders_run.sh` now apply admin access safety and live switches before contact window. No assertion was changed or removed (`QA-2`).
- Docs:
  - `docs/admin/DEPLOY_ORDER.md`: the order, why, and the rollback.
  - `docs/SCHEMA_STATUS.md`: both rows.
  - `docs/ARCHITECTURE.md` §18.5a: a table of the order of checks with both files applied, linked from §9.3 item 7.
  - The datetime generator's docstring.

With both files applied, the checks run in this order:
- `zella_prepare_sms`: suspended business, then **message only**, plan gate, **consent and opt-out**, marketing switch, **contact hours** (marketing), template. With `sms_live` off it answers `live: false`, so the worker records a dry run.
- `zella_claim_callbacks`: inactive business, then **do not contact**, **message only** (a person calls back), **contact hours** (moved, never dropped).
- `zella_claim_followup_calls`: inactive business, then **message only**, **consent and do not contact**, **contact hours**.

Opt-out, do not contact and message only each stop the contact on their own. Which one is checked first only decides the reason that is recorded. Nothing is sent either way (`NN-8`).

## Tests (isolated Postgres, socket `/var/lib/postgresql/zella-sec`, port 55433; per-run databases, all dropped)

| Suite | Result |
|---|---|
| `tests/messaging_safety_order/run.sh` (new) | **41 passed, 0 failed**. On `main` the same suite stops after 1 pass and 4 failures (contact window applies alone on production, then live switches refuses). |
| `tests/contact_window/run.sh` | 321 passed, 0 failed (321 on `main` too) |
| `tests/business_clock/run.sh` | 86 passed, 0 failed |
| `tests/timezones/run.sh` | 94 passed, 0 failed |
| `tests/owner_scenarios/reminders_run.sh` | 44 passed, 0 failed |
| `tests/live_switches/run.sh` | 81 passed, 0 failed |
| `tests/datetime/run.sh` | 293 passed, **2 failed**. The same 2 fail on unchanged `main` (293/2): `F3 receipt render`, `MISSING_FIELD:F3:role` in `web/supabase/functions/_shared/businessEmails.js`. That is a JavaScript email render, not this change. |
| `tests/security/run.sh` | ALL PASSED (59 PASS lines) |
| `python3 tests/datetime/gen_test.py` | 17 tests OK |

The new suite covers:
- **Order:**
  - Contact window alone on production is refused ("apply sql/zella_live_switches.sql first") and nothing changes.
  - Live switches, then contact window: each applies, and a second run of each changes nothing (`DB-2`).
  - Running live switches again on top is refused and changes nothing.
  - Live switches' rollback is refused while contact window is applied, and changes nothing.
- **Rollback:**
  - Contact window's rollback restores live switches' functions, owners and grants exactly, with the md5 of the three checked.
  - Running that rollback twice changes nothing.
  - A hand-changed function stops both the apply (`DB-3`) and the rollback.
  - Both rollbacks, newest first, restore production's functions exactly, plus every table, column, trigger, policy and index. The exception is `live_switch_requests`, which live switches' rollback keeps on purpose.
- **Behavior**, with zones picked at run time so that it is day for one business and night for another:
  - STOP and do not contact always skip.
  - With the texting switch off, a text is recorded as `dry_run`.
  - Message only sends no text and no automated call; due callbacks go to a person.
  - At night, a marketing text, a callback or a follow-up call is moved to its next window, never dropped.
  - Message only and night together: message only wins.
  - The other business is unaffected.

**Not run:** `tests/platform_approvers`, the AI and phone suites and the locations suites. `sql/zella_live_switches.sql` is unchanged and none of them applies contact window.

## Production impact

None until the owner applies these files, each with its own approval (`NN-4`, `DEC-1`). Nothing here was applied anywhere but the isolated test server. No switch changes when either file runs.

## Rollback

Newest first:
1. `sql/rollback/zella_contact_window_rollback.sql` puts live switches' version of the three functions back, md5 checked.
2. `sql/rollback/zella_live_switches_rollback.sql` puts production's version back.

Each refuses out of order or on drift and changes nothing. To undo this PR before anything is applied, revert the two commits.

## Open question for the owner

`sql/zella_texting_sender.sql` also changes `zella_prepare_sms` starting from production's version. I checked this on an isolated copy: it applies on production but refuses (`VERSION_MISMATCH`) once `sql/zella_live_switches.sql` is applied, with or without contact window. It needs the same stacking before it can follow these two. It is out of this PR's scope and is listed in `docs/admin/DEPLOY_ORDER.md`.

## Rules

`COM-1`, `COM-3`, `ARC-8`, `NN-3`, `NN-8`, `AUT-4`, `TEN-3`, `DB-1` to `DB-7`, `DB-14`, `QA-1` to `QA-5`, `NN-4`, `ARC-11`

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
