# Owner brief: an industry-based design for the business CRM (for the CRM redesign, after the admin dashboard)

Reviewer: owner-reviewer, 5 Dec 2026. No build, no code. This lists what the owner needs decided and in place so each
of the 28 industries gets its own CRM design **from its configuration**, never from an industry branch in code.

Owner direction (5 Dec 2026): "industry based design for the crm as well". Conduct 29, D-148 (CRM redesign starts after
the admin dashboard).

## Docs read

- Rulebook: BIZ-4, BIZ-10, ARC-6, ARC-7, AI-8, UX-8, UX-9, UX-13, UX-15, UX-16, UX-19, UX-24, COM-5, PRV-3, TEN-8.
- `docs/ARCHITECTURE.md` §22 (REQ-IND-00 to REQ-IND-11; 22.1 what an industry drives; 22.2 configuration model with
  `effective_config(business)`; 22.3 nine booking models; 22.4 the 28 configurations with terminology, booking model,
  modules, record types, automations, AI focus, regulated flag; 22.5 launch order).
- `scratchpad/DESIGN_SYSTEM.main.md`: Top tabs (header band in "an industry's identity colours, `tint="ind"`"; "The
  business CRM is out of scope"), Pop-ups ("The business CRM keeps its own approved pop-ups"), CRM look and CRM polish
  (25 Nov 2026: accent means today or current; Glass, Classic and Zella Voice themes), Phone navigation, Rules of use.
- Code on main (read only, to see where the CRM stands): `web/src/admin/spaces/identity.js` and
  `sql/zella_industry_identity.sql` (each industry already has an identity in the database: tint, deep, ink and one
  of 28 pictures, contrast-checked by `zella_contrast_ratio`); `web/src/todayConfig.js`; `web/src/BusinessApp.jsx`.

## What already exists (so the redesign builds on it)

- **Industry identity is data** (admin "industry spaces", 1 Dec 2026): tint, deep, ink, picture; one database
  definition, contrast-checked. The admin uses it in TopTabs header bands. The CRM doesn't use it yet.
- **Terminology** flows through `makeTerm(workspace)` (clients, patients, guests ...).
- **Modules, record types, booking models, automations, AI profiles** are industry tables (REQ-IND-01), copied to the
  business at creation (REQ-IND-03) and read through effective configuration (REQ-IND-05).

## Gaps found against BIZ-10 (industry decisions living in code)

1. `web/src/todayConfig.js` holds `TODAY_BY_INDUSTRY`, a map keyed by industry slug that decides Today's words
   ("Seated", "On site", "Checked in", "Dropped off"), the guests column, the walk-in button, the staff column and the
   "connect" cards. That is industry configuration in code. It must move into the industry configuration (data,
   versioned, reviewed), read through `effective_config`.
2. `web/src/BusinessApp.jsx` line 297: `industry?.slug === "restaurant" ? "Seat a walk in" : "Add a walk in"`, an
   industry branch in a screen. The label belongs in terminology.
3. Today cards and report KPIs: §22.1 says the industry decides them (`industry_kpis`), but Today still chooses in
   code (item 1). One source.

These are not bugs to hot-fix now (D-148: CRM functional fixes only); they are the first work items of the CRM
redesign, and the redesign must not add more.

## What the owner needs, area by area

For each area: what the industry decides, what the business may change, and the owner question if any.

### 1. Look and identity

- **Industry decides:** the identity (tint, deep, ink, picture) used in the CRM's page header bands, empty states,
  onboarding and the login splash; the default theme pairing (Zella Voice, Classic or Glass) and Glass picture.
- **Rules:** identity marks *where you are*, never a status (as in the admin); every colour pair passes 4.5:1 for
  text and 3:1 for non-text (UX-16), checked in the database as today; status colours (success, warning, danger) and
  the Zella Voice brand never change by industry; regulated industries get calm identities (no playful pictures in a
  dental or legal CRM).
- **Business may change:** theme (as today) and its own logo; never the status colours.
- **Owner questions:** Q1, Q2.

### 2. Modules and navigation

- **Industry decides:** which modules exist, are on by default, required or unavailable (22.1), and their **order in
  the sidebar and the phone bottom bar** (a restaurant's first tabs: Today, Reservations, Tables, Inbox; a plumber's:
  Today, Jobs, Calendar, Inbox). The order is data, not code.
- **Business may change:** optional modules on or off (22.1); phone tabs later (D-56).
- **Owner question:** Q3.

### 3. Words

- **Industry decides:** every noun and verb the CRM shows, from terminology: customer, booking, staff, service,
  location, record types, and the **state words** now in code ("Seated", "On site", "Checked in", "Dropped off",
  "Attended"), button labels ("Seat a walk in"), empty states, notification titles and email subjects. Plurals and
  Spanish (AI-22) included. "Zella Voice" in full always.
- **Business may change:** rename within the allowed set (22.1).
- **Rule:** one terminology source for the CRM, the AI receptionist and messages (AI-8), so the screen and the call
  say the same word.

### 4. Record types and record screens

- **Industry decides:** record types, fields, statuses (pipelines), private fields, files, links (22.1); screens are
  **generated** from the definition (REQ-IND-07), with each record type's icon and which fields show on the list, the
  card and the phone card.
- **Business may change:** add fields and statuses; never remove required or private protections.
- **Rule:** private fields (access codes, children's details, patient records) are masked by default and revealed with
  a reason (G9, PRV-3), in every industry the same way.

### 5. Booking model screens

- **Industry decides:** which of the nine booking models (22.3) the calendar, booking panel and Today use: staff
  appointment, table, field job with arrival window, class with capacity, stay, consultation, viewing, none,
  general (REQ-IND-08). Nine layouts, not 28.
- **Owner question:** Q4 (one approved mock-up per booking model, then industries inherit).

### 6. Today cards

- **Industry decides:** which cards appear and in what order, the "connect" cards, and their words (22.1), from data
  (gap 1). Every number still comes from the business's own records (UX-1).
- **Business may change:** choose among the industry's cards (22.1 "choose among the industry's KPIs").

### 7. Reports

- **Industry decides:** the KPIs each report shows (`industry_kpis`): a restaurant's covers and no-shows, a field
  service's jobs and arrival-window hits, a clinic's recalls booked.
- **Business may change:** choose among them.

### 8. Regulated overlay in the design

- Healthcare, Dental, Legal, Financial Services, Insurance, Childcare (REQ-IND-09): relationship-neutral previews
  (COM-5), transcripts hidden from staff, sensitive fields masked, review replies policy (my 271.md L1), no playful
  art. The overlay is configuration, applied the same way in every regulated industry.

### 9. Admin control (the owner runs it without code)

- Industry configuration (admin) gets a **CRM design** section per industry: identity, module order, terminology
  including state words, Today cards, report KPIs, phone tabs, with a **live preview of the CRM** in that industry
  (the admin already previews identity). Changes are versioned (REQ-IND-02), reviewed, and reach businesses through
  industry upgrades (REQ-IND-04); customized items are kept.
- **Quality gate:** every industry's CRM journey test (REQ-IND-10) includes screenshots at 360 and 1280 for the
  designer and owner-reviewer check, so 28 industries are reviewed from one set of components.

## Owner questions (for main to ask; options and my recommendation)

- **Q1. How far does the industry look go in the CRM?** (a) header bands, empty states and onboarding only, the rest
  the normal theme; (b) also the accent colour across the CRM; (c) a full industry theme. Recommendation: (a). It
  gives each industry its own feel without risking contrast, status colours or the Zella Voice brand.
- **Q2. May a business upload its own logo and colour for its CRM?** (a) logo only; (b) logo and one accent within
  contrast rules; (c) no. Recommendation: (a) at launch.
- **Q3. Navigation order per industry:** (a) fixed by the industry; (b) the industry's order with the business able to
  pin up to 4 phone tabs (D-56). Recommendation: (b) later, (a) at the redesign.
- **Q4. How the redesign is approved:** (a) one mock-up per booking model (9), then each industry checked by
  screenshots from its configuration; (b) one mock-up per industry (28). Recommendation: (a). BIZ-10 means the
  industries differ by data, so the owner approves 9 layouts and 28 configurations, not 28 designs.
- **Q5. Which industries first for the redesign:** the launch order in 22.5 (lower-risk first). Recommendation: Beauty
  & Salon, Restaurant, HVAC (one each from staff appointment, table and field job), then the rest by booking model.

## Not decided here

Nothing is built or changed. The three code gaps above are listed for the CRM redesign plan; fixing them now would be
a feature change outside D-148.
