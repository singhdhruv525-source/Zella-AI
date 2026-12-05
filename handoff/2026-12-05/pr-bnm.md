Owner decision D-93 (4 Dec 2026). Built on #272 (`claude/email-link-paths`) for the M8 link, so this draft targets that branch and shows only this change. Once #272 merges, change the base to `main`. Plan: #273. Related: #266 (released numbers) is independent of this change.

## Purpose

M8 tells the business "Stop the move", but the Phone numbers page couldn't see or stop a move, and only Zella Voice could cancel one. Now owners **and admins** of the business whose number it is see the open move and stop it any time until Zella Voice completes it. Trying again needs the business's new consent (D-93, AA14).

## What changed

- `sql/zella_business_number_moves.sql` (new, built, not applied):
  - `number_moves.stopped_at` and `stopped_by`, with check `number_moves_stopped` (only on a cancelled move).
  - `zella_business_number_moves(p_business)`:
    - Who: owners and admins of the business the number moves **from**; two step sign in once it is set up.
    - What: open moves only, showing the number, stage, hold end, consent time and note.
    - Never the receiving business, by name or id (TEN-8). A consent note that names it is left out, using the M8 email's rule.
  - `zella_business_number_move_stop(p_move, p_reason)`:
    - The business is read from the move, never named by the caller (TEN-3). Owners and admins only (TEN-9).
    - Allowed while prepared or approved, during or after the hold.
    - Audited on both businesses; the receiving business's row names no person, business or reason.
    - Raises a platform alert `number_move_stopped`.
    - Twice: `changed: false`. Completed or closed: `NOT_STOPPABLE`.
  - `zella_number_move_prepare` (new version): refuses consent given at or before that number's last stop by its business (`CONSENT_BEFORE_STOP`).
  - `zella_number_move_note_names_receiver`: server only.
  - Conventions: read committed check, `zella_schema_change` lock, md5 guards.
- `sql/rollback/zella_business_number_moves_rollback.sql`: exact. Refused once a business has stopped a move (roll forward), and on drift.
- `owner-provision-business/aiphone.ts`: admin words for `CONSENT_BEFORE_STOP` (409).
- `_shared/catalog.json`: labels for the new audit action and alert kind. Without them the catalog drift check fails.
- Web: `web/src/settings/NumberMovesPanel.jsx` on Settings > Phone system > Phone numbers.
  - Shown only to owners and admins (§27), only while a move is open.
  - Stage as a word, then the steps: consent recorded, approval and 24 hour hold, moves when completed.
  - "Stop the move" opens a confirm that says the number stays and a new move needs consent again.
- `web/src/numberMoves.js`: the page says "Move stopped." only when the server answers `changed: true`. A failed load is never "no move".
- Docs: SCHEMA_STATUS row, ARCHITECTURE (number moves row and file row), BUSINESS_EMAILS (M8), DEPLOY_ORDER section.

## Phone design (D-82)

UXKIN references studied as patterns only, nothing copied:
- Napper "Manage a subscription" (j_ayoyDk5Uvrdj): a dated timeline of what happens, with "cancel any time before".
- TikTok "Turning off 2-step verification" (j_ghspZDcPJ_4S): a confirm that says the consequence.

On a phone the steps stack and the action is full width and 44 px tall.

## Tests (TDD: each was run red first)

- `tests/business_number_moves/run.sh` (isolated Postgres): **34 passed, 0 failed**.
  - Before the file, the owner can't stop a move (the gap).
  - Repeatable read refused. Apply, again, exact rollback, again, re-apply.
  - Listing: owner and admin see the move; manager, staff, viewer and the other business are refused; the receiving business sees nothing.
  - The list never names the receiving business; a note naming it is held back.
  - Stopping: manager, staff, viewer and the receiving business are refused, and nothing changes.
  - The admin stops a prepared move, the owner stops one during the hold, the admin stops one after the hold. Completing it is then refused.
  - A completed move: NOT_STOPPABLE. An unknown move: NOT_FOUND.
  - Audit on both businesses without leaks; the alert is raised.
  - Old consent is refused, new consent accepted, another business's number unaffected.
  - Two step sign in; anonymous refused.
  - Rollback blocked once a stop exists. A different prepare: VERSION_MISMATCH, nothing changes.
- `web/src/numberMoves.test.mjs`: **5 passed**.
- All web unit tests from `web/`: passed, 0 failed (1185 dots).
- `npm run lint` (includes catalog drift) and `npm run build`: pass.
- `owner-provision-business`: `deno check` ok, `deno test` **331 passed, 0 failed**. The new case failed before the words were added.
- `tests/browser/number-move-stop.cjs` (real browser, local stand in, isolated database, 360 and 1280, deviceScaleFactor 2): **12 passed**.
  - The owner (360, approved move) and the admin (1280, prepared move) stop it; the database records that person.
  - The receiving business is never on the page; no page errors.
  - A manager sees no move.

Screenshots (scratchpad, not committed): `/tmp/claude-0/-home-user-Zella-AI/8c1ad613-c4a9-52df-a726-63193feb7dcd/scratchpad/ea-shots/number-move-stop` (360 and 1280: move, confirm, stopped, manager).

Not run: `tests/aiphone_number_moves/run.sh` (it doesn't apply this file) and `tests/security/run.sh`. n8n isn't touched.

## Production impact

None until the owner approves (NN-4). Order: `zella_platform_approvers.sql`, `zella_number_moves.sql`, this file, then `owner-provision-business` and the web app. Nothing calls a provider.

## Rollback

The web app and the function first, then `sql/rollback/zella_business_number_moves_rollback.sql`.

## Note for review

`zella_number_move_note_names_receiver` repeats the rule that `zella_email_number_move_trg` (`sql/zella_email_number_moves.sql`) has inline. I didn't change that file (ARC-7 drift risk; AGT-3). Moving the trigger onto the helper is a small follow-up if the owner wants it.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
