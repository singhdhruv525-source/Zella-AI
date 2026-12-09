# Zella Voice CRM redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Phase 0 (feature map) and Phase 1 (foundation and its owner-approved mock-ups) of the CRM redesign; batches 1 to 6 are outlined here and each gets its own plan once its mock-up is approved.

**Architecture:** Pure helpers in `web/src/navigation/` and `web/src/` decide the menu, the industry words and what each industry sees; they are unit tested over all 28 industry configurations. Lively building blocks are React components in `web/src/ui/` styled only with tokens in `components.css`. The dev preview (`/app/preview`) gains an industry switch so every screen can be screenshotted per industry with no database.

**Tech Stack:** React and Vite (`web/`), Node's test runner (`node --test`), Playwright with the pre-installed Chromium, UXKIN references for phone layouts, Postgres functions as the source of truth (read only here).

**Spec:** `docs/superpowers/specs/2026-12-09-crm-redesign-design.md` (approved by the owner, 9 Dec 2026).

## Global Constraints

- Colours, type and spacing only from `web/src/styles/tokens.css`; a new token needs the owner's approval and a `DESIGN_SYSTEM.md` change in the same pull request.
- Writing guide (`docs/DESIGN_SYSTEM.md`): sentence case; no dashes or hyphens in text except the owner's billing words; US spelling ("inquiry", "canceled", "color"); "and", not "&"; "AI receptionist", never "assistant"; "Zella Voice" in full; "Try again" for a failed load; a figure that didn't load is a small note, never a big "Not available".
- Playful words only in CRM success toasts and notifications; never in money, error, urgent, service or security text.
- Every screen works at 360 px and 1280 px+ with no sideways page scroll (`UX-21`); phone targets at least 44 by 44; the phone layout puts Today, Callbacks, Inbox and Calendar first (`UX-24`).
- Every visible change has an owner-approved mock-up before it is built (D-227); phone layouts cite their UXKIN references in the pull request (D-82).
- No authorization, tenant or database rule changes; screens read what existing functions return. A screen element with no backing feature is not drawn.
- Nothing shown to an industry that the industry's capabilities, modules or records don't include.
- Commits end with exactly `Claude-Session: https://claude.ai/code/session_013Va58JdJpyGbAfXAEmDqgK`; no model names anywhere.
- Every pull request: CodeAnt zero findings, no unresolved threads, targets main, merges cleanly; the owner merges.

## Review Focus

1. **An industry with no configuration** (`configured: false`, empty terminology): every label falls back to the generic word, and no page from a capability the business lacks appears. Test in Task 3 and Task 4.
2. **A business override of a word** (`businesses.terminology_overrides`) wins over the industry word everywhere, including plural forms. Test in Task 3.
3. **A role with no access to a page** (viewer, staff) never sees its menu entry or its group heading, and a group with no entries is not drawn. Test in Task 4.
4. **A figure that failed to load** in a summary tile shows the small "didn't load" note with Try again, never 0 and never a big "Not available". Test in Task 5.
5. **Reduced motion** turns the building blocks' motion off entirely. Test in Task 5.

---

## Phase 0: feature map

### Task 1: The feature map document

**Files:**
- Create: `docs/superpowers/specs/crm-feature-map.md`
- Create: `tests/crm_feature_map/map_test.mjs`

**Interfaces:**
- Produces: a markdown table with columns `Current page | Route or settings path | Reads | Writes | Roles | Capability or module | Industries | New group | New home | Status`, one row per `NAV_ITEMS` entry (children included) in `web/src/navigation/navConfig.js` and per settings page in `web/src/BusinessSettings.jsx` (the `page("<key>", "<title>"` calls). `Status` is one of `keep`, `merge`, `move`, `remove`, `gap`.

- [ ] **Step 1: Write the failing test** `tests/crm_feature_map/map_test.mjs` (node:test): it reads `navConfig.js` and `BusinessSettings.jsx` as text, extracts every nav `id:` and every settings `page("key", "Title"` pair, reads the map, and asserts each id and each `section/key` appears in exactly one row, and that every row's `Status` is one of the five values.
- [ ] **Step 2: Run** `node --test tests/crm_feature_map/map_test.mjs` from the repo root. Expected: FAIL (map file missing).
- [ ] **Step 3: Write the map.** For each row, `Reads`/`Writes` name the `supabase.from("<table>")` and `supabase.rpc("<fn>")` calls in that page's component (grep the component file), and the edge function if any. `New group` and `New home` come from the spec's table "Where every current page goes". A row whose spec home has no backing feature gets `Status: gap` and the note "not built: separate request".
- [ ] **Step 4: Add the industry section**: one row per industry (28, from `industries` in `docs/BACKEND_SCHEMA.md` seed data or the presets file) with its customer, booking, job and staff words, record types, capabilities on and optional, and the copying record types the review lists for removal.
- [ ] **Step 5: Run the test.** Expected: PASS.
- [ ] **Step 6: Commit** `docs: CRM feature map (phase 0)`.

