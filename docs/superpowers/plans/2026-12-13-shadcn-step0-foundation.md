# shadcn foundation (step 0) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans
> to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add Tailwind and shadcn to the web app, styled only by the Zella Voice tokens in all three looks, with the
shared building blocks on a reference page and a browser test harness every later page reuses. No existing page
changes.

**Architecture:** Tailwind v4 (Vite plugin) without its CSS reset, so the existing pages render as before. shadcn
components are generated into `web/src/components/ui/`. One bridge file maps shadcn's colour variables to `--zella-*`
tokens. Zella Voice wrappers in `web/src/components/zv/` are what pages import. The browser tests reuse the existing
real-local-backend harness in `tests/browser/` (builder's call: the spec named `web/e2e/`; the repository already has this
harness, its test people and axe, so later pages add their tests there).

**Tech Stack:** React 19, Vite 8, Tailwind CSS v4, shadcn (Radix primitives, class-variance-authority, clsx,
tailwind-merge, tw-animate-css), Playwright (pre-installed) with axe-core (`tests/browser/axe.cjs`), Node's test runner.

**Spec:** `docs/superpowers/specs/2026-12-13-shadcn-admin-crm-design.md` (§5, §8)

## Global Constraints

- Tokens only: no hex, `rgb()`, `hsl()` or Tailwind arbitrary colour (`bg-[#...]`) in `web/src/components/**`
  (`UX-13`).
- All three looks must resolve every variable: Zella Voice (`zella-theme.css`), Classic (`tokens.css`), Glass
  (`glass.css`) (`UX-16`).
- One icon set: Material Symbols through `web/src/Icon.jsx`. No `lucide-react` anywhere (`UX-15`).
- Every new dependency is pinned to an exact version, two or more weeks old, and named in the pull request with its
  reason (`SEC-24`, `ARC-10`).
- No Tailwind preflight. Existing pages must look exactly as before.
- Status always carries a word (`UX-14`). Touch targets are at least `var(--zella-tap-min)` (`UX-19`). Motion follows
  `prefers-reduced-motion` (`UX-19`).
- Product text: "Zella Voice" in full, American English, sentence case, no dashes (`npm run lint` runs
  `check-dashes`).
- Tests never touch production (`QA-1`). Browser tests use the isolated local backend only.
- Commits end with the session trailers. No model names anywhere (`REL-11`).

## Review Focus

1. The Tailwind import must not restyle existing admin or CRM pages: buttons, headings, lists and inputs keep their
   current computed styles.
2. Glass draws dark surfaces: shadcn text, borders and focus rings on Glass must stay readable (4.5:1 for text).
3. Public link pages (`/r/`, `/w/`) must not grow past the performance budget because of Tailwind or shadcn CSS
   (`UX-22`).
4. Dialogs and sheets must trap focus, close with Escape (only the top layer) and return focus (`UX-17`).
5. The data table must show "loading" and "error" differently from "no rows" (`UX-1`). An empty page is never shown
   for a failed load.

---

### Task 1: Tailwind and shadcn installed, mapped to the tokens, no visual change

**Files:**
- Modify: `web/package.json`, `web/package-lock.json`, `web/vite.config.js`
- Create: `web/jsconfig.json` (alias `@` to `web/src`), `web/components.json`, `web/src/styles/shadcn-bridge.css`,
  `web/src/lib/utils.js` (`cn`)
