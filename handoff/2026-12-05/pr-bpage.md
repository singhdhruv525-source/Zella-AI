## Purpose

Screen 1 of the rest of the Businesses area: the **business page**, redesigned as the owner approved in the mock-up (https://claude.ai/artifact/727L6hK3DBe2NTs4vMzFjq, screen 1). Stacked on `claude/admin-spaces-businesses` ([singhdhruv525-source/Zella-AI#164](https://github.com/singhdhruv525-source/Zella-AI/pull/164)), so merge that first.

## What changed

- **Side rail:**
  - The business in its industry's colors, and its actions.
  - Its 10 sections grouped as Run it, Set up, and Money and support, one WAI-ARIA tablist. It runs down the side from 900 px and across below that; up, down, Home and End all work.
  - Each section shows what's missing beside its name ("No owner", "No number", "No plan", "Off", "Not set up"), from data the page already loads (`web/src/business/sections.js`).
  - The rail scrolls within the window, so every section can be reached on short screens.
- **Main column:** the open section's work starts at the top, under a slim header with the journey. The next step and the number tiles show on Overview; other sections give the next step in one line.
- **Honest status (`statusOf`, `web/src/business/journey.js`):**
  - Coral "Live" only when every check is done and the AI receptionist answers.
  - Otherwise it says what's true: "Live, 12 checks open", "Live, AI receptionist off", "Live, some checks not shown" (for roles that can't see every check), "Marked live, not answering", or "Live, cancels Dec 31".
  - The journey's Live step is "Marked live" until every check is done.
  - The desk preview uses the same status.
- **From the design review (Dashboard Design and design-superpowers):**
  - Go-live checks not done yet are grey "to do"; red now means a failure.
  - One primary button per screen.
  - Selected chips and tabs use the soft tint with a hairline (DESIGN_SYSTEM.md).
  - No text under 12 px in the spaces styles, and no middle dot in "needs action".
  - Vital notes wrap instead of being clipped.
  - The status pills sit on the page surface, so they read in Glass.

## Tests and results

- Web unit tests: 85 of 85 files pass. New: `businessSections`. Extended: `businessJourney` (18), `businessSpacesHero`, `businessTabs`.
- `npm run lint`: passed, with 273 warnings, the same as the base. `npm run build`: passed.
- Browser, on the local stand-in with test data:
  - 14 business page checks: rail groups, hints in tab names, Overview only summary, section opens at the top, Down, Home, panel labels, Manage, next step, phone orientation and arrows.
  - The 20 desk checks still pass.
  - No sideways scroll at 1440, 768 and 375 px; Glass checked.
- A fresh review found one critical and five important issues. All are fixed, each with a test that failed first. Deferred minors:
  - missing hints for an expired-but-"sent" invitation and for paused numbers;
  - the "Next for this business: All set" line;
  - `useMedia` re-subscribing;
  - the phone tab row edge fade;
  - stale `.bd-tabs` and `.bd-hero` CSS and DESIGN_SYSTEM.md docs;
  - "&" in the section heading.

## Production impact

Web only: no database or edge change in this PR. It ships with the web app after #163 and #164, in the deploy order given there.

## Rollback

Redeploy the previous web build.

## Rule IDs

`UX-1`, `UX-7`, `UX-13`, `UX-14`, `UX-16`, `UX-17`, `UX-18`, `UX-19`, `UX-21`, `BIZ-5`, `NN-11`, `ARC-7`, `REL-5`

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
