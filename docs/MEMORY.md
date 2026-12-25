# Zella Voice: project memory

The running memory of the project: where things stand, what was decided, what is open, and what was learnt the hard
way. Read it at the start of every session; update it in the same pull request as the change that makes it out of
date. No secrets, passwords, keys or customer data ever go here (`NN-2`).

**Latest handoff (10 Dec 2026):** `docs/HANDOFF.md`, with the working notes in `docs/handoff/2026-12-10/`.

Every owner decision (D-1 onward) is logged in `docs/DECISIONS.md`, the single source for owner decisions.

New dated entries (since 9 Dec 2026) are files in `docs/memory.d/`, one per entry (`<YYYY-MM-DD>-<topic>.md`), read in
name order after this file; together they are the project memory. Pending migrations' status rows are in
`docs/schema-status.d/`, their steps in `docs/admin/deploy-steps/` and their order in `docs/admin/deploy-order.d/`.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:225374b8e494f642f3ced945062943e128dd978756436742f4c094cb3e31b3ba -->

Last updated: 12 November 2026. It replaces `docs/PROJECT_STATE.md` (last updated 30 October), which is kept only for
history.

**Payment table access (built, pending production approval):** `sql/zella_payments_read_access.sql` removes the membership-based table read. Business owners and platform billing readers continue through the existing authorized billing interfaces. Server access is unchanged.

<!-- /coderabbit-ai-generated:v1 -->

---

## 1. How we work (standing instructions from the owner)

- **No production change without the owner's explicit approval for that specific change:** migrations, deployments,
  publishing, real calls/texts/emails, live switches, billing changes, destructive actions (`NN-3`, `NN-4`).
- **Never print credentials** or ask for them in chat, and never copy customer data into fixtures or docs. Never ask
  the owner to paste a database password into the chat.
- **Preserve TLS and package integrity checks.** Never disable tests or weaken authorization to make something pass.
- **Database tests run only in an isolated test environment** (`tests/lib/isolated_guard.sh`), never against
  production.
- **Don't modify live customer assistants, switch production numbers or enable sending** without approval. No live
  notifications while developing or testing.
- **Say which kind of test proved something:** automated local, staging, or real provider. Never say "everything is
  fixed" or "production-ready" unless the evidence supports it (`NN-11`).
