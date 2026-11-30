# Admin "industry spaces": shared parts and Overview, implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the "industry spaces" design language and rebuild the admin Overview on it, with every number coming
from the database.

**Architecture:**
- Industry identity (tint, deep, ink, art) is configuration on `public.industries`:
  - it is saved through a database function that checks contrast;
  - the page reads it, and there are no per-industry code paths.
- Two new read-only database functions feed the industry cards and "Happening now".
- The React parts live in one folder and are reused by every later page.

**Tech Stack:**
- React 19 and Vite (`web/`);
- Postgres functions (`sql/`);
- Deno edge function `owner-provision-business`;
- `node --test` unit tests;
- shell database suites on `tests/lib/build_live.sh`;
- Playwright renders through the local stand-in (`tests/browser/local-backend.mjs`).

**Spec:** `docs/superpowers/specs/2026-12-01-admin-redesign-design.md` (approved 1 Dec 2026).
**Branch:** `claude/admin-spaces`, created from `claude/admin-businesses` (stacked on #160 and #162).

## Global Constraints

- **Theme:** Zella Voice tokens only (`UX-13`).
  - Coral only for live or selected; midnight for actions.
  - Classic and Glass still resolve every token (`UX-16`).
- **Wording:**
  - "Zella Voice" in full;
  - American English;
  - no serial comma;
  - no hyphenated phrases or long dashes (`npm run lint` runs `check-dashes`);
  - sentence case.
  - Every visible string passes the writing plugin (`writing-skills:microsoft-style`, then `writing-skills:de-ai`).
- **Truth:**
  - no number shown that the server didn't send;
  - "Not available" for failed reads, never 0 (`UX-1`);
  - example data never ships.
- **Accessibility:**
  - status always has a word (`UX-14`);
  - glow animation off under `prefers-reduced-motion` (`UX-19`);
  - 360 px and 1280 px+ with no sideways scroll (`UX-21`).
- **Database:**
  - each migration is new, idempotent and version-guarded, with a tested rollback (`DB-1` to `DB-4`);
  - tests run only on `tests/lib/build_live.sh` copies (`QA-1`);
  - each migration is marked "built, not applied" in `docs/SCHEMA_STATUS.md`.
- **Edge:**
  - only reads and translations change; rules live in SQL (`NN-6`, `ARC-3`);
  - new audit action names go in `web/supabase/functions/_shared/catalog.json` (the drift test enforces it).
- **Live** means the business stage `live` (`stageOf` in `owner-provision-business/businesses.ts`).
- **"Calls today"** is counted in each business's own time zone (`DB-10`).

## Review Focus

1. **An industry with no identity saved yet.** The card and badge use the default identity, never a blank or broken
   colour. Test: Task 3, `identityOf(null)`.
2. **An admin role without `businesses.manage` or `telephony.manage`.** Industry "needs you" counts and the chips hide
   kinds that role may not see, and cards never show a count the role couldn't open. Test: Task 2, per-role SQL check.
3. **The attention or summary read fails (function not applied yet).** The Overview still renders, says "needs the
   latest Zella Voice update" in that panel, and shows no zero. Test: Task 6, the stand-in run before the migration.
4. **A business without a time zone.** It counts calls in UTC, not dropped and not an error. Test: Task 2.
5. **Glass theme.** Industry art panels stay light and readable; the text outside them follows theme tokens. Test:
   Task 6 render with Glass selected.

---

### Task 1: Industry identity column, contrast check and save function

**Files:**
- Create: `sql/zella_industry_identity.sql`
- Create: `sql/rollback/zella_industry_identity_rollback.sql`
- Create: `tests/industry_identity/run.sh`
- Modify:
  - `web/supabase/functions/_shared/catalog.json` (audit action);
  - `docs/SCHEMA_STATUS.md` (row "built, not applied").

**Interfaces:**
- **Produces:**
  - Column `public.industries.identity jsonb not null default
    '{"tint":"#F1EFEA","deep":"#C9C5BC","ink":"#3B3F4C","art":"generic"}'`, with a check constraint
    `industries_identity_shape`:
    - keys exactly `tint`, `deep`, `ink` and `art`;
    - the three colours match `^#[0-9A-Fa-f]{6}$`;
    - `art` is one of the keys listed in Task 3.
  - `public.zella_contrast_ratio(p_a text, p_b text) returns numeric`: WCAG 2.2 relative-luminance ratio, rounded to 2
    places. Immutable; granted to `authenticated` and `service_role`.
  - `public.zella_admin_industry_identity_save(p_industry_id uuid, p_identity jsonb) returns jsonb`:
    - checks the caller with `zella_admin_require('platform.configure')`;
    - raises `CONTRAST_TOO_LOW` when `zella_contrast_ratio(ink, tint) < 4.5`, `INVALID_IDENTITY` when the shape fails,
      and `NOT_FOUND` for an unknown industry;
    - writes the audit row with `zella_admin_audit('industry.identity_updated', 'industry', id, null, old, new)`;
    - returns `{"identity": …, "changed": bool}`.
  - Seed: all 28 slugs (`automotive` … `travel`; the full list is in `tests/fixtures/reference_config.sql`) get an
    identity whose ink on tint passes 4.5:1. The exact tints are the builder's call within the theme.

- [ ] **Step 1: Write `tests/industry_identity/run.sh`**
  Follow `tests/admin_attention/run.sh`: build with `tests/lib/build_live.sh zt_industry_identity`. Its checks:
  - applies; applies again unchanged; rollback removes the column and functions; rollback twice; re-apply;
  - drift: another `zella_admin_industry_identity_save` body gives VERSION_MISMATCH and ROLLBACK_DRIFT, and nothing
    changes;
  - `zella_contrast_ratio('#000000','#FFFFFF') = 21.00` and `zella_contrast_ratio('#777777','#FFFFFF') = 4.48`;
  - all 28 seeded industries have ink on tint of at least 4.5, and none uses the default;
  - save as `zella_owner` with a passing identity returns `changed: true` and writes one `industry.identity_updated`
    audit row;
  - save with ink `#BBBBBB` on tint `#FFFFFF` raises `CONTRAST_TOO_LOW`, and the row is unchanged;
  - save with an `art` outside the list raises `INVALID_IDENTITY`;
  - `security_admin` (no `platform.configure`) gets `NOT_ALLOWED`; `anon` cannot execute.
- [ ] **Step 2: Run it.** Run `bash tests/industry_identity/run.sh`. Expected: FAIL at "applies" (file missing).
- [ ] **Step 3: Write the migration and rollback.** Use the guarded pattern of `sql/zella_admin_attention.sql`:
  - pin each new function's md5 after the first apply;
  - add the column with `add column if not exists`;
  - drop the column only in the rollback, and only if every row still holds a seeded or default value. Otherwise raise
    `ROLLBACK_WOULD_LOSE_EDITS`; never delete owner edits.
- [ ] **Step 4: Run it.** Run `bash tests/industry_identity/run.sh`. Expected: `0 failed`.
- [ ] **Step 5: Catalog and docs.**
  - Add `"industry.identity_updated": "Changed an industry's colors"` to `catalog.json`'s `audit_actions`.
  - Add the SCHEMA_STATUS row.
  - Run `cd web && npm run lint`. Expected: pass, with the catalog drift test clean.
- [ ] **Step 6: Commit.** Commit with message `Industry identity: colours and illustration as configuration, saved
  through a contrast check`.

### Task 2: Industry summary and "Happening now" reads

**Files:**
- Create: `sql/zella_admin_industry_reads.sql`
- Create: `sql/rollback/zella_admin_industry_reads_rollback.sql`
- Create: `tests/admin_industry_reads/run.sh`
- Modify: `docs/SCHEMA_STATUS.md`

**Interfaces:**
- **Consumes:**
  - `industries.identity` (Task 1);
  - `zella_admin_attention()` kinds and permissions (`sql/zella_admin_attention.sql`).
- **Produces:**
  - `public.zella_admin_industry_summary() returns jsonb`. It is gated by `zella_admin_require('businesses.view')`
    and returns `{ "industries": [...], "others": int }`:
    - `industries` holds one entry per industry that has at least one business not cancelled:
      `{ industry_id, name, slug, identity, businesses, live, needs_you, calls_today,
      business_list: [{ id, name, live }] }`, ordered by `needs_you` desc then name.
      `business_list` holds at most 6 entries, live first.
    - `others` is the count of active industries with no such business.
    - `needs_you` counts only business-linked items of the `zella_admin_attention()` kinds the caller may see
      (same `zella_admin_can` gates), plus businesses blocked from going live: a failed or expired owner invitation,
      an integration in error or disconnected, or `onboarding_status = 'failed'`. These are the same conditions as
      `overviewData` in `index.ts:1590-1620`.
    - `calls_today` counts calls since local midnight in `coalesce(businesses.timezone, 'UTC')`.
  - `public.zella_admin_happening_now(p_limit int default 8) returns jsonb`:
    - gated by `businesses.view`; `p_limit` is clamped to 1 to 20;
    - returns events newest first: `{ code, at, business_id, business_name, industry_slug, action }`;
    - `code` is one of `business.created`, `business.went_live`, `business.suspended`, `business.reactivated`,
      `document.uploaded`, `call.answered`, `admin.action`;
    - `admin.action` covers audit rows that have a `user_id`, with `action` holding the audit action name.
    - Sources and the exact mapping are the builder's call within these codes. Only rows that exist; never personal
      data.

- [ ] **Step 1: Write `tests/admin_industry_reads/run.sh`** (pattern as Task 1). Its checks:
  - apply, rollback and drift cycle;
  - two industries with 2 and 1 businesses and a third active one with none: `others = 1` (plus the seeded industries
    with none);
  - a live business with 2 calls today in `America/Chicago`, and one call yesterday at 23:30 local time: `calls_today
    = 2`;
  - a business with a null time zone counts in UTC;
  - one document `pending_review` on business A gives A's industry `needs_you >= 1` for `zella_owner` and 0 for
    `billing_admin`;
  - a platform incident adds nothing to any industry;
  - happening now:
    - after inserting an audit row with a user, it returns an `admin.action` with that action;
    - `p_limit = 100` returns at most 20;
    - `anon` cannot execute; a non-admin gets `NOT_ALLOWED`.
- [ ] **Step 2: Run it.** Expected: FAIL at "applies".
- [ ] **Step 3: Write the migration and rollback** (new functions only, md5-pinned).
- [ ] **Step 4: Run it.** Expected: `0 failed`.
- [ ] **Step 5: Commit.** Commit with message `Industry summary and Happening now: read only, per role, from real
  records`.

### Task 3: Industry identity and illustrations in the web app

**Files:**
- Create:
  - `web/src/admin/spaces/identity.js`
  - `web/src/admin/spaces/IndustryArt.jsx`
  - `web/tests/spacesIdentity.test.mjs`

**Interfaces:**
- **Produces:**
  - `DEFAULT_IDENTITY`: the same values as the SQL column default.
  - `ART_KEYS`: exactly `["salon","spa","dental","health","plumbing","electrical","hvac","cleaning","home",
    "landscaping","pest","vet","fitness","legal","finance","insurance","realestate","property","restaurant",
    "hospitality","travel","auto","education","childcare","photo","retail","professional","generic"]`. The SQL check
    in Task 1 uses the same list; the test compares them.
  - `identityOf(industry) => {tint,deep,ink,art}`: the industry's `identity`, or `DEFAULT_IDENTITY` when missing or
    malformed.
  - `contrastRatio(a, b) => number`: matches `zella_contrast_ratio`.
  - `<IndustryArt identity={...} label={string} />`: an `aria-hidden` SVG scene for `identity.art`. Unknown keys draw
    `generic`.

- [ ] **Step 1: Write the tests.**
  - `identityOf(null)` deep-equals `DEFAULT_IDENTITY`;
  - `identityOf({identity:{tint:"red"}})` deep-equals `DEFAULT_IDENTITY`;
  - `contrastRatio("#000000","#FFFFFF") === 21` and `contrastRatio("#777777","#FFFFFF") === 4.48`;
  - `ART_KEYS` equals the list parsed from `sql/zella_industry_identity.sql`'s check constraint.
- [ ] **Step 2: Run it.** Run `node --test web/tests/spacesIdentity.test.mjs`. Expected: FAIL (module missing).
- [ ] **Step 3: Implement `identity.js` and `IndustryArt.jsx`.** Use flat layered shapes in the identity's colours, as
  in the approved mock-up (artifact version 6), one scene per key.
- [ ] **Step 4: Run it.** Expected: PASS.
- [ ] **Step 5: Commit.**

### Task 4: Shared parts

**Files:**
- Create: `web/src/admin/spaces/`:
  - `greeting.js`
  - `GreetingBand.jsx`
  - `NeedsChips.jsx`
  - `LiveLight.jsx`
  - `happening.js`
  - `HappeningNow.jsx`
  - `IndustrySpaceCard.jsx`
  - `IndustryBadge.jsx`
  - `spaces.css`
- Test: `web/tests/spacesParts.test.mjs`

**Interfaces:**
- **Consumes:**
  - `identityOf` and `IndustryArt` (Task 3);
  - `needsYouRows` and `URGENT` (`web/src/admin/needsYou.js`);
  - the shapes of `zella_admin_industry_summary` and `zella_admin_happening_now` (Task 2).
- **Produces:**
  - `greetingFor(date: Date, timeZone: string) => "Good morning" | "Good afternoon" | "Good evening"`. The hour is
    taken in that time zone: 5 to 11:59 morning, 12 to 16:59 afternoon, otherwise evening.
  - `daySentence({live, callsToday, waiting}) => string`. Each value is a count or null; nulls are left out of the
    sentence, never shown as 0.
  - `celebrationOf(events) => string | null`: the newest `business.went_live`, or the first `call.answered` for a
    business, within 24 hours.
  - `happeningWords(event) => string`. One sentence per code:
    - `admin.action` uses `actionLabel` from `web/src/copy/auditActions.js`;
    - an unknown code reads "Something changed".
  - `<GreetingBand date timeZone live callsToday waiting events />`
  - `<NeedsChips rows />`: each chip is a link to its row's path. Urgent chips use the danger tone, with the word in
    the label.
  - `<LiveLight live label />`: always renders its label; the glow stops under reduced motion.
  - `<HappeningNow events onOpenBusiness />`
  - `<IndustrySpaceCard industry onOpenIndustry onOpenBusiness />`
  - `<IndustryBadge identity name />`
  - All styles live in `spaces.css`, using tokens only. Industry colours come in as inline CSS variables
    `--ind-tint`, `--ind-deep` and `--ind-ink`.

- [ ] **Step 1: Write the tests.**
  - `greetingFor(new Date("2026-12-01T14:00:00Z"), "America/Chicago") === "Good morning"`
  - `greetingFor(new Date("2026-12-01T23:00:00Z"), "America/New_York") === "Good evening"`
  - `daySentence({live:2,callsToday:null,waiting:7})` mentions 2 live and 7 waiting, and contains no "0".
  - `celebrationOf([])` is `null`.
  - `happeningWords({code:"nope"}) === "Something changed"`.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement the modules and components.**
- [ ] **Step 4: Run the checks.** Run `node --test web/tests/spacesParts.test.mjs` and `cd web && npm run lint`.
  Expected: both pass.
- [ ] **Step 5: Commit.**

### Task 5: Industry identity in Industry configuration

**Files:**
- Modify:
  - `web/src/IndustryConfiguration.jsx` (the selected industry's panel);
  - `web/supabase/functions/owner-provision-business/index.ts:1760`: add `identity` to the `industries` select in
    `industriesList`.
- Test: `web/tests/industryIdentityEditor.test.mjs`

**Interfaces:**
- **Consumes:**
  - `zella_admin_industry_identity_save` (Task 1), through `rpc` from `web/src/admin/adminOps.jsx`;
  - `IndustryArt`, `identityOf` and `contrastRatio` (Task 3).
- **Produces:** a "Colors and picture" card with:
  - three colour inputs;
  - an illustration select over `ART_KEYS`;
  - a live preview (`IndustrySpaceCard` with that industry's name);
  - the contrast ratio, as words when it is below 4.5;
  - Save, which is disabled while saving or unchanged, and shown only with `platform.configure`.
  - The server's `CONTRAST_TOO_LOW` and `NOT_ALLOWED` are shown in plain words.

- [ ] **Step 1: Write the test.** It checks the source contract, as `web/tests/businessesList.test.mjs` does: the
  editor calls `rpc("zella_admin_industry_identity_save"`, offers every `ART_KEYS` entry, and `industriesList` selects
  `identity`.
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the checks.** Run the test, then `deno test --no-lock -A` in `owner-provision-business` and
  `bash ../check.sh`. Expected: all pass.
- [ ] **Step 5: Commit.**

### Task 6: Overview on the new language

**Files:**
- Modify:
  - `web/src/OwnerOverview.jsx`
  - `web/src/OwnerPages.css` (remove now-unused Overview-only rules)
- Test:
  - `web/tests/overviewSpaces.test.mjs`
  - the existing `web/tests/needsYou.test.mjs` and `web/tests/adminSmallFixes.test.mjs`, which must still pass

**Interfaces:**
- **Consumes:**
  - Task 4 parts;
  - `zella_admin_industry_summary`, `zella_admin_happening_now` and `zella_admin_attention`, each through
    `useRefreshable(() => rpc(...))`;
  - `overview_data` (unchanged).
- **Produces:** the Overview, top to bottom:
  1. Greeting band, in the admin's time zone (`Intl.DateTimeFormat().resolvedOptions().timeZone`).
  2. The five key numbers as one slim row. Their links are kept, which `adminSmallFixes` requires.
  3. Needs you chips.
  4. "Your industries": `IndustrySpaceCard`s, plus a "+N more industries" tile from `others`. A card opens
     `/businesses?industry=<id>`.
  5. Blocked from going live.
  6. Setups in progress.
  7. Upcoming cancellations.
  8. Happening now.

  Removed: Setup pipeline, Recently added businesses, Recent activity.
  - Each read failing shows its own "Not available" or "needs the latest Zella Voice update" text in its own place;
    the rest of the page still renders.

- [ ] **Step 1: Write the tests.** The source contract:
  - the Overview calls the three RPCs;
  - it no longer renders "Setup pipeline" or "Recently added businesses";
  - it keeps "Blocked from going live", "Setups in progress" and "Upcoming cancellations".
- [ ] **Step 2: Run it.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the checks.** Run all unit tests (`for t in web/src/*.test.mjs web/tests/*.test.mjs; do node $t;
  done`) and `npm run lint && npm run build`. Expected: all pass.
- [ ] **Step 5: Render on the stand-in.** Apply Tasks 1 and 2 to `zella_ui` only, restart the stand-in, and screenshot
  `/` at 1440, 768 and 375 px.
  - Expected: no console errors and no sideways scroll at 375 px.
  - Also render once before the migrations, with the read failing: the panels say "needs the latest Zella Voice
    update".
  - Render once with the Glass theme.
- [ ] **Step 6: Review and wording.**
  - Run the Dashboard Design review on the screenshots and fix the must-fix findings.
  - Pass every new string through `writing-skills:microsoft-style`, then `writing-skills:de-ai`, then the house rules.
- [ ] **Step 7: Commit and pull request.**
  - Commit, and send before and after screenshots to the owner.
  - Open one PR with purpose, tests, impact, rollback and rule IDs (`REL-5`), stacked on `claude/admin-businesses`.
