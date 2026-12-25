# Zella Voice backend schema

The database is the single source of truth and the single enforcer of rules (`NN-6` in `ZELLA_VOICE_RULES.md`).
This is the reference for what is in it: every table and column, its keys, its row security policies and
triggers, and every function with who may call it. How the parts work together is in `docs/ARCHITECTURE.md`;
which migration is applied to production is in `docs/SCHEMA_STATUS.md`.

**Generated, do not edit by hand.** Run `docs/generators/backend_schema.py` against an isolated copy of the
production schema (`tests/lib/build_live.sh`: the baseline plus `sql/MANIFEST`). It shows only what is live: commit
the result in the pull request that records a migration as applied to production, never for built but unapplied
work. Table purposes live in that script.
It reads the catalog only, never rows.

## At a glance

| What | Count |
|---|---|
| Tables (schema `public`) | 420 |
| Tables with row security on | 420 of 420 |
| Row security policies | 573 |
| Columns | 4826 |
| Views | 4 |
| Functions | 2494 (2230 security definer, 17 callable by `anon`) |

Rules every table follows:

- Business data carries `business_id`; row security and every function check the caller's membership and role
  in that business. Hiding something in the app is never the protection.
- Row security is on for every table. A new table without it is a defect.
- Secrets (provider tokens, keys) are never in these tables: they live in Supabase Vault and edge function
  secrets. Tables keep only a reference or a hash.
- History tables (`audit_logs`, `contact_consents`, `usage_records`, `*_events`) are append-only.
- Nothing is dropped or recreated. Changes are new, version-guarded migrations with a rollback in `sql/rollback/`.

Other schemas Zella Voice uses: `auth` (Supabase sign-in users), `storage` (files), `vault` (secrets),
`cron` (timed jobs), `net` (outbound calls from the database to n8n).

### Storage buckets

| Bucket | Public | Holds |
|---|---|---|
| `brand-assets` | yes | Zella Voice and business logos and backgrounds (no private data) |
| `business-documents` | no | Business and owner verification documents |
| `record-files` | no | Files attached to industry records, checked after upload |
| `voice-samples` | no | Voice picker samples made by the voice-sample function (server key only; `sql/zella_voice_samples.sql`) |

### Timed jobs (`cron.job`)

Each is a database job; most stay off until the owner approves going live (see `docs/MEMORY.md`).

| Job | Schedule (UTC) | Does |
|---|---|---|
| `zella_dispatch` | every minute | Wakes n8n workers only when work is due (`zella_dispatch_n8n`) |
| `zella_jobs_every5` | every 5 min | Overdue leads, expire held slots and waitlist offers, transfer failures |
| `zella_jobs_every15` | every 15 min | Quote follow-ups |
| `zella_jobs_hourly` | hourly | Daily summaries at each business's local 8am |
| `zella_jobs_daily` | 04:00 | Lead reactivation, setup incomplete, trials, payment policy |
| `zella_jobs_weekly` | Mon 08:00 | Weekly reviews |
| `zella_cron_cleanup` | 03:30 | Clears old job history |
| `zella_usage_thresholds` | hourly at :23 | Usage warnings |
| `zella_spam_hourly` | hourly at :17 | Spam follow-up work |
| `zella_billing_reconcile` | every 15 min | Applies billing events that arrived out of order |

## Contents

- [Tenancy, people and access](#tenancy-people-and-access): `ownership_transfers`, `support_access_grants`, `businesses`, `business_members`, `business_invitations`, `profiles`, `staff_members`, `staff_handovers`, `time_off_requests`, `platform_admins`, `platform_role_permissions`, `platform_admin_grants`, `platform_partner`, `admin_mfa_permits`, `live_switch_approvals`, `live_switch_stop_asks`, `sensitive_approvals`, `legal_documents`, `legal_acceptances`, `audit_logs`, `rollback_approvals`, `tenant_mismatches`, `quarantined_events`, `zella_function_archive`, `zella_migration_values`, `platform_report_runs`, `zella_text_archive`, `zella_mfa_policy_gap_prior`, `rate_limits`, `zella_db_small_fixes_record`, `zella_call_attempts_cap_backup`, `zella_call_attempts_cap_industry_backup`, `zella_call_answered_record`, `zella_call_answered_readers_record`, `zella_admin_no_caller_numbers_record`, `zella_same_business_links`, `zella_migration_settings`, `oauth_states`, `platform_access_requests`, `live_switch_catalog`, `live_switch_requests`
- [Business setup and industry configuration](#business-setup-and-industry-configuration): `industries`, `industry_configurations`, `industry_modules`, `business_modules`, `business_capabilities`, `industry_crm_presets`, `industry_automation_presets`, `industry_automation_defaults`, `industry_automation_runs`, `industry_message_policy`, `business_hours`, `business_closures`, `business_languages`, `business_voice`, `business_phone_numbers`, `business_verification_documents`, `provisioning_steps`, `business_export_jobs`, `business_export_tables`, `business_export_rows`, `business_document_cleanup`, `activation_tests`, `owner_onboarding`, `owner_onboarding_steps`, `owner_onboarding_sections`, `identity_verification_events`, `config_migration_snapshots`, `zella_milestones`, `platform_settings`, `business_usage_preferences`
- [Customers and CRM](#customers-and-crm): `zella_customer_merges`, `customers`, `customer_pending_changes`, `customer_relationships`, `customer_requests`, `customer_consents`, `contact_consents`, `duplicate_reviews`, `crm_tasks`, `crm_record_types`, `crm_records`, `crm_record_events`, `crm_record_files`, `crm_record_secrets`, `record_workflow_presets`, `record_approvals`, `record_milestones`, `record_inspections`, `record_exceptions`, `record_credits`, `quotes`, `customer_charges`, `customer_charge_payments`, `data_rights_requests`
- [Leads](#leads): `lead_rules`, `lead_questions`, `lead_submissions`, `website_forms`, `website_sources`, `website_pages`, `google_lead_keys`, `google_lead_events`, `assignment_rules`
- [Calls and the AI receptionist](#calls-and-the-ai-receptionist): `released_phone_numbers`, `released_phone_ids`, `ai_call_verification_failures`, `concurrent_call_limit_reasons`, `calls`, `call_costs`, `call_messages`, `call_insights`, `callbacks`, `callback_attempts`, `outbound_call_attempts`, `ai_agents`, `ai_agent_configs`, `agent_config_versions`, `assistant_deliveries`, `ai_tool_calls`, `ai_answer_reports`, `ai_response_samples`, `ai_eval_cases`, `ai_eval_runs`, `vapi_request_receipts`, `vapi_refusals`, `on_call_settings`, `on_call_shifts`, `on_call_reminders_sent`, `store_lookup_guards`, `business_message_only`, `ai_model_choices`, `ai_model_eval_runs`, `business_ai_models`, `ai_model_change_requests`, `ai_change_rollouts`, `call_samples`, `emergency_ack_alerts`, `setup_test_calls`
- [Knowledge](#knowledge): `knowledge_items`, `knowledge_versions`, `knowledge_gaps`
- [Scheduling](#scheduling): `appointments`, `appointment_confirmation_codes`, `appointment_reminders`, `appointment_reschedule_links`, `blocked_times`, `resources`, `resource_needs`, `recurring_plans`, `recurring_visits`, `job_dispatch`, `waitlist_entries`, `waitlist_offer_links`, `calendar_connections`, `business_email_senders`, `business_email_mailbox_links`, `business_email_domain_removals`, `calendar_sync_queue`, `restaurant_tables`, `table_combinations`, `table_states`, `table_blocks`, `table_events`
- [Messages and conversations](#messages-and-conversations): `texting_registrations`, `business_ai_texting`, `ai_text_replies`, `texting_registration_details`, `irs_ein_prefixes`, `business_messaging_profiles`, `sms_range_counters`, `sms_range_holds`, `business_texting_pauses`, `business_document_links`, `business_documents`, `business_purge_notices`, `customer_notes`, `conversations`, `conversation_messages`, `conversation_notes`, `message_templates`, `message_drafts`, `text_suggestion_jobs`, `inbound_sms_routes`, `sms_messages`, `zella_sms_stop_line_days`, `email_messages`, `platform_emails`, `email_events`, `email_unsubscribe_tokens`, `followup_tasks`, `automation_channel_reviews`, `meta_connections`, `meta_contacts`, `meta_events`, `meta_outbox`, `meta_templates`, `social_flows`, `live_notices`
- [Spam and abuse](#spam-and-abuse): `spam_settings`, `spam_incidents`, `spam_incident_events`, `spam_list_entries`
- [Automations and background work](#automations-and-background-work): `automations`, `automation_runs`, `automation_events`, `automation_dead_letters`, `workflow_executions`, `n8n_dispatch_state`, `scheduled_job_intents`, `integrations`, `integration_secrets`, `provider_health`, `provider_bills`, `provider_budgets`
- [Locations (sql/zella_location*.sql)](#locations-sqlzella_locationsql): `locations`, `location_settings`, `member_locations`, `staff_locations`, `resource_reservations`, `business_book_anyway`, `book_anyway_uses`, `location_requests`, `location_number_holds`, `location_extra_periods`, `location_go_live_checks`, `location_test_calls`, `location_number_choices`, `location_close_moves`
- [Offers, reviews and growth](#offers-reviews-and-growth): `offers`, `offer_rules`, `offer_redemptions`, `offer_events`, `offer_job_runs`, `cross_sell_rules`, `review_sources`, `reviews`
- [Billing and usage](#billing-and-usage): `billing_extra_lines`, `billing_next_bill_previews`, `renewal_checkouts`, `renewal_link_notices`, `renewal_upgrade_quotes`, `renewal_change_invoices`, `payment_stop_notices`, `signup_checkouts`, `billing_checkout_plan_addons`, `signup_provision_jobs`, `help_articles`, `help_article_versions`, `support_chats`, `support_chat_messages`, `signup_staff_notes`, `signup_applications`, `payment_stop_events`, `plans`, `business_plans`, `billing_pack_catalog`, `pricing_catalog_versions`, `pricing_plans`, `pricing_plan_limits`, `pricing_addons`, `pricing_addon_plans`, `pricing_overage`, `pricing_automation_packs`, `pricing_automation_pack_plans`, `pricing_automations`, `business_plan_discounts`, `business_plan_discount_receipts`, `billing_discount_policy`, `discount_approvals`, `custom_plan_requests`, `business_addons`, `business_addon_requests`, `business_addon_notices`, `price_change_notices`, `billing_periods`, `allowance_buckets`, `pack_purchases`, `usage_charges`, `auto_reload_settings`, `subscriptions`, `payments`, `billing_events`, `billing_stripe_links`, `billing_outbox`, `payment_stop_tables`, `billing_quarantine`, `billing_invoices`, `ledger_operation_keys`, `billing_owner_requests`, `billing_payment_consents`, `billing_checkout_addons`, `billing_checkout_holds`, `auto_reload_cap_overrides`, `billing_checkouts`, `billing_refunds`, `billing_disputes`, `billing_email_intents`, `billing_reconcile_runs`, `billing_plan_changes`, `plan_change_verifications`, `money_ledger`, `usage_records`, `usage_thresholds`, `usage_threshold_events`, `usage_processing_issues`, `voice_pricing`
- [Notifications, reports and support](#notifications-reports-and-support): `notifications`, `notification_preferences`, `staff_notifications`, `admin_alert_prefs`, `platform_alerts`, `admin_alert_email_sends`, `platform_alert_rules`, `platform_incidents`, `platform_incident_updates`, `business_report_schedules`, `business_report_runs`, `support_tickets`, `support_ticket_notes`, `business_staff_notes`, `business_recording_policies`, `data_retention_policies`, `retention_removed_files`, `retention_purge_runs`, `business_deletion_requests`, `provider_deletions`, `business_assistants`, `business_assistant_events`, `assistant_sync_wakes`, `call_recording_optouts`, `legal_holds`, `number_order_attempts`, `number_orders`, `number_moves`, `support_ticket_messages`
- [Not yet described](#not-yet-described): `audit_logs_default`, `audit_logs_pre_partition`, `audit_logs_y2026m12`, `audit_logs_y2027m01`, `audit_logs_y2027m02`, `audit_logs_y2027m03`, `audit_logs_y2027m04`, `audit_logs_y2027m05`, `audit_logs_y2027m06`, `audit_logs_y2027m07`, `audit_logs_y2027m08`, `audit_logs_y2027m09`, `audit_logs_y2027m10`, `audit_logs_y2027m11`, `audit_logs_y2027m12`, `audit_logs_y2028m01`, `audit_logs_y2028m02`, `audit_logs_y2028m03`, `audit_logs_y2028m04`, `audit_logs_y2028m05`, `audit_logs_y2028m06`, `audit_logs_y2028m07`, `audit_logs_y2028m08`, `audit_logs_y2028m09`, `audit_logs_y2028m10`, `audit_logs_y2028m11`, `audit_logs_y2028m12`, `automation_runs_default`, `automation_runs_pre_partition`, `automation_runs_y2026m12`, `automation_runs_y2027m01`, `automation_runs_y2027m02`, `automation_runs_y2027m03`, `automation_runs_y2027m04`, `automation_runs_y2027m05`, `automation_runs_y2027m06`, `automation_runs_y2027m07`, `automation_runs_y2027m08`, `automation_runs_y2027m09`, `automation_runs_y2027m10`, `automation_runs_y2027m11`, `automation_runs_y2027m12`, `automation_runs_y2028m01`, `automation_runs_y2028m02`, `automation_runs_y2028m03`, `automation_runs_y2028m04`, `automation_runs_y2028m05`, `automation_runs_y2028m06`, `automation_runs_y2028m07`, `automation_runs_y2028m08`, `automation_runs_y2028m09`, `automation_runs_y2028m10`, `automation_runs_y2028m11`, `automation_runs_y2028m12`, `google_profile_candidates`, `google_profile_connections`, `notifications_default`, `notifications_pre_partition`, `notifications_y2026m12`, `notifications_y2027m01`, `notifications_y2027m02`, `notifications_y2027m03`, `notifications_y2027m04`, `notifications_y2027m05`, `notifications_y2027m06`, `notifications_y2027m07`, `notifications_y2027m08`, `notifications_y2027m09`, `notifications_y2027m10`, `notifications_y2027m11`, `notifications_y2027m12`, `notifications_y2028m01`, `notifications_y2028m02`, `notifications_y2028m03`, `notifications_y2028m04`, `notifications_y2028m05`, `notifications_y2028m06`, `notifications_y2028m07`, `notifications_y2028m08`, `notifications_y2028m09`, `notifications_y2028m10`, `notifications_y2028m11`, `notifications_y2028m12`, `staff_invitation_admin_reasons`
- [Functions](#functions)

## Tenancy, people and access

### `ownership_transfers`

A business's ownership transfer: a code to the owner, the new owner accepts, a 48 hour wait, then the roles swap (AA31; only the code's hash is kept).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `from_user` | uuid | yes |  |
| `to_user` | uuid | yes |  |
| `status` | text | yes | 'awaiting_code' |
| `expired_at` | timestamp with time zone |  |  |
| `code_hash` | text |  |  |
| `code_expires_at` | timestamp with time zone |  |  |
| `code_tries` | smallint | yes | 0 |
| `codes_sent` | smallint | yes | 1 |
| `code_sent_at` | timestamp with time zone |  |  |
| `requested_at` | timestamp with time zone | yes | now() |
| `confirmed_at` | timestamp with time zone |  |  |
| `accepted_at` | timestamp with time zone |  |  |
| `hold_until` | timestamp with time zone |  |  |
| `completed_at` | timestamp with time zone |  |  |
| `cancelled_at` | timestamp with time zone |  |  |
| `cancelled_by` | uuid |  |  |
| `cancel_reason` | text |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: ownership_transfers_people_read (select), zella_mfa_required (all).

### `support_access_grants`

Read-only support access to one business for one ticket, 2 hours, visible to the business, every view audited (AA32).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `ticket_id` | uuid | yes |  |
| `areas` | text[] | yes |  |
| `reason` | text | yes |  |
| `opened_by` | uuid | yes |  |
| `opened_at` | timestamp with time zone | yes | now() |
| `expires_at` | timestamp with time zone | yes |  |
| `closed_at` | timestamp with time zone |  |  |
| `closed_by` | uuid |  |  |
| `close_reason` | text |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, ticket_id` → `public.support_tickets` (on delete cascade).
- Row security: on; policies: support_access_grants_owner_read (select), zella_mfa_required (all).

### `businesses`

One row per business (tenant): name, industry, status, time zone, plan link.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `name` | text | yes |  |
| `legal_name` | text |  |  |
| `industry_id` | uuid |  |  |
| `business_type` | text |  |  |
| `website` | text |  |  |
| `email` | text |  |  |
| `phone` | text |  |  |
| `address_line_1` | text |  |  |
| `address_line_2` | text |  |  |
| `city` | text |  |  |
| `state` | text |  |  |
| `postal_code` | text |  |  |
| `country` | text |  | 'US' |
| `timezone` | text |  | 'America/New_York' |
| `logo_url` | text |  |  |
| `onboarding_status` | text | yes | 'started' |
| `is_active` | boolean | yes | true |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `terminology_overrides` | jsonb | yes | '{}' |
| `setup_data` | jsonb | yes | '{}' |
| `suspended_at` | timestamp with time zone |  |  |
| `suspension_reason` | text |  |  |
| `cancel_at` | timestamp with time zone |  |  |
| `cancel_requested_at` | timestamp with time zone |  |  |
| `cancellation_reason` | text |  |  |
| `cancelled_at` | timestamp with time zone |  |  |
| `retention_until` | timestamp with time zone |  |  |
| `inbound_email_token` | text |  | encode(extensions.gen_random_bytes(16... |
| `business_size` | text |  |  |
| `description` | text |  |  |
| `alternate_phone` | text |  |  |
| `creation_key` | uuid |  |  |
| `voice_max_concurrent_calls` | integer |  |  |
| `industry_pilot` | boolean | yes | false |
| `knowledge_words_limit` | integer |  |  |
| `origin` | text | yes | 'team' |

- Primary key: `id`.
- `industry_id` → `public.industries` (on delete no action).
- Row security: on; policies: Members can view their business (select), zella_mfa_required (all).
- Triggers: `businesses_updated_at`, `zella_assistant_on_business_delete_trg`, `zella_assistant_on_business_trg`, `zella_audit_privileged_trg`, `zella_billing_email_business`, `zella_business_addons_on_live`, `zella_business_before_trg`, `zella_business_industry_gate_trg`, `zella_business_lifecycle_trg`, `zella_business_status_trg`, `zella_business_timezone_calendar`, `zella_business_timezone_check`, `zella_business_timezone_follow`, `zella_business_timezone_replan`, `zella_business_welcome`, `zella_crm_on_industry`, `zella_email_suspension`, `zella_fallback_number_guard`, `zella_industry_apply`, `zella_location_new_business`, `zella_payment_stop_guard`, `zella_signup_live_guard_trg`, `zella_stripe_cancel`.

### `business_members`

A person's membership in a business and their role (owner, admin, manager, staff, viewer).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid | yes |  |
| `role` | text | yes | 'staff' |
| `status` | text | yes | 'active' |
| `created_at` | timestamp with time zone | yes | now() |
| `accepts_work` | boolean | yes | true |
| `away_until` | timestamp with time zone |  |  |
| `last_assigned_at` | timestamp with time zone |  |  |
| `sms_alerts` | boolean | yes | true |

- Primary key: `id`.
- Unique: `(business_id, id)`.
- Unique: `(business_id, user_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; policies: Users can view their memberships (select), zella_mfa_required (all).
- Triggers: `zella_audit_privileged_trg`, `zella_email_role`, `zella_one_active_owner_ins`, `zella_one_active_owner_upd`, `zella_payment_stop_guard`.

### `business_invitations`

Team and owner invitations: email, role, token, expiry, who accepted.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `email` | text | yes |  |
| `owner_name` | text | yes |  |
| `invited_by` | uuid | yes |  |
| `status` | text | yes | 'pending' |
| `auth_user_id` | uuid |  |  |
| `invited_at` | timestamp with time zone |  |  |
| `accepted_at` | timestamp with time zone |  |  |
| `expires_at` | timestamp with time zone |  |  |
| `last_error` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `reminder_count` | integer | yes | 0 |
| `last_reminded_at` | timestamp with time zone |  |  |
| `role` | text | yes | 'owner' |
| `staff_id` | uuid |  |  |

- Primary key: `id`.
- `auth_user_id` → `auth.users` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `invited_by` → `auth.users` (on delete no action).
- `business_id, staff_id` → `public.staff_members` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_email_invitation`, `zella_fallback_number_guard`, `zella_payment_stop_guard`, `zella_staff_joined_link`, `zella_team_capacity_trg`.

### `profiles`

One row per signed-in person: name, phone, preferences.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes |  |
| `first_name` | text |  |  |
| `last_name` | text |  |  |
| `phone` | text |  |  |
| `avatar_url` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `portal_id` | text |  |  |
| `display_timezone` | text |  |  |

- Primary key: `id`.
- `id` → `auth.users` (on delete cascade).
- Row security: on; policies: Users can update their own profile (update), Users can view their own profile (select), zella_mfa_required (all).
- Triggers: `profiles_updated_at`, `zella_profile_timezone_check`.

### `staff_members`

Staff who do the work (may or may not sign in): name, role, skills, colour.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `name` | text | yes |  |
| `title` | text |  |  |
| `phone` | text |  |  |
| `email` | text |  |  |
| `color` | text | yes | '#2563EB' |
| `is_active` | boolean | yes | true |
| `working_hours` | jsonb | yes | '{}' |
| `sort_order` | integer | yes | 0 |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `user_id` | uuid |  |  |

- Primary key: `id`.
- Unique: `(business_id, id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, user_id` → `public.business_members` (on delete set null).
- Row security: on; policies: staff_members_manager_delete (delete), staff_members_manager_insert (insert), staff_members_manager_update (update), staff_members_member_select (select), zella_mfa_required (all), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_payment_stop_guard`, `zella_staff_deactivated_trg`, `zella_staff_leave_guard`, `zella_staff_link_guard`, `zella_staff_member_rules_trg`.

### `staff_handovers`

Moving one person's open work to another person, with what was moved.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `from_user` | uuid |  |  |
| `to_user` | uuid | yes |  |
| `note` | text |  |  |
| `moved` | jsonb | yes | '{}' |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Row security: on; policies: staff_handovers_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`, `zz_tenant_links`.

### `time_off_requests`

Staff time off, requested and decided by a manager.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `staff_id` | uuid | yes |  |
| `requested_by` | uuid |  |  |
| `from_at` | timestamp with time zone | yes |  |
| `to_at` | timestamp with time zone | yes |  |
| `reason` | text |  |  |
| `status` | text | yes | 'pending' |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `blocked_time_id` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id, blocked_time_id` → `public.blocked_times` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `staff_id` → `public.staff_members` (on delete cascade).
- `business_id, staff_id` → `public.staff_members` (on delete no action).
- Row security: on; policies: time_off_requests_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`, `zz_tenant_links`.

### `platform_admins`

Zella Voice staff who can use the platform admin, and their platform role.

| Column | Type | Required | Default |
|---|---|---|---|
| `user_id` | uuid | yes |  |
| `role` | text | yes | 'read_only_admin' |
| `is_active` | boolean | yes | true |
| `created_at` | timestamp with time zone | yes | now() |
| `created_by` | uuid |  |  |
| `can_approve` | boolean | yes | false |

- Primary key: `user_id`.
- `created_by` → `auth.users` (on delete set null).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_admin_access_guard`, `zella_audit_privileged_trg`, `zella_keep_an_owner`, `zella_keep_an_owner_turn`, `zella_owner_change_guard`, `zella_platform_admin_after_trg`, `zella_platform_admin_before_trg`, `zella_platform_admin_email_check`, `zella_platform_partner_guard`.

### `platform_role_permissions`

Which named permissions each platform role has.

| Column | Type | Required | Default |
|---|---|---|---|
| `role` | text | yes |  |
| `permission` | text | yes |  |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `role, permission`.
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_role_permissions_guard`.

### `platform_admin_grants`

Per-admin grants a Zella Voice owner gives (approvals.decide: may approve discounts and Custom prices); revoked, never deleted.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `user_id` | uuid | yes |  |
| `grant_key` | text | yes |  |
| `granted_by` | uuid | yes |  |
| `granted_at` | timestamp with time zone | yes | now() |
| `revoked_by` | uuid |  |  |
| `revoked_at` | timestamp with time zone |  |  |
| `note` | text |  |  |

- Primary key: `id`.
- `user_id` → `public.platform_admins` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `platform_partner`

The Zella Voice owner's partner, the second approver: at most one, set only by a Zella Voice owner (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `only_one` | boolean | yes | true |
| `user_id` | uuid | yes |  |
| `reason` | text | yes |  |
| `set_by` | uuid | yes |  |
| `set_at` | timestamp with time zone | yes | now() |

- Primary key: `only_one`.
- Unique: `(user_id)`.
- `user_id` → `public.platform_admins` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_keep_an_owner_partner`, `zella_keep_an_owner_partner_turn`.

### `admin_mfa_permits`

A short lived permit to verify an admin's additional authenticator, written after a fresh code from an existing one and used up on verification (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `factor_id` | uuid | yes |  |
| `expires_at` | timestamp with time zone | yes |  |

- Primary key: `factor_id`.
- `factor_id` → `auth.mfa_factors` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `live_switch_approvals`

Each yes to a request to switch on; on needs both the owner and the partner (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `request_id` | uuid | yes |  |
| `approver` | uuid | yes |  |
| `approver_kind` | text | yes |  |
| `reason` | text |  |  |
| `approved_at` | timestamp with time zone | yes | now() |

- Primary key: `request_id, approver`.
- `request_id` → `public.live_switch_requests` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `live_switch_stop_asks`

An admin's ask to switch something off, for the owner or the partner (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `switch_key` | text | yes |  |
| `business_id` | uuid |  |  |
| `reason` | text | yes |  |
| `asked_by` | uuid | yes |  |
| `status` | text | yes | 'open' |
| `closed_by` | uuid |  |  |
| `closed_at` | timestamp with time zone |  |  |
| `close_reason` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `sensitive_approvals`

Two-person approval for risky actions (exports, erasure, role changes).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `action` | text | yes |  |
| `entity_id` | uuid |  |  |
| `details` | jsonb | yes | '{}' |
| `requested_by` | uuid |  |  |
| `status` | text | yes | 'pending' |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `expires_at` | timestamp with time zone | yes | (now() + '2 days'::interval) |
| `used_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Row security: on; policies: sensitive_approvals_read (select), zella_mfa_required (all).
- Triggers: `zella_approval_decided_trg`, `zella_payment_stop_guard`.

### `legal_documents`

Versions of the terms and policies people accept.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `kind` | text | yes |  |
| `version` | text | yes |  |
| `title` | text | yes |  |
| `body` | text | yes | '' |
| `status` | text | yes | 'draft' |
| `requires_acceptance` | boolean | yes | false |
| `effective_at` | timestamp with time zone |  |  |
| `reviewed_by` | uuid |  |  |
| `reviewed_at` | timestamp with time zone |  |  |
| `published_by` | uuid |  |  |
| `published_at` | timestamp with time zone |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(kind, version)`.
- Row security: on; policies: legal_documents_published_read (select), zella_mfa_required (all).

### `legal_acceptances`

Who accepted which legal document version, and when.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `document_id` | uuid | yes |  |
| `business_id` | uuid |  |  |
| `user_id` | uuid | yes |  |
| `accepted_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(document_id, business_id, user_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `document_id` → `public.legal_documents` (on delete no action).
- Row security: on; policies: legal_acceptances_read (select), zella_mfa_required (all).

### `audit_logs`

Append-only record of every privileged action. Only the server can write it.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; policies: business members can view audit logs (select), zella_audit_billing_roles (select), zella_audit_hide_plan_saves (select), zella_mfa_required (all).
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `rollback_approvals`

A Zella Voice owner's approval to undo one guarded security rule: the migration, who approved and why, a 24-hour expiry, used once (server only, no policies, no grants).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `migration` | text | yes |  |
| `approved_by` | uuid | yes |  |
| `reason` | text | yes |  |
| `approved_at` | timestamp with time zone | yes | now() |
| `expires_at` | timestamp with time zone | yes |  |
| `used_at` | timestamp with time zone |  |  |
| `used_by` | text |  |  |

- Primary key: `id`.
- Row security: on; policies: zella_mfa_required (all).

### `tenant_mismatches`

Refused cross-business requests, for investigation: the trusted and the other business, scope, function, reason and record IDs only (append only, server only; no business_id column, so no business export includes it).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `occurred_at` | timestamp with time zone | yes | now() |
| `scope` | text | yes |  |
| `trusted_business_id` | uuid |  |  |
| `other_business_id` | uuid |  |  |
| `actor_kind` | text | yes |  |
| `function_name` | text | yes |  |
| `reason` | text | yes |  |
| `ids` | jsonb | yes | '{}' |
| `alert_id` | uuid |  |  |

- Primary key: `id`.
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_tenant_mismatches_append_only`.

### `quarantined_events`

Provider events (texts, emails, calls) that map to no business, or to two: provider, its reference, the reason, the business named and the one the number belongs to, and the sender (masked, except for a STOP nobody could record), kept 90 days for a person and never assigned by guesswork; no message text (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `provider` | text | yes |  |
| `event_type` | text | yes |  |
| `raw_ref` | text | yes |  |
| `reason` | text | yes |  |
| `claimed_business_id` | uuid |  |  |
| `mapped_business_id` | uuid |  |  |
| `recipient` | text |  |  |
| `sender` | text |  |  |
| `stop_keyword` | text |  |  |
| `status` | text | yes | 'open' |
| `occurrences` | integer | yes | 1 |
| `first_seen_at` | timestamp with time zone | yes | now() |
| `last_seen_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(provider, event_type, raw_ref)`.
- Row security: on; policies: zella_mfa_required (all).

### `zella_function_archive`

Original function definitions a migration replaced, kept for its exact rollback (server only, no tenant data).

| Column | Type | Required | Default |
|---|---|---|---|
| `migration` | text | yes |  |
| `signature` | text | yes |  |
| `definition` | text | yes |  |
| `definition_md5` | text | yes |  |
| `saved_at` | timestamp with time zone | yes | now() |

- Primary key: `migration, signature`.
- Row security: on; policies: zella_mfa_required (all).

### `zella_migration_values`

Values a migration replaced (for example retention periods), kept so its rollback puts back exactly what it found (server only, no tenant data).

| Column | Type | Required | Default |
|---|---|---|---|
| `migration` | text | yes |  |
| `key` | text | yes |  |
| `value` | jsonb |  |  |

- Primary key: `migration, key`.
- Row security: on; policies: zella_mfa_required (all).

### `platform_report_runs`

One weekly platform summary per week for Zella Voice admins (counts only; server only, read through zella_admin_weekly_reports with reports.view).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `kind` | text | yes | 'weekly_platform_summary' |
| `period_start` | date | yes |  |
| `period_end` | date | yes |  |
| `summary` | jsonb | yes |  |
| `alert_id` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(kind, period_start)`.
- Row security: on; policies: zella_mfa_required (all).

### `zella_text_archive`

Every stored text value the writing cleanup changed, with the original, kept for its exact rollback (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `migration` | text | yes |  |
| `tbl` | text | yes |  |
| `row_key` | text | yes |  |
| `col` | text | yes |  |
| `old_value` | text |  |  |
| `saved_at` | timestamp with time zone | yes | now() |

- Primary key: `migration, tbl, row_key, col`.
- Row security: on; policies: zella_mfa_required (all).

### `zella_mfa_policy_gap_prior`

Previous row security and anon and authenticated grants of production's backup tables (with each table's oid), kept so the two step sign in fix's rollback restores them exactly; dropped by that rollback (server only, no tenant data).

| Column | Type | Required | Default |
|---|---|---|---|
| `tbl` | text | yes |  |
| `tbl_oid` | oid | yes |  |
| `rls_was_on` | boolean | yes |  |
| `prior_grants` | text[] | yes |  |
| `recorded_at` | timestamp with time zone | yes | now() |

- Primary key: `tbl`.
- Row security: on; policies: zella_mfa_required (all).

### `rate_limits`

Counters that slow down repeated requests per key and window.

| Column | Type | Required | Default |
|---|---|---|---|
| `key` | text | yes |  |
| `window_start` | timestamp with time zone | yes |  |
| `hits` | integer | yes | 0 |

- Primary key: `key, window_start`.
- Row security: on; policies: zella_mfa_required (all).

### `zella_db_small_fixes_record`

What the small database fixes migration changed (view settings and the like), kept for its exact rollback (server only, no tenant data).

| Column | Type | Required | Default |
|---|---|---|---|
| `kind` | text | yes |  |
| `name` | text | yes |  |
| `detail` | jsonb |  |  |

- Primary key: `kind, name`.
- Row security: on; policies: zella_mfa_required (all).

### `zella_call_attempts_cap_backup`

Saved callback and automation values the 2 call attempts cap lowered or turned off, kept for its exact rollback (sql/zella_call_attempts_cap.sql; server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `kind` | text | yes |  |
| `id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `old_max_attempts` | integer |  |  |
| `old_auto_call` | boolean |  |  |

- Primary key: `kind, id`.
- Row security: on; policies: zella_mfa_required (all).

### `zella_call_attempts_cap_industry_backup`

Industry starting choices the 2 call attempts cap lowered, kept for its exact rollback (sql/zella_call_attempts_cap.sql; server only, platform data).

| Column | Type | Required | Default |
|---|---|---|---|
| `source` | text | yes |  |
| `industry_id` | uuid | yes |  |
| `trigger_type` | text | yes |  |
| `old_max_attempts` | integer | yes |  |

- Primary key: `source, industry_id, trigger_type`.
- Row security: on; policies: zella_mfa_required (all).

### `zella_call_answered_record`

What the answered call definition (sql/zella_call_answered.sql) changed, kept for its exact rollback (server only, no tenant data).

| Column | Type | Required | Default |
|---|---|---|---|
| `seq` | integer | yes | nextval('zella_call_answered_record_s... |
| `kind` | text | yes |  |
| `name` | text | yes |  |
| `before_md5` | text | yes |  |
| `after_md5` | text | yes |  |
| `edits` | jsonb | yes | '[]' |
| `saved` | jsonb | yes | '{}' |

- Primary key: `seq`.
- Unique: `(name)`.
- Row security: on; policies: zella_mfa_required (all).

### `zella_call_answered_readers_record`

What the answered call readers migration (sql/zella_call_answered_readers.sql) changed, kept for its exact rollback (server only, no tenant data).

| Column | Type | Required | Default |
|---|---|---|---|
| `seq` | integer | yes | nextval('zella_call_answered_readers_... |
| `kind` | text | yes |  |
| `name` | text | yes |  |
| `before_md5` | text | yes |  |
| `after_md5` | text | yes |  |
| `edits` | jsonb | yes | '[]' |
| `saved` | jsonb | yes | '{}' |

- Primary key: `seq`.
- Unique: `(name)`.
- Row security: on; policies: zella_mfa_required (all).

### `zella_admin_no_caller_numbers_record`

What the admin phone number hiding migration (sql/zella_admin_no_caller_numbers.sql) changed, kept for its exact rollback (server only, no tenant data).

| Column | Type | Required | Default |
|---|---|---|---|
| `seq` | integer | yes | nextval('zella_admin_no_caller_number... |
| `name` | text | yes |  |
| `before_md5` | text | yes |  |
| `after_md5` | text | yes |  |
| `edits` | jsonb | yes |  |

- Primary key: `seq`.
- Unique: `(name)`.
- Row security: on; policies: zella_mfa_required (all).

### `zella_same_business_links`

The same business keys and parent indexes a migration added, kept so its rollback removes exactly those (server only, no tenant data).

| Column | Type | Required | Default |
|---|---|---|---|
| `kind` | text | yes |  |
| `table_name` | text | yes |  |
| `object_name` | text | yes |  |
| `added_at` | timestamp with time zone | yes | now() |

- Primary key: `kind, table_name, object_name`.
- Row security: on; policies: zella_mfa_required (all).

### `zella_migration_settings`

Platform settings a migration inserted, so its rollback removes only those (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `migration` | text | yes |  |
| `key` | text | yes |  |

- Primary key: `migration, key`.
- Row security: on; policies: zella_mfa_required (all).

### `oauth_states`

Calendar sign ins in progress: hash of a single use value per person, business and provider, 5 minutes (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `nonce_hash` | text | yes |  |
| `user_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `provider` | text | yes |  |
| `created_at` | timestamp with time zone | yes | now() |
| `expires_at` | timestamp with time zone | yes |  |
| `used_at` | timestamp with time zone |  |  |

- Primary key: `nonce_hash`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `platform_access_requests`

Requests that need a second person: the owner role and changes to the permission matrix (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `kind` | text | yes |  |
| `target_user` | uuid |  |  |
| `target_role` | text |  |  |
| `permissions` | text[] |  |  |
| `reason` | text | yes |  |
| `requested_by` | uuid | yes |  |
| `status` | text | yes | 'requested' |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `decision_reason` | text |  |  |
| `before_value` | jsonb |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `expires_at` | timestamp with time zone | yes | (now() + '7 days'::interval) |

- Primary key: `id`.
- Row security: on; policies: zella_mfa_required (all).

### `live_switch_catalog`

Every live switch: an admin turns it off, switching it on needs the owner and the partner (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `key` | text | yes |  |
| `sort` | smallint | yes | 100 |

- Primary key: `key`.
- Row security: on; policies: zella_mfa_required (all).

### `live_switch_requests`

Requests to switch a live switch on, or a business back to full service, for a second person (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `switch_key` | text | yes |  |
| `business_id` | uuid |  |  |
| `reason` | text | yes |  |
| `requested_by` | uuid | yes |  |
| `status` | text | yes | 'requested' |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `decision_reason` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `expires_at` | timestamp with time zone | yes | (now() + '2 days'::interval) |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

## Business setup and industry configuration

### `industries`

The 28 industries Zella Voice serves.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `name` | text | yes |  |
| `slug` | text | yes |  |
| `description` | text |  |  |
| `is_active` | boolean | yes | true |
| `created_at` | timestamp with time zone | yes | now() |
| `sensitive` | boolean | yes | true |
| `booking_model` | text |  |  |
| `sensitive_changed_at` | timestamp with time zone |  |  |
| `identity` | jsonb | yes | '{"art": "generic", "ink": "#3B3F4C",... |
| `launch_state` | text | yes | 'not_launched' |
| `regulated` | boolean | yes | false |

- Primary key: `id`.
- Unique: `(name)`.
- Unique: `(slug)`.
- Row security: on; policies: Anyone can view active industries (select), Authenticated users can view active industries (select), zella_mfa_required (all).

### `industry_configurations`

Each industry's versioned configuration (terms, booking model, defaults).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `industry_id` | uuid | yes |  |
| `terminology` | jsonb | yes | '{}' |
| `statuses` | jsonb | yes | '{}' |
| `features` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `automation_defaults` | jsonb |  |  |
| `safety_rules` | text |  |  |
| `crm_dashboard` | text | yes | 'crm' |

- Primary key: `id`.
- Unique: `(industry_id)`.
- `industry_id` → `public.industries` (on delete cascade).
- Row security: on; policies: Authenticated users can view industry configurations (select), zella_mfa_required (all).

### `industry_modules`

CRM modules available per industry.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `industry_id` | uuid | yes |  |
| `name` | text | yes |  |
| `slug` | text | yes |  |
| `description` | text |  |  |
| `is_active` | boolean | yes | true |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(industry_id, slug)`.
- `industry_id` → `public.industries` (on delete cascade).
- Row security: on; policies: Authenticated users can view active industry modules (select), zella_mfa_required (all).

### `business_modules`

Which modules a business has switched on.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `module_id` | uuid | yes |  |
| `enabled` | boolean | yes | true |
| `configuration` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(business_id, module_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `module_id` → `public.industry_modules` (on delete cascade).
- Row security: on; policies: Members can view enabled business modules (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `business_capabilities`

Which kinds of work are on for a business (scheduling, check-ins, waitlist, dispatch, ...).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `capability` | text | yes |  |
| `enabled` | boolean | yes |  |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id, capability`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business_capabilities_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `industry_crm_presets`

Default record types and fields per industry.

| Column | Type | Required | Default |
|---|---|---|---|
| `key` | text | yes |  |
| `match` | text[] | yes |  |
| `config` | jsonb | yes |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `key`.
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_preset_field_privacy`.

### `industry_automation_presets`

Default automations per industry.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `industry_key` | text | yes |  |
| `name` | text | yes |  |
| `checklist_no` | integer |  |  |
| `description` | text |  |  |
| `trigger_type` | text | yes |  |
| `trigger_config` | jsonb | yes |  |

- Primary key: `id`.
- Unique: `(industry_key, name)`.
- Row security: on; policies: zella_mfa_required (all).

### `industry_automation_defaults`

Default automation settings applied when a business is created.

| Column | Type | Required | Default |
|---|---|---|---|
| `industry_id` | uuid | yes |  |
| `trigger_type` | text | yes |  |
| `enabled` | boolean | yes | true |
| `config` | jsonb | yes | '{}' |

- Primary key: `industry_id, trigger_type`.
- `industry_id` → `public.industries` (on delete cascade).
- Row security: on; policies: signed in read industry defaults (select), zella_mfa_required (all).

### `industry_automation_runs`

Log of applying industry automation presets to a business.

| Column | Type | Required | Default |
|---|---|---|---|
| `automation_id` | uuid | yes |  |
| `record_id` | uuid | yes |  |
| `step` | text | yes |  |
| `ran_at` | timestamp with time zone | yes | now() |
| `business_id` | uuid | yes |  |

- Primary key: `automation_id, record_id, step`.
- `automation_id, business_id` → `public.automations` (on delete cascade).
- `business_id` → `public.businesses` (on delete cascade).
- `record_id, business_id` → `public.crm_records` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_business_id_trg`.

### `industry_message_policy`

Per-industry message policy (for example drafts only in regulated industries).

| Column | Type | Required | Default |
|---|---|---|---|
| `industry_key` | text | yes |  |
| `policy` | jsonb | yes |  |
| `reason` | text |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `industry_key`.
- Row security: on; policies: industry_message_policy_read (select), zella_mfa_required (all).

### `business_hours`

Weekly opening hours per business (several ranges a day allowed).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `weekday` | smallint | yes |  |
| `opens` | time without time zone | yes |  |
| `closes` | time without time zone | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business_hours_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `business_closures`

Holidays and one-off closures, whole or part day.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `starts_on` | date | yes |  |
| `ends_on` | date | yes |  |
| `label` | text | yes | 'Closed' |
| `opens` | time without time zone |  |  |
| `closes` | time without time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business_closures_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `business_languages`

Languages the receptionist offers for a business.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `primary_language` | text | yes | 'en-US' |
| `extra_languages` | text[] | yes | '{}'[] |
| `greeting` | text |  |  |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business_languages_read (select), zella_mfa_required (all).
- Triggers: `zella_email_languages`, `zella_payment_stop_guard`.

### `business_voice`

The voice a business chose for its receptionist.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `voice_id` | text | yes |  |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |
| `provider` | text | yes | '11labs' |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_email_voice`, `zella_payment_stop_guard`, `zella_voice_cartesia_only`.

### `business_phone_numbers`

Phone numbers assigned to a business (and their Vapi number id).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `e164` | text | yes |  |
| `vapi_phone_number_id` | text |  |  |
| `label` | text |  |  |
| `status` | text | yes | 'active' |
| `created_at` | timestamp with time zone | yes | now() |
| `location_id` | uuid |  |  |

- Primary key: `id`.
- Unique: `(e164)`.
- Unique: `(vapi_phone_number_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, location_id` → `public.locations` (on delete no action).
- Row security: on; policies: business_phone_numbers_member_read (select), zella_mfa_required (all).
- Triggers: `zella_fallback_number_guard`, `zella_location_chosen_number`, `zella_location_email`, `zella_location_fallback_number_guard`, `zella_location_fill`, `zella_location_hold_number_left`, `zella_number_assign_guard`, `zella_number_capacity_lock`, `zella_number_move_guard`, `zella_number_orders_reserved`, `zella_phone_capacity_trg`, `zella_phone_routing_identity_guard`, `zella_released_number_guard`, `zella_released_number_record`, `zella_released_number_record_all`.

### `business_verification_documents`

Business and owner verification documents (files in private storage).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `file_path` | text | yes |  |
| `file_name` | text | yes |  |
| `mime_type` | text | yes |  |
| `size_bytes` | integer | yes |  |
| `status` | text | yes | 'pending_review' |
| `review_note` | text |  |  |
| `uploaded_by` | uuid |  |  |
| `reviewed_by` | uuid |  |  |
| `reviewed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `review_checks` | jsonb |  |  |
| `first_verified_by` | uuid |  |  |
| `first_verified_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Unique: `(file_path)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business_verification_documents_owner_read (select), zella_mfa_required (all).
- Triggers: `zella_document_cleanup_guard`, `zella_document_review_guard_trg`, `zella_onboarding_document_rejected`, `zella_payment_stop_guard`.

### `provisioning_steps`

Progress of each Create Business wizard step.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `step` | text | yes |  |
| `status` | text | yes | 'pending' |
| `error` | text |  |  |
| `updated_at` | timestamp with time zone | yes | now() |
| `attempt_id` | uuid |  |  |

- Primary key: `business_id, step`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `business_export_jobs`

Whole business exports: who asked, the Zella Voice owner who approved, progress for resuming, and the 7 day download window. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `business_name` | text | yes |  |
| `status` | text | yes | 'requested' |
| `requested_by` | uuid | yes |  |
| `request_reason` | text | yes |  |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `decision_reason` | text |  |  |
| `progress` | jsonb | yes | '{}' |
| `attempts` | integer | yes | 0 |
| `claim_token` | uuid |  |  |
| `claimed_at` | timestamp with time zone |  |  |
| `started_at` | timestamp with time zone |  |  |
| `finished_at` | timestamp with time zone |  |  |
| `manifest_path` | text |  |  |
| `expires_at` | timestamp with time zone |  |  |
| `last_error` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_email_export`.

### `business_export_tables`

Which tables one whole business export has copied, with their row counts, so every page and resumed run reads the same copy. Removed when the export ends. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `job_id` | uuid | yes |  |
| `table_name` | text | yes |  |
| `row_count` | integer | yes |  |
| `taken_at` | timestamp with time zone | yes | now() |

- Primary key: `job_id, table_name`.
- `job_id` → `public.business_export_jobs` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `business_export_rows`

One whole business export's copy of each table's rows, read page by page by key. Removed when the export ends. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `job_id` | uuid | yes |  |
| `table_name` | text | yes |  |
| `k` | text | yes |  |
| `r` | jsonb | yes |  |

- Primary key: `job_id, table_name, k`.
- `job_id, table_name` → `public.business_export_tables` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `business_document_cleanup`

Verification uploads a cleanup run claimed as never confirmed, kept until their removal is recorded, so a confirmation and a cleanup can't both win for one file. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `path` | text | yes |  |
| `claimed_at` | timestamp with time zone | yes | now() |
| `removed_at` | timestamp with time zone |  |  |

- Primary key: `path`.
- Row security: on; policies: zella_mfa_required (all).

### `activation_tests`

Results of the checks run before a business goes live.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `ok` | boolean | yes |  |
| `detail` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: activation_tests_select (select), zella_mfa_required (all).

### `owner_onboarding`

The owner onboarding journey per business: current step, finish later and resume, identity attempts and provider result, accepted plan version (written only through the onboarding functions).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `current_step` | text | yes | 'welcome' |
| `started_by` | uuid |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `paused_at` | timestamp with time zone |  |  |
| `resumed_at` | timestamp with time zone |  |  |
| `completed_at` | timestamp with time zone |  |  |
| `identity_attempts` | integer | yes | 0 |
| `identity_reference` | text | yes | replace((gen_random_uuid()), '-', '') |
| `identity_provider_status` | text |  |  |
| `identity_provider_at` | timestamp with time zone |  |  |
| `plan_accepted_version` | integer |  |  |
| `plan_accepted_at` | timestamp with time zone |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id`.
- Unique: `(identity_reference)`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, plan_accepted_version` → `public.business_plans` (on delete no action).
- `started_by` → `auth.users` (on delete set null).
- Row security: on; policies: owner_onboarding_read (select), zella_mfa_required (all).

### `owner_onboarding_steps`

When each of the seven onboarding steps was reached and completed for a business, and by whom.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `step` | text | yes |  |
| `reached_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `completed_by` | uuid |  |  |

- Primary key: `business_id, step`.
- `business_id` → `public.owner_onboarding` (on delete cascade).
- `completed_by` → `auth.users` (on delete set null).
- Row security: on; policies: owner_onboarding_steps_read (select), zella_mfa_required (all).

### `owner_onboarding_sections`

The owner's answer per detail section (Looks right or a change with a note), with a fingerprint of the details they confirmed.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `section` | text | yes |  |
| `status` | text | yes |  |
| `note` | text |  |  |
| `admin_note` | text |  |  |
| `confirmed_hash` | text |  |  |
| `answered_by` | uuid |  |  |
| `answered_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id, section`.
- `answered_by` → `auth.users` (on delete set null).
- `business_id` → `public.owner_onboarding` (on delete cascade).
- Row security: on; policies: owner_onboarding_sections_read (select), zella_mfa_required (all).

### `identity_verification_events`

Identity provider results, each processed once per provider and event id; unknown references kept as unmapped (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `provider` | text | yes |  |
| `event_id` | text | yes |  |
| `scope` | text | yes |  |
| `business_id` | uuid |  |  |
| `outcome` | text | yes |  |
| `subject` | text |  |  |
| `occurred_at` | timestamp with time zone |  |  |
| `result` | text | yes |  |
| `received_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(provider, event_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `config_migration_snapshots`

Copy of a business's settings before a configuration upgrade, so it can be restored.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `taken_at` | timestamp with time zone | yes | now() |
| `taken_by` | uuid |  |  |
| `languages` | jsonb |  |  |
| `escalation_rules` | jsonb |  |  |
| `setup_knowledge` | jsonb | yes | '[]' |
| `applied` | jsonb |  |  |
| `restored_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `zella_milestones`

First-time moments a business reached (first call answered, first booking, ...).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `key` | text | yes |  |
| `reached_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id, key`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `platform_settings`

Platform-wide switches and settings (live switches, provider choices). No secrets.

| Column | Type | Required | Default |
|---|---|---|---|
| `key` | text | yes |  |
| `value` | jsonb | yes |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `key`.
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_ai_model_guard`, `zella_audit_privileged_trg`, `zella_email_default_voice`, `zella_email_live_on_at`, `zella_live_switch_direct_off`, `zella_live_switch_guard`, `zella_recording_setting_guard`, `zella_retention_setting_guard`, `zella_sender_setting_guard`, `zella_voice_cartesia_only`.

### `business_usage_preferences`

What a business wants to happen near or over its usage limits.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `notify_thresholds` | integer[] | yes | '{80,100}'::integer[] |
| `overage_mode` | text | yes | 'stop' |
| `spend_limit_cents` | bigint |  |  |
| `fallback` | text | yes | 'take_message' |
| `authorized_by` | uuid |  |  |
| `authorized_at` | timestamp with time zone |  |  |
| `notified` | jsonb | yes | '{}' |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

## Customers and CRM

### `zella_customer_merges`

The merge ledger: which customer was merged into which in a business, and when, so later readers can tell a merged record from a new one (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `dropped_id` | uuid | yes |  |
| `kept_id` | uuid | yes |  |
| `merged_at` | timestamp with time zone | yes |  |

- Primary key: `business_id, dropped_id`.
- `business_id, dropped_id` → `public.customers` (on delete cascade).
- `business_id, kept_id` → `public.customers` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `customers`

A person the business serves (caller, client, patient, guest). Leads are customers not yet converted.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `first_name` | text |  |  |
| `last_name` | text |  |  |
| `email` | text |  |  |
| `phone` | text |  |  |
| `company_name` | text |  |  |
| `status` | text | yes | 'active' |
| `source` | text |  |  |
| `notes` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `do_not_call` | boolean | yes | false |
| `do_not_sms` | boolean | yes | false |
| `do_not_email` | boolean | yes | false |
| `preferred_contact_method` | text |  |  |
| `last_contacted_at` | timestamp with time zone |  |  |
| `do_not_contact` | boolean | yes | false |
| `tags` | text[] | yes | '{}'[] |
| `date_of_birth` | date |  |  |
| `address` | text |  |  |
| `preferred_contact` | text |  |  |
| `lead_stage` | text |  |  |
| `assigned_to` | uuid |  |  |
| `priority` | text |  |  |
| `qualification` | jsonb | yes | '{}' |
| `qualification_result` | text |  |  |
| `contact_deadline_at` | timestamp with time zone |  |  |
| `next_follow_up_at` | timestamp with time zone |  |  |
| `lost_reason` | text |  |  |
| `lost_at` | timestamp with time zone |  |  |
| `reactivate_after` | timestamp with time zone |  |  |
| `converted_at` | timestamp with time zone |  |  |
| `email_suppressed_at` | timestamp with time zone |  |  |
| `email_suppressed_reason` | text |  |  |
| `preferred_channel` | text |  |  |
| `timezone` | text |  |  |

- Primary key: `id`.
- Unique: `(business_id, id)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business members can create customers (insert), business members can update customers (update), business members can view customers (select), zella_mfa_required (all), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `aa_zella_direct_lead_guard`, `aaa_zella_opt_out_lock`, `zella_auto_assign_lead_trg`, `zella_customer_change`, `zella_customer_merge_keys`, `zella_customer_timezone_check`, `zella_customer_timezone_replan`, `zella_dnc_trg`, `zella_merged_flag_carry`, `zella_merged_flag_carry_do_not_call`, `zella_merged_flag_carry_do_not_contact`, `zella_merged_flag_carry_do_not_email`, `zella_merged_flag_carry_do_not_sms`, `zella_payment_stop_guard`, `zella_text_sender_known`, `zella_welcome_new_customer`, `zz_tenant_links`, `zzz_zella_opt_out_flags`.

### `customer_pending_changes`

A new email or phone a caller gave by phone for a customer on file, waiting for the team to approve.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid | yes |  |
| `field` | text | yes |  |
| `new_value` | text | yes |  |
| `source` | text | yes | 'phone_assistant' |
| `provider_call_id` | text |  |  |
| `status` | text | yes | 'pending' |
| `created_at` | timestamp with time zone | yes | now() |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete no action).
- `decided_by` → `auth.users` (on delete set null).
- Row security: on; policies: business members can view pending changes (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zella_payment_stop_guard`.

### `customer_relationships`

Verified links between people (parent, guardian, partner) with what each may do.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `record_id` | uuid |  |  |
| `related_customer_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `permissions` | text[] | yes | '{}'[] |
| `valid_until` | date |  |  |
| `note` | text |  |  |
| `verified_at` | timestamp with time zone |  |  |
| `verified_by` | uuid |  |  |
| `verification_method` | text |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `revoked_at` | timestamp with time zone |  |  |
| `revoked_by` | uuid |  |  |
| `revoke_reason` | text |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete no action).
- `record_id` → `public.crm_records` (on delete cascade).
- `business_id, record_id` → `public.crm_records` (on delete no action).
- `related_customer_id` → `public.customers` (on delete cascade).
- `business_id, related_customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: customer_relationships_read (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zella_payment_stop_guard`.

### `customer_requests`

Things a customer asked for that staff must handle, with owner and due time.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `call_id` | uuid |  |  |
| `kind` | text | yes |  |
| `summary` | text | yes |  |
| `source` | text | yes | 'staff' |
| `status` | text | yes | 'open' |
| `priority` | text | yes | 'normal' |
| `assigned_to` | uuid |  |  |
| `due_at` | timestamp with time zone | yes |  |
| `resolution_note` | text |  |  |
| `resolved_at` | timestamp with time zone |  |  |
| `overdue_notified_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, call_id` → `public.calls` (on delete set null).
- `customer_id` → `public.customers` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: customer_requests_member_read (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zella_payment_stop_guard`, `zz_tenant_links`.

### `customer_consents`

Per-customer consent flags (older table; contact_consents is the history).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `record_id` | uuid |  |  |
| `kind` | text | yes |  |
| `scope` | text |  |  |
| `status` | text | yes |  |
| `given_by_customer_id` | uuid | yes |  |
| `given_at` | timestamp with time zone | yes | now() |
| `expires_at` | date |  |  |
| `evidence` | text |  |  |
| `recorded_by` | uuid |  |  |
| `revoked_at` | timestamp with time zone |  |  |
| `revoked_by` | uuid |  |  |
| `revoke_reason` | text |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete no action).
- `given_by_customer_id` → `public.customers` (on delete cascade).
- `business_id, given_by_customer_id` → `public.customers` (on delete no action).
- `record_id` → `public.crm_records` (on delete cascade).
- `business_id, record_id` → `public.crm_records` (on delete no action).
- Row security: on; policies: customer_consents_read (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`.

### `contact_consents`

Append-only consent history per phone or email, channel and purpose.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `phone_digits` | text |  |  |
| `email_lower` | text |  |  |
| `channel` | text | yes |  |
| `purpose` | text | yes | 'marketing' |
| `status` | text | yes |  |
| `source` | text | yes |  |
| `keyword` | text |  |  |
| `evidence` | jsonb | yes | '{}' |
| `recorded_by` | uuid |  |  |
| `recorded_at` | timestamp with time zone | yes | clock_timestamp() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: members read consents (select), zella_mfa_required (all).
- Triggers: `aaa_zella_opt_out_lock`, `zella_consent_customer_guard`, `zz_tenant_links`, `zzz_zella_opt_out_cancel`, `zzz_zella_text_suggestion`.

### `duplicate_reviews`

Possible duplicate customers waiting for staff to merge or keep apart.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `incoming` | jsonb | yes |  |
| `status` | text | yes | 'open' |
| `resolved_by` | uuid |  |  |
| `resolved_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: duplicate_reviews_select (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zella_form_consent_confirm`, `zella_payment_stop_guard`, `zz_tenant_links`.

### `crm_tasks`

Tasks for staff on customers and records.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `kind` | text | yes | 'follow_up' |
| `title` | text | yes |  |
| `body` | text |  |  |
| `priority` | text | yes | 'normal' |
| `status` | text | yes | 'open' |
| `due_at` | timestamp with time zone |  |  |
| `assigned_to` | uuid |  |  |
| `source` | text | yes | 'automation' |
| `entity_id` | uuid |  |  |
| `escalated_at` | timestamp with time zone |  |  |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `overdue_notified_at` | timestamp with time zone |  |  |
| `call_id` | uuid |  |  |
| `conversation_id` | uuid |  |  |
| `completed_by` | uuid |  |  |
| `notes` | jsonb | yes | '[]' |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, call_id` → `public.calls` (on delete set null).
- `business_id, conversation_id` → `public.conversations` (on delete set null).
- `customer_id` → `public.customers` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: crm_tasks_select (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zella_payment_stop_guard`, `zella_task_links`, `zella_task_title_number`, `zz_tenant_links`.

### `crm_record_types`

A business's industry record types (pet, vehicle, matter, job, ...) and their fields.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `key` | text | yes |  |
| `singular` | text | yes |  |
| `plural` | text | yes |  |
| `icon` | text | yes | 'folder' |
| `title_label` | text | yes | 'Name' |
| `link_person` | boolean | yes | true |
| `statuses` | jsonb | yes |  |
| `closed_statuses` | text[] | yes | '{}'[] |
| `fields` | jsonb | yes | '[]' |
| `columns` | text[] | yes | '{}'[] |
| `notice` | text |  |  |
| `enabled` | boolean | yes | true |
| `position` | integer | yes | 0 |
| `preset_key` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `capability` | text |  |  |
| `capacity` | jsonb |  |  |
| `fields_seen` | text[] | yes | '{}'[] |
| `appointment_link` | boolean | yes | false |
| `workflow` | jsonb | yes | '{}' |

- Primary key: `id`.
- Unique: `(business_id, key)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: crm_record_types_select (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`, `zella_record_type_defaults`, `zella_record_type_link_check`, `zella_record_workflow_defaults`.

### `crm_records`

Industry records (one pet, one vehicle, one matter) linked to customers.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `type_key` | text | yes |  |
| `title` | text | yes |  |
| `status` | text | yes |  |
| `customer_id` | uuid |  |  |
| `assigned_to` | uuid |  |  |
| `due_at` | timestamp with time zone |  |  |
| `data` | jsonb | yes | '{}' |
| `unique_key` | text |  |  |
| `source` | text | yes | 'staff' |
| `created_by` | uuid |  |  |
| `closed_at` | timestamp with time zone |  |  |
| `archived_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, type_key` → `public.crm_record_types` (on delete cascade).
- `customer_id` → `public.customers` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: crm_records_select (select), zella_mfa_required (all), zella_record_type_enabled_read (select).
- Triggers: `zella_erased_customer_link_guard`, `zella_industry_status`, `zella_payment_stop_guard`, `zella_private_record_access`, `zella_record_status_touches`, `zz_tenant_links`.

### `crm_record_events`

History of each industry record.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `record_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `detail` | text |  |  |
| `actor` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `record_id` → `public.crm_records` (on delete cascade).
- `business_id, record_id` → `public.crm_records` (on delete no action).
- Row security: on; policies: crm_record_events_select (select), zella_mfa_required (all).

### `crm_record_files`

Files attached to records, with the upload check verdict.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `record_id` | uuid |  |  |
| `path` | text | yes |  |
| `file_name` | text | yes |  |
| `mime_type` | text | yes |  |
| `size_bytes` | bigint | yes |  |
| `kind` | text | yes |  |
| `caption` | text |  |  |
| `private` | boolean | yes | false |
| `status` | text | yes | 'pending' |
| `uploaded_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `removed_at` | timestamp with time zone |  |  |
| `removed_by` | uuid |  |  |
| `checked_at` | timestamp with time zone |  |  |
| `sha256` | text |  |  |
| `check_result` | text |  |  |
| `purged_at` | timestamp with time zone |  |  |
| `customer_id` | uuid |  |  |

- Primary key: `id`.
- Unique: `(path)`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete cascade).
- `record_id` → `public.crm_records` (on delete cascade).
- `business_id, record_id` → `public.crm_records` (on delete no action).
- Row security: on; policies: crm_record_files_read (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zella_payment_stop_guard`.

### `crm_record_secrets`

Private record fields (access codes, member IDs) kept apart and shown only to allowed roles.

| Column | Type | Required | Default |
|---|---|---|---|
| `record_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `field_key` | text | yes |  |
| `value` | text | yes |  |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `record_id, field_key`.
- `business_id` → `public.businesses` (on delete cascade).
- `record_id` → `public.crm_records` (on delete cascade).
- `record_id, business_id` → `public.crm_records` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `record_workflow_presets`

Default approvals, milestones and checks per record type.

| Column | Type | Required | Default |
|---|---|---|---|
| `preset_key` | text | yes |  |
| `type_key` | text | yes |  |
| `config` | jsonb | yes |  |

- Primary key: `preset_key, type_key`.
- Row security: on; policies: zella_mfa_required (all).

### `record_approvals`

Approvals waiting or decided on a record.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `record_id` | uuid | yes |  |
| `charge_id` | uuid |  |  |
| `kind` | text | yes |  |
| `title` | text | yes |  |
| `amount_minor` | bigint |  |  |
| `currency` | text |  |  |
| `status` | text | yes | 'requested' |
| `expires_on` | date |  |  |
| `requested_by` | uuid |  |  |
| `requested_at` | timestamp with time zone | yes | now() |
| `approver_customer_id` | uuid |  |  |
| `approver_relationship_id` | uuid |  |  |
| `method` | text |  |  |
| `file_id` | uuid |  |  |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `note` | text |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `approver_customer_id` → `public.customers` (on delete set null).
- `business_id, approver_customer_id` → `public.customers` (on delete no action).
- `approver_relationship_id` → `public.customer_relationships` (on delete set null).
- `business_id, approver_relationship_id` → `public.customer_relationships` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `charge_id` → `public.customer_charges` (on delete set null).
- `business_id, charge_id` → `public.customer_charges` (on delete no action).
- `file_id` → `public.crm_record_files` (on delete set null).
- `business_id, file_id` → `public.crm_record_files` (on delete no action).
- `record_id` → `public.crm_records` (on delete cascade).
- `business_id, record_id` → `public.crm_records` (on delete no action).
- Row security: on; policies: record_approvals_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `record_milestones`

Dates coming up on a record (renewals, due services).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `record_id` | uuid | yes |  |
| `kind` | text | yes | 'milestone' |
| `title` | text | yes |  |
| `due_on` | date | yes |  |
| `staff_id` | uuid |  |  |
| `done_at` | timestamp with time zone |  |  |
| `done_by` | uuid |  |  |
| `next_of` | uuid |  |  |
| `note` | text |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `next_of` → `public.record_milestones` (on delete set null).
- `business_id, next_of` → `public.record_milestones` (on delete no action).
- `record_id` → `public.crm_records` (on delete cascade).
- `business_id, record_id` → `public.crm_records` (on delete no action).
- `staff_id` → `public.staff_members` (on delete set null).
- `business_id, staff_id` → `public.staff_members` (on delete no action).
- Row security: on; policies: record_milestones_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `record_inspections`

Checklists done on a record during a visit.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `record_id` | uuid | yes |  |
| `appointment_id` | uuid |  |  |
| `title` | text | yes |  |
| `items` | jsonb | yes | '[]' |
| `outcome` | text | yes | 'in_progress' |
| `staff_id` | uuid |  |  |
| `started_by` | uuid |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `finished_by` | uuid |  |  |
| `finished_at` | timestamp with time zone |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `appointment_id` → `public.appointments` (on delete set null).
- `business_id, appointment_id` → `public.appointments` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `record_id` → `public.crm_records` (on delete cascade).
- `business_id, record_id` → `public.crm_records` (on delete no action).
- `staff_id` → `public.staff_members` (on delete set null).
- `business_id, staff_id` → `public.staff_members` (on delete no action).
- Row security: on; policies: record_inspections_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `record_exceptions`

Problems holding up work on a record until resolved.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `record_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `detail` | text |  |  |
| `expected_by` | date |  |  |
| `inspection_id` | uuid |  |  |
| `opened_by` | uuid |  |  |
| `opened_at` | timestamp with time zone | yes | now() |
| `resolved_by` | uuid |  |  |
| `resolved_at` | timestamp with time zone |  |  |
| `resolution` | text |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `inspection_id` → `public.record_inspections` (on delete set null).
- `business_id, inspection_id` → `public.record_inspections` (on delete no action).
- `record_id` → `public.crm_records` (on delete cascade).
- `business_id, record_id` → `public.crm_records` (on delete no action).
- Row security: on; policies: record_exceptions_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `record_credits`

Units added to or used from a record (packages, class passes).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `record_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `units` | integer | yes |  |
| `appointment_id` | uuid |  |  |
| `note` | text |  |  |
| `actor` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `appointment_id` → `public.appointments` (on delete set null).
- `business_id, appointment_id` → `public.appointments` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `record_id` → `public.crm_records` (on delete cascade).
- `business_id, record_id` → `public.crm_records` (on delete no action).
- Row security: on; policies: record_credits_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `quotes`

Quotes sent to customers and their status.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid | yes |  |
| `title` | text | yes |  |
| `status` | text | yes | 'issued' |
| `issued_at` | timestamp with time zone | yes | now() |
| `expires_at` | timestamp with time zone |  |  |
| `follow_ups_sent` | integer | yes | 0 |
| `max_follow_ups` | integer | yes | 3 |
| `follow_up_every_days` | integer | yes | 3 |
| `next_follow_up_at` | timestamp with time zone |  |  |
| `closed_at` | timestamp with time zone |  |  |
| `created_by` | uuid |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: quotes_select (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zella_payment_stop_guard`, `zz_tenant_links`.

### `customer_charges`

Money owed by a customer (records only; no card data).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `number` | text |  |  |
| `description` | text |  |  |
| `amount_minor` | bigint | yes |  |
| `currency` | text | yes |  |
| `status` | text | yes |  |
| `customer_id` | uuid |  |  |
| `record_id` | uuid |  |  |
| `appointment_id` | uuid |  |  |
| `due_on` | date |  |  |
| `idempotency_key` | text |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `appointment_id` → `public.appointments` (on delete set null).
- `business_id, appointment_id` → `public.appointments` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete no action).
- `record_id` → `public.crm_records` (on delete set null).
- `business_id, record_id` → `public.crm_records` (on delete no action).
- Row security: on; policies: customer_charges_read (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zella_payment_stop_guard`.

### `customer_charge_payments`

Payments recorded against a customer charge.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `charge_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `amount_minor` | bigint | yes |  |
| `method` | text | yes |  |
| `source` | text | yes |  |
| `provider_ref` | text |  |  |
| `note` | text |  |  |
| `idempotency_key` | text |  |  |
| `recorded_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `charge_id` → `public.customer_charges` (on delete cascade).
- `charge_id, business_id` → `public.customer_charges` (on delete no action).
- Row security: on; policies: customer_charge_payments_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `data_rights_requests`

Customer data access, export and erasure requests.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `kind` | text | yes |  |
| `requester_name` | text |  |  |
| `requester_contact` | text |  |  |
| `note` | text |  |  |
| `status` | text | yes | 'open' |
| `due_at` | timestamp with time zone | yes | (now() + '30 days'::interval) |
| `reminded_at` | timestamp with time zone |  |  |
| `created_by` | uuid |  |  |
| `handled_by` | uuid |  |  |
| `handled_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: data_rights_read (select), zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

## Leads

### `lead_rules`

Per-business rules for new leads (sources, qualification, call-back timing).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `name` | text | yes |  |
| `sort_order` | integer | yes | 0 |
| `match` | jsonb | yes | '{}' |
| `assign_to` | uuid |  |  |
| `set_priority` | text |  |  |
| `is_active` | boolean | yes | true |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: lead_rules_all (all), zella_leads_managers_delete (delete), zella_leads_managers_insert (insert), zella_leads_managers_update (update), zella_mfa_required (all), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_lead_rule_check_trg`, `zella_payment_stop_guard`.

### `lead_questions`

Questions the receptionist asks a lead, and when an answer qualifies them.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `key` | text | yes |  |
| `question` | text | yes |  |
| `required` | boolean | yes | false |
| `qualifies_when` | jsonb |  |  |
| `sort_order` | integer | yes | 0 |
| `is_active` | boolean | yes | true |

- Primary key: `id`.
- Unique: `(business_id, key)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: lead_questions_all (all), zella_leads_managers_delete (delete), zella_leads_managers_insert (insert), zella_leads_managers_update (update), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `lead_submissions`

Raw lead submissions from forms and integrations, before they become customers.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `form_id` | uuid |  |  |
| `kind` | text | yes |  |
| `channel` | text | yes | 'website' |
| `status` | text | yes |  |
| `customer_id` | uuid |  |  |
| `callback_id` | uuid |  |  |
| `source` | jsonb | yes | '{}' |
| `summary` | text |  |  |
| `urgent` | boolean | yes | false |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id, callback_id` → `public.callbacks` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete set null).
- `business_id, form_id` → `public.website_forms` (on delete set null).
- Row security: on; policies: lead_submissions_read (select), zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

### `website_forms`

A business's website forms and chat widgets, with their public form key.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `name` | text | yes | 'Website' |
| `public_key` | text | yes | replace((gen_random_uuid()), '-', '') |
| `allowed_origins` | text[] | yes | '{}'[] |
| `enabled` | boolean | yes | true |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(public_key)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: website_forms_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `website_sources`

Websites a business lets Zella Voice read for knowledge.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `root_url` | text | yes |  |
| `host` | text | yes |  |
| `status` | text | yes | 'pending_approval' |
| `approved_by` | uuid |  |  |
| `approved_at` | timestamp with time zone |  |  |
| `auto_approve_new` | boolean | yes | false |
| `frequency_hours` | integer | yes | 168 |
| `max_pages` | integer | yes | 25 |
| `sitemap_urls` | text[] | yes | '{}'[] |
| `next_discovery_at` | timestamp with time zone |  |  |
| `last_discovery_at` | timestamp with time zone |  |  |
| `last_crawl_at` | timestamp with time zone |  |  |
| `last_error` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(business_id, host)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: website_sources_read (select), zella_mfa_required (all).
- Triggers: `zella_kick_dispatch`, `zella_payment_stop_guard`.

### `website_pages`

Pages read from those websites.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `source_id` | uuid | yes |  |
| `url` | text | yes |  |
| `status` | text | yes | 'pending' |
| `title` | text |  |  |
| `content_hash` | text |  |  |
| `text_excerpt` | text |  |  |
| `http_status` | integer |  |  |
| `fail_count` | integer | yes | 0 |
| `last_error` | text |  |  |
| `found_via` | text | yes | 'sitemap' |
| `first_seen_at` | timestamp with time zone | yes | now() |
| `last_seen_at` | timestamp with time zone |  |  |
| `last_fetched_at` | timestamp with time zone |  |  |
| `last_ok_at` | timestamp with time zone |  |  |
| `changed_at` | timestamp with time zone |  |  |
| `next_fetch_at` | timestamp with time zone |  |  |
| `claimed_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Unique: `(source_id, url)`.
- `business_id` → `public.businesses` (on delete cascade).
- `source_id` → `public.website_sources` (on delete cascade).
- `business_id, source_id` → `public.website_sources` (on delete no action).
- Row security: on; policies: website_pages_read (select), zella_mfa_required (all).
- Triggers: `zella_kick_dispatch`, `zella_payment_stop_guard`.

### `google_lead_keys`

Keys for Google Ads lead form webhooks (stored hashed).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `key_hash` | text | yes |  |
| `key_hint` | text | yes |  |
| `enabled` | boolean | yes | true |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `last_lead_at` | timestamp with time zone |  |  |
| `test_received_at` | timestamp with time zone |  |  |

- Primary key: `business_id`.
- Unique: `(key_hash)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `google_lead_events`

Google lead deliveries received, for de-duplication.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `lead_id` | text | yes |  |
| `submission_id` | uuid |  |  |
| `received_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id, lead_id`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, submission_id` → `public.lead_submissions` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).

### `assignment_rules`

How new work is assigned to staff, and when to alert about unassigned work.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `mode` | text | yes | 'round_robin' |
| `roles` | text[] | yes | ARRAY['owner', 'admin', 'manager', 's... |
| `unassigned_alert_minutes` | integer | yes | 10 |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: assignment_rules_member_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

## Calls and the AI receptionist

### `released_phone_numbers`

Each released Zella Voice number and the business it last belonged to: only that business gets it back, any other only through an approved number move (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `e164` | text | yes |  |
| `business_id` | uuid | yes |  |
| `released_at` | timestamp with time zone | yes | now() |

- Primary key: `e164`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `released_phone_ids`

The voice provider phone ID of each released number that had one, under the same rule (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `vapi_phone_number_id` | text | yes |  |
| `business_id` | uuid | yes |  |
| `released_at` | timestamp with time zone | yes | now() |

- Primary key: `vapi_phone_number_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `ai_call_verification_failures`

Failed booking checks per phone call (name and date, or confirmation code), three then a message (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `call_key` | text | yes |  |
| `failures` | integer | yes | 0 |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id, call_key`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `concurrent_call_limit_reasons`

Why a Zella Voice owner set a business's calls-at-the-same-time limit: old and new limit, reason, who, linked audit row (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `audit_log_id` | uuid | yes |  |
| `set_by` | uuid | yes |  |
| `old_limit` | integer |  |  |
| `new_limit` | integer |  |  |
| `reason` | text | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `calls`

Every inbound and outbound call: numbers, status, outcome, summary, transcript (role-restricted).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `conversation_id` | uuid |  |  |
| `direction` | text | yes |  |
| `status` | text | yes | 'initiated' |
| `from_number` | text |  |  |
| `to_number` | text |  |  |
| `started_at` | timestamp with time zone |  |  |
| `answered_at` | timestamp with time zone |  |  |
| `ended_at` | timestamp with time zone |  |  |
| `duration_seconds` | integer |  |  |
| `recording_url` | text |  |  |
| `transcript` | text |  |  |
| `ai_handled` | boolean | yes | false |
| `external_call_id` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `needs_human` | boolean | yes | false |
| `escalation_reason` | text |  |  |
| `escalated_at` | timestamp with time zone |  |  |
| `escalation_resolved_at` | timestamp with time zone |  |  |
| `escalation_resolved_by` | uuid |  |  |
| `summary` | text |  |  |
| `transfer_status` | text |  |  |
| `failure_reason` | text |  |  |
| `failure_context` | jsonb |  |  |
| `assigned_to` | uuid |  |  |
| `outcome` | text |  |  |
| `outcome_note` | text |  |  |
| `outcome_at` | timestamp with time zone |  |  |
| `escalation_acknowledged_at` | timestamp with time zone |  |  |
| `escalation_acknowledged_by` | uuid |  |  |
| `escalation_reminded_at` | timestamp with time zone |  |  |
| `transfer_approved_at` | timestamp with time zone |  |  |
| `location_id` | uuid |  |  |
| `caller_spoke` | boolean |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `conversation_id` → `public.conversations` (on delete set null).
- `business_id, conversation_id` → `public.conversations` (on delete no action).
- `customer_id` → `public.customers` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete no action).
- `business_id, location_id` → `public.locations` (on delete no action).
- Row security: on; policies: business members can create calls (insert), business members can update calls (update), business members can view calls (select), zella_mfa_required (all), zella_module_calls_read (select), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_billing_call_spam_trg`, `zella_call_insight_queue`, `zella_call_integrity`, `zella_calls_callbacks_trg`, `zella_calls_recording_plan`, `zella_calls_usage`, `zella_erased_customer_link_guard`, `zella_location_fill`, `zella_payment_stop_guard`, `zella_spam_call`, `zz_tenant_links`.

### `call_costs`

Each call's cost as Vapi reported it, in millionths of a US dollar, with the voice provider and characters, under the call's own business (sql/zella_call_costs.sql; server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `call_id` | uuid | yes |  |
| `provider_call_id` | text | yes |  |
| `currency` | text | yes | 'USD' |
| `total_micros` | bigint |  |  |
| `transport_micros` | bigint |  |  |
| `stt_micros` | bigint |  |  |
| `llm_micros` | bigint |  |  |
| `tts_micros` | bigint |  |  |
| `vapi_micros` | bigint |  |  |
| `voice_provider` | text |  |  |
| `tts_characters` | integer |  |  |
| `recorded_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(provider_call_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `call_id` → `public.calls` (on delete cascade).
- `business_id, call_id` → `public.calls` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_call_costs_business`.

### `call_messages`

Messages the receptionist took for the business.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `call_id` | uuid |  |  |
| `customer_id` | uuid |  |  |
| `kind` | text | yes | 'message' |
| `caller_name` | text |  |  |
| `caller_phone` | text |  |  |
| `message` | text | yes |  |
| `after_hours` | boolean | yes | false |
| `status` | text | yes | 'new' |
| `handled_by` | uuid |  |  |
| `handled_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `call_id` → `public.calls` (on delete set null).
- `business_id, call_id` → `public.calls` (on delete no action).
- `customer_id` → `public.customers` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: call_messages_read (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zella_payment_stop_guard`, `zz_tenant_links`.

### `call_insights`

AI call intelligence results (topics, sentiment) when switched on.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `call_id` | uuid | yes |  |
| `status` | text | yes | 'pending' |
| `attempts` | integer | yes | 0 |
| `claimed_at` | timestamp with time zone |  |  |
| `intent` | text |  |  |
| `sentiment` | text |  |  |
| `urgency` | text |  |  |
| `summary` | text |  |  |
| `details` | jsonb | yes | '{}' |
| `unresolved` | jsonb | yes | '[]' |
| `model` | text |  |  |
| `error` | text |  |  |
| `review_status` | text | yes | 'new' |
| `reviewed_by` | uuid |  |  |
| `reviewed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `processed_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Unique: `(call_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `call_id` → `public.calls` (on delete cascade).
- `business_id, call_id` → `public.calls` (on delete no action).
- Row security: on; policies: call_insights_read (select), zella_mfa_required (all), zella_module_calls_read (select).
- Triggers: `zella_payment_stop_guard`.

### `callbacks`

Calls the business owes a customer, with status and owner.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `call_id` | uuid |  |  |
| `appointment_id` | uuid |  |  |
| `reason` | text | yes | 'other' |
| `priority` | text | yes | 'normal' |
| `status` | text | yes | 'new' |
| `contact_number` | text |  |  |
| `summary` | text |  |  |
| `preferred_at` | timestamp with time zone |  |  |
| `due_at` | timestamp with time zone |  |  |
| `assigned_to` | uuid |  |  |
| `assigned_team` | text |  |  |
| `auto_call` | boolean | yes | false |
| `attempts` | integer | yes | 0 |
| `max_attempts` | integer | yes | 2 |
| `retry_delay_minutes` | integer | yes | 120 |
| `outcome` | text |  |  |
| `note` | text |  |  |
| `locked_at` | timestamp with time zone |  |  |
| `created_by` | text | yes | 'ai' |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `overdue_notified_at` | timestamp with time zone |  |  |
| `overdue_escalated_at` | timestamp with time zone |  |  |
| `reminder_sent_at` | timestamp with time zone |  |  |
| `contact_unverified` | boolean | yes | false |
| `location_id` | uuid |  |  |

- Primary key: `id`.
- `business_id, appointment_id` → `public.appointments` (on delete set null).
- `business_id, call_id` → `public.calls` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete no action).
- `business_id, location_id` → `public.locations` (on delete no action).
- Row security: on; policies: callbacks_select (select), zella_mfa_required (all).
- Triggers: `zella_auto_assign_callback_trg`, `zella_callback_attempts_cap`, `zella_callback_combine`, `zella_erased_customer_link_guard`, `zella_location_fill`, `zella_payment_stop_guard`, `zella_spam_hold`, `zz_tenant_call_link`, `zz_tenant_links`.

### `callback_attempts`

Each attempt to make a callback.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `callback_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `attempt_no` | integer | yes |  |
| `attempted_at` | timestamp with time zone | yes | now() |
| `outcome` | text | yes |  |
| `provider_ref` | text |  |  |
| `error` | text |  |  |
| `notes` | text |  |  |
| `next_attempt_at` | timestamp with time zone |  |  |
| `initiated_by` | text | yes | 'system' |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `callback_id` → `public.callbacks` (on delete cascade).
- `callback_id, business_id` → `public.callbacks` (on delete no action).
- Row security: on; policies: callback_attempts_select (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `outbound_call_attempts`

Each call asked of the voice provider, written before the request and carrying our own id, so one with no answer is looked up and never dialled twice. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `source` | text | yes |  |
| `source_id` | uuid | yes |  |
| `assistant_id` | text |  |  |
| `phone_number_id` | text |  |  |
| `status` | text | yes | 'placing' |
| `provider_call_id` | text |  |  |
| `checks` | integer | yes | 0 |
| `started_at` | timestamp with time zone | yes | now() |
| `next_check_at` | timestamp with time zone | yes | (now() + '00:10:00'::interval) |
| `finished_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `ai_agents`

Receptionist agents per business.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `name` | text | yes |  |
| `agent_type` | text | yes |  |
| `description` | text |  |  |
| `status` | text | yes | 'active' |
| `channels` | text[] | yes | '{}'[] |
| `is_default` | boolean | yes | false |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `answers_calls` | boolean | yes | true |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business members can view ai agents (select), zella_mfa_required (all).
- Triggers: `zella_audit_privileged_trg`, `zella_business_id_parent_trg`, `zella_fallback_number_guard`, `zella_payment_stop_guard`.

### `ai_agent_configs`

Receptionist settings per business (greeting, rules, escalation, safety lines).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `agent_id` | uuid | yes |  |
| `system_prompt` | text |  |  |
| `personality` | text |  |  |
| `tone` | text |  |  |
| `goals` | jsonb | yes | '[]' |
| `capabilities` | jsonb | yes | '[]' |
| `knowledge_base` | jsonb | yes | '{}' |
| `escalation_rules` | jsonb | yes | '{}' |
| `appointment_rules` | jsonb | yes | '{}' |
| `voice_config` | jsonb | yes | '{}' |
| `business_context` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `business_id` | uuid | yes |  |

- Primary key: `id`.
- Unique: `(agent_id)`.
- `agent_id` → `public.ai_agents` (on delete cascade).
- `agent_id, business_id` → `public.ai_agents` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: ai_agent_configs_select (select), zella_mfa_required (all).
- Triggers: `zella_agent_routing_guard_trg`, `zella_business_id_trg`, `zella_email_call_route`, `zella_fallback_number_guard`, `zella_payment_stop_guard`, `zella_setup_knowledge_trg`.

### `agent_config_versions`

Versions of the assistant configuration that was built and sent to Vapi.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `agent_id` | uuid | yes |  |
| `version` | integer | yes |  |
| `config` | jsonb | yes |  |
| `status` | text | yes | 'draft' |
| `validation_errors` | jsonb | yes | '[]' |
| `sync_status` | text | yes | 'none' |
| `sync_error` | text |  |  |
| `created_by` | uuid |  |  |
| `published_by` | uuid |  |  |
| `published_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(agent_id, version)`.
- `agent_id` → `public.ai_agents` (on delete cascade).
- `business_id, agent_id` → `public.ai_agents` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: agent_config_versions_select (select), zella_mfa_required (all).
- Triggers: `zella_assistant_on_publish_trg`, `zella_payment_stop_guard`.

### `assistant_deliveries`

Which configuration version each call actually received.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | bigint | yes |  |
| `business_id` | uuid |  |  |
| `version_id` | uuid |  |  |
| `provider_call_id` | text |  |  |
| `outcome` | text | yes |  |
| `problems` | jsonb | yes | '[]' |
| `created_at` | timestamp with time zone | yes | now() |
| `config_hash` | text |  |  |
| `delivery_mode` | text |  |  |
| `assistant_row` | uuid |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `version_id` → `public.agent_config_versions` (on delete set null).
- `business_id, version_id` → `public.agent_config_versions` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `ai_tool_calls`

Every receptionist tool call, its arguments, answer and idempotency key.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `provider_call_id` | text |  |  |
| `tool` | text | yes |  |
| `idempotency_key` | text |  |  |
| `arg_keys` | text[] | yes | '{}'[] |
| `status` | text | yes | 'started' |
| `result_status` | text |  |  |
| `verified` | boolean |  |  |
| `error` | text |  |  |
| `result` | jsonb |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `finished_at` | timestamp with time zone |  |  |
| `lookup_ref` | text |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: ai_tool_calls_read (select), zella_mfa_required (all).

### `ai_answer_reports`

Staff reports of a wrong receptionist answer, with the right one.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `call_id` | uuid |  |  |
| `reported_by` | uuid |  |  |
| `what_was_wrong` | text | yes |  |
| `correct_answer` | text |  |  |
| `status` | text | yes | 'open' |
| `knowledge_item_id` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `call_id` → `public.calls` (on delete set null).
- `business_id, call_id` → `public.calls` (on delete no action).
- `knowledge_item_id` → `public.knowledge_items` (on delete set null).
- `business_id, knowledge_item_id` → `public.knowledge_items` (on delete no action).
- Row security: on; policies: ai_answer_reports_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `ai_response_samples`

Calls sampled for quality review and the reviewer's verdict.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `call_id` | uuid | yes |  |
| `verdict` | text |  |  |
| `note` | text |  |  |
| `reviewed_by` | uuid |  |  |
| `reviewed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(call_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `call_id` → `public.calls` (on delete cascade).
- `business_id, call_id` → `public.calls` (on delete no action).
- Row security: on; policies: ai_response_samples_read (select), zella_mfa_required (all).

### `ai_eval_cases`

Test cases the receptionist must pass per industry.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `question` | text | yes |  |
| `expect_contains` | text[] | yes | '{}'[] |
| `expect_none` | boolean | yes | false |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: ai_eval_cases_all (all), zella_mfa_required (all).

### `ai_eval_runs`

Each admin AI testing run of a business's test questions: who, when, passed, failed questions.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `run_by` | uuid |  |  |
| `run_at` | timestamp with time zone | yes | now() |
| `total` | integer | yes |  |
| `passed` | integer | yes |  |
| `failed` | jsonb | yes | '[]' |
| `business_passes` | boolean | yes |  |
| `mode` | text | yes | 'knowledge' |
| `config_hash` | text |  |  |
| `checks` | jsonb | yes | '[]' |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `vapi_request_receipts`

Vapi requests already accepted, so a replay is refused.

| Column | Type | Required | Default |
|---|---|---|---|
| `signature_hash` | text | yes |  |
| `received_at` | timestamp with time zone | yes | now() |

- Primary key: `signature_hash`.
- Row security: on; policies: zella_mfa_required (all).

### `vapi_refusals`

Hourly count of Vapi requests refused by the sign in check, by message type, reason and auth header names (server only; never a value or content).

| Column | Type | Required | Default |
|---|---|---|---|
| `hour` | timestamp with time zone | yes |  |
| `message_type` | text | yes |  |
| `reason` | text | yes |  |
| `header_names` | text | yes |  |
| `count` | integer | yes | 0 |
| `last_at` | timestamp with time zone | yes | now() |

- Primary key: `hour, message_type, reason, header_names`.
- Row security: on; policies: zella_mfa_required (all).

### `on_call_settings`

After-hours and emergency transfer settings per business.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `enabled` | boolean | yes | false |
| `scope` | text | yes | 'after_hours' |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: on_call_settings_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `on_call_shifts`

The on-call rota: who takes transfers, when.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `staff_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `weekday` | smallint |  |  |
| `starts` | time without time zone |  |  |
| `ends` | time without time zone |  |  |
| `starts_at` | timestamp with time zone |  |  |
| `ends_at` | timestamp with time zone |  |  |
| `note` | text |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `staff_id` → `public.staff_members` (on delete cascade).
- `business_id, staff_id` → `public.staff_members` (on delete no action).
- Row security: on; policies: on_call_shifts_read (select), zella_mfa_required (all).
- Triggers: `zella_business_id_parent_trg`, `zella_payment_stop_guard`, `zz_tenant_links`.

### `on_call_reminders_sent`

Reminders sent to on-call staff, so each is sent once.

| Column | Type | Required | Default |
|---|---|---|---|
| `shift_id` | uuid | yes |  |
| `starts_at` | timestamp with time zone | yes |  |
| `sent_at` | timestamp with time zone | yes | now() |
| `business_id` | uuid | yes |  |

- Primary key: `shift_id, starts_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `shift_id, business_id` → `public.on_call_shifts` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_business_id_trg`.

### `store_lookup_guards`

Limits on order lookups by phone, per call and caller.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `provider_call_id` | text | yes |  |
| `reservation_id` | uuid |  |  |
| `caller_number` | text |  |  |
| `lookup_ref` | text |  |  |

- Primary key: `business_id, provider_call_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `business_message_only`

Businesses whose receptionist only takes messages until a second person returns them to full service (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `reason` | text | yes |  |
| `set_by` | uuid | yes |  |
| `set_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_email_message_only`.

### `ai_model_choices`

Allowed values for each platform AI model setting, kept by the owner (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `setting_key` | text | yes |  |
| `value` | text | yes |  |
| `reason` | text | yes |  |
| `added_by` | uuid |  |  |
| `added_at` | timestamp with time zone | yes | now() |

- Primary key: `setting_key, value`.
- Row security: on; policies: zella_mfa_required (all).

### `ai_model_eval_runs`

Evaluation results per AI model setting and value, written only by a future evaluation runner (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `setting_key` | text | yes |  |
| `value` | text | yes |  |
| `passed` | boolean | yes |  |
| `cases` | integer | yes |  |
| `failed` | integer | yes |  |
| `detail` | text |  |  |
| `recorded_at` | timestamp with time zone | yes | now() |
| `seq` | bigint | yes |  |

- Primary key: `id`.
- Row security: on; policies: zella_mfa_required (all).

### `business_ai_models`

A business's own AI model, chosen by a Zella Voice owner from its page once evaluations pass; no row means the platform model (sql/zella_business_ai_model.sql).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `model` | text | yes |  |
| `reason` | text | yes |  |
| `set_by` | uuid |  |  |
| `set_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `ai_model_change_requests`

Requests to change a platform AI model setting: a passing evaluation and the owner's approval first (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `setting_key` | text | yes |  |
| `value` | text | yes |  |
| `previous` | jsonb |  |  |
| `reason` | text | yes |  |
| `requested_by` | uuid | yes |  |
| `status` | text | yes | 'requested' |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `decision_reason` | text |  |  |
| `eval_run_id` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `expires_at` | timestamp with time zone | yes | (now() + '7 days'::interval) |

- Primary key: `id`.
- `eval_run_id` → `public.ai_model_eval_runs` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `ai_change_rollouts`

How a platform AI change reaches businesses, as states only: evaluation, owner, one pilot, 5% for 48 hours, owner again. Changes no setting (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `setting_key` | text | yes |  |
| `value` | text | yes |  |
| `reason` | text | yes |  |
| `status` | text | yes | 'proposed' |
| `proposed_by` | uuid | yes |  |
| `eval_run_id` | uuid |  |  |
| `approved_by` | uuid |  |  |
| `approved_at` | timestamp with time zone |  |  |
| `pilot_business_id` | uuid |  |  |
| `pilot_started_at` | timestamp with time zone |  |  |
| `canary_percent` | smallint | yes | 5 |
| `canary_started_at` | timestamp with time zone |  |  |
| `canary_until` | timestamp with time zone |  |  |
| `hold_reason` | text |  |  |
| `held_at` | timestamp with time zone |  |  |
| `final_approved_by` | uuid |  |  |
| `final_approved_at` | timestamp with time zone |  |  |
| `closed_by` | uuid |  |  |
| `closed_reason` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `setting_key, value` → `public.ai_model_choices` (on delete no action).
- `eval_run_id` → `public.ai_model_eval_runs` (on delete no action).
- `pilot_business_id` → `public.businesses` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).

### `call_samples`

Weekly sampled calls for review (2% a business, at most 5, never a sensitive industry) and each verdict, note masked (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `week_start` | date | yes |  |
| `business_id` | uuid | yes |  |
| `call_id` | uuid | yes |  |
| `status` | text | yes | 'waiting' |
| `verdict` | text |  |  |
| `note` | text |  |  |
| `reviewed_by` | uuid |  |  |
| `reviewed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(call_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `call_id` → `public.calls` (on delete cascade).
- `business_id, call_id` → `public.calls` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `emergency_ack_alerts`

Emergency calls alerted again because nobody acknowledged them in 15 minutes: how many times, when (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `call_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `times` | smallint | yes | 1 |
| `first_alerted_at` | timestamp with time zone | yes | now() |
| `last_alerted_at` | timestamp with time zone | yes | now() |

- Primary key: `call_id`.
- `business_id` → `public.businesses` (on delete cascade).
- `call_id` → `public.calls` (on delete cascade).
- `call_id, business_id` → `public.calls` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_email_emergency_ack`.

### `setup_test_calls`

Test calls asked for during setup: the number called and the mode (dry run while the switch is off). Nothing here places a call (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `own_zella_number` | boolean | yes | false |
| `destination` | text | yes |  |
| `mode` | text | yes |  |
| `reason` | text | yes |  |
| `requested_by` | uuid | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

## Knowledge

### `knowledge_items`

Approved answers the receptionist may use.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `kind` | text | yes | 'faq' |
| `title` | text | yes |  |
| `question` | text |  |  |
| `answer` | text | yes |  |
| `status` | text | yes | 'processing' |
| `version` | integer | yes | 1 |
| `error` | text |  |  |
| `gap_id` | uuid |  |  |
| `created_by` | uuid |  |  |
| `approved_by` | uuid |  |  |
| `approved_at` | timestamp with time zone |  |  |
| `ready_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `source_page_id` | uuid |  |  |
| `source_url` | text |  |  |
| `source_key` | text |  |  |
| `conflicts_with` | uuid |  |  |
| `source_stale` | boolean | yes | false |
| `sync_attempts` | integer | yes | 0 |
| `search` | tsvector |  | to_tsvector('english'::regconfig, (((... |

- Primary key: `id`.
- `business_id, gap_id` → `public.knowledge_gaps` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `source_page_id` → `public.website_pages` (on delete set null).
- `business_id, source_page_id` → `public.website_pages` (on delete no action).
- Row security: on; policies: knowledge_items_member_insert (insert), knowledge_items_member_select (select), knowledge_items_member_update (update), zella_mfa_required (all), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_assistant_on_knowledge_trg`, `zella_knowledge_guard_trg`, `zella_knowledge_source_guard_trg`, `zella_knowledge_version_log_trg`, `zella_knowledge_zcap_trg`, `zella_knowledge_zcheck_trg`, `zella_payment_stop_guard`, `zz_tenant_links`.

### `knowledge_versions`

History of each knowledge item.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `item_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `version` | integer | yes |  |
| `title` | text |  |  |
| `question` | text |  |  |
| `answer` | text |  |  |
| `status` | text |  |  |
| `changed_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `item_id` → `public.knowledge_items` (on delete cascade).
- `item_id, business_id` → `public.knowledge_items` (on delete no action).
- Row security: on; policies: knowledge_versions_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `knowledge_gaps`

Questions the receptionist could not answer, for the owner to fill in.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `call_id` | uuid |  |  |
| `customer_id` | uuid |  |  |
| `question` | text | yes |  |
| `question_key` | text | yes |  |
| `times_asked` | integer | yes | 1 |
| `status` | text | yes | 'open' |
| `knowledge_item_id` | uuid |  |  |
| `notified_at` | timestamp with time zone |  |  |
| `resolved_by` | uuid |  |  |
| `resolved_at` | timestamp with time zone |  |  |
| `first_asked_at` | timestamp with time zone | yes | now() |
| `last_asked_at` | timestamp with time zone | yes | now() |
| `suggested_title` | text |  |  |
| `suggested_answer` | text |  |  |
| `suggested_kind` | text |  |  |
| `suggestion_source` | text |  |  |
| `suggestion_confidence` | text |  |  |
| `suggestion_attempts` | integer | yes | 0 |
| `suggested_at` | timestamp with time zone |  |  |
| `repeat_notified_at` | timestamp with time zone |  |  |
| `report_notified_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- `business_id, call_id` → `public.calls` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, knowledge_item_id` → `public.knowledge_items` (on delete set null).
- Row security: on; policies: knowledge_gaps_member_select (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`, `zz_tenant_links`.

## Scheduling

### `appointments`

Bookings of every kind (appointments, jobs, visits, reservations, classes).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `assigned_to` | uuid |  |  |
| `title` | text | yes |  |
| `description` | text |  |  |
| `appointment_type` | text |  |  |
| `status` | text | yes | 'scheduled' |
| `start_time` | timestamp with time zone | yes |  |
| `end_time` | timestamp with time zone | yes |  |
| `timezone` | text | yes | 'America/New_York' |
| `location` | text |  |  |
| `meeting_url` | text |  |  |
| `external_event_id` | text |  |  |
| `reminder_sent` | boolean | yes | false |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `checked_in_at` | timestamp with time zone |  |  |
| `internal_notes` | text |  |  |
| `party_size` | integer |  |  |
| `staff_id` | uuid |  |  |
| `booking_state` | text | yes | 'confirmed' |
| `hold_expires_at` | timestamp with time zone |  |  |
| `original_start_time` | timestamp with time zone |  |  |
| `rescheduled_at` | timestamp with time zone |  |  |
| `reschedule_count` | integer | yes | 0 |
| `reschedule_requested_by` | text |  |  |
| `cancelled_at` | timestamp with time zone |  |  |
| `cancel_reason` | text |  |  |
| `conflict_note` | text |  |  |
| `arrived_at` | timestamp with time zone |  |  |
| `in_service_at` | timestamp with time zone |  |  |
| `attendance_source` | text |  |  |
| `attendance_by` | uuid |  |  |
| `attendance_note` | text |  |  |
| `record_id` | uuid |  |  |
| `record_suggested_id` | uuid |  |  |
| `table_ids` | uuid[] |  |  |
| `resource_ids` | uuid[] |  |  |
| `crew_staff_ids` | uuid[] |  |  |
| `location_id` | uuid |  |  |

- Primary key: `id`.
- Unique: `(business_id, id)`.
- `assigned_to` → `public.profiles` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete no action).
- `business_id, location_id` → `public.locations` (on delete no action).
- `record_id` → `public.crm_records` (on delete set null).
- `business_id, record_id` → `public.crm_records` (on delete no action).
- `record_suggested_id` → `public.crm_records` (on delete set null).
- `business_id, record_suggested_id` → `public.crm_records` (on delete no action).
- `staff_id` → `public.staff_members` (on delete set null).
- `business_id, staff_id` → `public.staff_members` (on delete no action).
- Row security: on; policies: business members can create appointments (insert), business members can update appointments (update), business members can view appointments (select), zella_mfa_required (all), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_appointment_after_trg`, `zella_appointment_before_trg`, `zella_appointment_book_anyway`, `zella_appointment_conflict_guard`, `zella_appointment_link_guard`, `zella_appointment_message`, `zella_appointment_moved`, `zella_appointment_new`, `zella_appointment_record`, `zella_appointment_record_event`, `zella_appointment_record_match`, `zella_appointment_source_trg`, `zella_appointment_staff`, `zella_appointment_timezone`, `zella_appointment_touches`, `zella_book_anyway_record`, `zella_booking_messages_withdrawn`, `zella_calendar_sync_trg`, `zella_capability_appointment`, `zella_confirmation_code_trg`, `zella_cross_sell_booked`, `zella_cross_sell_completed`, `zella_erased_customer_link_guard`, `zella_location_fill`, `zella_no_show_followup`, `zella_payment_stop_guard`, `zella_reservation_sync`, `zella_resource_guard`, `zella_spam_booking_guard`, `zella_spam_booking_record`, `zella_table_clearing_trg`, `zz_tenant_arrays`, `zz_tenant_links`.

### `appointment_confirmation_codes`

Each booking's 6 character confirmation code, read out by the caller to cancel or move by phone.

| Column | Type | Required | Default |
|---|---|---|---|
| `appointment_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `code` | text | yes |  |
| `code_hash` | text | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `appointment_id`.
- Unique: `(business_id, code_hash)`.
- Unique: `(business_id, code)`.
- `appointment_id` → `public.appointments` (on delete cascade).
- `appointment_id, business_id` → `public.appointments` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business members can view confirmation codes (select), zella_mfa_required (all).

### `appointment_reminders`

Reminders and confirmations due for each appointment.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `appointment_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `kind` | text | yes |  |
| `channel` | text | yes | 'sms' |
| `hours_before` | numeric |  |  |
| `reason` | text |  |  |
| `due_at` | timestamp with time zone | yes |  |
| `status` | text | yes | 'pending' |
| `attempts` | integer | yes | 0 |
| `sent_at` | timestamp with time zone |  |  |
| `error` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `claim_token_hash` | text |  |  |
| `claimed_at` | timestamp with time zone |  |  |
| `claim_expires_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- `appointment_id` → `public.appointments` (on delete cascade).
- `business_id, appointment_id` → `public.appointments` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; policies: appointment_reminders_select (select), zella_mfa_required (all).
- Triggers: `zella_kick_dispatch`, `zella_welcome_superseded`, `zz_tenant_links`.

### `appointment_reschedule_links`

Private reschedule links sent to customers (stored hashed).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `appointment_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `token_hash` | text | yes |  |
| `created_at` | timestamp with time zone | yes | now() |
| `last_used_at` | timestamp with time zone |  |  |
| `uses` | integer | yes | 0 |
| `purpose` | text | yes | 'reschedule' |
| `expires_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Unique: `(token_hash)`.
- `appointment_id` → `public.appointments` (on delete cascade).
- `appointment_id, business_id` → `public.appointments` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `blocked_times`

Times a staff member or the business cannot be booked.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `title` | text | yes | 'Blocked' |
| `reason` | text |  |  |
| `start_time` | timestamp with time zone | yes |  |
| `end_time` | timestamp with time zone | yes |  |
| `all_day` | boolean | yes | false |
| `staff_id` | uuid |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `source` | text |  |  |
| `external_id` | text |  |  |
| `connection_id` | uuid |  |  |
| `resource_id` | uuid |  |  |

- Primary key: `id`.
- `business_id, connection_id` → `public.calendar_connections` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `resource_id` → `public.resources` (on delete cascade).
- `business_id, resource_id` → `public.resources` (on delete no action).
- `staff_id` → `public.staff_members` (on delete cascade).
- `business_id, staff_id` → `public.staff_members` (on delete no action).
- Row security: on; policies: blocked_times_member_delete (delete), blocked_times_member_insert (insert), blocked_times_member_select (select), blocked_times_member_update (update), zella_mfa_required (all), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_block_trg`, `zella_payment_stop_guard`, `zella_resource_block_guard`, `zz_tenant_links`.

### `resources`

Rooms, chairs, bays and equipment bookings need.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `name` | text | yes |  |
| `kind` | text | yes |  |
| `capacity` | integer | yes | 1 |
| `buffer_minutes` | integer | yes | 0 |
| `is_active` | boolean | yes | true |
| `sort_order` | integer | yes | 0 |
| `notes` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `location_id` | uuid |  |  |

- Primary key: `id`.
- Unique: `(business_id, id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, location_id` → `public.locations` (on delete no action).
- Row security: on; policies: resources_read (select), zella_mfa_required (all).
- Triggers: `zella_location_fill`, `zella_payment_stop_guard`.

### `resource_needs`

Which resources each service needs, and how many.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `service` | text | yes |  |
| `kind` | text | yes |  |
| `quantity` | integer | yes | 1 |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: resource_needs_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `recurring_plans`

Repeat work (every two weeks, monthly) per customer.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `record_id` | uuid |  |  |
| `title` | text | yes |  |
| `service` | text |  |  |
| `duration_minutes` | integer | yes | 60 |
| `frequency` | text | yes |  |
| `interval_count` | integer | yes | 1 |
| `weekday` | smallint |  |  |
| `month_day` | smallint |  |  |
| `start_at` | time without time zone | yes |  |
| `staff_id` | uuid |  |  |
| `resource_ids` | uuid[] |  |  |
| `starts_on` | date | yes |  |
| `ends_on` | date |  |  |
| `is_active` | boolean | yes | true |
| `notes` | text |  |  |
| `generated_through` | date |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete no action).
- `record_id` → `public.crm_records` (on delete set null).
- `business_id, record_id` → `public.crm_records` (on delete no action).
- `staff_id` → `public.staff_members` (on delete set null).
- `business_id, staff_id` → `public.staff_members` (on delete no action).
- Row security: on; policies: recurring_plans_read (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zella_payment_stop_guard`, `zz_tenant_arrays`.

### `recurring_visits`

The visits generated from a recurring plan.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `plan_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `occurs_on` | date | yes |  |
| `appointment_id` | uuid |  |  |
| `outcome` | text | yes |  |
| `reason` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `appointment_id` → `public.appointments` (on delete set null).
- `business_id, appointment_id` → `public.appointments` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `plan_id` → `public.recurring_plans` (on delete cascade).
- `plan_id, business_id` → `public.recurring_plans` (on delete no action).
- Row security: on; policies: recurring_visits_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `job_dispatch`

Field job progress: en route, on site, finished, checklist.

| Column | Type | Required | Default |
|---|---|---|---|
| `appointment_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'assigned' |
| `en_route_at` | timestamp with time zone |  |  |
| `on_site_at` | timestamp with time zone |  |  |
| `finished_at` | timestamp with time zone |  |  |
| `checklist` | jsonb | yes | '[]' |
| `return_of` | uuid |  |  |
| `note` | text |  |  |
| `updated_at` | timestamp with time zone | yes | now() |
| `updated_by` | uuid |  |  |

- Primary key: `appointment_id`.
- `appointment_id` → `public.appointments` (on delete cascade).
- `appointment_id, business_id` → `public.appointments` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `return_of` → `public.appointments` (on delete set null).
- `business_id, return_of` → `public.appointments` (on delete no action).
- Row security: on; policies: job_dispatch_read (select), zella_mfa_required (all).

### `waitlist_entries`

People waiting for a time to free up.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid | yes |  |
| `title` | text |  |  |
| `duration_minutes` | integer | yes | 30 |
| `earliest_at` | timestamp with time zone |  |  |
| `latest_at` | timestamp with time zone |  |  |
| `staff_id` | uuid |  |  |
| `notes` | text |  |  |
| `status` | text | yes | 'waiting' |
| `offered_start` | timestamp with time zone |  |  |
| `offered_end` | timestamp with time zone |  |  |
| `offered_staff_id` | uuid |  |  |
| `offer_expires_at` | timestamp with time zone |  |  |
| `appointment_id` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `party_size` | integer |  |  |
| `preferences` | text |  |  |
| `contact_ok` | boolean |  |  |

- Primary key: `id`.
- `business_id, appointment_id` → `public.appointments` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete no action).
- `business_id, offered_staff_id` → `public.staff_members` (on delete set null).
- `business_id, staff_id` → `public.staff_members` (on delete set null).
- Row security: on; policies: waitlist_select (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zella_payment_stop_guard`, `zz_tenant_links`.

### `waitlist_offer_links`

Private links offering a freed time to someone on the waitlist.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `entry_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `token_hash` | text | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(token_hash)`.
- `business_id` → `public.businesses` (on delete cascade).
- `entry_id` → `public.waitlist_entries` (on delete cascade).
- `entry_id, business_id` → `public.waitlist_entries` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `calendar_connections`

Connected Google or Outlook calendars (tokens in Vault, not here).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `provider` | text | yes | 'google' |
| `status` | text | yes | 'active' |
| `calendar_id` | text | yes | 'primary' |
| `account_email` | text |  |  |
| `vault_secret_name` | text |  |  |
| `connected_at` | timestamp with time zone | yes | now() |
| `last_pushed_at` | timestamp with time zone |  |  |
| `last_pulled_at` | timestamp with time zone |  |  |
| `busy_refresh_due_at` | timestamp with time zone |  |  |
| `last_error` | text |  |  |

- Primary key: `id`.
- Unique: `(business_id, provider)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: calendar_connections_member_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `business_email_senders`

The business's own email address for emails to its customers: a verified domain (Resend) or a connected Gmail or Outlook mailbox (tokens in Vault, not here).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `route` | text |  |  |
| `address` | text |  |  |
| `domain` | text |  |  |
| `domain_status` | text | yes | 'none' |
| `resend_domain_id` | text |  |  |
| `dns_records` | jsonb | yes | '[]' |
| `domain_checked_at` | timestamp with time zone |  |  |
| `domain_verified_at` | timestamp with time zone |  |  |
| `mailbox_provider` | text |  |  |
| `mailbox_status` | text | yes | 'none' |
| `mailbox_account` | text |  |  |
| `mailbox_cap_key` | text |  |  |
| `mailbox_secret_name` | text |  |  |
| `mailbox_connected_at` | timestamp with time zone |  |  |
| `cap_reached_on` | date |  |  |
| `cap_notified_on` | date |  |  |
| `problem_notified_on` | date |  |  |
| `updated_at` | timestamp with time zone | yes | now() |
| `updated_by` | uuid |  |  |
| `domain_pending_since` | timestamp with time zone |  |  |
| `domain_reminded_day2_at` | timestamp with time zone |  |  |
| `domain_reminded_day5_at` | timestamp with time zone |  |  |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business_email_senders_member_read (select), zella_mfa_required (all).
- Triggers: `zella_business_email_pending_since`, `zella_payment_stop_guard`.

### `business_email_mailbox_links`

One time "Connect your mailbox" links a Zella Voice admin emails to a business owner (a hash of the token only, 7 days, used once).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `owner_id` | uuid | yes |  |
| `token_hash` | text | yes |  |
| `status` | text | yes | 'open' |
| `created_by` | uuid | yes |  |
| `created_at` | timestamp with time zone | yes | now() |
| `expires_at` | timestamp with time zone | yes |  |
| `used_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Unique: `(token_hash)`.
- `business_id` → `public.businesses` (on delete cascade).
- `owner_id` → `auth.users` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `business_email_domain_removals`

Resend domains of expired or admin removed unverified business email domains, waiting to be removed at Resend.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `domain` | text | yes |  |
| `resend_domain_id` | text | yes |  |
| `reason` | text | yes |  |
| `status` | text | yes | 'pending' |
| `attempts` | integer | yes | 0 |
| `next_attempt_at` | timestamp with time zone | yes | now() |
| `claim_token` | uuid |  |  |
| `claimed_at` | timestamp with time zone |  |  |
| `last_error` | text |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `done_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `calendar_sync_queue`

Calendar sync work waiting for the calendar worker.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `appointment_id` | uuid | yes |  |
| `action` | text | yes |  |
| `status` | text | yes | 'pending' |
| `attempts` | integer | yes | 0 |
| `due_at` | timestamp with time zone | yes | now() |
| `claimed_at` | timestamp with time zone |  |  |
| `event_id` | text |  |  |
| `error` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- `appointment_id` → `public.appointments` (on delete cascade).
- `business_id, appointment_id` → `public.appointments` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `restaurant_tables`

A restaurant's tables and seats.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `name` | text | yes |  |
| `section` | text | yes | 'Main dining room' |
| `min_party` | integer | yes | 1 |
| `max_party` | integer | yes |  |
| `attributes` | text[] | yes | '{}'[] |
| `active` | boolean | yes | true |
| `position` | integer | yes | 0 |
| `notes` | text |  |  |
| `updated_at` | timestamp with time zone | yes | now() |
| `pos_x` | numeric(5,2) |  |  |
| `pos_y` | numeric(5,2) |  |  |
| `shape` | text | yes | 'square' |

- Primary key: `id`.
- Unique: `(business_id, name)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: restaurant_tables_member_select (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `table_combinations`

Tables that can be joined for larger parties.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `table_ids` | uuid[] | yes |  |
| `min_party` | integer | yes | 1 |
| `max_party` | integer | yes |  |
| `active` | boolean | yes | true |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: table_combinations_member_select (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`, `zz_tenant_arrays`.

### `table_states`

Each table's live state (free, seated, needs cleaning).

| Column | Type | Required | Default |
|---|---|---|---|
| `table_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `state` | text | yes |  |
| `appointment_id` | uuid |  |  |
| `since` | timestamp with time zone | yes | now() |
| `by_user` | uuid |  |  |

- Primary key: `table_id`.
- `business_id, appointment_id` → `public.appointments` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `table_id` → `public.restaurant_tables` (on delete cascade).
- `table_id, business_id` → `public.restaurant_tables` (on delete no action).
- Row security: on; policies: table_states_member_select (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`, `zz_tenant_links`.

### `table_blocks`

Times a table cannot be booked.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `table_id` | uuid | yes |  |
| `starts_at` | timestamp with time zone | yes |  |
| `ends_at` | timestamp with time zone | yes |  |
| `reason` | text |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `table_id` → `public.restaurant_tables` (on delete cascade).
- `business_id, table_id` → `public.restaurant_tables` (on delete no action).
- Row security: on; policies: table_blocks_member_select (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `table_events`

History of table changes.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | bigint | yes |  |
| `business_id` | uuid | yes |  |
| `table_id` | uuid |  |  |
| `appointment_id` | uuid |  |  |
| `action` | text | yes |  |
| `by_user` | uuid |  |  |
| `detail` | jsonb | yes | '{}' |
| `at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id, appointment_id` → `public.appointments` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, table_id` → `public.restaurant_tables` (on delete set null).
- Row security: on; policies: table_events_member_select (select), zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

## Messages and conversations

### `texting_registrations`

A business's texting registration (10DLC), a record only; no row means not started.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'not_started' |
| `provider_reference` | text |  |  |
| `submitted_at` | timestamp with time zone |  |  |
| `approved_at` | timestamp with time zone |  |  |
| `rejected_at` | timestamp with time zone |  |  |
| `rejection_reason` | text |  |  |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |
| `created_at` | timestamp with time zone | yes | now() |
| `fix_requested_at` | timestamp with time zone |  |  |
| `fix_requested_by` | uuid |  |  |
| `fix_note` | text |  |  |
| `fix_requested_for` | timestamp with time zone |  |  |
| `rejection_seq` | bigint | yes | 0 |
| `fix_requested_seq` | bigint |  |  |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: texting_registrations_member_read (select), zella_mfa_required (all).
- Triggers: `zella_email_texting_registration`, `zella_payment_stop_guard`, `zella_texting_rejection_seq`.

### `business_ai_texting`

A business's two way AI texting settings (D-313, D-314): its switch, bookings by text, the most AI replies an hour per conversation; server written.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `enabled` | boolean | yes | false |
| `bookings_by_text` | boolean | yes | true |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business_ai_texting_read (select), zella_mfa_required (all).

### `ai_text_replies`

The two way AI texting work queue (D-314): one item per inbound customer text, its own queue apart from bulk texting, with what the AI did; server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `conversation_id` | uuid | yes |  |
| `inbound_sms_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `status` | text | yes | 'pending' |
| `reason` | text |  |  |
| `handover_note` | text |  |  |
| `attempts` | integer | yes | 0 |
| `max_attempts` | integer | yes | 3 |
| `due_at` | timestamp with time zone | yes | now() |
| `claim_token` | uuid |  |  |
| `claimed_at` | timestamp with time zone |  |  |
| `claim_expires_at` | timestamp with time zone |  |  |
| `tool_log` | jsonb | yes | '[]' |
| `reply_sms_id` | uuid |  |  |
| `finished_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(business_id, id)`.
- Unique: `(inbound_sms_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, conversation_id` → `public.conversations` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete no action).
- `business_id, inbound_sms_id` → `public.sms_messages` (on delete cascade).
- `business_id, reply_sms_id` → `public.sms_messages` (on delete no action).
- Row security: on; policies: ai_text_replies_read (select), zella_mfa_required (all).
- Triggers: `zella_kick_ai_text_replies`, `zella_text_suggestion`.

### `texting_registration_details`

Create Business step 3's texting registration details (business type, tax ID with who confirmed it as the business's EIN, uses, opt-in and sample text) and the second Zella Voice owner's decision to submit them (sql/zella_texting_details.sql; server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `business_type` | text |  |  |
| `tax_id` | text |  |  |
| `use_cases` | text[] | yes | '{}'[] |
| `opt_in` | text |  |  |
| `sample_text` | text |  |  |
| `request_status` | text | yes | 'draft' |
| `requested_by` | uuid |  |  |
| `requested_at` | timestamp with time zone |  |  |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `decline_reason` | text |  |  |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |
| `ein_confirmed_at` | timestamp with time zone |  |  |
| `ein_confirmed_by` | uuid |  |  |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `irs_ein_prefixes`

The EIN prefixes the IRS issues, the one list a new tax ID's first two digits are checked against (sql/zella_texting_details.sql; server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `prefix` | character(2) | yes |  |

- Primary key: `prefix`.
- Row security: on; policies: zella_mfa_required (all).

### `business_messaging_profiles`

Each business's own Telnyx messaging profile and the numbers put on it, made from the admin dashboard (sql/zella_messaging_profiles.sql; server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `provider` | text | yes | 'telnyx' |
| `profile_id` | text |  |  |
| `status` | text | yes | 'creating' |
| `error` | text |  |  |
| `attached_numbers` | text[] | yes | '{}'[] |
| `claim_token` | uuid |  |  |
| `claimed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `sms_range_counters`

Live texts per number range per minute (sql/zella_texting_range_guard.sql): up to sms_range_burst_limit texts (default 20) to a range within sms_range_burst_minutes (default 10) go, and the next one holds the range; server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `range_prefix` | text | yes |  |
| `bucket` | timestamp with time zone | yes |  |
| `texts` | integer | yes | 0 |

- Primary key: `range_prefix, bucket`.
- Row security: on; policies: zella_mfa_required (all).

### `sms_range_holds`

A number range held by the texting range guard, with its alert; lifted by an admin with comms.manage and a reason, the history kept; server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `range_prefix` | text | yes |  |
| `status` | text | yes | 'held' |
| `texts_in_window` | integer | yes | 0 |
| `window_minutes` | integer | yes | 10 |
| `tripped_at` | timestamp with time zone | yes | now() |
| `lifted_at` | timestamp with time zone |  |  |
| `lifted_by` | uuid |  |  |
| `lift_reason` | text |  |  |

- Primary key: `id`.
- Row security: on; policies: zella_mfa_required (all).

### `business_texting_pauses`

A business's texting paused for a carrier spam flag (AA33); lifted only by the owner or the partner.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'paused' |
| `cause` | text | yes | 'carrier_spam_flag' |
| `note` | text | yes |  |
| `paused_by` | uuid |  |  |
| `paused_at` | timestamp with time zone | yes | now() |
| `lifted_by` | uuid |  |  |
| `lifted_at` | timestamp with time zone |  |  |
| `lift_reason` | text |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business_texting_pauses_member_read (select), zella_mfa_required (all).
- Triggers: `zella_email_texting_pause`.

### `business_document_links`

Signed links to one document of one business, 7 days; only the SHA-256 of the code is kept.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `document_id` | uuid | yes |  |
| `token_hash` | text | yes |  |
| `expires_at` | timestamp with time zone | yes |  |
| `created_by` | uuid |  |  |
| `opened_count` | integer | yes | 0 |
| `last_opened_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(token_hash)`.
- `business_id, document_id` → `public.business_documents` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `business_documents`

Receipts and confirmations behind signed links; the facts are fixed when made, amounts in cents.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `ref` | text | yes |  |
| `source` | text | yes |  |
| `facts` | jsonb | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(business_id, kind, source)`.
- Unique: `(id, business_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business_documents_read (select), zella_mfa_required (all).

### `business_purge_notices`

Data deletion notices (M18): the address is kept only until the notice is finished, with no key to the business.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `run_id` | uuid | yes |  |
| `to_email` | text |  |  |
| `data` | jsonb | yes | '{}' |
| `status` | text | yes | 'pending' |
| `attempts` | integer | yes | 0 |
| `next_attempt_at` | timestamp with time zone | yes | now() |
| `claim_token` | uuid |  |  |
| `claimed_at` | timestamp with time zone |  |  |
| `provider_message_id` | text |  |  |
| `last_error` | text |  |  |
| `created_at` | timestamp with time zone | yes | clock_timestamp() |
| `finished_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Row security: on; policies: zella_mfa_required (all).

### `customer_notes`

The team's notes on a person (REQ-CRM-07); written and removed only by zella_client_note and zella_client_note_remove.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid | yes |  |
| `body` | text | yes |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete cascade).
- Row security: on; policies: customer_notes_read (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zella_payment_stop_guard`.

### `conversations`

A thread with a customer on one channel.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `channel` | text | yes |  |
| `status` | text | yes | 'open' |
| `subject` | text |  |  |
| `assigned_to` | uuid |  |  |
| `ai_handled` | boolean | yes | false |
| `last_message_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `priority` | text | yes | 'normal' |
| `last_read_at` | timestamp with time zone |  |  |
| `last_inbound_at` | timestamp with time zone |  |  |
| `handover_at` | timestamp with time zone |  |  |
| `last_team_at` | timestamp with time zone |  |  |
| `spam` | text |  |  |
| `waiting` | boolean | yes | COALESCE(((NOT ai_handled) AND (spam ... |

- Primary key: `id`.
- `assigned_to` → `public.profiles` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: business members can create conversations (insert), business members can update conversations (update), business members can view conversations (select), zella_mfa_required (all), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_business_id_parent_trg`, `zella_erased_customer_link_guard`, `zella_payment_stop_guard`, `zella_text_suggestion`, `zz_tenant_links`.

### `conversation_messages`

Messages in a conversation.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `conversation_id` | uuid | yes |  |
| `sender_type` | text | yes |  |
| `message_type` | text | yes | 'text' |
| `content` | text |  |  |
| `external_message_id` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |
| `business_id` | uuid | yes |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `conversation_id` → `public.conversations` (on delete cascade).
- `conversation_id, business_id` → `public.conversations` (on delete no action).
- Row security: on; policies: business members can create conversation messages (insert), business members can view conversation messages (select), zella_mfa_required (all).
- Triggers: `zella_business_id_trg`, `zella_conversation_touch`, `zella_erased_customer_guard`, `zella_payment_stop_guard`, `zella_text_suggestion`.

### `conversation_notes`

Staff notes on a conversation.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `conversation_id` | uuid | yes |  |
| `author_id` | uuid |  |  |
| `author_name` | text |  |  |
| `body` | text | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `conversation_id` → `public.conversations` (on delete cascade).
- `business_id, conversation_id` → `public.conversations` (on delete no action).
- Row security: on; policies: members read conversation notes (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `message_templates`

Text and email templates (platform defaults and business copies).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `industry_id` | uuid |  |  |
| `key` | text | yes |  |
| `channel` | text | yes |  |
| `purpose` | text | yes | 'transactional' |
| `locale` | text | yes | 'en-US' |
| `subject` | text |  |  |
| `body` | text | yes |  |
| `version` | integer | yes | 1 |
| `status` | text | yes | 'active' |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `industry_id` → `public.industries` (on delete cascade).
- Row security: on; policies: members read templates (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `message_drafts`

Suggested messages waiting for staff approval: follow ups an automation drafted, and replies in a conversation (D-369).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid | yes |  |
| `body` | text | yes |  |
| `reason` | text |  |  |
| `entity_id` | uuid |  |  |
| `status` | text | yes | 'pending' |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `review_request` | boolean |  |  |
| `conversation_id` | uuid |  |  |
| `inbound_sms_id` | uuid |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, conversation_id` → `public.conversations` (on delete cascade).
- `customer_id` → `public.customers` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete no action).
- `business_id, inbound_sms_id` → `public.sms_messages` (on delete set null).
- Row security: on; policies: message_drafts_read (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zella_payment_stop_guard`, `zz_tenant_links`.

### `text_suggestion_jobs`

Suggested replies to customers' texts (D-369): one work item per text the receptionist does not answer itself; it only writes a suggestion a person may send; server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `conversation_id` | uuid | yes |  |
| `inbound_sms_id` | uuid | yes |  |
| `customer_id` | uuid | yes |  |
| `status` | text | yes | 'pending' |
| `reason` | text |  |  |
| `attempts` | integer | yes | 0 |
| `max_attempts` | integer | yes | 2 |
| `due_at` | timestamp with time zone | yes | now() |
| `claim_token` | uuid |  |  |
| `claimed_at` | timestamp with time zone |  |  |
| `claim_expires_at` | timestamp with time zone |  |  |
| `finished_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(inbound_sms_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, conversation_id` → `public.conversations` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete cascade).
- `business_id, inbound_sms_id` → `public.sms_messages` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_kick_text_suggestions`.

### `inbound_sms_routes`

One row per inbound text event the Event Router routed: business and result, so each event is handled once (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `event_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `result` | jsonb |  |  |
| `routed_at` | timestamp with time zone | yes | now() |

- Primary key: `event_id`.
- `business_id` → `public.businesses` (on delete cascade).
- `event_id` → `public.automation_events` (on delete cascade).
- `event_id, business_id` → `public.automation_events` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `sms_messages`

Every text prepared, sent, skipped or received, with status.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `conversation_id` | uuid |  |  |
| `direction` | text | yes |  |
| `status` | text | yes | 'queued' |
| `from_number` | text |  |  |
| `to_number` | text |  |  |
| `message_body` | text |  |  |
| `external_message_id` | text |  |  |
| `sent_at` | timestamp with time zone |  |  |
| `delivered_at` | timestamp with time zone |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(business_id, id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `conversation_id` → `public.conversations` (on delete set null).
- `business_id, conversation_id` → `public.conversations` (on delete no action).
- `customer_id` → `public.customers` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: business members can create sms (insert), business members can view sms (select), zella_mfa_required (all).
- Triggers: `zella_ai_text_enqueue`, `zella_billing_sms_trg`, `zella_dispatch_destination`, `zella_erased_customer_link_guard`, `zella_kick_typed_messages`, `zella_payment_stop_guard`, `zella_plan_code_sms`, `zella_sms_stop_line_release`, `zella_spam_sms`, `zella_text_suggestion`, `zella_texting_pause_guard`, `zz_tenant_links`.

### `zella_sms_stop_line_days`

One row per business, hashed customer number and local day: whether a typed inbox reply that day already carried the exact stop line (confirmed once it was sent), so the line is added at most once a day (D-245, D-249; server only, no phone number kept).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `number_hash` | text | yes |  |
| `local_day` | date | yes |  |
| `created_at` | timestamp with time zone | yes | now() |
| `message_id` | uuid |  |  |
| `confirmed_at` | timestamp with time zone |  |  |

- Primary key: `business_id, number_hash, local_day`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, message_id` → `public.sms_messages` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `email_messages`

Every email prepared, sent or skipped, with status.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `conversation_id` | uuid |  |  |
| `direction` | text | yes |  |
| `status` | text | yes | 'queued' |
| `from_email` | text |  |  |
| `to_email` | text |  |  |
| `cc` | text |  |  |
| `bcc` | text |  |  |
| `subject` | text |  |  |
| `body_text` | text |  |  |
| `body_html` | text |  |  |
| `external_message_id` | text |  |  |
| `sent_at` | timestamp with time zone |  |  |
| `delivered_at` | timestamp with time zone |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `conversation_id` → `public.conversations` (on delete set null).
- `business_id, conversation_id` → `public.conversations` (on delete no action).
- `customer_id` → `public.customers` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: business members can create email (insert), business members can view email (select), zella_mfa_required (all).
- Triggers: `zella_billing_email_trg`, `zella_dispatch_destination`, `zella_erased_customer_link_guard`, `zella_kick_typed_messages`, `zella_payment_stop_guard`, `zella_spam_email`, `zz_tenant_links`.

### `platform_emails`

The platform outbox: every email Zella Voice sends to a business, once per key, test mode while email sending is off.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `code` | text | yes |  |
| `dedupe_key` | text | yes |  |
| `to_email` | text | yes |  |
| `cc` | text[] | yes | '{}'[] |
| `subject` | text | yes |  |
| `html` | text | yes |  |
| `text_body` | text | yes |  |
| `mandatory` | boolean | yes |  |
| `status` | text | yes | 'queued' |
| `attempts` | integer | yes | 0 |
| `next_attempt_at` | timestamp with time zone | yes | now() |
| `claimed_at` | timestamp with time zone |  |  |
| `sent_at` | timestamp with time zone |  |  |
| `provider_message_id` | text |  |  |
| `last_error` | text |  |  |
| `claim_token` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(business_id, dedupe_key)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: platform_emails_no_plan_codes (select), platform_emails_read (select), zella_mfa_required (all).
- Triggers: `zella_kick_platform_emails`, `zella_plan_code_email`.

### `email_events`

Delivery, bounce and complaint events from the email provider.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `provider_event_id` | text | yes |  |
| `type` | text | yes |  |
| `email_message_id` | uuid |  |  |
| `business_id` | uuid |  |  |
| `to_email` | text |  |  |
| `detail` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(provider_event_id)`.
- `email_message_id, business_id` → `public.email_messages` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).

### `email_unsubscribe_tokens`

Private unsubscribe links (stored hashed).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `customer_id` | uuid | yes |  |
| `created_at` | timestamp with time zone | yes | now() |
| `id` | uuid | yes | gen_random_uuid() |
| `token_hash` | text | yes |  |
| `expires_at` | timestamp with time zone | yes |  |

- Primary key: `id`.
- Unique: `(token_hash)`.
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

### `followup_tasks`

Follow-ups due (no-show, thank-you, quote, reactivation, callback fallback).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid |  |  |
| `appointment_id` | uuid |  |  |
| `call_id` | uuid |  |  |
| `kind` | text | yes |  |
| `channel` | text | yes | 'call' |
| `due_at` | timestamp with time zone | yes |  |
| `status` | text | yes | 'pending' |
| `attempts` | integer | yes | 0 |
| `max_attempts` | integer | yes | 2 |
| `outcome` | text |  |  |
| `outcome_notes` | text |  |  |
| `provider_call_id` | text |  |  |
| `claimed_at` | timestamp with time zone |  |  |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `entity_ref` | uuid |  |  |
| `vars` | jsonb | yes | '{}' |
| `claim_token_hash` | text |  |  |
| `claim_expires_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- `appointment_id` → `public.appointments` (on delete cascade).
- `business_id, appointment_id` → `public.appointments` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, call_id` → `public.calls` (on delete set null).
- `customer_id` → `public.customers` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: followup_tasks_member_select (select), zella_mfa_required (all).
- Triggers: `zella_ai_text_keyword`, `zella_checkin_retry`, `zella_erased_customer_link_guard`, `zella_followup_envelope_guard`, `zella_kick_dispatch`, `zella_message_policy`, `zella_payment_stop_guard`, `zella_spam_hold`, `zella_spam_reply_guard`, `zz_tenant_links`.

### `automation_channel_reviews`

Automations whose channel needs an owner decision before they can run.

| Column | Type | Required | Default |
|---|---|---|---|
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `trigger_type` | text | yes |  |
| `requested_channel` | text | yes |  |
| `status` | text | yes | 'needs_review' |
| `choice` | text |  |  |
| `consent_confirmed` | boolean |  |  |
| `resolved_by` | uuid |  |  |
| `resolved_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `automation_id`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: automation_channel_reviews_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `meta_connections`

Connected Facebook, Instagram and WhatsApp accounts (tokens in Vault).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `page_id` | text | yes |  |
| `page_name` | text |  |  |
| `instagram_id` | text |  |  |
| `whatsapp_phone_id` | text |  |  |
| `waba_id` | text |  |  |
| `status` | text | yes | 'connected' |
| `token_secret` | text |  |  |
| `granted_permissions` | text[] | yes | '{}'[] |
| `call_consent_confirmed` | boolean | yes | false |
| `auto_acknowledge` | boolean | yes | true |
| `comment_keywords` | text[] | yes | '{}'[] |
| `last_checked_at` | timestamp with time zone |  |  |
| `next_check_at` | timestamp with time zone | yes | now() |
| `last_error` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `qualify_flow` | boolean | yes | false |

- Primary key: `id`.
- Unique: `(page_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: meta_connections_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `meta_contacts`

People met on Meta channels, linked to customers.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `channel` | text | yes |  |
| `external_id` | text | yes |  |
| `display_name` | text |  |  |
| `customer_id` | uuid |  |  |
| `conversation_id` | uuid |  |  |
| `last_ack_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(business_id, channel, external_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `conversation_id` → `public.conversations` (on delete set null).
- `business_id, conversation_id` → `public.conversations` (on delete no action).
- `customer_id` → `public.customers` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zz_tenant_links`.

### `meta_events`

Webhook events received from Meta.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `event_key` | text | yes |  |
| `kind` | text | yes |  |
| `page_id` | text |  |  |
| `business_id` | uuid |  |  |
| `status` | text | yes | 'pending' |
| `payload` | jsonb | yes | '{}' |
| `attempts` | integer | yes | 0 |
| `next_try_at` | timestamp with time zone | yes | now() |
| `last_error` | text |  |  |
| `claimed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(event_key)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_kick_dispatch`.

### `meta_outbox`

Meta messages waiting to be sent.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `page_id` | text | yes |  |
| `channel` | text | yes |  |
| `kind` | text | yes | 'message' |
| `recipient` | text | yes |  |
| `text_body` | text | yes |  |
| `template_name` | text |  |  |
| `conversation_id` | uuid |  |  |
| `status` | text | yes | 'queued' |
| `attempts` | integer | yes | 0 |
| `next_try_at` | timestamp with time zone | yes | now() |
| `claimed_at` | timestamp with time zone |  |  |
| `external_id` | text |  |  |
| `last_error` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `template_language` | text |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `conversation_id` → `public.conversations` (on delete set null).
- `business_id, conversation_id` → `public.conversations` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_erased_customer_guard`, `zella_kick_dispatch`.

### `meta_templates`

Approved WhatsApp templates.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `name` | text | yes |  |
| `language` | text | yes | 'en_US' |
| `category` | text |  |  |
| `body` | text |  |  |
| `status` | text | yes | 'unknown' |
| `synced_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(business_id, name, language)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: meta_templates_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `social_flows`

Where a social-media conversation is in its question flow.

| Column | Type | Required | Default |
|---|---|---|---|
| `conversation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `step` | text | yes | 'ask_contact' |
| `answers` | jsonb | yes | '{}' |
| `offered` | jsonb | yes | '[]' |
| `tries` | integer | yes | 0 |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `conversation_id`.
- `business_id` → `public.businesses` (on delete cascade).
- `conversation_id` → `public.conversations` (on delete cascade).
- `conversation_id, business_id` → `public.conversations` (on delete no action).
- Row security: on; policies: social_flows_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `live_notices`

Short notices the receptionist reads out (closed today, running late).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `message` | text | yes |  |
| `ends_at` | timestamp with time zone | yes |  |
| `created_by` | uuid |  |  |
| `cleared_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: live_notices_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

## Spam and abuse

### `spam_settings`

Per-business spam protection settings.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `enabled` | boolean | yes | true |
| `call_screening` | text | yes | 'flag' |
| `ai_spam_handling` | text | yes | 'end_politely' |
| `repeat_call_limit` | integer | yes | 5 |
| `repeat_window_minutes` | integer | yes | 60 |
| `sms_monitoring` | boolean | yes | true |
| `sms_flood_limit` | integer | yes | 10 |
| `email_monitoring` | boolean | yes | true |
| `email_flood_limit` | integer | yes | 10 |
| `booking_protection` | boolean | yes | true |
| `booking_daily_limit` | integer | yes | 3 |
| `auto_restrict` | boolean | yes | true |
| `notify_high_risk` | boolean | yes | true |
| `notify_medium` | boolean | yes | false |
| `weekly_report` | boolean | yes | true |
| `ai_review` | boolean | yes | false |
| `updated_at` | timestamp with time zone | yes | now() |
| `updated_by` | uuid |  |  |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: spam_settings_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `spam_incidents`

Detected spam calls, texts and form posts, with score and outcome.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `channel` | text | yes |  |
| `sender` | text | yes |  |
| `sender_display` | text |  |  |
| `customer_id` | uuid |  |  |
| `risk_score` | integer | yes |  |
| `risk_level` | text | yes |  |
| `reasons` | jsonb | yes | '[]' |
| `action` | text | yes |  |
| `status` | text | yes | 'new' |
| `assigned_to` | uuid |  |  |
| `occurrences` | integer | yes | 1 |
| `dedupe_key` | text | yes |  |
| `last_source_table` | text |  |  |
| `last_source_id` | uuid |  |  |
| `first_seen_at` | timestamp with time zone | yes | now() |
| `last_seen_at` | timestamp with time zone | yes | now() |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `workflow_status` | text | yes | 'not_needed' |
| `workflow_attempts` | integer | yes | 0 |
| `workflow_claim` | uuid |  |  |
| `workflow_claimed_at` | timestamp with time zone |  |  |
| `workflow_next_at` | timestamp with time zone |  |  |
| `workflow_done_at` | timestamp with time zone |  |  |
| `workflow_result` | jsonb | yes | '{}' |

- Primary key: `id`.
- Unique: `(business_id, dedupe_key)`.
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete set null).
- `business_id, customer_id` → `public.customers` (on delete no action).
- Row security: on; policies: spam_incidents_read (select), zella_mfa_required (all).
- Triggers: `zella_erased_customer_link_guard`, `zella_payment_stop_guard`, `zella_spam_kick`, `zella_spam_queue`, `zz_tenant_links`.

### `spam_incident_events`

History of each spam incident.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `incident_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `actor` | uuid |  |  |
| `from_status` | text |  |  |
| `to_status` | text |  |  |
| `note` | text |  |  |
| `source_table` | text |  |  |
| `source_id` | uuid |  |  |
| `detail` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `incident_id` → `public.spam_incidents` (on delete cascade).
- `incident_id, business_id` → `public.spam_incidents` (on delete no action).
- Row security: on; policies: spam_incident_events_read (select), zella_mfa_required (all).
- Triggers: `zella_spam_conversation`, `zella_spam_hold`, `zz_tenant_links`.

### `spam_list_entries`

Numbers, addresses and words a business blocks or always allows.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `list` | text | yes |  |
| `channel` | text | yes |  |
| `value_type` | text | yes |  |
| `value` | text | yes |  |
| `reason` | text |  |  |
| `source` | text | yes | 'manual' |
| `incident_id` | uuid |  |  |
| `expires_at` | timestamp with time zone |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `removed_at` | timestamp with time zone |  |  |
| `removed_by` | uuid |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, incident_id` → `public.spam_incidents` (on delete set null).
- Row security: on; policies: spam_list_entries_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`, `zz_tenant_links`.

## Automations and background work

### `automations`

A business's automations and whether each is on.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `name` | text | yes |  |
| `description` | text |  |  |
| `trigger_type` | text | yes |  |
| `status` | text | yes | 'active' |
| `trigger_config` | jsonb | yes | '{}' |
| `actions` | jsonb | yes | '[]' |
| `conditions` | jsonb | yes | '[]' |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `paused_by_suspension` | boolean | yes | false |
| `bulk_paused_at` | timestamp with time zone |  |  |
| `paused_by_admin` | boolean | yes | false |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `created_by` → `public.profiles` (on delete set null).
- Row security: on; policies: authorized managers can create automations (insert), authorized managers can delete automations (delete), authorized managers can update automations (update), business members can view automations (select), zella_mfa_required (all), zella_module_automations_delete (delete), zella_module_automations_insert (insert), zella_module_automations_read (select), zella_module_automations_update (update).
- Triggers: `zella_audit_privileged_trg`, `zella_automation_attempts_cap`, `zella_automation_bulk_mark`, `zella_automation_plan_trg`, `zella_automations_admin_pause_guard_trg`, `zella_business_id_parent_trg`, `zella_channel_review_trg`, `zella_payment_stop_guard`, `zella_reminder_hours_check`, `zella_reminder_settings_trg`.

### `automation_runs`

Each run of an automation.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; policies: business members can view automation runs (select), zella_mfa_required (all).
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_events`

Durable events waiting for, or handled by, the event router.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `event_type` | text | yes |  |
| `schema_version` | integer | yes | 1 |
| `source` | text | yes |  |
| `provider_event_id` | text |  |  |
| `idempotency_key` | text | yes |  |
| `correlation_id` | uuid | yes | gen_random_uuid() |
| `causation_id` | uuid |  |  |
| `payload` | jsonb | yes | '{}' |
| `status` | text | yes | 'received' |
| `attempts` | integer | yes | 0 |
| `next_attempt_at` | timestamp with time zone |  |  |
| `claimed_at` | timestamp with time zone |  |  |
| `error_category` | text |  |  |
| `error_message` | text |  |  |
| `received_at` | timestamp with time zone | yes | now() |
| `processed_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Unique: `(business_id, idempotency_key)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: managers read events (select), zella_mfa_required (all).
- Triggers: `zella_kick_dispatch`.

### `automation_dead_letters`

Events that failed for good or have no handler yet, kept visible.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `source_table` | text | yes |  |
| `source_id` | uuid | yes |  |
| `event_id` | uuid |  |  |
| `reason` | text | yes |  |
| `error_category` | text |  |  |
| `status` | text | yes | 'open' |
| `created_at` | timestamp with time zone | yes | now() |
| `resolved_by` | uuid |  |  |
| `resolved_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `event_id` → `public.automation_events` (on delete set null).
- `business_id, event_id` → `public.automation_events` (on delete no action).
- Row security: on; policies: managers read dead letters (select), zella_mfa_required (all).

### `workflow_executions`

Record of n8n workflow runs reported back to the database.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `workflow_key` | text | yes |  |
| `workflow_version` | text |  |  |
| `event_id` | uuid |  |  |
| `correlation_id` | uuid |  |  |
| `status` | text | yes | 'running' |
| `current_step` | text |  |  |
| `steps` | jsonb | yes | '[]' |
| `provider_refs` | jsonb | yes | '{}' |
| `retry_count` | integer | yes | 0 |
| `error_category` | text |  |  |
| `error_message` | text |  |  |
| `needs_manual` | boolean | yes | false |
| `started_at` | timestamp with time zone | yes | now() |
| `finished_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `event_id` → `public.automation_events` (on delete set null).
- `business_id, event_id` → `public.automation_events` (on delete no action).
- Row security: on; policies: managers read executions (select), zella_mfa_required (all).

### `n8n_dispatch_state`

How often the dispatcher called each n8n worker, and the stuck-item guard.

| Column | Type | Required | Default |
|---|---|---|---|
| `workflow` | text | yes |  |
| `last_triggered_at` | timestamp with time zone |  |  |
| `last_count` | integer | yes | 0 |
| `consecutive_same` | integer | yes | 0 |
| `triggers_total` | bigint | yes | 0 |
| `last_request_id` | bigint |  |  |
| `response_request_id` | bigint |  |  |
| `last_status_code` | integer |  |  |
| `last_response_at` | timestamp with time zone |  |  |
| `last_error` | text |  |  |
| `pending_request_ids` | bigint[] | yes | '{}'::bigint[] |

- Primary key: `workflow`.
- Row security: on; policies: zella_mfa_required (all).

### `scheduled_job_intents`

Each scheduled job's intended state (on or off), the reason, who recorded it and when (server only; a record, never a switch).

| Column | Type | Required | Default |
|---|---|---|---|
| `job_name` | text | yes |  |
| `intended` | text | yes |  |
| `reason` | text | yes |  |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone | yes | now() |

- Primary key: `job_name`.
- Row security: on; policies: zella_mfa_required (all).

### `integrations`

A business's connected integrations and their status.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `provider` | text | yes |  |
| `integration_type` | text | yes |  |
| `status` | text | yes | 'active' |
| `account_email` | text |  |  |
| `external_account_id` | text |  |  |
| `credentials` | jsonb | yes | '{}' |
| `configuration` | jsonb | yes | '{}' |
| `last_synced_at` | timestamp with time zone |  |  |
| `error_message` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `last_error` | text |  |  |
| `last_checked_at` | timestamp with time zone |  |  |
| `error_count` | integer | yes | 0 |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: authorized managers can create integrations (insert), authorized managers can update integrations (update), business members can view integrations (select), zella_mfa_required (all).
- Triggers: `zella_business_id_parent_trg`, `zella_payment_stop_guard`.

### `integration_secrets`

References to secrets for integrations (values in Vault).

| Column | Type | Required | Default |
|---|---|---|---|
| `integration_id` | uuid | yes |  |
| `credentials` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `business_id` | uuid | yes |  |

- Primary key: `integration_id`.
- `business_id` → `public.businesses` (on delete cascade).
- `integration_id` → `public.integrations` (on delete cascade).
- `integration_id, business_id` → `public.integrations` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_business_id_trg`, `zella_payment_stop_guard`.

### `provider_health`

Latest health check per provider.

| Column | Type | Required | Default |
|---|---|---|---|
| `provider` | text | yes |  |
| `ok` | boolean |  |  |
| `detail` | text |  |  |
| `checked_at` | timestamp with time zone |  |  |
| `claimed_at` | timestamp with time zone |  |  |
| `consecutive_failures` | integer | yes | 0 |
| `last_ok_at` | timestamp with time zone |  |  |

- Primary key: `provider`.
- Row security: on; policies: zella_mfa_required (all).

### `provider_bills`

The monthly bill a Zella Voice owner typed in for an outside service whose cost Zella Voice doesn't track, one per service and month (server only; set and read by the two owners, audited).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `provider` | text | yes |  |
| `month` | date | yes |  |
| `amount_cents` | bigint | yes |  |
| `currency` | text | yes | 'USD' |
| `note` | text |  |  |
| `set_by` | uuid |  |  |
| `set_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(provider, month)`.
- Row security: on; policies: zella_mfa_required (all).

### `provider_budgets`

The monthly budget a Zella Voice owner set for an outside service, one per service; a platform alert warns at 80% and 100% of it (server only; set and read by the two Zella Voice owners through zella_provider_budget_set and zella_provider_budgets, sql/zella_provider_budgets.sql).

| Column | Type | Required | Default |
|---|---|---|---|
| `provider` | text | yes |  |
| `monthly_cents` | bigint | yes |  |
| `currency` | text | yes | 'USD' |
| `set_by` | uuid |  |  |
| `set_at` | timestamp with time zone | yes | now() |

- Primary key: `provider`.
- Row security: on; policies: zella_mfa_required (all).

## Locations (sql/zella_location*.sql)

### `locations`

A business's locations: one main named after it, more within its plan; status setting up, live, paused or closed.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `name` | text | yes |  |
| `is_main` | boolean | yes | false |
| `status` | text | yes | 'setting_up' |
| `paused_at` | timestamp with time zone |  |  |
| `paused_until` | timestamp with time zone |  |  |
| `pause_reason` | text |  |  |
| `closed_at` | timestamp with time zone |  |  |
| `close_reason` | text |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `seed_name` | text |  |  |
| `is_extra` | boolean | yes | false |
| `went_live_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Unique: `(business_id, id)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: locations_member_read (select), zella_mfa_required (all).
- Triggers: `zella_extra_line_location`, `zella_location_closed_orders`, `zella_location_email`, `zella_payment_stop_guard`.

### `location_settings`

Only what is changed for one location (time zone, address, hours, closed days, greeting, transfers, services, knowledge).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `location_id` | uuid | yes |  |
| `setting_key` | text | yes |  |
| `value` | jsonb | yes |  |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `location_id, setting_key`.
- `business_id, location_id` → `public.locations` (on delete cascade).
- Row security: on; policies: location_settings_manager_read (select), zella_mfa_required (all).
- Triggers: `zella_location_fallback_guard`, `zella_payment_stop_guard`.

### `member_locations`

Members limited to chosen locations; no rows means every location.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `member_id` | uuid | yes |  |
| `location_id` | uuid | yes |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `member_id, location_id`.
- Unique: `(business_id, member_id, location_id)`.
- `business_id, location_id` → `public.locations` (on delete cascade).
- `business_id, member_id` → `public.business_members` (on delete cascade).
- Row security: on; policies: member_locations_read (select), zella_mfa_required (all).
- Triggers: `zella_location_email_del`, `zella_location_email_ins`, `zella_payment_stop_guard`.

### `staff_locations`

Bookable staff linked to chosen locations; no rows means every location.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `staff_id` | uuid | yes |  |
| `location_id` | uuid | yes |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `staff_id, location_id`.
- `business_id, location_id` → `public.locations` (on delete cascade).
- `business_id, staff_id` → `public.staff_members` (on delete cascade).
- Row security: on; policies: staff_locations_member_read (select), zella_mfa_required (all).
- Triggers: `zella_location_email_del`, `zella_location_email_ins`, `zella_payment_stop_guard`.

### `resource_reservations`

Each booking's hold on its staff member and exclusive resources, kept by exclusion constraints (no double booking).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `appointment_id` | uuid | yes |  |
| `location_id` | uuid |  |  |
| `staff_id` | uuid |  |  |
| `resource_id` | uuid |  |  |
| `period` | tstzrange | yes |  |
| `exclusive` | boolean | yes | true |
| `overlap_allowed` | boolean | yes | false |
| `hold_expires_at` | timestamp with time zone |  |  |
| `active` | boolean | yes | true |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id, appointment_id` → `public.appointments` (on delete cascade).
- `business_id, location_id` → `public.locations` (on delete no action).
- `business_id, resource_id` → `public.resources` (on delete cascade).
- `business_id, staff_id` → `public.staff_members` (on delete cascade).
- Row security: on; policies: resource_reservations_member_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `business_book_anyway`

Whether a business's owner turned on 'book anyway' (off by default).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `reason` | text | yes |  |
| `enabled_by` | uuid | yes |  |
| `enabled_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `book_anyway_uses`

Each overlap booked with 'book anyway', and the ones that existed before, append-only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `appointment_id` | uuid | yes |  |
| `staff_id` | uuid |  |  |
| `start_time` | timestamp with time zone | yes |  |
| `end_time` | timestamp with time zone | yes |  |
| `kind` | text | yes | 'used' |
| `used_by` | uuid |  |  |
| `used_at` | timestamp with time zone | yes | now() |
| `superseded_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- `business_id, appointment_id` → `public.appointments` (on delete cascade).
- `business_id, staff_id` → `public.staff_members` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `location_requests`

Paid extra locations asked for, approved or rejected by the owner or the partner; a pending one holds its name.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `name` | text | yes |  |
| `time_zone` | text |  |  |
| `address` | jsonb |  |  |
| `copy_from` | uuid |  |  |
| `price_cents` | bigint | yes |  |
| `currency` | text | yes | 'USD' |
| `reason` | text | yes |  |
| `requested_by` | uuid | yes |  |
| `requested_as` | text | yes |  |
| `status` | text | yes | 'requested' |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `decision_reason` | text |  |  |
| `location_id` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `expires_at` | timestamp with time zone | yes | (now() + '7 days'::interval) |

- Primary key: `id`.
- Unique: `(business_id, id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, copy_from` → `public.locations` (on delete no action).
- `business_id, location_id` → `public.locations` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_location_email`.

### `location_number_holds`

A closed location's number held 30 days, then the business owner's keep, move or release choice.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `location_id` | uuid | yes |  |
| `number_id` | uuid | yes |  |
| `held_until` | timestamp with time zone | yes |  |
| `status` | text | yes | 'held' |
| `target_location_id` | uuid |  |  |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id, location_id` → `public.locations` (on delete no action).
- `number_id` → `public.business_phone_numbers` (on delete cascade).
- `business_id, number_id` → `public.business_phone_numbers` (on delete no action).
- `business_id, target_location_id` → `public.locations` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_location_email`.

### `location_extra_periods`

The days a paid extra location is live, metered only (never charged here).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `location_id` | uuid | yes |  |
| `starts_at` | timestamp with time zone | yes |  |
| `ends_at` | timestamp with time zone |  |  |
| `price_cents_per_month` | bigint | yes |  |
| `currency` | text | yes | 'USD' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id, location_id` → `public.locations` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `location_go_live_checks`

Go-live steps a person confirms for a location (the owner's sign-off).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `location_id` | uuid | yes |  |
| `step` | text | yes |  |
| `done_by` | uuid | yes |  |
| `reason` | text |  |  |
| `done_at` | timestamp with time zone | yes | now() |

- Primary key: `location_id, step`.
- `business_id, location_id` → `public.locations` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `location_test_calls`

Setup test calls asked for a location's own number, in request order, with the number choice they tested.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `seq` | bigint | yes |  |
| `business_id` | uuid | yes |  |
| `location_id` | uuid | yes |  |
| `number_id` | uuid | yes |  |
| `reason` | text | yes |  |
| `requested_by` | uuid | yes |  |
| `status` | text | yes | 'requested' |
| `note` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `finished_at` | timestamp with time zone |  |  |
| `choice_revision` | integer |  |  |

- Primary key: `id`.
- `business_id, location_id` → `public.locations` (on delete no action).
- `number_id` → `public.business_phone_numbers` (on delete no action).
- `business_id, number_id` → `public.business_phone_numbers` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_location_forward_verified`, `zella_location_test_call_choice`, `zella_payment_stop_guard`.

### `location_number_choices`

How each location gets its own number: a new number order or its own number forwarded, with its revision.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `location_id` | uuid | yes |  |
| `mode` | text | yes |  |
| `status` | text | yes |  |
| `e164` | text |  |  |
| `number_order_id` | uuid |  |  |
| `chosen_by` | uuid | yes |  |
| `reason` | text |  |  |
| `verified_at` | timestamp with time zone |  |  |
| `revision` | integer | yes | 1 |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `location_id`.
- `business_id, location_id` → `public.locations` (on delete no action).
- `number_order_id` → `public.number_orders` (on delete no action).
- `business_id, number_order_id` → `public.number_orders` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_location_choice_revision`, `zella_location_email`, `zella_payment_stop_guard`.

### `location_close_moves`

What a closing location's bookings and callbacks became: moved, canceled, left, callbacks moved, messages or drafts.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `location_id` | uuid | yes |  |
| `target_location_id` | uuid | yes |  |
| `moved` | integer | yes |  |
| `cancelled` | integer | yes |  |
| `left_in_place` | integer | yes |  |
| `callbacks_moved` | integer | yes |  |
| `messages_queued` | integer | yes |  |
| `drafts` | integer | yes |  |
| `reason` | text |  |  |
| `done_by` | uuid | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id, location_id` → `public.locations` (on delete no action).
- `business_id, target_location_id` → `public.locations` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

## Offers, reviews and growth

### `offers`

Platform offers and promotions.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `name` | text | yes |  |
| `description` | text |  |  |
| `internal_note` | text |  |  |
| `offer_type` | text | yes | 'percent_discount' |
| `status` | text | yes | 'draft' |
| `discount_kind` | text | yes | 'percent' |
| `percent_off_bp` | integer |  |  |
| `amount_off_cents` | bigint |  |  |
| `currency` | text | yes | 'usd' |
| `duration` | text | yes | 'once' |
| `duration_months` | integer |  |  |
| `timezone` | text | yes | 'America/New_York' |
| `starts_at` | timestamp with time zone |  |  |
| `ends_at` | timestamp with time zone |  |  |
| `eligibility` | jsonb | yes | '{"match": "all", "rules": []}' |
| `max_redemptions` | integer |  |  |
| `max_per_business` | integer | yes | 1 |
| `code` | text |  |  |
| `code_case_sensitive` | boolean | yes | false |
| `stackable` | boolean | yes | false |
| `channels` | text[] | yes | ARRAY['dashboard'] |
| `needs_approval` | boolean | yes | false |
| `created_by` | uuid |  |  |
| `submitted_by` | uuid |  |  |
| `submitted_at` | timestamp with time zone |  |  |
| `approved_by` | uuid |  |  |
| `approved_at` | timestamp with time zone |  |  |
| `activated_at` | timestamp with time zone |  |  |
| `paused_at` | timestamp with time zone |  |  |
| `expired_at` | timestamp with time zone |  |  |
| `archived_at` | timestamp with time zone |  |  |
| `version` | integer | yes | 1 |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `code_disabled_at` | timestamp with time zone |  |  |
| `code_disabled_by` | uuid |  |  |

- Primary key: `id`.
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_offer_terms_audit`, `zella_offer_terms_guard`.

### `offer_rules`

Who an offer applies to and when.

| Column | Type | Required | Default |
|---|---|---|---|
| `key` | text | yes |  |
| `enabled` | boolean | yes | false |
| `config` | jsonb | yes | '{}' |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `key`.
- Row security: on; policies: zella_mfa_required (all).

### `offer_redemptions`

Offers a business redeemed.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `offer_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'pending' |
| `source` | text | yes |  |
| `idempotency_key` | text | yes |  |
| `terms` | jsonb | yes | '{}' |
| `discount_cents` | bigint |  |  |
| `payment_id` | uuid |  |  |
| `hold_until` | timestamp with time zone |  |  |
| `claimed_by` | uuid |  |  |
| `note` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `confirmed_at` | timestamp with time zone |  |  |
| `ended_at` | timestamp with time zone |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(idempotency_key)`.
- `business_id` → `public.businesses` (on delete restrict).
- `offer_id` → `public.offers` (on delete restrict).
- `payment_id` → `public.payments` (on delete set null).
- `business_id, payment_id` → `public.payments` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `offer_events`

History of offer changes.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `offer_id` | uuid |  |  |
| `business_id` | uuid |  |  |
| `kind` | text | yes |  |
| `from_status` | text |  |  |
| `to_status` | text |  |  |
| `actor` | uuid |  |  |
| `detail` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete set null).
- `offer_id` → `public.offers` (on delete restrict).
- Row security: on; policies: zella_mfa_required (all).

### `offer_job_runs`

Runs of the offer background jobs.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `job` | text | yes |  |
| `trigger` | text | yes | 'schedule' |
| `status` | text | yes | 'running' |
| `processed` | integer | yes | 0 |
| `failures` | integer | yes | 0 |
| `error` | text |  |  |
| `detail` | jsonb | yes | '{}' |
| `started_by` | uuid |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `finished_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Row security: on; policies: zella_mfa_required (all).

### `cross_sell_rules`

'You might also need' follow-up suggestions per service.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `after_service` | text | yes |  |
| `suggestion` | text | yes |  |
| `delay_days` | integer | yes | 14 |
| `active` | boolean | yes | true |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: cross_sell_rules_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `review_sources`

Where a business's reviews come from (Google).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `provider` | text | yes | 'google' |
| `account_id` | text | yes |  |
| `location_id` | text | yes |  |
| `status` | text | yes | 'active' |
| `last_error` | text |  |  |
| `consecutive_failures` | integer | yes | 0 |
| `last_fetched_at` | timestamp with time zone |  |  |
| `next_fetch_at` | timestamp with time zone | yes | now() |
| `claimed_at` | timestamp with time zone |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `verification` | text | yes | 'unverified' |
| `connection_id` | uuid |  |  |
| `verified_at` | timestamp with time zone |  |  |
| `location_title` | text |  |  |
| `waiting_since` | timestamp with time zone |  |  |
| `fetch_claim_hash` | text |  |  |
| `fetch_seen_until` | timestamp with time zone |  |  |
| `fetch_resume_token` | text |  |  |
| `fetch_resume_mark` | timestamp with time zone |  |  |
| `fetch_restarted_at` | timestamp with time zone |  |  |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, connection_id` → `public.google_profile_connections` (on delete set null).
- Row security: on; policies: review_sources_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`.

### `reviews`

Reviews received and the reply drafts waiting for owner approval.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `provider` | text | yes |  |
| `external_id` | text | yes |  |
| `site` | text |  |  |
| `author_name` | text |  |  |
| `rating` | smallint |  |  |
| `body` | text |  |  |
| `reviewed_at` | timestamp with time zone | yes | now() |
| `status` | text | yes | 'drafted' |
| `draft` | text |  |  |
| `draft_source` | text |  |  |
| `ai_status` | text | yes | 'none' |
| `ai_attempts` | integer | yes | 0 |
| `ai_claimed_at` | timestamp with time zone |  |  |
| `reply` | text |  |  |
| `existing_reply` | text |  |  |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `post_attempts` | integer | yes | 0 |
| `post_claimed_at` | timestamp with time zone |  |  |
| `post_error` | text |  |  |
| `posted_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `google_location_id` | text |  |  |
| `post_sending_at` | timestamp with time zone |  |  |
| `post_claim_hash` | text |  |  |

- Primary key: `id`.
- Unique: `(business_id, provider, external_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: reviews_read (select), zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`, `zella_review_after_insert`, `zella_review_before_insert`.

## Billing and usage

### `billing_extra_lines`

Paid extra locations and numbers on a business's Stripe subscription.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `location_id` | uuid |  |  |
| `request_id` | uuid |  |  |
| `subscription_id` | uuid |  |  |
| `catalog_version` | text | yes |  |
| `price_cents` | bigint | yes |  |
| `currency` | text | yes | 'USD' |
| `status` | text | yes |  |
| `failure_code` | text |  |  |
| `reason` | text | yes |  |
| `requested_by` | uuid | yes |  |
| `requested_as` | text | yes |  |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `pay_by` | timestamp with time zone |  |  |
| `proration_date` | bigint |  |  |
| `quantity_after` | integer |  |  |
| `stripe_items` | jsonb |  |  |
| `preview_total_minor` | bigint |  |  |
| `preview_expires_at` | timestamp with time zone |  |  |
| `stripe_price` | text |  |  |
| `stripe_item` | text |  |  |
| `stripe_invoice_id` | text |  |  |
| `pay_attempts` | integer | yes | 0 |
| `confirmed_by` | uuid |  |  |
| `confirmed_at` | timestamp with time zone |  |  |
| `activated_at` | timestamp with time zone |  |  |
| `ends_at` | timestamp with time zone |  |  |
| `ended_by` | uuid |  |  |
| `end_reason` | text |  |  |
| `closed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `attempt_no` | integer | yes | 0 |
| `attempt_key` | text |  |  |

- Primary key: `id`.
- Unique: `(business_id, id)`.
- `business_id` → `public.businesses` (on delete restrict).
- `business_id, location_id` → `public.locations` (on delete no action).
- `business_id, request_id` → `public.location_requests` (on delete no action).
- `subscription_id` → `public.subscriptions` (on delete restrict).
- `business_id, subscription_id` → `public.subscriptions` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `billing_next_bill_previews`

Stripe's preview of each business's next bill, kept with the time it was read.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `fetched_at` | timestamp with time zone | yes |  |
| `total_minor` | bigint | yes |  |
| `amount_due_minor` | bigint | yes |  |
| `currency` | text | yes | 'usd' |
| `period_start` | timestamp with time zone |  |  |
| `period_end` | timestamp with time zone |  |  |
| `lines` | jsonb | yes | '[]' |
| `lines_truncated` | boolean | yes | false |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `renewal_checkouts`

The prepaid renewal checkouts an owner starts (D-217, D-218): the plan, interval, the server's price and the period it pays for, pending, paid or failed, with its PaymentIntent. The business's owner reads; no client writes.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `subscription_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `tier` | text | yes |  |
| `billing_interval` | text | yes |  |
| `catalog_version` | text |  |  |
| `business_plan_id` | uuid |  |  |
| `amount_minor` | bigint | yes |  |
| `plan_amount_minor` | bigint | yes |  |
| `addons` | jsonb | yes | '[]' |
| `addon_stops` | jsonb | yes | '[]' |
| `plan_change` | boolean | yes | false |
| `to_plan_id` | uuid |  |  |
| `stripe_price` | text |  |  |
| `stripe_schedule_id` | text |  |  |
| `change_status` | text | yes | 'none' |
| `change_when` | text | yes | 'none' |
| `prorate_minor` | bigint | yes | 0 |
| `prorate_at` | timestamp with time zone |  |  |
| `stripe_gap_minor` | bigint |  |  |
| `currency` | text | yes | 'usd' |
| `period_start` | timestamp with time zone | yes |  |
| `period_end` | timestamp with time zone | yes |  |
| `status` | text | yes | 'pending' |
| `payment_intent` | text |  |  |
| `idempotency_key` | text | yes |  |
| `consent_sha256` | text | yes |  |
| `failure_reason` | text |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `paid_at` | timestamp with time zone |  |  |
| `stripe_phase` | jsonb |  |  |
| `other_items` | jsonb | yes | '[]' |
| `other_minor` | bigint | yes | 0 |

- Primary key: `id`.
- Unique: `(business_id, idempotency_key)`.
- `business_id` → `public.businesses` (on delete restrict).
- `business_plan_id` → `public.business_plans` (on delete restrict).
- `business_id, business_plan_id` → `public.business_plans` (on delete no action).
- `subscription_id` → `public.subscriptions` (on delete restrict).
- `business_id, subscription_id` → `public.subscriptions` (on delete no action).
- `to_plan_id` → `public.business_plans` (on delete restrict).
- `business_id, to_plan_id` → `public.business_plans` (on delete no action).
- Row security: on; policies: renewal_checkouts_owner_read (select), zella_mfa_required (all).

### `renewal_link_notices`

The renewal link told once per period from 7 days before renewal with automatic payment off, sent or a dry run. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `period_end` | timestamp with time zone | yes |  |
| `mode` | text | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id, period_end`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `renewal_upgrade_quotes`

Stripe's invoice preview total for an upgrade renewing early (D-350), one row per business and choice, the latest quote; the renewal checkout charges from a quote at most 10 minutes old. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `tier` | text | yes |  |
| `billing_interval` | text | yes |  |
| `plan_minor` | bigint | yes |  |
| `total_minor` | bigint | yes |  |
| `credit_minor` | bigint | yes |  |
| `estimate_credit_minor` | bigint | yes |  |
| `livemode` | boolean | yes |  |
| `quoted_at` | timestamp with time zone | yes | now() |
| `other_minor` | bigint | yes | 0 |

- Primary key: `business_id, tier, billing_interval`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `renewal_change_invoices`

Each Stripe invoice for a renewal plan change (billing_reason subscription_update, settled from the renewal credit) granted once: its checkout, total and the billing period it opened. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `stripe_invoice_id` | text | yes |  |
| `business_id` | uuid | yes |  |
| `checkout_id` | uuid | yes |  |
| `total_minor` | bigint | yes |  |
| `period_id` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `stripe_invoice_id`.
- `business_id` → `public.businesses` (on delete restrict).
- `checkout_id` → `public.renewal_checkouts` (on delete restrict).
- `business_id, checkout_id` → `public.renewal_checkouts` (on delete no action).
- `business_id, period_id` → `public.billing_periods` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).

### `payment_stop_notices`

One row per business, failed payment stop and mode: whether its owners and admins were told (sent) or it was only a dry run while payment_stop_live is off, so no one is told twice (server only, sql/zella_payment_stop_notice.sql).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `stop_since` | timestamp with time zone | yes |  |
| `mode` | text | yes |  |
| `recipients` | integer | yes | 0 |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id, stop_since, mode`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `signup_checkouts`

Self sign-up payment (ARCHITECTURE §10.21 step 8): which application a sign-up checkout pays for, the server's priced choice, the agreement's sha256 and the refund promise. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `checkout_id` | uuid | yes |  |
| `application_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `quote` | jsonb | yes |  |
| `consent_sha256` | text |  |  |
| `agreed_at` | timestamp with time zone |  |  |
| `refund_promise` | text | yes |  |
| `held_at` | timestamp with time zone |  |  |
| `held_reason` | text |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `checkout_id`.
- `application_id` → `public.signup_applications` (on delete cascade).
- `application_id, business_id` → `public.signup_applications` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `checkout_id` → `public.billing_checkouts` (on delete cascade).
- `checkout_id, business_id` → `public.billing_checkouts` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `billing_checkout_plan_addons`

The monthly add-ons a self sign-up checkout charges, one recurring Stripe price each, at the application's price list version. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `checkout_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `addon_code` | text | yes |  |
| `catalog_version` | text | yes |  |
| `quantity` | integer | yes | 1 |
| `unit_minor` | bigint | yes |  |
| `billing_interval` | text | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(checkout_id, addon_code)`.
- `business_id` → `public.businesses` (on delete cascade).
- `checkout_id` → `public.billing_checkouts` (on delete cascade).
- `checkout_id, business_id` → `public.billing_checkouts` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `signup_provision_jobs`

Self sign-up approval (ARCHITECTURE §10.21.6, build step 5): the one provisioning job a Zella Voice owner's approval writes, its steps in order with each state and the AI model chosen (null for the platform default). Server only; the admin reads it through zella_admin_signup_get.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `application_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'waiting' |
| `steps` | jsonb | yes |  |
| `ai_model` | text |  |  |
| `approved_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `next_run_at` | timestamp with time zone | yes | now() |
| `alerted_steps` | text[] | yes | '{}'[] |
| `system_xact` | xid8 |  |  |

- Primary key: `id`.
- Unique: `(application_id)`.
- Unique: `(business_id)`.
- `application_id` → `public.signup_applications` (on delete restrict).
- `application_id, business_id` → `public.signup_applications` (on delete no action).
- `business_id` → `public.businesses` (on delete restrict).
- Row security: on; policies: zella_mfa_required (all).

### `help_articles`

The Zella Voice Help library (ARCHITECTURE §10.22.7, D-343, D-346): public articles for businesses by topic and audience; the published words the assistant reads and a draft beside them; published by a Zella Voice owner. Seeded from docs/help; written only by the zella_admin_help_ functions.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `slug` | text | yes |  |
| `topic` | text | yes |  |
| `audience` | text | yes | 'everyone' |
| `status` | text | yes | 'draft' |
| `title` | text |  |  |
| `body` | text |  |  |
| `draft_title` | text |  |  |
| `draft_body` | text |  |  |
| `source_note` | text |  |  |
| `version` | integer | yes | 0 |
| `published_at` | timestamp with time zone |  |  |
| `published_by` | uuid |  |  |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(slug)`.
- `published_by` → `auth.users` (on delete set null).
- `updated_by` → `auth.users` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).

### `help_article_versions`

Every change to a help article (D-346): the action (draft saved, published, archived, restored, seeded), the words, who and when; Restore copies one back into the draft.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `article_id` | uuid | yes |  |
| `version` | integer | yes |  |
| `action` | text | yes |  |
| `topic` | text | yes |  |
| `audience` | text | yes |  |
| `title` | text |  |  |
| `body` | text |  |  |
| `changed_by` | uuid |  |  |
| `changed_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `article_id` → `public.help_articles` (on delete cascade).
- `changed_by` → `auth.users` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).

### `support_chats`

The Zella Voice Help chat (ARCHITECTURE §10.22, D-341): one conversation between a signed in person and the Zella Voice assistant and team; its sign-up application and draft business, the status (assistant, waiting, team, closed), the reason and whether critical, who joined, the rating and the assistant's lease (server only). One open chat per person. Written only by the zella_support_ and zella_admin_support_ functions; the person reads their own, support.manage reads all.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `user_id` | uuid | yes |  |
| `application_id` | uuid |  |  |
| `business_id` | uuid |  |  |
| `surface` | text | yes | 'signup' |
| `status` | text | yes | 'assistant' |
| `step` | text |  |  |
| `escalation_reason` | text |  |  |
| `critical` | boolean | yes | false |
| `escalated_at` | timestamp with time zone |  |  |
| `assigned_to` | uuid |  |  |
| `assigned_name` | text |  |  |
| `joined_at` | timestamp with time zone |  |  |
| `closed_at` | timestamp with time zone |  |  |
| `closed_by` | text |  |  |
| `rating` | text |  |  |
| `rated_at` | timestamp with time zone |  |  |
| `unsure_count` | integer | yes | 0 |
| `abuse_count` | integer | yes | 0 |
| `answered_seq` | bigint | yes | 0 |
| `claim_token` | uuid |  |  |
| `claimed_at` | timestamp with time zone |  |  |
| `claimed_seq` | bigint |  |  |
| `last_customer_at` | timestamp with time zone |  |  |
| `last_message_at` | timestamp with time zone | yes | now() |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(id, business_id)`.
- `application_id` → `public.signup_applications` (on delete cascade).
- `assigned_to` → `auth.users` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; policies: support_chats_read (select), zella_mfa_required (all).
- Triggers: `zz_support_chat_link`.

### `support_chat_messages`

The Zella Voice Help chat's messages (ARCHITECTURE §10.22): the person's, the assistant's (AI), the team's and system lines, plus internal team notes the person never reads; buttons; card numbers masked before a row is written. Its business is always its chat's (composite key).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `seq` | bigint | yes |  |
| `chat_id` | uuid | yes |  |
| `business_id` | uuid |  |  |
| `sender_kind` | text | yes |  |
| `internal` | boolean | yes | false |
| `body` | text | yes |  |
| `author_id` | uuid |  |  |
| `author_name` | text |  |  |
| `actions` | jsonb | yes | '[]' |
| `card_masked` | boolean | yes | false |
| `flag` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `author_id` → `auth.users` (on delete set null).
- `chat_id, business_id` → `public.support_chats` (on delete cascade).
- `chat_id` → `public.support_chats` (on delete cascade).
- Row security: on; policies: support_chat_messages_read (select), zella_mfa_required (all).

### `signup_staff_notes`

Staff notes on a self sign-up (ARCHITECTURE §10.21.16, D-348): written by the Zella Voice team in the admin dashboard, append only, never shown to the business (no applicant access). Card numbers masked and keys refused on the way in; deleted with a removed signup's data. Written only by zella_admin_signup_note_add.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `application_id` | uuid | yes |  |
| `author_id` | uuid | yes |  |
| `body` | text | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `application_id` → `public.signup_applications` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_signup_staff_notes_append_only`.

### `signup_applications`

Self sign-up applications (ARCHITECTURE §10.21, D-333): one per sign-up, tied to its user and draft business; the step reached, consents (version and sha256), the Teach Ava cards, voice and plan; risk flags and match columns for the reviewer only. One open application per user. Written only by the zella_signup_ functions; the applicant reads their own row without the flags.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `user_id` | uuid | yes |  |
| `business_id` | uuid |  |  |
| `status` | text | yes | 'started' |
| `source` | text | yes | 'web' |
| `business_key` | uuid |  |  |
| `consents` | jsonb | yes | '{}' |
| `draft` | jsonb | yes | '{}' |
| `review` | jsonb |  |  |
| `risk_flags` | jsonb | yes | '{}' |
| `norm_name` | text |  |  |
| `norm_domain` | text |  |  |
| `norm_phone` | text |  |  |
| `norm_address` | text |  |  |
| `email_domain` | text |  |  |
| `phone_choice` | text |  |  |
| `reserved_number_masked` | text |  |  |
| `test_call_at` | timestamp with time zone |  |  |
| `submitted_at` | timestamp with time zone |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `decided_by` | uuid |  |  |
| `decision` | text |  |  |
| `decision_reason` | text |  |  |
| `changes_requested` | jsonb |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `reserved_area_code` | text |  |  |
| `forward_number_e164` | text |  |  |
| `forward_carrier` | text |  |  |
| `hold_checkout_id` | uuid |  |  |
| `hold_payment_intent` | text |  |  |
| `hold_amount_minor` | bigint |  |  |
| `held_at` | timestamp with time zone |  |  |
| `hold_expires_at` | timestamp with time zone |  |  |
| `hold_deadline` | timestamp with time zone |  |  |
| `hold_risk_level` | text |  |  |
| `hold_card_country` | text |  |  |
| `hold_reminded_at` | timestamp with time zone |  |  |
| `hold_alerted_at` | timestamp with time zone |  |  |
| `hold_release_queued_at` | timestamp with time zone |  |  |
| `hold_released_at` | timestamp with time zone |  |  |
| `hold_release_reason` | text |  |  |
| `hold_captured_at` | timestamp with time zone |  |  |
| `first_renewal_at` | timestamp with time zone |  |  |
| `decision_source` | text |  |  |
| `auto_check` | jsonb |  |  |
| `submit_count` | integer | yes | 0 |
| `active_at` | timestamp with time zone | yes | now() |
| `last_edit_by` | text |  |  |
| `staff_marks` | jsonb | yes | '{}' |
| `draft_reminded_1_at` | timestamp with time zone |  |  |
| `draft_reminded_2_at` | timestamp with time zone |  |  |
| `finish_link_sent_at` | timestamp with time zone |  |  |
| `finish_link_sent_by` | uuid |  |  |
| `removed_at` | timestamp with time zone |  |  |
| `removed_reason` | text |  |  |
| `removed_by` | uuid |  |  |

- Primary key: `id`.
- Unique: `(business_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `decided_by` → `auth.users` (on delete no action).
- `finish_link_sent_by` → `auth.users` (on delete set null).
- `hold_checkout_id` → `public.billing_checkouts` (on delete set null).
- `business_id, hold_checkout_id` → `public.billing_checkouts` (on delete no action).
- `removed_by` → `auth.users` (on delete set null).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; policies: signup_applications_read (select), zella_mfa_required (all).
- Triggers: `zella_signup_draft_activity`.

### `payment_stop_events`

One row per business for its latest failed payment stop: when it began and ended, and whether it was only a dry run while payment_stop_live is off.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `reason` | text | yes |  |
| `stop_since` | timestamp with time zone | yes |  |
| `mode` | text | yes |  |
| `counts` | jsonb | yes | '{}' |
| `first_at` | timestamp with time zone | yes | now() |
| `last_at` | timestamp with time zone | yes | now() |
| `ended_at` | timestamp with time zone |  |  |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `plans`

Shared (standard) plans, for later. Readable only by billing admins and members of a business on that plan.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `name` | text | yes |  |
| `slug` | text | yes |  |
| `description` | text |  |  |
| `price_monthly` | numeric(10,2) | yes | 0 |
| `price_yearly` | numeric(10,2) | yes | 0 |
| `currency` | text | yes | 'USD' |
| `features` | jsonb | yes | '{}' |
| `limits` | jsonb | yes | '{}' |
| `is_active` | boolean | yes | true |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(name)`.
- Unique: `(slug)`.
- Row security: on; policies: zella_mfa_required (all), zella_plans_read (select).

### `business_plans`

Each business's own plan, versioned: tier label, price, setup fee, allowances, languages, trial; a change is a new version.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `version` | integer | yes |  |
| `tier` | text | yes |  |
| `billing_interval` | text | yes |  |
| `price_cents` | bigint | yes |  |
| `setup_fee_cents` | bigint | yes | 0 |
| `currency` | text | yes | 'USD' |
| `minutes` | integer | yes |  |
| `texts` | integer | yes |  |
| `emails` | integer | yes |  |
| `team_seats` | integer | yes |  |
| `phone_numbers` | integer | yes |  |
| `locations` | integer | yes |  |
| `languages` | text[] | yes |  |
| `trial_enabled` | boolean | yes | false |
| `overage_cents_per_minute` | integer |  |  |
| `contact_limits` | jsonb | yes | '{}' |
| `estimate` | jsonb | yes | '{}' |
| `acknowledged_warnings` | jsonb | yes | '[]' |
| `effective_from` | timestamp with time zone | yes | now() |
| `idempotency_key` | text | yes |  |
| `values_hash` | text | yes |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `catalog_version` | text |  |  |
| `request_hash` | text |  |  |
| `ai_texting` | boolean | yes | false |

- Primary key: `id`.
- Unique: `(business_id, idempotency_key)`.
- Unique: `(business_id, version)`.
- `business_id` → `public.businesses` (on delete cascade).
- `catalog_version` → `public.pricing_catalog_versions` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_billing_email_plan`, `zella_business_addons_on_plan`, `zella_business_plans_ai_texting`, `zella_business_plans_immutable`, `zella_location_plan_guard`.

### `billing_pack_catalog`

The fixed add-on pack prices (minutes, texts, emails).

| Column | Type | Required | Default |
|---|---|---|---|
| `code` | text | yes |  |
| `resource` | text | yes |  |
| `quantity` | integer | yes |  |
| `price_cents` | bigint | yes |  |
| `currency` | text | yes | 'USD' |
| `active` | boolean | yes | true |

- Primary key: `code`.
- Unique: `(resource, quantity)`.
- Row security: on; policies: zella_mfa_required (all).

### `pricing_catalog_versions`

Price list versions; exactly one is current. Rows never change except which one is current.

| Column | Type | Required | Default |
|---|---|---|---|
| `version` | text | yes |  |
| `currency` | text | yes | 'USD' |
| `is_current` | boolean | yes | false |
| `published_at` | timestamp with time zone | yes | now() |
| `status` | text | yes | 'published' |
| `based_on` | text |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `published_by` | uuid |  |  |
| `publish_scope` | text |  |  |
| `scheduled_for` | timestamp with time zone |  |  |
| `superseded_at` | timestamp with time zone |  |  |
| `note` | text |  |  |

- Primary key: `version`.
- `based_on` → `public.pricing_catalog_versions` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_pricing_immutable`.

### `pricing_plans`

The price list's plans (Core, Nova, Apex, Custom) per catalog version, prices in integer cents. Never edited.

| Column | Type | Required | Default |
|---|---|---|---|
| `catalog_version` | text | yes |  |
| `plan_code` | text | yes |  |
| `tier` | text | yes |  |
| `name` | text | yes |  |
| `sort_order` | integer | yes |  |
| `priced_per_business` | boolean | yes | false |
| `monthly_price_cents` | bigint | yes |  |
| `yearly_price_cents` | bigint |  |  |
| `setup_fee_cents` | bigint | yes |  |
| `currency` | text | yes | 'USD' |
| `rollover_applies_to` | text | yes |  |

- Primary key: `catalog_version, plan_code`.
- Unique: `(catalog_version, tier)`.
- `catalog_version` → `public.pricing_catalog_versions` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_pricing_immutable`.

### `pricing_plan_limits`

Each catalog plan's limits (a value or unlimited). Never edited.

| Column | Type | Required | Default |
|---|---|---|---|
| `catalog_version` | text | yes |  |
| `plan_code` | text | yes |  |
| `limit_key` | text | yes |  |
| `value` | bigint |  |  |
| `unlimited` | boolean | yes | false |

- Primary key: `catalog_version, plan_code, limit_key`.
- `catalog_version, plan_code` → `public.pricing_plans` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_pricing_immutable`.

### `pricing_addons`

Add-ons and usage packs in the price list, with their prices. Never edited.

| Column | Type | Required | Default |
|---|---|---|---|
| `catalog_version` | text | yes |  |
| `addon_code` | text | yes |  |
| `kind` | text | yes |  |
| `name` | text | yes |  |
| `sort_order` | integer | yes |  |
| `price_cents` | bigint | yes |  |
| `currency` | text | yes | 'USD' |
| `billing` | text | yes |  |
| `unit_quantity` | integer |  |  |
| `pack_resource` | text |  |  |
| `pack_quantity` | integer |  |  |
| `pack_valid_days` | integer |  |  |
| `popular` | boolean | yes | false |

- Primary key: `catalog_version, addon_code`.
- `catalog_version` → `public.pricing_catalog_versions` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_pricing_immutable`.

### `pricing_addon_plans`

Whether each add-on is included, priced or not offered on each plan, and how many. Never edited.

| Column | Type | Required | Default |
|---|---|---|---|
| `catalog_version` | text | yes |  |
| `addon_code` | text | yes |  |
| `plan_code` | text | yes |  |
| `availability` | text | yes |  |
| `price_cents` | bigint |  |  |
| `max_quantity` | integer |  |  |

- Primary key: `catalog_version, addon_code, plan_code`.
- `catalog_version, addon_code` → `public.pricing_addons` (on delete no action).
- `catalog_version, plan_code` → `public.pricing_plans` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_pricing_immutable`.

### `pricing_overage`

Overage per resource and plan, in thousandths of a cent. Never edited.

| Column | Type | Required | Default |
|---|---|---|---|
| `catalog_version` | text | yes |  |
| `plan_code` | text | yes |  |
| `resource` | text | yes |  |
| `unit_price_millicents` | bigint | yes |  |
| `currency` | text | yes | 'USD' |

- Primary key: `catalog_version, plan_code, resource`.
- `catalog_version, plan_code` → `public.pricing_plans` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_pricing_immutable`.

### `pricing_automation_packs`

The automation packs in the price list. Never edited.

| Column | Type | Required | Default |
|---|---|---|---|
| `catalog_version` | text | yes |  |
| `pack_code` | text | yes |  |
| `name` | text | yes |  |
| `sort_order` | integer | yes |  |
| `addon_code` | text |  |  |

- Primary key: `catalog_version, pack_code`.
- `catalog_version, addon_code` → `public.pricing_addons` (on delete no action).
- `catalog_version` → `public.pricing_catalog_versions` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_pricing_immutable`.

### `pricing_automation_pack_plans`

Whether each automation pack is included or an add-on on each plan. Never edited.

| Column | Type | Required | Default |
|---|---|---|---|
| `catalog_version` | text | yes |  |
| `pack_code` | text | yes |  |
| `plan_code` | text | yes |  |
| `inclusion` | text | yes |  |

- Primary key: `catalog_version, pack_code, plan_code`.
- `catalog_version, pack_code` → `public.pricing_automation_packs` (on delete no action).
- `catalog_version, plan_code` → `public.pricing_plans` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_pricing_immutable`.

### `pricing_automations`

The automations in each pack. Never edited.

| Column | Type | Required | Default |
|---|---|---|---|
| `catalog_version` | text | yes |  |
| `automation_code` | text | yes |  |
| `name` | text | yes |  |
| `pack_code` | text | yes |  |
| `sort_order` | integer | yes |  |

- Primary key: `catalog_version, automation_code`.
- `catalog_version, pack_code` → `public.pricing_automation_packs` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_pricing_immutable`.

### `business_plan_discounts`

A business's plan-fee discount in basis points, who entered it and when; append-only, the newest applies.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `seq` | bigint | yes |  |
| `business_id` | uuid | yes |  |
| `percent_bp` | integer | yes |  |
| `applies_to` | text | yes | 'plan_fee' |
| `entered_by` | uuid | yes |  |
| `entered_at` | timestamp with time zone | yes | now() |
| `idempotency_key` | text | yes |  |

- Primary key: `id`.
- Unique: `(business_id, id)`.
- Unique: `(business_id, idempotency_key)`.
- Unique: `(seq)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_billing_email_discount`, `zella_plan_discount_limit`, `zella_pricing_immutable`.

### `business_plan_discount_receipts`

The key of a discount save that changed nothing, so its retry answers the same.

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `idempotency_key` | text | yes |  |
| `percent_bp` | integer | yes |  |
| `discount_id` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id, idempotency_key`.
- `business_id, discount_id` → `public.business_plan_discounts` (on delete cascade).
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_pricing_immutable`.

### `billing_discount_policy`

The owner's discount rules as one settings row: setup discount and offers, the approval threshold, expiry, yearly offers, daily limit.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | boolean | yes | true |
| `offer_with_setup_discount` | boolean | yes | false |
| `setup_counts_one_per_year` | boolean | yes | true |
| `approval_above_bp` | integer | yes | 0 |
| `approval_expire_days` | integer | yes | 14 |
| `offer_approval_at_offer` | boolean | yes | true |
| `yearly_offer_rule` | text | yes | 'refuse' |
| `forever_offers_allowed` | boolean | yes | false |
| `admin_daily_discount_limit` | integer | yes | 10 |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Row security: on; policies: zella_mfa_required (all).

### `discount_approvals`

Setup discounts and offer claims above the threshold, waiting for an approver other than the requester; approved, declined, withdrawn or expired.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `source` | text | yes |  |
| `plan_discount_id` | uuid |  |  |
| `redemption_id` | uuid |  |  |
| `percent_bp` | integer |  |  |
| `amount_off_minor` | bigint |  |  |
| `currency` | text |  |  |
| `status` | text | yes | 'pending' |
| `expires_at` | timestamp with time zone |  |  |
| `requested_by` | uuid |  |  |
| `requested_at` | timestamp with time zone | yes | now() |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `note` | text |  |  |

- Primary key: `id`.
- Unique: `(plan_discount_id)`.
- Unique: `(redemption_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `plan_discount_id` → `public.business_plan_discounts` (on delete cascade).
- `business_id, plan_discount_id` → `public.business_plan_discounts` (on delete no action).
- `redemption_id` → `public.offer_redemptions` (on delete cascade).
- `business_id, redemption_id` → `public.offer_redemptions` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `custom_plan_requests`

A Custom plan price waiting for an approver; saved as a plan version only when approved.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `plan_values` | jsonb | yes |  |
| `acknowledged_warnings` | jsonb | yes | '[]' |
| `estimate` | jsonb | yes | '{}' |
| `idempotency_key` | text | yes |  |
| `values_hash` | text | yes |  |
| `request_hash` | text |  |  |
| `requested_by` | uuid | yes |  |
| `requested_at` | timestamp with time zone | yes | now() |
| `status` | text | yes | 'pending' |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `note` | text |  |  |
| `plan_id` | uuid |  |  |

- Primary key: `id`.
- Unique: `(business_id, idempotency_key)`.
- `business_id` → `public.businesses` (on delete cascade).
- `plan_id` → `public.business_plans` (on delete no action).
- `business_id, plan_id` → `public.business_plans` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `business_addons`

A business's add-ons: catalog version and code, quantity, chosen, active or stopped, and a stop or decrease scheduled at the period end. No prices.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `catalog_version` | text | yes |  |
| `addon_code` | text | yes |  |
| `quantity` | integer | yes |  |
| `status` | text | yes |  |
| `starts_at` | timestamp with time zone |  |  |
| `stop_at` | timestamp with time zone |  |  |
| `quantity_after_stop` | integer |  |  |
| `stop_reason` | text |  |  |
| `stopped_at` | timestamp with time zone |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |
| `checkout_addon_id` | uuid |  |  |
| `stripe_on` | boolean |  |  |
| `stripe_want` | boolean |  |  |
| `stripe_item` | text |  |  |
| `stripe_version` | integer | yes | 0 |

- Primary key: `id`.
- Unique: `(business_id, id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `catalog_version, addon_code` → `public.pricing_addons` (on delete no action).
- `checkout_addon_id` → `public.billing_checkout_plan_addons` (on delete no action).
- `business_id, checkout_addon_id` → `public.billing_checkout_plan_addons` (on delete no action).
- Row security: on; policies: business_addons_owner_read (select), zella_mfa_required (all).

### `business_addon_requests`

Each add-ons save's idempotency key and answer. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `idempotency_key` | text | yes |  |
| `action` | text | yes |  |
| `request_hash` | text | yes |  |
| `result` | jsonb | yes |  |
| `created_by` | uuid | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(business_id, idempotency_key)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `business_addon_notices`

Records about a business's add-ons (over a seat or number limit after a stop, a downgrade stop, a pack waiting); nothing is sent.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `addon_code` | text | yes |  |
| `effective_at` | timestamp with time zone |  |  |
| `detail` | jsonb | yes | '{}' |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `resolved_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `price_change_notices`

A notice per business whose locked price changes when a price list is published to everyone. Records only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `from_version` | text |  |  |
| `to_version` | text | yes |  |
| `plan_id` | uuid |  |  |
| `tier` | text | yes |  |
| `billing_interval` | text | yes |  |
| `old_price_minor` | bigint | yes |  |
| `new_price_minor` | bigint | yes |  |
| `currency` | text | yes | 'USD' |
| `notice_recorded_at` | timestamp with time zone | yes | now() |
| `hold_until` | timestamp with time zone | yes |  |
| `effective_at` | timestamp with time zone | yes |  |
| `status` | text | yes | 'scheduled' |
| `cancelled_reason` | text |  |  |

- Primary key: `id`.
- Unique: `(business_id, to_version)`.
- `business_id` → `public.businesses` (on delete cascade).
- `from_version` → `public.pricing_catalog_versions` (on delete no action).
- `business_id, plan_id` → `public.business_plans` (on delete set null).
- `to_version` → `public.pricing_catalog_versions` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `billing_periods`

One row per business per monthly allowance period (yearly plans too); usage is serialised on it.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `subscription_id` | uuid |  |  |
| `business_plan_id` | uuid | yes |  |
| `period_start` | timestamp with time zone | yes |  |
| `period_end` | timestamp with time zone | yes |  |
| `is_trial` | boolean | yes | false |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(business_id, period_start)`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_plan_id` → `public.business_plans` (on delete no action).
- `business_id, business_plan_id` → `public.business_plans` (on delete no action).
- `subscription_id` → `public.subscriptions` (on delete set null).
- `business_id, subscription_id` → `public.subscriptions` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_business_addons_on_period`.

### `allowance_buckets`

Current balances per period: rolled-over minutes, plan, packs and the 5% buffer for appointment messages.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `period_id` | uuid | yes |  |
| `resource` | text | yes |  |
| `kind` | text | yes |  |
| `pack_purchase_id` | uuid |  |  |
| `granted` | numeric(14,4) | yes |  |
| `used` | numeric(14,4) | yes | 0 |
| `expires_at` | timestamp with time zone | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `pack_purchase_id` → `public.pack_purchases` (on delete no action).
- `business_id, pack_purchase_id` → `public.pack_purchases` (on delete no action).
- `period_id` → `public.billing_periods` (on delete cascade).
- `business_id, period_id` → `public.billing_periods` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_email_reserve`.

### `pack_purchases`

Packs added to a business (step 2: admin grants only, with a reason; purchases come with payments).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `pack_code` | text | yes |  |
| `resource` | text | yes |  |
| `quantity` | integer | yes |  |
| `price_cents` | bigint | yes |  |
| `currency` | text | yes | 'USD' |
| `status` | text | yes |  |
| `source` | text | yes |  |
| `reason` | text | yes |  |
| `period_id` | uuid | yes |  |
| `idempotency_key` | text | yes |  |
| `created_by` | uuid |  |  |
| `purchased_at` | timestamp with time zone | yes | now() |
| `stripe_payment_intent` | text |  |  |
| `failure_reason` | text |  |  |
| `settled_at` | timestamp with time zone |  |  |
| `reopen_expires_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Unique: `(business_id, idempotency_key)`.
- `business_id` → `public.businesses` (on delete cascade).
- `pack_code` → `public.billing_pack_catalog` (on delete no action).
- `period_id` → `public.billing_periods` (on delete no action).
- `business_id, period_id` → `public.billing_periods` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_billing_email_pack`.

### `usage_charges`

Every subtraction from (or return to) a balance, once per idempotency key.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `period_id` | uuid | yes |  |
| `resource` | text | yes |  |
| `idempotency_key` | text | yes |  |
| `quantity` | numeric(14,4) | yes |  |
| `allocations` | jsonb | yes | '[]' |
| `over_quantity` | numeric(14,4) | yes | 0 |
| `source_kind` | text | yes |  |
| `source_id` | uuid |  |  |
| `message_kind` | text |  |  |
| `occurred_at` | timestamp with time zone | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(idempotency_key)`.
- `business_id` → `public.businesses` (on delete cascade).
- `period_id` → `public.billing_periods` (on delete no action).
- `business_id, period_id` → `public.billing_periods` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_billing_reload`, `zella_usage_charges_immutable`.

### `auto_reload_settings`

The business owner's auto-reload choice (stored; reloads need payments).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `resource` | text | yes |  |
| `enabled` | boolean | yes | false |
| `threshold` | integer | yes |  |
| `pack_code` | text | yes |  |
| `monthly_cap_cents` | bigint | yes |  |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id, resource`.
- `business_id` → `public.businesses` (on delete cascade).
- `pack_code` → `public.billing_pack_catalog` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `subscriptions`

A business's subscription and its state.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `plan_id` | uuid |  |  |
| `status` | text | yes | 'trial' |
| `billing_interval` | text | yes | 'monthly' |
| `provider` | text |  |  |
| `external_subscription_id` | text |  |  |
| `trial_start_at` | timestamp with time zone |  |  |
| `trial_end_at` | timestamp with time zone |  |  |
| `current_period_start` | timestamp with time zone |  |  |
| `current_period_end` | timestamp with time zone |  |  |
| `cancelled_at` | timestamp with time zone |  |  |
| `expired_at` | timestamp with time zone |  |  |
| `grace_period_end_at` | timestamp with time zone |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `status_changed_at` | timestamp with time zone | yes | now() |
| `past_due_since` | timestamp with time zone |  |  |
| `trial_notice_days` | integer[] | yes | '{}'::integer[] |
| `billing_event_at` | timestamp with time zone |  |  |
| `desired_cancel_at_period_end` | boolean |  |  |
| `cancel_version` | integer | yes | 0 |
| `desired_autopay` | boolean |  |  |
| `autopay_version` | integer | yes | 0 |
| `card_checked_pm` | text |  |  |
| `card_checked_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Unique: `(business_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `plan_id` → `public.plans` (on delete restrict).
- Row security: on; policies: business members can view subscriptions (select), zella_mfa_required (all).
- Triggers: `zella_billing_email_subscription`, `zella_billing_mode_new_subscription`, `zella_billing_subscription_linked`, `zella_offer_subscription_trg`, `zella_signup_addons_ended`, `zella_subscription_after_trg`, `zella_subscription_before_trg`.

### `payments`

Payments reported by the payment provider (no card data).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `subscription_id` | uuid |  |  |
| `amount` | numeric | yes |  |
| `currency` | text | yes | 'USD' |
| `status` | text | yes | 'pending' |
| `provider` | text |  |  |
| `external_payment_id` | text |  |  |
| `payment_method` | text |  |  |
| `failure_reason` | text |  |  |
| `paid_at` | timestamp with time zone |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `amount_minor` | bigint |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `subscription_id` → `public.subscriptions` (on delete set null).
- `business_id, subscription_id` → `public.subscriptions` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_offer_payment_trg`, `zella_signup_addons_refunded`.

### `billing_events`

Payment provider webhook events, applied once and in order.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `provider` | text | yes |  |
| `external_event_id` | text | yes |  |
| `type` | text | yes |  |
| `business_id` | uuid |  |  |
| `subscription_id` | uuid |  |  |
| `data` | jsonb | yes | '{}' |
| `status` | text | yes | 'processed' |
| `error` | text |  |  |
| `received_at` | timestamp with time zone | yes | now() |
| `args` | jsonb |  |  |
| `event_created_at` | timestamp with time zone |  |  |
| `attempts` | integer | yes | 0 |
| `next_attempt_at` | timestamp with time zone |  |  |
| `processed_at` | timestamp with time zone |  |  |
| `pipeline` | text |  |  |
| `livemode` | boolean |  |  |
| `object_type` | text |  |  |
| `object_id` | text |  |  |
| `ordering_key` | text |  |  |
| `payload` | jsonb |  |  |

- Primary key: `id`.
- Unique: `(provider, external_event_id)`.
- `business_id, subscription_id` → `public.subscriptions` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).

### `billing_stripe_links`

Zella Voice's own map from each Stripe id it created (customer, price, session, subscription, invoice, payment) to the business; the binding check reads only this. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `stripe_id` | text | yes |  |
| `kind` | text | yes |  |
| `business_id` | uuid | yes |  |
| `livemode` | boolean | yes |  |
| `local_kind` | text |  |  |
| `local_id` | uuid |  |  |
| `expected_amount_minor` | bigint |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `stripe_id`.
- `business_id` → `public.businesses` (on delete restrict).
- Row security: on; policies: zella_mfa_required (all).

### `billing_outbox`

Commands to Stripe, each with its stored body and Idempotency-Key, sent by the billing worker (pending, sending, sent, retry, held). Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `idempotency_key` | text | yes |  |
| `method` | text | yes |  |
| `path` | text | yes |  |
| `body` | jsonb | yes | '{}' |
| `local_kind` | text |  |  |
| `local_id` | uuid |  |  |
| `status` | text | yes | 'pending' |
| `attempts` | integer | yes | 0 |
| `first_sent_at` | timestamp with time zone |  |  |
| `lease_until` | timestamp with time zone |  |  |
| `next_attempt_at` | timestamp with time zone | yes | now() |
| `stripe_id` | text |  |  |
| `response` | jsonb |  |  |
| `error` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(idempotency_key)`.
- `business_id` → `public.businesses` (on delete restrict).
- Row security: on; policies: zella_mfa_required (all).

### `payment_stop_tables`

The list of every table holding a business's rows, each marked guarded (writes refused while the business is stopped for payment) or not, with the reason, for the payment stop write guard (sql/zella_payment_stop_writes.sql, built, not applied); the list itself holds no business's data. On production it lists one table, zella_sms_stop_line_days, marked not guarded: that table does hold each business's rows (business_id, keyed hashes of numbers), but only server functions write it.

| Column | Type | Required | Default |
|---|---|---|---|
| `table_name` | text | yes |  |
| `guarded` | boolean | yes |  |
| `why` | text | yes |  |

- Primary key: `table_name`.
- Row security: on; policies: zella_mfa_required (all).

### `billing_quarantine`

Stripe events that failed the binding check or stayed unresolved: nothing granted until a person decides. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `event_id` | uuid |  |  |
| `business_id` | uuid |  |  |
| `reason` | text | yes |  |
| `detail` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |
| `resolved_at` | timestamp with time zone |  |  |
| `resolved_by` | uuid |  |  |
| `resolution` | text |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete restrict).
- `event_id` → `public.billing_events` (on delete restrict).
- `event_id, business_id` → `public.billing_events` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `billing_invoices`

Every Stripe invoice of a business, recorded from the object fetched from Stripe: status, totals in cents, lines, links. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `stripe_invoice_id` | text | yes |  |
| `stripe_subscription_id` | text |  |  |
| `kind` | text | yes | 'other' |
| `status` | text | yes |  |
| `billing_reason` | text |  |  |
| `number` | text |  |  |
| `currency` | text | yes | 'usd' |
| `total_minor` | bigint | yes | 0 |
| `amount_due_minor` | bigint | yes | 0 |
| `amount_paid_minor` | bigint | yes | 0 |
| `period_start` | timestamp with time zone |  |  |
| `period_end` | timestamp with time zone |  |  |
| `hosted_invoice_url` | text |  |  |
| `invoice_pdf` | text |  |  |
| `payment_intent` | text |  |  |
| `lines` | jsonb | yes | '[]' |
| `livemode` | boolean | yes |  |
| `stripe_created_at` | timestamp with time zone |  |  |
| `finalized_at` | timestamp with time zone |  |  |
| `paid_at` | timestamp with time zone |  |  |
| `voided_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(stripe_invoice_id)`.
- `business_id` → `public.businesses` (on delete restrict).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_billing_email_invoice`, `zella_extra_line_invoice`.

### `ledger_operation_keys`

One row per money operation posted to the ledger (invoice:, payment:, refund: ...), so none is posted twice. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `operation_key` | text | yes |  |
| `business_id` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `operation_key`.
- `business_id` → `public.businesses` (on delete restrict).
- Row security: on; policies: zella_mfa_required (all).

### `billing_owner_requests`

The owner's request keys for billing changes made from the CRM (Auto pay today): one row per operation and key with the value asked, so a double submit changes nothing and the same key with another value is refused. Server only (RLS on, no policies).

| Column | Type | Required | Default |
|---|---|---|---|
| `operation` | text | yes |  |
| `idempotency_key` | text | yes |  |
| `business_id` | uuid | yes |  |
| `value` | jsonb | yes |  |
| `user_id` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `operation, idempotency_key`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `billing_payment_consents`

The owner's agreement before each payment (the required I agree box): who, when, which business and payment, the exact words shown and their sha256, the terms version, the amount today, whether it recurs and the recurring amount, the add ons covered, and for Pay now when it went with the payment to Stripe (submitted_at: only that agreement buys add ons). One row per agreement: unique on the payment kind, the payment, the sha256 of the words and the exact add ons (codes, keys, prices), so two selections with the same total are two agreements. payment_intent: the PaymentIntent a Pay now press confirms; a paid invoice's add ons come only from the agreement submitted with the intent that paid it. Written only by the owner payment functions after rebuilding the words from server figures; read by the business's active owner; no client writes.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `created_at` | timestamp with time zone | yes | now() |
| `user_id` | uuid |  |  |
| `business_id` | uuid | yes |  |
| `payment_kind` | text | yes |  |
| `payment_id` | uuid | yes |  |
| `consent_text` | text | yes |  |
| `consent_sha256` | text | yes |  |
| `terms_version` | text | yes |  |
| `amount_today_minor` | bigint | yes |  |
| `currency` | text | yes | 'usd' |
| `recurring` | boolean | yes |  |
| `recurring_amount_minor` | bigint |  |  |
| `addons` | jsonb | yes | '[]' |
| `submitted_at` | timestamp with time zone |  |  |
| `payment_intent` | text |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete restrict).
- Row security: on; policies: billing_payment_consents_owner_read (select), zella_mfa_required (all).

### `billing_checkout_addons`

The add on packs chosen for an onboarding checkout, at the catalogue price when it started; lines of the same Checkout Session, granted once from that checkout's verified first invoice. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `checkout_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `pack_code` | text | yes |  |
| `resource` | text | yes |  |
| `quantity` | integer | yes |  |
| `price_cents` | bigint | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(checkout_id, pack_code)`.
- `business_id` → `public.businesses` (on delete restrict).
- `checkout_id` → `public.billing_checkouts` (on delete restrict).
- `checkout_id, business_id` → `public.billing_checkouts` (on delete no action).
- `pack_code` → `public.billing_pack_catalog` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `billing_checkout_holds`

A billing-api request's 15-minute hold on a business's preparing Stripe Checkout (sha256 of the token only), so the release and the sweep keep a checkout a live request still uses (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `token_hash` | text | yes |  |
| `business_id` | uuid | yes |  |
| `created_at` | timestamp with time zone | yes | now() |
| `expires_at` | timestamp with time zone | yes |  |
| `checkout_id` | uuid |  |  |

- Primary key: `token_hash`.
- `business_id, checkout_id` → `public.billing_checkouts` (on delete cascade).
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `auto_reload_cap_overrides`

A Zella Voice owner's highest auto reload monthly limit for one business, with the reason and who set it; otherwise the plan's limit applies (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `max_cap_cents` | bigint | yes |  |
| `reason` | text | yes |  |
| `set_by` | uuid | yes |  |
| `set_at` | timestamp with time zone | yes | now() |
| `set_by_kind` | text | yes | 'zella_voice' |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `billing_checkouts`

One Stripe Checkout attempt for a business's first payment or trial: the plan version, the amount from the plan, the session and its link; one open at a time. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `business_plan_id` | uuid | yes |  |
| `mode` | text | yes |  |
| `status` | text | yes | 'preparing' |
| `first_amount_minor` | bigint | yes |  |
| `setup_fee_minor` | bigint | yes |  |
| `trial_end_at` | timestamp with time zone |  |  |
| `idempotency_key` | text | yes |  |
| `stripe_session_id` | text |  |  |
| `stripe_subscription_id` | text |  |  |
| `url` | text |  |  |
| `expires_at` | timestamp with time zone |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `ui_mode` | text |  |  |
| `desired_autopay` | boolean |  |  |
| `selection_key` | text |  |  |

- Primary key: `id`.
- Unique: `(business_id, idempotency_key)`.
- `business_id` → `public.businesses` (on delete restrict).
- `business_plan_id` → `public.business_plans` (on delete restrict).
- `business_id, business_plan_id` → `public.business_plans` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_billing_checkout_autopay`, `zella_signup_checkout_paid`.

### `billing_refunds`

Refund requests and refunds: the payment, the kind (guarantee, setup fee, pack, yearly, error, made outside Zella Voice), the reserved amount in cents, the Zella Voice owner's decision and the Stripe refund. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `payment_id` | uuid | yes |  |
| `kind` | text | yes |  |
| `amount_minor` | bigint | yes |  |
| `status` | text | yes | 'requested' |
| `reason` | text |  |  |
| `idempotency_key` | text |  |  |
| `requested_by` | uuid |  |  |
| `decided_by` | uuid |  |  |
| `decision_reason` | text |  |  |
| `stripe_refund_id` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `decided_at` | timestamp with time zone |  |  |
| `settled_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Unique: `(business_id, idempotency_key)`.
- Unique: `(stripe_refund_id)`.
- `business_id` → `public.businesses` (on delete restrict).
- `payment_id` → `public.payments` (on delete restrict).
- `business_id, payment_id` → `public.payments` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_signup_refund_settled`.

### `billing_disputes`

Chargebacks from Stripe: the payment, amount in cents, reason, respond by date and outcome (open, won, lost); the account is suspended while one is open. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `payment_id` | uuid | yes |  |
| `stripe_dispute_id` | text | yes |  |
| `amount_minor` | bigint | yes |  |
| `reason` | text |  |  |
| `stripe_status` | text |  |  |
| `outcome` | text | yes | 'open' |
| `respond_by` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `closed_at` | timestamp with time zone |  |  |
| `settled_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Unique: `(stripe_dispute_id)`.
- `business_id` → `public.businesses` (on delete restrict).
- `payment_id` → `public.payments` (on delete restrict).
- `business_id, payment_id` → `public.payments` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `billing_email_intents`

Billing notices decided by the database (invoice, paid, failed, paused, renewal coming ...), one per business object, before the billing worker renders them into the platform outbox. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `code` | text | yes |  |
| `dedupe_key` | text | yes |  |
| `data` | jsonb | yes | '{}' |
| `status` | text | yes | 'pending' |
| `error` | text |  |  |
| `claimed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `queued_at` | timestamp with time zone |  |  |
| `people` | jsonb |  |  |

- Primary key: `id`.
- Unique: `(dedupe_key)`.
- `business_id` → `public.businesses` (on delete restrict).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_document_email`.

### `billing_reconcile_runs`

Each reconciliation run (Stripe objects against our rows, or the ledger balance): how many were checked and every difference found. Nothing is corrected automatically. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `kind` | text | yes |  |
| `checked` | integer | yes | 0 |
| `mismatches` | jsonb | yes | '[]' |
| `scanned_until` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Row security: on; policies: zella_mfa_required (all).

### `billing_plan_changes`

Upgrades and downgrades through Stripe: from and to plan version, Stripe's previewed prorated amount and its proration time, the owner's confirmation, the schedule for a downgrade. One open per subscription. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `subscription_id` | uuid | yes |  |
| `from_plan_id` | uuid | yes |  |
| `to_plan_id` | uuid |  |  |
| `direction` | text | yes |  |
| `status` | text | yes | 'preparing' |
| `proration_date` | bigint |  |  |
| `preview_total_minor` | bigint |  |  |
| `preview_expires_at` | timestamp with time zone |  |  |
| `stripe_invoice_id` | text |  |  |
| `stripe_schedule_id` | text |  |  |
| `release_error` | text |  |  |
| `reason` | text | yes |  |
| `created_by` | uuid |  |  |
| `confirmed_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `to_tier` | text |  |  |
| `to_interval` | text |  |  |
| `to_values` | jsonb |  |  |
| `catalog_version` | text |  |  |
| `to_price_cents` | bigint |  |  |
| `to_stripe_price` | text |  |  |
| `origin` | text | yes | 'admin' |
| `restore_plan_id` | uuid |  |  |
| `verification_id` | uuid |  |  |
| `link_sent_at` | timestamp with time zone |  |  |
| `link_sent_by` | uuid |  |  |
| `links_sent` | integer | yes | 0 |
| `stripe_phase` | jsonb |  |  |
| `failure_reason` | text |  |  |

- Primary key: `id`.
- Unique: `(id, business_id)`.
- `business_id` → `public.businesses` (on delete restrict).
- `from_plan_id` → `public.business_plans` (on delete restrict).
- `business_id, from_plan_id` → `public.business_plans` (on delete no action).
- `restore_plan_id` → `public.business_plans` (on delete restrict).
- `business_id, restore_plan_id` → `public.business_plans` (on delete no action).
- `subscription_id` → `public.subscriptions` (on delete restrict).
- `business_id, subscription_id` → `public.subscriptions` (on delete no action).
- `to_plan_id` → `public.business_plans` (on delete restrict).
- `business_id, to_plan_id` → `public.business_plans` (on delete no action).
- `business_id, verification_id` → `public.plan_change_verifications` (on delete restrict).
- Row security: on; policies: zella_mfa_required (all).

### `plan_change_verifications`

A phone plan change's check that the caller is the business owner: name confirmed, a 6-digit code (hashed, never readable) sent to the owner's email or phone on file, 10 minutes, 3 tries (sql/zella_owner_plan_change.sql; server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `owner_user_id` | uuid | yes |  |
| `admin_user_id` | uuid | yes |  |
| `channel` | text | yes |  |
| `destination_masked` | text | yes |  |
| `name_confirmed` | boolean | yes |  |
| `code_hash` | text | yes |  |
| `expires_at` | timestamp with time zone | yes |  |
| `tries` | integer | yes | 0 |
| `status` | text | yes | 'sent' |
| `verified_at` | timestamp with time zone |  |  |
| `used_at` | timestamp with time zone |  |  |
| `change_id` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(id, business_id)`.
- `business_id` → `public.businesses` (on delete restrict).
- `business_id, change_id` → `public.billing_plan_changes` (on delete restrict).
- Row security: on; policies: zella_mfa_required (all).

### `money_ledger`

Double entry money ledger in cents: each operation's lines sum to zero. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | bigint | yes |  |
| `business_id` | uuid |  |  |
| `operation_key` | text | yes |  |
| `account` | text | yes |  |
| `amount_minor` | bigint | yes |  |
| `currency` | text | yes | 'usd' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete restrict).
- `operation_key` → `public.ledger_operation_keys` (on delete restrict).
- `business_id, operation_key` → `public.ledger_operation_keys` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_append_only`, `zella_append_only_all`.

### `usage_records`

Append-only usage ledger (one entry per finalised call; adjustments, never edits).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `subscription_id` | uuid |  |  |
| `usage_type` | text | yes |  |
| `quantity` | numeric(12,4) | yes | 0 |
| `unit` | text |  |  |
| `period_start` | timestamp with time zone | yes |  |
| `period_end` | timestamp with time zone | yes |  |
| `source_id` | uuid |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |
| `call_id` | uuid |  |  |
| `provider_call_id` | text |  |  |
| `provider_event_id` | text |  |  |
| `idempotency_key` | text |  |  |
| `entry_kind` | text | yes | 'usage' |
| `adjusts_record_id` | uuid |  |  |
| `usage_category` | text |  |  |
| `occurred_at` | timestamp with time zone |  |  |
| `duration_seconds` | integer |  |  |
| `billable_seconds` | integer |  |  |
| `telephony_billed_seconds` | integer |  |  |
| `included_minutes_consumed` | numeric(12,4) |  |  |
| `policy` | jsonb |  |  |
| `period_source` | text |  |  |
| `status` | text | yes | 'recorded' |
| `reconciliation_status` | text | yes | 'ok' |
| `processed_by` | text |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `adjusts_record_id` → `public.usage_records` (on delete no action).
- `business_id, adjusts_record_id` → `public.usage_records` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `call_id` → `public.calls` (on delete set null).
- `business_id, call_id` → `public.calls` (on delete no action).
- `subscription_id` → `public.subscriptions` (on delete set null).
- `business_id, subscription_id` → `public.subscriptions` (on delete no action).
- Row security: on; policies: business members can view usage records (select), zella_mfa_required (all).
- Triggers: `zella_append_only`, `zella_append_only_all`, `zella_billing_usage_trg`.

### `usage_thresholds`

Usage warning levels per business.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `measure` | text | yes |  |
| `value` | numeric(12,2) | yes |  |
| `event_type` | text | yes |  |
| `enabled` | boolean | yes | true |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `usage_threshold_events`

Warnings already raised, so each is raised once.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `threshold_key` | text | yes |  |
| `period_key` | text | yes |  |
| `event_type` | text | yes |  |
| `usage_minutes` | numeric(12,4) | yes |  |
| `limit_minutes` | numeric(12,4) |  |  |
| `notification_id` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `resource` | text | yes | 'minutes' |

- Primary key: `id`.
- Unique: `(business_id, threshold_key, period_key)`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, notification_id` → `public.staff_notifications` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_billing_usage_email`.

### `usage_processing_issues`

Calls and messages whose usage could not be recorded yet, retried until resolved.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `call_id` | uuid |  |  |
| `kind` | text | yes |  |
| `status` | text | yes | 'open' |
| `attempts` | integer | yes | 0 |
| `next_attempt_at` | timestamp with time zone | yes | now() |
| `last_error` | text |  |  |
| `detail` | jsonb | yes | '{}' |
| `escalated_at` | timestamp with time zone |  |  |
| `resolved_at` | timestamp with time zone |  |  |
| `resolution` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `call_id` → `public.calls` (on delete cascade).
- `business_id, call_id` → `public.calls` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `voice_pricing`

Provider unit costs used for cost estimates.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `provider` | text | yes |  |
| `component` | text | yes | 'per_minute' |
| `unit_cost` | numeric(12,6) | yes |  |
| `currency` | text | yes | 'USD' |
| `billing_increment_seconds` | integer | yes | 60 |
| `effective_from` | timestamp with time zone | yes |  |
| `note` | text |  |  |
| `created_by` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(provider, component, effective_from)`.
- Row security: on; policies: zella_mfa_required (all).

## Notifications, reports and support

### `notifications`

In-app notifications for business members.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; policies: business members can create notifications (insert), users can delete their notifications (delete), users can update their notifications (update), users can view their notifications (select), zella_mfa_required (all).
- Triggers: `zella_partition_id_guard`.

### `notification_preferences`

What each person wants to be told about, and how.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid | yes |  |
| `notification_type` | text | yes |  |
| `email_enabled` | boolean | yes | true |
| `sms_enabled` | boolean | yes | false |
| `push_enabled` | boolean | yes | true |
| `in_app_enabled` | boolean | yes | true |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(business_id, user_id, notification_type)`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; policies: users can create notification preferences (insert), users can delete notification preferences (delete), users can update notification preferences (update), users can view notification preferences (select), zella_mfa_required (all).

### `staff_notifications`

Notifications for staff who don't sign in (by text or email).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `kind` | text | yes |  |
| `severity` | text | yes | 'info' |
| `title` | text | yes |  |
| `body` | text |  |  |
| `page_key` | text |  |  |
| `entity_id` | uuid |  |  |
| `delivery_status` | text | yes | 'pending' |
| `delivery_error` | text |  |  |
| `delivered_at` | timestamp with time zone |  |  |
| `read_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `claimed_at` | timestamp with time zone |  |  |
| `sms_status` | text |  |  |
| `sms_claimed_at` | timestamp with time zone |  |  |
| `sms_reason` | text |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: staff_notifications_select (select), zella_mfa_required (all).
- Triggers: `zella_kick_dispatch`, `zella_kick_platform_emails`, `zella_mark_staff_sms_trg`, `zella_plan_code_note`.

### `admin_alert_prefs`

Platform admin alert preferences.

| Column | Type | Required | Default |
|---|---|---|---|
| `user_id` | uuid | yes |  |
| `email_enabled` | boolean | yes | true |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `user_id`.
- Row security: on; policies: zella_mfa_required (all).

### `platform_alerts`

Platform alerts for Zella Voice staff (grouped, with resolution).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `kind` | text | yes |  |
| `severity` | text | yes | 'warning' |
| `business_id` | uuid |  |  |
| `title` | text | yes |  |
| `detail` | text |  |  |
| `meta` | jsonb | yes | '{}' |
| `dedupe_key` | text | yes | '' |
| `status` | text | yes | 'open' |
| `occurrences` | integer | yes | 1 |
| `first_seen_at` | timestamp with time zone | yes | now() |
| `last_seen_at` | timestamp with time zone | yes | now() |
| `notified_at` | timestamp with time zone |  |  |
| `acknowledged_by` | uuid |  |  |
| `acknowledged_at` | timestamp with time zone |  |  |
| `resolved_by` | uuid |  |  |
| `resolved_at` | timestamp with time zone |  |  |
| `resolution_note` | text |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: platform_alerts_admin_select (select), zella_mfa_required (all).
- Triggers: `zella_audit_admin_alert`.

### `admin_alert_email_sends`

Each alert digest emailed to the Zella Voice admins, frozen with its key until the provider answers or, with no clear answer for 20 hours, it is given up as unknown; its addresses and text are erased at either. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `alert_ids` | uuid[] | yes |  |
| `request` | jsonb |  |  |
| `status` | text | yes | 'sending' |
| `first_sent_at` | timestamp with time zone | yes | now() |
| `next_try_at` | timestamp with time zone | yes | (now() + '00:15:00'::interval) |
| `finished_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- Row security: on; policies: zella_mfa_required (all).

### `platform_alert_rules`

One rule per alert kind: on or off, severity, who is emailed, repeat interval and quiet window (server only; urgent alerts are never switched off, lowered or held back).

| Column | Type | Required | Default |
|---|---|---|---|
| `kind` | text | yes |  |
| `enabled` | boolean | yes | true |
| `severity` | text |  |  |
| `destination` | text | yes | 'bell_and_email' |
| `email_permission` | text |  |  |
| `repeat_minutes` | integer |  |  |
| `quiet_start` | time without time zone |  |  |
| `quiet_end` | time without time zone |  |  |
| `quiet_tz` | text | yes | 'America/New_York' |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `kind`.
- Row security: on; policies: zella_mfa_required (all).

### `platform_incidents`

Incidents shown on the public status page.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `title` | text | yes |  |
| `detail` | text |  |  |
| `status` | text | yes | 'open' |
| `notified_businesses` | integer | yes | 0 |
| `created_by` | uuid |  |  |
| `resolution_note` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `resolved_at` | timestamp with time zone |  |  |
| `is_public` | boolean | yes | false |
| `public_message` | text |  |  |
| `component` | text |  |  |

- Primary key: `id`.
- Row security: on; policies: platform_incidents_admin (select), platform_incidents_admin_view (select), zella_mfa_required (all).
- Triggers: `zella_audit_admin_incident`.

### `platform_incident_updates`

Progress notes on an incident (internal; owners are told only when the admin asks).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `incident_id` | uuid | yes |  |
| `body` | text | yes |  |
| `notified_businesses` | integer | yes | 0 |
| `created_by` | uuid |  |  |
| `client_ref` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `incident_id` → `public.platform_incidents` (on delete cascade).
- Row security: on; policies: platform_incident_updates_admin_view (select), zella_mfa_required (all).

### `business_report_schedules`

Which reports a business gets and when.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `kind` | text | yes | 'daily_summary' |
| `enabled` | boolean | yes | true |
| `local_hour` | integer | yes |  |
| `recipient_roles` | text[] | yes | '{owner}'[] |
| `period` | text | yes | 'yesterday' |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(business_id, kind)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_business_id_parent_trg`, `zella_payment_stop_guard`.

### `business_report_runs`

Reports produced.

| Column | Type | Required | Default |
|---|---|---|---|
| `schedule_id` | uuid | yes |  |
| `local_date` | date | yes |  |
| `status` | text | yes |  |
| `recipients` | integer | yes | 0 |
| `error` | text |  |  |
| `ran_at` | timestamp with time zone | yes | now() |
| `business_id` | uuid | yes |  |

- Primary key: `schedule_id, local_date`.
- `business_id` → `public.businesses` (on delete cascade).
- `schedule_id` → `public.business_report_schedules` (on delete cascade).
- `schedule_id, business_id` → `public.business_report_schedules` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_business_id_trg`.

### `support_tickets`

Support requests from businesses.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `created_by` | uuid |  |  |
| `subject` | text | yes |  |
| `description` | text |  |  |
| `status` | text | yes | 'open' |
| `priority` | text | yes | 'normal' |
| `category` | text |  |  |
| `assigned_to` | uuid |  |  |
| `resolved_at` | timestamp with time zone |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `first_response_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- `assigned_to` → `public.profiles` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `created_by` → `public.profiles` (on delete set null).
- Row security: on; policies: authorized managers can update support tickets (update), business members can create support tickets (insert), business members can view support tickets (select), zella_mfa_required (all), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_support_notes_guard`, `zella_support_notes_guard_new`, `zella_support_ticket_alert`.

### `support_ticket_notes`

Zella Voice admins' internal notes on support tickets (server only: the business never sees them).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `ticket_id` | uuid | yes |  |
| `author_id` | uuid |  |  |
| `body` | text | yes |  |
| `created_at` | timestamp with time zone | yes | now() |
| `moved_from_metadata` | boolean | yes | false |

- Primary key: `id`.
- `ticket_id` → `public.support_tickets` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `business_staff_notes`

Zella Voice staff's private notes about a business, kept when removed (server only: the business never sees them).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `author_id` | uuid |  |  |
| `body` | text | yes |  |
| `created_at` | timestamp with time zone | yes | now() |
| `removed_at` | timestamp with time zone |  |  |
| `removed_by` | uuid |  |  |
| `removed_reason` | text |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `business_recording_policies`

Recording on or off per business (no row means off); can't be on until a Zella Voice owner records legal approval (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `recording_on` | boolean | yes | false |
| `reason` | text | yes |  |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_payment_stop_guard`, `zella_recording_policy_guard`, `zella_recording_provider_deletion_guard`.

### `data_retention_policies`

How long each kind of data is kept, the architecture's proposal and its legal review status (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `data_class` | text | yes |  |
| `days` | integer | yes |  |
| `architecture_days` | integer | yes |  |
| `legal_status` | text | yes | 'pending_legal_review' |
| `note` | text |  |  |
| `updated_by` | uuid |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `data_class`.
- Row security: on; policies: zella_mfa_required (all).

### `retention_removed_files`

Verification files removed under retention: the document row and its outcome stay (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `document_id` | uuid | yes |  |
| `file_path` | text | yes |  |
| `run_id` | uuid |  |  |
| `removed_at` | timestamp with time zone | yes | now() |

- Primary key: `document_id`.
- Row security: on; policies: zella_mfa_required (all).

### `retention_purge_runs`

Purge runs of data past its retention period: the rows asked for, two approvals (one a Zella Voice owner), who ran it, the file paths it listed and the ones recorded as removed, and the counts (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `data_class` | text | yes |  |
| `business_id` | uuid |  |  |
| `status` | text | yes | 'requested' |
| `requested_by` | uuid | yes |  |
| `request_reason` | text | yes |  |
| `cutoff` | timestamp with time zone | yes |  |
| `items` | jsonb | yes | '[]' |
| `item_count` | integer | yes |  |
| `export_offered_at` | timestamp with time zone |  |  |
| `export_offer_note` | text |  |  |
| `owner_approved_by` | uuid |  |  |
| `owner_approved_at` | timestamp with time zone |  |  |
| `second_approved_by` | uuid |  |  |
| `second_approved_at` | timestamp with time zone |  |  |
| `executed_by` | uuid |  |  |
| `executed_at` | timestamp with time zone |  |  |
| `removed_count` | integer |  |  |
| `file_paths` | text[] | yes | '{}'[] |
| `files_removed` | integer |  |  |
| `error` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `removed_paths` | text[] | yes | '{}'[] |

- Primary key: `id`.
- `data_class` → `public.data_retention_policies` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_purge_notice`.

### `business_deletion_requests`

Owner requests to delete a business account: confirmed by a Zella Voice admin, frozen, purged 30 days later (kept after the purge).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `business_name` | text | yes |  |
| `status` | text | yes | 'requested' |
| `reason` | text | yes |  |
| `requested_by` | uuid | yes |  |
| `requested_at` | timestamp with time zone | yes | now() |
| `confirmed_by` | uuid |  |  |
| `confirmed_at` | timestamp with time zone |  |  |
| `purge_after` | timestamp with time zone |  |  |
| `cancelled_by` | uuid |  |  |
| `cancelled_at` | timestamp with time zone |  |  |
| `purged_at` | timestamp with time zone |  |  |
| `run_id` | uuid |  |  |
| `last_error` | text |  |  |
| `froze_business` | boolean | yes | false |
| `froze_suspended_at` | timestamp with time zone |  |  |

- Primary key: `id`.
- `business_id, run_id` → `public.retention_purge_runs` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_assistant_on_deletion_request_trg`, `zella_deletion_freeze_mark`.

### `provider_deletions`

Calls queued for deletion at Vapi (retention, customer erasure, account deletion); sent only while vapi_deletion_live is on.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `provider` | text | yes |  |
| `object_kind` | text | yes |  |
| `external_id` | text | yes |  |
| `business_id` | uuid |  |  |
| `reason` | text | yes |  |
| `status` | text | yes | 'queued' |
| `attempts` | integer | yes | 0 |
| `last_error` | text |  |  |
| `next_attempt_at` | timestamp with time zone | yes | now() |
| `created_at` | timestamp with time zone | yes | now() |
| `done_at` | timestamp with time zone |  |  |
| `dispatched_at` | timestamp with time zone |  |  |
| `dispatched_attempt` | integer |  |  |
| `held_at` | timestamp with time zone |  |  |
| `claim_seq` | bigint | yes | 0 |

- Primary key: `id`.
- Unique: `(provider, object_kind, external_id)`.
- `business_id` → `public.businesses` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_assistant_on_provider_deletion_trg`, `zella_provider_deletion_hold`.

### `business_assistants`

Each business's saved AI receptionist at Vapi (dedicated receptionist, D-276): what it should be, what was sent and confirmed, and its sync state; one row per business, server only (sql/zella_dedicated_receptionist.sql).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `provider` | text | yes | 'vapi' |
| `vapi_assistant_id` | text |  |  |
| `create_key` | uuid | yes | gen_random_uuid() |
| `lifecycle` | text | yes | 'wanted' |
| `sync` | text | yes | 'pending' |
| `desired_hash` | text |  |  |
| `desired_generation` | bigint | yes | 0 |
| `desired_version_id` | uuid |  |  |
| `synced_hash` | text |  |  |
| `synced_generation` | bigint | yes | 0 |
| `synced_version_id` | uuid |  |  |
| `synced_at` | timestamp with time zone |  |  |
| `synced_payload` | jsonb |  |  |
| `echo_hash` | text |  |  |
| `vapi_updated_at` | timestamp with time zone |  |  |
| `verified_at` | timestamp with time zone |  |  |
| `verify_due_at` | timestamp with time zone |  |  |
| `in_flight_generation` | bigint |  |  |
| `in_flight_operation` | text |  |  |
| `in_flight_hash` | text |  |  |
| `in_flight_version_id` | uuid |  |  |
| `in_flight_payload` | jsonb |  |  |
| `claim_token` | uuid |  |  |
| `claimed_at` | timestamp with time zone |  |  |
| `sent_at` | timestamp with time zone |  |  |
| `reconcile_reads` | smallint | yes | 0 |
| `attempts` | integer | yes | 0 |
| `next_attempt_at` | timestamp with time zone | yes | now() |
| `last_error_code` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(business_id)`.
- Unique: `(vapi_assistant_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `desired_version_id` → `public.agent_config_versions` (on delete set null).
- `business_id, desired_version_id` → `public.agent_config_versions` (on delete no action).
- `business_id, in_flight_version_id` → `public.agent_config_versions` (on delete set null).
- `synced_version_id` → `public.agent_config_versions` (on delete set null).
- `business_id, synced_version_id` → `public.agent_config_versions` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

### `business_assistant_events`

Append-only history of each saved receptionist's syncs and changes, for admins (sql/zella_dedicated_receptionist.sql; server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | bigint | yes |  |
| `business_id` | uuid | yes |  |
| `assistant_row` | uuid |  |  |
| `kind` | text | yes |  |
| `generation` | bigint |  |  |
| `hash` | text |  |  |
| `http_status` | smallint |  |  |
| `actor` | uuid |  |  |
| `detail` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_business_assistant_events_append_only_trg`, `zella_business_assistant_events_no_truncate_trg`.

### `assistant_sync_wakes`

Each wake of the assistant-sync edge function, so a burst of edits makes one call (no business data; server only; sql/zella_assistant_sync_wake.sql).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | bigint | yes |  |
| `wake_at` | timestamp with time zone | yes |  |
| `reason` | text | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Row security: on; policies: zella_mfa_required (all).

### `call_recording_optouts`

Calls whose caller asked not to be recorded (the do_not_record tool, voice-rules verified): Zella Voice keeps nothing of that call (sql/zella_recording_per_plan.sql; server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `business_id` | uuid | yes |  |
| `provider_call_id` | text | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `business_id, provider_call_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `legal_holds`

Businesses whose data must be kept whatever the retention periods say, until a Zella Voice owner releases the hold (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `reason` | text | yes |  |
| `placed_by` | uuid | yes |  |
| `placed_at` | timestamp with time zone | yes | now() |
| `released_by` | uuid |  |  |
| `released_at` | timestamp with time zone |  |  |
| `release_reason` | text |  |  |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete restrict).
- Row security: on; policies: zella_mfa_required (all).

### `number_order_attempts`

Each number purchase sent to Telnyx, recorded before it is sent (our reference, how often, the checks since), so a lost answer is looked up and never bought twice (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `order_id` | uuid | yes |  |
| `reference` | text | yes |  |
| `e164` | text | yes |  |
| `sends` | integer | yes | 1 |
| `first_sent_at` | timestamp with time zone | yes | now() |
| `last_sent_at` | timestamp with time zone | yes | now() |
| `provider_order_id` | text |  |  |
| `checks` | integer | yes | 0 |
| `absences` | integer | yes | 0 |
| `failures` | integer | yes | 0 |
| `next_check_at` | timestamp with time zone | yes |  |
| `token` | uuid |  |  |
| `lease_until` | timestamp with time zone |  |  |
| `last_error` | text |  |  |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `order_id`.
- Unique: `(reference)`.
- `order_id` → `public.number_orders` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_number_order_deletion_guard`.

### `number_orders`

Phone number purchases and releases through Telnyx and Vapi: who asked, which owner approved, the provider's answer (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `kind` | text | yes |  |
| `provider` | text | yes | 'telnyx' |
| `e164` | text | yes |  |
| `business_id` | uuid |  |  |
| `vapi_phone_number_id` | text |  |  |
| `status` | text | yes | 'requested' |
| `idempotency_key` | uuid | yes |  |
| `requested_by` | uuid | yes |  |
| `request_reason` | text | yes |  |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `decision_reason` | text |  |  |
| `provider_order_id` | text |  |  |
| `provider_number_id` | text |  |  |
| `error` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |
| `reminded_at` | timestamp with time zone |  |  |
| `assigned_number_id` | uuid |  |  |
| `assign_error` | text |  |  |
| `purpose` | text |  |  |
| `replacement` | boolean | yes | false |
| `replacement_reason` | text |  |  |

- Primary key: `id`.
- Unique: `(idempotency_key)`.
- `business_id` → `public.businesses` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_location_email`, `zella_location_email_declined`, `zella_number_order_deletion_guard`, `zella_number_release_order_lock`.

### `number_moves`

Moving a Zella Voice number between businesses: prepared with consent, approved by the owner or the partner, a 24 hour hold (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `phone_number_id` | uuid | yes |  |
| `e164` | text | yes |  |
| `from_business` | uuid | yes |  |
| `to_business` | uuid | yes |  |
| `reason` | text | yes |  |
| `consent_note` | text | yes |  |
| `consent_at` | timestamp with time zone | yes |  |
| `prepared_by` | uuid | yes |  |
| `status` | text | yes | 'prepared' |
| `decided_by` | uuid |  |  |
| `decided_at` | timestamp with time zone |  |  |
| `decision_reason` | text |  |  |
| `hold_until` | timestamp with time zone |  |  |
| `completed_by` | uuid |  |  |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `stopped_at` | timestamp with time zone |  |  |
| `stopped_by` | uuid |  |  |

- Primary key: `id`.
- `from_business` → `public.businesses` (on delete cascade).
- `phone_number_id` → `public.business_phone_numbers` (on delete cascade).
- `to_business` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_email_number_move`.

### `support_ticket_messages`

The conversation on a support ticket that the business sees: Zella Voice replies and the business's answers (never the internal notes).

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `ticket_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `author_id` | uuid |  |  |
| `author_side` | text | yes |  |
| `body` | text | yes |  |
| `client_ref` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `ticket_id` → `public.support_tickets` (on delete cascade).
- `ticket_id, business_id` → `public.support_tickets` (on delete no action).
- Row security: on; policies: business members read their ticket messages (select), zella_mfa_required (all).

## Not yet described

Add a purpose for each in `docs/generators/backend_schema.py`.

### `audit_logs_default`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_pre_partition`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; policies: business members can view audit logs (select), zella_audit_billing_roles (select), zella_audit_hide_plan_saves (select), zella_mfa_required (all).

### `audit_logs_y2026m12`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2027m01`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2027m02`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2027m03`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2027m04`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2027m05`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2027m06`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2027m07`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2027m08`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2027m09`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2027m10`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2027m11`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2027m12`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2028m01`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2028m02`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2028m03`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2028m04`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2028m05`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2028m06`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2028m07`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2028m08`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2028m09`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2028m10`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2028m11`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `audit_logs_y2028m12`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid |  |  |
| `user_id` | uuid |  |  |
| `action` | text | yes |  |
| `entity_type` | text |  |  |
| `entity_id` | uuid |  |  |
| `old_data` | jsonb |  |  |
| `new_data` | jsonb |  |  |
| `ip_address` | inet |  |  |
| `user_agent` | text |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_audit_system_actor`, `zella_client_files_erased`, `zella_client_notes_erased`, `zella_partition_id_guard`.

### `automation_runs_default`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_pre_partition`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; policies: business members can view automation runs (select), zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

### `automation_runs_y2026m12`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2027m01`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2027m02`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2027m03`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2027m04`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2027m05`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2027m06`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2027m07`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2027m08`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2027m09`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2027m10`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2027m11`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2027m12`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2028m01`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2028m02`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2028m03`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2028m04`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2028m05`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2028m06`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2028m07`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2028m08`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2028m09`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2028m10`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2028m11`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `automation_runs_y2028m12`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `automation_id` | uuid | yes |  |
| `business_id` | uuid | yes |  |
| `status` | text | yes | 'running' |
| `trigger_data` | jsonb | yes | '{}' |
| `execution_log` | jsonb | yes | '[]' |
| `error_message` | text |  |  |
| `started_at` | timestamp with time zone | yes | now() |
| `completed_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `customer_id` | uuid |  |  |
| `current_action_index` | integer | yes | 0 |
| `next_run_at` | timestamp with time zone |  |  |
| `attempt_count` | integer | yes | 0 |
| `last_action_status` | text |  |  |

- Primary key: `id, created_at`.
- `automation_id` → `public.automations` (on delete cascade).
- `automation_id, business_id` → `public.automations` (on delete no action).
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, customer_id` → `public.customers` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`, `zz_tenant_links`.

### `google_profile_candidates`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `connection_id` | uuid | yes |  |
| `account_id` | text | yes |  |
| `location_id` | text | yes |  |
| `title` | text | yes |  |
| `address_line` | text |  |  |
| `google_verified` | boolean | yes |  |
| `google_role` | text | yes |  |
| `expires_at` | timestamp with time zone | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(connection_id, location_id)`.
- `business_id, connection_id` → `public.google_profile_connections` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).

### `google_profile_connections`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `google_subject_hash` | text | yes |  |
| `google_email` | text |  |  |
| `vault_secret_name` | text |  |  |
| `scopes` | text |  |  |
| `status` | text | yes | 'connected' |
| `last_error` | text |  |  |
| `connected_by` | uuid |  |  |
| `connected_at` | timestamp with time zone | yes | now() |
| `disconnected_at` | timestamp with time zone |  |  |
| `last_disconnected_at` | timestamp with time zone |  |  |
| `sign_in_id` | uuid | yes | gen_random_uuid() |
| `sign_in_started_at` | timestamp with time zone |  |  |
| `created_at` | timestamp with time zone | yes | now() |
| `updated_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- Unique: `(business_id, id)`.
- Unique: `(business_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_google_profile_connection_gone`.

### `notifications_default`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_pre_partition`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; policies: business members can create notifications (insert), users can delete their notifications (delete), users can update their notifications (update), users can view their notifications (select), zella_mfa_required (all).

### `notifications_y2026m12`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2027m01`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2027m02`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2027m03`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2027m04`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2027m05`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2027m06`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2027m07`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2027m08`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2027m09`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2027m10`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2027m11`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2027m12`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2028m01`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2028m02`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2028m03`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2028m04`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2028m05`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2028m06`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2028m07`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2028m08`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2028m09`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2028m10`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2028m11`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `notifications_y2028m12`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `user_id` | uuid |  |  |
| `type` | text | yes |  |
| `title` | text | yes |  |
| `message` | text |  |  |
| `is_read` | boolean | yes | false |
| `action_url` | text |  |  |
| `metadata` | jsonb | yes | '{}' |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id, created_at`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_partition_id_guard`.

### `staff_invitation_admin_reasons`

No description yet.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `invitation_id` | uuid | yes |  |
| `audit_log_id` | uuid | yes |  |
| `action` | text | yes |  |
| `actor` | uuid | yes |  |
| `reason` | text | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `business_id, invitation_id` → `public.business_invitations` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).

## Functions

Most rules live here. `SD` = security definer (runs with the owner's rights, so it must check the caller
itself and has a fixed `search_path`). `anon` = callable without signing in (public links and webhooks only).
`signed in` = callable by any signed-in person; the function then checks their business and role.
Functions callable by neither are for the server key, triggers and jobs only.

### `zella_accept_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_accept_legal_document(p_document_id uuid, p_business_id uuid)` | boolean | yes | signed in |
| `zella_accept_my_invitations()` | integer | yes | signed in |
| `zella_accept_staff_invitations()` | integer | yes | signed in |
| `zella_accept_staff_invitations_v2()` | jsonb | yes | signed in |
| `zella_accept_waitlist_offer(p_entry_id uuid)` | uuid | yes | server only |

### `zella_access_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_access_cancel(p_actor uuid, p_id uuid)` | text | yes | server only |
| `zella_access_decide(p_actor uuid, p_id uuid, p_approve boolean, p_reason text)` | jsonb | yes | server only |
| `zella_access_request(p_actor uuid, p_kind text, p_target uuid, p_role text, p_permissions text[], p_reason text)` | uuid | yes | server only |
| `zella_access_requests(p_actor uuid)` | jsonb | yes | server only |

### `zella_actor_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_actor_audit(p_actor uuid, p_action text, p_entity_type text, p_entity_id uuid, p_business uuid, p_old jsonb, p_new jsonb)` | void | yes | server only |
| `zella_actor_can(p_actor uuid, p_permission text)` | boolean | yes | server only |
| `zella_actor_is_approver(p_actor uuid)` | boolean | yes | server only |
| `zella_actor_role(p_actor uuid)` | text | yes | server only |

### `zella_add_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_add_business_closure(p_business_id uuid, p_starts_on date, p_ends_on date, p_label text, p_opens time without time zone, p_closes time without time zone)` | uuid | yes | signed in |
| `zella_add_lead_note(p_customer_id uuid, p_note text)` | boolean | yes | signed in |
| `zella_add_record_note(p_id uuid, p_note text)` | boolean | yes | signed in |

### `zella_addon_*` (12)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_addon_billed_change(a business_addons, p_quantity integer)` | jsonb | yes | server only |
| `zella_addon_gone_already(r billing_outbox)` | boolean |  | server only |
| `zella_addon_items_seen(p_business_id uuid, o jsonb)` | void | yes | server only |
| `zella_addon_leaving(p_checkout_addon uuid)` | boolean | yes | server only |
| `zella_addon_paid_ahead(p_business_id uuid, p_price text)` | boolean | yes | server only |
| `zella_addon_paid_until(p_business_id uuid)` | timestamp with time zone | yes | server only |
| `zella_addon_stripe_audit(a business_addons, p_action text, p_more jsonb)` | void | yes | server only |
| `zella_addon_stripe_back(p_id uuid, p_item text)` | void | yes | server only |
| `zella_addon_stripe_next(p_business_id uuid)` | void | yes | server only |
| `zella_addon_stripe_off(p_id uuid, o jsonb)` | void | yes | server only |
| `zella_addon_stripe_price(p_checkout_addon uuid)` | text | yes | server only |
| `zella_addon_stripe_want(p_id uuid, p_want boolean, p_reason text)` | void | yes | server only |

### `zella_addons_*` (11)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_addons_check(p_catalog text, p_plan_code text, p_target jsonb, p_codes text[], p_setup boolean)` | void | yes | server only |
| `zella_addons_flag_limit(p_business_id uuid, p_code text, p_from integer, p_to integer, p_at timestamp with time zone)` | void | yes | server only |
| `zella_addons_normalize(p_items jsonb, p_min integer)` | jsonb |  | server only |
| `zella_addons_number_changes(p_changes jsonb, p_orders jsonb, p_cancelled jsonb, p_final integer)` | jsonb |  | server only |
| `zella_addons_number_live(p_business_id uuid)` | integer | yes | server only |
| `zella_addons_number_orders_sync(p_actor uuid, p_business_id uuid, p_keep integer)` | jsonb | yes | server only |
| `zella_addons_numbers(p_items jsonb)` | jsonb |  | server only |
| `zella_addons_plan(p_business_id uuid)` | business_plans | yes | server only |
| `zella_addons_quote_build(p_business_id uuid, p_lines jsonb, p_source text)` | jsonb | yes | server only |
| `zella_addons_request_numbers(p_actor uuid, p_business_id uuid, p_numbers jsonb, p_key text)` | jsonb | yes | server only |
| `zella_addons_resolve_limit(p_business_id uuid, p_code text, p_at timestamp with time zone)` | void | yes | server only |

### `zella_admin_*` (216)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_admin_access_guard()` | trigger |  | server only |
| `zella_admin_access_set(p_actor uuid, p_target uuid, p_role text, p_active boolean, p_reason text, p_can_approve boolean, p_expect_role text, p_expect_active boolean)` | jsonb | yes | server only |
| `zella_admin_acknowledge_alert(p_alert_id uuid)` | boolean | yes | signed in |
| `zella_admin_addons_quote(p_business_id uuid, p_selection jsonb)` | jsonb | yes | signed in |
| `zella_admin_agent_deliveries(p_business_id uuid, p_limit integer)` | jsonb | yes | signed in |
| `zella_admin_agent_deliveries_summary(p_business_ids uuid[])` | TABLE(business_id uuid, last_outcome text, last_at timestamp with time zone, served_7d integer, not_ready_7d integer, unknown_number_7d integer, forwarded_usage_7d integer, last_problems jsonb, last_problem_at timestamp with time zone, served_version integer, published_version integer, published_sync_status text, published_sync_error text, closed_usage_7d integer, over_call_limit_7d integer, forwarded_payment_7d integer, closed_payment_7d integer) | yes | signed in |
| `zella_admin_alert_email_begin(p_ids uuid[], p_request jsonb, p_id uuid)` | jsonb | yes | server only |
| `zella_admin_alert_email_resume()` | jsonb | yes | server only |
| `zella_admin_alert_email_unsure(p_id uuid, p_hold boolean, p_reason text, p_retry_in_minutes integer)` | text | yes | server only |
| `zella_admin_alert_rule_save(p_kind text, p_rule jsonb, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_alert_rules()` | jsonb | yes | signed in |
| `zella_admin_approvals_page(p jsonb)` | jsonb | yes | signed in |
| `zella_admin_approver_grant(p_user_id uuid, p_grant boolean, p_note text)` | jsonb | yes | signed in |
| `zella_admin_approver_status()` | jsonb | yes | server only |
| `zella_admin_assistant_settings()` | jsonb | yes | signed in |
| `zella_admin_assistant_settings_save(p jsonb)` | jsonb | yes | signed in |
| `zella_admin_assistant_test_begin(p_question text, p_source text, p_step text)` | jsonb | yes | signed in |
| `zella_admin_attention()` | jsonb | yes | signed in |
| `zella_admin_attention_by_business()` | TABLE(business_id uuid, kind text, n bigint) | yes | server only |
| `zella_admin_audit(p_action text, p_entity_type text, p_entity_id uuid, p_business_id uuid, p_old jsonb, p_new jsonb)` | void | yes | server only |
| `zella_admin_automation_detail(p_id uuid)` | jsonb | yes | signed in |
| `zella_admin_automation_overview(p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_admin_automation_set_status(p_id uuid, p_status text, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_automation_templates(p_q text, p_industry text)` | jsonb | yes | signed in |
| `zella_admin_automations(p_q text, p_status text, p_trigger text, p_business uuid, p_industry uuid, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_billing_next_bill(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_billing_next_bill_target(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_billing_payments(p_business_id uuid, p_state text, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_billing_payments_v1(p_business_id uuid, p_state text, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_billing_reader()` | boolean | yes | server only |
| `zella_admin_billing_timeline(p_business_id uuid, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_business_addons_set(p_business_id uuid, p_changes jsonb, p_reason text, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_admin_business_assistant(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_business_assistant_events(p_business_id uuid, p_before_id bigint)` | jsonb | yes | signed in |
| `zella_admin_business_assistant_requeue(p_business_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_business_automations_pause(p_business_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_business_automations_resume(p_business_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_business_billing(p_business_id uuid, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_business_billing_view(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_business_deletion_confirm(p_business_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_business_deletion_requests()` | jsonb | yes | signed in |
| `zella_admin_business_note_add(p_business_id uuid, p_body text)` | jsonb | yes | signed in |
| `zella_admin_business_note_remove(p_note_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_business_notes(p_business_id uuid, p_limit integer)` | jsonb | yes | signed in |
| `zella_admin_business_options()` | jsonb | yes | signed in |
| `zella_admin_business_pilot_set(p_business_id uuid, p_pilot boolean, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_business_pricing_page(p jsonb)` | jsonb | yes | signed in |
| `zella_admin_businesses_came_from(o text)` | text |  | signed in |
| `zella_admin_businesses_page(p jsonb)` | jsonb | yes | signed in |
| `zella_admin_call_detail(p_call_id uuid, p_with_content boolean)` | jsonb | yes | signed in |
| `zella_admin_call_usage(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_calls(p_from timestamp with time zone, p_to timestamp with time zone, p_business uuid, p_direction text, p_status text, p_outcome text, p_failed_only boolean, p_q text, p_limit integer, p_offset integer, p_filter text)` | jsonb | yes | signed in |
| `zella_admin_can(p_permission text)` | boolean | yes | signed in |
| `zella_admin_card_reminder(p_business_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_concurrent_call_reasons(p_business_id uuid, p_before timestamp with time zone, p_limit integer, p_before_id uuid)` | jsonb | yes | signed in |
| `zella_admin_contact_lookup(p_business uuid, p_query text, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_custom_plan_decide(p_id uuid, p_decision text, p_note text)` | jsonb |  | signed in |
| `zella_admin_custom_plan_decide(p_id uuid, p_decision text, p_note text, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_dedicated_receptionist_scope(p_scope jsonb, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_discount_decide(p_id uuid, p_decision text, p_note text)` | jsonb | yes | signed in |
| `zella_admin_discount_policy()` | jsonb | yes | signed in |
| `zella_admin_discount_policy_save(p jsonb)` | jsonb | yes | signed in |
| `zella_admin_discount_report()` | jsonb | yes | signed in |
| `zella_admin_dispatch_responses()` | jsonb | yes | signed in |
| `zella_admin_disputes(p_business_id uuid, p_limit integer)` | jsonb | yes | signed in |
| `zella_admin_disputes(p_limit integer)` | jsonb | yes | signed in |
| `zella_admin_document_decide(p_document_id uuid, p_decision text, p_reason text, p_checks jsonb, p_expected_status text)` | jsonb | yes | signed in |
| `zella_admin_document_link(p_document uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_documents_page(p jsonb)` | jsonb | yes | signed in |
| `zella_admin_effective_plan_price(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_email_triggers()` | jsonb | yes | signed in |
| `zella_admin_erased_notes_clear(p_confirm text)` | jsonb | yes | signed in |
| `zella_admin_erased_notes_dry_run()` | jsonb | yes | signed in |
| `zella_admin_eval_overview(p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_eval_run(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_extras_page(p_business_id uuid, p_open boolean, p_limit integer, p_offset integer, p_me uuid, p_approver boolean)` | jsonb | yes | server only |
| `zella_admin_google_profile_unlink(p_business_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_happening_now(p_limit integer)` | jsonb | yes | signed in |
| `zella_admin_help_article_archive(p_id uuid)` | jsonb | yes | signed in |
| `zella_admin_help_article_get(p_id uuid)` | jsonb | yes | signed in |
| `zella_admin_help_article_publish(p_id uuid)` | jsonb | yes | signed in |
| `zella_admin_help_article_restore(p_id uuid, p_version_id uuid)` | jsonb | yes | signed in |
| `zella_admin_help_article_save(p_id uuid, p_slug text, p_topic text, p_audience text, p_title text, p_body text, p_source_note text)` | jsonb | yes | signed in |
| `zella_admin_help_articles(p_status text, p_topic text, p_search text)` | jsonb | yes | signed in |
| `zella_admin_industry_crm(p_actor uuid, p_industry_id uuid)` | jsonb | yes | server only |
| `zella_admin_industry_dashboard_set(p_actor uuid, p_industry_id uuid, p_dashboard text, p_expected text, p_reason text)` | jsonb | yes | server only |
| `zella_admin_industry_identity_save(p_industry_id uuid, p_identity jsonb)` | jsonb | yes | signed in |
| `zella_admin_industry_part_counts(p_industry_id uuid, p_def jsonb)` | jsonb | yes | server only |
| `zella_admin_industry_part_set(p_actor uuid, p_industry_id uuid, p_part text, p_enabled boolean, p_expected_version text, p_expected_losing jsonb, p_reason text)` | jsonb | yes | server only |
| `zella_admin_industry_safety_lines(p_actor uuid, p_industry_id uuid)` | jsonb | yes | server only |
| `zella_admin_industry_safety_lines_save(p_actor uuid, p_industry_id uuid, p_lines text, p_expected_md5 text, p_reason text, p_legal_review boolean)` | jsonb | yes | server only |
| `zella_admin_industry_status_set(p_actor uuid, p_industry_id uuid, p_launch_state text, p_expected_launch_state text, p_reason text, p_legal_review boolean)` | jsonb | yes | server only |
| `zella_admin_industry_summary()` | jsonb | yes | signed in |
| `zella_admin_invitation_cancel(p_business_id uuid, p_invitation_id uuid)` | jsonb | yes | server only |
| `zella_admin_invoices(p_business_id uuid, p_status text, p_limit integer)` | jsonb | yes | signed in |
| `zella_admin_job_intent_save(p_job text, p_intended text, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_lift_sms_range_hold(p_hold_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_mask(p text)` | text |  | server only |
| `zella_admin_member_set_role(p_actor uuid, p_business uuid, p_user uuid, p_role text, p_expected text, p_reason text)` | jsonb | yes | server only |
| `zella_admin_member_set_status(p_business_id uuid, p_user_id uuid, p_status text, p_expected text, p_seen_at timestamp with time zone, p_actor uuid, p_reason text)` | jsonb | yes | server only |
| `zella_admin_message_detail(p_channel text, p_id uuid, p_with_content boolean)` | jsonb | yes | signed in |
| `zella_admin_message_retry(p_channel text, p_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_message_retry_check(p_channel text, p_id uuid)` | jsonb | yes | server only |
| `zella_admin_messages(p_channel text, p_from timestamp with time zone, p_to timestamp with time zone, p_business uuid, p_status text, p_direction text, p_kind text, p_q text, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_messaging_alerts()` | jsonb | yes | signed in |
| `zella_admin_messaging_compliance()` | jsonb | yes | signed in |
| `zella_admin_messaging_overview(p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_admin_mfa_added_trg()` | trigger | yes | server only |
| `zella_admin_mfa_guard_trg()` | trigger | yes | server only |
| `zella_admin_note_read(p_business uuid, p_view text, p_search text)` | void | yes | server only |
| `zella_admin_number_assign(p_actor uuid, p_business uuid, p_e164 text, p_vapi_id text, p_label text, p_number uuid, p_reason text, p_ip text, p_user_agent text)` | jsonb | yes | server only |
| `zella_admin_number_release(p_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_numbers(p_q text, p_status text, p_business uuid, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_offer_claims_page(p jsonb)` | jsonb | yes | signed in |
| `zella_admin_offer_code_generate(p_offer_id uuid)` | jsonb | yes | signed in |
| `zella_admin_offer_code_switch(p_offer_id uuid, p_enabled boolean, p_note text)` | jsonb | yes | signed in |
| `zella_admin_offers_page(p jsonb)` | jsonb | yes | signed in |
| `zella_admin_onboarding_change_done(p_business_id uuid, p_section text, p_note text)` | jsonb | yes | signed in |
| `zella_admin_onboarding_overview()` | jsonb | yes | signed in |
| `zella_admin_onboarding_progress(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_pack_grant(p_business_id uuid, p_pack_code text, p_reason text, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_admin_phone_plan_change_cancel(p_change_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_phone_plan_change_start(p_verification_id uuid, p_tier text)` | jsonb | yes | signed in |
| `zella_admin_plan_change_caller(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_plan_change_cancel(p_change_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_plan_change_code_check(p_verification_id uuid, p_code text)` | jsonb | yes | signed in |
| `zella_admin_plan_change_code_send(p_business_id uuid, p_owner uuid, p_channel text, p_name_confirmed boolean)` | jsonb | yes | signed in |
| `zella_admin_plan_change_preview(p_business_id uuid, p_tier text, p_interval text)` | jsonb | yes | signed in |
| `zella_admin_plan_change_send_link(p_change_id uuid)` | jsonb | yes | signed in |
| `zella_admin_plan_change_start(p_business_id uuid, p_plan_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_plan_change_waiting(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_plan_discount_set(p_business_id uuid, p_percent_bp integer, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_admin_plan_get(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_plan_pricing(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_plan_save(p_business_id uuid, p_values jsonb, p_acknowledgements jsonb, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_admin_plans_page(p jsonb)` | jsonb | yes | signed in |
| `zella_admin_platform_email_detail(p_id uuid)` | jsonb | yes | signed in |
| `zella_admin_platform_email_discard(p_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_platform_email_release(p_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_platform_emails(p_business uuid, p_status text, p_code text, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_pricing_catalog()` | jsonb | yes | signed in |
| `zella_admin_pricing_draft_create(p_note text)` | jsonb | yes | signed in |
| `zella_admin_pricing_draft_discard(p_version text)` | jsonb | yes | signed in |
| `zella_admin_pricing_draft_save(p_version text, p jsonb)` | jsonb | yes | signed in |
| `zella_admin_pricing_history()` | jsonb | yes | signed in |
| `zella_admin_pricing_publish(p_version text, p_scope text, p_scheduled_for timestamp with time zone, p_confirm text, p_review_hash text)` | jsonb | yes | signed in |
| `zella_admin_pricing_restore(p_version text, p_confirm text)` | jsonb | yes | signed in |
| `zella_admin_pricing_review(p_version text)` | jsonb | yes | signed in |
| `zella_admin_reason(p_reason text)` | text |  | server only |
| `zella_admin_refund_decide(p_refund_id uuid, p_approve boolean, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_refund_raise(p_payment_id uuid, p_amount_minor bigint, p_reason text)` | uuid | yes | signed in |
| `zella_admin_refunds(p_status text, p_limit integer)` | jsonb | yes | signed in |
| `zella_admin_require(p_permission text)` | uuid | yes | server only |
| `zella_admin_retry_usage(p_issue_id uuid)` | jsonb | yes | signed in |
| `zella_admin_role()` | text | yes | signed in |
| `zella_admin_routing_get(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_routing_missing(p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_routing_save(p_business_id uuid, p_rules jsonb, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_run_detail(p_kind text, p_id uuid)` | jsonb | yes | signed in |
| `zella_admin_run_retry(p_kind text, p_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_run_retry_check(p_kind text, p_id uuid)` | jsonb | yes | server only |
| `zella_admin_run_reviewed(p_kind text, p_id uuid, p_note text)` | jsonb | yes | signed in |
| `zella_admin_runs(p_status text, p_business uuid, p_q text, p_from timestamp with time zone, p_to timestamp with time zone, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_scheduler_health()` | jsonb | yes | signed in |
| `zella_admin_sender_setting_save(p_actor uuid, p_key text, p_value text, p_reason text)` | jsonb | yes | server only |
| `zella_admin_set_auto_reload_cap_max(p_business_id uuid, p_max_cents bigint, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_set_concurrent_calls(p_business_id uuid, p_limit integer, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_set_knowledge_words(p_business_id uuid, p_limit integer, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_set_texting_registration(p_business uuid, p_status text, p_reason text, p_provider_reference text, p_rejection_reason text)` | jsonb | yes | signed in |
| `zella_admin_setup_resume(p_ids uuid[])` | jsonb | yes | signed in |
| `zella_admin_setup_save_addons(p_business_id uuid, p_addons jsonb, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_admin_setup_state(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_signup_decide(p_id uuid, p_decision text, p_reason text, p_changes jsonb, p_ai_model text)` | jsonb | yes | signed in |
| `zella_admin_signup_draft_contact(p_id uuid)` | jsonb | yes | signed in |
| `zella_admin_signup_draft_finish_link(p_id uuid)` | jsonb | yes | signed in |
| `zella_admin_signup_draft_get(p_id uuid)` | jsonb | yes | signed in |
| `zella_admin_signup_draft_remove(p_id uuid, p_reason text, p_version timestamp with time zone)` | jsonb | yes | signed in |
| `zella_admin_signup_draft_row(a signup_applications)` | jsonb | yes | server only |
| `zella_admin_signup_draft_save(p_id uuid, p_step text, p_data jsonb, p_version timestamp with time zone)` | jsonb | yes | signed in |
| `zella_admin_signup_drafts(p_filter text, p_search text, p_limit integer)` | jsonb | yes | signed in |
| `zella_admin_signup_get(p_id uuid)` | jsonb | yes | signed in |
| `zella_admin_signup_list(p_filter text, p_after text, p_limit integer)` | jsonb | yes | signed in |
| `zella_admin_signup_note_add(p_id uuid, p_body text)` | jsonb | yes | signed in |
| `zella_admin_signup_notes(p_id uuid)` | jsonb | yes | signed in |
| `zella_admin_signup_provision(p_app uuid)` | jsonb | yes | signed in |
| `zella_admin_signup_provision_retry(p_app uuid, p_step text)` | jsonb | yes | signed in |
| `zella_admin_signup_row(a signup_applications)` | jsonb | yes | server only |
| `zella_admin_signups(p_status text, p_search text, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_sms_range_holds(p_status text, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_staff_invitation_reasons(p_actor uuid, p_business uuid, p_invitation uuid)` | jsonb | yes | server only |
| `zella_admin_staff_invite(p_actor uuid, p_business uuid, p_email text, p_name text, p_role text, p_reason text)` | jsonb | yes | server only |
| `zella_admin_staff_invite_cancel(p_actor uuid, p_business uuid, p_invitation uuid, p_reason text)` | jsonb | yes | server only |
| `zella_admin_staff_invite_finalize(p_actor uuid, p_invitation uuid, p_auth_user uuid, p_existing_account boolean)` | text | yes | server only |
| `zella_admin_staff_invite_hold_subscription(p_business uuid)` | void | yes | server only |
| `zella_admin_staff_invite_resend(p_actor uuid, p_business uuid, p_invitation uuid, p_reason text, p_send_limits jsonb)` | jsonb | yes | server only |
| `zella_admin_staff_invite_send_step(p_actor uuid, p_invitation uuid, p_send_limits jsonb)` | text | yes | server only |
| `zella_admin_support_chat_close(p_chat_id uuid)` | jsonb | yes | signed in |
| `zella_admin_support_chat_context(p_chat_id uuid)` | jsonb | yes | signed in |
| `zella_admin_support_chat_get(p_chat_id uuid)` | jsonb | yes | signed in |
| `zella_admin_support_chat_join(p_chat_id uuid, p_take_over boolean)` | jsonb | yes | signed in |
| `zella_admin_support_chat_leave(p_chat_id uuid)` | jsonb | yes | signed in |
| `zella_admin_support_chat_post(p_chat_id uuid, p_body text, p_internal boolean)` | jsonb | yes | signed in |
| `zella_admin_support_chats(p_filter text, p_search text, p_limit integer)` | jsonb | yes | signed in |
| `zella_admin_template_create(p_key text, p_channel text, p_industry uuid, p_locale text, p_subject text, p_body text, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_template_retire(p_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_template_save(p_id uuid, p_subject text, p_body text, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_template_variables(p_key text, p_channel text)` | text[] | yes | server only |
| `zella_admin_templates(p_q text, p_channel text, p_scope text, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_texting_pause(p_business uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_texting_registrations(p_status text, p_business uuid, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_texting_request_decide(p_business uuid, p_approve boolean, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_texting_unpause(p_pause uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_ticket_reply(p_ticket uuid, p_author uuid, p_body text)` | jsonb | yes | server only |
| `zella_admin_voice_alerts()` | jsonb | yes | signed in |
| `zella_admin_voice_overview(p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_admin_weekly_reports(p_limit integer)` | jsonb | yes | signed in |

### `zella_agent_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_agent_config_changes(p_version_id uuid)` | jsonb | yes | signed in |
| `zella_agent_config_current(p_agent_id uuid)` | jsonb | yes | signed in |
| `zella_agent_routing_guard()` | trigger | yes | server only |

### `zella_ai_*` (36)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_ai_booking(p_provider_call_id text, p_business_id uuid, p_action text, p_args jsonb)` | jsonb | yes | server only |
| `zella_ai_disclosure(p_lang text)` | jsonb |  | signed in |
| `zella_ai_log_request(p_provider_call_id text, p_business_id uuid, p_kind text, p_summary text)` | jsonb | yes | server only |
| `zella_ai_manage_booking(p_provider_call_id text, p_business_id uuid, p_action text, p_args jsonb)` | jsonb | yes | server only |
| `zella_ai_model_cancel(p_actor uuid, p_id uuid)` | text | yes | server only |
| `zella_ai_model_choice_add(p_actor uuid, p_key text, p_value text, p_reason text)` | jsonb | yes | server only |
| `zella_ai_model_decide(p_actor uuid, p_id uuid, p_approve boolean, p_reason text)` | jsonb | yes | server only |
| `zella_ai_model_eval_record(p_key text, p_value text, p_passed boolean, p_cases integer, p_failed integer, p_detail text)` | uuid | yes | server only |
| `zella_ai_model_guard()` | trigger |  | server only |
| `zella_ai_model_keys()` | text[] |  | server only |
| `zella_ai_model_overview(p_actor uuid)` | jsonb | yes | server only |
| `zella_ai_model_request(p_actor uuid, p_key text, p_value text, p_reason text)` | uuid | yes | server only |
| `zella_ai_rollout_approve(p_actor uuid, p_id uuid, p_reason text)` | jsonb | yes | server only |
| `zella_ai_rollout_cancel(p_actor uuid, p_id uuid, p_reason text)` | jsonb | yes | server only |
| `zella_ai_rollout_pilot(p_actor uuid, p_id uuid, p_business uuid)` | jsonb | yes | server only |
| `zella_ai_rollout_propose(p_actor uuid, p_key text, p_value text, p_reason text)` | uuid | yes | server only |
| `zella_ai_rollout_reject(p_actor uuid, p_id uuid, p_reason text)` | jsonb | yes | server only |
| `zella_ai_rollout_report(p_id uuid, p_regression boolean, p_detail text)` | text | yes | server only |
| `zella_ai_rollout_widen(p_actor uuid, p_id uuid)` | jsonb | yes | server only |
| `zella_ai_rollouts(p_actor uuid)` | jsonb | yes | server only |
| `zella_ai_rollouts_tick()` | integer | yes | server only |
| `zella_ai_save_record(p_business_id uuid, p_type_key text, p_customer_id uuid, p_title text, p_data jsonb, p_follow_up_title text, p_follow_up_at timestamp with time zone)` | jsonb | yes | server only |
| `zella_ai_text_answers(p_business_id uuid, p_customer_id uuid)` | boolean | yes | server only |
| `zella_ai_text_claim(p_limit integer)` | jsonb | yes | server only |
| `zella_ai_text_decide(p_item_id uuid)` | jsonb | yes | server only |
| `zella_ai_text_enqueue_trg()` | trigger | yes | server only |
| `zella_ai_text_handover(p_item_id uuid, p_reason text, p_note text)` | void | yes | server only |
| `zella_ai_text_keyword_trg()` | trigger | yes | server only |
| `zella_ai_text_queue_check()` | integer | yes | server only |
| `zella_ai_text_report(p_item_id uuid, p_claim_token uuid, p_outcome jsonb)` | jsonb | yes | server only |
| `zella_ai_text_tool(p_item_id uuid, p_claim_token uuid, p_tool text, p_action text, p_args jsonb)` | jsonb | yes | server only |
| `zella_ai_texting_offer(p_business_id uuid)` | jsonb | yes | server only |
| `zella_ai_texting_state(p_business_id uuid)` | jsonb | yes | server only |
| `zella_ai_tool(p_provider_call_id text, p_business_id uuid, p_tool text, p_args jsonb, p_idempotency_key text)` | jsonb | yes | server only |
| `zella_ai_tool_log(p_business_id uuid, p_limit integer)` | jsonb | yes | signed in |
| `zella_ai_voice(p_provider_call_id text, p_business_id uuid, p_action text, p_args jsonb)` | jsonb | yes | server only |

### `zella_aiphone_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_aiphone_call_search(p_actor uuid, p_business text, p_last4 text, p_from timestamp with time zone, p_to timestamp with time zone, p_reason text, p_limit integer, p_offset integer)` | jsonb | yes | server only |
| `zella_aiphone_emergencies(p_actor uuid, p_days integer)` | jsonb | yes | server only |
| `zella_aiphone_knowledge_gaps(p_actor uuid)` | jsonb | yes | server only |
| `zella_aiphone_today(p_actor uuid)` | jsonb | yes | server only |

### `zella_apply_*` (8)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_apply_billing_event(p_event_id uuid)` | text | yes | server only |
| `zella_apply_crm_preset(p_business_id uuid)` | integer | yes | server only |
| `zella_apply_industry_automations(p_business_id uuid)` | integer | yes | server only |
| `zella_apply_industry_defaults(p_business_id uuid)` | integer | yes | signed in |
| `zella_apply_lead_rules(p_customer_id uuid)` | void | yes | server only |
| `zella_apply_payment_policy()` | integer | yes | server only |
| `zella_apply_scheduled_cancellations()` | integer | yes | server only |
| `zella_apply_waiting_billing_events(p_provider text, p_external_subscription_id text, p_external_payment_id text)` | integer | yes | server only |

### `zella_appointment_*` (16)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_appointment_after()` | trigger | yes | server only |
| `zella_appointment_before()` | trigger |  | server only |
| `zella_appointment_conflict_guard()` | trigger | yes | server only |
| `zella_appointment_holds_time(p_status text, p_state text, p_hold_expires timestamp with time zone)` | boolean |  | anon, signed in |
| `zella_appointment_link_guard_trg()` | trigger |  | server only |
| `zella_appointment_message_trg()` | trigger | yes | server only |
| `zella_appointment_moved_trg()` | trigger | yes | server only |
| `zella_appointment_new_trg()` | trigger | yes | server only |
| `zella_appointment_record_event_trg()` | trigger | yes | server only |
| `zella_appointment_record_match_trg()` | trigger | yes | server only |
| `zella_appointment_record_trg()` | trigger | yes | server only |
| `zella_appointment_source()` | trigger |  | server only |
| `zella_appointment_staff_trg()` | trigger | yes | server only |
| `zella_appointment_time_zone(p_appointment uuid)` | text | yes | server only |
| `zella_appointment_timezone_trg()`<br>Trigger: a new or moved appointment carries its business's current zone. | trigger | yes | server only |
| `zella_appointment_touches_trg()` | trigger | yes | server only |

### `zella_approval_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_approval_approver(r crm_records, p_customer_id uuid)` | uuid | yes | server only |
| `zella_approval_approvers(p_record_id uuid)` | TABLE(customer_id uuid, name text, via text) | yes | signed in |
| `zella_approval_decide(p_id uuid, p_decision text, p_method text, p_approver_customer_id uuid, p_note text, p_file_id uuid)` | jsonb | yes | signed in |
| `zella_approval_decided_trigger()` | trigger | yes | server only |
| `zella_approval_ok(p_business_id uuid, p_action text, p_entity_id uuid)` | boolean | yes | server only |
| `zella_approval_request(p_record_id uuid, p_kind text, p_title text, p_amount_minor bigint, p_currency text, p_expires_on date, p_charge_id uuid, p_note text)` | uuid | yes | signed in |
| `zella_approval_withdraw(p_id uuid, p_note text)` | boolean | yes | signed in |

### `zella_assistant_*` (30)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_assistant_backoff(p_attempts integer)` | interval |  | server only |
| `zella_assistant_config(p_business_id uuid)` | jsonb | yes | server only |
| `zella_assistant_delivery_status(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_assistant_desired(p_business_id uuid)` | jsonb | yes | server only |
| `zella_assistant_event(r business_assistants, p_kind text, p_http integer, p_detail jsonb, p_actor uuid)` | void | yes | server only |
| `zella_assistant_for_call(p_called_number text, p_vapi_phone_number_id text, p_provider_call_id text)` | jsonb | yes | server only |
| `zella_assistant_in_scope(p_business_id uuid)` | boolean | yes | server only |
| `zella_assistant_mark_dirty(p_business_id uuid, p_reason text)` | boolean | yes | server only |
| `zella_assistant_mark_wanted(p_business_id uuid)` | jsonb | yes | server only |
| `zella_assistant_model_keys()` | text[] |  | signed in |
| `zella_assistant_on_business()` | trigger | yes | server only |
| `zella_assistant_on_business_delete()` | trigger | yes | server only |
| `zella_assistant_on_deletion_request()` | trigger | yes | server only |
| `zella_assistant_on_knowledge()` | trigger | yes | server only |
| `zella_assistant_on_provider_deletion()` | trigger | yes | server only |
| `zella_assistant_on_publish()` | trigger | yes | server only |
| `zella_assistant_parts(p_business_id uuid)` | jsonb | yes | server only |
| `zella_assistant_queue_deletion(p_row uuid)` | void | yes | server only |
| `zella_assistant_queue_orphans(p_items jsonb)` | jsonb | yes | server only |
| `zella_assistant_raw(p_text text)` | text |  | server only |
| `zella_assistant_retire(p_business_id uuid, p_queue boolean)` | void | yes | server only |
| `zella_assistant_saved_answer(p_business_id uuid, p_provider_call_id text)` | jsonb | yes | server only |
| `zella_assistant_stopped(p_business_id uuid)` | text | yes | server only |
| `zella_assistant_sync_check(p_secret text)` | boolean | yes | server only |
| `zella_assistant_sync_claim(p_limit integer)` | jsonb | yes | server only |
| `zella_assistant_sync_dispatch(p_row uuid, p_claim uuid)` | jsonb | yes | server only |
| `zella_assistant_sync_kick(p_at timestamp with time zone)` | text | yes | server only |
| `zella_assistant_sync_result(p_row uuid, p_claim uuid, p_outcome text, p_vapi_id text, p_vapi_updated_at timestamp with time zone, p_echo_hash text, p_http_status integer, p_retry_after_s integer)` | jsonb | yes | server only |
| `zella_assistant_sync_sweep(p_limit integer)` | jsonb | yes | server only |
| `zella_assistant_sync_wake(p_at timestamp with time zone, p_reason text)` | text | yes | server only |

### `zella_audit_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_audit_admin_alert_trg()` | trigger | yes | server only |
| `zella_audit_admin_incident_trg()` | trigger | yes | server only |
| `zella_audit_by_zella(p_person text, p_action text, p_new jsonb, p_user_agent text)` | boolean |  | server only |
| `zella_audit_person(p_business uuid, p_user uuid)` | text | yes | server only |
| `zella_audit_privileged()` | trigger | yes | server only |
| `zella_audit_system_actor_trg()` | trigger | yes | server only |

### `zella_auto_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_auto_assign_callback()` | trigger | yes | server only |
| `zella_auto_assign_lead()` | trigger | yes | server only |
| `zella_auto_reload_cap_max(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_auto_reload_cap_max_for(p_business_id uuid)` | jsonb | yes | server only |
| `zella_auto_reload_save(p_business_id uuid, p_resource text, p_enabled boolean, p_threshold integer, p_pack_code text, p_monthly_cap_cents bigint)` | jsonb | yes | signed in |
| `zella_auto_reload_spent(p_business uuid, p_at timestamp with time zone)`<br>What auto reload spent in the business's own calendar month (the monthly cap). | bigint | yes | server only |

### `zella_automation_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_automation_attempts_cap_trg()` | trigger |  | server only |
| `zella_automation_bulk_mark_trg()` | trigger |  | server only |
| `zella_automation_history(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_automation_pack(p_business_id uuid, p_trigger_type text, p_name text)` | text | yes | server only |
| `zella_automation_plan_guard()` | trigger | yes | server only |
| `zella_automation_readiness()` | jsonb | yes | signed in |

### `zella_b3_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_b3_cursor(p_after jsonb, OUT t timestamp with time zone, OUT id uuid, OUT k integer)` | record |  | signed in |
| `zella_b3_like(p_query text)` | text |  | anon, signed in |
| `zella_b3_member(p_business_id uuid)` | void |  | signed in |

### `zella_billing_*` (88)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_billing_actor_role(p_user uuid, p_business uuid)` | text | yes | server only |
| `zella_billing_address_prefill(p_business_id uuid)` | jsonb | yes | server only |
| `zella_billing_autopay_consent_text(p_on boolean)` | text |  | server only |
| `zella_billing_autopay_next_command(p_business_id uuid)` | uuid | yes | server only |
| `zella_billing_balance(p_business_id uuid, p_resource text, p_at timestamp with time zone)` | jsonb | yes | server only |
| `zella_billing_bucket_rank(p_kind text, p_has_pack boolean)` | integer |  | signed in |
| `zella_billing_call_trg()` | trigger | yes | server only |
| `zella_billing_card(p_business_id uuid)` | jsonb | yes | server only |
| `zella_billing_card_checked(p_business_id uuid, p_payment_method text)` | boolean | yes | server only |
| `zella_billing_charge_call(p_call_id uuid)` | jsonb | yes | server only |
| `zella_billing_checkout_addon_amounts(p_checkout_id uuid)` | text | yes | server only |
| `zella_billing_checkout_addon_codes(p_checkout_id uuid)` | text | yes | server only |
| `zella_billing_checkout_addon_lines(p_checkout_id uuid, p_livemode boolean)` | jsonb | yes | server only |
| `zella_billing_checkout_addon_price(p_checkout_id uuid, p_product text)` | billing_outbox | yes | server only |
| `zella_billing_checkout_addons_bind(c billing_checkouts, o jsonb)` | void | yes | server only |
| `zella_billing_checkout_addons_grant(c billing_checkouts, per billing_periods)` | void | yes | server only |
| `zella_billing_checkout_autopay(p_business_id uuid, p_checkout_id uuid, p_on boolean)` | void | yes | server only |
| `zella_billing_checkout_autopay_trg()` | trigger | yes | server only |
| `zella_billing_checkout_continue(p_checkout_id uuid, p_livemode boolean)` | uuid | yes | server only |
| `zella_billing_checkout_hold(p_business_id uuid)` | text | yes | server only |
| `zella_billing_checkout_hold_bind(p_hold text, p_checkout_id uuid)` | boolean | yes | server only |
| `zella_billing_checkout_in_flight(p_business_id uuid)` | boolean | yes | server only |
| `zella_billing_checkout_next_command(p_checkout_id uuid)` | uuid | yes | server only |
| `zella_billing_checkout_release(p_checkout_id uuid, p_reason text, p_hold text)` | text | yes | server only |
| `zella_billing_checkout_session(p_business_id uuid, p_checkout_id uuid)` | jsonb | yes | server only |
| `zella_billing_checkout_sweep_preparing(p_limit integer)` | integer | yes | server only |
| `zella_billing_checkout_unhold(p_hold text)` | void | yes | server only |
| `zella_billing_checkout_use_hosted(p_checkout_id uuid)` | boolean | yes | server only |
| `zella_billing_consent_check(p_text text, p_hash text)` | void |  | server only |
| `zella_billing_consent_money(p_minor bigint)` | text |  | server only |
| `zella_billing_consent_record(p_business_id uuid, p_kind text, p_payment_id uuid, p_text text, p_hash text, p_today bigint, p_recurring boolean, p_recurring_minor bigint, p_addons jsonb)` | void | yes | server only |
| `zella_billing_consent_text(p_kind text, p_today bigint, p_autopay boolean, p_renewal bigint, p_addons_minor bigint)` | text |  | server only |
| `zella_billing_customer_email(p_business_id uuid)` | text | yes | server only |
| `zella_billing_email(p_business_id uuid, p_code text, p_object text, p_occurrence text, p_data jsonb)` | uuid | yes | server only |
| `zella_billing_email_business_trg()` | trigger | yes | server only |
| `zella_billing_email_claim(p_limit integer)` | TABLE(id uuid, business_id uuid, code text, dedupe_key text, data jsonb, recipients jsonb, mandatory boolean) | yes | server only |
| `zella_billing_email_common(p_business_id uuid)` | jsonb | yes | server only |
| `zella_billing_email_discount_trg()` | trigger | yes | server only |
| `zella_billing_email_done(p_id uuid, p_status text, p_error text)` | void | yes | server only |
| `zella_billing_email_invoice_trg()` | trigger | yes | server only |
| `zella_billing_email_pack_trg()` | trigger | yes | server only |
| `zella_billing_email_plan_trg()` | trigger | yes | server only |
| `zella_billing_email_subscription_trg()` | trigger | yes | server only |
| `zella_billing_email_sweep()` | integer | yes | server only |
| `zella_billing_evaluate_alerts(p_business_id uuid, p_resource text)` | integer | yes | server only |
| `zella_billing_events_cursor()` | bigint | yes | server only |
| `zella_billing_events_scanned(p_started bigint, p_stored integer, p_complete boolean)` | void | yes | server only |
| `zella_billing_immutable_trg()` | trigger |  | server only |
| `zella_billing_invoice_agreement(p_invoice_id uuid)` | billing_payment_consents | yes | server only |
| `zella_billing_invoice_attempts_clear(p_invoice_id uuid, p_payment_intent text, p_failed_at timestamp with time zone)` | integer | yes | server only |
| `zella_billing_ledger_check()` | jsonb | yes | server only |
| `zella_billing_maybe_reload(p_business_id uuid, p_resource text)` | uuid | yes | server only |
| `zella_billing_message_kind(p_meta jsonb)` | text |  | signed in |
| `zella_billing_message_trg()` | trigger | yes | server only |
| `zella_billing_mode_new_subscription()` | trigger | yes | server only |
| `zella_billing_next_bill_store(p_business_id uuid, p_preview jsonb)` | void | yes | server only |
| `zella_billing_nonpayment_sweep()` | jsonb | yes | server only |
| `zella_billing_open_current_periods(p_limit integer)` | integer | yes | server only |
| `zella_billing_open_period(p_business_id uuid, p_at timestamp with time zone)` | billing_periods | yes | server only |
| `zella_billing_outbox_add(p_business_id uuid, p_kind text, p_key text, p_method text, p_path text, p_body jsonb, p_local_kind text, p_local_id uuid)` | billing_outbox | yes | server only |
| `zella_billing_outbox_claim(p_limit integer, p_id uuid)` | SETOF billing_outbox | yes | server only |
| `zella_billing_outbox_result(p_id uuid, p_ok boolean, p_stripe_id text, p_response jsonb, p_error text, p_retryable boolean, p_conflict boolean, p_attempt integer)` | text | yes | server only |
| `zella_billing_overview(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_billing_overview_v1(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_billing_pack_command(p pack_purchases)` | uuid | yes | server only |
| `zella_billing_pack_next_command(p_purchase_id uuid)` | uuid | yes | server only |
| `zella_billing_pack_reopen(p_business_id uuid, p_purchase_id uuid, p_payment_intent text, p_livemode boolean, p_user_id uuid)` | jsonb | yes | server only |
| `zella_billing_pack_reopen_expire(p_purchase_id uuid)` | text | yes | server only |
| `zella_billing_period_bounds(p_business_id uuid, p_at timestamp with time zone)` | jsonb | yes | server only |
| `zella_billing_period_charges(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_billing_plan_at(p_business_id uuid, p_at timestamp with time zone)` | business_plans | yes | server only |
| `zella_billing_plan_current(p_business_id uuid)` | business_plans | yes | server only |
| `zella_billing_reconcile_due()` | boolean | yes | server only |
| `zella_billing_reconcile_objects(p_objects jsonb)` | jsonb | yes | server only |
| `zella_billing_reload_trg()` | trigger | yes | server only |
| `zella_billing_renewal_checkout_row(p_business_id uuid, p_checkout_id uuid)` | jsonb | yes | server only |
| `zella_billing_renewal_next_command(p_checkout_id uuid)` | uuid | yes | server only |
| `zella_billing_renewal_paid(e billing_events, o jsonb, l billing_stripe_links)` | text | yes | server only |
| `zella_billing_retry_charges(p_limit integer)` | integer | yes | server only |
| `zella_billing_rollover_reconcile(p_period_id uuid)` | integer | yes | server only |
| `zella_billing_settings()` | jsonb | yes | server only |
| `zella_billing_stripe_refs(p_business_id uuid, p_livemode boolean)` | jsonb | yes | server only |
| `zella_billing_subscription_linked()` | trigger | yes | server only |
| `zella_billing_terms_version()` | text |  | server only |
| `zella_billing_usage_days(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_billing_usage_email_trg()` | trigger | yes | server only |
| `zella_billing_worker_check(p_secret text)` | boolean | yes | server only |
| `zella_billing_worker_kick()` | text | yes | server only |

### `zella_book_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_book_anyway_record()` | trigger | yes | server only |
| `zella_book_anyway_set(p_business uuid, p_on boolean, p_reason text)` | jsonb | yes | signed in |
| `zella_book_anyway_trg()` | trigger | yes | server only |
| `zella_book_anyway_uses(p_business uuid, p_limit integer)` | jsonb | yes | signed in |
| `zella_book_appointment(p_business_id uuid, p_customer_id uuid, p_title text, p_start timestamp with time zone, p_duration_minutes integer, p_staff_id uuid, p_party_size integer, p_notes text)` | uuid | yes | signed in |
| `zella_book_appointment(p_business_id uuid, p_customer_id uuid, p_title text, p_start timestamp with time zone, p_duration_minutes integer, p_staff_id uuid, p_party_size integer, p_notes text, p_metadata jsonb)` | uuid | yes | server only |

### `zella_booking_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_booking_buffer(p_business_id uuid)` | integer | yes | server only |
| `zella_booking_choices(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_duration integer, p_window integer, p_limit integer)` | TABLE(slot_start timestamp with time zone) | yes | server only |
| `zella_booking_lock(p_business_id uuid)` | void | yes | server only |
| `zella_booking_messages_withdrawn_trg()` | trigger | yes | server only |
| `zella_booking_rules(p_business_id uuid)` | jsonb | yes | server only |
| `zella_booking_rules_save(p_business_id uuid, p_rules jsonb, p_state text)` | jsonb | yes | signed in |

### `zella_brain_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_brain_closures(p_business_id uuid, p_at timestamp with time zone)` | jsonb |  | server only |
| `zella_brain_context(p_business_id uuid)` | jsonb | yes | server only |
| `zella_brain_prompt(p_business_id uuid)` | text | yes | server only |
| `zella_brain_prompt_base(p_business_id uuid)` | text | yes | server only |
| `zella_brain_run_evals(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_brain_search(p_business_id uuid, p_query text, p_limit integer)` | jsonb | yes | server only |
| `zella_brain_tool_defs()` | jsonb |  | signed in |

### `zella_business_*` (100)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_business_actuals(p_business_id uuid)` | jsonb | yes | server only |
| `zella_business_addons_extra(p_business_id uuid, p_code text)` | integer | yes | server only |
| `zella_business_addons_grant_packs(p_business_id uuid, p_period_id uuid)` | integer | yes | server only |
| `zella_business_addons_lines(p_business_id uuid)` | jsonb | yes | server only |
| `zella_business_addons_live_trg()` | trigger | yes | server only |
| `zella_business_addons_period_end(p_business_id uuid)` | timestamp with time zone | yes | server only |
| `zella_business_addons_period_trg()` | trigger | yes | server only |
| `zella_business_addons_plan_trg()` | trigger | yes | server only |
| `zella_business_addons_settle(p_business_id uuid)` | void | yes | server only |
| `zella_business_assistant_events_append_only()` | trigger |  | server only |
| `zella_business_assistant_events_no_truncate()` | trigger |  | server only |
| `zella_business_before_trigger()` | trigger |  | server only |
| `zella_business_connections(p_business_ids uuid[])` | TABLE(business_id uuid, business_state text, receptionist text, phone boolean, phone_numbers integer, vapi_linked boolean, answering boolean, last_served_at timestamp with time zone, calendar boolean, leads boolean, lead_sources text[], email text, problems integer, live boolean) | yes | signed in |
| `zella_business_currency(p_business_id uuid)` | text | yes | signed in |
| `zella_business_deletion_cancel(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_deletion_freeze_note()` | text |  | server only |
| `zella_business_deletion_purge_due()` | jsonb | yes | server only |
| `zella_business_deletion_request(p_business_id uuid, p_confirm_name text, p_reason text)` | jsonb | yes | signed in |
| `zella_business_deletion_status(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_duplicates(p_name text, p_phone text, p_website text, p_exclude uuid, p_creation_key uuid)` | jsonb | yes | server only |
| `zella_business_email(p_business uuid, p_code text, p_event text, p_data jsonb, p_people jsonb)` | uuid | yes | server only |
| `zella_business_email_actor_can(p_business_id uuid, p_actor uuid)` | boolean | yes | server only |
| `zella_business_email_disconnect(p_business_id uuid, p_actor uuid)` | jsonb | yes | server only |
| `zella_business_email_domain_begin(p_business_id uuid, p_actor uuid, p_address text)` | jsonb | yes | server only |
| `zella_business_email_domain_checked(p_business_id uuid, p_actor uuid, p_resend_domain_id text, p_provider_status text, p_records jsonb)` | jsonb | yes | server only |
| `zella_business_email_domain_drop(p_business_id uuid, p_actor uuid, p_why text, p_reason text)` | jsonb | yes | server only |
| `zella_business_email_domain_removal_done(p_id uuid, p_claim_token uuid, p_ok boolean, p_http_status integer)` | text | yes | server only |
| `zella_business_email_domain_removals_claim(p_limit integer, p_id uuid)` | jsonb | yes | server only |
| `zella_business_email_domain_remove_pending(p_business_id uuid, p_actor uuid, p_reason text)` | jsonb | yes | server only |
| `zella_business_email_domain_saved(p_business_id uuid, p_actor uuid, p_address text, p_resend_domain_id text, p_records jsonb, p_provider_status text)` | jsonb | yes | server only |
| `zella_business_email_jobs_check(p_secret text)` | boolean | yes | server only |
| `zella_business_email_kick_removals()` | text | yes | server only |
| `zella_business_email_local_day(p_business_id uuid)` | date | yes | server only |
| `zella_business_email_mailbox_can_connect(p_business_id uuid, p_actor uuid)` | boolean | yes | server only |
| `zella_business_email_mailbox_cap(p_provider text, p_type text)` | integer | yes | server only |
| `zella_business_email_mailbox_credentials(p_message_id uuid)` | jsonb | yes | server only |
| `zella_business_email_mailbox_link_issue(p_business_id uuid, p_actor uuid, p_token_hash text)` | jsonb | yes | server only |
| `zella_business_email_mailbox_link_redeem(p_token_hash text, p_actor uuid)` | jsonb | yes | server only |
| `zella_business_email_mailbox_refused(p_message_id uuid, p_reason text)` | jsonb | yes | server only |
| `zella_business_email_mailbox_saved(p_business_id uuid, p_actor uuid, p_provider text, p_account_email text, p_refresh_token text, p_mailbox_kind text)` | jsonb | yes | server only |
| `zella_business_email_paced(p_item text, p_id uuid, p_until timestamp with time zone)` | jsonb | yes | server only |
| `zella_business_email_pending_domains_run()` | jsonb | yes | server only |
| `zella_business_email_pending_since_trg()` | trigger | yes | server only |
| `zella_business_email_platform_admin(p_business_id uuid, p_actor uuid)` | boolean | yes | server only |
| `zella_business_email_records(p_records jsonb)` | jsonb |  | server only |
| `zella_business_email_sender(p_business_id uuid)` | jsonb | yes | server only |
| `zella_business_email_status(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_entitlements(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_entitlements_internal(p_business_id uuid)` | jsonb | yes | server only |
| `zella_business_for_number(p_called_number text, p_vapi_phone_number_id text, p_fallback uuid)` | uuid | yes | server only |
| `zella_business_has_main_number(p_business uuid)` | boolean | yes | server only |
| `zella_business_industry_gate()` | trigger | yes | server only |
| `zella_business_language_get(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_language_plan(p_business_id uuid)` | jsonb | yes | server only |
| `zella_business_language_save(p_business_id uuid, p_primary text, p_extras text[], p_greeting text)` | boolean | yes | signed in |
| `zella_business_lifecycle_trigger()` | trigger | yes | server only |
| `zella_business_local_now(p_business uuid, p_at timestamp with time zone, p_location uuid)` | timestamp without time zone | yes | server only |
| `zella_business_metrics(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_assigned_to uuid)` | jsonb | yes | signed in |
| `zella_business_model_effective(p_business uuid)` | text | yes | server only |
| `zella_business_model_get(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_model_save(p_business_id uuid, p_model text, p_reason text)` | jsonb | yes | signed in |
| `zella_business_moment(p_business uuid, p_local timestamp without time zone, p_location uuid)` | timestamp with time zone | yes | server only |
| `zella_business_month(p_business_id uuid, p_at timestamp with time zone, OUT month_start timestamp with time zone, OUT month_end timestamp with time zone)` | record | yes | server only |
| `zella_business_number_move_stop(p_move uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_business_number_moves(p_business uuid)` | jsonb | yes | signed in |
| `zella_business_open(p_business_id uuid, p_at timestamp with time zone)` | jsonb | yes | server only |
| `zella_business_plans_ai_texting_trg()` | trigger | yes | server only |
| `zella_business_pricing_flags(p_search text)` | TABLE(id uuid, name text, has_plan boolean, setup boolean, offer boolean, pending boolean, differs boolean) | yes | server only |
| `zella_business_pricing_summary(p_business_id uuid)` | jsonb | yes | server only |
| `zella_business_purge_email_codes()` | TABLE(code text, kind text) |  | server only |
| `zella_business_purge_execute(p_actor uuid, p_run uuid, p_confirm_name text)` | jsonb | yes | server only |
| `zella_business_purge_files(p_business uuid)` | text[] | yes | server only |
| `zella_business_purge_files_done(p_actor uuid, p_run uuid, p_removed text[], p_error text)` | jsonb | yes | server only |
| `zella_business_purge_files_resume(p_actor uuid, p_run uuid)` | text[] | yes | server only |
| `zella_business_purge_request(p_actor uuid, p_business uuid, p_offered_at timestamp with time zone, p_offer_note text, p_reason text)` | jsonb | yes | server only |
| `zella_business_purge_rows(p_business uuid)` | jsonb | yes | server only |
| `zella_business_purge_rules()` | TABLE(tbl text, rule text, code text, match text, reason text) |  | server only |
| `zella_business_purge_sending()` | TABLE(tbl text, busy text, code text, reason text) |  | server only |
| `zella_business_purge_stop(p_business uuid)` | text | yes | server only |
| `zella_business_purge_stops(p_business uuid)` | text[] | yes | server only |
| `zella_business_purge_unlisted()` | SETOF text | yes | server only |
| `zella_business_readiness(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_recording_status(p_business uuid)` | jsonb | yes | signed in |
| `zella_business_regulated(p_business uuid)` | boolean | yes | server only |
| `zella_business_request(p_business_id uuid, p_kind text, p_subject text, p_description text, p_details jsonb)` | uuid | yes | signed in |
| `zella_business_services_get(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_services_save(p_business_id uuid, p_services jsonb)` | jsonb | yes | signed in |
| `zella_business_settings(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_status_trigger()` | trigger | yes | server only |
| `zella_business_ticket_reply(p_ticket uuid, p_body text, p_ref uuid)` | jsonb | yes | signed in |
| `zella_business_time_text(p_business uuid, p_at timestamp with time zone, p_with_time boolean)` | text | yes | server only |
| `zella_business_timezone_follow_trg()`<br>Trigger: a business's coming appointments follow its new zone. | trigger | yes | server only |
| `zella_business_timezone_trg()` | trigger |  | server only |
| `zella_business_today(p_business uuid, p_location uuid)` | date | yes | server only |
| `zella_business_voice_choice(p_business_id uuid)` | jsonb | yes | server only |
| `zella_business_voice_get(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_voice_languages(p_business_id uuid)` | text[] | yes | server only |
| `zella_business_voice_save(p_business_id uuid, p_voice_id text)` | jsonb | yes | signed in |
| `zella_business_voice_unfit(p_business_id uuid)` | jsonb | yes | server only |
| `zella_business_welcome()` | trigger | yes | server only |

### `zella_calendar_*` (16)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_calendar_can_manage(p_business_id uuid)` | boolean | yes | signed in |
| `zella_calendar_changed(p_connection_id uuid)` | boolean | yes | server only |
| `zella_calendar_connect_provider(p_business_id uuid, p_provider text, p_actor uuid, p_account_email text, p_refresh_token text, p_calendar_id text)` | uuid | yes | server only |
| `zella_calendar_days(p_business_id uuid, p_from date, p_to date, p_staff_id uuid)` | jsonb | yes | signed in |
| `zella_calendar_disconnect(p_business_id uuid)` | integer | yes | signed in |
| `zella_calendar_free(p_business_id uuid, p_days date[], p_staff_id uuid)` | TABLE(staff_id uuid, staff_name text, table_id uuid, place integer, day date, free tstzmultirange) | yes | server only |
| `zella_calendar_hours(p_business_id uuid, p_days date[])` | TABLE(day date, closed boolean, opens integer, closes integer, label text) | yes | server only |
| `zella_calendar_live()` | boolean | yes | server only |
| `zella_calendar_mark_error(p_connection_id uuid, p_error text, p_fatal boolean)` | boolean | yes | server only |
| `zella_calendar_openings(p_business_id uuid, p_day date)` | jsonb | yes | signed in |
| `zella_calendar_place(p_text text)` | text |  | server only |
| `zella_calendar_range(p_business_id uuid, p_from date, p_to date, p_staff_id uuid)` | jsonb | yes | signed in |
| `zella_calendar_timezone_refresh_trg()` | trigger | yes | server only |
| `zella_calendar_waiting(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_calendar_words(p_text text, p_max integer)` | text |  | server only |
| `zella_calendar_work(p_business_id uuid, p_days date[], p_staff_id uuid)` | TABLE(staff_id uuid, staff_name text, place integer, day date, works tstzmultirange) | yes | server only |

### `zella_call_*` (41)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_call_alert_email(p_call_id uuid)` | jsonb | yes | signed in |
| `zella_call_allowance(p_business_id uuid)` | jsonb | yes | server only |
| `zella_call_answered(p_direction text, p_status text, p_ended_at timestamp with time zone, p_duration_seconds integer, p_transfer_status text, p_ai_handled boolean, p_ended_reason text, p_caller_spoke boolean, p_min_seconds integer)` | boolean |  | signed in |
| `zella_call_answered_min_seconds()` | integer | yes | signed in |
| `zella_call_attempt_begin(p_source text, p_id uuid, p_assistant_id text, p_phone_number_id text)` | jsonb | yes | server only |
| `zella_call_attempt_checked(p_attempt uuid, p_status_code integer, p_found boolean, p_complete boolean, p_provider_call_id text, p_outcome text, p_notes text)` | text | yes | server only |
| `zella_call_attempt_result(p_attempt uuid, p_outcome text, p_provider_call_id text, p_error text)` | text | yes | server only |
| `zella_call_attempts_ceiling()` | integer |  | signed in |
| `zella_call_attempts_to_check(p_limit integer)` | jsonb | yes | server only |
| `zella_call_checks_due()` | bigint | yes | server only |
| `zella_call_config()` | jsonb | yes | server only |
| `zella_call_config(p_business_id uuid, p_preferred_number text)` | jsonb | yes | server only |
| `zella_call_cost_reconcile(p_provider_call_id text, p_call jsonb)` | text | yes | server only |
| `zella_call_costs_business()` | trigger |  | server only |
| `zella_call_create_lead(p_call_id uuid, p_first_name text, p_last_name text)` | jsonb | yes | signed in |
| `zella_call_entitlement_check(p_business_id uuid)` | jsonb | yes | server only |
| `zella_call_gate(p_business_id uuid)` | jsonb | yes | server only |
| `zella_call_greeting(p_business_id uuid, p_greeting text)` | text | yes | server only |
| `zella_call_insight_queue_trg()` | trigger | yes | server only |
| `zella_call_insights_list(p_business_id uuid, p_limit integer)` | jsonb | yes | signed in |
| `zella_call_integrity_trg()` | trigger | yes | server only |
| `zella_call_mark_followed_up(p_call_id uuid)` | boolean | yes | signed in |
| `zella_call_mark_spam(p_call_id uuid, p_spam boolean)` | jsonb | yes | signed in |
| `zella_call_minutes(p_calls uuid[])` | TABLE(record_id uuid, minutes numeric) | yes | server only |
| `zella_call_opening(p_business_id uuid, p_base text)` | text | yes | server only |
| `zella_call_reconcile_waiting()` | integer | yes | server only |
| `zella_call_recording_optout(p_provider_call_id text, p_business_id uuid)` | jsonb | yes | server only |
| `zella_call_row(c calls_view)` | jsonb |  | signed in |
| `zella_call_sample_open(p_actor uuid, p_id uuid, p_reason text)` | jsonb | yes | server only |
| `zella_call_sample_verdict(p_actor uuid, p_id uuid, p_verdict text, p_note text)` | jsonb | yes | server only |
| `zella_call_samples(p_actor uuid, p_week date, p_limit integer, p_offset integer)` | jsonb | yes | server only |
| `zella_call_samples_build(p_week_start date)` | integer | yes | server only |
| `zella_call_samples_summary(p_actor uuid, p_week date)` | jsonb | yes | server only |
| `zella_call_schedule_callback(p_call_id uuid, p_preferred_at timestamp with time zone, p_summary text, p_priority text)` | uuid | yes | signed in |
| `zella_call_set_escalation(p_call_id uuid, p_flag boolean, p_reason text)` | boolean | yes | signed in |
| `zella_call_update(p_call_id uuid, p_outcome text, p_note text, p_assign_to uuid, p_unassign boolean, p_clear_outcome boolean)` | boolean | yes | signed in |
| `zella_call_usage_category(p_call calls)` | jsonb | yes | server only |
| `zella_call_usage_records(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_call_usage_status()` | jsonb | yes | server only |
| `zella_call_usage_summary(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_call_usage_totals(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | server only |

### `zella_callback_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_callback_attempts_cap_trg()` | trigger |  | server only |
| `zella_callback_call_guard()` | trigger | yes | server only |
| `zella_callback_combine_trg()` | trigger |  | server only |
| `zella_callback_key_lock(p_business_id uuid, p_number text, p_reason text, p_customer_id uuid)` | void | yes | server only |

### `zella_caller_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_caller_context(p_business_id uuid, p_phone text)` | jsonb | yes | server only |
| `zella_caller_context_base(p_business_id uuid, p_phone text)` | jsonb | yes | server only |
| `zella_caller_pending_change(p_business_id uuid, p_customer_id uuid, p_email text, p_phone text, p_provider_call_id text)` | jsonb | yes | server only |
| `zella_caller_spoke(p_call jsonb)` | boolean |  | server only |

### `zella_calls_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_calls_page(p_business_id uuid, p_filter text, p_transcripts_only boolean, p_limit integer, p_after jsonb)` | jsonb |  | signed in |
| `zella_calls_search_page(p_business_id uuid, p_filter text, p_transcripts_only boolean, p_search text, p_from timestamp with time zone, p_to timestamp with time zone, p_limit integer, p_after jsonb)` | jsonb |  | signed in |
| `zella_calls_to_callbacks()` | trigger | yes | server only |
| `zella_calls_to_reconcile(p_limit integer)` | jsonb | yes | server only |
| `zella_calls_usage_trg()` | trigger | yes | server only |

### `zella_can_*` (10)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_can_approve(p_user uuid)` | boolean | yes | server only |
| `zella_can_change_settings(p_business_id uuid)` | boolean | yes | signed in |
| `zella_can_contact(p_business_id uuid, p_customer_id uuid, p_channel text, p_purpose text)` | boolean | yes | server only |
| `zella_can_edit(p_business_id uuid)` | boolean | yes | signed in |
| `zella_can_manage(p_business_id uuid)` | boolean | yes | signed in |
| `zella_can_read_call_content(p_business_id uuid)` | boolean | yes | signed in |
| `zella_can_read_record_secrets(p_record_id uuid)` | boolean | yes | signed in |
| `zella_can_see_costs()` | boolean | yes | server only |
| `zella_can_see_record_file(p_file crm_record_files)` | boolean | yes | signed in |
| `zella_can_write_brand_asset(p_name text)` | boolean | yes | signed in |

### `zella_cancel_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_cancel_callback(p_callback_id uuid, p_reason text)` | text | yes | signed in |
| `zella_cancel_due_batch(p_limit integer)` | integer | yes | server only |
| `zella_cancel_followup_task(p_task_id uuid)` | boolean | yes | signed in |
| `zella_cancel_invitation(p_invitation_id uuid)` | void | yes | signed in |

### `zella_capability_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_capability_appointment_trg()` | trigger | yes | server only |
| `zella_capability_catalog()` | jsonb |  | anon, signed in |
| `zella_capability_on(p_business_id uuid, p_key text)` | boolean | yes | server only |

### `zella_capture_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_capture_google_lead(p_payload jsonb)` | jsonb | yes | server only |
| `zella_capture_lead(p_business_id uuid, p_first_name text, p_last_name text, p_phone text, p_email text, p_source text, p_notes text, p_answers jsonb)` | jsonb | yes | server only |
| `zella_capture_web_lead(p_public_key text, p_kind text, p_name text, p_phone text, p_email text, p_message text, p_source jsonb, p_marketing_consent boolean, p_origin text, p_ip text, p_honeypot text, p_channel text)` | jsonb | yes | server only |

### `zella_channel_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_channel_on_hold(p_business_id uuid, p_type text)` | boolean | yes | server only |
| `zella_channel_review_trg()` | trigger | yes | server only |
| `zella_channel_reviews(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_channel_supported(p_type text, p_channel text)` | boolean |  | anon, signed in |

### `zella_charge_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_charge_balance(p_charge_id uuid)` | jsonb | yes | signed in |
| `zella_charge_payment_write(p_actor uuid, p_source text, p_charge_id uuid, p_kind text, p_amount_minor bigint, p_method text, p_note text, p_idempotency_key text, p_provider_ref text)` | jsonb | yes | server only |
| `zella_charge_refresh_status(p_charge_id uuid)` | text | yes | server only |

### `zella_check_*` (17)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_check_business_moments(p_now timestamp with time zone)` | integer | yes | server only |
| `zella_check_connections()` | integer | yes | server only |
| `zella_check_customer_requests()` | integer | yes | server only |
| `zella_check_data_rights_due()` | integer | yes | server only |
| `zella_check_engine_health()` | jsonb | yes | server only |
| `zella_check_escalation_acks()` | integer | yes | server only |
| `zella_check_invitations()` | jsonb | yes | server only |
| `zella_check_kpis()` | integer | yes | server only |
| `zella_check_milestones()` | integer | yes | server only |
| `zella_check_overdue_tasks(p_limit integer)` | integer | yes | server only |
| `zella_check_renewals()` | integer | yes | server only |
| `zella_check_response_times()` | integer | yes | server only |
| `zella_check_setup_incomplete()` | integer | yes | server only |
| `zella_check_trials()` | integer | yes | server only |
| `zella_check_unassigned_work()` | integer | yes | server only |
| `zella_check_uptime()` | jsonb | yes | server only |
| `zella_check_usage_thresholds()` | integer | yes | server only |

### `zella_claim_*` (27)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_claim_admin_alert_email(p_limit integer)` | jsonb | yes | server only |
| `zella_claim_agent_syncs(p_limit integer)` | SETOF agent_config_versions | yes | server only |
| `zella_claim_calendar_pulls(p_limit integer)` | jsonb | yes | server only |
| `zella_claim_calendar_sync(p_limit integer)` | jsonb | yes | server only |
| `zella_claim_call_insights(p_limit integer)` | jsonb | yes | server only |
| `zella_claim_callback_calls(p_limit integer)` | jsonb | yes | server only |
| `zella_claim_callbacks(p_limit integer)` | jsonb | yes | server only |
| `zella_claim_events(p_limit integer)` | SETOF automation_events | yes | server only |
| `zella_claim_followup_calls(p_limit integer, p_kinds text[])` | jsonb | yes | server only |
| `zella_claim_followup_emails(p_limit integer, p_kinds text[])` | jsonb | yes | server only |
| `zella_claim_followup_emails_base(p_limit integer, p_kinds text[])` | jsonb | yes | server only |
| `zella_claim_followup_tasks(p_limit integer, p_kinds text[])` | jsonb | yes | server only |
| `zella_claim_followup_texts(p_limit integer, p_kinds text[])` | jsonb | yes | server only |
| `zella_claim_followup_texts_base(p_limit integer, p_kinds text[])` | jsonb | yes | server only |
| `zella_claim_followup_texts_enveloped(p_limit integer, p_kinds text[])` | jsonb | yes | server only |
| `zella_claim_gap_drafts(p_limit integer)` | jsonb | yes | server only |
| `zella_claim_gaps_for_suggestion(p_limit integer)` | TABLE(id uuid, business_id uuid, question text, times_asked integer) | yes | server only |
| `zella_claim_knowledge_updates(p_limit integer)` | SETOF knowledge_items | yes | server only |
| `zella_claim_notification_emails(p_limit integer)` | jsonb | yes | server only |
| `zella_claim_notifications(p_limit integer)` | SETOF staff_notifications | yes | server only |
| `zella_claim_owner_emails(p_limit integer)` | jsonb | yes | server only |
| `zella_claim_platform_alerts(p_limit integer)` | jsonb | yes | server only |
| `zella_claim_platform_emails(p_limit integer)` | SETOF platform_emails | yes | server only |
| `zella_claim_provider_checks(p_limit integer)` | jsonb | yes | server only |
| `zella_claim_reminders(p_limit integer, p_channel text)` | jsonb | yes | server only |
| `zella_claim_reminders_enveloped(p_limit integer, p_channel text)` | jsonb | yes | server only |
| `zella_claim_staff_sms(p_limit integer)` | jsonb | yes | server only |

### `zella_client_*` (11)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_client_card(p_business_id uuid, p_customer_id uuid)` | jsonb | yes | signed in |
| `zella_client_extras(p_business_id uuid, p_tz text, p_ids uuid[])` | TABLE(id uuid, next_visit jsonb, usual_staff jsonb, months text) | yes | server only |
| `zella_client_files(p_business_id uuid, p_customer_id uuid)` | jsonb | yes | signed in |
| `zella_client_files_erased()` | trigger | yes | server only |
| `zella_client_note(p_customer_id uuid, p_body text)` | jsonb | yes | signed in |
| `zella_client_note_remove(p_id uuid)` | boolean | yes | signed in |
| `zella_client_notes_erased()` | trigger | yes | server only |
| `zella_client_one(p_business_id uuid, p_customer_id uuid)` | customers | yes | server only |
| `zella_client_rows(p_business_id uuid, p_tz text, p_ids uuid[])` | TABLE(id uuid, client boolean, step text, since timestamp with time zone, visits integer, visits_year integer, first_visit timestamp with time zone, last_visit timestamp with time zone, gap_days integer, ahead boolean, birthday date, groups text[]) | yes | server only |
| `zella_client_story(p_business_id uuid, p_customer_id uuid, p_kind text, p_before jsonb, p_limit integer)` | jsonb | yes | signed in |
| `zella_client_words(p_text text, p_max integer)` | text |  | server only |

### `zella_clients_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_clients_gate(p_business_id uuid)` | text | yes | server only |
| `zella_clients_groups(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_clients_list(p_business_id uuid, p_group text, p_query text, p_source text, p_tag text, p_assigned uuid, p_sort text, p_dir text, p_after jsonb, p_limit integer)` | jsonb | yes | signed in |
| `zella_clients_page(p_business_id uuid, p_query text, p_source text, p_sort text, p_dir text, p_limit integer, p_after jsonb)` | jsonb |  | signed in |

### `zella_complete_*` (9)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_complete_agent_sync(p_version_id uuid, p_ok boolean, p_error text)` | void | yes | server only |
| `zella_complete_event(p_event_id uuid, p_ok boolean, p_error_category text, p_error text)` | text | yes | server only |
| `zella_complete_followup_task(p_task_id uuid, p_business_id uuid, p_claim_token text, p_outcome text, p_notes text, p_retry_in_minutes integer)` | text | yes | server only |
| `zella_complete_followup_task(p_task_id uuid, p_outcome text, p_notes text, p_provider_call_id text, p_call_id uuid, p_retry_in_minutes integer)` | text | yes | server only |
| `zella_complete_knowledge_update(p_item_id uuid, p_version integer, p_ok boolean, p_error text)` | text | yes | server only |
| `zella_complete_reminder(p_reminder_id uuid, p_business_id uuid, p_claim_token text, p_ok boolean, p_error text)` | text | yes | server only |
| `zella_complete_reminder(p_reminder_id uuid, p_business_id uuid, p_claim_token text, p_ok boolean, p_error text, p_retry_in_minutes integer)` | text | yes | server only |
| `zella_complete_reminder(p_reminder_id uuid, p_ok boolean, p_error text)` | text | yes | server only |
| `zella_complete_task(p_task_id uuid, p_cancel boolean)` | boolean | yes | signed in |

### `zella_config_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_config_migration_apply(p_business_id uuid)` | jsonb | yes | server only |
| `zella_config_migration_preview(p_business_id uuid)` | jsonb | yes | server only |
| `zella_config_migration_restore(p_snapshot_id uuid)` | jsonb | yes | server only |

### `zella_confirm_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_confirm_appointment_record(p_appointment_id uuid)` | jsonb | yes | signed in |
| `zella_confirm_hold(p_appointment_id uuid)` | uuid | yes | signed in |
| `zella_confirm_requested_appointment(p_appointment_id uuid, p_start timestamp with time zone, p_duration_minutes integer, p_staff_id uuid)` | uuid | yes | signed in |

### `zella_confirmation_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_confirmation_code_clean(p_text text)` | text |  | server only |
| `zella_confirmation_code_hash(p_business_id uuid, p_code text)` | text |  | server only |
| `zella_confirmation_code_issue(p_appointment_id uuid, p_business_id uuid)` | text | yes | server only |
| `zella_confirmation_code_line(p_appointment_id uuid)` | text | yes | server only |
| `zella_confirmation_code_trg()` | trigger | yes | server only |

### `zella_consent_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_consent_customer_guard()` | trigger | yes | server only |
| `zella_consent_latest(p_business_id uuid, p_customer_id uuid, p_digits text, p_email text, p_channel text, p_purpose text)` | text | yes | server only |
| `zella_consent_record(p_business_id uuid, p_customer_id uuid, p_record_id uuid, p_kind text, p_status text, p_given_by_customer_id uuid, p_scope text, p_expires_at date, p_evidence text)` | uuid | yes | signed in |
| `zella_consent_revoke(p_id uuid, p_reason text)` | void | yes | signed in |

### `zella_contact_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_contact_address_lock(p_business_id uuid, p_phone text, p_email text, p_customer_id uuid, p_alone boolean)` | void | yes | server only |
| `zella_contact_choices(p_business_id uuid, p_customer_ids uuid[], p_numbers text[])` | jsonb | yes | signed in |
| `zella_contact_class(p_channel text, p_kind text)` | text |  | server only |
| `zella_contact_key(p_business uuid, p_detail text)` | text | yes | server only |
| `zella_contact_next(p_class text, p_business uuid, p_customer uuid, p_at timestamp with time zone, p_location uuid, p_start time without time zone, p_end time without time zone)` | timestamp with time zone | yes | server only |
| `zella_contact_no_time(p_business uuid, p_customer uuid, p_entity uuid, p_what text)` | uuid | yes | server only |
| `zella_contact_window(p_class text, p_business uuid, p_customer uuid, p_at timestamp with time zone, p_location uuid, p_start time without time zone, p_end time without time zone)` | timestamp with time zone | yes | server only |

### `zella_conversation_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_conversation_erased(p_conversation_id uuid)` | boolean |  | server only |
| `zella_conversation_mark_spam(p_conversation_id uuid, p_spam boolean)` | jsonb | yes | signed in |
| `zella_conversation_touch()` | trigger | yes | server only |

### `zella_create_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_create_business_draft(p_fields jsonb)` | jsonb | yes | server only |
| `zella_create_business_draft(p_fields jsonb, p_creation_key uuid)` | jsonb | yes | server only |
| `zella_create_callback(p_business_id uuid, p_contact_number text, p_reason text, p_priority text, p_summary text, p_preferred_at timestamp with time zone, p_customer_id uuid, p_call_id uuid, p_appointment_id uuid, p_created_by text, p_automation text)` | uuid | yes | server only |
| `zella_create_charge(p_business_id uuid, p_kind text, p_amount_minor bigint, p_description text, p_customer_id uuid, p_record_id uuid, p_appointment_id uuid, p_due_on date, p_currency text, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_create_handover(p_business_id uuid, p_to_user uuid, p_note text, p_from_user uuid)` | jsonb | yes | signed in |
| `zella_create_task(p_business_id uuid, p_customer_id uuid, p_kind text, p_title text, p_body text, p_priority text, p_due_at timestamp with time zone, p_assigned_to uuid, p_source text, p_entity_id uuid)` | uuid | yes | server only |
| `zella_create_website_form(p_business_id uuid, p_name text, p_allowed_origins text[])` | text | yes | signed in |

### `zella_crm_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_crm_clean_data(p_fields jsonb, p_data jsonb, OUT cleaned jsonb, OUT unique_key text)` | record |  | server only |
| `zella_crm_on_industry()` | trigger | yes | server only |
| `zella_crm_write_record(p_actor uuid, p_source text, p_business_id uuid, p_type_key text, p_id uuid, p_title text, p_status text, p_customer_id uuid, p_assigned_to uuid, p_due_at timestamp with time zone, p_data jsonb)` | jsonb | yes | server only |

### `zella_cross_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_cross_sell_booked()` | trigger | yes | server only |
| `zella_cross_sell_completed()` | trigger | yes | server only |
| `zella_cross_sell_delete(p_business_id uuid, p_rule_id uuid)` | boolean | yes | signed in |
| `zella_cross_sell_ideas(p_industry_slug text)` | jsonb |  | signed in |
| `zella_cross_sell_list(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_cross_sell_save(p_business_id uuid, p_rule jsonb)` | uuid | yes | signed in |
| `zella_cross_sell_status()` | jsonb | yes | server only |

### `zella_customer_*` (10)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_customer_change_trg()` | trigger | yes | server only |
| `zella_customer_erased(p_customer_id uuid)` | boolean |  | server only |
| `zella_customer_lock_final(p_business_id uuid, p_customer_id uuid)` | uuid | yes | server only |
| `zella_customer_merge_keys()` | trigger | yes | server only |
| `zella_customer_merged_away(p_business_id uuid, p_customer_id uuid)` | boolean |  | server only |
| `zella_customer_pending_change_decide(p_id uuid, p_approve boolean)` | jsonb | yes | signed in |
| `zella_customer_pending_changes(p_business_id uuid, p_customer_id uuid)` | jsonb | yes | signed in |
| `zella_customer_resolve_merged(p_business_id uuid, p_customer_id uuid)` | uuid | yes | server only |
| `zella_customer_timeline(p_business_id uuid, p_customer_id uuid, p_limit integer)` | jsonb | yes | signed in |
| `zella_customer_timezone_trg()` | trigger |  | server only |

### `zella_decide_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_decide_approval(p_approval_id uuid, p_approve boolean)` | text | yes | signed in |
| `zella_decide_draft(p_draft_id uuid, p_send boolean, p_body text)` | text | yes | signed in |
| `zella_decide_time_off(p_request_id uuid, p_approve boolean)` | text | yes | signed in |

### `zella_detect_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_detect_knowledge_conflicts()` | integer | yes | server only |
| `zella_detect_repeated_questions()` | integer | yes | server only |
| `zella_detect_transfer_failures()` | integer | yes | server only |

### `zella_discount_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_discount_approval_request(p_business_id uuid, p_source text, p_plan_discount_id uuid, p_redemption_id uuid, p_percent_bp integer, p_amount_off_minor bigint, p_currency text, p_by uuid)` | discount_approvals | yes | server only |
| `zella_discount_approvals_sweep()` | jsonb | yes | server only |
| `zella_discount_daily_digest()` | jsonb | yes | server only |
| `zella_discount_policy()` | billing_discount_policy | yes | server only |

### `zella_dispatch_*` (14)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_dispatch_ai_text_replies()` | text | yes | server only |
| `zella_dispatch_assign(p_appointment_id uuid, p_staff_id uuid, p_crew uuid[])` | void | yes | signed in |
| `zella_dispatch_assistant_sync(p_task text)` | text | yes | server only |
| `zella_dispatch_board(p_business_id uuid, p_day date)` | jsonb | yes | signed in |
| `zella_dispatch_checklist(p_appointment_id uuid, p_items jsonb)` | void | yes | signed in |
| `zella_dispatch_destination_guard()` | trigger | yes | server only |
| `zella_dispatch_destination_ok(p_business_id uuid, p_customer_id uuid, p_channel text, p_to text)` | boolean | yes | server only |
| `zella_dispatch_n8n()` | jsonb | yes | server only |
| `zella_dispatch_platform_emails()` | text | yes | server only |
| `zella_dispatch_return_visit(p_appointment_id uuid, p_start timestamp with time zone, p_duration_minutes integer, p_staff_id uuid, p_reason text)` | uuid | yes | signed in |
| `zella_dispatch_signup_number()` | text | yes | server only |
| `zella_dispatch_status(p_appointment_id uuid, p_from text, p_to text, p_note text)` | void | yes | signed in |
| `zella_dispatch_text_suggestions()` | text | yes | server only |
| `zella_dispatch_typed_messages()` | text | yes | server only |

### `zella_document_*` (9)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_document_cleanup_guard()` | trigger | yes | server only |
| `zella_document_create(p_business uuid, p_kind text, p_source text, p_facts jsonb)` | uuid | yes | server only |
| `zella_document_email_trg()` | trigger | yes | server only |
| `zella_document_link_new(p_document uuid)` | text | yes | signed in |
| `zella_document_link_url(p_document uuid, p_by uuid)` | text | yes | server only |
| `zella_document_open(p_document uuid, p_token text)` | jsonb | yes | server only |
| `zella_document_orphans(p_limit integer)` | jsonb | yes | server only |
| `zella_document_orphans_removed(p_paths text[])` | void | yes | server only |
| `zella_document_review_guard()` | trigger | yes | server only |

### `zella_email_*` (26)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_email_action_buttons(p_vars jsonb, p_body_text text, p_body_html text)` | jsonb | yes | server only |
| `zella_email_call_route_trg()` | trigger | yes | server only |
| `zella_email_default_voice()` | text | yes | server only |
| `zella_email_default_voice_trg()` | trigger | yes | server only |
| `zella_email_emergency_ack_trg()` | trigger | yes | server only |
| `zella_email_export_trg()` | trigger | yes | server only |
| `zella_email_failed(p_business uuid, p_code text)` | void | yes | server only |
| `zella_email_invitation_trg()` | trigger | yes | server only |
| `zella_email_language_words(p_primary text, p_extras text[])` | text |  | server only |
| `zella_email_languages_trg()` | trigger | yes | server only |
| `zella_email_live_on_at_trg()` | trigger | yes | server only |
| `zella_email_message_only_trg()` | trigger | yes | server only |
| `zella_email_number_move_trg()` | trigger | yes | server only |
| `zella_email_number_words(p_number text)` | text |  | server only |
| `zella_email_people(p_business uuid, p_roles text[], p_also uuid)` | jsonb | yes | server only |
| `zella_email_person(p_business uuid, p_user uuid)` | text | yes | server only |
| `zella_email_privacy_due_sweep()` | integer | yes | server only |
| `zella_email_reserve_trg()` | trigger | yes | server only |
| `zella_email_role_trg()` | trigger | yes | server only |
| `zella_email_send_begin(p_message_id uuid, p_request jsonb)` | jsonb | yes | server only |
| `zella_email_suspension_trg()` | trigger | yes | server only |
| `zella_email_texting_pause_trg()` | trigger | yes | server only |
| `zella_email_texting_registration_trg()` | trigger | yes | server only |
| `zella_email_unsure(p_item text, p_id uuid, p_message_id uuid, p_hold boolean, p_reason text, p_retry_in_minutes integer, p_business_id uuid, p_claim_token text)` | text | yes | server only |
| `zella_email_voice_name(p_voice text)` | text | yes | server only |
| `zella_email_voice_trg()` | trigger | yes | server only |

### `zella_erased_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_erased_customer_guard()` | trigger | yes | server only |
| `zella_erased_customer_link_guard()` | trigger | yes | server only |
| `zella_erased_notes_candidates()` | TABLE(request_id uuid, business_id uuid, on_hold boolean) |  | server only |
| `zella_erased_notes_confirmation(p_ids uuid[])` | text |  | server only |

### `zella_eval_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_eval_harness_input(p_business_id uuid)` | jsonb | yes | server only |
| `zella_eval_harness_record(p_business_id uuid, p_config_hash text, p_cases jsonb, p_checks jsonb)` | jsonb | yes | server only |
| `zella_eval_rule_checks()` | jsonb |  | server only |
| `zella_eval_tool(p_business_id uuid, p_tool text, p_args jsonb)` | jsonb | yes | server only |

### `zella_export_*` (13)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_export_claim()` | jsonb | yes | server only |
| `zella_export_customer_data(p_business_id uuid, p_customer_id uuid)` | jsonb | yes | signed in |
| `zella_export_decide(p_id uuid, p_actor uuid, p_approve boolean, p_reason text)` | text | yes | server only |
| `zella_export_files(p_id uuid, p_token uuid)` | jsonb | yes | server only |
| `zella_export_finish(p_id uuid, p_token uuid, p_ok boolean, p_manifest text, p_error text)` | text | yes | server only |
| `zella_export_left_out()` | TABLE(table_name text, why text) |  | server only |
| `zella_export_pause(p_id uuid, p_token uuid, p_progress jsonb)` | boolean | yes | server only |
| `zella_export_platform_only(p_table text)` | text[] |  | server only |
| `zella_export_progress(p_id uuid, p_token uuid, p_progress jsonb)` | boolean | yes | server only |
| `zella_export_request(p_business uuid, p_actor uuid, p_reason text)` | uuid | yes | server only |
| `zella_export_row_filter(p_table text)` | text |  | server only |
| `zella_export_rows(p_id uuid, p_token uuid, p_table text, p_after text, p_limit integer)` | jsonb | yes | server only |
| `zella_export_tables()` | text[] | yes | server only |

### `zella_extra_*` (25)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_extra_attempt_key(o jsonb)` | text | yes | server only |
| `zella_extra_auto_debit_on(p_business uuid)` | boolean | yes | server only |
| `zella_extra_line_audit(x billing_extra_lines, p_action text, p_old text, p_extra jsonb)` | void | yes | server only |
| `zella_extra_line_begin(p_line uuid)` | billing_extra_lines | yes | server only |
| `zella_extra_line_decide(p_line uuid, p_approve boolean, p_reason text)` | jsonb | yes | signed in |
| `zella_extra_line_end(p_line uuid, p_reason text)` | billing_extra_lines | yes | server only |
| `zella_extra_line_expire_due()` | integer | yes | server only |
| `zella_extra_line_invoice_problem(o jsonb, p_code text)` | void | yes | server only |
| `zella_extra_line_invoice_trg()` | trigger | yes | server only |
| `zella_extra_line_label(x billing_extra_lines)` | text | yes | server only |
| `zella_extra_line_location_trg()` | trigger | yes | server only |
| `zella_extra_line_next(p_line uuid)` | uuid | yes | server only |
| `zella_extra_line_refund_late(p_line uuid, o jsonb, b jsonb, p_code text)` | void | yes | server only |
| `zella_extra_line_refund_payment(p_line uuid, o jsonb, b jsonb, p_code text, p_revert_key text)` | uuid | yes | server only |
| `zella_extra_line_state(x billing_extra_lines)` | text | yes | server only |
| `zella_extra_line_void_stray(x billing_extra_lines, p_invoice text)` | void | yes | server only |
| `zella_extra_line_withdraw(p_line uuid, p_code text)` | billing_extra_lines | yes | server only |
| `zella_extra_lines_requested(p_limit integer)` | jsonb | yes | signed in |
| `zella_extra_monthly_total(p_business uuid)` | bigint | yes | server only |
| `zella_extra_number_price(p_business uuid)` | jsonb | yes | server only |
| `zella_extra_number_release(p_line_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_extra_number_request(p_business uuid, p_location uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_extra_numbers_paid(p_business_id uuid)` | integer | yes | server only |
| `zella_extra_schedule_phases(c billing_plan_changes)` | jsonb | yes | server only |
| `zella_extra_schedule_resend(x billing_extra_lines)` | void | yes | server only |

### `zella_finish_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_finish_admin_alert_email(p_ids uuid[], p_ok boolean, p_error text)` | jsonb | yes | server only |
| `zella_finish_calendar_sync(p_queue_id uuid, p_ok boolean, p_event_id text, p_error text)` | text | yes | server only |
| `zella_finish_e164(p_value text)` | text |  | server only |
| `zella_finish_execution(p_execution_id uuid, p_ok boolean, p_step text, p_steps jsonb, p_provider_refs jsonb, p_error_category text, p_error text, p_needs_manual boolean)` | boolean | yes | server only |
| `zella_finish_owner_email(p_id uuid, p_result text, p_note text)` | text | yes | server only |
| `zella_finish_platform_email(p_id uuid, p_claim_token uuid, p_ok boolean, p_provider_id text, p_error text)` | text | yes | server only |
| `zella_finish_record_file(p_file_id uuid)` | jsonb | yes | signed in |

### `zella_flag_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_flag_overdue_callbacks()` | integer | yes | server only |
| `zella_flag_overdue_leads()` | integer | yes | server only |
| `zella_flag_unrecorded_appointments()` | integer | yes | server only |

### `zella_form_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_form_consent_confirm_trg()` | trigger | yes | server only |
| `zella_form_detail_blocked(p_business_id uuid, p_channel text, p_purpose text, p_digits text, p_email text)` | boolean | yes | server only |
| `zella_form_lead_release_keys(p_business_id uuid, p_lead uuid, p_keys text[])` | void | yes | server only |
| `zella_form_lead_review(p_business_id uuid, p_kind text, p_source text, p_name text, p_phone text, p_email text, p_default_name text, p_label text, p_consent jsonb, p_evidence jsonb, p_callback boolean)` | jsonb | yes | server only |
| `zella_form_not_called_note(p_summary text)` | text |  | server only |
| `zella_form_recent_submission(p_business_id uuid, p_kind text, p_digits text, p_email text)` | uuid | yes | server only |
| `zella_form_submission_lock(p_business_id uuid, p_digits text, p_email text)` | void | yes | server only |

### `zella_google_*` (22)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_google_lead_key_create(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_google_lead_key_replace(p_business_id uuid, p_created_at timestamp with time zone)` | jsonb | yes | signed in |
| `zella_google_lead_key_revoke(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_google_lead_status(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_google_profile_can_connect(p_business_id uuid)` | boolean | yes | signed in |
| `zella_google_profile_candidates(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_google_profile_candidates_save(p_user_id uuid, p_business_id uuid, p_items jsonb, p_google_subject text)` | jsonb | yes | server only |
| `zella_google_profile_connect_check(p_business_id uuid)` | text | yes | signed in |
| `zella_google_profile_connection_gone()` | trigger | yes | server only |
| `zella_google_profile_connection_save(p_user_id uuid, p_business_id uuid, p_google_subject text, p_google_email text, p_scopes text, p_refresh_token text, p_nonce_hash text)` | jsonb | yes | server only |
| `zella_google_profile_credentials(p_business_id uuid, p_claim uuid)` | jsonb | yes | server only |
| `zella_google_profile_disconnect(p_user_id uuid, p_business_id uuid)` | jsonb | yes | server only |
| `zella_google_profile_expire_waiting()` | integer | yes | server only |
| `zella_google_profile_link(p_candidate_id uuid)` | jsonb | yes | signed in |
| `zella_google_profile_mask_email(p_email text)` | text | yes | server only |
| `zella_google_profile_owner_ok(p_user_id uuid, p_business_id uuid)` | boolean | yes | server only |
| `zella_google_profile_refused(p_business_id uuid, p_reason text, p_sign_in uuid)` | text | yes | server only |
| `zella_google_profile_revoke_result(p_business_id uuid, p_ok boolean)` | text | yes | server only |
| `zella_google_profile_status(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_google_profile_token_refused(p_business_id uuid, p_sign_in uuid, p_sent text)` | text | yes | server only |
| `zella_google_profile_token_rotated(p_business_id uuid, p_sign_in uuid, p_sent text, p_new text)` | text | yes | server only |
| `zella_google_profile_usable(p_business_id uuid)` | text | yes | server only |

### `zella_help_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_help_article_json(h help_articles, p_full boolean)` | jsonb |  | server only |
| `zella_help_article_log(h help_articles, p_action text)` | void | yes | server only |
| `zella_help_seed_article(p_slug text, p_topic text, p_audience text, p_title text, p_body text, p_source_note text)` | boolean | yes | server only |

### `zella_hold_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_hold_followup_task(p_task_id uuid, p_business_id uuid, p_claim_token text, p_reason text)` | text | yes | server only |
| `zella_hold_followup_task(p_task_id uuid, p_reason text)` | text | yes | server only |
| `zella_hold_reminder(p_reminder_id uuid, p_business_id uuid, p_claim_token text, p_reason text)` | text | yes | server only |
| `zella_hold_slot(p_business_id uuid, p_customer_id uuid, p_title text, p_start timestamp with time zone, p_duration_minutes integer, p_staff_id uuid, p_hold_minutes integer)` | uuid | yes | server only |
| `zella_hold_staff_text(p_message_id uuid, p_reason text)` | text | yes | server only |

### `zella_inbox_*` (8)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_inbox_add_note(p_conversation_id uuid, p_body text)` | boolean | yes | signed in |
| `zella_inbox_conv(p_id uuid)` | conversations | yes | server only |
| `zella_inbox_handover(p_conversation_id uuid, p_to_ai boolean, p_assign_to uuid)` | boolean | yes | signed in |
| `zella_inbox_mark_read(p_conversation_id uuid, p_read boolean)` | boolean | yes | signed in |
| `zella_inbox_page(p_business_id uuid, p_filter text, p_limit integer, p_after jsonb)` | jsonb |  | signed in |
| `zella_inbox_previews(p_business_id uuid, p_conversation_ids uuid[])` | TABLE(conversation_id uuid, preview text) |  | signed in |
| `zella_inbox_reply(p_conversation_id uuid, p_body text, p_subject text)` | text | yes | signed in |
| `zella_inbox_update(p_conversation_id uuid, p_assign_to uuid, p_priority text, p_status text, p_unassign boolean)` | boolean | yes | signed in |

### `zella_incident_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_incident_edit(p_incident uuid, p_title text, p_detail text)` | boolean | yes | signed in |
| `zella_incident_post_update(p_incident uuid, p_body text, p_notify boolean, p_ref uuid)` | jsonb | yes | signed in |
| `zella_incident_title_key(p text)` | text |  | signed in |

### `zella_industry_*` (9)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_industry_act(p_biz uuid, p_rule jsonb, p_cust uuid, p_entity uuid, p_title text, p_status text, p_assigned uuid)` | void | yes | server only |
| `zella_industry_apply_trg()` | trigger | yes | server only |
| `zella_industry_identity_seed(p_slug text)` | jsonb |  | server only |
| `zella_industry_identity_valid(p_identity jsonb)` | boolean |  | signed in |
| `zella_industry_key_for(p_business_id uuid)` | text | yes | server only |
| `zella_industry_preset_copy(p_key text, p_match text[], p_config jsonb, p_general_updated_at timestamp with time zone)` | text | yes | server only |
| `zella_industry_rule_list(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_industry_rules_for(p_industry_id uuid)` | jsonb | yes | signed in |
| `zella_industry_status_trg()` | trigger | yes | server only |

### `zella_is_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_is_authorized(p_business_id uuid, p_customer_id uuid, p_record_id uuid, p_actor_customer_id uuid, p_permission text)` | boolean | yes | signed in |
| `zella_is_member(p_business_id uuid)` | boolean | yes | signed in |
| `zella_is_visit_checkin(p_kind text, p_vars jsonb)` | boolean |  | server only |
| `zella_is_zella_owner()` | boolean | yes | server only |

### `zella_keep_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_keep_an_owner_partner_trg()` | trigger | yes | server only |
| `zella_keep_an_owner_trg()` | trigger | yes | server only |
| `zella_keep_an_owner_turn_trg()` | trigger | yes | server only |

### `zella_kick_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_kick_ai_text_replies()` | trigger | yes | server only |
| `zella_kick_dispatch()` | trigger | yes | server only |
| `zella_kick_platform_emails()` | trigger | yes | server only |
| `zella_kick_text_suggestions()` | trigger | yes | server only |
| `zella_kick_typed_messages()` | trigger | yes | server only |

### `zella_knowledge_*` (11)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_knowledge_cap()` | trigger | yes | server only |
| `zella_knowledge_check_trg()` | trigger | yes | server only |
| `zella_knowledge_gap_editor(p_business_id uuid)` | boolean | yes | signed in |
| `zella_knowledge_gap_report(p_business_id uuid, p_days integer)` | jsonb | yes | signed in |
| `zella_knowledge_guard()` | trigger | yes | server only |
| `zella_knowledge_limit(p_business_id uuid)` | jsonb | yes | server only |
| `zella_knowledge_rollback(p_item_id uuid, p_version integer)` | boolean | yes | signed in |
| `zella_knowledge_source_guard()` | trigger | yes | server only |
| `zella_knowledge_usage(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_knowledge_version_log()` | trigger | yes | server only |
| `zella_knowledge_words(p_business_id uuid)` | integer | yes | server only |

### `zella_language_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_language_allowance(p_business_id uuid)` | integer | yes | signed in |
| `zella_language_catalog()` | jsonb |  | signed in |
| `zella_language_family(p_code text)` | text |  | server only |
| `zella_language_plan_info(p_business_id uuid)` | jsonb | yes | server only |
| `zella_language_plan_refusal(p_business_id uuid, p_primary text, p_extras text[])` | text | yes | server only |
| `zella_language_switch_prompt(p_business_id uuid)` | text | yes | server only |

### `zella_leads_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_leads_board(p_business_id uuid, p_limit integer)` | jsonb | yes | signed in |
| `zella_leads_page(p_business_id uuid, p_filter text, p_source text, p_assignee text, p_query text, p_view text, p_limit integer, p_after jsonb)` | jsonb |  | signed in |
| `zella_leads_page_sorted(p_business_id uuid, p_filter text, p_source text, p_assignee text, p_query text, p_view text, p_sort text, p_dir text, p_limit integer, p_after jsonb)` | jsonb |  | signed in |

### `zella_legal_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_legal_current(p_kind text)` | jsonb | yes | anon, signed in |
| `zella_legal_hold_place(p_actor uuid, p_business uuid, p_reason text)` | jsonb | yes | server only |
| `zella_legal_hold_release(p_actor uuid, p_hold uuid, p_reason text)` | jsonb | yes | server only |

### `zella_live_*` (10)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_live_switch_ask_stop(p_actor uuid, p_key text, p_business uuid, p_reason text)` | jsonb | yes | server only |
| `zella_live_switch_cancel(p_actor uuid, p_id uuid)` | text | yes | server only |
| `zella_live_switch_decide(p_actor uuid, p_id uuid, p_approve boolean, p_confirm text, p_reason text)` | jsonb | yes | server only |
| `zella_live_switch_direct_off_trg()` | trigger | yes | server only |
| `zella_live_switch_guard()` | trigger |  | server only |
| `zella_live_switch_lock(p_key text, p_business uuid)` | void | yes | server only |
| `zella_live_switch_off(p_actor uuid, p_key text, p_business uuid, p_confirm text, p_reason text)` | jsonb | yes | server only |
| `zella_live_switch_request_on(p_actor uuid, p_key text, p_business uuid, p_reason text)` | uuid | yes | server only |
| `zella_live_switch_stop_dismiss(p_actor uuid, p_id uuid, p_reason text)` | text | yes | server only |
| `zella_live_switches(p_actor uuid)` | jsonb | yes | server only |

### `zella_location_*` (79)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_location_actor(p_business uuid, p_roles text[], p_permission text, p_reason text)` | jsonb | yes | server only |
| `zella_location_add(p_business uuid, p_name text, p_time_zone text, p_address jsonb, p_copy_from uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_location_add_with_number(p_business uuid, p_name text, p_time_zone text, p_address jsonb, p_copy_from uuid, p_number_mode text, p_forward_number text, p_reason text)` | jsonb | yes | signed in |
| `zella_location_allowance(p_business uuid)` | jsonb | yes | signed in |
| `zella_location_backfill(p_table text, p_batch integer)` | integer | yes | server only |
| `zella_location_business_value(p_business uuid, p_key text)` | jsonb | yes | server only |
| `zella_location_calls_today(p_location uuid)` | jsonb | yes | server only |
| `zella_location_card(p_location uuid)` | jsonb | yes | signed in |
| `zella_location_cards(p_business uuid, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_location_choice_revision_trg()` | trigger | yes | server only |
| `zella_location_chosen_number_trg()` | trigger | yes | server only |
| `zella_location_close(p_location uuid, p_confirm_name text, p_reason text)` | jsonb | yes | signed in |
| `zella_location_close_move(p_location uuid, p_target uuid, p_cancel_clashes boolean, p_reason text, p_clashes uuid[])` | jsonb | yes | signed in |
| `zella_location_close_preview(p_location uuid, p_target uuid)` | jsonb | yes | signed in |
| `zella_location_closed_orders_trg()` | trigger | yes | server only |
| `zella_location_create(p_business uuid, p_name text, p_time_zone text, p_address jsonb, p_copy_from uuid, p_actor uuid, p_extra boolean)` | uuid | yes | server only |
| `zella_location_effective(p_location uuid, p_key text)` | jsonb | yes | server only |
| `zella_location_email(p_business uuid, p_code text, p_event text, p_data jsonb, p_people jsonb)` | uuid | yes | server only |
| `zella_location_email_holds_trg()` | trigger | yes | server only |
| `zella_location_email_locations_trg()` | trigger | yes | server only |
| `zella_location_email_numbers_trg()` | trigger | yes | server only |
| `zella_location_email_order_declined_trg()` | trigger | yes | server only |
| `zella_location_email_orders_trg()` | trigger | yes | server only |
| `zella_location_email_people(p_business uuid, p_actor uuid)` | jsonb | yes | server only |
| `zella_location_email_people_trg()` | trigger | yes | server only |
| `zella_location_email_phone_trg()` | trigger | yes | server only |
| `zella_location_email_requests_trg()` | trigger | yes | server only |
| `zella_location_email_requeue(p_actor uuid, p_id uuid, p_reason text)` | jsonb | yes | server only |
| `zella_location_email_sweep()` | integer | yes | server only |
| `zella_location_extra_days(p_business uuid, p_from date, p_to date)` | jsonb | yes | signed in |
| `zella_location_extra_open(p_location uuid)` | void | yes | server only |
| `zella_location_fallback_guard()` | trigger | yes | server only |
| `zella_location_fallback_number_guard()` | trigger | yes | server only |
| `zella_location_fill_trg()` | trigger | yes | server only |
| `zella_location_fit(p_appointment uuid, p_target uuid)` | text | yes | server only |
| `zella_location_forward_verified_trg()` | trigger | yes | server only |
| `zella_location_go_live(p_location uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_location_go_live_state(p_location uuid)` | jsonb | yes | signed in |
| `zella_location_go_live_steps(p_location uuid)` | jsonb | yes | server only |
| `zella_location_history(p_location uuid, p_limit integer, p_before timestamp with time zone, p_before_id uuid)` | jsonb | yes | signed in |
| `zella_location_hold_number_left_trg()` | trigger | yes | server only |
| `zella_location_hours_text(p_location uuid)` | text | yes | server only |
| `zella_location_limits(p_business uuid, p_tier text, p_included integer)` | jsonb | yes | server only |
| `zella_location_local_first(p_local timestamp without time zone, p_tz text, p_after timestamp with time zone)` | timestamp with time zone | yes | server only |
| `zella_location_main(p_business uuid)` | uuid | yes | server only |
| `zella_location_make_main(p_location uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_location_new_business_trg()` | trigger | yes | server only |
| `zella_location_number_choose(p_location uuid, p_mode text, p_forward_number text, p_reason text)` | jsonb | yes | signed in |
| `zella_location_number_clash(p_location uuid)` | boolean | yes | server only |
| `zella_location_number_decide(p_hold uuid, p_choice text, p_target uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_location_number_holds(p_business uuid)` | jsonb | yes | signed in |
| `zella_location_number_order(p_location uuid, p_number text, p_reason text, p_key uuid)` | jsonb | yes | signed in |
| `zella_location_open_at(p_location uuid, p_at timestamp with time zone)` | jsonb | yes | server only |
| `zella_location_pause(p_location uuid, p_until timestamp with time zone, p_reason text)` | jsonb | yes | signed in |
| `zella_location_period_next(p_day date, p_opens time without time zone, p_closes time without time zone, p_tz text, p_after timestamp with time zone)` | timestamp with time zone | yes | server only |
| `zella_location_phone_text(p_e164 text)` | text |  | server only |
| `zella_location_pilot_on(p_business uuid)` | boolean | yes | server only |
| `zella_location_pilot_problem(p_business uuid, p_naming boolean)` | text | yes | server only |
| `zella_location_pilot_set(p_business uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_location_pilot_state()` | jsonb | yes | signed in |
| `zella_location_plan_guard_trg()` | trigger | yes | server only |
| `zella_location_rename(p_location uuid, p_name text, p_reason text)` | jsonb | yes | signed in |
| `zella_location_request_cancel(p_request uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_location_request_decide(p_request uuid, p_approve boolean, p_reason text)` | jsonb | yes | signed in |
| `zella_location_requests(p_business uuid)` | jsonb | yes | signed in |
| `zella_location_resume(p_location uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_location_resume_due()` | integer | yes | server only |
| `zella_location_setting_check(p_business uuid, p_key text, p_value jsonb)` | jsonb | yes | server only |
| `zella_location_setting_reset(p_location uuid, p_key text, p_reason text)` | jsonb | yes | signed in |
| `zella_location_setting_set(p_location uuid, p_key text, p_value jsonb, p_reason text)` | jsonb | yes | signed in |
| `zella_location_settings(p_location uuid)` | jsonb | yes | signed in |
| `zella_location_signoff(p_location uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_location_staff(p_location uuid)` | jsonb | yes | server only |
| `zella_location_test_call_choice_trg()` | trigger | yes | server only |
| `zella_location_test_call_request(p_location uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_location_test_call_result(p_test_call uuid, p_passed boolean, p_note text)` | jsonb | yes | server only |
| `zella_location_visible(p_location uuid)` | boolean | yes | signed in |
| `zella_location_waiting(p_location uuid)` | jsonb | yes | server only |
| `zella_location_when(p_at timestamp with time zone, p_tz text)` | text |  | server only |

### `zella_log_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_log_customer_request(p_business_id uuid, p_customer_id uuid, p_kind text, p_summary text, p_source text, p_call_id uuid, p_priority text)` | uuid | yes | server only |
| `zella_log_data_rights_request(p_business_id uuid, p_kind text, p_customer_id uuid, p_name text, p_contact text, p_note text)` | uuid | yes | signed in |
| `zella_log_knowledge_gap(p_business_id uuid, p_question text, p_call_id uuid, p_customer_id uuid)` | uuid | yes | server only |
| `zella_log_outbound_email(p_business_id uuid, p_customer_id uuid, p_to text, p_from text, p_subject text, p_body_text text, p_body_html text, p_dedupe_key text, p_status text, p_meta jsonb)` | jsonb | yes | server only |
| `zella_log_outbound_sms(p_business_id uuid, p_customer_id uuid, p_to text, p_from text, p_body text, p_dedupe_key text, p_status text, p_meta jsonb)` | jsonb | yes | server only |

### `zella_mark_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_mark_assigned(p_business_id uuid, p_user_id uuid)` | void | yes | server only |
| `zella_mark_call_placed(p_source text, p_id uuid, p_provider_call_id text)` | text | yes | server only |
| `zella_mark_invitation_reminded(p_invitation_id uuid)` | void | yes | server only |
| `zella_mark_notifications_read(p_ids uuid[])` | integer | yes | signed in |
| `zella_mark_staff_sms()` | trigger | yes | server only |

### `zella_mask_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_mask_booking_codes(p_text text)` | text |  | signed in |
| `zella_mask_call_text(p_text text, p_customer uuid)` | text | yes | server only |
| `zella_mask_phone(p text)` | text |  | server only |

### `zella_member_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_member_locations(p_business uuid)` | jsonb | yes | signed in |
| `zella_member_locations_body(p_business uuid)` | jsonb | yes | server only |
| `zella_member_locations_set(p_member uuid, p_locations uuid[], p_reason text, p_expected uuid[])` | jsonb | yes | signed in |

### `zella_message_*` (9)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_message_allowance(p_business_id uuid, p_channel text, p_kind text)` | jsonb | yes | server only |
| `zella_message_customer(p_business_id uuid, p_caller_id text, p_phone text, p_name text)` | uuid | yes | server only |
| `zella_message_gate(p_business_id uuid, p_channel text, p_template_key text)` | jsonb | yes | server only |
| `zella_message_only(p_business uuid)` | boolean | yes | server only |
| `zella_message_policy(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_message_policy_for(p_business_id uuid)` | jsonb | yes | server only |
| `zella_message_policy_trg()` | trigger | yes | server only |
| `zella_message_send(p_business_id uuid, p_request_id uuid, p_body text, p_conversation_id uuid, p_customer_id uuid, p_channel text, p_subject text)` | jsonb | yes | signed in |
| `zella_message_summary(p_business_id uuid, p_days integer)` | jsonb | yes | signed in |

### `zella_messages_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_messages_ai(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_messages_failed(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_messages_page(p_business_id uuid, p_channel text, p_show text, p_search text, p_from timestamp with time zone, p_to timestamp with time zone, p_limit integer, p_after jsonb)` | jsonb |  | signed in |

### `zella_messaging_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_messaging_profile_attached(p_actor uuid, p_business uuid, p_numbers text[])` | jsonb | yes | server only |
| `zella_messaging_profile_claim(p_actor uuid, p_business uuid)` | jsonb | yes | server only |
| `zella_messaging_profile_finish(p_actor uuid, p_business uuid, p_claim uuid, p_outcome text, p_profile_id text, p_error text)` | jsonb | yes | server only |
| `zella_messaging_profile_get(p_actor uuid, p_business uuid)` | jsonb | yes | server only |
| `zella_messaging_profile_numbers(p_actor uuid, p_business uuid)` | jsonb | yes | server only |
| `zella_messaging_status(p_business_id uuid)` | jsonb | yes | signed in |

### `zella_meta_*` (20)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_meta_capture_lead(p_event_id uuid, p_fields jsonb, p_campaign text)` | jsonb | yes | server only |
| `zella_meta_claim_checks(p_limit integer)` | jsonb | yes | server only |
| `zella_meta_claim_leads(p_limit integer)` | jsonb | yes | server only |
| `zella_meta_claim_outbox(p_limit integer)` | jsonb | yes | server only |
| `zella_meta_fail_event(p_event_id uuid, p_error text, p_permanent boolean)` | void | yes | server only |
| `zella_meta_process_event(p_event_id uuid)` | text | yes | server only |
| `zella_meta_receive(p_raw text, p_signature text)` | jsonb | yes | server only |
| `zella_meta_record_check(p_page_id text, p_ok boolean, p_permissions text[], p_auth_failed boolean, p_error text)` | void | yes | server only |
| `zella_meta_record_send(p_id uuid, p_ok boolean, p_external_id text, p_error text, p_auth_failed boolean, p_retry boolean)` | void | yes | server only |
| `zella_meta_record_templates(p_page_id text, p_templates jsonb)` | integer | yes | server only |
| `zella_meta_send_token(p_id uuid)` | text | yes | server only |
| `zella_meta_send_unknown(p_id uuid, p_reason text)` | text | yes | server only |
| `zella_meta_set_flow(p_business_id uuid, p_page_id text, p_enabled boolean)` | void | yes | signed in |
| `zella_meta_settings(p_business_id uuid, p_page_id text, p_call_consent boolean, p_auto_ack boolean, p_keywords text[])` | void | yes | signed in |
| `zella_meta_staff_reply(p_conversation_id uuid, p_text text)` | uuid | yes | signed in |
| `zella_meta_staff_template(p_conversation_id uuid, p_template_name text)` | uuid | yes | signed in |
| `zella_meta_status(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_meta_store_connection(p_business_id uuid, p_page_id text, p_page_name text, p_token text, p_instagram_id text, p_whatsapp_phone_id text, p_waba_id text)` | uuid | yes | server only |
| `zella_meta_token(p_page_id text)` | text | yes | server only |
| `zella_meta_verify_token(p_token text)` | boolean | yes | server only |

### `zella_milestone_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_milestone_done(p_id uuid, p_done boolean, p_next_due_on date)` | uuid | yes | signed in |
| `zella_milestone_once(p_business_id uuid, p_key text)` | boolean | yes | server only |
| `zella_milestone_save(p_record_id uuid, p_id uuid, p_title text, p_due_on date, p_kind text, p_staff_id uuid, p_note text)` | uuid | yes | signed in |

### `zella_my_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_my_admin_alert_email(p_enabled boolean)` | boolean | yes | signed in |
| `zella_my_notification_prefs(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_my_profile()` | jsonb | yes | signed in |
| `zella_my_sessions()` | jsonb | yes | signed in |
| `zella_my_workspaces()` | jsonb | yes | signed in |

### `zella_number_*` (29)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_number_assign_guard()` | trigger |  | server only |
| `zella_number_capacity_lock_trg()` | trigger | yes | server only |
| `zella_number_move_cancel(p_actor uuid, p_id uuid, p_reason text)` | jsonb | yes | server only |
| `zella_number_move_complete(p_actor uuid, p_id uuid)` | jsonb | yes | server only |
| `zella_number_move_decide(p_actor uuid, p_id uuid, p_approve boolean, p_reason text)` | jsonb | yes | server only |
| `zella_number_move_guard_trg()` | trigger | yes | server only |
| `zella_number_move_note_names_receiver(p_note text, p_to uuid)` | boolean | yes | server only |
| `zella_number_move_prepare(p_actor uuid, p_number uuid, p_to uuid, p_consent_note text, p_consent_at timestamp with time zone, p_reason text)` | jsonb | yes | server only |
| `zella_number_moves(p_actor uuid, p_limit integer)` | jsonb | yes | server only |
| `zella_number_order_assign_bought(p_actor uuid, p_id uuid)` | void | yes | server only |
| `zella_number_order_attempt_start(p_order uuid)` | jsonb | yes | server only |
| `zella_number_order_attempt_unresolved(p_order uuid, p_error text, p_order_id text)` | jsonb | yes | server only |
| `zella_number_order_cancel(p_actor uuid, p_id uuid, p_reason text)` | jsonb | yes | server only |
| `zella_number_order_check_alert(p_order uuid, p_error text)` | void | yes | server only |
| `zella_number_order_check_claim(p_limit integer)` | jsonb | yes | server only |
| `zella_number_order_check_result(p_order uuid, p_token uuid, p_result text, p_error text, p_order_id text)` | jsonb | yes | server only |
| `zella_number_order_claim(p_actor uuid, p_id uuid)` | jsonb | yes | server only |
| `zella_number_order_decide(p_actor uuid, p_id uuid, p_approve boolean, p_reason text)` | jsonb | yes | server only |
| `zella_number_order_deletion_guard()` | trigger | yes | server only |
| `zella_number_order_finish(p_actor uuid, p_id uuid, p_outcome text, p_order_id text, p_number_id text, p_vapi_id text, p_error text)` | jsonb | yes | server only |
| `zella_number_order_fits(p_business uuid, p_order uuid)` | boolean | yes | server only |
| `zella_number_order_request(p_actor uuid, p_kind text, p_e164 text, p_business uuid, p_vapi_id text, p_reason text, p_key uuid, p_purpose text, p_replacement boolean, p_replacement_reason text)` | jsonb | yes | server only |
| `zella_number_order_resolve(p_actor uuid, p_id uuid, p_outcome text, p_reason text, p_number_id text, p_vapi_id text)` | jsonb | yes | server only |
| `zella_number_order_settle(p_order uuid, p_outcome text, p_order_id text, p_number_id text, p_vapi_id text, p_error text)` | jsonb | yes | server only |
| `zella_number_order_watch()` | integer | yes | server only |
| `zella_number_orders_list(p_actor uuid, p_limit integer, p_business uuid)` | jsonb | yes | server only |
| `zella_number_orders_remind()` | integer | yes | server only |
| `zella_number_orders_reserved_trg()` | trigger | yes | server only |
| `zella_number_release_order_lock_trg()` | trigger | yes | server only |

### `zella_oauth_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_oauth_sign_in_refused(p_kind text, p_id uuid, p_sent text)` | text | yes | server only |
| `zella_oauth_state_consume(p_nonce_hash text, p_user_id uuid, p_business_id uuid, p_provider text)` | boolean | yes | server only |
| `zella_oauth_state_issue(p_nonce_hash text, p_user_id uuid, p_business_id uuid, p_provider text, p_seconds integer)` | boolean | yes | server only |
| `zella_oauth_token_rotated(p_kind text, p_id uuid, p_sent text, p_new text)` | text | yes | server only |

### `zella_offer_*` (46)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_offer_apply_admin(p_offer_id uuid, p_business_id uuid, p_note text, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_offer_audience(p_id uuid)` | jsonb | yes | signed in |
| `zella_offer_cancel_claim(p_redemption_id uuid)` | void | yes | signed in |
| `zella_offer_capabilities()` | jsonb | yes | server only |
| `zella_offer_channel_requires(p_channel text)` | text[] |  | signed in |
| `zella_offer_check_code(p_business_id uuid, p_code text)` | jsonb | yes | signed in |
| `zella_offer_claim(p_business_id uuid, p_offer_id uuid, p_code text, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_offer_claim_needs_approval(r offer_redemptions)` | boolean | yes | server only |
| `zella_offer_code_attempt_allowed(p_business_id uuid)` | boolean |  | server only |
| `zella_offer_code_new()` | text |  | server only |
| `zella_offer_detail(p_id uuid)` | jsonb | yes | signed in |
| `zella_offer_discount_block(p_business_id uuid, p_offer offers)` | text | yes | server only |
| `zella_offer_explain(p_id uuid, p_business_id uuid)` | jsonb | yes | signed in |
| `zella_offer_facts(p_business uuid)` | jsonb | yes | server only |
| `zella_offer_find_code(p_code text)` | offers | yes | server only |
| `zella_offer_for_yearly(p_eligibility jsonb)` | boolean |  | server only |
| `zella_offer_hold_may_lapse(p_business_id uuid, p_claimed_at timestamp with time zone)` | boolean | yes | server only |
| `zella_offer_is_eligible(p_offer offers, p_business uuid)` | boolean | yes | server only |
| `zella_offer_log(p_offer uuid, p_kind text, p_from text, p_to text, p_detail jsonb, p_business uuid)` | void | yes | server only |
| `zella_offer_missing(p_requires text[])` | text[] | yes | server only |
| `zella_offer_monitor(p_filter text, p_limit integer)` | jsonb | yes | signed in |
| `zella_offer_needs_approval(o offers)` | boolean | yes | server only |
| `zella_offer_on_payment()` | trigger | yes | server only |
| `zella_offer_on_subscription()` | trigger | yes | server only |
| `zella_offer_problems(o offers)` | text[] | yes | server only |
| `zella_offer_reason_text(p_reason text)` | text |  | signed in |
| `zella_offer_redeem_core(p_offer uuid, p_business uuid, p_source text, p_key text, p_note text)` | jsonb | yes | server only |
| `zella_offer_redemption_running(r offer_redemptions)` | boolean |  | server only |
| `zella_offer_report(p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_offer_retry()` | jsonb | yes | signed in |
| `zella_offer_rule_config(p_key text)` | jsonb | yes | server only |
| `zella_offer_rule_requires(p_key text)` | text[] |  | signed in |
| `zella_offer_rule_results(p_eligibility jsonb, p_facts jsonb)` | jsonb |  | signed in |
| `zella_offer_rule_save(p_key text, p_enabled boolean, p_config jsonb)` | void | yes | signed in |
| `zella_offer_rules_list()` | jsonb | yes | signed in |
| `zella_offer_save(p_id uuid, p_data jsonb)` | uuid | yes | signed in |
| `zella_offer_scheduler_on()` | boolean | yes | server only |
| `zella_offer_set_redemption(p_id uuid, p_status text, p_note text)` | void | yes | signed in |
| `zella_offer_slot(p_business_id uuid, p_start timestamp with time zone, p_end timestamp with time zone, p_staff_id uuid, p_exclude_customer uuid)` | integer | yes | server only |
| `zella_offer_summary(o offers)` | text |  | signed in |
| `zella_offer_terms(o offers)` | jsonb |  | signed in |
| `zella_offer_terms_audit_trg()` | trigger | yes | server only |
| `zella_offer_terms_guard_trg()` | trigger | yes | server only |
| `zella_offer_times(p_tables boolean, p_party integer, p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_duration integer, p_window integer, p_pref text)` | TABLE(slot_start timestamp with time zone) | yes | server only |
| `zella_offer_transition(p_id uuid, p_action text, p_note text)` | jsonb | yes | signed in |
| `zella_offer_type_requires(p_type text)` | text[] |  | signed in |

### `zella_offers_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_offers_for_business(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_offers_list()` | jsonb | yes | signed in |
| `zella_offers_tick(p_trigger text)` | jsonb | yes | server only |

### `zella_on_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_on_call_delete(p_business_id uuid, p_shift_id uuid)` | boolean | yes | signed in |
| `zella_on_call_list(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_on_call_now(p_business_id uuid, p_at timestamp with time zone)` | jsonb | yes | server only |
| `zella_on_call_reminders()` | integer | yes | server only |
| `zella_on_call_save(p_business_id uuid, p_shift jsonb)` | uuid | yes | signed in |
| `zella_on_call_settings_save(p_business_id uuid, p_enabled boolean, p_scope text)` | boolean | yes | signed in |
| `zella_on_call_status()` | jsonb | yes | server only |

### `zella_onboarding_*` (20)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_onboarding_admin_check(p_permission text)` | void | yes | server only |
| `zella_onboarding_advance(p_business_id uuid, p_step text, p_user uuid)` | void | yes | server only |
| `zella_onboarding_audit(p_business_id uuid, p_user uuid, p_action text, p_old jsonb, p_new jsonb)` | void | yes | server only |
| `zella_onboarding_authorize(p_business_id uuid, p_write boolean, p_need_aal2 boolean)` | void | yes | server only |
| `zella_onboarding_config(p_business_id uuid)` | TABLE(agent_name text, knowledge_base jsonb, escalation_rules jsonb, appointment_rules jsonb, voice_config jsonb) | yes | server only |
| `zella_onboarding_document_rejected_trg()` | trigger | yes | server only |
| `zella_onboarding_ensure(p_business_id uuid, p_user uuid)` | owner_onboarding | yes | server only |
| `zella_onboarding_identity(p_business_id uuid)` | jsonb | yes | server only |
| `zella_onboarding_identity_passed(p_business_id uuid)` | boolean | yes | server only |
| `zella_onboarding_payment(p_business_id uuid)` | jsonb | yes | server only |
| `zella_onboarding_payment_confirmed_at(p_business_id uuid)` | timestamp with time zone | yes | server only |
| `zella_onboarding_payment_passed(p_business_id uuid)` | boolean | yes | server only |
| `zella_onboarding_plan(p_business_id uuid)` | jsonb | yes | server only |
| `zella_onboarding_rules()` | jsonb |  | server only |
| `zella_onboarding_section_data(p_business_id uuid, p_section text)` | jsonb | yes | server only |
| `zella_onboarding_section_keys()` | text[] |  | server only |
| `zella_onboarding_sections(p_business_id uuid)` | jsonb | yes | server only |
| `zella_onboarding_state(p_business_id uuid, p_for_admin boolean)` | jsonb | yes | server only |
| `zella_onboarding_step_done(p_business_id uuid, p_step text, p_current text)` | boolean | yes | server only |
| `zella_onboarding_step_keys()` | text[] |  | server only |

### `zella_open_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_open_incident(p_title text, p_detail text)` | uuid | yes | signed in |
| `zella_open_incident_checked(p_title text, p_detail text, p_force boolean)` | jsonb | yes | signed in |
| `zella_open_ranges(p_business uuid, p_from date, p_to date)`<br>The instants a business is open for the hours that start on the given local days (hours past midnight and closures included). | tstzmultirange | yes | server only |
| `zella_open_workload(p_business_id uuid, p_user_id uuid)` | integer | yes | server only |

### `zella_opt_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_opt_out_cancel(p_business_id uuid, p_customer_id uuid, p_channels text[], p_purpose text)` | integer | yes | server only |
| `zella_opt_out_cancel_trg()` | trigger | yes | server only |
| `zella_opt_out_flags_trg()` | trigger | yes | server only |
| `zella_opt_out_lock_trg()` | trigger | yes | server only |

### `zella_other_*` (13)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `check_availability(p_business_id uuid, p_start_time timestamp with time zone, p_end_time timestamp with time zone, p_assigned_to uuid)` | jsonb | yes | signed in |
| `create_appointment(p_business_id uuid, p_customer_id uuid, p_title text, p_start_time timestamp with time zone, p_end_time timestamp with time zone, p_appointment_type text, p_description text, p_assigned_to uuid, p_timezone text, p_location text, p_meeting_url text)` | uuid | yes | signed in |
| `create_business(p_name text, p_industry_id uuid, p_business_type text, p_email text, p_phone text, p_website text, p_timezone text, p_portal_id text)` | uuid | yes | server only |
| `create_customer(p_business_id uuid, p_first_name text, p_last_name text, p_email text, p_phone text, p_company_name text, p_source text, p_notes text, p_metadata jsonb)` | uuid | yes | signed in |
| `create_zella_ai_agent(p_business_id uuid)` | uuid | yes | server only |
| `get_business_context(p_business_id uuid)` | jsonb | yes | signed in |
| `get_customer(p_business_id uuid, p_phone text, p_email text, p_customer_id uuid)` | jsonb | yes | signed in |
| `handle_new_user()` | trigger | yes | server only |
| `is_business_member(target_business_id uuid)` | boolean | yes | signed in |
| `is_platform_admin()` | boolean | yes | signed in |
| `rls_auto_enable()` | event_trigger | yes | server only |
| `update_customer(p_business_id uuid, p_customer_id uuid, p_first_name text, p_last_name text, p_email text, p_phone text, p_company_name text, p_status text, p_notes text, p_metadata jsonb)` | uuid | yes | signed in |
| `update_updated_at()` | trigger |  | server only |

### `zella_owner_*` (53)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_owner_addon_catalog(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_autopay_set(p_business_id uuid, p_on boolean, p_idempotency_key text)` | jsonb | yes | server only |
| `zella_owner_autopay_set_consent(p_business_id uuid, p_on boolean, p_idempotency_key text, p_consent_hash text)` | jsonb | yes | signed in |
| `zella_owner_autopay_status(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_billing_access(p_business_id uuid, p_write boolean)` | jsonb | yes | signed in |
| `zella_owner_billing_card(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_billing_checkout_start(p_business_id uuid, p_idempotency_key text)` | jsonb | yes | server only |
| `zella_owner_billing_checkout_start(p_business_id uuid, p_idempotency_key text, p_packs text[], p_autopay boolean, p_consent_hash text)` | jsonb | yes | signed in |
| `zella_owner_billing_costs(p_business_id uuid, p_periods integer)` | jsonb | yes | signed in |
| `zella_owner_call_costs(p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_owner_change_guard()` | trigger |  | server only |
| `zella_owner_continue_plan(p_business_id uuid)` | boolean | yes | signed in |
| `zella_owner_extra_line_cancel(p_business_id uuid, p_line_id uuid)` | jsonb | yes | signed in |
| `zella_owner_extra_line_confirm(p_business_id uuid, p_line_id uuid, p_quote bigint)` | jsonb | yes | signed in |
| `zella_owner_extra_line_refresh(p_business_id uuid, p_line_id uuid)` | jsonb | yes | signed in |
| `zella_owner_extra_line_retry(p_business_id uuid, p_line_id uuid)` | jsonb | yes | signed in |
| `zella_owner_extra_lines(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_identity_document_add(p_business_id uuid, p_user uuid, p_kind text, p_path text, p_file_name text, p_mime text, p_size integer)` | jsonb | yes | server only |
| `zella_owner_identity_upload_check(p_business_id uuid, p_kind text)` | jsonb | yes | signed in |
| `zella_owner_identity_upload_start(p_business_id uuid, p_kind text)` | jsonb | yes | signed in |
| `zella_owner_invitation_give_back(p_invitation uuid, p_lease timestamp with time zone, p_updated_at timestamp with time zone)` | boolean | yes | server only |
| `zella_owner_invoice_pay_start(p_invoice_id uuid, p_autopay boolean, p_addons jsonb, p_consent_hash text, p_submit boolean, p_payment_intent text)` | jsonb | yes | signed in |
| `zella_owner_invoice_pay_status(p_invoice_id uuid)` | jsonb | yes | signed in |
| `zella_owner_invoices(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_onboarding_complete_step(p_business_id uuid, p_step text)` | jsonb | yes | signed in |
| `zella_owner_onboarding_finish_later(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_onboarding_get(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_onboarding_identity_status(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_onboarding_legal_accept(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_onboarding_list()` | jsonb | yes | signed in |
| `zella_owner_onboarding_payment_status(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_onboarding_plan_accept(p_business_id uuid, p_plan_version integer)` | jsonb | yes | signed in |
| `zella_owner_onboarding_resume(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_onboarding_section(p_business_id uuid, p_section text, p_decision text, p_note text, p_seen_hash text)` | jsonb | yes | signed in |
| `zella_owner_pack_act_start(p_business_id uuid, p_purchase_id uuid, p_consent_hash text)` | jsonb | yes | signed in |
| `zella_owner_pack_buy(p_business_id uuid, p_pack_code text, p_idempotency_key text)` | jsonb | yes | server only |
| `zella_owner_pack_buy(p_business_id uuid, p_pack_code text, p_idempotency_key text, p_consent_hash text, p_invoice_id uuid)` | jsonb | yes | signed in |
| `zella_owner_pack_status(p_business_id uuid, p_purchase_id uuid)` | jsonb | yes | signed in |
| `zella_owner_plan_change(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_plan_change_cancel(p_business_id uuid, p_change_id uuid)` | jsonb | yes | signed in |
| `zella_owner_plan_change_confirm(p_business_id uuid, p_change_id uuid)` | jsonb | yes | signed in |
| `zella_owner_plan_change_pay(p_business_id uuid, p_change_id uuid, p_amount_minor bigint)` | jsonb | yes | signed in |
| `zella_owner_plan_change_refresh(p_business_id uuid, p_change_id uuid)` | jsonb | yes | signed in |
| `zella_owner_plan_change_start(p_business_id uuid, p_tier text)` | jsonb | yes | signed in |
| `zella_owner_plan_options(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_refund_options(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_refund_request(p_business_id uuid, p_kind text, p_payment_id uuid, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_owner_renewal_checkout(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_renewal_checkout_start(p_business_id uuid, p_tier text, p_interval text, p_addons jsonb, p_idempotency_key text, p_consent_hash text)` | jsonb | yes | signed in |
| `zella_owner_renewal_checkout_status(p_business_id uuid, p_checkout_id uuid)` | jsonb | yes | signed in |
| `zella_owner_rules_prompt(p_business_id uuid, p_part text)` | text | yes | server only |
| `zella_owner_set_fallback_number(p_business_id uuid, p_number text)` | jsonb | yes | signed in |
| `zella_owner_spend_cap_set(p_business_id uuid, p_cap_cents bigint)` | jsonb | yes | signed in |

### `zella_ownership_*` (8)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_ownership_transfer_accept(p_transfer uuid)` | jsonb | yes | signed in |
| `zella_ownership_transfer_cancel(p_transfer uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_ownership_transfer_complete_due(p_limit integer)` | jsonb | yes | server only |
| `zella_ownership_transfer_confirm(p_transfer uuid, p_code text)` | jsonb | yes | signed in |
| `zella_ownership_transfer_email(t ownership_transfers, p_stage text, p_event text, p_more jsonb)` | void | yes | server only |
| `zella_ownership_transfer_mask(p_email text)` | text |  | server only |
| `zella_ownership_transfer_new_code(p_transfer uuid)` | jsonb | yes | signed in |
| `zella_ownership_transfer_request(p_business uuid, p_new_owner uuid)` | jsonb | yes | signed in |

### `zella_payment_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_payment_stop(p_business uuid)` | jsonb | yes | server only |
| `zella_payment_stop_guard()` | trigger | yes | server only |
| `zella_payment_stop_note(p_business uuid, p_area text)` | jsonb | yes | server only |
| `zella_payment_stop_notify_due(p_limit integer)` | integer | yes | server only |
| `zella_payment_stop_state(p_business uuid)` | jsonb | yes | signed in |

### `zella_people_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_people_audit(p_business_id uuid, p_action text, p_entity text, p_id uuid, p_old jsonb, p_new jsonb)` | void | yes | server only |
| `zella_people_can_edit(p_business_id uuid)` | boolean | yes | signed in |
| `zella_people_can_verify(p_business_id uuid)` | boolean | yes | signed in |
| `zella_people_merge(p_business_id uuid, p_keep uuid, p_drop uuid)` | integer | yes | server only |
| `zella_people_merge_install()` | void |  | server only |
| `zella_people_panel(p_business_id uuid, p_customer_id uuid, p_record_id uuid)` | jsonb | yes | signed in |
| `zella_people_subject_ok(p_business_id uuid, p_customer_id uuid, p_record_id uuid)` | boolean | yes | server only |

### `zella_plan_*` (36)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_plan_catalog_differences(b business_plans)` | text[] | yes | server only |
| `zella_plan_change_begin(p_business_id uuid, p_tier text, p_origin text, p_reason text, p_actor uuid)` | jsonb | yes | server only |
| `zella_plan_change_cancel_preparing(p_change_id uuid, p_actor uuid, p_by text, p_reason text)` | jsonb | yes | server only |
| `zella_plan_change_code_wipe(p_verification uuid)` | void | yes | server only |
| `zella_plan_change_codes_sweep(p_business_id uuid)` | integer | yes | server only |
| `zella_plan_change_email(p_business_id uuid, p_owner uuid, p_code text, p_key text, p_subject text, p_lines text, p_link text)` | uuid | yes | server only |
| `zella_plan_change_failed_notice(p_change_id uuid)` | void | yes | server only |
| `zella_plan_change_link_refusal(c billing_plan_changes)` | text | yes | server only |
| `zella_plan_change_next(p_change_id uuid)` | uuid | yes | server only |
| `zella_plan_change_owner_contact(p_business_id uuid, p_owner uuid)` | jsonb | yes | server only |
| `zella_plan_change_release(p_change_id uuid, p_reason text, p_actor uuid)` | jsonb | yes | server only |
| `zella_plan_change_restore(p_change_id uuid)` | business_plans | yes | server only |
| `zella_plan_change_schedule_failed(p_change_id uuid, p_reason text, p_outbox uuid)` | void | yes | server only |
| `zella_plan_change_subscription_ok(p_business_id uuid)` | boolean | yes | server only |
| `zella_plan_change_target(p_business_id uuid, p_tier text, p_from business_plans)` | jsonb | yes | server only |
| `zella_plan_change_tell_team(p_change_id uuid, p_what text)` | void | yes | server only |
| `zella_plan_change_text(p_business_id uuid, p_owner uuid, p_entity uuid, p_kind text, p_words text)` | uuid | yes | server only |
| `zella_plan_change_write_version(p_change_id uuid, p_effective timestamp with time zone)` | business_plans | yes | server only |
| `zella_plan_code_email_trg()` | trigger | yes | server only |
| `zella_plan_code_mask(p text)` | text |  | server only |
| `zella_plan_code_note_trg()` | trigger | yes | server only |
| `zella_plan_code_sms_trg()` | trigger | yes | server only |
| `zella_plan_discount_in_force(p_business_id uuid)` | business_plan_discounts | yes | server only |
| `zella_plan_discount_limit_trg()` | trigger | yes | server only |
| `zella_plan_discount_pending(p_business_id uuid)` | discount_approvals | yes | server only |
| `zella_plan_effective_price(p_business_id uuid)` | jsonb | yes | server only |
| `zella_plan_effective_prices(p_business_id uuid)` | jsonb | yes | server only |
| `zella_plan_evaluate(p_values jsonb)` | jsonb | yes | signed in |
| `zella_plan_evaluate_internal(p_values jsonb)` | jsonb | yes | server only |
| `zella_plan_fee_after_discount(p_list_cents bigint, p_discount_bp integer)` | bigint |  | server only |
| `zella_plan_includes_pack(p_business_id uuid, p_pack text)` | boolean | yes | server only |
| `zella_plan_invoice_paid(p_business_id uuid)` | boolean | yes | server only |
| `zella_plan_limit_state(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_plan_limits(p_business_id uuid)` | jsonb | yes | server only |
| `zella_plan_step_next_steps()` | jsonb | yes | signed in |
| `zella_plan_step_options()` | jsonb | yes | server only |

### `zella_platform_*` (16)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_platform_admin_audit()` | trigger | yes | server only |
| `zella_platform_admin_email_check()` | trigger | yes | server only |
| `zella_platform_admin_trigger()` | trigger | yes | server only |
| `zella_platform_alert(p_kind text, p_title text, p_detail text, p_severity text, p_business_id uuid, p_dedupe_key text, p_meta jsonb)` | uuid | yes | server only |
| `zella_platform_approver_kind(p_user uuid)` | text | yes | server only |
| `zella_platform_approvers(p_actor uuid)` | jsonb | yes | server only |
| `zella_platform_emails_check(p_secret text)` | boolean | yes | server only |
| `zella_platform_health_summary()` | jsonb | yes | signed in |
| `zella_platform_is_approver(p_user uuid)` | boolean | yes | server only |
| `zella_platform_metrics(p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | server only |
| `zella_platform_partner_guard()` | trigger | yes | server only |
| `zella_platform_partner_named()` | boolean | yes | server only |
| `zella_platform_partner_set(p_actor uuid, p_user uuid, p_reason text)` | jsonb | yes | server only |
| `zella_platform_public_info()` | jsonb | yes | anon, signed in |
| `zella_platform_vote_counts(p_user uuid, p_kind text, p_at timestamp with time zone)` | boolean | yes | server only |
| `zella_platform_weekly_summary(p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | server only |

### `zella_post_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_post_callback_digests()` | integer | yes | server only |
| `zella_post_daily_summaries()` | integer | yes | server only |
| `zella_post_team_summaries()` | integer | yes | server only |
| `zella_post_weekly_platform_report(p_now timestamp with time zone)` | integer | yes | server only |
| `zella_post_weekly_reviews()` | integer | yes | server only |

### `zella_pricing_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_pricing_content_hash(p_version text)` | text | yes | server only |
| `zella_pricing_copy(p_from text, p_to text)` | void | yes | server only |
| `zella_pricing_immutable_trg()` | trigger |  | server only |
| `zella_pricing_owner()` | uuid | yes | server only |
| `zella_pricing_publish_due()` | jsonb | yes | server only |
| `zella_pricing_publish_now(p_version text, p_by uuid)` | jsonb | yes | server only |

### `zella_process_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_process_billing_event(p_provider text, p_event_id text, p_type text, p_external_subscription_id text, p_business_id uuid, p_amount_minor bigint, p_currency text, p_external_payment_id text, p_period_start timestamp with time zone, p_period_end timestamp with time zone, p_plan_slug text, p_reason text, p_event_created timestamp with time zone, p_refund_minor bigint)` | text | yes | server only |
| `zella_process_call_usage(p_call_id uuid, p_source text, p_event_id text)` | jsonb | yes | server only |
| `zella_process_cancellations()` | integer | yes | server only |

### `zella_provider_*` (18)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_provider_bill_set(p_actor uuid, p_provider text, p_month date, p_amount_cents bigint, p_currency text, p_note text)` | jsonb | yes | server only |
| `zella_provider_bills(p_actor uuid, p_month date)` | jsonb | yes | server only |
| `zella_provider_budget_check()` | jsonb | yes | server only |
| `zella_provider_budget_set(p_actor uuid, p_provider text, p_monthly_cents bigint, p_currency text)` | jsonb | yes | server only |
| `zella_provider_budgets(p_actor uuid)` | jsonb | yes | server only |
| `zella_provider_charge_payment(p_charge_id uuid, p_kind text, p_amount_minor bigint, p_provider_ref text)` | jsonb | yes | server only |
| `zella_provider_checks_live()` | boolean | yes | server only |
| `zella_provider_cost_history(p_actor uuid, p_months integer)` | jsonb | yes | server only |
| `zella_provider_deletion_assistant_check(p_id uuid, p_claim bigint, p_meta_business text)` | text | yes | server only |
| `zella_provider_deletion_dispatch(p_id uuid, p_claim bigint)` | text | yes | server only |
| `zella_provider_deletion_hold_trg()` | trigger | yes | server only |
| `zella_provider_deletion_result(p_id uuid, p_outcome text, p_error text)` | text | yes | server only |
| `zella_provider_deletion_result(p_id uuid, p_outcome text, p_error text, p_claim bigint)` | text | yes | server only |
| `zella_provider_deletion_retry(p_actor uuid, p_id uuid, p_reason text)` | text | yes | server only |
| `zella_provider_deletions_claim(p_limit integer)` | jsonb | yes | server only |
| `zella_provider_month_spend(p_month date)` | jsonb | yes | server only |
| `zella_provider_rate_add(p_actor uuid, p_provider text, p_unit_cost numeric, p_increment integer, p_effective_from timestamp with time zone, p_note text, p_currency text)` | jsonb | yes | server only |
| `zella_provider_rates(p_actor uuid)` | jsonb | yes | server only |

### `zella_purge_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_purge_notice_claim(p_limit integer)` | TABLE(id uuid, to_email text, data jsonb, claim_token uuid) | yes | server only |
| `zella_purge_notice_finish(p_id uuid, p_claim_token uuid, p_ok boolean, p_provider_id text, p_error text)` | text | yes | server only |
| `zella_purge_notice_trg()` | trigger | yes | server only |

### `zella_quarantine_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_quarantine_erase(p_business_id uuid, p_customer_id uuid)` | integer | yes | server only |
| `zella_quarantine_event(p_provider text, p_event_type text, p_raw_ref text, p_reason text, p_recipient text, p_sender text, p_stop_keyword text, p_claimed uuid, p_mapped uuid, p_alert boolean)` | jsonb | yes | server only |
| `zella_quarantine_sweep()` | integer | yes | server only |

### `zella_queue_*` (8)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_queue_calendar_sync()` | trigger | yes | server only |
| `zella_queue_customer_message(p_business_id uuid, p_customer_id uuid, p_kind text, p_vars jsonb, p_delay interval, p_appointment_id uuid, p_dedupe interval)` | uuid | yes | server only |
| `zella_queue_customer_touches(p_limit integer)` | integer | yes | server only |
| `zella_queue_lead_reactivation(p_limit integer)` | integer | yes | server only |
| `zella_queue_no_show_followup()` | trigger | yes | server only |
| `zella_queue_platform_email(p_business uuid, p_code text, p_dedupe_key text, p_to text, p_subject text, p_html text, p_text text, p_mandatory boolean, p_user uuid, p_cc text[])` | uuid | yes | server only |
| `zella_queue_provider_deletion(p_business_id uuid, p_external_call_id text, p_reason text)` | boolean | yes | server only |
| `zella_queue_quote_followups()` | integer | yes | server only |

### `zella_receive_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_receive_inbound_email(p_key text, p_message jsonb)` | jsonb | yes | server only |
| `zella_receive_inbound_email_signed(p_key text, p_message jsonb, p_sig jsonb)` | jsonb | yes | server only |
| `zella_receive_inbound_sms(p_to text, p_from text, p_body text, p_provider_message_id text)` | jsonb | yes | server only |

### `zella_reconcile_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_reconcile_billing_events(p_limit integer)` | jsonb | yes | server only |
| `zella_reconcile_call(p_provider_call_id text, p_status_code integer, p_call jsonb)` | text | yes | server only |
| `zella_reconcile_call_usage(p_limit integer)` | jsonb | yes | server only |

### `zella_record_*` (28)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_record_activation_test(p_business_id uuid, p_ok boolean, p_detail text)` | void | yes | server only |
| `zella_record_call_cost(p_provider_call_id text, p_total_micros bigint, p_transport_micros bigint, p_stt_micros bigint, p_llm_micros bigint, p_tts_micros bigint, p_vapi_micros bigint, p_voice_provider text, p_tts_characters integer)` | jsonb | yes | server only |
| `zella_record_call_result(p_source text, p_id uuid, p_outcome text, p_provider_call_id text, p_notes text)` | text | yes | server only |
| `zella_record_call_status(p_provider_call_id text, p_status text, p_called_number text, p_vapi_phone_number_id text, p_from_number text, p_direction text, p_event_at timestamp with time zone, p_ended_reason text)` | text | yes | server only |
| `zella_record_callback_attempt(p_callback_id uuid, p_outcome text, p_provider_ref text, p_error text, p_notes text)` | text | yes | signed in |
| `zella_record_charge_payment(p_charge_id uuid, p_kind text, p_amount_minor bigint, p_method text, p_note text, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_record_consent(p_business_id uuid, p_channel text, p_status text, p_source text, p_customer_id uuid, p_phone text, p_email text, p_purpose text, p_keyword text, p_evidence jsonb)` | uuid | yes | signed in |
| `zella_record_due(p_due timestamp with time zone, p_data jsonb, p_cfg jsonb, p_tz text)` | timestamp with time zone |  | signed in |
| `zella_record_email_event(p_key text, p_event jsonb, p_event_id text)` | text | yes | server only |
| `zella_record_email_event_signed(p_key text, p_event jsonb, p_event_id text, p_sig jsonb)` | text | yes | server only |
| `zella_record_file_checked(p_file_id uuid, p_ok boolean, p_reason text, p_sha256 text, p_size bigint)` | jsonb | yes | server only |
| `zella_record_file_cleanup(p_limit integer)` | jsonb | yes | server only |
| `zella_record_file_storage_ok(p_name text, p_action text)` | boolean | yes | signed in |
| `zella_record_files_purged(p_paths text[])` | integer | yes | server only |
| `zella_record_inbound_call(p_provider_call_id text, p_called_number text, p_vapi_phone_number_id text, p_from_number text, p_started_at timestamp with time zone, p_ended_at timestamp with time zone, p_seconds integer, p_reason text, p_summary text, p_recording_url text, p_transcript text, p_wants_callback boolean)` | text | yes | server only |
| `zella_record_inbound_call(p_provider_call_id text, p_called_number text, p_vapi_phone_number_id text, p_from_number text, p_started_at timestamp with time zone, p_ended_at timestamp with time zone, p_seconds integer, p_reason text, p_summary text, p_recording_url text, p_transcript text, p_wants_callback boolean, p_caller_spoke boolean)` | text | yes | server only |
| `zella_record_payment_result(p_business_id uuid, p_ok boolean, p_provider_ref text, p_error text)` | text | yes | server only |
| `zella_record_private_grants(r crm_records)` | TABLE(target uuid, always boolean, due timestamp with time zone) | yes | server only |
| `zella_record_provider_check(p_provider text, p_ok boolean, p_detail text)` | text | yes | server only |
| `zella_record_related(p_record_id uuid)` | jsonb | yes | signed in |
| `zella_record_secrets(p_record_id uuid)` | jsonb | yes | signed in |
| `zella_record_sms_receipt(p_business_id uuid, p_external_id text, p_status text, p_error text)` | jsonb | yes | server only |
| `zella_record_status_touches_trg()` | trigger | yes | server only |
| `zella_record_tenant_mismatch(p jsonb)` | uuid | yes | server only |
| `zella_record_type_defaults_trg()` | trigger | yes | server only |
| `zella_record_type_link_check()` | trigger | yes | server only |
| `zella_record_workflow_defaults_trg()` | trigger | yes | server only |
| `zella_record_workflow_save(p_business_id uuid, p_type_key text, p_workflow jsonb)` | jsonb | yes | signed in |

### `zella_recording_*` (17)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_recording_calls_trg()` | trigger | yes | server only |
| `zella_recording_disclosure_gaps(p_business uuid)` | text[] | yes | server only |
| `zella_recording_effective(p_business uuid)` | boolean | yes | server only |
| `zella_recording_in_plan(p_business uuid)` | boolean | yes | server only |
| `zella_recording_keep_from(p_business uuid)` | timestamp with time zone | yes | signed in |
| `zella_recording_legal_set(p_actor uuid, p_approved boolean, p_disclosure text, p_disclosure_es text, p_reason text)` | jsonb | yes | server only |
| `zella_recording_legal_set(p_actor uuid, p_approved boolean, p_disclosure text, p_reason text)` | jsonb | yes | server only |
| `zella_recording_optout_neutralize(p_call_id uuid)` | void | yes | server only |
| `zella_recording_past_period(p_business uuid, p_at timestamp with time zone)` | boolean | yes | signed in |
| `zella_recording_period_days(p_business uuid)` | integer | yes | server only |
| `zella_recording_policies(p_actor uuid)` | jsonb | yes | server only |
| `zella_recording_policy_guard()` | trigger |  | server only |
| `zella_recording_policy_set(p_actor uuid, p_business uuid, p_on boolean, p_reason text)` | jsonb | yes | server only |
| `zella_recording_provider_deletion_guard()` | trigger |  | anon, signed in |
| `zella_recording_setting_guard()` | trigger |  | server only |
| `zella_recording_status(p_actor uuid, p_business uuid)` | jsonb | yes | server only |
| `zella_recording_status_body(p_business uuid, p_offer boolean)` | jsonb | yes | server only |

### `zella_recover_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_recover_failed_texts(p_limit integer)` | integer | yes | server only |
| `zella_recover_knowledge()` | integer | yes | server only |
| `zella_recover_orphaned_work()` | integer | yes | server only |
| `zella_recover_provisioning()` | integer | yes | server only |

### `zella_recurring_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_recurring_dates(p_plan recurring_plans, p_from date, p_to date)` | SETOF date |  | server only |
| `zella_recurring_generate(p_business_id uuid, p_plan_id uuid, p_through date)` | jsonb | yes | signed in |
| `zella_recurring_save(p_business_id uuid, p_id uuid, p_plan jsonb)` | uuid | yes | signed in |

### `zella_refund_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_refund_options(p_business_id uuid)` | jsonb | yes | server only |
| `zella_refund_pack_restore(p_refund_id uuid)` | void | yes | server only |
| `zella_refund_reserved(p_payment_id uuid)` | bigint | yes | server only |

### `zella_relationship_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_relationship_in_force(r customer_relationships)` | boolean |  | server only |
| `zella_relationship_revoke(p_id uuid, p_reason text)` | void | yes | signed in |
| `zella_relationship_save(p_business_id uuid, p_id uuid, p_customer_id uuid, p_record_id uuid, p_related_customer_id uuid, p_kind text, p_permissions text[], p_valid_until date, p_note text, p_expected_updated_at timestamp with time zone)` | uuid | yes | signed in |
| `zella_relationship_verify(p_id uuid, p_method text, p_related_customer_id uuid, p_kind text, p_permissions text[], p_valid_until date, p_expected_updated_at timestamp with time zone)` | void | yes | signed in |

### `zella_released_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_released_number_guard()` | trigger | yes | server only |
| `zella_released_number_record()` | trigger | yes | server only |
| `zella_released_number_record_all()` | trigger | yes | server only |

### `zella_remind_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_remind_integrations()` | integer | yes | server only |
| `zella_remind_reconnects()` | integer | yes | server only |
| `zella_remind_upcoming_callbacks()` | integer | yes | server only |

### `zella_reminder_*` (10)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_reminder_channel_stale(p_reminder_id uuid)` | boolean | yes | server only |
| `zella_reminder_hours_trg()` | trigger |  | server only |
| `zella_reminder_offsets(p_business_id uuid, p_config jsonb)` | numeric[] |  | server only |
| `zella_reminder_offsets_valid(p jsonb)` | boolean |  | server only |
| `zella_reminder_plan(p_start timestamp with time zone, p_now timestamp with time zone, p_offsets numeric[], p_business_tz text, p_recipient_tz text)` | TABLE(hours_before numeric, due_at timestamp with time zone, moved boolean, skipped text) |  | server only |
| `zella_reminder_reconcile(p_reminder_id uuid, p_sent boolean, p_note text)` | jsonb | yes | signed in |
| `zella_reminder_response(p_appointment_id uuid, p_response text, p_note text)` | text | yes | server only |
| `zella_reminder_settings_trg()` | trigger | yes | server only |
| `zella_reminder_timezone_trg()` | trigger | yes | server only |
| `zella_reminder_window(p_at timestamp with time zone, p_tz text, p_move text)` | timestamp with time zone |  | server only |

### `zella_remove_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_remove_mfa_factor(p_user_id uuid, p_factor_id uuid)` | integer | yes | server only |
| `zella_remove_record_file(p_file_id uuid)` | jsonb | yes | signed in |
| `zella_remove_waitlist_entry(p_id uuid)` | boolean | yes | signed in |

### `zella_renewal_*` (23)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_renewal_addon_on_plan(a business_addons, p_tier text)` | jsonb | yes | server only |
| `zella_renewal_catalog()` | text | yes | server only |
| `zella_renewal_change_failed(r billing_outbox)` | void | yes | server only |
| `zella_renewal_change_invoice(o jsonb, b jsonb)` | boolean | yes | server only |
| `zella_renewal_change_undo(p_checkout_id uuid, p_step text, p_reason text, p_outbox uuid)` | void | yes | server only |
| `zella_renewal_checkout_retire(p_checkout_id uuid)` | jsonb | yes | server only |
| `zella_renewal_choice(w jsonb, cur jsonb, u jsonb, p_tier text, p_interval text, p_price bigint)` | jsonb | yes | server only |
| `zella_renewal_choice_with(w jsonb, cur jsonb, u jsonb, p_tier text, p_interval text, p_price bigint, p_other bigint)` | jsonb | yes | server only |
| `zella_renewal_current(p_business_id uuid)` | jsonb | yes | server only |
| `zella_renewal_custom_plan(p_business_id uuid)` | business_plans | yes | server only |
| `zella_renewal_link_due(p_limit integer)` | integer | yes | server only |
| `zella_renewal_other_minor(p_business_id uuid)` | bigint | yes | server only |
| `zella_renewal_plan_limits(p_catalog text, p_tier text)` | jsonb | yes | server only |
| `zella_renewal_plan_values(p_catalog_version text, p_tier text, p_interval text)` | jsonb | yes | server only |
| `zella_renewal_price(p_business_id uuid, p_tier text, p_interval text)` | bigint | yes | server only |
| `zella_renewal_quote_record(p_business_id uuid, p_tier text, p_interval text, p_total_minor bigint, p_livemode boolean)` | jsonb | yes | server only |
| `zella_renewal_running_addons(p_business_id uuid, p_ref timestamp with time zone)` | SETOF business_addons | yes | server only |
| `zella_renewal_schedule_phases(c renewal_checkouts)` | jsonb | yes | server only |
| `zella_renewal_schedule_waiting(p_business_id uuid)` | renewal_checkouts | yes | server only |
| `zella_renewal_stripe_items(p_business_id uuid)` | jsonb | yes | server only |
| `zella_renewal_unused(p_business_id uuid)` | jsonb | yes | server only |
| `zella_renewal_upgrade_need(p_business_id uuid, p_tier text, p_interval text)` | jsonb | yes | server only |
| `zella_renewal_window(p_business_id uuid)` | jsonb | yes | server only |

### `zella_replace_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_replace_business_hours(p_business_id uuid, p_hours jsonb)` | void |  | server only |
| `zella_replace_calendar_busy(p_connection_id uuid, p_events jsonb)` | integer | yes | server only |
| `zella_replace_reminders(p_appointment_id uuid, p_send_confirmation boolean, p_reason text)` | void | yes | server only |

### `zella_report_*` (8)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_report_build(p_business_id uuid, p_period text, p_now timestamp with time zone)` | jsonb | yes | server only |
| `zella_report_call_failure(p_business_id uuid, p_call_id uuid, p_error text, p_context jsonb, p_phone text)` | uuid | yes | server only |
| `zella_report_incorrect_answer(p_business_id uuid, p_call_id uuid, p_what_was_wrong text, p_correct_answer text)` | uuid | yes | signed in |
| `zella_report_next_run(p_schedule_id uuid, p_now timestamp with time zone)` | timestamp with time zone | yes | server only |
| `zella_report_schedules(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_report_service_health(p_service text, p_ok boolean, p_detail text, p_verified boolean)` | uuid | yes | server only |
| `zella_report_telephony_event(p_business_id uuid, p_provider text, p_state text, p_error text, p_retryable boolean)` | jsonb | yes | server only |
| `zella_report_unanswered(p_provider_call_id text, p_business_id uuid, p_question text)` | uuid | yes | server only |

### `zella_request_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_request_activation(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_request_actor()` | uuid | yes | server only |
| `zella_request_appointment(p_business_id uuid, p_customer_id uuid, p_phone text, p_title text, p_preferred_start timestamp with time zone, p_notes text)` | uuid | yes | server only |
| `zella_request_approval(p_business_id uuid, p_action text, p_entity_id uuid, p_details jsonb)` | uuid | yes | signed in |
| `zella_request_documents(p_business uuid, p_actor uuid, p_missing text[], p_cooldown_hours integer, p_to text, p_subject text, p_html text, p_text text)` | jsonb | yes | server only |
| `zella_request_time_off(p_business_id uuid, p_staff_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_reason text)` | uuid | yes | signed in |

### `zella_reschedule_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_reschedule_appointment(p_appointment_id uuid, p_start timestamp with time zone, p_staff_id uuid, p_requested_by text)` | jsonb | yes | signed in |
| `zella_reschedule_attend(p_token text, p_action text)` | jsonb | yes | server only |
| `zella_reschedule_callback(p_callback_id uuid, p_new_time timestamp with time zone)` | timestamp with time zone | yes | signed in |
| `zella_reschedule_confirm(p_token text, p_start timestamp with time zone)` | jsonb | yes | server only |
| `zella_reschedule_line(p_appointment_id uuid)` | text | yes | server only |
| `zella_reschedule_lookup(p_token text)` | jsonb | yes | server only |
| `zella_reschedule_slots(p_token text, p_days integer)` | jsonb | yes | server only |

### `zella_resolve_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_resolve_answer_report(p_report_id uuid, p_fixed boolean)` | boolean | yes | signed in |
| `zella_resolve_channel_review(p_automation_id uuid, p_choice text, p_consent_confirmed boolean)` | jsonb | yes | signed in |
| `zella_resolve_duplicate(p_review_id uuid, p_action text)` | uuid | yes | signed in |
| `zella_resolve_incident(p_incident_id uuid, p_note text)` | void | yes | signed in |
| `zella_resolve_platform_alerts(p_kind text, p_business_id uuid, p_dedupe_key text, p_note text)` | integer | yes | server only |
| `zella_resolve_template(p_business_id uuid, p_key text, p_channel text, p_locale text)` | message_templates | yes | server only |

### `zella_resource_*` (9)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_resource_block_guard()` | trigger | yes | server only |
| `zella_resource_day(p_business_id uuid, p_day date)` | jsonb | yes | signed in |
| `zella_resource_free(p_resource uuid, p_start timestamp with time zone, p_end timestamp with time zone, p_party integer, p_ignore uuid)` | boolean | yes | server only |
| `zella_resource_guard()` | trigger | yes | server only |
| `zella_resource_needs_save(p_business_id uuid, p_needs jsonb)` | integer | yes | signed in |
| `zella_resource_pick(p_business_id uuid, p_service text, p_start timestamp with time zone, p_end timestamp with time zone, p_party integer, p_ignore uuid)` | uuid[] | yes | server only |
| `zella_resource_save(p_business_id uuid, p_id uuid, p_name text, p_kind text, p_capacity integer, p_buffer_minutes integer, p_notes text, p_sort_order integer, p_active boolean)` | uuid | yes | signed in |
| `zella_resource_usage(p_capacity integer, p_party integer)` | integer |  | signed in |
| `zella_resource_used(p_resource uuid, p_start timestamp with time zone, p_end timestamp with time zone, p_ignore uuid)` | integer | yes | server only |

### `zella_retention_*` (18)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_retention_auto_run()` | jsonb | yes | server only |
| `zella_retention_candidates(p_class text, p_cutoff timestamp with time zone)` | TABLE(source text, row_id uuid, business_id uuid, dated timestamp with time zone) | yes | server only |
| `zella_retention_due()` | jsonb | yes | server only |
| `zella_retention_on_hold(p_business uuid)` | boolean | yes | server only |
| `zella_retention_overview(p_actor uuid)` | jsonb | yes | server only |
| `zella_retention_policy_set(p_actor uuid, p_class text, p_days integer, p_status text, p_reason text)` | jsonb | yes | server only |
| `zella_retention_preview(p_actor uuid, p_class text, p_limit integer)` | jsonb | yes | server only |
| `zella_retention_run_approve(p_actor uuid, p_run uuid, p_reason text)` | jsonb | yes | server only |
| `zella_retention_run_cancel(p_actor uuid, p_run uuid, p_reason text)` | jsonb | yes | server only |
| `zella_retention_run_execute(p_actor uuid, p_run uuid, p_confirm text)` | jsonb | yes | server only |
| `zella_retention_run_files_done(p_actor uuid, p_run uuid, p_removed text[], p_error text)` | jsonb | yes | server only |
| `zella_retention_run_files_resume(p_actor uuid, p_run uuid)` | text[] | yes | server only |
| `zella_retention_run_request(p_actor uuid, p_class text, p_reason text)` | jsonb | yes | server only |
| `zella_retention_runs(p_actor uuid, p_limit integer)` | jsonb | yes | server only |
| `zella_retention_scan(p_limit integer)` | integer | yes | server only |
| `zella_retention_setting_guard()` | trigger |  | server only |
| `zella_retention_summary(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_retention_switch_set(p_actor uuid, p_on boolean, p_reason text)` | jsonb | yes | server only |

### `zella_retry_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_retry_automation_run(p_run_id uuid)` | text | yes | signed in |
| `zella_retry_dead_letter(p_id uuid)` | boolean | yes | signed in |
| `zella_retry_event(p_event_id uuid, p_reason text)` | text | yes | signed in |
| `zella_retry_failed(p_business_id uuid, p_kind text, p_id uuid)` | text | yes | signed in |
| `zella_retry_provisioning(p_business uuid, p_step text, p_actor uuid)` | jsonb | yes | server only |
| `zella_retry_provisioning_due()` | integer | yes | server only |

### `zella_review_*` (22)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_review_add(p_business_id uuid, p_site text, p_author text, p_rating integer, p_body text)` | uuid | yes | signed in |
| `zella_review_after_insert()` | trigger | yes | server only |
| `zella_review_before_insert()` | trigger | yes | server only |
| `zella_review_call_insight(p_insight_id uuid, p_action text)` | jsonb | yes | signed in |
| `zella_review_claim_ai(p_limit integer)` | jsonb | yes | server only |
| `zella_review_claim_fetch(p_limit integer)` | jsonb | yes | server only |
| `zella_review_claim_posts(p_limit integer)` | jsonb | yes | server only |
| `zella_review_decide(p_review_id uuid, p_action text, p_reply text)` | text | yes | signed in |
| `zella_review_fetch_now(p_business_id uuid)` | text | yes | server only |
| `zella_review_ingest(p_business_id uuid, p_status_code integer, p_items jsonb)` | jsonb | yes | server only |
| `zella_review_ingest_for(p_business_id uuid, p_claim uuid, p_status_code integer, p_items jsonb, p_next_page text)` | jsonb | yes | server only |
| `zella_review_post_begin(p_review_id uuid, p_claim uuid, p_sign_in uuid)` | jsonb | yes | server only |
| `zella_review_post_found_reply(p_review_id uuid, p_claim uuid, p_name text, p_existing_reply text)` | text | yes | server only |
| `zella_review_post_not_sent(p_review_id uuid, p_claim uuid, p_stage text, p_status_code integer)` | text | yes | server only |
| `zella_review_post_release(p_review_id uuid, p_claim uuid)` | text | yes | server only |
| `zella_review_post_result(p_review_id uuid, p_status_code integer)` | text | yes | server only |
| `zella_review_post_result_for(p_review_id uuid, p_claim uuid, p_status_code integer)` | text | yes | server only |
| `zella_review_sample(p_sample_id uuid, p_verdict text, p_note text)` | boolean | yes | signed in |
| `zella_review_save_ai_draft(p_review_id uuid, p_draft text)` | text | yes | server only |
| `zella_review_source_save(p_business_id uuid, p_account_id text, p_location_id text, p_active boolean)` | boolean | yes | server only |
| `zella_review_template(p_rating integer, p_author text, p_business_id uuid)` | text | yes | server only |
| `zella_review_work_waiting()` | integer | yes | server only |

### `zella_rollback_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_rollback_agent_config(p_version_id uuid)` | integer | yes | signed in |
| `zella_rollback_approval_use(p_migration text)` | uuid | yes | server only |
| `zella_rollback_approve(p_actor uuid, p_migration text, p_reason text)` | jsonb | yes | server only |
| `zella_rollback_owner(p_actor uuid)` | boolean | yes | server only |

### `zella_run_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_run_daily_reports(p_now timestamp with time zone)` | integer | yes | server only |
| `zella_run_industry_timers()` | integer | yes | server only |
| `zella_run_permission_check()` | integer | yes | server only |
| `zella_run_schedule_group(p_group text)` | jsonb | yes | server only |
| `zella_run_scheduled_job(p_job text)` | text | yes | server only |
| `zella_run_tenant_check()` | integer | yes | server only |

### `zella_save_*` (16)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_save_agent_config_draft(p_agent_id uuid, p_config jsonb)` | uuid | yes | signed in |
| `zella_save_assignment_rules(p_business_id uuid, p_mode text, p_roles text[], p_alert_minutes integer)` | jsonb | yes | signed in |
| `zella_save_business_hours(p_business_id uuid, p_hours jsonb)` | integer | yes | signed in |
| `zella_save_business_profile(p_business_id uuid, p_fields jsonb)` | jsonb | yes | signed in |
| `zella_save_call_insight(p_call_id uuid, p_result jsonb)` | jsonb | yes | server only |
| `zella_save_combinations(p_business_id uuid, p_combinations jsonb)` | jsonb | yes | signed in |
| `zella_save_industry_rule(p_business_id uuid, p_name text, p_trigger_type text, p_config jsonb, p_enabled boolean)` | uuid | yes | signed in |
| `zella_save_my_display_timezone(p_zone text)`<br>The signed-in person saves their own display time zone (display only; null follows the device). | jsonb | yes | signed in |
| `zella_save_my_profile(p_first_name text, p_last_name text, p_phone text)` | jsonb | yes | signed in |
| `zella_save_qualification(p_customer_id uuid, p_answers jsonb)` | text | yes | signed in |
| `zella_save_record(p_business_id uuid, p_type_key text, p_id uuid, p_title text, p_status text, p_customer_id uuid, p_assigned_to uuid, p_due_at timestamp with time zone, p_data jsonb)` | jsonb | yes | signed in |
| `zella_save_record_type(p_business_id uuid, p_key text, p_patch jsonb)` | jsonb | yes | signed in |
| `zella_save_tables(p_business_id uuid, p_tables jsonb)` | jsonb | yes | signed in |
| `zella_save_template(p_business_id uuid, p_key text, p_channel text, p_body text, p_subject text, p_locale text)` | uuid | yes | signed in |
| `zella_save_terminology(p_business_id uuid, p_words jsonb)` | jsonb | yes | signed in |
| `zella_save_usage_preferences(p_business_id uuid, p_thresholds integer[], p_mode text, p_spend_limit_cents bigint, p_fallback text)` | jsonb | yes | signed in |

### `zella_schedule_*` (10)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_schedule_audit(p_business_id uuid, p_action text, p_entity text, p_id uuid, p_new jsonb)` | void | yes | server only |
| `zella_schedule_calendar_pulls()` | integer | yes | server only |
| `zella_schedule_can_manage(p_business_id uuid)` | boolean | yes | signed in |
| `zella_schedule_can_work(p_business_id uuid)` | boolean | yes | signed in |
| `zella_schedule_discounts(p jsonb)` | jsonb |  | server only |
| `zella_schedule_phases(p_business_id uuid, ph jsonb, p_from text, p_to text, p_from_interval text, p_to_interval text, p_anchor boolean)` | jsonb | yes | server only |
| `zella_schedule_release_state(p_keys text[])` | text | yes | server only |
| `zella_schedule_released_already(b billing_outbox)` | boolean |  | server only |
| `zella_schedule_reminders(p_appointment_id uuid, p_config jsonb, p_reason text)` | integer | yes | server only |
| `zella_schedule_tax_rates(p jsonb)` | jsonb |  | server only |

### `zella_send_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_send_gap_reports()` | integer | yes | server only |
| `zella_send_purpose(p_business_id uuid, p_meta jsonb)` | text | yes | server only |
| `zella_send_refused(p_business_id uuid, p_customer_id uuid, p_channel text, p_purpose text, p_meta jsonb, p_number text)` | text | yes | server only |

### `zella_set_*` (28)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_set_alert_status(p_id uuid, p_status text, p_user uuid, p_note text)` | boolean | yes | server only |
| `zella_set_appointment_record(p_appointment_id uuid, p_record_id uuid)` | jsonb | yes | signed in |
| `zella_set_attendance(p_appointment_id uuid, p_action text, p_reason text, p_staff_id uuid)` | text | yes | signed in |
| `zella_set_automation(p_business_id uuid, p_automation_id uuid, p_enabled boolean, p_config jsonb)` | jsonb | yes | signed in |
| `zella_set_business_logo(p_business_id uuid, p_url text)` | text | yes | signed in |
| `zella_set_business_modules(p_business_id uuid, p_enabled uuid[])` | integer | yes | server only |
| `zella_set_business_size(p_business_id uuid, p_size text)` | void | yes | signed in |
| `zella_set_call_content_access(p_business_id uuid, p_staff boolean)` | boolean | yes | signed in |
| `zella_set_capability(p_business_id uuid, p_key text, p_enabled boolean)` | jsonb | yes | signed in |
| `zella_set_charge_status(p_charge_id uuid, p_status text, p_reason text)` | jsonb | yes | signed in |
| `zella_set_contact_preferences(p_business_id uuid, p_customer_id uuid, p_preferred text, p_do_not_sms boolean, p_do_not_email boolean, p_do_not_call boolean)` | jsonb | yes | signed in |
| `zella_set_customer_channel(p_business_id uuid, p_customer_id uuid, p_channel text)` | void | yes | signed in |
| `zella_set_gap_suggestion(p_gap_id uuid, p_answer text, p_title text, p_kind text, p_source text, p_confidence text)` | boolean | yes | server only |
| `zella_set_incident_public(p_incident_id uuid, p_public boolean, p_message text, p_component text)` | boolean | yes | signed in |
| `zella_set_industry_rules(p_business_id uuid, p_rules jsonb)` | integer | yes | signed in |
| `zella_set_integration(p_business_id uuid, p_integration_id uuid, p_action text)` | text | yes | signed in |
| `zella_set_lead_plan(p_customer_id uuid, p_priority text, p_next_follow_up_at timestamp with time zone, p_clear_follow_up boolean)` | boolean | yes | signed in |
| `zella_set_lead_stage(p_customer_id uuid, p_stage text, p_reason text, p_reengage_days integer)` | text | yes | signed in |
| `zella_set_live_notice(p_business_id uuid, p_kind text, p_message text, p_hours integer)` | uuid | yes | signed in |
| `zella_set_member_away(p_business_id uuid, p_user_id uuid, p_until timestamp with time zone)` | boolean | yes | signed in |
| `zella_set_message_policy(p_business_id uuid, p_patch jsonb)` | jsonb | yes | signed in |
| `zella_set_my_avatar(p_url text)` | text | yes | signed in |
| `zella_set_my_notification_pref(p_business_id uuid, p_kind text, p_email boolean)` | boolean | yes | signed in |
| `zella_set_my_sms_alerts(p_business_id uuid, p_enabled boolean)` | boolean | yes | signed in |
| `zella_set_quote_status(p_quote_id uuid, p_status text)` | text | yes | signed in |
| `zella_set_record_status(p_id uuid, p_status text, p_note text)` | boolean | yes | signed in |
| `zella_set_report_schedule(p_business_id uuid, p_kind text, p_patch jsonb)` | jsonb | yes | signed in |
| `zella_set_review_link(p_business_id uuid, p_url text)` | void | yes | signed in |

### `zella_setup_*` (34)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_setup_automation_plan(p_actor uuid, p_business_id uuid)` | jsonb | yes | server only |
| `zella_setup_automation_status(p_kind text, p_enabled boolean, p_current text, p_onboarding_status text, p_is_active boolean, p_suspended_at timestamp with time zone, p_cancelled_at timestamp with time zone, p_start_on_save boolean, OUT status text, OUT paused_by_suspension boolean)` | record |  | server only |
| `zella_setup_closure_add(p_actor uuid, p_business_id uuid, p_starts_on date, p_ends_on date, p_label text, p_opens time without time zone, p_closes time without time zone)` | uuid | yes | server only |
| `zella_setup_closure_delete(p_actor uuid, p_business_id uuid, p_closure_id uuid)` | boolean | yes | server only |
| `zella_setup_closures(p_actor uuid, p_business_id uuid)` | jsonb | yes | server only |
| `zella_setup_disabled_tools(p_business_id uuid)` | jsonb | yes | server only |
| `zella_setup_fallback_patch(p_setup_number text, p_current_number text, p_current_from_setup text)` | jsonb |  | server only |
| `zella_setup_finish_problems(p_business_id uuid)` | jsonb | yes | server only |
| `zella_setup_knowledge_sync(p_business_id uuid)` | integer | yes | server only |
| `zella_setup_knowledge_trg()` | trigger | yes | server only |
| `zella_setup_language_apply(p_business_id uuid, p_language text, p_greeting text)` | jsonb | yes | server only |
| `zella_setup_language_check(p_language text, p_greeting text)` | jsonb |  | server only |
| `zella_setup_live_sync(p_business_id uuid)` | jsonb | yes | server only |
| `zella_setup_load_ai_texting(p_actor uuid, p_business_id uuid)` | jsonb | yes | server only |
| `zella_setup_plan_saved(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_setup_save_ai_texting(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)` | jsonb | yes | server only |
| `zella_setup_save_authorize(p_actor uuid)` | uuid | yes | server only |
| `zella_setup_save_automations(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)` | jsonb | yes | server only |
| `zella_setup_save_business(p_actor uuid, p_business_id uuid, p_values jsonb, p_creation_key uuid, p_context jsonb)` | jsonb | yes | server only |
| `zella_setup_save_done(p_business_id uuid, p_step text, p_before text, p_ladder text, p_actor uuid, p_action text, p_audit jsonb, p_context jsonb, p_pending text)` | void | yes | server only |
| `zella_setup_save_integrations(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)` | jsonb | yes | server only |
| `zella_setup_save_mark(p_business_id uuid, p_step text, p_before text)` | void | yes | server only |
| `zella_setup_save_operations(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)` | jsonb | yes | server only |
| `zella_setup_save_owner(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)` | jsonb | yes | server only |
| `zella_setup_save_receptionist(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)` | jsonb | yes | server only |
| `zella_setup_save_spam(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)` | jsonb | yes | server only |
| `zella_setup_save_team(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)` | jsonb | yes | server only |
| `zella_setup_save_terminology(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)` | jsonb | yes | server only |
| `zella_setup_save_texting(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb)` | jsonb | yes | server only |
| `zella_setup_spam_write(p_business_id uuid, p_input jsonb, p_actor uuid)` | jsonb | yes | server only |
| `zella_setup_test_call_request(p_actor uuid, p_business uuid, p_number uuid, p_reason text)` | jsonb | yes | server only |
| `zella_setup_test_calls(p_actor uuid, p_business uuid)` | jsonb | yes | server only |
| `zella_setup_transfer_patch(p_transfer_type text, p_transfer_phone text, p_integrations_number text, p_owner_phone text, p_current_number text, p_current_source text)` | jsonb |  | server only |
| `zella_setup_voice_apply(p_business_id uuid, p_voice_id text, p_actor uuid)` | jsonb | yes | server only |

### `zella_shared_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_shared_number_stop(p_from text, p_keyword text, p_provider_message_id text)` | jsonb | yes | server only |
| `zella_shared_opt_out(p_business_id uuid, p_customer_id uuid, p_digits text, p_email text, p_channel text, p_purpose text)` | boolean | yes | server only |
| `zella_shared_sms_number()` | text | yes | server only |

### `zella_signup_*` (91)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_signup_addons_ended_trg()` | trigger | yes | server only |
| `zella_signup_addons_record(p_checkout_id uuid)` | integer | yes | server only |
| `zella_signup_addons_refund_trg()` | trigger | yes | server only |
| `zella_signup_area_code(a signup_applications)` | text |  | server only |
| `zella_signup_audit(a signup_applications, p_action text, p_data jsonb)` | void | yes | server only |
| `zella_signup_auto_decide(p_app uuid)` | jsonb | yes | server only |
| `zella_signup_automation_inputs(p_business uuid)` | jsonb | yes | server only |
| `zella_signup_bucket(a signup_applications)` | text |  | server only |
| `zella_signup_business_save(p jsonb, p_key uuid)` | jsonb | yes | signed in |
| `zella_signup_checklist_advance(p_app uuid)` | text | yes | server only |
| `zella_signup_checklist_gate(p_action text)` | signup_applications | yes | server only |
| `zella_signup_checklist_items(a signup_applications)` | jsonb | yes | server only |
| `zella_signup_checklist_status()` | jsonb | yes | signed in |
| `zella_signup_checkout_agree(p_consent_hash text, p_expected_total_minor bigint)` | jsonb | yes | signed in |
| `zella_signup_checkout_continue(p_checkout_id uuid, p_livemode boolean)` | uuid | yes | server only |
| `zella_signup_checkout_preview()` | jsonb | yes | signed in |
| `zella_signup_checkout_quote(a signup_applications)` | jsonb | yes | server only |
| `zella_signup_checkout_start(p_idempotency_key text, p_expected_total_minor bigint)` | jsonb | yes | signed in |
| `zella_signup_checkout_status()` | jsonb | yes | signed in |
| `zella_signup_consent(p_kind text, p_version text, p_hash text, p_accept boolean)` | jsonb | yes | signed in |
| `zella_signup_draft_activity_trg()` | trigger | yes | server only |
| `zella_signup_draft_confirm(p_key text)` | jsonb | yes | signed in |
| `zella_signup_draft_marks()` | jsonb | yes | signed in |
| `zella_signup_draft_notice(p_app uuid, p_code text)` | boolean | yes | server only |
| `zella_signup_draft_purge(p_app uuid, p_reason text, p_by uuid)` | text | yes | server only |
| `zella_signup_draft_step(a signup_applications)` | jsonb |  | server only |
| `zella_signup_draft_sweep()` | jsonb | yes | server only |
| `zella_signup_email_exists(p_email text, p_ip text)` | boolean | yes | server only |
| `zella_signup_flag(p_app uuid)` | jsonb | yes | server only |
| `zella_signup_fresh_code()` | boolean |  | server only |
| `zella_signup_gate(p_action text, p_need integer)` | signup_applications | yes | server only |
| `zella_signup_hold_canceled(e billing_events, o jsonb, l billing_stripe_links)` | text | yes | server only |
| `zella_signup_hold_deadline(p_held timestamp with time zone, p_capture_before timestamp with time zone)` | timestamp with time zone |  | server only |
| `zella_signup_hold_link(o jsonb, p_livemode boolean)` | billing_stripe_links | yes | server only |
| `zella_signup_hold_notice(p_app uuid, p_code text)` | void | yes | server only |
| `zella_signup_hold_recorded(e billing_events, o jsonb, l billing_stripe_links)` | text | yes | server only |
| `zella_signup_hold_release(p_app uuid, p_reason text)` | text | yes | server only |
| `zella_signup_hold_session_completed(e billing_events, o jsonb, l billing_stripe_links)` | text | yes | server only |
| `zella_signup_hold_state(a signup_applications)` | text |  | server only |
| `zella_signup_hold_sweep()` | jsonb | yes | server only |
| `zella_signup_html(p text)` | text |  | server only |
| `zella_signup_identity_document_add(p_business_id uuid, p_user uuid, p_kind text, p_path text, p_file_name text, p_mime text, p_size integer)` | jsonb | yes | server only |
| `zella_signup_identity_upload_check(p_business_id uuid, p_kind text)` | jsonb | yes | signed in |
| `zella_signup_is_draft(a signup_applications)` | boolean |  | server only |
| `zella_signup_job_step(p_app uuid, p_key text, p_state text)` | void | yes | server only |
| `zella_signup_live_guard()` | trigger | yes | server only |
| `zella_signup_mask_email(p text)` | text |  | server only |
| `zella_signup_norm_address(p_line text, p_city text, p_state text, p_zip text)` | text |  | server only |
| `zella_signup_norm_domain(p text)` | text |  | server only |
| `zella_signup_norm_name(p text)` | text |  | server only |
| `zella_signup_norm_phone(p text)` | text |  | server only |
| `zella_signup_notifications_save(p jsonb)` | jsonb | yes | signed in |
| `zella_signup_number_claim(p_limit integer)` | jsonb | yes | server only |
| `zella_signup_number_error(p_job uuid, p_token uuid, p_error text)` | jsonb | yes | server only |
| `zella_signup_number_found(p_job uuid, p_token uuid, p_e164 text, p_rule text, p_region text)` | jsonb | yes | server only |
| `zella_signup_number_key(j signup_provision_jobs)` | uuid |  | server only |
| `zella_signup_number_none(p_job uuid, p_token uuid, p_tried jsonb)` | jsonb | yes | server only |
| `zella_signup_number_order(p_job uuid, p_e164 text, p_rule text, p_region text)` | jsonb | yes | server only |
| `zella_signup_number_place_claim(p_limit integer)` | jsonb | yes | server only |
| `zella_signup_number_place_finish(p_job uuid, p_order uuid, p_outcome text, p_order_id text, p_number_id text, p_vapi_id text, p_error text)` | jsonb | yes | server only |
| `zella_signup_number_reserve(p_choice text, p jsonb)` | jsonb | yes | signed in |
| `zella_signup_number_search_of(p_job uuid, p_token uuid)` | jsonb | yes | server only |
| `zella_signup_number_worker_check(p_secret text)` | boolean | yes | server only |
| `zella_signup_on_checkout_paid()` | trigger | yes | server only |
| `zella_signup_open_states()` | text[] |  | server only |
| `zella_signup_owner_seat(j signup_provision_jobs)` | void | yes | server only |
| `zella_signup_plan_choose(p_tier text, p_interval text, p_addons text[])` | jsonb | yes | signed in |
| `zella_signup_provision_actor(j signup_provision_jobs)` | uuid | yes | server only |
| `zella_signup_provision_context(j signup_provision_jobs)` | void | yes | server only |
| `zella_signup_provision_draft(j signup_provision_jobs)` | void | yes | server only |
| `zella_signup_provision_set(p_job uuid, p_key text, p_patch jsonb)` | void | yes | server only |
| `zella_signup_provision_start(a signup_applications, p_model text, p_actor uuid)` | uuid | yes | server only |
| `zella_signup_provision_sweep(p_limit integer)` | jsonb | yes | server only |
| `zella_signup_provision_tick(p_job uuid)` | jsonb | yes | server only |
| `zella_signup_provision_words(p_key text, p_state text, p_reason text)` | text |  | server only |
| `zella_signup_rank(p text)` | integer |  | server only |
| `zella_signup_reasons()` | jsonb |  | server only |
| `zella_signup_refund_promise()` | text |  | server only |
| `zella_signup_refund_settled_trg()` | trigger | yes | server only |
| `zella_signup_refund_state(p_application uuid)` | jsonb | yes | server only |
| `zella_signup_review_confirm(p_hashes jsonb)` | jsonb | yes | signed in |
| `zella_signup_risk_words(p jsonb)` | jsonb |  | server only |
| `zella_signup_setup_inputs(p_app uuid)` | jsonb | yes | server only |
| `zella_signup_staff_notes_append_only()` | trigger |  | server only |
| `zella_signup_start()` | jsonb | yes | signed in |
| `zella_signup_status()` | jsonb | yes | signed in |
| `zella_signup_submit()` | jsonb | yes | signed in |
| `zella_signup_teach_save(p_section text, p_content jsonb, p_confirmed boolean)` | jsonb | yes | signed in |
| `zella_signup_test_call_request()` | jsonb | yes | signed in |
| `zella_signup_voice_save(p_voice_id text, p_languages text[], p_name text, p_greeting text)` | jsonb | yes | signed in |
| `zella_signup_week_problem(p_days jsonb)` | text |  | server only |

### `zella_siva_*` (13)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_siva_agent(p_business_id uuid, p_change boolean)` | uuid | yes | server only |
| `zella_siva_answering(p_business_id uuid, p_calls boolean, p_texts boolean)` | jsonb | yes | signed in |
| `zella_siva_changes(p_was jsonb, p_now jsonb)` | text[] |  | server only |
| `zella_siva_draft(p_agent_id uuid)` | agent_config_versions | yes | server only |
| `zella_siva_draft_discard(p_business_id uuid, p_state text)` | jsonb | yes | signed in |
| `zella_siva_draft_move(p_draft uuid, p_back boolean)` | void | yes | server only |
| `zella_siva_draft_save(p_business_id uuid, p_config jsonb, p_state text)` | jsonb | yes | signed in |
| `zella_siva_hold(p_business_id uuid, p_state text)` | uuid | yes | server only |
| `zella_siva_page(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_siva_publish(p_business_id uuid, p_state text)` | jsonb | yes | signed in |
| `zella_siva_restore(p_business_id uuid, p_version_id uuid, p_state text)` | jsonb | yes | signed in |
| `zella_siva_state(p_agent_id uuid)` | text | yes | server only |
| `zella_siva_week(p_business_id uuid)` | jsonb | yes | signed in |

### `zella_skip_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_skip_followup_task(p_task_id uuid, p_business_id uuid, p_claim_token text, p_reason text)` | text | yes | server only |
| `zella_skip_followup_task(p_task_id uuid, p_reason text)` | text | yes | server only |
| `zella_skip_reminder(p_reminder_id uuid, p_business_id uuid, p_claim_token text, p_reason text)` | text | yes | server only |
| `zella_skip_reminder(p_reminder_id uuid, p_reason text)` | text | yes | server only |

### `zella_sms_*` (18)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_sms_add_stop_line(p_body text, p_locale text)` | text |  | server only |
| `zella_sms_code_before_stop(p_body text)` | text |  | server only |
| `zella_sms_destination(p_phone text)` | text |  | server only |
| `zella_sms_e164(p text)` | text |  | server only |
| `zella_sms_finish(p_body text, p_code_added boolean)` | text |  | server only |
| `zella_sms_fit(p_body text)` | text |  | server only |
| `zella_sms_has_stop_line(p_body text, p_locale text)` | boolean |  | server only |
| `zella_sms_log_body(p_body text)` | text |  | server only |
| `zella_sms_parts(p_body text)` | integer |  | signed in |
| `zella_sms_queue_reply(p_business_id uuid, p_customer_id uuid, p_conversation_id uuid, p_body text)` | uuid | yes | server only |
| `zella_sms_range(p_phone text)` | text |  | server only |
| `zella_sms_range_check(p_to text)` | jsonb | yes | server only |
| `zella_sms_stop_keyword(p_body text)` | text |  | server only |
| `zella_sms_stop_last(p_body text)` | integer |  | server only |
| `zella_sms_stop_line(p_locale text)` | text |  | server only |
| `zella_sms_stop_line_at(p_body text, p_line text)` | SETOF integer |  | server only |
| `zella_sms_stop_line_key(p_business_id uuid, p_phone text)` | text |  | server only |
| `zella_sms_stop_line_release_trg()` | trigger | yes | server only |

### `zella_spam_*` (35)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_spam_ai_eligible(p_incident_id uuid)` | boolean | yes | server only |
| `zella_spam_assess(p_business_id uuid, p_channel text, p_phone text, p_email text, p_text text, p_extra jsonb)` | jsonb | yes | server only |
| `zella_spam_assign(p_incident_id uuid, p_user_id uuid)` | void | yes | signed in |
| `zella_spam_booking_guard()` | trigger | yes | server only |
| `zella_spam_booking_record()` | trigger | yes | server only |
| `zella_spam_call_trg()` | trigger | yes | server only |
| `zella_spam_claim_work(p_limit integer)` | jsonb | yes | server only |
| `zella_spam_config(p_business_id uuid)` | jsonb | yes | server only |
| `zella_spam_conversation_trg()` | trigger | yes | server only |
| `zella_spam_email_trg()` | trigger | yes | server only |
| `zella_spam_finish_work(p_incident_id uuid, p_claim uuid, p_result jsonb)` | jsonb | yes | server only |
| `zella_spam_hold(p_business uuid, p_call uuid, p_customer uuid, p_number text, p_reason text, p_created_by text)` | text | yes | server only |
| `zella_spam_hold_callback_trg()` | trigger | yes | server only |
| `zella_spam_hold_event_trg()` | trigger | yes | server only |
| `zella_spam_hold_task_trg()` | trigger | yes | server only |
| `zella_spam_hourly()` | jsonb | yes | server only |
| `zella_spam_kick_trg()` | trigger | yes | server only |
| `zella_spam_list_add(p_business_id uuid, p_list text, p_channel text, p_value text, p_reason text, p_hours integer, p_incident_id uuid)` | uuid | yes | signed in |
| `zella_spam_list_remove(p_entry_id uuid)` | void | yes | signed in |
| `zella_spam_listed(p_business_id uuid, p_channel text, p_phone text, p_email text)` | jsonb | yes | server only |
| `zella_spam_mask(p_sender text)` | text |  | server only |
| `zella_spam_note(p_incident_id uuid, p_note text)` | uuid | yes | signed in |
| `zella_spam_overview(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_spam_queue_trg()` | trigger | yes | server only |
| `zella_spam_record(p_business_id uuid, p_channel text, p_phone text, p_email text, p_display text, p_customer_id uuid, p_source_table text, p_source_id uuid, p_assessment jsonb)` | uuid | yes | server only |
| `zella_spam_reply_guard()` | trigger | yes | server only |
| `zella_spam_reports_due(p_limit integer)` | TABLE(business_id uuid, business_name text, week_start date) | yes | server only |
| `zella_spam_review(p_incident_id uuid, p_status text, p_note text, p_block boolean)` | jsonb | yes | signed in |
| `zella_spam_save_report(p_business_id uuid, p_week_start date, p_title text, p_body text)` | jsonb | yes | server only |
| `zella_spam_sender_facts(p_incident_id uuid)` | jsonb | yes | server only |
| `zella_spam_settings_get(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_spam_settings_save(p_business_id uuid, p_settings jsonb)` | jsonb | yes | signed in |
| `zella_spam_sms_trg()` | trigger | yes | server only |
| `zella_spam_work_waiting()` | integer | yes | server only |
| `zella_spam_workflow_live()` | boolean | yes | server only |

### `zella_staff_*` (31)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_staff_add_customer(p_business_id uuid, p_first_name text, p_last_name text, p_phone text, p_email text, p_notes text)` | jsonb | yes | signed in |
| `zella_staff_add_lead(p_business_id uuid, p_first_name text, p_last_name text, p_phone text, p_email text, p_source text, p_notes text)` | jsonb | yes | signed in |
| `zella_staff_create_callback(p_business_id uuid, p_contact_number text, p_summary text, p_preferred_at timestamp with time zone, p_customer_id uuid, p_priority text)` | uuid | yes | signed in |
| `zella_staff_create_task(p_business_id uuid, p_customer_id uuid, p_title text, p_due_at timestamp with time zone, p_assigned_to uuid, p_priority text)` | uuid | yes | signed in |
| `zella_staff_deactivate(p_business_id uuid, p_staff_id uuid, p_remove_access boolean, p_reassign_to uuid)` | bigint | yes | signed in |
| `zella_staff_deactivated()` | trigger | yes | server only |
| `zella_staff_gate(p_business_id uuid, p_need text)` | text | yes | server only |
| `zella_staff_invite_fail(p_invitation_id uuid, p_error text)` | text | yes | server only |
| `zella_staff_invite_finalize(p_invitation_id uuid, p_actor uuid, p_auth_user_id uuid, p_existing_account boolean)` | text | yes | server only |
| `zella_staff_invite_person(p_business_id uuid, p_staff_id uuid, p_role text)` | uuid | yes | signed in |
| `zella_staff_invite_resend(p_invitation uuid, p_actor uuid, p_send_limits jsonb)` | text | yes | server only |
| `zella_staff_joined_link()` | trigger | yes | server only |
| `zella_staff_leave_guard()` | trigger | yes | server only |
| `zella_staff_link(p_business_id uuid, p_staff_id uuid, p_user_id uuid)` | void | yes | signed in |
| `zella_staff_link_guard()` | trigger |  | server only |
| `zella_staff_locations_set(p_staff uuid, p_locations uuid[], p_reason text, p_expected uuid[])` | jsonb | yes | signed in |
| `zella_staff_may_work(p_business_id uuid, p_assigned_to uuid, p_nobody boolean)` | boolean | yes | server only |
| `zella_staff_member_problem(p_name text, p_title text, p_phone text, p_email text)` | text |  | server only |
| `zella_staff_member_rules()` | trigger | yes | server only |
| `zella_staff_mine(p_business_id uuid)` | uuid | yes | server only |
| `zella_staff_name(p_user_id uuid)` | text | yes | server only |
| `zella_staff_page(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_staff_person(p_business_id uuid, p_staff_id uuid)` | jsonb | yes | signed in |
| `zella_staff_role_set(p_business_id uuid, p_user_id uuid, p_role text, p_expected text)` | text | yes | signed in |
| `zella_staff_schedule(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_staff_scorecards(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_staff_sms_off_reason()` | text | yes | server only |
| `zella_staff_text_rate_limited(p_message_id uuid, p_reason text)` | text | yes | server only |
| `zella_staff_text_reconcile(p_message_id uuid, p_sent boolean, p_note text)` | jsonb | yes | signed in |
| `zella_staff_texts_settle()` | void | yes | server only |
| `zella_staff_whose(p_business_id uuid, p_user_id uuid, p_email text)` | uuid | yes | server only |

### `zella_store_*` (9)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_store_can_manage(p_business_id uuid)` | boolean | yes | signed in |
| `zella_store_connect(p_business_id uuid, p_actor uuid, p_shop_domain text, p_access_token text, p_shop_name text)` | uuid | yes | server only |
| `zella_store_disconnect(p_business_id uuid)` | integer | yes | signed in |
| `zella_store_lookup_begin(p_provider_call_id text, p_business_id uuid, p_order_ref text, p_caller_number text)` | jsonb | yes | server only |
| `zella_store_lookup_context(p_provider_call_id text, p_business_id uuid)` | jsonb | yes | server only |
| `zella_store_lookup_context(p_provider_call_id text, p_business_id uuid, p_order_ref text)` | jsonb | yes | server only |
| `zella_store_lookup_finish(p_business_id uuid, p_provider_call_id text, p_integration_id uuid, p_result text, p_verified boolean, p_order_ref text, p_reservation_id uuid)` | void | yes | server only |
| `zella_store_lookup_log(p_business_id uuid, p_provider_call_id text, p_integration_id uuid, p_result text, p_verified boolean)` | void | yes | server only |
| `zella_store_lookup_log(p_business_id uuid, p_provider_call_id text, p_integration_id uuid, p_result text, p_verified boolean, p_order_ref text)` | void | yes | server only |

### `zella_stripe_*` (123)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_stripe_after_addon_end(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_addon_price(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_addon_resume(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_addon_schedule(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_autopay(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_cancel(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_change_price(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_checkout_expire(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_checkout_session(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_customer(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_extra_preview(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_extra_price(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_extra_update(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_extra_void(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_invoice_item(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_payment_intent(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_preview(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_price(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_product(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_refund(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_renewal_cancel(b billing_outbox)` | void | yes | server only |
| `zella_stripe_after_renewal_payment(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_renewal_phases(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_renewal_price(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_renewal_release(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_renewal_schedule(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_renewal_switch(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_schedule(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_schedule_done(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_schedule_release(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_signup_subscription(r billing_outbox)` | void | yes | server only |
| `zella_stripe_apply_event(p_event_id uuid, p_object jsonb, p_key_livemode boolean)` | text | yes | server only |
| `zella_stripe_autopay_check(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_autopay_next_attempt(s subscriptions)` | integer | yes | server only |
| `zella_stripe_autopay_sync(p_business_id uuid, p_attempt integer)` | uuid | yes | server only |
| `zella_stripe_bind_invoice(p_inv jsonb, p_require_paid boolean)` | jsonb | yes | server only |
| `zella_stripe_bind_lines(o jsonb, p_business_id uuid)` | jsonb | yes | server only |
| `zella_stripe_cancel_check(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_cancel_hold(p_subscription uuid)` | jsonb | yes | server only |
| `zella_stripe_cancel_next_attempt(s subscriptions)` | integer | yes | server only |
| `zella_stripe_cancel_resume(p_business_id uuid)` | void | yes | server only |
| `zella_stripe_cancel_sync(p_business_id uuid, p_attempt integer)` | uuid | yes | server only |
| `zella_stripe_cancel_trg()` | trigger | yes | server only |
| `zella_stripe_claim_events(p_limit integer)` | TABLE(id uuid, type text, object_type text, object_id text, livemode boolean, payload jsonb) | yes | server only |
| `zella_stripe_customer(p_business_id uuid)` | text | yes | server only |
| `zella_stripe_dispute_record(e billing_events, o jsonb)` | billing_disputes | yes | server only |
| `zella_stripe_event_retry(p_event_id uuid, p_error text)` | text | yes | server only |
| `zella_stripe_event_store(p_event jsonb, p_key_livemode boolean)` | text | yes | server only |
| `zella_stripe_event_types()` | text[] |  | anon, signed in |
| `zella_stripe_failed_addon_end(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_addon_price(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_addon_resume(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_addon_schedule(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_checkout_session(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_customer(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_extra_pay(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_extra_preview(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_extra_price(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_extra_schedule(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_extra_update(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_extra_void(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_payment_intent(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_price(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_product(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_refund(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_renewal_cancel(b billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_renewal_payment(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_renewal_phases(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_renewal_price(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_renewal_release(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_renewal_schedule(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_renewal_switch(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_schedule(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_schedule_done(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_schedule_release(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_signup_capture(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_signup_release(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_signup_subscription(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_upgrade(r billing_outbox)` | void | yes | server only |
| `zella_stripe_grant_extra_line(o jsonb, b jsonb)` | void | yes | server only |
| `zella_stripe_grant_plan_change_paid(o jsonb, b jsonb)` | void | yes | server only |
| `zella_stripe_grant_signup_capture(e billing_events, o jsonb, l billing_stripe_links)` | text | yes | server only |
| `zella_stripe_grant_subscription_create(o jsonb, b jsonb)` | void | yes | server only |
| `zella_stripe_grant_subscription_cycle(o jsonb, b jsonb)` | void | yes | server only |
| `zella_stripe_grant_subscription_update(o jsonb, b jsonb)` | void | yes | server only |
| `zella_stripe_invoice_record(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_invoice_upsert(p_business_id uuid, p_inv jsonb, p_kind text)` | billing_invoices | yes | server only |
| `zella_stripe_link(p_stripe_id text, p_kind text)` | billing_stripe_links | yes | server only |
| `zella_stripe_link_add(p_stripe_id text, p_kind text, p_business_id uuid, p_livemode boolean, p_local_kind text, p_local_id uuid, p_expected_amount_minor bigint)` | billing_stripe_links | yes | server only |
| `zella_stripe_on_charge_dispute_closed(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_charge_dispute_created(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_charge_dispute_funds_reinstated(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_charge_dispute_funds_withdrawn(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_charge_dispute_updated(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_charge_refunded(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_checkout_session_completed(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_checkout_session_expired(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_customer_subscription_created(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_customer_subscription_deleted(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_customer_subscription_pending_update_expired(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_customer_subscription_trial_will_end(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_customer_subscription_updated(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_customer_updated(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_invoice_created(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_invoice_deleted(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_invoice_finalized(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_invoice_paid(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_invoice_payment_action_required(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_invoice_payment_failed(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_invoice_voided(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_payment_intent_amount_capturable_updated(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_payment_intent_canceled(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_payment_intent_payment_failed(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_payment_intent_requires_action(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_payment_intent_succeeded(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_refund_created(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_refund_failed(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_refund_updated(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_payment_problem(e billing_events, o jsonb, p_kind text)` | text | yes | server only |
| `zella_stripe_pending_expired_plan_change(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_quarantine(p_event_id uuid, p_business_id uuid, p_reason text, p_detail jsonb)` | uuid | yes | server only |
| `zella_stripe_refused(r billing_outbox)` | boolean |  | server only |
| `zella_stripe_schedule_clear(p_business_id uuid, p_subscription uuid, p_release boolean)` | text | yes | server only |

### `zella_subscription_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_subscription_after()` | trigger | yes | server only |
| `zella_subscription_transition_ok(p_from text, p_to text)` | boolean |  | anon, signed in |
| `zella_subscription_trigger()` | trigger | yes | server only |

### `zella_support_*` (33)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_support_access_close(p_grant uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_support_access_list(p_business uuid)` | jsonb | yes | signed in |
| `zella_support_access_open(p_business uuid, p_ticket uuid, p_areas text[], p_reason text)` | jsonb | yes | signed in |
| `zella_support_access_read(p_grant uuid, p_area text, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_support_admin_name(p_user uuid)` | text | yes | server only |
| `zella_support_assistant_claim(p_user_id uuid)` | jsonb | yes | server only |
| `zella_support_assistant_report(p_chat_id uuid, p_token uuid, p_outcome jsonb)` | jsonb | yes | server only |
| `zella_support_chat_abuse(p text)` | text |  | server only |
| `zella_support_chat_abuse_handle(p_chat uuid, p_message uuid, p_kind text)` | boolean | yes | server only |
| `zella_support_chat_add(p_chat uuid, p_kind text, p_body text, p_author uuid, p_author_name text, p_internal boolean, p_actions jsonb, p_masked boolean)` | uuid | yes | server only |
| `zella_support_chat_audit(c support_chats, p_action text, p_data jsonb)` | void | yes | server only |
| `zella_support_chat_bind(p_chat uuid)` | void | yes | server only |
| `zella_support_chat_close()` | jsonb | yes | signed in |
| `zella_support_chat_escalate(p_reason text)` | jsonb | yes | signed in |
| `zella_support_chat_escalate_to(p_chat uuid, p_reason text)` | boolean | yes | server only |
| `zella_support_chat_json(c support_chats)` | jsonb |  | server only |
| `zella_support_chat_link_guard()` | trigger | yes | server only |
| `zella_support_chat_live()` | boolean | yes | server only |
| `zella_support_chat_mine()` | jsonb | yes | signed in |
| `zella_support_chat_open(p_step text)` | jsonb | yes | signed in |
| `zella_support_chat_rate(p_chat_id uuid, p_rating text)` | jsonb | yes | signed in |
| `zella_support_chat_rules(p text, p_live boolean, p_on jsonb)` | text |  | server only |
| `zella_support_chat_send(p_body text, p_step text)` | jsonb | yes | signed in |
| `zella_support_chat_sweep()` | jsonb | yes | server only |
| `zella_support_chat_view(p_chat uuid, p_team boolean)` | jsonb | yes | server only |
| `zella_support_luhn(p text)` | boolean |  | server only |
| `zella_support_mask_cards(p text)` | jsonb |  | server only |
| `zella_support_message_json(m support_chat_messages)` | jsonb |  | server only |
| `zella_support_notes_guard_trg()` | trigger | yes | server only |
| `zella_support_reason_words(p text)` | text |  | server only |
| `zella_support_setting(p_key text, p_default jsonb)` | jsonb | yes | server only |
| `zella_support_ticket_alert_trg()` | trigger | yes | server only |
| `zella_support_wait()` | text | yes | server only |

### `zella_sweep_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_sweep_approvals()` | integer | yes | server only |
| `zella_sweep_open_calls()` | integer | yes | server only |
| `zella_sweep_stuck_calls()` | integer | yes | server only |

### `zella_table_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_table_action(p_business_id uuid, p_action text, p_args jsonb)` | jsonb | yes | signed in |
| `zella_table_board(p_business_id uuid, p_at timestamp with time zone)` | jsonb | yes | signed in |
| `zella_table_clearing_trg()` | trigger | yes | server only |
| `zella_table_event(p_business_id uuid, p_table_id uuid, p_appointment_id uuid, p_action text, p_detail jsonb)` | void | yes | server only |
| `zella_table_mode(p_business_id uuid)` | boolean | yes | server only |
| `zella_table_times(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_party integer, p_duration integer, p_limit integer, p_section text, p_needs text[])` | TABLE(slot_start timestamp with time zone) | yes | server only |

### `zella_tables_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_tables_affected(p_business_id uuid)` | jsonb | yes | server only |
| `zella_tables_check_bookings(p_business_id uuid)` | void | yes | server only |
| `zella_tables_fit(p_business_id uuid, p_table_ids uuid[], p_party integer, p_section text, p_needs text[])` | boolean | yes | server only |
| `zella_tables_free(p_table_ids uuid[], p_start timestamp with time zone, p_end timestamp with time zone, p_ignore uuid)` | boolean | yes | server only |

### `zella_task_*` (13)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_task_add(p_business_id uuid, p_input jsonb)` | uuid | yes | signed in |
| `zella_task_change(p_task_id uuid, p_changes jsonb)` | jsonb | yes | signed in |
| `zella_task_day_end(p_business_id uuid, p_at timestamp with time zone)` | timestamp with time zone | yes | server only |
| `zella_task_input_id(p jsonb)` | uuid |  | server only |
| `zella_task_input_time(p jsonb)` | timestamp with time zone |  | server only |
| `zella_task_links()` | trigger | yes | server only |
| `zella_task_mine(p_task_id uuid)` | crm_tasks | yes | server only |
| `zella_task_note(p_task_id uuid, p_body text)` | jsonb | yes | signed in |
| `zella_task_person(p_business_id uuid, p_user uuid, p_action text)` | text | yes | server only |
| `zella_task_reopen(p_task_id uuid)` | boolean | yes | signed in |
| `zella_task_spam_hold(p_business uuid, p_kind text, p_customer uuid, p_callback uuid)` | text | yes | server only |
| `zella_task_story(p_task_id uuid)` | jsonb | yes | signed in |
| `zella_task_title_number()` | trigger |  | server only |

### `zella_team_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_team_capacity_trg()` | trigger | yes | server only |
| `zella_team_roster(p_business_id uuid)` | TABLE(user_id uuid, name text, role text) | yes | signed in |
| `zella_team_scorecard_nudge(p_now timestamp with time zone)` | integer | yes | server only |

### `zella_tenant_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_tenant_array_guard()` | trigger | yes | server only |
| `zella_tenant_leak_check()` | jsonb | yes | server only |
| `zella_tenant_link_guard()` | trigger | yes | server only |
| `zella_tenant_mismatch_clean(p jsonb)` | jsonb |  | server only |
| `zella_tenant_mismatches_append_only()` | trigger |  | server only |
| `zella_tenant_mismatches_fingerprint()` | text |  | server only |

### `zella_text_*` (19)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_text_has_price_or_promotion(p_body text)` | boolean |  | server only |
| `zella_text_item_finish(p_business_id uuid, p_meta jsonb, p_hold boolean, p_reason text)` | text | yes | server only |
| `zella_text_keyword(p_business_id uuid, p_from text, p_body text)` | boolean | yes | server only |
| `zella_text_looks_spam(p_business_id uuid, p_from text, p_body text)` | boolean | yes | server only |
| `zella_text_sender(p_business_id uuid)` | jsonb | yes | server only |
| `zella_text_sender_known_trg()` | trigger | yes | server only |
| `zella_text_sender_lead(p_conversation_id uuid)` | void | yes | server only |
| `zella_text_sender_link(p_business_id uuid, p_customer_id uuid, p_phone text)` | void | yes | server only |
| `zella_text_suggestion_ask(p_sms_id uuid)` | void | yes | server only |
| `zella_text_suggestion_block(p_sms_id uuid)` | text | yes | server only |
| `zella_text_suggestion_claim(p_limit integer)` | jsonb | yes | server only |
| `zella_text_suggestion_conversation_trg()` | trigger | yes | server only |
| `zella_text_suggestion_end(p_conversation_id uuid, p_reason text)` | void | yes | server only |
| `zella_text_suggestion_failed(p_job_id uuid, p_reason text)` | void | yes | server only |
| `zella_text_suggestion_message_trg()` | trigger | yes | server only |
| `zella_text_suggestion_opt_out_trg()` | trigger | yes | server only |
| `zella_text_suggestion_reply_trg()` | trigger | yes | server only |
| `zella_text_suggestion_report(p_item_id uuid, p_claim_token uuid, p_outcome jsonb)` | jsonb | yes | server only |
| `zella_text_suggestion_sms_trg()` | trigger | yes | server only |

### `zella_texting_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_texting_customer_state(p_business uuid)` | jsonb | yes | signed in |
| `zella_texting_pause_guard()` | trigger | yes | server only |
| `zella_texting_paused(p_business uuid)` | boolean | yes | server only |
| `zella_texting_registration_fix_request(p_business uuid)` | jsonb | yes | signed in |
| `zella_texting_registration_send_again(p_business uuid, p_note text)` | jsonb | yes | signed in |
| `zella_texting_rejection_seq_trg()` | trigger |  | server only |

### `zella_time_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_time_off_affects(p_business_id uuid, p_staff_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)` | bigint | yes | server only |
| `zella_time_off_list(p_business_id uuid, p_past boolean)` | jsonb | yes | signed in |
| `zella_time_off_reason(p_business_id uuid, p_block_id uuid, p_typed text)` | text | yes | server only |
| `zella_time_off_remove(p_business_id uuid, p_id uuid)` | text | yes | signed in |

### `zella_typed_*` (9)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_typed_begin(p_channel text, p_message_id uuid, p_business_id uuid, p_claim_token text)` | jsonb | yes | server only |
| `zella_typed_claim(p_limit integer)` | jsonb | yes | server only |
| `zella_typed_decide(p_business_id uuid, p_id uuid, p_sent boolean)` | text | yes | signed in |
| `zella_typed_due_at(p_meta jsonb, p_created timestamp with time zone)` | timestamp with time zone |  | server only |
| `zella_typed_finish(p_channel text, p_message_id uuid, p_business_id uuid, p_claim_token text, p_result text, p_external_id text, p_error text, p_minutes integer)` | text | yes | server only |
| `zella_typed_hold(p_channel text, p_id uuid, p_business_id uuid, p_reason text)` | void | yes | server only |
| `zella_typed_live(p_channel text)` | boolean | yes | server only |
| `zella_typed_set(p_channel text, p_id uuid, p_status text, p_add jsonb, p_typed jsonb)` | void | yes | server only |
| `zella_typed_settle()` | void | yes | server only |

### `zella_unsubscribe_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_unsubscribe_email(p_token text)` | jsonb | yes | anon, signed in |
| `zella_unsubscribe_link_sweep()` | integer | yes | server only |
| `zella_unsubscribe_lookup(p_token text)` | jsonb | yes | anon, signed in |
| `zella_unsubscribe_person(p_business_id uuid, p_customer_id uuid)` | uuid | yes | server only |
| `zella_unsubscribe_token(p_business_id uuid, p_customer_id uuid)` | text | yes | server only |

### `zella_update_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_update_call_message(p_message_id uuid, p_status text)` | void | yes | signed in |
| `zella_update_callback(p_callback_id uuid, p_status text, p_note text, p_preferred_at timestamp with time zone, p_assign_to uuid)` | text | yes | signed in |
| `zella_update_customer_request(p_id uuid, p_status text, p_note text)` | boolean | yes | signed in |
| `zella_update_outbound_email(p_id uuid, p_status text, p_external_id text, p_error text)` | text | yes | server only |
| `zella_update_outbound_sms(p_id uuid, p_status text, p_external_id text, p_error text)` | text | yes | server only |

### `zella_usage_*` (9)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_usage_billable_seconds(p_seconds integer, p_policy jsonb)` | integer |  | server only |
| `zella_usage_consume(p_business_id uuid, p_resource text, p_quantity numeric, p_key text, p_source_kind text, p_source_id uuid, p_message_kind text, p_at timestamp with time zone)` | jsonb | yes | server only |
| `zella_usage_counts(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | server only |
| `zella_usage_enforced(p_what text)` | boolean | yes | server only |
| `zella_usage_open_issue(p_business_id uuid, p_call_id uuid, p_kind text, p_error text, p_detail jsonb)` | void | yes | server only |
| `zella_usage_period_for(p_business_id uuid, p_at timestamp with time zone)` | jsonb | yes | server only |
| `zella_usage_policy()` | jsonb | yes | server only |
| `zella_usage_preferences(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_usage_release(p_business_id uuid, p_resource text, p_quantity numeric, p_key text, p_source_kind text, p_source_id uuid)` | jsonb | yes | server only |

### `zella_voice_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_voice_assistant_status()` | jsonb | yes | server only |
| `zella_voice_cartesia_only_trg()` | trigger | yes | server only |
| `zella_voice_choices()` | jsonb | yes | server only |
| `zella_voice_fits(p_business_id uuid, p_choice jsonb)` | boolean | yes | server only |
| `zella_voice_reliability_status()` | jsonb | yes | server only |
| `zella_voice_usage(p_actor uuid, p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | server only |
| `zella_voice_usage_summary(p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | server only |

### `zella_waitlist_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_waitlist_offer(p_entry_id uuid, p_start timestamp with time zone, p_staff_id uuid)` | jsonb | yes | signed in |
| `zella_waitlist_offer_answer(p_token text, p_accept boolean)` | jsonb | yes | server only |
| `zella_waitlist_offer_line(p_entry_id uuid)` | text | yes | server only |
| `zella_waitlist_offer_lookup(p_token text)` | jsonb | yes | server only |

### `zella_website_*` (15)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_website_add_source(p_business_id uuid, p_url text)` | uuid | yes | signed in |
| `zella_website_approve_source(p_source_id uuid, p_auto_approve_new boolean, p_frequency_hours integer)` | boolean | yes | signed in |
| `zella_website_claim(p_limit integer)` | jsonb | yes | server only |
| `zella_website_crawl_live()` | boolean |  | server only |
| `zella_website_form_save(p_form_id uuid, p_name text, p_allowed_origins text[], p_enabled boolean)` | jsonb | yes | signed in |
| `zella_website_forms(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_website_mark_stale()` | integer | yes | server only |
| `zella_website_record_discovery(p_source_id uuid, p_sitemap_url text, p_urls text[], p_child_sitemaps text[], p_status integer, p_error text)` | integer | yes | server only |
| `zella_website_record_page(p_page_id uuid, p_http_status integer, p_final_url text, p_title text, p_text text, p_hash text, p_links text[], p_items jsonb, p_error text)` | jsonb | yes | server only |
| `zella_website_remove_source(p_source_id uuid)` | boolean | yes | signed in |
| `zella_website_same_site(p_host text, p_url text)` | boolean |  | server only |
| `zella_website_set_page(p_page_id uuid, p_approve boolean)` | boolean | yes | signed in |
| `zella_website_set_source(p_source_id uuid, p_paused boolean, p_auto_approve_new boolean, p_frequency_hours integer)` | boolean | yes | signed in |
| `zella_website_status(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_website_url_ok(p_url text)` | boolean |  | server only |

### `zella_workflow_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_workflow_clean(p jsonb)` | jsonb |  | server only |
| `zella_workflow_due(p_business_id uuid, p_days integer)` | jsonb | yes | signed in |
| `zella_workflow_effectiveness(p_business_id uuid, p_days integer)` | jsonb | yes | signed in |
| `zella_workflow_log(p_business_id uuid, p_record_id uuid, p_kind text, p_detail text, p_entity text, p_entity_id uuid, p_data jsonb)` | void | yes | server only |
| `zella_workflow_move(r crm_records, p_status text, p_why text)` | boolean | yes | server only |
| `zella_workflow_record(p_record_id uuid, p_manager boolean)` | crm_records | yes | server only |

### `zella_<word>` (one-word names) (8)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_capabilities(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_digits(p text)` | text |  | signed in |
| `zella_entitlements(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_notify(p_business_id uuid, p_kind text, p_title text, p_body text, p_severity text, p_page_key text, p_entity_id uuid, p_user_id uuid)` | uuid | yes | server only |
| `zella_reconcile()` | integer | yes | server only |
| `zella_redact(p text)` | text |  | signed in |
| `zella_setting(p_key text, p_default jsonb)` | jsonb | yes | server only |
| `zella_tables(p_business_id uuid)` | jsonb | yes | signed in |

### Smaller groups and older helpers (243)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_acknowledge_escalation(p_call_id uuid)` | text | yes | signed in |
| `zella_activation_checks(p_business_id uuid)` | jsonb | yes | server only |
| `zella_activation_report(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_active_notices(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_advance_onboarding(p_business_id uuid, p_status text)` | void | yes | server only |
| `zella_alert_protected_kinds()` | text[] |  | signed in |
| `zella_alert_quiet_now(p_start time without time zone, p_end time without time zone, p_tz text)` | boolean |  | server only |
| `zella_answer_knowledge_gap(p_gap_id uuid, p_answer text, p_kind text, p_title text)` | uuid | yes | signed in |
| `zella_append_only_trg()` | trigger | yes | server only |
| `zella_appointments_needing_record(p_business_id uuid, p_days integer)` | jsonb | yes | signed in |
| `zella_archive_record(p_id uuid)` | boolean | yes | signed in |
| `zella_arrival_window(p_business_id uuid)` | integer | yes | server only |
| `zella_asset_type_keys()` | text[] |  | server only |
| `zella_assign_lead(p_customer_id uuid, p_user_id uuid)` | boolean | yes | signed in |
| `zella_authorize_admin_mfa_add(p_user_id uuid, p_factor_id uuid, p_expires_at timestamp with time zone)` | boolean | yes | server only |
| `zella_automations_admin_pause_guard()` | trigger |  | server only |
| `zella_available_slots(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_duration_minutes integer, p_staff_id uuid, p_step_minutes integer, p_limit integer, p_ignore_appointment uuid)` | TABLE(slot_start timestamp with time zone, slot_end timestamp with time zone, staff_id uuid, staff_name text) | yes | signed in |
| `zella_begin_client_file(p_customer_id uuid, p_file_name text, p_mime_type text, p_size_bytes bigint, p_caption text, p_private boolean)` | jsonb | yes | signed in |
| `zella_begin_record_file(p_record_id uuid, p_file_name text, p_mime_type text, p_size_bytes bigint, p_caption text, p_private boolean)` | jsonb | yes | signed in |
| `zella_block_trigger()` | trigger | yes | server only |
| `zella_brand_name_pairs()` | TABLE(fn text, md5_before text, old_text text, new_text text) |  | server only |
| `zella_campaign_report(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_cartesia_voice(p_business_id uuid, p_voice_id text, p_voice_language text)` | jsonb | yes | server only |
| `zella_change_business_industry(p_business_id uuid, p_industry_id uuid)` | void | yes | server only |
| `zella_charges_summary(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_checkin_retry_trg()` | trigger | yes | server only |
| `zella_checkin_visit_taken(p_business uuid, p_customer uuid, p_appointment uuid, p_task uuid)` | boolean |  | server only |
| `zella_child_business_id_trg()` | trigger | yes | server only |
| `zella_classify_email(p_subject text, p_body text, p_auto boolean)` | text |  | server only |
| `zella_clean_automation_config(p_type text, p_cfg jsonb)` | jsonb |  | server only |
| `zella_clean_origins(p_origins text[])` | text[] |  | signed in |
| `zella_clear_live_notice(p_business_id uuid, p_notice_id uuid)` | void | yes | signed in |
| `zella_closure_insert(p_business_id uuid, p_user uuid, p_starts_on date, p_ends_on date, p_label text, p_opens time without time zone, p_closes time without time zone)` | uuid | yes | server only |
| `zella_closure_remove(p_closure business_closures, p_user uuid)` | boolean | yes | server only |
| `zella_code_sentence(p_template_key text, p_template_body text, p_vars jsonb)` | text |  | server only |
| `zella_concurrent_call_limit(p_business_id uuid)` | integer | yes | server only |
| `zella_connection_counts()` | jsonb | yes | signed in |
| `zella_connection_state(p_business_ids uuid[])` | TABLE(business_id uuid, business_state text, receptionist text, phone boolean, phone_numbers integer, vapi_linked boolean, answering boolean, last_served_at timestamp with time zone, calendar boolean, leads boolean, lead_sources text[], email text, problems integer, live boolean) | yes | server only |
| `zella_connections_to_reconnect(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_continue_plan_link(p_business_id uuid, p_cancel_at timestamp with time zone, p_continue boolean, p_user_agent text)` | jsonb | yes | server only |
| `zella_contrast_ratio(p_a text, p_b text)` | numeric |  | signed in |
| `zella_credit_add(p_record_id uuid, p_kind text, p_units integer, p_appointment_id uuid, p_note text, p_expected_balance integer)` | jsonb | yes | signed in |
| `zella_credit_balance(p_record_id uuid)` | integer | yes | server only |
| `zella_currency_exponent(p_currency text)` | integer |  | signed in |
| `zella_current_subscription(p_business_id uuid)` | subscriptions | yes | server only |
| `zella_custom_plan_withdraw(p_business_id uuid, p_by uuid, p_why text)` | uuid | yes | server only |
| `zella_decline_waitlist_offer(p_entry_id uuid)` | void | yes | server only |
| `zella_decline_words(p_code text)` | text |  | server only |
| `zella_dedicated_receptionist_live()` | boolean | yes | server only |
| `zella_delete_business_closure(p_closure_id uuid)` | boolean | yes | signed in |
| `zella_delete_draft_business(p_business_id uuid, p_actor uuid, p_confirm_name text, p_reason text)` | jsonb | yes | server only |
| `zella_deletion_freeze_mark()` | trigger | yes | server only |
| `zella_direct_lead_guard_trg()` | trigger |  | server only |
| `zella_dismiss_dead_letter(p_id uuid, p_note text)` | boolean | yes | signed in |
| `zella_dismiss_knowledge_gap(p_gap_id uuid)` | boolean | yes | signed in |
| `zella_dnc_stops_callbacks()` | trigger | yes | server only |
| `zella_emergencies_always_on()` | boolean |  | signed in |
| `zella_emergency_ack_check()` | integer | yes | server only |
| `zella_emergency_email_facts(p_business uuid, p_call uuid, p_at timestamp with time zone, p_note uuid, p_user uuid)` | jsonb | yes | server only |
| `zella_end_user_sessions(p_user_id uuid)` | integer | yes | server only |
| `zella_ensure_crm_types(p_business_id uuid)` | integer | yes | signed in |
| `zella_entitlement_allows(p_business_id uuid, p_key text, p_add numeric)` | boolean | yes | server only |
| `zella_erase_customer(p_business_id uuid, p_customer_id uuid)` | text | yes | signed in |
| `zella_erase_customer_records(p_business_id uuid, p_customer_id uuid)` | void |  | server only |
| `zella_escalation_trigger_keys()` | text[] |  | anon, signed in |
| `zella_escalation_triggers(p_business_id uuid)` | text[] | yes | server only |
| `zella_evaluate_call_usage_thresholds(p_business_id uuid)` | integer | yes | server only |
| `zella_evidence_time(p_evidence jsonb, p_key text)` | timestamp with time zone |  | server only |
| `zella_evidence_uuid(p_evidence jsonb, p_key text)` | uuid |  | server only |
| `zella_exception_open(p_record_id uuid, p_kind text, p_detail text, p_expected_by date)` | uuid | yes | signed in |
| `zella_exception_resolve(p_id uuid, p_resolution text)` | boolean | yes | signed in |
| `zella_expire_holds()` | integer | yes | server only |
| `zella_expire_waitlist_offers()` | integer | yes | server only |
| `zella_fail_call_insight(p_call_id uuid, p_error text)` | void | yes | server only |
| `zella_fail_notification(p_id uuid, p_error text)` | void | yes | server only |
| `zella_failed_work(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_fallback_number(p_business uuid, p_raw text)` | text | yes | server only |
| `zella_fallback_number_guard()` | trigger | yes | server only |
| `zella_fk_index_list()` | TABLE(tbl text, cols text, index_name text) |  | server only |
| `zella_followup_envelope_guard()` | trigger |  | server only |
| `zella_followup_reconcile(p_task_id uuid, p_sent boolean, p_note text)` | jsonb | yes | signed in |
| `zella_fulfil_data_rights_request(p_request_id uuid, p_note text)` | jsonb | yes | signed in |
| `zella_get_call_recording(p_call_id uuid)` | jsonb | yes | signed in |
| `zella_get_review_link(p_business_id uuid)` | text | yes | signed in |
| `zella_handle_inbound_sms_keyword(p_business_id uuid, p_from text, p_body text)` | jsonb | yes | server only |
| `zella_handle_staff_unavailable(p_business_id uuid, p_staff_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_reason text)` | integer | yes | server only |
| `zella_has_role(p_business_id uuid, p_roles text[])` | boolean | yes | signed in |
| `zella_hide_phone_numbers(p text)` | text |  | server only |
| `zella_hide_phone_numbers_json(p jsonb)` | jsonb |  | server only |
| `zella_identity_provider_event(p_provider text, p_event_id text, p_reference text, p_outcome text, p_occurred_at timestamp with time zone, p_subject text)` | jsonb | yes | server only |
| `zella_inbound_email_address(p_business_id uuid)` | text | yes | server only |
| `zella_inbound_text_check(p_claimed uuid, p_source text, p_key text, p_payload jsonb, p_ref text)` | jsonb | yes | server only |
| `zella_ingest_event(p_business_id uuid, p_event_type text, p_source text, p_idempotency_key text, p_payload jsonb, p_provider_event_id text, p_correlation_id uuid, p_causation_id uuid)` | jsonb | yes | server only |
| `zella_inspection_clean(p_items jsonb)` | jsonb |  | server only |
| `zella_inspection_save(p_record_id uuid, p_id uuid, p_title text, p_items jsonb, p_finish boolean, p_staff_id uuid, p_appointment_id uuid, p_expected_updated_at timestamp with time zone)` | jsonb | yes | signed in |
| `zella_integration_summary(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_invite_email_gate(p_invitation uuid, p_actor uuid)` | jsonb | yes | server only |
| `zella_invite_staff(p_business_id uuid, p_email text, p_name text, p_role text)` | uuid | yes | signed in |
| `zella_issue_quote(p_customer_id uuid, p_title text, p_expires_in_days integer)` | uuid | yes | signed in |
| `zella_item_purpose(p_kind text)` | text |  | server only |
| `zella_join_waitlist(p_business_id uuid, p_customer_id uuid, p_title text, p_duration_minutes integer, p_earliest timestamp with time zone, p_latest timestamp with time zone, p_staff_id uuid, p_notes text)` | uuid | yes | signed in |
| `zella_languages_status()` | jsonb | yes | server only |
| `zella_latest_audit_at(p_business_ids uuid[], p_action text)` | TABLE(business_id uuid, latest timestamp with time zone) | yes | server only |
| `zella_launch_place_problem(p_country text, p_state text, p_timezone text)` | text |  | server only |
| `zella_lead_rule_check()` | trigger | yes | server only |
| `zella_lead_source_report(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_ledger_post(p_business_id uuid, p_key text, p_lines jsonb)` | boolean | yes | server only |
| `zella_list_drafts(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_list_invitations(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_local_words(p_local timestamp without time zone, p_tz text, p_with_time boolean)`<br>A wall-clock time in words, American style: 'Feb 1, 2027 at 9:00 AM, Chicago time'. | text |  | server only |
| `zella_locations_list(p_business uuid, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_lock_call_columns()` | text | yes | server only |
| `zella_match_customer(p_business_id uuid, p_phone text, p_email text)` | TABLE(customer_id uuid, certainty text) | yes | server only |
| `zella_max_party_ai(p_business_id uuid)` | integer | yes | server only |
| `zella_merge_customers(p_business_id uuid, p_keep uuid, p_drop uuid)` | jsonb | yes | signed in |
| `zella_merge_marker_time(p_business_id uuid, p_evidence jsonb)` | timestamp with time zone |  | server only |
| `zella_merged_flag_carry()` | trigger | yes | server only |
| `zella_mfa_satisfied()` | boolean | yes | anon, signed in |
| `zella_minor_to_amount(p_minor bigint, p_currency text)` | numeric |  | signed in |
| `zella_module_on(p_business_id uuid, p_slug text)` | boolean | yes | signed in |
| `zella_move_open_work(p_business_id uuid, p_from uuid, p_to uuid)` | jsonb | yes | server only |
| `zella_move_sensitive_values(p_business_id uuid)` | integer | yes | server only |
| `zella_n8n_resend_auth(p_key text, p_endpoint text, p_id text, p_timestamp text, p_signature text, p_raw text)` | text | yes | server only |
| `zella_nanp_area_not_us(p_area text)` | boolean |  | server only |
| `zella_nanp_digits(p_number text)` | text |  | server only |
| `zella_next_call_time(p_at timestamp with time zone, p_timezone text, p_start time without time zone, p_end time without time zone)` | timestamp with time zone |  | signed in |
| `zella_normalize_e164(p_number text)` | text |  | server only |
| `zella_notify_message_failures()` | integer | yes | server only |
| `zella_notify_owners(p_business_id uuid, p_kind text, p_title text, p_body text, p_severity text, p_page_key text)` | void | yes | server only |
| `zella_offboard_member(p_business_id uuid, p_user_id uuid, p_reassign_to uuid)` | jsonb | yes | signed in |
| `zella_offset_instant(p text)`<br>Reads an ISO time only when it carries Z or an offset; otherwise null (booking starts). | timestamp with time zone |  | server only |
| `zella_one_active_owner_check()` | trigger | yes | server only |
| `zella_opening_seconds(p_business_id uuid)` | integer | yes | server only |
| `zella_order_lookup_report(p_business_id uuid, p_days integer)` | jsonb | yes | signed in |
| `zella_parent_business_id_trg()` | trigger | yes | server only |
| `zella_partition_id_guard()` | trigger | yes | server only |
| `zella_partitions_extend(p_months integer)` | integer | yes | server only |
| `zella_patch_function(p_signature text, p_marker text, p_anchor text, p_replacement text)` | text |  | server only |
| `zella_payments_live()` | boolean | yes | signed in |
| `zella_payments_switch(p_on boolean, p_worker_url text)` | jsonb | yes | server only |
| `zella_pending_approvals(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_performance_review(p_business_id uuid, p_days integer)` | jsonb | yes | signed in |
| `zella_performance_review_range(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_days integer)` | jsonb | yes | server only |
| `zella_permission_check()` | jsonb | yes | server only |
| `zella_phone_capacity_trg()` | trigger | yes | server only |
| `zella_phone_routing_identity_guard()` | trigger |  | server only |
| `zella_pick_assignee(p_business_id uuid, p_exclude uuid)` | uuid | yes | server only |
| `zella_pick_tables(p_business_id uuid, p_party integer, p_start timestamp with time zone, p_end timestamp with time zone, p_ignore uuid, p_section text, p_needs text[])` | uuid[] | yes | server only |
| `zella_plain_json(j jsonb)` | jsonb |  | server only |
| `zella_plain_words(t text)` | text |  | server only |
| `zella_pre_request()` | void | yes | anon, signed in |
| `zella_prepare_email(p_business_id uuid, p_customer_id uuid, p_template_key text, p_vars jsonb, p_purpose text)` | jsonb | yes | server only |
| `zella_prepare_sms(p_business_id uuid, p_customer_id uuid, p_template_key text, p_vars jsonb, p_purpose text)` | jsonb | yes | server only |
| `zella_preset_field_privacy_trg()` | trigger | yes | server only |
| `zella_preset_v2_merge(p_patch jsonb)` | integer | yes | server only |
| `zella_preview_template(p_business_id uuid, p_key text, p_channel text, p_vars jsonb)` | jsonb | yes | signed in |
| `zella_private_record_access_trg()` | trigger | yes | server only |
| `zella_profile_timezone_trg()`<br>Trigger: a person's display time zone must be a known zone (BAD_TIMEZONE). | trigger |  | server only |
| `zella_provisioning_begin(p_business_id uuid, p_step text)` | jsonb | yes | server only |
| `zella_provisioning_end(p_business_id uuid, p_step text, p_attempt uuid, p_outcome text, p_error text, p_before_status text, p_before_error text)` | boolean | yes | server only |
| `zella_public_status()` | jsonb | yes | anon, signed in |
| `zella_publish_agent_config(p_version_id uuid)` | integer | yes | signed in |
| `zella_rate_limit(p_key text, p_max integer, p_window_seconds integer)` | boolean | yes | server only |
| `zella_rate_limit_day(p_key text, p_max integer, p_business uuid)`<br>A limit per business day, local midnight to local midnight (invitations). | boolean | yes | server only |
| `zella_reactivate_business(p_business_id uuid)` | void | yes | server only |
| `zella_ready_knowledge(p_business_id uuid)` | TABLE(id uuid, kind text, title text, question text, answer text, version integer) | yes | signed in |
| `zella_reassign_callback(p_callback_id uuid, p_to_user uuid)` | text | yes | signed in |
| `zella_rebalance_assignments()` | integer | yes | server only |
| `zella_rebook_line(p_appointment_id uuid)` | text | yes | server only |
| `zella_recipient_timezone(p_customer_id uuid, p_business_id uuid)` | text |  | server only |
| `zella_records_page(p_business_id uuid, p_type_key text, p_filter text, p_query text, p_limit integer, p_after jsonb)` | jsonb |  | signed in |
| `zella_refuse_tenant_mismatch(p jsonb)` | void | yes | server only |
| `zella_register_phone_number(p_business_id uuid, p_number text, p_vapi_phone_number_id text, p_label text)` | uuid | yes | server only |
| `zella_reject_data_rights_request(p_request_id uuid, p_reason text)` | void | yes | signed in |
| `zella_release_call(p_source text, p_id uuid, p_reason text, p_defer_minutes integer)` | text | yes | server only |
| `zella_replan_reminders(p_appointment_id uuid, p_reason text)` | integer | yes | server only |
| `zella_require_capability(p_business_id uuid, p_key text)` | void | yes | server only |
| `zella_resend_invitation(p_invitation_id uuid)` | void | yes | signed in |
| `zella_resend_signature_ok(p_id text, p_timestamp text, p_signature text, p_raw text)` | text | yes | server only |
| `zella_reservation_conflicts(p_business uuid)` | jsonb | yes | signed in |
| `zella_reservation_sync()` | trigger | yes | server only |
| `zella_response_time_report(p_business_id uuid, p_days integer)` | jsonb | yes | signed in |
| `zella_resync_reminders(p_business_id uuid)` | integer | yes | server only |
| `zella_reviews_list(p_business_id uuid, p_status text)` | jsonb | yes | signed in |
| `zella_reviews_status()` | jsonb | yes | server only |
| `zella_revoke_my_other_sessions()` | integer | yes | signed in |
| `zella_revoke_my_session(p_session_id uuid)` | boolean | yes | signed in |
| `zella_rls_coverage()` | jsonb | yes | server only |
| `zella_role_permissions_guard()` | trigger |  | server only |
| `zella_route_inbound_sms_event(p_event_id uuid)` | jsonb | yes | server only |
| `zella_sample_ai_responses()` | integer | yes | server only |
| `zella_saved_reply_remove(p_business_id uuid, p_id uuid)` | void | yes | signed in |
| `zella_saved_reply_save(p_business_id uuid, p_title text, p_body text, p_id uuid)` | uuid | yes | signed in |
| `zella_scan_duplicates()` | integer | yes | server only |
| `zella_seating_pref(p_business_id uuid, p_pref text)` | jsonb | yes | server only |
| `zella_security_log(p_business_id uuid, p_limit integer, p_before timestamp with time zone)` | jsonb | yes | signed in |
| `zella_seed_capability_defaults()` | integer | yes | server only |
| `zella_sender_setting_guard()` | trigger |  | server only |
| `zella_sensitive_industry(p_business_id uuid)` | boolean | yes | signed in |
| `zella_service_problem(p_service jsonb)` | text |  | server only |
| `zella_session_proved_email()` | boolean | yes | signed in |
| `zella_silence_hooks(p_business_id uuid)` | jsonb | yes | server only |
| `zella_silence_timeout_seconds()` | integer | yes | server only |
| `zella_slot_say(p_start timestamp with time zone, p_tz text, p_window integer)` | text |  | anon, signed in |
| `zella_social_flow(p_conversation_id uuid, p_text text, p_intent text)` | text | yes | server only |
| `zella_social_mark_sent(p_business_id uuid, p_id uuid)` | text | yes | signed in |
| `zella_sort_cursor(p_after jsonb, OUT n boolean, OUT t timestamp with time zone, OUT x text, OUT id uuid)` | record |  | signed in |
| `zella_start_execution(p_workflow_key text, p_business_id uuid, p_event_id uuid, p_workflow_version text, p_correlation_id uuid)` | uuid | yes | server only |
| `zella_stop_callbacks_for(p_business_id uuid, p_customer_id uuid, p_phone text, p_reason text)` | integer | yes | server only |
| `zella_strict_e164(p text)` | text |  | server only |
| `zella_stuck_executions(p_minutes integer)` | SETOF workflow_executions | yes | server only |
| `zella_subject_time_zone(p_business uuid, p_location uuid)` | text | yes | server only |
| `zella_suspend_business(p_business_id uuid, p_reason text)` | void | yes | server only |
| `zella_take_ticket_notes(p_ticket uuid, p_metadata jsonb)` | jsonb | yes | server only |
| `zella_template_unfilled(p_text text)` | text[] |  | server only |
| `zella_test_line_get(p_actor uuid)` | jsonb | yes | server only |
| `zella_test_line_record(p_actor uuid, p_e164 text, p_vapi_phone_number_id text, p_credential_id text)` | jsonb | yes | server only |
| `zella_today_operations(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_tool_refusal(p_business uuid, p_tool text)` | jsonb | yes | server only |
| `zella_track_provisioning(p_business_id uuid, p_step text, p_status text, p_error text)` | void | yes | server only |
| `zella_transcript_kept(p_transcript text)` | boolean |  | server only |
| `zella_transfer_destination(p_provider_call_id text, p_called_number text, p_vapi_phone_number_id text, p_from_number text)` | jsonb | yes | server only |
| `zella_try_timestamptz(p text)` | timestamp with time zone |  | server only |
| `zella_us_destination_problem(p_number text)` | text |  | server only |
| `zella_us_e164(p_number text)` | text |  | server only |
| `zella_usd_text(p_cents bigint)` | text |  | signed in |
| `zella_utc_offset(p_at timestamp with time zone, p_tz text)` | text |  | server only |
| `zella_valid_email(p_email text)` | boolean |  | signed in |
| `zella_validate_agent_config(p_version_id uuid)` | jsonb | yes | signed in |
| `zella_validate_business_config(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_vapi_authenticate(p_raw text, p_headers jsonb)` | text | yes | server only |
| `zella_vapi_refusal_record(p_message_type text, p_header_names text[], p_reason text)` | void | yes | server only |
| `zella_verify_calls()` | integer | yes | server only |
| `zella_verify_provisioning(p_business_id uuid)` | jsonb | yes | server only |
| `zella_wall_instants(p_wall tsrange, p_tz text)`<br>The instants whose wall-clock time in a zone falls in a range, split at the offset change. | tstzmultirange |  | server only |
| `zella_web_crm(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_welcome_new_customer_trg()` | trigger | yes | server only |
| `zella_welcome_superseded_trg()` | trigger | yes | server only |
| `zella_when_words(p_at timestamp with time zone, p_tz text, p_with_time boolean)`<br>An instant in words on a zone's clock (zella_local_words). | text |  | server only |
| `zella_within_plan_limit(p_business_id uuid, p_key text, p_current numeric)` | boolean | yes | server only |
| `zella_word_count(p_text text)` | integer |  | anon, signed in |
| `zella_workspace_navigation(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_zone_place(p_tz text)`<br>A zone's place name for people: 'America/Los_Angeles' is 'Los Angeles'. | text |  | server only |

