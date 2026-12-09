# Zella Voice CRM redesign: design

Date: 9 Dec 2026. Owner request, 9 Dec 2026: redesign every page of the business CRM, step by step, industry based,
professional and lively, following the design rules, mapped to existing Zella Voice features, phone design from UXKIN
references, and review everything after building it. Approach chosen by the owner: **foundation first, then pages in
batches** (option 1 below).

Source review: the "Zella Voice CRM review" doc (8 Dec 2026), which reviewed every CRM page, all Settings pages and all
28 industries from production configuration and the dev preview.

## Intent

A business opens Zella Voice and sees its own trade: a dental clinic sees patients, recalls and appointments; an HVAC
company sees jobs, equipment and service agreements; a restaurant sees reservations, tables and guests. Each job has one
home, the menu is short enough to read at a glance, and the screens feel alive (current figures, colour, motion) while
staying calm and trustworthy. Nothing on screen promises a feature Zella Voice doesn't have.

## Goals

1. **Every page mapped to an existing feature.** Before any mock-up, a feature map lists each page and setting, the
   database functions, tables and edge functions behind it, and the industries and capabilities that show it. A screen
   element with no backing feature is not drawn; it is listed as a gap.
2. **Industry based.** Menu labels, page titles, buttons, empty states and search boxes use the business's own words
   (`industry_configurations.terminology`, `businesses.terminology_overrides`, `makeTerm`). Pages show only for the
   industries and capabilities that use them (`zella_capabilities`). Industry records never copy a core page.
3. **The new structure** from the review: about 20 menu entries in 5 groups (Today, Customers, Inbox, Receptionist and
   growth, Team and settings), one Inbox, one home for each setting, Settings cut from 95 to about 60 pages.
4. **Professional and lively** within `docs/DESIGN_SYSTEM.md`: see "Lively, within the rules".
5. **Phone first-class:** every screen works at 360 px and 1280 px+ (`UX-21`), with the approved phone navigation
   (bottom bar, side panel, sheets); phone layouts start from UXKIN references named in each pull request (D-82).
6. **Reviewed:** every batch is reviewed after it is built (code review, screenshot review per industry at phone and
   desktop widths, accessibility pass, writing check), and CodeAnt has no findings before it goes to the owner.

## Non-goals

- No new product features. If the map shows a page needs something the backend lacks, that is a separate request.
- No change to authorization, tenant isolation or any database rule to make a screen work. Screens read what the
  existing functions return.
- No admin (Zella Voice staff) console redesign; this is the business CRM only.
- No new colours, fonts or spacing values outside `web/src/styles/tokens.css` unless the owner approves a token change
  (then `DESIGN_SYSTEM.md` changes in the same pull request).

## Anti-goals (a failure even if it works)

- A screen that shows a figure, status or button the backend can't back (`NN-11`, honesty).
- A playful word in a money, error, urgent, service or security message.
- An industry seeing another industry's page or words (a dental clinic seeing "Tables").
- Losing a working feature while merging pages: every feature on a removed page must be reachable in its new home.
- Building a screen before its mock-up is approved (D-227).

## Constraints

- Rules: `ZELLA_VOICE_RULES.md` (`NN-1` to `NN-12`, `UX-*`, `BRD-*`), `docs/ARCHITECTURE.md`, `docs/DESIGN_SYSTEM.md`
  (tokens, components, writing guide, phone navigation, the Zella Voice default theme), D-227 (mock-up first), D-82
  (UXKIN for phone), `UX-24` (phone puts Today, Callbacks, Inbox and Calendar first).
- Phone navigation decisions already approved (25 Nov 2026): five bottom tabs, Calendar as the work tab for every
  industry, restaurant middle tab Tables, salon Clients; owners picking tabs is later.
- Every change goes through a pull request reviewed by CodeAnt with zero findings; the owner merges.
- Docs updated in the same pull request: `PRODUCT.md`, `ARCHITECTURE.md` (design changes), `DESIGN_SYSTEM.md` (new or
  changed components), `MEMORY.md`.
- Tests: web unit tests for every new pure helper (menu, words, visibility), Playwright screenshots of the preview
  workspace per industry (the pre-installed Chromium), the dash and writing checks (`npm run lint`).

