#!/usr/bin/env bash
# sql/zella_call_attempts_cap.sql (D-103) on an isolated copy of production's schema before it (never production):
# the behavior checks fail without the file and pass with it (applied twice); saved values above 2 are lowered and
# recorded (one audit row per business for each apply that lowers something), and the rollback (twice) puts them back,
# with the functions, their grants and production's structure exactly; both files refuse a function that drifted; both
# refuse to run outside read committed and take the schema change lock; the file applies again after the rollback.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZPG_DB:-zpr_attempts_$$}
# this test builds, then drops, its own database: never the shared template build_live.sh keeps (CodeAnt, PR #286)
[ "$DB" != "${ZPG_TEMPLATE:-zlive}" ] && [ "$DB" != zlive ] || { echo "FAIL ZPG_DB=$DB is the shared template; choose another name"; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_call_attempts_cap
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_call_attempts_cap.sql"; RB="$REPO/sql/rollback/zella_call_attempts_cap_rollback.sql"
T="$HERE/behavior.sql"
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
fns() { "${P[@]}" -c "select string_agg(md5(pg_get_functiondef(oid)) || ':' || coalesce(proacl::text, '') || ':' || proowner::regrole::text, ',' order by oid::regprocedure::text) from pg_proc where proname in ('zella_clean_automation_config', 'zella_call_attempts_ceiling', 'zella_callback_attempts_cap_trg', 'zella_automation_attempts_cap_trg')"; }
TRG="'public.zella_clean_automation_config(text,jsonb)'::regprocedure"
drift() { "${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef($TRG), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; }
saved() { "${P[@]}" -c "select pg_get_functiondef($TRG)"; }

if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the behavior checks passed without the migration"; exit 1; fi
echo "PASS the behavior checks fail without the migration (a callback tries 3 times)"
"${P[@]}" -f "$HERE/seed.sql" > /dev/null
before=$(fp); before_fns=$(fns)
if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$F" 2>&1); then echo "FAIL the file ran outside read committed"; exit 1; fi
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = "$before_fns" ] || { echo "FAIL expected ISOLATION_REQUIRED and no change, got: $out"; exit 1; }
# an open callback that already had 2 attempts and waits for a third would still get it: the file refuses and changes
# nothing until staff close it (CodeAnt, PR #286)
"${P[@]}" -c "insert into public.callbacks (id, business_id, contact_number, reason, status, attempts, max_attempts, auto_call)
  values ('cb500000-0000-0000-0000-000000000016', 'cb500000-0000-0000-0000-000000000010', '+15555550125', 'missed_call', 'retry_scheduled', 2, 3, true)" > /dev/null
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the file applied while a callback waited for a third try"; exit 1; fi
[[ "$out" == *WAITING_FOR_A_THIRD_TRY* ]] && [ "$(fns)" = "$before_fns" ] && [ "$(fp)" = "$before" ] || { echo "FAIL expected WAITING_FOR_A_THIRD_TRY and no change, got: $out"; exit 1; }
"${P[@]}" -c "update public.callbacks set status = 'needs_review', auto_call = false where id = 'cb500000-0000-0000-0000-000000000016'" > /dev/null   # staff closed it
echo "PASS refuses while an open callback waits for a third try, changing nothing; applies once staff closed it"
before=$(fp)
"${P[@]}" -f "$F" > /dev/null; after_fns=$(fns); "${P[@]}" -f "$F" > /dev/null
[ "$(fns)" = "$after_fns" ] && [ "$after_fns" != "$before_fns" ] || { echo "FAIL the first apply changed nothing or a second apply changed the functions"; exit 1; }
echo "PASS refuses outside read committed; applies, and a second run changes nothing"
"${P[@]}" -f "$T" | grep -o 'PASS .*'
"${P[@]}" -f "$HERE/data_after.sql" | grep -o 'PASS .*'
# a second run never raises what a person lowered since: the owner chose 1 after the first apply (CodeAnt, PR #286)
"${P[@]}" -c "update public.automations set trigger_config = jsonb_set(trigger_config, '{max_attempts}', '1') where id = 'cb500000-0000-0000-0000-000000000011'"
"${P[@]}" -f "$F" > /dev/null
[ "$("${P[@]}" -c "select trigger_config ->> 'max_attempts' from public.automations where id = 'cb500000-0000-0000-0000-000000000011'")" = 1 ] \
  || { echo "FAIL a second run raised the owner's 1 back to 2"; exit 1; }
"${P[@]}" -c "update public.automations set trigger_config = jsonb_set(trigger_config, '{max_attempts}', '2') where id = 'cb500000-0000-0000-0000-000000000011'"
echo "PASS a second run keeps a lower value a person chose since"
rollback > /dev/null; rollback > /dev/null
"${P[@]}" -f "$HERE/data_rolled_back.sql" | grep -o 'PASS .*'
[ "$(fns)" = "$before_fns" ] || { echo "FAIL the rollback did not restore the three functions and their grants exactly"; exit 1; }
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the behavior checks still pass after the rollback"; exit 1; fi
echo "PASS rollback twice restores the functions, their grants and production's structure exactly"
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
# every apply that lowers values writes its own audit row (DB-13): the first, the one after the drift check and the
# one after the last rollback each lowered the seeded business's automation and open callback again; a second run of
# the same apply lowers nothing and writes none
audits=$("${P[@]}" -c "select count(*) || ':' || count(*) filter (where old_data = '{\"automations\": 1, \"open_callbacks\": 1, \"max_call_attempts_above\": 2, \"exhausted_callbacks_ai_off\": 1}')
  from public.audit_logs where action = 'automation.call_attempts_capped' and business_id = 'cb500000-0000-0000-0000-000000000010'")
[ "$audits" = "3:3" ] || { echo "FAIL expected one audit row per apply that lowered values (3:3), got $audits"; exit 1; }
echo "PASS each apply that lowers values writes its own audit row; a second run writes none"
LOCK="hashtextextended('zella_schema_change', 0)"
for f in "$F" "$RB"; do
  grep -qF "select pg_advisory_xact_lock($LOCK);" "$f" || { echo "FAIL $(basename "$f") does not take the schema change lock"; exit 1; }
done
if out=$(PGOPTIONS='-c default_transaction_isolation=serializable' rollback 2>&1); then echo "FAIL the rollback ran outside read committed"; exit 1; fi
[[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL expected ISOLATION_REQUIRED from the rollback, got: $out"; exit 1; }
echo "PASS the migration and the rollback take the schema change lock and refuse outside read committed"
