# Zella Voice admin dashboard and industry CRM, rebuilt with shadcn, page by page

Status: **draft for the owner's approval**; admin first (owner). Written 13 Dec 2026.

## 1. Intent and why

The owner wants the admin dashboard, and then the business CRM for every industry, rebuilt to a professional standard
before the 1 Jan 2027 launch. The owner's words: act as "an experienced senior frontend developer and backend
developer". Build the frontend with **shadcn plus the design skills**, under **our design rules**. Use the **Supabase
connector** for the backend "aligned with those pages", and **Playwright** for the flows. Follow the Zella Voice
architecture and go "step by step", every admin page first, then the CRM.

So each page ends three ways at once:
- it looks and behaves like a finished product;
- everything it shows or does is backed by a correct, secure database rule;
- a browser test proves its real flows work.

## 2. Goals, non-goals, anti-goals

**Goals**
- shadcn becomes the one component library of the web app (`REQ-WEB-06`: one component library).
  - It is themed only from our design tokens, so all three looks keep working: Zella Voice (the default), Classic and
    Glass (`UX-13`, `UX-16`, `docs/DESIGN_SYSTEM.md`).
- Every admin page is rebuilt with it, one pull request per page, in the order of §7. Then every CRM page.
- For every page:
  - a backend check through the Supabase connector (read only on production): each database function the page calls
    is authorized, tenant-safe, paginated, fast and returns only what the page uses;
  - any gap is fixed as a new, version-guarded migration with a tested rollback, built and not applied (`DB-1` to
    `DB-4`).
- For every page, a Playwright test of its main flows, against a local app and an isolated copy of production
  (`tests/lib/build_live.sh`), at 360 px and 1280 px.
- The CRM is **one CRM shaped by each industry's configuration** (`BIZ-4`, `BIZ-10`, `ARC-6`):
  - its words, modules, fields, menu and Today cards come from the industry and business settings;
  - Playwright runs each CRM page for a sample of industries.

**Non-goals**
- Applying migrations, deploying functions or turning on live switches. Each one stays a separate owner approval
  (`NN-3`, `NN-4`).
- New product features a page doesn't already have. A missing capability is written down and brought to the owner.
- Self-service signup (`BIZ-9`).

**Anti-goals** (a failure even if it works)
- It looks like a generic shadcn template instead of Zella Voice.
- Two component libraries living side by side for long: old CSS components and shadcn ones on the same page.
- A rule decided in the browser instead of the database (`NN-6`, `ARC-2`).
- A number that isn't true: "0" for "not loaded", or example data shown as real (`UX-1`, `BIZ-5`).
- Industry-specific code paths (`BIZ-10`).

## 3. Constraints

- **Stack today:** React 19 with Vite 8 and hand-written CSS on `web/src/styles/tokens.css` (`--zella-*`), plus the
  three looks (`zella-theme.css`, `tokens.css`, `glass.css`) and Material Symbols icons. There is no Tailwind and no
  shadcn yet.
- **New framework:** adding Tailwind and shadcn is a new framework (`ARC-10`). The owner chose it ("Use shadcn",
  13 Dec 2026). The pull request records the trade-off and the decision in `docs/DECISIONS.md`. New dependencies are
  pinned (`SEC-24`).
- **Design rules** (`docs/DESIGN_SYSTEM.md`, rulebook Part 13 and Part 14):
  - tokens only, no raw values;
  - status always has a word;
  - WCAG 2.2 AA;
  - 44 px touch targets;
  - reduced motion respected;
  - 360 px and 1280 px+ with no sideways page scroll;
  - "Zella Voice" in full, American English, sentence case, no dashes in product text (`check-dashes`).
- **Approved direction:** the admin "industry spaces" direction (approved 1 Dec 2026,
  `docs/superpowers/specs/2026-12-01-admin-redesign-design.md` on the session branch) stays the visual language. It is
  now built with shadcn.
- **Backend:** database functions decide everything (`ARC-1`, `ARC-2`). Edge functions stay thin (`BE-1`). Every new
  function gets a cross-tenant test (`TEN-7`). Every list is paginated (`SCL-1`).
- **Tests never touch production** (`QA-1`): Playwright runs against the local app and an isolated database only.

## 4. Approaches considered

1. **Foundation first, then page by page** (chosen: the owner didn't pick, so this is the builder's recommendation,
   stated to the owner on 13 Dec 2026).
   - Set up Tailwind and shadcn once, with shadcn's colour variables mapped to our tokens.
   - Build the shared shell and building blocks once.
   - Then rebuild pages one at a time.
   - Trade-off: the first page arrives later; every later page is consistent and quicker.
2. **Page first.** Make components only as each page needs them. The first page is faster, but early pages drift and
   get reworked.
3. **Admin and CRM in parallel.** Two tracks sharing an unfinished foundation clash. Rejected before launch.

## 5. The foundation (step 0)

1. **Tailwind and shadcn.**
   - Add Tailwind (v4, the Vite plugin) and shadcn's CLI configuration (`web/components.json`).
   - shadcn's registry is reachable from this environment (`ui.shadcn.com` is allowed).
   - Generated components live in `web/src/components/ui/`. They are our code from then on, edited to our rules.
2. **One theme bridge.** One file, `web/src/styles/shadcn-bridge.css`, sets shadcn's variables (`--background`,
   `--foreground`, `--primary`, `--muted`, `--border`, `--ring`, `--radius` and the rest) to `var(--zella-*)` tokens.
   - The three looks keep re-pointing only `--zella-*`, so shadcn follows each look automatically.
   - A test fails if a component or page uses a raw colour, or if any look leaves a variable unresolved (`UX-16`).
