## What this is

Admin redesign, screen 2: the **Verification desk**. It is stacked on the business page PR (`claude/admin-business-page`), so it merges after that one.

- The queue sits on the left and the chosen document beside it. Images show inline; any other file opens in a new tab.
- Verify stays off until the three checks are ticked: the name matches, the document is current, it's readable. Reject needs a reason of 10 to 500 characters, and the owner sees it.
- Decisions go through the new guarded database function `zella_admin_document_decide`. It refuses a decision when the document changed since the admin saw it (STALE, REPLACED) and stores the checklist with the decision.
- A rejected document can ask the owner for a new copy.
- A server without the new functions gets the earlier screen, unchanged.

Backend: `sql/zella_admin_documents.sql` holds `zella_admin_documents_page` and `zella_admin_document_decide`. It is version-guarded, has an exact rollback and is marked *built, not applied*. The edge actions are `documents_page` and `document_decide`, and they run as the caller.

## Tests

- DB: `tests/admin_documents/run.sh` (74 checks), plus the scale script, on the isolated database only.
- Web: `node --test web/tests/verificationDesk.test.mjs` (15). The full web suite, `npm run lint` and `npm run build` pass. The lint warning count is unchanged at 274.
- Browser, on the local stand-in with obviously fake sample documents (watermarked SAMPLE, "Not a real document"):
  - first script: 13 of 13 pass;
  - review-fix script: 15 of 15 pass (failed load, older server, arrow keys, lost answer, ask for a new copy, a PDF link asked for on click only, phone focus, the decision bar in view).
- This last commit doesn't change the edge functions, so their deno tests and `check.sh` weren't rerun for it.

## Review fixes in this PR

A fresh reviewer found 8 important issues and no critical ones. Fixed: I1 to I7, plus minors M1, M2, M3 and M5.

**I8 is not fixed here.** The old `document_review` action skips the checklist. The setup wizard's owner step (`wizard/OwnerStep.jsx`) still uses it, so refusing it now would break setup. I'll move that step onto `document_decide` in screen 3 (the setup builder).

## For the owner to decide

- **M7, age colors:** grey under a day, amber up to 3 days, red after. These limits are my proposal.
- **M9:** the reject reason is stored in the audit row. It is the same text the owner sees.
- **M10 and M11:** minor polish, deferred.
- **Open question:** should a PDF show inline? That needs a security policy change, so for now a PDF opens in a new tab.

## Production

Nothing was applied or deployed. Applying the migration and deploying the edge function each need your approval.

## Rollback

Revert this PR. The database file has its own rollback (`sql/rollback/`).

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
