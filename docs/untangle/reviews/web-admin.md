# Untangle review: platform-admin side of the web app (web/src)

Checkout: /home/user/wtmain (origin/main 9835ed12). Read only. The import graph came from a read-only node script
(scratchpad/untangle/webadmin/graph.mjs: fan-in, named imports, 2-cycles, reachability).

## Summary

- The admin app is one shell, `OwnerDashboard.jsx`, which picks a page with a ternary chain. It renders the pages twice (`tabView` for phones, a second chain for desktop) and checks permissions with `hasPermission` from `adminPermissions.js`. Each page then loads and shows data its own way.
- Shared code has no home of its own. The server client `callOwnerFunction` lives in the 2,434-line `CreateBusinessWizard.jsx` (43 importers), `Pill` lives in `OwnerOverview.jsx` (26 importers), and `adminOps.jsx` re-exports `Pill` from `OwnerOverview`. This makes an import cycle, adminOps -> OwnerOverview -> CreateBusinessWizard -> adminOps, so any admin page that needs the client pulls in the whole wizard.
- There are four parallel UI kits, each with its own Card/Panel, Facts, Pill, Table, Pager, Toggle, Empty, `when` and `words`, and each with its own load hook and error mapping:
  - `admin/adminOps.jsx`: `useLoad`, `DataTable`, `Drawer`, `ReasonDialog`
  - `admin/loadState.jsx`: `useRefreshable`
  - `settings/SettingsKit.jsx`: `useAsync`, `Table`, `Confirm`
  - `business/shared.jsx`: `Card`, `Facts`, `Empty`
- On top of the kits, about 12 pages hand-roll `setLoading`/`try`/`catch` loaders, and about 15 files draw their own `role="dialog"` markup. UX-15 asks for one table, one dialog and one drawer pattern.
- Server rules are copied in the browser:
  - Admin role checks (`me?.role === "zella_owner"`) appear in about 12 places, next to two `can()` helpers and `hasPermission`.
  - `me_admin` is fetched again by four pages, even though the shell already holds it.
  - Module dependencies, draft-delete roles, cooldowns, required documents, spam defaults and the edge function's allow-lists (personalities, languages, capabilities, escalation triggers, transfer types) each have a web copy. The wizard holds most of them.
- Industry behavior is web code, which breaks BIZ-10/ARC-6:
  - `industryAutomations.js` holds automation defaults keyed by the industry's display name.
  - `onboardingConfig.js` holds a per-industry form and booking config keyed by slug.
  - Industry configuration already edits `industry_configurations.automation_defaults`, but the wizard never reads it, and the wizard sends `appointments` from the browser config to the server.
- Labels are copied between web and edge. There are three audit-label paths, even though `_shared/catalog.json` exists, and the role and permission labels are copied from `settings.ts`.

## Problems

### Shared helpers inside page components; import cycle
- web/src/CreateBusinessWizard.jsx:29: `callOwnerFunction`, the one client for `owner-provision-business`, is defined in the wizard page and imported by 43 files: every admin page, `App.jsx`, `navigation/AdminPhone.jsx` and 13 settings panels. Every caller depends on the most-changed admin file (36 commits). [needless link]
- web/src/OwnerOverview.jsx:34: `Pill`, a generic status chip, is defined in the Overview page and imported by 26 files, including the business detail tabs and `admin/adminOps.jsx`. [needless link]
- web/src/admin/adminOps.jsx:8: adminOps imports `Pill` from OwnerOverview and re-exports it (line 16), while OwnerOverview.jsx:9 imports `Metric` from adminOps. That is a 2-cycle, and through OwnerOverview.jsx:3 it becomes the cycle adminOps -> OwnerOverview -> CreateBusinessWizard -> adminOps. [needless link]
- web/src/admin/adminOps.jsx:12: the header says "Shared pieces for the admin Voice & numbers, Messaging and Automations pages". In fact `friendlyError` has 24 importers and `rpc` has 14 (including the wizard, PlanStep, the business tabs and SettingsPage), so the module's stated scope hides its real role as the admin-wide kit. [hidden link]
- web/src/CreateBusinessWizard.jsx:2367: the wizard passes its private `Section`, `Badge` and `Toggle` components into `PlanStep` as props (`PlanStep({... Section, Badge, Toggle})`, PlanStep.jsx:59), because they live inside the wizard file. PlanStep cannot render without the wizard. [needless link]
- web/src/settings/AdminPanels.jsx:7: Settings panels import `uploadImage` from `settings/PersonalPanels.jsx` (a personal-profile panel). BusinessSettings.jsx:26 does the same, so image upload lives inside a profile panel. [needless link]
- web/src/admin/VoiceNumbersPage.jsx (imports TelephonyProviders, VoiceUsage, VoiceCosts), admin/MessagingPage.jsx (SmsConfig, EmailConfig) and admin/AutomationsPage.jsx (N8nConfig, Webhooks): the ao-styled top-level pages embed panels from the 1,507-line zs-styled `settings/AdminPanels.jsx`, so two UI kits are mixed on one screen and the pages depend on the Settings mega-file. [needless link]
- web/src/SettingsPage.jsx:13-14: Settings imports `MonitorTab`, `ReportsTab` and `RulesTab` from `OffersPage.jsx`, and `HealthPanel`, `IncidentsPanel` and `FailedEventsPanel` from `PlatformMonitoring.jsx`, so whole page files double as component libraries. [needless link]
- web/src/mfa.js:2: the admin and auth module imports `latestOnly` from `crm/workspaceScreen.js`, a CRM screen module. [needless link]
- web/src/settings/panels/AccountDeletions.jsx:3, settings/panels/TicketThread.jsx:3, settings/BillingPanels.jsx:3, settings/CallingUsagePanels.jsx:3, settings/PersonalPanels.jsx:6: admin Settings panels translate errors with the CRM's `BusinessShared.friendly`, while the other admin pages use `adminOps.friendlyError`. Two translators serve one product side. [hidden link]

