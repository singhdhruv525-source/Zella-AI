# 22 Dec 2026: the database suites say something about production now

Follows `2026-12-22-test-suite-repairs.md`. All of this is local, on the isolated test server; no provider and no
production write.

- **One command:** `tests/run_all.sh` runs every `tests/<suite>/run.sh` and prints green, red, or not run with the reason
  (`tests/run_all.sh <suite> ...` for some). A clash between two builds is repeated by itself and reported.
- **A suite must be able to fail:** `tests/lib/plant.sh <suite>` puts one fault in the copy of production now and says CAUGHT
  or MISSED. A suite can bring its own fault in `tests/<suite>/plant.sql`. Do this for every new suite.
- **Lessons:**
  - `command | grep -q word` under `pipefail` reads a match as missing when the server is busy. It turned right answers red,
    and could let a check for a leaked field pass. Write `grep -q word <<< "$(command)"`.
  - A template database that a suite only names is lost with the machine that made it. A suite builds its own state with
    `tests/lib/build_live.sh`, under a name that carries its process id, and drops it on exit.
  - A script that stops processes by name stops other runs too. Keep the process id and stop that one.
  - Fixtures follow today's rules (a launched industry, a verified admin email, an
    own number with an approved registration, a discount approved by the owner), and the closed way is checked to be refused.
- **Time:** 340 suites, 4 at a time, took 23 minutes on 4 processors and 15 GB with nothing else running (87 suite minutes;
  the longest is `security`, 3 minutes 17 seconds). A copy of production is 50 MB. A past state takes about 50 seconds to
  build and 2 seconds to copy once kept.
- **What a CI job would cost (none was added; an estimate, not a run):** about 25 minutes on 4 processors, plus the set-up
  of Postgres 16, Node and Deno; roughly twice that on 2 processors. Leave about 10 GB of disk for the kept states. A pull
  request could run only the suites whose files it touches, and the full set at night.
- **Still only about the past:** these 146 suites are green or red on a state before their own file, and never look at a
  copy of production now made by `tests/lib/build_live.sh` (measured with a marker on every such copy). They prove their
  file worked, not that production still does. Next step: `tests/lib/own_state.sh`, money, access and deletion first.

  admin_access_safety, admin_attention, admin_businesses_page, admin_documents, admin_industry_reads,
  admin_member_role, admin_no_caller_numbers, admin_number_assign, admin_setup_state, ai_model_gate,
  aiphone_ai_rollouts, aiphone_call_samples, aiphone_call_search, aiphone_emergency_ack, aiphone_knowledge_gaps,
  aiphone_number_moves, aiphone_number_orders, aiphone_provider_rates, aiphone_setup_test_calls, aiphone_today,
  assistant, auto_reload_cap_max, batch3, billing, billing_admin_reads, billing_email_autopay,
  billing_email_fixes, billing_migration_order, billing_retry, billing_tab_reads, booking, business_clock,
  business_email, business_email_caps, business_email_mailbox, business_email_mailbox_link,
  business_email_pending_domains, business_email_send, business_number_moves, business_request_category,
  call_attempts_cap, callback_scheduling_edit, calls_at_same_time, cancellations_job, channel,
  check_renewals_stripe, checkout_never_sent, config_migration, contact_window, crm_updates,
  delivery_summary_outcomes, dispatch_destination, email_action_buttons, email_system, emergency_alert_email,
  emergency_callback_late_failure, erase_customer_everything, erase_customer_resolution_note, escalation,
  extra_line_money_rules, fk_indexes, hide_inbound_email_token, hours_ranges, inbound_email_sender,
  industry_identity, invite_emails_switch, knowledge, lead_stage_unchanged, legal_hold_deletions, live_switches,
  location_book_anyway, location_close_choices, location_emails, location_go_live, location_lifecycle,
  location_number_billing, location_numbers, location_pilot, location_reservations, location_screens,
  location_time_zone, locations, message_gate_no_plan, messaging, messaging_safety_order, mfa_policy_gap,
  mfa_policy_gap_2, model_defaults, n8n_webhook_auth, number_move_closed_destination, offer_code_attempts,
  offers_owner_only, onboarding_pack_90_days, one_callback_per_transfer, orders, owner_continue_plan_ended,
  owner_invitation_acceptance, owner_scenarios, pack_90_days, partner_equal_owner, payment_stop,
  payment_stop_calls, phone_routing_identity, plans, platform_approvers, platform_emails_sending_index,
  preset_field_privacy, pricing_v11, record_suggestion_tenant, released_number_moves,
  renewal_checkouts_policy_initplan, reports, resend_lock_order, rollback_approvals, rollback_runner,
  rollback_security, scheduler_health_fix, security, security_fixes, setup, shared_number_stop, slotblocks,
  stripe_cancel, stripe_checkout, stripe_disputes, stripe_emails, stripe_embedded_checkout, stripe_invoices,
  stripe_packs, stripe_payment_gate, stripe_pipeline, stripe_reconcile, stripe_refunds, stripe_renewals,
  stripe_usage_emails, tables, tenant_business_id, tenant_mismatch_log, texting_registration_email,
  texting_send_again, texting_sender, tool_policy_shared, unsubscribe_limit, usage_month, windows, workflows.
