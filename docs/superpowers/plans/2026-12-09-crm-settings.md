# CRM Settings (batch 1) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rebuild the business Settings as a settings home (search, needs your attention, section cards in four groups)
over 12 sections, with tabbed merged pages, moved pages and redirects for every old address.

**Architecture:** The new structure is plain data in `web/src/settings/settingsMap.js` (pure, tested with node:test).
Every new page and tab names the old registry pages (`"<section>/<page>"`) it shows, so the existing page components
in `BusinessSettings.jsx`'s `registry(w)` are reused unchanged. A new `SettingsHome.jsx` draws the home, the section
view and tabs; `BusinessApp.jsx` resolves old addresses through `settingsMap.resolveSettings` and redirects.

**Tech Stack:** React 19 with Vite, node:test, Playwright (preinstalled) for screenshots.

**Spec:** `docs/superpowers/specs/2026-12-09-crm-settings-design.md` (with `2026-12-09-crm-redesign-design.md` and
`crm-feature-map.md`, Settings rows).

## Global Constraints

- Colours, type and spacing only from `web/src/styles/tokens.css`; no new token.
- Writing guide (`docs/DESIGN_SYSTEM.md`): sentence case; no dashes in text; US spelling; "and", not "&"; "AI
  receptionist"; "Zella Voice" in full; "Try again" for a failed load; a figure that didn't load is a small note.
- Every screen works at 360 px and 1280 px+ with no sideways scroll (`UX-21`); phone targets at least 44 by 44.
- Phone layouts cite UXKIN references (D-82).
- No authorization, tenant or database change: each page keeps its data calls and its role checks (`NN-*`).
- A screen element with no backing data is not drawn (no payment method row, no seats badge, no plan badge).
- Commits end with exactly `Claude-Session: https://claude.ai/code/session_013Va58JdJpyGbAfXAEmDqgK`; no model names.

## Review Focus

1. **An old address with a tab or extra segment** (`settings/billing/calling`, `settings/crm/fields/x/y`): lands on the
   right page and tab, never "page not found". Test in Task 1.
2. **The calendar sign in return** (`/app/settings/calendar/connections#calendar_code=...` and `?calendar=failed`):
   the redirect keeps the query and the fragment so the Integrations page finishes the sign in. Test in Task 1.
3. **A business without tables** never sees "Tables and seating"; a restaurant does. Test in Task 1.
4. **The integration summary failing to load** shows the home without its rows and a small "Some checks didn't load"
   with Try again, never an error page. Test in Task 2 (pure `attentionRows`).
5. **A role that can't change a page** still sees the page's own read only banner (the component is unchanged).
   Checked in review screenshots with `role=viewer`.

## UXKIN references (D-82)

Studied as patterns only (`docs/superpowers/specs/2026-12-09-crm-phone-design.md`):
- Asana, Settings (https://uxkin.com/apps/a_3cSD2P0Mx_V4?platform=ios&screen=s_5Hg0dAHpZaZY): the home as grouped lists under short group names.
- Revolut, Settings (https://uxkin.com/apps/a_lPGm_qNq1W5o?platform=ios&screen=s_EYu1z9tCWmJA): a section as rows (icon, name, status), a back arrow.
- Arc Search, Manage settings journey (https://uxkin.com/apps/a_dF1x-i5a5_t6?platform=ios&journey=j_a2sH4FHtR0Zi): search above grouped lists, results as title and a second line, the back button naming where it goes.
- DailyArt screen 45 (https://uxkin.com/apps/a_1iREufVGR7zX?platform=ios&screen=s_MUXN9A5_h7nE) and Bump screen 30 (https://uxkin.com/apps/a_fA3uZ9WdeS98?platform=ios&screen=s_Wx3LiDw4smtn), account settings: the person's own settings apart, at the end.

---

### Task 1: The settings structure as data

**Files:** Create `web/src/settings/settingsMap.js`, `web/tests/settingsMap.test.mjs`,
`web/tests/fixtures/settingsOldPages.json` (the 95 `section/page` ids of today's registry, frozen).

**Interfaces (produces):**
- `HOME_GROUPS: [{ key, label, sections: string[] }]` (four groups) and `PERSONAL = "me"`.
- `SECTIONS: [{ key, label, icon, blurb, pages: [{ key, label, from: string[], tabs?: [{ key, label, from: string[] }],
  needs?: "tables", term?: (term) => string }] }]` (12 sections plus `me`).
- `MOVED_OUT: { [oldId]: { page: string, notice?: string } }`; `HIDDEN: string[]`.
- `resolveSettings(section, page, tab, { tables })` returns `{ kind: "home" | "section" | "page", section, page, tab }`
  or `{ kind: "redirect", to: string, notice?: string }` (`to` is `settings/<s>/<p>[/<t>]` or a menu page key).
- `sectionsFor({ tables })`, `searchSettings(query, sections, keywordsOf)`.

- [ ] Red: tests that every fixture id is in exactly one of a page's `from`, a tab's `from`, `MOVED_OUT` or `HIDDEN`;
  every fixture id resolves (as `section`, `page`) to a page or redirect, and a redirect's target resolves to a page;
  the three tab cases (`billing/calling` to `settings/billing/usage/calling`); old section alone (`automations`) to its
  menu page; `industry/tables` hidden without tables; unknown ids return `{ kind: "page" }` of the section's first page
  with `wrong: true`.
- [ ] Green: write the module. Commit `feat(settings): settings structure as data`.

### Task 2: Settings home, section view and tabs

**Files:** Create `web/src/settings/SettingsHome.jsx`, `web/src/settings/settingsHome.css`,
`web/src/settings/settingsHealth.js`, `web/tests/settingsHealth.test.mjs`; modify `web/src/BusinessSettings.jsx`
(`BusinessSettingsPage` draws `SettingsHome`; add `security/approvals`; export the moved components).

**Interfaces:** `attentionRows(w, summary, error) => [{ key, title, detail, to }]` (at most four);
`sectionStatus(w, key) => { text, tone } | null` (industry name, AI receptionist state, phone connected).

- [ ] Red: `attentionRows` gives "Your phone number isn't connected" when `phone_connected` is false, nothing for a
  healthy workspace, at most four rows, calendar row only for a connection that needs attention (not "Not connected"),
  failed texts and emails rows from the summary, nothing from a failed summary.
- [ ] Green, then the view: home (search, attention, four groups of cards, My profile apart), section (page list and
  page; phone shows one at a time with a back button), tabs (`role="tablist"`, address keeps the tab).
- [ ] Commit `feat(settings): settings home, sections and tabs`.

### Task 3: Moves and redirects in the app

**Files:** modify `web/src/BusinessApp.jsx` (read the tab segment; redirect with `navigate(..., { replace: true })`
keeping search and hash; Reports shows Reporting preferences; Reviews shows the review link; Integrations shows
Calendar accounts; Automations shows event list and "You might also need"); `web/src/navigation/navConfig.js` (the
menu's Notifications item, which opened notification history, is removed: history is the bell).

- [ ] Red: `readSettingsRoute` test for `settings/billing/usage/calling` and the pay route unchanged.
- [ ] Green, whole suite, commit `feat(settings): moved pages and redirects`.

### Task 4: Docs, feature map and review

- [ ] `PRODUCT.md` Settings section, `DESIGN_SYSTEM.md` settings home pattern, `MEMORY.md`, feature map row for
  `security/approvals`.
- [ ] Screenshots at 1280 and 390 (dental, HVAC, restaurant), contrast in Classic and Glass, focus and 44px, lint.