---

## Phase 1: foundation

### Task 2: Dev preview per industry

**Files:**
- Create: `web/src/preview/previewIndustries.js`
- Modify: `web/src/BusinessApp.jsx:908-950` (the `PREVIEW_WORKSPACE`, `PREVIEW_NAV`, `Preview`)
- Test: `web/tests/previewIndustries.test.mjs`

**Interfaces:**
- Produces: `PREVIEW_INDUSTRIES: Record<slug, { workspace, nav }>` for `dental`, `hvac`, `restaurant`, `beauty-salon`, each with the industry's production words (corrected to sentence case and US spelling), modules, capabilities object and record types; `previewFor(slug: string) => { workspace, nav }` falling back to `dental`.
- `Preview` reads `?industry=<slug>` from the URL. The preview stays development only (never in a production build).

- [ ] **Step 1: Failing test**: `previewFor("hvac").workspace.terminology.customer === "Customer"`, `previewFor("hvac").nav.capabilities.dispatch.enabled === true`, `previewFor("restaurant").nav.capabilities.tables.enabled === true`, `previewFor("dental").nav.capabilities.tables` is undefined or disabled, `previewFor("nope")` equals `previewFor("dental")`.
- [ ] **Step 2: Run** `cd web && node --test tests/previewIndustries.test.mjs`. Expected: FAIL.
- [ ] **Step 3: Implement** `previewIndustries.js` and wire `Preview`.
- [ ] **Step 4: Run** the test. Expected: PASS. Run `npm run build` in `web`: the production bundle contains no `previewIndustries` (check with `grep -r previewIndustries dist/ || echo absent`, expected `absent`).
- [ ] **Step 5: Commit** `feat(preview): dev preview per industry`.

### Task 3: Industry words layer

**Files:**
- Modify: `web/src/businessWorkspace.js:3-12`
- Test: `web/tests/industryWords.test.mjs`

**Interfaces:**
- Produces: `FALLBACK_TERMS` gains `booking: "Appointment"`, `bookings: "Appointments"`, `lead: "Lead"`, `leads: "Leads"`, `plan: "Recurring visit"`, `plans: "Recurring visits"`. `makeTerm(workspace)(key)` returns, in order: `workspace.terminology_overrides[key]`, `workspace.terminology[key]`, `FALLBACK_TERMS[key]`, `key`. New `termSentence(term)(key) => string` returns the word in sentence case for mid-sentence use (first letter lower unless the word starts with an all-capital acronym such as "HVAC").
- Consumed by: Tasks 4, 6 and every batch.

- [ ] **Step 1: Failing tests**: override wins (`terminology_overrides.customer = "Client"` beats `terminology.customer = "Patient"`); missing key falls back (`makeTerm({})("bookings") === "Appointments"`); `termSentence(makeTerm({terminology:{job:"HVAC job"}}))("job") === "HVAC job"`; `termSentence(makeTerm({terminology:{booking:"Reservation"}}))("booking") === "reservation"`; empty workspace never returns `undefined`.
- [ ] **Step 2: Run** `cd web && node --test tests/industryWords.test.mjs`. Expected: FAIL.
- [ ] **Step 3: Implement** in `businessWorkspace.js`.
- [ ] **Step 4: Run** the test and the whole web suite (`node --test tests/`). Expected: all PASS.
- [ ] **Step 5: Commit** `feat(words): industry words layer`.

### Task 4: The new menu model

