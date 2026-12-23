# Browser tests

Two kinds:

- `security-journeys.cjs`: an earlier check that runs against a stubbed backend (canned answers).
- `google-profile-choose.cjs`: the Reviews page's Google profile chooser by keyboard, and a review's buttons while the list
  is read again (stubbed backend).
- `integrations-unknown.cjs`: the Integrations page offers no action and claims nothing before a status is read (stubbed
  backend).
- `keep-forms.cjs`: a half typed form in the CRM, signup and the admin dashboard survives the sign in being checked again,
  and each case that must lock still locks (stubbed backend).
- Everything else here runs against a **real local backend**:
  - an isolated Postgres restored from `sql/baseline` (the live schema, no data);
  - test-only people and businesses;
  - a small local stand-in for Supabase's HTTP APIs (`local-backend.mjs`);
  - the real edge-function code running under Deno.

  Row security, grants, RPCs and `owner-provision-business` are therefore the real ones. Nothing is sent: no email, no text, no call.

Never point any of this at production.

## Set up (once per machine)

1. Start an isolated Postgres 16 and build the crawl database. `crawl-db.sh` builds an isolated copy of
   production now (`tests/lib/build_live.sh`; `TEMPLATE` copies another isolated copy instead) and loads the
   reference configuration into it:

   ```bash
   tests/browser/crawl-db.sh zella_ui
   # industries=28 modules=280 platform_templates=56 configurations=28 automation_defaults=191 live_switches_on=0
   ```

