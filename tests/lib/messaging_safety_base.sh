#!/usr/bin/env bash
# Sourced by #728's suites (tests/merge_keeps_opt_out, tests/consent_tie_opt_out, tests/form_lead_match): the messaging
# safety order applied on an isolated copy of production (tests/lib/build_live.sh), the base #728's files go on
# (coordinator's ruling on #728, CodeAnt 4835721674): sql/zella_live_switches.sql (#730) and sql/zella_contact_window.sql
# (#731) apply before sql/zella_consent_tie_opt_out.sql, with the files they need first, in docs/admin/DEPLOY_ORDER.md's
# order. The files are read from this tree. Isolated server only (the caller has run tests/lib/isolated_guard.sh); needs
# REPO, ZPG_HOST and ZPG_PORT.
ZELLA_MESSAGING_SAFETY_FILES=(zella_customer_timezone zella_reminder_times zella_usage_month zella_admin_access_safety zella_live_switches zella_contact_window)
zella_messaging_safety_base() { # db
  local f o
  for f in "${ZELLA_MESSAGING_SAFETY_FILES[@]}"; do
    o=$(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$1" -f "$REPO/sql/$f.sql" 2>&1) \
      || { echo "messaging safety base: sql/$f.sql failed on $1: $(grep -m1 ERROR <<< "$o")" >&2; return 1; }
  done
}
