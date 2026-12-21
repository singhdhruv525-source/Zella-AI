# 20 Dec 2026: owner-provision-business v32 released from main d41813c10 (owner approved)

The owner deployed `owner-provision-business` (v32) with the Supabase CLI (`--use-api`) from `main` `d41813c10`; it brings
#817 (the admin page's exact record counts, `platform.ts`). Read only after: all 42 deployed files equal that commit.
Before (rollback): v31, commit `56e07964e`. Deno tests at `d41813c10`: 495 passed, 0 failed (`--no-check`, for
`_shared/body.ts`'s `setTimeout` type); every RPC it calls exists on production.
