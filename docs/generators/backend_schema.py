#!/usr/bin/env python3
"""Writes docs/BACKEND_SCHEMA.md from a Postgres database that has the Zella Voice schema.

Usage (isolated test database only, never production with a password on the command line):
    python3 -I docs/generators/backend_schema.py --host /var/lib/postgresql/zella-sec --port 55433 --db zprod \
        > docs/BACKEND_SCHEMA.md

It reads the catalog only (tables, columns, keys, policies, triggers, functions, grants). It never reads rows.
Table purposes and groups are kept by hand below: a new table without an entry is listed under "Not yet described",
so the gap is visible. Keep this file and the generated document in the same pull request.
"""
import argparse
import re
import json
import subprocess
import sys

# group, then table -> one-line purpose
GROUPS = [
    ("Tenancy, people and access", {
        "ownership_transfers": "A business's ownership transfer: a code to the owner, the new owner accepts, a 48 hour wait, then the roles swap (AA31; only the code's hash is kept).",
        "support_access_grants": "Read-only support access to one business for one ticket, 2 hours, visible to the business, every view audited (AA32).",
        "businesses": "One row per business (tenant): name, industry, status, time zone, plan link.",
        "business_members": "A person's membership in a business and their role (owner, admin, manager, staff, viewer).",
        "business_invitations": "Team and owner invitations: email, role, token, expiry, who accepted.",
        "profiles": "One row per signed-in person: name, phone, preferences.",
        "staff_members": "Staff who do the work (may or may not sign in): name, role, skills, colour.",
        "staff_handovers": "Moving one person's open work to another person, with what was moved.",
        "time_off_requests": "Staff time off, requested and decided by a manager.",
        "platform_admins": "Zella Voice staff who can use the platform admin, and their platform role.",
        "platform_role_permissions": "Which named permissions each platform role has.",
        "platform_admin_grants": "Per-admin grants a Zella Voice owner gives (approvals.decide: may approve discounts and Custom prices); revoked, never deleted.",
        "platform_partner": "The Zella Voice owner's partner: at most one platform admin, named or cleared only by the owner with a reason; with the owner, the only approver (server only).",
        "admin_mfa_permits": "A short lived permit to verify an admin's additional authenticator, written after a fresh code from an existing one and used up on verification (server only).",
        "live_switch_approvals": "Each yes to a request to switch a live switch on, with the role it was given in; on needs the owner's and the partner's (server only).",
        "live_switch_stop_asks": "An admin's ask to the owner and the partner to switch something off, open until switched off or dismissed with a reason (server only).",
        "sensitive_approvals": "Two-person approval for risky actions (exports, erasure, role changes).",
        "legal_documents": "Versions of the terms and policies people accept.",
        "legal_acceptances": "Who accepted which legal document version, and when.",
        "audit_logs": "Append-only record of every privileged action. Only the server can write it.",
        "rollback_approvals": "A Zella Voice owner's approval to undo one guarded security rule: the migration, who approved and why, a 24-hour expiry, used once (server only, no policies, no grants).",
        "tenant_mismatches": "Refused cross-business requests, for investigation: the trusted and the other business, scope, function, reason and record IDs only (append only, server only; no business_id column, so no business export includes it).",
        "quarantined_events": "Provider events (texts, emails, calls) that map to no business, or to two: provider, its reference, the reason, the business named and the one the number belongs to, and the sender (masked, except for a STOP nobody could record), kept 90 days for a person and never assigned by guesswork; no message text (server only).",
        "zella_function_archive": "Original function definitions a migration replaced, kept for its exact rollback (server only, no tenant data).",
        "zella_migration_values": "Values a migration replaced (for example retention periods), kept so its rollback puts back exactly what it found (server only, no tenant data).",
        "platform_report_runs": "One weekly platform summary per week for Zella Voice admins (counts only; server only, read through zella_admin_weekly_reports with reports.view).",
        "zella_text_archive": "Every stored text value the writing cleanup changed, with the original, kept for its exact rollback (server only).",
        "zella_mfa_policy_gap_prior": "Previous row security and anon and authenticated grants of production's backup tables (with each table's oid), kept so the two step sign in fix's rollback restores them exactly; dropped by that rollback (server only, no tenant data).",
        "rate_limits": "Counters that slow down repeated requests per key and window.",
        "zella_db_small_fixes_record": "What the small database fixes migration changed (view settings and the like), kept for its exact rollback (server only, no tenant data).",
        "zella_call_attempts_cap_backup": "Saved callback and automation values the 2 call attempts cap lowered or turned off, kept for its exact rollback (sql/zella_call_attempts_cap.sql; server only).",
        "zella_call_attempts_cap_industry_backup": "Industry starting choices the 2 call attempts cap lowered, kept for its exact rollback (sql/zella_call_attempts_cap.sql; server only, platform data).",
        "zella_call_answered_record": "What the answered call definition (sql/zella_call_answered.sql) changed, kept for its exact rollback (server only, no tenant data).",
        "zella_call_answered_readers_record": "What the answered call readers migration (sql/zella_call_answered_readers.sql) changed, kept for its exact rollback (server only, no tenant data).",
        "zella_admin_no_caller_numbers_record": "What the admin phone number hiding migration (sql/zella_admin_no_caller_numbers.sql) changed, kept for its exact rollback (server only, no tenant data).",
        "zella_same_business_links": "The same business keys and parent indexes a migration added, kept so its rollback removes exactly those (server only, no tenant data).",
        "zella_migration_settings": "Platform settings a migration inserted, so its rollback removes only those (server only).",
        "oauth_states": "Calendar sign ins in progress: hash of a single use value per person, business and provider, 5 minutes (server only).",
        "platform_access_requests": "Requests that need a second person: the owner role and changes to the permission matrix (server only).",
        "platform_partner": "The Zella Voice owner's partner, the second approver: at most one, set only by a Zella Voice owner (server only).",
        "live_switch_catalog": "Every live switch: an admin turns it off, switching it on needs the owner and the partner (server only).",
        "live_switch_requests": "Requests to switch a live switch on, or a business back to full service, for a second person (server only).",
        "live_switch_approvals": "Each yes to a request to switch on; on needs both the owner and the partner (server only).",
        "live_switch_stop_asks": "An admin's ask to switch something off, for the owner or the partner (server only).",
    }),
    ("Business setup and industry configuration", {
        "industries": "The 28 industries Zella Voice serves.",
        "industry_configurations": "Each industry's versioned configuration (terms, booking model, defaults).",
        "industry_modules": "CRM modules available per industry.",
        "business_modules": "Which modules a business has switched on.",
        "business_capabilities": "Which kinds of work are on for a business (scheduling, check-ins, waitlist, dispatch, ...).",
        "industry_crm_presets": "Default record types and fields per industry.",
        "industry_automation_presets": "Default automations per industry.",
        "industry_automation_defaults": "Default automation settings applied when a business is created.",
        "industry_automation_runs": "Log of applying industry automation presets to a business.",
        "industry_message_policy": "Per-industry message policy (for example drafts only in regulated industries).",
        "business_hours": "Weekly opening hours per business (several ranges a day allowed).",
        "business_closures": "Holidays and one-off closures, whole or part day.",
        "business_languages": "Languages the receptionist offers for a business.",
        "business_voice": "The voice a business chose for its receptionist.",
        "business_phone_numbers": "Phone numbers assigned to a business (and their Vapi number id).",
        "business_verification_documents": "Business and owner verification documents (files in private storage).",
        "provisioning_steps": "Progress of each Create Business wizard step.",
        "business_export_jobs": "Whole business exports: who asked, the Zella Voice owner who approved, progress for resuming, and the 7 day download window. Server only.",
        "business_export_tables": "Which tables one whole business export has copied, with their row counts, so every page and resumed run reads the same copy. Removed when the export ends. Server only.",
        "business_export_rows": "One whole business export's copy of each table's rows, read page by page by key. Removed when the export ends. Server only.",
        "business_document_cleanup": "Verification uploads a cleanup run claimed as never confirmed, kept until their removal is recorded, so a confirmation and a cleanup can't both win for one file. Server only.",
        "activation_tests": "Results of the checks run before a business goes live.",
        "owner_onboarding": "The owner onboarding journey per business: current step, finish later and resume, identity attempts and provider result, accepted plan version (written only through the onboarding functions).",
        "owner_onboarding_steps": "When each of the seven onboarding steps was reached and completed for a business, and by whom.",
        "owner_onboarding_sections": "The owner's answer per detail section (Looks right or a change with a note), with a fingerprint of the details they confirmed.",
        "identity_verification_events": "Identity provider results, each processed once per provider and event id; unknown references kept as unmapped (server only).",
        "config_migration_snapshots": "Copy of a business's settings before a configuration upgrade, so it can be restored.",
        "zella_milestones": "First-time moments a business reached (first call answered, first booking, ...).",
        "platform_settings": "Platform-wide switches and settings (live switches, provider choices). No secrets.",
        "business_usage_preferences": "What a business wants to happen near or over its usage limits.",
    }),
    ("Customers and CRM", {
        "zella_customer_merges": "The merge ledger: which customer was merged into which in a business, and when, so later readers can tell a merged record from a new one (server only).",
        "customers": "A person the business serves (caller, client, patient, guest). Leads are customers not yet converted.",
        "customer_pending_changes": "A new email or phone a caller gave by phone for a customer on file, waiting for the team to approve.",
        "customer_relationships": "Verified links between people (parent, guardian, partner) with what each may do.",
        "customer_requests": "Things a customer asked for that staff must handle, with owner and due time.",
        "customer_consents": "Per-customer consent flags (older table; contact_consents is the history).",
        "contact_consents": "Append-only consent history per phone or email, channel and purpose.",
        "duplicate_reviews": "Possible duplicate customers waiting for staff to merge or keep apart.",
        "crm_tasks": "Tasks for staff on customers and records.",
        "crm_record_types": "A business's industry record types (pet, vehicle, matter, job, ...) and their fields.",
        "crm_records": "Industry records (one pet, one vehicle, one matter) linked to customers.",
        "crm_record_events": "History of each industry record.",
        "crm_record_files": "Files attached to records, with the upload check verdict.",
        "crm_record_secrets": "Private record fields (access codes, member IDs) kept apart and shown only to allowed roles.",
        "record_workflow_presets": "Default approvals, milestones and checks per record type.",
        "record_approvals": "Approvals waiting or decided on a record.",
        "record_milestones": "Dates coming up on a record (renewals, due services).",
        "record_inspections": "Checklists done on a record during a visit.",
        "record_exceptions": "Problems holding up work on a record until resolved.",
        "record_credits": "Units added to or used from a record (packages, class passes).",
        "quotes": "Quotes sent to customers and their status.",
        "customer_charges": "Money owed by a customer (records only; no card data).",
        "customer_charge_payments": "Payments recorded against a customer charge.",
        "data_rights_requests": "Customer data access, export and erasure requests.",
    }),
    ("Leads", {
        "lead_rules": "Per-business rules for new leads (sources, qualification, call-back timing).",
        "lead_questions": "Questions the receptionist asks a lead, and when an answer qualifies them.",
        "lead_submissions": "Raw lead submissions from forms and integrations, before they become customers.",
        "website_forms": "A business's website forms and chat widgets, with their public form key.",
        "website_sources": "Websites a business lets Zella Voice read for knowledge.",
        "website_pages": "Pages read from those websites.",
        "google_lead_keys": "Keys for Google Ads lead form webhooks (stored hashed).",
        "google_lead_events": "Google lead deliveries received, for de-duplication.",
        "assignment_rules": "How new work is assigned to staff, and when to alert about unassigned work.",
    }),
    ("Calls and the AI receptionist", {
        "released_phone_numbers": "Each released Zella Voice number and the business it last belonged to: only that business gets it back, any other only through an approved number move (server only).",
        "released_phone_ids": "The voice provider phone ID of each released number that had one, under the same rule (server only).",
        "ai_call_verification_failures": "Failed booking checks per phone call (name and date, or confirmation code), three then a message (server only).",
        "concurrent_call_limit_reasons": "Why a Zella Voice owner set a business's calls-at-the-same-time limit: old and new limit, reason, who, linked audit row (server only).",
        "calls": "Every inbound and outbound call: numbers, status, outcome, summary, transcript (role-restricted).",
        "call_costs": "Each call's cost as Vapi reported it, in millionths of a US dollar, with the voice provider and characters, under the call's own business (sql/zella_call_costs.sql; server only).",
        "call_messages": "Messages the receptionist took for the business.",
        "call_insights": "AI call intelligence results (topics, sentiment) when switched on.",
        "callbacks": "Calls the business owes a customer, with status and owner.",
        "callback_attempts": "Each attempt to make a callback.",
        "outbound_call_attempts": "Each call asked of the voice provider, written before the request and carrying our own id, so one with no answer is looked up and never dialled twice. Server only.",
        "ai_agents": "Receptionist agents per business.",
        "ai_agent_configs": "Receptionist settings per business (greeting, rules, escalation, safety lines).",
        "agent_config_versions": "Versions of the assistant configuration that was built and sent to Vapi.",
        "assistant_deliveries": "Which configuration version each call actually received.",
        "ai_tool_calls": "Every receptionist tool call, its arguments, answer and idempotency key.",
        "ai_answer_reports": "Staff reports of a wrong receptionist answer, with the right one.",
        "ai_response_samples": "Calls sampled for quality review and the reviewer's verdict.",
        "ai_eval_cases": "Test cases the receptionist must pass per industry.",
        "ai_eval_runs": "Each admin AI testing run of a business's test questions: who, when, passed, failed questions.",
        "vapi_request_receipts": "Vapi requests already accepted, so a replay is refused.",
        "vapi_refusals": "Hourly count of Vapi requests refused by the sign in check, by message type, reason and auth header names (server only; never a value or content).",
        "on_call_settings": "After-hours and emergency transfer settings per business.",
        "on_call_shifts": "The on-call rota: who takes transfers, when.",
        "on_call_reminders_sent": "Reminders sent to on-call staff, so each is sent once.",
        "store_lookup_guards": "Limits on order lookups by phone, per call and caller.",
        "business_message_only": "Businesses whose receptionist only takes messages until a second person returns them to full service (server only).",
        "ai_model_choices": "Allowed values for each platform AI model setting, kept by the owner (server only).",
        "ai_model_eval_runs": "Evaluation results per AI model setting and value, written only by a future evaluation runner (server only).",
        "business_ai_models": "A business's own AI model, chosen by a Zella Voice owner from its page once evaluations pass; no row means the platform model (sql/zella_business_ai_model.sql).",
        "ai_model_change_requests": "Requests to change a platform AI model setting: a passing evaluation and the owner's approval first (server only).",
        "ai_change_rollouts": "How a platform AI change reaches businesses, as states only: evaluation, owner, one pilot, 5% for 48 hours, owner again. Changes no setting (server only).",
        "call_samples": "Weekly sampled calls for review (2% a business, at most 5, never a sensitive industry) and each verdict, note masked (server only).",
        "emergency_ack_alerts": "Emergency calls alerted again because nobody acknowledged them in 15 minutes: how many times, when (server only).",
        "setup_test_calls": "Test calls asked for during setup: the number called and the mode (dry run while the switch is off). Nothing here places a call (server only).",
    }),
    ("Knowledge", {
        "knowledge_items": "Approved answers the receptionist may use.",
        "knowledge_versions": "History of each knowledge item.",
        "knowledge_gaps": "Questions the receptionist could not answer, for the owner to fill in.",
    }),
    ("Scheduling", {
        "appointments": "Bookings of every kind (appointments, jobs, visits, reservations, classes).",
        "appointment_confirmation_codes": "Each booking's 6 character confirmation code, read out by the caller to cancel or move by phone.",
        "appointment_reminders": "Reminders and confirmations due for each appointment.",
        "appointment_reschedule_links": "Private reschedule links sent to customers (stored hashed).",
        "blocked_times": "Times a staff member or the business cannot be booked.",
        "resources": "Rooms, chairs, bays and equipment bookings need.",
        "resource_needs": "Which resources each service needs, and how many.",
        "recurring_plans": "Repeat work (every two weeks, monthly) per customer.",
        "recurring_visits": "The visits generated from a recurring plan.",
        "job_dispatch": "Field job progress: en route, on site, finished, checklist.",
        "waitlist_entries": "People waiting for a time to free up.",
        "waitlist_offer_links": "Private links offering a freed time to someone on the waitlist.",
        "calendar_connections": "Connected Google or Outlook calendars (tokens in Vault, not here).",
        "business_email_senders": "The business's own email address for emails to its customers: a verified domain (Resend) or a connected Gmail or Outlook mailbox (tokens in Vault, not here).",
        "business_email_mailbox_links": "One time \"Connect your mailbox\" links a Zella Voice admin emails to a business owner (a hash of the token only, 7 days, used once).",
        "business_email_domain_removals": "Resend domains of expired or admin removed unverified business email domains, waiting to be removed at Resend.",
        "calendar_sync_queue": "Calendar sync work waiting for the calendar worker.",
        "restaurant_tables": "A restaurant's tables and seats.",
        "table_combinations": "Tables that can be joined for larger parties.",
        "table_states": "Each table's live state (free, seated, needs cleaning).",
        "table_blocks": "Times a table cannot be booked.",
        "table_events": "History of table changes.",
    }),
    ("Messages and conversations", {
        "texting_registrations": "A business's texting registration (10DLC), a record only; no row means not started.",
        "business_ai_texting": "A business's two way AI texting settings (D-313, D-314): its switch, bookings by text, the most AI replies an hour per conversation; server written.",
        "ai_text_replies": "The two way AI texting work queue (D-314): one item per inbound customer text, its own queue apart from bulk texting, with what the AI did; server only.",
        "texting_registration_details": "Create Business step 3's texting registration details (business type, tax ID with who confirmed it as the business's EIN, uses, opt-in and sample text) and the second Zella Voice owner's decision to submit them (sql/zella_texting_details.sql; server only).",
        "irs_ein_prefixes": "The EIN prefixes the IRS issues, the one list a new tax ID's first two digits are checked against (sql/zella_texting_details.sql; server only).",
        "business_messaging_profiles": "Each business's own Telnyx messaging profile and the numbers put on it, made from the admin dashboard (sql/zella_messaging_profiles.sql; server only).",
        "sms_range_counters": "Live texts per number range per minute (sql/zella_texting_range_guard.sql): up to sms_range_burst_limit texts (default 20) to a range within sms_range_burst_minutes (default 10) go, and the next one holds the range; server only.",
        "sms_range_holds": "A number range held by the texting range guard, with its alert; lifted by an admin with comms.manage and a reason, the history kept; server only.",
        "business_texting_pauses": "A business's texting paused for a carrier spam flag (AA33); lifted only by the owner or the partner.",
        "business_document_links": "Signed links to one document of one business, 7 days; only the SHA-256 of the code is kept.",
        "business_documents": "Receipts and confirmations behind signed links; the facts are fixed when made, amounts in cents.",
        "business_purge_notices": "Data deletion notices (M18): the address is kept only until the notice is finished, with no key to the business.",
        "customer_notes": "The team's notes on a person (REQ-CRM-07); written and removed only by zella_client_note and zella_client_note_remove.",
        "conversations": "A thread with a customer on one channel.",
        "conversation_messages": "Messages in a conversation.",
        "conversation_notes": "Staff notes on a conversation.",
        "message_templates": "Text and email templates (platform defaults and business copies).",
        "message_drafts": "Suggested messages waiting for staff approval: follow ups an automation drafted, and replies in a conversation (D-369).",
        "text_suggestion_jobs": "Suggested replies to customers' texts (D-369): one work item per text the receptionist does not answer itself; it only writes a suggestion a person may send; server only.",
        "inbound_sms_routes": "One row per inbound text event the Event Router routed: business and result, so each event is handled once (server only).",
        "sms_messages": "Every text prepared, sent, skipped or received, with status.",
        "zella_sms_stop_line_days": "One row per business, hashed customer number and local day: whether a typed inbox reply that day already carried the exact stop line (confirmed once it was sent), so the line is added at most once a day (D-245, D-249; server only, no phone number kept).",
        "email_messages": "Every email prepared, sent or skipped, with status.",
        "platform_emails": "The platform outbox: every email Zella Voice sends to a business, once per key, test mode while email sending is off.",
        "email_events": "Delivery, bounce and complaint events from the email provider.",
        "email_unsubscribe_tokens": "Private unsubscribe links (stored hashed).",
        "followup_tasks": "Follow-ups due (no-show, thank-you, quote, reactivation, callback fallback).",
        "automation_channel_reviews": "Automations whose channel needs an owner decision before they can run.",
        "meta_connections": "Connected Facebook, Instagram and WhatsApp accounts (tokens in Vault).",
        "meta_contacts": "People met on Meta channels, linked to customers.",
        "meta_events": "Webhook events received from Meta.",
        "meta_outbox": "Meta messages waiting to be sent.",
        "meta_templates": "Approved WhatsApp templates.",
        "social_flows": "Where a social-media conversation is in its question flow.",
        "live_notices": "Short notices the receptionist reads out (closed today, running late).",
    }),
    ("Spam and abuse", {
        "spam_settings": "Per-business spam protection settings.",
        "spam_incidents": "Detected spam calls, texts and form posts, with score and outcome.",
        "spam_incident_events": "History of each spam incident.",
        "spam_list_entries": "Numbers, addresses and words a business blocks or always allows.",
    }),
    ("Automations and background work", {
        "automations": "A business's automations and whether each is on.",
        "automation_runs": "Each run of an automation.",
        "automation_events": "Durable events waiting for, or handled by, the event router.",
        "automation_dead_letters": "Events that failed for good or have no handler yet, kept visible.",
        "workflow_executions": "Record of n8n workflow runs reported back to the database.",
        "n8n_dispatch_state": "How often the dispatcher called each n8n worker, and the stuck-item guard.",
        "scheduled_job_intents": "Each scheduled job's intended state (on or off), the reason, who recorded it and when (server only; a record, never a switch).",
        "integrations": "A business's connected integrations and their status.",
        "integration_secrets": "References to secrets for integrations (values in Vault).",
        "provider_health": "Latest health check per provider.",
        "provider_bills": "The monthly bill a Zella Voice owner typed in for an outside service whose cost Zella Voice doesn't track, one per service and month (server only; set and read by the two owners, audited).",
        "provider_budgets": "The monthly budget a Zella Voice owner set for an outside service, one per service; a platform alert warns at 80% and 100% of it (server only; set and read by the two Zella Voice owners through zella_provider_budget_set and zella_provider_budgets, sql/zella_provider_budgets.sql).",
    }),
    ("Locations (sql/zella_location*.sql)", {
        "locations": "A business's locations: one main named after it, more within its plan; status setting up, live, paused or closed.",
        "location_settings": "Only what is changed for one location (time zone, address, hours, closed days, greeting, transfers, services, knowledge).",
        "member_locations": "Members limited to chosen locations; no rows means every location.",
        "staff_locations": "Bookable staff linked to chosen locations; no rows means every location.",
        "resource_reservations": "Each booking's hold on its staff member and exclusive resources, kept by exclusion constraints (no double booking).",
        "business_book_anyway": "Whether a business's owner turned on 'book anyway' (off by default).",
        "book_anyway_uses": "Each overlap booked with 'book anyway', and the ones that existed before, append-only.",
        "location_requests": "Paid extra locations asked for, approved or rejected by the owner or the partner; a pending one holds its name.",
        "location_number_holds": "A closed location's number held 30 days, then the business owner's keep, move or release choice.",
        "location_extra_periods": "The days a paid extra location is live, metered only (never charged here).",
        "location_go_live_checks": "Go-live steps a person confirms for a location (the owner's sign-off).",
        "location_test_calls": "Setup test calls asked for a location's own number, in request order, with the number choice they tested.",
        "location_number_choices": "How each location gets its own number: a new number order or its own number forwarded, with its revision.",
        "location_close_moves": "What a closing location's bookings and callbacks became: moved, canceled, left, callbacks moved, messages or drafts.",
    }),
    ("Offers, reviews and growth", {
        "offers": "Platform offers and promotions.",
        "offer_rules": "Who an offer applies to and when.",
        "offer_redemptions": "Offers a business redeemed.",
        "offer_events": "History of offer changes.",
        "offer_job_runs": "Runs of the offer background jobs.",
        "cross_sell_rules": "'You might also need' follow-up suggestions per service.",
        "review_sources": "Where a business's reviews come from (Google).",
        "reviews": "Reviews received and the reply drafts waiting for owner approval.",
    }),
    ("Billing and usage", {
        "billing_extra_lines": "Paid extra locations and numbers on a business's Stripe subscription.",
        "billing_next_bill_previews": "Stripe's preview of each business's next bill, kept with the time it was read.",
        "renewal_checkouts": "The prepaid renewal checkouts an owner starts (D-217, D-218): the plan, interval, the server's price and the period it pays for, pending, paid or failed, with its PaymentIntent. The business's owner reads; no client writes.",
        "renewal_link_notices": "The renewal link told once per period from 7 days before renewal with automatic payment off, sent or a dry run. Server only.",
        "renewal_upgrade_quotes": "Stripe's invoice preview total for an upgrade renewing early (D-350), one row per business and choice, the latest quote; the renewal checkout charges from a quote at most 10 minutes old. Server only.",
        "renewal_change_invoices": "Each Stripe invoice for a renewal plan change (billing_reason subscription_update, settled from the renewal credit) granted once: its checkout, total and the billing period it opened. Server only.",
        "payment_stop_notices": "One row per business, failed payment stop and mode: whether its owners and admins were told (sent) or it was only a dry run while payment_stop_live is off, so no one is told twice (server only, sql/zella_payment_stop_notice.sql).",
        "signup_checkouts": "Self sign-up payment (ARCHITECTURE §10.21 step 8): which application a sign-up checkout pays for, the server's priced choice, the agreement's sha256 and the refund promise. Server only.",
        "billing_checkout_plan_addons": "The monthly add-ons a self sign-up checkout charges, one recurring Stripe price each, at the application's price list version. Server only.",
        "signup_provision_jobs": "Self sign-up approval (ARCHITECTURE §10.21.6, build step 5): the one provisioning job a Zella Voice owner's approval writes, its steps in order with each state and the AI model chosen (null for the platform default). Server only; the admin reads it through zella_admin_signup_get.",
        "help_articles": "The Zella Voice Help library (ARCHITECTURE §10.22.7, D-343, D-346): public articles for businesses by topic and audience; the published words the assistant reads and a draft beside them; published by a Zella Voice owner. Seeded from docs/help; written only by the zella_admin_help_ functions.",
        "help_article_versions": "Every change to a help article (D-346): the action (draft saved, published, archived, restored, seeded), the words, who and when; Restore copies one back into the draft.",
        "support_chats": "The Zella Voice Help chat (ARCHITECTURE §10.22, D-341): one conversation between a signed in person and the Zella Voice assistant and team; its sign-up application and draft business, the status (assistant, waiting, team, closed), the reason and whether critical, who joined, the rating and the assistant's lease (server only). One open chat per person. Written only by the zella_support_ and zella_admin_support_ functions; the person reads their own, support.manage reads all.",
        "support_chat_messages": "The Zella Voice Help chat's messages (ARCHITECTURE §10.22): the person's, the assistant's (AI), the team's and system lines, plus internal team notes the person never reads; buttons; card numbers masked before a row is written. Its business is always its chat's (composite key).",
        "signup_staff_notes": "Staff notes on a self sign-up (ARCHITECTURE §10.21.16, D-348): written by the Zella Voice team in the admin dashboard, append only, never shown to the business (no applicant access). Card numbers masked and keys refused on the way in; deleted with a removed signup's data. Written only by zella_admin_signup_note_add.",
        "signup_applications": "Self sign-up applications (ARCHITECTURE §10.21, D-333): one per sign-up, tied to its user and draft business; the step reached, consents (version and sha256), the Teach Ava cards, voice and plan; risk flags and match columns for the reviewer only. One open application per user. Written only by the zella_signup_ functions; the applicant reads their own row without the flags.",
        "payment_stop_events": "One row per business for its latest failed payment stop: when it began and ended, and whether it was only a dry run while payment_stop_live is off.",
        "plans": "Shared (standard) plans, for later. Readable only by billing admins and members of a business on that plan.",
        "business_plans": "Each business's own plan, versioned: tier label, price, setup fee, allowances, languages, trial; a change is a new version.",
        "billing_pack_catalog": "The fixed add-on pack prices (minutes, texts, emails).",
        "pricing_catalog_versions": "Price list versions; exactly one is current. Rows never change except which one is current.",
        "pricing_plans": "The price list's plans (Core, Nova, Apex, Custom) per catalog version, prices in integer cents. Never edited.",
        "pricing_plan_limits": "Each catalog plan's limits (a value or unlimited). Never edited.",
        "pricing_addons": "Add-ons and usage packs in the price list, with their prices. Never edited.",
        "pricing_addon_plans": "Whether each add-on is included, priced or not offered on each plan, and how many. Never edited.",
        "pricing_overage": "Overage per resource and plan, in thousandths of a cent. Never edited.",
        "pricing_automation_packs": "The automation packs in the price list. Never edited.",
        "pricing_automation_pack_plans": "Whether each automation pack is included or an add-on on each plan. Never edited.",
        "pricing_automations": "The automations in each pack. Never edited.",
        "business_plan_discounts": "A business's plan-fee discount in basis points, who entered it and when; append-only, the newest applies.",
        "business_plan_discount_receipts": "The key of a discount save that changed nothing, so its retry answers the same.",
        "billing_discount_policy": "The owner's discount rules as one settings row: setup discount and offers, the approval threshold, expiry, yearly offers, daily limit.",
        "discount_approvals": "Setup discounts and offer claims above the threshold, waiting for an approver other than the requester; approved, declined, withdrawn or expired.",
        "custom_plan_requests": "A Custom plan price waiting for an approver; saved as a plan version only when approved.",
        "business_addons": "A business's add-ons: catalog version and code, quantity, chosen, active or stopped, and a stop or decrease scheduled at the period end. No prices.",
        "business_addon_requests": "Each add-ons save's idempotency key and answer. Server only.",
        "business_addon_notices": "Records about a business's add-ons (over a seat or number limit after a stop, a downgrade stop, a pack waiting); nothing is sent.",
        "price_change_notices": "A notice per business whose locked price changes when a price list is published to everyone. Records only.",
        "billing_periods": "One row per business per monthly allowance period (yearly plans too); usage is serialised on it.",
        "allowance_buckets": "Current balances per period: rolled-over minutes, plan, packs and the 5% buffer for appointment messages.",
        "pack_purchases": "Packs added to a business (step 2: admin grants only, with a reason; purchases come with payments).",
        "usage_charges": "Every subtraction from (or return to) a balance, once per idempotency key.",
        "auto_reload_settings": "The business owner's auto-reload choice (stored; reloads need payments).",
        "subscriptions": "A business's subscription and its state.",
        "payments": "Payments reported by the payment provider (no card data).",
        "billing_events": "Payment provider webhook events, applied once and in order.",
        "billing_stripe_links": "Zella Voice's own map from each Stripe id it created (customer, price, session, subscription, invoice, payment) to the business; the binding check reads only this. Server only.",
        "billing_outbox": "Commands to Stripe, each with its stored body and Idempotency-Key, sent by the billing worker (pending, sending, sent, retry, held). Server only.",
        "payment_stop_tables": "The list of every table holding a business's rows, each marked guarded (writes refused while the business is stopped for payment) or not, with the reason, for the payment stop write guard (sql/zella_payment_stop_writes.sql, built, not applied); the list itself holds no business's data. On production it lists one table, zella_sms_stop_line_days, marked not guarded: that table does hold each business's rows (business_id, keyed hashes of numbers), but only server functions write it.",
        "billing_quarantine": "Stripe events that failed the binding check or stayed unresolved: nothing granted until a person decides. Server only.",
        "billing_invoices": "Every Stripe invoice of a business, recorded from the object fetched from Stripe: status, totals in cents, lines, links. Server only.",
        "ledger_operation_keys": "One row per money operation posted to the ledger (invoice:, payment:, refund: ...), so none is posted twice. Server only.",
        "billing_owner_requests": "The owner's request keys for billing changes made from the CRM (Auto pay today): one row per operation and key with the value asked, so a double submit changes nothing and the same key with another value is refused. Server only (RLS on, no policies).",
        "billing_payment_consents": "The owner's agreement before each payment (the required I agree box): who, when, which business and payment, the exact words shown and their sha256, the terms version, the amount today, whether it recurs and the recurring amount, the add ons covered, and for Pay now when it went with the payment to Stripe (submitted_at: only that agreement buys add ons). One row per agreement: unique on the payment kind, the payment, the sha256 of the words and the exact add ons (codes, keys, prices), so two selections with the same total are two agreements. payment_intent: the PaymentIntent a Pay now press confirms; a paid invoice's add ons come only from the agreement submitted with the intent that paid it. Written only by the owner payment functions after rebuilding the words from server figures; read by the business's active owner; no client writes.",
        "billing_checkout_addons": "The add on packs chosen for an onboarding checkout, at the catalogue price when it started; lines of the same Checkout Session, granted once from that checkout's verified first invoice. Server only.",
        "billing_checkout_holds": "A billing-api request's 15-minute hold on a business's preparing Stripe Checkout (sha256 of the token only), so the release and the sweep keep a checkout a live request still uses (server only).",
        "auto_reload_cap_overrides": "A Zella Voice owner's highest auto reload monthly limit for one business, with the reason and who set it; otherwise the plan's limit applies (server only).",
        "billing_checkouts": "One Stripe Checkout attempt for a business's first payment or trial: the plan version, the amount from the plan, the session and its link; one open at a time. Server only.",
        "billing_refunds": "Refund requests and refunds: the payment, the kind (guarantee, setup fee, pack, yearly, error, made outside Zella Voice), the reserved amount in cents, the Zella Voice owner's decision and the Stripe refund. Server only.",
        "billing_disputes": "Chargebacks from Stripe: the payment, amount in cents, reason, respond by date and outcome (open, won, lost); the account is suspended while one is open. Server only.",
        "billing_email_intents": "Billing notices decided by the database (invoice, paid, failed, paused, renewal coming ...), one per business object, before the billing worker renders them into the platform outbox. Server only.",
        "billing_reconcile_runs": "Each reconciliation run (Stripe objects against our rows, or the ledger balance): how many were checked and every difference found. Nothing is corrected automatically. Server only.",
        "billing_plan_changes": "Upgrades and downgrades through Stripe: from and to plan version, Stripe's previewed prorated amount and its proration time, the owner's confirmation, the schedule for a downgrade. One open per subscription. Server only.",
        "plan_change_verifications": "A phone plan change's check that the caller is the business owner: name confirmed, a 6-digit code (hashed, never readable) sent to the owner's email or phone on file, 10 minutes, 3 tries (sql/zella_owner_plan_change.sql; server only).",
        "money_ledger": "Double entry money ledger in cents: each operation's lines sum to zero. Server only.",
        "usage_records": "Append-only usage ledger (one entry per finalised call; adjustments, never edits).",
        "usage_thresholds": "Usage warning levels per business.",
        "usage_threshold_events": "Warnings already raised, so each is raised once.",
        "usage_processing_issues": "Calls and messages whose usage could not be recorded yet, retried until resolved.",
        "voice_pricing": "Provider unit costs used for cost estimates.",
    }),
    ("Notifications, reports and support", {
        "notifications": "In-app notifications for business members.",
        "notification_preferences": "What each person wants to be told about, and how.",
        "staff_notifications": "Notifications for staff who don't sign in (by text or email).",
        "admin_alert_prefs": "Platform admin alert preferences.",
        "platform_alerts": "Platform alerts for Zella Voice staff (grouped, with resolution).",
        "admin_alert_email_sends": "Each alert digest emailed to the Zella Voice admins, frozen with its key until the provider answers or, with no clear answer for 20 hours, it is given up as unknown; its addresses and text are erased at either. Server only.",
        "platform_alert_rules": "One rule per alert kind: on or off, severity, who is emailed, repeat interval and quiet window (server only; urgent alerts are never switched off, lowered or held back).",
        "platform_incidents": "Incidents shown on the public status page.",
        "platform_incident_updates": "Progress notes on an incident (internal; owners are told only when the admin asks).",
        "business_report_schedules": "Which reports a business gets and when.",
        "business_report_runs": "Reports produced.",
        "support_tickets": "Support requests from businesses.",
        "support_ticket_notes": "Zella Voice admins' internal notes on support tickets (server only: the business never sees them).",
        "business_staff_notes": "Zella Voice staff's private notes about a business, kept when removed (server only: the business never sees them).",
        "business_recording_policies": "Recording on or off per business (no row means off); can't be on until a Zella Voice owner records legal approval (server only).",
        "data_retention_policies": "How long each kind of data is kept, the architecture's proposal and its legal review status (server only).",
        "retention_removed_files": "Verification files removed under retention: the document row and its outcome stay (server only).",
        "retention_purge_runs": "Purge runs of data past its retention period: the rows asked for, two approvals (one a Zella Voice owner), who ran it, the file paths it listed and the ones recorded as removed, and the counts (server only).",
        "business_deletion_requests": "Owner requests to delete a business account: confirmed by a Zella Voice admin, frozen, purged 30 days later (kept after the purge).",
        "provider_deletions": "Calls queued for deletion at Vapi (retention, customer erasure, account deletion); sent only while vapi_deletion_live is on.",
        "business_assistants": "Each business's saved AI receptionist at Vapi (dedicated receptionist, D-276): what it should be, what was sent and confirmed, and its sync state; one row per business, server only (sql/zella_dedicated_receptionist.sql).",
        "business_assistant_events": "Append-only history of each saved receptionist's syncs and changes, for admins (sql/zella_dedicated_receptionist.sql; server only).",
        "assistant_sync_wakes": "Each wake of the assistant-sync edge function, so a burst of edits makes one call (no business data; server only; sql/zella_assistant_sync_wake.sql).",
        "call_recording_optouts": "Calls whose caller asked not to be recorded (the do_not_record tool, voice-rules verified): Zella Voice keeps nothing of that call (sql/zella_recording_per_plan.sql; server only).",
        "legal_holds": "Businesses whose data must be kept whatever the retention periods say, until a Zella Voice owner releases the hold (server only).",
        "number_order_attempts": "Each number purchase sent to Telnyx, recorded before it is sent (our reference, how often, the checks since), so a lost answer is looked up and never bought twice (server only).",
        "number_orders": "Phone number purchases and releases through Telnyx and Vapi: who asked, which owner approved, the provider's answer (server only).",
        "number_moves": "Moving a Zella Voice number between businesses: prepared with consent, approved by the owner or the partner, a 24 hour hold (server only).",
        "support_ticket_messages": "The conversation on a support ticket that the business sees: Zella Voice replies and the business's answers (never the internal notes).",
    }),
]

