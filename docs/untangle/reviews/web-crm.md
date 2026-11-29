# Web app: business CRM side (web/src, origin/main 9835ed12)

Paths are relative to `/home/user/wtmain/web/src` unless they start with `sql/` or `supabase/`. The import graph
came from a read-only node script (`scratchpad/untangle/crmtool/graph.mjs`: fan-in, churn since 2026-01-01, cycles,
CRM-to-admin edges, files nothing imports). I read every finding in the code.

## Summary

- `App.jsx` statically mounts `BusinessApp.jsx` (943 lines, 37 commits). It owns routing, auth and MFA gating,
  workspace selection, phone and desktop shells, three pollers and a 40-way `pageView` switch. Each page is a large
  `Business*.jsx` module that builds its own Supabase queries.
- Five grab-bag modules hold most of the code and imports. `BusinessUI.jsx` has 86 importers. `BusinessShared.jsx`
  has 45 and mixes React widgets, a load hook, error wording, label maps and booking-availability rules.
  `BusinessWork.jsx` (26 commits) holds a person picker, callback constants, tasks, waitlist, the notification bell,
  the lead tab and go-live. `navigation/phoneHelpers.js` (16 commits) mixes gesture maths, undo queues, a keepalive
  network sender and admin strips. `CreateBusinessWizard.jsx` (36 commits, 2,434 lines) exports `callOwnerFunction`
  to 43 files.
- Business rules are decided in the browser:
  - Booking availability and conflict checks (`findConflict`, `availabilityAt`, `resourceRefusal`).
  - Appointment status changes, walk-ins and reschedules, written as direct table inserts and updates from 6 files.
  - Report and Today KPIs computed from capped row dumps.
  - Template precedence.
  - Role lists, copied in 15+ places, while some screens already ask the database (`can_edit`).
- Industry behavior is code. There are 5 separate industry tables in JS (`todayConfig`, `BOOKING_FIELDS`,
  `phoneTabs`, `onboardingConfig`, `industryAutomations`) and 2 copies of a hospitality regex. They are keyed by two
  different industry identities: slug and display name.
- Labels and state lists are copied per screen:
  - Priority tone appears 4 times, lead stages 3 times, source labels twice, appointment status 3 times and
    terminology keys 5 times.
  - Money formatters appear 8 times and error translators 8+ times.
  - The "function missing" detectors appear 12+ times.
- The fetch, loading and error pattern is written at least 5 ways: `useLoad`, `useAsync`, admin `useLoad`,
  `useServerPages`, and about 30 hand-rolled `let active` effects. They translate errors differently.
- Stable code imports volatile code:
  - `BusinessUI` (the design-system root) imports phone navigation, which imports `phoneHelpers`.
  - `crm/paging` imports `BusinessShared`.
  - `App` imports the admin wizard.
  - The CRM imports the edge-function folder `supabase/functions/_shared/pageKeys.js`.

## Problems

### Business rules decided in the browser (NN-6, ARC-2)

- `BusinessShared.jsx:237` `findConflict` decides whether a booking clashes with staff hours, breaks, time off or
  resource blocks. It runs in `BusinessForms.jsx:268`, `:446`, `BusinessPages.jsx:513` and `BookingPanel` before the
  database guard (`sql/zella_booking_buffers.sql:55`). The browser and the database must agree on what "unavailable"
  means. [hidden link]
- `BusinessShared.jsx:208` `availabilityAt` re-implements staff working hours, breaks and blocked time in JS. The
  same rule lives in the database's booking-choice functions (`zella_booking_choices`, `zella_booking_rules`).
  [hidden link]
- `schedulingLogic.js:19` `resourceRefusal` copies the database's "a blocked room, chair or bay can't be overridden"
  rule. Three callers run it (`BusinessForms.jsx:443`, `BusinessPages.jsx:480`, `:511`). [hidden link]
- `BusinessForms.jsx:276` inserts straight into `appointments` from the browser, with `status: "scheduled"` and an
  optional `metadata.allow_overlap`. `zella_book_appointment` exists, so staff booking skips the named rule function.
  [hidden link]
- `BusinessMore.jsx:117` and `:126`: the walk-in modal inserts a `customers` row directly when there is only a name,
  but calls `zella_staff_add_customer` when there is a phone. It then inserts an `appointments` row with a hard-coded
  30-minute length, `status: "confirmed"` and `checked_in_at`. That is two creation paths with different rules.
  [special case]
- `BusinessForms.jsx:455` and `BusinessPages.jsx:483` build the same reschedule update twice:
  - status back to scheduled, `checked_in_at` cleared, `staff_id` swapped;
  - a "Rescheduled from …" note added to the description;
  - `updated_at` set by the client.

  These two must change together, and no `zella_*` reschedule function owns them. [hidden link]
- `BookingPanel.jsx:158` and `:162`, `BusinessToday.jsx:416` and `:423`, `BusinessShared.jsx:178`: appointment
  status changes (no_show, confirmed, completed, cancelled, check-in) are direct `appointments.update` calls. Each
  caller decides the side fields: only `BookingPanel` stamps `cancelled_at`, and every caller sets `updated_at` by
  hand. [hidden link]
