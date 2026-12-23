#!/usr/bin/env bash
# Security regression tests on an ISOLATED Postgres: restores sql/baseline (the live schema, no data), applies the
# migrations under test, then runs each *_test.sql and the concurrency checks. Never point this at production.
# Usage: [ZPG_HOST=... ZPG_PORT=...] tests/security/run.sh        Exits 1 on any failure.
#   ZSEC_PREFIX=<name>  names each test's database <name><test> instead of zsec_<test>, so parallel runs never share one
#   ZSEC_FROM=<db>      (needs ZSEC_PREFIX) copies each test's database from <db> (an isolated database that already has the migrations
#                       under test, e.g. the release rehearsal's) instead of restoring the baseline and MIGRATIONS. Each
#                       copy is created fresh (a name that already exists is refused, never dropped) and only the copies
#                       this run made are dropped, after their test or on exit
set -u
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
PREFIX=${ZSEC_PREFIX:-zsec_}; FROM=${ZSEC_FROM:-}
if [ -n "$FROM" ]; then   # restore.sh checks the server on the other path; here this script does, before any copy
  # each copy is dropped before it is made: with the shared default prefix that could be another run's copy
  [ -n "${ZSEC_PREFIX:-}" ] || { echo "REFUSED: ZSEC_FROM needs its own ZSEC_PREFIX (a name only this run uses)" >&2; exit 1; }
  . "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$FROM" || exit 1
fi
PSQL="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -X -q -v ON_ERROR_STOP=1"
FAILS=0; fail() { echo "FAIL $*"; FAILS=$((FAILS + 1)); }
# the copies this run made (ZSEC_FROM path), each with its oid: only these are ever dropped, at their test's end or on
# exit, never a database of the same name that another run made (CodeAnt P2 on #284)
declare -A MADE=()
dboid() { $PSQL -tA -d postgres -c "select oid from pg_database where datname = '$1'"; }
dropmade() { # db: only the very database this run made (same oid). A drop that fails, a database still there after it,
  # or one whose OID can't be read (a failed lookup is never "already gone") is reported and fails the suite (CodeAnt
  # P2s on #284)
  local o e rec=${MADE[$1]:-}
  [[ "$rec" =~ ^[0-9]+$ ]] || { fail "cleanup: $1 has no recorded OID; drop it by this exact name if it is this run's"; unset "MADE[$1]"; return 1; }
  if ! o=$(dboid "$1" 2>&1); then fail "cleanup: $1 could not be checked ($(head -1 <<< "$o")); drop it by this exact name"; unset "MADE[$1]"; return 1; fi
  if [ -n "$o" ] && [ "$o" = "$rec" ]; then
    if ! e=$($PSQL -d postgres -c "drop database if exists \"$1\"" 2>&1 > /dev/null); then
      fail "cleanup: $1 could not be dropped${e:+: $(head -1 <<< "$e")}; drop it by this exact name"; unset "MADE[$1]"; return 1
    fi
    if ! o=$(dboid "$1" 2>&1) || [ -n "$o" ]; then fail "cleanup: $1 could not be confirmed gone; drop it by this exact name"; unset "MADE[$1]"; return 1; fi
  fi
  unset "MADE[$1]"
}
trap 'rc=$?; for d in "${!MADE[@]}"; do dropmade "$d" || rc=1; done; exit $rc' EXIT
MIGRATIONS=(${MIGRATIONS:-zella_invitation_hardening zella_billing_hardening zella_mfa_enforcement zella_platform_roles_fix zella_platform_alerts_policy_fix zella_viewer_read_only zella_staff_add_lead zella_call_content_privacy zella_capabilities zella_record_links_secrets zella_money zella_presets_v2 zella_automation_presets_v2 zella_receptionist_industry_rules zella_readiness zella_appointment_records zella_record_files zella_ai_caller_fixes zella_message_courtesy zella_google_leads zella_calendar_providers zella_store_orders zella_record_files_purge_retry zella_callback_scheduling_edit zella_owner_invitation_acceptance zella_preset_field_privacy zella_offer_code_attempts zella_private_record_access zella_callback_call_tenant_fk zella_tenant_mismatch_log zella_dispatch_destination zella_writing_cleanup})

