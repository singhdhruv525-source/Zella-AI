# Edge functions: untangle review (web/supabase/functions, origin/main 9835ed12)

## Summary

- There are 21 function folders plus `_shared/`. Most functions (billing-*, google-lead, identity-webhook, provider-deletions, website-lead, owner-onboarding, record-files) are thin: they authenticate, call one `zella_*` function and translate the answer. `owner-provision-business` is the exception. It is a whole admin backend in one function: `index.ts` (3,712 lines) plus 20 sibling modules (about 9,000 lines without tests), serving 144 actions through one POST endpoint.
- Why it changes with every admin screen: every screen calls the same endpoint with `{action}`. Every new or changed screen therefore edits (a) a handler, (b) a per-module `*_PERMISSIONS` table, (c) the `AUDITED`/`audited` map, and often (d) the dispatcher's `??` chains and `permissionFor` in `index.ts`. About 30 handlers still live directly in `index.ts` (setup wizard, tickets, plans, admins, lifecycle, platform settings).
- Rules live in the adapter. It runs entirely under the service key (`adminClient`). The edge function is the authorizer: it re-implements `zella_admin_can` in TypeScript, three times. It is also the auditor (`writeAudit` after the fact, with compensating "undo" when the audit row fails), and it is the writer: about 90 direct `.insert/.update/.delete` calls across the modules, 51 in `index.ts` alone. Examples of rules it decides itself: cancellation dates, invitation expiry and leases, ticket SLA and assignee eligibility, automation start status, go-live readiness, legal-document state transitions, the business stage, and module dependencies.
- Migration-transition code is common: about 47 `PGRST202`/`42P01`/`missingColumn` branches keep a second, older code path alive for when a migration "isn't applied yet".
- Across functions, the same plumbing is copied instead of shared: about 13 hand-rolled PostgREST `rpc` fetch helpers, 5 sign-in checks via `/auth/v1/user`, 5 private CORS header sets (3 of them `*`), 3 HMAC base64url implementations, 5 paging helpers, about 10 error-code-to-words tables, and two `findUserByEmail` full-user-list scans.
- Lists are copied between functions and `web/src` with comments saying "the server has the same list": roles, permissions, module dependencies, the draft-delete roles, retryable steps, cooldowns, and stage buckets.

## Problems