- `BusinessProfile.jsx:224-238`: the opt-out flags (`do_not_contact`, `do_not_call`, `do_not_sms`, `do_not_email`)
  are saved in the same generic `customers.update` as name and notes. Whether a member may clear an opt-out (NN-8)
  is not decided by a named rule function. Opt-out state also lives in the People and consent panel
  (`peopleLogic.js`, `contact_consents`). [hidden link]
- `BusinessPages.jsx:203` and `:259`, `BusinessTeam.jsx:57-58` and `:161`, `BusinessKnowledge.jsx:127` and
  `:151-152`, `settings/BusinessLeadPanels.jsx:170-321` are more direct table writes:
  - blocked times, staff members, knowledge items, lead rules and lead questions;
  - a knowledge item's status is set to "processing" or "archived" from the browser;
  - lead rule `sort_order` is rewritten in a client loop of N updates.

  [hidden link]
- `BusinessToday.jsx:312-336` runs about 20 parallel table reads and computes the KPIs in JS:
  - bookings, guests, AI calls, missed calls, "open missed", top customers by 90-day visits, a 7-day chart;
  - each read is capped (`limit(500)`, `2000`, `3000`, `5000`), so a busy business is undercounted without any
    warning (SCL-4, UX-1).

  [special case]
- `BusinessToday.jsx:362` defines "missed and not followed up" as `status === "missed" && !metadata.followed_up_at`.
  The same rule is copied in `BusinessCalls.jsx:83` and `:263`, `BusinessMore.jsx:293` and `BusinessToday.jsx:587`,
  while the write path is `zella_call_mark_followed_up`. [hidden link]
- `BusinessMore.jsx:264-296`: Reports computes answered, missed, follow-up, average length, no-show rate and
  hand-offs in the browser from up to 5,000 rows per table. Next to it, `zella_performance_review` (`:271`) is a
  second source of report truth for the same page. [hidden link]
- `BusinessPages.jsx:39-44`: the Customers page loads `select("*")` of up to 1,000 customers, then filters, searches
  and pages them in the browser (SCL-1). Leads, Calls, Records and Inbox already use server pages through
  `useServerPages`. [special case]
- `BusinessMore.jsx:31-34`: Needs attention reads the newest 200 `needs_human` calls, then splits open and closed in
  JS with `isOpenEscalation`. An open escalation older than the newest 200 never shows. [special case]
- `BusinessSettings.jsx:724-753`: Data export pages through `customers`, `appointments` and `calls_view` in
  1,000-row steps from the browser, stops at 50,000, and builds the CSV client-side. No export function writes an
  audit record (PRV-3, SEC-18). The admin side has its own audited export (`settings/panels/BusinessExport.jsx`).
  [hidden link]
- `templatePrecedence.js:1-24` re-implements `zella_resolve_template` precedence (business, then industry, then
  platform, newest first) to show "In use". `BusinessSettings.jsx:1109-1117` feeds it raw template rows.
  [hidden link]
- `business/languagePlan.js:3` and `:34`: `planRefusal` "mirrors `zella_language_plan_refusal`". It is used by the
  admin `LanguagesCard`, and `settings/LanguagePanel.jsx:3` imports from the admin `business/` folder.
  [hidden link]
- `BusinessSettings.jsx:296-305`: `ROLE_ROWS` hard-codes the permission matrix (§27) shown to owners. It changes
  separately from the database's role checks it claims to describe. [hidden link]
- `workflowLogic.js:34`: `creditBalance` adds up the credits ledger in the browser. The database must compute the
  same balance to refuse an overdraw. [hidden link]
- `peopleLogic.js:56` `consentGivers` decides who may give consent (self, primary contact, active link with
  "approve"). It copies the server's `NOT_AUTHORIZED_GIVER` rule. [hidden link]
- `BusinessForms.jsx:191-193`: if the staff list fails to load, the error is dropped (`if (!staffError)`). Then
  `findConflict` finds no member, so the hours and breaks check passes without a word: it fails open. [special case]

### Role lists copied instead of asked (TEN-9, NN-6)

- `navigation/navConfig.js:28-30` exports `LEAD_ROLES`, `MANAGE_ROLES` and `WORK_ROLES`, but no other file imports
  them. The same arrays are redefined in 12 files:
  - `BusinessSettings.jsx:43-44`, `settings/BusinessLeadPanels.jsx:11-12`, `BusinessScheduling.jsx:11`,
    `BusinessControls.jsx:12`, `BusinessReceptionist.jsx:16`, `BookingMessages.jsx:15`, `BusinessToday.jsx:80`;
  - `navigation/CrmPhone.jsx:12`, `BookingPanel.jsx:19`, `BusinessTables.jsx:27`, `BusinessDataRights.jsx:13-14`,
    `BusinessProfile.jsx:83`.

  [hidden link]
- `BusinessApp.jsx:292`, `:364`, `:368`, `:453`, `:509` and `:620`, `BusinessWork.jsx:741`, `BusinessMore.jsx:474`,
  `:530` and `:589`, `RecordWorkflow.jsx:44`, `settings/CapabilitiesPanel.jsx:44` and `:100`,
  `BusinessDrafts.jsx:81`: inline `["owner", "admin", ...].includes(role)` checks, about 40 in all. [hidden link]
- `BusinessTables.jsx:27` vs `:487`: one file uses two role sets for "can edit tables". `TablesPage` lets staff edit;
  `TableSetup` does not. [hidden link]