## Approaches

1. **Foundation first, then pages in batches (chosen).** Phase 0 builds the feature map; phase 1 the new menu, the
   industry words layer and a small kit of lively building blocks, approved once as mock-ups; then the pages in batches
   of 3 or 4, in menu order, each mocked up, approved, built and reviewed. Consistent look, manageable approvals.
2. **One page at a time.** Safest per page, but about 20 approval rounds and pages drift apart in style.
3. **Mock up everything, then build everything.** One approval, but a late change ripples through every page.

## The design

### Phase 0: feature map (no screens)

A table in `docs/superpowers/specs/crm-feature-map.md`: for each current page and settings page, its route, the
functions and tables it reads and writes, roles and capabilities, the industries that see it, and its home in the new
structure (keep, merge into X, move to Settings, remove). Built from `web/src/navigation/navConfig.js`,
`web/src/BusinessApp.jsx`, `web/src/BusinessSettings.jsx`, `sql/zella_capabilities.sql`, the industry presets and
`docs/BACKEND_SCHEMA.md`. It also lists, per industry, the words and record types, and the gaps the review found
(Classes page, Orders page and so on) marked "not built: separate request".

### Phase 1: foundation (one mock-up set, then build)

- **Menu:** the five groups from the review, built by `buildNavigation` from the existing four checks (module, role,
  capability, industry records). Resources and Recurring visits get their own capabilities only if the map shows the
  backend already supports gating them; otherwise that is listed as a backend item for the owner.
- **Industry words layer:** extends `makeTerm` with the words the pages need (booking, job, lead), with the current
  fallbacks; no stored data changes in this phase (fixing the Title Case and UK spellings in the stored words is a
  separate, approved migration from the review's build list).
- **Lively building blocks** (in `components.css` and `web/src/ui/`, documented in `DESIGN_SYSTEM.md`): summary tile
  with a trend and a small note when a figure didn't load; page header with the industry eyebrow; status badge set;
  empty state with the page's own add button; a "what changed" strip for Today; light motion (fade and rise, respecting
  reduced motion).
- **Mock-up set** for the owner: the menu and Today for dental, HVAC, restaurant and salon, desktop (1280) and phone
  (360), plus the building blocks. Phone layouts cite their UXKIN references.

### Batches (each: map check, mock-up, owner approval, build, review)

1. Today, Calendar, Inbox (texts and email, with Messages merged in), Calls (its own page, with Transcripts and Needs
   attention merged in; owner, 9 Dec 2026, D-274), Callbacks.
2. Customers (with possible duplicates), Leads (pipeline), industry records group, Payments and invoices.
3. Dispatch and Recurring visits (field work), Tables, Check ins, Waitlist, Follow ups (Tasks and Follow through merged).
4. Receptionist and growth: AI receptionist status and test, Questions to answer, Automations, Reviews, Reports (with
   Lead sources as a tab).
5. Team (with Scorecards), Integrations, Settings home.
6. Settings sections, deduplicated to about 60 pages.

### Where every current page goes

From the review (the "Zella Voice CRM review" doc, 8 Dec 2026). Phase 0's feature map confirms each row against the
code before anything moves; a row the map contradicts comes back to the owner.