### Second copies of the server client and error mapping
- web/src/mfa.js:114: `adminAction` re-implements `callOwnerFunction` (invoke `owner-provision-business` and parse `error.context.json()`). It differs in two ways: it does not throw on `data.error`, and it uses a different fallback text. [hidden link]
- web/src/OffersPage.jsx:99-109: the page has its own `friendly()` and `rpc()`. `NOT_ALLOWED` maps to "Only Zella Voice admins can do this." here, but to "Your admin role doesn't allow this." in adminOps.jsx:19, so one database code reads two ways. [hidden link]
- web/src/PlatformMonitoring.jsx:20-31, settings/PersonalPanels.jsx:11-20, settings/CapabilitiesPanel.jsx:28 and settings/AdminPanels.jsx (via `useAsync`, which shows the raw `err.message`; SettingsKit.jsx:93): each has its own code-to-words table or none at all. DB-12 wants one translation layer. [hidden link]
- web/src/business/ActionDialog.jsx:23 and business/OverviewTab.jsx:29: both carry the same `/Unknown action/` -> "Not available yet. The Zella Voice update ... isn't live" special case, copied instead of living in `friendlyError`. [special case]
- web/src/admin/adminOps.jsx:46, PlatformMonitoring.jsx:155, admin/BillingRecords.jsx:11, admin/BusinessEmails.jsx:88, settings/AdminPanels.jsx:1034, settings/panels/AlertRules.jsx:16, settings/PersonalPanels.jsx:304, CreateBusinessWizard.jsx:1783 and SpamPage.jsx:32: about nine separate "function not deployed yet" (PGRST202) detectors use slightly different regexes. [hidden link]

### Permissions decided in the browser, copied from the server
- web/src/admin/adminOps.jsx:432 and settings/AdminPanels.jsx:24: there are two identical exported `can(me, permission)` helpers, plus `hasPermission(access, perm)` (adminPermissions.js:24), SecurityAbuse.jsx:64's local `can` over a `permissions` array, and the inline `me?.permissions?.includes(...)` in settings/panels/RecordingPolicy.jsx:16 and settings/panels/BusinessExport.jsx:23. [hidden link]
- web/src/OwnerDashboard.jsx:490-561: the shell hands permissions to pages in four shapes: a `can` function (BusinessDetails), `me` (Voice, Messaging and Automations), a `permissions` array (SecurityAbuse), or nothing. Pages that get nothing fetch `me_admin` themselves. [needless link]
- web/src/AIAgents.jsx:91, IndustryConfiguration.jsx:119, PlansPage.jsx:147 and SettingsPage.jsx:149: each calls `callOwnerFunction("me_admin")` again, although OwnerDashboard.jsx:109 already holds it through `useAdminAccess`. Three of them swallow a failure into `me = null` (`.catch(() => setMe(null))`), so a failed lookup looks like "no permissions". [special case]
- web/src/settings/AdminPanels.jsx:141, 357, 695, 711 and 1459-1470; settings/panels/OperationalRules.jsx:56 and 74; settings/panels/RecordingPolicy.jsx:15; settings/panels/PurgeRuns.jsx:18; settings/panels/DataRetention.jsx:22; admin/ProviderOrders.jsx:18; admin/BillingRecords.jsx:39; IndustryConfiguration.jsx:530; UsersAccess.jsx:69: about 14 checks of `me?.role === "zella_owner"` or of `["zella_owner","super_admin"]` copy the server's role rules into the browser instead of reading a permission or capability that the server sends. [hidden link]
- web/src/businessLifecycle.js:5: `DRAFT_DELETE_ROLES = ["zella_owner","super_admin"]` is a third copy of lifecycle.ts:48 and of the database check. The file says so itself, and it explains the 4-5 co-changes between businessLifecycle.js and lifecycle.ts. [hidden link]
- web/src/UsersAccess.jsx:16-20: `ROLE_LABELS` and `RESTRICTED` copy owner-provision-business/settings.ts:75-78 (`RESTRICTED_ROLES`, `ROLE_LABELS`). A third list sits at index.ts:2146 (`ADMIN_ROLES`). [hidden link]
- web/src/UsersAccess.jsx:25-26: `roleExplanation` hard-codes what `zella_owner` and `super_admin` may do ("The owner and super admin rules match the server's check"), so a change to the server rule leaves these words wrong. [hidden link]
- web/src/settings/AdminPanels.jsx:411: the role matrix hard-codes "admins.manage, roles.manage" as the owner-only row, which copies `owner_only_permissions` in `_shared/catalog.json`. [hidden link]
- web/src/adminPermissions.js:12: `accessFrom` decides "denied" from a hard-coded list of codes (`NOT_PERMITTED`, `MFA_REQUIRED`) plus the HTTP status. adminAccess.js:20-25 keeps a second list of the same codes with words (`NOT_ADMIN`, `MFA_SETUP_REQUIRED`, ...). [hidden link]
- web/src/OwnerDashboard.jsx:49-68: the `perm` of every sidebar page is a web copy of the permission each server action checks. Nothing ties a page's `perm` to the actions it calls. For example, Verification needs `businesses.manage` here, while the server reads it with `businesses.view` (sql/zella_admin_permissions.sql:36 for readiness). [hidden link]
- web/src/settings/AdminPanels.jsx:1469: `OffersGate` blocks the Offers pages unless the role is in `FULL_ADMIN`, while the sidebar (OwnerDashboard.jsx:56) shows "Offers & promotions" to anyone with `billing.view`. So two browser rules disagree about who sees offers. [hidden link]

