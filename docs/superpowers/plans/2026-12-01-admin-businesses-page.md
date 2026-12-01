# Admin Businesses page on industry spaces: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Restyle the admin Businesses list, the business page and the create wizard in the "industry spaces" language.
The list is served by one database function that stays fast at 1,000+ businesses.

**Architecture:**
- **List read:** a new security definer function, `zella_admin_businesses_page(p jsonb)`. In one query it does what
  `businesses.ts` now does across many reads: search, filters, sort, page, owner (with email from `auth.users`),
  saved plan, subscription, problems, last call and statistics.
- **Browser:** calls the function with the admin's own session through `rpc` (`NN-6`: the database decides). When the
  function is missing (an older server), it falls back to the existing edge action `businesses_list`, which keeps its
  own legacy fallback. So the page works before and after the migration (`DB-6`, expand then contract).
- **Screens:** they reuse the Task 3 and 4 parts of the Overview plan (`web/src/admin/spaces/`).

**Tech Stack:** Postgres 16 (plpgsql), Supabase RPC, React 19 with Vite, Deno edge function, node:test, shell SQL tests
on the isolated server.

**Spec:** `docs/superpowers/specs/2026-12-01-admin-redesign-design.md` (§5.2, §5.3, §7 item 2, §8).

**Owner decisions (1 Dec 2026):**
1. One database function for the list. It is one request, with a target under 150 ms at 1,000+ businesses.
2. Dense rows with industry color: an industry filter as colored chips, and Needs you chips for this page in place of
   the four number cards.

**Branch:** `claude/admin-spaces-businesses` from `claude/admin-spaces`. It is stacked; one pull request (`REL-5`).

## Global Constraints

- **Words:** "Zella Voice" in full; American English; sentence case; no serial comma; no hyphenated phrases or long
  dashes in product text (`npm run lint` runs `check-dashes`). Every new string goes through
  `writing-skills:microsoft-style`, then `writing-skills:de-ai`, then the house rules.
- **Styles:** colors only from tokens or an industry's identity (`UX-13`). New classes use the `sp-` prefix in
  `web/src/admin/spaces/spaces.css`, and the class uniqueness test in `spacesParts.test.mjs` must stay green.
- **Status words:** status always has a word next to its color (`UX-14`). Live is the stage "live", the same definition
  as `stageOf` (`ARC-7`).
- **States:** no fake zero. Loading, empty, error, stale and no permission are each said in words (`UX-1`).
- **Database:** isolated server only (`QA-1`). The migration is md5 guarded, safe to run twice, and has an exact
  rollback (`DB-1` to `DB-4`). It is applied to production only with the owner's approval (`NN-4`).
- **Security:** the function starts with `zella_admin_require('businesses.view')`, pins `search_path`, and is revoked
  from public and anon (`SEC-5`, `SEC-6`). It returns no field the edge action doesn't already return to
  `businesses.view`, plus industry identity.
- **Pages:** page sizes are 25, 50 and 100; the page number is clamped (`SCL-1`).
- **Order:** a `business_id` tiebreak keeps every sort stable.

## Review Focus

1. **More than 100 owners.** Every owner shows its email; the old 100 cap is gone. Test: Task 1, a business whose
   owner is the 150th active owner shows the email.
2. **The function isn't applied yet.** The list still loads through the edge action, with no error banner. Test:
   Task 2, the fallback on PGRST202 or "could not find the function".
3. **Search typed as a phone number** ("(555) 010-0100"). It matches on digits, as today. Test: Task 1.
4. **A canceled business.** It has stage "cancelled" and no problems, and doesn't count in "With a problem". Test:
   Task 1.
5. **Phone width (375 px).** Rows become stacked cards with no sideways scroll; the industry chips scroll inside their
   own row. Test: Task 3 render.

---

### Task 1: `zella_admin_businesses_page`, one read for the list

**Files:**
- Create: `sql/zella_admin_businesses_page.sql`
- Create: `sql/rollback/zella_admin_businesses_page_rollback.sql`
- Create: `tests/admin_businesses_page/run.sh` (behavior and roles)
- Create: `tests/admin_businesses_page/scale.sh` (budget)
- Modify: `docs/SCHEMA_STATUS.md` (row "built, not applied")

**Interfaces:**
- **Consumes:** `industries.identity` (`zella_industry_identity.sql`); `zella_admin_require` and `zella_admin_can`.
- **Produces:** `public.zella_admin_businesses_page(p jsonb) returns jsonb`, with the same shape `readList` in
  `web/src/businessList.js` reads today:

  ```
  { total, page, size, sort, unavailable: [],
    industries: [{ id, name, is_active, identity, businesses }],   -- businesses: count not canceled, for the chips
    stats: { totalBusinesses, live, activeWorkspaces, pendingInvitations, withProblems, drafts },
    rows: [{ id, name, industry_id, industry_name, identity, phone, timezone, onboarding_status, is_active, created_at,
             suspended_at, cancel_at, cancelled_at, stage, cancelling, setupDone,
             owner: { name, email, status, expired } | null,
             plan: { tier, version, billing_interval } | null, subscription: { status } | null,
             problems: { count, items: [{ kind, title, severity }] (at most 3) }, lastCallAt }] }
  ```

  - `p` keys: `q`, `industryId`, `stage`, `plan`, `problem`, `sort`, `page` and `size`, with the values and limits of
    `parseQuery` in `businesses.ts`. An unknown value falls back to its default, as there.
  - `stats.live` is new: stage live. `stats.drafts` is new: stage draft.

