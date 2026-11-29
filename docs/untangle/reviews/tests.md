# Tests review: candidates for the owner's "Tests" extra (read only, nothing removed)

Scope: every test in /home/user/wtmain (origin/main 9835ed12): tests/ (all suites), web/src/*.test.mjs, web/src/settings/*.test.mjs,
web/tests/*.test.mjs, web/supabase/functions/**/*_test.ts, n8n/test.mjs. No database or server suite was run.

## Summary

- **What I ran (read-only node and Deno suites only):** n8n/test.mjs 435 passed, 0 failed. web/tests plus web/src tests 437 passed, 0 failed.
  Deno `*_test.ts` in 19 function folders (`--no-lock --cached-only`) 527 passed, 0 failed. tests/browser/*.test.cjs,
  transfer-privacy.test.cjs and catalog/scan.test.mjs 57 passed, 1 failed (axe.test.cjs, see Fix). catalog/drift_test.mjs is clean.
  **Side effect to know:** n8n/test.mjs rewrote every n8n/workflows/*.json through `import('./src/build.mjs')`. The output was
  byte-identical (`git status` clean afterwards), but a test should not write to the repository (see Fix).
- **Shape:** about 110 shell suites under tests/ build isolated Postgres copies and print PASS/FAIL. The node and Deno unit suites
  are in three places (web/src, web/tests, function folders), and tests/browser holds a mix of checks, crawls that only report, and
  tools. There is no CI, and only tests/catalog runs from `npm run lint`.
- **Biggest problems:**
  1. **About 75 database suites cannot run.** They default to template `zprod3`, which no longer exists. Each of them, and each
     shared lib, keeps its own list of "what production has" (tests/lib/build_full.sh, tests/security/run.sh, security_fixes/lib.sh,
     seven `APPLIED=(...)` arrays), and the lists disagree.
  2. **n8n/test.mjs has 42 tests that only check substrings of applied SQL migration files.** DB-7 forbids editing those files, so the
     tests can only fail if a migration is edited, and they never see later patches. 9 of them check only that a name exists (Remove).
     33 claim a behavior they don't exercise (Rewrite).
  3. **About 20 web and harness tests slice source text** at string markers and run it in `vm`, or regex-match JSX and SQL text. They
     test real behavior but break on any behavior-preserving refactor.
  4. **Some checks can't fail as written:** crawls that always exit 0, Vapi type checks that silently "skip" (counted as a pass), an
     async-unsafe test wrapper in n8n/test.mjs, and PASS lines printed after a loop whatever the loop found.
- **Deliberate md5 checks (not candidates):** the rollback-restores-exactly fingerprints (`fp()`, `SNAP`, `STATE`, `defs()` in roughly
  50 suites) and the production-drift guards stay. Those guards are stripe_pipeline/run.sh:21 (`9f59ce3f…`),
  alert_rules_email/run.sh:42 (`cd96d330…`), security_fixes/caller_verification.sh:119 and :123, model_defaults/run.sh:23-24,
  voice-reliability/build_phase4.py:12, prod_md5.txt, phase4_md5.txt and spam_md5.txt. They guard version-guarded migrations
  against production drift, as intended.
- **Not tests, out of scope:** tests/browser/probe.cjs, evidence-shots.cjs, isolated-db.cjs and real-kit.cjs (tools),
  tests/vapi/check-test-assistant.mjs (read-only tool that calls the real Vapi API), tests/runtime/start.sh, and the 81 committed
  crawl outputs in tests/browser/out/.

## Remove (guards no behavior)

- `tests/vapi/load-test-assistant.mjs:1`: 4-line entrypoint that always prints "Refused" and exits 1. It has no test and no other
  code path, and the only reference to it is docs/PROJECT_STATE.md:17, which would need updating.
- `tests/vapi/switch-credential-to-bearer.mjs:1`: same, a refusal stub that is never called and checks nothing (referenced only in
  docs/PROJECT_STATE.md:46 and docs/review/FINDINGS_PR48.md:17).
- `tests/vapi/test-saloon-assistant.json:1`: 470-line fixture that no script loads. Its only mention is docs/review/FINDINGS_PR48.md:18.
- `n8n/test.mjs:1228`: "the timed check is on the daily list" only checks that `'zella_queue_customer_touches'` appears in
  zella_dispatcher.sql. It doesn't check "daily", and n8n/test.mjs:134 already checks that name inside the daily group (see Duplicates).
- `n8n/test.mjs:1285`: "inbound calls … on the database side" only checks that function names appear in the applied file
  zella_inbound_calls.sql and in zella_dispatcher.sql. Both files are immutable (DB-7), so it can fail only if an applied file is edited.
- `n8n/test.mjs:1291`: "monitoring" is the same pattern: names appear in zella_monitoring.sql. It checks nothing about the 15-minute
  rhythm its title claims.
- `n8n/test.mjs:1298`: "reconnect" is the same pattern for zella_reconnect.sql: three names exist.
- `n8n/test.mjs:1304`: "lifecycle" is the same pattern for zella_lifecycle.sql: names exist.
- `n8n/test.mjs:1310`: "audit and permissions" is the same pattern for zella_audit_permissions.sql: names exist.
- `n8n/test.mjs:1316`: "staff invitations and approvals" is the same pattern for zella_staff_invites_approvals.sql: names exist.
- `n8n/test.mjs:1376`: "customer records" is the same pattern for zella_customer_records.sql: names exist, plus a text lint on an
  applied file.
- `n8n/test.mjs:1396`: "rule list: … functions exist" only checks `includes('function public.' + f)` on an applied file. If a
  function were missing, every suite that calls it would fail first.
- `tests/admin_permissions/run.sh:131`: `ok "offer fixtures created separately"` prints a PASS for fixture setup. The setup already
  exits on failure, so remove only this line (not the suite).

## Rewrite (tied to internals)

**n8n/test.mjs: SQL-text tests that claim a behavior.** Each one asserts substrings of an applied migration file. It can't see later
patches (for example, zella_run_schedule_group patched by zella_weekly_platform_report or cancellations), and it passes even when the
behavior is broken. The behavior-level rewrite is one case in the matching isolated-database suite (or the existing one, if
present), which calls the function and checks the result.

- `n8n/test.mjs:139`: "trigger-only functions are never scheduled" checks that names are absent from file text. Rewrite: read
  `zella_run_schedule_group` and cron.job on an isolated copy.
- `n8n/test.mjs:774`: calendar SQL: "token only in the vault, nothing runs until calendar_sync_live, service-role only". Rewrite:
  has_function_privilege plus a call with the switch off.
- `n8n/test.mjs:860`: voice rules, "a bad action or tool is refused". Rewrite: call the function with a bad action.
- `n8n/test.mjs:1063`: ops automation, "no delete" and revoke text. Rewrite: grant checks plus calls.
- `n8n/test.mjs:1082`: social flow, "books only a slot it offered". Rewrite: offer a slot, pick another, expect refusal.
- `n8n/test.mjs:1091`: retention, "only regulars who are overdue get a task". Asserts `having count(*) >= 3` text. Rewrite: seed
  2 visits and 3 visits and run the scan.
- `n8n/test.mjs:1144`: knowledge extras, "only new disagreements". Rewrite: run the check twice and count notices.
- `n8n/test.mjs:1149`: staff extras, "told once, escalate after a day". Rewrite: run with time moved forward.
- `n8n/test.mjs:1166`: meta SQL, "consent before calling, 24-hour window, tokens in the vault". Rewrite: calls on an isolated copy.
- `n8n/test.mjs:1186`: phone link SQL, "registered numbers win, paused numbers never fall back". Rewrite: call
  zella_business_for_number with both.
- `n8n/test.mjs:1194`: assignment, "only active, willing, present people". Asserts WHERE-clause text. Rewrite: seed members and
  call zella_pick_assignee.
- `n8n/test.mjs:1207`: customer requests, "privacy requests wait for identity checks". Rewrite: create one and read its status.
- `n8n/test.mjs:1211`: customer requests, "duplicates within a day, closing needs a note, service-role only". Rewrite: call twice,
  close without a note, check grants.
- `n8n/test.mjs:1253`: security extras, "erase needs approval, calls_view hides recordings". Rewrite: as a staff role, select from
  calls_view.
- `n8n/test.mjs:1261`: data rights, "30-day deadline". Rewrite: create a request and read due_at.
- `n8n/test.mjs:1322`: industry engine, "presets for every industry". Rewrite: count presets per industry on a seeded copy.
- `n8n/test.mjs:1331`: call integrity, `new.status := 'missed'` text. Rewrite: insert a call and read its status.
- `n8n/test.mjs:1352`: text replies, "confirm and reschedule act on the next appointment". Rewrite: send keyword texts through the
  handler.
- `n8n/test.mjs:1358`: industry templates, "healthcare names no service". This one reads seed rows. Rewrite: resolve the template
  for a healthcare business.
- `n8n/test.mjs:1365`: no marketing texts, "refused unless sms_marketing_allowed". Rewrite: call zella_prepare_sms with marketing.
- `n8n/test.mjs:1370`: knowledge insights. Names exist plus dispatcher text. Rewrite: run the detection job.
- `n8n/test.mjs:1383`: appointment flow, "nothing is marked completed from the clock". Rewrite: run the flag job and check statuses.
- `n8n/test.mjs:1399`: rule list, "only admins and the business can use them" checks only for the strings `is_platform_admin()` and
  `NOT_ALLOWED`. Rewrite: call as another business.
- `n8n/test.mjs:1430`: brain SQL, "one audited door, confirm, verify, no repeats". Rewrite: repeat a tool call and expect one row.
- `n8n/test.mjs:1437`: brain, "knowledge search limited to one business and to ready items". This is a cross-tenant claim checked
  by text (TEN-7). Rewrite: search as business B for business A's item.
- `n8n/test.mjs:1451`, `:1458`, `:1471`: call intelligence, "off until live, only blank fields, limits per business". Rewrite:
  claim with the switch off, accept a suggestion over a filled field.
- `n8n/test.mjs:1480`: new industries have rules. Text of two seed files. Rewrite: count rules per industry on a seeded copy.
- `n8n/test.mjs:1492`: notify_via routing by text. Rewrite: insert notifications under each setting.
- `n8n/test.mjs:1520`: industry fixes, "emergencies match any capitals". Rewrite: call the matcher with "EMERGENCY".
- `n8n/test.mjs:1692`: voice reliability SQL, "every booking writer locks before checking". Rewrite: a concurrency case, as in
  tests/booking/run.sh.
- `n8n/test.mjs:1735`: vapi auth, "fails closed, refuses old and repeated requests". Rewrite: call zella_vapi_authenticate with a
  stale and a replayed signature.
- The same pattern also appears inside otherwise behavioral tests: `n8n/test.mjs:1077-1078` (staff_sms text), `:1086-1088`,
  `:1109-1113`, `:1123`. Keep the runCode parts and drop or move the SQL-text lines.
- `n8n/test.mjs:1498-1500`: "own rules: only owners and admins see the screen and the database re-checks" asserts a substring of
  web/src/BusinessOwnRule.jsx. Hiding is not authorization (UX-3). Rewrite: a database case where staff calling
  zella_save_industry_rule is refused.

**Web and harness tests that slice source text or regex-match code.** The behavior-level rewrite is to export the function or hook
from a module and import it, or render the component and assert on the output.

- `web/tests/businessesList.test.mjs:40-45`: regex on CreateBusinessWizard.jsx (`const STEPS = WIZARD_STEPS;`). Rewrite: import the
  wizard's step list, or assert that the wizard's rendered steps equal WIZARD_STEPS.
- `web/tests/businessesList.test.mjs:153-164`: slices index.ts between two string markers and greps for table names. Rewrite: a
  Deno test that calls the dashboard_data handler with a fake client and checks the response keys.
- `web/tests/businessesList.test.mjs:166-175`: regexes on exact JSX (`className="owner-primary-button"`, prop spellings). Rewrite:
  render the Businesses page with and without `businesses.manage` and assert that the Create button is present or absent.
- `web/tests/businessesList.test.mjs:184-185`: regex on the exact statement `legacyIgnores(f)) { f = legacyFilters(f); …`. The unit
  part above it (178-183) is enough. Rewrite: drive the page hook.
- `web/tests/businessesList.test.mjs:195-199`: regex for `isSetupDone(b.onboarding_status)` in BusinessDetails.jsx. Rewrite: render a
  paused business and look for "Edit setup".
- `web/tests/businessesList.test.mjs:201-204`: "stat cards format counts like the footer" is one regex for `isCount(v) ? num(v)` in
  JSX, so it repeats the implementation. Rewrite: render a card with 1234 and expect "1,234".
- `web/tests/businessTabs.test.mjs:23-30`: regexes on OwnerDashboard.jsx route code and on attribute strings in BusinessDetails.jsx.
  Rewrite: route `/businesses/<id>/<tab>` through the router function and render the tabs.
- `web/tests/automationStatus.test.mjs:19-23`: regex `automationStatusPill(row.status)` on AutomationOverview.jsx. Rewrite: render
  rows with each status.
- `web/tests/tenantSearch.test.mjs:28-43`: extracts a JSX expression with a regex and evals it with `new Function`. Rewrite: move the
  plan-cell and toggle-label helpers into a module.
- `web/tests/supportNotes.test.mjs:6-12`: slices owner-provision-business/index.ts from `const missingTable =` to
  `async function ticketCreate(`. Rewrite: move ticketNotes into its own module and test it with Deno, next to the other edge tests.
- `web/tests/BusinessInbox.test.mjs:9-12`: slices InboxPage up to `\n  return (` and injects fake hooks by free-variable name. Rewrite:
  extract the data flow into a hook module.
- `web/tests/useLoad.test.mjs:7-9`: slices useLoad between `export function useLoad(` and `export function orThrow(`, so it depends on
  function order. Rewrite: move useLoad into its own module.
- `web/tests/mfaGate.test.mjs:23-25`: slices useMfaGate between two export markers. Rewrite: import it.
- `web/tests/onboardingPasswordRetry.test.mjs:7-9`: slices `async function save(event)` out of StartScreens.jsx. Rewrite: extract the
  submit handler.
- `web/tests/passwordRecovery.test.mjs:7-8` and `:61`: slices handlers out of App.jsx by marker. Rewrite: extract the handlers.
- `web/src/publicRoute.test.mjs:40-46`: regex over `const NAVIGATION = [` in OwnerDashboard.jsx to compare with ADMIN_PAGES. This
  guards a real copy (ARC-7). Rewrite: export the admin paths once and import them in both places, after which the test can go.
- `web/tests/release1_unit.test.mjs:7-11`: asserts three UI lists against literal copies written in the test, so it only changes
  when the code does. Its title says the database checks are tested elsewhere. Rewrite: compare with the SQL constraints, as
  release2/3 do.
- `web/tests/release2_unit.test.mjs:16-24`: line 20 matches exact SQL text `v_cur = '…' and p_to in (…)` in an applied file.
  Rewrite: an isolated-database case that calls zella_dispatch_status for each step.
- `web/tests/release3_unit.test.mjs:27`: exact SQL text `if p_kind = 'inspection_failed' then raise exception 'NOT_VALID'`.
  Rewrite: call it and expect NOT_VALID. The list-versus-constraint checks at :18-23 and :30-33 are drift guards. Keep them, but they
  read applied files, so a later migration's constraint is invisible to them.
- `tests/browser/report-schedule.test.cjs:5-10`: regexes on BusinessSettings.jsx (the `key=` template, `const LEAD`, function
  slices). Rewrite: extract the schedule loader into web/src and test it there.
- `tests/browser/glitch-proxy.test.cjs:6-7`, `tests/browser/glitch-sweep.test.cjs:6` and `:58`, `tests/browser/harness-safety.test.cjs:101`
  and `:111`: test the harnesses by slicing their own source at text markers (`await ctx.route(`, `fails=0`, a check() label).
  Rewrite: export the routing, seed and loop functions from the harness modules.
- `web/supabase/functions/voice-rules/logic_test.ts:209-212`: reads index.ts and asserts that `recordRefusal(` appears before
  `return respond({ error: "Unauthorized" }, 401` without an await. Rewrite: run the handler with a slow refusal recorder and check
  that the 401 returns first.
- `web/supabase/functions/platform-emails/logic_test.ts:78-85`: passes whether notificationEmail throws or returns an empty subject.
  Decide the contract and assert one outcome.
- `web/supabase/functions/owner-provision-business/access_test.ts:136`: `.catch(() => {})` discards the error, so a handler that
  silently succeeded without writing would pass. Assert the rejection (InputError 422), as on line 133.

**SQL tests that read function bodies.**

- `tests/review_sql/test.sql:286-288`: `position(<code text> in pg_get_functiondef(...))` for the dispatch default, the admin_messages
  tie-break and the config restore. Rewrite: for the tie-break, insert two messages with the same created_at and check the order. For
  the default, delete the setting and call zella_dispatch_n8n with no HTTP.
- `tests/rollback_security/check.sql:18-21`: line 18 finds the regex text inside zella_receive_inbound_email, then lines 20-21 run
  Postgres `substring` on a copy of that regex written in the test, not the function. Rewrite: call zella_receive_inbound_email for a
  32-character token address and expect it to resolve. The same applies to `tests/rollback_security/run.sh:40`.
- `tests/model_defaults/run.sh:26` (`FALLBACKS` regex over prosrc) and `:73`: prosrc LIKE for `zella_spam_claim_work`. Rewrite: call
  the claim with no model set (lines 53-58 already do this for the other three).
- `tests/model_defaults/run.sh:44` and `tests/silence_timeout/run.sh:138`: read the accepted model list out of the function body with
  `regexp_match(prosrc, 'v_vapi_models text\[\] := array…')`. Rewrite: expose the list through a small server-only function or a
  setting, so the test doesn't parse code.
- `tests/alert_rules/run.sh:34` and `:43`: count callers with `prosrc like '%zella_platform_alert(%'`. That's a code search, and it
  misses dynamic calls. Keep it as a lint if wanted, but it doesn't test the alert rules.
- `tests/business_moments/run.sh:91`, `tests/weekly_report/run.sh:39` and `:185`, `tests/cancellations/run.sh:53`,
  `tests/email_delivery/run.sh:115`, `tests/incident_updates/run.sh:25`: check whether a job name or permission call appears in a
  function body. These are acceptable only until the schedule lists are data. Rewrite: once jobs are rows (ARC-6), select them.

**Checks that can't fail as written.**

- `n8n/test.mjs:10-12`: the `test()` wrapper is synchronous, so the async tests at `:129` and `:1097` count as passed before they
  run. A failure in them becomes an unhandled rejection after the count. Rewrite: make the wrapper await and report, or use node:test.
- `tests/features/languages_after.sh:10`, `tests/voice-reliability/run_all.sh:100`, `tests/silence_timeout/run.sh:147-148`: when the
  npm registry or deno is unreachable they print "skip" and the suite still ends ALL PASSED. Rewrite: count skips in the final line,
  and fail unless `ALLOW_SKIP=1`.
- `tests/admin_templates/run.sh:47`, `:64` and `:70`, `tests/admin_contact_lookup/run.sh:76`, `tests/provisioning_retry/run.sh:46`:
  an unconditional `ok "…"` follows a loop of `|| bad`. The exit code is right, but the log shows PASS for a check that just FAILED.
  Rewrite: `before=$fails; loop; [ $fails = $before ] && ok …`.
- `tests/browser/page-review.cjs`, `page-sweep.cjs`, `glitch-interact.cjs`, `industry-review.cjs`, `industry-journey.cjs` and
  `visual-a11y.cjs` always exit 0, even with CHECK, FAIL or axe rows. They are reports, not gates. Rewrite: exit 1 when any row is
  bad, or keep them and say in tests/browser/README.md that they never fail.
- `tests/workflows/run.sh:12`: reads the PENDING list by `sed`-parsing tests/deploy/run_all.sh, so a formatting change there breaks
  this suite. Rewrite: one pending-list file that both read.

## Fix (fails without a bug)

- **Template `zprod3` is gone. One root fix:** build the template from sql/baseline plus a single "production state" list, and give
  it one name. Today `TEMPLATE:-zprod3`, `BASE:-zprod3` or `"zprod3"` is hard-wired in:
  - tests/admin_contact_lookup/run.sh:12, admin_detail/run.sh:11, admin_mfa/run.sh:9, admin_permissions/run.sh:10,
    admin_routing_missing/run.sh:11, admin_sessions/run.sh:10, admin_templates/run.sh:13, agent_delivery_admin/run.sh:13,
    ai_eval_admin/run.sh:12, alert_rules/run.sh:13, alert_rules_email/run.sh:13, automations_live/run.sh:12,
    automations_resume_all/run.sh:12, brain_safety_rules/run.sh:14, browser/crawl-db.sh:13, business_creation_key/run.sh:10,
    business_export/run.sh:14, business_moments_job/run.sh:10, business_purge/run.sh:15, cancellations/run.sh:9,
    cartesia_voices/lib.sh:8, connection_state/run.sh:12, connection_state/pages.sh:9, data_retention/run.sh:12,
    dispatch_response/run.sh:13, document_orphans/run.sh:9, document_requests/run.sh:11, draft_delete/run.sh:16, fixtures/run.sh:9,
    go_live_reads/run.sh:9, incident_updates/run.sh:11, industry_data/run.sh:14, industry_data/function.sh:12,
    industry_modules/run.sh:15, invitation_cancel/run.sh:11, job_intent/run.sh:12, member_admin/run.sh:10,
    number_orders/run.sh:13, owner_onboarding/run.sh:14, owner_onboarding/e2e.mjs:21, pack_grant/run.sh:10, plans_list/run.sh:11,
    platform_email_actions/run.sh:12, provisioning_retry/run.sh:12, recording_policy/run.sh:12, retention_purge/run.sh:13,
    retry_event/run.sh:13, security_fixes/lib.sh:6, status_honest/run.sh:12, stripe_pipeline/lib.sh:10, support_notes/run.sh:9,
    support_replies/run.sh:12, voice_admin/run.sh:13, weekly_report/run.sh:14.
  - Through the libs: all 12 stripe_* suites (stripe_pipeline/lib.sh), the 10 security_fixes/*.sh suites (lib.sh), and
    admin_languages, silence_timeout and voice_samples (built from cartesia's `zcar_main`).
  - The production-state lists also disagree. tests/lib/build_full.sh:12 says zella_platform_roles_fix "is NOT live", while
    tests/security/run.sh:10 applies it as if live. security_fixes/lib.sh:17-18 parses docs/SCHEMA_STATUS.md instead. The
    `APPLIED=(...)` arrays in tests/assistant, e2e, knowledge, plans, reports, tables and windows run.sh are each a separate copy.
- `tests/browser/admin-refusals.cjs:19-20`: inserts a `platform_admins` row for nofactor@lanea.test with no verified
  `auth.identities` row. The live trigger zella_platform_admin_email_check (sql/zella_review_sql_fixes.sql:2241) refuses it with
  ADMIN_EMAIL_NOT_CONFIRMED. Fix: insert the identity first, as tests/review_sql/test.sql:207 does. About 50 other fixtures insert
  platform_admins without an identity (for example admin_permissions, alert_rules, retry_event and owner_onboarding). They will fail
  the same way on any template that includes zella_review_sql_fixes.sql. I couldn't confirm which ones without running them.
- `tests/browser/axe.test.cjs:6-9`: "loadAxe reads the pinned copy" fails unless `npm ci --prefix tests/browser` has been run. It
  failed here, 1 of 58. Fix: skip with the install message when node_modules is absent, or make the install a documented step of
  the runner.
- `tests/booking/run.sh:16-18`: `sleep 0.7` stands in for "the first transaction holds its lock". On a slow machine the second write
  goes first and the test fails without a bug. It also writes fixed /tmp/zb_race*.txt names, so parallel runs collide. Fix: poll
  pg_stat_activity for `PgSleep`, as tests/draft_delete/run.sh:99 does, and use mktemp.
- `tests/admin_sessions/run.sh:78-79` and `:92-93`: the same `sleep 0.7` race for the LAST_FACTOR and LAST_OWNER checks. Fix: the
  same pg_stat_activity wait.
- `n8n/test.mjs:130` and `:1098`: `await import('./src/build.mjs')` runs the builder, which writes n8n/workflows/*.json
  (n8n/src/build.mjs:9). So the test suite silently regenerates the committed files. If they were stale, the run would fix the
  working tree instead of failing (AUT-8, REL-10). Fix: move FOLLOWUP_KINDS and FOLLOWUP_EMAIL_KINDS into a side-effect-free module
  that both build.mjs and the test import.

## Duplicates

- `n8n/test.mjs:1228-1230` duplicates `n8n/test.mjs:134-136`. Line 135 already checks that zella_queue_customer_touches is in the
  daily group (and is stricter). Remove 1228.
- `tests/model_defaults/run.sh:68-72`: the prosrc LIKE checks for zella_claim_call_insights, zella_claim_gap_drafts and
  zella_review_claim_ai repeat the behavior asserts at `tests/model_defaults/run.sh:53-58`, which call the same three functions
  without a model. Remove 68-72 and keep 73 (spam) until it has a behavior case.
- `n8n/test.mjs:1504-1517` overlaps `web/tests/notificationStyle.test.mjs:32-53`: the n8n suite tests web/src/zellaVoice.js (voiceTitle
  and warm, terminology and industry wording). Move the unique cases (unknown kind left alone, warm() keeps the text, emergency stays
  plain) into notificationStyle.test.mjs and drop them from n8n.
- `web/tests/auditActions.test.mjs:16-18` ("every action the old label list knew still has a label") covers the same thing as
  `tests/catalog/drift_test.mjs:72-75` (every ownerFormat.js ACTION_LABELS key is a catalog action), given that
  auditActions.test.mjs:11-14 pins ACTION_LABELS to the catalog. Keep one, the lint one, since it runs from `npm run lint`.
- `tests/features/languages_after.sh:1-10`, `tests/voice-reliability/run_all.sh:90-100` and `tests/silence_timeout/run.sh:136-148`
  are three copies of the "generate an assistant and `deno check` it against Vapi.CreateAssistantDto" harness, each with its own
  silent-skip branch. The inputs differ, so keep all three cases, but share one helper. That fixes the skip in one place.
- Same rule tested twice by copy: `web/supabase/functions/owner-provision-business/mask_test.ts:6` pins mask.ts to a list of outputs
  copied from zella_admin_mask on the now-gone zprod3. If the SQL rule changes, this test won't know. Cover it with one
  isolated-database case that compares both, or drop the copy (ARC-7).