- Modify: `web/src/index.css` (imports the bridge and Tailwind's theme and utilities layers, not preflight)
- Test: `web/tests/shadcnBridge.test.mjs`

**Interfaces:**
- Produces: `cn(...classes): string` in `web/src/lib/utils.js` (`clsx` plus `tailwind-merge`).
- Produces: the CSS variables `--background --foreground --card --card-foreground --popover --popover-foreground
  --primary --primary-foreground --secondary --secondary-foreground --muted --muted-foreground --accent
  --accent-foreground --destructive --border --input --ring --radius`. Each is defined in `shadcn-bridge.css` as
  `var(--zella-...)`, on `:root` (the same element the looks re-point).

- [ ] **Step 1: Write the failing test** `web/tests/shadcnBridge.test.mjs`:
  - `"every shadcn variable maps to a zella token"`: parse `shadcn-bridge.css`. Each name in the Produces list is
    declared exactly once, as `var(--zella-<name>)`, with no fallback literal.
  - `"every zella token the bridge uses exists in tokens.css"`: the set of referenced `--zella-*` names is a subset of
    the names `tokens.css` declares.
  - `"no preflight"`: `index.css` imports `tailwindcss/theme` and `tailwindcss/utilities` and never bare
    `"tailwindcss"` or `tailwindcss/preflight`.
- [ ] **Step 2:** Run `node --test web/tests/shadcnBridge.test.mjs`. Expected: FAIL (file missing).
- [ ] **Step 3: Install and configure.**
  - Install `tailwindcss` and `@tailwindcss/vite`, then `npx shadcn@<pinned> init` with: style "new-york", base colour
    "neutral", CSS variables on, aliases `@/components`, `@/lib/utils`, `@/components/ui`.
  - Then replace the colour block the CLI writes with the bridge file. Mapping:

    | shadcn variable | Zella Voice token |
    | --- | --- |
    | `--background` | `--zella-bg` |
    | `--foreground` | `--zella-text` |
    | `--card`, `--popover` | `--zella-card` |
    | `--primary` | `--zella-primary` |
    | `--primary-foreground` | `--zella-on-primary` |
    | `--secondary`, `--muted` | `--zella-subtle` |
    | `--muted-foreground` | `--zella-text-secondary` |
    | `--accent` | `--zella-nav-hover` |
    | `--destructive` | `--zella-danger` |
    | `--border`, `--input` | `--zella-border` |
    | `--ring` | `--zella-focus` |
    | `--radius` | `--zella-radius-md` |
- [ ] **Step 4:** Run the test. Expected: PASS. Then run `cd web && npm run build && npm run lint`. Expected: build
  OK; lint has 0 errors and only the existing catalog drift.
- [ ] **Step 5: Review Focus 1.** Run `node tests/browser/admin-top-tabs.cjs shots` on the local backend, before and
  after this task. Expected: the same PASS lines and pixel-identical screenshots for the existing shell (compare with
  `cmp`). Any difference is a preflight leak: stop and fix.
- [ ] **Step 6: Review Focus 3.** Run `npm run build` and record the CSS size of the bundle the public link page
  loads. Expected: no more than 15 kB gzip more than before. Otherwise split the CSS so the public pages don't load
  Tailwind's utilities.
- [ ] **Step 7: Commit** ("Tailwind and shadcn, mapped to the Zella Voice tokens; no preflight").

### Task 2: shadcn components generated, one icon set

**Files:**
- Create via the shadcn CLI, in `web/src/components/ui/`: `button`, `input`, `label`, `textarea`, `select`,
  `checkbox`, `switch`, `dialog`, `sheet`, `dropdown-menu`, `tabs`, `tooltip`, `table`, `badge`, `skeleton`,
  `separator`, `sonner`.
- Modify: each generated file that imports `lucide-react` uses `<Icon name="...">` from `@/Icon` instead
  (`check`, `expand_more`, `close`, `chevron_right`).
- Test: `web/tests/oneIconSet.test.mjs`

- [ ] **Step 1: Failing test** `"no lucide anywhere"`: no file under `web/src` imports `lucide-react`, and
  `web/package.json` has no `lucide-react` dependency.
- [ ] **Step 2:** Generate the components. Run the test. Expected: FAIL (the generated files import lucide).
- [ ] **Step 3:** Swap the icons and remove `lucide-react`. Every generated animation class sits behind
  `motion-safe:` (Review Focus, `UX-19`).
- [ ] **Step 4:** Run the test (PASS), then `npm run build` and `npm run lint`.
- [ ] **Step 5: Commit** ("shadcn components, Material Symbols only").

### Task 3: Zella Voice building blocks

**Files:**
- Create: `web/src/components/zv/`, with:
  - `PageHeader.jsx`
  - `StatusBadge.jsx`
  - `StateView.jsx`
  - `DataTable.jsx`
  - `FormField.jsx`
  - `AppShell.jsx`
  - `paging.js` (the pure part of the table)
- Test: `web/tests/zvPaging.test.mjs`, `web/tests/noRawColours.test.mjs`

**Interfaces:**
- Produces:
  - `PageHeader({ title, summary?, action?: { label, onClick, icon? } })`. At most one primary action (`UX-7`).
  - `StatusBadge({ tone: "neutral"|"success"|"warning"|"danger"|"info", children })`. `children` (the word) is
    required. It renders nothing and warns in development when there is no word (`UX-14`).
  - `StateView({ state: "loading"|"empty"|"error"|"stale"|"denied", title?, detail?, onRetry? })`.
    - Loading uses skeletons.
    - Error and stale show Try again when `onRetry` is given.
    - Denied says the user lacks access.
  - `DataTable({ columns, rows, state, total, page, pageSize, onPage, sort?, onSort?, rowActions?, empty })`.
    - When `state` is not `"ready"`, it shows `StateView` instead of rows (Review Focus 5).
    - It scrolls inside itself (`UX-21`).
  - `FormField({ id, label, error?, hint?, children })`. The error is announced with `aria-live` and tied to the
    field with `aria-describedby` (`UX-18`).
  - `AppShell({ nav, current, header, children })`:
    - sidebar on screens 1024 px and wider;
    - sheet navigation below that;
    - skip link to the main content.
  - In `paging.js`:
    - `pageCount(total, pageSize): number`;
    - `pageWindow(page, count, width = 5): number[]`;
    - `nextSort(current, column): { column, dir } | null`, cycling ascending, descending, none.

- [ ] **Step 1: Failing tests.**
  - `zvPaging.test.mjs`:
    - `pageCount(0, 25) === 0`;
    - `pageCount(51, 25) === 3`;
    - `pageWindow(1, 3)` deep-equals `[1, 2, 3]`;
    - `pageWindow(10, 20)` deep-equals `[8, 9, 10, 11, 12]`;
    - `nextSort(null, "name")` → `{ column: "name", dir: "asc" }`, then `"desc"`, then `null`.
  - `noRawColours.test.mjs`: no hex, `rgb(`, `hsl(` or `-[#` in `web/src/components/**`.
- [ ] **Step 2:** Run both tests. Expected: FAIL.
- [ ] **Step 3:** Implement `paging.js` and the six components from the `ui/` primitives and tokens only. Sizes:
  - controls use `min-h-[var(--zella-tap-min)]`;
  - focus rings use `ring-[var(--ring)]`.
- [ ] **Step 4:** Run the tests (PASS), `npm run build`, `npm run lint`.
- [ ] **Step 5: Commit** ("Zella Voice building blocks on shadcn").

### Task 4: Reference page, checked in a real browser in all three looks

**Files:**
- Create: `web/src/dev/ComponentsPage.jsx`, reached at `/dev/components`.
  - Development builds only (`import.meta.env.DEV`). It is never in a production bundle.
  - It shows every block in every state, with test data labelled as examples.
- Create: `tests/browser/lib/session.cjs`, the shared harness taken from the pattern in `admin-top-tabs.cjs`:
  - `open(browser, { width, height, look, signIn?: "admin" | "owner" | null })` returns `{ ctx, page, errors }`;
  - `shot(page, name)` saves a screenshot to `docs/admin/screenshots/<name>.png`.
- Create: `tests/browser/foundation.cjs`
- Modify: `web/src/App.jsx`, only to route `/dev/components` when `import.meta.env.DEV`.

- [ ] **Step 1: Failing browser test** `foundation.cjs`. Run it against the Vite dev server for each look
  (`zella`, `classic`, `glass`, set through `data-zella-theme`) at 360x800 and 1280x900. It checks:
  - `"renders"`: no page errors, every block is visible.
  - `"axe clean"`: zero serious or critical axe violations (`tests/browser/axe.cjs`).
  - `"glass contrast"`: on Glass, the computed text and background of a button, a badge and a table cell reach
    4.5:1 (Review Focus 2).
  - `"dialog focus"`: Tab stays inside an open dialog; Escape closes only the top layer of a sheet with a dialog on
    it; focus returns to the opener (Review Focus 4).
  - `"table states"`: loading, error and empty each show their own text, and error is never "No …" (Review Focus 5).
  - `"no sideways scroll"`: `document.documentElement.scrollWidth <= innerWidth` at 360 px.
  - `"reduced motion"`: with `reducedMotion: "reduce"`, no element has a running animation.
- [ ] **Step 2:** Run `node tests/browser/foundation.cjs`. Expected: FAIL (no page yet).
- [ ] **Step 3:** Build the reference page and the route, plus `lib/session.cjs`.
- [ ] **Step 4:** Run it until every check passes. Save screenshots of the three looks at both widths.
- [ ] **Step 5:** Run `node tests/browser/admin-top-tabs.cjs` again. Expected: unchanged.
- [ ] **Step 6: Commit** ("Reference page and shared browser harness").

### Task 5: Records and pull request

**Files:**
- Modify:
  - `docs/DESIGN_SYSTEM.md`: shadcn is the component library; the bridge; the `zv/` blocks; the icon rule; no
    preflight.
  - `docs/ARCHITECTURE.md`: a note on `REQ-WEB-06`.
  - `docs/DECISIONS.md`: a new decision recording the owner's choice of shadcn and Tailwind on 13 Dec 2026, with the
    trade-off (`ARC-10`).

- [ ] **Step 1:** Write the records. Run `npm run lint` (check-dashes). Expected: 0 found.
- [ ] **Step 2:** Run the full web test loop, the build, and both browser tests. Expected: all pass.
- [ ] **Step 3:** Push and open the pull request. It includes:
  - the dependency list with versions and reasons;
  - the screenshots;
  - the CSS size before and after;
  - the tests run.

  Then comment `@codeant-ai: review`.
