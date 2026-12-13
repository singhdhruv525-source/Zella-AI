# Hand-over: shadcn admin and CRM (13 Dec 2026, evening)

Nothing here is deployed; no production change was made for this work.

## Pull requests (stacked; merge in this order)

1. singhdhruv525-source/Zella-AI#800 `claude/shadcn-admin-crm-design`: foundation (Tailwind 4 with the `tw:` prefix, shadcn
   and kit parts, bridge, zv blocks, browser harness). Fresh review and CodeAnt findings all fixed and resolved.
2. #801 `claude/design-rules-kit`: the design rules rewritten (`docs/DESIGN_SYSTEM.md`), the Zella Voice palette on the
   kit's shapes (D-282, D-283), industries in one palette (`displayIdentity`), writing rules moved to `docs/WRITING.md`.
3. #802 `claude/admin-overview-kit`: the admin Overview from the kit's Website Analytics dashboard, real data, industry
   cards as kit cards with an icon (`industryIcon`). CodeAnt points fixed.

## Owner decisions (13 Dec)

- Use the owner's shadcn UI Kit (shadcnuikit.com) for every admin and CRM page, page by page, admin first.
- Look: the Zella Voice palette (paper, midnight, coral for selected and live) on the kit's shapes (Geist, 10px, flat).
  Moodboard approved: `docs/superpowers/specs/moodboard-kit-zella.html`. No colours per industry.
- Admin home = kit Website Analytics; CRM home = kit CRM Dashboard; Businesses page = kit Users list (owner "ohk";
  owner can still switch to Project list).
- Approved packages: recharts 3.11.2, @tanstack/react-table 9.3.1, react-day-picker 10.0.2, date-fns 4.4.0,
  cmdk 1.1.1, vaul 1.1.2 (plus the foundation set in D-281).
- Classic and Glass looks are to be removed ("remove every design rule exist"): not done yet.
- Open: public link pages load the Tailwind CSS (+11 kB gzip); fixing needs code-splitting the admin; owner not asked yet.

## How to work

- Kit MCP: `https://shadcnuikit.com/api/mcp` (key in the environment's network secrets; call with a placeholder bearer).
  `list_dashboards`, `get_dashboard <id>` give a registry URL (with a short-lived token: never print or commit it).
  Install into a scratch copy first (`yes n | npx shadcn@4.23.1 add <url>`), then convert per DESIGN_SYSTEM.md §9.
- Kit tables are client side; our lists stay server paged (SCL-1): copy the kit's look onto `components/zv/DataTable`.
- Test stack: isolated Postgres (`/var/lib/postgresql/zella-sec`, port 55433), database `zov_ui` (zlive3 copy plus
  test admin `admin@zella.test` / `Test-pass-1` with a verified identity and authenticator, 9 example businesses);
  `ZDB=zov_ui PORT=54341 ZTEST_PASSWORD_AAL2=1 ZFUNCTIONS='{"owner-provision-business":8000}' node tests/browser/local-backend.mjs`;
  run `owner-provision-business/index.ts` directly with deno (it serves on 8000; `run-function.ts` can't start it since
  the function serves only when it is main); Vite dev on 5191 with `VITE_SUPABASE_URL=https://zlocal.supabase.co`
  and `VITE_SUPABASE_PUBLISHABLE_KEY=sb_publishable_local_test_only`.
- Checks: `cd web && node --test tests/*.test.mjs` (1466 pass), `node scripts/check-dashes.mjs`,
  `APP=http://localhost:5191 node tests/browser/foundation.cjs` (62 pass). `npm run lint` fails on 8 old catalog
  entries that also fail on main.

## Next

1. Businesses page from the kit Users list (server paged), mock-up with real data to the owner first.
2. Remove Classic and Glass (appearance.js, glass.css, settings Appearance), with tests.
3. Then the other admin pages in menu order, then the CRM.
