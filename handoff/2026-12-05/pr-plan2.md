## Purpose

A plan for the three actions that business emails already promise. **The owner approved it (D-93, 4 Dec 2026).**

- **M14 "End it now":** end Zella Voice support access (SUP-2). Built in #274.
- **M8 "Stop the move":** stop a move of the business's own number (AA14, D-89). Built in #275.
- **M10 "Fix the registration":** see what the carriers said and "Send it again" (COM-10). Built in #276.

`docs/plans/2026-12-04-email-actions.md` covers each action: what exists, the design, tests, live steps for the owner, dependencies and the owner's decisions.

## Owner decisions (D-93)

1. Owners and admins of the business may use all three buttons.
2. A number move can be stopped any time until Zella Voice completes it. Trying again later needs the business's new consent.
3. "Fix the registration" means the business sees what the carriers said and taps "Send it again". The Zella Voice team resubmits by hand; there is no provider integration.
4. Impersonation is not built now. M14's button works for support access grants only.

## Also in this PR

- `docs/ARCHITECTURE.md`:
  - §27 gets three rows, one per action (owner and admin allowed; manager, staff and viewer not).
  - The decision log gets D-93.
- **Checked on an isolated database (5 Dec 2026):** main's `sql/zella_email_texting_registration.sql` stops with VERSION_MISMATCH after main's `sql/zella_texting_registration.sql` (md5 `cced591a` instead of the expected `b82b84cf`). It is recorded in the plan and not fixed here.

## Tests

None: docs only. No production, live switch or real message was touched.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
