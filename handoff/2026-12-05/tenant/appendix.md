## Appendix A. Links between tenant rows with no database guard (135 of 178)

Generated from the catalog of the isolated rebuild (section 2). "single FK" means a foreign key on the ID alone; "no FK" means none. Each row is closed by group G7 (or G1, G3 where named) with a composite foreign key `(business_id, column)` or, for polymorphic columns, a guard.

| Table | Column | Points at |
|---|---|---|
| `agent_config_versions` | `agent_id` | single FK to `ai_agents` |
| `ai_answer_reports` | `call_id` | single FK to `calls` |
| `ai_answer_reports` | `knowledge_item_id` | single FK to `knowledge_items` |
| `ai_response_samples` | `call_id` | single FK to `calls` |
| `allowance_buckets` | `pack_purchase_id` | single FK to `pack_purchases` |
| `allowance_buckets` | `period_id` | single FK to `billing_periods` |
| `appointment_confirmation_codes` | `appointment_id` | single FK to `appointments` |
| `appointment_reminders` | `appointment_id` | single FK to `appointments` |
| `appointment_reschedule_links` | `appointment_id` | single FK to `appointments` |
| `assistant_deliveries` | `version_id` | single FK to `agent_config_versions` |
| `audit_logs` | `entity_id` | no FK |
| `automation_channel_reviews` | `automation_id` | single FK to `automations` |
| `automation_dead_letters` | `event_id` | single FK to `automation_events` |
| `automation_dead_letters` | `source_id` | no FK |
| `automation_events` | `causation_id` | no FK |
| `automation_events` | `correlation_id` | no FK |
| `automation_runs` | `automation_id` | single FK to `automations` |
| `billing_checkouts` | `business_plan_id` | single FK to `business_plans` |
| `billing_disputes` | `payment_id` | single FK to `payments` |
| `billing_events` | `subscription_id` | no FK |
| `billing_outbox` | `local_id` | no FK |
| `billing_periods` | `business_plan_id` | single FK to `business_plans` |
| `billing_periods` | `subscription_id` | single FK to `subscriptions` |
| `billing_plan_changes` | `from_plan_id` | single FK to `business_plans` |
| `billing_plan_changes` | `subscription_id` | single FK to `subscriptions` |
| `billing_plan_changes` | `to_plan_id` | single FK to `business_plans` |
| `billing_quarantine` | `event_id` | single FK to `billing_events` |
| `billing_refunds` | `payment_id` | single FK to `payments` |
| `billing_stripe_links` | `local_id` | no FK |
| `blocked_times` | `connection_id` | no FK |
| `business_deletion_requests` | `run_id` | no FK |
| `business_report_runs` | `schedule_id` | single FK to `business_report_schedules` |
| `calendar_sync_queue` | `appointment_id` | single FK to `appointments` |
| `call_insights` | `call_id` | single FK to `calls` |
| `call_messages` | `call_id` | single FK to `calls` |
| `callback_attempts` | `callback_id` | single FK to `callbacks` |
| `callbacks` | `appointment_id` | no FK |
| `callbacks` | `call_id` | no FK |
| `calls` | `conversation_id` | single FK to `conversations` |
| `conversation_messages` | `conversation_id` | single FK to `conversations` |
| `conversation_notes` | `author_id` | no FK |
| `conversation_notes` | `conversation_id` | single FK to `conversations` |
| `crm_record_events` | `record_id` | single FK to `crm_records` |
| `crm_record_files` | `record_id` | single FK to `crm_records` |
| `crm_record_secrets` | `record_id` | single FK to `crm_records` |
| `crm_tasks` | `entity_id` | no FK |
| `customer_charge_payments` | `charge_id` | single FK to `customer_charges` |
| `customer_charges` | `appointment_id` | single FK to `appointments` |
| `customer_charges` | `customer_id` | single FK to `customers` |
| `customer_charges` | `record_id` | single FK to `crm_records` |
| `customer_consents` | `customer_id` | single FK to `customers` |
| `customer_consents` | `given_by_customer_id` | single FK to `customers` |
| `customer_consents` | `record_id` | single FK to `crm_records` |
| `customer_pending_changes` | `customer_id` | single FK to `customers` |
| `customer_relationships` | `customer_id` | single FK to `customers` |
| `customer_relationships` | `record_id` | single FK to `crm_records` |
| `customer_relationships` | `related_customer_id` | single FK to `customers` |
| `customer_requests` | `call_id` | no FK |
| `email_events` | `email_message_id` | no FK |
| `email_messages` | `conversation_id` | single FK to `conversations` |
| `followup_tasks` | `appointment_id` | single FK to `appointments` |
| `followup_tasks` | `call_id` | no FK |
| `google_lead_events` | `submission_id` | no FK |
| `industry_automation_runs` | `automation_id` | no FK |
| `industry_automation_runs` | `record_id` | no FK |
| `integration_secrets` | `integration_id` | single FK to `integrations` |
| `job_dispatch` | `appointment_id` | single FK to `appointments` |
| `job_dispatch` | `return_of` | single FK to `appointments` |
| `knowledge_gaps` | `call_id` | no FK |
| `knowledge_gaps` | `customer_id` | no FK |
| `knowledge_gaps` | `knowledge_item_id` | no FK |
| `knowledge_items` | `source_page_id` | single FK to `website_pages` |
| `knowledge_versions` | `item_id` | single FK to `knowledge_items` |
| `lead_submissions` | `callback_id` | no FK |
| `lead_submissions` | `form_id` | no FK |
| `legal_acceptances` | `user_id` | no FK |
| `message_drafts` | `entity_id` | no FK |
| `meta_contacts` | `conversation_id` | single FK to `conversations` |
| `meta_outbox` | `conversation_id` | single FK to `conversations` |
| `money_ledger` | `operation_key` | single FK to `ledger_operation_keys` |
| `offer_redemptions` | `payment_id` | single FK to `payments` |
| `on_call_reminders_sent` | `shift_id` | no FK |
| `pack_purchases` | `period_id` | single FK to `billing_periods` |
| `platform_emails` | `user_id` | no FK |
| `provisioning_steps` | `attempt_id` | no FK |
| `record_approvals` | `approver_customer_id` | single FK to `customers` |
| `record_approvals` | `approver_relationship_id` | single FK to `customer_relationships` |
| `record_approvals` | `charge_id` | single FK to `customer_charges` |
| `record_approvals` | `file_id` | single FK to `crm_record_files` |
| `record_approvals` | `record_id` | single FK to `crm_records` |
| `record_credits` | `appointment_id` | single FK to `appointments` |
| `record_credits` | `record_id` | single FK to `crm_records` |
| `record_exceptions` | `inspection_id` | single FK to `record_inspections` |
| `record_exceptions` | `record_id` | single FK to `crm_records` |
| `record_inspections` | `appointment_id` | single FK to `appointments` |
| `record_inspections` | `record_id` | single FK to `crm_records` |
| `record_inspections` | `staff_id` | single FK to `staff_members` |
| `record_milestones` | `next_of` | single FK to `record_milestones` |
| `record_milestones` | `record_id` | single FK to `crm_records` |
| `record_milestones` | `staff_id` | single FK to `staff_members` |
| `recurring_plans` | `customer_id` | single FK to `customers` |
| `recurring_plans` | `record_id` | single FK to `crm_records` |
| `recurring_plans` | `staff_id` | single FK to `staff_members` |
| `recurring_visits` | `appointment_id` | single FK to `appointments` |
| `recurring_visits` | `plan_id` | single FK to `recurring_plans` |
| `sensitive_approvals` | `entity_id` | no FK |
| `sms_messages` | `conversation_id` | single FK to `conversations` |
| `social_flows` | `conversation_id` | single FK to `conversations` |
| `spam_incident_events` | `incident_id` | single FK to `spam_incidents` |
| `spam_incident_events` | `source_id` | no FK |
| `spam_incidents` | `last_source_id` | no FK |
| `spam_list_entries` | `incident_id` | no FK |
| `staff_notifications` | `entity_id` | no FK |
| `store_lookup_guards` | `reservation_id` | no FK |
| `support_ticket_messages` | `author_id` | no FK |
| `support_ticket_messages` | `ticket_id` | single FK to `support_tickets` |
| `table_blocks` | `table_id` | single FK to `restaurant_tables` |
| `table_events` | `appointment_id` | no FK |
| `table_events` | `table_id` | no FK |
| `table_states` | `appointment_id` | no FK |
| `table_states` | `table_id` | single FK to `restaurant_tables` |
| `time_off_requests` | `blocked_time_id` | no FK |
| `usage_charges` | `period_id` | single FK to `billing_periods` |
| `usage_charges` | `source_id` | no FK |
| `usage_processing_issues` | `call_id` | single FK to `calls` |
| `usage_records` | `adjusts_record_id` | single FK to `usage_records` |
| `usage_records` | `source_id` | no FK |
| `usage_records` | `subscription_id` | single FK to `subscriptions` |
| `usage_threshold_events` | `notification_id` | no FK |
| `waitlist_entries` | `appointment_id` | no FK |
| `waitlist_entries` | `offered_staff_id` | no FK |
| `waitlist_offer_links` | `entry_id` | single FK to `waitlist_entries` |
| `website_pages` | `source_id` | single FK to `website_sources` |
| `workflow_executions` | `correlation_id` | no FK |
| `workflow_executions` | `event_id` | single FK to `automation_events` |
