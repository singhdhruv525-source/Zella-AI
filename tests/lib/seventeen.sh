#!/usr/bin/env bash
# Sourced by tests that build an isolated copy as tests/calls/run.sh does, without the call stack: the schema baseline
# with the five live fix files, the industry seed and the 28 industries. ZELLA_SEVENTEEN lists the 17 migrations
# applied on 5 Nov, which the caller applies next. Needs REPO, ZPG_HOST and ZPG_PORT. Never production (QA-1).
#   zella_restore_with_fixes <db>    on a failed restore prints "restore failed", on a failed industry seed "FAIL
#                                    industry seed", and exits the calling script
ZELLA_SEVENTEEN=(zella_viewer_read_only zella_staff_add_lead zella_call_content_privacy zella_capabilities zella_record_links_secrets zella_money
  zella_presets_v2 zella_automation_presets_v2 zella_receptionist_industry_rules zella_readiness zella_appointment_records zella_record_files
  zella_ai_caller_fixes zella_message_courtesy zella_google_leads zella_calendar_providers zella_store_orders)
zella_restore_with_fixes() {
  local db=$1 psql_cmd=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
  "$REPO/sql/baseline/restore.sh" "$db" "$REPO/sql/zella_invitation_hardening.sql" "$REPO/sql/zella_billing_hardening.sql" "$REPO/sql/zella_mfa_enforcement.sql" \
    "$REPO/sql/zella_platform_alerts_policy_fix.sql" "$REPO/sql/zella_platform_roles_fix.sql" > /dev/null 2>&1 || { echo restore failed; exit 1; }
  { "${psql_cmd[@]}" -d "$db" -f "$REPO/sql/zella_industries_seed.sql" > /dev/null && "${psql_cmd[@]}" -d "$db" -f "$REPO/tests/calls/industries_28.sql" > /dev/null; } \
    || { echo "FAIL industry seed"; exit 1; }
}
