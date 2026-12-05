**PR 4 of 4**, stacked on #270 (base `claude/google-profile-sign-in-worker`). The Reviews page now connects Google by the owner signing in, with phone screens. Plan in #265 (D-87, D-90). Not deployed; `reviews_live` stays off.

**What changes** (`web/src/ReviewsPage.jsx`, `web/src/googleProfile.js`, `web/src/BusinessApp.css`)
- The old "type the account and location numbers" form is gone.
- A **Google reviews card** shows the state as a badge and one sentence: Not connected, Not verified (an old typed link), Choose your profile, Connected, Reconnect needed, Disconnected. Approved replies still waiting are counted.
- **Owner only** (D-90.1): only the owner gets Connect Google, Choose your profile and Disconnect. Every other role sees: "Only the business owner can connect Google, because replies are posted on Google in the business's name. Ask the owner to connect it." The server refuses the same actions anyway (`UX-3`).
- Connect opens Google's page through `google-profile` (#268). Back from Google, the sign-in is finished once and the owner picks the profile from Google's list. Profiles that can't be linked are shown with the reason (not verified by Google, or not owner or manager there).
- Disconnect asks first and says what stops and what stays. The result says whether Google confirmed removing access.
- **Truthful states** (`UX-1`, `UX-2`, `UX-10`): loading, "status didn't load" with Try again, "needs the latest Zella Voice update", and the cancelled or failed return from Google. Errors say what happened, whether anything was saved, and what to do. A reply's "Not posted: a different Google profile was connected" or "Not posted: Google was disconnected" shows on the review (D-90.3).
- Design tokens only, 44 px targets, full-width buttons on phones (`UX-13`, `UX-19`, `UX-21`).

**Phone references (D-82, studied in UXKIN as patterns only, no branding or copy taken)**
- Verse, "Connecting streaming service" journey (`j_uUereqKaGtUT`): one sentence of what connecting gives with one action, then the account's items as full-width tap rows. Used for the card and the profile chooser.
- Gowalla, "Delete an account" journey (`j_N7IRaUXQ3Yhx`): a confirmation that states the consequence, Cancel and Confirm, then a past-tense notice. Used for Disconnect, without the typed confirmation, since reconnecting undoes it.

**Also in #267 (merged forward):** `catalog.json` labels for the nine `google_profile.*` audit actions and two alert kinds. The catalog drift test in `npm run lint` refused them without this.

**Tests and checks**
- `node web/src/googleProfile.test.mjs`: **13 passed, 0 failed** (written first).
- All 14 `web/src/*.test.mjs` files pass.
- `npm run lint` passes (oxlint, dashes, dates, cycles, catalog: 474 audit actions, 122 alert kinds, 22 permissions).
- `npm run build` passes.
- Screenshots of 8 states at 360 and 1280, deviceScaleFactor 2, against a stubbed backend: kept in the session's scratchpad, not committed.
- Not run: the browser suites against the real local backend.

**Rollback:** revert this PR. The page then shows the old form, which the database (#267) refuses with `USE_GOOGLE_SIGN_IN`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