- `BusinessHours.jsx:54`, `BusinessOnCall.jsx:125`, `BusinessPeople.jsx:95`, `settings/VoicePanel.jsx:35`,
  `settings/CrossSellPanel.jsx:54` and `BusinessSettings.jsx:237` and `:530` already read `can_edit` from the
  database. The rest of the CRM guesses from role arrays, so "who may edit" has two mechanisms. [hidden link]

### Industry-specific branches (BIZ-10)

- `todayConfig.js:18-40` `TODAY_BY_INDUSTRY` maps 21 industry slugs to arrival words, guest columns, walk-in buttons,
  staff columns and "connect" cards. That is industry configuration kept in code rather than the industry config.
  [special case]
- `todayConfig.js:60-72` `BOOKING_FIELDS`: a second per-slug table of booking-panel fields, such as "Pet and notes"
  for vet and "Vehicle and notes" for automotive. [special case]
- `navigation/phoneTabs.js:19-21` and `:76-82`: the `CLINICS` and `RESTAURANTS` slug sets decide the Tables and
  Check-ins tabs. Check-ins require a clinic slug even when the `checkins` capability is on. The file's comment says
  "todayConfig.js uses the same slugs", which is a hidden link. [special case]
- `BusinessApp.jsx:280`: `industry.slug === "restaurant"` picks "Seat a walk in" over "Add a walk in". [special case]
- `BusinessForms.jsx:181` and `BusinessCheckIns.jsx:134` guess "hospitality" by regex over the industry name and the
  appointment word (`/restaurant|cafe|…|catering/`). Today, the calendar and `BookingPanel` decide the party-size
  field with `cfg.guests` by slug instead. That is three rules for one field, and the database requires
  `PARTY_SIZE_REQUIRED`. [hidden link]
- `industryAutomations.js:81-101` keeps per-industry automation defaults in JS, keyed by a normalized display name
  (`"beautysalon"`). `automationCatalog.js:29` `isPreferred` derives "Preferred for this business" from it, and
  `BusinessControls.jsx:212-213` uses that in the CRM. The CRM shows its industry preference from a browser table,
  not the industry config. [hidden link]
- `onboardingConfig.js:268-279` keeps per-industry onboarding questions and capabilities, plus
  `spamBookingLimit` (`:25`, `:31`, `:51`, `:69`), which is a per-industry security default in JS. CRM
  `BusinessReceptionist.jsx:1` and `onboarding/IdentityScreen.jsx:2` import from this admin-wizard module.
  [special case]
- Industry identity is two keys:
  - `workspace.industry` is a display name, read in `BusinessCheckIns`, `BusinessForms`, `BusinessControls` and
    `BusinessRecords`;
  - `nav.data.industry.slug` is a slug, read by `todayConfig`, `phoneTabs` and `BookingPanel`.

  `automationCatalog` keys on the name, `todayConfig` on the slug. [hidden link]
- `BusinessForms.jsx:224`: `["pets", "vehicles", "properties", "sites", "units", "equipment", "children"]` is a
  hard-coded list of industry record-type keys that are auto-picked as "assets". [special case]
- `peopleLogic.js:40-45` `KEY_GROUPS` maps industry record-type key words (child, pet, unit, policy, matter …) to
  suggested relationship kinds. [special case]
- `BusinessRecords.jsx:423` and `:657`, `navigation/useWorkspaceNavigation.js:43`: the
  `` `${industry} operations` `` fallback label appears 3 times. A comment in `BusinessRecords` says it must equal
  the sidebar's. [hidden link]

### Labels and status lists copied (ARC-7, BRD-4)

- `BusinessToday.jsx:29`, `BusinessWork.jsx:22`, `BusinessLeads.jsx:14`, `BusinessInbox.jsx:15`: `PRIORITY_TONE` is
  defined 4 times. The priority words are inlined 6 more times with different text ("High" vs "High priority":
  `BusinessCallbacks.jsx:119` and `:313`, `BusinessWork.jsx:325`, `BusinessInbox.jsx:348`). [hidden link]
- `BusinessToday.jsx:24-28` `SOURCE` vs `BusinessShared.jsx:10-13` `SOURCE_LABELS` give one source enum different
  words: website is "Online" vs "Website", voice is "AI receptionist" vs "Voice AI". [hidden link]
- `BusinessShared.jsx:14-15` `APPT_LABEL` and `APPT_TONE` duplicate `copy/labels.js:29` (scheduled, confirmed,
  no_show). `BusinessToday.jsx:460` `STAGE` and `BusinessCalendar.jsx:204` restate "Canceled" and "No show" a third
  time. [hidden link]
- Lead stages are listed 3 times, and the tone logic is copied inline twice:
  - `BusinessWork.jsx:636` `STAGES`;
  - `BusinessLeads.jsx:18-25` `COLUMNS` and `CLOSED`;
  - the inline tone ternaries at `BusinessLeads.jsx:183` and `:299`, and `BusinessWork.jsx:670`.

  [hidden link]
- `BusinessWork.jsx:97-101` `CB_STATUS` relabels states that `copy/labels.js` already labels, with different words
  ("Done" vs "Completed", "Reached" vs "Contacted"). [hidden link]
