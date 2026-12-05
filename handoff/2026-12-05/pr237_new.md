## Purpose

`sql/zella_live_switches.sql` (message only, `ARC-8`, `NN-3`) and `sql/zella_contact_window.sql` (contact hours, `COM-3`) are both unapplied. Both replaced the same functions starting from production's version, so whichever went second refused (`VERSION_MISMATCH`). That meant the two sets of rules could not both be in force. This PR stacks them so both apply together. Owner-approved task, 4 Dec 2026.

**Update (second owner-approved job, 4 Dec 2026):** `sql/zella_texting_sender.sql` (each business's own number, owner decision D1, `COM-11`) also changed `zella_prepare_sms` from production's version. It now stacks third, on contact window's version. It was not in `sql/MANIFEST` either (checked first), so it was never applied and `DB-7` allows the change.

The overlap is **three** functions, not two: `zella_prepare_sms`, `zella_claim_callbacks` **and** `zella_claim_followup_calls`.

Neither file is in `sql/MANIFEST`, so neither is applied in production (`DB-7` check done first).

## Order, and why

1. `sql/zella_admin_access_safety.sql`, then `sql/zella_live_switches.sql` (unchanged)
2. PR #168 prerequisites, if not applied yet (`zella_customer_timezone`, `zella_reminder_times`, `zella_usage_month`)
3. `sql/zella_contact_window.sql` (changed: now stacks on live switches)
4. `sql/zella_texting_registration.sql`, then `sql/zella_texting_sender.sql` (changed: now stacks on contact window), then the rest of the texting list (range guard, inbound), unchanged
5. `zella_business_clock`, `zella_ai_dates` and the rest of the date list, unchanged. None of them changes `zella_prepare_sms`, so steps 4 and 5 don't depend on each other.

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
- `sql/zella_texting_sender.sql`
  - Its `zella_prepare_sms` is contact window's version with only the sender changed: `v_from` comes from `zella_text_sender`, a business without an own active number or an approved registration is refused with the reason (after the plan gate, as before), and the answer carries `sender: business_number`. The function diff against contact window's version is exactly those three hunks.
  - The guard accepts only contact window's md5 (`b2189a11...`) or its own (`9e02db2e...`). On production's version it stops with `VERSION_MISMATCH ... (apply sql/zella_live_switches.sql, then sql/zella_contact_window.sql first)`, on live switches' version with `(apply sql/zella_contact_window.sql first)`, and changes nothing. It also refuses if the archive already holds another version for this file.
  - `zella_log_outbound_sms` is unchanged: neither earlier file touches it, so it still starts from production's version.
- `sql/rollback/zella_texting_sender_rollback.sql`
  - Restores contact window's `zella_prepare_sms` and production's `zella_log_outbound_sms` from `zella_function_archive`, byte for byte.
  - Checks the archived md5 before and the live md5 of both after the restore.
  - Refuses on drift (`ROLLBACK_DRIFT`), as before.
- Downstream files (`zella_business_clock`, `zella_ai_dates`, `zella_money_dates` and the rest of the date list) don't touch the three functions, so none changes.
- `tests/texting_sender/run.sh` now builds live switches and contact window (with their prerequisites) before the texting files, and first checks that the sender file refuses on production. No assertion was removed (`QA-2`).
- `tests/messaging_safety_order/run.sh` part 2: the do not contact check used another business's customer, so it passed as `unknown_customer`. It now uses the business's own do-not-contact customer and expects `no_consent`. Stricter, not weaker.
- Test prerequisites: `tests/contact_window`, `tests/business_clock`, `tests/datetime`, `tests/timezones` and `tests/owner_scenarios/reminders_run.sh` now apply admin access safety and live switches before contact window. No assertion was changed or removed (`QA-2`).
- Docs:
  - `docs/admin/DEPLOY_ORDER.md`: the order, why, and the rollback; the open question is removed.
  - `docs/SCHEMA_STATUS.md`: the live switches, contact window and texting sender rows.
  - `docs/admin/TEXTING_SENDER.md`: the order and the test counts.
  - `docs/ARCHITECTURE.md` §18.5a: a table of the order of checks with both files applied, linked from §9.3 item 7.
  - The datetime generator's docstring.

With both files applied, the checks run in this order:
- `zella_prepare_sms`: suspended business, then **message only**, plan gate, **the business's own sender** (texting sender), **consent and opt-out**, marketing switch, **contact hours** (marketing), template. With `sms_live` off it answers `live: false`, so the worker records a dry run.
- `zella_claim_callbacks`: inactive business, then **do not contact**, **message only** (a person calls back), **contact hours** (moved, never dropped).
- `zella_claim_followup_calls`: inactive business, then **message only**, **consent and do not contact**, **contact hours**.

Opt-out, do not contact and message only each stop the contact on their own. Which one is checked first only decides the reason that is recorded. Nothing is sent either way (`NN-8`).

## Tests (isolated Postgres, socket `/var/lib/postgresql/zella-sec`, port 55433; per-run databases, all dropped)

| Suite | Result |
|---|---|
| `tests/messaging_safety_order/run.sh` (new) | **72 passed, 0 failed** (was 41 before the texting sender job). Before the texting sender change the extended suite stopped after 2 passes and 5 failures: the old sender file applied on production, then live switches refused. |
| `tests/texting_sender/run.sh` | **70 passed, 0 failed** (69 checks before, plus the new order check) |
| `tests/contact_window/run.sh` | 321 passed, 0 failed (321 on `main` too; rerun after the texting sender change) |
| `tests/business_clock/run.sh` | 86 passed, 0 failed |
| `tests/timezones/run.sh` | 94 passed, 0 failed |
| `tests/owner_scenarios/reminders_run.sh` | 44 passed, 0 failed |
| `tests/live_switches/run.sh` | 81 passed, 0 failed |
| `tests/datetime/run.sh` | 293 passed, **2 failed**. The same 2 fail on unchanged `main` (293/2): `F3 receipt render`, `MISSING_FIELD:F3:role` in `web/supabase/functions/_shared/businessEmails.js`. That is a JavaScript email render, not this change. |
| `tests/security/run.sh` | ALL PASSED (58 checks plus the ALL PASSED line) |
| `python3 tests/datetime/gen_test.py` | 17 tests OK (first job; not rerun, the generator did not change) |

All suites above except the generator were rerun after the texting sender change, with the same counts.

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

- **Texting sender third:**
  - Alone on production, and on live switches alone, it is refused (`VERSION_MISMATCH` naming the file to apply first) and nothing changes.
  - On contact window it applies; a second run changes nothing; the two claims stay as contact window made them; contact window's `zella_prepare_sms` is archived with its md5.
  - Contact window and live switches run again on top are refused; both of their rollbacks are refused while it sits on top; nothing changes.
  - Its rollback restores contact window's version exactly (every function, owner and grant; the logger as before), twice; a hand-changed function or a changed archive stops it.
  - All three rollbacks, newest first, restore production's functions and schema exactly.
  - With all three applied: STOP and do not contact skip (`no_consent`), message only sends nothing even with an own registered number, a marketing text at night waits with its `retry_at`, the texting switch off prepares `live: false` and the worker records `dry_run`, each business texts from its own number and never the shared one, a business with no number is refused (`no_own_number`), one business's registration withdrawn stops only its texts, and the dispatch boundary blocks a live text from the shared number.

**Not run:** `tests/platform_approvers`, the AI and phone suites and the locations suites. `sql/zella_live_switches.sql` is unchanged and none of them applies contact window.

## Production impact

None until the owner applies these files, each with its own approval (`NN-4`, `DEC-1`). Nothing here was applied anywhere but the isolated test server. No switch changes when either file runs.

## Rollback

Newest first:
1. The texting files above the sender (inbound, range guard), newest first.
2. `sql/rollback/zella_texting_sender_rollback.sql` puts contact window's `zella_prepare_sms` and production's `zella_log_outbound_sms` back, md5 checked.
3. `sql/rollback/zella_contact_window_rollback.sql` puts live switches' version of the three functions back, md5 checked.
4. `sql/rollback/zella_live_switches_rollback.sql` puts production's version back.

Each refuses out of order or on drift and changes nothing. To undo this PR before anything is applied, revert its three commits.

## Other unapplied files that change these functions (listed, not changed)

Besides live switches, contact window and the texting sender, these files in `sql/` are not in `sql/MANIFEST` and change one of the three functions. All are older, unguarded files from before the schema baseline; their bodies are older than production's (for example `zella_sms_sender.sql`'s `zella_prepare_sms` has no plan gate). Running any of them would put an older version back over production or over this chain. None is in a deploy plan; `docs/SCHEMA_STATUS.md` already says not to re-run `zella_run_all.sql`.
- `zella_prepare_sms`: `sql/zella_sms_sender.sql` (full replace), `sql/zella_sms_no_marketing.sql` (patches the live body, no md5 guard)
- `zella_claim_callbacks`: `sql/zella_run_all.sql`, `sql/zella_workflows.sql` (full replace), `sql/zella_voice_assistant.sql` (patch through `zella_patch_function`)
- `zella_claim_followup_calls`: `sql/zella_outbound_calls.sql` (full replace)

## Rules

`COM-1`, `COM-3`, `COM-11`, `ARC-8`, `NN-3`, `NN-8`, `AUT-4`, `TEN-3`, `DB-1` to `DB-7`, `DB-14`, `QA-1` to `QA-5`, `NN-4`, `ARC-11`

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