# function -> one-line purpose, shown under its name. Optional: a function without one is listed as before.
FUNCTION_PURPOSES = {
    "zella_zone_place": "A zone's place name for people: 'America/Los_Angeles' is 'Los Angeles'.",
    "zella_local_words": "A wall-clock time in words, American style: 'Feb 1, 2027 at 9:00 AM, Chicago time'.",
    "zella_when_words": "An instant in words on a zone's clock (zella_local_words).",
    "zella_offset_instant": "Reads an ISO time only when it carries Z or an offset; otherwise null (booking starts).",
    "zella_wall_instants": "The instants whose wall-clock time in a zone falls in a range, split at the offset change.",
    "zella_open_ranges": "The instants a business is open for the hours that start on the given local days (hours past "
                         "midnight and closures included).",
    "zella_auto_reload_spent": "What auto reload spent in the business's own calendar month (the monthly cap).",
    "zella_appointment_timezone_trg": "Trigger: a new or moved appointment carries its business's current zone.",
    "zella_business_timezone_follow_trg": "Trigger: a business's coming appointments follow its new zone.",
    "zella_rate_limit_day": "A limit per business day, local midnight to local midnight (invitations).",
    "zella_profile_timezone_trg": "Trigger: a person's display time zone must be a known zone (BAD_TIMEZONE).",
    "zella_save_my_display_timezone": "The signed-in person saves their own display time zone (display only; null "
                                      "follows the device).",
}