- The after-hours mode labels are written twice, in different words:
  - `BusinessReceptionist.jsx:18-20` ("Take a message and create a callback");
  - `BusinessSettings.jsx:379` ("Takes a message and creates a callback").

  [hidden link]
- Terminology keys are listed 5 times:
  - `businessWorkspace.js:3-7` `FALLBACK_TERMS`, `BusinessSettings.jsx:783` `TERM_KEYS`;
  - `business/shared.jsx:5`, `IndustryConfiguration.jsx:22`, `CreateBusinessWizard.jsx:67`.

  [hidden link]
- `BusinessUI.jsx:120` `personName`, `peopleLogic.js:37` `personLabel`, `BusinessWork.jsx:264`,
  `BusinessAutomationRuns.jsx:162`, `BusinessApp.jsx:175`: five ways to show a person's name, with different
  fallbacks (company name, phone, email, "Unnamed"). [hidden link]
- `BusinessApp.jsx:414` builds initials inline, copying `BusinessUI.jsx:125` `initials`. [hidden link]
- Money formatting is implemented 8 times:
  - `BusinessMoney.jsx:22`, `settings/BillingPanels.jsx:14`, `settings/SettingsKit.jsx:308`, `businessPlans.js:4`;
  - `PlanStep.jsx:25`, `OffersPage.jsx:126`, `business/OverviewCards.jsx:46`, `onboarding/steps.js:306`.

  `SettingsKit.money` treats its input as major units while the others take cents (DB-11, BIL-7). [hidden link]
- `BusinessSettings.jsx:568` shows `` `$${p.price_monthly}` `` from `plans.price_monthly` with a hard-coded dollar
  sign, ignoring `currency`. `settings/BillingPanels.jsx:87` shows `price_cents` for the same plans: two price fields
  and two formats. [hidden link]
- Two same-named time helpers behave differently:
  - `settings/SettingsKit.jsx:307` `when` formats in the viewer's browser time zone and is used about 15 times in
    `BusinessSettings`, `BusinessLeadPanels` and `CallingUsagePanels`;
  - `BusinessWork.jsx:23` `when` takes the business's time zone.

  [hidden link]
- `businessTime.js:64` `formatTime(value, tz)` vs `lib/format.js:40` `formatTime(value)`: two exports with one name
  and different zone semantics. Inline `toLocaleTimeString({ timeZone })` copies also sit in
  `BusinessShared.jsx:233` and `:268-270`, `BusinessForms.jsx:452` and `BusinessPages.jsx:482`. [hidden link]
- `BusinessToday.jsx:37` `minutes` and `BookingPanel.jsx:21` `mins` compute the same appointment length.
  [hidden link]

### Error translation copied (ARC-7, UX-10)

- `BusinessShared.jsx:150` `CODES` and `:278` `CODE_MESSAGES`: one file has two code-to-words tables that disagree on
  `NOT_ALLOWED`. `friendly` and `explain` pick between them depending on which function the screen happened to
  import. [hidden link]
- Each module has its own error translator:
  - `peopleLogic.js:68`, `schedulingLogic.js:111`, `workflowLogic.js:93`, `leadCreate.js:14`;
  - `settings/voiceChoices.js:19`, `settings/CrossSellPanel.jsx:19`, `settings/PersonalPanels.jsx:21`;
  - `BusinessSettings.jsx:46-56` `SAY`, `onboarding/steps.js:225`.

  The database codes they map (`NOT_ALLOWED`, `NOT_FOUND`, network) are restated in each one. [hidden link]
- The "function or table not deployed yet" detector is copied 12+ times:
  - `BusinessShared.jsx:168`, `SpamPage.jsx:32`, `ScorecardsPage.jsx:10`, `ReviewsPage.jsx:27`,
    `BusinessToday.jsx:93`, `navigation/useWorkspaceNavigation.js:23`;
  - `BusinessWork.jsx:514` and `:750`, `BusinessControls.jsx:194`, `BusinessTeam.jsx:142`, `BusinessForms.jsx:204`;
  - `BusinessAuth.jsx:25`, `UsageLive.jsx:40`, `onboarding/steps.js:138`.

  Each one matches a different mix of `PGRST202`, `PGRST205` and `42P01` and different message text. [hidden link]
- Reading the edge-function error body (`error.context?.json()`) is copied 10 times:
  - `BusinessSettings.jsx:614` and `:654`, `BusinessMore.jsx:494`, `BusinessAccess.jsx:36`, `recordFileCheck.js:24`;
  - `onboarding/api.js:29` and `:90`, `mfa.js:118`, `Reschedule.jsx:18`, `WaitlistOffer.jsx:14`.

  [hidden link]
- `navigation/useWorkspaceNavigation.js:37-48`, `navigation/navConfig.js:142`, `navigation/phoneTabs.js:76-80`,
  `settings/PersonalPanels.jsx:301-304`: "older database" fallback code paths stay in the CRM for migrations that
  are already applied. [surplus]

### Fetch, loading and error pattern copied

- `BusinessShared.jsx:80` `useLoad` and `settings/SettingsKit.jsx:82` `useAsync` are near-identical hooks with
  different error words. `useLoad` runs `friendly()`. `useAsync` shows the raw `err.message` (SEC-14, UX-10) through
  `LoadState` (`:107`, "Couldn't load this: {raw}"). `admin/adminOps.jsx:59` and `PlatformMonitoring.jsx:39` are a
  third and fourth copy. [hidden link]
