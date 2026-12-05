**PR 3 of 4**, stacked on #268 (base `claude/google-profile-sign-in-edge`). The n8n Review Replies worker now uses each business's own Google sign-in, and the owners' alert after 5 failed posts says "Zella Voice" in full. Plan in #265 (D-87, D-90). Nothing live: live n8n is untouched, the workflow is unpublished, and `reviews_live` stays off.

**Worker** (`n8n/src` only, then `node n8n/src/build.mjs`; `n8n/workflows/*.json` not hand-edited; the rebuild changed only `zella-review-replies.json`, `AUT-6`, `AUT-8`)
- For the fetch or post it holds, the worker asks `zella_google_profile_credentials` for **that business's** refresh token (`TEN-13`). It exchanges the token with Zella Voice's own Google client (Custom Auth credential "Zella Google profile client") and sends the access token only in the Google box's header. The Google boxes carry no credential. The shared Google login is gone.
- A refused sign-in (`invalid_grant` or 401) calls `zella_google_profile_refused`, which stops claims and asks the owner to reconnect. A claimed reply is released (`zella_review_post_result` with no status), so it is retried later rather than stuck in "posting". Other failures count as a failed attempt (`AUT-4`, `AUT-5`).
- The workflow keeps no execution data, because a token passes through (`AUT-10`).

**Also in #267 (merged forward here):** `zella_review_claim_posts` now returns `business_id`, so the worker can ask for the right token. Its md5 changed to `59b390ec…`; DB suite 157 passed.

**Brand fix** (`sql/zella_review_post_result_brand.sql`): a guarded change of `zella_review_post_result` from production's `1d925f2b…` to `03f2987b…`, text only: "Zella Voice tried 5 times to post your approved reply on Google." (`NN-12`, `BRD-1`). Read committed, schema change lock, archived first, exact rollback. Independent of the other files.

**Tests**
- `node n8n/test.mjs`: **482 passed, 0 failed** (was 479; 3 new tests, 2 strengthened).
- `tests/review_post_result_brand/run.sh`: **14 passed, 0 failed**, on an isolated copy matching production's fingerprint.
- Not run: the workflow against a real n8n or Google.

**Owner-only live steps** (`docs/admin/DEPLOY_ORDER.md` steps 6 and 7, `n8n/GO-LIVE.md`):
1. Update the live workflow with only these changes (`AUT-7`).
2. Select "Zella Google profile client" on the two token boxes.
3. Remove the old shared Google OAuth2 credential.
4. Apply the brand migration.

**Rollback:** revert this PR's source and rebuild. For the brand fix, `sql/rollback/zella_review_post_result_brand_rollback.sql`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