### owner-provision-business: dispatcher, authorization and audit
- `owner-provision-business/index.ts:3497` The dispatcher decides permissions in TypeScript (owner gets everything, super_admin everything except `admins.manage`/`roles.manage`, restricted roles get a `platform_role_permissions` lookup) instead of calling `zella_admin_can`, which encodes exactly this rule in `sql/zella_settings_system.sql:76` [hidden link]
- `owner-provision-business/settings.ts:161` `me_admin` and `roles_get` (`:173`) re-implement the same owner/super_admin/restricted permission rule a second time [hidden link]
- `owner-provision-business/detail.ts:310` `adminPermissions` is a third copy of the rule. Its comment says it is worked out "exactly as index.ts decides each action" [hidden link]
- `owner-provision-business/settings.ts:4` The header says permissions are "checked in the database by zella_admin_can". They are not: index.ts reads `platform_role_permissions` with the service key. `onboarding.ts:4` repeats the claim [hidden link]
- `owner-provision-business/settings.ts:58` `PERMISSION_CATALOG` (18 entries, own labels) duplicates `_shared/catalog.json` `permissions` (20 entries, different wording, for example "Weekly platform report" against "Read the weekly platform report") [hidden link]
- `owner-provision-business/detail.ts:302` `OWNER_ONLY = ["admins.manage","roles.manage"]` duplicates `catalog.json owner_only_permissions`, the literal at `index.ts:3497` and the `.concat([...])` at `settings.ts:162`/`:175` [hidden link]
- `owner-provision-business/settings.ts:75` `RESTRICTED_ROLES` and `ROLE_LABELS` are copied in `web/src/UsersAccess.jsx:15-20`, and the seven-role list again at `index.ts:2146` `ADMIN_ROLES` [hidden link]
- `owner-provision-business/index.ts:1248` `permissionFor` chains 10 module tables with `??`. Adding a module means editing this chain, the handler chain (`:3668`) and the audited chain (`:3676`) in step. Nothing checks that the three chains list the same modules [hidden link]
- `owner-provision-business/index.ts:3656` Every request builds all 11 handler maps (closures over `fields`, user and role) to run one action, so every module receives every request's context [needless link]
- `owner-provision-business/index.ts:3655` Trivial helpers (`text`, `bool`, `obj`, `requireId`, `InputError`, `UUID_RE`) are injected into each module as a "kit". There are 8 separate Kit types (`settings.ts:12`, `config.ts:11`, `detail.ts:103`, `lifecycle.ts:13`, `onboarding.ts:12`, `platform.ts:12`, `businesses.ts:20`, `access.ts:189`) where one import would do [needless link]
- `owner-provision-business/index.ts:3512` `dashboard_data` is a 100-line handler inlined in the dispatcher. It reads every business, invitation and subscription without paging (SCL-1), and the comment says it is kept only for older web apps and the Offers page [surplus]
- `owner-provision-business/index.ts:3513` `processCancellations` (`zella_process_cancellations`) runs on page loads: `dashboard_data`, `businesses_list` (`:3622`) and `overview_data` (`:1542`). The time-based job is driven by an admin opening a page, not by the database scheduler (ARC-5), and its failure is only logged (`:2968`) [special case]
- `owner-provision-business/index.ts:3678` `ticket_update` is special-cased in the generic audit step (skip when `changes` is empty) [special case]
- `owner-provision-business/index.ts:3684` `audit_export` and `me_mfa_added` (`:3688`) get special fail-closed branches in the dispatcher, and `config.undoUnaudited` (`config.ts:393`) adds compensating undo for one action. Audit atomicity is decided per action name in the adapter instead of writing the audit row in the same database transaction [special case]
- `owner-provision-business/index.ts:1259` `writeAudit` inserts `audit_logs` with the service key after the change has committed, so every audited admin change can end up unaudited (it is answered with `auditWarning`). Direct audit inserts are repeated at `index.ts:868`, `detail.ts:172`, `detail.ts:617`, `detail.ts:652`, `access.ts:71` and `continue-plan/index.ts:163` [hidden link]
- `owner-provision-business/index.ts:3499` The permission-grant read ignores its `error`. A database failure is answered and recorded as `NOT_PERMITTED` (a security refusal) instead of a 500 [special case]
- `owner-provision-business/index.ts:2158` `requireOwner`, plus `callerRole` re-reads in `platformStatus` (`:2880`), `platformSettingsList` (`:3348`), `platformSettingSave` (`:3361`) and `adminsList` (`:2192`), query `platform_admins` again although the dispatcher already holds `role` [surplus]
- `owner-provision-business/index.ts:3361` `platform_setting_save` needs `platform.configure` (`settings.ts:37`) and is then also restricted to `zella_owner` in code. The same happens in `admin_*` (`requireOwner`), `retention.ts:129`/`:140`, `providers.ts:248`/`:283`, `lifecycle.ts:481`, `config.ts:325`, `settings.ts:252` and `platform.ts:353`. Role rules sit on top of the permission system in 12 places [special case]
- `owner-provision-business/index.ts:28` The private `corsHeaders` (`*`) and the `OPTIONS` branch at `:3387` are dead under `withCors`, which answers OPTIONS first and strips `Access-Control-Allow-Origin` [surplus]