# every test's database name is checked before any test runs: a name the guard refuses (a prefix too long for the
# longest test name) stops the suite here, never half way with some tests run (CodeAnt P1 on #284); and on the copy
# path a name that already exists (another run's, a reused prefix) is refused, never dropped (CodeAnt P2 on #284)
if [ -n "$FROM" ]; then
  for t in "$HERE"/*_test.sql; do
    n="$PREFIX$(basename "$t" _test.sql)"
    [[ "$n" =~ ^z[a-z0-9_]{1,40}$ ]] \
      || { echo "REFUSED: '$n' is not a test database name (z + at most 40 characters); use a shorter ZSEC_PREFIX" >&2; exit 1; }
    [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists; this suite copies only into databases it creates (use a prefix of your own)" >&2; exit 1; }
  done
fi
# the run ends with a completion marker naming how many tests ran out of how many there are (CodeAnt P2 on #284): a
# suite that stops part way prints no marker. A test counts as run only once its setup (its copy or restore) worked; one
# whose setup failed is not counted, so the marker shows it (the tenant specialist's advisory on #284)
SEC_TOTAL=$(ls "$HERE"/*_test.sql | wc -l); SEC_RAN=0
for t in "$HERE"/*_test.sql; do
  name=$(basename "$t" _test.sql); db="$PREFIX$name"
  if [ -n "$FROM" ]; then
    zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$db" || exit 1
    [ "$db" != "$FROM" ] || { echo "REFUSED: the copy for $name would be $FROM itself (ZSEC_PREFIX + test name = ZSEC_FROM)" >&2; exit 1; }
    # created, never replaced: a database of that name made since the check above is refused, not dropped
    [ -z "$(dboid "$db")" ] || { echo "REFUSED: $db already exists; this suite copies only into databases it creates" >&2; exit 1; }
    $PSQL -d postgres -c "create database \"$db\" template \"$FROM\"" > /dev/null 2>&1 || { fail "copy $FROM for $name"; continue; }
    # its OID, read now: one that can't be read is never recorded as this run's (CodeAnt P2 on #284); the copy is left
    # for a person and the suite stops
    o=$(dboid "$db") || o=""
    [[ "$o" =~ ^[0-9]+$ ]] || { fail "cleanup: $db was created but its OID could not be read; it is left: drop it by this exact name"; exit 1; }
    MADE[$db]=$o
  else
    extra=(); for m in "${MIGRATIONS[@]}"; do [ -f "$REPO/sql/$m.sql" ] && extra+=("$REPO/sql/$m.sql"); done
    out=$("$REPO/sql/baseline/restore.sh" "$db" "${extra[@]}" 2>&1) || { fail "restore for $name: $(echo "$out" | grep -m2 -E 'ERROR|FAILED')"; continue; }
    # each migration must also be safe to run twice
    for m in "${extra[@]}"; do out=$({ echo "set check_function_bodies = off;"; cat "$m"; } | $PSQL -d "$db" -f - 2>&1) || fail "second run of $(basename "$m"): $(echo "$out" | grep -m1 ERROR)"; done
  fi
  # fixtures insert live businesses (see the file); nothing changes unless the fallback number guard is there
  out=$($PSQL -d "$db" -f "$REPO/tests/lib/live_business_fixtures.sql" 2>&1) || { fail "live business fixtures for $name: $(grep -m1 ERROR <<< "$out")"; continue; }
  SEC_RAN=$((SEC_RAN + 1))   # its setup worked: it runs now
  out=$($PSQL -d "$db" -f "$t" 2>&1); code=$?
  echo "$out" | grep -o 'PASS .*'
  [ $code -ne 0 ] && fail "$name: $(echo "$out" | grep -m1 -A2 -E 'ERROR|Assert')"
  [ -x "$HERE/${name}_concurrency.sh" ] && { "$HERE/${name}_concurrency.sh" "$db" || fail "$name concurrency"; }
  [ -n "$FROM" ] && dropmade "$db"
done
echo "SECURITY SUITE COMPLETE: ran=$SEC_RAN of=$SEC_TOTAL"
echo; [ $FAILS = 0 ] && echo "ALL PASSED" || { echo "$FAILS FAILED"; exit 1; }