SQL = r"""
with t as (
  select c.oid, c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind in ('r','p') and c.relname not like 'backup\_%'
)
select json_build_object(
 'tables', (select json_agg(json_build_object(
    'name', t.relname,
    'rls', (select relrowsecurity from pg_class where oid = t.oid),
    'cols', (select json_agg(json_build_object('n', a.attname, 't', format_type(a.atttypid, a.atttypmod),
                     'nn', a.attnotnull, 'd', pg_get_expr(d.adbin, d.adrelid)) order by a.attnum)
               from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
              where a.attrelid = t.oid and a.attnum > 0 and not a.attisdropped),
    'pk', (select string_agg(a.attname, ', ' order by array_position(k.conkey, a.attnum))
             from pg_constraint k join pg_attribute a on a.attrelid = k.conrelid and a.attnum = any(k.conkey)
            where k.conrelid = t.oid and k.contype = 'p'),
    'fks', (select json_agg(json_build_object(
                'cols', (select string_agg(a.attname, ', ') from pg_attribute a where a.attrelid = k.conrelid and a.attnum = any(k.conkey)),
                'ref', (select n2.nspname || '.' || c2.relname from pg_class c2 join pg_namespace n2 on n2.oid = c2.relnamespace where c2.oid = k.confrelid),
                'del', k.confdeltype) order by k.conname)
              from pg_constraint k where k.conrelid = t.oid and k.contype = 'f'),
    'uniq', (select json_agg(pg_get_constraintdef(k.oid) order by k.conname) from pg_constraint k where k.conrelid = t.oid and k.contype = 'u'),
    'pol', (select json_agg(json_build_object('n', p.policyname, 'c', p.cmd, 'r', p.roles) order by p.policyname)
              from pg_policies p where p.schemaname = 'public' and p.tablename = t.relname),
    'trg', (select json_agg(g.tgname order by g.tgname) from pg_trigger g where g.tgrelid = t.oid and not g.tgisinternal)
  ) order by t.relname) from t),
 'views', (select json_agg(viewname order by viewname) from pg_views where schemaname = 'public'),
 'funcs', (select json_agg(json_build_object('n', p.proname, 'a', pg_get_function_identity_arguments(p.oid),
             'r', pg_get_function_result(p.oid), 'sd', p.prosecdef, 'k', p.prokind,
             'anon', has_function_privilege('anon', p.oid, 'execute'),
             'auth', has_function_privilege('authenticated', p.oid, 'execute'))
             order by p.proname, pg_get_function_identity_arguments(p.oid))
             from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public')
)
"""