- **Every change goes through a pull request** that the code reviewer reviews. **Since 5 Dec 2026 the reviewer is
  CodeAnt AI** (a GitHub app the owner bought; D-122, assessment in `docs/admin/CODEANT_ASSESSMENT.md`). It replaced
  CodeRabbit, whose organization the owner deleted; `.coderabbit.yaml` stays in the repo, unused, until the owner asks to
  remove it. The review rules live in `.codeant/review.json` (carried over from `.coderabbit.yaml`). A review is requested
  by commenting `@codeant-ai: review` on the pull request (the form CodeAnt's docs give; confirm it on the first pull
  request). The owner has allowed Claude to merge once the review is clean and the tests pass ("if it needs to be
  merged you can merge"; `NN-5`). **Claude fixes every review finding itself** (owner, 25 Nov 2026), resolves the fixed
  threads, requests a new review, and merges only when every merge condition holds: CodeAnt's review of the final head
  (its chat answer to `@codeant-ai: review` counts when it comes after the latest push, D-189) with no issues left,
  every P1 and P2 fixed or answered with a verified reason (D-194), no new comments, no unresolved threads, a clean
  merge state. **The last review before a merge covers the final head** (owner, 25 Nov 2026: "make sure coderabbit
  review everything", which now applies to CodeAnt AI).
- **Keep the owner posted:** while waiting on reviews or agents, check about every 10 minutes and give the owner an
  update (owner, 17 Nov 2026).
- **Write the owner's decisions down** (`AGT-9`, owner, 24 Nov 2026): a rule or decision given in chat goes into
  `docs/ARCHITECTURE.md` (and the rulebook when it is a rule) and into §5 below, with the date of the message; in the
  same pull request when that pull request implements it.
- **Never edit an applied migration.** Write a new one. Every migration is version-guarded (it refuses to run on a
  function body it wasn't written for) and has an exact rollback in `sql/rollback/` that deletes no data.
- **No model IDs** in commits, PR text, code comments or docs.
- **Brand:** always "Zella Voice", in full (`NN-12`).
- **Build with the whole team** (owner, 7 Dec 2026, D-258: "make sure whenever you build you work with your whole
  team"). The lead coordinates five roles and is the only one who posts `@codeant-ai: review`:
  1. **Builder / fixer:** builds, and fixes every finding at the root, test first.
  2. **Tenant isolation specialist:** read-only review of every new head (`TEN-*`, `NN-8`, cross-business cases,
     test changes only ever add checks).
  3. **Senior backend specialist:** read-only review of every new head (run twice, exact version guards, exact
     rollback, locks and the voice path, both apply orders, merge-tree).
  4. **Docs agent:** records every owner decision and status change in `docs/DECISIONS.md`, `ARCHITECTURE`,
     `SCHEMA_STATUS`, `DEPLOY_ORDER` and this file, in the same pull request.
  5. **Deploy agent** (owner, 7 Dec 2026: "make one dedicated agent to deploy"): one card per production step;
     the owner approves that exact card; the agent backs up, scans the file for `\u` escapes, applies, verifies
     every created function's md5 and records the evidence.
- **Closing a pull request (Dec 2026 practice):** both specialists pass the head, then CodeAnt reviews it; it goes
  to the owner only with **zero** CodeAnt findings (nitpicks included) on the current head, no unresolved thread,
  base `main` and a clean `git merge-tree`. The owner merges. After every merge, every other open pull request is
  checked for conflicts and has main merged in (merge commit, never rebase or force-push).
- **Keep this file current:** after every merge or owner decision, this file gets a line in the same docs pull
  request, and "is MEMORY.md current?" is part of the check before anything goes to the owner (owner, 8 Dec 2026,
  after it lapsed on 7 and 8 Dec).
- **Test databases:** run-unique names only; never a suite's shared default name; drop only what you made.
- **Handoff:** where the last session left off (open work, the owner's open questions, what to do next) is
  `docs/HANDOFF.md`, kept current. The older handoff notes (7 to 9 Dec 2026: `HANDOFF.md`, `FOLLOWUPS.md` and the
  deploy cards and evidence) are archived in `docs/archive/admin/handoff/` and not kept up to date.

## 2. Accounts and environment

| Thing | Value |
|---|---|
| Repository | `singhdhruv525-source/Zella-AI`, default branch `main` |
| Supabase project | `pffqxlumqhjdbzvvoszm` (Postgres 17) |
| Web app | `web/` (React and Vite): admin at `/`, business CRM at `/app` |
| Edge functions | `web/supabase/functions/` |
| n8n workflows | `n8n/workflows/` (n8n Cloud, Starter plan: 2,500 runs a month, so nothing in n8n runs on a timer) |
| Domains | `zellavoice.com` (main) and `zellaai.in` (spare), DNS at GoDaddy |
| Planned hosting | Cloudflare Pages: `app.zellavoice.com` (CRM) and `admin.zellavoice.com` |
| Email | People's inboxes at GoDaddy; automatic email through Resend (domain verified 30 Oct); Supabase sign-in email through Resend SMTP |
| Isolated test databases | Two servers on this machine only. **PostgreSQL 17.6, production's version:** socket `/var/lib/postgresql/zella-sec17`, port 55434; `tests/lib/pg17/setup.sh` installs, makes and starts it. **PostgreSQL 16:** socket `/var/lib/postgresql/zella-sec`, port 55433, the scripts' default; its start command is in `tests/README.md`. Both use `max_locks_per_transaction` 256. Both stop when the worker restarts. How to use them: `tests/README.md`. |

## 3. What is live in production (12 Nov 2026)

**Not launched yet (owner, 15 Nov 2026):** Zella Voice is still being built. The live project holds 4 demo businesses and
no real customers; tests on it use those demo businesses. Every apply, deploy and live switch still needs the owner's approval.

**8 Dec 2026 production deploy (owner's approval per card; `docs/archive/admin/handoff/deploy-8dec/`):** 15 migrations, each
checked read only afterwards and now in `sql/MANIFEST`: `zella_rollback_approvals` (card 01), `zella_shared_number_stop`
(02a), `zella_callback_call_tenant_fk` (03), `zella_callback_scheduling_edit` (04a), `zella_inbound_email_sender` (04b),
`zella_offer_code_attempts` (04d), `zella_legal_hold_deletions` (05b), `zella_admin_member_role` (06),
`zella_tenant_mismatch_log` (07; the record exists, but nothing records into it yet: its only callers are the pending work envelope files (`zella_envelope_reminders`, `zella_envelope_followup_texts`), and no edge function or workflow posts to `zella_record_tenant_mismatch`; only `service_role` may read it and no admin screen or read function shows it, so security staff read it only through the database for now), `zella_dispatch_destination` (08), `zella_auto_reload_cap_max` (09; production's default privileges left `service_role` direct writes on `auto_reload_cap_overrides`, and EXECUTE on card 08's functions, until `sql/zella_service_role_default_grants.sql`, #744, is applied),
`zella_calls_at_same_time` (10), `zella_preset_field_privacy` (11), `zella_checkout_never_sent` (12) and
`zella_merge_ledger` (13; the index prebuild 13a skipped, `customers` had 2 rows); migration log 20261208180927 to
20261208192357. Card 05a deployed the `provider-deletions` edge function v7 (v6 before) ahead of 05b. No live switch
changed (`vapi_deletion_live` stays off; every switch keeps its earlier value, `usage_enforcement.messages` on since 29 Nov). **Held:** 02b, the n8n Event Router update (production's router is
inactive, last updated 26 Nov 2026), so the shared-number STOP rule is not called yet; and 04c,
`zella_owner_invitation_acceptance` (production's `zella_accept_my_invitations` is `13e7b4a7`, not the `d7649fe0` the
file accepts; it needs a reviewed rebuild). `sql/live/production.fingerprint` is the owner's read-only capture after
`zella_merge_ledger` (256 groups, 5,066 items), equal to the isolated build in production's order.

**9 Dec 2026 production apply (owner: "Apply step 1 now"):** `sql/zella_industry_identity.sql` (industry themes step
1), migration 20261209051404, the file as on main with `lock_timeout` 2s set before its transaction. Checked read only
afterwards: 28 industries, 28 seeded identities, none with ink under 4.5:1 on its tint, the shape check present, and
its four functions as the file pins them (`401eec69`, `f54b3c77`, `e6c5aaae`, `68c3b977`); now in `sql/MANIFEST`. Step
2 (`sql/zella_workspace_identity.sql`, #749, so the CRM's workspace carries `industry_identity`) is built, not applied.
The 9 Dec morning capture after this apply was 256 groups, 5,071 items.

**9 Dec 2026 pm production apply (owner approved card 0 and Batch 1; `docs/archive/admin/handoff/deploy-9dec-pm/`):** cards
A1 `sql/zella_service_role_default_grants.sql` (#744, migration 20261209103311: the card 08 and 09 grant difference is
closed; service_role keeps only select on `auto_reload_cap_overrides`), A2 `sql/zella_plan_audit_member_reads.sql` (#257,
20261209103428: inside a business, staff and viewers no longer read billing audit rows and nobody reads plan save rows;
the `owner-provision-business` part is not deployed) and A3 `sql/zella_delivery_summary_outcomes.sql` (#679,
20261209103654: four more outcome counts on the admin AI agents summary, grants unchanged). Each was the file as on main,
every pre- and post-check as the cards expected; now in `sql/MANIFEST`. No live switch changed. Read-only preflight
found production's default privileges for postgres in public: functions and tables to service_role. `sql/live/production.fingerprint`
is the capture after A3 (256 groups, 5,073 items, aggregate `4490c766`), equal to the isolated build. Batch 2
(`zella_phone_routing_identity`, `zella_released_number_moves`, #263) went in with the maximum safe deploy set below.

**9 Dec 2026 pm, later: the maximum safe deploy set, 98 files (owner approved "Yes, all 5 batches";
`docs/archive/admin/handoff/deploy-9dec-max/`):** every pending file that applies cleanly on production without an open owner
decision, in deploy order: messaging plumbing and admin reads, time zones, greetings, the price list v11 and offers,
admin safety and live switches, AI and phone, locations, the contact window, emails, billing reads, privacy fixes, the
two owners, the payment stop's switch and dry run (R12a), and the phone number rules. Files 1 to 29 through the
migration tool (log 20261209122354 to 20261209132112), files 30 to 98 by the owner in the Supabase SQL editor (four
confirmation prompts timed out unanswered first, nothing applied each time), so those 69 have no migration log row:
`sql/MANIFEST` is their record. Each file as on main `b53172dc`. Checked read only after each batch against a fresh
isolated rehearsal; after file 98, 256 groups, 6,530 items, aggregate `5020a1bb`, equal to the isolated build of the
baseline plus `sql/MANIFEST` (`sql/live/production.fingerprint`). No live switch changed, no edge function or workflow
deployed. Still pending: 54 files (`docs/admin/deploy-order.txt`; the plan's section (2) gives each reason). Follow-ups:
#742 must drop its edits to the 72 applied files it touches; the security test `offer_code_attempts` step 7 now gets
`one_per_year` (by design, `REQ-BIL-27`) and needs updating; `zella_invitation_resend_authorization` (retired 15 Dec 2026, superseded by `zella_staff_invite_resend`),
`zella_pack_90_days` and `zella_onboarding_pack_90_days` need rebuilds on this set; the edge functions
`business-email`, `document-link`, `owner-provision-business`, `platform-emails`, `staff-invite` and the n8n workflow
`zella-followup-emails` now find their database functions by name, and each still needs its own review and deploy card.
Many entries below that say "built, not applied" were written before this deploy: `sql/MANIFEST` and
`docs/SCHEMA_STATUS.md` say what is applied.

**Database (checked read only 28 Nov 2026 against Supabase's migration log and the SQL editor applies recorded below):** every migration on `main` is applied; `docs/SCHEMA_STATUS.md` rows that said built, not applied were updated the same day. On 28 Nov 2026, with the owner's
approval, `sql/zella_voice_samples.sql` and `sql/zella_admin_mfa.sql` were applied and the `voice-sample` edge function
deployed (details under Open problems). `sql/zella_workflow_alert_email.sql` was dropped on the owner's decision (28 Nov
2026): production's alert email function had changed since it was written, so it could no longer apply; a kind can be
kept out of admin emails with its alert rule (destination bell) instead. The seven applied on 12 Nov 2026:

| # | File | How |
|---|---|---|
| 1 | `sql/zella_rollback_security.sql` | MCP |
| 2 | `sql/zella_n8n_webhook_auth.sql` | MCP (no live effect: the Resend vault secrets aren't set) |
| 3 | `sql/zella_record_files_purge_retry.sql` | MCP |
| 4 | `sql/zella_replace_business_hours.sql` | owner, SQL editor |
| 5 | `sql/zella_order_lookup_reservations.sql` | owner, SQL editor |
| 6 | `sql/zella_review_sql_fixes.sql` | owner, SQL editor (the version fixed in PR #55 that keeps the Zella Voice wording) |
| 7 | `sql/zella_seating_handoff.sql` | owner, SQL editor; must run after #6 |

Checked after the apply: the guarded function hashes match `main`, seating is in `zella_ai_booking`,
`zella_audit_privileged_trg` exists, and 19 functions carry "Zella Voice".

Shape: 163 tables (plus three `backup_20261104_*` tables from the 4 Nov industry work), row security on every one,
340 policies, 861 functions, 111 triggers. Full reference: `docs/BACKEND_SCHEMA.md`. Data: 4 businesses, 3 record
types, no plans.

**13 Dec 2026 (owner approved each; `docs/admin/deploy-steps/202612131155-voice-rules-v17-and-dashboard-steps.md`):** `voice-rules` v17 deployed from `main` `6dce506d5` (files checked equal, a request with no credential answers 401 without a database call); `smart-action` and `zella-admin-check-v2` deleted by the owner (22 functions left); the project and the organization renamed "Zella Voice"; `sql/zella_same_business_links.sql`, `sql/zella_db_small_fixes.sql`, `sql/zella_business_email_send.sql` and `sql/zella_email_action_buttons.sql` applied, then `reschedule-appointment` v12 deployed (the email buttons' n8n Email Sender is not deployed yet; it goes with the work envelope for reminders). The table below is older.

**Edge functions deployed** (read from Supabase on 16 Nov 2026: version and last deploy date; setting a secret raises every function's version by one without changing its files):

| Function | Version, last deploy |
|---|---|
| `voice-rules` | v8, 15 Nov 2026 (forward on the usage limit; files match `main`) |
| `record-files`, `google-lead`, `calendar-connect`, `website-lead` | v2, v2, v2, v5, 14 Nov 2026 |
| `platform-emails` | v2, 15 Nov 2026 (new; files match `main`; answers 401 without the Vault secret) |
| `staff-invite` | v6, 15 Nov 2026 (files match `main`: two step sign in required, request size limit, plain wording, and the strict `cors.ts`: browsers are allowed only from `ZELLA_APP_URL`'s origin, `ZELLA_ALLOWED_ORIGINS` and localhost) |
| `continue-plan` | v7, 9 Nov 2026 (behind `main`) |
| `owner-provision-business` | v18, 16 Nov 2026 (deployed by the owner with the CLI from `main`, built on Supabase's servers with `--use-api`; answers 401 to an unsigned request and gives no `Access-Control-Allow-Origin` to an unlisted website) |
| `store-connect` | v1, 6 Nov 2026 |
| `billing-webhook` | <!-- coderabbit-ai-generated:v1 --> <!-- coderabbit-ai-generated-section:v1:110632181b1f9a74fbda0022e81c0d18427d5895a1fa7a8630eedad3d3f3152f --> v5, 4 Nov 2026 ([historical inventory](SECURITY_REVIEW_2026-11-04.md#deployed-2026-11-04-owner-approved-fix-all-the-things)); redeployment recorded 24 Nov 2026 ([PR #150 status update](https://github.com/singhdhruv525-source/Zella-AI/commit/0348dea8d6155a3b3ba50af7f52b23bda1269fbf)); version and source revision unverified <!-- /coderabbit-ai-generated:v1 --> |
| `reschedule-appointment` | v3, 29 Oct 2026 |
| `smart-action` (named "zella-admin-check") and `zella-admin-check-v2` | v5, 18 Oct 2026: old one-off checks with no source in the repo; candidates for removal, with approval |

<!-- coderabbit-ai-generated:v1 --> <!-- coderabbit-ai-generated-section:v1:780d50b2b499cc98c7bd16269fd42ff68c0f2989b35172dce4b42bb076f5cca3 --> Not deployed yet from `main`: `continue-plan`, `reschedule-appointment`, `store-connect`. Verify the deployed `billing-webhook` revision before Stripe go live. <!-- /coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:9e7f82a2344a79e99bb8059dd7bea910ddfc525e6c55c22836f01fc57314405d -->

**App address secrets:** current owner invitation code rejects an unusable `ZELLA_APP_URL` with 503 before Resend resets status or sends, and before the setup-finish send plan claims, sends or activates (BIZ-01). Production deployment and the live `ZELLA_APP_URL` value remain unresolved verification items. The earlier Codespace configuration note does not establish their current state. A new Codespace has a new address, so its `ZELLA_ALLOWED_ORIGINS` entry must be updated when used.

**Invitation emails switch (#169 rebuild R6; D-113, D-145, D-146, owner, 5 Dec 2026):** `auth_invite_emails_live`, a normal
live switch added off by `sql/zella_invite_email_gate.sql` (built, not applied). `staff-invite` and the owner's invitation
(Finish setup, Send again in `owner-provision-business`) ask `zella_invite_email_gate` before calling Auth; while off
nothing is emailed or claimed, the owner's invitation stays as it was (never "sent"; since D-187 a Team page Send again
is refused by `zella_resend_invitation` with `INVITE_EMAILS_OFF` and changes nothing, no 14 more days; both apps then show
an "Invitation emails are off" pop-up, admin owners with Open Switches), a dry run `invitation.email_dry_run` is recorded, Finish
setup still switches the business on, and the screens say "Saved, not emailed". With the switch off the app address
check above doesn't apply: it is checked only when an email would go out, so setup finishes and activates without it.
The owner turns it on once at launch. Admin invitations (`admin_invite`) never ask it (D-146). Action word: Send again
(D-168); waits before sending again: owner 5 minutes, staff 10. D-199: the Team page's Send again is one request to `staff-invite`; its checks, limits and re-dating run in the server only `zella_staff_invite_resend` right before the email, so a switch-off after the press changes nothing.

<!-- /coderabbit-ai-generated:v1 -->

**Platform email sender (26 Nov 2026):** `platform-emails` sent from the bare `email_from_address` with no Reply-To,
against architecture §14 (owner, 30 Oct). It now sends as `Zella Voice <address>` with Reply-To from the platform
setting `support_email` (a value that already has a name is kept). Emails from a business to its own customers must come
from the business's own address (owner, 26 Nov): a verified business domain, or a connected Gmail or Outlook mailbox, set up as a step of Create
Business;
until connected, the built fallback sends as the business name at no-reply@ with Reply-To the business email; that
fallback (and the one at a mailbox's daily cap) is superseded by D-263 (owner, 8 Dec 2026: "Don't send until connected",
no customer email from a Zella Voice address) and is to be removed in the build. The
rules for replies, mailboxes, limits, DNS and plans are decided (architecture §14.4, settles D-19 and D-19a). The
domain verification and mailbox connection are not built. Live steps, each with approval: set
`support_email` to `support@zellavoice.com` (the setting does not exist yet) and redeploy `platform-emails`.

**Business email address, part 1 (26 Nov 2026):** the data model and rules are built, not applied
(`sql/zella_business_email.sql`, tested on an isolated copy of `sql/baseline` only, `tests/business_email/run.sh`):
`business_email_senders`, the token only in Vault, one business per domain, two switches off
(`business_email_routes`), the mailbox daily caps, and the server rules for who sends, the daily cap and provider
refusals. Apply only with the owner's approval.

**Business email address, part 2 (26 Nov 2026):** sending through a verified domain is built, not applied
(`sql/zella_business_email_send.sql`, `tests/business_email_send/run.sh`; n8n Email Sender and Follow up Emails
rebuilt, not re-imported). `zella_prepare_email` takes its sender from `zella_business_email_sender`; the fallback's
Reply-To is now the business email instead of the inbound address (owner, 26 Nov: replies go to the business's
inbox). Order: `zella_business_email.sql`, then this file; `sql/zella_caller_verification.sql` must be applied
before it (its guard knows only production's `zella_prepare_email` and its own), or have its guard extended.
Until `business_email_routes.domain` is switched on (owner's approval), every business keeps the fallback.

**Business email address, part 3 (26 Nov 2026):** Confirm, Reschedule and Cancel buttons are built, not applied or
deployed (`sql/zella_email_action_buttons.sql`, `tests/email_action_buttons/run.sh`; reschedule-appointment and the
`/r/<code>` page; n8n Email Sender rebuilt). They reuse the reschedule link (`/r/<code>?do=confirm|cancel`); the page
asks first. Order: after `zella_business_email_send.sql`; deploy reschedule-appointment and the web app before (or
with) the apply, or a pressed button reaches an older function that treats it as a lookup and changes nothing.

**Business email address, part 4 (26 Nov 2026):** the Create Business setup screen and the `business-email` edge
function (verified domain through Resend's domains API: add, show the DNS records, Verify, disconnect) are built, not
deployed (tested with Auth, the database and Resend mocked: `business-email/*_test.ts`; never called against
Resend). Owner steps: a Resend API key with domain permission (full access) in the same Resend account as the sending
key, saved as the edge function secret `RESEND_DOMAINS_API_KEY`; deploy `business-email` and the web app; each with
approval.

**Business email address, part 5 (26 Nov 2026):** connecting Gmail or Outlook and sending through it are built, not
applied, deployed or imported (`sql/zella_business_email_mailbox.sql`, `tests/business_email_mailbox/run.sh`;
`business-email` mailbox sign in, tested with Google, Microsoft, Auth and the database mocked; Settings > SMS, email
and messages > Business email address; n8n Email Sender and Follow up Emails with the mailbox path and no saved run
data). Only the business's own owner or admin connects a mailbox, never Zella Voice staff. Needs
`sql/zella_oauth_states.sql` applied first. Owner steps (`n8n/GO-LIVE.md` 12a): Google Cloud OAuth client with
`gmail.send` and Google's app verification for that scope; Microsoft Entra app with delegated `Mail.Send`; the secrets
`GOOGLE_MAIL_CLIENT_ID`, `GOOGLE_MAIL_CLIENT_SECRET`, `MICROSOFT_MAIL_CLIENT_ID`, `MICROSOFT_MAIL_CLIENT_SECRET`
(optional `MAILBOX_REDIRECT_URL`); the n8n credentials `Zella Google mail client` and `Zella Microsoft mail client`;
then `business_email_routes.mailbox` on, with approval. Known limits: Graph can't set a List-Unsubscribe header or the
business name as the sender name (the account's own display name shows).

**Business email address, parts 6 to 8 (owner's decisions of 27 Nov 2026):** built, not applied, deployed or imported;
tested on the isolated test database and with every provider mocked, never against Resend, Google or Microsoft.
- Part 6, limits (`sql/zella_business_email_caps.sql`, `tests/business_email_caps/run.sh`): caps at 80% of the
  provider's limit (free Gmail 400, Google Workspace 1,600, Outlook.com 240, Microsoft 365 8,000), 20 a minute, the
  lowest cap for the provider when the type isn't known (the type comes from the sign in: Google's `hd`, Microsoft's
  tenant). Pacing: `pace_until` from the sender, and the n8n Email Sender and Follow up Emails put the item back with
  `zella_business_email_paced` (rebuilt, not re-imported; import them only after this file is applied).
- Part 7, the owner's link (`sql/zella_business_email_mailbox_link.sql`, `tests/business_email_mailbox_link/run.sh`):
  a Zella Voice admin emails the owner a one time "Connect your mailbox" link (email S8) from Create Business; hash only,
  7 days, once, the owner only, the role checked on the server; queued in the platform outbox, held while `email_live`
  is off. The admin never gets mailbox access.
- Part 8, pending domains (`sql/zella_business_email_pending_domains.sql`, `tests/business_email_pending_domains/run.sh`):
  reminders on day 2 and day 5 (warnings, emailed as N1), removal from day 7 (never sooner than 36 hours after the day 5
  reminder), an admin's removal at once with a reason, and a removal queue for Resend. The daily job
  `zella_business_email_pending_domains` is created **off**; `business_email_url` is empty and the Vault secret
  `zella_business_email_jobs_secret` is made by the file. Turning the job on is a live switch (architecture §14.4).
- Apply order, each with the owner's approval: the five earlier business email files, then caps, link, pending
  domains; roll back in reverse (rehearsed on an isolated copy: all seven applied, rolled back in reverse and applied
  again, every public function back exactly). Deploy `business-email` and the web app after the files are applied.

n8n workflows are not re-imported since PR #57. Deploying needs the owner's approval.
**n8n sync (26 Nov 2026, owner's approval; all 30 workflows still unpublished, nothing run):** 18 live workflows now
match `n8n/workflows/` on `main` (Knowledge, Spam Response, Review Replies, Call Intelligence, Appointment Booking,
Assistant Tools, Calendar Sync, Call Results, Email Events, Event Router, Failure Alert, Inbound Email, Meta Sender, Meta
Webhook, Outbound Calls, Receptionist Brain Tools, Voice Rules, Website Crawler). That brings the security fixes (H2,
the Resend signature check, M9) and the newer tools to n8n. The other 12 differ only in brand text in code comments and
their settings. The "Anthropic" credential (added by the owner) is on "Ask AI" in the four AI workflows; the AI switches
stay off. Not done: the error workflow link to Failure Alert (n8n needs Failure Alert published first) and the
credentials still to add by hand: Resend, Telnyx, Vapi, Google (reviews), and the Google and Microsoft calendar clients.
Publishing any workflow needs the owner's approval.
**Resend (26 Nov 2026, owner's approval):** the owner added a sending access Resend key as the n8n credential "Resend"
(Header Auth, `Authorization: Bearer ...`) and as the Supabase function secret `RESEND_API_KEY` (every function's
version went up by one, which confirms a secret was saved). The "Resend" credential is on "Send via Resend" in Email
Sender, Follow up Emails and Admin Alerts, and on "Check Resend" in Connection Tests (all still unpublished).
`email_from_address` is now `no-reply@zellavoice.com` (decision R14: Reply-To support@). `email_live` stays off. Then,
with the owner's approval: `platform_emails_url` set to the `platform-emails` function, both `zella_kick_platform_emails`
triggers and the `zella_platform_emails` job switched on (first runs succeeded; the 6 waiting notifications became
skipped because `email_live` is off; nothing was sent). The owner saved `zella_resend_webhook_key` and
`zella_resend_signing_secret` in Vault and added the Resend webhook (delivered, bounced, complained) to n8n's
`/webhook/zella/resend`. Published in n8n: Email Events, Email Sender, Follow up Emails. Still to do for email:
`zella_n8n_secret` in Vault and the `zella_dispatch` job (nothing wakes the n8n senders yet), inbound replies (receiving
domain, a full access key on "Fetch email", the `email.received` webhook and `zella_resend_inbound_signing_secret`), and
an end to end test with a test business before `email_live` goes on (owner: the demo businesses are not used for this).
Also before `email_live` goes on (D-263, 8 Dec 2026): production's `zella_prepare_email` prepares customer email from
`email_from_address` (Zella Voice's sender), so it must be changed to follow D-263 ("Don't send until connected": a
customer email only from the business's verified domain or connected mailbox, never from a Zella Voice address) first.

**Google, Microsoft and Telnyx (26 and 27 Nov 2026, owner's approval; nothing switched on, nothing tested yet):**
Google: a Google Cloud project with one OAuth client (redirect URIs for `calendar-connect` and `business-email`; scopes
`openid`, `email`, `gmail.send`, `calendar.events`), app in Testing with test users; its client ID and secret saved by the
owner as the Supabase secrets `GOOGLE_CALENDAR_CLIENT_ID/SECRET` and `GOOGLE_MAIL_CLIENT_ID/SECRET` and the n8n Custom Auth
credentials "Zella Google calendar client" and "Zella Google mail client". Microsoft: a free Azure tenant (Default
Directory) owned by support@; the app registration "Zella Voice" (any Entra tenant plus personal Microsoft accounts),
the same two redirect URIs, delegated `offline_access`, `openid`, `email`, `Calendars.ReadWrite`, `Mail.Send`, `User.Read`
(no admin consent), a 24 month client secret; saved as `MICROSOFT_CALENDAR_CLIENT_ID/SECRET` and
`MICROSOFT_MAIL_CLIENT_ID/SECRET` and the n8n credentials "Zella Microsoft calendar client" (now on "Get Microsoft token"
and "Get Microsoft pull token" in Calendar Sync, which stays unpublished) and "Zella Microsoft mail client". Domain:
zellavoice.com verified in Entra (publisher domain set) and in Google Search Console (authorized domain added), with
two TXT records at GoDaddy that must stay. Still to do (launch blockers 41 and 42): the Microsoft AI Cloud Partner
Program for the verified publisher tick, and Google OAuth app verification once the privacy policy and terms are public.
Telnyx: the owner made an API key, saved as the Supabase secret `TELNYX_API_KEY` and the n8n Header Auth credential
"Zella Telnyx" (now on "Check Telnyx" in Connection Tests, unpublished; "Send via Telnyx" still has no credential on
purpose), and a messaging profile "Zella Voice" (API V2, United States only, no inbound webhook yet, no Telnyx keyword
auto replies because Zella Voice sends its own STOP and HELP replies with the business name), saved as
`TELNYX_MESSAGING_PROFILE_ID`. No number bought; `sms_live` and `number_orders_enabled` stay off. Still to do: the
Telnyx receiver and the profile's webhook, 10DLC registration (needs the public pages), Telnyx with Vapi, and the first
test number (a billing action, needs the owner's approval).

**n8n:** the 30 workflows were renamed "Zella Voice - …" in n8n on 13 Nov 2026 (owner's approval; name only, all still unpublished), matching `n8n/workflows/`.

**Live switches (read 15 Nov 2026; `usage_enforcement.messages` turned on 29 Nov 2026 with the owner's approval, the rest still off):** `usage_enforcement` = calls off, messages **on**; `calls_live`, `sms_live`, `email_live`, `calendar_sync_live`, `reviews_live`,
`review_ai_live`, `knowledge_ai_live`, `call_intel_live`, `call_reconcile_live`, `spam_workflow_live`, `spam_ai_live`,
`website_crawl_live`. `n8n_dispatch_enabled` is true, but the `zella_dispatch` job and the other timed jobs are
inactive, except `zella_usage_thresholds` and `zella_billing_reconcile` (checked 15 Nov 2026). So the hourly group, and with it the business moments, does not run until `zella_jobs_hourly` is switched on, with approval. `vapi_auth_mode` is `bearer`.

## 4. Open problems

- **Self sign-up (21 Dec 2026):** the web design is ARCHITECTURE §10.21, waiting on the owner's approval of the design
  before any build. Outside the code the owner must turn on Google and Apple sign-in, create the bot check keys, set
  the sign-in email and approve the legal texts with counsel (§10.21.10).

- **The build list (owner, 8 Dec 2026):** close the open pull requests first (#728, #288, #729; #731 merged on 8 Dec; #739 was superseded by #288 and #729 and closed without merging; their
  state and merge order on 8 Dec are in the archived `docs/archive/admin/handoff/HANDOFF.md`, not kept up to date; the
  current state is `docs/HANDOFF.md`). Then, grouped in that 8 Dec HANDOFF's "Build list": 1. deploy
  blockers, 2. held features, 3. screen work (mock-up first, D-227), 4. small fix pull requests, 5. owner questions,
  6. about 55 older open pull requests to triage (61 open on 8 Dec). The archived `docs/archive/admin/handoff/FOLLOWUPS.md` was
  the detailed log behind every item on 8 Dec (not kept up to date). Decided on 8 Dec: D-259 (a merged-away customer read only;
  mock-up shown on 8 Dec, owner approval pending, built after the pull requests close), D-260 (card details in the caller's language; the wording lands in #288, CodeAnt on #288; #739 closed) and
  D-261 (the one-time backfill for merges made before #728, in #728), and D-262 (screen work: the admin dashboard
  settings first, reviewed now, read only, by a settings specialist with mock-ups for approval; then, after every open
  pull request closes, the whole build team of five reviews and redesigns the CRM and dashboard screens, following
  `docs/DESIGN_SYSTEM.md`, mock-up first (D-227), with the design plugins: design-critique, design-system, ux-copy,
  accessibility-review, frontend-design and unslop), and D-263 (the owner's answers on the admin settings review:
  turning on automatic data deletion needs both owners; publishing a legal document needs a second person, never the
  same admin as reviewer and publisher; plan prices change only through the owner's price list, and billing admins
  lose price editing in admin Settings; industry configuration, and modules and features, stay in the main admin
  menu; payment grace, in the owner's words "the grace period only be given when business will reach to zella voice", so no automatic grace once the payment stop is on, only a manual
  grant when the business contacts Zella Voice, its mapping onto the grace-days setting to confirm in the build plan;
  sender identity, in the owner's words "when any business receive any text or email that should be from zella voice but when customer receive any email or text messages that should be from that businesses email and phone number", so messages to businesses come from Zella Voice and messages to a
  business's customers from that business's own number and email (status, from the code check: messages to businesses already come from Zella Voice; customer texts from the business's own number and customer email from the business's own domain or mailbox are built but not applied; production still uses one shared number for customer texts, and nothing is sent today because texting is off);
  email to customers before the business connects its own: "Don't send until connected", no fallback from a Zella
  Voice address; texts to customers with no approved number skipped, with one clear notice to the owner, not one per
  text; manual grace only on the business's request with the admin's reason, both owners alerted when a non-owner gave
  it; changing Zella Voice's own sender number or email needs both owners; not decided: whether the admin team page
  moves into Settings; pending: the owner's approval of the admin mock-ups).
- **After the 8 Dec 2026 deploy (`docs/archive/admin/handoff/deploy-8dec/`):** (1) card 02b, the n8n Event Router update for
  the shared-number STOP, waits for the owner (production's router is inactive); (2) card 04c,
  `sql/zella_owner_invitation_acceptance.sql`, needs a reviewed pull request that rebuilds its guard on production's
  `zella_accept_my_invitations` (`13e7b4a7`); (3) done 9 Dec 2026 pm: `sql/zella_service_role_default_grants.sql` (#744, card A1)
  revoked the `service_role` grants production's default privileges added on cards 08 and 09. #729's four 7 Dec lines
  are in `sql/MANIFEST` since #729 was merged into this pull request, before the 8 Dec lines (production's order).

- **The pending migrations don't all apply together (release rehearsal, 5 Dec 2026):** `tests/release_rehearsal/run.sh`
  on origin/main (812766f6) applies 107 of the 125 pending files in deploy order (`docs/admin/deploy-order.txt`), each
  run twice, rolled back exactly and applied again. 18 fail at their apply, from 8 causes: `zella_business_email_send`
  is written for a `zella_prepare_email` that production no longer has; three pairs of pending files change the same
  production function and neither accepts the other's version (`zella_usage_month` and `zella_plan_limits_closed`,
  `zella_plan_catalog_lock` and `zella_stripe_plan_guard`, `zella_closures_local_day` and `zella_business_clock`), and
  the date files wait for `zella_business_clock`; four email files need files from branches not on main, and
  `zella_email_emergency_ack` pins the branch draft of `zella_emergency_ack_check`. Three security tests fail after
  `zella_industry_launch_gate.sql` (INDUSTRY_NOT_LAUNCHED). The copy has no data, so before the rollbacks the rehearsal
  adds one fake owner admin to it (printed as SEED), for `zella_partner_equal_owner`'s rollback, which refuses on
  purpose without one. Each fix is its own pull request (`docs/admin/DEPLOY_ORDER.md`, "Release rehearsal").

- **Customer erasure fails on production's schema (found 5 Dec 2026), fix built, not applied:** `zella_erase_customer` sets
  `customers.qualification` (jsonb NOT NULL default `'{}'`) to null, so on the isolated build of production's schema every
  erasure and every erasure request fails with a not-null violation and changes nothing (`PRV-5`). `sql/zella_erase_customer_qualification.sql` sets `'{}'`
  instead; it needs the owner's approval (`docs/admin/DEPLOY_ORDER.md`). Open for the owner: two read only checks on
  production, waiting for the owner's approval and not done yet: the column's nullability, and erasure requests still
  open (to retry once applied; queries in `docs/admin/DEPLOY_ORDER.md`). `customers.lost_reason` is cleared too from
  `sql/zella_erase_customer_lost_reason.sql` on (D-135, built, not applied). Everything else about the customer is erased
  from `sql/zella_erase_customer_everything.sql` on (D-139, built, not applied). Also open: the follow-ups it can't
  erase (provider copies, audit and event payloads, exports; `docs/admin/DEPLOY_ORDER.md`). Found 5 Dec 2026:
  production's erasure turns a short answered call into a missed call with a new callback (it clears the summary the
  integrity trigger reads); fixed by `sql/zella_erase_customer_call_metadata.sql`, built, not applied. Its rollback
  refuses (`ROLLBACK_BLOCKED`) while any erased call exists (CodeAnt on #690, 8 Dec 2026): it would put back the late
  writers that ignore the erased mark, so a late report could write deleted details back. Chosen over leaving a fence
  in place, since the fence is those writers; roll forward instead. Second review (8 Dec 2026): a report for a call
  not yet linked to anyone, from the customer's number during the erasure, linked the call and wrote its transcript,
  summary, recording, number and last contact; the matched customer is now waited for and dropped when erased (the call
  is recorded unlinked, no callback or lead). A lead form matching them during the erasure appended its note to the
  erased row; a new trigger, `zella_erased_customer_row_guard`, refuses new personal details on an erased row (opt-out
  flags still change, `NN-8`). The rollback also refuses while any erased customer exists. Locks wait at most 2
  seconds. Lesson: a fence that checks a mark must take the lock the erasure holds first, in the erasure's order (the
  report now takes the customer before the call), or it either misses the erasure or deadlocks with it.
  Third review (8 Dec 2026): `zella_record_call_status`, `zella_record_call_result` and `zella_record_callback_attempt`
  took their call or callback row first and the customer later (a callback or follow-up text made inside), and
  deadlocked with an erasure (reproduced 2 of 2). They take the customer first now; `deadlock_race.sh` holds the
  erasure just after its customer lock and runs the real writer. D-232's text now says a call reported during an
  erasure keeps its words as an unknown caller's call.
- **Work envelope, reminders (tenant isolation F-06, queue 1 of option B, owner 5 Dec 2026):**
  `sql/zella_envelope_reminders.sql` is built, not applied. It needs the owner's approval together with importing the
  rebuilt SMS Sender and Email Sender (`docs/admin/DEPLOY_ORDER.md`, "Work envelope: reminders"). After it, a reminder
  is finished only with its envelope (business and claim token); the old token-less calls are refused. The other queues
  still finish by item ID alone until their own steps. Not recorded yet: `TENANT_MISMATCH` refusals (waits for the
  shared refusal log). Not fixed: nothing returns a reminder stuck in `sending` to the queue.
- **Work envelope, follow-up texts (F-06 queue 2):** `sql/zella_envelope_followup_texts.sql` is built, not applied
  (DEPLOY_ORDER "Work envelope: follow-up texts"). Follow-up emails and calls share the table and move later; a trigger
  refuses a token-less finish only on a text task claimed with an envelope. Found on the way, not fixed (reported):
  `zella_erase_customer` sets `customers.qualification` to null, a NOT NULL column, so a customer erasure fails on
  production's structure.
- **AI model names left in the repository (5 Dec 2026, owner order "remove where the name exist, where ever";
  `REL-11`, `AI-19`):** the n8n steps, docs and test fixtures no longer name a model, and `.claude/settings.json` turns off
  the automatic attribution line. Still holding model ids: `sql/baseline/*` (production's snapshot, kept exact); the
  applied migration files `sql/zella_brain.sql`, `sql/zella_call_intelligence.sql`, `sql/zella_knowledge_automation.sql`,
  `sql/zella_reviews.sql`, `sql/zella_spam_protection.sql` and `sql/zella_voice_assistant.sql` (never edited once
  applied, `DB-7`; `tests/voice-reliability` rebuilds production's bodies from them); the regex of
  `web/supabase/functions/owner-provision-business/safety_test.ts`, which checks that no model name appears; and old
  commit messages (a history rewrite needs the owner's separate approval). Production's last written list,
  `zella_assistant_config`'s voice model list, moves to the setting `voice_llm_vapi_models` with
  `sql/zella_voice_model_list.sql`: built, **not applied**, needs the owner's approval (`docs/admin/DEPLOY_ORDER.md`).
  Owner decision (5 Dec 2026): the applied migration files stay unchanged, as history.
  One-time exception to `AUT-6` (owner decision D-198, 5 Dec 2026): the hand edit of
  `n8n/workflows/zella-call-intelligence.json` (commit 74b4e116) is allowed, because that workflow has no source file and
  `node n8n/src/build.mjs` leaves it unchanged. **Held follow-up:** give that workflow a source file in `n8n/src`.
  Two gaps found in review (CodeAnt on PR #717), not fixed there:
  1. **No alert for a missing model** (owner, 5 Dec 2026: **held follow-up**, not part of #717): with a live AI feature and its model setting missing, the claim functions hand
     out no work (`sql/zella_model_defaults.sql`) and nothing tells anyone; the work waits silently. The n8n steps'
     own refusal never runs, because no item reaches them. A fix belongs in the database (`NN-6`, `ARC-3`): the claim
     functions or the dispatcher raise one deduplicated platform alert. That needs its own migration, ordered with
     `sql/zella_business_clock.sql` and `sql/zella_dispatch_response.sql`, which replace the same functions.
  2. **Speech catalogs still written in code (`AI-19`):** `zella_assistant_config` lists the transcriber models and
     languages, the text to speech models and the checked provider names in its body. Moving them to settings is a
     separate change, like `sql/zella_voice_model_list.sql`.
- **Texting sender, registration, STOP mapping and pumping guard (owner decisions D1 and D8, 1 Dec 2026):** four
  migrations (`sql/zella_texting_registration.sql`, `sql/zella_texting_sender.sql`, `sql/zella_texting_range_guard.sql`,
  `sql/zella_texting_inbound.sql`), built, not applied. Each needs the owner's approval, one at a time, in that order
  (`docs/admin/DEPLOY_ORDER.md`). From the sender file on, a business's customer texts are skipped until it has an own
  active number and an approved registration. Open for the owner: `zella_record_consent` ties an opt-out to a customer
  by the last 10 digits of the number (`docs/admin/TEXTING_SENDER.md`, section 3).
- **STOP to the shared texting number (owner decision D-178, 5 Dec 2026):** `sql/zella_shared_number_stop.sql`, built,
  not applied, with the n8n Event Router change that calls it (`zella_route_inbound_sms_event`). Apply the file first,
  then deploy the router, each with the owner's approval (`docs/admin/DEPLOY_ORDER.md`). Until tenant isolation finding
  F-07 is fixed, the event's "to" number comes from the gateway's request body (a STOP can only add opt-outs). Open: the
  existing keyword handler keeps its own copy of the same STOP words until it is next replaced (a test checks they match).
- **Locations go-live is blocked by a missing table (3 Dec 2026):** the go-live checklist's texting step
  (`zella_location_go_live_steps`, `sql/zella_location_go_live.sql`) reads `public.texting_registrations`, and no
  migration in this repository creates that table yet. Until it exists (with its approval path), the texting step stays
  to do, so no location can be signed off or go live, and the Locations pilot can't start. Open for the owner: the
  texting registration migration first (`docs/ARCHITECTURE.md` §26.1, `docs/SCHEMA_STATUS.md`).

- **Plan limits and the Plans and offers page (1 Dec 2026), built, not applied or deployed:** `sql/zella_plan_limits_closed.sql`
  reads seats, phone numbers and languages from each business's own saved plan with or without a subscription; a shared
  plan applies only through a subscription to a business without a plan of its own; no plan and no subscription keeps
  no plan-based limit (`BIL-8`) and English and Spanish. `sql/zella_admin_plans_page.sql` adds the page's reads
  (`plans_page`, `offers_page`). Offers: a Zella Voice owner creates, approves and changes them; `billing.manage` may
  pause, end and archive. Open for the owner: approving both migrations, and whether a plan becomes required once
  plans are rolled out, and whether shared plans are kept (limits only) or retired (`docs/admin/PLANS_BACKEND_MAP.md` §6).
- **Pricing v11 and the plan discount (owner decisions Pricing 2 Dec 2026, P1 to P9), built, not applied or deployed:**
  `sql/zella_pricing_v11.sql` stores the v11 catalog and add-ons v3 as immutable platform tables, adds the tiers core,
  nova, apex and custom beside base and pro (DB-6), and the plan-fee discount (`business_plan_discounts`, audited).
  The Plans page shows the price list; the setup's plan step enters the discount. Open for the owner: approving the
  migration (after `sql/zella_admin_plans_page.sql`), and the limits not enforced yet (`docs/admin/PRICING_BUILD.md`).
- **Plans and offers backend, PR #177 (3 Dec 2026), built, not applied or deployed:** discount approvals and the owner's
  discount rules (`sql/zella_plan_discount_rule.sql`: `billing_discount_policy`, `discount_approvals`,
  `platform_admin_grants`), locked tiers and Custom requests (`sql/zella_plan_catalog_lock.sql`: `custom_plan_requests`,
  `business_plans.catalog_version` and `request_hash`), add-ons (`sql/zella_business_addons.sql`), the reads, discount
  controls and price list versions; order and rollback in `docs/admin/DEPLOY_ORDER.md`, except add-ons:
  `sql/zella_business_addons.sql` is not in that list, and its apply and rollback, with its `sql/zella_pack_90_days.sql`
  prerequisite, are in `docs/admin/ADDONS_BACKEND.md`. CodeRabbit's review fixes are
  in (locks before checks, retries across a new price list, the invoice reference for a claim, the approval lock after a
  paid invoice). **`docs/BACKEND_SCHEMA.md` is not regenerated for these tables yet:** the owner has a pending decision
  to regenerate it only after the migrations are applied (it is generated from the live schema's isolated copy); the
  generator already carries each new table's purpose. Regenerate it in the pull request that records the apply. Open for
  the owner: approving each migration in order.
  **Owner's decisions (4 Dec 2026), built in #177:** a standard tier saved withdraws a waiting Custom request; a new Custom
  price while one waits needs "Replace it?" (`PENDING_REQUEST_EXISTS`, `pending_request` in the plan read); the add-on
  quote uses the effective price; publishing a price list is bound to the review's hash (`REVIEW_STALE`); a failed extra
  number order is replaced by a save naming a new number, and removing or lowering the add-on cancels unplaced orders
  (approved ones too). Nothing places a real order (NN-3).
  **Owner's decisions (3 Dec 2026), follow-ups after the stack merges, not built in #177:**
  - Offer tier eligibility: an offer's `plan` rule names shared plans, not the core, nova and apex tiers, so the plan
    change preview can't tell whether an offer excludes the target tier. A separate follow-up pull request adds a tier
    rule to offers and checks it in `zella_admin_plan_change_preview`.
  - A failed extra-number order: the add-on keeps its quantity when its number order is rejected, cancelled or fails.
    A follow-up adds a "Request replacement number" action on the add-on card. No automatic retries.
- **Paying from inside the CRM (owner, 27 Nov 2026), same branch, not merged, applied or deployed.** Needs
  `sql/zella_stripe_owner_pay.sql` applied after `zella_stripe_invoices.sql`, `zella_stripe_packs.sql` and
  `zella_stripe_emails.sql` (md5s from a function level stand in; confirm against production); the Customer Portal
  configured for card update only (§16.6) and its `payment_method_update` flow proven in the sandbox, with whether a
  past due invoice is retried at once after a card update; Pay now's `confirmation_secret` proven in the sandbox.
- **Glass Pay step with Stripe's card fields in the page (owner, 27 Nov 2026), branch `claude/glass-embedded-checkout`,
  not merged, applied or deployed.** Before payments go live it needs: `sql/zella_stripe_embedded_checkout.sql` applied
  after `zella_stripe_checkout.sql` (owner approval; md5s computed on a stand in copy, confirm against production);
  `STRIPE_PUBLISHABLE_KEY` set in the same mode as the secret key; the sandbox proofs in
  `docs/PAYMENTS_ARCHITECTURE.md` §16.8 (notably that a `ui_mode: custom` session returns its `client_secret` and that
  its confirm accepts a PaymentMethod made by the split card fields; if not, the fallback is the first invoice's own
  PaymentIntent, which needs the owner's go ahead); and owner decisions: whether the CSP must be enforcing (not report
  only) for the SAQ A attestation; Stripe's hosted page as the fallback when Stripe.js is blocked is now
  built for Pay now (owner, 27 Nov 2026); for the onboarding session it is still not built (no hosted link); whether a billing address changed in the checkout should update the business record (not built: we don't
  store it); Stripe's international card and conversion fees to confirm on the pricing page or Dashboard; and a
  review of Stripe Radar's rules against the any country decision (owner action).
- **Add ons and the required "I agree" box (owner decisions, 27 Nov 2026), same branch, not merged, applied or
  deployed.** Add ons on the pay page: the receipt panel lists the packs on offer as tick box rows grouped by type; the
  page sends pack codes only. **A single payment at onboarding**: the packs are lines of the same Checkout Session,
  granted only from the verified, bound first invoice, quarantined on any mismatch; a changed selection expires the
  open session first. **Separate charges on Pay now**: the plan payment first, then each pack through the pack path
  with its own key ("Add ons are charged right after your plan."; "Plan paid. 100 minutes not
  added" with Try again for that pack). **The required agree checkbox** before every Pay, with the server's amounts,
  rebuilt and hashed by the server, recorded in `billing_payment_consents`. **TODO (real terms versioning):** the terms
  version recorded with each agreement is a constant (`terms-draft-2026-11-27`, `zella_billing_terms_version()`) until
  the legal documents are published at `/terms` and `/privacy`; then version them and record the real version (a go
  live gate, `docs/PAYMENTS_ARCHITECTURE.md` §14). **Open owner decisions:** (1) resolved by the copy pass (27 Nov 2026): the Pay now
  agreement says "$A to this card and $B for add ons to my saved card"; (2) add
  ons are not offered with a trial (nothing is charged today then); (3) a refund of an add on bought at onboarding is
  not offered separately; (4) ~~`docs/BACKEND_SCHEMA.md` must be regenerated before PR #148 merges~~ (replaced 4 Dec
  2026: it is regenerated only when the migration is applied to production); the generator already has the
  purposes of the three new tables (`billing_owner_requests`, `billing_payment_consents`, `billing_checkout_addons`).
  **CodeRabbit round 3 (28 Nov 2026):** agreements bound to their exact add ons, keys and prices; the attempts clear
  bound to the failed attempt's intent and time; one catalogue read per onboarding start; cancelled pack purchases
  final with Try again (owner decision: "This add on wasn't bought. You weren't charged."); the pack page's card
  lookup failure is its own state; Checkout's `paymentFailed` mapped to the decline words. `tests/stripe_e2e/journey_test.ts`
  now sends the agreement but was not run here (it needs the `zprod3` production schema copy, not on the build server):
  run it before merge.
  **CodeRabbit round 4 (28 Nov 2026):** enforced attribution (owner instruction via the coordinator): the Pay press
  records the PaymentIntent, and a paid invoice's add ons come only from the agreement submitted with the intent that
  paid it; the invoice is rechecked under its lock; expired or repriced checkouts are never reused; Pay now waits for
  the saved Auto pay choice; the reviewer config states the card fields rule above. The `_shared/stripe.ts`
  cardSummary issuer finding was not applied: the owner decided the issuer is shown when Stripe provides it.
- **Card problems (owner question, 27 Nov 2026):** no screen of ours for the bank's code: live, Stripe.js opens the
  bank's own check in Stripe's overlay; the page waits ("Waiting for your bank to confirm") and shows the outcome. Wrong
  details inline, declines by Stripe's `decline_code` (lost and stolen read as generic), Try another card on the same
  payment, and "nothing was charged" only on a definite answer. To prove in the sandbox (§16.8): the decline codes and
  `payment_intent_authentication_failure` arrive on confirm as modelled, and a held authorization reads as processing.
- **Review round 1 of PR #148 (27 Nov 2026):** fixed in the same branch: Auto pay pending while a command is in flight,
  Auto pay on needs billing-api's fresh card check (`zella_billing_card_checked`), an off choice saved after linking is
  applied, the rollback's write barrier and trigger drift check, `customer.updated` makes a card set on Stripe's card
  page the subscription's default (whether the portal does it itself is a sandbox proof), Pay now's return expands
  `payments`, the fake Stripe's 3D Secure challenge and `return_url` rule, and the page side findings. Lesson: a check
  that billing-api runs must also be required by the database (here the card check), or a direct call skips it.
- **Payments open their own CRM page (owner, 27 Nov 2026):** `/app/settings/billing/pay/<invoice id>` and
  `/app/settings/billing/pack/<code>` inside the CRM shell; Invoices and payments stays the overview; `/pay` and
  `/pay/invoice/<id>` only redirect there. The duplicate "Invoices" placeholder in the Billing settings menu was removed.
- **Card fields in our pages approved (owner decision, 27 Nov 2026, review M4):** on the condition that an ENFORCING CSP
  on the onboarding Pay step and the CRM's payment pages is a go live gate. Built: `web/public/_headers` enforces the
  policy on `/welcome/setup`, `/app/settings/billing/pay/*` and `/app/settings/billing/pack/*` (the CRM opens those with
  a full page load); the rest of the site stays report only.
- **Card display (owner decision, 27 Nov 2026):** the expiry may show on the card while paying (screen only, never
  stored or sent to our server), and the issuing bank's name when Stripe gives it.
- **Onboarding fallback (owner decision, 27 Nov 2026, review M3):** if the sandbox proof of `custom` fails, Stripe's
  hosted Checkout page: billing setting `onboarding_checkout_mode` (`custom` by default, or `hosted`); also used at once
  when Stripe.js can't load on the Pay step. One open session at a time (an open in page one is expired first).
- **Payment architecture review of 9c12f3f3 (27 Nov 2026):** fixed: B1 (a pack finished with the bank was charged and
  never granted: the reopened intent is now linked, and an unlinked pack payment is quarantined), M1 (a pack key kept
  across lost replies; one pending owner purchase per pack), M2 (the Auto pay choice stored at the start), M5 (the
  rollback refuses while Auto pay is off anywhere), and minor 1 to 9. M3 and M4 went to the owner (decisions above).
  Lesson: a payment the owner finishes on an EXISTING intent must get the same link a fresh one gets, or the grant path
  silently ignores it.
- **No paying early (owner decision, 27 Nov 2026):** owners can't pay next month before Stripe makes the renewal
  invoice. Pay now appears only for an open invoice; "Next payment: $249 on <date>" is information only.
- **Auto pay switch, on by default (owner decision, 27 Nov 2026):** built on this branch, switched off. A switch in the
  checkout ("Pay automatically each renewal") and in Payments › How you pay (owner only, confirmed both ways). Off sets
  the Stripe subscription to `send_invoice`, due in 3 days; on needs a working saved card. Our record of the mode
  changes only from `customer.subscription.updated`. The SQL extends the unapplied `sql/zella_stripe_owner_pay.sql`
  (now also needs `zella_stripe_cancel.sql` and `zella_stripe_plan_change.sql`, whose customer.subscription.updated
  handler it changes by two exact text replacements, archived first). The H1 email is queued and held while
  `email_live` is off; its "card ending" wording waits on the card at render decision. The choice goes to the server
  with the payment's start (kept on the checkout, applied once the subscription is linked), so a closed tab can't lose it.
- **Stripe's hosted invoice page in the CRM (owner decision, 27 Nov 2026):** removed from the Payments UI: no "On
  Stripe" link on invoice rows and no "Pay on Stripe's invoice page" line under the checkout. It is offered only as an
  error fallback ("Pay on Stripe's secure page") when Stripe.js fails to load or our checkout can't be shown. View on
  an invoice offers Download PDF from Stripe's `invoice_pdf` URL when we have one. Our emails keep their links.
- **Privacy Policy draft (open, not edited):** the draft in `sql/zella_privacy_retention.sql` names "Stripe:
  payments" as a processor but does not say that the billing name and address typed in the checkout go to Stripe
  with the card. The owner (or counsel) should add it; the legal drafts were not changed. They say nothing like "US
  cards only", so the any country decision needs no change there. Whether the Address Element's autocomplete calls
  a host beyond Stripe's (for example a maps service) is to be checked in the sandbox and named there if so.

- **Mailbox refusals for sending too fast (27 Nov 2026, not decided):** the mailbox path still reads any Gmail or Graph
  429 (and Gmail's `rateLimitExceeded`, `userRateLimitExceeded`) as the daily limit, so the rest of that business's day
  goes through the fallback. Pacing at 20 a minute makes this rare but not impossible: the Email Sender and Follow up
  Emails running in the same minute for one business can briefly send more than 20. Telling a per minute refusal apart
  (put back for a minute instead) needs real provider answers to confirm, so it was not changed.
- **Mailbox type of mailboxes connected before 27 Nov 2026:** none exist (nothing is applied). If any were connected
  before `sql/zella_business_email_caps.sql` is applied, their type was guessed from the address's domain; reconnecting
  reads it from the sign in.

- **Legal document set, drafts only (25 Nov 2026):** `legal-drafts/` holds version 0.2 drafts written from these docs: the
  Terms of Service (with the Acceptable Use, AI and Call Disclosure, Content Complaints and Service Level schedules),
  Privacy Policy, Data Processing Addendum, Messaging Terms, Order Form, Trust and Security Overview, team and partner
  templates, the operations handbook, the consent and carrier pack, a counsel memo, and a separate owner action pack.
  None is published: `/privacy` and `/terms` still show the v0.1 drafts from `sql/zella_privacy_retention.sql`.
  Open before publishing: counsel review, the placeholders, retention after cancellation (30 days in the rulebook, 90
  in v0.1 and the database fallback), and the launch blockers (memo section 4, Owner Action Pack section 7).
  **Owner's decision (26 Nov 2026):** the public documents are written as final versions for an operating service,
  with no build status wording; every gap is a launch blocker, and no public document is published until its
  blockers are cleared. Recording stays off until legal review, and card masking must work before any live call,
  whatever the public text says. `.coderabbit.yaml` tells the reviewer this for `legal-drafts/` (owner approved).
  **Owner's decision (27 Nov 2026), Google publication:** publish first. The approved documents are published (saying
  Google connections are available once Google approves the app), then Google verification is submitted. Connect Gmail
  and Connect Google Calendar stay hidden until Google approves; Outlook and the business's own domain stay available.
  Launch blocker 42 is kept for the Google connect options; blocker 41 (Microsoft) is unchanged. Details: counsel memo,
  owner decision 49 and section 4.
- **Security headers (security audit M14):** `web/public/_headers` sets nosniff, framing off (X-Frame-Options DENY and
  CSP frame-ancestors 'none'), Referrer-Policy, Permissions-Policy and HSTS for Cloudflare Pages; the CSP is
  **report only** until a release runs without reports, then rename the header to `Content-Security-Policy`. Live
  headers not checked yet (this session can't reach app.zellavoice.com): check with `curl -I` after the next deploy.

- **Client IP behind Supabase's gateway (security audit M10, Suspected):** `_shared/client_ip.ts` now uses
  `cf-connecting-ip`, else the last `x-forwarded-for` value, never the caller-written first one (website-lead,
  reschedule-appointment, owner-provision-business audit rows). Not confirmed on the live gateway: deploy a test function
  that echoes these headers once, and drop `cf-connecting-ip` if Cloudflare is not in front.

| Problem | State | Next step |
|---|---|---|
| **Vapi call authentication.** Vapi sends some messages (call status, end-of-call reports) without the Authorization header, so `voice-rules` answers 401. The test assistant was reloaded with the token in every server's headers on 30 Oct. | Open | Owner test-calls the test assistant, then checks `voice-rules` logs. Real assistants need the headers sent from the server side, with approval. |
| **Edge functions and n8n behind `main`** | Open | Deploy from `main` with approval. |
| <!-- coderabbit-ai-generated:v1 --> <!-- coderabbit-ai-generated-section:v1:3a2e99297a1b365b2d8cbd897dcfa5f1a6889f6588f97a57266aaaf48c8fa616 --> **Call recording policy** (D-13, D-27, REQ-VOX-09): the applied `zella_call_disclosure.sql` sets Vapi’s `artifactPlan.recordingEnabled` from `zella_recording_effective` on the per-call `assistant-request` path (see [schema status](SCHEMA_STATUS.md)). | Applied; Vapi verification open | Keep recording off until legal review. Check Vapi account settings and any stored assistants, including standby, that bypass the per-call config. With owner approval, place a test call with recording off and verify there is no recording artifact or recording announcement. After legal approval, verify on an approved test business that recording produces an artifact and the caller hears the approved disclosure. <!-- /coderabbit-ai-generated:v1 --> |
| **Cartesia voices (24 Nov 2026, the owner subscribed to Cartesia; D-252 on 7 Dec 2026 decided that only voices that speak both English and Spanish are offered; no business needs moving, since there are none in production; these six one-language voices stay in production's catalog until a catalog migration in the D-253 follow-up removes them (tested rollback, owner approval, backup), and until then the follow-up's picker filter hides them):** `sql/zella_cartesia_voices.sql` adds six Cartesia voices to the approved list (Katie, Kiefer, Jacqueline, Blake in English; Daniela, Pedro in Spanish), `business_voice.provider`, and the assistant config's Vapi `CartesiaVoice` (provider `cartesia`, voiceId, model from the setting `voice_cartesia_model`, language); the admin wizard's voice picker (`zella_setup_voice_apply`, owner-provision-business). Tested on the isolated copy only (`tests/cartesia_voices/run.sh`) | Applied (Supabase's migration log, checked read only 28 Nov 2026) | 1. The owner adds the Cartesia API key in the Vapi dashboard (Provider keys / credentials, Cartesia). **No Cartesia key goes in Zella Voice's code, settings or Vault:** Vapi calls Cartesia with the key it holds. 2. Done: the file and its prerequisites (`sql/zella_call_disclosure.sql`, `sql/zella_recording_policy.sql`) are applied, and `owner-provision-business` was redeployed on 25 Nov 2026. 3. The web app isn't hosted yet; until it is, the voice picker runs only where the app is run (the codespace). 4. With the owner's separate approval: a test call on a demo business with a Cartesia voice, in English and in Spanish, before offering it. |
| **Only Zella Voice admins change languages (owner's rule, 24 Nov 2026; replaced by D-251 on 7 Dec 2026, language follows the customer, to retire (D-253) in a follow-up pull request; applied, so that needs a new migration with a tested rollback and the owner's approval, `DB-5`, `DB-7`, `NN-4`):** `sql/zella_admin_languages.sql`. Owners could change their receptionist's languages in Settings > Languages; now `zella_business_language_save` refuses everyone but a platform admin with `businesses.manage` (or the zella_owner and super_admin roles) with LANGUAGES_ADMIN_ONLY, audits each change (`receptionist.languages_changed`), and checks the plan (1 language: English only; 2: English and Spanish; no plan and no subscription: no limit, shown as such). The wizard's `zella_setup_language_apply` follows the same plan check and is audited. Voices follow the languages: `zella_business_voice_get` lists, and `_save` and `zella_setup_voice_apply` accept (VOICE_LANGUAGE otherwise), only voices that speak them; `zella_assistant_config` falls back to the default voice for a saved voice that no longer fits and says so in its **notes** (not problems: a problem stops calls). Settings > Languages is read only; the admin business page's AI receptionist tab has a Languages card. Tested on the isolated copy only (`tests/admin_languages/run.sh`) | Applied (Supabase's migration log, checked read only 28 Nov 2026) | 1. Done: applied, and `owner-provision-business` was redeployed on 25 Nov 2026. 2. The web app isn't hosted yet; until it is, owners using an older copy of the app see the old editor and the server refuses their saves. |
| **Voice samples (owner, 24 Nov 2026; Cartesia only since D-335, 21 Dec 2026, with preview lines and Write your own, built, not deployed):** the voice picker is now a carousel of cards with a play button on Cartesia voices (ElevenLabs was removed by D-335). The button asks the new edge function `voice-sample` (signed in members of a business and active Zella Voice admins; only voices on the approved list; rate limited per person and per person and voice) for a short sample of the owner's line ("Hi, thanks for calling. I'm your Zella Voice receptionist. How can I help you today?", in Spanish for Spanish voices). It makes each sample once with the provider's text to speech, keeps it in the private bucket `voice-samples` (`sql/zella_voice_samples.sql`) as `<provider>/<voice id>-<hash of the line>.mp3`, and answers a 5 minute signed link. Vapi voices have none, and neither have the preset ElevenLabs names Vapi uses (burt, marissa, ...): ElevenLabs' API takes only its own voice ids, so only entries with one get a sample. Tested with every provider and storage call mocked (`voice-sample/*_test.ts`) and the bucket on the isolated copy (`tests/voice_samples/run.sh`); never called against Cartesia or ElevenLabs | Applied and deployed 28 Nov 2026 (owner's approval): the bucket and `voice_samples_live` (off then) are in production, checked after; `voice-sample` version 1 is deployed and its code equals main. Since then `voice_samples_live` is on (production read 16 Dec 2026; the 15 to 20 Dec deploy records in `docs/memory.d/`); the owner says (21 Dec 2026) the Cartesia key is now added as an edge function secret (not checked from here; no key is recorded) | 1. The owner adds `CARTESIA_API_KEY` and `ELEVENLABS_API_KEY` as Supabase edge function secrets in the dashboard (Edge Functions, Secrets), never in chat or code. Until then each card says "Sample not available yet". 2. Done 28 Nov 2026: `sql/zella_voice_samples.sql` applied (rollback `sql/rollback/zella_voice_samples_rollback.sql`; `voice_samples_live` is off). 3. Done 28 Nov 2026: `voice-sample` deployed; the web app is not hosted yet (it runs from the codespace). 4. Only with the owner's explicit approval for that specific action, switch `voice_samples_live` on (a live switch): from then the first press of each voice makes one small paid request to that provider, and later presses reuse the stored sample. While it is off nothing is ever sent to a provider. Cartesia samples need `sql/zella_cartesia_voices.sql` (the voices and `voice_cartesia_model`). The provider request formats were read from their SDKs (Cartesia `@cartesia/cartesia-js` 5.2.0, ElevenLabs `@elevenlabs/elevenlabs-js` 2.80.0), not tried against the real services: check the first sample of each provider by ear. |
| **Silent callers (owner, 25 Nov 2026: REQ-VOX-13, `AI-24`):** `sql/zella_silence_timeout.sql` gives the assistant two Vapi `customer.speech.timeout` hooks: "Are you still there?" after 30 s of silence, then at 60 s the goodbye with the business's name (English, or Spanish for a Spanish speaking business) spoken before an endCall. New setting `voice_silence_timeout_seconds` = 60 (clamped 60..1000). Vapi's 3.0.0 types have no `silenceTimeoutSeconds` or idle messages on an assistant (only on the transfer assistant), so hooks are the way (`docs/VOICE_RELIABILITY.md`, Silent callers). Accepts production's `zella_assistant_config` or the one `sql/zella_admin_languages.sql` leaves; that file must also accept this one's version before it can run after it. Tested on the isolated copy only (`tests/silence_timeout/run.sh`) | <!-- coderabbit-ai-generated:v1 --> <!-- coderabbit-ai-generated-section:v1:c9baf93092fbaa651afd916f506abbf928be3f18f703ea0e986b58cf77e462d6 --> Recorded as applied in production ([Supabase migration log check, 28 Nov 2026](SCHEMA_STATUS.md)); live Vapi timing unverified <!-- /coderabbit-ai-generated:v1 --> | Calls get it on their next `assistant-request` with no sync (numbers still on a stored assistant, and the standby assistant, don't). With approval, a test call: stay silent and time the check and the goodbye; confirm the goodbye is heard in full, the ended reason, and that the check doesn't push the goodbye to about 90 s. |
| <!-- coderabbit-ai-generated:v1 --> <!-- coderabbit-ai-generated-section:v1:9123bd8d8797eb6c820594101faae82df3c1e7e1894bae6c11114bfbf409fc5f --> **Owner invitations without the app address** (`docs/archive/ADMIN_AUDIT_2026-11-16.md` BIZ-01). Current invitationResend and the setup-finish send plan reject an unusable ZELLA_APP_URL with 503 before changing state or sending an invitation. <!-- /coderabbit-ai-generated:v1 --> | Open | <!-- coderabbit-ai-generated:v1 --> <!-- coderabbit-ai-generated-section:v1:7c407862abe286bb2872c7e7bf19ce759aff5483cd9bb2bd5a75d6dd5933192c --> Verify production deployment and live ZELLA_APP_URL configuration, then confirm the deployed revision refuses before changing state or sending. These remain unresolved. <!-- /coderabbit-ai-generated:v1 --> |
| **Admin panel audit** (16 Nov 2026): 210 items across every admin page, 16 of them P1, with a page by page section and a build checklist, in `docs/archive/ADMIN_AUDIT_2026-11-16.md`. Evidence: code review, a local browser crawl and visual pass on the isolated database, and read only production checks. | Open | Owner picks the order; the audit suggests one (permissions first, then sign in, invitations and lifecycle). |
| **Scheduled cancellations** (BIZ-03, 16 Nov 2026): the daily job only marked a business cancelled and left its AI receptionist on and its subscription active; the full cancellation ran only when an admin opened Overview or Businesses. `sql/zella_cancellations_scheduled.sql` makes the scheduled path do the full cancellation, hourly. | Applied (Supabase's migration log, checked read only 28 Nov 2026) | It acts only once `zella_jobs_hourly` or `zella_jobs_daily` is switched on (the owner's switches). Then remove the page open fallback from owner-provision-business. |
| **Owner onboarding journey** (owner, 16 Nov 2026): after the admin dashboard work, an owner opens the invitation link, sets a password and two step sign in, checks the details the admin entered step by step, verifies their identity (provider to decide; Persona recommended), sees their plan, pays (Stripe), then goes live. Screens and checklist in `docs/archive/ADMIN_AUDIT_2026-11-16.md`, add on task. | Applied (Supabase's migration log, checked read only 28 Nov 2026); `owner-onboarding` and `identity-webhook` deployed (24 Nov 2026) | The four defaults below stand unless the owner changes one (a one line change in `zella_onboarding_rules()`). Stripe Checkout and the payment gate are applied too (`docs/SCHEMA_STATUS.md`); the Persona connection is still to build. <!-- coderabbit-ai-generated:v1 --> <!-- coderabbit-ai-generated-section:v1:385bca46d7fb1ec85b94d2963985092210b81ce91877d747144697df07d7f3f4 --> A business that is not live still needs verified identity. With payments off, no payment is required. With payments on, the payment gate accepts a bound Stripe payment or a completed step 6. Owners who passed step 6 while payments were off keep that pass and are flagged for owner review (`onboarding_unpaid_before_live`). This is the implemented default pending the owner’s decision before go live. <!-- /coderabbit-ai-generated:v1 --> |
| **Repo build vs production drift.** The isolated build from the repo differs from production in a few places: production is stricter on execute grants for `zella_arrival_window`, `zella_booking_choices` and `zella_capability_on` (server only) and `zella_cross_sell_ideas` (signed in, not anon); `zella_session_proved_email` is security definer in production; production has `zella_audit_privileged_trg` on `platform_admins`; and the repo build keeps an old `zella_calendar_connect(uuid,text,text,text)` that production dropped. | Open | Bring the repo build in line with production (a test-only change to the builder, or a new migration if the repo is right). |
| Database test scripts outside the isolated test server: most are guarded through `build_full.sh` or `sql/baseline/restore.sh` (checked 13 Nov 2026); `tests/features/run.sh` and the three in `tests/voice-reliability/` now use `tests/lib/zpsql.sh` and the guard (G-10) | Fixed in PR #60 | — |
| `tests/voice-reliability/run_all.sh` (and `tests/features/run.sh`, which needs its database) is out of date: it checks its build against production's function bodies of 28 Oct, and five have changed since, so it fails on `main` before any test runs | Open | Refresh the snapshot from production (read-only) and the build scripts, or retire the suite in favour of `tests/deploy/run_all.sh` and `tests/calls/run.sh`. |
| **Conformance check, 13 Nov 2026:** 14 rules pass across the whole system; 5 gaps fixed in PR #59; G-2, G-4, G-5, G-7, G-8 and G-10 in PRs #60–#65; the database parts of G-2, G-4, G-7 and G-8 applied to production on 14 Nov 2026 with the owner's approval; G-1, G-3 and G-9 still open; G-6 closed in code on 24 Nov 2026 (rate limits on `continue-plan`, `calendar-connect` and `store-connect` with the shared `zella_rate_limit`, no migration), not deployed | Open | Follow the order in `docs/CONFORMANCE_2026-11-13.md`. Deploy the three G-6 functions with the owner's approval (the app's matching wording for the limit ships with the web app). |
| `tests/deploy/run_all.sh` didn't apply the newer migrations | Fixed in PR #57 (a `LATER` list applies, rolls back and re-applies them; all checks pass locally) | — |
| **Inbound call routing:** a call whose number and Vapi phone ID match two different businesses' rows is routed by the ID (CodeRabbit, PR #57). Each column is already unique. **Owner decided 27 Nov 2026: refuse and alert** (REQ-VOX-ISO-06, D-52): `sql/zella_call_routing_conflict.sql` makes `zella_business_for_number` return no business for such a pair (whatever the rows' status, and ignoring the call settings' business) and raise one urgent `call_routing_conflict` platform alert per pair of rows; the number alone, the ID alone and matching pairs are unchanged. Every caller already refuses on no business (traced in `docs/ARCHITECTURE.md` §6.7, Call routing). Tested on the isolated local copy only (`tests/call_routing_conflict/run.sh`) | Built, not applied | 1. With the owner's approval, read production's md5 of `zella_business_for_number(text,text,uuid)` (read only): it must be 051170698159c7b440ebb7ca62a3a0eb, else VERSION_MISMATCH, never bypass it. 2. Apply (database only; no edge function, n8n or Vapi change). 3. Check the Voice numbers records for any pair that already conflicts: each one now refuses its calls until it is corrected. Rollback `sql/rollback/zella_call_routing_conflict_rollback.sql`. Open until it is applied with approval and verified (legal launch blocker 31). |
| **No card or bank details on calls (owner, 27 Nov 2026: REQ-VOX-14, `AI-25`, `NN-9`):** `sql/zella_no_card_details.sql` ends every receptionist's instructions (`zella_brain_prompt`, after the owner's instructions and live notices) with a PAYMENT DETAILS section: never ask for, read back or record card numbers, security codes or bank details; stop a caller who starts to give them, say the business will send a secure payment link or a member of staff will follow up, and offer a follow up request. Businesses can't change it. Tested on the isolated local copy only (`tests/no_card_details/run.sh`); no real call | Built, not applied | 1. With the owner's approval, run the evaluation set (AI-15) and read production's md5 of `zella_brain_prompt(uuid)` (read only): it must be 87466ed3ae42a7f4767fbcae7de238c0. 2. Apply; the next call's assistant request carries it. 3. With approval, a test call where the caller starts to read out a card number. A caller's words still reach the transcript, so a number said before the receptionist stops them can be in the transcript (and the recording, once recording is on). |
| **Billing step 2 (plans, balances, usage, alerts):** `sql/zella_billing_allowances.sql`, tested on the isolated database (tests/billing, and the full rehearsal in tests/deploy/run_all.sh). Applied to production on 14 Nov 2026 with the owner's approval and checked by read-only fingerprints; the one difference is `zella_language_allowance`, where production keeps its earlier, stricter role check | Applied; next steps open | Next: switch on calls to the fallback number at 100% (a live change; stopping routine texts and emails at 100% is on since 29 Nov 2026); set `voice_max_call_seconds` to 1200 for the 20-minute cap; fill in the unit costs (`billing_rules.unit_costs`); then deploy the step 3 pages (`owner-provision-business`, which refuses to finish setup without a saved plan, was deployed on 16 Nov 2026 as v18). `tests/browser/wizard-journey.cjs` needs the billing migration in its database now. |
| **Payments provider is Stripe** (D-34 changed 13 Nov 2026: Zella Voice is a Wyoming LLC). Integration reference from Stripe's docs in `docs/PAYMENTS_ARCHITECTURE.md` §16; auto-reload and pay as you go charge automatically (D-54 closed) | Open, owner | The owner completes the Stripe account checklist (§16.7: EIN, identity, US bank account, Billing on, sandbox keys saved as staging secrets by the owner), and decides when a trial business pays the setup fee. |
| **Stripe payments, built switched off (lane F, 16 Nov 2026):** the owner's instruction "complete everything; once Stripe is made we just add the webhook". Built so far: the Stripe client `_shared/stripe.ts` and the local fake `tests/stripe_fake/fake_stripe.ts` (no test reaches Stripe); the rebuilt `billing-webhook` and the new `billing-worker` with `sql/zella_stripe_pipeline.sql` (gaps C-1 to C-8 closed; the live `zella_reconcile_billing_events` job unchanged); Checkout and the saved card trial for onboarding step 6 (`sql/zella_stripe_checkout.sql`, `billing-api`; <!-- coderabbit-ai-generated:v1 --> <!-- coderabbit-ai-generated-section:v1:f9336a40e98b597322bb1c693c7ffd6fbe2c55ef9d46caac3a7e9480133dc918 --> only a bound Stripe payment counts as payment confirmation; the gate also honors completed step 6 as described below <!-- /coderabbit-ai-generated:v1 -->); renewals, failed payments and the 5 day pause (`sql/zella_stripe_renewals.sql`; Stripe retries, Zella Voice never charges a renewal; 30 days unpaid only alerts a person); packs bought by the owner and auto reload (`sql/zella_stripe_packs.sql`; a PaymentIntent on the saved card; one pending reload at a time; the monthly spend limit; never blocks a usage entry); refund requests with server side eligibility, approved only by the Zella Voice owner (`sql/zella_stripe_refunds.sql`; a Dashboard refund is recorded and alerted); cancel and continue synced to Stripe from `businesses.cancel_at`, latest choice wins (`sql/zella_stripe_cancel.sql`); invoices recorded from Stripe invoice events and the admin Payments panel on Plans & subscriptions (`sql/zella_stripe_invoices.sql`, `web/src/admin/BillingRecords.jsx`); disputes recorded, the account suspended while one is open, shown to admins (`sql/zella_stripe_disputes.sql`); billing emails decided in the database and rendered into the platform outbox, held while `email_live` is off (`sql/zella_stripe_emails.sql`); **owner decision R59 (27 Nov 2026):** Zella Voice may keep only the card brand and last 4 digits that Stripe returns (§9), never the expiry (shown on screen only while paying, from Stripe's preview); the billing templates that show them stay held (MISSING_FIELD card) until storing those fields and the template changes are built and verified; reconciliation that never corrects money, the Events API catch up for a webhook that was down, and one end to end journey test through the fake Stripe (`sql/zella_stripe_reconcile.sql`, `tests/stripe_e2e/journey_test.ts`); not built: pay as you go charging (§6.9). **Plan changes for a business paying through Stripe must go through `zella_admin_plan_change_start`:** a renewal Stripe bills on another plan version than the period's is held for a person (quarantined), never granted; upgrade and downgrade (`sql/zella_stripe_plan_change.sql`: Stripe's preview, the owner confirms, applied only when paid at the preview; downgrades by schedule from the period end; switching monthly and yearly is not built); **owner decision 16 Nov 2026:** the pay before going live check is off until payments are live (`sql/zella_stripe_payment_gate.sql`): while `payments_live` is false, go live doesn't wait for a payment and onboarding step 6 says Payment opens here soon and can be passed; <!-- coderabbit-ai-generated:v1 --> <!-- coderabbit-ai-generated-section:v1:36e7552660a922c8a9a28f7d018284bf5342b5d298d3dc718c2c9493c299495a --> once switched on, pay before going live applies subject to the step 6 exception below (`first_payment`: `not_until_payments_live` while `payments_live` is false, `pay_before_live` while it is true) <!-- /coderabbit-ai-generated:v1 -->; usage alert emails at 80% and 100% of minutes (`sql/zella_stripe_usage_emails.sql`), held until payments and email are live. **Defaults chosen pending owner decision (20 Nov 2026, review of PR #108):** the most conservative choice that matches production today (money never moves twice, nothing charged or refunded automatically that wasn't before, refuse rather than guess): (1) a downgrade already scheduled at Stripe stays, and no other plan change starts until it takes effect or a person cancels it (`DOWNGRADE_SCHEDULED`); (2) missed events are read from a stored watermark that moves only after a complete scan; a longer backfill is a separate, manual, approved step; (3) a pack can't be used while its refund is pending (its units are held at approval and freed if the refund fails); (4) a Checkout session that expires is not paid: the owner starts again, nothing is charged automatically, and a session for a changed plan is expired at Stripe before a new one opens; (5) an owner who finished step 6 while payments were off is not blocked afterwards: switching payments on flags each such business (alert `onboarding_unpaid_before_live`) and changes no access | Applied (Supabase's migration log, checked read only 28 Nov 2026); <!-- coderabbit-ai-generated:v1 --> <!-- coderabbit-ai-generated-section:v1:73e020c5e5ab47ed8b5e09d466fa0cf013eae7b4373d6f12b2b8726db6f18501 --> `billing-api`, `billing-worker` and `billing-webhook` deployments recorded 24 Nov 2026 ([PR #150 status update](https://github.com/singhdhruv525-source/Zella-AI/commit/0348dea8d6155a3b3ba50af7f52b23bda1269fbf)); see the next row for webhook revision verification <!-- /coderabbit-ai-generated:v1 --> | <!-- coderabbit-ai-generated:v1 --> <!-- coderabbit-ai-generated-section:v1:eb72b8e56812ab2d062ce568bf7bc3b34f99a50f6c09d35c569b21dabb4779ce --> Follow the [go-live runbook](PAYMENTS_ARCHITECTURE.md#167-the-owners-account-checklist-needs-the-owner-nothing-here-is-done-by-claude). Before adding `STRIPE_WEBHOOK_SECRET`, verify that the rebuilt step 4 webhook is deployed and its tests pass. Confirm the step 6 default with the owner before switching payments on. <!-- /coderabbit-ai-generated:v1 --> |
| <!-- coderabbit-ai-generated:v1 --> <!-- coderabbit-ai-generated-section:v1:68cf93e4603e5de58c78409753127bee8c0bdeb76f27c95002f3aa4223420cc4 --> **`billing-webhook` deployment verification**: step 4 rebuilt the webhook to verify and store events for `billing-worker` ([Stripe design §6.0b and historical audit §17](PAYMENTS_ARCHITECTURE.md)). The [PR #150 status update](https://github.com/singhdhruv525-source/Zella-AI/commit/0348dea8d6155a3b3ba50af7f52b23bda1269fbf) records a 24 Nov 2026 deployment without a version or source revision. | Deployment recorded; revision unverified | Keep `STRIPE_WEBHOOK_SECRET` unset until the owner verifies the deployed source matches the rebuilt step 4 webhook, records the version and deployment date from Supabase, and confirms the step 4 tests pass. If the old revision is still deployed, deploy the rebuild with approval first. <!-- /coderabbit-ai-generated:v1 --> |
| **Workflow-failure emails:** `sql/zella_workflow_alert_email.sql` would have kept n8n failures in the dashboard only | Dropped (owner, 28 Nov 2026): it no longer matched production | To keep `workflow_failed` out of admin emails, set its alert rule to bell only (urgent alerts still email). |
| **Unsubscribe functions have no rate limit** (SEC-6 gap, architecture §30) | Fixed, applied 14 Nov 2026 | `sql/zella_unsubscribe_limit.sql`: lookup 30 and save 10 per link per 10 minutes, unknown links answered before counting, and an opt-out is never refused (NN-8: it is skipped only when the person's latest choice is already opted out). The web page's busy state keeps the Unsubscribe button and must ship with it. Already applied; do not apply again. |
| Other rulebook gaps from the 12 Nov review: industry branches in database functions (BIZ-10) | Open | Plan it as its own PR. The `business_id` columns on six business-owned tables (TEN-1) were added by G-8, applied 14 Nov 2026. |
| **Call-minute margins:** pack prices are below a 60% margin at an estimated $0.15/min cost, and the 250-minute pack costs more per minute than the 100-minute pack | Open, owner | Measure the real cost per minute from Vapi call logs, then revisit. |
| PR #42 outside-diff finding: the webhook metadata business-ID fallback | Open | Review and fix. |
| The last commit of PR #49 (`a5bcb54`, a merge commit) was never reviewed by CodeRabbit | Open | Low risk; re-review if touched. |
| Audit follow-ups M-3, M-4, L-2, L-4, L-5 | Open | `docs/ZELLA_REMEDIATION_CHECKLIST.md` |
| "Something is missing in the app" (owner, no details yet) | Waiting on the owner | |
| **Emails from Zella Voice to businesses:** catalogue and admin preview built; outbox `sql/zella_platform_emails.sql` applied 15 Nov 2026 (empty) | Open | Delivery applied and deployed 15 Nov 2026 (`sql/zella_email_delivery.sql`; `platform-emails` v1, which refuses a call without the Vault secret). Event based: a new email wakes the sender at once; the minute job is only a safety net. Still off, each with approval: set `platform_emails_url` and the sender address (`email_from_address`), add `RESEND_API_KEY` to the function, switch on the two event triggers and the safety net job, then turn on `email_live`. Billing emails per Stripe event in step 4. |
| **Paid extra lines and the business emails (PR #185, 3 Dec 2026):** built, not applied: `sql/zella_location_number_billing.sql` (paid extra location or number, the plan upgrade pattern), `sql/zella_email_must.sql`, `sql/zella_email_documents.sql` (document links, `/documents`), `sql/zella_email_purge_notice.sql` (M18, AA29) and `sql/zella_billing_email_fixes.sql`. Owner decisions behind them: MA4 (one email layout, documents as links), AA29 (deletion notice), AA30 (footer legal line), the owner's payment notes of 2 Dec 2026 | Open | The owner decided the money problems found in the review on 3 Dec 2026 (R1 to R8, §5); they are built in `sql/zella_extra_line_money_rules.sql` and `sql/zella_extra_number_capacity.sql` (built, not applied). Still open: the band date. `docs/BACKEND_SCHEMA.md` is regenerated only from the applied schema, after the owner applies these. |
| **Usage limits that act:** `sql/zella_usage_enforcement.sql` applied 15 Nov 2026 (fingerprints match the tested copy); the messages switch is on since 29 Nov 2026 (owner's approval), the calls switch is off; voice-rules v8 deployed 15 Nov 2026 (files match `main`; unsigned requests refused) | Open, owner's approval | 1. Give one demo business a test fallback number the owner controls. 2. Staging call with the calls switch on for it, to prove Vapi transfers on the `destination` reply. 3. Before turning on `usage_enforcement.calls`: every live business has an allowance set up (once `sql/zella_call_limits.sql` is applied, an unknown allowance closes calls instead of answering), and provider spending and concurrency caps are set at Vapi and the LLM provider (ElevenLabs is no longer used, D-335). Note that applying `sql/zella_call_limits.sql` starts the per business limit on calls at the same time (10) even while the switch stays off. Then turn on `usage_enforcement.calls`, with approval (`.messages` is on since 29 Nov 2026). The monthly spending limit for pay as you go needs payments (step 4). |
| **Messages from a business with no paid plan or trial still go:** fixed in production on 29 Nov 2026 (`sql/zella_message_gate_no_plan.sql`, owner's approval): customer texts and emails from a business with no paid plan or trial are refused with the reason `no_active_plan`, and `usage_enforcement.messages` is on (calls stay off) | Done | Fingerprints of the three functions checked on production before and after applying. Checked after switching on: the gate refuses all four active businesses (`no_active_plan`); all four are test businesses with no plan (owner, 29 Nov 2026). The switch also stops routine customer messages at 100% of a plan's texts or emails (D-43). A real business needs a paid plan or a trial before it can message customers. `sms_live` and `email_live` are still off. Rollback: `sql/rollback/zella_message_gate_no_plan_rollback.sql` removes only the no-plan refusal and leaves the switch on, so the 100% rule still acts; to stop all message blocking, also set `usage_enforcement.messages` to false. |
| **Usage with no billing period was closed silently:** fixed in production on 29 Nov 2026 (`sql/zella_billing_retry_escalation.sql`, owner's approval): a failed charge listed for retry that finds no billing period stays open, is escalated once with a platform alert after 5 tries and is still retried, and every text named on it is kept | Done | Fingerprints of both functions checked on production before and after applying (bodies are the tested versions, settings unchanged, server only). Rollback: `sql/rollback/zella_billing_retry_escalation_rollback.sql`. |
| **Fallback number for every business** (owner, 15 Nov 2026: decided at Create Business, REQ-BIL-34). New businesses can't finish setup without one (owner-provision-business, merged; deployed 16 Nov 2026 as v18). | Open | The 4 businesses in production are demo businesses (owner, 15 Nov 2026), so none needs a real fallback number; one gets a test number for the staging call. |
| **Businesses list (UI-03, UI-04, BIZ-15, BIZ-16, BIZ-23, BIZ-24, BIZ-27, BIZ-29):** the paged list action `businesses_list` and the slimmer `dashboard_data` (no members) in `owner-provision-business` are built on branch `claude/admin-businesses-list`, not deployed. The web app works against the deployed function: it gets 400 "Unknown action", falls back to `dashboard_data` and says so on the page | Open, owner's approval | Deploy in either order. `dashboard_data` keeps every field the Offers page, the setup wizard and an older web app read. Overview's totals (`overview_data`) still stop at 1,000 rows (BIZ-15, Overview part). Owner decision: `businesses_list` shows every `businesses.view` role (read only admins too) each business's saved plan tier, version and billing interval, no prices. That is new for `businesses.view` (`tenants_search` only shows the subscription's plan name); if plan detail should stay with billing roles, gate it on `billing.view`. |
| **Safe retry on Platform operations (OPS-05):** `sql/zella_retry_event_safe.sql` (built, not applied). `zella_retry_event` gains a reason argument and refuses an event that already acted; `zella_start_execution` refuses a run of an event that isn't claimed (EVENT_NOT_CLAIMED) or that names another business (EVENT_BUSINESS_MISMATCH), and the Event Router stops for that event instead of running its handler | Open, owner's approval | Goes live as one step, in this order: the n8n Event Router (re-import `n8n/workflows/zella-event-router.json`, so a refused start runs nothing), then the SQL, then the web app (it sends the reason; the old app's retry would fail until it is published). Rollback in reverse. Not covered: two workers that both hold a claim (the 10 minute reclaim); claims carry no owner token yet |
| **Status page honesty (OPS-01, OPS-02):** production's `/status` says "Everything is working" although every check and job is off (read 16 Nov 2026). `sql/zella_status_honest.sql` built, not applied | Open, owner's approval | Apply with the web app (either order). Once applied, `/status` will read "Not every part is checked right now" until the provider checks and the `zella_dispatch` job are switched on (PLT-07). |
| **Event based n8n dispatch missing in production (26 Nov 2026, read only check):** `zella_kick_dispatch()` and its eight `zella_kick_dispatch` triggers (`sql/zella_dispatcher.sql` section 5) were never applied, so saved work waits for the once a minute `zella_dispatch` job, which is off. Production's dispatcher is `sql/zella_dispatch_response.sql`'s version (md5 `48ebbf41...`); the eight tables exist. `sql/zella_event_dispatch.sql` built and tested on the isolated test database (`tests/event_dispatch/run.sh`), **not applied**; it creates the triggers switched off | Open, owner's approval | Two separate approvals: apply the file, then switch the triggers on (`n8n/GO-LIVE.md`). Switching on calls n8n for real at the next save, because `n8n_dispatch_enabled` is true and the base address and secret are set; with the workflows unpublished each call gets a 404 and a warning alert. A save within 2 seconds of a kick, or work due later, waits for the next kick or the `zella_dispatch` job |
| **Business moments** (record day, call surge, weekend on call gaps): `sql/zella_business_moments.sql` applied 15 Nov 2026 and added to the hourly group; in app notifications only | Open, owner's approval | They run only once the timed job `zella_jobs_hourly` is switched on (it is off in production, like most timed jobs; only `zella_usage_thresholds` and `zella_billing_reconcile` are active). Later moments need data the app doesn't keep yet (recall due dates, seasonal demand such as tax season). |
<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:6e5b277f12a94322db00d37eea7cddebd048cecc2fe96e03c66e01e4ad558150 -->

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:44475789537561584405377fe5587ab23fd1313fd118d63234da08006668f4bd -->

**Plan changes for a business paying through Stripe (pending owner decision).** **Superseded on 4 Dec 2026 by `sql/zella_plan_step_guard.sql` (never apply `sql/zella_stripe_plan_guard.sql`: it and `sql/zella_plan_catalog_lock.sql` refuse each other; apply `sql/zella_plan_step_guard.sql`, step 9a, instead); the same refusal, STRIPE_PLAN_MANAGED, now also covers Custom requests and their approval.** The proposed `sql/zella_stripe_plan_guard.sql` blocks new local plan versions for current Stripe subscriptions and preserves retries. The Billing tab and Plan & pricing step honor the guard. The existing Stripe workflow expects an already saved target version. Before payments go live, confirm the block or design a draft target for Stripe preview and confirmation. Apply the approved guard before deploying the web changes.

**Custom minimum (owner, 4 Dec 2026, PR #227):** the price list's rule, checked against the business's size: at least 10 users AND (4 or more locations OR 3,000 or more minutes a month). Users and locations count as the greater of the figure stated and what the business has today (server actuals); minutes a month are the requester's own estimate (no actual exists). `zella_plan_evaluate_internal` (`custom_below_minimum`) and `options.custom.eligibility.rule` ("min_users and (min_locations or min_minutes)") in `sql/zella_plan_step_guard.sql`, and the Custom card ("For 10+ users, with 4+ locations or 3,000+ minutes/month.") say the same. Was built as (10 users AND 4 locations) OR 3,000 minutes.

**Operational notes from CodeRabbit's review of PR #156 (30 Nov 2026, minor, fail safe):** (1) (now `sql/zella_plan_step_guard.sql`, which supersedes the guard) rolling back `sql/zella_stripe_plan_guard.sql` on its own, while the web app that reads `stripe_managed` stays deployed, makes the Plan & pricing step read only for every business (including new ones), so roll the web app back first, or apply the guard again; (2) with `sql/zella_business_staff_notes.sql` applied, `zella_export_tables()` has a new fingerprint, so re-running `sql/zella_business_export.sql` or its rollback refuses (VERSION_MISMATCH) until the staff notes rollback has run first; both fail closed and never expose notes.

**Who may change a business's plan (CodeRabbit security finding on PR #158, 30 Nov 2026, minor; owner: track it in
`docs/GO_LIVE.md` and decide before go-live).** The Plan & pricing step opens only with `businesses.manage`, but
`zella_admin_plan_save` checks only `billing.manage`, so a billing-only admin could save a plan by calling the server
directly (signed-in staff only, audited). Already so before PR #158, which only documented both permissions.
Recommended fix: a new version-guarded SQL file adding the `businesses.manage` check, with an exact rollback.

- **Two step sign in policy missing on 60 tables (found 1 Dec 2026, `docs/admin/MFA_POLICY_GAP.md`):** 60 of the 215
  public tables with row security lack `zella_mfa_required`; they were made after `zella_mfa_enforcement`. Nine are
  readable by signed in people (on paths outside the API an `aal1` session of someone with an authenticator could read
  three of them); 51 are server only. The fix `sql/zella_mfa_policy_gap.sql` is built and tested, **not applied**; it
  needs the owner's approval.
**Stripe Checkout and plan versions (CodeRabbit on PR #158, 30 Nov 2026; pending owner decision).** A Checkout for plan P can complete after a local save made plan Q, so Stripe bills P while allowances follow Q; and while a business has no subscription row, a plan save and its first checkout completion aren't serialized (the checkout insert doesn't take the `zella_business_plan:` advisory lock). CodeRabbit's automatic fixer started a payment change for this inside the smaller fixes PR; it was left out (wrong place, and a product decision). Before payments go live, choose the rule (refuse or reconcile a completion whose plan is no longer current, or block saves while a checkout is pending) and build it with the Stripe plan guard, guarded and tested, with the owner's approval.

<!-- /coderabbit-ai-generated:v1 -->

<!-- /coderabbit-ai-generated:v1 -->

- **Docs cleanup (owner approved, 9 Dec 2026):** the dated and one-off audits (`docs/*AUDIT*.md`,
  `docs/admin/TIMEZONE_AUDIT.md`), `docs/admin/handoff/`, `docs/review/` and `docs/plans/` moved to `docs/archive/`
  (same paths under it; `docs/archive/README.md`), every link outside SQL updated. SQL files keep the old paths in
  their comments (applied migrations are never edited; the two pending ones are held). The old screenshots
  (`docs/screenshots/`, `docs/industry-screens/` and what was in `docs/admin/screenshots/` on 9 Dec, about 170 MB) were
  removed; they are in git history. `docs/admin/screenshots/` itself stays (owner, 20 Dec 2026): the browser tests save
  their admin page screenshots there, and the newer ones are kept.
  Deploy records made after this go in `docs/archive/admin/handoff/` too, or the record PR moves its folder there.
  The 8 Dec and 9 Dec deploy folders (`deploy-8dec/`, `deploy-9dec-pm/`, `deploy-9dec-max/`), which reached main
  before this cleanup merged, were moved into `docs/archive/admin/handoff/` in the same pull request (20 Dec 2026), with
  their links. Not moved: `docs/handoff/2026-12-10/`, which `docs/HANDOFF.md` still points to.

## 5. Decisions

- **Self sign-up on the web: the complete architecture (owner, 20 and 21 Dec 2026; D-319 to D-325, D-328, D-332):**
  written into `docs/ARCHITECTURE.md` §10.21 with diagrams (the owner wants all architecture in that one file, not a
  separate document); designed, not built; mock-ups on the local branch `claude/self-signup-mockup`. The order (D-324):
  welcome and demo, account (Google, Apple or an emailed code, no password), consent, business, receptionist, plan,
  review, payment (never a trial, D-79), then the checklist (ID after payment, D-321; phone; notifications; one 2-minute
  test call, recommended), submit, and a Zella Voice owner's approval (D-320: the number is bought only then; a decline
  refunds everything with the reason, D-323). The owner's answers on 21 Dec (D-332): the review "usually takes about 10
  minutes" (D-334; it was 5 to 10) with an instant alert to the owners; the test call is recommended; unpaid drafts get reminders on day 1 and
  day 3 and are removed after 30 days; at sign-up the existing number is kept by forwarding, moved in later. New switch
  `self_signup_live` (off). Read from production for it (21 Dec, read only): `zella_mfa_satisfied()` lets an owner with
  no authenticator factor through, so a passwordless owner isn't blocked by the data rules. Open: the wording outside
  review hours, and whether an authenticator code becomes required after go live. Rulebook `BIZ-9` and "Who the owner
  is" updated to D-320.

- **Dedicated receptionist, step 3 part 5: `assistant-sync` is event-based, with a 15-minute safety sweep (owner
  direction, 9 Dec 2026):** built, not applied (`sql/zella_assistant_sync_wake.sql`). Marking a business wanted or
  dirty calls the function once per debounced moment (the `zella_kick_platform_emails` pattern: a database event ->
  `net.http_post`, the secret in Vault), with `not_before` = the row's debounced time (60 s, 10 s for a publish); the
  function answers 202 and runs then in the background. A burst of edits keeps one time, so one call (a wake log,
  `assistant_sync_wakes`, dedupes). The timer is only a safety net (every 15 minutes; orphans daily), counts due rows
  through indexes and makes no HTTP call when nothing is due. Both jobs are created switched off and nothing is
  called until `assistant_sync_url` is set. Tests: 33 checks with the test server's recording `net.http_post` (one
  wake after a mark, one for a burst of 5, zero calls when nothing is due) and 3 Deno tests. Open: confirm the edge
  runtime keeps a background task alive for up to 70 s (`EdgeRuntime.waitUntil`). Lesson: in PL/pgSQL a literal
  `'...'::regprocedure` is folded when the statement is planned, so guard a function that may not exist with
  `to_regprocedure(...)`, not a cast.

- **Dedicated receptionist, step 3 part 4: outgoing calls on the business's own assistant and number (D-276 spec
  §5.4, Q5):** built, not applied (`sql/zella_dedicated_receptionist_outbound.sql`, n8n `call-plan.js`). New
  `zella_call_config(business, preferred_number)`: switch off or outside the pilot = today's config exactly; else the
  business's own saved assistant (only active, in sync and holding the current settings; a mismatch marks it dirty),
  the number the original call came in on (else its oldest active one; never paused) and the saved prompt's
  variables. The claims (production's `6389cceb` and `b5cfa7ee`, archived) never hand out a held item: a callback is
  released with the reason for 15 minutes, a task put back 15 minutes, no attempt used either way. The Plan adds the
  call's own variables and `zella_direction: 'outbound'`, and refuses a dedicated item missing either id. Open for the
  owner: the saved prompt has no "If this is an outgoing call" section yet (a prompt change, `AI-15`), so the switch
  must not be on with `calls_live` on until it passes the evaluation set (spec §7.3 step 10).

- **Dedicated receptionist, step 3 part 3: `provider-deletions` learns assistants (D-276 spec §3.5):** built, not
  deployed. For `object_kind = 'assistant'` it reads the assistant first and asks
  `zella_provider_deletion_assistant_check` (#766) before `DELETE /assistant/{id}`: another business's metadata, or none,
  is `not_ours` (recorded as failed `not_ours`, one urgent alert, nothing deleted; production's
  `zella_provider_deletion_result` is unchanged, so it retries with back-off and dead-letters after 10 like any
  failure); a 404 on the read is `not_found`; a check that can't be asked is `dispatch_failed` (502), never a pass.
  Calls are unchanged. Tested with fakes only: 16 Deno tests, and the function's `runOnce` against the real deletion
  queue on the isolated copy (a closed business's assistant deleted and its row marked `deleted`; B's id carrying A's
  metadata never deleted).

- **Dedicated receptionist, step 3 part 2: the `assistant-sync` worker (D-276 spec §3.2 to §3.7, §6.5, §8.3):** built,
  not deployed; its SQL (`sql/zella_assistant_sync_worker.sql`) built, not applied. The worker claims, asks the
  database to let each request go, sends (create `POST`, whole-payload `PATCH`, verify `GET`, a lost create reconciled
  by listing assistants made since the claim and matching both the create key and the business) and reports one
  outcome per claim, never Vapi's body. Echo hash: Vapi's answer projected onto exactly the paths sent, keys sorted,
  SHA-256 (not md5: it is only compared with the worker's own hashes, and Web Crypto has no md5), so Vapi's defaults
  are not drift. The verify envelope now carries the payload Vapi was sent (`zella_assistant_sync_claim`, one exact text
  change, archived). The daily orphan sweep lists every assistant and hands those with Zella Voice metadata to
  `zella_assistant_queue_orphans` (reason `orphan`; an id any row holds, a create still being reconciled, anything
  under an hour old and anything already queued are kept; nothing while the switch is off).
  `zella_provider_deletion_assistant_check` is for `provider-deletions` (next part). Tests: 16 Deno unit tests (an
  injected fake Vapi and a local fake server through `VAPI_API_BASE`) and 14 end-to-end cases of the worker against the
  real queue on the isolated copy (every §8.3 row). It is woken by events, with a 15-minute safety sweep (step 3 part 5). Open:
  `metadata.zella_env` (spec §3.2) isn't in the payload yet, so staging and production must keep separate Vapi
  organisations (`VEN-2`).

- **Dedicated receptionist, step 3 part 1: `voice-rules` learns the saved answer (D-276 spec §5.1, §8.2):** built,
  not deployed. A `served` answer from `zella_assistant_for_call` with a uuid `assistant_id` and an object of string
  `variables` (Liquid-safe names, at most 20, each at most 20,000 characters) becomes
  `{ assistantId, assistantOverrides: { variableValues } }`; it is checked in `logic_test.ts` against a literal of the
  SDK's `ServerMessageResponseAssistantRequest` (`@vapi-ai/server-sdk` 3.0.0, `deno check`). Anything malformed gets the
  spoken refusal, never the standby or another assistant; the standby branch (`ok: false`, `fallback_assistant_id`)
  is unchanged and kept apart. Deploying it changes nothing while `dedicated_receptionist_live` is off (the database
  never gives a saved answer then); the deploy is the owner's step 3 (`REL-7`).

- **Dedicated receptionist, step 2c part 3: calls use the saved assistant (D-276 spec §5.1, §5.2):** built, not
  applied (`sql/zella_dedicated_receptionist_calls.sql`). `zella_assistant_for_call` answers with the business's saved
  id and that call's variables only when the switch is on, the business is in the pilot, its row is active and in sync
  and the synced hash is the current one; otherwise today's per-call answer, unchanged, recorded `built`. The daily
  update gap of part 2 is closed: the desired hash is md5 of the stable assistant, with the closures window and the live
  notices moved into Liquid variables exactly where they were (the rendered prompt equals today's, also on production's
  prompt with the payment rule last), so the same settings hash the same on every date (tested today and tomorrow by moving the
  closures' clock, in a rolled-back transaction). Business text sits in `{% raw %}` blocks (`SEC-21`). The switch still waits for step 3
  (`voice-rules` must learn the saved answer) and the evaluation set (`AI-15`). Lesson: production's prompt has moved on
  from `sql/MANIFEST` (b1's payment rule, b3's local-date closures, card 10's `zella_assistant_for_call` `c53f11fc`, not
  `03ee44c3`): a template built from this branch's MANIFEST is stale. Build the base from the deploy record plus the 98
  files of the 9 Dec deploy (fingerprint 256 / 6530 / 5020a1bb) and pin against that.

- **Dedicated receptionist, step 2c part 2: the sync queue (D-276 spec §3):** built, not applied
  (`sql/zella_assistant_sync_queue.sql`). The database owns the work (`ARC-4`): mark wanted and dirty (from publish,
  knowledge and the sweep), claim (one in flight per business, `SKIP LOCKED`, the platform rate), dispatch (`dry_run`
  while the switch is off) and result (the §3.6 table, reconcile, drift, back-off, dead letter), plus close, freeze and
  purge handling through `provider_deletions`. Triggers rather than replaced functions, so the rollback is a drop. Known
  until part 3: the desired hash is md5 of the whole assistant, which holds today's date, so with the switch on every
  saved assistant would update once a day; part 3 moves the per-call parts into variables. **Do not turn the switch on
  until part 3 is applied** (coordinator, 9 Dec 2026). Lesson: a test of the queue
  must release every envelope it doesn't use, or the claim check (`business_assistants_claim_check`) blocks later
  updates.

- **Dedicated receptionist, step 2c part 1: the saved receptionist records and the switch (D-276 spec §4, §7.2):**
  built, not applied (`sql/zella_dedicated_receptionist.sql`). Server-only `business_assistants` and
  `business_assistant_events`; `dedicated_receptionist_live` off, an empty pilot scope, 30 Vapi requests a minute; only a
  Zella Voice owner changes the scope (audited); admins read codes and the id's last 6 characters. Nothing writes the
  tables until the queue file (part 2), and nothing on a call reads them until the routing file (part 3).
  `live_switch_catalog` is in production (`sql/zella_live_switches.sql`, applied 9 Dec 2026), so the first apply lists
  the switch; on a fresh database without that table the row is skipped. Events are append only: an update, delete or
  truncate is refused for every role; only a business purge's cascade removes them.

- **Dedicated receptionist, knowledge cap (owner, 9 Dec 2026, D-276 §5.6; C-1 to C-3 "Accept all (Recommended)"):**
  built, not applied (`sql/zella_knowledge_cap.sql`, REQ-KNW-08). Its own trigger, not a change to
  `zella_knowledge_guard`. It also stops staff approving answers: the owner decided "Owner/admin/manager only" (9 Dec 2026, recorded under
  D-276); staff draft and suggest, the Knowledge base page offers them no approval (`web/src/knowledgeRoles.js`, tested),
  a viewer reads. Production lets any non-viewer member approve until this is applied. The cap takes effect once this file is applied: the price list v11 is in production (applied 9 Dec 2026 with `zella_pricing_versions.sql`, migrations `zella_max_b2_part2` and `zella_max_b2_part3`).

- **Dedicated receptionist, step 1: the AI evaluation runner (owner, 9 Dec 2026, D-276 Q10 "build the runner first";
  `AI-15`, `AI-16`):** built, not applied. `sql/zella_ai_eval_runner.sql` and the harness
  `web/supabase/functions/_shared/eval-harness.js` run a business's test questions against the real assistant payload
  and tool path with a stand-in model and ten rule checks, and store the run in `ai_eval_runs` (`mode = 'harness'`),
  pinned to the hash a served call records. No provider call. Lesson: a stand-in model proves the instructions and the
  tool path, never a real model's behaviour; say which one a result came from. Not wired to the AI model gate or the
  rollout yet (both still `NEEDS_PASSING_EVAL`). Plan: `docs/superpowers/plans/2026-12-09-dedicated-receptionist.md`.

The owner's decisions of 9 Nov 2026 are in `docs/ARCHITECTURE.md` §23.1, and the open ones are in §23.2. The ones
most often needed:

- **D-139, erasing a customer erases everything about them (owner, 5 Dec 2026):** when a customer asks to be deleted,
  everything about them is erased within 30 days (`PRV-5`), including what staff, callers, the AI and the system wrote.
  Kept: the consent and opt-out records (`contact_consents` untouched, opt-ins included with their number, email and
  evidence, `NN-8`; retention basis for counsel), a minimal "deletion done" record (`data_rights_requests`
  without the requester's name, contact or note; whether a law needs them is a question for counsel), and money records
  (amounts kept for taxes, descriptions and names removed). Built in `sql/zella_erase_customer_everything.sql`, stacked
  on #684, not applied. Review fixes (6 Dec 2026): it also clears call failure reasons, free text callback outcomes and
  callback attempt errors, locks the customer row (a booking made during the erasure is erased too), and a
  fulfilled erasure request no longer takes a note. What it can't erase is listed in `docs/admin/DEPLOY_ORDER.md`.
  Review fixes (8 Dec 2026, D-232): a new message or Meta reply on an erased customer's conversation is refused
  (`CUSTOMER_ERASED`, trigger `zella_erased_customer_guard`); a Meta reply a worker claimed before the erasure is
  cancelled, and the Meta Sender now takes its token per reply from `zella_meta_send_token` (none for an erased
  customer's reply; the workflow change ships with the file); its report (`zella_meta_record_send`) never queues such a
  reply again. The rollback refuses while any erased customer exists (`ROLLBACK_BLOCKED`). Left open: a token handed
  out just before an erasure can still be used for that one send.
  Second review (8 Dec 2026): the mark is now the erasure's own `customer_erased` audit record, server-only (it was
  `customers.metadata.erased`, which any active non-viewer member can change: a staff member cleared it and a late
  message and the rollback went through). The customer row is locked before the erasure's first write (it used to be
  locked only after messages, calls, callbacks, appointments, tasks and requests were cleared, so a booking committed
  meanwhile kept its description). A new trigger, `zella_erased_customer_link_guard`, on the 22 tables whose
  `customer_id` links a customer, refuses a row that links an erased customer after waiting for an erasure under way (a
  booking made during an erasure was kept after it); not on `contact_consents`, `email_unsubscribe_tokens` (`NN-8`) or
  `data_rights_requests`. An inbound email replying to an erased customer's thread starts a new conversation instead of
  failing the webhook. Every lock waits at most 2 seconds. #728 (merge keeps opt-out) edits `zella_erase_customer` and
  `zella_receive_inbound_email` too: the two files' edits commute, the file accepts #728's versions, and the order
  chosen is #728 first. Lesson: a mark that guards erased data must live where only the server can write it; check the
  table's grants and policies before trusting a column as a fence.
  Third review (8 Dec 2026): the link guard now returns at once for another business's customer, so the tenant check
  answers as for a live customer (it used to say CUSTOMER_ERASED, telling another business that a customer was erased);
  the voice path's tables get their triggers last (each keeps its lock to the commit); the rollback's count includes
  customers erased before the file, so DEPLOY_ORDER gives a read-only count to run before deploying. Lock order is the
  customer, then their rows; a writer that takes them the other way round can deadlock with an erasure (PostgreSQL ends
  one, nothing half done is kept): #690 moves the voice-path writers to the customer first. The suites use main's
  `tests/lib/name_claim.sh`.
  Lesson: under `set -u`, bash unsets a coprocess's `_PID` variable when it ends; keep the process id under a name of
  your own (the inline name claim in `tests/erase_customer_everything/run.sh`, `claim_test.sh`).
- **Automatic payment in the billing emails (owner decision D-136, 5 Dec 2026; G-05):** auto pay on means Stripe
  charges and retries; off means the business pays the invoice itself. Every billing email takes `autoPayOn` from the
  Stripe subscription's `collection_method` (`sql/zella_billing_email_autopay.sql`), as Stripe last reported it, so C1,
  B1, A3 and A2 don't promise a card charge to a business with auto pay off. The mode is only as new as the
  last `customer.subscription.updated` applied: the worker claims each subscription's events oldest first and a failing
  one holds later ones back, but one waiting for its parent (`WAITING`) doesn't, so while that event waits (retries up
  to 6 hours apart, quarantined after 7 days) a C1 or A2 made from a later Stripe event reads the earlier
  `collection_method`. B1 and A3 from our own scheduled sweep before Stripe's event is applied use the earlier mode too. H1 carries the owner's chosen value. An applied update that recorded no mode (before owner-pay's handler recorded `collection_method`) is not known: A2, A3, B1 and C1 then use neutral words (`autoPayUnknown`), never a card charge, and the file refuses to apply before that handler (CodeAnt on #687, 8 Dec 2026). The recorded mode counts only once the row's current Stripe subscription's `customer.subscription.updated` was applied: Checkout reuses a cancelled business's row and keeps the old subscription's `collection_method` in metadata, so until then the new one is "not reported yet", on (CodeAnt on #687, thread 4839467556). A trigger the file adds, `zella_billing_mode_new_subscription` (before update of `external_subscription_id`), takes the replaced subscription's `collection_method` off the row when the subscription id changes (when the statement leaves it at the value it had, written again unchanged included, since a BEFORE trigger can't tell the two apart; a different value written in the same statement is kept), so a recorded mode is always one recorded under the row's current subscription; a new subscription whose applied update recorded no mode is then not known (neutral words), never the old one's mode (CodeAnt nitpick on #687, 8 Dec 2026). Owner-pay's and extra-line money rules' readers of `collection_method` then read the new subscription as not reported yet (on), their own rule for Checkout. C1 checks for an unknown mode before its no-card line (CodeAnt design nitpick). The file and its rollback set `lock_timeout` 2s (the other call-path files' value) before their DDL on `subscriptions` (backend review, AI-12): the file uses CREATE OR REPLACE TRIGGER (SHARE ROW EXCLUSIVE, so the call gate's reads never wait behind it); the rollback's DROP TRIGGER takes ACCESS EXCLUSIVE, at most 2 s. The index on `billing_events` is built under a 5 s `statement_timeout`, since `lock_timeout` bounds only the wait for its lock (CodeAnt nitpick). The test's databases use #740's shared name claim, `tests/lib/name_claim.sh` (on main since 8 Dec 2026; the copy this PR carried before is deleted), which checks the lookup after a drop by its exit status and never expands the coprocess variables bare under `set -u`.
- **D-107, a plain apology instead of technical errors (owner, 5 Dec 2026):** when the AI receptionist can't be
  served or synced, the business's Receptionist page shows "Sorry, Zella Voice has a technical issue with your
  receptionist. We're working to fix it as soon as possible." and never the technical reason
  (`agent_config_versions.sync_error`, `assistant_deliveries.problems`), which can quote AI model settings (D-96). Only
  Zella Voice admins see the reason (AI and phone pages, through `owner-provision-business` with the server key). The
  database stops sending it to members (`UX-3`): `sql/zella_receptionist_problem_privacy.sql` (built, not applied)
  replaces the table wide SELECT on `agent_config_versions` with column grants that leave out `sync_error`, and
  `zella_assistant_delivery_status` (owners, admins and managers only; staff and viewers are refused) gives them the status flag and when the last problem happened, never the reason.
  A later migration that adds a column to `agent_config_versions` must grant it to `authenticated` itself when members
  should read it (the file refuses to run over a changed column list). The page shows the apology when the published version's
  sync failed, or when the last call couldn't be served and none has been served since (`zella_assistant_delivery_status`:
  the flag and when, never the reason). When that status loads it decides alone, so a failed version the separately
  read versions list still shows after its replacement went live brings no false apology; when it doesn't load, a failed
  published version in the list still shows the apology, and anything else shows "Couldn't check whether calls can use
  your receptionist. Try again." rather than nothing (8 Dec 2026, CodeAnt nitpicks). Only owners, admins and managers open the receptionist editor that shows it; staff and viewers don't see the editor or the apology. Recorded in `docs/ARCHITECTURE.md` (D-107,
  §23.1f). Known, not changed here: a call that can't be served (`not_ready`) tells the owners "The Zella Voice team has
  been told what to fix", but that path raises no platform alert; the team sees it on the admin pages only. The page
  compares the problem's and the last served call's times to the microsecond (the database's precision), so a call
  served within the same millisecond after the problem clears the apology. The rollback runs its archived definition
  only when it is production's version exactly, and refuses a missing function or archive row (8 Dec 2026, CodeAnt).
  The file also refuses any privilege on `agent_config_versions`, on the table or on any one column, for any role
  other than the table's owner and `service_role`, besides the expected SELECT for `authenticated` granted by the
  owner: one write grant, a grant to `anon`, PUBLIC or any other role, or `authenticated`'s SELECT from another grantor
  (which the owner's revoke would leave, `sync_error` with it) or with the grant option (which the revoke takes away
  and the rollback couldn't give back exactly) stops it. `service_role`'s grants are never checked or
  narrowed. After its grants it checks that `authenticated` reads every column but `sync_error` (8 Dec 2026, CodeAnt
  nitpicks; the guard first looked only at `authenticated`, `anon` and PUBLIC, and before that used
  `has_table_privilege`, which doesn't see column grants). The rollback requires each state's grants exactly, every
  grantee, privilege, grantor and grant option on the table and every column besides the owner's and `service_role`'s:
  with nothing archived and production's function it does nothing only when they are exactly the owner's table wide
  SELECT for `authenticated`, and with the archive only when they are exactly the file's column grants; anything else
  (a SELECT on `sync_error` alone, or the table wide SELECT with an UPDATE beside it, both used to pass) is
  `ROLLBACK_DRIFT`, nothing changed (8 Dec 2026, CodeAnt nitpick). The Receptionist page reads the status on its own,
  so the apology still shows when the versions list fails to load (it used to stop the page before the status could
  show), and a read whose latest refresh failed never decides: the page used to keep showing the last status it read
  after a refresh failed, so an old "all fine" could hide a problem that started since; now it shows "Couldn't check
  whether calls can use your receptionist. Try again." (or the apology, when a freshly read versions list shows the
  published version failed). When the status read failed and the versions list loaded, that notice has its own Try
  again ("Trying again…" while it reads the status again), since the page's error banner, which has one, shows only
  when the versions read fails (8 Dec 2026, CodeAnt nitpick). The wording is unchanged. The test checks every column from the catalog (members read
  all but `sync_error`, anon none) and fails the run when it can't drop a database it made. It claims its database and
  template names for the whole run through main's `tests/lib/name_claim.sh` (#740, since 8 Dec 2026; main's
  `build_live.sh` refuses any other build naming either, so no file lock is held), refuses a template passed in whose
  build fingerprint is stale rather than let it be rebuilt, and drops only what it made, by recorded OID under a held
  claim (`receptionist_problem_privacy_claim.sh`; 8 Dec 2026, CodeAnt: an inline copy could drop by name a database
  another builder made after the run stopped early).
- **D-135, erasure clears the lost reason (owner, 5 Dec 2026):** erasing a customer (`PRV-5`) also clears
  `customers.lost_reason`, the free text staff write when a lead is marked lost (`zella_set_lead_stage`). Built in
  `sql/zella_erase_customer_lost_reason.sql`, stacked on PR #680, not applied. The same file makes `zella_set_lead_stage`
  refuse an erased customer (`CUSTOMER_ERASED`, found by review), so marking it lost again can't write a new reason
  back. Other free text erasure still leaves (listed in that pull request) waits for the owner's answer.
- **5 to 6 Dec 2026, D-164 to D-234 (`docs/DECISIONS.md`, `docs/ARCHITECTURE.md` §23.1g for 5 Dec, §23.1h for 6 Dec):** the design rule is the current
  `docs/DESIGN_SYSTEM.md` and mock-ups use the app's real components and shell; the CRM is designed per industry,
  approved as 28 mock-ups, after the admin dashboard; callbacks can't link to another business's call (composite
  key plus a writer check, built in #710, not applied); tenant isolation in every request, automation, job and webhook, tested
  with two businesses' mixed records (audit PR coming); "Send again" and "Cancel" wording; a dedicated tenant
  isolation specialist reviews every change that touches tenant data and keeps the three-business suite complete; business export
  delivery is built now; main asks CodeAnt to review every changed head; Zella Voice admins set roles up to Manager
  only and the business owner is told of every role change they make (supersedes D-115 for admins); the R8 v2
  invitations mock-up is approved; exports need no Zella Voice approval (fresh two step code, owners told), a final
  export is made on cancelling, and the owner can open it in the CRM (no transcripts or recordings yet, one file per
  table); a STOP to the shared texting number stops every business; the G4 envelope moves one queue at a time; a
  failed call report is never dropped; Zella Voice admins can't move a business Admin down; a refused upgrade
  top-up bill leaves the business on its paid plan, alerted, until it is paid; only the business owner deactivates
  an Admin; a business's Security log names Zella Voice staff only as "Zella Voice admin"; a business export holds
  only its own data, from a closed list, with Zella Voice's internal records left out unless counsel says one must
  be included and a test for unclassified tables (F-18); the model-name check blocks new commits and only warns on
  older ones, which the owner squashes out when merging; while invitation emails are off, "Send again" extends
  nothing, changes nothing and says where they are turned on; no backlog feature for invitations saved before launch;
  CodeAnt's chat answer after the latest push counts as its final review; no refund is ever
  automatic (retention call first, a Zella Voice owner processes every refund); applied migrations that name an AI
  model stay as history, new files and live code name none; a staff reschedule of a used-up callback gives the AI
  2 more calls; the export file purge stays off until go-live (on the go-live switch list); a pull request is done
  only when CodeAnt's latest answer after the last push finds no issues (every P1 and P2 fixed or answered, no
  follow-up list); D-103's data change also turns AI calls off on open callbacks that used all their attempts
  (deploy still needs the owner's approval); a cancelled business's automatic export needs no code, the protected
  7-day link alone is enough; the D4 final notice email and text stay (day before Stripe's last retry, only with
  automatic payment on), only D5 is retired; the hand edit of the call intelligence workflow that removed a model
  name is a one-time exception to AUT-6 (it has no source file yet; a follow-up adds one); "Send again" re-dates,
  counts and audits an invitation only after the final emails-on check passes; unpaid pay-as-you-go usage alone
  never stops service, only not paying for the plan does; the paid renewal hour belongs to the new period (G-44, go-live
  blocker); an uncollectible bill comes back through Pay to resume, with Contact support as a link (D-220); the default function grants fix and the entry-point
  auth gaps join the small-PR queue; one Vapi assistant per business for outbound calls is held (G-45); while
  paused for payment, a standalone add-on pack can't be bought (add-ons inside the resume checkout can), the payment alert offers Contact support, no customer text or
  email goes out except opt-out and consent messages (social and review replies included), and the payment-stop
  switch stays off until every CRM page is swept; while paused a standalone pack purchase and auto reload are refused, cancelling invitations, disconnecting
  integrations and changing the fallback number stay allowed, and an earlier invitation can still be accepted (view
  only); the Auto pay off dialog drops the early-bill line until D-138 is built; a paused business resumes through a
  prepaid checkout on its billing page (all plans and add-ons, running total, resumes at once on the chosen plan,
  a downgrade included), not by paying an invoice (D-217, updates D-210 and D-216); with automatic payment off the
  early bill is that same checkout, offered from 7 days before renewal, with no separate plan bill (D-218); paying to
  resume cancels the earlier failed charge, and an uncollectible bill comes back through the same checkout (D-219,
  D-220); no sidebar, all navigation on top, the CRM too (D-221); two ways back from a pause: turning automatic
  payment back on (the card is charged for the current plan straight away, D-153 confirmed 6 Dec; whether this also
  cancels the earlier failed charge and Stripe's remaining retries, or otherwise prevents a second charge, is
  unresolved (G-28, D-153 open)) or the Pay to resume checkout (D-217);
  in Settings the category tabs stay in one row and a category's pages open in a dropdown
  under the selected tab (D-222; the DESIGN_SYSTEM MA6 line changes in #683); the C10 email gets no separate text,
  the payment stop's urgent alert covers it (D-223); the paused screens and the Settings dropdown are approved and the
  dropdown applies to both apps (D-224, D-225); "no sidebar" means no second sidebar inside pages, each app keeps its
  main menu (D-226); every visible change, words included, gets an owner-approved mock-up first (D-227); the fallback
  number is required to send the owner invitation, for any owner invitation on a live business, and to go live (D-228);
  export purge records may keep a null business_id after deletion, a written TEN-10 exception (D-229); a customer
  erasure never stops a business export in progress, the export ends unready and its files are purged (D-230). Idea
  only, not decided: a general "already running, continue or cancel?" pop-up (needs a mock-up first); staff work only
  on items assigned to them personally (D-231); late details for an erased customer are thrown away (D-232); the
  port-out PIN is never kept readable and the owner hands it to the new carrier, and number move consent counts only
  after the stop (D-233, D-234, both applied unless the owner objects). D-234 is built in place in
  `sql/zella_business_number_moves.sql` (merged, not applied; #273, 8 Dec 2026): consent recorded for the stop's own
  minute is now refused too, since the admin form records minutes and it may predate the stop; and after a stop a
  consent time ahead of now is refused (`CONSENT_IN_FUTURE`, backend review of #273, 8 Dec 2026), so an admin can't
  type "the next minute" right after a stop.
- **8 Dec 2026, D-259 and D-260 (`docs/DECISIONS.md`):** a merged-away customer is read only on the profile screen,
  with a note "This customer was merged into <kept customer name>" and an Open link to the kept customer; fields
  disabled or shown as text, Save hidden; staff make changes on the kept customer (D-259; not built; mock-up at 1440
  and 390 made 8 Dec 2026, waiting for the owner's approval, D-227). Why: `web/src/BusinessProfile.jsx` writes all four
  contact flags to the customer it shows (the merged-away row itself) on every save, and the database carries a
  merged-away customer's opt-outs to the kept customer (D-247, once #728 is applied), so saving it re-asserts them there and unticking one
  is refused. The card details rule tells the caller in the language of the call, in the owner's
  approved words, instead of a fixed English sentence (D-260); `sql/zella_no_card_details.sql` was changed in place
  because it is not applied anywhere (`DB-7`), new md5 `cec707461fa93e47403eb675bf923884`, built, not applied.
- **6 to 7 Dec 2026, D-235 to D-255 (`docs/DECISIONS.md`, `docs/ARCHITECTURE.md` §23.1h, with #727's stop line rows in §23.1i, `docs/PRODUCT.md` §20):**
  customers sharing a phone each get their own callback, and an unknown caller's requests combine only on the same
  caller ID or a number staff typed in (D-235, D-236, D-239; #725), with a one-time backfill of old callbacks only on
  the owner's approval at deploy (D-238); a lead form matching a customer on file makes a new lead for review, nobody is
  contacted until staff confirm, its consent counts only then, staff call unless the owner is the only member, and a
  Zella Voice admin may resolve through support with no opt-in or call (D-237, D-240, D-241, D-243, D-244, D-246, not
  built; #726), with the owner's Version A staff words (D-248); a lead form is held (no details kept, no review,
  consent or callback) when its typed details are blocked on every channel it would use or anyone matching has
  do-not-contact, a partial opt-out keeps the review path, and with no current match the form skips only the blocked
  channels and a blocked callback (D-254; #726); a callback skipped because calls are blocked tells staff "This
  customer previously asked not to be called, so we have not called them." (D-255; #726); resolving an unknown
  reminder replans for the booking's current time (D-242; #677);
  every text carries the exact standard stop line, added at send time, and
  template saves are never refused for it (D-245, D-250; #727); a merge never undoes an opt-out (D-247; #728); merges made before #728 get the same carry through
  a one-time backfill, applied only with the owner's approval after a backup (D-261; #728); one vault
  secret key for phone-derived hashes (D-249); language follows the customer, with no language setting and no
  per-language templates (D-251; `AI-22` and `BIL-8` rewrites proposed for the owner's approval); only voices that
  speak both English and Spanish are to be offered, with no business to move and the six one-language Cartesia voices
  removed from the catalog in the D-253 follow-up (D-252); the pre-D-251 language setting (`sql/zella_admin_languages.sql`,
  the plan `languages` limit, the plan step's languages field, the M24 email) is to retire (D-253) in a follow-up
  pull request, screens only with an owner-approved mock-up (D-227). `sql/zella_admin_languages.sql` and
  `sql/zella_plan_languages.sql` are applied, so retiring them needs a new migration with a tested rollback and the
  owner's approval (`DB-5`, `DB-7`, `NN-4`); the other parts are not applied.
- **7 Dec 2026 production deploys (D-256 to D-258; `docs/admin/DEPLOY_ORDER.md`, `docs/SCHEMA_STATUS.md`):** #678
  (`sql/zella_message_caller_match.sql`, with an exact-text fix after the apply tool decoded its `\u` escapes), then
  #725 (`sql/zella_callback_customer.sql`; backfill skipped, D-257), then #727's vault secret (card 727-0a, by the
  owner), `sql/zella_contact_key.sql` (727-0b) and `sql/zella_sms_stop_line.sql` (727-1; the index prebuild 727-0c
  skipped). Still pending before texting goes live: the read-only recount of templates the stop line pushes to a second
  segment (`docs/admin/DEPLOY_ORDER.md` #727 step 2, required; the 7 Dec count of 2 is not exact; an owner question).
  Live switches, contact window, texting sender, #235 and the emergency alert email now refuse until their
  rebuild pull requests land (D-258). Lesson: scan a file for `\u` escapes before applying it through the tool.
- **7 to 8 Dec 2026 merges (none applied on production):** #726 (form leads) and #284 (release rehearsal) merged
  7 Dec; the D-258 rebuilds merged 8 Dec: #732 texting sender, #737 callback call tenant fix (F-01, `TEN-5`), #733
  tool policy, #734 emergency alert email, #730 live switches, #736 texting range guard, #735 payment stop writes.
  The owner confirmed on 8 Dec 2026 that D-258 also covers #736 and #737 (found after the decision). #733 and #734
  can't be deployed until the AI evaluation set exists (`AI-15`, `AI-16`). #731 contact window merged on 8 Dec
  (below). Still open: #728 merge keeps opt-out (deploys only after #730 and #731: its tie file refuses on
  production's version until then), #288 test safety, #729 this deploy record. Waiting on the owner: the
  card-details receptionist wording (`sql/zella_no_card_details.sql`, a fixed English quote that conflicts with
  speaking the caller's language; D-227 approval needed) and whether a merged customer's profile screen should be
  read only (`web/src/BusinessProfile.jsx` saves all four contact flags, which re-asserts opt-outs on the kept
  customer). Found on main: `tests/payment_stop_writes/after_stop_line.sh` fails 2 checks since #730 merged (its
  rollback order check); a small fix pull request is needed. Lessons: a test must never default to a shared
  database name (a shared test database was clobbered on 7 Dec); a rebuild's archive check must verify the archived
  text against its checksum and the exact pair.
- **8 Dec 2026, more merges:** the owner merged #738 (test: #727's rollback runs where #727 is on top, `ff4377cb`:
  `tests/payment_stop_writes/after_stop_line.sh` gives 25 passed, 0 failed on main again), #721 (docs: architecture
  diagrams for every section that needs one, `14eb1e14`) and #674 (web: the industry page's info box uses the shared
  info banner rule), none with a migration, and #722 (Send again counts the invitation limits in Invite's order, so
  the two can't deadlock), which adds `sql/zella_resend_lock_order.sql`: built, not applied, deployed right after
  `zella_invite_email_gate` (`docs/admin/deploy-order.txt`), only with the owner's approval (`NN-4`). The owner closed
  #724 (CodeAnt's automatic code changes, "CodeAnt AI: Made Changes to the file") without merging it. At 10:26 the
  owner merged #261 (Offer code previews and claims share one attempt limit, replacing #219; main `b1726f64`), which
  adds `sql/zella_offer_code_attempts.sql`: built, not applied, only with the owner's approval (`NN-4`). The owner
  closed #739 without merging it (D-260's wording and its test improvements are in #288, D-259's entry in #729). At
  10:40:59 the owner merged #731 (the contact window rebuild, D-258; main `70fab6a0`): `sql/zella_contact_window.sql`
  applies on top of #727 and #725, built, not applied, only with the owner's approval (`NN-4`), in the messaging
  safety order after `sql/zella_live_switches.sql`. The owner also merged #290 (Architecture: every background path
  verifies its business; main `65fc773f`), docs only, no migration. Later the owner merged #273 (`a58b37e4`:
  `sql/zella_business_number_moves.sql`, merged and not applied, changed in place, `zella_number_move_prepare` now
  `4d7f021f`; deploying it needs the owner's approval), #605 (`e2c7d908`: n8n calendar sync verification, no migration;
  the workflow stays inactive until one real Outlook check on staging) and #272 (`340fc66c`: email link tests and docs,
  no migration; six location emails documented as broken until the Locations page exists, none sent today). At 13:16
  UTC the owner merged #263 (registered phone routing identifiers never change in place; main `ed98e82d`), with #266
  folded into its branch: `sql/zella_phone_routing_identity.sql` and `sql/zella_released_number_moves.sql`, built,
  merged and not applied, in `docs/admin/deploy-order.txt` (the guard first); deploying them needs the owner's approval
  (`NN-4`). At 13:30 UTC the owner merged #282 (the plan for choosing the AI model per business,
  `docs/admin/BUSINESS_MODEL_CHOICE_PLAN.md`; main `8fdb43cc`), a plan document only, no migration.
- **One rule stops a Stripe-billed plan (D-63, D-123, D-137; G-02, G-24; built, not applied):**
  `sql/zella_check_renewals_stripe.sql` takes Stripe subscriptions out of the old daily `zella_check_renewals`; from then
  on their status changes only through Stripe's events, and service stops only through `zella_payment_stop`. Except:
  a Stripe subscription the old job already moved to `renewal_due` stays so until Stripe's next event for it (the paid renewal sets it `active`), so B1 can be skipped once for it; this file doesn't rewrite those rows (`DB-5`); the
  deploy step counts them first (`docs/admin/DEPLOY_ORDER.md`).
- **Code review moves to CodeAnt AI (owner, 5 Dec 2026, D-122):** the owner deleted the CodeRabbit organization and
  bought CodeAnt AI as the pull request reviewer. The rules from `.coderabbit.yaml` (path instructions, the
  `BACKEND_SCHEMA.md` rule, the test-database exception for live flags from #237, the legal-hold guarantees D-111 and
  D-118) are carried over to `.codeant/review.json`. `.coderabbit.yaml` is kept, unused, until the owner asks to remove
  it. Vendor assessment (`VEN-6`, `PRV-8`, `PRV-10`): `docs/admin/CODEANT_ASSESSMENT.md`; sub-processor list:
  `docs/ARCHITECTURE.md` §39. The entries below that name CodeRabbit describe how reviews worked before 5 Dec 2026.

- **New direction (owner, 4 Dec 2026; `docs/ARCHITECTURE.md` §23.1f):** ready plans Core, Nova and Apex from the
  price list plus Custom plans for bigger businesses by approval, every plan with the CRM; the owner changes plan or
  add-ons in the CRM (upgrades at once, prorated; downgrades next period); self sign-up alongside team-created
  businesses (replaces D-06); a downloadable Zella Voice app on the App Store and Google Play, designed with the UXKIN
  plugin from the owner's Stitch file, published in the United States only (REQ-MOB-16), with the platform admin
  controlling app and self sign-up businesses (REQ-MOB-15). The same day: every discount needs approval and only an approver gives a
  trial (who approves: D-79 below) (any plan; 5 days, 20 minutes, 5 texts, 5 emails; card on the setup link;
  charged when it ends unless cancelled); refunds within 24 hours (the setup fee and unused packs too if no work has
  started; usage never); rollover for minutes only (P7); Spanish included; "Plus applicable sales tax"; profit only for
  the two owners; the Custom minimum is 10 users and (4 or more locations or 3,000 or more minutes) on the
  business's real size, with a written "Why Custom"; upgrades include the setup fee difference and admins can change
  plans too; add-ons v3 (§17.3); only add-on(s), one-time, 6-digit, 5-day and sign-in keep a hyphen (`BRD-6`). Open:
  D-58 (look), D-59 (how the app is built), D-60 (sign-in methods), D-61 (store accounts), D-62 (sign-up details),
  D-63 (failed-payment pause, 5 or 10 days) and D-47 (12-month price hold).
- **Add-ons (owner, 4 Dec 2026; `docs/ARCHITECTURE.md` §17.3, §23.1f):** only add-ons that work today are offered at
  launch; each other add-on has its own sellable switch, off by default, turned on by the owner once proven. Launch list:
  extra users, numbers, call lines, synced calendars, CRM contacts; automation packs (once dispatch is tested); advanced
  spam protection; daily owner summary; detailed reports. Hidden until switched on: Facebook and Instagram leads, call
  intelligence, custom brand voice, toll-free number, online store, auto knowledge refresh, website and Google leads if
  not proven, inbound email assistant. Core call recordings ($19) can be bought but bill only once recording is switched
  on after counsel approves consent; a purchase never switches recording on. On yearly plans add-ons bill monthly,
  separately, the same day, at the monthly price. On an upgrade an included add-on is credited at once for the unused
  part on the same prorated charge. Open: D-64 (downgrade and a lost paid add-on), D-65 (spend cap and fixed add-on
  fees), D-66 (who buys add-ons in the CRM), D-67 (skipping the add-ons step), D-68 (counsel items).
- **Add-ons, later the same day (owner, 4 Dec 2026; `docs/ARCHITECTURE.md` §17.3, §23.1f):** extra call lines, synced
  calendars and CRM contacts are not sold until their limits are really enforced. On Custom the add-ons step shows only
  extra numbers ($15) and extra locations ($20, once locations are sold); the rest is in the contract. A live business
  adds add-ons from its CRM, owner role only, pays first, and the add-on starts once payment is confirmed (nothing while
  payments are off); this answers D-66. Monthly add-ons over $100 on Core suggest Nova, over $200 on Nova suggest Apex.
  Core call recordings are sellable now, billed only once recording is on. Team decisions under the rules: setup's
  add-on first month is an estimate prorated from go live, Stripe's preview decides live charges (`NN-11`); one source
  of truth for extra numbers and locations, AA24's extra lines (`ARC-7`); billing history never deleted by a cascade,
  only the audited purge (`BIL-2`, `PRV-4`); Core's minute-pack cap enforced on every grant and purchase. Still open:
  D-64 (downgrade and a paid add-on), D-65 (spend cap and add-on fees), D-67 (skipping the step), D-68 (counsel), D-69
  (Nova single-automation cap), D-70 (industry-to-pack mapping), D-71 (add-on costs for the margin view). **Later the same day
  (rounds 1 and 2) the owner closed D-64, D-65, D-67, D-69, D-70 and D-71:** extra call lines, synced calendars and CRM
  contacts get their limits built now, then are sold; a downgrade that loses a paid add-on stops it at the change
  unless the owner ticks "Keep as a paid add-on"; the spend cap counts only extra usage, not fixed add-on fees; the
  add-ons step can be skipped ("Continue without add-ons"); Nova has no cap on single automations (Core keeps 2 packs
  or 4 singles); the same plans and prices for all 28 industries, the business's own industry pack comes with its plan
  and an extra industry pack is another industry's; the profit view includes add-on costs, for the owner and the
  partner only; a Zella Voice admin can add an add-on to a live business: a bill on its Billing page valid 48 hours, an
  email with the invoice and Pay now (only while email is live, `ARC-8`, `NN-3`), and the add-on switches on only after
  payment; unpaid, the bill expires and nothing switches on. **Open:** D-68 (counsel). D-72 was closed in round 6 (owner
  and partner only) and `claude/plan-step-ui` implements it (commit 8efb34cd).
- **Add-ons, round 3 (owner, 4 Dec 2026):** extra numbers picked in setup are added after go live, in Numbers; the first
  number comes with setup. Call recordings on a plan without them (Core): "Not included in your plan" with an Add
  button; the owner adds it, pays first, then it switches on with every call's recording and transcript (replaces "bill
  only once recording is on", above); recording stays off until the legal review (`PRV-4`, `AI-21`), so the add-on stays
  hidden until counsel and the owner approve recording. An add-on whose payment fails doesn't start; nothing is charged.
  Open: D-74 (an add-on renewal that fails), D-47 (price hold, being re-asked), D-73 (bills: how long one stays open,
  48 hours or 7 days; can the owner cancel an admin's bill; email, in app or both; amount as quoted if paid later),
  D-75 (contacts limit refuses only manual adds and imports, never calls; calendar allowance needs a v12 price list
  draft; the industry-to-pack seed list).
- **Round 4 (owner, 4 Dec 2026):** no 12-month price hold (for plans, reversed in round 6 below); a new add-on price applies from the next month after 30
  days' notice, existing businesses told 30 days before (notice email behind its live switch; closes D-47). A failed
  renewal of an add-on already on pauses only that add-on at once; calls and the plan keep working; it is back on when a
  payment succeeds (closes D-74). Fair use: over 3 times the plan minutes two months in a row, the owner reviews and talks
  to the business; nothing is cut off automatically (closes D-45). Margin: lowest 55%, target 60%; below 55% needs the
  owner's approval; screens aim for 60%.
- **Round 5 (owner, 4 Dec 2026):** document checks at sign-up are by hand by the Zella Voice team first; an ID service
  (such as Persona) later, only with the owner's approval as a new sub-processor (`PRV-8`, `VEN-6`). Self sign-up, when
  that phase opens, is for all 28 industries; dependency: `BIZ-8` keeps the regulated six closed until their legal
  review. Self sign-up never starts a trial on its own. App sign-in: email and password plus Sign in with Apple and
  Google (each a sub-processor); for self sign-up replaced by D-324 (Google, Apple or an emailed code, no password). Closes D-60 and D-62; D-58, D-59 and D-61 stay open.
- **Auto reload cap from the plan (owner, 5 Dec 2026, PL4, D-106):** the highest monthly auto reload limit is the
  plan's cap from the price list (Core $100, Nova $300, Apex $600, `default_spend_cap_cents`); only either Zella Voice
  owner raises it for one business (`zella_admin_set_auto_reload_cap_max`, two step sign in, a reason, audited).
  Custom, base, pro and no plan keep today's $100,000 until an owner sets one. Saved limits above the maximum are not
  rewritten (`DB-5`); the screen asks for a lower one; the proposal for them is in `docs/admin/DEPLOY_ORDER.md`. Built
  in `sql/zella_auto_reload_cap_max.sql` (branch `claude/auto-reload-cap-from-plan`), not applied.
  **Superseded for the cap by D-277 (9 Dec 2026), below.**
- **Plan limits v1 against price list v11 (owner, 9 Dec 2026, D-277):** the owner keeps v11 for Apex ($1,099, $10,990,
  1,750 minutes), rollover (minutes only, every plan, 40 / 120 / 350), Nova's single automations (D-69) and the Custom
  threshold, and changes two things, "3,6 update it no limit": (3) no limit on minute packs or pack minutes on Nova and
  Apex (Core keeps 2 packs, 500 minutes), built as the price list v12 (`sql/zella_pricing_v12.sql`, v11 with that change
  and, since 15 Dec 2026, D-313's two way AI texting add-on, published as current); (6) the business owner raises their own monthly spend cap with no maximum ("Owner
  raises, no maximum"), starting at the plan's default ($100 / $300 / $600), with the warning "Charges above your plan
  are billed up to this amount each month.", audited with who, old and new; a Zella Voice owner keeps the ability; the
  $100,000 and $1,000,000 platform maximums are gone (`sql/zella_spend_cap_owner.sql`; Settings, Billing and
  subscription, Spend cap). Both built, not applied; each needs its own approval (`docs/admin/DEPLOY_ORDER.md`, "Plan
  limits v12 and the owner's spend cap"). The auto reload cap maximum is the spend cap D-106 made, not a separate
  concept, so it is what changed. Not done: the pay as you go limit (REQ-BIL-32) still isn't checked against the cap.
  Pay as you go charging isn't built, so today only auto reload charges above the plan, and it stops at the cap; the
  cap check of REQ-BIL-32 must be built before pay as you go is switched on, or the warning stops being true (CodeAnt on #758),
  and the owner's pack purchase and the admin grant still have no monthly pack limit (only the setup add-on check does).
  Lesson: a test copy of production after a large deploy is built fastest as main's manifest plus the deploy's own file
  list in order (`BASE=` in the two new suites).
- **Round 6 (owner, 4 Dec 2026):** plan prices keep the 12-month hold, then 30 days' notice; add-on prices change after
  30 days' notice at any time, no hold (D-47; replaces round 4's "no hold" for plans). Costs and profit, everywhere,
  only for the two Zella Voice owners, never delegated approvers (closes D-72); implemented on
  `claude/plan-step-ui` (commit 8efb34cd, `zella_can_see_costs`), not merged or applied. The app is built with
  React Native, one shared codebase; the look (D-58) is decided with the owner before app work starts (closes D-59).
  Plan payment failure: the owner said "immediately", which conflicts with `BIL-6` (published grace: warnings, read
  only, suspension) and P1; still open (D-63), being clarified.
- **Calls at the same time from the plan (owner, 5 Dec 2026, PL3, D-105):** Core 2, Nova 5, Apex 10 from the price
  list; Custom set per business by either Zella Voice owner (`zella_admin_set_concurrent_calls`, two step sign in, a
  reason, audited; the business's audit row says only that a reason was given, TEN-9; the reason is in
  `concurrent_call_limit_reasons`, read only by Zella Voice owners), else the price list's 20. Businesses on other tiers (production's base and pro) keep today's rule
  (the platform's 10) until the price list v11 is applied. Extra call lines are not counted. Built in
  `sql/zella_calls_at_same_time.sql` (branch `claude/calls-at-same-time-from-plan`), not applied; no admin screen yet.
- **Final, 4 Dec 2026 (owner):** D-63 closed: when a business's plan payment fails, everything stops immediately, the AI
  answering calls included; service resumed when the current period's invoice was paid (replaced 5 to 6 Dec 2026 by the
  two ways back, D-153 and D-217); data is never deleted for non-payment inside
  the export window. The owner chose this knowing it changes `BIL-6` and affects P1; `BIL-6` is changed in PR #214, and
  the owner's merge of #214 is the written approval. What callers hear while stopped was decided 5 Dec 2026: the fallback number (D-76). Apple and
  Google are approved as sub-processors for sign-in (`PRV-8`, `docs/ARCHITECTURE.md` §39).
- **Failed payment stop, R12a (#169 rebuild, 5 Dec 2026; built, not applied):** `sql/zella_payment_stop.sql` adds the
  live switch `payment_stop_live` (off), the one check `zella_payment_stop(business)` (past_due, paused_nonpayment or the old grace_period
  is stopped at once, D-123; `enforced` only while the switch is on, D-125) and `payment_stop_events` (one row per
  business for its latest stop, a dry run while off, marked ended by the first check after it is paid). Every later part (R12b writes, R12c calls, R12d automations) asks this one check.
- **R12b (5 Dec 2026; built, not applied):** `sql/zella_payment_stop_writes.sql` guards 89 tables from one list
  (`payment_stop_tables`, 178 tables decided); a member's own write is refused with `PAYMENT_REQUIRED` only while
  stopped and switched on. D-132 (owner, 5 Dec 2026): marking notifications read, support, data requests, exports and
  cancel or delete requests stay allowed; invitations are refused; removing or deactivating a member stays allowed. A
  new table with `business_id` must be added to the list, or the file refuses to apply.
- **R12c (5 Dec 2026; built, not applied; its `assistant_deliveries` check change and its rollback's wait 2 seconds at
  most, `lock_timeout`, `AI-12`, CodeAnt on #679: every call writes that table, so an ALTER queued behind a call would
  hold up every call after it):** `sql/zella_payment_stop_calls.sql` changes `zella_call_gate` and
  `zella_assistant_for_call`: while `payment_stop_live` is on, a stopped business's calls are forwarded to its own
  fallback number (D-76), else closed with the urgent alert `payment_stop_no_number` (D-126); with it off, calls carry on
  unchanged and are only counted as a dry run. Applied before `sql/zella_money_dates.sql`, whose rebuild must
  accept R12c's gate (engineering order from the main session, not an owner decision). Since card 10 went to production
  on 8 Dec 2026 (`sql/zella_calls_at_same_time.sql`, `zella_assistant_for_call` c53f11fc, calls at the same time from the
  plan), the file accepts that version too and makes card 10's exact change in its own (86d2f66d), so the plan-based
  limit isn't undone; the rollback gives back the version it replaced, and it reads the `payment_stop_live` row FOR
  SHARE, so the switch can't be turned on by a direct update while the rollback runs (CodeAnt on #679). The usage
  outcomes read "Forwarded, plan inactive or minutes unavailable" and "Ended, plan inactive or minutes unavailable": the usage
  gate also sends an inactive subscription there, and the allowance can be unknown (the owner's wording, 8 Dec 2026;
  "minutes unavailable" since CodeAnt round 5, the coordinator's decision). The outcome check is added NOT VALID in that
  file and scanned by the next pending file, `sql/zella_payment_stop_calls_validate.sql`, one transaction of its own
  (SHARE UPDATE EXCLUSIVE, so a call is never held up; exact rollback back to NOT VALID). Lesson (the reviewer's P1 on
  #679, 8 Dec 2026): a step after a file's `commit;` breaks the one-transaction rule the release rehearsal enforces
  (`sql/rollback/validate.py --migration`); a step that must run outside the file's transaction is a pending file of
  its own, with its own deploy-order line and rollback.
- **Callbacks: at most 2 attempts (owner, 5 Dec 2026, PL2, D-103):** every business, now (`COM-4`). Missed-call and
  new-lead callbacks offer 1 or 2 tries (web, `owner-provision-business`, the database); a 3 from an industry default or
  an older app is saved as 2; `callbacks.max_attempts` defaults to 2 and is kept at 2 or less by a trigger (also when a
  closed callback is scheduled again; one whose 2 attempts are used up is then for staff to call, `auto_call` off, never
  a third AI call (not while its final attempt is in progress: a released attempt goes back to the AI), unless a staff member moves it to a new time: that starts a new sequence of up to 2 AI calls,
  attempts reset to 0, audited as `callback.new_sequence`, owner decision D-192 "AI tries again"; a reschedule by the
  AI or a worker never resets them), and a trigger keeps a call automation's saved tries at 2 or less whoever writes
  it. The file refuses while an open callback that already had 2 attempts waits for a third
  (`WAITING_FOR_A_THIRD_TRY`); a second run never raises a value a person lowered since. Saved
  automations, open callbacks and the industries' starting choices above 2 are set to 2 when the file is applied, an
  open callback already at its limit with the AI on gets `auto_call` off (not one whose final attempt is in progress;
  the owner's data-change approval covers this too, D-195),
  recorded for the rollback (the businesses' changes also audited).
  Built in `sql/zella_call_attempts_cap.sql` (branch `claude/callbacks-at-most-2-attempts`), not applied; read only
  counts in `docs/admin/DEPLOY_ORDER.md`.
- **After the CodeRabbit review of #214 (owner, 4 Dec 2026):** the new `BIZ-9` wording is accepted (no number bought
  before identity, plan and payment; nothing live or contacting customers before every go live check, including the test
  calls on that number); the owner's merge of #214 is the written approval. Screens show 10 standard automations per
  plan, as the price list; the add-ons list's "9 Essentials" is the subset naming. The onboarding pack expiry (packs
  bought with the first payment must last 90 days, P9) is fixed in its own small pull request, approved by the owner.
- **Erased customers' old notes and the schema doc (owner, 4 Dec 2026):** notes left on customers erased before #215
  (which clears `customer_requests.resolution_note` on erasure from then on) are cleaned up by a separate,
  owner-approved change: dry run first (counts per business, no contents), the owner approves, then it clears only the
  resolution notes of already-erased customers and writes an audit record; applied after #215's migration (`PRV-5`;
  built by a separate agent; recorded in `docs/SCHEMA_STATUS.md` once built). `docs/BACKEND_SCHEMA.md` shows only what
  is live: regenerated when a migration is applied to production, never for built but unapplied work; CLAUDE.md's
  "Keep them true" line is changed to say so in #214 (the owner merges). This settles CodeRabbit's recurring finding.
- **Check-ins: at most 1 per visit (owner, 5 Dec 2026, PL7, D-104):** the message policy's "after every visit" choice
  (`after_visit` = `all`) is removed and every business gets at most one after-visit check-in per visit, also when the
  visit's check-ins are further apart than its `check_in_hours`, or written at the same moment (a lock per
  customer, `DB-8`). An industry "after a visit" automation's check-in now carries its visit, so it counts too, also when a person approves it as a draft; a failed check-in can't be retried once its visit had another one.
  An approved draft that asks for a review (its text carries the business's review link) stays a review request, as
  outside draft mode, and never counts as the visit's check-in. This holds for a draft about something other than a
  visit too: approved while the business has review requests off, it is skipped ("Review requests are off for this
  business."), where before it went as a plain status update (backend review, 8 Dec 2026). Check-ins queued before the file with no visit, or beside
  another for their visit, stop it (`CHECKINS_QUEUED`) until they have gone or a person ended them (8 Dec 2026,
  CodeAnt). Saved values are not rewritten (`DB-5`); they have no
  effect. Built in `sql/zella_checkins_one_per_visit.sql` (branch `claude/checkins-at-most-1-per-visit`), not applied;
  the read only count of businesses that saved "all" is in `docs/admin/DEPLOY_ORDER.md`.
  The file and its rollback wait at most 2 seconds for their lock on `followup_tasks`, as the other voice path files
  (AI-12; it was 5, and the rollback had none); the queued check-ins scan under the lock stops after 2 seconds; the
  retry trigger is made with `CREATE OR REPLACE TRIGGER`, so a re-run never takes an access exclusive lock (8 Dec
  2026, tenant and backend reviews). Its test checks each timeout to within 2 to 4 seconds, with the lock holder
  synchronized on `pg_locks` (it accepted up to 15 before, so a longer timeout passed), and refuses a stale template passed in
  `ZPG_TEMPLATE` instead of letting `tests/lib/build_live.sh` rebuild it; its database names use the shared inline
  claim, now `tests/lib/name_claim.sh` from main (`tests/checkins_one_per_visit/claim_test.sh`; 8 Dec 2026, CodeAnt
  nitpicks). Then (8 Dec 2026, CodeAnt on #285): a work order's or job's "service completed" check-in names the booking
  linked to it (`appointments.record_id`; before, it had no visit, so a later check-in for that booking went once the
  customer window ended); a draft made from a message with the review link carries its own mark
  (`message_drafts.review_request`), so a link changed or removed before approval no longer turns a review request
  into a plain update that skips the review-request setting; and Zella Voice's admin retry check refuses a failed
  check-in whose visit had another one since ("They already had a check in after their visit."), through the same
  helpers as the trigger. The rollback drops the column only when the file created it (recorded in the archive, as
  #727 does for its key); the drafts' marks are lost on rollback.
- **Rollbacks, legal hold, booking codes, Google profiles (owner, 4 Dec 2026):** rollbacks stay exact (`NN-10`, `DB-4`
  unchanged); #217, #216, #206 and #208 closed by the owner. A legal hold always wins over provider recording deletion: a
  hold stops queued deletions at once and a deletion already in progress at the provider raises a team alert for a
  person; #220 is rebuilt as a new migration, no edits to applied ones. Booking codes in sent text and email history: the
  stored record stays as sent and the code is masked when shown (••••); no rewriting of history (#222). Google review
  profiles: the business owner proves ownership by signing in to Google; only a verified profile is linked and used
  for replies (#212); the Business Profile API scope is approved (read the connected business's profile and reviews,
  post owner-approved replies, only for businesses that connect; `PRV-8`, `VEN-6`). Emergency reporting can never be
  turned off by a business, always on for all (#228, `AI-4`, REQ-VOX-04a). #210 calendar fix: rework approved, the
  calendar link fields protected by a database check compatible with the Locations work; the live calendar workflow
  change is reviewed separately.
- **Google profile sign-in (owner, 4 Dec 2026, D-87 and D-90):** plan approved (`docs/archive/plans/2026-12-04-google-profile-sign-in.md`,
  #265). Only the business's owner connects Google; one profile per business until Locations; approved replies wait
  while disconnected, post only to the same profile, and are marked "not posted" after **7 days**
  (`google_reply_wait_days`, the owner's number, not a recommendation); the broader "manage your Business Profile"
  permission is accepted, code limited to reading and approved replies (§39); the Google user must be an owner or
  manager of a Google-verified profile. Built in four draft PRs, one at a time: database first
  (`sql/zella_google_profile_sign_in.sql`). The 7 days run from the later of the disconnect and the reply's approval
  (CodeAnt on #267, 8 Dec 2026): a reply approved during a long disconnect waits its own 7 days, never failed at the
  next daily run; replies approved before the disconnect keep the owner's 7 days from the disconnect exactly. Flag to
  the owner if the literal "7 days after the disconnect" was meant for every reply.
- **Lesson (CodeAnt on #267, 8 Dec 2026):** a rollback that checks a live switch or "nobody used it" must lock what it
  read to commit (the switch's row `for update`, the table in share row exclusive mode) before deciding; a lock some
  other step happens to take (here `alter table oauth_states`) is not a fence. A notification swallowed after its audit
  row is written is lost: record whether it went (`owner_told`), and let a re-run retry only the ones that did not.
- **Google reviews picked up when they arrive (owner decision relayed 8 Dec 2026):** event based, through Google's
  Business Profile notifications (NEW_REVIEW, UPDATED_REVIEW pushed to Zella Voice). **Decided, not built**: it needs
  Google Cloud set up and is its own build, not #270. Until then, and as the safety net afterwards, the hourly poll
  (`zella_review_ingest_for` sets the next fetch an hour on; built on open PRs #267 and #270, off) picks them up;
  `zella_review_fetch_now` (server only) is ready for the push handler, which must find the business from the verified
  link's unique `(provider, location_id)`, never from anything in the notification's payload (tenant review of #270). The
  owner's D-268 (event-based pickup through Pub/Sub) is that decision: decided, not built in #270; the hourly poll stays.
  **D-267 (owner, 8 Dec 2026): the first import takes the newest 200 reviews (the 200 most recently updated)** and
  stops there (4 pages of 50, no carry-on while nothing was read before; built and tested in #267 and #270). A regular fetch that fills its 4 pages before it
  meets what was read carries on at once from where it stopped; a review Google lists late with an older update time can
  still be missed (accepted), and with Google's offset-style page tokens a review deleted in the part already read during
  a sweep can shift one unread review past the token (read when next updated). A page token Google refuses twice before a
  sweep completes counts as a failed fetch, and only a completed sweep resets the failure count, so a refused resume
  under a backlog that never completes still reaches the 5-failure stop and the owners are told. Before posting, the review is read again on Google and one with a reply is
  not posted; a reply the owner makes in the few seconds before our post can still be posted over (Google has no
  conditional post).
- **Migration order (owner, 4 Dec 2026):** billing migrations stack as sign-up payment (`zella_stripe_owner_pay`)
  first, then the rollover cap, the 90-day packs and the onboarding 90-day packs (#230); PR #233 implements it. Billing
  email chain: the email fixes first, then the sign-up payment file on top; `zella_money_dates` goes last and waits for
  the messaging-safety work. The two messaging-safety migrations (`zella_contact_window` and `zella_live_switches`) are
  combined so both rules apply, in a separate careful PR (in progress). Every apply still needs the owner's approval.
- **Team-created businesses, the invite link, app and web (owner, 4 Dec 2026):** businesses that want a Custom plan, and
  anyone who can't sign up themselves, are created by the Zella Voice team in the admin panel, which sends an invite
  link. On a phone the link first asks them to download the Zella Voice app (or opens it when installed); on a computer
  it finishes setup on the web, same steps, and offers the app too. Steps: set password, verify documents, review the
  plan, pay (while payments are live), then the dashboard. The app is for every business. Which plans get the web CRM
  is no longer open: D-77 (4 Dec 2026) gave it to Apex and Custom only, and D-278 (10 Dec 2026) adds Nova, so only
  Core is app only. REQ-LC-03, REQ-MOB-01a.
- **Nova gets the web CRM (owner, 10 Dec 2026, reconfirmed 15 Dec 2026, D-278):** Nova, Apex and Custom get the web CRM and the app; only Core is
  app only. This replaces the D-77 rule below for Nova. The gate is built, not applied (D-307, option 3): the server decides it and the web
  client refuses Core; the server does not yet enforce it on other clients, so production is unchanged.
- **Web CRM by plan (owner, 4 Dec 2026; closes D-77; history, replaced by the entry above):** as first decided, the web
  CRM dashboard was only for Apex and Custom, with Core and Nova app only. Since D-278 (10 Dec 2026) Nova has the web CRM
  too, and the server block is not built yet: it comes with the app (D-307 option 2, D-316). Once
  `sql/zella_web_crm_gate.sql` is applied (built, not applied) the server decides and the web client refuses Core
  (`UX-3`, `NN-6`); until then `zella_web_crm` doesn't exist, the web client opens the CRM as before, and a Core business
  is not refused. On a computer the invite link finishes setup on the web, then Nova, Apex
  and Custom land on the web dashboard and Core is pointed to the app. On a downgrade to Core the web CRM closes at the
  next page load once the Core version takes effect (D-78, decided by D-315 point 4); what the business is told before
  then is still open; data stays.
- **D-79, who approves (owner, 4 Dec 2026):** Custom prices, plan-fee discounts and turning on a trial are approved
  by an approver: either of the two Zella Voice owners or an admin an owner chose (`approvals.decide`; trials also need
  `billing.manage`), never for their own request. Both owners are approvers (D-80); the built code recognises the partner
  only once `zella_platform_approvers` is applied, a gap to close. Costs, margins and profit warnings stay visible only to the two owners (D-72); approving never
  grants cost visibility. Replaces "only the two owners" for these three; matches #227 (`zella_can_approve`,
  `zella_can_see_costs`). Rulebook header updated. With it: if a Custom request falls below the current minimum price by the time it is
  approved and has no written reason, the approver may type the reason while approving; it is saved with the approver's
  name and time and audited; without a reason the approval is refused (`CUSTOM_REASON_REQUIRED`).
- **D-80, two owners (owner, 4 Dec 2026):** Zella Voice has two owners, the owner and the partner, and both are owners.
  The docs say "an owner (either of the two owners)" for what either may do, and "the two owners" for D-72 (who sees
  costs) and D-79 (approvers include both owners). Gaps in the built code, where the partner still has fewer rights than
  the owner, are listed in the audit of that day (to be closed by code changes, not here). **Equal rights (owner, same day):** the partner gets exactly the same platform rights as the owner everywhere. Two-person rules still need both owners (never the same owner twice), nobody approves their own request, sensitive actions keep their second confirmation and audit (`SEC-18`), and the "keep at least one owner" protection counts both. Being built in a separate pull request (`claude/partner-equal-owner`); not live yet. Removing or demoting either owner needs both owners: one asks, the other confirms, and the requester can never confirm; the system always keeps at least one owner. Nobody approves their own retention purge run (owner, same day). A data deletion (purge) run needs one approval from the other owner: one owner asks, the other approves, never the asker; a non-owner admin's request still needs an owner's approval (owner, same day).
- **D-81, emergencies with passing calls off (owner, 4 Dec 2026):** when a business has switched off "pass calls to a
  person", an emergency does not override it and no call is transferred. The AI tells the caller to call emergency services, records the emergency (`report_emergency`), and alerts the business at once with an **email from Zella Voice** and the **pop-up in the app and the CRM, never a text** (owner, 4 Dec 2026, changed later the same day). Only emergencies change: other urgent alerts keep today's behaviour, including texts from the Zella Voice platform number to staff who turned text alerts on. Built: the pop-up (`staff_notifications`, read every 20 seconds); built, not applied: the emergency alert email (`sql/zella_emergency_alert_email.sql`, #248, sent only while email is live, `ARC-8`); push to the phone is not built (D-40 open) (REQ-VOX-04b). The emergency alert email (owner, 4 Dec 2026) always goes to the business's owners and admins and cannot be turned off (other optional emails keep their settings). It says "Emergency reported on a call at <time, business time zone>" with a link to the call and no caller details. A basic form already exists (template N1 through `platform_emails`); the improved version is built, not applied (`sql/zella_emergency_alert_email.sql`, #248).
- **Assigning a number is a database rule (#169 rebuild R4, built, not applied):** `zella_admin_number_assign` checks
  the admin, adds or edits within the business and audits in one transaction. A number changes business only as an
  approved number move after its hold, finished by `zella_number_move_complete` (trigger `zella_number_move_guard`):
  the guard asks for the move's row locked by the same transaction and the number moved paused, so a direct update is
  refused, by the server key and by the database owner too, also after the hold (CodeAnt on #607, 8 Dec 2026: before,
  a direct owner update after the hold moved the number without completing, pausing or auditing the move). Not
  covered: the database owner locking the move's row first, or switching the trigger off (direct database access can
  bypass any trigger). The file also needs `sql/zella_number_orders.sql`'s `zella_number_assign_guard` enabled and as
  applied, which refuses a number with an open release order (`NUMBER_RELEASE_OPEN`). A per-business lock stops two adds passing the
  plan limit together (`sql/zella_admin_number_assign.sql`). A release request takes the number's lock too (a trigger on
  `number_orders`), so one made while an assign of that number is open waits and is refused (`RELEASE_IN_USE`; CodeAnt
  Major on #607): every check that two writers of one number make must sit under the same lock. The edge sends the reason whole (it used to cut it to
  300 characters, so an admin got success while the audit log kept words they never wrote); the database refuses a
  longer one, and the admin reads "The reason is longer than 300 characters. Shorten it and try again. Nothing was
  changed." The voice provider's number ID and the label are not cut either (a cut ID is a wrong ID): the database
  refuses an ID over 100 characters (`PHONE_ID_TOO_LONG`, "The voice provider's number ID is longer than 100
  characters. Check it and try again. Nothing was changed.") and a label over 60 (`LABEL_TOO_LONG`, "The label is longer
  than 60 characters. Shorten it and try again. Nothing was changed."), where it used to cut the label with `left(...,
  60)`; a number is checked whole, never cut to 20 characters first. An edit that leaves the label out keeps the saved label, as
  it keeps the voice ID. The file's triggers and the rollback's drops wait at most 2 seconds for `business_phone_numbers`
  (`lock_timeout`, AI-12: every inbound call reads it), and a re-run uses `CREATE OR REPLACE TRIGGER`, so it never waits
  behind a reader (backend review of #607). The assign locks the business's row FOR SHARE before checking it: a
  cancellation updates `cancelled_at` (a FOR NO KEY UPDATE row lock, which FOR KEY SHARE wouldn't wait for), so one in
  flight is waited for and then refused as `BUSINESS_CLOSED`. Lock order: business row, number lock, number row,
  capacity lock (CodeAnt on #607). The capacity lock only makes two changes to one business wait for each other; the plan
  limit itself is `zella_phone_capacity_trg`'s, so the file's version guard now requires that trigger enabled and one of
  its known versions (production's, `sql/zella_plan_limits_closed.sql`'s on main, or #288's rebuild, which
  deploy-order.txt applies first), `VERSION_MISMATCH` otherwise. The assign also refuses a reason under 3 characters
  (`REASON_REQUIRED`, "Give a reason (kept in the audit log). Nothing was changed.") and keeps the request's IP address
  and user agent in its audit row (`p_ip`, `p_user_agent`; an address that isn't one is left out); the edge refuses an
  `id` that isn't text with a 400 (8 Dec 2026, CodeAnt on #607). The lock test waits on the exact per-business lock, not any advisory lock: the number's own lock
  (`zella_number_assign_guard`) comes first, so the old wait could let the second add start too soon (8 Dec 2026,
  CodeAnt nitpicks). The numbers page is AI and phone's Numbers view; Voice & numbers is gone (AP1).
- **D-276, a dedicated receptionist for every business (owner, 9 Dec 2026, "Own saved assistant"; design only, nothing
  built):** each business gets its own permanent Vapi assistant, created when it is ready to go live, used for its
  incoming and outgoing calls on its own number, updated automatically on publish, removed when the business is closed;
  and each business keeps its own knowledge base. Supersedes D-205 (G-45). The design is
  `docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md`: keep `assistant-request` and answer with the
  business's saved assistant id while it matches current settings (else today's per-call build), a database-owned sync
  queue and a new server-only `assistant-sync` worker, deletions through `provider_deletions`, drift found and repaired,
  knowledge read live through `search_knowledge`, all behind a new switch `dedicated_receptionist_live` (off). The owner
  accepted all twelve recommendations on 9 Dec 2026 ("Accept all recommended"). Also added the same day: the
  knowledge base is capped per plan (`knowledge_words`, not enforced anywhere today; spec §5.6). The owner then
  answered "Accept all (Recommended)" on the knowledge cap (C-1: Custom with no contract value gets 50,000 plus an admin
  alert; C-2: title, question and answer count; C-3: Settings services, hours and prices don't) and on the new `AI-10` and
  REQ-VOX-ISO-02 wording, now in the rulebook and ARCHITECTURE §6.7 (both say it isn't built yet). What is live is unchanged: calls still get the
  per-call build, and outgoing calls still use the shared assistant and number while `calls_live` is off.
- **D-272, a number move to a business closed after approval (owner, 9 Dec 2026, "Cancel move, alert admin"; built, not
  applied):** `zella_number_move_complete` checked only the business the number leaves, so a business canceled or
  suspended during the 24 hour hold still received the number, paused, where nothing answers it (CodeAnt nitpick on
  #607). Now it locks the receiving business's row (FOR SHARE) and, when that business is canceled or suspended,
  cancels the move, leaves the number where it was, audits both businesses (the losing business's row never says why,
  TEN-8) and raises a platform alert (`number_move_destination_closed`); `sql/zella_number_move_closed_destination.sql`,
  a new version-guarded file (`zella_number_moves.sql` is merged, so it isn't edited), with an exact rollback. Lesson:
  a database function that must leave a record when it refuses (a cancellation, an audit row, an alert) has to answer,
  not raise: an error rolls the record back with everything else. So the answer is `{ status: 'cancelled' }` and the
  admin page reads it ("Not moved. The business getting the number is paused or canceled, so the move was canceled and
  the number stays where it is.", wording A, coordinator 9 Dec 2026); it used to say "Moved" for any answer.
- **D-82, phone design with UXKIN (owner, 4 Dec 2026):** "Everything related to phone design should be handled by
  uxkin plugin." Every phone (small screen, 360 px) design decision starts from real app references in the UXKIN tools
  (`find_ui_references`, `get_journey`), and the pull request names the references used. References are studied as
  patterns only, never copied: no other product's branding, icons or copy. Adds to `UX-21` and `UX-24`; the design
  tokens and the rulebook still apply. Recorded in `docs/ARCHITECTURE.md` (D-82, §23.1f, REQ-MOB-18) and
  `docs/DESIGN_SYSTEM.md` (Phone navigation). A matching rulebook line is the owner's call.
- **D-83, emergencies outside transfer hours (owner, 4 Dec 2026):** when a business has passing calls to a person
  switched on but it is outside its transfer hours (closed) and a caller reports an emergency, the AI still tries to
  pass the call to the business's on-call person. If nobody answers, the business is alerted by the emergency alert
  email (a business can't turn it off; while `email_live` is off it is only a dry run, so the pop-up and the callback are the alert), the pop-up in the app and the CRM, and one callback. When passing calls is off, an emergency is
  never transferred (D-81, unchanged). This is how the receptionist handles emergencies under `AI-4` and `AI-20`.
  Recorded in `docs/ARCHITECTURE.md` (D-83, §23.1f) and `docs/PRODUCT.md` (Reports emergencies).
- **D-84, business data exports (owner, 4 Dec 2026):** a business exporting its own data gets everything, including
  in sensitive industries: call summaries and call notes always, and transcripts and call recordings only if its plan
  includes transcripts and call recording (left out when it does not). Zella Voice staff can never open or see that
  content. Every export is recorded in the audit log (`PRV-3`). Replaces the earlier rule that sensitive industries'
  exports leave out transcripts and summaries. The export worker is not changed yet: it still leaves out sensitive
  industries' transcripts and call summaries, and recording links (`sql/zella_business_export.sql`). Recorded in `docs/ARCHITECTURE.md`
  (D-84, §23.1f) and `docs/PRODUCT.md` (Settings, Data lifecycle).
- **D-85, plan costs in admin (owner, 4 Dec 2026):** plan-save records that hold prices and Zella Voice costs are
  visible on the Zella Voice admin side only to the two Zella Voice owners. Extends D-72. Recorded in
  `docs/ARCHITECTURE.md` (D-85, §23.1f).
- **D-86, billing history in a business (owner, 4 Dec 2026):** every billing audit record (refunds, disputes, plan
  changes) is hidden from a business's staff and viewers. Owners, admins and managers see them (`TEN-9`). Recorded in
  `docs/ARCHITECTURE.md` (D-86, §23.1f, §27 permission matrix).
- **D-87, Google review profiles (owner, 4 Dec 2026):** the Google sign-in that lets an owner prove they own their
  Google Business Profile is to be built now, as its own pull request, with a plan first for the owner's approval.
  Reviews stay off (`reviews_live`) until it is done. Recorded in `docs/ARCHITECTURE.md` (D-87, §23.1f).
- **D-88, business export delivery (owner, 4 Dec 2026):** a Zella Voice owner may approve that a business export
  runs, but sees only who asked and when, and can never open or download the file. Only the business's own owner who
  asked gets it, sent to their email as a secure, expiring download link. When it has been mailed, they see a pop-up in
  the app: "Your export has been mailed." Every step is audited. Only the business owner can ask for a data export;
  admins and other roles can't (owner, same day). Replaces today's flow, where the approving Zella Voice owner can
  download the file. Not built yet. The
  approval step was removed later (D-175, 5 Dec 2026): an owner's own export runs at once after the business owner confirms with a fresh two step code, and the Zella Voice owners are told; a cancelled business's final export needs no code (D-176, D-196). Recorded in `docs/ARCHITECTURE.md` (D-88, §23.1f) and
  `docs/PRODUCT.md` (Settings, Data lifecycle).
- **D-89, reusing a released phone number (owner, 4 Dec 2026):** a phone number that was released can be given to a
  different business only with a Zella Voice owner's approval, through the approved number move (an owner's approval
  plus the 24 hour hold). Giving it back to the same business needs no approval. Recorded in `docs/ARCHITECTURE.md`
  (D-89, §23.1f). Built in `sql/zella_released_number_moves.sql` (built, not applied): assign it back to the business
  it left, then move it. It covers numbers released after it is applied; a number released before then has no record
  of its business, so the database can't enforce this for it (see DEPLOY_ORDER, Released numbers). Its voice provider
  phone ID is recorded and refused for other businesses the same way (calls are routed by it alone; tenant review, 8
  Dec 2026). A number removed together with its whole business is not recorded and is free at once (by design; the
  owner is asked whether to change it).
  On 8 Dec 2026 #266 was folded into #263 (`claude/phone-routing-identity`): #263's update-only guard left the
  delete-and-insert path open (CodeAnt Critical), which #266's release record and insert guard close, so both ship as
  one pull request. A released voice line ID now has its own refusal, `PHONE_ID_RELEASED_ELSEWHERE`.
- **D-90, Google profile sign-in details (owner, 4 Dec 2026):** only the business owner connects Google. The person
  signing in must be an owner or manager of the Google Business Profile, and the profile must be verified by Google.
  One Google profile per business for now, one per location when Locations ships. On disconnect, approved but
  unposted replies wait and post only if the owner reconnects the same profile. The broader Google permission ("manage
  your Business Profile") is accepted, but the code only reads the profile and reviews and posts approved replies.
  Adds to D-87. Recorded in `docs/ARCHITECTURE.md` (D-90, §23.1f).
- **D-91, who assigns work (owner, 4 Dec 2026):** staff can never assign or claim any record or job, ordinary or
  private. Only managers, admins and owners assign work. Staff can still work on, update and close what is assigned to
  them personally, not their team's (owner, 6 Dec 2026, D-231) (`TEN-9`). Recorded in `docs/ARCHITECTURE.md` (D-91,
  D-231, §23.1f, §27 permission matrix).
- **D-92, export download link (owner, 4 Dec 2026):** the export email gives the business owner a one-click download
  link with no extra sign-in. The link opens a Zella Voice page with one "Download your export" button, so mail
  scanners can't download it. It is valid 24 hours (7 days until D-368, 23 Dec 2026), for one business and one export, and stored only as a hash. The
  stored copy of the email has the link removed, so Zella Voice staff can never use it. Each download is audited.
  Refines D-88. Recorded in `docs/ARCHITECTURE.md` (D-92, §23.1f).
- **D-93, email-promised business actions (owner, 4 Dec 2026):** the business owner and admins may use three
  email-promised actions: end a Zella Voice support access grant; stop a phone number move any time until Zella Voice
  completes it (trying again needs the business's new consent); ask Zella Voice to resubmit a failed texting
  registration (the team resubmits by hand). Impersonation is not built now. Recorded in `docs/ARCHITECTURE.md`
  (D-93, §23.1f, §27) by #273, the plan for these actions.
- **D-94, costs hidden from businesses (owner, 5 Dec 2026):** business owners never see Zella Voice's costs or
  profit. Plan-save records holding them are hidden from every member of the business, owners included. Owners see
  their own plan and price in Billing. Extends D-72 and D-85. Recorded in `docs/ARCHITECTURE.md` (D-94, §23.1f).
- **D-96, AI model name shown to admins only (owner, 5 Dec 2026):** the AI model name may be shown only to
  Zella Voice platform admins. Today that is AI and phone > Receptionists ("Platform receptionist") and Security and
  abuse ("AI second opinion"). It is never shown in the business CRM, the business app, or to callers or customers, including
  the AI's speech, emails, texts and exports. The value always comes from settings (`AI-19`). `REL-11` still keeps
  model names out of commits, code and docs. Recorded in `docs/ARCHITECTURE.md` (D-96, §23.1f, §18.5b, §20,
  REQ-MOB-13). This pull request changes no code. Known gaps from a read-only check the same day, not fixed here: the
  business export copies `call_insights` rows whole (`zella_export_rows`, `sql/zella_business_export.sql`), and their
  `model` column holds the call summary model value from settings, so an export carries it (still true on 6 Dec 2026: `zella_export_rows` drops only secret-like
  columns and, for calls, the recording link and sensitive-industry transcripts and summaries). The two n8n fallback
  model values (`n8n/src/knowledge-draft-plan.js`, `n8n/src/review-draft-plan.js`) were removed by #717, and the
  database fallbacks by `sql/zella_model_defaults.sql` (G-4).
- **#169 rebuild, D-112 to D-117 (owner, 5 Dec 2026; `docs/admin/PR169_REBUILD_PLAN.md`):** #169 is rebuilt on `main` as
  small pull requests and then closed by the owner. **D-112:** no read only stage; a failed plan payment stops every
  automation and the AI receptionist at once (D-63 stands); the business can still sign in, and the app and CRM show a
  clear alert and notification that its calls are not being handled and that it should pay, with a way to pay. While
  unpaid it can look at its data and pay, and can't add or change anything until it has paid (built as R12).
  **D-113:** `auth_invite_emails_live` is a normal live switch (two people on, one off), covers every invitation email
  (staff and owner), is added switched off; switching it on right after the apply is a separate owner approval.
  **D-114:** a release request expires on its own only while `number_orders_enabled` is off. **D-115:** admin role
  changes cover admin, manager, staff and viewer only; owner changes wait for ownership transfer (G4); superseded
  for the admin path by D-173 (up to Manager only), with D-181 and D-183 (never an existing Admin). **D-116:** the
  admin plan change is rebuilt too (R11), to the 4 Dec catalog-plan decision, coordinated with #227. **D-117:**
  overlapping closed periods are refused by one shared database rule; D-163 removed the admin page, so it applies in
  the business app only (D-157 sets the cases); closed days (R9) are built last.
- **Failed payment stop, D-123 to D-125 and D-76 (owner, 5 Dec 2026; R12):** a past_due plan subscription counts as
  stopped at once through one database check (call gate, automation claims, write guard) (D-123); callers are
  forwarded to the business's own number (D-76 decided); members' writes to every business data table are refused,
  while opt-outs and consent, paying and billing, sign-in, two-step setup and the person's own profile stay allowed
  (D-124); all of it behind the live switch `payment_stop_live`, off by default, recording a dry run only while off,
  turned on with the two-owner approval (D-125). **D-126:** a fallback (forwarding) number is mandatory when a
  business is created, so a stopped business always has one; no new caller-facing behavior for a missing number; if it
  is missing anyway, the call gate keeps ending the call politely and raises a platform alert (R12c). **D-131:** the
  database enforces the fallback number: a live business always has a valid one, replaced but never cleared, creation
  refuses a business without one; checked on write (no constraint that would fail on existing businesses), with a
  read-only query in DEPLOY_ORDER listing businesses missing one before the apply (own pull request after R12c).
  Refined by D-228 (6 Dec 2026): a draft owner invitation during setup is allowed without one; sending the owner
  invitation, any owner invitation on a live business, and going live are refused without a valid fallback number.
  **D-132:** while stopped, marking notifications read, support tickets, data requests, exports and cancel or delete
  requests stay allowed; invitations are refused; removing or deactivating a member stays allowed (R12b).
  Added to the plan on 8 Dec 2026 (CodeAnt on #296): the one check honors D-154's goodwill grace period once its grant
  is built (its own pull request; a grant in force is not stopped, an expired one still unpaid is stopped at once);
  `payment_stop_live` is not turned on while any live business lacks a verified fallback number (D-131's list empty in
  production, or the owner accepts named exceptions in writing); on screens that write, only the refused actions are
  disabled and every action R12b allows stays usable. Corrected on 8 Dec 2026 (CodeAnt nitpick on #296), checked
  against the SQL: production has no immediate stop. A failed charge sets `past_due` and calls are still answered; the
  sweep marks `paused_nonpayment` after 5 days by default, only while `payments_live` is on; the call gate stops a
  paused business's calls only while `usage_enforcement.calls` is on (plan item 10 and section 5).
- **D-127, returning a released number at the plan limit (owner, 5 Dec 2026):** a number assigned back to the business
  it left still counts against that business's plan number limit and is refused when the limit is full; an admin
  pauses another of its numbers or raises the plan first. No exemption is built.
- **Fallback number enforced (D-126, D-131, owner, 5 Dec 2026):** a fallback (forwarding) number is mandatory for a
  business, and the database enforces it at the steps that matter (`sql/zella_fallback_number_required.sql`, built, not
  applied): a draft business can be created and saved during setup without one, but no owner invitation is sent and
  the business can't go live without a valid one (D-228, owner, 6 Dec 2026, option A: the wizard's draft
  owner invitation during setup is allowed; Resend checks the number before anything is emailed); a live business's number can be replaced, never cleared;
  checked on write only, with a read only verify query in DEPLOY_ORDER listing live businesses missing one. Marking an
  owner invitation sent (or reopening it for Resend) also takes its fallback number's lock and reads it again, so that
  write never passes on a number another session is registering as a Zella Voice number, and an owner invitation moved
  to another business is checked there (8 Dec 2026, CodeAnt). That write commits before the email, which releases the
  lock, so Finish setup and Resend ask the database's rule (`zella_fallback_number`) once more right before handing the
  email to Auth, and give the claim back without emailing when it is no longer valid or can't be read (8 Dec 2026,
  CodeAnt on #681). When the database refuses Resend's reopen itself (sent to pending, refused once the number is
  gone), the row is still sent under Resend's lease, which the server's give-back (pending only) can't match: Resend
  checks that write's error, gives the lease back on the still-sent row (its old time, only while the lease is its
  own) and emails nothing, so the invitation isn't left "already being sent" for the 7 minute lease (CodeAnt on #681). A change in the moment between that check and the email can't be caught; the business still can't
  go live without a valid number. Settings moved onto a live business's default receptionist take the number's lock too (after
  the business's, then read the number again), so a registration of that number in progress is waited for and the move
  is refused; restoring a live business (lifting its suspension or cancellation) is going live again, so it needs a valid fallback number too, and a legacy live business without one is refused rather than resumed with nowhere to forward calls (9 Dec 2026, CodeAnt Majors on #681). Ruling (coordinator, 9 Dec 2026, reviewer P1): lifting an account deletion's freeze ("Keep my account", `zella_business_deletion_cancel`) passes through, because it restores the exact state from before the freeze and leaves the business no worse; the exemption is only that path (a transaction-local flag naming the request that very transaction cancelled), only the suspension the freeze set, never admin reactivation or a cancellation, and a flag set by hand lifts nothing (`zella_business_deletion_cancel` replaced, production's `f3e11179` -> `56643b66`, now `fc7ae936` (D-273 below); the rollback puts it back exactly). Admin reactivation refused this way answers 409 with the code and "This business needs a valid fallback number before it can be reactivated. Set one on its Phone tab, then reactivate." (reviewer P2; the guard's md5 was then `3fb5cc51`, now `b4b7d266`, D-273 below); earlier (9 Dec 2026, CodeAnt nitpick on #681: a business is not restored from suspended or cancelled while one of its active numbers is a live business's fallback, which was valid while the gate didn't see that number; the businesses trigger also fires on `suspended_at` and `cancelled_at`; backend review of #681: Resend gives a claim on a sent invitation back as sent through the server only `zella_owner_invitation_give_back`, which the guard lets through for that one row, since every other write to sent is checked; the trigger DDL waits at most 2 seconds for its locks, AI-12). The admin message for `FALLBACK_NUMBER_REQUIRED`
  no longer says "Nothing was saved.": the routing dialog adds its own line about whether the change was saved, and the
  two contradicted each other (8 Dec 2026, CodeAnt).
- **D-273, "Same number cant use" (owner, 9 Dec 2026):** a Zella Voice number of any business, whatever that business's
  state (suspended, canceled or frozen for an account deletion) or the number's (paused), can never be saved as a
  fallback number, on any receptionist of any business, in setup too. The guard and `zella_fallback_number` read
  `business_phone_numbers` directly, because the call gate's `zella_business_for_number` skips suspended and canceled
  businesses and paused numbers (that gap let a frozen business's number become another's fallback, and then "Keep my
  account" failed: reviewer on #681). Refused `FALLBACK_LOOPS`; admin words in `adminOps.jsx`, owner words in
  `BusinessShared.jsx`, and the Phone step of Create Business asks the numbers table before saving
  (`refuseZellaVoiceFallback`, 409). A paused number can no longer be registered with a live business's fallback number
  either. Defence in depth: `zella_business_deletion_cancel` never fails; over a clash saved before the ruling the
  request is cancelled, the business stays paused, `kept_paused` is returned and a `business_deletion_kept_paused`
  platform alert asks an admin to change the other business's fallback, then reactivate. Reviewer P3: the freeze is
  recognised by its own marker, `business_deletion_requests.froze_suspended_at` (trigger `zella_deletion_freeze_mark`,
  set once when `froze_business` turns on; filled at the apply for requests already frozen), never by the suspension's
  words, so an admin suspension carrying the freeze note's text is never lifted by a cancel. Pins: guard
  `b4b7d2661ee45d0aa7f9adc4793f3ea2`, `zella_fallback_number` `2a6a5a660dde0e3347a6be53efd3ce16`, deletion cancel
  `fc7ae93611f6542d32e6e16162c25062`, marker `29e76000605aace39df40a44e1a004e3`. Built, not applied (needs the owner's
  approval, `NN-4`). The owner's "Keep my account" dialog is unchanged; after the cancel, when `kept_paused` is true,
  Settings shows "Your account is kept, but it stays paused until a phone number conflict is fixed. The Zella Voice team
  has been alerted." (coordinator, 9 Dec 2026, option B; `web/src/settings/deletionCancel.js`).
- **D-128, phone messages from callers not recognized by caller ID (owner, 5 Dec 2026):** linked to an existing
  customer only with that customer's number and at least one more matching detail, checked by the database; the caller
  says them and the AI never reads details out or says which was wrong. Answers the same day: 1a recognized callers
  giving their own number are linked as before; 2a full first and last name, ignoring case, accents and spaces; 3a a
  booking's time counts only with its date; 4a only bookings not cancelled, upcoming or from the last 90 days; 5a no
  match: a new lead (source "phone message") flagged in duplicate review, with the number given kept in its notes, the
  review and the callback, never its phone field; 6a database matching first, name only, no tool change; the booking
  fields of take_message are a later step that needs the owner's approval and the AI evaluation set. A matching booking
  confirmation code is the key proof and counts as a detail once that field exists. Built: name only,
  `sql/zella_message_caller_match.sql` (applied 7 Dec 2026, card 725-1, with an exact-text fix; D-256).
- **Lead forms with a phone or email on file (owner, 6 Dec 2026):** a website or Meta lead form never changes that
  customer: a new lead under duplicate review, the typed details only in its notes and review (main's call, as #678),
  no automatic call, text or callback until staff link it or keep it separate (owner), and the form's consent kept as
  evidence until a member who is staff or above confirms it, then recorded under the business's authority with an
  audit record (owner, D-243): merged, it applies to that customer except where they opted out; kept separate, to the
  lead alone. After a confirmed merge, the AI's callback only when the owner is the only active member, through every
  contact rule; otherwise staff call (owner, D-244 amended). Held (owner, D-254, 7 Dec 2026): from the typed details,
  match or not, when anyone with them has do-not-contact or they are blocked on every channel the form would use (its
  consent channels, plus calls when it makes a callback): no typed details kept, no review, consent or callback, staff
  told to review. A partial opt-out keeps the review path, or, with nobody current on file, the form as before minus
  each blocked channel. A callback skipped because calls are blocked tells staff in the owner's words (D-255, 7 Dec
  2026): "This customer previously asked not to be called, so we have not called them.", its own sentence after the
  enquiry's summary, on both forms (`zella_form_not_called_note`). Built in `sql/zella_form_lead_match.sql` (built,
  not applied).
- **D-133, ending support access and reads in flight (owner, 5 Dec 2026; PR #274):** End it now applies to every support
  read that starts after it commits; a read already past its check when the end commits finishes its one page (at most
  50 rows). `zella_support_access_read` keeps reading the grant without a lock (no FOR SHARE), the same boundary the
  rulebook uses for sends (Part 12). Recorded in `sql/zella_support_access_admin_end.sql` and `docs/ARCHITECTURE.md`.
- **Calls, cancellation, first number, data (owner, 4 Dec 2026; `docs/ARCHITECTURE.md` §23.1f):** the longest AI call
  is 10 minutes, then a transfer or a message (replaces 20 minutes; REQ-BIL-24). Cancelling keeps service to the end of
  the paid period, no refund for the rest (REQ-BIL-44; the price list's "promptly" is replaced). A self signed-up
  business's first number ~~is bought at once after payment and the ID check, with no separate approval by an owner~~
  is reserved at sign-up and bought only when a Zella Voice owner approves the sign-up (D-320, 20 Dec 2026, replaced
  the 4 Dec rule; REQ-LC-03, REQ-LC-10, rulebook "Who the owner is", `BIZ-9`); extra numbers and number moves keep
  their approvals. Data is deleted 30 days after cancelling, after an export offer
  (`PRV-4` stands; the price list's "kept until asked" is replaced).
- **Standing order (owner, 4 Dec 2026):** every owner decision is recorded in `docs/ARCHITECTURE.md` §23.1f, in this
  section, and in every section, rule or PRD row it affects, in the same pull request. Rulebook `BIZ-9`, `UX-24`, `BIL-8`,
  `BIL-10` and `BRD-6` updated to match.
- **Launch 22 industries with the launch gate (owner decision L7, 2 Dec 2026):** when the industry launch gate
  (`sql/zella_industry_launch_gate.sql`) is applied, every industry is launched except the six regulated ones (BIZ-8):
  legal, financial services, insurance and childcare wait for legal review; healthcare and dental stay closed until
  HIPAA is solved. 22 of the 28 industries are launched, by stable key, once (a rerun launches nothing, so an industry
  added later waits for a person's decision), each audited `industry.status_changed`, never over a launch state a
  person set; the rollback undoes exactly those launches. A business in a pilot industry needs the pilot flag, set by
  a platform admin (`platform.configure`, two step sign in, a reason, audited). Built, not applied (PR #175).
- **Production's backup tables, decision S1 (owner, 1 Dec 2026):** keep the three `backup_20261104_presets`,
  `_records` and `_types` tables; turn row security on, revoke every grant to `anon` and `authenticated` and add the
  two step sign in policy (done by `sql/zella_mfa_policy_gap.sql` when applied). Deleting them needs a separate approval.
- **Each setup save is one database transaction (owner decision, 3 Dec 2026, PR #167):** the wizard's nine saves are
  `zella_setup_save_*` functions (`sql/zella_setup_saves.sql`, built, not applied): data, saved-step marker and audit row
  commit together or not at all; the edge's partial-save path (`step_not_recorded`) is gone. The live sync runs after the
  commit and a failed sync stays a warning with the same words. The transfer and fallback rule now lives only in the
  database (`zella_setup_transfer_patch`, `zella_setup_fallback_patch`); automations get their status from
  `zella_setup_automation_status`, with `ZELLA_AUTOMATIONS_START_ON_SAVE` passed in by the edge (the switch is unchanged).
- **Emergency alerts and team texts (owner, 4 Dec 2026):** an emergency reaches the business by email from Zella Voice
  and the in-app pop-up, never by text. All other urgent alerts keep today's texts to team members who turned text
  alerts on, from the Zella Voice platform number. While texting is off, each such alert is recorded as a dry run with
  its reason, never left to expire (`sql/zella_staff_sms_dry_run.sql`, built, not applied).
- **Emergencies and passing calls to a person (owner decisions D-81 and D-83, 4 Dec 2026):** while passing calls to
  a person is off, an emergency is never transferred, also at the provider's destination check (D-81). While it is on and
  the business is closed, an emergency still tries the on call person; if nobody answers, the emergency email, the app
  pop-up and the callback remain (D-83). Built in `sql/zella_tool_policy_shared.sql` (#235, built, not applied).
- **Undoing a security rule (owner decision D-119, 5 Dec 2026):** Undoing a security rule keeps an undo (NN-10), but a guarded rollback runs only after a Zella Voice owner (the owner or the partner, D-80) approved that specific rollback, with a fresh two step code and a reason; the approval lasts 24 hours, is used once, counts only while its giver is still an owner, and both the approval and the run are audited (`sql/zella_rollback_approvals.sql`; guarded: `sql/rollback/zella_admin_mfa_enrollment_rollback.sql` and `sql/rollback/zella_platform_approvers_rollback.sql`; replaces CodeRabbit PRs #245 and #242). Never a free-text bypass. Built, not applied.
- **Emergency alert email (owner, 4 Dec 2026):** an emergency is emailed to the business's owners and admins from
  Zella Voice, always: nobody can turn it off (other optional emails keep their preferences). The time is on the
  business's clock, the button opens the call, and no caller details are in it. The CRM call view shows the real outbox
  state. Built on #235 (`sql/zella_emergency_alert_email.sql`, built, not applied; #235 merges first).
- **Booking codes in message history (owner, 4 Dec 2026; replaces CodeRabbit PR #222):** never rewrite stored history; mask the code when it is read, in the database. Built in `sql/zella_message_code_mask.sql` (built, not applied): views `sms_message_log` and `email_message_log`, and the timeline, export and admin detail mask it; the Inbox and Spam page read the views. **Planned next (owner, 4 Dec 2026), not built:** a separate migration that removes members' direct table reads of `sms_messages` and `email_messages` once the app reads only the views; until then a member using the raw API can still read the stored text.
- **Record assignment (owner decision D-91, 4 Dec 2026) and private record details (CodeRabbit Deep Scan, high; replaces PR #229):** only owners, admins, managers and server code assign records, ordinary or private: staff never assign, claim, reassign or unassign one (`ASSIGN_NOT_ALLOWED`), and the record screen shows them the assignee as text. They work on, update and close what is assigned to them. Assignment and linked work also decide which staff read a record's private values and files, so staff can't widen that: no new link on their work, and no new date or reopening while it links to other records (`PRIVATE_ACCESS_GRANT`). A link to any record counts, even one with nothing private yet, because a private file added to it later would reach whoever's open job links to it (CodeAnt on #255, 9 Dec 2026; the owner accepted this stricter rule the same day, "Accept stricter rule", D-270). An un-archive is checked like any other change, and a field can't become a record link while an open staff record already stores a record id under its key (`zella_record_type_link_check`, reviewer on #255). Built in `sql/zella_private_record_access.sql` (built, not applied); it and its rollback wait at most 2 seconds for `crm_records` (`lock_timeout`, AI-12: records are written while calls are handled) and change nothing when it is busy.
- **Industry preset privacy (CodeRabbit Deep Scan, high; replaces PRs #225 and #250):** the admin's Industry records editor and `industry_records_save` dropped every field's private flag, so the next business set up from that preset got access codes as ordinary fields. The flag now travels both ways, a stored private field stays private whatever the editor sends, the save is written only over the version the editor loaded and the copy it read, and for an industry on the general set only while the general set is still the version the editor loaded, checked and copied in one step under a lock on the general set's row by the server-only `zella_industry_preset_copy` (409 otherwise, also for a first save that loses a race for the same key), and the database refuses the rest, including a new preset copied while the general set is being saved (a share lock on it; `sql/zella_preset_field_privacy.sql`, built, not applied). A preset saved through the editor before this fix may already have lost flags: see DEPLOY_ORDER step 1.
- **Setup resume, Phone and live updates (owner decisions, 4 Dec 2026, PR #167):** the Businesses list and the wizard
  reopen a draft at the same step (`savedResume` on the saved markers, plan and pending live updates; the list reads
  them with `zella_admin_setup_resume`); the Phone save writes its spam settings in the same transaction and only then
  records the Phone marker; `setup_data.live_sync_pending` keeps a step open until the live sync confirms it, and the
  wizard header says so; the greeting rollback's undo row records `restored` and `skipped`, and none is written when
  nothing was restored. The Overview page's "Setups in progress" names the same next step as the Setups page (owner
  decision, 4 Dec 2026: the same read and words, `nextStepNote`), and both say when that read is checking or failed.
- **Setup saves are server only (owner decision, 3 Dec 2026, after a security review of PR #167):** no service role
  elevation inside a save. The saves are granted to the service role only; the edge checks the admin (session,
  businesses.manage, two step sign in) and passes their id as `p_actor`, which each save re-checks. Inner audit rows
  (privileged changes, report schedule, knowledge, language changes) name the admin through `zella.actor` (`sql/zella_setup_actor.sql`). Audit rows say what was saved; the IP and user
  agent are marked as client reported. A used creation key of a business past the draft stage is refused.
  **Deploy order (dependencies first; each migration refuses with VERSION_MISMATCH if what it expects is missing):**
  1. the prerequisites, verified against production's definitions: `zella_report_schedules.sql`, the knowledge files
  (`zella_knowledge_live.sql`, `zella_knowledge_learning.sql`), `zella_setup_enforcement.sql` then
  `zella_admin_languages.sql`, the privileged audit trigger (`zella_review_sql_fixes.sql`), `zella_business_creation_key.sql`,
  `zella_replace_business_hours.sql`, `zella_cartesia_voices.sql`, `zella_usage_enforcement.sql` (whether each is in
  production was not checked here); 2. `sql/zella_setup_actor.sql` (it expects production's exact versions of the five
  writers it changes); 3. `sql/zella_setup_saves.sql`; 4. `sql/zella_admin_documents.sql` and its prerequisites (the
  document decisions: without it this edge refuses every Verify and Reject with `NOT_INSTALLED`, so document review is
  unavailable until it is applied); 5. the web app (it sends the document checklist and the team's client keys); 6. deploy
  `owner-provision-business`. Rollback: first let `live_sync_pending` drain (or list the businesses that still have it:
  the rollback removes the function that retries and confirms that work, so a pending routing or language update is
  then reconciled by hand), deploy the previous `owner-provision-business`, then
  `sql/rollback/zella_setup_saves_rollback.sql`, then `sql/rollback/zella_setup_actor_rollback.sql`. Each step needs the owner's approval (NN-4).
- **One tool policy, emergencies always on (owner, 4 Dec 2026; replaces CodeRabbit PR #228):** the legacy voice actions use the Brain's tool check (`zella_tool_refusal`, one implementation); emergency reporting can never be disabled by a business (AI-4): `report_emergency` is always allowed, and the CRM shows the "Treat emergencies as urgent" switch only while the server still uses it (the screens ask `zella_emergencies_always_on`, which exists only while the migration is applied, so they stay honest before, after and on rollback); the editor writes that flag only while the switch is shown. Built in `sql/zella_tool_policy_shared.sql` (built, not applied); it changes the live receptionist, so the evaluation set runs before it is applied (AI-15).
- **One callback per refused or failed transfer (owner decision D-95, 5 Dec 2026; `AI-20`):** one refused transfer used
  to queue two open callbacks for the same call: the calls trigger's urgent `transfer_failed` (when the transfer status
  becomes `no_one_available` or `failed`) and the transfer action's high `needs_human` (#235's refusal fallback and
  production's "nobody available" step), because `zella_create_callback` merged only the same number **and** reason.
  Now the shared writer takes a lock per call and lands the second of those two reasons on the call's open callback:
  the higher priority (urgent), the summary kept (an "EMERGENCY - " one keeps its words), the other words added to the
  note once. A different call from the same caller keeps its own callback. When the call has two such open callbacks
  (an emergency that gave another number keeps its own, #725), the second reason lands on the most urgent, then the
  "EMERGENCY - " one, then the older, then the smaller id; before 8 Dec 2026 the pick was by time then id, and two
  callbacks made in one transaction share a time, so the random id decided (review of #292, D-108). Built in
  `sql/zella_one_callback_per_transfer.sql` (built, not applied; after #235's file and #725's, whose callback key it
  keeps; brought onto #725 on 8 Dec 2026, when #725 was on production). When the provider reports `failed`, the
  calls trigger still cancels a system `needs_human` callback of the call before queuing `transfer_failed`; since
  8 Dec 2026 (CodeAnt nitpick on #278) an emergency's words on that cancelled callback are carried over to the new
  urgent callback (its summary, with the transfer's words in the note), so they are always on a live callback; D-108 below stops
  the cancellation itself.
- **D-108, an emergency callback keeps its words when the transfer failure is reported late (owner, 5 Dec 2026;
  `AI-20`, D-95):** `sql/zella_emergency_callback_late_failure.sql` (built, not applied; after #235's and #278's files).
  The calls trigger no longer cancels the call's system `needs_human` callback on `failed` (only on `connected`, as
  before); the urgent `transfer_failed` lands on it through `zella_create_callback`'s merge, like `no_one_available`.
  In the merge, an emergency's words ("EMERGENCY - ") take the summary over other words, the earlier words go to the
  note, so both orders leave one urgent callback with the emergency's words. A non-emergency call whose failure is
  reported late now also keeps its "needs a person" callback (urgent, the transfer's words in the note) instead of a
  cancelled one plus a new one. An emergency that gives another number to call keeps its own callback to that number
  (#725's rule; found on 8 Dec 2026 when this file was brought onto #725), in either order: when the failed transfer
  came first on the caller ID, the emergency still gets its own callback to the number it gave, with the transfer's
  words in its note, and the caller ID's callback stays as it is (CodeAnt on #292, 8 Dec 2026). The shared writer also
  refuses a call of another business (`TENANT_MISMATCH`, TEN-7), as it refuses another business's customer or
  appointment. When a callback lands on another live callback with the same business, number, reason and customer,
  the note it brings (the transfer's words collected for an emergency's own callback) is added to that callback's note
  once instead of being dropped (CodeAnt nitpick on #292, 8 Dec 2026); past 1,000 characters that note loses its
  oldest words, marked "… " at its start, so the newest words (and "The caller also asked for a person.") always stay
  (reviews of #292). Callbacks cancelled before the file stay as they are. Tests
  `tests/emergency_callback_late_failure/run.sh` (23 cases) and `stale_template_test.sh` (a stale passed-in template is refused, never rebuilt).
- **PR #184 merged onto main's Locations screens (owner, 4 Dec 2026):** where both built the same fix, main's stays
  (`closeMoveWords`, the pilot read's `unknown`, the preview key and clash choice, the team save words). Kept from #184
  because main lacked them: a lost close reply read again and reported once closed (`closedAfterUnknown`), a lost reply
  in the close flow reads the list and preview again, the move and team save buttons follow `canManage`, history pages
  by `next_before` and `next_before_id`, "Not confirmed" titles for lost replies, the slot note from `is_extra`, reads that
  fail say so without "Nothing was changed" (`readErrorWords`), holds and requests answers without items read as unread,
  and the `MAIN_RENAME_NOT_ENABLED` words.
- **PR #175 on the AI and phone area (owner, 4 Dec 2026):** Voice & numbers is gone (AP1), so #175's honest numbers
  moved: the answer rate note (`answerRateNote`, never 100% without a rate) is on Calls' inbound tile, and Missing
  routing (`zella_admin_routing_missing`, `routingEmptyWords`) is a list on Receptionists. The setup saves turn the
  industry launch gate's refusals into words (`setup_saves.ts`, `industryGateWords`).
- **Legal hold and Vapi deletions (owner, 4 Dec 2026; replaces CodeRabbit PR #220):** the hold always wins. Placing it cancels at once the business's queued Vapi deletions, its failed ones and those whose current attempt the worker claimed but never let go (a claim is not a send: the worker asks the database right before each request, and a row it let go can still be unsent). A deletion in sending that the worker let go may have been sent: it is not cancelled, an urgent alert tells a person it may have been sent, its result is recorded, and it is marked held, so a failed answer is cancelled, also after the release (review 6201847052). Only attempts the worker let go, or a failure it recorded, use up a deletion's 10 attempts (a claim that stopped before uses none; a row the worker can't send, an unsupported provider, kind or id, records a failure each time and so ends as a dead letter after 10, never let go); and the tenth failed one makes a dead letter with an alert, never a stranded row (only a Zella Voice owner puts it back, D-118; a tenth failure the earlier code left as failed becomes one when the file is applied); the worker is let go only for its current claim, so one whose claim was taken over never sends a second request; a business already on hold when the file is applied gets the same urgent may-have-been-sent alert for its rows in sending; the new worker is deployed first and the file at least 10 minutes later, so the earlier worker never runs with it; a row the hold left in flight is never let go again by the worker, also after the release; one unclear provider answer never blocks a hold. Built in `sql/zella_legal_hold_deletions.sql` (applied 8 Dec 2026, card 05b). What happens to recordings whose deletion was cancelled after a hold is released is a person's decision, never automatic.
- **Legal hold, the window before a request to Vapi (owner decision D-111, 5 Dec 2026):** accepted. A deletion the worker authorized just before a legal hold can still reach Vapi; the hold alerts at once that it "may have been sent", a person follows up with Vapi, and nothing cancelled by a hold is ever retried after the release. Recorded in `sql/zella_legal_hold_deletions.sql` (applied 8 Dec 2026, card 05b; card 05's "no copy is deleted" doesn't cover this window: see the 8 Dec evidence README).
- **Dispatch destination (tenant isolation finding F-05; owner, 5 Dec 2026, D-166, D-167):** an outgoing text or email goes only to the verified customer it names, of the same business, or with no customer to an active member of that business (team alerts, owner emails). A table guard on `sms_messages` and `email_messages` (`sql/zella_dispatch_destination.sql`, built, not applied), not a change to `zella_log_outbound_sms` or `zella_log_outbound_email`, so the md5 chains of `zella_texting_sender.sql`, `zella_texting_range_guard.sql` and `zella_business_email_send.sql` apply in either order with it. A refusal is `DESTINATION_MISMATCH`; the worker records it on its item like any failed database call (a reminder is tried again in 10 minutes, then failed with a notice to the business; a follow-up task is retried up to its attempts, then failed; an owner email is marked failed). No growing delay or dead letter queue here. A retry under an existing dedupe key, by insert or by update, is bound to that row's customer and destination (no update may point a stored message elsewhere, change its direction, or move an outgoing one to another business); deleting a customer turns their still-queued messages into blocked (reason customer_deleted), never sent; only the foreign key's own cleanup (a deleted customer) may clear a message's customer. A row moving to queued (sendable) is always checked, so an old mismatched row is never sent again; it is never rewritten either. The file refuses to apply (`QUEUED_MISMATCH`) while an old queued row would not pass, and waits at most 10 s for each table lock (`LOCK_BUSY`). Opt-out is untouched and still wins (NN-8).
- **Stuck call deletions (owner decision D-118, 5 Dec 2026):** Only the Zella Voice owners, the owner and the partner (D-80), put a stuck Vapi call deletion back in the queue: one that stopped after 10 attempts (a dead letter, with an alert) or one a legal hold left in flight. It needs a fresh two step code, is refused while the business is on a legal hold, and is audited (`zella_provider_deletion_retry`, `sql/zella_legal_hold_deletions.sql`; ARC-4, AUT-5, SEC-18).
- **Refused cross-business requests are recorded (tenant isolation finding F-13, 5 Dec 2026):** one convention for every same-business guard: raise `TENANT_MISMATCH: <reason>` with errcode 23514 (no other SQLSTATE). The record survives the refusal only outside the refused work: an entry function catches the refusal in a subtransaction and calls `zella_record_tenant_mismatch(jsonb)`, or the adapter posts the refusal to it in a new request. One grouped urgent alert `tenant_mismatch`. IDs only in the log; a member's error never names the other business. Built, not applied (`sql/zella_tenant_mismatch_log.sql`).
- **A callback belongs to the right customer (owner-approved fix, 6 Dec 2026; D-128):** `sql/zella_callback_customer.sql`
  is applied (7 Dec 2026, card 725-2, after #678; D-256; its one-time backfill skipped, 0 callbacks, D-257). A request on a number never merges into another customer's live callback (one live callback
  per business, number, reason and customer), the receptionist never picks a customer from a number the caller only
  says (emergency and transfer included), and a callback never links to another business's customer or appointment.
  An unknown caller's callbacks combine only when the same caller ID shows them, or the number is one staff typed in
  (owner, 6 Dec 2026). Two live callbacks of one customer that a customer merge or the end-of-call link would make
  collide are combined (never closing one being dialed). The viewer fix for
  Add callback ships with `sql/zella_callback_scheduling_edit.sql`, not this file (`ARC-7`; main, 6 Dec 2026).
- **Callback call links (tenant isolation finding F-01; owner approved the full fix, 5 Dec 2026):** a callback can link only to a call of its own business. A composite foreign key `callbacks (business_id, call_id) -> calls (business_id, id)` is the boundary, and a table trigger (not a change to `zella_create_callback`, so the md5 chains of `zella_contact_window.sql` and `zella_tool_policy_shared.sql` stay intact) refuses any other call on every write with `TENANT_MISMATCH`. Before applying, the read only check in `docs/admin/DEPLOY_ORDER.md` ("Callback call links") must answer 0 and 0; otherwise the file stops (`REVIEW_NEEDED`) and a person reviews the rows, never rewritten. A refused write is not yet recorded anywhere (tenant isolation audit group REC). Built in `sql/zella_callback_call_tenant_fk.sql` (built, not applied).
- **Billing email wording (owner, 4 Dec 2026, merging PR #168):** the detailed wording stays: "we will charge your Visa
  ending 4242 $299.00 on Feb 1, 2027" (card, amount and date; `billingEmails_test.ts`). With auto-debit off
  (send_invoice) A2, A3, B1 and C1 say an invoice is emailed and never promise a card charge (`docs/BILLING_EMAILS.md`).
- **Calendar events verified first (owner decision D-120, 5 Dec 2026; replaces CodeRabbit PR #251):** before Calendar Sync updates or deletes a Google or Outlook event, it reads the event back from the business's own connected calendar and checks it is the same event with Zella Voice's marker for that booking. If it can't be verified, nothing changes and the item fails visibly (`calendar_event_not_verified`); an event already gone finishes a delete and refuses an update. The change or delete is then sent with `If-Match` and the version verified, so an event changed after the check is refused by the provider (412) and tried again, never overwritten; an event the reconciliation lookup finds is patched inside the connected calendar too, with `If-Match` at the version the lookup read (a create carries no precondition) (CodeAnt on #605). Built in `n8n/src/calendar-sync-verify.js` (built, not deployed; the live workflow is not changed).
- **Record suggestion stays in its business (tenant isolation finding F-03, Sev1; owner, 5 Dec 2026, D-169):** a member could point a booking's suggested record at another business's record and read its title in the "needs a record" list. Once `sql/zella_record_suggestion_tenant.sql` is applied (built, not applied; production is still open to F-03 until then), only the database sets the suggestion; a column revoke could not do it because signed in users hold table wide UPDATE and INSERT on `appointments`. The three business suite starts here: `tests/tenant_isolation/suite.sh`, one `suite/<group>_test.sql` per fix group, each naming its migrations in an `-- applies:` header line.
- **Calendar link guard (owner, 4 Dec 2026; replaces CodeRabbit PR #210):** a database check, not column by column permissions, so the Locations work's `appointments.location_id` keeps working: members can't set an appointment's calendar event id or change its id or business. The live calendar workflow is not changed in this work. Built in `sql/zella_calendar_link_guard.sql` (built, not applied).
- **No old emails at switch-on (owner, 4 Dec 2026, option A "Don't send old ones"):** when `email_live` is turned on,
  an email queued before that moment is never sent; it finishes as a dry run, "Queued before email was switched on".
  Found in the review of PR #188 (a stopped worker or a row waiting to retry would otherwise send an old backlog).
  Built on `claude/email-system` as `sql/zella_email_switch_on_cutoff.sql` (the switch-on moment recorded with the
  audited switch; the claim finishes older queued rows), not applied. The options not chosen: a send-by time per
  email (B) and a choice at switch-on (C).
- **Paying from inside the CRM: "auto charge plus Pay now" (owner, 27 Nov 2026; for the plan itself replaced on 5 to 6 Dec
  2026 by the Pay to resume checkout, D-217, D-218, D-153; Pay now stays for other open invoices):** auto charge stays the default
  (Stripe charges the saved card on the renewal date); Settings > Billing and subscription > Invoices and payments
  shows the renewal date and the card, Update card opens Stripe's Customer Portal (card update only), an open invoice
  can be paid now in Stripe's Payment Element on its own payment, the emailed Pay now link opens `/pay/invoice/<id>`
  (owner only; the id alone grants nothing), and buying a pack uses the same glass checkout. Every payment from the CRM
  uses the glass checkout. Same day: the card picture never shows the Zella Voice name (it is the customer's card);
  it may show the issuing bank only as Stripe's `card.issuer` gives it, as text; the layout is three panels like the
  reference (card, Payment details, receipt). Built on `claude/glass-embedded-checkout`, switched off, not applied
  (`sql/zella_stripe_owner_pay.sql`). The Pay step's confirmed title "Payment confirmed" waits for the owner's
  confirmation (its own commit, easy to revert).
- **Glass checkout with Stripe's card fields in the page (owner, 27 Nov 2026):** the onboarding Pay step is a glass checkout
  in Zella Voice's own looks (Zella Voice, Classic, Glass with or without the picture's colours); only the motion of the
  owner's reference video is borrowed (the panels soften, the card moves to the centre while confirming, it turns the
  look's success colour, the title changes). Card entry moves from a redirect to Stripe Checkout to **Stripe's
  card fields in our page** (Elements, each in Stripe's iframe; a Checkout Session with `ui_mode` custom; NN-9
  unchanged). An earlier draft used Embedded Checkout (`ui_mode` embedded), which can't tell the page the card's
  brand while typing, so the live fill moved it to `custom`.
- **Live fill and the photoreal card (owner, 27 Nov 2026):** the card illustration fills in as the customer types,
  from Stripe only: the brand from the card number field's change event, focus highlights, the card turning over for
  the security code, then "•••• •••• •••• 4242" and the expiry from `stripe.createPaymentMethod` (no charge) once all
  fields are complete; never "ending 4242" on the card. `createConfirmationToken` exists on our Stripe.js (8.11,
  `clover`) but only with the Payment Element, which reports no brand while typing; so the split card fields and
  `createPaymentMethod` are used, and that PaymentMethod pays. Brand marks are plain text (no licensed artwork).
- **Billing address (owner, 27 Nov 2026):** Stripe's Address Element in `mode: billing` under the card fields, in
  every payment (onboarding, Pay now, finishing a pack; the Customer Portal unchanged); prefilled from the business
  address (`zella_billing_address_prefill`, server only); sent to Stripe as the card's billing details; never stored,
  logged or written back by us; never on the card.
- **International cards (owner decision, 27 Nov 2026):** cards from any country; no card country restriction
  anywhere (no `allowedCountries`, no issuing country checks); the billing address can be in any country, the United
  States first; prices stay in US dollars and the issuing country plays no part. Stripe's extra fees for
  international cards and currency conversion apply (to confirm); Radar's rules to be reviewed by the owner
  (`docs/PAYMENTS_ARCHITECTURE.md` §6.1, §16.6). "Payment
  received" still needs the server's verified, bound payment. **Brand and last 4** may be shown (the Pay step after a
  confirmed payment, and billing emails), fetched from Stripe and never stored. The same component is used for
  **Pay now** on an unpaid invoice and for packs (`docs/PAYMENTS_ARCHITECTURE.md` §6.11). Built on
  `claude/glass-embedded-checkout` (`web/src/billing/GlassCheckout.jsx`, `billing-api`,
  `sql/zella_stripe_embedded_checkout.sql`).

- **Call routing conflict, "refuse and alert" (owner, 27 Nov 2026; `docs/ARCHITECTURE.md` §23.1d, REQ-VOX-ISO-06,
  D-52):** a call whose number and Vapi phone ID point to different businesses goes to neither, is treated as a call
  for an unknown number with a neutral message, loads nothing about either business, and alerts Zella Voice admins.
- **No card or bank details (owner, 27 Nov 2026; §23.1d, REQ-VOX-14, `AI-25`):** a platform rule businesses can't
  override: the receptionist never asks for, reads back or records card numbers, security codes or bank details, and
  stops a caller who starts to give them (secure payment link or a staff follow up).
- **Business email address (owner, 27 Nov 2026; `docs/ARCHITECTURE.md` §14.4 and §23.1d, REQ-BEM-01 to REQ-BEM-26):**
  - Who connects the mailbox: "owner, plus admin link". The owner connects Gmail or Outlook from CRM Settings at any
    time; during Create Business a Zella Voice admin can also email the owner a one time link to that page (single use,
    7 days, hash only, bound to the business and the owner, the role checked on the server, sent through the platform
    email path and held while `email_live` is off). The admin never gets mailbox access.
  - Daily limits: 80% of the provider's limit with pacing (free Gmail 400, Google Workspace 1,600, Outlook.com 240,
    Microsoft 365 8,000, at most 20 a minute); a type that can't be determined gets the provider's lowest cap; at the
    cap the emails go from Zella Voice's address with the business's name (superseded by D-263, 8 Dec 2026: no customer email from a Zella Voice address).
  - Pending email domains expire after 7 days, with reminders on day 2 and day 5; a Zella Voice admin can remove one at
    once; until then the business sends from Zella Voice's address with its own name (superseded by D-263, 8 Dec 2026: no customer email from a Zella Voice address). Every scheduled job is created
    switched off.

- **Who approves (owner, 2 Dec 2026: "Me and my partner can do everything"):** "the owner" in the rulebook means the
  owner or the owner's partner. Only they approve live switches, number orders (a self signed-up business's first
  number is bought when an owner approves the sign-up, D-320), anything that costs money (discounts, Custom prices and trials
  are approved by an approver since 4 Dec 2026, D-79), and a number move between businesses; turning a switch on needs both of them (also when another admin
  asks); turning one off is an owner (either of the two owners), other admins ask. Architecture §23.1e.
- **Location settings (owner, 2 Dec 2026):** platform → industry → business → location → record; a location uses the
  business's setting unless changed for it (`ARC-6`, REQ-LOC-09). The phone number is never inherited: each location
  has its own dedicated Zella Voice number (`COM-11`).
- **Contact hours clock (owner, 2 Dec 2026: "The automation will act according to that specific business time
  zone", decisions AA20, AA21, AA25, AA26):** every message window is on the business's (or location's) clock; when
  the recipient's zone is known, nothing reaches them before 07:00 or after 21:00 there. Replies and messages caused by
  the customer's own action go at once, at any hour (AA25). Work with no allowed time is skipped as `no_allowed_time`
  with one staff task (AA26). `COM-3`, `DB-10`, Architecture D-03 and §23.1e.
- **Late bookings (owner, 2 Dec 2026, decision AA22):** a planned reminder time moves only earlier into 07:00 to
  21:00; one with no allowed time before the visit is skipped with the reason `no_time_before_visit` and the
  confirmation stands (`COM-3`, `COM-15`, Architecture §23.1e).
- **Late reminders (owner, 3 Dec 2026):** a reminder prepared late (the worker ran after its due time) and outside
  07:00 to 21:00 waits for the next allowed time, as long as that time is still before the visit; otherwise it is
  skipped with `no_time_before_visit` (AA22). Planned times still move only earlier (`COM-3`, `COM-15`, Architecture
  §9.3).
- **Waitlist offers at night (owner, 3 Dec 2026):** the night rule wins. An offer for a slot within 24 h goes at once
  only between 07:00 and 21:00 in the customer's time zone (the business's when the customer's isn't known);
  otherwise it goes at 07:00 there (`COM-3`, Architecture §9.3).

- **No paid plan or trial, no messages (owner, 29 Nov 2026: "it should be charged, otherwise the text will not go"):**
  a business with no paid plan or trial right now sends no texts or emails to customers, reminders included; they are
  refused with the reason `no_active_plan`. Staff alerts to the business's own team still go. It acts only while the
  messages switch (`usage_enforcement.messages`) is on. Built in `sql/zella_message_gate_no_plan.sql`, applied 29 Nov 2026.

- **Opening hours and closures (owner, 3 Dec 2026, PR #191; built, not applied):** hours belong to the day they start on.
  "Closed all day" on a date closes the hours that start on that date; a shift that started the day before keeps running
  past midnight into it (Friday 6 PM to 2 AM is open at 1:30 AM on a closed Saturday). Several special hours on one date
  all apply. Built in `sql/zella_overnight_hours.sql` (`zella_open_ranges`).

- **Order lookup report window (owner, 3 Dec 2026, PR #191; built, not applied):** `p_days` in
  `zella_order_lookup_report` means the last `p_days` calendar days in the business's time zone: today plus the
  `p_days - 1` days before it, from the first one's local midnight. Built in `sql/zella_owner_dates.sql`.

- **Dates and time zones (owner decisions AA20, AA21, AA23, AA27, 2 Dec 2026; built, not applied):** every day, week,
  month and opening hour is on the business's own clock (`zella_subject_time_zone`, the one lookup). A new appointment
  takes the business's zone, follows the business when it changes zone (only appointments still to come), and takes the
  current zone again whenever it is moved. The receptionist must pass a booking time with its offset; a time without
  one is refused as unclear, never read in the server's zone (a large party gets the asked day's offset, or a message on
  a day the clock changes). A person's own time zone (`profiles.display_timezone`) is display only: "your time" beside
  a business's time and the admin's times; no rule reads it. Staff invitations are limited to 60 per business day,
  local midnight to local midnight, one count per date even if the zone changes that day. Dates people read are
  American style ("Feb 1, 2027 at 9:00 AM, Chicago time"). Files: `sql/zella_ai_dates.sql` to
  `sql/zella_american_dates.sql`, generated by `sql/generators/datetime/`.
- **Only the two owners approve (owner, 2 Dec 2026, decisions AA1, AA2, AA12 to AA14 in
  `docs/admin/OWNER_DECISIONS.md`):** the owner's partner is one named platform admin (never seeded); switching on needs
  both, switching off is either of them, other admins ask to stop. A yes counts only for the role its giver held when
  giving it and still holds, and a partner later made an owner counts as an owner only. Built in
  `sql/zella_platform_approvers.sql` (built, not applied; `tests/platform_approvers/run.sh`); architecture §18.5a.
- **Money rules for paid extra locations and numbers (owner, 3 Dec 2026, decisions R1 to R8 on the review of PR #185):**
  R1 one key per payment attempt ("<line>:<n>"), sent as the subscription metadata `zella_extra_attempt` and matched on
  Stripe's invoice; a refresh starts a new key; only an invoice with the line's current key is granted, never matched by
  Price alone (an earlier attempt's paid invoice is refunded, one with no key is quarantined). R2 cancel stays allowed
  while the update is on its way; an invoice that arrives for a cancelled line is voided at once (`extra_void`), a paid
  one refunded. R3 the confirm names the quote the owner saw (`zella_owner_extra_line_confirm(business, line, quote)`,
  the preview's proration time); another quote is refused `QUOTE_CHANGED`. R4 automatic payment off: refused before the
  quote with `AUTO_DEBIT_OFF`, owner copy "Turn on automatic payment to add an extra." R5 a void Stripe refuses
  (`zella_stripe_failed_extra_void`): the line goes to cancelled with reason `VOID_FAILED` and an urgent alert tells an
  admin to void the invoice by hand in Stripe. R6 Stripe's `status_transitions.paid_at` against `pay_by` in the grant:
  on time granted, late withdrawn and refunded as the sweep does. R7 releasing an extra while a downgrade is scheduled
  also takes it out of the schedule's next phase. R8 the plan limit check counts active paid extra numbers on top of the
  plan's (one place, ARC-7). Built in `sql/zella_extra_line_money_rules.sql` (R1 to R7) and
  `sql/zella_extra_number_capacity.sql` (R8), built, not applied; `tests/extra_line_money_rules/run.sh` (with the fake
  Stripe flow `fake_flow_test.ts`); architecture §6.6a of `docs/PAYMENTS_ARCHITECTURE.md`.
<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:d43469ed12d2e1488f253f8f26a7e1dd99ce4753b70459b0f45a15d71c279564 -->

- **The business page is where a business is run (owner, 29 Nov 2026, "go ahead" on the admin dashboard review):**
  the review asked for (1) the business page as the control centre, (2) Settings cut to platform wide rules, (3) a
  menu of 10 items, (4) the setup wizard split into one file per step, and the daily job switch (owner's approval).
  Step 1 is built in the business page pull request (frontend only, nothing to apply): Billing and Support tabs, a
  Manage menu in the header for suspend and cancel, Edit buttons that open the matching setup step
  (`/businesses/<id>/setup/<step>`), and Overview ordered by what needs attention. Private staff notes are their own pull
  request (`sql/zella_business_staff_notes.sql`, built, not applied; their audit rows leave `business_id` empty because
  a business's members can read audit rows with their business, checked read only in production 29 Nov 2026).
  The same file keeps the notes out of whole business exports (it adds the table to `zella_export_tables()`'s
  exclusions, checked after the change; its rollback restores the exporter and renames the notes' business_id so the
  exporter can't pick them up).
  Steps 2 and 3 are built in the admin menu pull request (frontend only): the ten menu sections with links between a
  section's pages (every page keeps its address and permission), and 14 Settings pages that repeated a menu page
  removed, their old addresses forwarding (`web/src/settings/moved.js`). Kept on purpose because they do something no
  menu page does: Business onboarding, Business provisioning, Platform roles, Plan management, Billing overview,
  Payments, Phone number management and Security audit.
  The smaller fixes pull request: Overview numbers open their lists, and the business Phone tab's Connections card
  reads the shared connection state (the old "Connection records" card only lists other provider records). Already on
  main, so not rebuilt: a Draft stage filter on Businesses, Messaging's test mode notice, and the scheduled jobs' real
  state on Platform operations. Page crawl of the whole stack (29 Nov 2026, `glitch-sweep.cjs admin --no-axe`, local,
  on an isolated database from 5 Nov with test data only): 79 pages, no crash, error screen or Page not found; the
  failed calls were functions that database doesn't have; Plans and Businesses tables scroll inside their own box at
  1280 wide (the page doesn't); "Continue setup" on Overview was cut off and is fixed here. The setup wizard is split (its own pull request, no
  change in behaviour): `CreateBusinessWizard.jsx` keeps the wizard itself (592 lines, was 2,434) and each step is a
  file in `web/src/wizard/` (shared options in `options.js`, the saved setup in `setupData.js`, form parts in
  `fields.jsx`, `callOwnerFunction` in `api.js`, still exported from `CreateBusinessWizard.jsx` for the pages that
  import it there). CodeRabbit's review of the moved code found older wizard bugs, kept out of the move and still to
  fix in their own pull request: the AI receptionist step's restrictions box and the daily report's period selector
  have no accessible name; copying hours to other days doesn't keep each day's open or closed state; saving Hours &
  services turns a day with two opening periods into one. Considered and kept: the Businesses list keeps its filters
  when an admin leaves and comes back (by design; Clear filters is on the page). Still to do: the same crawl on a
  current copy of production's schema, with axe. The review itself:
  https://claude.ai/artifact/Rqex1UpennbbHSyQNbWds5 (private to the owner).

<!-- /coderabbit-ai-generated:v1 -->
- **Phone navigation (owner, 25 Nov 2026, "Yes to all"; `docs/ARCHITECTURE.md` §23.1d, REQ-MOB-02 to REQ-MOB-11):**
  all of P1 to P29 approved for both apps. Built in the phone navigation pull request (not merged when written):
  - Under 768 wide both apps get a bottom bar (five tabs), a side panel from More, bottom sheets, a sticky main
    action, skeletons, pull to refresh, swipe rows with visible buttons, toasts with Undo and a live strip. The admin
    gets the full version too, including from 600 to 767 (it had the icon rail there). 768 to 1023 keeps the icon rail.
  - The header menu button is removed on phones; More replaces it.
  - Restaurant: Today, Calendar, Tables, Inbox, More. Salon: Today, Calendar, Clients, Inbox, More. The work tab says
    "Calendar" for every industry. Admin: Overview, Businesses, Support, Operations, More.
  - Later, not now: owners picking their own tabs (D-56); live call status and unread inbox counts, as their own
    task (D-57). The live strip shows only callers waiting for a person (CRM) and open incidents (admin).
  - Undo never needs a reverse call: a quick change (task done or dismissed, ticket assigned or resolved) is sent once
    its 5 second Undo window has passed (`deferChange` in `web/src/navigation/phoneHelpers.js`). Two exceptions send
    the waiting changes at once: a real departure (pagehide not kept in the back/forward cache, as fetch keepalive
    requests, best effort) and signing out (sent first, then signed out). A page kept in the back/forward cache sends
    nothing early and resumes to the original deadlines when it comes back. The window governs every other send, including leaving the page or switching
    business.
  - Lesson: `ticket_update` has no version check, so two writes to one ticket in flight together can land in either
    order. Support sends a ticket's writes one at a time, in the order chosen (`createKeyedQueue`), so a slow panel save
    can't overwrite a later quick Resolve. The Undo toast sits above every dialog and is in its Tab order, and it stays
    shown with the same deadline when the window is widened past the phone width.
  - **"Needs you now should show in the notification" (owner, 25 Nov 2026, REQ-MOB-12):** every "Needs you now"
    item is also in the CRM bell and its unread count, phone and desktop, opening the same page. Built in the app
    (`web/src/crm/needsNowNotes.js`), no migration: `staff_notifications` rows are delivered by email, text and push,
    and these must stay in the app. One note per call or task; it leaves when the item is dealt with; a server
    `escalation_unacknowledged` or `task_overdue` row for the same item is hidden, then marked read once it is dealt with.
- **Admin dashboard polish (owner, 25 Nov 2026):** 21 admin dashboard changes approved ("yes to all"): polish only,
  Glass and the brand kept, admin only; the CRM does not change. The admin's motion is now calm (no lift, sheen or
  ripple), which supersedes the 6 Nov lively motion rule for the admin only. Details in `docs/DESIGN_SYSTEM.md`
  "Admin polish"; architecture §23.1d.

- **Admin pages polish (owner, 25 Nov 2026):** the owner approved the admin items for every page except Overview
  ("yes to all A and C"). Built in one pull request: A1, A6 to A13, A22 to A24, A33, A35, A37, A39, A44 to A49, A51,
  A54, A55, A57, A59 (`web/src/styles/admin-polish.css`, loaded last and scoped to `.owner-app`, so the CRM does not
  change). The admin phone items (A27 to A30, A32, A53) wait for the phone navigation pull request (#122). Details in
  `docs/DESIGN_SYSTEM.md` "Admin pages polish"; architecture §23.1d.

- **Card fields (owner decision, 27 Nov 2026):** the only card fields Zella Voice may store are the brand and last 4 digits that Stripe returns. On screen during a payment it may also show the expiry from Stripe's preview, the cardholder name the owner typed (in the browser's memory only), and the issuing bank's name when Stripe provides it; it never stores those. Never a full card number, a security code, or card details spoken on a call (`NN-9`).
- **Card details in billing notices (owner, 27 Nov 2026, R59):** "brand and last 4". Billing emails may show the card
  brand and last 4 digits, read from Stripe ("your Visa ending 4242"), so Zella Voice keeps those
  limited details in its billing records and email log; never a full card number or security code (`NN-9`), and Stripe
  holds the card. Replaces "no card details of any kind" in `docs/PAYMENTS_ARCHITECTURE.md` §9. The held templates (A2,
  A3, A4, A6, B1, C1, C2, C3, D1, H2) are released once they use these fields; building that is legal launch
  blocker 22. B2 stays held until the owner decides whether to revise its trigger and copy to work without card expiry or remove the template. Recorded in the legal drafts (Terms 9.5, Privacy Policy 3.1 and 10, DPA Annex 3, Trust overview 5).

- **Full review before every merge (owner, 25 Nov 2026; the reviewer is CodeAnt AI since 5 Dec 2026, D-122):** "make sure coderabbit review everything". The last review
  before a merge is a review of the final head (today `@codeant-ai: review`, posted only by the owner; CodeRabbit's old
  command was "@coderabbitai full review"), because an incremental review reads
  only commits it hasn't seen. `NN-5`, architecture §23.1.
- **Wording pass, admin and CRM (owner, 25 Nov 2026):** the owner approved every item of the admin and CRM page audits,
  "yes to all A and C" (A1 to A59, C1 to C51). The wording items are built in one pull request (admin A2 to A5, A14 to
  A21, A34, A36, A38, A42, A43, A50, A52, A56, A58; CRM C1 to C8, C11 to C15, C28, C31, C32, C34, C35, C38, C43, C44,
  C46 to C48, C50); the visual and phone items follow in later batches. Frontend wording only: no behaviour,
  permission or data change. Every old and new line is in `docs/ZELLA_COPY_CHANGELOG.md`; architecture §23.1d,
  `AGT-9`.

- **Owner rules found in chat (audit of 24 Nov 2026, `docs/archive/OWNER_DECISIONS_AUDIT.md`):** every rule the owner gave in
  chat from 28 Oct to 24 Nov 2026 was checked against these documents. Rules missing or contradicted were written in:
  - **No notification preferences page (28 Oct 2026):** pop ups, desktop notifications and urgent texts are on by
    default; the only personal switch is Notification sound (Settings, Appearance); urgent texts are always on for
    team members and only the business owner changes who receives them (owner, 25 Nov 2026). Fixed the docs that said each person picks channels per type (architecture §28, REQ-CRM-23, §27; product
    §10, §15).
  - **Background picture (28 Oct 2026):** a built in default or the person's own picture; the owner's rule is that the
    look takes the picture's colours, the Zella Voice logo keeps its own; built in the Glass look only so far (product
    §8.6, design system).
  - **"You might also need" suggestions (28 Oct 2026):** one of the six extras the owner chose; added to product §10.
  - **Email senders (30 Oct 2026):** support@ is a real mailbox and replies go from it; automatic emails come from
    no-reply@ with Reply-To support@ (architecture §14.4).
  - **Receptionist and services (3 Nov 2026):** asks which service before booking, offers only the business's
    services, quotes a price only when entered (`AI-3`).
  - **Tables (6 Nov 2026):** restaurants book real tables; the floor plan also shows on Today (product §8.1).
  - **Lively motion (6 Nov 2026):** buttons lift and press, popups pop; fixed the design system line that said
    nothing moves on hover.
  - **Billing (14 Nov 2026):** Zella Voice emails every invoice itself; auto debit on by default and the owner can
    switch it off and pay by link or in the app; a renewal notice 3 days before every renewal (yearly also 7 days);
    urgent billing emails also by text (REQ-BIL-09, REQ-BIL-28).
  - **Live usage (14 Nov 2026):** the CRM's usage must update within seconds of use (REQ-BIL-05); planned, not built:
    today it refreshes every minute.
  - **No dashes or hyphens (14 Nov 2026):** now also in the rulebook (`BRD-6`); since 4 Dec 2026 the billing words
    add-on, add-ons, one-time, 6-digit, 5-day and sign-in keep their hyphen.
  - **Website form bot check (18 Nov 2026):** added when the Zella Voice website is built, on before texting or
    calling form leads goes live (REQ-LEAD-02).
  - **Retention (18 Nov 2026):** fixed this file, which still said recordings 30 days; it is 90 days (§23.1c).
  - **Decisions are written down (24 Nov 2026):** `AGT-9`, architecture §23.1d.
  - **The owner's answers of 25 Nov 2026** (architecture §23.1d): Claude fixes CodeRabbit's findings (§1 above);
    Zella Voice admins set every plan limit and cap, and the owner may only go lower (REQ-BIL-01, REQ-BIL-23,
    REQ-BIL-32, D-44); a caller silent for 1 minute gets a polite goodbye and the call ends (REQ-VOX-13, `AI-24`; built in
    `sql/zella_silence_timeout.sql`); urgent texts are always on for team members, and only the
    business owner changes who gets them (§28, REQ-CRM-23).
  - **CRM polish (25 Nov 2026)** (architecture §23.1d, `AGT-9`): the owner approved all 26 changes of the design pass
    on the CRM Today page, "yes to whole CRM". Polish only: Glass, the dock, the picture palette and the brand stay;
    no feature, section or order changes. Revised the same day: Today's date and business name sit on two lines, not
    joined by a middle dot ("A · B" meta lines read as a template tell). The motion changes apply to every CRM page; the admin dashboard is not
    changed by it (its own pass is separate). Rules in `web/src/styles/crm-polish.css`, scoped to the CRM root.

  - **Audit bug fixes approved (owner, 25 Nov 2026):** fix in one small pull request the crashes and wording bugs the
    page audits found: A41 (Industry configuration shows "Industries didn't load." with Try again, never a code
    error), the Reporting configuration and Auto reload crashes on empty or missing data, and C33, C36, C39, C45
    (branch `claude/audit-bugfixes`; wording in `docs/ZELLA_COPY_CHANGELOG.md`).
  - **CRM look approved (owner, 25 Nov 2026, "yes to all A and C"):** C9, C10, C16, C17, C18, C27, C29, C37, C40,
    C41, C42 and C51 on every CRM page except Today (architecture §23.1d). Polish only: Glass, the dock, the picture
    palette, Classic and the Zella Voice theme stay; no feature, section or order changes; the admin dashboard is not
    changed. Rules in `web/src/styles/crm-look.css`, scoped to the CRM root (branch `claude/crm-look`). The CRM phone
    items (C20 to C25, C30, C49) wait for the phone navigation pull request.
  - **Tables page compacted (owner feedback, 25 Nov 2026, same pull request):** "the table layout is showing way too
    enlarged". The floor plan now fits its tables (saved positions kept, only cropped and scaled, never below
    readable sizes) and the four counts are compact cards (`docs/DESIGN_SYSTEM.md` "CRM look").

- **Caller verification (owner, 18 Nov 2026, D-18):** cancelling or moving a booking by phone needs its 6 character
  confirmation code; hearing details needs the name on the booking and the date from the calling number; 3 failed
  checks per call; a known caller's new email or phone waits for staff. Built in `sql/zella_caller_verification.sql`
  (branch `claude/security-fixes`), not applied.
- **Privacy decisions (owner, 18 Nov 2026, security audit):** recordings and transcripts 90 days, deleted automatically;
  AI disclosure always in the greeting, recording line only while recording is on (off); account deletion: owner asks,
  admin confirms, frozen, purged after 30 days. Built on `claude/security-fixes-g` (on lane G), not applied.
- **Wording (owner, 27 Nov 2026 plain and calm, changed 28 Nov 2026: playful notifications back, money and service
  serious):**
  1. Tone: on 27 Nov the owner asked for plain and calm everywhere. On 28 Nov they changed their mind for the CRM:
     playful notifications and success toasts are back (the random variants, `warm()` and its toast rewrites, jokes
     and exclamation marks in `web/src/zellaVoice.js`). Money and billing, service problems and outages, errors,
     urgent and safety alerts (which show the server's own title) and security and sign in stay plain and serious:
     one line each, no jokes, no exclamation marks (`SERIOUS`), and `warm()` never rewrites a message about them
     (`SERIOUS_MESSAGE`). The rest of the app, the emails and the errors stay plain. No surveillance phrasing ("was
     listening", "taught us").
  2. One name: **"AI receptionist"** everywhere, never assistant, voice assistant, phone assistant, voice agent,
     "AI Agents", "the AI" or "she". The business's own name for it (for example "Ava") stays. The admin menu item
     "AI Agents" is "AI receptionists" (its page key too).
  Also: US spelling and one term per concept (canceled, inquiry, on call schedule), sentence case for headings and
  buttons, no hyphens (the dash checker now also catches "6-digit" and JSX text on lines of its own), commas
  instead of middle dots in lines joining facts, one plain line for "not available yet" notices, and no raw server
  errors on screen. The rules are the Writing guide in `docs/DESIGN_SYSTEM.md`. Built in the
  `claude/app-wording-cleanup` pull request, frontend and email catalogue wording only; not deployed.
- **Writing and notifications (owner, 14 Nov 2026):** no dashes or hyphens anywhere people read text (screens,
  emails, texts, notifications, the AI receptionist); notifications were creative but professional (plain on 27 Nov 2026, playful again from 28 Nov 2026, above) and use each
  business's own words. Rules in `docs/DESIGN_SYSTEM.md` (Writing; Notifications); checked by `npm run lint`.
  Part 2 (15 Nov 2026): the database (`sql/zella_writing_cleanup.sql`, applied 15 Nov 2026) and the edge function
  labels (`staff-invite` deployed 15 Nov 2026; `owner-provision-business` deployed 16 Nov 2026). Left on purpose: n8n
  workflow and node names and internal reason codes (only admins see them in n8n; renaming means a re-import).
  The industry "E-commerce" is shown as "Ecommerce".

- **One list of audit actions, alert kinds and permissions (PLT-08, 16 Nov 2026):** they live in
  `web/supabase/functions/_shared/catalog.json`. `tests/catalog/drift_test.mjs` runs in `npm run lint` and fails when SQL,
  an edge function module, n8n or the web app uses a name that isn't listed, or a listed name is no longer used. It
  runs locally only: the one GitHub Actions workflow is the model name check below. The Audit logs page already reads
  its labels from the list first (`catalog.audit_actions`, falling back to `actionLabel`); pages that still call `web/src/ownerFormat.js`'s
  `ACTION_LABELS` directly move to the list next (PLT-08 part 2).

- **Model name check on every pull request (REL-11, owner request, 5 Dec 2026):** `.github/workflows/model-names.yml`
  runs `scripts/check-model-names.mjs` (tested by `scripts/check-model-names.test.mjs`, node only, no dependencies). It
  checks only what a pull request adds: added lines in every file, commit messages, and the title and body. The names it
  knows (`MODEL_NAME_PATTERNS`): the vendor's own family names after "Claude", GPT of every version and the chat
  product's name, the "o" reasoning series written as a model (with a suffix or after the company's name; a bare "o1"
  is also a diagram node, so it passes), and the Google and Meta families (CodeAnt on #279). Plain
  "Claude", "Claude Code", claude.ai and claude.com links and the trailer `Co-Authored-By: Claude <noreply@anthropic.com>`
  pass. Commit messages dated before 6 Dec 2026 00:00 UTC only warn, so open pull requests are not blocked by history
  that can't be rewritten (no force-push); squash merge keeps those trailers out of main. No path is allowed yet
  (`ALLOWED_PATHS` is empty): model ids already sit in settings defaults and applied migrations, kept as history (D-191),
  and in one test that asserts no message names a model (60 hits on 26 lines in 10 files on main f2dfd3b6, 8 Dec 2026;
  85 hits on 50 lines in 27 files on 5 Dec), and a pull request that adds such a line again fails until the owner approves allow-list
  entries or a fix (open decision, listed in that pull request). It is the first GitHub Actions workflow in the
  repository. Making it a required check is a branch protection setting only the owner changes.
  Limits a reviewer should know: a commit's date is set by whoever commits, so a backdated new commit only warns (the
  warning is still shown on the pull request); and the workflow runs on `pull_request_target`, so GitHub runs the
  base branch's copy of the workflow and the job runs the base branch's `scripts/check-model-names.mjs` (CodeAnt
  round 5 on #279: on `pull_request` a pull request's own copy of the workflow runs, so it could delete the check's
  steps and still pass). That event runs with the base repository's token, so the pull request is data only: the base
  is checked out as the code that runs (`base/`), the pull request's head into its own folder (`pr/`), and nothing
  from `pr/` is installed or run (no npm, no tests, no script of its own); the base checker reads `git diff
  base...head` there, read with `--text --no-textconv` so the pull request's own `.gitattributes` (`* -diff`, a diff
  driver) or a NUL byte can't turn its added lines into "Binary files differ" (reviewer P2 on #279); neither checkout keeps credentials and the token is read only (`contents: read`). The checker's
  own tests run locally and in review, not in this job. With no checker on the base branch the job fails, never
  running the pull request's. The pull request that adds the workflow (#279) gets no run of its own, since its base
  has none yet. The check still holds only once branch protection on `main` requires it: the owner sets that, and a
  change to the workflow is then
  merged only after the owner reviews it. A name split over two added lines is found for GPT too ("GPT-" at the end of
  one line), and the claude.ai and claude.com mask is anchored on the host, so a host such as notclaude.com is checked.
  Each commit message is read whole, the body is checked whole, and added lines next to each other in a file are
  checked together, so a name split over two lines still fails; so is an added line with the unchanged lines next to it
  (the diff is read with 2 lines of context), so a name the pull request completes against an old line fails too, while
  a name wholly in unchanged lines isn't reported (CodeAnt nitpick on #279).
  Decided by the owner (20 Dec 2026, "Remove it"): no co-author line naming Claude or Anthropic in any commit.
  `checkCoAuthors` refuses one in a commit dated from 21 Dec 2026 (`COAUTHOR_CUTOFF`); older commits only warn,
  because pushed history can't be rewritten (REL-6). Sessions end commits with their `Claude-Session:` line only.

- **Incident updates never notify businesses by default (OPS-12, 16 Nov 2026, recommended default taken):** an update
  is internal unless the admin ticks Tell all active businesses (`p_notify`, false by default, in
  `zella_incident_post_update`). Incidents don't record which businesses they affect, so a notice goes to every active
  business. Editing an open incident notifies nobody. Showing updates on the public status page is not built yet
  (`zella_public_status` is unchanged).

- **Fresh code for admin access changes (ACC-19, 16 Nov 2026, recommended default taken):** adding an admin and changing
  an admin's role or access need an authenticator code entered in the last 5 minutes (`FRESH_CODE_MAX_AGE_SECONDS` in
  `owner-provision-business/mfa_gate.ts`, read from the token's amr). No second owner approval while there are only
  two owners. `roles_save` gets the check after the open admin polish changes to Settings > Platform roles merge.
  It only means something once two step sign in for admins (ACC-01) is live.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:a03990a652ffac15bb47e61e70abd2b18c959205e91fbbde8d165ad197e06d6f -->

- **Admins' own security changes go through the server (ACC-30, 16 Nov 2026):** `me_mfa_added`, `me_mfa_remove` and
  `me_password_change` in `owner-provision-business/access.ts`, audited. The password change uses the server key, which
  skips Supabase Auth's "reauthenticate first" step; a code entered in the last 5 minutes (ACC-19) is the
  reauthentication instead. Removing the last authenticator is refused on the server too (ACC-01). The first
  authenticator set up at sign in is recorded from `web/src/mfa.js`, best effort (the factor is already on).

- **Additional admin authenticators require a fresh code from an existing one (ACC-19, ACC-30):** Rollout is pending.
  Apply `sql/zella_admin_sessions.sql` if needed, then `sql/zella_admin_mfa_enrollment.sql`, deploy the Edge Function,
  and release the updated web app. Confirm the deployed Auth database role and verify the guarded flows in staging
  first. The migration does not identify factors that were already verified; review those factors and revoke
  suspicious sessions before relying on the new control.

<!-- /coderabbit-ai-generated:v1 -->

- **Refused admin calls are security events (ACC-15, 16 Nov 2026, defaults taken):** `security.admin_refused` with ip
  and user agent at the three refusal points (not an admin, two step sign in, permission), capped by
  `REFUSAL_LIMIT` (5 per person and reason in 10 minutes, `owner-provision-business/access.ts`). Not recorded: calls with
  no signed in person (401; Supabase Auth logs those) and FRESH_CODE_REQUIRED (an ordinary step, not a refusal).
  Shown on Users & access; the Settings Security overview card gets the count after the open admin polish merges
  (`security_overview` already returns `refusals24h`).

- **Audit log export (ACC-12, 16 Nov 2026, recommended default taken):** `audit.view` and the Zella Voice owner or super
  admin role (`AUDIT_EXPORT_ROLES` in `owner-provision-business/access.ts`), because the file holds addresses and browsers;
  at most 10,000 entries per file (`AUDIT_EXPORT_MAX_ROWS`); every export is audited as `audit.exported` with its filters
  and row count. The audit page's filter uses the key `auditAction`, since `action` names the function's own action.

- **Support business hours (OPS-25, 16 Nov 2026, recommended default taken):** Monday to Friday 9:00 to 17:00
  America/New_York, first reply goal 4 business hours, stored as `platform_settings.support_business_hours`
  (`SUPPORT_HOURS_DEFAULT` in `owner-provision-business/access.ts` until it is set). It has no editor yet: the
  platform settings allowlist belongs to another lane. Replies notify the business in the app only (never email or
  text, `delivery_status` skipped).

- **Owner onboarding defaults (16 Nov 2026, taken at the recommended answers until the owner decides; one server
  constant, `zella_onboarding_rules()` in `sql/zella_owner_onboarding.sql`):** identity by manual upload, checked by
  Zella Voice in Verification, with a provider neutral receiver ready for Persona and off (`identity_provider` = `none`);
  the owner accepts the plan Zella Voice set, no switching (`accept_only`); a confirmed payment before going live
  (`pay_before_live`); after a failed check the owner tries again, and after 2 failed checks Zella Voice reviews it by
  hand (`retry_then_review`, `identity_attempts` = 2). Only Zella Voice admins with `businesses.view` and the
  business's owner can read the progress; other team members can't. The owner's calls are database functions (the
  rules live in the database, NN-6); only the document upload is an edge function, because it needs the server key.

- **Reference fixture (UI-35, owner, 16 Nov 2026):** local test databases may hold production CONFIGURATION, never
  customer data: `tests/fixtures/reference_config.sql` (industries, modules, configurations, automation defaults,
  platform templates, platform settings), copied read only by `tests/fixtures/export_reference.mjs`, which refuses
  anything off its allowlist. Left out: business rows, template authors (`created_by`), settings ending in `_url`,
  sender address and number, `vapi_` settings and model settings. Every `_live` switch and `n8n_dispatch_enabled` is
  off in it. Loaded only by `tests/fixtures/load_reference.sh` (isolated server only); checked by `tests/fixtures/run.sh`.

- **Unsubscribe link limits (G-7, 14 Nov 2026):** limits are per link only, never platform-wide or per address (a burst
  of genuine opt-outs after a big email must never be refused), and the limit never stops an opt-out.

- **Billing policy decided on 12 Nov 2026** (D-34 payment provider, now Stripe since 13 Nov 2026 because Zella Voice is a Wyoming LLC; D-41 policy, D-25 no pause): full text in
  `docs/ARCHITECTURE.md` §17. ~~Every plan is customised per business, with no preset prices or values (Base or Pro
  labels); standard published plans come later~~ **replaced on 4 Dec 2026:** ready plans Core, Nova and Apex from the
  price list v11, Custom by approval (§17.0); 5-day trial (20 min, 5 texts, 5 emails, card at start); fixed pack
  prices. Allowances refresh each billing month: on monthly plans once that month's charge succeeds, on yearly plans (charged once a year, D-46) every month of the paid year with no monthly charge; unused minutes roll over for one month, capped at 20% of the plan's minutes; ~~and 20% of each minutes pack's size (D-42, 13 Nov 2026)~~ replaced by P9 (2 Dec 2026): every pack lasts 90 days from purchase and never rolls over. At 100% of texts or emails only appointment confirmations and reminders continue, within an unbilled 5% buffer (D-43). At 100% of minutes the owner picks stop, auto-reload or pay as you go at the business's own per-minute rate (D-44). Open billing decisions: D-45 to D-51. Plans, balances, usage counting and the billing pages are built and tested on the isolated database but **not applied or deployed** (PR #59); payment collection (Stripe) is **not built**, and nothing is charged; real charges need the owner's
  approval. Never invent a price that isn't in §17.
- United States only at launch (D-14). Lower-risk industries first; regulated industries after legal review (D-20).
- Businesses are created by the Zella Voice team or sign themselves up in the app or on the website (D-06 replaced on
  4 Dec 2026, `BIZ-9`, REQ-LC-03). No demo data in production.
- Call recording is off until legal review. Retention: recordings and transcripts 90 days (owner, 18 Nov 2026,
  architecture §23.1c; the earlier proposal was recordings 30 days), message bodies 2 years, audit logs 7 years
  (D-13, D-27).
- Lead and missed-call AI calls: 2 attempts, 2–3 hours apart, one message after each (D-01, D-02, D-12).
- Call transcripts: managers and above; staff only if the owner allows; never in sensitive industries (M-4).
- **AI testing (AI-TESTING, recommended default taken 16 Nov 2026, owner can change):** a failing evaluation is a warning
  only and never blocks going live. A business passes with at least 3 test questions (`ZELLA_EVAL_MIN_CASES`), all
  passing. Showing the warning on the go live checklist belongs to the Business detail job (BIZ-12).
- **Sensitive industries (CFG-05, recommended default taken 16 Nov 2026, owner can change):** stored as
  `industries.sensitive`. Only a Zella Voice owner may change it (`SENSITIVE_ROLE` in config.ts), with a reason, audited;
  turning it off needs a typed confirmation because staff may then read transcripts. A new industry starts sensitive.
  The seed equals today's list (7 slugs); check it against the reference configuration once UI-35 is decided.
- **Plans page permissions (CFG-19, default taken 16 Nov 2026, owner can change):** each kind of plan keeps the one
  permission its server path already checks: the shared fallback plans need `plans.manage` (plan_save and
  plan_entitlements_save), each business's own plan needs `billing.manage` (zella_admin_plan_save, REQ-BIL-10), and
  reading needs `billing.view`. The page hides each editor without its permission.
- **Connected, answering and live (COM-01, defaults taken 16 Nov 2026, owner can change):** one definition in SQL
  (`sql/zella_connection_state.sql`, `docs/PRODUCT.md` §9.1). Answering is a served call in the last 7 days and is shown
  on its own, never folded into live; live needs an active business, the receptionist switched on and an active number
  linked to Vapi. Email is "not tracked". Real values still need an owner approved read only count in production.
- **Industry modules (CFG-01, recommended default taken 16 Nov 2026, owner can change):** switching an industry's module
  off stays a kill switch: it removes the module at once from every business in that industry that has it on
  (`zella_module_on` needs the module offered). The admin sees "N businesses lose X" and gives a reason first; the server
  refuses an unconfirmed switch off (`industry_save` `confirmOff`). While `LEGACY_SWITCH_OFF_ALLOWED` (config.ts) is true
  an older web app that sends no confirmation still works and the audit row says so; set it false once the new web app
  is live. Deactivating an industry (CFG-08) only stops it being offered for new businesses.

- **Scheduled job intent (PLT-07, 16 Nov 2026, default the owner can change):** every go live job (zella_dispatch,
  the every 5, every 15, hourly, daily and weekly jobs, zella_cron_cleanup, zella_platform_emails, zella_spam_hourly)
  is recorded as "Deliberately off until go live" by `sql/zella_job_intent.sql`. Intents live in their own table;
  recording one needs `platform.configure` and a reason and is audited. An intent is a record, never a switch: no
  lane or page switches a job, which stays the owner's live switch. zella_usage_thresholds and zella_billing_reconcile
  (on in production) have no intent recorded, so the page shows them as plain On.

- **n8n answers (OPS-17, 16 Nov 2026, default the owner can change):** a 401 or 403 from n8n (wrong secret) is one
  urgent `n8n_dispatch_refused` alert for every workflow; a 404 (workflow not published) is a warning per workflow; a
  later 2xx resolves them. The dispatcher reads pg_net's answer on its next run and never waits for it.

- **Go live checklist (UI-23, 16 Nov 2026):** one list on Platform operations. The server secret list lives in
  `owner-provision-business/ops.ts` (`SERVER_SECRETS`), shared by Operations' Services and the checklist; add a new
  secret there. The jobs and email triggers are read by the signed in admin (database functions), the secrets by the
  function; a part that doesn't load reads "Not checked", never "Ready".

- **n8n's own status (AUTO-N8N-STATUS, 16 Nov 2026):** read on the server (`owner-provision-business` `n8n_status`,
  `n8n.ts`) with `N8N_API_KEY` and `N8N_API_URL` (https only) as Supabase secrets; read only, the key never leaves the
  server. Built and tested against a stub; it shows "Not connected yet" until the owner creates the key in n8n and
  sets both secrets.

- **Voice alerts (UI-14, COM-09, 16 Nov 2026, defaults the owner can change):** missed call alert at 5 or more
  inbound calls in 24 hours with 25% or more missed, warning (named constants in `zella_admin_voice_alerts`); a
  refused Vapi request in the last hour is a warning. voice-rules counts refusals (type, reason, header names only)
  without waiting; its deploy is the live call path and needs its own approval, after the "Fix Vapi call auth" work.

- **Alert rules (SET-ALERT-RULES, 16 Nov 2026, the owner decision's safety default):** urgent alerts can't be switched
  off or lowered, only rerouted, and a quiet window or repeat interval never holds them back. Protected kinds:
  service_incident, scheduler_failed, provider_down, integration_disconnected, tenant_leak, plus anything raised as
  urgent. `sql/zella_run_all.sql` re-creates the old `zella_platform_alert` (line 1519): never re-run it after
  `sql/zella_alert_rules.sql`, or apply that file again.
- **Owner decisions of 16 Nov 2026** (architecture §23.1a, and where each requirement lives):
  1. **Growth page (REQ-ADM-18, ACC-36): later**, not before launch. `growth.manage` doesn't exist yet and is not
     listed as an existing permission (`docs/PRODUCT.md`).
  2. **One platform wide default receptionist script (AI-GLOBAL-PROMPT): later.** Each business keeps its own script.
  3. **Weekly platform summary report for admins: yes**, being built in `claude/weekly-admin-report`.
  4. **Billing emails: build now**, held (nothing queued or sent) until Stripe and email are both live (architecture
     §14.4, `docs/BILLING_EMAILS.md`).
  5. **Audit history is never deleted with a business (ACC-10):** `audit_logs` keeps its rows with `business_id` set to
     null, and the row recording the deletion keeps the business id and name (architecture §7, §20, §29). Needs a
     migration (today the foreign key cascades); not built yet.
  6. **Production configuration, never customer data, may be copied read only into test fixtures**, through an
     allowlist of tables and columns (UI-35, architecture §21).
  7. **Pay before go live applies only once Stripe is live**; until then the go live gate doesn't wait for payment
     (REQ-LC-14, REQ-BIL-29).
  8. **No public API, API keys or outgoing webhooks:** already recorded in PR #91 (the bullet below, architecture §36).

- **No public API or outgoing webhooks (owner, 16 Nov 2026):** businesses get the Zella Voice CRM and the connections
  Zella Voice builds, nothing more. Don't build API keys, `/api/v1` endpoints or outgoing webhooks (architecture §36,
  REQ-API-01 to 04, Settings API management and Webhooks). A read only log of incoming provider events for admins is
  still fine.

- **Weekly platform report (owner, 16 Nov 2026):** one weekly summary of the whole platform for Zella Voice admins,
  readable with `reports.view` (owner and super admins by default). The bell alert and the email digest only say it is
  ready, never the figures, because every admin sees the bell and gets the digest. Built, not applied
  (`sql/zella_weekly_platform_report.sql`); runs once `zella_jobs_weekly` is on. Found while building it:
  `zella_check_business_moments` is in the hourly list but not in `zella_run_scheduled_job`'s allowed list, so the
  hourly job would return not_allowed for it. Fixed by `sql/zella_business_moments_job.sql` (built, not applied;
  apply it after the weekly report file).
- **Member support from the Business page (lane E review, 19 Nov 2026, defaults the owner can change):** a two step
  reset is refused for someone who also belongs to another business, because an authenticator protects the person's
  sign in everywhere, not one membership. Deactivate, Reactivate and Cancel invitation run in one database step each
  (`sql/zella_business_member_admin.sql`, built, not applied) and only from what the page showed; until that file is
  applied they answer that the database update is needed. Pack grants by RPC rely on `sql/zella_admin_mfa.sql` (lane A)
  for two step sign in in the database: apply it before the pack grant page is used.
- **Change a member's role from the admin business page (#169 rebuild R7; D-115, owner, 5 Dec 2026):** admin, manager,
  staff and viewer only; owners are made and changed only by ownership transfer (G4). `zella_admin_member_set_role`
  (server only, `businesses.manage` checked again, a reason, from the role the page showed, audited
  `member.role_changed`; `sql/zella_admin_member_role.sql`, built, not applied). Raising a role needs the pop-up's
  check box; the edge refuses a raise without `raiseChecked: true` (`SEC-18`). One role list with each role's line:
  `copy/labels.js` `MEMBER_ROLES` ("Viewer", not "View only", in both apps). Member rows: one `.sm` Change role plus the
  `more_horiz` menu (`ManageMenu icon`); the only active owner's row says "Only owner". Owner answers (5 Dec 2026): L1 always notify the
  business's owners in the app (kind `member_role_changed_by_zella_voice`); L2 at most Manager from the admin path
  and never an Admin moved down (`ADMIN_OWNER_ONLY`, REQ-LC-06, D-173, replaces D-115 here). `OPEN_INVITATION` refuses a change a pending invitation would undo.
- **Staff invitations from the admin business page (#169 rebuild R8; D-113, D-115, D-145, D-150, D-151, D-173, owner,
  5 Dec 2026):** manager, staff or viewer only (D-173: only the business owner makes someone an Admin,
  `ADMIN_OWNER_ONLY`); `zella_admin_staff_invite`, `zella_admin_staff_invite_resend`, `zella_admin_staff_invite_cancel` and the
  finalizer `zella_admin_staff_invite_finalize` (all server only, `businesses.manage` checked again, a reason, audited
  without the email address, the audit rows say only `reason_given`: the reason text is in `staff_invitation_admin_reasons`,
  which business members can't read; Zella Voice staff with `audit.view` read it through
  `zella_admin_staff_invitation_reasons`, TEN-9, as #287 does); never someone already an owner or Admin of the business, whatever their status (`MEMBER_ROLE_PROTECTED`, checked
  again by the finalizer and when an admin page invitation is accepted, D-115, D-173); Send again is one staff-invite request (`asPlatformAdmin`, `resend`, a reason): its reopening runs in
  `zella_admin_staff_invite_resend` right before the email, so a switch turned off before it changes nothing (D-199 and
  D-187 on the admin path; `INVITE_EMAILS_OFF`, no dry run recorded); the switch is read once more, recording nothing,
  right before Auth, so an email never goes out while it is off (the step is the dispatch boundary: a switch-off before
  it changes nothing, D-187; after it the reopening stays and the invitation shows saved, not emailed); the business app's limits (the plan's seats checked again when a failed or expired invitation is sent again, and
  Cancel refuses a canceled business like Send again); the unique index `business_invitations_one_open_staff` (one
  open staff invitation per business and email, for the business app's writes too); staff-invite's
  `asPlatformAdmin` mode sends only through `zella_invite_email_gate`, and never an Admin invitation the business app made
  (`ADMIN_OWNER_ONLY` before any email; the finalizer refuses it too, D-173); each active owner gets one in-app notice
  (D-151: "A Zella Voice admin invited a new {role}. Open Team access to see who."; the notice doesn't repeat the
  reason, which is kept in the audit row), and "joined your team" goes to each active owner when the invitation came from the admin page (its
  `staff_invited` audit row, by `platform_admin`) or the inviter isn't on the team (`sql/zella_staff_joined_owners.sql`;
  before, it went to the Zella Voice admin). The CRM's Team page reads the unique index's refusal as "already has an
  invitation waiting", never as SQL (`SEC-14`). One name for the action:
  "Send again" (docs/DESIGN_SYSTEM.md). D-150: invite and Send again refuse `PAUSED_FOR_PAYMENT` while the payment stop is enforced (a dry run is recorded), and the R8 files refuse to apply (`PAYMENT_STOP_MISSING`) until `sql/zella_payment_stop.sql` (#671) is applied. The admin path's staff-invite emails only an invitation made on the admin page (its `staff_invited` audit row by `platform_admin`; else `NOT_ADMIN_INVITATION`, and the admin finalizer checks it again) and only a pending one (just saved or reopened by the database, which holds the 10 minute wait and the limits; anything else is `RESEND_NEEDED`), asks whether the person is an owner or Admin of the business, whatever their status, before any email (`MEMBER_ROLE_PROTECTED`), and asks the payment stop again right before Auth (`PAUSED_FOR_PAYMENT`; unreadable: `PAYMENT_STOP_UNKNOWN`, nothing sent). Send again holds the business row before its seat check, and the seat check every invitation insert runs (`zella_team_capacity_trg`, the business app included) holds it too, so every writer takes a business's seats one at a time. The admin invite and Send again take the shared invitation counters before the business row, the business app's order, so the two paths can't deadlock. Send again refuses an Admin invitation the business app made (`ADMIN_OWNER_ONLY`, D-173), changing nothing. The seat line in the invite
  pop-up waits for #688 (R5). Built, not applied.
- **Admin Business page reads (lane E defaults, 16 Nov 2026, owner can change):** the Activity list and who did each
  action go only to admins with `audit.view` (BIZ-04); caller numbers and connection account details are masked by
  default with the `zella_admin_mask` rule (`mask.ts`), the Spam page keeps its older rule for now (BIZ-22). The
  permission set comes from `adminPermissions` in `owner-provision-business/detail.ts`, the same answer `me_admin` gives.

- **Business size goes through the admin function (BIZ-08, 16 Nov 2026):** `business_size_save` (businesses.manage).
  Until EXECUTE on `zella_set_business_size` is revoked from signed in users (deferred: after
  `sql/zella_admin_permissions.sql` is applied or dropped, whose version guard covers that function), an owner or
  super admin can still call the old RPC by hand from a browser, skipping the two step check.

- **Admin audit rows record before and after (BIZ-17, lane E default, 16 Nov 2026):** a failed audit write alerts
  (`audit_write_failed`, urgent) and warns the admin; it does not fail the action. Failing closed for suspend and
  cancel would need the audit row written first inside the handler (the dispatcher writes it after the action has
  committed); not built, the database trigger already records those changes. COM-04 confirmed from the function
  definitions: a receptionist edit reaches the next call (`zella_assistant_for_call` reads the live configuration);
  the audit row records `config_hash` before and after.

- **Automations' live rule is behind a switch (BIZ-07, 16 Nov 2026):** `ZELLA_AUTOMATIONS_START_ON_SAVE=on` (an
  edge function secret) makes an automation turned on for a live business start at once (real messages), because
  every deploy is cut from main and production's four businesses are all `onboarding_status` active. Off by default:
  saves behave as before. No backfill of automations already left paused on live businesses (owner decision).
- **Deleting a draft business (Lane B, BIZ-13a, 16 Nov 2026):** only a Zella Voice owner or super admin, with the
  name typed and a reason, and only a business that never finished setup and has no calls, numbers, billing or
  accepted owner. Audit history is never deleted with a business (ACC-10, owner decision, 16 Nov 2026):
  audit_logs.business_id is SET NULL, and the deletion entry keeps the business id and name.

- **Abandoned drafts (Lane B, BIZ-13b, D-30 recommended default, 16 Nov 2026):** a draft with no change for 30 days
  (`draft_abandon_days`, 7 to 365) is marked Abandoned and alerted once ever; nothing is deleted automatically. The
  alert is raised when Business onboarding is opened (no scheduled job for it yet).

- **Missing documents (Lane B, UI-11, 16 Nov 2026):** live businesses without documents are listed too (Live without
  documents); Request documents is allowed once per business per 24 hours, read from the last audit entry. Defaults,
  owner can change.

- **Provisioning steps (Lane B, SET-ONB-RETRY part 1, 16 Nov 2026):** every setup save is recorded through
  zella_track_provisioning. A deliberate refusal (bad input, or setup can't finish yet) is not a failed step and
  raises no alert; only an unexpected error or a failed invitation email is.

- **Setup step retry (Lane B, SET-ONB-RETRY part 2, 16 Nov 2026):** only modules, the receptionist and automations
  are retried, by Retry step or by the timed job zella_provisioning_retry (off until the owner switches it on, at most 3
  tries each). The invitation email and provider steps are never retried on their own. Default, owner can change.

- **Whole business export (Lane B, SET-DL-EXPORT, 16 Nov 2026):** an admin requests, a Zella Voice owner other than the
  requester approves, downloadable for 7 days through signed links that end with it, by the requester or an owner.
  Never in an export: secret tables and columns, recording links, and transcripts in sensitive industries. Default,
  owner can change. (Transcripts and recordings replaced by D-84, and who gets the download by D-88, 4 Dec 2026.)

- **AI model name kept out of business exports (D-96, 5 Dec 2026; the export gap listed in draft PR #281):** fixed by
  `sql/zella_export_no_model.sql` (pull request "Keep the AI model name out of business exports"; built, not applied,
  needs the owner's approval). `zella_export_platform_only(table)` is the one place that names the platform only
  columns an export withholds: `call_insights.model`, and the platform diagnostics that quote the model settings,
  `assistant_deliveries.problems` and `agent_config_versions.sync_error`; and for tables added later, any column named
  model (or models) as a whole snake_case word anywhere in it, fail closed (CodeAnt Major on #283, 9 Dec 2026: a later
  `call_intel_model` would have escaped a list of exact names; a business's own `car_model` column would be withheld
  too, and none exists in an exported table), `ai_provider`, `*_ai_provider`, or with llm as a word. The stored rows don't change. The file refuses while an
  export is running or paused with copies taken under the old rule (`EXPORT_RUNNING`), and while a ready export the old
  exporter made can still be downloaded (`EXPORT_READY`; its 7 days end it, plus 10 minutes: a download signs its links
  for the time its export had left when it read it, so a link signed in the last moments outlasts the export by as long
  as that call took, at most 400 seconds; CodeAnt on #283, 9 Dec 2026), so no export made under the old rule can be
  downloaded after the apply; the rollback refuses a running or paused export too, and runs the archived exporter only
  when it is production's, whole (8 Dec 2026, CodeAnt).
  The test claims its template name whether or not it exists, records and drops the databases a failed build made,
  and fails when it can't drop a database it made (`tests/export_no_model/claim_test.sh`; 8 Dec 2026, CodeAnt nitpick).
  Its cleanup now uses the shared inline name claim: it drops a database only while it still holds the claim on the
  name and only when the name has the OID it recorded; a database replaced under the name is kept and fails the run,
  and a stale template passed in `ZPG_TEMPLATE` is refused, never rebuilt (8 Dec 2026, CodeAnt on #283).
  The export's manifest (`left_out`, written by the `business-export` worker) names the platform only columns too,
  deployed after the file (8 Dec 2026, CodeAnt nitpick on #283).
  Order: apply it before `sql/zella_erase_customer_export_copies.sql` (pull request #692), which changes
  `zella_export_rows` again and accepts this file's version, while this file accepts only production's; #692's
  rollback runs before this file's.
  Still open for D-96 (not fixed here): members can read `agent_config_versions.sync_error` (the table) and, through
  `zella_assistant_delivery_status`, `assistant_deliveries.problems`; that text can quote the voice model setting when the
  receptionist can't be served. Closed by `sql/zella_receptionist_problem_privacy.sql` (D-107, pull request #291).

- **Export worker limit (Lane B, 16 Nov 2026; changed in review 19 Nov 2026):** each worker run has about 2 minutes. A run
  that runs out pauses the job (zella_export_pause): it saves where it stopped, page by page, and isn't counted as a try,
  so a large business takes as many runs as it needs; only failures and runs that stop answering count toward the 3.
  Each export also has its own file list, taken once, so files removed or added later never shift it.

- **Spanish template versions aren't sent yet (Lane B review, 19 Nov 2026):** every sender asks zella_resolve_template
  for en-US, so a Spanish version made on Messaging, Templates is kept but not used. Answered by the owner on 7 Dec
  2026 (D-251): templates are not to be chosen per language and no business language setting is to be built; the system
  is to follow the customer's language (not built yet). The page's "waiting on the owner" wording needs a mock-up before it changes (D-227).

- **Held emails to businesses (Lane B, 16 Nov 2026):** an email held after 5 tries is released (back to queued, tries
  reset) or discarded by an admin with comms.manage and a reason. A discard ends as `failed`, which only a discard
  writes, shown as Discarded; the sender never marks an email failed (it holds it). Default, owner can change.

- **Template versions (Lane B, UI-20, 16 Nov 2026):** Create only makes an industry or Spanish version of a key that
  already has a platform version (no sender uses a brand new key); Retire only archives such overrides. Default,
  owner can change.

- **Contact lookup privacy (Lane B, COM-29, 16 Nov 2026):** comms.manage only, one business, at least 4 digits or a
  full email, a reason, masked results (last 4 digits), every lookup audited. Default, owner can change.

- **CodeRabbit review routine (owner, 17 Nov 2026; replaced 5 Dec 2026 by CodeAnt AI, D-122):** CodeRabbit reviews a PR in full once, when it opens. Later
  pushes (merges of main, fixes) are reviewed only when someone comments `@coderabbitai review`, and the author must
  request that review on the final head before merging: no PR merges without a CodeRabbit success on its final changes.
  `docs/BACKEND_SCHEMA.md` is not reviewed, because it is generated; it shows only what is live and is regenerated with
  `docs/generators/backend_schema.py` from an isolated copy when a migration is applied to production (owner, 4 Dec 2026). Reason: the review allowance per hour is shared by every PR
  from the one account. Draft PRs get no review when they open (`drafts: false`): when a draft is marked ready for review, comment
  `@coderabbitai review` to start the first review.
- **Number orders (VOICE-PROVIDERS, built 16 Nov 2026, not deployed):** every Telnyx or Vapi purchase or release is an
  order an admin with `telephony.manage` asks for and a Zella Voice owner **who didn't ask** approves (an owner's own
  request needs another owner); the approver's click places it once (claim), and a lost answer is "Check at Telnyx",
  never retried. Bought numbers are added to Vapi but not assigned to a business: that stays the audited Assign step.
  Off until the owner adds `TELNYX_API_KEY`, `VAPI_API_KEY` (and optionally `VAPI_TELNYX_CREDENTIAL_ID`,
  `TELNYX_CONNECTION_ID`, `TELNYX_MESSAGING_PROFILE_ID`) and sets `number_orders_enabled` to true. The Telnyx and Vapi
  request shapes follow their public API docs and are proven only against local fakes; confirm them with a sandbox key.

- **Recording policy (SET-RECORDING-POLICY, built 16 Nov 2026, not deployed):** off for every business. A business can
  be switched on only after a Zella Voice owner records `recording_legal_approved` with the caller disclosure line
  (`recording_disclosure_text`, empty until legal provides it); those two settings can't be changed any other way.
  Not connected to the live call path: today Zella Voice's assistant config doesn't set Vapi's recording option at
  all, so Vapi's own default and dashboard settings decide whether calls are recorded. Making voice-rules send
  recording off (or the policy) is a call path change that needs its own approval.

- **Retention (SET-RETENTION, BIZ-18b, built 16 Nov 2026, not deployed):** each kind of data has its own period, set to
  the architecture's proposal and marked pending legal review (recordings 30 days, transcripts 90, message words 2
  years, audit logs 7 years, replaced verification copies 30 days, owner identity files 90 days after verification,
  a cancelled business's documents and the business itself 30 days after cancellation, never before its
  `retention_until`, which still uses `retention_days`, 90 today). The dry run lists what is past its period and
  deletes nothing. Legal holds keep a business out of every list and make it undeletable. Defaults taken: placing a
  hold needs security.manage, releasing one needs a Zella Voice owner; message bodies are redacted, not deleted.

- **Purge runs (built 16 Nov 2026, not deployed):** a run removes only the rows listed when it was asked for, after
  two different people approve (one a Zella Voice owner) and one of them types "PURGE <rows>", with
  `retention_purge_enabled` on and the period legally approved. Lesson: emptying a call's transcript makes
  `zella_call_integrity` re-mark a short old call as missed and start a missed call callback, so a purged transcript
  is replaced by "Removed under the retention policy." instead. Defaults taken: at most 1000 rows per run; the second
  person needs security.manage (or is another owner). Recordings at Vapi are not deleted (provider copy, needs Vapi).

- **Business purge (BIZ-13d, built 16 Nov 2026, not deployed):** a cancelled business is deleted only by an approved
  purge run (one approval from a Zella Voice owner who did not ask; owner decision 4 Dec 2026, sql/zella_partner_equal_owner.sql), after a recorded final export offer at least 14 days old (default
  taken), with its name typed and purges switched on. It waits for: legal approval of the cancelled business period,
  lane B's `zella_draft_delete.sql` and the owner's ACC-10 decision (`audit_logs.business_id` to ON DELETE SET NULL, so
  its audit history survives; lane B keeps it CASCADE until then), and the whole business export (B8, B9)
  for the offer. Refused while it has payment or billing records: how long those are kept after deletion is an owner
  and legal decision not taken. Provider copies: numbers must be released first; deleting Vapi assistants or call
  recordings at Vapi isn't built. (9 Dec 2026, D-276: `sql/zella_provider_deletions_assistant.sql`, built, not applied,
  lets the deletion queue hold `object_kind = 'assistant'` and reason `orphan`; no worker sends one yet.)
- **CodeRabbit review routine (owner, 17 Nov 2026; replaced 5 Dec 2026 by CodeAnt AI, D-122):** CodeRabbit reviews a PR in full once, when it opens. Later
  pushes (merges of main, fixes) are reviewed only when someone comments `@coderabbitai review`, and the author must
  request that review on the final head before merging: no PR merges without a CodeRabbit success on its final changes.
  `docs/BACKEND_SCHEMA.md` is not reviewed, because it is generated; it shows only what is live and is regenerated with
  `docs/generators/backend_schema.py` from an isolated copy when a migration is applied to production (owner, 4 Dec 2026). Reason: the review allowance per hour is shared by every PR
  from the one account. Draft PRs get no review when they open (`drafts: false`): when a draft is marked ready for review, comment
  `@coderabbitai review` to start the first review.
- **Time zones and reminder times (owner, 1 Dec 2026, decisions T1 to T5):** Zella Voice works across time zones.
  Each business chooses its reminder times (T1: at most 3, each from 15 minutes to 7 days before; T2: 15 and 30
  minutes stay), else its industry's default, else the platform default (REQ-MSG-30). A reminder goes only between
  07:00 and 21:00 in the customer's own time zone when the business has recorded it (`customers.timezone`), otherwise
  the business's; one that falls outside moves earlier to 20:00 (T3), and is dropped if that is before the booking.
  Reminders already waiting are recalculated when the change is applied (T4). Without a subscription, a business's
  usage month is its own calendar month in its own time zone (T5). Built in `sql/zella_customer_timezone.sql`,
  `sql/zella_reminder_times.sql` and `sql/zella_usage_month.sql`, not applied yet (owner's approval needed); the
  `COM-15` wording is proposed in `docs/admin/RULE_PROPOSALS.md` (P-2026-12-01-1), the rulebook edit is the owner's.
  Architecture REQ-MSG-30 and REQ-BIL-16a.
- **AI and phone area (owner decisions AP1 and MA1, 2 Dec 2026; built, not applied):** one admin area with seven
  views replaces AI agents, Voice & numbers and the AI and switch panels in Settings (`web/src/admin/aiphone/`). The web
  build deploys after its backend files and edge function (`docs/admin/DEPLOY_ORDER.md`). Known gaps, shown as "Not built
  yet" rather than numbers: daily charts, the call explainer, texting registration status, abuse signals. Rollout and
  number move lists have no `can_cancel`, and number orders no `can_resolve`, from the server yet; the screens use the
  server's answer once it is sent and the rule it states until then (the database refuses either way).

- **Platform AI change rollout, states only (owner decisions AA4 and AP11, 2 Dec 2026, as recorded in
  `docs/ARCHITECTURE.md` §18.5b and `sql/zella_ai_rollouts.sql`):** a platform AI change passes the evaluation set and
  the owner's (or the partner's) approval, goes to one pilot business, then to 5% of live non-regulated businesses for
  48 hours with an automatic hold on a reported regression, then needs the owner's approval again before every
  business. Built on `claude/aiphone-backend` (PR #180) as states only: no step changes a setting or a receptionist.
  There is no evaluation runner (`ai_model_eval_runs` is written only by a future runner), so approval stays blocked
  with `NEEDS_PASSING_EVAL`, and no regression monitor calls `zella_ai_rollout_report` yet. A regression reported
  after the 48 hours (while waiting for the owner) still holds it. Not applied to the database, not deployed; the
  hourly job `zella_ai_rollouts_tick` is created switched off.
- **One pop-up for the whole admin (owner decision MA3, 2 Dec 2026, the approved pop-up mock-up):** every admin
  pop-up is `Popup` (`web/src/ui/Popup.jsx`), and every confirm is `ConfirmPopup` with presets that keep each old
  dialog's rules; only the look changed (NN-6). The business CRM keeps its own pop-ups. Built on `claude/popup-system`
  (PR #182); architecture REQ-ADM-22, design system "Pop-ups". Recorded here 3 Dec 2026.
- **Onboarding add-on packs last 90 days (owner-approved fix, 4 Dec 2026, PR #230):** packs ticked at the onboarding
  Pay step end 90 days after purchase and never roll over, like every other pack (P9 on D-42).
  `zella_billing_checkout_addons_grant` records `purchased_at` plus 90 days (`sql/zella_onboarding_pack_90_days.sql`,
  built, not applied). It refuses until `sql/zella_pack_90_days.sql` is applied, so a 90-day end is never recorded
  without the carry into the next month. Order in `docs/admin/DEPLOY_ORDER.md`.
- **Pack refund window (owner decision, 4 Dec 2026):** a pack is refundable only if unused and within 24 hours of
  purchase with no work started (was 14 days). Recorded in `docs/PAYMENTS_ARCHITECTURE.md` (the `pack_purchases` row).
  Not built yet: refund eligibility in `sql/zella_stripe_refunds.sql` still uses 14 days.

- **D-129, reminder emails and texts retry like follow ups (owner, 5 Dec 2026):** "whatever CodeAnt is finding, fix it"
  (CodeAnt issue #334). A reminder email or text the provider refuses for a rate limit (429) is recorded as "Rate limited (429);
  trying again later." and waits 30 minutes before its next try; no answer is recorded as "No answer from the provider
  (timed out); trying again later."; any other refusal keeps its wording and the usual 10 minute wait. (The platform
  provider's 429 only: a business's Gmail or Outlook mailbox answering 429 is its daily limit, and the email goes out at
  once through the fallback, `zella_business_email_mailbox_refused`, CodeAnt on #672.) Built in
  `n8n/src/email-after-send.js`, `n8n/src/sms-after-send.js` and `sql/zella_reminder_retry_wait.sql` (the work envelope's
  `zella_complete_reminder` with a wait in minutes, 1 to 60), built, not applied; after `sql/zella_envelope_reminders.sql`, the
  file goes first, then the Email Sender and SMS Sender workflows (`docs/admin/DEPLOY_ORDER.md`). Extended to text
  reminders the same day (main session, relaying the owner's standing "fix what CodeAnt finds"), so reminder texts match
  follow-up texts. A reminder text that gets no answer from Telnyx (the request timed out) is held as `unknown` in the
  database (`zella_hold_reminder`, `sql/zella_reminder_unknown.sql`; the stuck-work sweep and the claim leave it alone),
  never retried, no message update, one urgent `reminder_unknown` alert naming it; a Zella Voice admin reconciles it
  (`zella_reminder_reconcile`: sent, or due again with the lost attempt's log row freed), and the messaging overview
  counts it (ARC-4, OBS-4; senior review); CodeAnt on #677, main's
  rulings 6 Dec 2026: the durable fix, expand only, no reconciliation worker; a staff screen to resolve it needs a
  mock-up first, D-227).
Waiting on the owner:

- whether suspended businesses keep read-only access (L-5);
- the identity check written for a member's two step reset (REQ-LC-19) and whether a fresh admin code is required
  once ACC-19 exists (UI-06);
- the owner invitation defaults (BIZ-21): resend cooldown 5 minutes, a reason to cancel, `businesses.manage`, and a
  never used account kept after a cancel;
- the support access defaults on the Business page (BIZ-22): every open audited with a 30 minute dedupe, a reason
  to reveal contacts, `businesses.manage` to reveal, member and invitee emails masked;
- when to turn on `ZELLA_AUTOMATIONS_START_ON_SAVE`, and whether to start automations already left paused on live
  businesses (BIZ-07);
- whether to remove the never-used super-admin account that looks like a typo;
- the trademark check for "Zella Voice";
- an Anthropic key for knowledge drafting, when the budget allows;
- for pay before go live, once Stripe is live: whether a business on a trial goes live on its confirmed saved card
  trial setup (REQ-BIL-12) instead of a first payment;
- the mock-up of a merged-away customer's read only profile (D-259, 8 Dec 2026) before it is built (approval pending);

**Checkout that never reached Stripe (owner decision D-121, 5 Dec 2026, option B).** A "preparing" checkout that
billing-api refused before Stripe (a consent mismatch, a stopped request) held the business's plan
(`CHECKOUT_IN_PROGRESS` in the plan step) until the owner started a checkout again. Fixed in its own billing pull
request: `sql/zella_checkout_never_sent.sql` (release and an hourly-age sweep, server only), billing-api releases on
those refusals (only the checkout its own request reserved, and only when no other request of the business still holds
it: billing_checkout_holds, CodeAnt on #604; when the start itself refuses, another request's
preparing checkout is left to the sweep, CodeAnt on #604), the billing worker sweeps each run. Anything that may have reached Stripe keeps the hold. Built, not
applied or deployed.

## 6. Lessons learnt (don't repeat these)

- **An apply made outside the migration tool leaves no migration log row (9 Dec 2026, the max deploy):** when the
  confirmation prompt can't reach the owner, the owner may run the part in the SQL editor, but then
  `supabase_migrations.schema_migrations` never lists it. Record every such file in `sql/MANIFEST` with its part, and
  prove the result by the read-only fingerprint against a fresh isolated rehearsal stopped at the same file, not by the
  migration log.

- **Production's default privileges are not in the isolated copy (8 Dec 2026):** on production, a new function or
  table in `public` gets `service_role` EXECUTE (functions) or every table privilege (tables) from Supabase's default
  privileges, unless the file revokes it from `service_role` by name. The isolated copy has no such default, so a card's
  expected grants can be wrong: on cards 08 (`zella_dispatch_destination`) and 09 (`auto_reload_cap_overrides`) the
  post-check found `service_role` grants the card did not expect. The fingerprint does not cover grants, so
  `tests/lib/live_check.sh` can't catch it. In a new migration, revoke from `service_role` explicitly what it must not
  have; in a test, grant `service_role` first to reproduce production; and in a card, read the grants after the apply.

- **Rehearse the whole release, not each file (5 Dec 2026):** each migration's own suite builds only the files it needs,
  so two files that edit the same function from production's version both pass alone and refuse each other in a
  release, and a guard pinned to a draft passes until the real order runs (PR #277). Before a release run
  `tests/release_rehearsal/run.sh`; when a migration is added, list it in `docs/admin/deploy-order.txt` in the same pull
  request.

- **A test that loosens the schema can hide a production bug (5 Dec 2026):** four erasure suites ran
  `alter table customers alter column qualification drop not null` because a comment said production allowed null; the
  baseline (captured from production) says NOT NULL, and `sql/live/fingerprint.sql` does not compare nullability, so no
  check caught it, and erasure fails on the isolated build of production's schema. Test on `tests/lib/build_live.sh` as it is; never change a
  constraint to make a test pass (`QA-2`).
- Callback scheduling follows the viewer read-only rule (TEN-9). A policy on the callback table cannot enforce it
  for a privileged RPC. Both staff scheduling entry points must check editing permission for the callback's business
  before calling the shared writer. The repair is in `sql/zella_callback_scheduling_edit.sql` and is pending production apply.

- **"No record" must never mean "allowed" (4 Dec 2026, PR #218):** `zella_accept_my_invitations` activated an invited
  owner seat when no owner invitation was bound to the person, meant for older seats. Moving an invitation to a new
  email left the old person's seat with nothing bound to it, and that branch made them an owner. Access comes only from
  a current record that grants it (`SEC-9` fail closed); a missing one refuses.

- **Version guards follow merges (3 Dec 2026):** a later file in a chain pins the md5 of each function it replaces. When
  a branch it builds on changes one of those functions (here PR #172 and #173's review fixes), the later file refuses to
  apply until its guards are rebuilt from the merged version; run every suite in the chain after a merge of a base branch.
- **The isolated copy may be missing; say which one a test ran on (27 Nov 2026):** the call routing and card details suites ran on `zbase` (the 4 Nov schema baseline) because `zprod3` was not on this test server. Each suite first checks its function on the copy is production's (by the recorded md5) and stops if not, so a stale copy can't pass by accident. A guard md5 taken from the baseline still needs a read only check against production before apply.
- **Read what a trigger function actually does on every table it is on (26 Nov 2026):** `zella_dispatcher.sql` section 5
  tested `tg_table_name = 'followup_tasks' and new.due_at > ...` in one expression. PL/pgSQL resolves `new.due_at` on
  every table, so on the six tables without `due_at` every kick failed with 42703, and the `exception when others` that
  keeps saves safe hid it. Nest a column test inside the table test, and test a trigger on each table it is on, checking
  the effect, not only that the save succeeded.

- **An incremental review is not a review of the whole pull request (25 Nov 2026):** #120 and #123 merged after
  incremental reviews whose last rounds read 2 of 12 and 12 of 93 files. A review only pull request (#126) gave both a
  full review afterwards and found five real issues (a blank count, an empty later page read as an empty list, an
  extension merged into a phone number, a shown phone number that search couldn't find, a load failure shown while
  still loading), fixed in one follow up pull request. Merge only after a full review of the final head.

- **Write the owner's rule into the source of truth, or the build follows the old one (24 Nov 2026):** `docs/ARCHITECTURE.md` REQ-CRM-17 listed languages as editable by the owner, so the build followed it and Settings >
  Languages let owners change them, against the owner's rule that only Zella Voice admins do, within the plan. The rule
  is now explicit in REQ-VOX-12, REQ-CRM-17, REQ-LC-09, the §17.1 plan features table and `AI-22`. (Replaced on 7 Dec
  2026 by D-251: language follows the customer and there is no language setting; those places now say so.) When a rule is only
  in a conversation, add it to the documents in the same pull request.
- **Check a migration against production, not only the test copy (15 Nov 2026):** before each apply, compare the
  fingerprint (md5 of `pg_get_functiondef`) of every function the file changes, in production and in the test copy.
  On 15 Nov four differed because `sql/zella_review_sql_fixes.sql` is live but missing from the test template, and
  production's `vault.create_secret` has an extra optional argument the test stub lacked; the version guard refused
  `zella_email_delivery.sql` and nothing changed. Copy the production definitions into the test copy, prove all
  fingerprints match, then test. Production also refuses direct edits of `cron.job` (the test copy allows them):
  switch a job off with `cron.alter_job`, and check the permissions a migration needs (read only) before applying.

- **Payments rules (13 Nov 2026, Stripe design):** a webhook payload is only a notice, so fetch the invoice or
  PaymentIntent from Stripe before granting; every Stripe POST has a deterministic Idempotency-Key stored with the
  exact body before the first send, and a key is reused only for that identical request (Stripe keeps keys about
  24 hours, then search by `metadata` first); grants are keyed on the Stripe object, money on ledger operation keys;
  every refund, even for a duplicate charge, waits for the owner's approval (`REQ-BIL-45`). Full map:
  `docs/PAYMENTS_ARCHITECTURE.md` §8.1.
- **Check the provider's documentation before designing on it (13 Nov 2026).** The payments draft assumed our own renewal
  retries and charging a saved card later in USD; Razorpay's docs show it retries renewals itself, deprecated
  subscription add-ons, and takes INR only for card-token charges. Read the provider's current pages (the session
  needs the host allowed) and record what was read and when. The same day the provider changed to Stripe (Wyoming
  LLC), which removed those limits; the design was rewritten from Stripe's docs.
- **Billing review, 13 Nov 2026 (CodeRabbit, 21 findings on PR #59, all fixed in `aa873f8`).** Rules to keep:
  - *Usage belongs to the period it happened in.* Find the period from the event's time, including past periods, and
    when late usage lands in a closed month, lower the next month's rollover with it. Open periods hourly so a quiet
    month still rolls over; lock periods earlier-to-later so they never deadlock.
  - *Lock the row you charge.* Lock the call before reading what it was already charged, or two updates charge twice.
  - *Our failures are never billable:* a failed call counts nothing, and is given back if it is marked failed later.
  - *Count like the provider:* texts by GSM-7 / UCS-2 parts, not characters.
  - *A plan change applies from the period it starts in;* limits come from the plan in effect, not the latest version.
  - *A retry is done only when its result says so;* re-evaluate alerts after it.
  - *Rollbacks keep history:* archive rows (never delete), keep append-only triggers on archives, rename archived
    indexes so a re-apply gets its own keys, and test re-apply without dropping the archive.
  - *Pages say only what is true:* no "paused", "card taken" or "next charge" before those exist; show loading, error
    and Retry; never save values from a check of earlier input; keep dialog focus stable.
  - *Permission tests must assert the denial message,* not pass on an empty page.

- **A null check passes silently in PL/pgSQL.** `jsonb_typeof(x) <> 'string'` is null (not true) when the key is missing, so an `if` skips it. The billing tests caught a missing warning reason being accepted that way. Wrap these checks in `coalesce`.

- **Check what production has before writing a guarded migration.** The review fixes stopped at `VERSION_MISMATCH`
  because production already had the unmerged brand-name change. The fix was to add production's hash to the guard
  and keep the "Zella Voice" wording, never to bypass the guard.
- **Order matters.** `zella_seating_handoff.sql` must run after `zella_review_sql_fixes.sql`. A combined file can be
  run only once: on the second run the guard rightly rejects the newer function.
- **A pixel contrast probe can't see what covers the text (27 Nov 2026):** the glass checkout's card thickness layer
  sat in front of the success face after the flip and washed it out, yet the contrast test passed, because it compares
  the text's own colour with what is behind it. Look at the screenshots too; a layer in front needs its own check.
- **The emails and the catalog are checked by `npm run lint` (27 Nov 2026):** a new audit action or platform alert kind
  must be added to `web/supabase/functions/_shared/catalog.json` with a label (`tests/catalog/drift_test.mjs`), and the
  email catalogue has one copy (`_shared/businessEmails.js`, re-exported by the web app).
- **Stripe's docs site can be out of reach from a cloud session (27 Nov 2026).** `docs.stripe.com` was outside the
  session's network allowlist. Stripe's own SDK packages from npm carry the API reference text: `stripe@<the release
  pinned to our API version>` (`types/**/*.d.ts`, `CHANGELOG.md`) and `@stripe/stripe-js` (types and README). Read
  those, record what was read and from where (`docs/PAYMENTS_ARCHITECTURE.md` §16.10), and list what still has to be
  confirmed on the live pages. **Stripe renames things between API versions:** Checkout's `ui_mode: embedded` is
  `embedded_page` from `2026-03-25.dahlia`, so read the SDK release that matches the pinned version, not the latest.
- **axe can't judge text over glass or a picture (27 Nov 2026):** it reports translucent or image backgrounds as
  "incomplete", not as checked. `tests/browser/stripe-pay-screen.cjs` measures contrast from the rendered pixels behind
  each text (a screenshot with all text made transparent, transitions off first, or fading text is measured as its
  own background).
- **The lane F SQL suites need the `zprod3` template (27 Nov 2026):** on a server that only has `zfull` and `zbase`,
  `zella_writing_cleanup.sql` refuses (VERSION_MISMATCH) and no lane F suite can build. A function level stand in
  (`tests/stripe_embedded_checkout/stub_run.sh`) proves a migration's guards and body; say which one ran.
- **Vault secrets are made with `vault.create_secret`, never `insert into vault.secrets`.** On production the migration
  role can read and delete Vault rows but not insert them (permission denied for Vault's encryption function); the
  isolated test database's stub allows the insert, so only production shows it (`zella_stripe_pipeline.sql`, 24 Nov 2026).
- **Production can be newer than the isolated copy (zprod3).** On 24 Nov 2026 `zella_caller_verification.sql` stopped
  with VERSION_MISMATCH: production's `zella_claim_reminders` had `zella_review_sql_fixes.sql`'s cannot_contact check,
  which zprod3 lacks. Before a deploy, compare the md5 of every function a file guards with production (read only).
- **The MCP `apply_migration` tool can hang** waiting for a confirmation on statements it thinks are destructive, and
  can't take files of about 200 KB. For large files, give the owner a single SQL file to run in the SQL editor.
- **GitHub GraphQL is blocked here.** Use the REST API through `gh api` (create PRs with `gh api repos/.../pulls`,
  merge with `gh api -X PUT .../pulls/N/merge`).
- **CodeRabbit (the reviewer until 5 Dec 2026) was limited to roughly 4–8 reviews an hour.** Batch changes rather than pushing many small commits.
- **The isolated test database stops when the worker restarts.** Start it again before running tests.
- **CodeRabbit's "Fix comments" can push commits to the PR branch.** In PR #57 it applied changes that had been held
  for the owner (a new migration and a live call-handling change). Read every bot commit and run the tests before
  merging.
- **Production's text sort order differs from the test database.** Use `collate "C"` when comparing ordered lists or
  hashes between them.
- **An empty read through row security is not "none" (CodeAnt on #276).** The Texting registration card read
  `business_phone_numbers` itself and said "no active number" when row security (`zella_mfa_required`) had hidden the
  rows. When the screen states a fact from a read, ask a members' server function that answers it, and show
  "couldn't check" when the answer can't be read.

- **A business could not be deleted at all before zella_draft_delete.sql.** The privileged audit trigger wrote a row
  pointing at the business being deleted, which failed the audit foreign key. Test any delete path on a business
  made the real way (with its receptionist), not a bare row.

- **Rules the owner gave in chat were never written down (24 Nov 2026).** The owner said only Zella Voice admins
  change a business's languages, the docs said owners could, and the app was built that way, against the owner's rule. An audit of
  the whole chat found more rules missing (`docs/archive/OWNER_DECISIONS_AUDIT.md`). Write every decision into the docs when it
  is made (`AGT-9`).
- **An empty answer is not "no such database" (8 Dec 2026, CodeAnt on #740).** A test read a failed `psql` lookup's
  empty output as "the database doesn't exist", and `build_live.sh` then dropped and rebuilt a database that did. Check
  psql's exit status on every lookup a drop depends on, and refuse when it failed. A test that claims its database names
  (a session advisory lock on `zella_test_db:<name>`) passes them to `build_live.sh` in `ZELLA_NAME_CLAIMED`; any other
  `build_live.sh` run refuses a claimed name.
- **One claim library, not a copy per suite (8 Dec 2026, #740).** Every pull request carried its own copy of the name
  claim, and CodeAnt kept finding edge cases in each: a template seen as existing and not claimed; a claim session
  that died while its run went on; a template left behind by a build that failed after making it. A suite now uses
  `tests/lib/name_claim.sh` (`zclaim_init`, `zclaim_build` or `zclaim_check` plus `zclaim_record`, `zclaim_fail`; the
  usage is at its top). It runs the isolation check before any connection, claims both names whether or not they
  exist, and checks the claim session before every build and at cleanup. It drops only what the run made, by OID,
  or by name only while it still holds a claim it took before the name existed. It fails the run on a lost session, a
  failed drop or a failed fingerprint. `build_live.sh` skips its claim check for a name only when the claim session
  named in `ZELLA_NAME_CLAIM_PID` and `ZELLA_NAME_CLAIM_APP` (its process ID and its run-unique application_name, so
  a reused process ID never passes) is seen alive and holding it in `pg_locks`, so `ZELLA_NAME_CLAIMED` alone is
  refused. Any other `build_live.sh` naming a claimed name, the template included, is refused at once; before #740 a
  build naming another build's template waited on its lock file instead.
  Also: `build_live.sh` writes each claimed database's OID to the run's record (`ZELLA_NAME_CLAIM_OIDS`) as soon as it
  makes it, so a build that stops part way leaves nothing behind; `zclaim_record` records only while the claim session
  is seen holding both names before and after its lookup; a template passed in that already exists is never rebuilt (a
  stale one is refused, by the library and by `build_live.sh` through `ZELLA_NAME_KEEP_TEMPLATE`). A drop is one step
  with its checks (#681's pattern): in one transaction the name's claim is taken (or seen held by the run's own live
  claim session), the database renamed to a tombstone name and its OID checked; a database another run has claimed
  since (even with this run's OID: a template that run is using) or made again under the name is kept and the run
  fails; only the tombstone is dropped, and the drop counts only when a lookup that succeeded finds that OID gone.
  The library never expands the coprocess variables Bash unsets when the claim psql exits, so `set -u` can't abort the
  cleanup (#686). Tests: `tests/lib/name_claim_test.sh`. On main, `tests/phone_routing_identity`,
  `tests/released_number_moves` and `tests/business_number_moves` use the library (their own claim copies set
  `ZELLA_NAME_CLAIMED` without a claim session, which `build_live.sh` now refuses). Open pull requests with their own
  claim copy switch to the library once #740 is on main (the list is in #740's description).
- **A pull request merged after #740 with its own claim copy broke on main (8 Dec 2026).** #276 merged right after
  #740 with `tests/texting_send_again/run.sh` still carrying the old inline claim: it set `ZELLA_NAME_CLAIMED` but no
  claim session (`ZELLA_NAME_CLAIM_PID`, `ZELLA_NAME_CLAIM_APP`), so `build_live.sh` refused it and the suite failed
  on main with "FAIL build" (0 checks run). The suite now sources `tests/lib/name_claim.sh` like the others (48 checks
  pass). Before merging a test suite, merge main into the branch and run its suite on the merged result (the project
  never rebases; merge commits only): a check that passed on its branch proves nothing once a shared harness it
  depends on has changed. `grep -rln 'ZELLA_NAME_CLAIMED' tests` should list only the
  library, `build_live.sh` and the claim tests (`tests/lib/name_claim_test.sh`, `tests/resend_lock_order/claim_test.sh`).

- **A rule change must recheck the work already handed out (8 Dec 2026):** the claim marks a call `in_progress` and
  the Outbound Calls workflow dials it with no second check, so #728's tie files would have left calls claimed under the
  old consent lookup to be dialed or retried after the fix (CodeAnt on #728). Both files now lock the queue tables for
  at most 2 seconds and cancel or requeue every `in_progress` call the new rule refuses. A check right before the Vapi
  request, in the workflow itself, would close the last seconds-wide window; it is written down for the owner
  (`docs/admin/DEPLOY_ORDER.md`, #728), not made. And a test that searches a function's text must strip its comments
  first, or a comment that names the call passes it (CodeAnt on #728).

- **A one-time data change must replay merges in order, and be timed at production's size (8 Dec 2026):** the first
  merge backfill for #728 (D-261) judged each earlier merge alone, so a customer that absorbed two records lost the
  first merge's opt-out at the second (it read a row the second merge moved as a later choice, and left out its own
  earlier carry), and it scanned every moved row once per merge while holding every merged business's lock: 5 min 05 s
  for 2,000 merges and 48,000 consent rows on the isolated copy. Rebuilt: each merge sees the earlier carries and
  judges a moved row only at its own merge; the moved rows are read once into an indexed temporary table; only the
  businesses with work are locked: 1.2 s for the same rows (`NN-8`, `AI-12`). Test chains of merges into one record,
  and time any file that holds a voice-path lock at the sizing counts.

## 7. Where to look

| Need | Document |
|---|---|
| What the product does | `docs/PRODUCT.md` |
| Every rule the owner gave in chat, and where it is written | `docs/archive/OWNER_DECISIONS_AUDIT.md` |
| Rules for every change | `ZELLA_VOICE_RULES.md` |
| How it is designed | `docs/ARCHITECTURE.md` |
| Payments, idempotency and scale (draft for the owner's review) | `docs/PAYMENTS_ARCHITECTURE.md`, `docs/ARCHITECTURE.md` §17 and §21.1 |
| Billing emails (every invoice, receipt, renewal notice; auto-debit on/off; SMS for urgent ones) | `docs/BILLING_EMAILS.md`, `docs/PAYMENTS_ARCHITECTURE.md` §6.11 |
| Look and feel | `docs/DESIGN_SYSTEM.md`, `docs/ZELLA_PRODUCT_VOICE.md`, `docs/ZELLA_STATUS_LANGUAGE_GUIDE.md` |
| Database reference | `docs/BACKEND_SCHEMA.md` (generated) and `docs/SCHEMA_STATUS.md` (what is applied) |
| Dated audits, handoff notes, PR review findings, old plans (archived 9 Dec 2026, not kept up to date) | `docs/archive/` (its `README.md` lists them); old screenshots removed the same day, in git history; `docs/admin/screenshots/` stays for the browser tests' screenshots |
| Going live | `docs/GO_LIVE.md`, `n8n/GO-LIVE.md` |
| Undoing a migration | `sql/rollback/README.md` |
| Running tests | each `tests/*/README.md` |
| Audit action, alert kind and permission names | `web/supabase/functions/_shared/catalog.json`, `tests/catalog/README.md` |
