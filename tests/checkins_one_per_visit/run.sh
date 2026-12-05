#!/usr/bin/env bash
# sql/zella_checkins_one_per_visit.sql (D-104) on an isolated copy of production's schema before it (never production):
# the behavior checks fail without the file and pass with it (applied twice); the rollback (twice) restores the three
# functions, their grants and production's structure exactly; both files refuse a function that drifted; both refuse
# to run outside read committed and take the schema change lock; the file applies again after the rollback.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZPG_DB:-zpr_checkins_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_checkins_one_per_visit
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_checkins_one_per_visit.sql"; RB="$REPO/sql/rollback/zella_checkins_one_per_visit_rollback.sql"
T="$HERE/behavior.sql"
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
SIGS="'public.zella_set_message_policy(uuid,jsonb)'::regprocedure, 'public.zella_message_policy_for(uuid)'::regprocedure, 'public.zella_message_policy_trg()'::regprocedure"
fns() { "${P[@]}" -c "select string_agg(md5(pg_get_functiondef(oid)) || ':' || coalesce(proacl::text, '') || ':' || proowner::regrole::text, ',' order by oid::regprocedure::text) from pg_proc where oid in ($SIGS)"; }
TRG="'public.zella_message_policy_trg()'::regprocedure"
drift() { "${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef($TRG), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; }
saved() { "${P[@]}" -c "select pg_get_functiondef($TRG)"; }

if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the behavior checks passed without the migration"; exit 1; fi
echo "PASS the behavior checks fail without the migration (an owner can still choose a check-in after every visit)"
before=$(fp); before_fns=$(fns)
if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$F" 2>&1); then echo "FAIL the file ran outside read committed"; exit 1; fi
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = "$before_fns" ] || { echo "FAIL expected ISOLATION_REQUIRED and no change, got: $out"; exit 1; }
"${P[@]}" -f "$F" > /dev/null; after_fns=$(fns); "${P[@]}" -f "$F" > /dev/null
[ "$(fns)" = "$after_fns" ] && [ "$after_fns" != "$before_fns" ] || { echo "FAIL the first apply changed nothing or a second apply changed the functions"; exit 1; }
echo "PASS refuses outside read committed; applies, and a second run changes nothing"
"${P[@]}" -f "$T" | grep -o 'PASS .*'
rollback > /dev/null; rollback > /dev/null
[ "$(fns)" = "$before_fns" ] || { echo "FAIL the rollback did not restore the three functions and their grants exactly"; exit 1; }
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the behavior checks still pass after the rollback"; exit 1; fi
echo "PASS rollback twice restores the three functions, their grants and production's structure exactly"
def=$(saved); drift
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration applied over a drifted function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
"${P[@]}" -f "$F" > /dev/null; def=$(saved); drift
if out=$(rollback 2>&1); then echo "FAIL the rollback ran over a drifted function"; exit 1; fi
[[ "$out" == *ROLLBACK_DRIFT* ]] || { echo "FAIL expected ROLLBACK_DRIFT, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
[ "$(fns)" = "$after_fns" ] || { echo "FAIL the refused rollback changed something"; exit 1; }
echo "PASS the migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT) both refuse a function that drifted"
rollback > /dev/null; "${P[@]}" -f "$F" > /dev/null
[ "$(fns)" = "$after_fns" ] || { echo "FAIL the file did not apply again after the rollback"; exit 1; }
"${P[@]}" -f "$T" > /dev/null
echo "PASS applies again after the rollback, and the behavior checks pass again"
LOCK="hashtextextended('zella_schema_change', 0)"
for f in "$F" "$RB"; do
  grep -qF "select pg_advisory_xact_lock($LOCK);" "$f" || { echo "FAIL $(basename "$f") does not take the schema change lock"; exit 1; }
done
if out=$(PGOPTIONS='-c default_transaction_isolation=serializable' rollback 2>&1); then echo "FAIL the rollback ran outside read committed"; exit 1; fi
[[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL expected ISOLATION_REQUIRED from the rollback, got: $out"; exit 1; }
echo "PASS the migration and the rollback take the schema change lock and refuse outside read committed"
