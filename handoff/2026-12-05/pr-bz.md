## Purpose

Page 2 of the admin redesign (`docs/superpowers/specs/2026-12-01-admin-redesign-design.md` §7): the Businesses list, the business page and the create wizard in the "industry spaces" language. The list is now one database read that stays fast at 1,000+ businesses. Both choices are the owner's decisions of 1 Dec 2026.

Stacked on `claude/admin-spaces` ([singhdhruv525-source/Zella-AI#163](https://github.com/singhdhruv525-source/Zella-AI/pull/163)), so merge that first. Plan: `docs/superpowers/plans/2026-12-01-admin-businesses-page.md` (on `claude/nice-cannon-7c0lcu`).

## What changed

**Database (built, not applied):**

- `sql/zella_admin_businesses_page.sql` adds `zella_admin_businesses_page(p jsonb)`. In one query it does search, filters, sort, pages, exact totals, statistics, owners (emails from the account), saved plans, problems and last call.
- It keeps the same rules as the edge action `businesses_list`, which a reviewer compared line by line.
- It is md5 guarded and safe to run twice, with an exact rollback.

**Edge:**

- `businesses_open` (businesses.view) runs `zella_process_cancellations()` when the page opens, as `businesses_list` did (BIZ-03), while the scheduled jobs are off in production.
- `business_detail` and `dashboard_data` now send the industry's `identity`.

**Web:**

- **List loading:** the list reads the function through `rpc`. On a server without it (PGRST202), it falls back to `businesses_list`, then to the legacy path, as before.
- **Page top:** a summary line ("16 businesses, 12 live.") and Needs you chips for this page replace the four number cards. The chips are "With a problem", "Drafts to finish" and "Owner invitations waiting". When a count wasn't read, the row says so.
- **Industry filter:** chips in each industry's colors, with counts that match what the filter shows. They form a keyboard radio group that scrolls in its own row.
- **Rows:** each row has its industry badge, and live businesses get the coral live light; a business that is cancelling keeps its warning label.
- **Business page:** the hero shows the industry's picture in its colors, and the live light when live.
- **Wizard:** after an industry is picked, it previews the business as it will show in lists.

## Tests and results

- `tests/admin_businesses_page/run.sh`: 49 checks, 0 failed. It covers stages, owners (including the 150th owner's email), plans, problems, search (including phone digits), filters, sorts, pages, statistics, roles, apply and rollback twice, and drift.
- `tests/admin_businesses_page/scale.sh`: 1,000 businesses, 1,000 owners, 300,000 calls and 2,000 alerts. Every request takes 22 to 27 ms (budget 150).
- Before this change, the same list took 1.0 to 2.7 s on the test setup, and owners past the first 100 had no email.
- Web unit tests: 82 of 82 files pass. New files: `businessesSpaces` and `businessSpacesHero`.
- `deno test` (owner-provision-business): 224 passed. `check.sh`: passed. `npm run lint` and `npm run build`: passed.
- Browser, on the local stand-in with test data: 21 end-to-end checks pass. They cover search, industry chips (mouse and keyboard), Needs you chips on and off, stage, plan, sort, clear, opening a business, the Manage menu, Continue setup, creating a draft and the cancellation step.
- Renders at 1440, 768 and 375 px have no sideways scroll; also checked in the Glass theme and before the migration (the fallback).
- A fresh whole-branch review found two Important issues, and I promoted five Minor ones. All seven are fixed, each with a test that failed first.
- Deferred minors:
  - a code comment about older servers;
  - the 600 px card breakpoint (as before);
  - an invitation tiebreak on identical timestamps.

## Production impact

None until the owner approves each step. Order (`NN-4`):

1. Apply `sql/zella_industry_identity.sql` (from #163).
2. Apply `sql/zella_admin_industry_reads.sql` (from #163).
3. Apply `sql/zella_admin_businesses_page.sql`.
4. Deploy `owner-provision-business`. Its `identity` selects need step 1.
5. Deploy the web app.

The web app works before step 3: it uses the old list path.

## Rollback

- `sql/rollback/zella_admin_businesses_page_rollback.sql` drops the function. It refuses on drift, and no data changes. The list then falls back on its own.
- Web and edge: redeploy the previous build.

## Rule IDs

`NN-6`, `SEC-5`, `SEC-6`, `SEC-9`, `TEN-7`, `DB-1`, `DB-2`, `DB-3`, `DB-4`, `DB-6`, `SCL-1`, `BIZ-5`, `UX-1`, `UX-14`, `UX-17`, `UX-21`, `REL-5`

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
