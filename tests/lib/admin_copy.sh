#!/usr/bin/env bash
# Sourced by the Zella Voice admin tests that run on a copy of the production schema (TEMPLATE, normally zprod3) with
# sql/zella_writing_cleanup.sql, sql/zella_admin_permissions.sql and sql/zella_admin_mfa.sql applied, then the suite's
# own fixtures. Needs P (the psql command array, without -d), DB and TEMPLATE, and the guard already run for DB.
# Isolated test server only, never production (QA-1). Test people only (SEC-4).
#   zella_admin_copy <fixtures.sql>  (re)creates DB from TEMPLATE; on a problem prints one FAIL line and exits the script
#   as <service|anon|user id> <sql>  runs the SQL in one transaction as that caller (signed in callers at aal2)
zella_admin_copy() {
  local f
  "${P[@]}" -d postgres -c "set client_min_messages = warning" -c "drop database if exists $DB" -c "create database $DB template $TEMPLATE" > /dev/null \
    || { echo "FAIL could not recreate $DB from $TEMPLATE"; exit 1; }
  for f in zella_writing_cleanup zella_admin_permissions zella_admin_mfa; do "${P[@]}" -d $DB -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL $f"; exit 1; }; done
  "${P[@]}" -d $DB -f "$1" > /dev/null || { echo "FAIL fixtures"; exit 1; }
}
as() { local c
  case "$1" in
    service) c="set local request.jwt.claims = '{\"role\":\"service_role\"}'; set local role service_role;";;
    anon) c="set local request.jwt.claims = '{\"role\":\"anon\"}'; set local role anon;";;
    *) c="set local request.jwt.claims = '{\"role\":\"authenticated\",\"sub\":\"$1\",\"aal\":\"aal2\"}'; set local role authenticated;";;
  esac
  "${P[@]}" -d $DB -c "begin; $c $2; commit;" 2>&1; }