- [ ] **Step 1: Write the failing tests.**
  - `run.sh` builds `zt_admin_businesses_page` with `tests/lib/build_live.sh` and loads the reference industries. It
    applies the industry identity file, then this file.
  - Apply and rollback: apply, apply again, roll back, roll back again, apply again. Then drift: VERSION_MISMATCH on
    apply and ROLLBACK_DRIFT on rollback.
  - **Stage:** one business per stage: draft, complete (`testing` and `ready`), live, paused, failed, suspended,
    cancelled, and cancelling (`cancel_at` set).
  - **Owner:**
    - An active owner member wins over an invitation, and shows `status: "accepted"` with the email from
      `auth.users`.
    - The invited name is kept when the invitation email matches the member's email, ignoring case.
    - Otherwise the newest invitation that isn't revoked is used.
    - `expired` is true for status `expired`, and for `sent` or `pending` past `expires_at`.
  - **More than 100 owners:** 150 businesses each with an active owner. The 150th owner's row shows its email.
  - **Plan:** the highest version wins.
  - **Problems:** the same rules as `problemsOf`:
    - Alerts that are open or acknowledged, warning or urgent, one per kind; `integration_disconnected` counts as
      `integration_error`; urgent first.
    - Plus a failed or expired invitation, a failing integration ("2 integrations aren't working" for two) and failed
      setup.
    - A canceled business has 0 problems.
  - **Filters:** each filter alone, and industry with stage combined. `problem: true`.
  - **Search:** by name, phone, industry name, owner name and owner email, ignoring case. A phone typed as
    "(555) 010-0100" matches on digits; fewer than 3 digits never match.
  - **Sorts:** `newest`, `oldest`, `name` (case-insensitive) and `problems` (count, then urgent, then newest). All are
    stable.
  - **Pages:** size 25, 50 or 100 (anything else is 25). A page past the end returns the last page. `total` is exact.
  - **Stats:** across all businesses, not the filtered set. `withProblems` doesn't count canceled businesses.
  - **Last call:** the newest call's `created_at` for each row on the page, null when none.
  - **Roles:** a signed-in user who isn't an admin gets NOT_ALLOWED. anon can't execute.
- [ ] **Step 2: Run it.** `bash tests/admin_businesses_page/run.sh`. Expected: fails at "applies" (file missing).
- [ ] **Step 3: Implement the migration.**
  - Shape: one statement built from CTEs over `businesses` (not canceled ones excluded only from the stats that say
    so), as follows:
    - joined with `industries`;
    - a lateral subquery for the oldest active owner member, joined with `auth.users` for the email;
    - `distinct on` for the newest invitation that isn't revoked;
    - `distinct on` for the highest plan version;
    - grouped alerts and failing integrations.
  - Filter, sort, count and page in SQL. Look up the last call only for the page's rows through
    `calls_business_created_idx`.
  - Guard by md5 like `zella_admin_industry_reads.sql`. The header follows `DB-1`.
  - Add an index only if the scale test needs one.
- [ ] **Step 4: Run it.** Expected: `0 failed`.
- [ ] **Step 5: Scale.** `scale.sh` loads 1,000 businesses, 1,000 owners, 300,000 calls and 2,000 alerts, then times
  four calls: the first page, a search, the problems sort, and the industry and stage filter. Budget: 150 ms each.
  Expected: every call passes.
- [ ] **Step 6: Commit** (`sql/`, `tests/admin_businesses_page/`, `docs/SCHEMA_STATUS.md`).

### Task 2: the list reads the function, with a fallback

**Files:**
- Modify: `web/src/BusinessesPage.jsx` (`useBusinessList` load)
- Modify: `web/src/businessList.js` (`readList` accepts `identity`, `stats.live` and `stats.drafts`;
  `functionMissing(error)`)
- Test: `web/tests/businessesList.test.mjs` (extend)

**Interfaces:**
- **Consumes:** Task 1's answer shape.
- **Produces:**
  - `functionMissing(error): boolean`: true for PGRST202 or a message matching `could not find the function`.
  - `useBusinessList` loads `rpc("zella_admin_businesses_page", { p: listRequest(...) })`. On
    `functionMissing`, it falls back to `callOwnerFunction("businesses_list", ...)` and its legacy path as today.

- [ ] **Step 1: Write the tests.**
  - `functionMissing` is true for `{ code: "PGRST202" }` and for the message "Could not find the function
    public.zella_admin_businesses_page", and false for NOT_ALLOWED.
  - `readList` keeps `identity` on rows and `industries`, and reads `stats.live` and `stats.drafts` as numbers or null.
  - Source contract: `BusinessesPage.jsx` calls `rpc("zella_admin_businesses_page"` and still calls
    `callOwnerFunction("businesses_list"` only after `functionMissing`.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.**
  - The `rpc` error path must keep the PostgREST code. `rpc` in `adminOps.jsx` sets `e.code`, but it rewrites the
    message, so `functionMissing` checks `e.code` first.
