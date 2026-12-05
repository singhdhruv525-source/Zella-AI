**PR 1 of 4** for the approved plan in #265 (owner decisions D-87 and D-90, 4 Dec 2026): the database part only. Built, not applied. No Google call, no secret, `reviews_live` stays off (`NN-3`, `NN-4`).

**What changes** (`sql/zella_google_profile_sign_in.sql`)
- A Google profile is linked only by the business's **owner** signing in to Google (D-90.1). The location comes from Google's list for that sign-in, never typed (`TEN-4`, `TEN-11`).
- `oauth_states` takes provider `google_profile`; the existing once, unexpired, same person and business rule applies.
- New `google_profile_connections` (one per business; the refresh token only in Vault, `SEC-1`, `SEC-2`) and `google_profile_candidates` (30 minutes). Both are server only, with row security and `zella_mfa_required`.
- A profile can be linked only if Google verified it and the person is its owner or manager there (D-90.5).
- One business per location: a unique index over verified links. A second business gets `LOCATION_LINKED_ELSEWHERE`, audited and alerted to the team (`TEN-5`, `TEN-10`). The team can unlink through an audited admin function with a reason (`TEN-6`).
- The worker fetches, posts and gets a token only for a verified, connected link and only for the claim it holds. A reply posts only to the location its review came from (`TEN-13`).
- Approved replies wait while Google is disconnected and post if the same profile is linked again. A different profile marks them "other_profile" at once. After **7 days** (`google_reply_wait_days`, owner decision) a daily job marks them "google_disconnected". The approved words stay (D-90.3, `AUT-4`).
- Old typed-in links stay, unverified and inert, with one audit row and one owner alert each. Nothing is deleted. `zella_review_source_save` answers `USE_GOOGLE_SIGN_IN`, and signed-in people lose it.

**Conventions:** read committed check, `zella_schema_change` lock, md5 guards on all ten changed functions (archived first), safe to run twice. The rollback (`sql/rollback/zella_google_profile_sign_in_rollback.sql`) refuses while `reviews_live` is on and restores each function byte for byte. It removes new structures only when nobody connected; otherwise it keeps the data.

**Tests:** `tests/google_profile/run.sh`: **157 passed, 0 failed**, on isolated copies built by `tests/lib/build_live.sh`, whose fingerprint matched `sql/live/production.fingerprint` (256 of 256 groups). The suite covers cross-business, wrong role, replayed or expired state, a location linked elsewhere, a revoked token, the 7 day wait, a different profile, grants, the daily job, and the rollback (twice). An unused apply and rollback gives production's fingerprint back exactly. Mutation checks: allowing admins gave 13 failures, removing the linked-elsewhere check gave 1, handing out the token without a claim gave 1 (after a test was added for it).

**Not run:** `tests/security/run.sh` and `tests/lib/live_check.sh`. Both use fixed shared database names that other branches use on the same test server, and neither includes this file. The mailbox version of `zella_oauth_state_issue` was tested by reproducing that file's exact edit (md5 `3c293bb1…`), because its prerequisites don't apply on production's copy.

**Production impact:** none until the owner applies it. Before applying, run the read-only `tests/google_profile/pre_apply_check.sql` and confirm the md5s (`docs/admin/DEPLOY_ORDER.md`). Until PR 4 ships, the old two-number form on the Reviews page answers with an error and saves nothing.

**Docs:** ARCHITECTURE (D-87, D-90, §10.13, §39 with the same text as #265, decision log), SCHEMA_STATUS, DEPLOY_ORDER, MEMORY. BACKEND_SCHEMA stays until applied.

**Rollback:** `sql/rollback/zella_google_profile_sign_in_rollback.sql` via `sql/rollback/run.sh`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
