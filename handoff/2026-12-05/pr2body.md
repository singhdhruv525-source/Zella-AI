**PR 2 of 4**, stacked on #267 (base `claude/google-profile-sign-in-db`). Adds the `google-profile` edge function: the owner signs in to Google and picks their profile. Plan in #265 (D-87, D-90). Not deployed. No Google client, no secret, `reviews_live` stays off (`NN-3`).

**What it does** (`web/supabase/functions/google-profile/`)
- `start`: checks the session first (`SEC-11`). Asks `zella_google_profile_can_connect` **with the person's own token**, so the owner-only rule and the two-step sign-in apply (D-90.1). Stores a random value's hash in `oauth_states` (`google_profile`, 5 minutes, once). Returns Google's address with PKCE S256. The verifier is derived on the server from the value and a server secret, never stored.
- `GET` (Google's redirect): verifies the state and passes the code to `/app/reviews` in the address fragment. Nothing is exchanged here.
- `finish`: only the same person can finish. Asks the database again as that person, uses the state once, then exchanges the code with the verifier and requires the Business Profile scope. The database saves the refresh token in Vault. The owner's own accounts and locations are listed with the owner's own token and saved as the choices. If Google's list fails, it says the sign-in was saved and the list was not (`UX-1`).
- `candidates` and `link`: run as the person; the database decides (`ARC-2`).
- `disconnect`: the database checks the owner and hands the token back once. It is revoked at Google and the result recorded; a failure is audited, alerted and reported as `revoked: false`.
- Google addresses are on an allow-list (sign-in, revoke, list accounts, list an account's locations). This function never reads reviews or posts replies (D-90.4).
- Size and rate limits (`SEC-12`). Short error names only; Google's text, keys and tokens never leave the function (`SEC-14`, `SEC-2`).

**Tests:** `deno test` in the function folder: **40 passed, 0 failed** (logic 11, handler 29), with Auth, the database and Google mocked. Mutation checks: letting anyone finish, skipping the start check, and dropping the scope check each fail one test. `web/supabase/functions/check.sh`: `ok google-profile`.

**Note:** Google's addresses and answer shapes (accounts.list, accounts.locations.list, `metadata.hasVoiceOfMerchant`, the account `role`) come from Google's published docs. They were not checked against Google; that happens in the owner's verification step. `deno lint` reports the same inline-import findings as the existing functions and isn't run in CI.

**Owner-only live steps** (`docs/admin/DEPLOY_ORDER.md`): the Google Cloud OAuth client and its redirect URI, API access, Google's verification, the secrets `GOOGLE_PROFILE_CLIENT_ID` and `GOOGLE_PROFILE_CLIENT_SECRET`, then deploying only `google-profile` after #267 is applied.

**Rollback:** undeploy the function (or never deploy it). Without the client it answers `provider_not_configured`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
