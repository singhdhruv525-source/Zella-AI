## Purpose

This redesigns the admin Overview so the owner sees **what needs them now** first (`UX-8`), in the Zella Voice theme. It is screen 1 of the admin dashboard work (`docs/admin/CONTROL_MAP.md`). The changes come from a Dashboard Design review of the rendered page.

**Stacked on #160:** its test uses `tests/lib/build_live.sh`. Merge #160 first, or this PR's diff also shows #160's files.

## What changed

**Database (built, not applied):** `sql/zella_admin_attention.sql` adds one new read-only function, `zella_admin_attention()`.
- It counts what is waiting for a person, most urgent first: urgent alerts, open incidents, refunds, held payment commands, documents to review, number orders, deletion requests, exports, retention runs, dead letters, spam incidents, held emails, and texts or emails that failed in the last 24 hours.
- Each kind is counted only for admins who hold that page's permission (`SEC-9`). The database decides what counts (`NN-6`).
- Rollback: `sql/rollback/zella_admin_attention_rollback.sql`. It refuses on drift.

**Overview** (`web/src/OwnerOverview.jsx`, `web/src/admin/needsYou.js`, `OwnerPages.css`, tokens only):
- **Needs you** comes first. Its total is in the heading, alerts and incidents get an "Urgent" label in words (`UX-14`), and each row shows a right-aligned count and an Open link to the page that handles it.
- **Five key numbers** replace eight cards: live businesses, setups in progress (still opens the drafts list), calls in 30 days with the AI share, AI receptionists live, and open support tickets.
- **Blocked from going live** is the old "Needs attention" panel under its real name, so each name now has one meaning. Invitations and businesses that are canceling move into the Setup pipeline panel.
- **Recent activity** shows what admins did, using the shared audit labels. The database's system records stay in Audit logs.
- If this ships before the function is applied, the page still works and says that part of the list "needs the latest Zella Voice update".

**Edge function:** `owner-provision-business` now reads Recent activity rows only where a person acted (`.not("user_id", "is", null)`).

## Tests and results

| Check | Result |
|---|---|
| `tests/admin_attention/run.sh` (isolated copy of production from `build_live.sh`) | **15 passed, 0 failed**: apply, re-apply, rollback twice, drift refused both ways, anon cannot run it, non-admin gets NOT_ALLOWED, empty list, per-role visibility, counting rules, oldest_at |
| `web/tests/needsYou.test.mjs` | 6 passed. It also fails if the SQL kinds and the page's words drift apart, or a link points at a page that doesn't exist. |
| `npm run lint` and `npm run build` | pass |
| Unit tests (74 files, including yesterday's `adminSmallFixes`) | all pass |
| `owner-provision-business` deno tests | 222 passed, 0 failed |
| Browser checks (local stand-in, isolated database) | Rendered at 1440, 768 and 375 px with no console errors. Four Open links land on the right pages, and all five links have accessible names. On phones the fixed footer does not cover content. |

Not checked: dark mode and the Classic and Glass looks.

Screenshots (test copy): `docs/admin/screens/` on branch `claude/nice-cannon-7c0lcu`.

## Production impact

None until the owner approves each step separately:
1. Apply `sql/zella_admin_attention.sql`.
2. Deploy `owner-provision-business`.
3. Deploy the web app.

## Rollback

Revert this PR. If the function was applied, run `sql/rollback/zella_admin_attention_rollback.sql`.

## Rules

`UX-8`, `UX-1`, `UX-14`, `UX-13`, `UX-21`, `NN-6`, `SEC-9`, `DB-1`, `DB-2`, `DB-3`, `DB-4`, `QA-2`, `QA-3`, `TEN-7`, `ARC-7`, `ARC-11`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
