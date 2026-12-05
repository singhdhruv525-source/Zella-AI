Owner decision D-93 (4 Dec 2026). Built on #272 (`claude/email-link-paths`), so this draft targets that branch and shows only this change. Once #272 merges, change the base to `main`. Plan: #273.

## Purpose

The M14 email's "End it now" button opened Audit history, which couldn't end anything. Now owners **and admins** of the business see Zella Voice support access there and end it (SUP-2, D-93). Impersonation is not built (D-93), so the button works for support access grants only.

## What changed

- `sql/zella_support_access_admin_end.sql` (new, built, not applied): replaces `zella_support_access_close` only.
  - Allowed: an active owner or admin of the business that **owns the grant**, never one the caller names (TEN-3, TEN-9). The support admin who opened it still can.
  - Unchanged: two step sign in once it is set up (SEC-17); ending twice, or an expired grant, changes nothing.
  - The audit row names the role: `owner`, `admin` or `support` (DB-13).
  - Conventions: read committed check, `zella_schema_change` lock, md5 guard (`1f112ec5` from `zella_support_access.sql`, or this file's `ed4631f4`).
- `sql/rollback/zella_support_access_admin_end_rollback.sql`: exact. It puts back the previous function text and refuses one it didn't make (ROLLBACK_DRIFT).
- Web:
  - `web/src/settings/SupportAccessPanel.jsx`: a Support access card at the top of Settings > Security and privacy > Audit history (the page is already owners and admins only).
    - Open grants first, each with ticket, what support can see, reason, opened, ends by itself, pages viewed and a state word.
    - "End it now" opens a confirm that says what it does.
    - Earlier grants sit in a closed "Earlier support access" list.
  - `web/src/supportAccess.js`: the words and order only. The page says "Support access ended." only when the server answers `changed: true`. "Had already ended. Nothing changed." when it was already over. Each refusal says nothing changed. A network failure says we don't know.
  - A failed load is never "no access"; an unapplied database says so.
- Docs: SCHEMA_STATUS row, ARCHITECTURE (prose and file row), BUSINESS_EMAILS (M14), DEPLOY_ORDER section.

## Phone design (D-82)

UXKIN references studied as patterns only, nothing copied:
- TikTok "Turning off 2-step verification" (j_ghspZDcPJ_4S): a grouped list with each state as a word, then a confirm that says the consequence, Cancel beside the action, and a past tense result.
- Tinder "Signing in using device verification" (j_qAU-tqYHroTF).

On a phone each open grant is its own block, and End it now is full width and 44 px tall.

## Tests (TDD: each was run red first)

- `tests/support_access_end/run.sh` (isolated Postgres): **22 passed, 0 failed**.
  - Before the file, an admin is refused (the gap).
  - Repeatable read refused. Apply, apply again, exact rollback, rollback again, re-apply.
  - Manager, staff, viewer, and another business's owner and admin are refused, and nothing changes.
  - Admin and owner end it; ending again doesn't change it; business B's admin ends only B's grant.
  - Audit once with the role; reason and person kept; support can't read after; the list shows it closed.
  - An expired grant isn't rewritten; two step sign in is enforced; the opener still can; unknown is NOT_FOUND.
  - A different close function: VERSION_MISMATCH and the rollback's ROLLBACK_DRIFT, each changing nothing.
- `web/src/supportAccess.test.mjs`: **6 passed**.
- All web unit tests from `web/` (`node --test tests/*.test.mjs src/*.test.mjs`): passed, 0 failed (1186 dots).
- `npm run lint` and `npm run build`: pass.
- `tests/browser/support-access-end.cjs` (real browser, local stand in, isolated database, 360 and 1280, deviceScaleFactor 2): **12 passed**.
  - An admin ends a grant; exactly one ends in the database, audited as admin.
  - No page errors.
  - A manager can't open the page.

Screenshots (scratchpad, not committed): `/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/ea-shots/support-access-end` (360 and 1280: open, confirm, ended, manager).

Not run: `tests/security/run.sh` and `tests/waiting_emails/run.sh`; this branch doesn't change files they apply. Edge functions and n8n aren't touched.

## Production impact

None until the owner approves (NN-4). Order: `zella_email_must.sql`, `zella_support_access.sql`, this file, then the web app. Until the database is applied, the card says it needs a database update.

## Rollback

The web app first, then `sql/rollback/zella_support_access_admin_end_rollback.sql`. Grants and audit rows are kept.

## Seen while testing (not changed)

In the local stand in, the business app shows "Couldn't check whether any callers are waiting for a person." That banner comes from elsewhere and isn't part of this change.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
