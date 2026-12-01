# Zella Voice admin: "industry spaces" redesign and end-to-end business control

Status: **approved by the owner, 1 Dec 2026**. Written 1 Dec 2026.

## 1. Intent and why

The Zella Voice owner runs every business on the platform from the admin dashboard. In the owner's words, opening it
should feel **lively, not boring**, and it should make it **easy to manage every business across every industry**. The
look must be **unique to Zella Voice**: earlier directions were rejected because they looked like Airbnb, Apple or
ElevenLabs. The approved direction is "industry spaces" (mock-up:
https://claude.ai/artifact/EK2qQYsmNMs6bYZDF4Y5qq, version 6). It comes from what makes Zella Voice different: one
product serving 28 industries.

Equally, the owner wants everything **connected end to end in the backend**, from creating a business to running it. It
should follow the Zella Voice architecture (`ZELLA_VOICE_RULES.md`, `docs/ARCHITECTURE.md`). Anything still missing for
running businesses, today or as the platform grows, gets identified. **Each one is built only after the owner decides
it.**

## 2. Goals, non-goals, anti-goals

**Goals**
- Every admin screen redone in the "industry spaces" language, one page at a time, starting with the Overview.
  - The order is in §7. Each page is its own pull request, with before and after screenshots.
- On each page, every action works end to end against the real backend on an isolated copy of production
  (`tests/lib/build_live.sh`, PR #160). Anything broken or missing is recorded and brought to the owner.
- Industry identity (colour and illustration) is **configuration**, editable in the admin (`BIZ-4`, `BIZ-10`,
  `ARC-6`). It is never a code branch per industry.
- The nine owner controls G1 to G9 (`docs/admin/CONTROL_MAP.md`) are built in the owner's order, each decided by the
  owner first.

**Non-goals**
- The business owners' CRM app (that is a separate track, using UXKIN and frontend-design).
- Self-service signup (`BIZ-9`).
- Turning on any live switch, applying any migration or deploying anything. All of that needs owner approval per change
  (`NN-3`, `NN-4`).

**Anti-goals** (a failure even if it works)
- It looks like another company's product.
- It is lively but harder to use: motion or colour that hides what needs the owner.
- A number on screen that isn't true (`UX-1`, `BIZ-5`), for example example data shipped as real data, or "0" for "not
  loaded".
- A rule decided in the browser or the edge function instead of the database (`NN-6`, `ARC-2`).

## 3. Constraints

- **Theme.** The Zella Voice theme (`web/src/styles/zella-theme.css`) stays the base:
  - paper and white surfaces;
  - midnight for actions;
  - coral only for live or selected.

  Classic and Glass must still resolve every token (`UX-16`). All values come from tokens (`UX-13`).
- **Accessibility.** WCAG 2.2 AA:
  - status always has a word (`UX-14`);
  - motion respects reduced motion (`UX-19`);
  - pages work at 360 px and 1280 px+ (`UX-21`).
- **Database changes.** Each is a new, version-guarded migration with a tested rollback, tested on the build from
  `build_live.sh`, and marked "built, not applied" (`DB-1` to `DB-4`, `DB-14`).
- **Edge functions** stay thin: authenticate, validate, call the database rule, translate (`BE-1`, `ARC-3`).
- **Wording.**
  - "Zella Voice" in full.
  - American English.
  - No serial comma.
  - No hyphenated phrases or long dashes in product text (the `check-dashes` lint).
  - Sentence case.
- **Privacy.** Contacts stay masked by default (`PRV-3`). No example data is shown as real.

## 4. Approaches considered

1. **Design language first, then page by page** (chosen by the owner).
   - Build the shared parts once, as part of the Zella Voice theme:
     - industry identity;
     - greeting band;
     - "Needs you" chips;
     - live light;
     - "Happening now" line;
     - industry space card.
   - Then rebuild the Overview and carry the same language page by page.
   - Trade-off: the first page is slower, the rest are faster and consistent.
2. **Restyle the Overview only.** Fast, but the other pages keep the old look and the styles drift. Rejected.
3. **New admin shell all at once.** One very large change that is hard to review and risky to ship (`REL-5`). Rejected.

## 5. The design language ("industry spaces")

### 5.1 Industry identity (configuration)
- Each industry gets an identity:
  - a **tint**, the soft background;
  - a **deep**, for shapes;
  - an **ink**, for text on the tint;
  - an **illustration key**.
- It is stored with the industry in production's own `public.industries` table:
  - one new column `identity jsonb`;
  - a check constraint on the keys;
  - a default identity for any industry without one.
- The 28 industries get seeded identities, matched by `slug`, in a new version-guarded migration with a rollback.
  - *Builder's call:* this replaces the earlier "generated seed". `sql/target/generate_industries.py` writes a
    different schema and is never applied.
  - The seed is a reviewed configuration change (`BIZ-10`).
- The admin's Industry configuration page edits it, with a live preview.
- Illustrations are a small set of drawn scenes in the web app, keyed by name (salon, dental, plumbing, vet, fitness and
  so on). An industry without its own scene uses a neutral one. No per-industry code paths: the page reads the key.
- Ink on tint must pass 4.5:1 contrast.
  - The seed is checked by a test.
  - The admin's save goes through a database function that refuses a failing pair (`NN-6`).
  - *Builder's call.*
- The identity holds light values only.
  - In the Glass theme, each industry's illustration stays a light panel; text outside it uses the theme's tokens
    (`UX-16`).
  - *Builder's call.*

### 5.2 Shared parts
- **Greeting band.**
  - Its time of day ("Good morning", "Good afternoon", "Good evening") comes from the admin's own time zone.
  - A one-sentence summary of the day, built from real counts.
  - At most one celebration: the newest good event in the last 24 hours (went live, first call). It is never invented.
- **Needs you chips.** Built from `zella_admin_attention()` (PR #162). Urgent ones are red, the rest neutral; each opens
  its page.
- **Live light.** A coral dot that glows while a business is live. "Live" is the business stage Live, the same definition
  the Businesses list uses (`ARC-7`; builder's call). "Calls today" stays a true count, so it is 0 while calling is
  switched off. It is still under reduced motion. It always has a
  word or label next to it.
- **Happening now.** The newest few events across the platform, in plain words, each opening its business. It reads
  from the audit and event records through a database function (§6), never invented.
- **Industry badge.** Every business shown in the admin carries a small badge tinted with its industry's identity.
  *Builder's call, from the approved mock-up.* The phone keeps its existing bottom tabs, restyled; there is no new tab
  bar.
- **Industry space card.**
  - The industry's illustration and name.
  - Three numbers: live, need you, calls today.
  - Its businesses as chips with live lights.
  - It opens the Businesses list filtered to that industry.
  - "+N more industries" counts active industries with no businesses yet.

### 5.3 Page pattern (every admin page)
Each page has:
- a header with the page's name and its one primary action;
- an optional greeting or summary line that says what the page is for in one sentence;
- "Needs you" items for that page, when it has any;
- the page's main work area (list, table or cards);
- every state: loading, empty, error, stale and no permission (`UX-1`).

## 6. Backend: end to end

### 6.1 New read functions for the language
These are new, read-only database functions for signed-in platform admins:
- `zella_admin_industry_summary()`. Per industry:
  - businesses;
  - live;
  - needs you: only attention items tied to a business in that industry, using the same kinds and permission rules
    as `zella_admin_attention()`, plus businesses blocked from going live. Platform-wide items (incidents, retention
    runs, held emails, dead letters without a business) appear only in the top chips, so card totals and chip
    totals need not match, and the page says so. *Builder's call.*
  - calls today (counted in each business's own time zone, `DB-10`).

  Only industries with businesses, plus a count of the others.
- `zella_admin_happening_now(p_limit)`:
  - The newest events in plain codes, for example `business.went_live`, `call.first`, `document.uploaded` and
    `booking.made`.
  - Each event carries its business, industry and time. Event codes only, never personal data (`PRV-7`).
  - Codes are stable (`DB-12`); the app turns them into words.

Each one gets:
- a cross-business and wrong-role test (`TEN-7`);
- apply, rollback and drift tests on the `build_live.sh` copy.

### 6.2 The business lifecycle, checked end to end
For each step: the admin action, the edge function or database function behind it, and a test on the production copy.

| Step | Where in the admin | Backend today |
|---|---|---|
| Create a business | Create business wizard | `owner-provision-business` setup_* actions |
| Invite the owner | Wizard, People tab | owner invitation, resend, cancel |
| Verify documents | Verification | document_review |
| Assign a number | Phone & integrations, Voice & numbers | number orders; G8 adds extra numbers, charged |
| Configure the receptionist | AI receptionist tab | setup_save_receptionist, voice admin |
| Test call, go live | Go live readiness | activation report and request |
| Run it: calls, messages, automations | Calls, Messaging, Automations | reads and admin actions |
| Bill it | Billing tab, Plans | billing pipeline (switched off) |
| Suspend, cancel, export, delete | Manage menu, Data lifecycle | lifecycle, export, purge |

Every gap found becomes an entry in the control map, for the owner to decide. Known gaps so far:
- **G1 to G9.**
- **"Owner accepted" counts any active member**, not an owner. This is a go-live gate change, so it is the owner's
  decision.
- **Staff notes** (#156): the database part is not applied in production.
- **Payment row wording** (`zella_go_live_payment_wording.sql`): built, not applied.

### 6.3 Plugins and process
- **Superpowers** sets the process for every page: plan, test first, verify before claiming done.
- **Dashboard Design** reviews each rendered page.
- **The writing plugin** (`writing-skills`) handles in-app wording on every admin page and in the business app. It
  writes and checks all product text with `microsoft-style` (UI text, buttons, errors, empty states), then a final
  `de-ai` pass.
  - The Zella Voice house rules win where they differ: no serial comma, "Zella Voice" in full, American English, no
    hyphenated phrases, sentence case.
- **frontend-design** handles the business app's UX when that track starts.
- **UXKIN** provides app references for the business app only.

## 7. Order of work

0. Shared parts, plus industry identity (migration, seed and the Industry configuration editor's field).
1. Overview (rebuilt on the language; #162's "Needs you" stays the source).
   - Owner decision, 1 Dec 2026: below the industry spaces keep Blocked from going live, Setups in progress and
     Upcoming cancellations, restyled.
   - Recent admin activity becomes part of Happening now.
   - Setup pipeline and Recently added businesses are removed.
2. Businesses: the list, the business page and the create wizard. This restyles the work on
   `claude/admin-businesses`; it isn't a redo. *Builder's call:* new pull requests stack on that branch (and #160,
   #162) until those merge.
   - **Owner decision, 1 Dec 2026: page 2 is redesigned as "Desk with preview"** (direction B of
     https://claude.ai/artifact/Hyzat18AUhUarpEyZuszXa; A "Industry lanes" and C "Journey board" were not chosen). The
     first restyle (#164) kept the old table, which the owner said was not a redesign.
     - **The desk:** on a wide screen, a compact list of businesses sits on the left. Above it are stage chips: All,
       Setting up, Ready to go live, Live and Need you, each with its count. The industry chips and search stay.
     - **The preview:** selecting a business shows it on the right, without leaving the list:
       - its industry's picture and colors, its name and stage;
       - a journey bar of six steps (Business, Owner, Phone number, AI receptionist, Test call, Live), worked out from
         the server's go-live checks (`goLiveRows`), never invented;
       - its one next step with the button that does it;
       - its vital numbers and its latest activity;
       - Open full page.
     - **The business page:** the same header, journey bar and next step become the top of the full page.
     - **Phone:** no split. Selecting a business opens its full page.
     - *Builder's call:* the redesign continues on #164's branch, as one page, one pull request (`REL-5`).
3. Industries (configuration, modules, identity editor).
4. Plans & offers.
5. AI & phone.
6. Messaging.
7. Operations.
8. Support.
9. Security.
10. Settings.

G1 (go-live control center) is the first control built, alongside page 7 (Operations), unless the owner moves it.

## 8. How each page is finished

Each page is finished only when all of the following hold:
1. It is rendered on the test copy at 1440, 768 and 375 px, with no console errors.
2. It passes a Dashboard Design review, and the findings are fixed.
3. Every piece of text on the page has passed the writing plugin (`microsoft-style`, then `de-ai`) and the house rules.
4. Lint, build, the unit tests and the edge-function tests pass.
5. Database tests pass on the `build_live.sh` copy.
6. Every action on the page has been tried end to end.
7. Before and after screenshots have been sent to the owner.
8. One pull request with purpose, tests, impact, rollback and rule IDs is open (`REL-5`).

Nothing is applied to production without the owner's approval.

## 9. Left to the builder

- The exact tints, inks and illustration drawings, within the theme and contrast rules.
- Component file layout, provided shared parts live in one place (`ARC-7`, `UX-15`).
- How "calls today" is computed efficiently, provided the definition in §6.1 holds.
- Which audit and event sources feed "Happening now", provided only real events appear and the codes are stable.
