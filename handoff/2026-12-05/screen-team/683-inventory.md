# #683 payment stop: what each CRM screen hides, and the server check behind it

By fe5. This is input for the screen team (conduct point 34): owner-controls reviewer, then designer, then UX writer with a clickable mock-up, then build.

## Where things stand

- **Pushed** (`claude/payment-stop-banner`, up to 287f6a4c, merged by the lead into be8f5e53). It covers:
  - Calendar and Tables (CodeAnt's finding);
  - Callbacks, Tasks, Waitlist, Check ins, Leads (panel and list), Customers, Inbox, Recurring visits and Resources.
  - The designer passed this at 287f6a4c, with "until then" wording that has since changed.
- **Local only, not pushed**: commit 17f1cabf in worktree `scratchpad/fe5/banner`. It contains:
  - the banner words by reason and role;
  - the role-based page line;
  - the receptionist card;
  - more pages (marked "local" below).
- Line numbers are from 17f1cabf, all in `web/src/`.

## How the server decides (R12b, `sql/zella_payment_stop_writes.sql`)

- While the stop is enforced, `zella_payment_stop_guard` refuses with PAYMENT_REQUIRED every insert, update or delete by a member on the 89 tables marked guarded in `payment_stop_tables`. These include:
  - appointments, blocked_times, callbacks, callback_attempts, customers, conversations, conversation_notes, crm_tasks, followup_tasks;
  - crm_records and crm_record_files;
  - knowledge_items, message_drafts, live_notices;
  - staff_members, business_members, business_invitations;
  - integrations, google_lead_keys;
  - spam_*, reviews, review_sources;
  - waitlist_entries, recurring_plans, recurring_visits, resources;
  - restaurant_tables, table_states, table_blocks;
  - customer_charges, customer_charge_payments;
  - sensitive_approvals, automations, ai_agents, business_hours.
- **Still allowed during the stop:**
  - a customers update that changes only opt-out fields (do_not_call, do_not_sms, do_not_email, do_not_contact, email_suppressed_*);
  - business_members: removing a member, and a person's own availability (accepts_work, away_until, sms_alerts);
  - anything done inside the consent and data request functions (zella_consent_*, zella_record_consent, zella_unsubscribe_email, zella_*data_rights*, zella_erase_customer);
  - every table marked not guarded: billing, payments, notifications and staff_notifications, support tickets, exports, appointment_reminders, meta_outbox, job_dispatch and others.
- **Mixed cases:**
  - `zella_retry_failed`: kind `task` updates followup_tasks, so it is refused. Kinds `reminder` and `social` update unguarded tables, so they are allowed.
  - Dispatch functions: assign, status and return visit also write appointments, so they are refused. `zella_dispatch_checklist` writes only job_dispatch, so it is allowed.

## Shared pieces

- `BusinessApp.jsx:185-186`: `stopped` comes from `usePaymentStop` and gates the shell actions: book (185) and lead and task (303).
  - Hidden in the shell: Tell callers (317, 499) and Add lead (509).
  - Live notice Clear (541).
- Providers `PaymentStopped` and `PaymentStopRole` at 416.
- `paymentStopContext.js`: `useStopped()` and `usePaymentStopNote()`.
- `PaymentStopNote.jsx`: the page line for the person's role.
- `paymentStop.js`:
  - `PAYMENT_STOP_NOTE` (owners and admins) and `PAYMENT_STOP_NOTE_TEAM` (D-152);
  - `paymentStopBanner(role, stop)`, which chooses words by `stop.reason`: past_due, paused_nonpayment, renewal_unpaid, or general.
- `businessWorkspace.js:16-21`: `receptionistState` gives "Paused for payment" or "Service paused" by role. Local.

## Pages and controls

| Page | File:line | Hidden or disabled while stopped | Kept | Server |
|---|---|---|---|---|
| Calendar | BusinessPages.jsx:355-357, 623, 628; BookingPanel.jsx:94, 105, 326; BusinessCalendar.jsx (startDrag/moveDrag "fixed" press) | New appointment, Block time, booking from an empty time, dragging, the hint, the booking panel's actions (Edit, Reschedule, Confirm, Arrived, Completed, No show, Cancel, Confirm record), Remove block. Panel footer and empty calendar show the page line. A click still opens a booking. | Viewing | appointments, blocked_times guarded |
| Tables | BusinessTables.jsx:77-79 | Walk in, Reservation, Seat, Arrived, Move, No show or cancel, Guests left, Cleared, Block or Unblock table, Add to waitlist, waitlist Seat and Remove | History | restaurant_tables, table_states, table_blocks, waitlist_entries, appointments guarded |
| Callbacks | BusinessCallbacks.jsx:51, 146-147 (details), 206, 238, 248-249, 269, 276, 345 | Add callback, swipe Called, round check, Mark contacted; in the details: assign, note, every outcome button, Finish, Move. The details and the phone hint show the page line. | Call (tel link; the in-progress write is skipped) | callbacks, callback_attempts guarded |
| Tasks | BusinessWork.jsx:195, 252, 268, 286, 296, 301, 338, 360, 363 | Add task, swipe Done, round check, Mark done and Dismiss (row menu and desktop), duplicate choices (merge, different, dismiss). The hint shows the page line. | Call back (tel link) | crm_tasks, customers, duplicate_reviews guarded |
| Waitlist | BusinessWork.jsx:416, 431, 436, 455 | Add to waitlist (header and empty state), Remove | none | waitlist_entries guarded |
| Check ins | BusinessCheckIns.jsx:62, 94-118, 134, 188 | Add walk in, Arrived, Check in, Start, Complete, Undo, Reopen, Reschedule, No show, Cancel | Call, Text | appointments guarded |
| Leads panel | BusinessLeads.jsx:222, 309-310, 328, 352, 367 | Stage buttons, Lost reason, Follow up form, Schedule a callback, Add note. Shows the page line. | Full profile, phone link | customers (non opt-out fields), callbacks guarded |
| Customers and Leads lists | BusinessPages.jsx:35, 86 | Add customer | none | customers guarded |
| Inbox | BusinessInbox.jsx:46, 88, 112, 125, 131, 136, 140, 169 | Reply composer (shows the page line), Take over or Hand back, Mark unread, Note. Assigned, Priority and Status selects are disabled. | Reading | conversations, conversation_messages, conversation_notes guarded. Opening an unread conversation still tries to mark it read, and that is refused silently (not changed). |
| Recurring visits, Resources | BusinessScheduling.jsx:246-247, 276, 374-375, 403 | Add, Edit, Book the next 4 weeks, What services need. The "You can view..." line becomes the page line. | none | recurring_plans, recurring_visits, resources, resource_needs guarded |
| Money (local) | BusinessMoney.jsx:86-88, 173, 182, 207 | Add charge, record payment or refund, status buttons, void. "Managers and above..." becomes the page line. | Viewing | customer_charges, customer_charge_payments guarded |
| Records (local) | BusinessRecords.jsx:115-117, 219, 254-255, 270, 329-330, 374, 427, 477; RecordWorkflow.jsx:44-46 | Add record, Save changes, Delete, note, file add and remove, secret change, workflow steps. The modal footer shows the page line. | People and consent (consent functions allowed), Book | crm_records, crm_record_files, crm_record_secrets guarded |
| Knowledge (local) | BusinessKnowledge.jsx:77, 163, 200, 230 | Add an answer, gap Check or Dismiss, Edit, Try again, Remove | none | knowledge_items, knowledge_gaps guarded |
| Drafts (local) | BusinessDrafts.jsx:27, 47, 86-87; BusinessApp.jsx:541 | Draft Send and Dismiss (shows the page line), review link Save, live notice Clear | none | message_drafts, businesses or review_sources, live_notices guarded |
| Team (local) | BusinessTeam.jsx:125, 176-177, 204-205, 231 | Block time, Add staff, Time off, Edit hours, Remove block | none | staff_members, blocked_times guarded |
| Access and Approvals (local) | BusinessAccess.jsx:56, 91, 225-227, 271, 298, 305 | Approve or Decline, Hand over, Invite (header and empty state), invitation Send again or Cancel | **Remove access** (removing a member is allowed) | sensitive_approvals, business_invitations, business_members (role) guarded |
| Sending failed (local) | BusinessAccess.jsx:333, 368 | Send again for follow up tasks only | Send again for reminders and social messages (allowed; automations are paused, so they wait) | followup_tasks guarded; appointment_reminders, meta_outbox not guarded |
| Integrations (local) | BusinessMore.jsx:476-477, 517, 533-534, 558, 587, 593-594 | Turn on, Turn off, Remove, Shopify connect and disconnect, Google leads key and Stop | none | integrations, google_lead_keys guarded |
| Spam (local) | SpamPage.jsx:160, 235, 316, 395, 429, 436, 523, 556, 586, 646, 661 | Bulk actions, incident status buttons, Block or Unblock, note, reviewer select (disabled), list Add and Remove, settings Save. The incident footer shows the page line. | Viewing | spam_incidents, spam_list_entries, spam_settings guarded |

## Not done yet: planned and still showing writes during the stop

| Page | File | Planned | Server |
|---|---|---|---|
| Reviews | ReviewsPage.jsx:66, 96-98, 150-154, 176-177 | Add a review, Google connect and disconnect, Approve, Don't reply, Reopen | reviews, review_sources guarded |
| Automations | BusinessPages.jsx (AutomationsPage), BusinessAutomationRuns.jsx | Switches and edits | automations guarded |
| Receptionist settings | BusinessReceptionist.jsx:258 (canManage) | Every save | ai_agents, ai_agent_configs, business_voice guarded |
| Dispatch | BusinessScheduling.jsx:53 (DispatchPage) | Assign, status, return visit | Refused (they write appointments). Checklist is allowed (job_dispatch only), so keep it. |
| Settings panels | BusinessSettings.jsx (MANAGE and canEdit at 89, 141, 634, 791, 960), BusinessHours.jsx, BusinessForms.jsx, BusinessControls.jsx, settings/CapabilitiesPanel.jsx, settings/BusinessEmailPanel.jsx, BusinessTables.jsx:491 (table setup) | Every save of hours, forms, controls, capabilities, email, tables | Guarded. Billing, notification preferences, data requests and exports stay allowed. |
| Person drawer | BusinessProfile.jsx (edit form at about 228-252, 389-390) | Save only when just the opt-out boxes change. Any other field is refused, so the form needs an opt-out-only mode. | customers: opt-out-only updates allowed |
| Booking panel "Send again" | BookingMessages.jsx:91, 120 (canRetry) | Same as Sending failed: depends on the kind | mixed |
| Attention | BusinessMore.jsx:27 | No write button found in the page itself. Check its child cards. | calls guarded |
| Today | BusinessToday.jsx | Already gated by `canEdit` (role and not stopped) on the earlier commit | as above |

## Tests on the local commit

- `paymentStopRoles.test.mjs` (new): D-152 billing words and the words for each reason.
- `paymentStopSweep.test.mjs`, `paymentStopPages.test.mjs`, `paymentStopBanner.test.mjs` and `receptionistPaymentStop.test.mjs`: updated to the decided words.
- Web: 1388/1388 pass. lint passes. build passes.
- The pages marked "local" have no unit or browser test yet.
- Browser checks with screenshots so far: `scratchpad/fe5/{cb,pages,sweep}-check.cjs`. They cover the pushed pages only, and their reason strings need updating to the new role-based line.

## Update: server `reason` by role (payments lead; #682 70ca5628, #683 f6f6ce10, #691 c967b4a0)

`zella_payment_stop_state` returns `reason` only to owners and admins (and Zella Voice admins), following D-152. Managers, staff and viewers get `reason` null.

The local 17f1cabf already handles this:
- `paymentStopBanner` never reads `reason` for managers, staff and viewers. They always get the D-152 words.
- For owners and admins, a null or unknown `reason` gets the general words: "Your plan bill isn't paid. Calls are going to your fallback number."

Covered by `paymentStopRoles.test.mjs`, which runs reasons null and unknown for every role. Nothing needs to change.
