# 20 Dec 2026: `owner-provision-business` v30 released (owner approved)

**Live now.** The owner deployed `owner-provision-business` from `main` `0b8ac1ede` with the Supabase CLI
(`npx supabase functions deploy owner-provision-business --project-ref pffqxlumqhjdbzvvoszm --use-api`, from `web/`,
in the codespace). Supabase reports version 30, `verify_jwt` false (unchanged: the function checks the caller
itself). Read only after the deploy: all 41 deployed files (33 of the function, 8 of `_shared`) are byte for byte
the files of `0b8ac1ede`, and no non-test file of the function at that commit is missing.

**Before.** Version 29 was the code of commit `3ab5b64f2` (9 Dec 2026; all 35 files matched), not v18 as the edge
function table in `docs/MEMORY.md` last recorded: setting a secret raises the version number too, so read the files,
not the number. To roll back: deploy the same way from `3ab5b64f2`.

**Checks before the release.** Its deno tests 487/0 at `0b8ac1ede`; every database function it calls (151) exists on
production after group D, with matching argument names (the `p_actor` the aiphone and closures helpers add
included); it reads the same environment settings as v29 (no new secret). Known gap: saving a Spanish recording
disclosure (`zella_recording_legal_set` with `p_disclosure_es`) fails until `sql/zella_recording_per_plan.sql` is
applied; recording stays off and needs its own approval.

**On the way.** The first CLI sign-in failed: the Supabase account had its maximum of 20 personal access tokens. The
owner removed old CLI sign-in tokens and signed in again. Remove old `cli_*` tokens now and then.

**Not done.** The web app is not hosted yet; setting up hosting is a separate owner decision.