**Files:**
- Create: `web/src/navigation/navGroups.js`
- Modify: `web/src/navigation/navConfig.js` (keep `buildNavigation`'s four checks; add `buildGroupedNavigation`)
- Test: `web/tests/navGroups.test.mjs`

**Interfaces:**
- Produces: `NEW_GROUPS = [{id:"today"},{id:"customers"},{id:"inbox"},{id:"receptionist"},{id:"team"}]` with labels "Today", "Customers", "Inbox", "Receptionist and growth", "Team and settings"; `PAGE_HOME: Record<navItemId, {group, label?: (term)=>string}>` from the feature map's `New home` column; `buildGroupedNavigation(access, term) => [{id, label, items}]` using the same `allowed` checks as `buildNavigation`, dropping empty groups. Phase 1 ships this model and its tests only; the live menu switches per batch (spec: rollout batch by batch).
- Consumes: `makeTerm` (Task 3), the map (Task 1).

- [ ] **Step 1: Failing tests**, run for every one of the 28 industry configurations in a fixture `web/tests/fixtures/industries.json` (slug, capabilities on/optional, words, record types: copied from the feature map): no item whose capability is off appears; `tables` appears only for restaurant; `dispatch` only where dispatch is on; a viewer never sees `access`, `approvals`, `security`, `failed`, `spam`; no group is returned with zero items; Calendar's label stays "Calendar" (owner decision 3, phone navigation) while its page title uses `term("bookings")`.
- [ ] **Step 2: Run** `cd web && node --test tests/navGroups.test.mjs`. Expected: FAIL.
- [ ] **Step 3: Implement** `navGroups.js` and `buildGroupedNavigation`.
- [ ] **Step 4: Run** the test and the existing `tests/phoneNavigation*.test.mjs` (the phone tab rule must be unchanged). Expected: all PASS.
- [ ] **Step 5: Commit** `feat(nav): grouped menu model`.

### Task 5: Lively building blocks

**Files:**
- Create: `web/src/ui/SummaryTile.jsx`, `web/src/ui/StatusBadge.jsx`, `web/src/ui/EmptyState.jsx`, `web/src/ui/PageHeader.jsx`, `web/src/ui/ChangeStrip.jsx`, `web/src/ui/blocksLogic.js`, `web/src/ui/blocks.css`
- Modify: `web/src/main.jsx` (load `blocks.css` before `phone-nav.css`), `docs/DESIGN_SYSTEM.md` (a "CRM building blocks" section)
- Test: `web/tests/blocksLogic.test.mjs`

**Interfaces:**
- Produces: `tileState({value, previous, loaded, error}) => {kind: "value"|"zero"|"missing", text, trend: "up"|"down"|"flat"|null}`; `badgeTone(status) => "success"|"warning"|"danger"|"neutral"|"live"`; components `SummaryTile({label, state, onRetry, icon})`, `StatusBadge({status, children})`, `EmptyState({title, body, action})`, `PageHeader({eyebrow, title, description, actions})`, `ChangeStrip({items})`. Motion uses the existing `motion.css` classes and is off under `prefers-reduced-motion`.

- [ ] **Step 1: Failing tests**: `tileState({loaded:false, error:true}).kind === "missing"` and its `text` is "Didn't load"; `tileState({value:0, loaded:true}).kind === "zero"` with text "0"; `tileState({value:12, previous:8, loaded:true}).trend === "up"`; `previous` absent gives `trend: null` (no invented trend); `badgeTone("Paused for payment") === "warning"`; `badgeTone("unknown") === "neutral"`; `blocks.css` contains no hex colour, rgb or px font size outside a `var(--...)` (regex over the file); `blocks.css` has a `@media (prefers-reduced-motion: reduce)` block that sets `animation: none`.
- [ ] **Step 2: Run** `cd web && node --test tests/blocksLogic.test.mjs`. Expected: FAIL.
- [ ] **Step 3: Implement** the logic, components and CSS; document each block (props, states, phone behaviour) in `DESIGN_SYSTEM.md`.
- [ ] **Step 4: Run** the test, `npm run lint` and `npm run build`. Expected: PASS, no new lint findings.
- [ ] **Step 5: Commit** `feat(ui): CRM building blocks`.

### Task 6: Stored words migration (separate pull request, applying needs the owner)

**Files:**
- Create: `sql/zella_industry_words_sentence_case.sql`, `sql/rollback/zella_industry_words_sentence_case_rollback.sql`, `tests/industry_words/run.sh`
- Modify: `docs/admin/deploy-order.txt`, `docs/admin/DEPLOY_ORDER.md`, `docs/SCHEMA_STATUS.md`, `docs/MEMORY.md`

**Interfaces:**
- Produces: `industry_configurations.terminology` values in sentence case (acronyms kept), US spelling ("Inquiries", "Enrollments", "Color cards"), and the review's job-word replacements (childcare Enrollment, insurance Policy request, landscaping and pet care Visit, pest control and spa Treatment, photography Shoot, property management Maintenance request); `industry_crm_presets` record-type names likewise. Version guard: md5 of the current terminology and preset JSON; refuses `VERSION_MISMATCH` if they changed. Archives the old JSON; the rollback restores it exactly.

- [ ] **Step 1: Failing test** in `tests/industry_words/run.sh` on the isolated PG16 (socket `/var/lib/postgresql/zella-sec`, port 55433, run-unique names): after apply, no terminology value matches `[A-Z][a-z]+ [A-Z]` except acronym starts; no value contains "Enquir", "Enrolment" or "Colour"; rollback restores the md5 exactly; a second apply changes nothing; a changed preset refuses `VERSION_MISMATCH`.
- [ ] **Step 2: Run** it. Expected: FAIL.
- [ ] **Step 3: Implement** the migration (one transaction, schema lock, `lock_timeout '2s'`) and the exact rollback; `python3 sql/rollback/validate.py --migration` passes on both.
- [ ] **Step 4: Run** twice. Expected: PASS both times.
- [ ] **Step 5: Commit** `feat(sql): industry words in sentence case and US spelling`.

### Task 7: Phase 1 mock-up set for the owner

**Files:**
- Create: `docs/superpowers/mockups/phase1/README.md` only. There is no standalone mock-up page: the mock-ups are the real CRM shell and React building blocks in the development preview, so what the owner approves is what the app renders (revised 9 Dec 2026 after the owner's review; the first standalone HTML set and its `/app/mockup` route were deleted)
- Create: `scratchpad` screenshots (not committed) via `scripts/mockup-shots.cjs` in the scratchpad

**Interfaces:**
- Consumes: Tasks 2 to 5.
- Produces: for dental, HVAC, restaurant and beauty salon, at 1280 and 360: the new menu (desktop sidebar and phone bottom bar plus side panel) and the Today page drawn with the building blocks and the corrected industry words; a sheet of the building blocks in every state (value, zero, missing; each badge tone; empty state). The README names the UXKIN references used for each phone layout (from `find_ui_references` and `get_journey`, studied as patterns only).

- [ ] **Step 1: Pull UXKIN references** for a phone CRM home, a bottom tab bar with a side panel, and a summary tile row; record their titles and links in the README.
- [ ] **Step 2: Open the mock-ups** in the dev preview with the new menu switched on: `/app/preview?industry=<slug>&menu=new` (without `menu=new` the preview shows the current menu). Parts later batches build are not drawn; the README lists them.
- [ ] **Step 3: Screenshot** each industry at 1280 by 900 and 360 by 800 (`UX-21`'s phone width; `deviceScaleFactor: 2`) with Playwright and the pre-installed Chromium; check no sideways scroll at either width (`document.documentElement.scrollWidth <= innerWidth`).
- [ ] **Step 4: Publish** the screenshots and the block sheet to the owner as one page for approval (D-227). Building the live menu waits for that approval.
- [ ] **Step 5: Commit** the mock-up source and README `docs: phase 1 mock-ups`.

### Task 8: Review of phase 1 and pull request

- [ ] **Step 1:** Code review of the branch diff against the spec and this plan (a fresh reviewer): no authorization change, no invented data, tokens only, writing guide.
- [ ] **Step 2:** Accessibility pass on the building blocks: contrast in the Zella Voice, Classic and Glass themes; focus rings; 44px targets; screen reader labels (the `design:accessibility-review` checklist).
- [ ] **Step 3:** `cd web && node --test tests/ && npm run lint && npm run build`. Expected: all pass.
- [ ] **Step 4:** Open the pull request (phase 0 and phase 1 code; Task 6 as its own pull request), update `docs/PRODUCT.md` (no visible change yet), `docs/ARCHITECTURE.md` (menu model), `docs/MEMORY.md`; request CodeAnt; fix until zero findings.

---

## Batches 1 to 6 (outline: each gets its own plan after its mock-up is approved)

Each batch: confirm its rows in the feature map; mock-up per industry at 1280 and 360 with UXKIN references; owner approval; build with red tests first for every helper; move its pages into the grouped menu and redirect their old routes (`/app/<old>` to the new page with the same item selected); review (code, screenshots for dental, HVAC, restaurant and salon, Classic and Glass contrast, accessibility, writing); CodeAnt zero findings; the owner merges.

1. Today, Calendar, Inbox (Needs attention, Messages, Calls, Transcripts and Sending failed merged in), Callbacks.
2. Customers (Possible duplicates tab), Leads (the only pipeline), industry records group, Payments and invoices.
3. Jobs (Dispatch) and plans (Recurring visits), Tables, Check ins, Waitlist, Follow ups (Tasks and Follow through merged).
4. AI receptionist status and test, Questions to answer, Automations, Reviews, Reports with Lead sources.
5. Team with Scorecards, Integrations, Settings home.
6. Settings sections, about 60 pages.
