## What and why

**Owner decision (5 Dec 2026, D-107):** when the AI receptionist can't be served or synced, the business's Receptionist page shows a plain apology, never the technical text:

> Sorry, Zella Voice has a technical issue with your receptionist. We're working to fix it as soon as possible.

The technical reason (`agent_config_versions.sync_error`, `assistant_deliveries.problems`) can quote AI model settings (D-96), so it stays visible to Zella Voice admins only (AI and phone pages, through `owner-provision-business` with the server key, unchanged).

Before this, the Versions list printed `sync_error` next to the date, and any member could read it from the table (a table-wide SELECT) or from `zella_assistant_delivery_status`.

## Changes

- **Web** (`web/src/BusinessReceptionist.jsx`, new `web/src/receptionistProblem.js`): the page no longer selects or shows `sync_error`. When the published version's `sync_status` is `failed`, the Versions panel shows the apology as the existing warning banner (`role="status"`). The "Calls can't use it" pill stays. Rules: `UX-1`, `UX-10`, `BRD-1`, `BRD-2`.
- **Database** (`sql/zella_receptionist_problem_privacy.sql`, **built, not applied**). The server stops sending the reason, so hiding it is not the only protection (`UX-3`):
  - `agent_config_versions`: `authenticated` gets column SELECT on every column except `sync_error`, replacing the table-wide SELECT. Row security is unchanged. `sync_status`, the flag, stays readable.
  - `zella_assistant_delivery_status(uuid)`: `version.sync_error` and `last_problem.problems` are null for signed-in members. Server code (`auth.uid()` is null) still gets both.
  - It follows the conventions: read committed only, the `zella_schema_change` lock, an md5 guard (`ce9f2dd6...` to `2964a23d...`), an archive in `zella_function_archive`, and a column-list guard (`COLUMNS_CHANGED`, so a future column is never left unreadable without notice). Rollback: `sql/rollback/zella_receptionist_problem_privacy_rollback.sql` restores everything exactly and changes no rows.
- **Docs:** D-107 row and a §23.1f row in `docs/ARCHITECTURE.md`, `docs/MEMORY.md`, `docs/SCHEMA_STATUS.md`, `docs/admin/DEPLOY_ORDER.md`.

## Deploy order (needs the owner's approval for each step, `NN-4`)
1. Deploy the web app first. The new page never asks for `sync_error`. The old page does, so it would fail to load after step 2.
2. Then apply the migration and verify as written in `DEPLOY_ORDER.md`.

## Tests (TDD: each test was run and seen failing before the fix)
- `node --test web/src/receptionistProblem.test.mjs`: 5 tests. Before the fix it failed (module missing, then the page still read `sync_error`). After: 5 pass.
- `tests/security_fixes/receptionist_problem_privacy.sh` (isolated Postgres, its own database, dropped at the end). Before the file, 5 member cases failed: owner, manager and staff could read `sync_error`, and owner and manager got the reason from the status. After the file: **28 PASS, 0 FAIL** (15 member cases plus 13 apply, rollback and guard checks). That covers owner, manager and staff (sync_error refused, every other column still read), cross-business both ways, staff and another business's owner refused the status, anonymous refused, and server code still getting the reason. It also covers: refusal outside read committed, refusal on a changed column list, refusal on a changed function, apply twice, rollback refusing drift, an exact rollback twice, and apply again.
- Web: `npm ci`, `npm run lint` (0 errors, 33 warnings, the same 33 as `origin/main`), `npm run build` OK. All 14 unit test files: 99 pass, 0 fail (94 before plus the 5 new).
- `tests/security/run.sh` (with its own `zrecerr_sec_` database prefix): ALL PASSED, 59 PASS lines. This suite restores the 4 Nov baseline, which predates `zella_assistant_delivery_status`, so it doesn't load this migration. It is a regression check only.

## Screenshots (360 px phone and 1280 px, deviceScaleFactor 2, network mocked, nothing sent)
The real `ReceptionistEditor`, with a published version that failed: `receptionist-apology-phone-360.png` and `receptionist-apology-desktop-1280.png`. No sideways scroll and no page errors at either width. UXKIN references for an inline plain error with no codes: Coinbase error screen (`s_WHr75kV3Gjc6`) and Around error screen (`s_t_d-YzvK8toT`). The banner reuses the CRM's existing warning banner, so it adds no new pattern (D-82).

## Not done or not run
- Not applied to production, and no web deploy (`NN-4`).
- `tests/e2e`, `tests/agent_delivery_admin` and the full `tests/security_fixes/run.sh` were not run. The e2e scenario reads the status as an owner but checks no reason.
- Known, not changed: a call that can't be served (`not_ready`) tells owners "The Zella Voice team has been told what to fix", but that path raises no platform alert. The apology's "We're working to fix it" is backed by a platform alert only on the sync-failure path (`agent_sync_failed`). Owner decision needed.
- A later migration that adds a column to `agent_config_versions` must grant it to `authenticated` itself.

Rules: `UX-1`, `UX-3`, `UX-10`, `BRD-2`, `PRV-7`, `TEN-7`, `DB-1` to `DB-4`, `SEC-10`, D-96, D-107.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
