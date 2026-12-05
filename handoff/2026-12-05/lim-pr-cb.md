## What

At most 2 call attempts per sequence, for every business, now (owner decision PL2, 5 Dec 2026, D-103; `COM-4`).
Fixes `docs/admin/PLAN_LIMITS_AUDIT.md` (PR #280) section 4 row 2: a missed-call callback was tried 3 times by
default, and businesses could choose 3 tries.

Database, `sql/zella_call_attempts_cap.sql`:
- `zella_call_attempts_ceiling()` returns 2. It is the one place for this number (`ARC-7`).
- `zella_clean_automation_config`: missed-call and new-lead callbacks save `max_attempts` as at most 2. A 3 from an
  industry default or an older app is saved as 2. A 4 is still refused (`BAD_FIELD`). Quote follow-ups send texts or
  emails, not calls, so they keep 1 to 3. This is an exact text replacement, md5 guarded (`DB-3`) and archived.
- `callbacks.max_attempts` now defaults to 2. The trigger `zella_callback_attempts_cap` keeps every insert, and every
  update of the column, at 2 or less, whichever function writes it. So `zella_create_callback` (production's version
  or the pending contact window version) is covered without editing it.
- Data (the owner's "cap at 2 now, for every business"): saved call automations and open callbacks above 2 are set
  to 2. Each old value is kept in `zella_call_attempts_cap_backup` (row security on, no grants) for an exact
  rollback, and there is one audit row per business (`automation.call_attempts_capped`, `DB-13`). Closed callbacks
  keep their history.
- The industries' starting choice for these two automations above 2 is set to 2 too. This is in
  `industry_configurations.automation_defaults` (12 values seeded as 3 by `zella_industry_data.sql`) and in
  `industry_automation_defaults`, kept in `zella_call_attempts_cap_industry_backup` (platform configuration) for the
  rollback. `web/tests/industryDefaultsSeed.test.mjs` (CFG-05) requires the browser's presets to equal that seed.

App: the automations screen and the setup wizard offer "1 try" or "2 tries" for calls. Industry presets of 3 are now
2. `owner-provision-business` keeps 1 or 2, and saves anything else as 2.

## Choices I made (please check)

- **Lowered saved values instead of leaving them.** **Approved by the owner (5 Dec 2026, `DB-5`):** on apply, saved
  callback settings, open callbacks and industry defaults above 2 are set to 2. Old values are backed up for an exact
  rollback, and there is one audit row per business. This is recorded in D-103 and in DEPLOY_ORDER. Applying the file
  itself still needs its own approval (`NN-4`).
- **3 is saved as 2, not refused.** An older app may still send 3, and refusing it would break those saves. The
  industries' seeded 3s are lowered in the same file (above).
- **I changed one existing test.** `web/tests/industryDefaultsSeed.test.mjs` compared the presets with the applied
  seed file. It now compares them with the seed as it stands after this migration (call tries capped at 2). A new
  case checks that nothing else changes, and that the seed really held 3s. It is not weakened: every other value is
  still compared exactly.
- **Not covered:** an open callback that already had 2 attempts and is waiting for a third. Its claim doesn't read
  `max_attempts`. A read only count is in DEPLOY_ORDER. It is expected to be 0, because AI callback calls aren't on.

## Tests (isolated Postgres only)

- `tests/call_attempts_cap/run.sh`: 11 PASS, exit 0 (re-run after the industry step). I watched it fail first ("missed call: 3 is saved as 2"). It
  covers: callbacks stop after 2 unanswered attempts and go to a person; the data step and its exact restore; second
  apply changes nothing; rollback twice restores the function, grants and production fingerprint; drift refused
  (`VERSION_MISMATCH`, `ROLLBACK_DRIFT`); `ISOLATION_REQUIRED`; the `zella_schema_change` lock; re-apply after
  rollback.
- Web: `npm ci && npm run lint && npm run build` pass. Unit tests (`web/tests/*.test.mjs` and `web/src/**/*.test.mjs`):
  1,204 passing on main, 1,207 here, 0 failing. That is 2 new in `automationOptions.test.mjs` (watched failing first)
  and 1 new in `industryDefaultsSeed.test.mjs`.
- Edge: `check.sh` 22 ok. `deno test -A` in owner-provision-business: 331 passed, 0 failed (1 new,
  `call_attempts_test.ts`, watched failing first). I added `export` to `AUTOMATIONS` so the test can read it.
- Security suite (renamed database copies): 59 PASS, ALL PASSED.
- Screenshots (the setup automations step, HVAC defaults, no sideways scroll):
  `limits-shots/callbacks-at-most-2-phone-360.png` and `-desktop-1280.png` (in the agent's scratchpad).
- Not run: a two-session lock race (the race proof is in `tests/callback_scheduling_edit/run.sh`), and the full deno
  suite of other functions.

## Production impact and rollback

Built, not applied. Deploy the edge function and web first, then apply with the owner's approval (`NN-4`).
Rollback: `sql/rollback/zella_call_attempts_cap_rollback.sql`.

Docs: SCHEMA_STATUS, DEPLOY_ORDER, MEMORY, ARCHITECTURE §9.3, D-103 and §23.1f.

Rules: `COM-4`, `ARC-7`, `AUT-4`, `DB-2` to `DB-5`, `DB-13`, `UX-1`, `BIZ-10`, `QA-3`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