| Current page | New group | New home |
| --- | --- | --- |
| Today | Today | Today |
| Calendar | Today | Calendar (title and buttons in the industry's booking word) |
| Tables | Today | Tables (restaurants only, as now) |
| Dispatch | Today | Jobs, the industry's job word (field work only, as now) |
| Resources | Today | Resources (its own capability if the backend supports it) |
| Recurring visits | Today | The industry's plan word (Service agreements, Maintenance plans) |
| Check ins | Today | Check ins (hospitality: Arrivals) |
| Waitlist | Today | Waitlist |
| Tasks and follow ups, Follow through | Today | One Follow ups page with tabs: Tasks, Dates coming up, Waiting for approval, Held up |
| Leads | Customers | The only pipeline, in the industry's lead word |
| Customers | Customers | Customers, plus a Possible duplicates tab (moved from Tasks) |
| Money | Customers | Payments and invoices |
| Industry records group | Customers | The industry's own records, without types that copy a core page |
| Customize records | Settings | Settings, CRM and customers (removed from the menu) |
| Messages, Sending failed | Inbox | Inbox tabs and filters (Unread, Texts, Email; Sending failed stays its own page for now); texts and email only (owner, 9 Dec 2026, D-274) |
| Inbox | Inbox | Inbox |
| Calls, Transcripts, Needs attention | Inbox | Calls, its own page after Inbox (owner, 9 Dec 2026, D-274): tabs All, Missed, Needs a person, AI answered, Answered, Recordings; a call opens its recording, transcript and summary in the drawer; behind the calls module as now |
| Callbacks | Inbox | Callbacks |
| Suggested messages | Inbox | To approve |
| Spam protection | Inbox | Spam protection (leads and managers, as now) |
| AI receptionist, Voice and setup | Receptionist and growth | AI receptionist: status, test, go live |
| Call handling rules | Settings | Settings, AI receptionist (removed from the menu) |
| Knowledge base | Receptionist and growth | Questions to answer (the same page, renamed) |
| Automations | Receptionist and growth | Automations (removed from Settings) |
| Reviews | Receptionist and growth | Reviews |
| Reports and analytics, Lead sources | Receptionist and growth | Reports, with Lead sources as a tab |
| Team, Scorecards | Team and settings | Team in the industry's staff word, Scorecards as a tab (hidden for a team of one) |
| Team access | Settings | Settings, Team and access (removed from the menu) |
| Approvals, Security log | Settings | Settings, Security and privacy; the approvals count shows on the bell |
| Integrations | Team and settings | Integrations (removed from Settings) |
| Notifications | Bell | The bell; rules stay in Settings (removed from the menu) |
| Settings | Team and settings | Settings, about 60 pages (batch 6, per the review's section table) |

Old routes redirect to their new home with the same item selected, so bookmarks and notification links keep working
(`UX-24`).

### Builder's calls (marked, the owner can change them)

- **Themes:** the building blocks use only tokens, so Classic and Glass keep working. Mock-ups are in the Zella Voice
  default; each batch's review adds one contrast check of its pages in Classic and Glass.
- **Industries:** unit tests run the menu and words over all 28 industry configurations (no page from another industry,
  no missing word); screenshots cover dental, HVAC, restaurant and salon; Phase 1 adds one menu screenshot per launched
  industry.
- **Phone:** the web CRM at phone width with the approved phone navigation (on main). The store app is not in this repo,
  so it is out of scope here.
- **Stored words:** mock-ups show the corrected words (sentence case, US spelling, the industry's job word). The
  migration that fixes the stored words is part of Phase 1 as its own pull request, and applying it needs the owner's
  approval.

### Lively, within the rules

Colour accents from the existing tokens (coral for selected and live, soft tints for status), icons for every group
and status, real figures with a trend arrow, a calm motion system, and the playful success toasts and notifications the
writing guide already allows. Headings, buttons and errors stay plain and sentence case. Money, error, urgent, service
and security text is never playful.

### Review after building (every batch)

1. Code review of the diff (correctness, no authorization change, no invented data).
2. Screenshots of the preview workspace for dental, HVAC, restaurant and salon at 360 and 1280, compared against the
   approved mock-up.
3. Accessibility pass (contrast, focus, 44px targets, screen reader labels).
4. Writing check (`npm run lint`, the writing guide).
5. CodeAnt with zero findings, then the owner.

## Decided by the owner

- The new structure from the review (9 Dec 2026).
- Approach 1, foundation first then batches (9 Dec 2026).
- Rollout batch by batch (9 Dec 2026): each batch goes live when the owner merges it. Phase 1 ships the building blocks
  and words under today's menu; each batch moves its own pages into the new menu and redirects their old routes. The
  owner asked that the code and everything in it be reviewed before each batch reaches them.
- UXKIN for phone, the superpowers process for the dashboard design, professional and lively, industry based, review
  after building, every page mapped to existing features (9 Dec 2026).

## Left to the builder

- Exact component names and file split inside `web/src/ui/`.
- Which UXKIN references to use (named in each pull request).
- Test file layout.
