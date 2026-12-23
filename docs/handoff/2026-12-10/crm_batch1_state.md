# CRM batch 1: state (9 Dec 2026)

Status (latest): the phone Today was approved. After the owner's notes, a CRM page system was added and desktop Today was redone in it (head 447924635). The desktop sheets (gen/batch1/*-today-desktop-sheet.jpg) went to "main". Waiting for approval before Inbox.
Earlier status: the first Today mock-up went to "main". Inbox and Callbacks are not started
(owner: "step by step every page organise it").

- Branch `claude/crm-batch1-today` (from origin/claude/crm-phone), pushed, head 3743868b4. No PR yet.
- Worktree: scratchpad/crm-batch1. web/node_modules is a symlink and web/.env.local is the fake preview project; neither
  is committed.
- Dev server: `npx vite --port 5190 --strictPort --config scratchpad/gen/batch1/harness/vite.batch1.mjs`, run from
  crm-batch1/web. It has its own cache, because the shared cache gave 504 "Outdated Optimize Dep".
- Screenshots: `cd scratchpad/gen/batch1/harness && NODE_PATH=/opt/node22/lib/node_modules node shoot.cjs ../<page> 390,1280 dental,hvac,restaurant,beauty-salon,legal <page>`,
  then `python3 harness/sheet.py <page> .` run from gen/batch1. fake.cjs answers every Supabase read with invented data.
- Code:
  - web/src/crm/todayLayout.js: the families, gates and words.
  - web/src/crm/TodayParts.jsx: the jobs and callbacks cards.
  - web/src/crm/useTodayExtras.js: the reads behind them.
  - BusinessToday.jsx renders from `layout`: legacyTodayLayout keeps the live order; the `redesign` prop is true only for the preview with menu=new.
  - Tests: web/tests/todayLayout.test.mjs and fixtures/industryWords.json.
- Design doc: docs/superpowers/specs/2026-12-09-crm-batch1-design.md (the Today table and the page organisation note).

Still to do:
1. Owner approval of Today.
2. Inbox mock-up.
3. Callbacks mock-up.
4. The build:
   - Decide how the redesign goes live on merge, and redirect the old routes.
   - Make the phone tab "Dispatch" use the job word.
   - Production build grep for the sample names.
   - Docs: PRODUCT and MEMORY.
5. Self-review, then the PR to base claude/crm-phone.

npm run lint fails on the base branch too, because of the catalog drift on two SQL alert kinds.

## Page system pass (head 447924635)
- Rules: web/src/crm/pageSystem.js; desktop styles: web/src/styles/crm-page.css; the phone dock is in phone-pages.css.
- The desktop view is the `if (desk)` branch in BusinessToday.jsx.
- Desktop shots: `node shoot-desk.cjs ../desk [industries]`, run from gen/batch1/harness. Sheets: `python3 harness/sheet-desk.py`, run from gen/batch1.
- Browser test: `node tests/browser/crm-today.cjs`, needs the dev server on 5190.

## Inbox (head be5a396d7)
- The owner approved Today on 9 Dec.
- The Inbox mock-up went to "main" (gen/batch1/*-inbox-sheet.jpg). Waiting for its approval before Callbacks (with Calendar, Dispatch and Recurring visits).
- Code: crm/inboxLayout.js, BusinessInbox.jsx (`redesign` prop), the .crm-inbox rules in crm-page.css, NewCallbackModal `popup`.
- Tests: tests/inboxLayout.test.mjs and tests/browser/crm-inbox.cjs.
- Screenshots: `node shoot-inbox.cjs ../inbox`, run from gen/batch1/harness. Sheets: `python3 harness/sheet-inbox.py`.
- The dev server needs a restart after its background time limit; use run_in_background with timeout 7200000.
- Plan after all three pages are approved: finish the build (redirects, PRODUCT.md, MEMORY.md, the build grep), then open ONE PR with base claude/crm-phone.

## Picker chips, separate Calls page (head 328f308f4)
- PickerChip: ui/PickerChip.jsx, ui/pickerLogic.js, ui/pickerChip.css; used in the Inbox conversation pane, redesign only.
- Calls is its own page (D-274): crm/callsLayout.js; BusinessCalls.jsx takes `redesign`; navGroups order is Inbox, Calls, Callbacks; Today's Missed calls figure goes to "calls:missed" (callsFocus in BusinessApp).
- The Inbox is texts and email only (Unread, Texts, Email). A messages-only All or Needs a person needs a zella_inbox_page change, reported to the owner and not made.
- Sheets: gen/batch1/*-inbox-sheet.jpg and *-calls-sheet.jpg, made with shoot-inbox.cjs, shoot-calls.cjs, sheet-inbox.py and sheet-calls.py.
- Browser tests: tests/browser/crm-today.cjs, crm-inbox.cjs and crm-calls.cjs (they need the dev server on 5190).
- Waiting for approval of Inbox and Calls; Callbacks comes next.

## Inbox filters migration (head d68cf9830)
- sql/zella_inbox_messages_filters.sql plus its rollback. Built, not applied: applying it needs the owner's approval.
  Production md5 bdbd7f01, new md5 72b6a96f. Tests: tests/inbox_messages_filters/run.sh, 26 PASS checks.
- Inbox tabs: All (messages), Unread, Needs a person (messages_human), Texts, Email, in each family's order.
- The Calls drawer, the hand-over reason and New callback's priority are picker chips. Callbacks still has native selects.
- Commit 9c376c6a7's message says "32 checks"; the real count is 26 (the correction was sent to "main").
- Waiting for the owner's approval of Inbox and Calls; Callbacks comes next.
- The preview dev server (port 5190) was stopped when it reached the 2-hour background limit. Start it again (see the top of this file) before the next screenshots or browser tests.
