#!/usr/bin/env bash
# sql/zella_auto_reload_cap_max.sql (D-106) on an isolated copy of production's schema before it (never production):
# on top of the price list v11 (sql/zella_admin_plans_page.sql and sql/zella_pricing_v11.sql, applied first, since only
# they allow core, nova, apex and custom plans), the behavior checks fail without the file and pass with it (applied
# twice); on production's state without the price list, every business keeps today's $100,000; the rollback (twice)
# restores the functions, their grants and the structure exactly, and refuses while an owner's raised limit is saved;
# both files refuse a function that drifted, refuse to run outside read committed and take the billing chain and
# schema change locks; the file applies again after the rollback.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_auto_reload_cap_max   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZPG_DB:-zpr_reloadcap_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
NOV11=${DB}_nov11
# the clean up is set before either build, so a failed second build never leaves the first database behind
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" -qc "drop database if exists $NOV11" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null
if ! zown_now; then
"$REPO/tests/lib/build_live.sh" "$NOV11" --until zella_auto_reload_cap_max
"${P[@]}" -f "$REPO/sql/zella_admin_plans_page.sql" > /dev/null 2>&1; "${P[@]}" -f "$REPO/sql/zella_pricing_v11.sql" > /dev/null 2>&1
fi
F="$REPO/sql/zella_auto_reload_cap_max.sql"; RB="$REPO/sql/rollback/zella_auto_reload_cap_max_rollback.sql"
T="$HERE/behavior.sql"
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
fns() { "${P[@]}" -c "select string_agg(md5(pg_get_functiondef(oid)) || ':' || coalesce(proacl::text, '') || ':' || proowner::regrole::text, ',' order by oid::regprocedure::text) from pg_proc where proname in ('zella_auto_reload_save', 'zella_auto_reload_cap_max', 'zella_auto_reload_cap_max_for', 'zella_admin_set_auto_reload_cap_max')"; }
TRG="'public.zella_auto_reload_save(uuid,text,boolean,integer,text,bigint)'::regprocedure"
drift() { "${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef($TRG), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; }
saved() { "${P[@]}" -c "select pg_get_functiondef($TRG)"; }

if ! zown_now; then
if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the behavior checks passed without the migration"; exit 1; fi
echo "PASS the behavior checks fail without the migration (any business may save up to \$100,000)"
Q=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$NOV11" -qtAX -v ON_ERROR_STOP=1)
"${Q[@]}" -f "$F" > /dev/null
r=$("${Q[@]}" -c "begin; insert into public.businesses (id, name, timezone) values ('ad000000-0000-0000-0000-0000000000e0', 'Plain', 'UTC');
  select public.zella_auto_reload_cap_max_for('ad000000-0000-0000-0000-0000000000e0') ->> 'max_cents'; rollback;" | grep -E '^[0-9]+$')
[ "$r" = 10000000 ] || { echo "FAIL without the price list a business should keep today's highest, got $r"; exit 1; }
echo "PASS applies on production's state without the price list, where every business keeps today's \$100,000"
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
"${P[@]}" -c "insert into public.businesses (id, name, timezone) values ('ad000000-0000-0000-0000-0000000000e1', 'Raised', 'UTC');
  insert into public.auto_reload_cap_overrides (business_id, max_cap_cents, reason, set_by) values ('ad000000-0000-0000-0000-0000000000e1', 50000, 'test', gen_random_uuid())" > /dev/null
if out=$(rollback 2>&1); then echo "FAIL the rollback ran while a raised limit was saved"; exit 1; fi
[[ "$out" == *OVERRIDES_SET* ]] && [ "$(fns)" = "$after_fns" ] || { echo "FAIL expected OVERRIDES_SET and no change, got: $out"; exit 1; }
"${P[@]}" -c "delete from public.auto_reload_cap_overrides; delete from public.businesses where id = 'ad000000-0000-0000-0000-0000000000e1'" > /dev/null
echo "PASS the rollback refuses while a Zella Voice owner's raised limit is saved (OVERRIDES_SET), so no value is lost"
fi
if zown_now; then OUTF=$(mktemp); "${P[@]}" -v now=1 -f "$T" > "$OUTF" 2>&1 && rc=0 || rc=1
  grep -o 'PASS .*' "$OUTF" || true; [ $rc = 0 ] || echo "FAIL behavior.sql: $(grep -m1 ERROR "$OUTF")"; rm -f "$OUTF"; [ $rc = 0 ]; fi
# races (CodeAnt, PR #289); the other session locks the business as zella_admin_set_auto_reload_cap_max does. A Zella
# Voice owner lowering one business's highest while its owner saves: the save waits
# for that change and is checked against the new value. A raised limit saved while the rollback checks the table:
# the rollback waits for it and refuses (OVERRIDES_SET), so no raised limit is dropped.
"${P[@]}" -c "insert into public.businesses (id, name, timezone) values ('ad000000-0000-0000-0000-0000000000e2', 'Race', 'UTC');
  insert into auth.users (id, email, email_confirmed_at) values ('ad000000-0000-0000-0000-0000000000e3', 'race-owner@reload.test', now());
  insert into public.business_members (business_id, user_id, role, status) values ('ad000000-0000-0000-0000-0000000000e2', 'ad000000-0000-0000-0000-0000000000e3', 'owner', 'active');
  insert into public.auto_reload_cap_overrides (business_id, max_cap_cents, reason, set_by) values ('ad000000-0000-0000-0000-0000000000e2', 50000, 'test', gen_random_uuid())" > /dev/null
TMPD=$(mktemp -d)
( PGAPPNAME=zc5low "${P[@]}" -c "begin" -c "select 1 from public.businesses where id = 'ad000000-0000-0000-0000-0000000000e2' for update" -c "update public.auto_reload_cap_overrides set max_cap_cents = 20000 where business_id = 'ad000000-0000-0000-0000-0000000000e2'" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) &
for i in $(seq 100); do [ "$("${P[@]}" -c "select count(*) from pg_stat_activity where application_name = 'zc5low' and query like 'select pg_sleep%'")" = 1 ] && break; sleep 0.1; done
out=$("${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"sub\":\"ad000000-0000-0000-0000-0000000000e3\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', true); set local role authenticated;
  select public.zella_auto_reload_save('ad000000-0000-0000-0000-0000000000e2', 'minutes', true, 10, 'minutes_100', 30000) ->> 'result'; commit;" 2>&1) || true; wait
[[ "$out" == *CAP_ABOVE_PLAN* ]] && [ -z "$("${P[@]}" -c "select 1 from public.auto_reload_settings where business_id = 'ad000000-0000-0000-0000-0000000000e2'")" ] \
  || { echo "FAIL a save racing a lowered highest was not checked against the new value: $out"; exit 1; }
echo "PASS a save while a Zella Voice owner lowers the highest waits for it and is refused above the new value"
if ! zown_now; then
"${P[@]}" -c "delete from public.auto_reload_cap_overrides" > /dev/null
( PGAPPNAME=zc5raise "${P[@]}" -c "begin" -c "select 1 from public.businesses where id = 'ad000000-0000-0000-0000-0000000000e2' for update" -c "insert into public.auto_reload_cap_overrides (business_id, max_cap_cents, reason, set_by) values ('ad000000-0000-0000-0000-0000000000e2', 50000, 'test', gen_random_uuid())" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) &
for i in $(seq 100); do [ "$("${P[@]}" -c "select count(*) from pg_stat_activity where application_name = 'zc5raise' and query like 'select pg_sleep%'")" = 1 ] && break; sleep 0.1; done
out=$(rollback 2>&1) && code=0 || code=$?; wait
[ "$code" != 0 ] && [[ "$out" == *OVERRIDES_SET* ]] && [ "$(fns)" = "$after_fns" ] && [ "$("${P[@]}" -c "select count(*) from public.auto_reload_cap_overrides")" = 1 ] \
  || { echo "FAIL the rollback ran past a raised limit being saved: $code $out"; exit 1; }
echo "PASS a raised limit saved while the rollback checks the table: the rollback waits, then refuses (OVERRIDES_SET)"
"${P[@]}" -c "delete from public.auto_reload_cap_overrides; delete from public.business_members where business_id = 'ad000000-0000-0000-0000-0000000000e2';
  delete from public.businesses where id = 'ad000000-0000-0000-0000-0000000000e2'; delete from auth.users where id = 'ad000000-0000-0000-0000-0000000000e3'" > /dev/null
fi
rm -rf "$TMPD"
if ! zown_now; then
LOCK="hashtextextended('zella_schema_change', 0)"
for f in "$F" "$RB"; do
  grep -qF "select pg_advisory_xact_lock($LOCK);" "$f" || { echo "FAIL $(basename "$f") does not take the schema change lock"; exit 1; }
  grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));" "$f" || { echo "FAIL $(basename "$f") does not take the billing chain lock"; exit 1; }
done
if out=$(PGOPTIONS='-c default_transaction_isolation=serializable' rollback 2>&1); then echo "FAIL the rollback ran outside read committed"; exit 1; fi
[[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL expected ISOLATION_REQUIRED from the rollback, got: $out"; exit 1; }
echo "PASS the migration and the rollback take the billing chain and schema change locks and refuse outside read committed"
fi