### owner-provision-business: business rules decided in the adapter
- `owner-provision-business/index.ts:3071` `businessCancel` decides the cancellation date: which subscription statuses count as current (`:3086`), period end, otherwise `nextMonthlyBoundary` (`:2975`). It writes `businesses.cancel_*` directly, while suspend/reactivate (`:3054`) call `zella_*` functions [hidden link]
- `owner-provision-business/index.ts:3138` `businessUndoCancel` clears `cancel_at/cancel_requested_at/cancellation_reason` with an unguarded update. `continue-plan/index.ts:142` does the same write with a `cancel_at`/`cancelled_at` guard. Two copies of one state change, with different race handling [hidden link]
- `owner-provision-business/index.ts:3024` `sendToN8n` posts the cancellation email straight to an n8n webhook. This bypasses the platform outbox (`zella_queue_platform_email`, used by `lifecycle.ts:427`) and the `email_live` switch (ARC-4, ARC-8). The email path the adapter picks depends on the action [hidden link]
- `owner-provision-business/index.ts:3013` `continuePlanUrl` builds the `{b,c}` token signed with `ZELLA_LINK_SECRET`. `continue-plan/index.ts:41` verifies it. The token format is split across two folders, with no shared module and no expiry other than "cancel_at changed" (SEC-16) [hidden link]
- `owner-provision-business/index.ts:3171` `invitationResend` builds its own lease lock by writing `updated_at` 7 minutes into the future, then compare-and-set. It re-opens `sent` to `pending` with an ignored result (`:3205`) and decides the cooldown (`detail.ts:83`). This is a queue claim implemented in the adapter (ARC-4) [special case]
- `owner-provision-business/index.ts:1199` The invitation expiry (`7 * 24 * 60 * 60 * 1000`) is decided in TypeScript, and the same literal appears at `:3226` [hidden link]
- `owner-provision-business/index.ts:1206` The owner seat insert (`business_members` role owner, status invited) is copied at `:3246`, with different failure handling: the finish path records `last_error`, the resend path returns a warning and ignores the lookup error at `:3239` [hidden link]
- `owner-provision-business/index.ts:264` `sendOwnerEmail` decides "new account gets an invite, existing account gets an OTP link" from an error-message regex. `adminInvite` (`:2225`) decides it from `last_sign_in_at`. `staff-invite/logic.ts:82` decides it from `email_confirmed_at && last_sign_in_at`. That is three rules for one question [hidden link]
- `owner-provision-business/index.ts:2164` `findUserByEmail` pages through every auth user. It is copied at `staff-invite/index.ts:21` [hidden link]
- `owner-provision-business/index.ts:2213` `adminInvite` re-implements the app-URL check and copies the `APP_URL_MISSING` text inline instead of using `owner_invite.ts:36-37` `appUrlUsable` [hidden link]
- `owner-provision-business/index.ts:2208` `adminInvite` silently turns an unknown role into `super_admin` (`oneOf(..., "super_admin")`), the most powerful default after owner [special case]
- `owner-provision-business/index.ts:2294` `adminUpdate` checks "keep one active owner" in TypeScript, and the database trigger checks it again (`LAST_OWNER`, `:2314`). The rule is copied [hidden link]
- `owner-provision-business/index.ts:607` `saveOwner` decides invitation rules: owner email locked once sent/accepted (`:626`), and one pending invitation per email across businesses (`:641`, `["pending","sent"]`). `ownerInvitation.ts:9` defines open as `["pending","failed","expired"]`. Each place has its own idea of an "open" invitation [hidden link]
- `owner-provision-business/index.ts:579` "The industry can't change after setup" lists `["testing","ready","active"]`. `businesses.ts:32` `SETUP_DONE` adds `"paused"`. The two sets for the same rule differ [hidden link]
- `owner-provision-business/index.ts:1536` `DRAFT_STATUSES` (7 statuses) defines "draft". `businesses.ts:37` `stageOf` uses "anything else is draft". `web/src/ownerFormat.js:46`, `web/src/wizardProgress.js:5` and `web/src/settings/AdminPanels.jsx:211` (16 statuses) each define their own list [hidden link]
- `owner-provision-business/businesses.ts:37` `stageOf` is a copy of `web/src/ownerFormat.js:121` `businessState` (its comment says "the same buckets"). The stage rule exists in at least two languages and in no SQL function [hidden link]
- `owner-provision-business/businesses.ts:79` `latestOwners` copies `ownerInvitation.ts` `latestOwnerInvitation`. Its "expired" includes `pending` with a past `expires_at`, while `overviewData` (`index.ts:1594`) counts only `sent`. The same badge gets different answers [hidden link]
- `owner-provision-business/businesses.ts:94` `latestPlans` copies `zella_billing_plan_current` ("highest version") in TypeScript [hidden link]
- `owner-provision-business/businesses.ts:106` `problemsOf` re-derives "Needs attention" problems, which `overviewData` (`index.ts:1597`) builds separately with its own kinds and wording [hidden link]
- `owner-provision-business/businesses.ts:155` `businessesList` reads every business, invitation, plan, subscription, alert and integration (paged 1,000 at a time), then filters, sorts and pages in memory. The comment at `web/src/businessList.js:62` shows a third copy of this filtering in the browser fallback (SCL-1) [hidden link]
- `owner-provision-business/live.ts:19` `liveFor`/`savedStatus` decide whether a saved automation starts sending (active/paused/`paused_by_suspension`). The database owns the same states (`zella_request_activation`, the lifecycle trigger, `sql/zella_admin_pause_sticky.sql:116`) [hidden link]
- `owner-provision-business/live.ts:9` The "start on save" live switch is an edge-function secret (`ZELLA_AUTOMATIONS_START_ON_SAVE`) read per request (`index.ts:1082`), not a `platform_settings` switch the database sees (ARC-8) [special case]
- `owner-provision-business/index.ts:139` `AUTOMATIONS` hard-codes 10 automation definitions with allowed option values and defaults (reminder hours, attempts, channels). The wizard copies the same option lists (`web/src/CreateBusinessWizard.jsx:1137`, `:1160`, `:1207`). This is configuration in code (ARC-6) [hidden link]
- `owner-provision-business/index.ts:149` `channel: "sms"` is forced for reminders, confirmations and waitlist offers (`:158`, `:230`), with comments that these channels "aren't built". A product capability rule is hard-coded in the save path [special case]
- `owner-provision-business/index.ts:373` `isOther = key === "other"` is an industry-specific branch: "Other" gets every preset (BIZ-10) [special case]
- `owner-provision-business/index.ts:114` `TERMINOLOGY_KEYS`, `PERSONALITIES`, `LANGUAGES`, `CAPABILITIES`, `ESCALATION_TRIGGERS` and `TRANSFER_TYPES` are allow-lists also kept in `sql/zella_escalation_rules.sql`, `web/src/CreateBusinessWizard.jsx` and `web/src/BusinessReceptionist.jsx` [hidden link]
- `owner-provision-business/index.ts:927` `appointment_rules.can_book/can_reschedule/can_cancel` are derived from `capabilities` in the adapter, so the same fact is stored twice [hidden link]
- `owner-provision-business/index.ts:754` `saveReceptionist` writes `ai_agents` and `ai_agent_configs` directly, calls three RPCs, and on a voice refusal restores `business_languages` by hand with its own audit insert (`:858-876`). It is a multi-step transaction run from the adapter [hidden link]
- `owner-provision-business/index.ts:962` `syncSetupToLive` copies setup answers into `escalation_rules` after every save (`saveOwner :687`, `saveIntegrations :1060`, `saveReceptionist :951`). The setup data and the live config are two stores kept in step by a call order callers have to remember. Errors become a warning [hidden link]
- `owner-provision-business/module_deps.ts:5` `MODULE_DEPENDENCIES` is configuration in code. It is copied in `web/src/CreateBusinessWizard.jsx:81` and `web/src/BusinessAdminControls.jsx:13` (`NEEDS`) (ARC-6) [hidden link]
- `owner-provision-business/owner_invite.ts:47` `setupProblems` decides go-live readiness (name, industry, open days, documents, plan, fallback) in the adapter (an eligibility rule) [hidden link]
- `owner-provision-business/owner_invite.ts:43` `E164` is the same regex as `voice-rules/logic.ts:131`, with inline copies at `index.ts:3282`, `settings.ts:221`, `settings.ts:496`, `providers.ts:173` and `web/src/admin/ProviderOrders.jsx:120`. `setup_sync.ts:31` `toE164` is a fourth parser [hidden link]
- `owner-provision-business/index.ts:2661` `ticketUpdate` decides assignee eligibility (owner/super_admin, or a role with `support.manage`, `:2702`) and `resolved_at` (`:2680`) in TypeScript, then writes the ticket directly [hidden link]
- `owner-provision-business/access.ts:319` `SUPPORT_HOURS_DEFAULT` and `ticketTiming`/`businessHoursBetween` (`:370`, `:408`) compute ticket SLA and "overdue" in the adapter. The default is copied from the seed in `sql/zella_support_replies.sql:185` and from `web/src/SupportTickets.jsx:364` (`?? 4`) [hidden link]
- `owner-provision-business/index.ts:2426` `ticketsList` reads 500 tickets, then loops `waitingTickets` (`:2542`) 1,000 rows at a time to find overdue tickets in memory. "What is due" is computed in the adapter [hidden link]
- `owner-provision-business/settings.ts:710` `legal_transition` keeps the legal-document state machine (`allowed` map) in TypeScript. Publishing runs two non-atomic updates (retire the old, then publish the new, `:721-722`), so a failure between them leaves no published version [hidden link]
- `owner-provision-business/settings.ts:186` `roles_save` changes the permission matrix with a separate delete and insert (not atomic, no version check) [special case]
- `owner-provision-business/settings.ts:492` `number_assign`/`number_set_status` write `business_phone_numbers` directly and decode database trigger messages (`PHONE_NUMBER_LIMIT_REACHED`, `NUMBER_RELEASE_OPEN`) [hidden link]
- `owner-provision-business/index.ts:3274` `EDITABLE_SETTINGS` holds 24 platform settings' validation rules (ranges, provider allow-list `["anthropic","openai","google"]`), and the `_live` exclusion rule (`:3355`) lives in the adapter. The database accepts anything the service key upserts [hidden link]
- `owner-provision-business/index.ts:2801` `planSave` checks name uniqueness and slugs with "read all, then insert" (DB-8). `industryCreate` (`:1943`) does the same, then cleans up by hand on failure (`:2021-2025`, with ignored errors) [special case]
- `owner-provision-business/index.ts:2766` `withoutPricing` decides which subscription fields are price data with a key-name regex. `plansList` still selects `price_monthly/price_yearly` (`:2775`) and returns them on plans [special case]
- `owner-provision-business/lifecycle.ts:48` `DRAFT_DELETE_ROLES` is checked in TypeScript (`:316`), in the database, and copied in `web/src/businessLifecycle.js:5` [hidden link]
- `owner-provision-business/lifecycle.ts:41` `RETRYABLE_STEPS` is copied in `web/src/businessLifecycle.js:42`. The `"owner_invitation"` special case is copied at `lifecycle.ts:445` and `businessLifecycle.js:45` [hidden link]
- `owner-provision-business/lifecycle.ts:45` `DOCUMENT_REQUEST_COOLDOWN_HOURS` is passed into `zella_request_documents` and enforced again in TypeScript (`:424`). The web default `cooldownHours = 24` (`web/src/businessLifecycle.js:26`, `:57`) is a third copy [hidden link]
- `owner-provision-business/detail.ts:83` `RESEND_COOLDOWN_MINUTES` is copied in `web/src/business/people.js:3` (the comment points back to detail.ts) [hidden link]
- `owner-provision-business/lifecycle.ts:126` `draftAges` decides "abandoned" (setting bounds 7-365, default 30) and raises `draft_abandoned` alerts from a page read. The settings bounds are copied at `index.ts:3309` [hidden link]
- `owner-provision-business/onboarding.ts:39` `REQUIRED_DOCUMENTS` (the go-live document rule) lives in the adapter, and `lifecycle.ts:7` imports it from onboarding to compute "missing" [hidden link]
- `owner-provision-business/lifecycle.ts:237` `trackSetup` uses `SETUP_STEPS` (`:169`), a map from action names to provisioning steps, so the dispatcher records provisioning by action name. `setup_finish` has its own branch (`:258`) that reads `r.invitationStatus`/`r.completed` from the handler's result shape [needless link]
- `voice-rules/orders.ts:43` `assess`/`disclosure` (`:59`) decide what a caller may be told about an order (verification levels). The edge function then reports `p_verified` to `zella_store_lookup_finish` (`:102`), so the database trusts the adapter's verdict [hidden link]
- `voice-rules/orders.ts:76` The failed-lookup limits (`MAX_FAILED_*`) are compared in the edge function (`:110`) against counts the database returns. The limit belongs in `zella_store_lookup_begin` [hidden link]
- `staff-invite/logic.ts:57` Invite permission rules (owner/admin may invite, only the owner invites an admin, open statuses, expiry, `:57-62`) are decided before `zella_staff_invite_finalize` decides them again [hidden link]
- `voice-sample/index.ts:53` "May this person hear a voice sample" is decided in the adapter: `zella_admin_role`, falling back to "has any workspace" through `zella_my_workspaces` (`:56`), instead of one database rule [hidden link]