### Second-factor (MFA) and security flows deciding in the browser
- web/src/mfa.js:85-110 and 130-180: whether a new authenticator is audited depends on a localStorage retry queue (`PENDING_KEY`) that replays `me_mfa_added` on the next `mfaStatus()`. Retries and the audit trail are owned by the browser, not by the database (ARC-4). The comment says sql/zella_admin_sessions.sql already writes the record, which makes this path surplus once that migration is applied. [hidden link]
- web/src/mfa.js:186-201, settings/PersonalPanels.jsx:153-176 and mfa.js:89: three places call `zella_admin_role` to decide in the browser whether to take the "admin path, audited, through the server" or the "member path, straight to Supabase Auth". [hidden link]
- web/src/settings/PersonalPanels.jsx:297-306: when `zella_revoke_my_other_sessions` is missing, the code falls back to `supabase.auth.signOut({scope:"others"})`, which skips the audit record. That is a browser-side path around an audited rule. [special case]
- web/src/adminAccess.js:1-48: the module is a grab bag of five unrelated helpers for four pages (ACC-18 signed-out text, ACC-19 fresh code, ACC-15 refusal reasons, ACC-12 audit filter, OPS-25 business-hours text). Its name suggests access control, but it holds none, and the real access logic is in adminPermissions.js. [needless link]

### Industry behavior as web code (BIZ-10, ARC-6)
- web/src/industryAutomations.js:83-101: automation defaults per industry are keyed by the lowercased display name (`automationDefaultsFor(industryName)`). Renaming an industry silently changes its defaults, and the list is out of step with onboardingConfig's slugs: `hotels`, for example, falls back to BASE. [special case]
- web/src/CreateBusinessWizard.jsx:301 and 1997: the wizard seeds automations from `automationDefaultsFor(industry.name)`, while IndustryConfiguration.jsx:40, 642 and 654 edit `industry_configurations.automation_defaults` on the server (index.ts:1789-1803). The admin edits defaults that the wizard never reads. [hidden link]
- web/src/industryAutomations.js:83-96: the object literal repeats the keys `legal`, `financialservices`, `professionalservices`, `plumbing`, `petcareveterinary` and `landscapinglawncare`. The later copies win silently, which shows the table is edited by hand rather than generated. [surplus]
- web/src/automationCatalog.js:30-32: `isPreferred` ("Preferred for this business") is derived from the same name-keyed web table and used by the wizard, the admin business page and the CRM, so the "preferred" badge also ignores the server's industry defaults. [hidden link]
- web/src/onboardingConfig.js:268-281: `ONBOARDING_BY_INDUSTRY`, a per-slug map of booking kind, detail fields, team hints, default length, arrival window, capabilities and spam booking limit, is industry configuration living in web code. [special case]
- web/src/CreateBusinessWizard.jsx:2110: `setup_save_operations` sends `appointments: config.appointments` from the browser's onboardingConfig, and onboarding.ts:104 stores booking rules on that flag (`bool(input.appointments, true)`). So whether a business takes appointments is decided by the browser. [hidden link]
- web/src/CreateBusinessWizard.jsx:2100-2106: the detail fields' labels and values are built from the web's onboardingConfig and saved as `{key,label,value}`, so stored data carries labels chosen by the browser. [hidden link]
- web/src/CreateBusinessWizard.jsx:357-360: `cfg.capabilities` and `cfg.spamBookingLimit` from onboardingConfig replace the receptionist capabilities and the spam limit on load when nothing is configured, so first-time defaults come from web code. [hidden link]

