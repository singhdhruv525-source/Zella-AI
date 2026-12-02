# Group C gaps: Operations, Support, Security, Settings, bell and search (owner controls review, 2 Dec 2026)

**Reviewer:** owner controls (senior SaaS admin, acting as the Zella Voice owner running 1,000+ businesses).
**Read only.** No repository edited, no production touched, nothing saved.

**What I checked:** `/home/user/wtvd` at `3f7edc2b` (web/src, `owner-provision-business`, `sql/`), the rulebook Parts 3,
6, 7, 16 and 19, `docs/admin/OWNER_DECISIONS.md`, `docs/admin/TEAM.md`, `/home/user/wt-mfa/docs/admin/MFA_POLICY_GAP.md`,
`/home/user/wtsp/docs/admin/DEPLOY_ORDER.md`, and the earlier audits `agents/owner-feature-control.md` (**OFC**) and
`agents/run-business-audit.md` (**RA**).

**Browser: not verified.** The local test copy was not running when I checked (`curl localhost:5199` and
`localhost:54321` both returned no connection), so every finding below is from code **[C]**. I did not start the stack.
Nothing here claims a screen renders a certain way; the lead should check the visible items at 1440/768/375 px.

**Sizes:** S = under a day, M = 2 to 4 days, L = a week or more. **Approval** = needs the owner's approval because it
touches production, money, legal wording or a live switch. **Layer:** BE = database/edge, FE = screens, Both.

**Since the earlier audits (mark done):**
- Done: alert rules with severity, recipients and quiet hours, urgent never lowered (`settings/panels/AlertRules.jsx`).
- Done: notification history with paging, acknowledge, resolve (`AdminPanels.jsx:1112`).
- Done: incidents with timeline, paged updates, edit, public status page, opt-in "tell all active businesses" per update
  (`PlatformMonitoring.jsx:163-440`).
- Done: scheduled jobs show real vs intended state, mismatch banner, intent recorded with reason (`admin/ScheduledJobs.jsx`).
  Still **intent only**: nothing switches (G1, unchanged).
- Done: business export is two-person (a second owner approves, 7-day links, audited) (`settings/panels/BusinessExport.jsx:8`).
- Done: legal holds per business, retention dry run (`settings/panels/DataRetention.jsx:66-96`).
- Done: step-up code before changing admin access (`UsersAccess.jsx:187`, ACC-19 for admins only).
- Done: audit log with filters, cursor paging, before/after, audited CSV export up to 10,000 rows (`AuditLogs.jsx`).
- Done: Support access history on the business page and reasoned contact reveal (`business/ActivityTab.jsx:37`,
  `business/PeopleTab.jsx:31`).
