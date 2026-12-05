## What

One label for two step sign in (`BRD-4`), in the form `BRD-6` and the `docs/DESIGN_SYSTEM.md` word table already set: **"two step sign in"** and **"two step code"**. `BRD-6` allows hyphens only in add-on, add-ons, one-time, 6-digit, 5-day and sign-in, and the word table lists "two step sign in".

Main already says "two step sign in" in 34 places in `web/src`. This changes the 12 lines that didn't:

- docs: `ADMIN_AUDIT.md`, `ARCHITECTURE.md` (REQ-BIL-01, REQ-BIL-29, Changing plan, `zella_pre_request`), `PRODUCT.md`, `ZELLA_END_TO_END_AUDIT.md`;
- tests: `tests/security/mfa_test.sql` (a PASS notice), two test names in `web/supabase/functions/staff-invite/logic_test.ts`;
- comments: `web/src/mfa.js`, `web/supabase/functions/staff-invite/logic.ts`.

No behavior change.

## Left as they are

- Applied SQL migrations (`DB-7`): 4 lines say "two-step sign-in"; changing them needs a new migration.
- `tests/browser/out/page-sweep-admin.json`: recorded output of an earlier browser run, not source.

## Checks

- `deno test` in `web/supabase/functions/staff-invite`: 15 passed, 0 failed.
- Not run: `tests/security/mfa_test.sql` (needs the isolated Postgres; only a notice string changed), web lint and build (only a comment changed in `web/src`).

Rollback: revert the commit.

Rules: `BRD-4`, `BRD-6`, `DB-7`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