- About 30 hand-rolled `let active/live = true` loaders sit beside the hooks:
  - `BusinessToday.jsx` (4), `BusinessForms.jsx` (4), `BookingPanel.jsx` (3), `BusinessApp.jsx:172`;
  - `navigation/CrmPhone.jsx:31`, `BusinessWork.jsx:510`, `UsageLive.jsx`.

  Each handles staleness and errors its own way. [hidden link]
- `BusinessApp.jsx:202-223` `countAttention` polls open escalations every 60 s. `navigation/CrmPhone.jsx:27-38`
  `useCrmSignals` polls the same `calls_view needs_human && escalation_resolved_at is null` query every 60 s, and
  re-runs whenever `attention` changes. The sidebar badge and "Needs you now" come from two reads that can disagree,
  although `CrmPhone.jsx:65` says they "always match". [hidden link]
- `BusinessWork.jsx:468` and `:540`: the notification bell polls `staff_notifications` every 20 s. It is a third
  poller, owned by a page module rather than the shell. [needless link]
- The open-escalation predicate is written 4 times:
  - `BusinessProfile.jsx:25` `isOpenEscalation`;
  - the query filters at `BusinessApp.jsx:209` and `navigation/CrmPhone.jsx:38`;
  - the client filter at `BusinessMore.jsx:36`.

  [hidden link]
- The Today and Tasks undo flows are written twice:
  - `BusinessToday.jsx:426-445` and `BusinessWork.jsx:220-237` copy the deferred `zella_complete_task` flow (commit,
    revert, beacon, toast);
  - Today also keeps a non-phone branch that calls the same RPC directly.

  "Task marked done" shows before the server confirms (UX-2). [hidden link]

### Giant components and grab-bag modules

- `BusinessApp.jsx:118-640` `Workspace` changes for many reasons: routing, nav, three pollers, phone shell, desktop
  shell, quick actions, walk-in time maths (`:136-142`), the plan-continue RPC (`:187`) and a 40-branch `pageView`
  (`:321-383`). The file has 37 commits, and its CRM co-change pairs are `BusinessWork` (8) and `phoneHelpers` (6).
  [needless link]
- `BusinessApp.jsx:71-75` `KNOWN_PAGES` restates every page key in `navigation/navConfig.js:42-104` `NAV_ITEMS`, the
  `pageView` switch and `supabase/functions/_shared/pageKeys.js:1` (whose comment points back at `KNOWN_PAGES`). A
  new page must be added in 3 to 4 places. [hidden link]
- `BusinessApp.jsx:89` `SEARCHABLE`, `:297` the `pullable` page list, and `:281-287` the per-page phone action
  ladder: page behavior is hard-coded in the shell instead of on the nav item. [hidden link]
- `BusinessShared.jsx`: 45 importers, 17 commits. It mixes UI widgets (`PageHead`, `Pager`, `Notice`), a load hook,
  error wording, label maps, the transcript parser, the appointment check-in write (`:178`), availability rules
  (`:185-258`) and `noShowNotice`, which queries `followup_tasks` (`:261`). Every page depends on all of it.
  [needless link]
- `BusinessWork.jsx` (26 commits, 9 importers) holds `PersonPicker`, which is used by `BusinessScheduling`,
  `BusinessMoney`, `BusinessPeople` and `BusinessRecords`. It also holds the callback constants (`CB_REASON`,
  `CB_STATUS` and `ATTEMPT_LABEL`, used by `BusinessCallbacks`, `BusinessProfile` and `BusinessCalls`), plus tasks,
  the waitlist, the bell, `LeadTab` and `ActivationCard`. Pages import a volatile file for one widget. [needless link]
- `BusinessToday.jsx` (698 lines, 25 commits): one component owns 20 reads, the KPI maths, appointment writes, the
  task undo, the spam card, the table-layout card and usage. [needless link]
- `BusinessSettings.jsx` (1,143 lines, 34 commits) puts about 50 settings panels in one file. Each runs its own
  queries (`ai_agents`, `plans`, `support_tickets`, `legal_documents`, `contact_consents`, `staff_notifications`),
  and the file carries the export engine and CSV writer (`:709-753`). [needless link]
- `BusinessPages.jsx:166` re-exports `LeadsPage` from `BusinessLeads` only so that `BusinessApp` can import it from
  `BusinessPages`. [surplus]
- `BusinessLeads.jsx` exports `useRoster` and `Assignee`, which are used by `SpamPage`, `BusinessCallbacks`,
  `BusinessCalls`, `BusinessControls`, `BusinessInbox`, `BusinessProfile` and `BusinessRecords`. A shared roster hook
  lives in one page. [needless link]
- `BusinessProfile.jsx:25` exports `isOpenEscalation`, `EscalationControls`, `Transcript` and `CallCard`, used by
  `BusinessInbox`, `BusinessCalls` and `BusinessMore`. Call widgets live in the profile page module. [needless link]
- `BusinessMore.jsx:85` `WalkInModal`, `BusinessTables.jsx:390` `WalkInModal` and `BusinessApp.jsx:279-280` (the
  booking form opened as a walk-in) are three walk-in implementations with different data paths. [hidden link]
