# Untangle decision log: Zella Voice

**Status: plan only. No code has changed.** Each fix below becomes its own small pull request, approved by the owner
(`REL-5`, `AGT-3`). Any database fix ships as a new version-guarded migration with a tested rollback, and goes live only
after the owner approves it (`DB-3`, `DB-7`, `NN-4`).

- **Method:** the `untangle-codebase` skill (caldoai/skills). Seven read-only reviews asked one question everywhere:
  *should these pieces change together?* Their files are in `docs/untangle/reviews/`, with about 870 findings, each given
  as `path:line`.
- **Code reviewed:** `main` at `9835ed12`, covering web 59.6k lines, edge functions 22.4k, SQL 85.9k, n8n source 3.0k and
  tests 88.6k.
- **Production:** checked read-only on 2026-11-29 to confirm the bugs below.
- **Extras chosen:** **Tests** (see section C: nothing is removed without the owner's yes on each item). **Comments**:
  not chosen.

---

## A. Confirmed bugs (fix before any refactor)

These are behavior bugs, not tangles. Every one was checked in the code, and in production where possible. **All of them
are dormant today**, because every scheduler group (`zella_jobs_*`) and the n8n dispatcher are switched off in production
and texting is not live. Each one becomes real on the day those switches are turned on, so they come first.

| # | Bug | Rule | Evidence | Fix |
|---|---|---|---|---|
| A1 | A reminder stuck in `sending` is reset to `pending` by its **due time**, not by when it was claimed. After any backlog over an hour, a reminder claimed a moment ago is reset at once and **sent twice**. Reminders also store no claim time and no provider id, so nothing can reconcile them. | `ARC-4`, `BE-4` | Live `zella_check_engine_health`: `where status = 'sending' and due_at < now() - interval '60 minutes'`. Source `sql/zella_review_sql_fixes.sql:1487` | Fix 2 (queue life cycle): `sending` past its claim timeout becomes `unknown` and is reconciled with the SMS log by dedupe key before any retry. |
| A2 | A follow-up task (including call tasks) `in_progress` for 30 minutes goes back to `pending` and is **done again**: a call can be dialled twice, and its real result is then ignored. | `ARC-4`, `BE-4` | Live `zella_recover_orphaned_work`. Source `sql/zella_staff_ops.sql:123` | Fix 2. |
| A3 | When the provider's answer is lost (timeout, no status), the send is recorded as `failed` instead of `unknown`. A retry can then **send twice**. | `ARC-4` | `n8n/src/sms-after-send.js:7-14`, `n8n/src/call-after.js` | Fix 2. The worker reports "no answer", and the database marks it `unknown`. |
| A4 | After-hours auto-replies are created as `reply_after_hours` tasks, but neither the dispatcher nor the claim knows that kind, so they **sit pending forever**. | `AUT-4`, `ARC-7` | Live `zella_handle_inbound_sms_keyword` creates them. Live `zella_dispatch_n8n` `v_text_kinds` and `zella_claim_followup_texts` omit the kind. 0 rows today. | Fix 4 (one message-kind registry). |
| A5 | An opt-out from a number not yet linked to a customer is saved as **marketing only**, because the purpose defaults to `'marketing'`. Service texts to that number may still be allowed. | `NN-8` | `sql/zella_automation_foundation.sql:309,325` and `n8n/src/router-route.js:35`. A known customer is safe: their `do_not_*` flag is set for the whole channel. | Fix 3 (one send check; opt-out is one write that covers every purpose and cancels queued work). |
| A6 | Cancellation emails go straight to an n8n webhook, **bypassing the platform email queue and the `email_live` switch**. | `ARC-8`, `NN-3` | `owner-provision-business/index.ts:3024,3118,3158` | Fix 5. Send through `zella_queue_platform_email`. |
| A7 | The "undo cancellation" signed link **never expires**: it carries only the business and the date. | `SEC-16` | `continue-plan/index.ts:42-63` | Fix 6 (one signed-link helper with expiry). |
| A8 | Three functions allow any origin (`*`). Sign-in or a signed link is still required, so this is a rule gap, not an open door. | `SEC-15` | `calendar-connect/index.ts:20`, `record-files/index.ts:16`, `continue-plan/index.ts:26` | Fix 6. |

Reported by the reviewers but **not yet verified by me**:

- The 144-action admin endpoint has no rate limit (`SEC-12`).
- Google leads start an automatic call with no consent check (`COM-14`).
- The Meta outbox never checks opt-out (`NN-8`).
- Reminders have no contact-hours window (`COM-3`).
- The per-customer contact ceiling (`COM-4`) does not exist.
- Plan change and `zella_stripe_customer` ignore test-versus-live mode.

Each is checked before its fix is written.

---

## B. The redesign: eight fixes, each listed above the problems it solves

The findings come from about eight root causes. Fixing one root cause removes dozens of findings at once. They are in
the order to do them: each one makes the next one safer.

### Fix 1. Make the live database reproducible from the repository
Keep one apply-order manifest (`sql/MANIFEST`) and a "current definitions" snapshot taken read-only from production. Use
one test-build library that reads them, and rebuild the clean test template. Mark superseded "safe to re-run" files as
not to be run.
- 1,182 functions, 219 of them defined in more than one file. There is no apply order, so the repo cannot say which body
  is live (`reviews/sql-messaging.md`, `reviews/sql-tenancy.md`, appendix).
- 123 files rewrite live functions with `replace(pg_get_functiondef(...))`. For `zella_claim_reminders`, `zella_ai_tool`,
  `zella_ai_voice`, `zella_dispatch_n8n` and `zella_prepare_sms`, **no file holds the live body**.
- About 75 database test suites cannot run: they need template `zprod3`, which no longer exists. Seven `APPLIED=(...)`
  lists disagree (`tests/lib/build_full.sh`, `tests/security/run.sh`, `tests/stripe_pipeline/lib.sh` ...).
- `sql/zella_run_all.sql` is a hand-made copy of three other files.
- `docs/SCHEMA_STATUS.md` says the Stripe pipeline is "built, not applied", but it is in production (69 functions,
  switched off).

*Why first:* without it, no other database fix can be proven against the real live version (`DB-3`, `DB-14`).

### Fix 2. One work-queue life cycle for every queue (`ARC-4`)
Add `zella_queue_*` functions that every work table uses:
- claim with a batch limit and a claim time
- `sending` with a lease
- `unknown`, reconciled before any retry
- one `zella_backoff()`
- `dead_letter` with an alert
- `dry_run` when the switch is off

Billing's outbox already works this way and is the model. *(new migrations)*
- Bugs A1, A2 and A3.
- 12+ work tables, each with its own status words, claim timeout (2 to 60 minutes), backoff and attempt limit. Only
  `automation_events` writes dead letters.
- The dispatcher copies each queue's "due" `WHERE` clause, and the copies have already drifted. Instead, each queue
  provides its own `due` function.
- n8n decides retry delays and Meta retry codes. The database should own them (`AUT-2`).
- `automation_runs` has a retry function, but nothing ever claims a run.

### Fix 3. One send check and one opt-out write (`COM-1`, `NN-8`)
`zella_send_check(business, customer, kind, channel)` owns every send rule: business active, opt-out and do-not-contact
(by number across every customer record), marketing consent, contact-hours window, the per-customer ceiling, channel
fallback and live switch. It runs at the dispatch boundary in one transaction (rulebook Part 12). An opt-out is one write
that covers every purpose and cancels queued and claimed work in every queue. *(new migrations)*
- Bug A5.
- Consent, opt-out and contact-hours checks are copied into every claim. Two hard-coded windows disagree (09:00–19:00 and
  08:00–21:00), and reminders have none.
- STOP updates only one of several customer records with the same number.
- `zella_prepare_sms` runs only after the item is already `sending`.
- Whether a message is marketing is decided in three places, including `n8n/src/sms-task-plan.js` and
  `n8n/src/email-task-plan.js`, and the database trusts it.
- The Meta outbox and Google lead calls skip consent (unverified, see above).

### Fix 4. One registry for every shared list, owned by the database
Message kinds (purpose, channels, policy key), roles and permissions, module dependencies, automation definitions and
options, setup rules (cooldowns, expiries, required documents), status labels and industry presentation all become
database data or `_shared/catalog.json`. The build generates the web, edge and n8n copies from it (`ARC-6`, `ARC-7`,
`BIZ-10`). *(new migrations, plus a generator)*
- Bug A4.
- The message-kind list has 7+ copies, extended by string patches.
- Module dependencies are copied 3 times (`module_deps.ts:5`, `CreateBusinessWizard.jsx:81`,
  `BusinessAdminControls.jsx:13`).
- `businessLifecycle.js` copies `DRAFT_DELETE_ROLES`, `RETRYABLE_STEPS` and the 24-hour cooldown from `lifecycle.ts`.
- The permission catalog in `settings.ts:58` differs from `_shared/catalog.json`.
- Role labels are copied in `UsersAccess.jsx`. Spam labels in `SecurityAbuse.jsx` and `SpamPage.jsx` disagree.
- Industry behavior is web code: wizard defaults, Today layout and booking fields. The receptionist's industry `CASE` is
  still live, because the configuration-driven fix is built but not applied. An `isOther` branch for one industry exists
  in edge code.
- Billing plan fields are written out by hand in about 6 places, and rule values (margin bands, 20% rollover, 80/100%
  alerts) are copied as literals in the web.

### Fix 5. The database decides, adapters only translate (`NN-6`, `ARC-2`, `ARC-3`, `TEN-3`)
- **One business authorizer:** `zella_authorize(business_id, action)` reads a `business_role_permissions` table (the §27
  matrix). It replaces 9 membership helpers, about 55 inline role queries, about 145 role arrays and 104 "no user means
  server, allow" bypasses.
- **One platform evaluator:** `zella_admin_can(permission)`. It replaces the 3 TypeScript copies (`index.ts:3497`,
  `settings.ts:161`, `detail.ts:310`) and about 12 `role === "zella_owner"` checks in the browser.
- **One audit writer:** `zella_audit(...)`, with field masking, written in the same transaction as the change. It replaces
  6 helpers, 3 triggers, 144 direct inserts and the edge function's after-the-fact `writeAudit` with its "undo" when that
  write fails.
- **Every admin write is a `zella_admin_*` function**, replacing about 90 direct table writes in the edge function, 51 of
  them in `index.ts`. Derived state (business stage, go-live readiness, invitation expiry, ticket deadlines) comes from
  SQL views.
- **Bookings are written by database functions** (`zella_staff_book`, `zella_staff_reschedule`), enforced by an
  exclusion constraint (`DB-9`). They replace browser-side `findConflict` and `availabilityAt` and direct inserts from 6
  files.
- **Today, Reports and Needs attention come from summary functions**, instead of KPIs computed in the browser from capped
  row dumps.
- **Send decisions leave n8n:** marketing purpose, spam routing and US phone normalization become part of the
  prepare/claim answer (`AUT-2`).
- **Time-based work belongs to the scheduler**, not to a page load: `processCancellations` and the cancellation email go
  through the queue (bug A6).

*(new migrations, then edge and web changes, one area per pull request)*

### Fix 6. Split the admin endpoint by area; give edge functions one shared toolkit
- `owner-provision-business` (3,712-line `index.ts`, 144 actions, 70 commits this year) is split by admin area. Each area
  keeps an `{ action, permission, run, audit }` record, so a screen change touches one area. The three `??` dispatch
  chains (`index.ts:1248`, `:3668`, `:3676`) go.
- A new `_shared/http.ts` holds one CORS (known origins only, bug A8), `signedIn`, `rpc`, `refuse`, paging,
  `signedLink`/`verifyLink` with expiry (bug A7), `findUserByEmail` and one error-code table. It replaces 13 rpc helpers,
  5 sign-in checks, 5 CORS sets, 3 HMAC implementations, 5 paging helpers and about 10 error tables.
- One rate limit covers every public entry point (`SEC-12`).

### Fix 7. One money model and one billing path
`*_minor` integer columns plus `money_ledger` are the only platform money model, with one currency-exponent function in
SQL and one `money()` in the web. The old webhook path (`zella_process_billing_event`, `zella_reconcile_billing_events`)
is retired. **That is a live 15-minute job and needs the owner's approval.** *(new migrations)*
- Three money models run side by side: legacy `numeric(10,2)`, `price_cents` with `'USD'`, and `*_minor` with `'usd'`.
  Every Stripe payment is written twice.
- The offers discount reads legacy prices (`zella_offers.sql:745`), so its discount is null for new-model businesses.
- `BusinessMoney.jsx:20` currency decimals disagree with `zella_currency_exponent`.
- The old path takes `business_id` from the event payload (`zella_billing_hardening.sql:78`, against `TEN-4`). It shares
  `billing_events` with the new pipeline, kept apart only by status values.
- `zella_stripe_on_customer_subscription_updated` exists as 4 full copies. Handlers are found by name convention, and the
  Price command is built twice under one key.

### Fix 8. Web: one kit, one client, one page list; remove what is dead
- **One admin and CRM UI kit:** Pill, Card, Facts, Table with pager, Dialog, Drawer and formatters (`UX-15`). It replaces
  four parallel kits (`adminOps.jsx`, `loadState.jsx`, `SettingsKit.jsx`, `business/shared.jsx`) and about 15 hand-drawn
  dialogs.
- **One load hook** with stale-data semantics (`UX-1`), replacing about 12 hand-written loaders.
- **One API module** (`callOwnerFunction`, `rpc`, `friendlyError`) out of the 2,434-line `CreateBusinessWizard.jsx`,
  which 43 files import today.
- **One page registry** per app, replacing two ternary chains in `OwnerDashboard.jsx` and a 40-way switch in
  `BusinessApp.jsx` (943 lines, 37 commits).
- **Split the grab-bag modules by reason to change:** `BusinessShared.jsx`, `BusinessWork.jsx`, `phoneHelpers.js` and
  `settings/AdminPanels.jsx` (1,507 lines).
- **Delete dead code:**
  - modules: `settings/panels/DataLifecycle.jsx`, `Onboarding.jsx` and `OperationalRules.jsx` (each confirmed unused
    before removal);
  - about 47 old-server fallback branches in the edge function, once their migrations are applied;
  - the n8n copy of Voice Rules;
  - about 25 copied HTTP option blocks in `n8n/src`.
- Bring `zella-call-intelligence.json` under the n8n build: it has no source today.

*Done already:* the three import cycles found by Archify (branch `claude/fix-import-cycles`), with a lint check that
fails on any new cycle.

---

## C. Tests (the "Tests" extra): for the owner's decision, item by item

Full list with reasons: `docs/untangle/reviews/tests.md`. Nothing is removed or rewritten without a yes (`QA-2`).
Production-drift md5 guards and rollback fingerprints are deliberate, and stay.

- **Run today:**
  - n8n: 435 passed, 0 failed.
  - Web: 437 passed, 0 failed.
  - Edge (Deno): 527 passed, 0 failed.
  - Browser unit: 57 passed, 1 failed (`axe.test.cjs`).
- **Fix (6):** they fail without a bug.
  - About 75 database suites need the missing `zprod3` template (solved by Fix 1).
  - The admin-refusals fixture fails `zella_platform_admin_email_check`.
  - `n8n/test.mjs` rewrites `n8n/workflows/*.json` while it runs. The output is identical, but a test must not write to
    the repository.
  - `axe.test.cjs` fails.
- **Remove (13):** they guard no behavior.
  - 9 `n8n/test.mjs` cases only check that a function name appears in an applied migration file, which can never change
    (`DB-7`).
  - 3 `tests/vapi/` refusal stubs and fixtures that nothing loads.
  - 1 unconditional PASS line in `tests/admin_permissions/run.sh:131`.
- **Rewrite (68):** tied to internals. 33 `n8n/test.mjs` cases claim a behavior but only read SQL text, and about 20 web
  tests slice source text into `vm`. Each is rewritten to test behavior, as part of the fix that touches that code.
- **Duplicates (6):** the same behavior tested in two suites. Keep one of each.

---

## D. Order of work (each line is one or more small pull requests)

1. **Fix 1:** manifest, live snapshot, one test-build library, template rebuilt. This is repo and isolated-server work
   only.
2. **Bugs A1 to A8:** through Fix 2 (queue life cycle, reminders and follow-ups first), Fix 3 (send check and opt-out),
   the message-kind registry part of Fix 4, and the edge parts of Fixes 5 and 6.
   - **Owner approval is needed to apply each migration and deploy each function.**
3. Fix 5 (authorizer, audit writer, admin writes), one admin area per pull request, with cross-business tests
   (`TEN-7`).
4. Fix 6 (split the endpoint, `_shared/http.ts`).
5. Fix 4 (the rest of the registry, and industry configuration).
6. Fix 7. Retiring the live billing job needs the owner's approval.
7. Fix 8 (web kit, client, registry, dead code). Approved test removals and rewrites land with the code they cover.
8. Re-run all seven reviews. The work is done when they find nothing left worth fixing (skill step 5).

## E. Decisions only the owner can make

1. **Approve this order**, or reorder it.
2. **Tests:** yes or no on the 13 removals (section C).
3. **Retiring the old 15-minute billing job** (Fix 7): it is live in production.
4. **Applying the industry-configuration fix** that is built but not applied (Fix 4).
5. **The dispatcher's seeded n8n address** points to a personal host, and its switch defaults to on (see
   `reviews/sql-messaging.md`). Confirm the real address before the dispatcher is ever switched on.
