# 20 Dec 2026: group E (exports, "Continue my plan" link) applied, and its two edge functions released (owner approved)

**Live now.** `zella_export_no_model` (migration log 20261220091500) and `zella_continue_plan_link` (20261220091658),
through the Supabase connection, each after a read-only check that the text sent hashed exactly as the file from
`begin;`. Production had no business export at all (none running, paused or downloadable), as the export file requires.
Checked read only after each: `zella_export_rows` `c35c7bc3`, `zella_export_platform_only('call_insights')` = `{model}`,
`zella_continue_plan_link` `d9bd68a9` (`service_role` only). Production and an isolated build of the same queue then had
the same text for all 1,855 public functions (aggregate `41e9682f...`) and the same fingerprint (7,229 items, lines
`0aed311f...`). No business row written (archive rows only: 1). Switches unchanged.

**Edge functions.** Then the owner deployed `business-export` (v8) and `continue-plan` (v16) from `main` `ed743c968`
with the Supabase CLI (`--use-api`). Read only after: all 4 and all 7 deployed files equal the files of that commit,
`verify_jwt` false as before. The first attempt did not deploy (both stayed at v7 and v15); the second did.

**Before (rollback).** `business-export` v7 was commit `4b01eb157` (9 Dec 2026), all files equal. `continue-plan` v15
matched no single commit: its `index.ts` was `8e181231c` (24 Nov) and its `_shared/body.ts` was `4d7972099` (12 Dec); the
exact v15 files were kept outside the repository. To roll back `continue-plan`, deploy the previous function before
`sql/rollback/zella_continue_plan_link_rollback.sql`.

**Tests.** `export_no_model` and `continue_plan_link` ALL PASSED; deno `business-export` 11/0 and `continue-plan` 9/0
at `ed743c968`; `tests/lib/live_check.sh` PASS, 256 of 256 groups, 7,229 items (all on the isolated local test
database). Emails are off, so nobody receives the "Continue my plan" link yet.