### owner-provision-business: migration-transition fallbacks (dual code paths)
- `owner-provision-business/lifecycle.ts:190` `beginAttempt` keeps a complete second provisioning tracker (read, mark, read back, conditional write) for "before zella_provisioning_retry.sql". Its reads swallow errors (`:210`, `:216`) [surplus]
- `owner-provision-business/lifecycle.ts:65` `createDraft` falls back to the keyless `zella_create_business_draft` on `PGRST202` [surplus]
- `owner-provision-business/lifecycle.ts:92` `latestAuditAt` falls back to one query per business on `PGRST202` [surplus]
- `owner-provision-business/lifecycle.ts:432` `documentRequest` keeps a full non-transactional fallback (cooldown, queue, audit) when `zella_request_documents` is missing [surplus]
- `owner-provision-business/onboarding.ts:118` The delete-then-insert hours fallback survives beside `zella_replace_business_hours`, which exists to prevent exactly that [surplus]
- `owner-provision-business/index.ts:2594` `missingTable` plus `notesFromMetadata` (`:2626`) and the metadata-notes write (`:2722`) keep the old metadata store for ticket notes alive [surplus]
- `owner-provision-business/index.ts:2439` `ticketsList` retries the query without `first_response_at` when that column is missing [surplus]
- `owner-provision-business/index.ts:994` `syncSetupToLive` and `saveDailyReport` (`:1145`, `:1148`) treat "function doesn't exist" as success through message regexes [special case]
- `owner-provision-business/config.ts:86` `LEGACY_SWITCH_OFF_ALLOWED = true` is a constant "to be set false later" that never varies [surplus]
- `owner-provision-business/index.ts:1788` `industriesList` and `industryCreate` (`:2007`) branch on `missingColumn` for `zella_industry_data.sql` [surplus]

