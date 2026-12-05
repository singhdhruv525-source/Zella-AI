## Purpose

Page 2 of the admin redesign: the Businesses page, redesigned as the owner's chosen **"Desk with preview"** (direction B of https://claude.ai/artifact/Hyzat18AUhUarpEyZuszXa; owner decision, 1 Dec 2026). It is built on a fast database read for the list.

The first version of this PR only restyled the old table, and the owner said that was not a redesign. This PR now carries the redesign. Stacked on `claude/admin-spaces` ([singhdhruv525-source/Zella-AI#163](https://github.com/singhdhruv525-source/Zella-AI/pull/163)), so merge that first.

- Spec: `docs/superpowers/specs/2026-12-01-admin-redesign-design.md` §7 item 2.
- Plans: `docs/superpowers/plans/2026-12-01-admin-businesses-page.md` and `2026-12-01-admin-businesses-desk.md` (both on `claude/nice-cannon-7c0lcu`).

## What changed

**Database (built, not applied):** `sql/zella_admin_businesses_page.sql` adds `zella_admin_businesses_page(p jsonb)`.

- In one query it does search, filters, sort, pages, exact totals, stage counts (`complete` included), owners with emails from the account, plans, problems and last call.
- It keeps the same rules as the edge action `businesses_list`, which stays as the fallback.
- It is md5 guarded, safe to run twice, and has an exact rollback.

**Edge:**

- `businesses_open` runs `zella_process_cancellations()` when the page opens (BIZ-03).
- `business_detail` and `dashboard_data` now send the industry `identity`.

**Web, the desk:**

- **Stage chips:** All, Setting up, Ready to go live, Live and Need you, with counts. A count that wasn't read shows no number, and a note says why.
- **Industry chips** in each industry's colors.
- **The list:** search, then a compact list of rows. Each row has the industry badge, name, industry, last call, top problem and the live light or stage. Plan, sort, other stages and "Has a problem" are under More filters.
- **The preview:** on screens 1,100 px and wider, the business the admin chooses shows on the right:
  - its industry picture and colors;
  - a six-step journey bar (Business, Owner, Phone number, AI receptionist, Test call, Live);
  - one next step, with the button that does it;
  - four vital numbers;
  - its latest activity;
  - Open full page.
- **Narrower screens:** choosing a business opens it.
- **Business page:** the same journey bar and next step at the top.
- **Wizard:** a preview of the new business in its industry's colors.

**Truthfulness:**

- The journey and next step come only from the server's go-live checks (`web/src/business/journey.js`).
- A step the server didn't check is "Not checked". "All set" and "Ready to go live" are never said while a step is unchecked.
- A suspended or canceled business is never live and gets no fix.
- The bar's Next and the next step card always name the same step.

**Support access (BIZ-22):**

- `business_detail` records a view, so the preview loads only for a business the admin chooses, and only once the choice has settled for 400 ms.
- Opening the page, filters, search and pages record nothing.
- Documented in `docs/ARCHITECTURE.md` (REQ-LC-19).

## Tests and results

- Web unit tests: 84 of 84 files pass. New files: `businessJourney`, `businessPreview`, `businessesSpaces` and `businessSpacesHero`.
- `tests/admin_businesses_page/run.sh`: 49 checks, 0 failed. `scale.sh`: 21 to 23 ms at 1,000 businesses (budget 150). Before this change, the list took 1.0 to 2.7 s on the test setup.
- `deno test` (owner-provision-business): 224 passed. `check.sh`: passed. `npm run lint`: passed, with 273 warnings, the same as the base. `npm run build`: passed.
- Browser, on the local stand-in with test data: 20 end-to-end checks pass. They cover:
  - nothing chosen and no view recorded on open, and no view on a filter change;
  - choosing, the announcement, the stage chips (mouse and keyboard), Up and Down;
  - a five-row sweep that records at most one view;
  - the next step button, Open full page, and the business page journey;
  - search, the industry chips (a choice that leaves the list is dropped) and More filters;
  - phone width.
- Renders at 1440, 768 and 375 px have no sideways scroll; also checked in the Glass theme.
- The backend part (`stats.complete`) was built by a separate backend agent, then reviewed and merged here.
- A fresh whole-branch review found three critical and four important issues. All are fixed, each with a test that failed first. Deferred minors:
  - the preview has no stale state;
  - chip counts ignore the industry and search;
  - the old owner invitations count, owner and plan on mid-width rows, roving tabindex;
  - two primary buttons on the business page;
  - unused table CSS.

## Production impact

None until the owner approves each step. Order (`NN-4`):

1. `sql/zella_industry_identity.sql` (#163).
2. `sql/zella_admin_industry_reads.sql` (#163).
3. `sql/zella_admin_businesses_page.sql`.
4. Deploy `owner-provision-business`. Its `identity` selects need step 1.
5. Deploy the web app.

The list works before step 3 through the fallback.

Two owner decisions are open, and neither blocks this PR:

1. Should a preview count as a view? Today it records the same view as opening the page.
2. A recommended index on `assistant_deliveries (business_id, outcome, id desc)`. The preview's read slows to about 330 ms for businesses with no served calls once the table reaches about 3 million rows.

## Rollback

- `sql/rollback/zella_admin_businesses_page_rollback.sql` drops the function. It refuses on drift, and no data changes. The list falls back on its own.
- Web and edge: redeploy the previous build.

## Rule IDs

`NN-6`, `NN-11`, `BIZ-5`, `BIZ-22`, `SEC-5`, `SEC-6`, `SEC-14`, `TEN-7`, `DB-1`, `DB-2`, `DB-3`, `DB-4`, `DB-6`, `SCL-1`, `UX-1`, `UX-5`, `UX-10`, `UX-14`, `UX-17`, `UX-18`, `UX-21`, `ARC-7`, `ARC-11`, `REL-5`

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