- `BusinessSettings.jsx:17` imports `ReportsPage`, `IntegrationsPage` and `LeadSourcesPage` from `BusinessMore`.
  `BusinessCheckIns.jsx:8` imports `WalkInModal` from `BusinessMore`. "More" is a dumping ground that other screens
  depend on. [needless link]
- `navigation/phoneHelpers.js` (416 lines, 16 commits) mixes gesture thresholds, CRM and admin strips, signal
  reducers, the undo and pending stores, a toast store and a keepalive network sender. It co-changes with the admin
  `SupportTickets.jsx` 14 times. [needless link]

### Stable code importing volatile code, cycles and CRM-to-admin links

- `BusinessUI.jsx:4-5` (86 importers, 3 commits) imports `navigation/usePhoneLayout` and `navigation/BottomSheet`.
  Those import `navigation/phoneHelpers.js` (16 commits). `BottomSheet.jsx:4` imports `BusinessUI` back, which makes
  a 2-cycle. The design-system root depends on phone navigation code. [needless link]
- `crm/paging.js:3` (a pure paging hook, 2 commits) imports `BusinessShared.jsx` (17 commits) only for `friendly`.
  Through it, the admin `BusinessesPage.jsx` pulls in the CRM grab-bag. [needless link]
- `BusinessApp.jsx:2` imports `../supabase/functions/_shared/pageKeys.js`, so the web bundle depends on the
  edge-function folder. [needless link]
- `App.jsx:6`, `:13` and `:17` statically import `OwnerDashboard`, `BusinessApp` and `CreateBusinessWizard` (for
  `callOwnerFunction`). Every CRM, Reschedule and Unsubscribe page load ships the admin dashboard and the 2,434-line
  wizard (UX-22). [needless link]
- `CreateBusinessWizard.jsx:29` `callOwnerFunction` is the admin transport, exported from the wizard. 43 files import
  a wizard to call an edge function, and it sits in the cycle `CreateBusinessWizard -> admin/adminOps -> OwnerOverview
  -> CreateBusinessWizard`. [needless link]
- `BusinessAuth.jsx:276` and `onboarding/api.js:2` form an import cycle: `api` imports `acceptInvitations` from the
  auth screen, and the auth screen dynamically imports `api`. [needless link]
- `BusinessToday.jsx:9` imports `UsageLive.jsx`. `BusinessApp.jsx:29-31` mounts `SpamPage`, `ReviewsPage` and
  `ScorecardsPage`, which are named and sited like admin pages but are CRM pages. [hidden link]
- `settings/LanguagePanel.jsx:3` (CRM settings) imports `business/languagePlan.js` from the admin business-detail
  folder. [needless link]
- `settings/PersonalPanels.jsx` and `settings/CallingUsagePanels.jsx` are shared by `BusinessSettings` (CRM) and
  `SettingsPage` and `AdminPanels` (admin), and they import `BusinessShared` and `mfa`. CRM and admin settings change
  together: `BusinessSettings` and `CreateBusinessWizard` co-changed 6 times. [hidden link]
- `navigation/AdminPhone.jsx` imports `crm/needsNowSignals.js`, and `SupportTickets.jsx` imports the CRM undo stores
  from `phoneHelpers`. Admin and CRM share mutable phone infrastructure: `BusinessWork` and `SupportTickets`
  co-changed 12 times. [needless link]
- `businessLifecycle.js:42` `RETRYABLE_STEPS` and `:26` (24-hour cooldown) copy
  `supabase/functions/owner-provision-business/lifecycle.ts:41` and `:45`. They co-changed 5 times. This is
  admin-only, but the file sits among the shared root helpers. [hidden link]
- `onboardingConfig.js:295-296` (document types, 10 MB), `BusinessRecords.jsx:111` and `:143` (`FILE_TYPES`,
  `10485760`), `supabase/functions/record-files/inspect.ts:3` and `owner-provision-business/onboarding.ts:43`: the
  upload limits are written 4 times. [hidden link]

### Surplus, dead code and module side effects

- `settings/panels/DataLifecycle.jsx`, `settings/panels/Onboarding.jsx` and `settings/panels/OperationalRules.jsx`:
  no file imports them (import graph). [surplus]
- `BusinessShared.jsx:186` `DAY_KEYS` is unused anywhere. [surplus]
- `BusinessShared.jsx:21` `plural = countWord` and `:18` (the re-export of `callResult` and `isAnswered` from
  `copy/labels`) are pass-through aliases. [surplus]
- `navigation/keepalive.js:8-9`: importing the module starts an auth listener (`getSession` and
  `onAuthStateChange`) and keeps a module-global token. A second, raw-fetch path to `/rest/v1/rpc` runs alongside the
  Supabase client. [hidden link]
- The preview mode is written twice:
  - `supabase.js:27-28` defines the placeholder id and the `/app/preview` path test;
  - `BusinessApp.jsx:888-891` and `:941` restate both, plus `navigator.webdriver` special-casing (`supabase.js:29`).

  [hidden link]
- `router.js` `addLeaveGuard` is registered only by `SettingsKit.useForm`, `BusinessHours` and the wizard. CRM forms
  built on raw `useState`, such as `BusinessProfile` edit, `BusinessForms` booking and `BusinessRecords`, drop unsaved
  work without a warning (UX-5). [special case]