### owner-provision-business: swallowed errors and shallow helpers
- `owner-provision-business/index.ts:3366` `platformSettingSave` ignores the error of the "before" read, so the audit row can record `previous: null` for a value that existed (NN-11) [special case]
- `owner-provision-business/index.ts:1203` `finishSetup.release` and the bookkeeping update (`:1210`) ignore their write errors [special case]
- `owner-provision-business/index.ts:484` A failed daily-report read becomes `dailyReport: null` ("no schedule") instead of an error (UX-1) [special case]
- `owner-provision-business/index.ts:838` A failed `zella_voice_choices` read skips the voice-language check [special case]
- `owner-provision-business/index.ts:1513` `resolveUsers` and `adminsList` (`:2187`) ignore `getUserById` errors, so an outage shows up as "no email" or "never signed in" [special case]
- `owner-provision-business/lifecycle.ts:405` `documentRequest` ignores the owner-invitation read error and falls back to the business email, so it can email a different address [special case]
- `owner-provision-business/lifecycle.ts:128` `draftAges` ignores the settings read error and silently uses the default [special case]
- `owner-provision-business/index.ts:1499` `everyRow` is one of five paging helpers: `settings.ts:107` `allRows`, `config.ts:96` `allRows`, `lifecycle.ts:356` `everyRow`, `lifecycle.ts:114` `everyUnfinishedDraft`, plus hand loops in `ticketNotes` (`index.ts:2596`) and `waitingTickets` [hidden link]
- `owner-provision-business/index.ts:2594` `missingTable` is defined twice (`onboarding.ts:51` exports another) [hidden link]
- `owner-provision-business/lifecycle.ts:58` `UUID_RE` is declared twice in one file (`:58`, `:175` `UUID`), and in `access.ts:85`, `index.ts:48` and `staff-invite/index.ts:19`, although `kit.requireId` is passed in [hidden link]
- `owner-provision-business/lifecycle.ts:408` The email mask is inlined. `platform.ts:38` redefines `mask` with different output, shadowing `mask.ts:8` [hidden link]
- `owner-provision-business/index.ts:61` `obj` is copied in `voice-rules/logic.ts:30` and `identity-webhook/logic.ts:54`, and as `asObject` in `_shared/body.ts:34` [hidden link]
- `owner-provision-business/index.ts:2953` `LIFECYCLE_ERRORS` is one of about 10 code-to-words tables with overlapping codes and different wording: `detail.ts:67`, `retention.ts:64`, `providers.ts:67`, `lifecycle.ts:51` and `:461`, `setup_sync.ts:75`, `staff-invite/logic.ts:35`, `billing-api/index.ts:20`, `record-files/index.ts:57`. Most match codes with `message.includes`, which ties them to the text of the database error message rather than a stable code field (for example `lifecycle.ts:330-339`) (DB-12) [hidden link]