3. **Icons.** The rulebook asks for one icon set (`UX-15`). Builder's call: keep Material Symbols, and replace the few
   lucide icons inside generated shadcn components with the same Material Symbols glyphs, so there is never a second
   set. (Owner question in §9 if the owner prefers lucide everywhere.)
4. **Shared building blocks**, built once with shadcn and shown on a reference page:
   - the app shell: sidebar, top bar, phone navigation, page header with one primary action;
   - data table: sorting, paging (`UX-23`, `SCL-1`), its own scroll, row actions;
   - form fields with errors announced;
   - dialog and sheet, with focus trapped and returned;
   - status badge with a word;
   - empty, loading (skeleton), error, stale and no-permission states (`UX-1`);
   - toasts that say "saved" only after the server confirms (`UX-2`).
5. **Playwright setup.**
   - It reuses the pre-installed browser.
   - The app runs locally against an isolated database built by `build_live.sh`, with test businesses for several
     industries.
   - Tests live in the existing `tests/browser/` harness (shared helpers in `tests/browser/lib/session.cjs`), one file
     per page, and take screenshots at 360 px and 1280 px for each pull request (builder's call in the step 0 plan).
6. **Retiring the old components.** Expand, then contract (`DB-6` in spirit):
   - each rebuilt page deletes its own old CSS;
   - an old shared component is deleted when its last user is gone;
   - a checklist in the pull request tracks what is left.

## 6. The loop for every page

1. **Jobs.** What the page is for, and the three to five questions its user comes to answer (the dashboard-layout
   skill). Real data only.
2. **Backend check, through the Supabase connector** (read only on production, then on an isolated copy):
   - every database function and view the page uses;
   - who may call it;
   - that it authorizes against the row's business;
   - that it pages its results and returns only the fields the page uses;
   - how long it takes.

   Gaps become migrations with rollbacks and tests, built and not applied. The owner approves each apply.
3. **Build.**
   - shadcn building blocks and the design skills (frontend-design, dashboard-layout, data-display, UX writing).
   - Every state handled.
   - Industry words from configuration.
4. **Check in a real browser.**
   - Playwright flows for the page's main jobs.
   - The no-permission case for a lower role, and another business's data refused.
   - 360 px and 1280 px screenshots.
   - Keyboard-only use.
   - Automated accessibility checks (`UX-20`).
5. **Pull request.**
   - Before and after screenshots, the backend findings and the tests.
   - CodeAnt review; every finding fixed or answered.
   - The owner merges.

## 7. Order

**Step 0:** foundation (§5), one pull request, plus a reference page of the building blocks.

**Admin dashboard**, in the menu's order:
1. Overview
2. Businesses (list, then the business page)
3. Create business wizard
4. Verification
5. Industry configuration
6. Modules and features
7. Plans and subscriptions
8. Offers and promotions
9. AI and phone
10. Messaging
11. Platform operations
12. Automations
13. Integrations
14. Support
15. Security and abuse
16. Users and access
17. Audit logs
18. Settings

**Industry CRM**, after the admin dashboard:
1. The CRM shell, with the industry's identity, words and menu from configuration
2. Today
3. Calendar
4. Clients
5. Leads
6. Inbox
7. Calls and callbacks
8. Tasks
9. Records
10. Invoices and payments
11. Reports
12. Automations
13. Settings

Each CRM page is tested for a sample of industries (for example dental, salon, restaurant, plumbing and a regulated
one).

**Open pull requests:**
- The CRM redesign pull requests #747 to #752 are closed when the CRM track starts. Their feature map, menu model
  and words layer carry over.
- #749 (industry identity in each workspace) is kept and built on.

## 8. Builder's calls (from the builder check, 13 Dec 2026)

- **Waiting pull requests and database files.**
  - A page's Playwright tests run on an isolated copy of production plus the pending migrations that page needs. They
    are applied in deploy order on the copy, never on production. Examples: `sql/zella_workspace_identity.sql` for
    the CRM shell, `sql/zella_inbox_messages_filters.sql` for the Inbox.
  - The pull request names the pending files a page depends on. The page goes live only after the owner applies them.
  - An open pull request on the same page is folded into that page's rebuild, then closed: for example #774 in the
    Create business wizard and #758 in Plans.
- **Screens outside the admin and the CRM:**
  - the shared Settings, profile and appearance pages move with admin Settings (admin step 18) and CRM Settings
    (CRM step 13);
  - owner onboarding moves with the Create business wizard;
  - sign-in and the public link pages move last, as their own step, built without the admin code and within the
    performance budget (`UX-22`);
  - the old shared components in `web/src/ui/` are deleted when the last screen using them has moved.
- **A backend gap versus a new feature.**
  - Everything a page needs to show and do what it does today, correctly, is a gap. It is fixed in that page's pull
    request as a version-guarded migration, built and not applied: authorization, tenant checks, server paging,
    sorting and filters for its existing lists, trimmed fields, speed, true numbers.
  - Anything the page doesn't do today is a new feature. It is written down and brought to the owner first.
- **Production read only checks** use the claude.ai Supabase connector (the project-level one can't reach the host
  from this environment).

## 9. Left to the builder

- Exact component variants, spacing and motion, within the tokens.
- The test businesses and data used on the isolated database.
- Splitting a large page into more than one pull request when that keeps each reviewable (`REL-5`).

## 10. Questions for the owner

- Icons (§5.3) are the builder's call: keep Material Symbols, unless the owner prefers lucide everywhere.
- What first (§7)? **Admin first** (owner, 13 Dec 2026). Pages not yet rebuilt keep working in their current look
  until their turn.
- Same designs or new? Not answered; builder's call, stated to the owner: a page with an owner-approved design keeps
  it, rebuilt with shadcn (the 1 Dec "industry spaces" admin: Overview and the Businesses desk). A page with no
  approved design gets a mock-up the owner approves before it is built.