- [ ] **Step 4: Run all checks.** All unit tests, `npm run lint` and `npm run build`. Expected: pass.
- [ ] **Step 5: Commit.**

### Task 3: the list in the industry spaces language

**Files:**
- Modify: `web/src/BusinessesPage.jsx` (header, summary, chips, rows)
- Create: `web/src/admin/spaces/IndustryFilterChips.jsx`
- Modify: `web/src/admin/spaces/spaces.css`
- Modify: `web/src/OwnerPages.css` (remove rules the list no longer uses)
- Test: `web/tests/businessesSpaces.test.mjs`
- Keep green: `businessesList`, `businessTabs` and `adminSmallFixes`.

**Interfaces:**
- **Consumes:** `IndustryBadge`, `LiveLight`, `NeedsChips` and `identityOf` (Overview plan Task 3 and 4); Task 2's list
  state.
- **Produces:** `IndustryFilterChips({ industries, value, onChange, total })`. It renders "All N" plus one chip per
  industry that has businesses, each with its badge color and count. It is a radio group (`role="radiogroup"`, arrow
  keys move the selection, `aria-checked`) that scrolls inside its own row.

- [ ] **Step 1: Write the tests (source contract plus pure helpers).**
  - **Page top:**
    - The page has one primary action, "Create business".
    - The summary line comes from `stats`: "16 businesses, 12 live." A count that isn't available is left out.
    - The four `Metric` cards are gone.
  - **Needs you for this page** (`NeedsChips`), each chip setting a filter:
    - "Drafts to finish" (stage draft);
    - "With a problem" (problem filter);
    - "Owner invitations waiting" (`pendingInvitations`, no filter; it opens People only from a row).

    A chip with count 0 isn't shown.
  - **Filters:** the industry filter is `<IndustryFilterChips`; the industry `<select>` is removed. Stage, plan, sort
    and "Has a problem" stay.
  - **Rows:**
    - Each row shows `<IndustryBadge` and `<LiveLight live={b.stage === "live"}` with the stage word.
    - The owner, plan, last call and problems cells and the row actions are kept (`rowActions`).
    - Below 700 px, rows are stacked cards.
  - **Footer:** "Showing 1 to 25 of 1,000" with page controls, which are kept.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Checks.** All unit tests, lint and build. Then render `/businesses` on the stand-in (`zella_ui`, Task 1
  applied) at 1440, 768 and 375 px. Also render it before Task 1 is applied (the fallback) and in the Glass theme.
  Expected: no console errors and no sideways scroll.
- [ ] **Step 5: Commit.**

### Task 4: the business page hero and the wizard in the language

**Files:**
- Modify: `web/src/BusinessDetails.jsx` (hero: `bd-badge` becomes the industry's tint band with its art; live light
  in the stage line)
- Modify: `web/supabase/functions/owner-provision-business/index.ts` (the industry that `business_detail` reads and
  the `dashboard_data` industries both gain `identity`)
- Modify: `web/src/CreateBusinessWizard.jsx` (step bar restyle; after an industry is chosen, an `IndustryBadge` and its
  name show next to the select)
- Test: `web/tests/businessSpacesHero.test.mjs`; keep `businessVitals`, `businessTabs` and
  `businessPageManage` green; deno tests for the two selects.

**Interfaces:**
- **Consumes:** `IndustryArt`, `IndustryBadge`, `LiveLight` and `identityOf`.
- **Produces:** no new interface.

- [ ] **Step 1: Write the tests.**
  - The hero renders `<IndustryArt` with `identityOf(` from the business's industry, and
    `<LiveLight live={...stage === "live"}`.
  - The vitals tiles and the Manage menu are unchanged.
  - The wizard renders `<IndustryBadge` for the chosen industry.
  - In the deno tests, the `business_detail` industry select and the `dashboard_data` industries select include
    `identity`.
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Checks.** Unit tests, `deno test`, `check.sh`, lint and build. Render a business page and
  `/businesses/new` at three sizes.
- [ ] **Step 5: Commit.**

### Task 5: review, wording, screenshots, pull request

- [ ] **Step 1:** Dashboard Design review on the renders; fix the must-fix findings.
- [ ] **Step 2:** Every new string goes through `microsoft-style`, then `de-ai`, then the house rules.
- [ ] **Step 3:** Try every action on the three screens end to end on the stand-in:
  - search, each filter, each sort and the pages;
  - open a business, Continue setup and the Manage menu items;
  - create a draft.
- [ ] **Step 4:** Send before and after screenshots to the owner.
- [ ] **Step 5:** Push and open one PR stacked on `claude/admin-spaces`, with purpose, tests, impact, rollback and rule
  IDs. Deployment order: migration first, then the edge function, then the web app. The web app works without the
  migration through the fallback.