### Other functions and _shared
- `calendar-connect/index.ts:20` A browser-facing function with its own `Access-Control-Allow-Origin: *` instead of `_shared/cors.ts`. The same holds for `record-files/index.ts:16`, which defines a local `withCors` (`:31`) that shadows the shared name, and `website-lead/index.ts:8` (reflects any origin) [hidden link]
- `continue-plan/index.ts:25` A private `corsHeaders` `*` plus an OPTIONS branch (`:78`) that is dead under `withCors` (`:177`). The same in `reschedule-appointment/index.ts` [surplus]
- `calendar-connect/index.ts:46` `signedIn` (a `/auth/v1/user` fetch with an "is it the server key" guard) is copied inline in `store-connect/index.ts:45-51` and `voice-sample/index.ts:42-51`. `owner-provision-business/index.ts:3434` and `staff-invite/index.ts:53` use `createClient().auth.getUser()` instead. There are five sign-in checks and no `_shared/auth` [hidden link]
- `calendar-connect/index.ts:58` A private `rpc` fetch helper. About 13 others: `billing-api/index.ts:44`, `billing-webhook/index.ts:58`, `business-export/index.ts:20`, `google-lead/index.ts:24`, `identity-webhook/index.ts:56`, `owner-onboarding/index.ts:43`, `provider-deletions/index.ts:49`, `record-files/index.ts:43`, `store-connect/index.ts:55/77`, `voice-rules/index.ts:33`, `voice-sample/index.ts:45`, `website-lead/index.ts:40`. The general one, `rpcClient`, is buried in `_shared/billingWorker.ts:13` [hidden link]
- `calendar-connect/logic.ts:27` An HMAC base64url sign/verify is the third copy, next to `owner-provision-business/index.ts:2998-3011` and `continue-plan/index.ts:35-66`. All three use `ZELLA_LINK_SECRET` [hidden link]
- `reschedule-appointment/index.ts:59` A hand-rolled `zella_rate_limit` loop instead of `_shared/rate_limit.ts` `checkLimits`. `staff-invite/index.ts:111` wraps it a third way [hidden link]
- `voice-rules/index.ts:131` The per-call tool rate limit fails open ("a counter problem never blocks"), while `_shared/rate_limit.ts` fails closed. The policy difference sits inline, not in the shared module [special case]
- `owner-provision-business/index.ts` (no limiter) The 144-action admin endpoint has no request rate limit. `zella_rate_limit` is used only to throttle refusal logging (`access.ts:67`) (SEC-12) [special case]
- `_shared/billingEmails.ts:29` The worker decides held against retry from an error-message regex (`MISSING_FIELD|UNKNOWN_EMAIL|NO_RECIPIENT`) (AUT-2) [special case]
- `_shared/billingEmails.ts:9` The `renderEmail` type cast is repeated in `owner-provision-business/lifecycle.ts:409`. `businessEmails.js` has no typed entry point [hidden link]
- `_shared/vapi-call-events.js:2` It is shared with n8n by build-time text inlining with the `export` keyword removed (`n8n/src/load.mjs`). The same applies to `vapi-brain-tools.js`. This is a convention both sides just have to know [hidden link]
- `_shared/catalog.json` (32 commits) It is the shared label list for audit actions, alert kinds and permissions, but `settings.ts:58`, `detail.ts:302`, `index.ts:1285` (`AUDITED` action names) and SQL literals are kept in step only by `tests/catalog/drift_test.mjs` [hidden link]

