#!/usr/bin/env bash
# Sourced by the Zella Voice admin tests that run on a copy of production (tests/lib/build_live.sh): production now, or,
# when the suite sourced tests/lib/own_state.sh first, the state just before its own file (zown_until); then the suite's
# own fixtures. Needs P (the psql command array, without -d), DB and REPO, and the guard already run for DB.
# Isolated test server only, never production (QA-1). Test people only (SEC-4).
#   zella_admin_copy <fixtures.sql>  (re)creates DB; on a problem prints one FAIL line and exits the script
#   as <service|anon|user id> <sql>  runs the SQL in one transaction as that caller (signed in callers at aal2)
zella_admin_copy() {
  [ -n "$(trap -p EXIT)" ] || trap '"${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null 2>&1' EXIT   # never left behind
  "$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL could not build $DB"; exit 1; }
  . "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries   # the fixtures use a dental business
  "${P[@]}" -d $DB -f "$1" > /dev/null || { echo "FAIL fixtures"; exit 1; }
}
as() { local c
  case "$1" in
    service) c="set local request.jwt.claims = '{\"role\":\"service_role\"}'; set local role service_role;";;
    anon) c="set local request.jwt.claims = '{\"role\":\"anon\"}'; set local role anon;";;
    *) c="set local request.jwt.claims = '{\"role\":\"authenticated\",\"sub\":\"$1\",\"aal\":\"aal2\"}'; set local role authenticated;";;
  esac
  "${P[@]}" -d $DB -c "begin; $c $2; commit;" 2>&1; }
