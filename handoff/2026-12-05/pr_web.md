## What changed

Three blocks that CodeAnt flagged as copies now have one copy each (ARC-7). The rendered markup does not change.

- **`formFields.jsx`** (#338): `EmailField` and `UrlField` drew the same box: no autocorrect or capitals, spaces trimmed when the person leaves it, and the error under it, tied to the box. Both now render the new `TrimmedInput`. Each field keeps its own hooks, so its error id, touched state and check (`checkEmail` / `checkUrl`) are unchanged.
- **`wizard/TermTable.jsx`** (#340): the terminology table (one row per term, with singular and plural boxes) was copied in the setup wizard's terminology step and on the industry configuration page. Both use `TermTable` now. Each passes its own rows, words and placeholders. The wizard still shows the industry's word or the fallback as a placeholder, and the industry page still shows none.
- **`OwnerDashboard.css`** (#344): the `.owner-modal-backdrop` rule (and its phone rule) copied `.owner-modal-overlay`, but no screen, test or page uses that class (searched the whole repository, including class names put together in code). The two dead rules are removed. Nothing that renders matches them.

Addresses #338
Addresses #340
Addresses #344

Not changed, and why:
- #342: now addressed by #674 (checked in headless Chrome with the built stylesheet: no computed style differences).
- #346 (`CreateBusinessWizard.css` / `OwnerPages.css`): deferred. Open PRs #286, #401 and #269 change those files.
- The wizard and the industry page each keep their own term list. They differ in one hint: "Visits" is "Each time a customer comes in or is visited" in the wizard and "Each visit or service call" on the industry page. Which wording to keep is a copy decision for the owner. After it is made, the two lists can become one.

## Tests

Tests were written first and passed on main before the change, so they pin the existing markup:
- `node web/src/formFields.test.mjs`: **8 passed, 0 failed**. 5 pin the exact markup of both fields: labels, keyboard, autocomplete, disabled, placeholder, error and `aria-describedby`. They passed on main before the change. 3 check `TrimmedInput`: leaving the box trims spaces once and marks it touched, a clean value isn't changed, typing passes the text on, and the error is tied to the box. These failed before (`TrimmedInput` did not exist).
- `node web/src/termTable.test.mjs`: **3 passed, 0 failed**. 1 pins the wizard step's table markup, values, placeholders, 6 rows and the visit hint. It passed on main before the change. 2 check `TermTable`: the rows, the values, no placeholder unless one is asked for, and that typing passes the key and the text. These failed before (the file did not exist).
- These two tests render through Vite's server renderer, so they need `web/node_modules` (`npm ci`), like lint and build.
- `npm run lint`: passes, with 278 warnings, the same count on main and on this branch. The warnings per file and rule are identical.
- `npm run build`: passes.
- Every other `web/src/*.test.mjs` passes (16 files).

Not done: screenshots at 360 px and 1280 px. The markup is pinned identical by the tests above, and the only CSS change removes rules that match nothing. Screenshots of the real Industry configuration page and setup wizard need a signed-in admin with industry data, which this server doesn't have.

## Production impact and rollback

Web app source only. The rendered pages are unchanged. Nothing is deployed by this PR. To roll back, revert this commit.

Rules: ARC-7, UX-1, UX-15, QA-2, QA-3, AGT-3.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
