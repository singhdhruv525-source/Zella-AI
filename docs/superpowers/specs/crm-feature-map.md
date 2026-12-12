# CRM feature map (phase 0)

Every menu entry and every settings page of the business CRM, the Zella Voice feature behind it, and its home in the
new structure (`2026-12-09-crm-redesign-design.md`). Generated from the code on 9 Dec 2026 (`navConfig.js`,
`BusinessApp.jsx`, `BusinessSettings.jsx`), then checked by `tests/crm_feature_map/map_test.mjs`, which fails if a menu
entry or settings page is missing or listed twice.

How to read it:
- **Reads** and **Writes** list the tables and database functions called inside the page's own component. Calls made by
  shared hooks or child components can be missing, so each batch confirms its rows against the code before moving a page.
- **Status:** `keep` (stays, may be renamed), `merge` (becomes a tab or filter of another page), `move` (lives in
  another place), `remove` (its job is already done elsewhere; nothing is lost), `gap` (shown today without a working
  feature behind it; hidden until built).
- Group entries (rows whose route is "group") are menu headings, not pages.
- No screen in the redesign may show something this map can't back. A missing feature goes to the gaps list, never
  into a mock-up.

## Pages

| Current page | Key | Route and component | Reads | Writes | Roles | Capability or module | Industries | New group | Status | New home |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| today | `nav:today` | /app/ (BusinessToday, web/src/BusinessToday.jsx) | `restaurant_tables`, `appointments`, `customers`, `calls_view`, `conversations`, `crm_tasks`, `crm_records`, `staff_members`, `zella_today_operations` | `zella_complete_task` | all | none | all | Today | keep | Today |
| calendar | `nav:calendar` | /app/calendar (CalendarPage, web/src/BusinessPages.jsx) | `appointments`, `blocked_times`, `staff_members` | none | all | scheduling | where scheduling is on | Today | keep | Calendar, titles and buttons in term(bookings) |
| tables | `nav:tables` | /app/tables (TablesPage, web/src/BusinessTables.jsx) | `table_blocks` | `zella_table_action`, `zella_set_attendance`, `zella_remove_waitlist_entry` | all | tables | restaurant (hospitality optional) | Today | keep | Tables (restaurants) |
| dispatch | `nav:dispatch` | /app/dispatch (DispatchPage, web/src/BusinessScheduling.jsx) | `zella_dispatch_board`, `zella_dispatch_status`, `zella_dispatch_return_visit` | `zella_dispatch_assign`, `zella_dispatch_checklist` | all | dispatch | where dispatch is on | Today | keep | Jobs, label term(jobs) |
| resources | `nav:resources` | /app/resources (ResourcesPage, web/src/BusinessScheduling.jsx) | `resources`, `resource_needs`, `zella_resource_day` | `zella_resource_save`, `zella_resource_needs_save` | all | scheduling | where scheduling is on | Today | keep | Resources, own capability if the backend supports it |
| recurring | `nav:recurring` | /app/recurring (RecurringPage, web/src/BusinessScheduling.jsx) | `recurring_plans`, `recurring_visits`, `staff_members`, `resources`, `customers`, `zella_recurring_generate` | `zella_recurring_save` | all | scheduling | where scheduling is on | Today | keep | Plans, label term(plans) |
| checkins | `nav:checkins` | /app/checkins (CheckInsPage, web/src/BusinessCheckIns.jsx) | `appointments`, `staff_members` | `zella_set_attendance` | all | checkins | where checkins is on | Today | keep | Check ins (hospitality: Arrivals) |
| waitlist | `nav:waitlist` | /app/waitlist (WaitlistPage, web/src/BusinessWork.jsx) | `waitlist_entries` | `zella_remove_waitlist_entry` | all | waitlist, module calendar | where waitlist, module calendar is on | Today | keep | Waitlist |
| tasks | `nav:tasks` | /app/tasks (TasksPage, web/src/BusinessWork.jsx) | `crm_tasks`, `duplicate_reviews` | `zella_complete_task`, `zella_resolve_duplicate` | all | none | all | Today | merge | Follow ups, Tasks tab |
| follow | `nav:follow` | /app/follow (FollowThroughPage, web/src/RecordWorkflow.jsx) | `zella_workflow_due` | none | all | none | all | Today | merge | Follow ups: Dates coming up, Waiting for approval, Held up tabs |
| leads | `nav:leads` | /app/leads (LeadsPage, web/src/BusinessLeads.jsx) | none | none | all | none | all | Customers | keep | The only pipeline, label term(leads) |
| customers | `nav:customers` | /app/customers (CustomersPage, web/src/BusinessPages.jsx) | none | none | all | none | all | Customers | keep | Customers, plus Possible duplicates tab |
| money | `nav:money` | /app/money (MoneyPage, web/src/BusinessMoney.jsx) | `customer_charges`, `zella_business_currency` | none | WORK_ROLES | money | where money is on | Customers | keep | Payments and invoices |
| calls-messages | `nav:calls-messages` | group | group | none | all | none | all | Inbox | merge | Group becomes Inbox |
| attention | `nav:attention` | /app/attention (AttentionPage, web/src/BusinessMore.jsx) | `calls_view` | none | all | none | all | Inbox | merge | Inbox, Needs a person tab |
| inbox | `nav:inbox` | /app/inbox (InboxPage, web/src/BusinessInbox.jsx) | `conversations`, `integrations`, `zella_inbox_previews` | none | all | none | all | Inbox | keep | Inbox |
| messages | `nav:messages` | /app/messages (MessagesPage, web/src/BusinessPages.jsx) | `conversations` | none | all | none | all | Inbox | merge | Inbox, Texts and Email tabs |
| calls | `nav:calls` | /app/calls (CallsPage, web/src/BusinessCalls.jsx) | `calls_view` | none | all | module calls | where module calls is on | Inbox | merge | Inbox, Calls tab; a call opens recording, transcript, summary |
| callbacks | `nav:callbacks` | /app/callbacks (CallbacksPage, web/src/BusinessCallbacks.jsx) | `callbacks`, `customers`, `callback_attempts` | `zella_update_callback` | all | none | all | Inbox | keep | Callbacks |
| drafts | `nav:drafts` | /app/drafts (DraftsPage, web/src/BusinessDrafts.jsx) | `zella_list_drafts` | none | WORK_ROLES | none | all | Inbox | keep | To approve |
| failed | `nav:failed` | /app/failed (FailedWorkPage, web/src/BusinessAccess.jsx) | `zella_failed_work` | `zella_retry_failed` | LEAD_ROLES | none | all | Inbox | merge | Inbox, Sending failed filter |
| spam | `nav:spam` | /app/spam (SpamPage, web/src/SpamPage.jsx) | `zella_spam_overview` | `zella_spam_settings_get` | LEAD_ROLES | none | all | Inbox | keep | Spam protection |
| ai-receptionist | `nav:ai-receptionist` | group | group | none | all | module ai-receptionist | where module ai-receptionist is on | Receptionist and growth | keep | AI receptionist group |
| receptionist | `nav:receptionist` | /app/receptionist (ReceptionistPage, web/src/BusinessPages.jsx) | `ai_agents`, `calls_view` | none | all | none | all | Receptionist and growth | keep | AI receptionist: status, test, go live |
| transcripts | `nav:transcripts` | /app/transcripts (CallsPage, web/src/BusinessCalls.jsx) | `calls_view` | none | all | module calls | where module calls is on | Inbox | remove | Inbox call detail (same component as Calls) |
| call-rules | `nav:call-rules` | settings/receptionist/calls | settings page | none | all | none | all | Settings | move | Settings, AI receptionist, Call handling |
| knowledge | `nav:knowledge` | /app/knowledge (KnowledgePage, web/src/BusinessKnowledge.jsx) | `knowledge_gaps`, `knowledge_items`, `zella_answer_knowledge_gap` | `zella_dismiss_knowledge_gap` | all | module ai-receptionist | where module ai-receptionist is on | Receptionist and growth | keep | Questions to answer (same page, renamed) |
| automations | `nav:automations` | /app/automations (AutomationsPage, web/src/BusinessControls.jsx) | `automations`, `followup_tasks`, `automation_runs`, `audit_logs` | none | all | module automations | where module automations is on | Receptionist and growth | keep | Automations |
| lead-sources | `nav:lead-sources` | /app/lead-sources (LeadSourcesPage, web/src/BusinessMore.jsx) | `customers`, `appointments` | none | all | none | all | Receptionist and growth | merge | Reports, Lead sources tab |
| reviews | `nav:reviews` | /app/reviews (ReviewsPage, web/src/ReviewsPage.jsx) | `zella_reviews_list` | none | LEAD_ROLES | none | all | Receptionist and growth | keep | Reviews |
| reports | `nav:reports` | /app/reports (ReportsPage, web/src/BusinessMore.jsx) | `calls_view`, `appointments`, `customers`, `zella_performance_review` | none | all | none | all | Receptionist and growth | keep | Reports |
| team-staff | `nav:team-staff` | group | group | none | all | none | all | Team and settings | keep | Team group |
| team | `nav:team` | /app/team (TeamPage, web/src/BusinessTeam.jsx) | `staff_members`, `blocked_times`, `business_members` | none | all | none | all | Team and settings | keep | Team, label term(staff_plural) |
| scorecards | `nav:scorecards` | /app/scorecards (ScorecardsPage, web/src/ScorecardsPage.jsx) | `zella_staff_scorecards` | none | all | none | all | Team and settings | merge | Team, Scorecards tab (hidden for a team of one) |
| access | `nav:access` | /app/access (AccessPage, web/src/BusinessAccess.jsx) | `zella_team_roster`, `zella_list_invitations` | none | MANAGE_ROLES | none | all | Settings | move | Settings, Team and access, Team members |
| approvals | `nav:approvals` | /app/approvals (ApprovalsPage, web/src/BusinessAccess.jsx) | `zella_pending_approvals` | `zella_decide_approval` | MANAGE_ROLES | none | all | Settings | move | Settings, Security and privacy; count on the bell |
| security | `nav:security` | /app/security (SecurityLogPage, web/src/BusinessAccess.jsx) | none | `zella_security_log` | MANAGE_ROLES | none | all | Settings | move | Settings, Security and privacy, Audit history |
| integrations | `nav:integrations` | /app/integrations (IntegrationsPage, web/src/BusinessMore.jsx) | `integrations` | none | all | none | all | Team and settings | keep | Integrations |
| notifications | `nav:notifications` | settings/notifications/history | settings page | none | all | none | all | Bell | remove | The bell; rules stay in Settings |
| settings | `nav:settings` | /app/settings | group | none | all | none | all | Team and settings | keep | Settings home |
| Business profile: Business information | `settings:profile/info` | settings/profile/info (BusinessInfo, web/src/BusinessSettings.jsx) | none | `zella_set_business_logo` | per page | none | all | Settings | keep | Settings, Business profile |
| Business profile: Business address | `settings:profile/address` | settings/profile/address (BusinessAddress, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, Business profile |
| Business profile: Business hours | `settings:profile/hours` | settings/profile/hours (BusinessHours, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, Business profile |
| Business profile: Time zone and locale | `settings:profile/locale` | settings/profile/locale (TimezoneLocale, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, Business profile |
| Business profile: Branding | `settings:profile/branding` | settings/profile/branding (Branding, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, Business profile |
| Team and access: Team members | `settings:team/members` | settings/team/members (AccessPage, web/src/BusinessAccess.jsx) | `zella_team_roster`, `zella_list_invitations` | none | per page | none | all | Settings | move | Kept here; the menu's Team access is removed |
| Team and access: Roles and permissions | `settings:team/roles` | settings/team/roles (RolesPermissions, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, Team and access |
| Team and access: Team invitations | `settings:team/invitations` | settings/team/invitations (AccessPage, web/src/BusinessAccess.jsx) | `zella_team_roster`, `zella_list_invitations` | none | per page | none | all | Settings | keep | Settings, Team and access |
| Team and access: Staff availability | `settings:team/availability` | settings/team/availability (TeamPage, web/src/BusinessTeam.jsx) | `staff_members`, `blocked_times`, `business_members` | none | per page | none | all | Settings | keep | Settings, Team and access |
| Team and access: Work assignment | `settings:team/assignment` | settings/team/assignment (AssignmentSettings, web/src/settings/BusinessLeadPanels.jsx) | `assignment_rules` | none | per page | none | all | Settings | merge | One Assignment page |
| Team and access: Team security | `settings:team/security` | settings/team/security (SecurityLogPage, web/src/BusinessAccess.jsx) | none | `zella_security_log` | per page | none | all | Settings | move | Security and privacy |
| AI receptionist: AI receptionist overview | `settings:receptionist/overview` | settings/receptionist/overview (ReceptionistOverview, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, AI receptionist |
| AI receptionist: Voice and personality | `settings:receptionist/voice` | settings/receptionist/voice (ReceptionistEdit, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, AI receptionist |
| AI receptionist: Languages | `settings:receptionist/languages` | settings/receptionist/languages (LanguagePanel, web/src/settings/LanguagePanel.jsx) | `zella_business_language_get` | none | per page | none | all | Settings | keep | Settings, AI receptionist |
| AI receptionist: Services | `settings:receptionist/services` | settings/receptionist/services (ServicesPanel, web/src/BusinessSettings.jsx) | `zella_business_services_get` | none | per page | none | all | Settings | merge | One service list (Industry, Service catalog) |
| AI receptionist: Business knowledge | `settings:receptionist/knowledge` | settings/receptionist/knowledge (KnowledgePage, web/src/BusinessKnowledge.jsx) | `knowledge_gaps`, `knowledge_items`, `zella_answer_knowledge_gap` | `zella_dismiss_knowledge_gap` | per page | none | all | Settings | merge | Links to Questions to answer |
| AI receptionist: Website knowledge sources | `settings:receptionist/website` | settings/receptionist/website (WebsiteSources, web/src/settings/BusinessLeadPanels.jsx) | `website_pages`, `zella_website_status` | `zella_website_add_source`, `zella_website_set_page`, `zella_website_remove_source` | per page | none | all | Settings | keep | Settings, AI receptionist |
| AI receptionist: Call handling | `settings:receptionist/calls` | settings/receptionist/calls (ConfigFacts, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, AI receptionist |
| AI receptionist: Escalation and fallback | `settings:receptionist/escalation` | settings/receptionist/escalation (ConfigFacts, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, AI receptionist |
| AI receptionist: Appointment booking | `settings:receptionist/booking` | settings/receptionist/booking (Booking, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, AI receptionist |
| AI receptionist: AI testing | `settings:receptionist/testing` | settings/receptionist/testing (AiTesting, web/src/AiTesting.jsx) | `zella_admin_eval_overview` | `zella_admin_eval_run` | per page | none | all | Settings | keep | Settings, AI receptionist |
| AI receptionist: Version history | `settings:receptionist/versions` | settings/receptionist/versions (ReceptionistEdit, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, AI receptionist |
| Phone system: Phone numbers | `settings:phone/numbers` | settings/phone/numbers (PhoneNumbers, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, Phone system |
| Phone system: Phone setup | `settings:phone/setup` | settings/phone/setup (PhoneSetup, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, Phone system |
| Phone system: Call routing | `settings:phone/routing` | settings/phone/routing (ConfigFacts, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, Phone system |
| Phone system: Voice usage | `settings:phone/usage` | settings/phone/usage (VoiceUsage, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | move | Billing, Usage tab |
| Phone system: Call recording and privacy | `settings:phone/recording` | settings/phone/recording (Recording, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, Phone system |
| Phone system: Troubleshooting | `settings:phone/troubleshooting` | settings/phone/troubleshooting (PhoneTroubleshooting, web/src/BusinessSettings.jsx) | `zella_integration_summary` | none | per page | none | all | Settings | keep | Settings, Phone system |
| Billing and subscription: Current plan | `settings:billing/plan` | settings/billing/plan (CurrentPlan, web/src/BusinessSettings.jsx) | `zella_owner_continue_plan` | none | per page | none | all | Settings | keep | Settings, Billing and subscription |
| Billing and subscription: Usage and charges | `settings:billing/usage` | settings/billing/usage (VoiceUsage, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | merge | Billing, Usage (tabs) |
| Billing and subscription: Calling usage | `settings:billing/calling` | settings/billing/calling (BusinessCallingUsage, web/src/settings/CallingUsagePanels.jsx) | `zella_call_usage_summary` | `zella_call_usage_records` | per page | none | all | Settings | merge | Billing, Usage (tabs) |
| Billing and subscription: AI usage protection | `settings:billing/protection` | settings/billing/protection (UsageProtection, web/src/BusinessSettings.jsx) | `zella_usage_preferences`, `zella_billing_overview` | none | per page | none | all | Settings | merge | Billing, Usage (tabs) |
| Billing and subscription: Invoices and payments | `settings:billing/invoices` | settings/billing/invoices (PaymentsSettingsPanel, web/src/settings/BillingPanels.jsx) | none | none | per page | none | all | Settings | keep | Settings, Billing and subscription |
| Billing and subscription: Balances and packs | `settings:billing/balances` | settings/billing/balances (BillingBalancesPanel, web/src/settings/BillingPanels.jsx) | none | none | per page | none | all | Settings | keep | Settings, Billing and subscription |
| Billing and subscription: Auto reload | `settings:billing/auto-reload` | settings/billing/auto-reload (AutoReloadPanel, web/src/settings/BillingPanels.jsx) | none | none | per page | none | all | Settings | keep | Settings, Billing and subscription |
| Billing and subscription: Offers and promo codes | `settings:billing/offers` | settings/billing/offers (BusinessOffersSettings, web/src/settings/BusinessLeadPanels.jsx) | none | none | per page | none | all | Settings | keep | Settings, Billing and subscription |
| Billing and subscription: Payment methods | `settings:billing/payment-methods` | settings/billing/payment-methods | inline | inline | per page | none | all | Settings | keep | Settings, Billing and subscription |
| Billing and subscription: Plan changes | `settings:billing/changes` | settings/billing/changes (PlanChanges, web/src/BusinessSettings.jsx) | `plans` | `zella_business_request` | per page | none | all | Settings | keep | Settings, Billing and subscription |
| Billing and subscription: Cancellation | `settings:billing/cancellation` | settings/billing/cancellation (Cancellation, web/src/BusinessSettings.jsx) | none | `zella_business_request` | per page | none | all | Settings | keep | Settings, Billing and subscription |
| Calendar and appointments: Calendar connections | `settings:calendar/connections` | settings/calendar/connections (CalendarConnections, web/src/BusinessSettings.jsx) | `calendar_connections` | `zella_calendar_disconnect`, `edge calendar-connect` | per page | none | all | Settings | merge | Integrations, Calendar accounts |
| Calendar and appointments: Appointment settings | `settings:calendar/settings` | settings/calendar/settings (AppointmentSettings, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, Calendar and appointments |
| Calendar and appointments: Appointment types | `settings:calendar/types` | settings/calendar/types | inline | inline | per page | none | all | Settings | merge | Industry, Service catalog |
| Calendar and appointments: Scheduling rules | `settings:calendar/rules` | settings/calendar/rules (Card, web/src/BusinessCheckIns.jsx) | none | none | per page | none | all | Settings | keep | Settings, Calendar and appointments |
| Calendar and appointments: Appointment notifications | `settings:calendar/notifications` | settings/calendar/notifications (AutomationsPage, web/src/BusinessControls.jsx) | `automations`, `followup_tasks`, `automation_runs`, `audit_logs` | none | per page | none | all | Settings | keep | Settings, Calendar and appointments |
| CRM and customers: Customer records | `settings:crm/records` | settings/crm/records (CustomerRecords, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | merge | One Fields page |
| CRM and customers: Lead management | `settings:crm/leads` | settings/crm/leads (LeadSourcesPage, web/src/BusinessMore.jsx) | `customers`, `appointments` | none | per page | none | all | Settings | keep | Settings, CRM and customers |
| CRM and customers: Website forms | `settings:crm/forms` | settings/crm/forms (WebsiteForms, web/src/settings/BusinessLeadPanels.jsx) | `zella_website_forms` | none | per page | none | all | Settings | keep | Settings, CRM and customers |
| CRM and customers: Lead assignment rules | `settings:crm/assignment` | settings/crm/assignment (LeadRules, web/src/settings/BusinessLeadPanels.jsx) | `lead_rules`, `lead_questions` | none | per page | none | all | Settings | merge | One Assignment page |
| CRM and customers: Qualifying questions | `settings:crm/questions` | settings/crm/questions (LeadQuestions, web/src/settings/BusinessLeadPanels.jsx) | `lead_questions` | none | per page | none | all | Settings | keep | Settings, CRM and customers |
| CRM and customers: Pipeline | `settings:crm/pipeline` | settings/crm/pipeline | inline | inline | per page | none | all | Settings | keep | Settings, CRM and customers |
| CRM and customers: Custom fields | `settings:crm/fields` | settings/crm/fields (RecordSettingsPage, web/src/BusinessRecords.jsx) | none | none | per page | none | all | Settings | merge | One Fields page |
| CRM and customers: Import and export | `settings:crm/export` | settings/crm/export (DataExport, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | merge | One Import and export page |
| CRM and customers: Customer communication | `settings:crm/communication` | settings/crm/communication (Communication, web/src/BusinessSettings.jsx) | `contact_consents` | none | per page | none | all | Settings | keep | Settings, CRM and customers |
| Industry and workflows: Industry profile | `settings:industry/profile` | settings/industry/profile (IndustryProfile, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, Industry and workflows |
| Industry and workflows: Tables and seating | `settings:industry/tables` | settings/industry/tables (TableSetup, web/src/BusinessTables.jsx) | `zella_tables` | none | per page | none | all | Settings | keep | Shown only when the business has tables |
| Industry and workflows: What your business does | `settings:industry/capabilities` | settings/industry/capabilities (CapabilitiesPanel, web/src/settings/CapabilitiesPanel.jsx) | `zella_capabilities` | `zella_set_capability` | per page | none | all | Settings | merge | One switch list |
| Industry and workflows: Terminology | `settings:industry/terminology` | settings/industry/terminology (Terminology, web/src/BusinessSettings.jsx) | none | `zella_save_terminology` | per page | none | all | Settings | keep | Settings, Industry and workflows |
| Industry and workflows: Industry fields | `settings:industry/fields` | settings/industry/fields (RecordSettingsPage, web/src/BusinessRecords.jsx) | none | none | per page | none | all | Settings | merge | One Fields page |
| Industry and workflows: Workflow rules | `settings:industry/workflows` | settings/industry/workflows (AutomationsPage, web/src/BusinessControls.jsx) | `automations`, `followup_tasks`, `automation_runs`, `audit_logs` | none | per page | none | all | Settings | keep | Settings, Industry and workflows |
| Industry and workflows: Service catalog | `settings:industry/services` | settings/industry/services (ServicesPanel, web/src/BusinessSettings.jsx) | `zella_business_services_get` | none | per page | none | all | Settings | keep | Settings, Industry and workflows |
| Industry and workflows: Modules | `settings:industry/modules` | settings/industry/modules (BusinessModulesPanel, web/src/settings/BusinessModulesPanel.jsx) | `zella_workspace_navigation` | none | per page | none | all | Settings | merge | One switch list |
| Automations: Automation library | `settings:automations/library` | settings/automations/library (AutomationsPage, web/src/BusinessControls.jsx) | `automations`, `followup_tasks`, `automation_runs`, `audit_logs` | none | per page | none | all | Settings | remove | The menu's Automations page |
| Automations: Event based automations | `settings:automations/events` | settings/automations/events (Card, web/src/BusinessCheckIns.jsx) | none | none | per page | none | all | Settings | move | The menu's Automations page |
| Automations: Automation history | `settings:automations/history` | settings/automations/history (AutomationsPage, web/src/BusinessControls.jsx) | `automations`, `followup_tasks`, `automation_runs`, `audit_logs` | none | per page | none | all | Settings | move | The menu's Automations page |
| Automations: You might also need | `settings:automations/suggestions` | settings/automations/suggestions (CrossSellPanel, web/src/settings/CrossSellPanel.jsx) | `zella_cross_sell_list` | none | per page | none | all | Settings | move | The menu's Automations page |
| Automations: Failure recovery | `settings:automations/recovery` | settings/automations/recovery (FailedWorkPage, web/src/BusinessAccess.jsx) | `zella_failed_work` | `zella_retry_failed` | per page | none | all | Settings | move | The menu's Automations page |
| Integrations: Integrations | `settings:integrations/available` | settings/integrations/available (IntegrationsPage, web/src/BusinessMore.jsx) | `integrations` | none | per page | none | all | Settings | remove | The menu's Integrations page |
| Integrations: Calendar accounts | `settings:integrations/calendar` | settings/integrations/calendar (CalendarConnections, web/src/BusinessSettings.jsx) | `calendar_connections` | `zella_calendar_disconnect`, `edge calendar-connect` | per page | none | all | Settings | move | The menu's Integrations page |
| Integrations: Integration health | `settings:integrations/health` | settings/integrations/health (PhoneTroubleshooting, web/src/BusinessSettings.jsx) | `zella_integration_summary` | none | per page | none | all | Settings | move | Integrations, Health tab |
| SMS, email and messages: Messaging setup | `settings:messages/config` | settings/messages/config (MessagingSetup, web/src/BusinessSettings.jsx) | `zella_messaging_status` | none | per page | none | all | Settings | keep | Settings, SMS, email and messages |
| SMS, email and messages: Business email address | `settings:messages/business-email` | settings/messages/business-email (BusinessEmailPanel, web/src/settings/BusinessEmailPanel.jsx) | `zella_business_email_status` | none | per page | none | all | Settings | keep | Settings, SMS, email and messages |
| SMS, email and messages: Message templates | `settings:messages/templates` | settings/messages/templates (Templates, web/src/BusinessSettings.jsx) | `businesses`, `message_templates` | none | per page | none | all | Settings | keep | Settings, SMS, email and messages |
| SMS, email and messages: Communication rules | `settings:messages/rules` | settings/messages/rules (Card, web/src/BusinessCheckIns.jsx) | none | none | per page | none | all | Settings | keep | Settings, SMS, email and messages |
| SMS, email and messages: Review link | `settings:messages/reviews` | settings/messages/reviews (ReviewLinkPanel, web/src/BusinessDrafts.jsx) | none | `zella_get_review_link`, `zella_set_review_link` | per page | none | all | Settings | move | Reviews |
| SMS, email and messages: Delivery history | `settings:messages/history` | settings/messages/history (InboxPage, web/src/BusinessInbox.jsx) | `conversations`, `integrations`, `zella_inbox_previews` | none | per page | none | all | Settings | keep | Settings, SMS, email and messages |
| Notifications: Team notification rules | `settings:notifications/team` | settings/notifications/team (TeamNotificationRules, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, Notifications |
| Notifications: Usage notifications | `settings:notifications/usage` | settings/notifications/usage (UsageNotifications, web/src/BusinessSettings.jsx) | `zella_usage_preferences` | none | per page | none | all | Settings | keep | Settings, Notifications |
| Notifications: Notification history | `settings:notifications/history` | settings/notifications/history (NotificationHistory, web/src/BusinessSettings.jsx) | `staff_notifications` | none | per page | none | all | Settings | remove | The bell |
| Security and privacy: Account security | `settings:security/account` | settings/security/account (AccountSecurityPanel, web/src/settings/PersonalPanels.jsx) | none | none | per page | none | all | Settings | keep | Settings, Security and privacy |
| Security and privacy: Team access | `settings:security/team` | settings/security/team (AccessPage, web/src/BusinessAccess.jsx) | `zella_team_roster`, `zella_list_invitations` | none | per page | none | all | Settings | keep | Settings, Security and privacy |
| Security and privacy: Privacy | `settings:security/privacy` | settings/security/privacy (Privacy, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, Security and privacy |
| Security and privacy: Approvals | `settings:security/approvals` | settings/security/approvals (ApprovalsPage, web/src/BusinessAccess.jsx) | `zella_pending_approvals` | `zella_decide_approval` | MANAGE_ROLES | none | all | Settings | keep | Settings, Security and privacy (added in settings batch 1; the menu entry goes with the menu batch) |
| Security and privacy: Audit history | `settings:security/audit` | settings/security/audit (SecurityLogPage, web/src/BusinessAccess.jsx) | none | `zella_security_log` | per page | none | all | Settings | keep | Home of the security log |
| Security and privacy: Data management | `settings:security/data` | settings/security/data (DataExport, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | keep | Settings, Security and privacy |
| Reports and preferences: Dashboard preferences | `settings:reports/dashboard` | settings/reports/dashboard | inline | inline | per page | none | all | Settings | gap | Not built yet: hidden until built |
| Reports and preferences: Reporting preferences | `settings:reports/reporting` | settings/reports/reporting (ReportSchedule, web/src/BusinessSettings.jsx) | `zella_report_schedules` | none | per page | none | all | Settings | move | Reports |
| Reports and preferences: Business performance | `settings:reports/performance` | settings/reports/performance (ReportsPage, web/src/BusinessMore.jsx) | `calls_view`, `appointments`, `customers`, `zella_performance_review` | none | per page | none | all | Settings | remove | The menu's Reports page |
| Reports and preferences: Data export | `settings:reports/export` | settings/reports/export (DataExport, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | merge | One Import and export page |
| Help and support: Help center | `settings:help/center` | settings/help/center (HelpCenter, web/src/BusinessSettings.jsx) | none | none | per page | none | all | Settings | gap | Hidden until there are guides |
| Help and support: Support requests | `settings:help/tickets` | settings/help/tickets (SupportTickets, web/src/BusinessSettings.jsx) | `support_tickets` | `zella_business_request` | per page | none | all | Settings | keep | Settings, Help and support |
| Help and support: System status | `settings:help/status` | settings/help/status (SystemStatus, web/src/BusinessSettings.jsx) | `zella_integration_summary` | none | per page | none | all | Settings | keep | Settings, Help and support |
| Help and support: Feedback | `settings:help/feedback` | settings/help/feedback (SupportTickets, web/src/BusinessSettings.jsx) | `support_tickets` | `zella_business_request` | per page | none | all | Settings | keep | Settings, Help and support |
| Personal profile: My profile | `settings:me/profile` | settings/me/profile (MyProfilePanel, web/src/settings/PersonalPanels.jsx) | `zella_my_profile` | none | per page | none | all | Settings | keep | Settings, Personal profile |
| Personal profile: Personal security | `settings:me/security` | settings/me/security (AccountSecurityPanel, web/src/settings/PersonalPanels.jsx) | none | none | per page | none | all | Settings | keep | Settings, Personal profile |
| Personal profile: Appearance | `settings:me/appearance` | settings/me/appearance (AppearancePanel, web/src/settings/AppearancePanel.jsx) | none | none | per page | none | all | Settings | keep | Settings, Personal profile |
| Personal profile: Sign out | `settings:me/logout` | settings/me/logout (SignOutPanel, web/src/settings/PersonalPanels.jsx) | none | none | per page | none | all | Settings | keep | Settings, Personal profile |

## Industries

Words as they will read after the stored words fix (sentence case, US spelling, the industry's own job word); today's
stored words are in Title Case with some UK spellings. Capabilities from `sql/zella_capabilities.sql` and
`sql/zella_tables.sql` (Tables: on for restaurants, optional for hospitality).

| Industry | Customer | Booking | Job | Staff | Record types (corrected words) | Capabilities on | Optional | Copying types to remove | Gap (not built: separate request) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| automotive | Customer | Service appointment | Repair job | Service advisor | Vehicles, Repair orders, Loaner cars | scheduling, checkins, money | waitlist, dispatch | none | none |
| beauty-salon | Client | Appointment | Service | Stylist | Memberships, Service preferences, Color cards | scheduling, checkins, waitlist, money | classes | none | none |
| childcare | Parent | Tour | Enrollment | Staff member | Enrollments, Children, Incident reports | scheduling, money | classes | none | Waitlist for places (capability optional) |
| cleaning-services | Customer | Cleaning visit | Job | Cleaner | Properties, Cleaning visits, Cleaning plans | scheduling, dispatch, money, access_vault | none | Cleaning visits (Jobs), Cleaning plans (plans) | none |
| dental | Patient | Appointment | Treatment | Provider | Recalls, Inquiries, Treatment plans, Insurance coverage, New patient forms | scheduling, checkins, waitlist, money | none | Inquiries (Leads) | none |
| ecommerce | Customer | Call back | Order | Support agent | Orders, Returns, Support cases | orders, money | scheduling | none | Orders page for the orders capability |
| education | Student | Session | Enrollment | Instructor | Applications, Courses, Class sessions, Session bookings | scheduling, classes, money | checkins, waitlist | none | Classes page with attendance |
| electrical | Customer | Service call | Electrical job | Electrician | Jobs, Sites, Permits, Maintenance plans | scheduling, dispatch, money, access_vault | none | Jobs, Maintenance plans | none |
| financial-services | Client | Consultation | Case | Advisor | Opportunities, Service requests, Annual reviews | scheduling, money | checkins | Opportunities (Leads) | none |
| fitness | Member | Training session | Training session | Trainer | Memberships, Trials and inquiries, Classes, Class bookings, Freezes and cancellations | scheduling, classes, checkins, money | waitlist | Trials and inquiries becomes Trials | Classes page with capacity and attendance |
| healthcare | Patient | Appointment | Care case | Provider | Referrals, Administrative inquiries, Refill requests, Prior authorizations, Results callbacks, Insurance coverage | scheduling, checkins, waitlist, money | none | none | none |
| home-services | Customer | Service call | Service job | Service professional | Properties, Jobs, Service plans | scheduling, dispatch, money, access_vault | none | Jobs, Service plans | none |
| hospitality | Guest | Reservation | Reservation | Hospitality staff | Stays, Guest requests, Group and event inquiries, Room types, Lost and found | scheduling, checkins, money | waitlist, tables | none | none |
| hvac | Customer | Service call | HVAC job | HVAC technician | Equipment, Jobs, Service agreements, Properties | scheduling, dispatch, money, access_vault | none | Jobs (Service agreements becomes the plans page's name) | none |
| insurance | Client | Consultation | Policy request | Advisor | Policies, Claims, Quotes, Policy requests | scheduling, money | checkins | none | Renewal dates in Follow ups |
| landscaping-lawn-care | Customer | Service visit | Visit | Crew member | Jobs, Maintenance plans, Properties | scheduling, dispatch, money, access_vault | none | Jobs, Maintenance plans | none |
| legal | Client | Consultation | Matter | Attorney | Matters, Document requests, Deadlines | scheduling, money | checkins | none | Conflict check on new inquiries |
| other | Customer | Appointment | Task | Staff member | Inquiries, Records | scheduling, checkins, waitlist, money | dispatch, classes, orders, access_vault | none | none |
| pest-control | Customer | Treatment visit | Treatment | Technician | Jobs, Service plans, Properties, Application records | scheduling, dispatch, money, access_vault | none | Jobs, Service plans | none |
| pet-care-veterinary | Pet owner | Appointment | Visit | Team member | Pets, Reminders, Boarding stays | scheduling, checkins, waitlist, money | none | none | Vaccination dates in Follow ups |
| photography-events | Client | Booking | Shoot | Photographer | Bookings, Galleries | scheduling, money | none | Bookings (Calendar) | Contracts and packages |
| plumbing | Customer | Service call | Plumbing job | Technician | Jobs, Properties, Maintenance plans | scheduling, dispatch, money, access_vault | none | Jobs, Maintenance plans | none |
| professional-services | Client | Consultation | Project | Consultant | Opportunities, Projects | scheduling, money | checkins | Opportunities (Leads) | none |
| property-management | Tenant | Viewing | Maintenance request | Property manager | Maintenance requests, Leases, Units, Vendors, Rental applications | scheduling, dispatch, money, access_vault | checkins | none | Owners as a second kind of contact |
| real-estate | Client | Property viewing | Property deal | Agent | Requirements, Properties, Viewings, Deals, Open houses, Seller leads | scheduling, money | checkins, access_vault | Viewings (Calendar), Deals and Seller leads (Leads) | none |
| restaurant | Guest | Reservation | Reservation | Restaurant staff | Events and catering, Special requests, Walk in waitlist, Tables, Catering orders | scheduling, checkins, waitlist, money, tables | none | Walk in waitlist (Waitlist), Tables (Tables page); Events and catering merges with Catering orders | none |
| spa-wellness | Client | Appointment | Treatment | Therapist | Packages, Memberships, Intake forms | scheduling, checkins, waitlist, money | classes | none | none |
| travel | Traveler | Travel consultation | Booking | Travel advisor | Trips, Bookings, Traveler documents | scheduling, money | none | none | none |

## Gaps found

Features the review asked for that Zella Voice doesn't have. None of these are drawn in a mock-up; each is a separate
request for the owner.

- A Classes page (capacity, bookings, attendance) for fitness and education; today the "classes" capability has no page.
- An Orders page for ecommerce; today the "orders" capability has no page.
- Pipeline stages per industry (real estate buyer and seller, legal intake, dental new patient).
- Dates that drive follow ups: insurance renewals, pet vaccinations.
- Childcare waitlist for places, property owners as contacts, a legal conflict check, photography contracts and packages.
- Separate capabilities for Resources and Recurring visits (today both follow "scheduling", so every booking business sees them).
- Dashboard preferences (Settings, Reports) and the Help center guides: not built; hidden until they are.
