## Purpose

CodeRabbit Deep Scan finding, **high** (CWE-200): "Industry saves silently remove private-field protection". Replaces CodeRabbit PRs #225 and #250. Both are combined here, and the concurrency guard is included because the race is real.

**Confirmed real on current main.** The admin's Industries > Industry records editor (`forSave` in `web/src/IndustryRecords.jsx`) and `industry_records_save` (`cleanTypes` in `owner-provision-business/platform.ts`) both rebuilt every field without `sensitive`. One save, or copying the general set for an industry, turned the preset's private fields into ordinary ones. Every business set up from that preset afterwards, and any new type or field reaching an existing business, kept those values (access codes, member IDs) in `crm_records.data`, which staff and viewers read and staff edit. Businesses' existing fields kept their flags (privacy only goes up in `zella_apply_crm_preset`). Nothing in the database stopped it. On an isolated copy of production's schema, an update dropping the flag was saved.

## What changed

- `sql/zella_preset_field_privacy.sql` (new, built, not applied). A trigger on `industry_crm_presets` (before insert or update of `config`) refuses with `PRIVATE_FIELD_STAYS_PRIVATE` a config that keeps a private field without `"sensitive": true` as a boolean. The error detail is `<type>.<field>` and never a value.
  - The reference is the row's current config on update and the general set (`other`) on insert.
  - Removing a field or a type is allowed. Stored rows are not changed.
  - The update's row lock makes the reference the latest committed config, so two saves at once can't drop a flag (tested with two sessions).
  - Version guarded. It checks for read committed and takes the `zella_schema_change` lock first.
- `industry_records_save`:
  - Every stored private field stays private, matched by record type key and field key, whatever the editor sent.
  - A `true` flag is carried. A flag that isn't a boolean is refused (400).
  - An update is written only over the copy this save read (`.eq("updated_at", ...)`, with a strictly newer time). If someone saved in between, the result is a 409 and nothing is written.
  - Copying the general set is refused (409) when the industry got its own set meanwhile.
  - The database refusal is translated to plain words (409).
- Editor: `forSave` sends `sensitive: true` back.

**#225 vs #250:** #225 had the database trigger and refused an explicit `false`. #250 had only edge and web changes (preserve flags, 409 on a concurrent save or copy) and no database rule. This PR keeps #225's database rule (`ARC-2`, `NN-6`) and #250's preservation and concurrency guard.

## Tests

- `tests/preset_field_privacy/run.sh`: **10 of 10 passed**.
  - The test fails without the migration, then the file applies twice and the behavior test passes. 4 ways to make a field ordinary are refused. Keeping, adding and removing fields, other types and other columns all save.
  - Two saves at once: the stale save waits, then is refused, and the flag stays.
  - The trigger function is not callable by signed-in users or visitors.
  - Rollback twice restores production's structure exactly (fingerprint), and both files refuse drift.
  - The migration applies again after rollback. The schema lock wait and `ISOLATION_REQUIRED` are checked too.
- `owner-provision-business` Deno tests: **331 passed, 0 failed** (1 new test, which failed before the fix). Edge type check (`check.sh`): 22 of 22 ok.
- Web: lint passed, build passed, 13 of 13 `web/src/*.test.mjs` passed, and `web/tests` passed 1085 of 1085 (1 new, which failed before the fix).
- `tests/security/run.sh` with this migration added: 57 PASS lines. In both full runs, the only failures were `tuple concurrently updated` from `zella_mfa_enforcement.sql`'s `alter role authenticator set ...`. That setting is shared by every database on the server, and 7 or 8 other agents' security suites were running at the same time. The failures landed on different tests in each run (`mfa`, then `platform_alerts`). The `mfa` test passed alone and in the second run. Main's suite passed in full (58 PASS lines) between the two runs. The preset upgrade test (`presets_v2`) passed with the trigger in place.

## Production impact

Built, not applied. Needs the owner's approval (`NN-4`) for each of three parts: the migration, then `owner-provision-business`, then the web app. Between the migration and the edge deploy, a save from the current editor on a preset with private fields is refused and nothing is saved. A read-only pre-apply query is in DEPLOY_ORDER.

## Rollback

`sql/rollback/zella_preset_field_privacy_rollback.sql` drops the trigger and its function. It refuses if either changed, and no rows change. The edge and web changes can stay.

## For the owner

A preset saved through the editor before this fix may already have lost its flags. Run DEPLOY_ORDER step 1 (read only) and compare with `sql/zella_presets_v2.sql`. Restoring a lost flag is a separate data change for you to approve.

Rules: `PRV-2`, `PRV-3`, `TEN-9`, `ARC-2`, `NN-6`, `SEC-13`, `DB-1` to `DB-4`, `DB-12`, `QA-3`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
