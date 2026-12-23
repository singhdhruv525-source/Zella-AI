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
  - What a build keeps is named after everything it was built from, the building scripts too (`tests/build_fingerprint`, CodeAnt on #953).
- **Time:** 340 suites, 4 at a time, took 23 minutes on 4 processors and 15 GB with nothing else running (87 suite minutes;
  the longest is `security`, 3 minutes 17 seconds). A copy of production is 50 MB. A past state takes about 50 seconds to
  build and 2 seconds to copy once kept.
- **What a CI job would cost (none was added; an estimate, not a run):** about 25 minutes on 4 processors, plus the set-up
  of Postgres 16, Node and Deno; roughly twice that on 2 processors. Leave about 10 GB of disk for the kept states. A pull
  request could run only the suites whose files it touches, and the full set at night.
- **Money, access and deletion now also run on production now:** 45 suites moved to `tests/lib/own_state.sh`: each runs on the
  state before its own file, then its checks run again on production now with nothing applied. Each caught a planted fault
  there (`tests/lib/plant.sh`; many bring their own `plant.sql`). `tests/locations/own_now.sh` and `ZF_OWN=1` in
  `tests/stripe_pipeline/lib.sh` do the same for the suites that share those helpers. Where a later decision closed a way,
  the suite checks that it is refused and tests what replaced it (two equal owners, D-80; only Zella Voice changes
  languages; only the two owners switch off).
- **`security` on production now** is its own suite, `tests/security_now` (27 test files, each on a copy of production now);
  `tests/security/run.sh` still restores the baseline by itself.
- **About the past on purpose, with the reason:** `billing_migration_order` (the order, the refusals and the rollbacks of
  five files that are applied; what they do is checked on production now by the `stripe_*`, `billing_email_fixes` and
  `location_number_billing` suites); inside `security_fixes`, `account_deletion_rollback_order.sh` (the order of three
  rollbacks); beside `live_switches` and `tool_policy_shared`, `after_stop_line.sh` and `after_caller_match.sh` (applying
  and rolling back over files that are applied) and the tests of their helpers.
- **Found by this, open (product code, not changed here).** Both only bite once `retention_purge_enabled` is on, and both
  keep `tests/security_fixes/run.sh` red until fixed:
  - *A business that ever had an account email can't be deleted.* Any account email leaves a row in
    `billing_email_intents`, whose link to `businesses` is ON DELETE RESTRICT (19 other tables have the same; the run handles
    two of them, `offer_redemptions` and `legal_holds`).
    `zella_business_deletion_purge_due` neither checks for it nor removes it: its delete fails, the run is undone for
    every business that is due, no request is marked blocked, and only a general "scheduled job failed" alert is raised.
  - *Transcripts can stay past their 90 days.* A call saved while recording is off carries "Not kept. ...".
    `zella_retention_auto_run` takes that for a transcript, `zella_recording_calls_trg` writes it back, and the run picks
    the same oldest 1000 calls 50 times every night. It records removals that did not happen, and with 1000 such calls it
    never reaches a real transcript behind them.
- **Still only about the past:** these 99 suites are green or red on a state before their own file, and never look at a
  copy of production now made by `tests/lib/build_live.sh` (measured with a marker on every such copy). They prove their
  file worked, not that production still does. `erase_customer_everything` was left because open pull requests change it.

  admin_attention, admin_businesses_page, admin_documents, admin_industry_reads, admin_number_assign,
  admin_setup_state, ai_model_gate, aiphone_ai_rollouts, aiphone_call_samples, aiphone_call_search,
  aiphone_emergency_ack, aiphone_knowledge_gaps, aiphone_number_moves, aiphone_number_orders,
  aiphone_provider_rates, aiphone_setup_test_calls, aiphone_today, assistant, batch3, booking, business_clock,
  business_email, business_email_caps, business_email_mailbox, business_email_mailbox_link,
  business_email_pending_domains, business_email_send, business_number_moves, business_request_category,
  call_attempts_cap, callback_scheduling_edit, calls_at_same_time, cancellations_job, channel, config_migration,
  contact_window, crm_updates, delivery_summary_outcomes, dispatch_destination, email_action_buttons,
  email_system, emergency_alert_email, emergency_callback_late_failure, erase_customer_everything, escalation,
  extra_line_money_rules, fk_indexes, hide_inbound_email_token, hours_ranges, inbound_email_sender,
  industry_identity, invite_emails_switch, knowledge, lead_stage_unchanged, location_book_anyway,
  location_close_choices, location_emails, location_go_live, location_lifecycle, location_numbers, location_pilot,
  location_reservations, location_screens, location_time_zone, locations, message_gate_no_plan, messaging,
  messaging_safety_order, model_defaults, number_move_closed_destination, offer_code_attempts,
  onboarding_pack_90_days, one_callback_per_transfer, orders, owner_continue_plan_ended, owner_scenarios,
  pack_90_days, phone_routing_identity, platform_emails_sending_index, pricing_v11, record_suggestion_tenant,
  released_number_moves, renewal_checkouts_policy_initplan, reports, resend_lock_order, rollback_approvals,
  rollback_runner, rollback_security, scheduler_health_fix, setup, shared_number_stop, slotblocks, tables,
  texting_registration_email, texting_send_again, texting_sender, unsubscribe_limit, windows, workflows.
- **A test can never drop the shared template** (CodeAnt on #962): 25 scripts set their clean up before checking the name they were
  given, so `DB=zlive` dropped it even when refused. The name is checked first now, and `tests/lib/template_guard_test.sh` starts all
  301 scripts with a decoy (20 seconds). Restores take turns, which ends "tuple concurrently updated" during that step.
- **Lesson:** set a clean up only after the name it will drop has been accepted.
