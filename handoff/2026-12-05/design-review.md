# Design review of open UI pull requests (5 Dec 2026)

Rules: ZELLA_VOICE_RULES.md Part 13 (UX-1 to UX-24) and Part 14 (BRD-1 to BRD-5), docs/DESIGN_SYSTEM.md,
agent-conduct.md points 9, 13 to 16. Owner plan (point 16): admin dashboard screens get the full check and fixes;
business CRM screens get functional and truthfulness fixes only, and their design issues go to
scratchpad/crm-redesign-notes.md.

## How it was checked

- Every open PR's file list was read with `gh api` (68 open PRs). 22 change `web/src` or email templates.
- Screenshots: the real page component rendered with the app's real stylesheets, in main.jsx order (index.css with
  tokens.css, App.css, BusinessApp.css, CrmMotion.css, OwnerDashboard.css, OwnerPages.css, settings/settings.css,
  then every sheet main.jsx imports, plus the page's own sheets), inside the real shell classes
  (admin: `.owner-app > main.owner-main > .owner-content`; CRM: `.ba-root > .ba-main > main.ba-content`).
  Network stubbed in the page (nothing reached any server). Material Symbols served locally. deviceScaleFactor 2,
  360 px and 1280 px. The app has no dark theme, so light only.
- Measured on every shot (tools in scratchpad/dr/tools): sideways scroll, controls under 44 px, text contrast under
  4.5:1 (3:1 for large text), controls without an accessible name, focus ring on Tab, and for dialogs: focus trapped,
  where it starts, Escape closes and returns focus.
- Tokens: every added CSS declaration and inline style in each diff scanned for raw colors, sizes, spacing, radius,
  shadow and motion (dr/tok2.txt). Copy: added strings scanned for "Zella" alone, "Zella AI", long dashes,
  exclamation marks and British spellings (dr/tools/copycheck.py).
- Pre-existing, house-wide gaps (not counted against a PR, listed under decisions): admin and CRM buttons are 32 to
  36 px tall on desktop; the shared wizard and settings stylesheets use raw px throughout; no motion token exists.

Legend: Pass, Fail (fixed), Fail (open: CRM, recorded), n/a.

## Admin dashboard PRs

### #286 Callbacks: at most 2 attempts (admin setup wizard, Automations step) - FIXED
Real page: CreateBusinessWizard opened at a saved business's Automations step.
Shots: design-review-shots/286/real-before/, real-after/ (ready, finetune with -view crops, loading).
| Check | Result |
|---|---|
| Tokens only | Pass (diff changes option lists only) |
| Existing components | Pass |
| States truthful | Pass (loading, ready; the step has no own error state) |
| Status has a word | Pass |
| Keyboard and focus | Pass |
| Accessible names | Fail (fixed): 10 selects had no name, among them this PR's "tries" (a sentence label names only its first control) |
| Contrast 4.5:1 | Pass (0 failures measured) |
| 44 px targets | Fail (fixed) at 360: reminder chips 31 px, inline checkboxes 19 px. Desktop wizard controls 22 to 36 px: house-wide, decision |
| No sideways scroll at 360 | Pass |
| Words | Pass |
Fix: 7ad87756 (AutoSelect label prop on all 20 selects; 44 px chips and inline checkboxes under 700 px).
Tests: lint 0 errors, build ok, unit 1184 of 1184.

### #227 Plan and pricing step (admin setup wizard) - FIXED
Real page: CreateBusinessWizard at the Plan and pricing step. Shots: design-review-shots/227/real-before/,
real-after/ (ready, picked, loading, error, nolist, readonly, saved).
| Check | Result |
|---|---|
| Tokens only | Fail (fixed): card track gap 10px. 200ms transition left: no motion token (decision) |
| Existing components | Pass (owner buttons, shared banners, Badge, Toggle, .bp-seg) |
| States truthful | Pass: loading frame, "The price list didn't load. Nothing was saved." with Try again, no price list, read only, saved, unsaved changes warning |
| Status has a word | Pass ("Selected", "Not saved yet", "Not checked") |
| Keyboard and focus | Pass |
| Accessible names | Pass |
| Contrast | Pass |
| 44 px targets | Pass at 360; 1280: wizard Back 36 px (house-wide) |
| No sideways scroll | Pass |
| Words | Pass |
Fix: 39da14d0. Tests: lint 0 errors, build ok, unit 1228 of 1228. (The branch has since had main merged on top: a81aeec9.)

### #247 Two owners, partner equal (admin Users and access and many admin labels) - FIXED
Real page: UsersAccess in the admin shell. Shots: design-review-shots/247/real/ (before), real-after/
(ready, loading, error, admin role, change dialog, refused, success).
| Check | Result |
|---|---|
| Tokens only | Pass (.us-actions uses tokens) |
| Existing components | Pass (GuardConfirm, op-link, Pill) |
| States truthful | Pass ("Asked. Nothing changes until the other Zella Voice owner confirms it."; refusal says "Not done ... Nothing was changed.") |
| Status has a word | Pass |
| Keyboard and focus | Pass: dialog starts on Cancel, focus stays in it, Escape returns to "Ask to remove or change"; reason field ring is on its wrapper (:focus-within) |
| Accessible names | Pass |
| Contrast | Pass |
| 44 px targets | Fail (fixed): row actions 18 to 26 px tall. Add admin, role select, Refresh 36 px: house-wide |
| No sideways scroll | Pass (table scrolls inside itself) |
| Words | Pass |
Fix: 432b0dd9. Tests: lint 0 errors, build ok, unit 1183 of 1183. (Branch since merged with its remote: 3a381b26.)

