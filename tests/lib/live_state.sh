#!/usr/bin/env bash
# Sourced by tests that start from what production has (as in tests/billing/run.sh): tests/lib/build_full.sh, the
# channel fixture and the live files below, in order. Needs REPO. Isolated test server only, never production (QA-1).
#   zella_build_live_state <db>      builds <db>; prints what tests/lib/build_full.sh prints and returns its status
ZELLA_LIVE_STATE=(zella_platform_roles_fix zella_booking_buffers zella_channel_review zella_escalation_rules zella_knowledge_live zella_order_lookup_v2 zella_config_migration
  zella_report_schedules zella_knowledge_learning zella_assistant_delivery zella_plan_languages
  zella_holiday_availability zella_delivery_evidence zella_arrival_windows zella_tables zella_relationships zella_scheduling zella_slots_resource_blocks zella_record_workflows
  zella_batch1_security zella_batch3_pagination zella_brand_name zella_rollback_security zella_n8n_webhook_auth zella_record_files_purge_retry zella_replace_business_hours
  zella_order_lookup_reservations zella_review_sql_fixes zella_seating_handoff)
zella_build_live_state() {
  local files=() m
  for m in "${ZELLA_LIVE_STATE[@]}"; do files+=("$REPO/sql/$m.sql"); done
  "$REPO/tests/lib/build_full.sh" "$1" "$REPO/tests/channel/fixture.sql" "${files[@]}"
}