- UI kits are duplicated:
  - `settings/SettingsKit.jsx:24`, `:39` and `:61` define their own `Pill`, `Field` and `Empty`;
  - `BusinessUI.jsx:44` and `:109`, `BusinessShared.jsx:50` and `BusinessToday.jsx:254` have another `Pill`,
    `Field` and `Empty` each;
  - `BusinessMoney.jsx:137` uses `window.confirm` while `SettingsKit` has `Confirm`.

  That is more than one pattern per component (UX-15). [hidden link]

### Swallowed errors

- `BusinessSettings.jsx:330`: `zella_agent_config_current(...).catch(() => null)` shows "no config" when the read
  failed. [special case]
- `navigation/CrmPhone.jsx:51`: a failed customer-name read becomes `{ data: [] }` without a word. [special case]
- `onboarding/OwnerOnboarding.jsx:102`, `:110` and `:156`, `onboarding/steps.js:61-63`: accepting invitations,
  resuming and getting state each `.catch(() => null)`, so failures read as "nothing there". [special case]
- `BusinessApp.jsx:731`: when accepting an invitation fails, the error goes to `console.error` and is replaced by a
  synthetic `{ failed: true }`. [special case]

## Fix ideas

- Make booking writes database functions (new migration): `zella_staff_book`, `zella_staff_reschedule`,
  `zella_set_appointment_status` and `zella_walk_in`, each returning a typed refusal (`slot_taken`, `staff_off`,
  `resource_blocked`, with the reason). The browser then only shows answers, and the JS availability copies can go.
  - `BusinessShared.jsx:208`, `:237`, `:178`; `schedulingLogic.js:19`
  - `BusinessForms.jsx:263-290`, `:440-470`; `BusinessPages.jsx:470-513`
  - `BookingPanel.jsx:158`, `:162`; `BusinessToday.jsx:416`, `:423`
  - `BusinessMore.jsx:117-133`; `BusinessForms.jsx:191`; `BusinessApp.jsx:279-280`
  - one walk-in modal instead of three (`BusinessTables.jsx:390`)
- Give the database a "may I" answer per workspace, for example `zella_workspace_navigation` returning
  `can: {edit_tables, manage_records, export, …}` (new migration). The `can_edit` pattern then covers every screen,
  and the role arrays go.
  - `navConfig.js:28-30` and the 12 files that redefine those lists; the ~40 inline `includes(role)` checks
  - `BusinessTables.jsx:27` vs `:487`; `BusinessSettings.jsx:296` `ROLE_ROWS` (rendered from the same answer)
- Move industry presentation into the industry configuration (§22): Today layout, booking fields, phone tabs,
  party-size and walk-in flags, preferred automations, onboarding questions and the spam booking limit. Return it
  through `zella_workspace_navigation` keyed by one industry id (new migration and generated seed). The JS tables
  and regexes can then go.
  - `todayConfig.js:18`, `:60`; `phoneTabs.js:19-21`, `:76-82`; `BusinessApp.jsx:280`
  - `BusinessForms.jsx:181`, `:224`; `BusinessCheckIns.jsx:134`; `peopleLogic.js:40`
  - `industryAutomations.js:81`; `automationCatalog.js:29`; `BusinessControls.jsx:212`
  - `onboardingConfig.js:25`, `:268`
  - `BusinessRecords.jsx:423`, `:657` and `useWorkspaceNavigation.js:43` (an `operations_label` that is always
    present)
- Make summary functions the only source for Today, Reports and Needs attention (new migration): `zella_today_summary`,
  an extended `zella_performance_review`, and `zella_escalations_page`. These replace the capped row dumps and JS
  KPI maths, and settle the "followed up" rule.
  - `BusinessToday.jsx:312-391`, `:362`; `BusinessMore.jsx:264-296`, `:31-36`
  - `BusinessCalls.jsx:83`, `:263`; `BusinessToday.jsx:587`; `BusinessProfile.jsx:25`
  - `BusinessPages.jsx:39` (move Customers to `useServerPages` with `zella_customers_page`)
- Let one shell-level signals store own the polling (escalations, overdue tasks, notifications, spam), with one
  interval. The badge, the bell and "Needs you now" read the same value.
  - `BusinessApp.jsx:202-223`; `CrmPhone.jsx:20-62`; `BusinessWork.jsx:468`, `:540`; `BusinessApp.jsx:209`
- Split `BusinessShared` and `BusinessWork` into stable leaf modules:
  - a `crm/ui` kit merged with `SettingsKit`: one `Pill`, `Field`, `Empty`, `Confirm` and `LoadState`;
  - one `crm/load.js` hook with one error translator;
  - `crm/labels`, merged into `copy/labels.js`;
  - `crm/people` (`PersonPicker`, `useRoster`, `personName`, `initials`);
  - `crm/calls` (escalation and transcript widgets, callback constants).

  Pages then import leaves, not grab-bags.
  - `BusinessShared.jsx:10-21`, `:50-135`, `:150-176`, `:278-312`; `BusinessWork.jsx:22-103`
  - `BusinessLeads.jsx` (`useRoster`, `Assignee`); `BusinessProfile.jsx:25`; `BusinessPages.jsx:166`
  - `crm/paging.js:3`; `SettingsKit.jsx:24`, `:39`, `:61`, `:82`, `:307-308`
  - `BusinessToday.jsx:24`, `:29`, `:37`, `:254`, `:460`
  - `BusinessInbox.jsx:15`; `BusinessLeads.jsx:14`, `:18-25`; `BusinessWork.jsx:636`
  - `BusinessUI.jsx:120`; `peopleLogic.js:37`; `BusinessApp.jsx:414`