### Value lists and labels copied between web and edge (the wizard <-> index.ts co-change)
- web/src/CreateBusinessWizard.jsx:89-148: `PERSONALITIES`, `LANGUAGES`, `CAPABILITIES`, `ESCALATION_TRIGGERS`, `TRANSFER_TYPES`, `DAYS` and the terminology keys repeat the allow-lists in owner-provision-business/index.ts:114-135 with labels added. This is the main reason the two files changed together 10 times. [hidden link]
- web/src/CreateBusinessWizard.jsx:81-87: `MODULE_DEPENDENCIES` is a full copy of module_deps.ts:5-11. The wizard ignores the `requires` field that setup_load already sends for each module (index.ts:501), although module_deps.ts:2 says the web copy is "only a fallback". [hidden link]
- web/src/BusinessAdminControls.jsx:13: `NEEDS` is a third copy of the module dependencies, kept as "fallback for an older server". [surplus]
- web/src/CreateBusinessWizard.jsx:153-157: `SPAM_DEFAULTS` copies the spam defaults found in sql/zella_spam_protection.sql:31 and 145 and in onboarding.ts:307-314, with the bounds again in platform.ts:40-41. [hidden link]
- web/src/industryAutomations.js:5-16 and CreateBusinessWizard.jsx:1112-1270: the default and allowed automation settings repeat index.ts:139-200 (`AUTOMATIONS` settings with allowed values) and web/src/automationOptions.js:7-30. [hidden link]
- web/src/CreateBusinessWizard.jsx:1091-1277: `AutomationsStep` hard-codes its own option chips and titles (for example `[[48,"2 days"],...]`) instead of using `AUTOMATION_OPTIONS` (automationOptions.js, used by the CRM's BusinessControls.jsx:71) and `CATALOG` (automationCatalog.js), which the next step, `AutomationSwitchesStep`, already uses. [hidden link]
- web/src/business/shared.jsx:17-32: `LABELS` gives the same capability, trigger, transfer and language keys different words from the wizard. Examples: "Answer questions" versus "Answer customer questions" (wizard:104), and "AI receptionist doesn't know the answer" versus "AI doesn't know the answer" (wizard:118). [hidden link]
- web/src/CreateBusinessWizard.jsx:65 and 74, business/shared.jsx:3, IndustryConfiguration.jsx:20, businessWorkspace.js:5: there are three `TERM_ROWS` copies (with different hints, for example "Each visit or service call" versus "Each time a customer comes in"), plus two `TERM_FALLBACKS` copies. [hidden link]
- web/src/CreateBusinessWizard.jsx:142 and business/shared.jsx:12: `DAYS` is defined twice in the admin side and a third time (as values) in index.ts:134. [hidden link]
- web/src/CreateBusinessWizard.jsx:133 and business/shared.jsx:36: there are two policy-label lists with different words ("Cancellation policy" versus "Cancellation"). [hidden link]
- web/src/onboardingConfig.js:287-296: `DOCUMENT_KINDS`, `DOCUMENT_TYPES` and `DOCUMENT_MAX_BYTES` copy onboarding.ts:43 (`MAX_BYTES`) and the server's `REQUIRED_DOCUMENTS` (lifecycle.ts:383, sent as `required`). [hidden link]
- web/src/VerificationQueue.jsx:18-28 and business/OverviewTab.jsx:70: there are two more hard-coded document-kind label lists ("Professional license" versus "Professional or trade license"). The OverviewTab list hard-codes which two kinds are required. [hidden link]
- web/src/CreateBusinessWizard.jsx:1277-1281 and VerificationQueue.jsx:24-28: there are two document-status maps with different tones for `pending_review` ("neutral" versus "warning"). [hidden link]
- web/src/business/people.js:3: `RESEND_COOLDOWN_MINUTES = 5` is a copy of detail.ts:83. The `resendAt` math (lines 6-9) copies detail.ts:90. [hidden link]
- web/src/businessLifecycle.js:42-46: `RETRYABLE_STEPS` and `retryAction` copy the server's list of retryable setup steps ("The server has the same list"). [hidden link]
- web/src/businessLifecycle.js:30 and 56: `requestWaitHours` and `nextRedrawMs` default to a 24-hour cooldown, which copies lifecycle.ts:45 (`DOCUMENT_REQUEST_COOLDOWN_HOURS`), although the server already sends `cooldownHours`. [hidden link]
- web/src/ownerFormat.js:8-37: `ACTION_LABELS` (28 audit actions) copies `_shared/catalog.json` audit_actions. Two entries already differ ("invitation.sent": "Finished setup, invitation sent" versus the catalog's "Finished setup · invitation sent"). OwnerOverview.jsx:186 uses this copy, while copy/auditActions.js uses the catalog, so the same action reads differently on Overview and on the Activity tab. [hidden link]
- web/src/AuditLogs.jsx:13: a third audit-label path (`catalog.audit_actions[action] ?? ownerFormat.actionLabel(action)`) sits next to copy/auditActions.js:19 `actionLabel`, which also handles `privileged_*` rows. Audit logs and the Activity tab label system rows differently. [hidden link]
- web/src/settings/panels/alertRules.js:59-67: `AREA_KINDS` groups the alert kinds by hand, separately from `catalog.json` alert_kinds. A new alert kind added to the catalog silently lands in "Platform". [hidden link]
- web/src/CreateBusinessWizard.jsx:1774 and business/readiness.js:3-12: there are two label sets for the same `zella_business_readiness` rungs ("Integrations verified" versus "connections verified"). [hidden link]
- web/src/OffersPage.jsx:18-26 and settings/AdminPanels.jsx:1460: two offer-status label lists. OffersPage.jsx:50-55 (`NEEDS`) and AdminPanels.jsx:1461-1466 (`OFFER_CAPS`) are two lists of the capabilities that offers depend on. [hidden link]
- web/src/SecurityAbuse.jsx:18-21, SpamPage.jsx:22-25 and copy/labels.js:51: three spam-status label and tone maps. `under_review` is "warning" for the admin and "info" for the business. [hidden link]
- web/src/SupportTickets.jsx:17-20: the ticket statuses, priorities and tones are local. Overdue judgement is server-side, but the "active" filter (line 122) hard-codes `["open","in_progress"]`. [hidden link]
- web/src/PlanStep.jsx:237 and 301: `v.tier === "pro" ? "Pro" : "Base"` copies `tierName` in businessPlans.js:25 and `PLAN_OPTIONS` in businessList.js:22. [hidden link]

### Readiness and validation recomputed in the browser
- web/src/CreateBusinessWizard.jsx:1731-1771: `reviewRows` computes its own "ok/required" verdict for each step (documents, hours, plan and others), and `Readiness` (line 1775) shows the server's `zella_business_readiness` on the same screen. So two readiness answers are shown that can disagree. [hidden link]
- web/src/CreateBusinessWizard.jsx:2006: `docsReady` (every required kind present and not rejected) is a browser rule. The server's finish check decides the same thing separately. [hidden link]
- web/src/CreateBusinessWizard.jsx:2008-2069: `validate()` copies server rules: the team limit of 50, the "fallback differs from the forwarded number" rule (index.ts:1042, which has its own `sameLine`), and closing time after opening time. Changing one side leaves the other stale. [hidden link]
- web/src/CreateBusinessWizard.jsx:852 and 947: the transfer number is collected twice (Receptionist `transferTo.phone` and Integrations `transferNumber`). setup_sync.ts:25-31 (`transferPatch`) then decides which one wins, a convention spread across two steps and an edge file. [hidden link]

### Non-atomic saves and call order in the wizard
- web/src/CreateBusinessWizard.jsx:2121-2127: the CRM step saves modules and terminology in two separate calls. If the second fails, modules are saved and the step reads as failed with no rollback. [special case]
- web/src/CreateBusinessWizard.jsx:2149-2152: the integrations step saves integrations, and then spam only if `spamAvailable`, as two calls with the same partial-save risk. [special case]
- web/src/CreateBusinessWizard.jsx:2171-2180: only the business, owner and team steps reload after saving (`reloaded = ["business","owner","team"]`). Callers must know which server actions change ids. [hidden link]
- web/src/CreateBusinessWizard.jsx:1638: the wizard fakes a CRM workspace (`w={{ id: businessId, role: "admin" }}`) to reuse the CRM's `CapabilitiesPanel`. That panel's refusal text says "Only owners and admins can change this." (CapabilitiesPanel.jsx:31), which misleads a platform admin. [needless link]

### Four load/error patterns (UX-1)
- web/src/admin/adminOps.jsx:59-71: `useLoad` clears `data` on every reload, so a failed refresh shows an error with no stale data. [hidden link]
- web/src/admin/loadState.jsx:9-27: `useRefreshable` keeps stale data with a warning, and its own comment lists the six pages that use it. [hidden link]
- web/src/settings/SettingsKit.jsx:82-111: `useAsync` keeps data, but `LoadState` (line 107) shows only the error banner whenever `state.error` is set, which hides the stale data. It also shows the raw `err.message` without translation. [hidden link]
- web/src/PlatformMonitoring.jsx:39-51: a fourth, private `useAsync` with no request id or unmount guard, so a late answer can overwrite a newer one. [special case]
- web/src/BusinessesPage.jsx:41, SupportTickets.jsx:67, UsersAccess.jsx:53, PlansPage.jsx:169, IndustryConfiguration.jsx:135, SecurityAbuse.jsx:72, VerificationQueue.jsx:69, AuditLogs.jsx:89, BusinessDetails.jsx:53, IndustryRecords.jsx:47, OffersPage.jsx:163, 633, 895, 1011 and 1090, and OwnerDashboard.jsx:136-157: about 16 hand-rolled `setLoading`/`try`/`catch` loaders sit beside the three hooks, each with its own stale and empty rules. [hidden link]
- web/src/admin/loadState.jsx:29 and PlatformMonitoring.jsx:36: identical `clock` formatters. [hidden link]

### Swallowed errors and silent fallbacks
- web/src/admin/GoLiveChecklist.jsx:14: `optional = (p) => p.catch(() => null)` turns every failure, network errors included, into "not checked", so a failed read looks like an unconfigured item (UX-1). [special case]
- web/src/UsersAccess.jsx:51: `loadRoles().catch(() => {})` drops the error, and `roleExplanation` then claims the role "couldn't be loaded just now", even while it is still loading. [special case]
- web/src/IndustryConfiguration.jsx:150: `catch {}` drops the error text and sets only `loadFailed`, so nothing is logged and the cause is lost. [special case]
- web/src/business/OverviewCards.jsx:159: `catch {}` replaces any `business_pack_catalog` error with one fixed sentence. [special case]
- web/src/BusinessesPage.jsx:37 and 55, and businessList.js:1-43: a whole second list path (`dashboard_data`, unpaged and filtered in the browser) exists for "an older server" that answers "Unknown action". [surplus]
- web/src/BusinessDetails.jsx:33-40: `tab`/`onTab` fall back to the page's own state "for an older shell", but the only caller (OwnerDashboard.jsx:490) always passes both. [surplus]
- web/src/OwnerDashboard.jsx:125: `dashboard_data` "keeps its shape for this (and for Offers), on old and new servers". The shell loads a broad aggregate only to get the industry list for the wizard. [needless link]
- web/src/navigation/AdminPhone.jsx:54-60: the phone badge polls the whole `overview_data` aggregate every 5 minutes just to read `stats.openTickets`, and AdminAlertsBell.jsx:51 polls alerts every 30 s alongside AdminPhone.jsx:44 polling alerts every 60 s. [needless link]

### Several dialog / drawer / table / pager / toast patterns (UX-15)
- web/src/admin/adminOps.jsx:355 (`ReasonDialog`), settings/SettingsKit.jsx:238 (`Confirm`), business/ActionDialog.jsx:10, admin/IncidentDialog.jsx:10, CreateBusinessWizard.jsx:1856 (`UnsavedDialog`) and PlanStep.jsx:282 (`ReviewDialog`): six confirm-dialog implementations. Each sets `role="dialog"`, overlay, focus and busy handling its own way. [hidden link]
- web/src/BusinessDetails.jsx:274-301: the lifecycle confirm is a hand-built dialog with `DialogFocus onClose={null}` and a separate window Escape listener (lines 67-75), even though `business/ActionDialog.jsx` was written for exactly this and the other business tabs use it. [hidden link]
- web/src/SecurityAbuse.jsx:524, 615 and 634, VerificationQueue.jsx:233 and 258, and OffersPage.jsx:134-140 (`Overlay`): more inline dialogs with their own markup (`bd-confirm owner-modal`). [hidden link]
- web/src/admin/adminOps.jsx:321 (`Drawer`), PlansPage.jsx:35-40 (`PlanDrawerFrame`) and SecurityAbuse.jsx:285-294 (`IncidentDrawer`): three drawer frames with the same `owner-modal ao-drawer` markup. PlansPage already imports other parts from adminOps. [hidden link]
- web/src/admin/adminOps.jsx:293 (`DataTable`) and settings/SettingsKit.jsx:279 (`Table`), plus raw `<table>` markup in 20 other admin files (OffersPage has 4, SecurityAbuse 3, PlansPage and IntegrationsPage 2 each): no single table pattern. [hidden link]
- web/src/admin/adminOps.jsx:268, settings/AdminPanels.jsx:238, settings/CallingUsagePanels.jsx:41 and BusinessesPage.jsx:280: four pagers with different words ("page 1 of 3" versus Previous/Next only). [hidden link]
- web/src/OwnerOverview.jsx:34 (op-pill), settings/SettingsKit.jsx:24 (zs-pill), BusinessUI.jsx:44 (ba-pill) and CreateBusinessWizard.jsx:442 (wiz-badge): four status-chip components with different class families. Only two of them humanize the text. [hidden link]
- web/src/OwnerOverview.jsx:19 and admin/adminOps.jsx:178 (`Panel`), business/shared.jsx:70 (`Card`) and settings/SettingsKit.jsx:10 (`Card`): four section containers. OwnerOverview's private `Panel` is a near copy of adminOps's. [hidden link]
- web/src/admin/adminOps.jsx:344, settings/SettingsKit.jsx:28 and business/shared.jsx:57: three `Facts` components with different prop names (`rows` versus `items`) and different empty words. [hidden link]
- web/src/admin/adminOps.jsx:257, settings/SettingsKit.jsx:49, CreateBusinessWizard.jsx:403 and BusinessAdminControls.jsx:15 (`Switch`): four toggle and switch components. [hidden link]
- web/src/admin/adminOps.jsx:82-83 (`when`, which gives "Never" through `formatDateTime`), settings/SettingsKit.jsx:307 (`when`, which gives "None" through its own `toLocaleString`) and VerificationQueue.jsx:30 (a third `when`): one name, three formats and three empty words. [hidden link]
- web/src/settings/SettingsKit.jsx:308 (`money(n, currency)`, major units), PlanStep.jsx:25 and settings/BillingPanels.jsx:14 (identical `money(cents)`), and businessPlans.js:4 (`money(cents, currency)`): four money formatters, one of which takes major units. That makes DB-11 minor units easy to get wrong (see AdminPanels.jsx:477 and 618). [hidden link]
- web/src/admin/adminOps.jsx:398 and navigation/PhoneNav.jsx:177: two different `useToast` hooks. The shell uses PhoneNav's, the ops pages use adminOps's, so toasts appear in two places. [hidden link]

### Pages duplicated across the shell and Settings
- web/src/settings/AdminPanels.jsx:193-236: Settings > "All businesses" is a second business list (`tenants_search`, with its own filters, `Pager` and `Table`) alongside the Businesses page (`businesses_list`, BusinessesPage.jsx). [hidden link]
- web/src/settings/AdminPanels.jsx:194: a private `businessState` gives "Canceled" the tone "danger", while ownerFormat.js:121 gives it "neutral". The same business shows different chips on the two lists. [hidden link]
- web/src/settings/AdminPanels.jsx:206: the onboarding-step filter hard-codes the `onboarding_status` values (16 items), separately from wizardProgress.js `RESUME_AT` and ownerFormat.js `STAGE_LABELS`. businessList.js:11-20 has yet another stage list. [hidden link]
- web/src/settings/AdminPanels.jsx:285-306: Settings > Lifecycle lists suspended and cancelled businesses through three `tenants_search` calls, while the lifecycle actions themselves are on BusinessDetails.jsx:129-161. One feature is split across two pages. [hidden link]
- web/src/OwnerDashboard.jsx:283-306 and 499-561: each page that has a phone tab (Overview, Businesses, Support, Platform operations, Verification, Audit logs) is rendered in two places with slightly different props. Overview gets `refreshRef` only in the phone copy, and Businesses opens a sheet or a page depending on the copy. [hidden link]
- web/src/settings/AdminPanels.jsx: 24 `Needs` placeholder panels (for example `AiTesting` at line 773) are registered as Settings pages that only say "not available yet". [surplus]
- web/src/settings/AdminPanels.jsx:25: `const call = (action, payload) => callOwnerFunction(action, payload)` is a pure pass-through wrapper. [surplus]

### Other special cases
- web/src/admin/TemplateVersions.jsx:10: `canRetire` (an industry override, or a non en-US platform version) copies the database's retire rule in the browser. [hidden link]
- web/src/SupportTickets.jsx:42-44: a client-side keyed write queue serializes `ticket_update` calls because "the server has no version check". Concurrency is handled in the browser instead of by a database version or `updated_at` guard (DB-9). [hidden link]
- web/src/settings/BusinessLeadPanels.jsx:475 and settings/DeleteAccount.jsx:18: the business-side settings panels in the same `settings/` folder use `w.role === "owner"`. The folder mixes admin and business panels (AdminPanels next to BillingPanels and BusinessLeadPanels), and both sides share SettingsKit. [needless link]

## Fix ideas

- Move the server client and the error translator into one small module (for example `web/src/admin/api.js`): `callOwnerFunction`, `rpc`, `friendlyError` with one code table, and one `isNotDeployed(error)`. The wizard, OwnerOverview and mfa.js then import it instead of owning it. This also breaks the adminOps -> OwnerOverview -> CreateBusinessWizard cycle.
  - CreateBusinessWizard.jsx:29; mfa.js:114; OffersPage.jsx:99-109; PlatformMonitoring.jsx:20-31; settings/AdminPanels.jsx:25; admin/adminOps.jsx:12, 18-56
  - the PGRST202 detectors (adminOps.jsx:46, PlatformMonitoring.jsx:155, BillingRecords.jsx:11, BusinessEmails.jsx:88, AdminPanels.jsx:1034, AlertRules.jsx:16, PersonalPanels.jsx:304, CreateBusinessWizard.jsx:1783)
  - the "Unknown action" copies (ActionDialog.jsx:23, OverviewTab.jsx:29)
  - the admin panels that use BusinessShared.friendly (AccountDeletions.jsx:3, TicketThread.jsx:3, BillingPanels.jsx:3, CallingUsagePanels.jsx:3, PersonalPanels.jsx:6)

- Make one admin UI kit (Pill, Panel/Card, Facts, Toggle, Table with built-in pager, Dialog with reason field, Drawer, Toast, `when`/`money` formatters) and delete the copies in the page files and in SettingsKit and business/shared. This answers UX-15 directly.
  - OwnerOverview.jsx:19 and 34; adminOps.jsx:16, 178, 257, 268, 293, 321, 344, 355 and 398; SettingsKit.jsx:10, 24, 28, 49, 238, 279, 307 and 308
  - business/shared.jsx:57, 70 and 85; CreateBusinessWizard.jsx:403, 442, 1856 and 2367; PlanStep.jsx:25 and 282; BillingPanels.jsx:14
  - BusinessAdminControls.jsx:15; BusinessDetails.jsx:67-75 and 274-301; SecurityAbuse.jsx:285, 524, 615 and 634; VerificationQueue.jsx:30, 233 and 258; OffersPage.jsx:134
  - PlansPage.jsx:35; IncidentDialog.jsx:10; AdminPanels.jsx:238; CallingUsagePanels.jsx:41; BusinessesPage.jsx:280

- Keep one load hook, with `useRefreshable`'s semantics (stale data kept, request id, translated error), and one `LoadNotice`, and move every page onto them.
  - adminOps.jsx:59; SettingsKit.jsx:82 and 106; PlatformMonitoring.jsx:39; loadState.jsx:29 and PlatformMonitoring.jsx:36 (clock)
  - the 16 hand-rolled loaders listed above; GoLiveChecklist.jsx:14; UsersAccess.jsx:51; IndustryConfiguration.jsx:150; OverviewCards.jsx:159

- Give the shell one `access` object and pass it to every page as the same thing. Have the server send capabilities ("may delete drafts", "may approve offers", "may change sensitive flag", "may decide billing") in `me_admin`, so no page compares role names. Then delete the duplicate `can`s, the extra `me_admin` fetches and the role literals.
  - adminOps.jsx:432; AdminPanels.jsx:24, 141, 357, 695, 711 and 1459-1470; SecurityAbuse.jsx:64; RecordingPolicy.jsx:15-16; BusinessExport.jsx:23; OperationalRules.jsx:56 and 74; PurgeRuns.jsx:18; DataRetention.jsx:22
  - ProviderOrders.jsx:18; BillingRecords.jsx:39; IndustryConfiguration.jsx:119 and 530; AIAgents.jsx:91; PlansPage.jsx:147; SettingsPage.jsx:149; UsersAccess.jsx:25-26 and 69
  - businessLifecycle.js:5; OwnerDashboard.jsx:490-561 (the four prop shapes)
  - Let the server also name the sidebar permission for each page, or derive it from one shared table, to fix OwnerDashboard.jsx:49-68.

- Extend `_shared/catalog.json` into the single label and value catalog shared by web and edge: admin roles and labels, the receptionist option lists (personalities, languages, capabilities, escalation triggers, transfer types, terminology keys, days, policies), document kinds and limits, readiness rungs, spam, offer and ticket statuses, and alert areas. Add a drift test like the existing audit one. index.ts and settings.ts then import the same list (edge change), and the web copies can go.
  - CreateBusinessWizard.jsx:65, 74, 89-148, 1277 and 1774; business/shared.jsx:3-41; IndustryConfiguration.jsx:20; businessWorkspace.js:5; onboardingConfig.js:287-296; VerificationQueue.jsx:18-28; OverviewTab.jsx:70; readiness.js:3
  - UsersAccess.jsx:16-20; AdminPanels.jsx:411 and 1460-1466; OffersPage.jsx:18-55; SecurityAbuse.jsx:18-21; SpamPage.jsx:22-25; SupportTickets.jsx:17-20; alertRules.js:59-67; adminPermissions.js:12; adminAccess.js:20-25; PlanStep.jsx:237 and 301

- Delete `ownerFormat.ACTION_LABELS` and the local label in AuditLogs, and use only `copy/auditActions.actionLabel`, which reads the catalog.
  - ownerFormat.js:8-41; AuditLogs.jsx:13; OwnerOverview.jsx:186

- Read module dependencies, cooldowns and required documents only from the server's answers (`requires`, `cooldownHours`, `required`, `retryable`), and delete the web copies. Where the answer lacks a field today, add it to the edge answer.
  - CreateBusinessWizard.jsx:81-87, 636, 646, 678, 1350 and 2006; BusinessAdminControls.jsx:13; business/people.js:3-9; businessLifecycle.js:30, 42-46 and 56; onboardingConfig.js:287-296

- Move industry onboarding and automation defaults into industry configuration data (new migration: add booking kind, detail fields, default length, arrival window, default capabilities and spam booking limit to `industry_configurations`, generated per industry, BIZ-10). Have setup_load return the effective defaults, so the wizard and `isPreferred` read the business's effective configuration. Then `industryAutomations.js` and `ONBOARDING_BY_INDUSTRY` go, and the server stops trusting `appointments` from the browser.
  - industryAutomations.js:5-101; automationCatalog.js:30-32; onboardingConfig.js:268-281; CreateBusinessWizard.jsx:153-157, 301, 336, 357-360, 1993-2004, 2100-2110 and 2291; onboarding.ts:104 and 307-314 (edge); sql/zella_spam_protection.sql:145 (new migration to make it the single default source)

- Let the wizard show the server's verdicts only: use `zella_business_readiness` and the server's validation errors (InputError text) for the review and step checks, and drop `reviewRows`' own ok/required logic and the validate() copies of server limits. Make one combined save action per step (edge) so the CRM and integrations steps cannot half-save.
  - CreateBusinessWizard.jsx:1731-1771, 2006, 2008-2069, 2121-2127, 2149-2152 and 2171-2180; setup_sync.ts:25-31 together with the two transfer-number fields (852 and 947), which should be collected once

- Use one automation options source for the wizard and the CRM: render `AutomationsStep` from `AUTOMATION_OPTIONS` and `CATALOG`. Better still, have the server send the allowed values it already validates in index.ts:139-200.
  - CreateBusinessWizard.jsx:1091-1277; industryAutomations.js:5-16; automationOptions.js:7-30

- Split the 1,507-line `settings/AdminPanels.jsx` by area, and remove the Settings pages that duplicate top-level pages (All businesses, Lifecycle) or are only placeholders. The top-level ops pages then import small panels rather than the Settings mega-file, and the business-side settings panels move out of the shared `settings/` folder.
  - AdminPanels.jsx:25, 193-236, 238, 285-306 and 773 (plus the 23 other `Needs` placeholders); VoiceNumbersPage, MessagingPage and AutomationsPage imports; SettingsPage.jsx:13-14; settings/PersonalPanels.jsx `uploadImage` (move to its own module)

- Put the page list in one place: the shell renders each page from one `NAVIGATION` entry, with its component and props, instead of two ternary chains.
  - OwnerDashboard.jsx:283-306 and 499-561

- Move the MFA and session audit fully into the database (zella_admin_sessions.sql already writes `admin.mfa_added`), and route every admin and member security action through one server action, so the browser stops choosing paths. Remove the localStorage retry queue and the unaudited sign-out fallback once the migration is confirmed applied.
  - mfa.js:85-110, 130-180 and 186-201; PersonalPanels.jsx:153-176 and 297-306; adminAccess.js (split its five helpers into the pages that use them)

- Remove the old-server fallbacks once the current edge function is deployed everywhere (BE-6 says the deployed version equals the reviewed source).
  - BusinessesPage.jsx:37 and 55; businessList.js:1-43; BusinessDetails.jsx:33-40; BusinessAdminControls.jsx:13; OwnerDashboard.jsx:125

- Add a version or `updated_at` guard to `ticket_update` (new migration and edge change), so SupportTickets does not need a client write queue.
  - SupportTickets.jsx:42-44

### Links to the business CRM side (for the other reviewer)
- `settings/SettingsKit.jsx`, `settings/PersonalPanels.jsx`, `settings/CapabilitiesPanel.jsx` and `settings/panels/TicketThread.jsx` are shared by admin Settings and BusinessSettings.jsx. The wizard embeds `CapabilitiesPanel` with a fake workspace (CreateBusinessWizard.jsx:1638).
- The admin side imports `BusinessUI.jsx` (Icon, Pill, ErrorBoundary; 24 files), `BusinessShared.friendly` (5 settings panels) and `crm/paging.js` (BusinessesPage.jsx:11); mfa.js imports `crm/workspaceScreen.js`. In the other direction, `BusinessAdminControls.jsx`, `BusinessDetails.jsx` and `navigation/AdminPhone.jsx` import `CreateBusinessWizard` and `OwnerOverview`. The BusinessApp graph does not reach the wizard (checked with the reachability script).
- `automationCatalog.js` and `industryAutomations.js` feed the admin wizard, the admin business page and the CRM's automation screens. `automationOptions.js` is CRM-only today, while the wizard keeps its own copy.
- Spam-status labels are copied between SecurityAbuse.jsx (admin) and SpamPage.jsx (CRM), with different tones.
