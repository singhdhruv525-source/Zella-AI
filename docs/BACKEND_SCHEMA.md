# Zella Voice backend schema

The database is the single source of truth and the single enforcer of rules (`NN-6` in `ZELLA_VOICE_RULES.md`).
This is the reference for what is in it: every table and column, its keys, its row security policies and
triggers, and every function with who may call it. How the parts work together is in `docs/ARCHITECTURE.md`;
which migration is applied to production is in `docs/SCHEMA_STATUS.md`.

**Generated, do not edit by hand.** Run `docs/generators/backend_schema.py` against an isolated copy of the
production schema and commit the result with the migration that changed it. Table purposes live in that script.
It reads the catalog only, never rows.

## At a glance

| What | Count |
|---|---|
| Tables (schema `public`) | 232 |
| Tables with row security on | 232 of 232 |
| Row security policies | 357 |
| Columns | 2636 |
| Views | 1 |
| Functions | 1269 (1175 security definer, 30 callable by `anon`) |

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

- [Tenancy, people and access](#tenancy-people-and-access): `businesses`, `business_members`, `business_invitations`, `profiles`, `staff_members`, `staff_handovers`, `time_off_requests`, `platform_admins`, `platform_role_permissions`, `sensitive_approvals`, `legal_documents`, `legal_acceptances`, `audit_logs`, `zella_function_archive`, `zella_migration_values`, `platform_report_runs`, `zella_text_archive`, `rate_limits`, `zella_migration_settings`, `oauth_states`, `platform_access_requests`, `platform_partner`, `live_switch_catalog`, `live_switch_requests`, `live_switch_approvals`, `live_switch_stop_asks`, `admin_mfa_permits`
- [Business setup and industry configuration](#business-setup-and-industry-configuration): `industries`, `industry_configurations`, `industry_modules`, `business_modules`, `business_capabilities`, `industry_crm_presets`, `industry_automation_presets`, `industry_automation_defaults`, `industry_automation_runs`, `industry_message_policy`, `business_hours`, `business_closures`, `business_languages`, `business_voice`, `business_phone_numbers`, `business_verification_documents`, `provisioning_steps`, `business_export_jobs`, `business_export_tables`, `business_export_rows`, `business_document_cleanup`, `activation_tests`, `owner_onboarding`, `owner_onboarding_steps`, `owner_onboarding_sections`, `identity_verification_events`, `config_migration_snapshots`, `zella_milestones`, `platform_settings`, `business_usage_preferences`
- [Customers and CRM](#customers-and-crm): `customers`, `customer_pending_changes`, `customer_relationships`, `customer_requests`, `customer_consents`, `contact_consents`, `duplicate_reviews`, `crm_tasks`, `crm_record_types`, `crm_records`, `crm_record_events`, `crm_record_files`, `crm_record_secrets`, `record_workflow_presets`, `record_approvals`, `record_milestones`, `record_inspections`, `record_exceptions`, `record_credits`, `quotes`, `customer_charges`, `customer_charge_payments`, `data_rights_requests`
- [Leads](#leads): `lead_rules`, `lead_questions`, `lead_submissions`, `website_forms`, `website_sources`, `website_pages`, `google_lead_keys`, `google_lead_events`, `assignment_rules`
- [Calls and the AI receptionist](#calls-and-the-ai-receptionist): `ai_call_verification_failures`, `calls`, `call_messages`, `call_insights`, `callbacks`, `callback_attempts`, `ai_agents`, `ai_agent_configs`, `agent_config_versions`, `assistant_deliveries`, `ai_tool_calls`, `ai_answer_reports`, `ai_response_samples`, `ai_eval_cases`, `ai_eval_runs`, `vapi_request_receipts`, `vapi_refusals`, `on_call_settings`, `on_call_shifts`, `on_call_reminders_sent`, `store_lookup_guards`, `business_message_only`, `ai_model_choices`, `ai_model_eval_runs`, `ai_model_change_requests`, `ai_change_rollouts`, `call_samples`, `emergency_ack_alerts`, `setup_test_calls`
- [Knowledge](#knowledge): `knowledge_items`, `knowledge_versions`, `knowledge_gaps`
- [Scheduling](#scheduling): `appointments`, `appointment_confirmation_codes`, `appointment_reminders`, `appointment_reschedule_links`, `blocked_times`, `resources`, `resource_needs`, `recurring_plans`, `recurring_visits`, `job_dispatch`, `waitlist_entries`, `waitlist_offer_links`, `calendar_connections`, `calendar_sync_queue`, `restaurant_tables`, `table_combinations`, `table_states`, `table_blocks`, `table_events`
- [Messages and conversations](#messages-and-conversations): `conversations`, `conversation_messages`, `conversation_notes`, `message_templates`, `message_drafts`, `sms_messages`, `email_messages`, `platform_emails`, `email_events`, `email_unsubscribe_tokens`, `followup_tasks`, `automation_channel_reviews`, `meta_connections`, `meta_contacts`, `meta_events`, `meta_outbox`, `meta_templates`, `social_flows`, `live_notices`
- [Spam and abuse](#spam-and-abuse): `spam_settings`, `spam_incidents`, `spam_incident_events`, `spam_list_entries`
- [Automations and background work](#automations-and-background-work): `automations`, `automation_runs`, `automation_events`, `automation_dead_letters`, `workflow_executions`, `n8n_dispatch_state`, `scheduled_job_intents`, `integrations`, `integration_secrets`, `provider_health`
- [Offers, reviews and growth](#offers-reviews-and-growth): `offers`, `offer_rules`, `offer_redemptions`, `offer_events`, `offer_job_runs`, `cross_sell_rules`, `review_sources`, `reviews`
- [Billing and usage](#billing-and-usage): `plans`, `business_plans`, `billing_pack_catalog`, `billing_periods`, `allowance_buckets`, `pack_purchases`, `usage_charges`, `auto_reload_settings`, `subscriptions`, `payments`, `billing_events`, `billing_stripe_links`, `billing_outbox`, `billing_quarantine`, `billing_invoices`, `ledger_operation_keys`, `billing_checkouts`, `billing_refunds`, `billing_disputes`, `billing_email_intents`, `billing_reconcile_runs`, `billing_plan_changes`, `money_ledger`, `usage_records`, `usage_thresholds`, `usage_threshold_events`, `usage_processing_issues`, `voice_pricing`
- [Notifications, reports and support](#notifications-reports-and-support): `notifications`, `notification_preferences`, `staff_notifications`, `admin_alert_prefs`, `platform_alerts`, `platform_alert_rules`, `platform_incidents`, `platform_incident_updates`, `business_report_schedules`, `business_report_runs`, `support_tickets`, `support_ticket_notes`, `business_staff_notes`, `business_recording_policies`, `data_retention_policies`, `retention_removed_files`, `retention_purge_runs`, `business_deletion_requests`, `provider_deletions`, `legal_holds`, `number_orders`, `number_moves`, `support_ticket_messages`
- [Functions](#functions)

## Tenancy, people and access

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

- Primary key: `id`.
- `industry_id` → `public.industries` (on delete no action).
- Row security: on; policies: Members can view their business (select), zella_mfa_required (all).
- Triggers: `businesses_updated_at`, `zella_audit_privileged_trg`, `zella_business_before_trg`, `zella_business_lifecycle_trg`, `zella_business_status_trg`, `zella_business_welcome`, `zella_crm_on_industry`, `zella_industry_apply`, `zella_stripe_cancel`.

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
- Unique: `(business_id, user_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; policies: Users can view their memberships (select), zella_mfa_required (all).
- Triggers: `zella_audit_privileged_trg`.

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

- Primary key: `id`.
- `auth_user_id` → `auth.users` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `invited_by` → `auth.users` (on delete no action).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_team_capacity_trg`.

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

- Primary key: `id`.
- `id` → `auth.users` (on delete cascade).
- Row security: on; policies: Users can update their own profile (update), Users can view their own profile (select), zella_mfa_required (all).
- Triggers: `profiles_updated_at`.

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

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: staff_members_manager_delete (delete), staff_members_manager_insert (insert), staff_members_manager_update (update), staff_members_member_select (select), zella_mfa_required (all), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_staff_deactivated_trg`.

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
- Triggers: `zz_tenant_links`.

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
- `business_id` → `public.businesses` (on delete cascade).
- `staff_id` → `public.staff_members` (on delete cascade).
- Row security: on; policies: time_off_requests_read (select), zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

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
- Triggers: `zella_admin_access_guard`, `zella_audit_privileged_trg`, `zella_keep_an_owner`, `zella_keep_an_owner_turn`, `zella_platform_admin_after_trg`, `zella_platform_admin_before_trg`, `zella_platform_admin_email_check`.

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
- Triggers: `zella_approval_decided_trg`.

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

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete set null).
- `user_id` → `auth.users` (on delete set null).
- Row security: on; policies: business members can view audit logs (select), zella_mfa_required (all).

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

### `zella_migration_values`

Values a migration replaced (for example retention periods), kept so its rollback puts back exactly what it found (server only, no tenant data).

| Column | Type | Required | Default |
|---|---|---|---|
| `migration` | text | yes |  |
| `key` | text | yes |  |
| `value` | jsonb |  |  |

- Primary key: `migration, key`.
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

### `rate_limits`

Counters that slow down repeated requests per key and window.

| Column | Type | Required | Default |
|---|---|---|---|
| `key` | text | yes |  |
| `window_start` | timestamp with time zone | yes |  |
| `hits` | integer | yes | 0 |

- Primary key: `key, window_start`.
- Row security: on; policies: zella_mfa_required (all).

### `zella_migration_settings`

Platform settings a migration inserted, so its rollback removes only those (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `migration` | text | yes |  |
| `key` | text | yes |  |

- Primary key: `migration, key`.
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

### `live_switch_catalog`

Every live switch: an admin turns it off, switching it on needs the owner and the partner (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `key` | text | yes |  |
| `sort` | smallint | yes | 100 |

- Primary key: `key`.
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

### `admin_mfa_permits`

A short lived permit to verify an admin's additional authenticator, written after a fresh code from an existing one and used up on verification (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `factor_id` | uuid | yes |  |
| `expires_at` | timestamp with time zone | yes |  |

- Primary key: `factor_id`.
- `factor_id` → `auth.mfa_factors` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; policies: business_capabilities_read (select).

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
- `business_id` → `public.businesses` (on delete cascade).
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
- Row security: on; policies: industry_message_policy_read (select).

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

- Primary key: `id`.
- Unique: `(e164)`.
- Unique: `(vapi_phone_number_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business_phone_numbers_member_read (select), zella_mfa_required (all).
- Triggers: `zella_number_assign_guard`, `zella_phone_capacity_trg`.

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

- Primary key: `id`.
- Unique: `(file_path)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business_verification_documents_owner_read (select), zella_mfa_required (all).
- Triggers: `zella_document_cleanup_guard`, `zella_onboarding_document_rejected`.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

### `business_document_cleanup`

Verification uploads a cleanup run claimed as never confirmed, kept until their removal is recorded, so a confirmation and a cleanup can't both win for one file. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `path` | text | yes |  |
| `claimed_at` | timestamp with time zone | yes | now() |
| `removed_at` | timestamp with time zone |  |  |

- Primary key: `path`.
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Triggers: `zella_ai_model_guard`, `zella_audit_privileged_trg`, `zella_live_switch_guard`, `zella_recording_setting_guard`, `zella_retention_setting_guard`.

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

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business members can create customers (insert), business members can update customers (update), business members can view customers (select), zella_mfa_required (all), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_auto_assign_lead_trg`, `zella_customer_change`, `zella_dnc_trg`, `zella_welcome_new_customer`, `zz_tenant_links`.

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
- `decided_by` → `auth.users` (on delete set null).
- Row security: on; policies: business members can view pending changes (select), zella_mfa_required (all).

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
- `record_id` → `public.crm_records` (on delete cascade).
- `related_customer_id` → `public.customers` (on delete cascade).
- Row security: on; policies: customer_relationships_read (select), zella_mfa_required (all).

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
- `customer_id` → `public.customers` (on delete set null).
- Row security: on; policies: customer_requests_member_read (select), zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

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
- `given_by_customer_id` → `public.customers` (on delete cascade).
- `record_id` → `public.crm_records` (on delete cascade).
- Row security: on; policies: customer_consents_read (select), zella_mfa_required (all).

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
- Row security: on; policies: members read consents (select), zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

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
- Row security: on; policies: duplicate_reviews_select (select), zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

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

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete cascade).
- Row security: on; policies: crm_tasks_select (select), zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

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
- Triggers: `zella_record_type_defaults`, `zella_record_workflow_defaults`.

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
- Row security: on; policies: crm_records_select (select), zella_mfa_required (all), zella_record_type_enabled_read (select).
- Triggers: `zella_industry_status`, `zella_record_status_touches`, `zz_tenant_links`.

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
- Row security: on; policies: crm_record_events_select (select), zella_mfa_required (all).

### `crm_record_files`

Files attached to records, with the upload check verdict.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `record_id` | uuid | yes |  |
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

- Primary key: `id`.
- Unique: `(path)`.
- `business_id` → `public.businesses` (on delete cascade).
- `record_id` → `public.crm_records` (on delete cascade).
- Row security: on; policies: crm_record_files_read (select), zella_mfa_required (all).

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
- Row security: on; policies: zella_mfa_required (all).

### `record_workflow_presets`

Default approvals, milestones and checks per record type.

| Column | Type | Required | Default |
|---|---|---|---|
| `preset_key` | text | yes |  |
| `type_key` | text | yes |  |
| `config` | jsonb | yes |  |

- Primary key: `preset_key, type_key`.
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- `approver_relationship_id` → `public.customer_relationships` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `charge_id` → `public.customer_charges` (on delete set null).
- `file_id` → `public.crm_record_files` (on delete set null).
- `record_id` → `public.crm_records` (on delete cascade).
- Row security: on; policies: record_approvals_read (select), zella_mfa_required (all).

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
- `record_id` → `public.crm_records` (on delete cascade).
- `staff_id` → `public.staff_members` (on delete set null).
- Row security: on; policies: record_milestones_read (select), zella_mfa_required (all).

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
- `business_id` → `public.businesses` (on delete cascade).
- `record_id` → `public.crm_records` (on delete cascade).
- `staff_id` → `public.staff_members` (on delete set null).
- Row security: on; policies: record_inspections_read (select), zella_mfa_required (all).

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
- `record_id` → `public.crm_records` (on delete cascade).
- Row security: on; policies: record_exceptions_read (select), zella_mfa_required (all).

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
- `business_id` → `public.businesses` (on delete cascade).
- `record_id` → `public.crm_records` (on delete cascade).
- Row security: on; policies: record_credits_read (select), zella_mfa_required (all).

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
- Row security: on; policies: quotes_select (select), zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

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
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete set null).
- `record_id` → `public.crm_records` (on delete set null).
- Row security: on; policies: customer_charges_read (select), zella_mfa_required (all).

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
- Row security: on; policies: customer_charge_payments_read (select), zella_mfa_required (all).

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
- Triggers: `zella_lead_rule_check_trg`.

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
- Row security: on; policies: website_pages_read (select), zella_mfa_required (all).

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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

## Calls and the AI receptionist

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `conversation_id` → `public.conversations` (on delete set null).
- `customer_id` → `public.customers` (on delete set null).
- Row security: on; policies: business members can create calls (insert), business members can update calls (update), business members can view calls (select), zella_mfa_required (all), zella_module_calls_read (select), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_billing_call_spam_trg`, `zella_call_insight_queue`, `zella_call_integrity`, `zella_calls_callbacks_trg`, `zella_calls_usage`, `zella_spam_call`, `zz_tenant_links`.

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
- `customer_id` → `public.customers` (on delete set null).
- Row security: on; policies: call_messages_read (select), zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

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
- Row security: on; policies: call_insights_read (select), zella_mfa_required (all), zella_module_calls_read (select).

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
| `max_attempts` | integer | yes | 3 |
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

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete set null).
- Row security: on; policies: callbacks_select (select), zella_mfa_required (all).
- Triggers: `zella_auto_assign_callback_trg`, `zz_tenant_links`.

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
- Row security: on; policies: callback_attempts_select (select), zella_mfa_required (all).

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

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business members can view ai agents (select), zella_mfa_required (all).
- Triggers: `zella_audit_privileged_trg`, `zella_business_id_parent_trg`.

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
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business members can view ai agent configs (select), zella_mfa_required (all).
- Triggers: `zella_business_id_trg`, `zella_setup_knowledge_trg`.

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
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: agent_config_versions_read (select), agent_config_versions_select (select), zella_mfa_required (all).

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

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `version_id` → `public.agent_config_versions` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- `knowledge_item_id` → `public.knowledge_items` (on delete set null).
- Row security: on; policies: ai_answer_reports_read (select), zella_mfa_required (all).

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

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; policies: on_call_shifts_read (select), zella_mfa_required (all).
- Triggers: `zella_business_id_parent_trg`, `zz_tenant_links`.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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

- Primary key: `id`.
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- `business_id` → `public.businesses` (on delete cascade).
- `source_page_id` → `public.website_pages` (on delete set null).
- Row security: on; policies: knowledge_items_member_insert (insert), knowledge_items_member_select (select), knowledge_items_member_update (update), zella_mfa_required (all), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_knowledge_guard_trg`, `zella_knowledge_source_guard_trg`, `zella_knowledge_version_log_trg`, `zella_knowledge_zcheck_trg`.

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
- Row security: on; policies: knowledge_versions_read (select), zella_mfa_required (all).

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
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: knowledge_gaps_member_select (select), zella_mfa_required (all).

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

- Primary key: `id`.
- `assigned_to` → `public.profiles` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete set null).
- `record_id` → `public.crm_records` (on delete set null).
- `record_suggested_id` → `public.crm_records` (on delete set null).
- `staff_id` → `public.staff_members` (on delete set null).
- Row security: on; policies: business members can create appointments (insert), business members can update appointments (update), business members can view appointments (select), zella_mfa_required (all), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_appointment_after_trg`, `zella_appointment_before_trg`, `zella_appointment_conflict_guard`, `zella_appointment_message`, `zella_appointment_moved`, `zella_appointment_new`, `zella_appointment_record`, `zella_appointment_record_event`, `zella_appointment_record_match`, `zella_appointment_source_trg`, `zella_appointment_staff`, `zella_appointment_touches`, `zella_booking_messages_withdrawn`, `zella_calendar_sync_trg`, `zella_capability_appointment`, `zella_confirmation_code_trg`, `zella_cross_sell_booked`, `zella_cross_sell_completed`, `zella_no_show_followup`, `zella_resource_guard`, `zella_spam_booking_guard`, `zella_spam_booking_record`, `zella_table_clearing_trg`, `zz_tenant_links`.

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

- Primary key: `id`.
- `appointment_id` → `public.appointments` (on delete cascade).
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: appointment_reminders_select (select), zella_mfa_required (all).
- Triggers: `zella_welcome_superseded`, `zz_tenant_links`.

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
- `business_id` → `public.businesses` (on delete cascade).
- `resource_id` → `public.resources` (on delete cascade).
- `staff_id` → `public.staff_members` (on delete cascade).
- Row security: on; policies: blocked_times_member_delete (delete), blocked_times_member_insert (insert), blocked_times_member_select (select), blocked_times_member_update (update), zella_mfa_required (all), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_block_trg`, `zella_resource_block_guard`, `zz_tenant_links`.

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

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: resources_read (select), zella_mfa_required (all).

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
- `record_id` → `public.crm_records` (on delete set null).
- `staff_id` → `public.staff_members` (on delete set null).
- Row security: on; policies: recurring_plans_read (select), zella_mfa_required (all).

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
- `business_id` → `public.businesses` (on delete cascade).
- `plan_id` → `public.recurring_plans` (on delete cascade).
- Row security: on; policies: recurring_visits_read (select), zella_mfa_required (all).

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
- `business_id` → `public.businesses` (on delete cascade).
- `return_of` → `public.appointments` (on delete set null).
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
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete cascade).
- Row security: on; policies: waitlist_select (select), zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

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
- Row security: on; policies: restaurant_tables_member_select (select).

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
- Row security: on; policies: table_combinations_member_select (select).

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
- `business_id` → `public.businesses` (on delete cascade).
- `table_id` → `public.restaurant_tables` (on delete cascade).
- Row security: on; policies: table_states_member_select (select).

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
- Row security: on; policies: table_blocks_member_select (select).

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
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: table_events_member_select (select).

## Messages and conversations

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

- Primary key: `id`.
- `assigned_to` → `public.profiles` (on delete set null).
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete set null).
- Row security: on; policies: business members can create conversations (insert), business members can update conversations (update), business members can view conversations (select), zella_mfa_required (all), zella_viewer_no_delete (delete), zella_viewer_no_insert (insert), zella_viewer_no_update (update).
- Triggers: `zella_business_id_parent_trg`, `zz_tenant_links`.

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
- Row security: on; policies: business members can create conversation messages (insert), business members can view conversation messages (select), zella_mfa_required (all).
- Triggers: `zella_business_id_trg`, `zella_conversation_touch`.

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
- Row security: on; policies: members read conversation notes (select), zella_mfa_required (all).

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

### `message_drafts`

Suggested messages waiting for staff approval.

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

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete cascade).
- Row security: on; policies: message_drafts_read (select), zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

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
- `business_id` → `public.businesses` (on delete cascade).
- `conversation_id` → `public.conversations` (on delete set null).
- `customer_id` → `public.customers` (on delete set null).
- Row security: on; policies: business members can create sms (insert), business members can view sms (select), zella_mfa_required (all).
- Triggers: `zella_billing_sms_trg`, `zella_spam_sms`, `zz_tenant_links`.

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
- `customer_id` → `public.customers` (on delete set null).
- Row security: on; policies: business members can create email (insert), business members can view email (select), zella_mfa_required (all).
- Triggers: `zella_billing_email_trg`, `zella_spam_email`, `zz_tenant_links`.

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
- Row security: on; policies: platform_emails_read (select).
- Triggers: `zella_kick_platform_emails`.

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
- Row security: on; policies: zella_mfa_required (all).

### `email_unsubscribe_tokens`

Private unsubscribe links (stored hashed).

| Column | Type | Required | Default |
|---|---|---|---|
| `token` | text | yes | encode(extensions.gen_random_bytes(16... |
| `business_id` | uuid | yes |  |
| `customer_id` | uuid | yes |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `token`.
- Unique: `(business_id, customer_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete cascade).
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

- Primary key: `id`.
- `appointment_id` → `public.appointments` (on delete cascade).
- `business_id` → `public.businesses` (on delete cascade).
- `customer_id` → `public.customers` (on delete cascade).
- Row security: on; policies: followup_tasks_member_select (select), zella_mfa_required (all).
- Triggers: `zella_message_policy`, `zella_spam_reply_guard`, `zz_tenant_links`.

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
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: automation_channel_reviews_read (select).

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
- `customer_id` → `public.customers` (on delete set null).
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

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
- Row security: on; policies: zella_mfa_required (all).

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
- Row security: on; policies: social_flows_read (select), zella_mfa_required (all).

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
- Row security: on; policies: spam_incidents_read (select), zella_mfa_required (all).
- Triggers: `zella_spam_kick`, `zella_spam_queue`, `zz_tenant_links`.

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
- Row security: on; policies: spam_incident_events_read (select), zella_mfa_required (all).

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
- Row security: on; policies: spam_list_entries_read (select), zella_mfa_required (all).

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
- Triggers: `zella_audit_privileged_trg`, `zella_automation_bulk_mark`, `zella_automations_admin_pause_guard_trg`, `zella_business_id_parent_trg`, `zella_channel_review_trg`, `zella_reminder_settings_trg`.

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

- Primary key: `id`.
- `automation_id` → `public.automations` (on delete cascade).
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: business members can view automation runs (select), zella_mfa_required (all).
- Triggers: `zz_tenant_links`.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Triggers: `zella_business_id_parent_trg`.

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
- Row security: on; policies: zella_mfa_required (all).
- Triggers: `zella_business_id_trg`.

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

- Primary key: `id`.
- Row security: on; policies: zella_mfa_required (all).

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

- Primary key: `business_id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: review_sources_read (select), zella_mfa_required (all).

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

- Primary key: `id`.
- Unique: `(business_id, provider, external_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: reviews_read (select), zella_mfa_required (all).
- Triggers: `zella_review_after_insert`, `zella_review_before_insert`.

## Billing and usage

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

- Primary key: `id`.
- Unique: `(business_id, idempotency_key)`.
- Unique: `(business_id, version)`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_business_plans_immutable`.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- `subscription_id` → `public.subscriptions` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- `period_id` → `public.billing_periods` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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

- Primary key: `id`.
- Unique: `(business_id, idempotency_key)`.
- `business_id` → `public.businesses` (on delete cascade).
- `pack_code` → `public.billing_pack_catalog` (on delete no action).
- `period_id` → `public.billing_periods` (on delete no action).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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

- Primary key: `id`.
- Unique: `(business_id)`.
- `business_id` → `public.businesses` (on delete cascade).
- `plan_id` → `public.plans` (on delete restrict).
- Row security: on; policies: business members can view subscriptions (select), zella_mfa_required (all).
- Triggers: `zella_billing_email_subscription`, `zella_billing_subscription_linked`, `zella_offer_subscription_trg`, `zella_subscription_after_trg`, `zella_subscription_before_trg`.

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
- Row security: on; policies: business members can view payments (select), zella_mfa_required (all).
- Triggers: `zella_offer_payment_trg`.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_billing_email_invoice`.

### `ledger_operation_keys`

One row per money operation posted to the ledger (invoice:, payment:, refund: ...), so none is posted twice. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `operation_key` | text | yes |  |
| `business_id` | uuid |  |  |
| `created_at` | timestamp with time zone | yes | now() |

- Primary key: `operation_key`.
- `business_id` → `public.businesses` (on delete restrict).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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

- Primary key: `id`.
- Unique: `(business_id, idempotency_key)`.
- `business_id` → `public.businesses` (on delete restrict).
- `business_plan_id` → `public.business_plans` (on delete restrict).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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

- Primary key: `id`.
- Unique: `(dedupe_key)`.
- `business_id` → `public.businesses` (on delete restrict).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

### `billing_plan_changes`

Upgrades and downgrades through Stripe: from and to plan version, Stripe's previewed prorated amount and its proration time, the owner's confirmation, the schedule for a downgrade. One open per subscription. Server only.

| Column | Type | Required | Default |
|---|---|---|---|
| `id` | uuid | yes | gen_random_uuid() |
| `business_id` | uuid | yes |  |
| `subscription_id` | uuid | yes |  |
| `from_plan_id` | uuid | yes |  |
| `to_plan_id` | uuid | yes |  |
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

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete restrict).
- `from_plan_id` → `public.business_plans` (on delete restrict).
- `subscription_id` → `public.subscriptions` (on delete restrict).
- `to_plan_id` → `public.business_plans` (on delete restrict).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- `business_id` → `public.businesses` (on delete cascade).
- `call_id` → `public.calls` (on delete set null).
- `subscription_id` → `public.subscriptions` (on delete set null).
- Row security: on; policies: business members can view usage records (select), zella_mfa_required (all).
- Triggers: `zella_billing_usage_trg`.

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

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- `user_id` → `auth.users` (on delete cascade).
- Row security: on; policies: business members can create notifications (insert), users can delete their notifications (delete), users can update their notifications (update), users can view their notifications (select), zella_mfa_required (all).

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

- Primary key: `id`.
- `business_id` → `public.businesses` (on delete cascade).
- Row security: on; policies: staff_notifications_select (select), zella_mfa_required (all).
- Triggers: `zella_kick_platform_emails`, `zella_mark_staff_sms_trg`.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_business_id_parent_trg`.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.
- Triggers: `zella_recording_policy_guard`.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

### `retention_removed_files`

Verification files removed under retention: the document row and its outcome stay (server only).

| Column | Type | Required | Default |
|---|---|---|---|
| `document_id` | uuid | yes |  |
| `file_path` | text | yes |  |
| `run_id` | uuid |  |  |
| `removed_at` | timestamp with time zone | yes | now() |

- Primary key: `document_id`.
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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

- Primary key: `id`.
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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

- Primary key: `id`.
- Unique: `(provider, object_kind, external_id)`.
- `business_id` → `public.businesses` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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

- Primary key: `id`.
- Unique: `(idempotency_key)`.
- `business_id` → `public.businesses` (on delete set null).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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

- Primary key: `id`.
- `from_business` → `public.businesses` (on delete cascade).
- `phone_number_id` → `public.business_phone_numbers` (on delete cascade).
- `to_business` → `public.businesses` (on delete cascade).
- Row security: on; no policies, so roles subject to row security (signed-in users and anon) get no rows directly. Superusers and `BYPASSRLS` roles (such as the server key) are not limited by it, nor is the table owner unless `FORCE ROW LEVEL SECURITY` is set; a security definer function runs with its function owner's rights.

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
- Row security: on; policies: business members read their ticket messages (select), zella_mfa_required (all).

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

### `zella_admin_*` (84)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_admin_access_guard()` | trigger |  | server only |
| `zella_admin_access_set(p_actor uuid, p_target uuid, p_role text, p_active boolean, p_reason text, p_can_approve boolean, p_expect_role text, p_expect_active boolean)` | jsonb | yes | server only |
| `zella_admin_acknowledge_alert(p_alert_id uuid)` | boolean | yes | signed in |
| `zella_admin_agent_deliveries(p_business_id uuid, p_limit integer)` | jsonb | yes | signed in |
| `zella_admin_agent_deliveries_summary(p_business_ids uuid[])` | TABLE(business_id uuid, last_outcome text, last_at timestamp with time zone, served_7d integer, not_ready_7d integer, unknown_number_7d integer, forwarded_usage_7d integer, last_problems jsonb, last_problem_at timestamp with time zone, served_version integer, published_version integer, published_sync_status text, published_sync_error text) | yes | signed in |
| `zella_admin_alert_rule_save(p_kind text, p_rule jsonb, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_alert_rules()` | jsonb | yes | signed in |
| `zella_admin_audit(p_action text, p_entity_type text, p_entity_id uuid, p_business_id uuid, p_old jsonb, p_new jsonb)` | void | yes | server only |
| `zella_admin_automation_detail(p_id uuid)` | jsonb | yes | signed in |
| `zella_admin_automation_overview(p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_admin_automation_set_status(p_id uuid, p_status text, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_automation_templates(p_q text, p_industry text)` | jsonb | yes | signed in |
| `zella_admin_automations(p_q text, p_status text, p_trigger text, p_business uuid, p_industry uuid, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_business_automations_pause(p_business_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_business_automations_resume(p_business_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_business_deletion_confirm(p_business_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_business_deletion_requests()` | jsonb | yes | signed in |
| `zella_admin_business_note_add(p_business_id uuid, p_body text)` | jsonb | yes | signed in |
| `zella_admin_business_note_remove(p_note_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_business_notes(p_business_id uuid, p_limit integer)` | jsonb | yes | signed in |
| `zella_admin_business_options()` | jsonb | yes | signed in |
| `zella_admin_call_detail(p_call_id uuid, p_with_content boolean)` | jsonb | yes | signed in |
| `zella_admin_call_usage(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_calls(p_from timestamp with time zone, p_to timestamp with time zone, p_business uuid, p_direction text, p_status text, p_outcome text, p_failed_only boolean, p_q text, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_can(p_permission text)` | boolean | yes | signed in |
| `zella_admin_contact_lookup(p_business uuid, p_query text, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_dispatch_responses()` | jsonb | yes | signed in |
| `zella_admin_disputes(p_limit integer)` | jsonb | yes | signed in |
| `zella_admin_email_triggers()` | jsonb | yes | signed in |
| `zella_admin_eval_overview(p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_eval_run(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_invitation_cancel(p_business_id uuid, p_invitation_id uuid)` | jsonb | yes | server only |
| `zella_admin_invoices(p_business_id uuid, p_status text, p_limit integer)` | jsonb | yes | signed in |
| `zella_admin_job_intent_save(p_job text, p_intended text, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_mask(p text)` | text |  | server only |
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
| `zella_admin_number_release(p_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_numbers(p_q text, p_status text, p_business uuid, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_onboarding_change_done(p_business_id uuid, p_section text, p_note text)` | jsonb | yes | signed in |
| `zella_admin_onboarding_overview()` | jsonb | yes | signed in |
| `zella_admin_onboarding_progress(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_pack_grant(p_business_id uuid, p_pack_code text, p_reason text, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_admin_plan_change_cancel(p_change_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_plan_change_start(p_business_id uuid, p_plan_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_plan_get(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_plan_save(p_business_id uuid, p_values jsonb, p_acknowledgements jsonb, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_admin_platform_email_detail(p_id uuid)` | jsonb | yes | signed in |
| `zella_admin_platform_email_discard(p_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_platform_email_release(p_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_platform_emails(p_business uuid, p_status text, p_code text, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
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
| `zella_admin_setup_state(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_admin_template_create(p_key text, p_channel text, p_industry uuid, p_locale text, p_subject text, p_body text, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_template_retire(p_id uuid, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_template_save(p_id uuid, p_subject text, p_body text, p_reason text)` | jsonb | yes | signed in |
| `zella_admin_template_variables(p_key text, p_channel text)` | text[] | yes | server only |
| `zella_admin_templates(p_q text, p_channel text, p_scope text, p_limit integer, p_offset integer)` | jsonb | yes | signed in |
| `zella_admin_ticket_reply(p_ticket uuid, p_author uuid, p_body text)` | jsonb | yes | server only |
| `zella_admin_voice_alerts()` | jsonb | yes | signed in |
| `zella_admin_voice_overview(p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_admin_weekly_reports(p_limit integer)` | jsonb | yes | signed in |

### `zella_ai_*` (25)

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

### `zella_appointment_*` (13)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_appointment_after()` | trigger | yes | server only |
| `zella_appointment_before()` | trigger |  | server only |
| `zella_appointment_conflict_guard()` | trigger | yes | server only |
| `zella_appointment_holds_time(p_status text, p_state text, p_hold_expires timestamp with time zone)` | boolean |  | anon, signed in |
| `zella_appointment_message_trg()` | trigger | yes | server only |
| `zella_appointment_moved_trg()` | trigger | yes | server only |
| `zella_appointment_new_trg()` | trigger | yes | server only |
| `zella_appointment_record_event_trg()` | trigger | yes | server only |
| `zella_appointment_record_match_trg()` | trigger | yes | server only |
| `zella_appointment_record_trg()` | trigger | yes | server only |
| `zella_appointment_source()` | trigger |  | server only |
| `zella_appointment_staff_trg()` | trigger | yes | server only |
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

### `zella_assistant_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_assistant_config(p_business_id uuid)` | jsonb | yes | server only |
| `zella_assistant_delivery_status(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_assistant_for_call(p_called_number text, p_vapi_phone_number_id text, p_provider_call_id text)` | jsonb | yes | server only |

### `zella_audit_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_audit_admin_alert_trg()` | trigger | yes | server only |
| `zella_audit_admin_incident_trg()` | trigger | yes | server only |
| `zella_audit_privileged()` | trigger | yes | server only |

### `zella_auto_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_auto_assign_callback()` | trigger | yes | server only |
| `zella_auto_assign_lead()` | trigger | yes | server only |
| `zella_auto_reload_save(p_business_id uuid, p_resource text, p_enabled boolean, p_threshold integer, p_pack_code text, p_monthly_cap_cents bigint)` | jsonb | yes | signed in |

### `zella_b3_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_b3_cursor(p_after jsonb, OUT t timestamp with time zone, OUT id uuid, OUT k integer)` | record |  | signed in |
| `zella_b3_like(p_query text)` | text |  | anon, signed in |
| `zella_b3_member(p_business_id uuid)` | void |  | signed in |

### `zella_billing_*` (44)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_billing_balance(p_business_id uuid, p_resource text, p_at timestamp with time zone)` | jsonb | yes | server only |
| `zella_billing_bucket_rank(p_kind text, p_has_pack boolean)` | integer |  | signed in |
| `zella_billing_call_trg()` | trigger | yes | server only |
| `zella_billing_charge_call(p_call_id uuid)` | jsonb | yes | server only |
| `zella_billing_checkout_continue(p_checkout_id uuid, p_livemode boolean)` | uuid | yes | server only |
| `zella_billing_checkout_next_command(p_checkout_id uuid)` | uuid | yes | server only |
| `zella_billing_email(p_business_id uuid, p_code text, p_object text, p_occurrence text, p_data jsonb)` | uuid | yes | server only |
| `zella_billing_email_claim(p_limit integer)` | TABLE(id uuid, business_id uuid, code text, dedupe_key text, data jsonb, recipients jsonb) | yes | server only |
| `zella_billing_email_common(p_business_id uuid)` | jsonb | yes | server only |
| `zella_billing_email_done(p_id uuid, p_status text, p_error text)` | void | yes | server only |
| `zella_billing_email_invoice_trg()` | trigger | yes | server only |
| `zella_billing_email_pack_trg()` | trigger | yes | server only |
| `zella_billing_email_subscription_trg()` | trigger | yes | server only |
| `zella_billing_email_sweep()` | integer | yes | server only |
| `zella_billing_evaluate_alerts(p_business_id uuid, p_resource text)` | integer | yes | server only |
| `zella_billing_events_cursor()` | bigint | yes | server only |
| `zella_billing_events_scanned(p_started bigint, p_stored integer, p_complete boolean)` | void | yes | server only |
| `zella_billing_immutable_trg()` | trigger |  | server only |
| `zella_billing_ledger_check()` | jsonb | yes | server only |
| `zella_billing_maybe_reload(p_business_id uuid, p_resource text)` | uuid | yes | server only |
| `zella_billing_message_kind(p_meta jsonb)` | text |  | signed in |
| `zella_billing_message_trg()` | trigger | yes | server only |
| `zella_billing_nonpayment_sweep()` | jsonb | yes | server only |
| `zella_billing_open_current_periods(p_limit integer)` | integer | yes | server only |
| `zella_billing_open_period(p_business_id uuid, p_at timestamp with time zone)` | billing_periods | yes | server only |
| `zella_billing_outbox_add(p_business_id uuid, p_kind text, p_key text, p_method text, p_path text, p_body jsonb, p_local_kind text, p_local_id uuid)` | billing_outbox | yes | server only |
| `zella_billing_outbox_claim(p_limit integer, p_id uuid)` | SETOF billing_outbox | yes | server only |
| `zella_billing_outbox_result(p_id uuid, p_ok boolean, p_stripe_id text, p_response jsonb, p_error text, p_retryable boolean, p_conflict boolean, p_attempt integer)` | text | yes | server only |
| `zella_billing_overview(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_billing_pack_command(p pack_purchases)` | uuid | yes | server only |
| `zella_billing_pack_next_command(p_purchase_id uuid)` | uuid | yes | server only |
| `zella_billing_period_bounds(p_business_id uuid, p_at timestamp with time zone)` | jsonb | yes | server only |
| `zella_billing_plan_at(p_business_id uuid, p_at timestamp with time zone)` | business_plans | yes | server only |
| `zella_billing_plan_current(p_business_id uuid)` | business_plans | yes | server only |
| `zella_billing_reconcile_due()` | boolean | yes | server only |
| `zella_billing_reconcile_objects(p_objects jsonb)` | jsonb | yes | server only |
| `zella_billing_reload_trg()` | trigger | yes | server only |
| `zella_billing_retry_charges(p_limit integer)` | integer | yes | server only |
| `zella_billing_rollover_reconcile(p_period_id uuid)` | integer | yes | server only |
| `zella_billing_settings()` | jsonb | yes | server only |
| `zella_billing_subscription_linked()` | trigger | yes | server only |
| `zella_billing_usage_email_trg()` | trigger | yes | server only |
| `zella_billing_worker_check(p_secret text)` | boolean | yes | server only |
| `zella_billing_worker_kick()` | text | yes | server only |

### `zella_booking_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_booking_buffer(p_business_id uuid)` | integer | yes | server only |
| `zella_booking_choices(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_duration integer, p_window integer, p_limit integer)` | TABLE(slot_start timestamp with time zone) | yes | server only |
| `zella_booking_lock(p_business_id uuid)` | void | yes | server only |
| `zella_booking_messages_withdrawn_trg()` | trigger | yes | server only |
| `zella_booking_rules(p_business_id uuid)` | jsonb | yes | server only |

### `zella_brain_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_brain_context(p_business_id uuid)` | jsonb | yes | server only |
| `zella_brain_prompt(p_business_id uuid)` | text | yes | server only |
| `zella_brain_prompt_base(p_business_id uuid)` | text | yes | server only |
| `zella_brain_run_evals(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_brain_search(p_business_id uuid, p_query text, p_limit integer)` | jsonb | yes | server only |
| `zella_brain_tool_defs()` | jsonb |  | anon, signed in |

### `zella_business_*` (35)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_business_before_trigger()` | trigger |  | server only |
| `zella_business_connections(p_business_ids uuid[])` | TABLE(business_id uuid, business_state text, receptionist text, phone boolean, phone_numbers integer, vapi_linked boolean, answering boolean, last_served_at timestamp with time zone, calendar boolean, leads boolean, lead_sources text[], email text, problems integer, live boolean) | yes | signed in |
| `zella_business_currency(p_business_id uuid)` | text | yes | signed in |
| `zella_business_deletion_cancel(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_deletion_freeze_note()` | text |  | server only |
| `zella_business_deletion_purge_due()` | jsonb | yes | server only |
| `zella_business_deletion_request(p_business_id uuid, p_confirm_name text, p_reason text)` | jsonb | yes | signed in |
| `zella_business_deletion_status(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_duplicates(p_name text, p_phone text, p_website text, p_exclude uuid, p_creation_key uuid)` | jsonb | yes | server only |
| `zella_business_entitlements(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_entitlements_internal(p_business_id uuid)` | jsonb | yes | server only |
| `zella_business_for_number(p_called_number text, p_vapi_phone_number_id text, p_fallback uuid)` | uuid | yes | server only |
| `zella_business_language_get(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_language_plan(p_business_id uuid)` | jsonb | yes | server only |
| `zella_business_language_save(p_business_id uuid, p_primary text, p_extras text[], p_greeting text)` | boolean | yes | signed in |
| `zella_business_lifecycle_trigger()` | trigger | yes | server only |
| `zella_business_metrics(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_assigned_to uuid)` | jsonb | yes | signed in |
| `zella_business_open(p_business_id uuid, p_at timestamp with time zone)` | jsonb | yes | server only |
| `zella_business_purge_execute(p_actor uuid, p_run uuid, p_confirm_name text)` | jsonb | yes | server only |
| `zella_business_purge_files_done(p_actor uuid, p_run uuid, p_removed text[], p_error text)` | jsonb | yes | server only |
| `zella_business_purge_files_resume(p_actor uuid, p_run uuid)` | text[] | yes | server only |
| `zella_business_purge_request(p_actor uuid, p_business uuid, p_offered_at timestamp with time zone, p_offer_note text, p_reason text)` | jsonb | yes | server only |
| `zella_business_readiness(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_request(p_business_id uuid, p_kind text, p_subject text, p_description text, p_details jsonb)` | uuid | yes | signed in |
| `zella_business_services_get(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_services_save(p_business_id uuid, p_services jsonb)` | jsonb | yes | signed in |
| `zella_business_settings(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_status_trigger()` | trigger | yes | server only |
| `zella_business_ticket_reply(p_ticket uuid, p_body text, p_ref uuid)` | jsonb | yes | signed in |
| `zella_business_voice_choice(p_business_id uuid)` | jsonb | yes | server only |
| `zella_business_voice_get(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_business_voice_languages(p_business_id uuid)` | text[] | yes | server only |
| `zella_business_voice_save(p_business_id uuid, p_voice_id text)` | jsonb | yes | signed in |
| `zella_business_voice_unfit(p_business_id uuid)` | jsonb | yes | server only |
| `zella_business_welcome()` | trigger | yes | server only |

### `zella_calendar_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_calendar_can_manage(p_business_id uuid)` | boolean | yes | signed in |
| `zella_calendar_changed(p_connection_id uuid)` | boolean | yes | server only |
| `zella_calendar_connect_provider(p_business_id uuid, p_provider text, p_actor uuid, p_account_email text, p_refresh_token text, p_calendar_id text)` | uuid | yes | server only |
| `zella_calendar_disconnect(p_business_id uuid)` | integer | yes | signed in |
| `zella_calendar_live()` | boolean | yes | server only |
| `zella_calendar_mark_error(p_connection_id uuid, p_error text, p_fatal boolean)` | boolean | yes | server only |

### `zella_call_*` (25)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_call_allowance(p_business_id uuid)` | jsonb | yes | server only |
| `zella_call_config()` | jsonb | yes | server only |
| `zella_call_create_lead(p_call_id uuid, p_first_name text, p_last_name text)` | jsonb | yes | signed in |
| `zella_call_entitlement_check(p_business_id uuid)` | jsonb | yes | server only |
| `zella_call_gate(p_business_id uuid)` | jsonb | yes | server only |
| `zella_call_greeting(p_business_id uuid, p_greeting text)` | text | yes | server only |
| `zella_call_insight_queue_trg()` | trigger | yes | server only |
| `zella_call_insights_list(p_business_id uuid, p_limit integer)` | jsonb | yes | signed in |
| `zella_call_integrity_trg()` | trigger | yes | server only |
| `zella_call_mark_followed_up(p_call_id uuid)` | boolean | yes | signed in |
| `zella_call_reconcile_waiting()` | integer | yes | server only |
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

### `zella_caller_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_caller_context(p_business_id uuid, p_phone text)` | jsonb | yes | server only |
| `zella_caller_context_base(p_business_id uuid, p_phone text)` | jsonb | yes | server only |
| `zella_caller_pending_change(p_business_id uuid, p_customer_id uuid, p_email text, p_phone text, p_provider_call_id text)` | jsonb | yes | server only |

### `zella_calls_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_calls_page(p_business_id uuid, p_filter text, p_transcripts_only boolean, p_limit integer, p_after jsonb)` | jsonb |  | signed in |
| `zella_calls_to_callbacks()` | trigger | yes | server only |
| `zella_calls_to_reconcile(p_limit integer)` | jsonb | yes | server only |
| `zella_calls_usage_trg()` | trigger | yes | server only |

### `zella_can_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_can_contact(p_business_id uuid, p_customer_id uuid, p_channel text, p_purpose text)` | boolean | yes | server only |
| `zella_can_edit(p_business_id uuid)` | boolean | yes | signed in |
| `zella_can_manage(p_business_id uuid)` | boolean | yes | signed in |
| `zella_can_read_call_content(p_business_id uuid)` | boolean | yes | signed in |
| `zella_can_read_record_secrets(p_record_id uuid)` | boolean | yes | signed in |
| `zella_can_see_record_file(p_file crm_record_files)` | boolean | yes | signed in |
| `zella_can_write_brand_asset(p_name text)` | boolean | yes | signed in |

### `zella_cancel_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_cancel_callback(p_callback_id uuid, p_reason text)` | text | yes | signed in |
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

### `zella_claim_*` (25)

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
| `zella_claim_staff_sms(p_limit integer)` | jsonb | yes | server only |

### `zella_complete_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_complete_agent_sync(p_version_id uuid, p_ok boolean, p_error text)` | void | yes | server only |
| `zella_complete_event(p_event_id uuid, p_ok boolean, p_error_category text, p_error text)` | text | yes | server only |
| `zella_complete_followup_task(p_task_id uuid, p_outcome text, p_notes text, p_provider_call_id text, p_call_id uuid, p_retry_in_minutes integer)` | text | yes | server only |
| `zella_complete_knowledge_update(p_item_id uuid, p_version integer, p_ok boolean, p_error text)` | text | yes | server only |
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

### `zella_customer_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_customer_change_trg()` | trigger | yes | server only |
| `zella_customer_pending_change_decide(p_id uuid, p_approve boolean)` | jsonb | yes | signed in |
| `zella_customer_pending_changes(p_business_id uuid, p_customer_id uuid)` | jsonb | yes | signed in |
| `zella_customer_timeline(p_business_id uuid, p_customer_id uuid, p_limit integer)` | jsonb | yes | signed in |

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

### `zella_dispatch_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_dispatch_assign(p_appointment_id uuid, p_staff_id uuid, p_crew uuid[])` | void | yes | signed in |
| `zella_dispatch_board(p_business_id uuid, p_day date)` | jsonb | yes | signed in |
| `zella_dispatch_checklist(p_appointment_id uuid, p_items jsonb)` | void | yes | signed in |
| `zella_dispatch_n8n()` | jsonb | yes | server only |
| `zella_dispatch_platform_emails()` | text | yes | server only |
| `zella_dispatch_return_visit(p_appointment_id uuid, p_start timestamp with time zone, p_duration_minutes integer, p_staff_id uuid, p_reason text)` | uuid | yes | signed in |
| `zella_dispatch_status(p_appointment_id uuid, p_from text, p_to text, p_note text)` | void | yes | signed in |

### `zella_document_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_document_cleanup_guard()` | trigger | yes | server only |
| `zella_document_orphans(p_limit integer)` | jsonb | yes | server only |
| `zella_document_orphans_removed(p_paths text[])` | void | yes | server only |

### `zella_export_*` (10)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_export_claim()` | jsonb | yes | server only |
| `zella_export_customer_data(p_business_id uuid, p_customer_id uuid)` | jsonb | yes | signed in |
| `zella_export_decide(p_id uuid, p_actor uuid, p_approve boolean, p_reason text)` | text | yes | server only |
| `zella_export_files(p_id uuid, p_token uuid)` | jsonb | yes | server only |
| `zella_export_finish(p_id uuid, p_token uuid, p_ok boolean, p_manifest text, p_error text)` | text | yes | server only |
| `zella_export_pause(p_id uuid, p_token uuid, p_progress jsonb)` | boolean | yes | server only |
| `zella_export_progress(p_id uuid, p_token uuid, p_progress jsonb)` | boolean | yes | server only |
| `zella_export_request(p_business uuid, p_actor uuid, p_reason text)` | uuid | yes | server only |
| `zella_export_rows(p_id uuid, p_token uuid, p_table text, p_after text, p_limit integer)` | jsonb | yes | server only |
| `zella_export_tables()` | text[] | yes | server only |

### `zella_finish_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_finish_admin_alert_email(p_ids uuid[], p_ok boolean, p_error text)` | jsonb | yes | server only |
| `zella_finish_calendar_sync(p_queue_id uuid, p_ok boolean, p_event_id text, p_error text)` | text | yes | server only |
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

### `zella_google_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_google_lead_key_create(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_google_lead_key_revoke(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_google_lead_status(p_business_id uuid)` | jsonb | yes | signed in |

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

### `zella_industry_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_industry_act(p_biz uuid, p_rule jsonb, p_cust uuid, p_entity uuid, p_title text, p_status text, p_assigned uuid)` | void | yes | server only |
| `zella_industry_apply_trg()` | trigger | yes | server only |
| `zella_industry_key_for(p_business_id uuid)` | text | yes | server only |
| `zella_industry_rule_list(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_industry_rules_for(p_industry_id uuid)` | jsonb | yes | signed in |
| `zella_industry_status_trg()` | trigger | yes | server only |

### `zella_is_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_is_authorized(p_business_id uuid, p_customer_id uuid, p_record_id uuid, p_actor_customer_id uuid, p_permission text)` | boolean | yes | signed in |
| `zella_is_member(p_business_id uuid)` | boolean | yes | signed in |
| `zella_is_zella_owner()` | boolean | yes | server only |

### `zella_knowledge_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_knowledge_check_trg()` | trigger | yes | server only |
| `zella_knowledge_gap_editor(p_business_id uuid)` | boolean | yes | signed in |
| `zella_knowledge_gap_report(p_business_id uuid, p_days integer)` | jsonb | yes | signed in |
| `zella_knowledge_guard()` | trigger | yes | server only |
| `zella_knowledge_rollback(p_item_id uuid, p_version integer)` | boolean | yes | signed in |
| `zella_knowledge_source_guard()` | trigger | yes | server only |
| `zella_knowledge_version_log()` | trigger | yes | server only |

### `zella_language_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_language_allowance(p_business_id uuid)` | integer | yes | signed in |
| `zella_language_catalog()` | jsonb |  | anon, signed in |
| `zella_language_family(p_code text)` | text |  | server only |
| `zella_language_plan_info(p_business_id uuid)` | jsonb | yes | server only |
| `zella_language_plan_refusal(p_business_id uuid, p_primary text, p_extras text[])` | text | yes | server only |

### `zella_legal_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_legal_current(p_kind text)` | jsonb | yes | anon, signed in |
| `zella_legal_hold_place(p_actor uuid, p_business uuid, p_reason text)` | jsonb | yes | server only |
| `zella_legal_hold_release(p_actor uuid, p_hold uuid, p_reason text)` | jsonb | yes | server only |

### `zella_live_*` (8)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_live_switch_ask_stop(p_actor uuid, p_key text, p_business uuid, p_reason text)` | jsonb | yes | server only |
| `zella_live_switch_cancel(p_actor uuid, p_id uuid)` | text | yes | server only |
| `zella_live_switch_decide(p_actor uuid, p_id uuid, p_approve boolean, p_confirm text, p_reason text)` | jsonb | yes | server only |
| `zella_live_switch_guard()` | trigger |  | server only |
| `zella_live_switch_off(p_actor uuid, p_key text, p_business uuid, p_confirm text, p_reason text)` | jsonb | yes | server only |
| `zella_live_switch_request_on(p_actor uuid, p_key text, p_business uuid, p_reason text)` | uuid | yes | server only |
| `zella_live_switch_stop_dismiss(p_actor uuid, p_id uuid, p_reason text)` | text | yes | server only |
| `zella_live_switches(p_actor uuid)` | jsonb | yes | server only |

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

### `zella_message_*` (7)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_message_allowance(p_business_id uuid, p_channel text, p_kind text)` | jsonb | yes | server only |
| `zella_message_gate(p_business_id uuid, p_channel text, p_template_key text)` | jsonb | yes | server only |
| `zella_message_only(p_business uuid)` | boolean | yes | server only |
| `zella_message_policy(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_message_policy_for(p_business_id uuid)` | jsonb | yes | server only |
| `zella_message_policy_trg()` | trigger | yes | server only |
| `zella_message_summary(p_business_id uuid, p_days integer)` | jsonb | yes | signed in |

### `zella_meta_*` (18)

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

### `zella_number_*` (14)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_number_assign_guard()` | trigger |  | server only |
| `zella_number_move_cancel(p_actor uuid, p_id uuid, p_reason text)` | jsonb | yes | server only |
| `zella_number_move_complete(p_actor uuid, p_id uuid)` | jsonb | yes | server only |
| `zella_number_move_decide(p_actor uuid, p_id uuid, p_approve boolean, p_reason text)` | jsonb | yes | server only |
| `zella_number_move_prepare(p_actor uuid, p_number uuid, p_to uuid, p_consent_note text, p_consent_at timestamp with time zone, p_reason text)` | jsonb | yes | server only |
| `zella_number_moves(p_actor uuid, p_limit integer)` | jsonb | yes | server only |
| `zella_number_order_cancel(p_actor uuid, p_id uuid, p_reason text)` | jsonb | yes | server only |
| `zella_number_order_claim(p_actor uuid, p_id uuid)` | jsonb | yes | server only |
| `zella_number_order_decide(p_actor uuid, p_id uuid, p_approve boolean, p_reason text)` | jsonb | yes | server only |
| `zella_number_order_finish(p_actor uuid, p_id uuid, p_outcome text, p_order_id text, p_number_id text, p_vapi_id text, p_error text)` | jsonb | yes | server only |
| `zella_number_order_request(p_actor uuid, p_kind text, p_e164 text, p_business uuid, p_vapi_id text, p_reason text, p_key uuid)` | jsonb | yes | server only |
| `zella_number_order_resolve(p_actor uuid, p_id uuid, p_outcome text, p_reason text, p_number_id text, p_vapi_id text)` | jsonb | yes | server only |
| `zella_number_orders_list(p_actor uuid, p_limit integer)` | jsonb | yes | server only |
| `zella_number_orders_remind()` | integer | yes | server only |

### `zella_offer_*` (37)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_offer_apply_admin(p_offer_id uuid, p_business_id uuid, p_note text, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_offer_audience(p_id uuid)` | jsonb | yes | signed in |
| `zella_offer_cancel_claim(p_redemption_id uuid)` | void | yes | signed in |
| `zella_offer_capabilities()` | jsonb | yes | server only |
| `zella_offer_channel_requires(p_channel text)` | text[] |  | anon, signed in |
| `zella_offer_check_code(p_business_id uuid, p_code text)` | jsonb | yes | signed in |
| `zella_offer_claim(p_business_id uuid, p_offer_id uuid, p_code text, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_offer_detail(p_id uuid)` | jsonb | yes | signed in |
| `zella_offer_explain(p_id uuid, p_business_id uuid)` | jsonb | yes | signed in |
| `zella_offer_facts(p_business uuid)` | jsonb | yes | server only |
| `zella_offer_find_code(p_code text)` | offers | yes | server only |
| `zella_offer_is_eligible(p_offer offers, p_business uuid)` | boolean | yes | server only |
| `zella_offer_log(p_offer uuid, p_kind text, p_from text, p_to text, p_detail jsonb, p_business uuid)` | void | yes | server only |
| `zella_offer_missing(p_requires text[])` | text[] | yes | server only |
| `zella_offer_monitor(p_filter text, p_limit integer)` | jsonb | yes | signed in |
| `zella_offer_needs_approval(o offers)` | boolean | yes | server only |
| `zella_offer_on_payment()` | trigger | yes | server only |
| `zella_offer_on_subscription()` | trigger | yes | server only |
| `zella_offer_problems(o offers)` | text[] | yes | server only |
| `zella_offer_reason_text(p_reason text)` | text |  | anon, signed in |
| `zella_offer_redeem_core(p_offer uuid, p_business uuid, p_source text, p_key text, p_note text)` | jsonb | yes | server only |
| `zella_offer_report(p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_offer_retry()` | jsonb | yes | signed in |
| `zella_offer_rule_config(p_key text)` | jsonb | yes | server only |
| `zella_offer_rule_requires(p_key text)` | text[] |  | anon, signed in |
| `zella_offer_rule_results(p_eligibility jsonb, p_facts jsonb)` | jsonb |  | anon, signed in |
| `zella_offer_rule_save(p_key text, p_enabled boolean, p_config jsonb)` | void | yes | signed in |
| `zella_offer_rules_list()` | jsonb | yes | signed in |
| `zella_offer_save(p_id uuid, p_data jsonb)` | uuid | yes | signed in |
| `zella_offer_scheduler_on()` | boolean | yes | server only |
| `zella_offer_set_redemption(p_id uuid, p_status text, p_note text)` | void | yes | signed in |
| `zella_offer_slot(p_business_id uuid, p_start timestamp with time zone, p_end timestamp with time zone, p_staff_id uuid, p_exclude_customer uuid)` | integer | yes | server only |
| `zella_offer_summary(o offers)` | text |  | anon, signed in |
| `zella_offer_terms(o offers)` | jsonb |  | anon, signed in |
| `zella_offer_times(p_tables boolean, p_party integer, p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_duration integer, p_window integer, p_pref text)` | TABLE(slot_start timestamp with time zone) | yes | server only |
| `zella_offer_transition(p_id uuid, p_action text, p_note text)` | jsonb | yes | signed in |
| `zella_offer_type_requires(p_type text)` | text[] |  | anon, signed in |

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

### `zella_open_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_open_incident(p_title text, p_detail text)` | uuid | yes | signed in |
| `zella_open_incident_checked(p_title text, p_detail text, p_force boolean)` | jsonb | yes | signed in |
| `zella_open_workload(p_business_id uuid, p_user_id uuid)` | integer | yes | server only |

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

### `zella_owner_*` (21)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_owner_billing_checkout_start(p_business_id uuid, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_owner_continue_plan(p_business_id uuid)` | boolean | yes | signed in |
| `zella_owner_identity_document_add(p_business_id uuid, p_user uuid, p_kind text, p_path text, p_file_name text, p_mime text, p_size integer)` | jsonb | yes | server only |
| `zella_owner_identity_upload_check(p_business_id uuid, p_kind text)` | jsonb | yes | signed in |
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
| `zella_owner_pack_buy(p_business_id uuid, p_pack_code text, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_owner_plan_change(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_plan_change_confirm(p_business_id uuid, p_change_id uuid)` | jsonb | yes | signed in |
| `zella_owner_refund_options(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_owner_refund_request(p_business_id uuid, p_kind text, p_payment_id uuid, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_owner_rules_prompt(p_business_id uuid, p_part text)` | text | yes | server only |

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

### `zella_plan_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_plan_change_next(p_change_id uuid)` | uuid | yes | server only |
| `zella_plan_evaluate(p_values jsonb)` | jsonb | yes | signed in |
| `zella_plan_limits(p_business_id uuid)` | jsonb | yes | server only |

### `zella_platform_*` (13)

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
| `zella_platform_partner_set(p_actor uuid, p_user uuid, p_reason text)` | jsonb | yes | server only |
| `zella_platform_public_info()` | jsonb | yes | anon, signed in |
| `zella_platform_weekly_summary(p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | server only |

### `zella_post_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_post_callback_digests()` | integer | yes | server only |
| `zella_post_daily_summaries()` | integer | yes | server only |
| `zella_post_team_summaries()` | integer | yes | server only |
| `zella_post_weekly_platform_report(p_now timestamp with time zone)` | integer | yes | server only |
| `zella_post_weekly_reviews()` | integer | yes | server only |

### `zella_process_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_process_billing_event(p_provider text, p_event_id text, p_type text, p_external_subscription_id text, p_business_id uuid, p_amount_minor bigint, p_currency text, p_external_payment_id text, p_period_start timestamp with time zone, p_period_end timestamp with time zone, p_plan_slug text, p_reason text, p_event_created timestamp with time zone, p_refund_minor bigint)` | text | yes | server only |
| `zella_process_call_usage(p_call_id uuid, p_source text, p_event_id text)` | jsonb | yes | server only |
| `zella_process_cancellations()` | integer | yes | server only |

### `zella_provider_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_provider_charge_payment(p_charge_id uuid, p_kind text, p_amount_minor bigint, p_provider_ref text)` | jsonb | yes | server only |
| `zella_provider_checks_live()` | boolean | yes | server only |
| `zella_provider_deletion_result(p_id uuid, p_outcome text, p_error text)` | text | yes | server only |
| `zella_provider_deletions_claim(p_limit integer)` | jsonb | yes | server only |
| `zella_provider_rate_add(p_actor uuid, p_provider text, p_unit_cost numeric, p_increment integer, p_effective_from timestamp with time zone, p_note text, p_currency text)` | jsonb | yes | server only |
| `zella_provider_rates(p_actor uuid)` | jsonb | yes | server only |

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

### `zella_reconcile_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_reconcile_billing_events(p_limit integer)` | jsonb | yes | server only |
| `zella_reconcile_call(p_provider_call_id text, p_status_code integer, p_call jsonb)` | text | yes | server only |
| `zella_reconcile_call_usage(p_limit integer)` | jsonb | yes | server only |

### `zella_record_*` (23)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_record_activation_test(p_business_id uuid, p_ok boolean, p_detail text)` | void | yes | server only |
| `zella_record_call_result(p_source text, p_id uuid, p_outcome text, p_provider_call_id text, p_notes text)` | text | yes | server only |
| `zella_record_call_status(p_provider_call_id text, p_status text, p_called_number text, p_vapi_phone_number_id text, p_from_number text, p_direction text, p_event_at timestamp with time zone, p_ended_reason text)` | text | yes | server only |
| `zella_record_callback_attempt(p_callback_id uuid, p_outcome text, p_provider_ref text, p_error text, p_notes text)` | text | yes | signed in |
| `zella_record_charge_payment(p_charge_id uuid, p_kind text, p_amount_minor bigint, p_method text, p_note text, p_idempotency_key text)` | jsonb | yes | signed in |
| `zella_record_consent(p_business_id uuid, p_channel text, p_status text, p_source text, p_customer_id uuid, p_phone text, p_email text, p_purpose text, p_keyword text, p_evidence jsonb)` | uuid | yes | signed in |
| `zella_record_due(p_due timestamp with time zone, p_data jsonb, p_cfg jsonb, p_tz text)` | timestamp with time zone |  | anon, signed in |
| `zella_record_email_event(p_key text, p_event jsonb, p_event_id text)` | text | yes | server only |
| `zella_record_email_event_signed(p_key text, p_event jsonb, p_event_id text, p_sig jsonb)` | text | yes | server only |
| `zella_record_file_checked(p_file_id uuid, p_ok boolean, p_reason text, p_sha256 text, p_size bigint)` | jsonb | yes | server only |
| `zella_record_file_cleanup(p_limit integer)` | jsonb | yes | server only |
| `zella_record_file_storage_ok(p_name text, p_action text)` | boolean | yes | signed in |
| `zella_record_files_purged(p_paths text[])` | integer | yes | server only |
| `zella_record_inbound_call(p_provider_call_id text, p_called_number text, p_vapi_phone_number_id text, p_from_number text, p_started_at timestamp with time zone, p_ended_at timestamp with time zone, p_seconds integer, p_reason text, p_summary text, p_recording_url text, p_transcript text, p_wants_callback boolean)` | text | yes | server only |
| `zella_record_payment_result(p_business_id uuid, p_ok boolean, p_provider_ref text, p_error text)` | text | yes | server only |
| `zella_record_provider_check(p_provider text, p_ok boolean, p_detail text)` | text | yes | server only |
| `zella_record_related(p_record_id uuid)` | jsonb | yes | signed in |
| `zella_record_secrets(p_record_id uuid)` | jsonb | yes | signed in |
| `zella_record_sms_receipt(p_business_id uuid, p_external_id text, p_status text, p_error text)` | jsonb | yes | server only |
| `zella_record_status_touches_trg()` | trigger | yes | server only |
| `zella_record_type_defaults_trg()` | trigger | yes | server only |
| `zella_record_workflow_defaults_trg()` | trigger | yes | server only |
| `zella_record_workflow_save(p_business_id uuid, p_type_key text, p_workflow jsonb)` | jsonb | yes | signed in |

### `zella_recording_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_recording_effective(p_business uuid)` | boolean | yes | server only |
| `zella_recording_legal_set(p_actor uuid, p_approved boolean, p_disclosure text, p_reason text)` | jsonb | yes | server only |
| `zella_recording_policies(p_actor uuid)` | jsonb | yes | server only |
| `zella_recording_policy_guard()` | trigger |  | server only |
| `zella_recording_policy_set(p_actor uuid, p_business uuid, p_on boolean, p_reason text)` | jsonb | yes | server only |
| `zella_recording_setting_guard()` | trigger |  | server only |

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

### `zella_remind_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_remind_integrations()` | integer | yes | server only |
| `zella_remind_reconnects()` | integer | yes | server only |
| `zella_remind_upcoming_callbacks()` | integer | yes | server only |

### `zella_remove_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_remove_mfa_factor(p_user_id uuid, p_factor_id uuid)` | integer | yes | server only |
| `zella_remove_record_file(p_file_id uuid)` | jsonb | yes | signed in |
| `zella_remove_waitlist_entry(p_id uuid)` | boolean | yes | signed in |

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

### `zella_request_*` (5)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_request_activation(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_request_appointment(p_business_id uuid, p_customer_id uuid, p_phone text, p_title text, p_preferred_start timestamp with time zone, p_notes text)` | uuid | yes | server only |
| `zella_request_approval(p_business_id uuid, p_action text, p_entity_id uuid, p_details jsonb)` | uuid | yes | signed in |
| `zella_request_documents(p_business uuid, p_actor uuid, p_missing text[], p_cooldown_hours integer, p_to text, p_subject text, p_html text, p_text text)` | jsonb | yes | server only |
| `zella_request_time_off(p_business_id uuid, p_staff_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_reason text)` | uuid | yes | signed in |

### `zella_reschedule_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_reschedule_appointment(p_appointment_id uuid, p_start timestamp with time zone, p_staff_id uuid, p_requested_by text)` | jsonb | yes | signed in |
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

### `zella_review_*` (15)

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
| `zella_review_ingest(p_business_id uuid, p_status_code integer, p_items jsonb)` | jsonb | yes | server only |
| `zella_review_post_result(p_review_id uuid, p_status_code integer)` | text | yes | server only |
| `zella_review_sample(p_sample_id uuid, p_verdict text, p_note text)` | boolean | yes | signed in |
| `zella_review_save_ai_draft(p_review_id uuid, p_draft text)` | text | yes | server only |
| `zella_review_source_save(p_business_id uuid, p_account_id text, p_location_id text, p_active boolean)` | boolean | yes | signed in |
| `zella_review_template(p_rating integer, p_author text, p_business_id uuid)` | text | yes | server only |
| `zella_review_work_waiting()` | integer | yes | server only |

### `zella_run_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_run_daily_reports(p_now timestamp with time zone)` | integer | yes | server only |
| `zella_run_industry_timers()` | integer | yes | server only |
| `zella_run_permission_check()` | integer | yes | server only |
| `zella_run_schedule_group(p_group text)` | jsonb | yes | server only |
| `zella_run_scheduled_job(p_job text)` | text | yes | server only |
| `zella_run_tenant_check()` | integer | yes | server only |

### `zella_save_*` (15)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_save_agent_config_draft(p_agent_id uuid, p_config jsonb)` | uuid | yes | signed in |
| `zella_save_assignment_rules(p_business_id uuid, p_mode text, p_roles text[], p_alert_minutes integer)` | jsonb | yes | signed in |
| `zella_save_business_hours(p_business_id uuid, p_hours jsonb)` | integer | yes | signed in |
| `zella_save_business_profile(p_business_id uuid, p_fields jsonb)` | jsonb | yes | signed in |
| `zella_save_call_insight(p_call_id uuid, p_result jsonb)` | jsonb | yes | server only |
| `zella_save_combinations(p_business_id uuid, p_combinations jsonb)` | jsonb | yes | signed in |
| `zella_save_industry_rule(p_business_id uuid, p_name text, p_trigger_type text, p_config jsonb, p_enabled boolean)` | uuid | yes | signed in |
| `zella_save_my_profile(p_first_name text, p_last_name text, p_phone text)` | jsonb | yes | signed in |
| `zella_save_qualification(p_customer_id uuid, p_answers jsonb)` | text | yes | signed in |
| `zella_save_record(p_business_id uuid, p_type_key text, p_id uuid, p_title text, p_status text, p_customer_id uuid, p_assigned_to uuid, p_due_at timestamp with time zone, p_data jsonb)` | jsonb | yes | signed in |
| `zella_save_record_type(p_business_id uuid, p_key text, p_patch jsonb)` | jsonb | yes | signed in |
| `zella_save_tables(p_business_id uuid, p_tables jsonb)` | jsonb | yes | signed in |
| `zella_save_template(p_business_id uuid, p_key text, p_channel text, p_body text, p_subject text, p_locale text)` | uuid | yes | signed in |
| `zella_save_terminology(p_business_id uuid, p_words jsonb)` | jsonb | yes | signed in |
| `zella_save_usage_preferences(p_business_id uuid, p_thresholds integer[], p_mode text, p_spend_limit_cents bigint, p_fallback text)` | jsonb | yes | signed in |

### `zella_schedule_*` (4)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_schedule_audit(p_business_id uuid, p_action text, p_entity text, p_id uuid, p_new jsonb)` | void | yes | server only |
| `zella_schedule_calendar_pulls()` | integer | yes | server only |
| `zella_schedule_can_manage(p_business_id uuid)` | boolean | yes | signed in |
| `zella_schedule_can_work(p_business_id uuid)` | boolean | yes | signed in |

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

### `zella_setup_*` (9)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_setup_disabled_tools(p_business_id uuid)` | jsonb | yes | server only |
| `zella_setup_knowledge_sync(p_business_id uuid)` | integer | yes | server only |
| `zella_setup_knowledge_trg()` | trigger | yes | server only |
| `zella_setup_language_apply(p_business_id uuid, p_language text, p_greeting text)` | jsonb | yes | server only |
| `zella_setup_language_check(p_language text, p_greeting text)` | jsonb |  | server only |
| `zella_setup_plan_saved(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_setup_test_call_request(p_actor uuid, p_business uuid, p_number uuid, p_reason text)` | jsonb | yes | server only |
| `zella_setup_test_calls(p_actor uuid, p_business uuid)` | jsonb | yes | server only |
| `zella_setup_voice_apply(p_business_id uuid, p_voice_id text, p_actor uuid)` | jsonb | yes | server only |

### `zella_spam_*` (30)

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
| `zella_spam_email_trg()` | trigger | yes | server only |
| `zella_spam_finish_work(p_incident_id uuid, p_claim uuid, p_result jsonb)` | jsonb | yes | server only |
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

### `zella_staff_*` (8)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_staff_add_customer(p_business_id uuid, p_first_name text, p_last_name text, p_phone text, p_email text, p_notes text)` | jsonb | yes | signed in |
| `zella_staff_add_lead(p_business_id uuid, p_first_name text, p_last_name text, p_phone text, p_email text, p_source text, p_notes text)` | jsonb | yes | signed in |
| `zella_staff_create_callback(p_business_id uuid, p_contact_number text, p_summary text, p_preferred_at timestamp with time zone, p_customer_id uuid, p_priority text)` | uuid | yes | signed in |
| `zella_staff_create_task(p_business_id uuid, p_customer_id uuid, p_title text, p_due_at timestamp with time zone, p_assigned_to uuid, p_priority text)` | uuid | yes | signed in |
| `zella_staff_deactivated()` | trigger | yes | server only |
| `zella_staff_invite_fail(p_invitation_id uuid, p_error text)` | text | yes | server only |
| `zella_staff_invite_finalize(p_invitation_id uuid, p_actor uuid, p_auth_user_id uuid, p_existing_account boolean)` | text | yes | server only |
| `zella_staff_scorecards(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |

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

### `zella_stripe_*` (69)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_stripe_after_cancel(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_change_price(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_checkout_expire(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_checkout_session(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_customer(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_invoice_item(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_payment_intent(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_preview(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_price(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_product(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_refund(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_schedule(r billing_outbox)` | void | yes | server only |
| `zella_stripe_after_schedule_release(r billing_outbox)` | void | yes | server only |
| `zella_stripe_apply_event(p_event_id uuid, p_object jsonb, p_key_livemode boolean)` | text | yes | server only |
| `zella_stripe_bind_invoice(p_inv jsonb, p_require_paid boolean)` | jsonb | yes | server only |
| `zella_stripe_bind_lines(o jsonb, p_business_id uuid)` | jsonb | yes | server only |
| `zella_stripe_cancel_check(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_cancel_next_attempt(s subscriptions)` | integer | yes | server only |
| `zella_stripe_cancel_sync(p_business_id uuid, p_attempt integer)` | uuid | yes | server only |
| `zella_stripe_cancel_trg()` | trigger | yes | server only |
| `zella_stripe_claim_events(p_limit integer)` | TABLE(id uuid, type text, object_type text, object_id text, livemode boolean, payload jsonb) | yes | server only |
| `zella_stripe_customer(p_business_id uuid)` | text | yes | server only |
| `zella_stripe_dispute_record(e billing_events, o jsonb)` | billing_disputes | yes | server only |
| `zella_stripe_event_retry(p_event_id uuid, p_error text)` | text | yes | server only |
| `zella_stripe_event_store(p_event jsonb, p_key_livemode boolean)` | text | yes | server only |
| `zella_stripe_event_types()` | text[] |  | anon, signed in |
| `zella_stripe_failed_checkout_session(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_customer(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_payment_intent(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_price(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_product(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_refund(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_schedule_release(r billing_outbox)` | void | yes | server only |
| `zella_stripe_failed_upgrade(r billing_outbox)` | void | yes | server only |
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
| `zella_stripe_on_invoice_created(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_invoice_deleted(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_invoice_finalized(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_invoice_paid(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_invoice_payment_action_required(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_invoice_payment_failed(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_invoice_voided(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_payment_intent_payment_failed(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_payment_intent_requires_action(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_payment_intent_succeeded(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_refund_created(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_refund_failed(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_on_refund_updated(e billing_events, o jsonb)` | text | yes | server only |
| `zella_stripe_payment_problem(e billing_events, o jsonb, p_kind text)` | text | yes | server only |
| `zella_stripe_quarantine(p_event_id uuid, p_business_id uuid, p_reason text, p_detail jsonb)` | uuid | yes | server only |

### `zella_subscription_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_subscription_after()` | trigger | yes | server only |
| `zella_subscription_transition_ok(p_from text, p_to text)` | boolean |  | anon, signed in |
| `zella_subscription_trigger()` | trigger | yes | server only |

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

### `zella_team_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_team_capacity_trg()` | trigger | yes | server only |
| `zella_team_roster(p_business_id uuid)` | TABLE(user_id uuid, name text, role text) | yes | signed in |
| `zella_team_scorecard_nudge(p_now timestamp with time zone)` | integer | yes | server only |

### `zella_unsubscribe_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_unsubscribe_email(p_token text)` | jsonb | yes | anon, signed in |
| `zella_unsubscribe_lookup(p_token text)` | jsonb | yes | anon, signed in |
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

### `zella_voice_*` (6)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_voice_assistant_status()` | jsonb | yes | server only |
| `zella_voice_choices()` | jsonb | yes | server only |
| `zella_voice_fits(p_business_id uuid, p_choice jsonb)` | boolean | yes | server only |
| `zella_voice_reliability_status()` | jsonb | yes | server only |
| `zella_voice_usage(p_actor uuid, p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | server only |
| `zella_voice_usage_summary(p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | server only |

### `zella_waitlist_*` (3)

| Function | Returns | SD | Who may call |
|---|---|---|---|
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
| `zella_digits(p text)` | text |  | anon, signed in |
| `zella_entitlements(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_notify(p_business_id uuid, p_kind text, p_title text, p_body text, p_severity text, p_page_key text, p_entity_id uuid, p_user_id uuid)` | uuid | yes | server only |
| `zella_reconcile()` | integer | yes | server only |
| `zella_redact(p text)` | text |  | signed in |
| `zella_setting(p_key text, p_default jsonb)` | jsonb | yes | server only |
| `zella_tables(p_business_id uuid)` | jsonb | yes | signed in |

### Smaller groups and older helpers (202)

| Function | Returns | SD | Who may call |
|---|---|---|---|
| `zella_acknowledge_escalation(p_call_id uuid)` | text | yes | signed in |
| `zella_activation_checks(p_business_id uuid)` | jsonb | yes | server only |
| `zella_activation_report(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_active_notices(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_advance_onboarding(p_business_id uuid, p_status text)` | void | yes | server only |
| `zella_agent_config_changes(p_version_id uuid)` | jsonb | yes | signed in |
| `zella_agent_config_current(p_agent_id uuid)` | jsonb | yes | signed in |
| `zella_alert_protected_kinds()` | text[] |  | signed in |
| `zella_alert_quiet_now(p_start time without time zone, p_end time without time zone, p_tz text)` | boolean |  | server only |
| `zella_answer_knowledge_gap(p_gap_id uuid, p_answer text, p_kind text, p_title text)` | uuid | yes | signed in |
| `zella_appointments_needing_record(p_business_id uuid, p_days integer)` | jsonb | yes | signed in |
| `zella_archive_record(p_id uuid)` | boolean | yes | signed in |
| `zella_arrival_window(p_business_id uuid)` | integer | yes | server only |
| `zella_asset_type_keys()` | text[] |  | server only |
| `zella_assign_lead(p_customer_id uuid, p_user_id uuid)` | boolean | yes | signed in |
| `zella_authorize_admin_mfa_add(p_user_id uuid, p_factor_id uuid, p_expires_at timestamp with time zone)` | boolean | yes | server only |
| `zella_automation_bulk_mark_trg()` | trigger |  | server only |
| `zella_automation_readiness()` | jsonb | yes | signed in |
| `zella_automations_admin_pause_guard()` | trigger |  | server only |
| `zella_available_slots(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_duration_minutes integer, p_staff_id uuid, p_step_minutes integer, p_limit integer, p_ignore_appointment uuid)` | TABLE(slot_start timestamp with time zone, slot_end timestamp with time zone, staff_id uuid, staff_name text) | yes | signed in |
| `zella_begin_record_file(p_record_id uuid, p_file_name text, p_mime_type text, p_size_bytes bigint, p_caption text, p_private boolean)` | jsonb | yes | signed in |
| `zella_block_trigger()` | trigger | yes | server only |
| `zella_book_appointment(p_business_id uuid, p_customer_id uuid, p_title text, p_start timestamp with time zone, p_duration_minutes integer, p_staff_id uuid, p_party_size integer, p_notes text)` | uuid | yes | signed in |
| `zella_book_appointment(p_business_id uuid, p_customer_id uuid, p_title text, p_start timestamp with time zone, p_duration_minutes integer, p_staff_id uuid, p_party_size integer, p_notes text, p_metadata jsonb)` | uuid | yes | server only |
| `zella_brand_name_pairs()` | TABLE(fn text, md5_before text, old_text text, new_text text) |  | server only |
| `zella_campaign_report(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_cartesia_voice(p_business_id uuid, p_voice_id text, p_voice_language text)` | jsonb | yes | server only |
| `zella_change_business_industry(p_business_id uuid, p_industry_id uuid)` | void | yes | server only |
| `zella_child_business_id_trg()` | trigger | yes | server only |
| `zella_classify_email(p_subject text, p_body text, p_auto boolean)` | text |  | server only |
| `zella_clean_automation_config(p_type text, p_cfg jsonb)` | jsonb |  | server only |
| `zella_clean_origins(p_origins text[])` | text[] |  | signed in |
| `zella_clear_live_notice(p_business_id uuid, p_notice_id uuid)` | void | yes | signed in |
| `zella_code_sentence(p_template_key text, p_template_body text, p_vars jsonb)` | text |  | server only |
| `zella_connection_counts()` | jsonb | yes | signed in |
| `zella_connection_state(p_business_ids uuid[])` | TABLE(business_id uuid, business_state text, receptionist text, phone boolean, phone_numbers integer, vapi_linked boolean, answering boolean, last_served_at timestamp with time zone, calendar boolean, leads boolean, lead_sources text[], email text, problems integer, live boolean) | yes | server only |
| `zella_connections_to_reconnect(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_consent_record(p_business_id uuid, p_customer_id uuid, p_record_id uuid, p_kind text, p_status text, p_given_by_customer_id uuid, p_scope text, p_expires_at date, p_evidence text)` | uuid | yes | signed in |
| `zella_consent_revoke(p_id uuid, p_reason text)` | void | yes | signed in |
| `zella_conversation_touch()` | trigger | yes | server only |
| `zella_credit_add(p_record_id uuid, p_kind text, p_units integer, p_appointment_id uuid, p_note text, p_expected_balance integer)` | jsonb | yes | signed in |
| `zella_credit_balance(p_record_id uuid)` | integer | yes | server only |
| `zella_currency_exponent(p_currency text)` | integer |  | anon, signed in |
| `zella_current_subscription(p_business_id uuid)` | subscriptions | yes | server only |
| `zella_decline_waitlist_offer(p_entry_id uuid)` | void | yes | server only |
| `zella_delete_business_closure(p_closure_id uuid)` | boolean | yes | signed in |
| `zella_delete_draft_business(p_business_id uuid, p_actor uuid, p_confirm_name text, p_reason text)` | jsonb | yes | server only |
| `zella_dismiss_dead_letter(p_id uuid, p_note text)` | boolean | yes | signed in |
| `zella_dismiss_knowledge_gap(p_gap_id uuid)` | boolean | yes | signed in |
| `zella_dnc_stops_callbacks()` | trigger | yes | server only |
| `zella_emergency_ack_check()` | integer | yes | server only |
| `zella_end_user_sessions(p_user_id uuid)` | integer | yes | server only |
| `zella_ensure_crm_types(p_business_id uuid)` | integer | yes | signed in |
| `zella_entitlement_allows(p_business_id uuid, p_key text, p_add numeric)` | boolean | yes | server only |
| `zella_erase_customer(p_business_id uuid, p_customer_id uuid)` | text | yes | signed in |
| `zella_escalation_trigger_keys()` | text[] |  | anon, signed in |
| `zella_escalation_triggers(p_business_id uuid)` | text[] | yes | server only |
| `zella_evaluate_call_usage_thresholds(p_business_id uuid)` | integer | yes | server only |
| `zella_exception_open(p_record_id uuid, p_kind text, p_detail text, p_expected_by date)` | uuid | yes | signed in |
| `zella_exception_resolve(p_id uuid, p_resolution text)` | boolean | yes | signed in |
| `zella_expire_holds()` | integer | yes | server only |
| `zella_expire_waitlist_offers()` | integer | yes | server only |
| `zella_fail_call_insight(p_call_id uuid, p_error text)` | void | yes | server only |
| `zella_fail_notification(p_id uuid, p_error text)` | void | yes | server only |
| `zella_failed_work(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_fk_index_list()` | TABLE(tbl text, cols text, index_name text) |  | server only |
| `zella_fulfil_data_rights_request(p_request_id uuid, p_note text)` | jsonb | yes | signed in |
| `zella_get_call_recording(p_call_id uuid)` | jsonb | yes | signed in |
| `zella_get_review_link(p_business_id uuid)` | text | yes | signed in |
| `zella_handle_inbound_sms_keyword(p_business_id uuid, p_from text, p_body text)` | jsonb | yes | server only |
| `zella_handle_staff_unavailable(p_business_id uuid, p_staff_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_reason text)` | integer | yes | server only |
| `zella_has_role(p_business_id uuid, p_roles text[])` | boolean | yes | signed in |
| `zella_hold_slot(p_business_id uuid, p_customer_id uuid, p_title text, p_start timestamp with time zone, p_duration_minutes integer, p_staff_id uuid, p_hold_minutes integer)` | uuid | yes | server only |
| `zella_identity_provider_event(p_provider text, p_event_id text, p_reference text, p_outcome text, p_occurred_at timestamp with time zone, p_subject text)` | jsonb | yes | server only |
| `zella_inbound_email_address(p_business_id uuid)` | text | yes | server only |
| `zella_ingest_event(p_business_id uuid, p_event_type text, p_source text, p_idempotency_key text, p_payload jsonb, p_provider_event_id text, p_correlation_id uuid, p_causation_id uuid)` | jsonb | yes | server only |
| `zella_inspection_clean(p_items jsonb)` | jsonb |  | server only |
| `zella_inspection_save(p_record_id uuid, p_id uuid, p_title text, p_items jsonb, p_finish boolean, p_staff_id uuid, p_appointment_id uuid, p_expected_updated_at timestamp with time zone)` | jsonb | yes | signed in |
| `zella_integration_summary(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_invite_staff(p_business_id uuid, p_email text, p_name text, p_role text)` | uuid | yes | signed in |
| `zella_issue_quote(p_customer_id uuid, p_title text, p_expires_in_days integer)` | uuid | yes | signed in |
| `zella_join_waitlist(p_business_id uuid, p_customer_id uuid, p_title text, p_duration_minutes integer, p_earliest timestamp with time zone, p_latest timestamp with time zone, p_staff_id uuid, p_notes text)` | uuid | yes | signed in |
| `zella_keep_an_owner_trg()` | trigger | yes | server only |
| `zella_keep_an_owner_turn_trg()` | trigger | yes | server only |
| `zella_kick_platform_emails()` | trigger | yes | server only |
| `zella_languages_status()` | jsonb | yes | server only |
| `zella_latest_audit_at(p_business_ids uuid[], p_action text)` | TABLE(business_id uuid, latest timestamp with time zone) | yes | server only |
| `zella_lead_rule_check()` | trigger | yes | server only |
| `zella_lead_source_report(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)` | jsonb | yes | signed in |
| `zella_leads_page(p_business_id uuid, p_filter text, p_source text, p_assignee text, p_query text, p_view text, p_limit integer, p_after jsonb)` | jsonb |  | signed in |
| `zella_ledger_post(p_business_id uuid, p_key text, p_lines jsonb)` | boolean | yes | server only |
| `zella_list_drafts(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_list_invitations(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_lock_call_columns()` | text | yes | server only |
| `zella_mask_call_text(p_text text, p_customer uuid)` | text | yes | server only |
| `zella_mask_phone(p text)` | text |  | server only |
| `zella_match_customer(p_business_id uuid, p_phone text, p_email text)` | TABLE(customer_id uuid, certainty text) | yes | server only |
| `zella_max_party_ai(p_business_id uuid)` | integer | yes | server only |
| `zella_merge_customers(p_business_id uuid, p_keep uuid, p_drop uuid)` | jsonb | yes | signed in |
| `zella_messaging_status(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_mfa_satisfied()` | boolean | yes | anon, signed in |
| `zella_minor_to_amount(p_minor bigint, p_currency text)` | numeric |  | anon, signed in |
| `zella_module_on(p_business_id uuid, p_slug text)` | boolean | yes | signed in |
| `zella_move_open_work(p_business_id uuid, p_from uuid, p_to uuid)` | jsonb | yes | server only |
| `zella_move_sensitive_values(p_business_id uuid)` | integer | yes | server only |
| `zella_n8n_resend_auth(p_key text, p_endpoint text, p_id text, p_timestamp text, p_signature text, p_raw text)` | text | yes | server only |
| `zella_next_call_time(p_at timestamp with time zone, p_timezone text, p_start time without time zone, p_end time without time zone)` | timestamp with time zone |  | signed in |
| `zella_normalize_e164(p_number text)` | text |  | server only |
| `zella_notify_message_failures()` | integer | yes | server only |
| `zella_notify_owners(p_business_id uuid, p_kind text, p_title text, p_body text, p_severity text, p_page_key text)` | void | yes | server only |
| `zella_oauth_state_consume(p_nonce_hash text, p_user_id uuid, p_business_id uuid, p_provider text)` | boolean | yes | server only |
| `zella_oauth_state_issue(p_nonce_hash text, p_user_id uuid, p_business_id uuid, p_provider text, p_seconds integer)` | boolean | yes | server only |
| `zella_offboard_member(p_business_id uuid, p_user_id uuid, p_reassign_to uuid)` | jsonb | yes | signed in |
| `zella_order_lookup_report(p_business_id uuid, p_days integer)` | jsonb | yes | signed in |
| `zella_parent_business_id_trg()` | trigger | yes | server only |
| `zella_patch_function(p_signature text, p_marker text, p_anchor text, p_replacement text)` | text |  | server only |
| `zella_payments_live()` | boolean | yes | signed in |
| `zella_payments_switch(p_on boolean, p_worker_url text)` | jsonb | yes | server only |
| `zella_pending_approvals(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_performance_review(p_business_id uuid, p_days integer)` | jsonb | yes | signed in |
| `zella_permission_check()` | jsonb | yes | server only |
| `zella_phone_capacity_trg()` | trigger | yes | server only |
| `zella_pick_assignee(p_business_id uuid, p_exclude uuid)` | uuid | yes | server only |
| `zella_pick_tables(p_business_id uuid, p_party integer, p_start timestamp with time zone, p_end timestamp with time zone, p_ignore uuid, p_section text, p_needs text[])` | uuid[] | yes | server only |
| `zella_plain_json(j jsonb)` | jsonb |  | server only |
| `zella_plain_words(t text)` | text |  | server only |
| `zella_pre_request()` | void | yes | anon, signed in |
| `zella_prepare_email(p_business_id uuid, p_customer_id uuid, p_template_key text, p_vars jsonb, p_purpose text)` | jsonb | yes | server only |
| `zella_prepare_sms(p_business_id uuid, p_customer_id uuid, p_template_key text, p_vars jsonb, p_purpose text)` | jsonb | yes | server only |
| `zella_preset_v2_merge(p_patch jsonb)` | integer | yes | server only |
| `zella_preview_template(p_business_id uuid, p_key text, p_channel text, p_vars jsonb)` | jsonb | yes | signed in |
| `zella_provisioning_begin(p_business_id uuid, p_step text)` | jsonb | yes | server only |
| `zella_provisioning_end(p_business_id uuid, p_step text, p_attempt uuid, p_outcome text, p_error text, p_before_status text, p_before_error text)` | boolean | yes | server only |
| `zella_public_status()` | jsonb | yes | anon, signed in |
| `zella_publish_agent_config(p_version_id uuid)` | integer | yes | signed in |
| `zella_rate_limit(p_key text, p_max integer, p_window_seconds integer)` | boolean | yes | server only |
| `zella_reactivate_business(p_business_id uuid)` | void | yes | server only |
| `zella_ready_knowledge(p_business_id uuid)` | TABLE(id uuid, kind text, title text, question text, answer text, version integer) | yes | signed in |
| `zella_reassign_callback(p_callback_id uuid, p_to_user uuid)` | text | yes | signed in |
| `zella_rebalance_assignments()` | integer | yes | server only |
| `zella_rebook_line(p_appointment_id uuid)` | text | yes | server only |
| `zella_receive_inbound_email(p_key text, p_message jsonb)` | jsonb | yes | server only |
| `zella_receive_inbound_email_signed(p_key text, p_message jsonb, p_sig jsonb)` | jsonb | yes | server only |
| `zella_records_page(p_business_id uuid, p_type_key text, p_filter text, p_query text, p_limit integer, p_after jsonb)` | jsonb |  | signed in |
| `zella_register_phone_number(p_business_id uuid, p_number text, p_vapi_phone_number_id text, p_label text)` | uuid | yes | server only |
| `zella_reject_data_rights_request(p_request_id uuid, p_reason text)` | void | yes | signed in |
| `zella_release_call(p_source text, p_id uuid, p_reason text, p_defer_minutes integer)` | text | yes | server only |
| `zella_reminder_response(p_appointment_id uuid, p_response text, p_note text)` | text | yes | server only |
| `zella_reminder_settings_trg()` | trigger | yes | server only |
| `zella_require_capability(p_business_id uuid, p_key text)` | void | yes | server only |
| `zella_resend_invitation(p_invitation_id uuid)` | void | yes | signed in |
| `zella_resend_signature_ok(p_id text, p_timestamp text, p_signature text, p_raw text)` | text | yes | server only |
| `zella_response_time_report(p_business_id uuid, p_days integer)` | jsonb | yes | signed in |
| `zella_resync_reminders(p_business_id uuid)` | integer | yes | server only |
| `zella_reviews_list(p_business_id uuid, p_status text)` | jsonb | yes | signed in |
| `zella_reviews_status()` | jsonb | yes | server only |
| `zella_revoke_my_other_sessions()` | integer | yes | signed in |
| `zella_revoke_my_session(p_session_id uuid)` | boolean | yes | signed in |
| `zella_rls_coverage()` | jsonb | yes | server only |
| `zella_role_permissions_guard()` | trigger |  | server only |
| `zella_rollback_agent_config(p_version_id uuid)` | integer | yes | signed in |
| `zella_sample_ai_responses()` | integer | yes | server only |
| `zella_scan_duplicates()` | integer | yes | server only |
| `zella_seating_pref(p_business_id uuid, p_pref text)` | jsonb | yes | server only |
| `zella_security_log(p_business_id uuid, p_limit integer, p_before timestamp with time zone)` | jsonb | yes | signed in |
| `zella_seed_capability_defaults()` | integer | yes | server only |
| `zella_send_gap_reports()` | integer | yes | server only |
| `zella_sensitive_industry(p_business_id uuid)` | boolean | yes | signed in |
| `zella_session_proved_email()` | boolean | yes | signed in |
| `zella_silence_hooks(p_business_id uuid)` | jsonb | yes | server only |
| `zella_silence_timeout_seconds()` | integer | yes | server only |
| `zella_skip_followup_task(p_task_id uuid, p_reason text)` | text | yes | server only |
| `zella_skip_reminder(p_reminder_id uuid, p_reason text)` | text | yes | server only |
| `zella_slot_say(p_start timestamp with time zone, p_tz text, p_window integer)` | text |  | anon, signed in |
| `zella_sms_parts(p_body text)` | integer |  | signed in |
| `zella_social_flow(p_conversation_id uuid, p_text text, p_intent text)` | text | yes | server only |
| `zella_start_execution(p_workflow_key text, p_business_id uuid, p_event_id uuid, p_workflow_version text, p_correlation_id uuid)` | uuid | yes | server only |
| `zella_stop_callbacks_for(p_business_id uuid, p_customer_id uuid, p_phone text, p_reason text)` | integer | yes | server only |
| `zella_strict_e164(p text)` | text |  | server only |
| `zella_stuck_executions(p_minutes integer)` | SETOF workflow_executions | yes | server only |
| `zella_support_notes_guard_trg()` | trigger | yes | server only |
| `zella_support_ticket_alert_trg()` | trigger | yes | server only |
| `zella_suspend_business(p_business_id uuid, p_reason text)` | void | yes | server only |
| `zella_take_ticket_notes(p_ticket uuid, p_metadata jsonb)` | jsonb | yes | server only |
| `zella_tenant_leak_check()` | jsonb | yes | server only |
| `zella_tenant_link_guard()` | trigger | yes | server only |
| `zella_today_operations(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_track_provisioning(p_business_id uuid, p_step text, p_status text, p_error text)` | void | yes | server only |
| `zella_transfer_destination(p_provider_call_id text, p_called_number text, p_vapi_phone_number_id text, p_from_number text)` | jsonb | yes | server only |
| `zella_try_timestamptz(p text)` | timestamp with time zone |  | server only |
| `zella_usd_text(p_cents bigint)` | text |  | anon, signed in |
| `zella_valid_email(p_email text)` | boolean |  | anon, signed in |
| `zella_validate_agent_config(p_version_id uuid)` | jsonb | yes | signed in |
| `zella_validate_business_config(p_business_id uuid)` | jsonb | yes | signed in |
| `zella_vapi_authenticate(p_raw text, p_headers jsonb)` | text | yes | server only |
| `zella_vapi_refusal_record(p_message_type text, p_header_names text[], p_reason text)` | void | yes | server only |
| `zella_verify_calls()` | integer | yes | server only |
| `zella_verify_provisioning(p_business_id uuid)` | jsonb | yes | server only |
| `zella_welcome_new_customer_trg()` | trigger | yes | server only |
| `zella_welcome_superseded_trg()` | trigger | yes | server only |
| `zella_within_plan_limit(p_business_id uuid, p_key text, p_current numeric)` | boolean | yes | server only |
| `zella_workspace_navigation(p_business_id uuid)` | jsonb | yes | signed in |