2. Load the test data:
   - **Reference data** (loaded by step 1): `tests/fixtures/reference_config.sql`, production CONFIGURATION copied
     read only (UI-35): industries, industry modules, industry configurations, automation defaults, Zella Voice's own
     message templates (platform templates only, never a business's) and platform settings. No customer data, no
     links, no sender addresses or numbers, no voice provider ids, no model ids; every `*_live` switch and
     `n8n_dispatch_enabled` is off. Load it into any other test database with `tests/fixtures/load_reference.sh <db>`
     (isolated server only; it refuses anything else). To refresh it from production, see the header of
     `tests/fixtures/export_reference.mjs`; `tests/fixtures/run.sh` checks the result.
   - **Test people:** `admin@zella.test` (zella_owner), `readonly@zella.test` (read_only_admin), `owner@glow.test` (owner of two businesses), `staff@glow.test`, `viewer@glow.test`. Every test password is `Test-pass-1`. These accounts exist only in the isolated database.

3. Start the backend and the functions:

   ```bash
   ZFUNCTIONS='{"owner-provision-business":54401,"staff-invite":54402,"continue-plan":54403,"reschedule-appointment":54404,"website-lead":54405}' \
     node tests/browser/local-backend.mjs
   ```

   Run each function with:

   ```bash
   SUPABASE_URL=http://localhost:54321 SUPABASE_ANON_KEY=sb_publishable_local_test_only \
     ZELLA_SERVER_SECRET_KEY=sb_secret_local_test_only ZELLA_APP_URL=http://localhost:5199 \
     deno run -A --no-lock --config web/supabase/functions/<name>/deno.json tests/browser/run-function.ts <name> <port>
   ```

   Every admin needs two step sign in (ACC-01). For page crawls, give the test admins a verified authenticator
   (`insert into auth.mfa_factors (id, user_id, factor_type, status) select gen_random_uuid(), id, 'totp', 'verified'
   from auth.users where email like '%@zella.test'`) and start the stand in with `ZTEST_PASSWORD_AAL2=1`, so a password
   sign in counts as verified. `admin-mfa-journey.cjs` checks the real set up and code screens and runs without it (the
   stand in's only working code is 123456).

4. Build and serve the app. The app only accepts `https://<project>.supabase.co`, so the tests reroute that address to the stand-in:

   ```bash
   cd web
   VITE_SUPABASE_URL=https://zlocal.supabase.co VITE_SUPABASE_PUBLISHABLE_KEY=sb_publishable_local_test_only npx vite build --outDir /tmp/zella-local
   npx vite preview --outDir /tmp/zella-local --port 5199
   ```

5. Leave the preview running and open a second terminal at the repository root (not `web`). Install axe-core for
   the accessibility scan there (pinned in `tests/browser/package.json`, installed into `tests/browser/node_modules`,
   never deployed); the crawl commands below also run from the repository root:

   ```bash
   npm ci --prefix tests/browser
   ```

   `glitch-sweep.cjs` and `page-review.cjs` stop with "axe-core is not installed" when it is missing, instead of
   reporting no accessibility problems. `glitch-sweep.cjs --no-axe` skips the scan on purpose (each page then says
   `axe: "skipped"`); a page where the scan couldn't run shows `axe-failed`. `AXE=/path/to/axe.min.js` uses another copy.

   Rerun the crawl after a UI change, on desktop, phone and dark:

   ```bash
   node tests/browser/glitch-sweep.cjs admin
   node tests/browser/glitch-sweep.cjs admin --mobile
   node tests/browser/glitch-sweep.cjs admin --dark
   ```

## Run

| Script | What it checks |
|---|---|
| `page-review.cjs <persona> [--mobile]` | Signs in through the real sign-in page (the public persona doesn't sign in) and opens every route from the app's own registries. Records crashes, error screens, failed calls, axe-core results (WCAG 2.1 AA), sideways overflow, icon words and a screenshot. Personas: admin, readonly, owner, staff, viewer, public. Set `BUSINESS=<id>` to choose the owner's business. |
| `wizard-journey.cjs` | The setup wizard: no skipping, unsaved changes (Save / Discard / Stay, focus trap), leaving and reloading, double-click, checkmarks from saved data, server-side finish checks, owner versus staff invitation. |
| `ui-journeys.cjs` | Template and customer-search scoping across two businesses, appearance (sidebar choice) save failure and retry, leaving the page (a full page load) while a save waits, the icon font blocked, automations with live-shaped data. |
| `admin-mfa-journey.cjs` | Two step sign in for every admin: an admin without an authenticator gets only their own role from the server and nothing from the database, is walked through setting one up (wrong code refused), lands on the dashboard; the only authenticator can't be removed; the next sign in asks for the code. Needs `sql/zella_admin_mfa.sql` in the test database. |
| `incident-updates.cjs` | OPS-12 and OPS-11: open in a dialog, the similar open incident warning, internal updates and Tell all active businesses, edit, an empty public status text, resolve, Load more, and no browser prompts. Needs `sql/zella_admin_permissions.sql` and `sql/zella_incident_updates.sql`. |
| `admin-sessions.cjs` | ACC-18 and ACC-30: a role change warns and then signs the admin out on every device (count shown, audited); Sign out other devices goes through the database and is audited. Needs `sql/zella_admin_sessions.sql`. |
| `admin-fresh-code.cjs` | ACC-19: adding an admin is refused without a code from the last 5 minutes, the page asks for one (a wrong code is refused), then the same change goes through; a second change within 5 minutes isn't asked again. The stand in records the code time in amr on verify. |
| `admin-self-service.cjs` | ACC-30: anonymous, a business member and an admin without a fresh code are refused; the last authenticator can't be removed on the server; removing one of two (the original stays) and adding one work from Account security, and a password change is submitted, accepted and audited (the stand in records it as a time only, so a later sign in can't check the new password) and are audited, and the password never reaches the audit log. Needs `sql/zella_admin_sessions.sql` (authenticators are removed through `zella_remove_mfa_factor`), the stand in started with `ZTEST_PASSWORD_AAL2=1` and the test admin with a verified authenticator (isolated stand in only), so a password sign in passes two step sign in without a recent code and the server answers `FRESH_CODE_REQUIRED`. |
| `admin-refusals.cjs` | ACC-15: refusals (not an admin, two step sign in not set up, a role without the permission) are recorded with ip and user agent, a flood is capped at 5 per person and reason, an unsigned call and an allowed call record nothing, and Users & access lists them in words. |
| `admin-audit-log.cjs` | ACC-12: 68 entries, 65 at the same instant, page through once each; person, date and record filters; a malformed filter or page marker is refused; export is refused for a read only admin, a member and anonymous, works for the owner with formula cells defused, is audited with its filters, and downloads from the page. |
| `support-replies.cjs` | OPS-25: a business owner sends an urgent request (alert raised), support replies and adds a note, the owner reads the reply but never the note and answers, staff read without an answer box and are refused by the database. Needs `sql/zella_support_notes.sql` and `sql/zella_support_replies.sql`. |
| `owner-onboarding-journey.cjs` | The owner onboarding journey (`/welcome/setup`), every screen from Welcome to You're all set, against the stand in api (`web/src/onboarding/fakeApi.js`, built in only with `VITE_ONBOARDING_FAKE=1`), which follows `docs/OWNER_ONBOARDING_CONTRACT.md`: focus on each step's heading, the progress bar, Finish later and resuming, Looks right and Change, the identity states, the plan, the payment waiting screen, not ready and failed loads. Screenshots at 390 wide and 1440x900, Classic and Glass. Needs no database; the header of the script has the build and serve commands. |
| `brand-check.cjs` | Sidebar logo and default theme: expanded, collapsed, frames during the transition, tablet rail, phone drawer, reduced motion, accessible name, saved looks kept. |
| `weekly-report.cjs` | Settings, Reporting configuration: the owner sees the weekly platform report's schedule, every figure with its definition and earlier weeks at 1440 x 900 and 390 px with no sideways scrolling; a read only admin without `reports.view` sees the refusal. Needs `sql/zella_weekly_platform_report.sql` and a few reports in the test database. Screenshots go to `SHOTS`. |
| `plans-approvals.cjs` | PR #227: the Plans home approvals queue against the real `owner-provision-business` function. A Custom request below a minimum raised after it was made: no reason field at first; approving is refused and a labelled, required field appears; an empty reason is refused and announced; with a reason it is approved and the reason is kept with the approver's id. A Stripe Checkout in flight and a business paying through Stripe are refused in plain words. Runs at 1280 and 360 wide with no sideways scroll; screenshots at scale 2 go to `SHOTS`. Needs the Plans and offers files and `sql/zella_plan_step_guard.sql` in the test database, and the stand in started with `ZTEST_PASSWORD_AAL2=1`. It empties the approvals queue of its database, so it runs only on a database of its own named `zapprovals_<something>` (any other `ZDB` is refused before anything is touched). Apply the files before starting the stand in, or after applying ask it to reload its function list (`POST /rest/v1/__reload_schema` with the server key), so it knows the four-argument `zella_admin_custom_plan_decide`. |
| `receptionist-emergency.cjs` | PR #235 (UX-1, NN-11): the receptionist editor, its hand over section and the settings summary say what the server does with emergencies, before `sql/zella_tool_policy_shared.sql` (the switch, and a save writes it), after it ("always urgent", and a save leaves the stored value), while it is asked ("checking") and when it can't be ("couldn't be checked"), then again after the rollback; 1280 and 360 wide with no sideways scrolling; screenshots at scale 2 in `SHOTS`. It applies and rolls back the migration on the test database and asks the stand in to reload its function list (`POST /rest/v1/__reload_schema`, server key only) after each. |
| `emergency-email.cjs` | Emergency alert email (owner decisions, 4 Dec 2026; UX-2, PRV-3): the N2 email rendered as the worker writes it (the time on the business's clock, no caller details, its button opens the call) and the CRM call view's "Emergency email" section in every state (waiting, queued, not sent as a dry run, emailed, partly sent, checking, couldn't check); a call with no emergency shows nothing; another business's call isn't opened; 1280 and 360 wide, screenshots at scale 2 in `SHOTS`. Needs `sql/zella_tool_policy_shared.sql` and `sql/zella_emergency_alert_email.sql` in the test database. |
| `record-assign.cjs [shots dir]` | Owner decision D-91 at 360 and 1280 wide: a manager gets the record's Assigned to picker; a staff member sees the assignee as text, still saves an edit to their own job, and the server refuses their direct assignment call (`ASSIGN_NOT_ALLOWED`). Needs `tests/browser/record-assign-fixture.sql` and `sql/zella_private_record_access.sql` in the test database; `APP` and `BACKEND` choose the ports. |
| `staff-own-work.cjs [shots dir]` | D-91 and D-231 at 360 and 1280 wide: staff see whose callback or lead it is and get no way to change, close or assign it, still work their own, and the server refuses the direct call. Needs `record-assign-fixture.sql`, then `staff-own-work-fixture.sql`, and #255's two SQL files in the test database. |
| `probe.cjs <email> <route> "<js>"` | Opens one page and prints a browser expression (for debugging). |

The stand-in covers the query shapes this app uses. It is not a full PostgREST or GoTrue: auth is simplified to test users with one password, storage is kept in memory, and embedded-resource filters are not supported.
