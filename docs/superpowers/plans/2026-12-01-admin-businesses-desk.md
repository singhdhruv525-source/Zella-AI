# Admin Businesses "Desk with preview": implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Redesign the Businesses page as the owner's chosen "Desk with preview". A compact list and stage chips sit
on the left, and the selected business comes alive on the right: its industry art, journey, next step, numbers and
activity. The same header, journey and next step become the top of the full business page.

**Architecture:**
- **The list:** it keeps PR #164's database read, `zella_admin_businesses_page`, with one more statistic,
  `stats.complete`, for the stage chips.
- **The preview:** it reads the existing `business_detail` action for one business.
- **Journey and next step:** a pure module turns `goLiveRows` (the server's own checks) into six journey steps and one
  next step. The preview and the full page share it, so both say the same thing (`ARC-7`).
- **Phone:** no split; selecting a business opens its page.

**Tech Stack:** React 19 with Vite, plpgsql, node:test, shell SQL tests on the isolated server, Playwright on the
stand-in.

**Spec:** `docs/superpowers/specs/2026-12-01-admin-redesign-design.md` §7, item 2, owner decision "Desk with preview".
Mock-up: https://claude.ai/artifact/Hyzat18AUhUarpEyZuszXa (direction B).

**Branch:** it continues `claude/admin-spaces-businesses` (PR #164), as one page in one PR (`REL-5`).

## Global Constraints

- **Words:** "Zella Voice" in full; American English; sentence case; no serial comma; no hyphenated phrases or long
  dashes (`check-dashes`). New strings go through `writing-skills:microsoft-style`, then `de-ai`, then the house rules.
- **Truthful UI:**
  - Nothing is invented. Journey and next step come only from the server's checks.
  - A check the server didn't send shows as "Not checked", never as done or not done (`UX-1`, `BIZ-5`).
  - Loading, empty, error and stale states are said in words.
- **Styles:** colors come from tokens or the industry identity (`UX-13`). New classes use the `sp-` prefix in
  `spaces.css`, and the class uniqueness test stays green.
- **Accessibility:**
  - Stage chips are a radio group.
  - List rows are buttons with `aria-current` on the selected one, and Up and Down move the selection.
  - The preview is a labelled region that is announced when it changes.
  - Every control is reachable by keyboard (`UX-17`, `UX-18`).
- **Database:** the migration change is md5 re-pinned, safe to run twice, with an exact rollback. It is still not
  applied anywhere but the isolated server.

## Review Focus

1. **The preview's read fails or is slow while the list works.** The preview says so in its own place, and the list
   stays usable. Test: Task 3, failure state.
2. **The selected business leaves the list** (filter change, next page). The first row becomes selected; the preview
   never shows a business that isn't in view. Test: Task 4.
3. **A business with no checks from the server** (older server, no readiness report). The journey shows
   "Not checked", and the next step is "Open full page". Test: Task 2.
4. **Keyboard only.** Tab reaches the chips, the list and the preview; Up and Down change the selection; Enter on the
   preview's button opens the page. Test: Task 5, Playwright.
5. **Width 760 to 1100 px.** The split needs about 1,100 px. Below that, it's the phone behavior with no sideways
   scroll. Test: Task 5 render at 768.

---

### Task 1: `stats.complete` for the stage chips

**Files:**
- Modify: `sql/zella_admin_businesses_page.sql`
- Modify: `sql/rollback/zella_admin_businesses_page_rollback.sql` (md5 re-pin)
- Modify: `tests/admin_businesses_page/run.sh`

**Produces:** `stats.complete` is the count of businesses in stage `complete`, across all businesses.

- [ ] **Step 1: Test.** Extend the stats check to expect complete = 2 (Complete Co and ready co). Run it; expect FAIL.
- [ ] **Step 2: Implement and re-pin the md5 in both files.** Run it; expect `0 failed`. Then run `scale.sh`; expect it
  within budget.
- [ ] **Step 3: Commit.**

### Task 2: journey and next step (pure)

**Files:**
- Create: `web/src/business/journey.js`
- Test: `web/tests/businessJourney.test.mjs`

**Consumes:** `goLiveRows(readiness, activation)`, which returns
`{ rows: [{ key, ok, detail, notNeeded }], live } | null`.

**Produces:**
- `journeyOf(rows, live): [{ key, label, state }]`.
  - The steps, in order: `business` (Business), `owner` (Owner), `phone` (Phone number), `receptionist`
    (AI receptionist), `test_call` (Test call), `live` (Live).
  - Each `state` is `"done"`, `"now"`, `"todo"` or `"unknown"`.
  - Each step is made of these check keys:
    - business: steps, hours, records and capabilities;
    - owner: owner and identity;
    - phone: phone;
    - receptionist: voice, receptionist, transfer and knowledge;
    - test_call: automations and test_call;
    - live: the `live` flag.
  - A step is done when all of its checks it received are ok. A step with no checks received is `unknown`. The first
    step that isn't done is `now`; the steps after it are `todo`.
- `nextStepOf(rows, live, stage): { title, note, action }`.
  - Its title comes from the first failing check in the `ROWS` order of `goLiveRows`.
  - `action` is `{ tab }`, mapped from that check's key to the business page tab that fixes it:
    - owner and identity: people;
    - phone and voice: phone;
    - receptionist, transfer and knowledge: receptionist;
    - automations: automations;
    - steps, hours, records and capabilities: `{ setup: true }`;
    - test_call: phone.
  - A live business with all checks ok gets "All set", note "Answering calls", action `{ open: true }`.
  - With no rows: "Open full page".

- [ ] **Step 1: Tests.**
  - The six labels, in order.
  - All ok and live: six done.
  - Owner failing: business done, owner now, the rest todo.
  - No owner checks received: owner unknown.
  - `null` rows: all unknown.
  - The next step for a failing phone check is `{ tab: "phone" }`, with the check's own detail as the note.
  - Live and all ok gives "All set".
  - Run them; expect FAIL.
- [ ] **Step 2: Implement.** Run; expect PASS.
- [ ] **Step 3: Commit.**

### Task 3: `BusinessPreview`, the right side

**Files:**
- Create: `web/src/admin/spaces/BusinessPreview.jsx`
- Modify: `web/src/admin/spaces/spaces.css`
- Test: `web/tests/businessPreview.test.mjs` (source contract)

**Consumes:**
- `callOwnerFunction("business_detail", { businessId })`, the same answer `BusinessDetails.jsx` reads: `business`,
  `industryName`, `industryIdentity`, readiness and activation, and `activity`;
- `goLiveRows`;
- `journeyOf` and `nextStepOf`;
- `vitalTiles`;
- `IndustryArt`, `LiveLight` and `identityOf`.

**Produces:** `BusinessPreview({ businessId, onOpen(id, tab?), onSetup(id), canManage })`.
- **Head:** a tint band with the art, the industry name, the business name, and the live light or stage word.
- **Journey bar:** the six steps, each with its word.
- **Next step card:** its button calls `onOpen(id, tab)`, or `onSetup(id)` when `canManage` (otherwise it is hidden).
- **Vitals:** four tiles from `vitalTiles`.
- **Activity:** the latest 3 items in words, or "No activity yet".
- **Buttons:** "Open full page".
- **States:** loading ("Loading Maple Street Dental…"), failed ("This business didn't load: <reason>" with Try again,
  while the list stays as it is) and stale.
- A fresh load runs on each `businessId` change. An answer that arrives late, for a business no longer selected, is
  dropped.

- [ ] **Step 1: Tests.**
  - It calls `business_detail` with the id.
  - It renders `journeyOf(` and `nextStepOf(`.
  - It has `role="region"` with `aria-live="polite"` on its title.
  - The failure text "didn't load" and Try again.
  - It guards against a late answer (a request counter or the id compared on arrival).
  - Run them; expect FAIL.
- [ ] **Step 2: Implement.** Run; expect PASS. Then lint and build.
- [ ] **Step 3: Commit.**

### Task 4: the desk on the Businesses page

**Files:**
- Modify: `web/src/BusinessesPage.jsx`
- Modify: `web/src/businessList.js`: `stageChips(stats)` returns `[{ key, label, count, filter }]` for All, Setting up
  (draft), Ready to go live (complete), Live (live) and Need you (problem). A missing count shows no number.
- Modify: `web/src/admin/spaces/spaces.css` and `web/src/BusinessesPage.css` (remove the table rules nothing uses
  anymore)
- Test: extend `web/tests/businessesSpaces.test.mjs` and `businessesList.test.mjs`. Keep `adminSmallFixes` green.

**Consumes:** Task 1's stats, Task 3's preview, and the list state from `useBusinessList`.

**Produces:**
- **Stage chips** replace the stage `<select>` and the Needs you row. "Need you" is the problem filter. The plan, sort
  and "Has a problem" controls stay under "More filters".
- **The list** is a `role="list"` of row buttons, not a table. Each row shows its badge, name, industry, the top
  problem in red, and the live light or stage tag.
- **Wide screens (1,100 px and up):** a click selects, and the preview shows on the right. The first row is selected
  on load and whenever the selected business leaves the page of results. Up and Down move the selection.
- **Narrower:** a click opens the full page.
- Paging, the summary line, the industry chips, the fallback and the legacy path all stay.

- [ ] **Step 1: Tests.**
  - `stageChips` counts and filters, with a missing count shown as no number.
  - The source has `role="radiogroup"` for stages.
  - It has `aria-current` on the selected row.
  - It has `<BusinessPreview businessId=`.
  - The selection falls back to the first row when the selected business isn't in `list.rows`.
  - It uses `matchMedia("(min-width: 1100px)")` for the split.
  - `owner-table` is gone from the page.
  - Run them; expect FAIL.
- [ ] **Step 2: Implement.** Run all unit tests, lint and build; expect PASS.
- [ ] **Step 3: Commit.**

### Task 5: the business page top, render, review and PR

**Files:**
- Modify: `web/src/BusinessDetails.jsx`. The hero gains the journey bar and the next step card. It uses the same
  `journeyOf` and `nextStepOf`, and reuses the preview's journey and next step parts; export them from
  `BusinessPreview.jsx` as `JourneyBar` and `NextStep`. The vitals tiles and the Manage menu stay.
- Test: `web/tests/businessSpacesHero.test.mjs` (extend).

- [ ] **Step 1:** Test that the hero renders `<JourneyBar` and `<NextStep`. Run; FAIL. Implement; PASS.
- [ ] **Step 2: Render on the stand-in** (`zella_ui`, migration re-applied):
  - `/businesses` at 1440, 1100, 768 and 375 px;
  - a business page;
  - Glass;
  - and the list before the migration (fallback).

  Expected: no console errors and no sideways scroll.
- [ ] **Step 3: End to end in Playwright:**
  - stage chips;
  - selecting a business (click and Up and Down);
  - the next step button opens the right tab;
  - Open full page;
  - search and industry chips with the selection following;
  - paging;
  - phone width opens the page directly;
  - creating a draft.

  Expected: all pass.
- [ ] **Step 4:** Dashboard Design review on the renders, fixing the must-fix findings. Pass the wording through the
  writing plugin.
- [ ] **Step 5:** Fresh whole-branch review. Then push to `claude/admin-spaces-businesses` and update PR #164's
  description (purpose, tests, impact, rollback, rule IDs). Send the before and after screenshots to the owner.