- Built, not applied: two-step sign-in policy on the 60 tables that lack it (`wt-mfa`, `sql/zella_mfa_policy_gap.sql`).
- Still open from RA/OFC: kill switches (G1), impersonation (G7), data request queue (RA §2 #4), failed events without
  business filter or paging (RA §2 #15), audit written after the action (RA risk #7), two permission checks that can
  drift (RA risk #8).

---

## 1. Platform operations (`/operations`: `PlatformOperations.jsx`, `PlatformMonitoring.jsx`, `admin/ScheduledJobs.jsx`, `admin/GoLiveChecklist.jsx`)

### What works
- The health banner is honest: "Checks incomplete" or "Health check failed" instead of a false "clear"; unknown counts
  show "Unknown", not 0 (`PlatformOperations.jsx:22-41, 104`). The scope line says it doesn't test providers (UX-1, NN-11).
- Problems list (failed setups, invitations, integrations, urgent tickets) with Review links.
- Providers and open alerts from scheduled provider checks (`HealthPanel`).
- Failed events with a reasoned Retry (`zella_retry_event`).
- Incidents: open (with a duplicate check), edit, timeline, public status page with a 10 to 500 character public
  message, resolve with note; the incident list is cursor paged.
- Scheduled jobs: last run, 24 h failures, intended state.

### What to build or add

| # | Item | Rule | Priority | Size | Approval | Layer |
|---|---|---|---|---|---|---|
| OP-1 | **Kill switches that actually switch**: one list of every live switch and scheduled job (texts, email, calls, payments, AI messaging, number ordering, automations, each job) with On/Off, who changed it and when, reason required, step-up code, two owners to turn **on**, one admin to turn **off** (off is always safe). Per-business override (pause one business's texts) as well as platform-wide. Today switches are read only (`AdminPanels.jsx:1310`) and jobs are intent only (`ScheduledJobs.jsx:62`). | INC-1, ARC-8, NN-3 | Must | L | Yes (live switches) | Both |
| OP-2 | **Incident severity and affected scope**: Sev1/2/3 field, affected component(s), affected businesses (all, by industry, by provider, by number list, or picked), an incident lead, and timers: "owner told" (15 min for Sev1) and "status page updated" (30 min). Today an incident has no severity column (`sql/baseline/01_tables.sql:1340`) and notifying is all active businesses or none (`PlatformMonitoring.jsx:211`); **resolve tells every active business** (`:442`), even ones never affected. | INC-2, INC-3 | Must | M | Yes (wording reaches customers) | Both |
| OP-3 | **Queue board**: depth, oldest item age, claimed past timeout, `sending` stuck, `unknown` waiting for reconciliation, dead letters, per queue (outbox texts, email, calls, automations, provider events) and per business, with a 24 h trend. Today only failures in 24 h and provider checks show; there is no view of `unknown` items (ARC-4) or of the 5-minute send target. | ARC-4, OBS-4, REL-1 | Must | M | No | Both |
| OP-4 | **Dead letters at scale**: filter by business, queue, error category and age; cursor paging; bulk retry of a filtered set with one reason and a dry-run count first; "retry after provider recovers"; no raw `error_message` text in the browser (SEC-14). Today 50 shown, server max 200, no filter (`PlatformMonitoring.jsx:89`, RA §2 #15). | AUT-5, SCL-1 | Must | M | No (retry re-checks rules) | Both |
| OP-5 | **Postmortem record** on Sev1/Sev2: due in 5 working days, linked actions with owners and dates, the test that would have caught it, shown as overdue until done. | INC-5 | Should | S | No | Both |
| OP-6 | **Incident message templates** (investigating, identified, monitoring, resolved) in Zella Voice's voice, and a preview of exactly what owners receive and how many. | INC-3, BRD-2 | Should | S | Yes (customer wording) | FE |
| OP-7 | **SLO panel**: answered rate, p95 tool latency, messages within 5 minutes, web app uptime, against REL-1 targets, with the month's error budget. | REL-1, OBS-4 | Should | M | No | Both |
| OP-8 | **Backups and restore drills**: last backup time, point-in-time recovery on/off, last restore drill (date, who, result, time taken), next drill due. Nothing in the admin shows any of this today. Read from a recorded drill log (Supabase doesn't expose PITR state to the database). | REL-2, NN-10 | Should | S | No | Both |
| OP-9 | **Cost per business and caps**: cost per answered call, AI spend per business against its cap, platform cap at 80%, top 20 costliest businesses. AI usage isn't metered per business with a cost today (RA step 8). | CST-1..3, BIL-9 | Should | L | Yes (caps are money) | Both |
| OP-10 | **Maintenance read-only mode** (today "isn't available", `AdminPanels.jsx:180`): web app read only, voice path untouched. | REL-3, INC-1 | Later | M | Yes | Both |

### What an experienced admin would expect that nobody asked for
- **"What changed recently" beside every incident**: the last deploys, migrations, switch flips and setting changes in
  the 2 hours before it opened. Most incidents are self-inflicted.
- **Runbook link per alert kind** (OBS-2 requires "no alert without a runbook line") stored with the alert rule.
- **Blast-radius count before any platform action**: "This affects 412 businesses, 38,000 pending reminders."
- **Provider status mirroring**: Telnyx, Vapi, Resend and Stripe incidents shown beside ours, so we don't chase their outage.
- **Synthetic test call** every 5 minutes to a test number, so "calls down" is detected by us, not by an owner (P6, OBS-3).
- **Status page subscribers**: owners can subscribe by email; we see how many were told.
- **Freeze window**: a platform flag that blocks non-urgent configuration changes during a Sev1.

---

## 2. Support (`/support`: `SupportTickets.jsx`; support access on the business page)

### What works
- Ticket list with status tabs including "Waiting too long", which the server judges (`SupportTickets.jsx:58`).
- Assign, priority, status, internal note and reply; first-reply time in business hours.
- Phone: swipe to assign or resolve, with Undo before sending; writes per ticket are queued in order.
- Contact details masked; reveal needs a 10 to 300 character reason and is logged; Support access history per business.

### What to build or add

| # | Item | Rule | Priority | Size | Approval | Layer |
|---|---|---|---|---|---|---|
| SU-1 | **Ticket search and paging**: by ticket number, business, owner email or phone (masked match), subject, assignee; cursor paging. Today the server returns the newest 500 with no search (`index.ts:2424`), and the new-ticket business picker is a plain `<select>` of every business (`SupportTickets.jsx:307`), unusable at 1,000+. | SCL-1, UX-23 | Must | M | No | Both |
| SU-2 | **Ticket-scoped access (SUP-1)**: opening a business page, a call transcript or a contact reveal for support asks for an open ticket (or a typed reason), records it, and the Support access history shows the ticket. Today opening a business needs no ticket or reason (RA step 9, G9). | SUP-1, TEN-6 | Must | M | No | Both |
| SU-3 | **Version check on ticket updates**: the server has no expected version (the page works around it with a queue, `SupportTickets.jsx:31`); two agents can overwrite each other. Add `expected_updated_at` and a "changed by someone else" answer. | DB-8, UX-1 | Should | S | No | BE |
| SU-4 | **SLA per plan** (Core standard, Nova priority, Apex/Custom dedicated: the plan's `support_level`), with breach alerts and the time left shown on each ticket. | SUP-3 | Should | M | No | Both |
| SU-5 | **Macros (saved replies)**, reviewed copy, in Zella Voice's voice, with no unfilled placeholders. | COM-9, BRD-2 | Should | S | No | Both |
| SU-6 | **Business context panel on a ticket**: plan, status, live switches, open incidents affecting it, last 5 calls (masked), recent failed messages, go-live checks. Saves the agent five page jumps. | SUP-3 | Should | M | No | FE |
| SU-7 | **Impersonation (SUP-2, G7)**: off by default, owner switch, time-limited (30 min), read only first, visible to the business (banner and email), every page view audited, requires a ticket. | SUP-2 | Later | L | Yes | Both |
| SU-8 | **Ticket intake from owners** (from the business app and an email address) with automatic business binding from the verified sender. Confirm whether this exists; only admin-created tickets are visible here. | TEN-11 | Should | M | No | Both |

### What an experienced admin would expect that nobody asked for
- **Merge duplicate tickets** and link a ticket to an incident ("this is part of INC-12", closed together with one message).
- **CSAT after resolve** (one question), reported per agent and per month.
- **Agent workload view**: open per agent, oldest waiting, out-of-office reassignment.
- **Escalation path**: support admin to platform operations to owner, with an on-call name.
- **Customer-data requests arriving as tickets** go to the data request queue (PR-1 below), not stay in Support.
- **Never paste secrets**: a warning and a scanner on replies and notes (NN-2).

---

## 3. Security (Security & abuse, Users & access, Audit logs, Settings > Admins and roles, Security and privacy)

### What works
- Every admin action is checked on the server against a permission (`settings.ts:26-50`); unknown actions are refused.
- Admins must use two-step sign-in (`zella_mfa_satisfied` treats active platform admins at `aal1` as refused).
- Admin role change and removal sign the person out everywhere, with a retry when sign-out fails; nobody changes their
  own access; at least one owner always remains; a fresh authenticator code is asked first.
- Permission matrix for five restricted roles, owner-only to change (`AdminPanels.jsx:291`).
- Security overview: tables without row security, open policies, admins without two-step sign-in, recent changes.
- Daily tenant isolation check that raises an alert.
- Audit log: filters, before/after, cursor paging, audited CSV export.
- Abuse: spam detection accuracy, incidents, rules, platform defaults.
- Retention policies, dry run, legal holds; two-person business export; account deletions.

### What to build or add

| # | Item | Rule | Priority | Size | Approval | Layer |
|---|---|---|---|---|---|---|
| SE-1 | **Apply the two-step sign-in fix on the 60 tables** (`sql/zella_mfa_policy_gap.sql`), in its own approved step with backup and proof. | SEC-9, NN-1 | Must | S | Yes (production) | BE |
| SE-2 | **No super admin by default**: the invite form defaults to Super admin (`UsersAccess.jsx:43`) and Super admin holds every permission but admin management, including billing, audit and security (`index.ts:3490`). Default to Read only admin; ask for a reason when choosing Super admin or Owner. | SEC-17 | Must | S | No | Both |
| SE-3 | **Two owners for owner-level changes**: making someone a Zella Voice owner, removing an owner, and changing the permission matrix wait for a second owner's approval (the pattern export and discounts over 10% already use, O2). Today one owner does it alone (`UsersAccess.jsx:259`, `roles_save`). With a "break glass" path when only one owner exists, audited and alerted. | SEC-18, DEC-1 | Must | M | No | Both |
| SE-4 | **Quarterly access review**: a review campaign every 90 days listing each admin, role, permissions, last sign-in, two-step status; the owner keeps or removes each; unreviewed admins are flagged; admins unused for 60 days are suggested for removal. Nothing exists today. | SEC-17 | Must | M | No | Both |
| SE-5 | **Admin sessions list**: device, place (approximate), started, last active, two-step level, per admin, with "end this session". Today only "end all" exists (`admin_sessions_end`). MFA status per admin in the table (only a count today). | SEC-17 | Should | M | No | Both |
| SE-6 | **Audit integrity**: write the audit row in the same transaction as the action for every privileged edge action (RA risk #7); hash-chain or daily signed digest so tampering is detectable; alert on audit write failures. | DB-13 | Must | M | Yes (production migration) | BE |
| SE-7 | **Scoped admin roles**: a support admin limited to chosen industries or businesses, and "who can see sensitive data" (transcripts, recordings) as its own permission. Today `businesses.view` sees every business (OC-X6). | TEN-6, PRV-3 | Should | M | No | Both |
| SE-8 | **Sign-in security events** from Supabase auth logs: failed sign-ins per admin, new device, impossible travel, alert on 5 failures. Today "not visible here" (`AdminPanels.jsx:997`). | SEC-17, OBS-2 | Should | M | No | Both |
| SE-9 | **Secret rotation record**: per secret, last rotated (entered by the owner), due date, "rotate now" runbook, alert at due; SEC-3 asks for rotation to be recorded. | SEC-3 | Should | S | No | Both |
| SE-10 | **One permission check**: the edge and `zella_admin_can` can drift (RA risk #8); the edge should ask the database only. | ARC-7, NN-6 | Should | S | Yes (production) | BE |
| SE-11 | **Abuse at the account level**: signup/number-order velocity, toll fraud (international or premium destinations, call bursts), a business texting many new numbers, with an automatic per-business pause and owner review. | P4, INC-1 | Should | L | Yes (pausing reaches customers) | Both |
| SE-12 | **Audit log filters at scale**: the Business and Person filters are plain selects of every business and person (`AuditLogs.jsx:173-190`); use a type-ahead search. Add saved views ("all exports", "all role changes", "all reveals"). | SCL-1 | Should | S | No | FE |

### What an experienced admin would expect that nobody asked for
- **Joiner, mover, leaver**: an admin leaving is one action that removes access, ends sessions, reassigns their tickets
  and alerts, and records why.
- **Time-limited elevation**: "Billing admin for 4 hours" that expires on its own, instead of permanent roles.
- **Security contact and breach procedure** in the admin (INC-4): who to call, the steps, the legal notification clock.
- **Monthly security report** to the owner: admins, MFA coverage, reveals, exports, refused actions, isolation check results.
- **Alert when the isolation check itself didn't run** (silence must alert, OC-L1).

---

## 4. Privacy, data requests, retention, exports (Settings > Security and privacy, Businesses > Data lifecycle)

### What works
- Retention periods per data kind with a dry run, legal holds that block deletion, purge runs with retry.
- Business export: requested, a second owner approves, 7-day links, audited.
- Privacy overview counts open and overdue data requests (`AdminPanels.jsx:1051`).

### What to build or add

| # | Item | Rule | Priority | Size | Approval | Layer |
|---|---|---|---|---|---|---|
| PR-1 | **Data request queue across businesses**: every business's requests with type, received date, due date (30 days), days left, status, owner handling it, completion evidence (what was exported or erased, where, including provider copies); alerts at 21 and 28 days; overdue list. Today only two counts (RA §2 #4). `zella_check_data_rights_due` runs only with the jobs (G1). | PRV-5 | Must | M | Legal wording | Both |
| PR-2 | **Retention per industry** before regulated industries launch (E6) and the recording period per plan (P4); show the effective period per business and why. | PRV-4, BIZ-8 | Should | M | Yes (legal) | Both |
| PR-3 | **Legal hold per customer or record**, not only per business, with counsel's reference and a review date. | PRV-4 | Later | M | Yes (legal) | Both |
| PR-4 | **Sub-processor list** in the admin (PRV-8, §39): provider, data sent, region, date approved. | PRV-8 | Should | S | No | FE |
| PR-5 | **Export register**: every export of any kind (audit CSV, business export, ticket attachments) in one list with who, what, rows, and when it expires. | PRV-3, SEC-18 | Should | S | No | Both |

### What an experienced admin would expect that nobody asked for
- **Proof of deletion certificate** per request and per cancelled business, for the owner to send.
- **Request identity verification step** recorded (how the requester proved who they are).
- **Backups on rotation**: the request record states when the last backup holding the data expires (PRV-5).

---

## 5. Settings: platform settings and billing rules (`SettingsPage.jsx`, `settings/AdminPanels.jsx`)

### What works
- 14 categories, searchable by keywords; each setting checks its permission on the server.
- Operational rules, alert rules, billing grace and pause days, retention days, maintenance notice.
- Change history of configuration (`SystemConfig`), secrets shown only as set or not set.

### What to build or add

| # | Item | Rule | Priority | Size | Approval | Layer |
|---|---|---|---|---|---|---|
| ST-1 | **Every platform setting change**: reason required, before and after shown, preview of who it affects ("412 businesses"), step-up code for money, AI model and retention keys, and one-click revert to the previous value. Today `platform_setting_save` upserts with no reason and can **create keys that don't exist** (RA risk #10). Allow-list keys in the database. | DB-13, DEC-2 | Must | M | No | Both |
| ST-2 | **Billing rules match the decisions**: P2 says read only at 3 days unpaid and answering paused at 5; the screen shows "grace days" and "days before paused" as free numbers with "Auto pause" (`AdminPanels.jsx:533-537`). Show the two stages named as decided, owner only, with the businesses currently in each stage. | BIL-6, P2, A3 | Must | S | Yes (money) | Both |
| ST-3 | **Scheduled setting changes**: "change from 1 Jan, 00:00 US/Eastern", with a pending list and cancel. | DEC-1 | Later | M | No | Both |
| ST-4 | **AI model change behind the evaluation set** (E4): the model and provider fields are free text today (OFC §1.1); make them a choice from settings with "passed eval on <date>" required, owner only. | AI-15, AI-19 | Must | M | Yes | Both |
| ST-5 | **Settings export and diff** between environments (staging vs production), so a reviewed configuration can be compared before go live. | VEN-2, REL-7 | Later | M | No | Both |
| ST-6 | **Authentication policies shown, not just described** (session length, leaked-password protection) via the Supabase Management API, read only. | SEC-17 | Later | M | No | BE |

### What an experienced admin would expect that nobody asked for
- **"Who can change this"** shown on every setting (role and whether two owners are needed).
- **Dangerous settings fenced**: retention days, payment pause, contact ceiling, AI model in a separate
  "Owner only" section with a red border and two-person change.
- **No settings that do nothing**: every visible setting either works or says what it waits for (the page already uses `Needs`; keep it strict).

---

## 6. Notification bell (`AdminAlertsBell.jsx`)

### What works
- Polls every 30 s, sorts urgent first, sound and desktop alerts per device, tab title count, keyboard and Escape,
  focus return, "couldn't load" instead of "all calm" when the read fails.

### What to build or add

| # | Item | Rule | Priority | Size | Approval | Layer |
|---|---|---|---|---|---|---|
| BL-1 | **Count is capped at 40 rows read** (`AdminAlertsBell.jsx:28`): with 41+ open alerts the count and "All systems calm" logic undercount. Ask the server for the true open count by severity. | UX-1, NN-11 | Must | S | No | Both |
| BL-2 | **Acknowledge with owner and note**: "Got it" acknowledges for everyone, with no note and no assignee; record who took it and allow a short note, show "Taken by Sam 4 min ago". | OBS-2 | Should | S | No | Both |
| BL-3 | **Escalation when nobody acknowledges**: urgent unacknowledged for 10 minutes pages the on-call by SMS/phone, then the owner at 15 (INC-2's 15-minute rule). Today alerts go by email only (`NotificationChannels`). | INC-2, OBS-2 | Must | M | Yes (real SMS/calls to staff) | Both |
| BL-4 | **Open the item**: each alert links to the business, queue or incident it's about (business_id is read but unused). | UX-24 | Should | S | No | FE |
| BL-5 | **Respect permissions**: the bell reads `platform_alerts` directly; a restricted admin (billing) sees every alert. Filter by the permission each alert kind needs. | TEN-6, SEC-9 | Should | S | No | BE |
| BL-6 | **Snooze an alert** for 1 h / 4 h with a reason, re-raised if it gets worse. | OBS-2 | Later | S | No | Both |
| BL-7 | Realtime subscription instead of 30 s polling, falling back to polling. | REL-1 | Later | S | No | FE |

### What an experienced admin would expect that nobody asked for
- **On-call rota** for the Zella Voice team (who is on call this week, handover note, override when away), used by alert
  routing. Today routing is to chosen admins' email.
- **Personal mute per device** at night, but urgent always rings.

---

## 7. Global search (top bar, `OwnerDashboard.jsx:458-470`)

### What works
- ⌘K / Ctrl+K focuses it; searches businesses; on phones it opens in the top bar.

### What to build or add

| # | Item | Rule | Priority | Size | Approval | Layer |
|---|---|---|---|---|---|---|
| GS-1 | **Search everything an admin is asked about**: business name, business phone number (ours or forwarded), owner email, ticket number, incident, invoice number, call ID from an owner's screenshot, admin page names and settings. Results grouped by kind, each opening the item. Personal data matches return masked results, are permission checked and logged (SUP-1). Today it searches businesses only. | SUP-3, UX-8 | Must | M | No | Both |
| GS-2 | **Recent items** (last 10 opened) and keyboard navigation in the results. | UX-17 | Should | S | No | FE |

### What an experienced admin would expect that nobody asked for
- **"Who called this number?"** lookup across businesses for abuse reports, masked, reasoned and audited (only for
  security admins).
- **Jump commands**: "pause texts for Maple Street Dental" opens the switch with the reason dialog, never acts directly.

---

## Cross-cutting checklist (whole lifecycle), condensed

| Concern | State | Gap item |
|---|---|---|
| Create / find at scale | Partial: incidents and audit paged; tickets capped at 500, dead letters at 200, selects of all businesses | SU-1, OP-4, SE-12, GS-1 |
| Change later / undo | Settings and switches have no revert | ST-1, OP-1 |
| Pause or retire | Kill switches not built | OP-1 |
| Who it affects, notices | Incidents notify all or none; settings show no blast radius | OP-2, ST-1 |
| Approvals, approver away | Two-person export and discounts exist; owner role changes, matrix, switches are one person; no delegate when an owner is away | SE-3, OP-1, Q3 |
| Permissions, SoD, quarterly review | Matrix exists; super admin default; no review | SE-2, SE-4, SE-7 |
| Audit before/after | Good on screen; written after action outside the transaction | SE-6 |
| Exports, honest reports | Audit CSV honest about truncation; bell count capped; usage totals capped (RA risk #6) | BL-1, PR-5 |
| Fraud and abuse | Spam yes; toll fraud, velocity no | SE-11 |
| Incident response | Incidents yes; severity, scope, kill switch, timers no | OP-1, OP-2, OP-5 |
| Data requests (30 days) | Counts only | PR-1 |
| Retention, legal hold | Business-level hold, global periods | PR-2, PR-3 |
| Backups, restore drills | Not visible | OP-8 |
| Cost per business, caps | Voice and messages metered; AI not; no caps view | OP-9 |
| On-call and routing | Email to chosen admins, no escalation, no rota | BL-3 |
| Empty, error, stale states | Strong on Operations, bell, audit, support | keep |
| What support needs | Search, ticket context, ticket-scoped access | SU-1, SU-2, SU-6, GS-1 |

---

## Top 10 Must items (in order)

1. **SE-1** Apply the 60-table two-step sign-in fix (owner approval, production).
2. **OP-1** Real kill switches and job switches: off by one admin, on by two owners, per business and platform.
3. **OP-2** Incident severity, affected businesses, and the 15/30-minute timers; stop telling unaffected businesses.
4. **SE-3** Two owners for owner-level role and permission changes, with break glass.
5. **SE-2** Invite default not Super admin; reason for Super admin or Owner.
6. **SE-4** Quarterly access review campaign.
7. **PR-1** Cross-business data request queue with 30-day clock and evidence.
8. **BL-3 + BL-1** Escalation of unacknowledged urgent alerts to on-call by phone/SMS; true alert counts.
9. **OP-3 + OP-4** Queue board (including `unknown` and `sending` stuck) and dead letters with filter, paging and bulk retry.
10. **ST-1 + SE-6** Setting changes with reason, allow-list, preview and revert; audit written in the same transaction.

Also Must but smaller: SU-1 ticket search and paging, SU-2 ticket-scoped access, ST-2 billing stages as decided, ST-4 AI model behind eval, GS-1 global search.

---

## Owner questions (each with a recommendation)

1. **Who may turn a live switch on?** Recommend: turning **on** needs two Zella Voice owners (or the owner plus one
   named deputy); turning **off** may be done by any admin with `platform.configure` or on-call, with a reason, because
   off is always the safe direction (INC-1).
2. **Incident notices: who is told?** Recommend: only affected businesses by default, chosen by component, provider,
   industry or list; "all businesses" needs Sev1 and the owner. Resolve messages go to the same set as the first notice.
3. **When the owner is away**, who approves owner-level actions (exports, discounts over 10%, switches on)? Recommend:
   name one deputy approver with a time window; anything the deputy approves is reported to the owner the next day.
4. **Default admin role for new admins?** Recommend: Read only admin; Super admin only with a reason, reviewed quarterly.
5. **Quarterly access review: who reviews?** Recommend: the owner, every 90 days; an admin not reviewed in 14 days of
   the due date is suspended automatically (with notice).
6. **On-call paging by SMS or phone to the Zella Voice team** (a real-world action): approve a provider route for staff
   paging only, separate from customer messaging? Recommend: yes, behind its own switch, staff numbers only.
7. **Impersonation (SUP-2)**: build now or later? Recommend: later; first ship ticket-scoped read access (SU-2), which
   covers most support needs without acting as the owner.
8. **Support access needs a ticket?** Recommend: yes for transcripts, recordings and contact reveals; a typed reason for
   just opening a business page.
9. **Data request clock**: does Zella Voice or each business own the 30 days? Recommend: the business owns it, the
   Zella Voice team monitors and nudges at 21 and 28 days, and escalates overdue ones to the owner (needs counsel's view).
10. **Billing stages wording** (P2): replace "grace days" and "days before paused" with "Read only after 3 days unpaid"
    and "Answering paused after 5 days unpaid", owner only. Recommend: yes, and show the businesses in each stage.
11. **Restore drills**: how often? Recommend: quarterly restore of production backup to an isolated copy, timed against
    REL-2's 1-hour target, recorded in the admin.
12. **AI cost caps** (CST-2): what platform-wide monthly cap and per-business default? Recommend: set per plan once the
    plans' AI usage is metered; until then a platform cap with alerts at 80% and 100%, never cutting the receptionist.
