#!/usr/bin/env bash
# sql/zella_call_answered.sql (part 1) and sql/zella_call_answered_readers.sql (part 2) on an ISOLATED copy of
# production (tests/lib/build_live.sh). Never point this at production.
#   the test fails before the migrations; each applies twice; the test passes (every case of the definition, the fact
#   "the caller spoke", every reader, who may run what); the rollbacks refuse the wrong order, run twice each and put
#   back exactly what was there (the whole public schema's fingerprint), keeping calls.caller_spoke and its values on
#   purpose; both apply again to the same result; drift is refused (VERSION_MISMATCH, ROLLBACK_DRIFT); a copy where
#   sql/zella_business_clock.sql's zella_check_kpis is in place is accepted.
#   [DB=<name>] [ZPG_TEMPLATE=<name>] tests/call_answered/run.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zcallans_$$}
. "$REPO/tests/lib/own_state.sh" zella_call_answered   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
# one run at a time per database, held from before the build to the end: a second run given the same DB waits, so it
# never rebuilds the database under the first (CodeAnt on #805; the same lock as tests/tenant_isolation/run.sh)
LOCKS=$(zella_lock_dir "$ZPG_HOST" "$ZPG_PORT") || exit 1; mkdir -p "$LOCKS" || exit 1
exec {run_lock}> "$LOCKS/$DB.run.lock" && flock "$run_lock" || { echo "FAIL could not lock $DB for this run"; exit 1; }
zella_refuse_template "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
export PGOPTIONS='-c client_min_messages=warning'
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB"
A="$REPO/sql/zella_call_answered.sql"; B="$REPO/sql/zella_call_answered_readers.sql"
RA="$REPO/sql/rollback/zella_call_answered_rollback.sql"; RB="$REPO/sql/rollback/zella_call_answered_readers_rollback.sql"
rb() { "$REPO/sql/rollback/run.sh" "$1" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
fp() { local o; o=$($P -f "$HERE/fingerprint.sql") || { echo FINGERPRINT_FAILED; return; }; [ ${#o} = 32 ] && echo "$o" || echo FINGERPRINT_EMPTY; }
md() { $P -c "select md5(pg_get_functiondef('$1'::regprocedure))"; }
SUM='public.zella_admin_industry_summary()'
before=$(fp); case "$before" in FINGERPRINT_*) echo "FAIL the fingerprint query failed"; exit 1;; esac
if ! zown_now; then
# PostgreSQL 17 has one more table right, m (MAINTAIN), in "all": left out, so the same text holds on 16 and 17
[ "$(md $SUM)" = 771fb8fa8101544c0bf7605a1ceef6a0 ] && ok "the copy has production's zella_admin_industry_summary (771fb8fa...)" || bad "the copy's summary is $(md $SUM)"
if $P -f "$HERE/test.sql" > /dev/null 2>&1; then bad "the test passes before the migrations"; else ok "before the migrations the test fails"; fi
out=$($P -f "$B" 2>&1); grep -q "apply sql/zella_call_answered.sql first" <<< "$out" && ok "part 2 refuses without part 1 (VERSION_MISMATCH)" || bad "part 2 alone: $(echo "$out" | grep -m1 ERROR)"

for f in "$A" "$A" "$B" "$B"; do out=$($P -f "$f" 2>&1) || bad "apply $(basename "$f"): $(echo "$out" | grep -m1 ERROR)"; done
[ $fails = 0 ] && ok "both parts apply, each twice"
fi
applied=$(fp)
if ! zown_now; then
[ "$applied" != "$before" ] && ok "the fingerprint sees the changes" || bad "the fingerprint did not change"
fi
out=$($P -f "$HERE/test.sql" 2>&1); code=$?
echo "$out" | grep -oE 'PASS .*'
[ $code -ne 0 ] && bad "test: $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT' | tr '\n' ' ')"
if ! zown_now; then
[ "$(fp)" = "$applied" ] && ok "the test left nothing behind (it rolls back)" || bad "the test changed the schema"
fi

# a call with the fact, kept across the rollback
$P -c "with b as (insert into public.businesses (name) values ('Keep test') returning id) insert into public.calls (business_id, direction, status, caller_spoke) select id, 'inbound', 'completed', true from b" > /dev/null
if ! zown_now; then
out=$(rb "$RA"); grep -q ROLLBACK_DRIFT <<< "$out" && [ "$(fp)" = "$applied" ] && ok "part 1's rollback refuses while part 2 is applied (ROLLBACK_DRIFT), nothing changed" || bad "part 1 rolled back first: $(echo "$out" | grep -m1 ERROR)"
for f in "$RB" "$RB" "$RA" "$RA"; do out=$(rb "$f") || bad "rollback $(basename "$f"): $(echo "$out" | grep -m1 -E 'ERROR|refused')"; done
[ "$(fp)" = "$before" ] && ok "the rollbacks run twice each and restore everything exactly (whole public schema fingerprint, calls.caller_spoke aside)" || bad "the rollbacks left a difference"
[ "$(md $SUM)" = 771fb8fa8101544c0bf7605a1ceef6a0 ] && [ "$(md 'public.zella_reconcile_call(text,integer,jsonb)')" = 3ce8361c504180cd05c1def66c7914a1 ] \
  && [ "$($P -c "select md5(pg_get_viewdef('public.calls_view'::regclass))")" = c989772614930589957e2a0196ef9e22 ] \
  && [ "$($P -c "select reloptions::text || replace(relacl::text, 'arwdDxtm', 'arwdDxt') from pg_class where oid = 'public.calls_view'::regclass")" = '{security_invoker=false,security_barrier=true}{postgres=arwdDxt/postgres,service_role=arwdDxt/postgres,authenticated=r/postgres}' ] \
  && ok "after the rollbacks: production's summary, zella_reconcile_call and calls_view (text, options, grants)" || bad "after the rollbacks: not production's"
[ "$($P -c "select count(*) from public.calls where caller_spoke")" = 1 ] && ok "calls.caller_spoke is kept with its values (DB-4)" || bad "caller_spoke not kept"
for f in "$A" "$B"; do out=$($P -f "$f" 2>&1) || bad "re-apply $(basename "$f"): $(echo "$out" | grep -m1 ERROR)"; done
[ "$(fp)" = "$applied" ] && ok "applied again after the rollbacks: the same result as the first apply" || bad "the re-apply differs from the first apply"

# drift: a function changed after the apply; a function still using the definition; production code changed before
$P -c "create function public.zz_uses_answered() returns boolean language sql as \$\$ select public.zella_call_answered('inbound','completed',now(),30,null,true,null,true,6) \$\$" > /dev/null
rb "$RB" > /dev/null; out=$(rb "$RA"); state=$(fp)
$P -c "drop function public.zz_uses_answered()" > /dev/null
grep -q ROLLBACK_DRIFT <<< "$out" && ok "part 1's rollback refuses while another function calls the definition (ROLLBACK_DRIFT)" || bad "dependent function: $(echo "$out" | grep -m1 ERROR)"
$P -f "$B" > /dev/null || bad "re-apply part 2"
$P -c "create or replace function public.zella_check_milestones() returns integer language sql as \$\$ select 0 \$\$" > /dev/null
out=$(rb "$RB"); grep -q ROLLBACK_DRIFT <<< "$out" && [ "$($P -c "select count(*) from public.zella_call_answered_readers_record")" -gt 0 ] && ok "part 2's rollback refuses a function changed after the apply (ROLLBACK_DRIFT), nothing changed" || bad "changed function on rollback: $(echo "$out" | grep -m1 ERROR)"
out=$($P -f "$B" 2>&1); grep -q VERSION_MISMATCH <<< "$out" && ok "part 2 refuses a function changed after it was applied (VERSION_MISMATCH)" || bad "re-apply over a changed function: $(echo "$out" | grep -m1 ERROR)"
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_call_answered > /dev/null || { echo "FAIL rebuild"; exit 1; }
$P -c "create or replace function public.zella_admin_industry_summary() returns jsonb language sql security definer set search_path = public as \$\$ select '{}'::jsonb \$\$" > /dev/null
out=$($P -f "$A" 2>&1); grep -q VERSION_MISMATCH <<< "$out" && [ -z "$($P -c "select to_regclass('public.zella_call_answered_record')")" ] && ok "part 1 refuses a changed summary (VERSION_MISMATCH), nothing applied" || bad "changed summary: $(echo "$out" | grep -m1 ERROR)"
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_call_answered > /dev/null || { echo "FAIL rebuild"; exit 1; }
$P -c "create function public.zella_call_answered(p_status text) returns boolean language sql as \$\$ select true \$\$" > /dev/null
out=$($P -f "$A" 2>&1); grep -q VERSION_MISMATCH <<< "$out" && ok "another overload of zella_call_answered is refused (VERSION_MISMATCH)" || bad "an overload: $(echo "$out" | grep -m1 ERROR)"
# sql/zella_business_clock.sql's zella_check_kpis (pending, earlier in the order) is accepted, and edited the same way
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_call_answered > /dev/null || { echo "FAIL rebuild"; exit 1; }
awk '/^-- ---- replaced: public.zella_check_kpis\(\)$/ {on = 1; next} on {print} on && /^end \$function\$/ {exit}' "$REPO/sql/zella_business_clock.sql" > "/tmp/zella_bc_kpis_$$.sql"
for f in zella_business_local_now zella_business_moment; do grep -q 1 <<< "$($P -c "select 1 from pg_proc where proname = '$f'")" || \
  $P -c "create function public.$f(uuid$( [ $f = zella_business_moment ] && echo ', timestamp' )) returns $( [ $f = zella_business_moment ] && echo timestamptz || echo timestamp ) language sql as \$\$ select $( [ $f = zella_business_moment ] && echo 'now()' || echo 'now()::timestamp' ) \$\$" > /dev/null; done
$P -f "/tmp/zella_bc_kpis_$$.sql" > /dev/null 2>&1
if [ "$(md 'public.zella_check_kpis()')" = e200a6de93df1d1eed532d63a10c49f8 ]; then
  $P -f "$A" > /dev/null && out=$($P -f "$B" 2>&1) && grep -q "direction = 'inbound' and status = 'missed'" <<< "$($P -c "select pg_get_functiondef('public.zella_check_kpis()'::regprocedure)")" \
    && ok "zella_business_clock.sql's zella_check_kpis (e200a6de...) is accepted and edited" || bad "business clock's check_kpis: $(echo "$out" | grep -m1 ERROR)"
else echo "NOTE zella_business_clock.sql's zella_check_kpis could not be rebuilt here as its md5 e200a6de... (got $(md 'public.zella_check_kpis()')); that case is not tested"; fi
fi
rm -f "/tmp/zella_bc_kpis_$$.sql"
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
