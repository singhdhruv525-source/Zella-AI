## What

The auto reload monthly spending limit can't go above the plan's (owner decision PL4, 5 Dec 2026, D-106;
REQ-BIL-23). Fixes `docs/admin/PLAN_LIMITS_AUDIT.md` (PR #280) section 4 row 4: until now any limit up to $100,000
was accepted.

**Price list values, confirmed:** `sql/zella_pricing_v11.sql` stores `default_spend_cap_cents` as Core 10000, Nova
30000 and Apex 60000 ($100, $300, $600). Custom has no row ("in the contract"). These match `docs/ARCHITECTURE.md`
§17.0 and the audit.

`sql/zella_auto_reload_cap_max.sql`:
- `zella_auto_reload_cap_max_for(business)` (server only) returns `{ max_cents, source }`:
  - a Zella Voice owner's value for this business (`override`);
  - else Core, Nova or Apex from the price list (`plan`), using the plan's own price list version when it records
    one;
  - else today's $100,000 (`platform`). That covers Custom until an owner sets its contract's cap, base, pro, no
    plan, and no price list.
- `zella_auto_reload_cap_max(business)`: the same read, for the business's active owner only. Admins, other
  businesses and signed out callers get `NOT_ALLOWED`.
- `zella_auto_reload_save` refuses above that with `CAP_ABOVE_PLAN`. This is an exact text replacement, md5 guarded
  (`DB-3`) and archived. Every earlier check is unchanged.
- `zella_admin_set_auto_reload_cap_max(business, max_cents, reason)`: either Zella Voice owner (D-80), with two step
  sign in and a reason. Null clears it; at most $100,000. It writes one audit row (`billing.auto_reload_cap_max_set`,
  before, after and the reason). The values live in `auto_reload_cap_overrides` (row security on, no grants).
- Locks: `zella_billing_chain`, then `zella_schema_change`. Both are taken by the file and by its rollback.

Web (Settings > Billing > Auto reload): under the monthly limit it says "Your plan allows up to $100 a month." (or the
owner's raised value). A higher value is said, and Save is disabled, before sending. A saved limit above the maximum
gets a warning: "Your saved limit of $250 is above your plan's highest, $100. Save a limit of $100 or less." If the
read fails, the form says so; it never shows "no limit" (`UX-1`). Before the database update, the read doesn't exist
and the form keeps today's behavior. The server refuses regardless (`UX-3`). Phone pattern references from UXKIN
(D-82): Revolut settings (screen 56) and Structured "Setting energy limit": the limit is stated as helper text under
the field.

## Existing saved limits above the new maximum (`DB-5`, your instruction)

They are not rewritten. The count method is in DEPLOY_ORDER. Before the price list is applied it is 0 by
construction. After that, there is a read only catalog join, and a one line check after applying (both run on an
isolated copy, both 0). I didn't build anything for them. The proposal is in DEPLOY_ORDER:

- (a) Before payments go live, a reload counts the lower of the saved limit and the maximum. That is one change in
  `zella_billing_maybe_reload` and `zella_call_gate`, in the billing chain.
- (b) Each affected owner is told once in the app.
- Or (c) a Zella Voice owner raises that business's maximum.

## Choices I made (please check)

- Custom, base, pro and no plan keep today's $100,000 until an owner sets a value. I didn't invent a Custom number.
- There is no admin screen for raising the limit. It is a database function for now.

## Tests (isolated Postgres only)

- `tests/auto_reload_cap_max/run.sh`: 11 PASS, exit 0. The run applies `zella_admin_plans_page.sql` and
  `zella_pricing_v11.sql` first. Without the migration it fails (watched failing first). It checks:
  - Core, Nova and Apex at their exact maximum and one cent above;
  - base and Custom keep today's rule;
  - only the business's owner reads it;
  - a saved $250 is kept as it was;
  - owner only, MFA, reason, range, clear, audit.
  - On production's state without the price list, every business keeps $100,000.
  - Second apply changes nothing; rollback twice is exact, and refuses while an override is saved
    (`OVERRIDES_SET`).
  - Drift is refused; `ISOLATION_REQUIRED`; both locks.
- Web: `npm ci && npm run lint && npm run build` pass. `web/tests/autoReload.test.mjs` goes from 3 to 6 (watched
  failing first). Unit tests overall: 1,204 passing on main, 1,207 here, 0 failing.
- Security suite (renamed database copies): 59 PASS, ALL PASSED.
- Screenshots (component harness with stubbed reads, no backend; 360 px and 1280 px, deviceScaleFactor 2, no sideways
  scroll): `limits-shots/auto-reload-cap-phone-360.png`, `-desktop-1280.png`,
  `auto-reload-cap-above-phone-360.png` and `-desktop-1280.png` (in the agent's scratchpad).
- Not run: the partner path through `zella_platform_approver_kind` (that file isn't on main), a lock race, and the
  edge deno suites (no edge code changed; only the shared catalog label).

## Production impact and rollback

Built, not applied (`NN-4`). Rollback: `sql/rollback/zella_auto_reload_cap_max_rollback.sql`.

Docs: SCHEMA_STATUS, DEPLOY_ORDER, MEMORY, ARCHITECTURE §17.0, D-106 and §23.1f.

Rules: `BIL-5`, `BIL-8`, `BIZ-7`, `DB-3` to `DB-5`, `DB-13`, `TEN-6`, `SEC-17`, `SEC-18`, `UX-1`, `UX-3`, `QA-3`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