- Keep one error-translation module, keyed by stable database codes (DB-12). It should include the "not deployed"
  detector and the edge-function body reader, and every module-level translator should delegate to it. Then remove
  the "older database" fallbacks for applied migrations.
  - `BusinessShared.jsx:150`, `:278`; `peopleLogic.js:68`; `schedulingLogic.js:111`; `workflowLogic.js:93`
  - `leadCreate.js:14`; `BusinessSettings.jsx:46`; `settings/*` translators
  - the 12 missing-function detectors and the 10 `error.context.json()` copies
  - `useWorkspaceNavigation.js:23`, `:37`; `navConfig.js:142`; `phoneTabs.js:76`
- Use one money formatter (minor units plus currency) and one business-zone time formatter in `lib/format.js`.
  `SettingsKit.when` and `money` and the other copies then go.
  - `BusinessMoney.jsx:22`; `BillingPanels.jsx:14`; `SettingsKit.jsx:307-308`; `businessPlans.js:4`; `PlanStep.jsx:25`
  - `OffersPage.jsx:126`; `onboarding/steps.js:306`; `BusinessSettings.jsx:568`
  - `businessTime.js:64` vs `lib/format.js:40`; `BusinessShared.jsx:268`; `BusinessForms.jsx:452`;
    `BusinessPages.jsx:482`
- Drive pages from one page registry (a `NAV_ITEMS` entry holding key, component, searchable, pull-to-refresh and
  phone action). `KNOWN_PAGES`, the `pageView` switch and the shell's per-page lists then go. Move `pageKeys.js` to a
  shared package rather than the edge-function folder.
  - `BusinessApp.jsx:2`, `:71`, `:89`, `:281-297`, `:321-383`
  - `supabase/functions/_shared/pageKeys.js:1`
- Separate the transport from screens:
  - move `callOwnerFunction` to `lib/ownerApi.js`;
  - lazy-load `OwnerDashboard` and `BusinessApp` from `App.jsx`;
  - make `BusinessUI` independent of navigation by passing the sheet in as a prop or slot;
  - move `acceptInvitations` out of `BusinessAuth`.

  This removes the cycles and the admin code in the CRM bundle.
  - `CreateBusinessWizard.jsx:29` (43 importers); `App.jsx:6`, `:13`, `:17`
  - `BusinessUI.jsx:4-5` and `BottomSheet.jsx:4`; `onboarding/api.js:2` and `BusinessAuth.jsx:276`
- Split `phoneHelpers.js` into gesture maths, the undo and pending store, and the keepalive sender. Give tasks one
  `completeTask(id, {defer})` helper used by both Today and Tasks.
  - `navigation/phoneHelpers.js`; `navigation/keepalive.js:8`; `BusinessToday.jsx:426-445`;
    `BusinessWork.jsx:220-237`; `SupportTickets.jsx:14`
- Move export, template precedence, credit balance, consent-giver and language-plan answers to database reads (new
  migration): an audited `zella_business_export`, a `zella_templates_in_use`, a `zella_credit_balance` in the
  workflow panel, the consent givers in `zella_people_panel`, and `zella_language_plan_refusal` exposed.
  - `BusinessSettings.jsx:724-753`, `:1109-1117`; `templatePrecedence.js:1`; `workflowLogic.js:34`
  - `peopleLogic.js:56`; `business/languagePlan.js:3`, `:34`; `settings/LanguagePanel.jsx:3`
- Let a `zella_update_customer` function own opt-out flags and direct CRM table writes, and move lead-rule ordering
  to `zella_reorder_lead_rules` (new migration). Then revoke table writes for those columns.
  - `BusinessProfile.jsx:224-247`; `BusinessKnowledge.jsx:127`, `:151-152`; `BusinessTeam.jsx:57-58`, `:161`
  - `BusinessPages.jsx:203`, `:259`; `settings/BusinessLeadPanels.jsx:170-321`
- Put terminology keys, after-hours labels and upload limits in one place each, served by the database or a single
  shared module:
  - `businessWorkspace.js:3`; `BusinessSettings.jsx:379`, `:783`; `BusinessReceptionist.jsx:18`; `business/shared.jsx:5`
  - `IndustryConfiguration.jsx:22`; `CreateBusinessWizard.jsx:67`
  - `onboardingConfig.js:295-296`; `BusinessRecords.jsx:111`, `:143`
- Delete the dead modules and aliases: `settings/panels/DataLifecycle.jsx`, `Onboarding.jsx`, `OperationalRules.jsx`,
  `BusinessShared.jsx:18`, `:21`, `:186`. Have the swallowed `.catch(() => null)` calls report their failure state
  instead: `BusinessSettings.jsx:330`, `CrmPhone.jsx:51`, `OwnerOnboarding.jsx:102`, `:110`, `:156`,
  `onboarding/steps.js:61-63`.
