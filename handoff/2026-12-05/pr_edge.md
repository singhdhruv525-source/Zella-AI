## What changed

`business-email/oauth.ts` (the Gmail and Outlook mailbox sign in) had its own copy of the four signing helpers from `calendar-connect/logic.ts`: base64url encode and decode, HMAC SHA-256 and the constant time compare. It already imports `accountEmail`, `newNonce`, `nonceHash` and `problem` from that file. Now `calendar-connect/logic.ts` exports the four helpers and `oauth.ts` imports them too, so both sign ins sign and check their state with one implementation (ARC-7). The state format, the provider names and the checks are unchanged.

Addresses #299

## Tests

- Test first: three new tests in `calendar-connect/logic_test.ts`. Every byte value round-trips through base64url with no `+`, `/` or `=`. The HMAC matches the RFC 4231 test vector. `same` compares whole strings only. Before the change they did not compile (TS2459: the helpers were not exported). After the change they pass.
- `deno test` in `calendar-connect`: 36 passed before, **39 passed, 0 failed** after.
- `deno test` in `business-email`: **60 passed, 0 failed**, before and after. This includes `oauth_test.ts`: the mailbox state round trip, tampering, expiry, and a calendar state that never finishes a mailbox sign in.
- `web/supabase/functions/check.sh`: all 22 functions ok.

## Production impact and rollback

No behavior change. The source of `calendar-connect` and `business-email` changes, so the deployed copies will differ from `main` until they are redeployed (REL-7). The owner decides whether and when to redeploy, one function at a time; nothing is deployed by this PR. To roll back, revert this commit.

Rules: ARC-7, BE-2, QA-2, QA-3, REL-7.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
