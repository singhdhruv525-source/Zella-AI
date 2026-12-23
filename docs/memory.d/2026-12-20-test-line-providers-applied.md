# 20 Dec 2026: the test line (#825) and the Providers page (#862) applied, owner-provision-business v33 released (owner approved)

**Database**, through the Supabase connection, each after a read-only check that the text sent hashed exactly as the
file from `begin;`, and checked read only before and after against an isolated build of the same queue:
`zella_test_line` (migration log 20261220190210; two settings, ids only, empty until the owner links the line),
`zella_provider_checks_more` (20261220190920; both provider check functions archived and changed as the deploy steps
say, `provider_bills` added) and `zella_provider_budgets` (20261220191552; `provider_budgets` and five functions).
Production and that build then had the same text for all 1,972 public functions (aggregate `fa038538...`) and the same
fingerprint (7,650 items, lines `c3629974...`). `provider_checks_live` is not set, so no check runs; switches unchanged.

**Edge function.** The owner deployed `owner-provision-business` (v33) from `main` `1f06ea7e0`. Read only after: all 45
deployed files equal that commit. Before (rollback): v32, commit `d41813c10`. Deno 528 passed, 0 failed (`--no-check`;
the test file's type error is fixed in #895); every RPC it calls exists. The n8n provider check needs `N8N_API_KEY` and
`N8N_API_URL` as edge secrets when the owner uses it.

**Not done, on purpose.** The rebuilt n8n `Zella Voice - Connection Tests` workflow is not imported (the workflow is off;
it goes with the owner's decision to turn provider checks on, with the Anthropic credential on its new box).

**Tests** (isolated local test database): `test_line` ALL PASSED, `provider_checks_more` 34/0, `provider_budgets` 31/0
(with its fixture picking a launched industry, as fixed in #895); `tests/lib/live_check.sh` PASS, 256 of 256 groups,
7,650 items.