## Fix ideas

- Make the database the admin authorizer: call `zella_admin_can(permission)` (or one `zella_admin_check(action)`) with the caller's role and delete the three TypeScript copies. Then `me_admin`, `roles_get` and `business_detail` read the answer from SQL. Keep `catalog.json` as the only permission and label list. (new migration if `zella_admin_can` needs a service-key variant that takes a user id)
  - `owner-provision-business/index.ts:3497`, `:3499`, `:2158`, `:3348`, `:3361`
  - `owner-provision-business/settings.ts:4`, `:58`, `:75`, `:161`, `:173`
  - `owner-provision-business/detail.ts:302`, `:310`
  - `web/src/UsersAccess.jsx:15-20`
  - The 12 role-on-top checks (`retention.ts:129`, `providers.ts:248`, `lifecycle.ts:316`/`:481`, `config.ts:325`, `settings.ts:252`, `platform.ts:353`, `index.ts:2208`): become named permissions such as `exports.decide` or `settings.owner`
- Split owner-provision-business by admin area into separate functions (or at least separate dispatch modules that own their action, permission and audit entries in one record: `{ permission, run, audit }`). Then index.ts holds only auth, MFA and dispatch, and a screen change touches one module.
  - `owner-provision-business/index.ts:1248`, `:3512`, `:3656`, `:3668`, `:3676`, `:3678`
  - The Kit types in 8 files
  - `owner-provision-business/lifecycle.ts:169`, `:237` (step tracking keyed by action name)
- Move each admin write into one `zella_admin_*` function that authorizes, changes, and writes the audit row in the same transaction. The adapter becomes "validate, rpc, translate", and `writeAudit`, `undoUnaudited` and `auditWarning` go away. (new migrations, one per area)
  - Lifecycle: `index.ts:3071`, `:3138`, `continue-plan/index.ts:142`, `:163`
  - Invitations: `index.ts:607`, `:1199`, `:1206`, `:3171`, `:3205`, `:3226`, `:3246`
  - Admins: `index.ts:2203`, `:2275`, `:2294`
  - Tickets: `index.ts:2661`, `:2680`, `:2702`
  - Settings and legal: `index.ts:3274`, `:3366`, `settings.ts:186`, `:492`, `:710`
  - Plans and industries: `index.ts:1943`, `:2021`, `:2801`
  - Setup wizard: `index.ts:754`, `:858`, `:962`, `:1064`
  - Audit: `index.ts:1259`, `:3684`, `config.ts:393`, `detail.ts:172`, `:617`, `:652`, `access.ts:71`
