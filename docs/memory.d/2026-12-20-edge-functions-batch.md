# 20 Dec 2026: 12 edge functions released from main 872fc2056 (owner approved)

The owner deployed, with the Supabase CLI (`--use-api`), from `main` `872fc2056`: `calendar-connect` (v12), `record-files`
(v11), `google-lead` (v11), `platform-emails` (v11), `staff-invite` (v15), `business-email` (v3), `document-link` (v3),
`owner-onboarding` (v8), `store-connect` (v11), `voice-sample` (v3), `website-fetch` (v8) and `website-lead` (v14).
Read only after: all 69 deployed files equal the files of that commit; every one is ACTIVE.

**What changed** (the 13 Dec fixes; the live versions were mostly from `36fe5e058`, 7 Dec): the shared CORS rule
(SEC-15) in `calendar-connect`, `record-files`, `google-lead`, `platform-emails`, `website-fetch` and `website-lead`;
`record-files` also rate limits its signed-in check (SEC-12) and compares the server key in constant time;
`google-lead` answers a malformed database reply with a 503; `platform-emails` and `staff-invite` put time limits on
database calls; and every one of the 12 gives up on a request body still arriving after a few seconds
(`_shared/body.ts`).

**Before (rollback):** the exact live files of each previous version were kept outside the repository before the
deploy (most were commit `36fe5e058`).

**Checks before** (main `872fc2056`): deno tests 305 passed, 0 failed across the 12 (`--no-check`); every RPC they call
exists on production; `verify_jwt` false in `web/supabase/config.toml` for all 12, as live.

**For hosting:** with the shared CORS rule, a browser page can read these functions' answers only from an address in
`ZELLA_ALLOWED_ORIGINS` or `ZELLA_APP_URL` (localhost always). Server-to-server callers send no Origin and are not
affected. The hosted web app's addresses must be set there (owner-provision-business already works this way).

**Still behind main:** `billing-api` (only `_shared/body.ts`), held for the billing release.