### #169 Run a business after setup (admin business page cards) - FIXED
Harness: PlanNumbersCard, SeatsCard, ClosedDaysCard, BillingStateCard in the admin shell with businessDetail.css.
Shots: design-review-shots/169/real-before/ready-*, real-after/ (ready, loading, error, update needed, empty).
| Check | Result |
|---|---|
| Tokens only | Fail (fixed): 2px and 3px spacing, 1.4 and 1.45 line heights, 2px focus shadow in the "tokens only" block |
| Existing components | Pass |
| States truthful | Pass: loading, error with Try again, "needs a database update", empty |
| Status has a word | Pass ("Plan limit reached", "Active", "Includes 1 open invitation") |
| Keyboard and focus | Pass |
| Accessible names | Pass |
| Contrast | Pass |
| 44 px targets | Fail (fixed): "Move a number from another business" 20 px. Card buttons 36 px on desktop: house-wide |
| No sideways scroll | Pass |
| Words | Pass |
Fix: a04db9e2. Tests: lint 0 errors, build ok, unit 622 of 622.
Not shot: the AdminPanels, VoiceNumbersPage and ProviderOrders dialogs (code read only; they reuse ReasonDialog).
Note: the branch is behind main; its success pills render grey because its base's components.css lists `.op-pill`
after `.op-pill-success` (main has the right order). Merging main fixes it.

### #258 Exports: Zella Voice staff never download (admin Settings > Data lifecycle) - PASS
Removes the Download button and links dialog, relabels "Ready". Covered by the #269 panel shots below (same panel,
#269 builds on #258). No new control, no raw values.

### #269 Owner export delivery - admin panel PASS; owner and public pages recorded
Admin panel shots: design-review-shots/269/admin/ (ready, loading, error, empty, reject dialog, refused).
Admin panel: tokens pass, states pass, status words pass (Waiting for approval, Ready, Failed, Rejected, Expired),
dialog focus pass, no sideways scroll. Approve and Reject are 32 px (`.zs-btn sm`, existing on main, house-wide).
Owner card, mailed notice and the public ExportLinkPage: code read only; see crm-redesign-notes.md.

## Business CRM PRs (functional and truthfulness fixes only)

### #289 Auto reload cap from the plan - FIXED (truthfulness)
Real page: BusinessSettingsPage at Billing and subscription > Auto reload.
Shots: design-review-shots/289/real-before/, real-after/ (ready, saved above, above, refused, success, loading, error).
- Fixed f793cd6c: a refused save showed the server code CAP_ABOVE_PLAN in the save bar (real-before/refused-1280.png);
  a highest limit set by Zella Voice or the platform was called "your plan's".
- Tests: lint 0 errors, build ok, unit 1183 of 1183.
- Checklist: tokens n/a (no CSS); components pass; states pass after fix; status word pass; keyboard pass; names pass;
  contrast pass; 44 px: shared settings buttons 36 px (recorded); sideways pass; words: field error lacks a period
  (recorded).
- The owner's earlier shots (limits-shots/auto-reload-cap-*) came from a harness without settings.css: no input
  borders, no card surface. On the real page inputs, cards and the primary button render correctly. The pale blue box
  is the design system's info tone (`--zella-info-bg`).

### #291 Receptionist plain apology - PASS (no defect), design notes recorded
Real page: BusinessSettingsPage at AI receptionist > Voice and personality. Shots: design-review-shots/291/real/
(failed, ready) and design-review-shots/291/ (component with global CSS: loading, error, empty, ready, failed).
Truthful: the apology shows only when the published version failed; the technical reason is gone. Legend wrap,
"Save and check" hierarchy and two tones for one problem are recorded for the redesign.

### #274 End support access now - PASS functionally; 44 px recorded
Shots: design-review-shots/274/ (12 states). Every state truthful; dialog focus correct. "End it now" 36 px.
Note: the coordinator listed #274, #275, #276 and #249 as admin screens. They are in the business CRM
(BusinessSettings registry, BusinessCalls), so they were treated as CRM (no visual changes).

### #275 Stop a number move - PASS functionally; 44 px and tokens recorded
Shots: design-review-shots/275/ (8 states).

### #276 Texting registration, Send it again - PASS functionally; 44 px and tokens recorded
Shots: design-review-shots/276/ (11 states).

### #249 Phone call card, #248 Emergency alert email, #235 Voice tool policy - PASS from code; not screenshotted
#248 and #249 were merged into main during this review (seen in #227's history: 56814a55, ea1077c5).

### #271 Google profile sign in, Reviews page; #212 - PASS from code; not screenshotted; recorded
### #255, #229 Record assignment - PASS from code; no visual change
### #272 Email link paths - PASS: link targets only, no change to the email design (not rendered)
### #264, #250, #225 Industry record field privacy - n/a: one payload line, nothing visible
### #285, #287, #288, #277 - n/a: SQL or audit label lines only (#286, #287, #289 audit labels read: sentence case, plain)

## Decisions needed

1. Desktop touch targets: admin and CRM buttons (.owner-*-button, .zs-btn, .ba-btn) are 32 to 36 px and wizard
   selects and switches 22 to 32 px on desktop. UX-19 says 44 px. Raise them house-wide, or confirm 44 px is required
   on phones only.
2. A motion token: there is none, so transitions are raw (200ms in the plan step). Add `--zella-motion-*` tokens?
3. Screen classification: #274, #275, #276 and #249 change business CRM screens, not the admin dashboard. Confirm they
   wait for the CRM redesign.
4. The public export link page (#269): CRM rules (wait) or admin rules (fix now)?
5. #289: when the highest limit can't be read, Save is disabled with no retry button. Add one?