- Put derived business state in SQL views or functions (stage, draft, live, open invitation, invitation expired, problems, overdue ticket, abandoned draft, go-live readiness) and page and filter in SQL. Then the TypeScript and web copies read one answer. (new migration)
  - `index.ts:579`, `:1536`, `:1541`, `:2426`, `:2542`
  - `businesses.ts:32`, `:37`, `:79`, `:94`, `:106`, `:155`
  - `live.ts:19`, `owner_invite.ts:47`, `access.ts:319`, `:408`, `lifecycle.ts:126`, `ownerInvitation.ts:9`
  - `web/src/ownerFormat.js:46`, `:121`, `web/src/businessList.js:62`, `web/src/wizardProgress.js:5`, `web/src/settings/AdminPanels.jsx:211`
- Move setup configuration into data the database owns (automation definitions and option lists, module dependencies, required documents, allow-lists, editable-setting rules, cooldowns and expiries) and serve them through `setup_load`. Then the wizard and server copies go away. (new migration)
  - `index.ts:114-139`, `:149`, `:158`, `:230`, `:373`, `:927`, `:3274`
  - `module_deps.ts:5`, `web/src/CreateBusinessWizard.jsx:81`, `web/src/BusinessAdminControls.jsx:13`
  - `onboarding.ts:39`, `lifecycle.ts:41`, `:45`, `:48`, `detail.ts:83`
  - `web/src/business/people.js:3`, `web/src/businessLifecycle.js:5`, `:26`, `:42`
- Let the database scheduler own time-based work and outbound email. Drop `processCancellations` from page loads and send the cancellation email through `zella_queue_platform_email`. Then `sendToN8n` and the edge live-switch secret go away. (new migration if `zella_process_cancellations` is not already scheduled)
  - `index.ts:1542`, `:2968`, `:3024`, `:3513`, `:3622`
  - `live.ts:9`
- Delete the migration-transition fallbacks once their migrations are applied. They double the paths per action and hide errors.
  - `lifecycle.ts:65`, `:92`, `:190`, `:432`
  - `onboarding.ts:118`
  - `index.ts:994`, `:1145`, `:1788`, `:2007`, `:2439`, `:2594`, `:2626`, `:2722`
  - `config.ts:86`
- Add `_shared/http.ts`. It provides `withCors` only (no private CORS), `signedIn(req)`, `rpc(asUser | asServer)`, `json`/`refuse`, `obj`, `UUID`, `E164`, `paged()`, `signedLink`/`verifyLink`, `findUserByEmail`, an `emailOwnership` decision, and one code-to-words table from `catalog.json`. Each function then keeps only its own validation.
  - CORS and sign-in: `calendar-connect/index.ts:20`, `:46`, `:58`, `record-files/index.ts:16`, `:31`, `website-lead/index.ts:8`, `continue-plan/index.ts:25`, `:41`, `store-connect/index.ts:45`, `voice-sample/index.ts:42`
  - RPC and rate limits: `billing-api/index.ts:44`, `reschedule-appointment/index.ts:59`, `staff-invite/index.ts:21`, `:111`, `_shared/billingWorker.ts:13`
  - Signing and invitations: `calendar-connect/logic.ts:27`, `owner-provision-business/index.ts:264`, `:2164`, `:2213`, `:2998`, `staff-invite/logic.ts:82`
  - Small helpers and error tables: `index.ts:61`, `:1499`, `:2594`, `:2953`, `lifecycle.ts:58`, `:175`, `:408`, `platform.ts:38`, `settings.ts:107`, `config.ts:96`, `detail.ts:67`, `retention.ts:64`, `providers.ts:67`
- Move the remaining runtime verdicts into the database functions that already exist around them. (new migration)
  - `voice-rules/orders.ts:43`, `:76`, `:110`: verification level and limits into `zella_store_lookup_*`
  - `staff-invite/logic.ts:57`: keep only `zella_staff_invite_finalize`'s check, plus a pre-check RPC
  - `voice-sample/index.ts:53`: one `zella_voice_sample_allowed`
  - `_shared/billingEmails.ts:29`: the held-or-retry choice into `zella_billing_email_done`
