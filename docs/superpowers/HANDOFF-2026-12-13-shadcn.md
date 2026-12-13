# Hand-over: shadcn admin and CRM (13 Dec 2026)

Branch `claude/shadcn-admin-crm-design`. Nothing here is deployed; no production change was made for this work.

## Where things stand

- Spec: `docs/superpowers/specs/2026-12-13-shadcn-admin-crm-design.md` (approved "start").
- Plan: `docs/superpowers/plans/2026-12-13-shadcn-step0-foundation.md`. Tasks 1 to 4 are done and committed (see the
  ledger in `.superpowers/sdd/2026-12-13-shadcn-step0-foundation/progress.md` if the workspace still exists; the commit
  messages hold the same rulings). Task 5 (docs and the pull request) is not done.
- After Task 4 the owner said they did not like the plain shadcn look. The parts were restyled to the approved
  Zella Voice look (pill buttons through `--zella-radius-control`, Inter Tight page headings, coral bar on the selected
  menu item, lifted cards, strong control lines, logo and workspace card, full top bar). A browser check
  ("Zella Voice look") guards it. `tests/browser/foundation.cjs`: 49 passed, 0 failed.
- Mock-ups (development only, `/dev/mockups/<page>`, pictures in `docs/admin/mockups/`): menu-today, menu-shadcn,
  overview, businesses, settings. Sent to the owner; not approved.
- Navigation map for the owner: `docs/superpowers/specs/navigation-map.html` (published as an artifact).

## Owner decisions so far (13 Dec)

1. Admin menu: owner asked "ask shadcn what should exist". shadcn's admin blocks (dashboard-01, sidebar-07) were read;
   the result is the `menu-shadcn` mock-up. Waiting for the owner's choice.
2. Settings as one row of category tabs with the category's pages in a dropdown: approved.
3. British spellings in industry words: use American English (Color cards, Enrollments, Counselors, Travelers):
   approved. Needs a reviewed database change, not yet written.
4. One "yes" in the owner's reply was not tied to a decision (3, 5 or 6 in the navigation map). Ask.
5. The owner has bought **shadcnuikit.com** (premium) and wants every admin and CRM page built from its dashboard and
   CRM templates. The kit has an MCP server: `https://shadcnuikit.com/api/mcp`, bearer key.

## What the next session must do first

1. Check the owner added the kit key (environment settings, Network secrets: host `shadcnuikit.com`, header
   `Authorization`, value `Bearer <key>`). If `get_environment` lists no secret for that host, ask the owner; never ask
   for the key in chat.
2. Reach the kit's MCP server (`claude mcp add --transport http shadcnuikit https://shadcnuikit.com/api/mcp`, with a
   dummy bearer value: the proxy puts the real key in). List every template and component it offers.
3. Map each kit template to a Zella Voice admin page (spec section 7, 18 pages) and CRM page, and send the map to the
   owner. One CRM driven by each industry's configuration, never a copy per industry (BIZ-10).
4. Rebuild the mock-ups from the kit's layouts, in the Zella Voice look, and get the owner's approval before building
   any page.

## Rules that keep holding

- Kit code is converted from Next.js and TypeScript to this Vite and React app: `tw:` class prefix, Material Symbols
  through `web/src/Icon.jsx` (no lucide), colours only from `--zella-*` tokens through `web/src/styles/shadcn-bridge.css`,
  tap targets `--zella-tap-min`, `motion-safe:` animations. `web/tests/noRawColours.test.mjs`,
  `oneIconSet.test.mjs` and `shadcnBridge.test.mjs` enforce these.
- New dependencies pinned to exact versions at least two weeks old.
- Old pages must not change: shadcn parts are styled only inside `[data-slot]` or `.zv` (`web/src/styles/zv-base.css`).
- Known, unrelated: `npm run lint` fails on 8 catalog entries in `sql/zella_form_lead_match.sql` and
  `sql/zella_reminder_unknown.sql` (also on main). `web/tests/appearanceLoad.test.mjs` must run from `web/`.
- Dev server for browser checks: `cd web && VITE_SUPABASE_URL=https://zlocal.supabase.co
  VITE_SUPABASE_PUBLISHABLE_KEY=sb_publishable_local_test_only npx vite --port 5191`, then
  `APP=http://localhost:5191 node tests/browser/foundation.cjs`.
