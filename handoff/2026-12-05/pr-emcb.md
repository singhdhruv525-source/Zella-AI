## What and why

**Owner decision (5 Dec 2026, D-108):** when an emergency call's transfer fails and the provider reports `failed` later, the call's one open callback (D-95) keeps the "EMERGENCY - " wording and urgent priority.

Before, on #278's branch (reproduced on an isolated copy): `zella_calls_to_callbacks` cancelled the system `EMERGENCY - ...` `needs_human` callback (outcome `replaced_by_transfer_failed`) and queued a generic urgent `transfer_failed` ("The caller asked for a person but the transfer did not connect."). In the other order (the failure first, then the emergency on the same call), #278's merge kept the generic words and put the emergency's words in the note.

## Change (one place: the shared writer's merge, `ARC-7`)

`sql/zella_emergency_callback_late_failure.sql` (**built, not applied**; after #235's `zella_tool_policy_shared.sql` and this base's `zella_one_callback_per_transfer.sql`):
1. `zella_calls_to_callbacks`: a failed transfer no longer cancels the call's system `needs_human` callback. It is still closed when the transfer connected. The urgent `transfer_failed` then lands on that open callback through `zella_create_callback`'s merge, as `no_one_available` already did.
2. `zella_create_callback`'s merge: when the new words are an emergency's (`EMERGENCY - `) and the kept callback's are not, the emergency's words become the summary and the earlier words go to the note ("Also: ..."). Priority stays the higher one, so it is urgent. Nothing else in the merge changes.

**Side effect for the owner to know:** a call that is **not** an emergency, whose transfer failure is reported late, now keeps its "needs a person" callback. It becomes urgent, with the transfer's words in the note. Before, that callback was cancelled and a new one was created. This is the same one urgent callback D-95 gives on every other path.

Conventions: read committed only, the `zella_schema_change` lock, md5 guards on both functions, and both versions archived in `zella_function_archive`. The guards accept production's trigger `d806852d...` and #278's writer `ec3f0e99...`, or `2b572c08...` on contact window's version. No row is deleted or rewritten. Callbacks cancelled before this file stay as they are. Rollback: `sql/rollback/zella_emergency_callback_late_failure_rollback.sql` restores both functions exactly and refuses drift. It must run before #278's rollback, which refuses while this file is applied.

## Tests (TDD: the new test was seen failing first)
- `tests/emergency_callback_late_failure/test.sql`, 12 cases. Without the file: **7 pass, 5 fail** (emergency then a late `failed`; the failure first then the emergency; the writer in that order; the non-emergency late failure; another business's emergency then a late failure). With it: **12 pass, 0 fail**. The cases cover: both orders, an emergency then `no_one_available`, the writer called directly (transfer_failed, emergency, transfer_failed, with the note added once), a non-emergency late failure, a connected transfer still closing the callback, the same caller's other call keeping its own callback, another business getting its own callback, and a writer naming another business's call changing nothing (`TEN-7`).
- `tests/emergency_callback_late_failure/run.sh` (its own isolated database, dropped at the end): exit 0. It checks: the test fails without the file; refusal outside read committed with nothing changed; apply twice; 12/12; #278's test 16/16 and #235's `tool_policy_shared` test pass with this file; #278's rollback refuses while this file is applied; rollback twice restores the fingerprint exactly with no archive rows left; apply again; the file and the rollback refuse a changed function; and contact window's version is patched and rolled back exactly.
- #278's `tests/one_callback_per_transfer/run.sh`: exit 0 (16 passed, 0 failed, plus its harness checks).
- `tests/tool_policy_shared/run.sh`: exit 0 (6 PASS, 0 FAIL).
- `tests/security/run.sh` (with its own `zemcb_sec_` prefix, each database dropped after its test): ALL PASSED, 58 PASS lines. The first attempt died when the shared disk filled up (not caused by these tests). Postgres recovered and the rerun passed.

## Not done or not run
- Not applied to production (`NN-4`). No web or n8n changes, so no web lint or build is needed.
- The cases are not run on contact window's version: they need the rest of `zella_contact_window.sql`, which is not applied. #278's harness has the same limit.
- The trigger's outcome and note text for the `failed` case (`replaced_by_transfer_failed`) is now unreachable. It is left in place to keep the change small.

Rules: `AI-20`, `ARC-7`, `DB-1` to `DB-4`, `DB-8`, `TEN-7`, `QA-3`, D-95, D-108.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