DEL = {"a": "no action", "r": "restrict", "c": "cascade", "n": "set null", "d": "set default"}


def esc(s):
    return str(s).replace("|", "\\|").replace("\n", " ")


def short_default(d):
    if d is None:
        return ""
    d = d.replace("::text", "").replace("::jsonb", "").replace("::character varying", "")
    return d if len(d) <= 40 else d[:37] + "..."


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", required=True)
    ap.add_argument("--port", default="5432")
    ap.add_argument("--db", required=True)
    ap.add_argument("--user", default="postgres")
    args = ap.parse_args()
    # the search_path is pinned: type and table names print relative to it (public, as the document always used), so the
    # output never depends on the session's or the server's setting (backend review of #729)
    out = subprocess.run(["psql", "-X", "-h", args.host, "-p", args.port, "-U", args.user, "-d", args.db, "-Atq",
                          "-c", "set search_path = public", "-c", SQL],
                         check=True, capture_output=True, text=True).stdout
    data = json.loads(out)
    tables = {t["name"]: t for t in data["tables"]}
    funcs = data["funcs"]
    w = sys.stdout.write

    described = {name for _, g in GROUPS for name in g}
    missing = sorted(set(tables) - described)
    gone = sorted(described - set(tables))

    w("# Zella Voice backend schema\n\n")
    w("The database is the single source of truth and the single enforcer of rules (`NN-6` in `ZELLA_VOICE_RULES.md`).\n")
    w("This is the reference for what is in it: every table and column, its keys, its row security policies and\n")
    w("triggers, and every function with who may call it. How the parts work together is in `docs/ARCHITECTURE.md`;\n")
    w("which migration is applied to production is in `docs/SCHEMA_STATUS.md`.\n\n")
    w("**Generated, do not edit by hand.** Run `docs/generators/backend_schema.py` against an isolated copy of the\n")
    w("production schema (`tests/lib/build_live.sh`: the baseline plus `sql/MANIFEST`). It shows only what is live: commit\n")
    w("the result in the pull request that records a migration as applied to production, never for built but unapplied\n")
    w("work. Table purposes live in that script.\n")
    w("It reads the catalog only, never rows.\n\n")
    npol = sum(len(t["pol"] or []) for t in tables.values())
    nrls = sum(1 for t in tables.values() if t["rls"])
    secdef = sum(1 for f in funcs if f["sd"])
    anon = sum(1 for f in funcs if f["anon"])
    w("## At a glance\n\n")
    w("| What | Count |\n|---|---|\n")
    w(f"| Tables (schema `public`) | {len(tables)} |\n")
    w(f"| Tables with row security on | {nrls} of {len(tables)} |\n")
    w(f"| Row security policies | {npol} |\n")
    w(f"| Columns | {sum(len(t['cols']) for t in tables.values())} |\n")
    w(f"| Views | {len(data['views'] or [])} |\n")
    w(f"| Functions | {len(funcs)} ({secdef} security definer, {anon} callable by `anon`) |\n\n")
    w("Rules every table follows:\n\n")
    w("- Business data carries `business_id`; row security and every function check the caller's membership and role\n")
    w("  in that business. Hiding something in the app is never the protection.\n")
    w("- Row security is on for every table. A new table without it is a defect.\n")
    w("- Secrets (provider tokens, keys) are never in these tables: they live in Supabase Vault and edge function\n")
    w("  secrets. Tables keep only a reference or a hash.\n")
    w("- History tables (`audit_logs`, `contact_consents`, `usage_records`, `*_events`) are append-only.\n")
    w("- Nothing is dropped or recreated. Changes are new, version-guarded migrations with a rollback in `sql/rollback/`.\n\n")
    w("Other schemas Zella Voice uses: `auth` (Supabase sign-in users), `storage` (files), `vault` (secrets),\n")
    w("`cron` (timed jobs), `net` (outbound calls from the database to n8n).\n\n")
    w("### Storage buckets\n\n| Bucket | Public | Holds |\n|---|---|---|\n")
    w("| `brand-assets` | yes | Zella Voice and business logos and backgrounds (no private data) |\n")
    w("| `business-documents` | no | Business and owner verification documents |\n")
    w("| `record-files` | no | Files attached to industry records, checked after upload |\n")
    w("| `voice-samples` | no | Voice picker samples made by the voice-sample function (server key only; `sql/zella_voice_samples.sql`) |\n\n")
    w("### Timed jobs (`cron.job`)\n\n")
    w("Each is a database job; most stay off until the owner approves going live (see `docs/MEMORY.md`).\n\n")
    w("| Job | Schedule (UTC) | Does |\n|---|---|---|\n")
    for j in [
        ("zella_dispatch", "every minute", "Wakes n8n workers only when work is due (`zella_dispatch_n8n`)"),
        ("zella_jobs_every5", "every 5 min", "Overdue leads, expire held slots and waitlist offers, transfer failures"),
        ("zella_jobs_every15", "every 15 min", "Quote follow-ups"),
        ("zella_jobs_hourly", "hourly", "Daily summaries at each business's local 8am"),
        ("zella_jobs_daily", "04:00", "Lead reactivation, setup incomplete, trials, payment policy"),
        ("zella_jobs_weekly", "Mon 08:00", "Weekly reviews"),
        ("zella_cron_cleanup", "03:30", "Clears old job history"),
        ("zella_usage_thresholds", "hourly at :23", "Usage warnings"),
        ("zella_spam_hourly", "hourly at :17", "Spam follow-up work"),
        ("zella_billing_reconcile", "every 15 min", "Applies billing events that arrived out of order"),
    ]:
        w(f"| `{j[0]}` | {j[1]} | {j[2]} |\n")
    w("\n## Contents\n\n")
    for title, g in GROUPS:
        # GitHub's heading id: lower case, punctuation other than "-" and "_" dropped, spaces to "-" (CodeAnt on #769)
        anchor = re.sub(r"[^\w\- ]", "", title.lower()).replace(" ", "-")
        w(f"- [{title}](#{anchor}): {', '.join(f'`{n}`' for n in g if n in tables)}\n")
    if missing:
        w(f"- [Not yet described](#not-yet-described): {', '.join(f'`{n}`' for n in missing)}\n")
    w("- [Functions](#functions)\n\n")

    def table(name, purpose):
        t = tables[name]
        w(f"### `{name}`\n\n{purpose}\n\n")
        w("| Column | Type | Required | Default |\n|---|---|---|---|\n")
        for c in t["cols"]:
            w(f"| `{c['n']}` | {esc(c['t'])} | {'yes' if c['nn'] else ''} | {esc(short_default(c['d']))} |\n")
        w("\n")
        bits = []
        if t["pk"]:
            bits.append(f"Primary key: `{t['pk']}`.")
        for u in t["uniq"] or []:
            bits.append(f"Unique: `{esc(u.replace('UNIQUE ', ''))}`.")
        for f in t["fks"] or []:
            bits.append(f"`{f['cols']}` → `{f['ref']}` (on delete {DEL.get(f['del'], f['del'])}).")
        pols = t["pol"] or []
        rls = "on" if t["rls"] else "**off**"
        if pols:
            names = ", ".join("{} ({})".format(esc(p["n"]), p["c"].lower()) for p in pols)
            bits.append("Row security: {}; policies: {}.".format(rls, names))
        elif t["rls"]:
            bits.append("Row security: on; no policies, so roles subject to row security (signed-in users and anon) "
                        "get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not "
                        "limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security "
                        "definer function runs with its function owner's rights.")
        else:
            bits.append("Row security: **off**; no policies. Access depends on table grants alone: a defect.")
        if t["trg"]:
            bits.append(f"Triggers: {', '.join(f'`{x}`' for x in t['trg'])}.")
        w("\n".join(f"- {b}" for b in bits) + "\n\n")

    for title, g in GROUPS:
        w(f"## {title}\n\n")
        for name, purpose in g.items():
            if name in tables:
                table(name, purpose)
    if missing:
        w("## Not yet described\n\nAdd a purpose for each in `docs/generators/backend_schema.py`.\n\n")
        for name in missing:
            table(name, "No description yet.")
    if gone:
        sys.stderr.write("described but not in the database: " + ", ".join(gone) + "\n")

    w("## Functions\n\n")
    w("Most rules live here. `SD` = security definer (runs with the owner's rights, so it must check the caller\n")
    w("itself and has a fixed `search_path`). `anon` = callable without signing in (public links and webhooks only).\n")
    w("`signed in` = callable by any signed-in person; the function then checks their business and role.\n")
    w("Functions callable by neither are for the server key, triggers and jobs only.\n\n")
    prefixes = {}
    for f in funcs:
        n = f["n"]
        key = n.split("_")[1] if n.startswith("zella_") and "_" in n[6:] else ("zella" if n.startswith("zella_") else "other")
        prefixes.setdefault(key, []).append(f)
    # small groups go together so the list stays readable
    big = {k: v for k, v in prefixes.items() if len(v) >= 3}
    small = [f for k, v in prefixes.items() if len(v) < 3 for f in v]
    order = sorted(big)
    for k in order + (["(other)"] if small else []):
        fs = big.get(k, small) if k != "(other)" else sorted(small, key=lambda f: f["n"])
        label = {"zella": "`zella_<word>` (one-word names)", "(other)": "Smaller groups and older helpers"}.get(k, f"`zella_{k}_*`")
        w(f"### {label} ({len(fs)})\n\n")
        w("| Function | Returns | SD | Who may call |\n|---|---|---|---|\n")
        for f in fs:
            callers = [name for name, ok in (("anon", f["anon"]), ("signed in", f["auth"])) if ok]
            who = ", ".join(callers) if callers else "server only"
            kind = " (procedure)" if f["k"] == "p" else ""
            purpose = FUNCTION_PURPOSES.get(f["n"])
            note = f"<br>{esc(purpose)}" if purpose else ""
            w(f"| `{f['n']}({esc(f['a'])})`{kind}{note} | {esc(f['r'] or '')} | {'yes' if f['sd'] else ''} | {who} |\n")
        w("\n")


if __name__ == "__main__":
    main()
