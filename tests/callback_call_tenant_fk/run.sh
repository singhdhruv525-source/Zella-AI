#!/usr/bin/env bash
# sql/zella_callback_call_tenant_fk.sql (tenant isolation finding F-01; TEN-5) on an isolated copy of production's
# schema (never production, QA-1; fake data only, SEC-4): the cross-business test fails without the file and passes with
# it (applied twice); the pre-apply check stops on a callback linked to another business's call and on one linked to a
# call that does not exist, changes nothing and agrees with the read only query in docs/admin/DEPLOY_ORDER.md; the
# rollback (twice) restores production's structure exactly; drift is refused (VERSION_MISMATCH, ROLLBACK_DRIFT); both
# files need read committed and take the schema change lock; and the file applies on top of the pending files that
# change zella_create_callback (sql/zella_contact_window.sql, then sql/zella_tool_policy_shared.sql).
#   [ZTEST_DB=<name>] tests/callback_call_tenant_fk/run.sh   (a name that already exists is refused, never dropped)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZPG_TEMPLATE=${ZPG_TEMPLATE:-zcb_live_tpl}
DB=${ZTEST_DB:-zcb_fk_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
PD=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qtAX -v ON_ERROR_STOP=1)
# the database this run makes (ZTEST_DB, default zcb_fk_<pid>) is recorded by its OID each time it is built, and only
# that very database is dropped (the MADE/dropmade pattern of tests/security/run.sh): a name that already exists is
# refused, never dropped or rebuilt (build_live.sh drops its target first). Each build takes the name with create
# database, which fails when it exists
dboid() { "${PD[@]}" -c "select oid from pg_database where datname = '$1'"; }
MADE=""
dropmade() { local o rec=$MADE; MADE=""; [[ "$rec" =~ ^[0-9]+$ ]] || return 0
  o=$(dboid "$DB") || { echo "FAIL cleanup: $DB could not be checked; drop it by this exact name if it is this run's"; return 1; }
  [ "$o" = "$rec" ] || return 0   # gone, or another database of that name since: never dropped
  "${PD[@]}" -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1 && [ -z "$(dboid "$DB")" ] \
    || { echo "FAIL cleanup: $DB could not be dropped; drop it by this exact name"; return 1; }; }
trap 'rc=$?; dropmade || rc=1; exit $rc' EXIT
[ -z "$(dboid "$DB")" ] || { echo "REFUSED: $DB already exists; this suite uses only a database it creates: set ZTEST_DB to a new name" >&2; exit 1; }
F="$REPO/sql/zella_callback_call_tenant_fk.sql"; RB="$REPO/sql/rollback/zella_callback_call_tenant_fk_rollback.sql"
T="$REPO/tests/security/callback_call_link_test.sql"
passes=0; fails=0
ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
err() { sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1; }
# production just before #678: before zella_message_caller_match once sql/MANIFEST lists it (#729); main's manifest has
# no 7 Dec file yet, so there it is the state before the 8 Dec 2026 deploy (its first file, zella_rollback_approvals)
BEFORE678=$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -x zella_message_caller_match > /dev/null && echo zella_message_caller_match || echo zella_rollback_approvals)
# production's state before #678: the same with main's sql/MANIFEST and with #729's (which lists #678, #725 and #727),
# so main's earlier files apply in their own order below; after_callback_customer.sh covers #725's versions
build() { dropmade || exit 1
  [ -z "$(dboid "$DB")" ] && "${PD[@]}" -c "create database \"$DB\"" > /dev/null 2>&1 \
    || { echo "REFUSED: $DB already exists (or could not be made); this suite uses only a database it creates" >&2; exit 1; }
  MADE=$(dboid "$DB"); "$REPO/tests/lib/build_live.sh" "$DB" --until "$BEFORE678" > /dev/null; local rc=$?
  MADE=$(dboid "$DB") || { echo "FAIL $DB: its OID could not be read; drop it by this exact name"; exit 1; }
  [ $rc = 0 ] || { echo "FAIL build"; exit 1; }; }
cbmd5() { "${P[@]}" -c "select md5(pg_get_functiondef($CB))"; }
CB="'public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'::regprocedure"
# the read only pre-apply check of docs/admin/DEPLOY_ORDER.md, "Callback call links", taken from the doc itself
CHECK=$(awk '/^ *<!-- callback-call-links-check -->$/ {f = 1; next} f && /^ *```sql$/ {g = 1; next} g && /^ *```$/ {exit} g' <(cat "$REPO/docs/admin/DEPLOY_ORDER.md" "$REPO"/docs/admin/deploy-steps/*.md))
[ -n "$CHECK" ] || { echo "FAIL the pre-apply check is missing from docs/admin/DEPLOY_ORDER.md"; exit 1; }
counts() { "${P[@]}" -F' ' -c "$CHECK"; }

build
out=$("${P[@]}" -f "$T" 2>&1)
[ $? -ne 0 ] && [[ "$out" == *"Expected TENANT_MISMATCH: create_callback for B with A's call"* ]] \
  && ok "the cross-business test fails without the migration, at its first case (B's callback takes A's call)" || bad "without the migration: $(echo "$out" | grep -m1 ERROR)"
before=$(fp)

# ---- the pre-apply check: stops on mismatched rows, changes nothing, never rewrites them (DB-5)
"${P[@]}" -c "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('cf100000-0000-0000-0000-00000000000a', 'Pre A', 'UTC', true, 'active'), ('cf100000-0000-0000-0000-00000000000b', 'Pre B', 'UTC', true, 'active');
  insert into public.calls (id, business_id, direction, status) values ('cf100000-0000-0000-0000-0000000000a1', 'cf100000-0000-0000-0000-00000000000a', 'inbound', 'completed');
  insert into public.callbacks (id, business_id, call_id, reason, priority, status, contact_number) values
  ('cf100000-0000-0000-0000-0000000000c1', 'cf100000-0000-0000-0000-00000000000b', 'cf100000-0000-0000-0000-0000000000a1', 'other', 'normal', 'scheduled', '+15555550141')" > /dev/null
[ "$(counts)" = "1 0" ] && ok "the read only check counts 1 callback linked to another business's call" || bad "check counts [$(counts)], want [1 0]"
fp_seeded=$(fp)
out=$("${P[@]}" -f "$F" 2>&1); code=$?
[ $code -ne 0 ] && [ "$(echo "$out" | err)" = REVIEW_NEEDED ] && [[ "$out" == *"1 callback(s) link a call of another business and 0 link a call that does not exist"* ]] \
  && [ "$(fp)" = "$fp_seeded" ] && [ "$("${P[@]}" -c "select call_id from public.callbacks where id = 'cf100000-0000-0000-0000-0000000000c1'")" = cf100000-0000-0000-0000-0000000000a1 ] \
  && ok "the migration stops on it (REVIEW_NEEDED), changes nothing and leaves the row as it was" || bad "cross-business row: code $code, $(echo "$out" | grep -m1 ERROR)"
"${P[@]}" -c "update public.callbacks set call_id = 'cf100000-0000-0000-0000-0000000000ff' where id = 'cf100000-0000-0000-0000-0000000000c1'" > /dev/null
[ "$(counts)" = "0 1" ] && ok "the read only check counts 1 callback linked to a call that does not exist" || bad "check counts [$(counts)], want [0 1]"
out=$("${P[@]}" -f "$F" 2>&1); code=$?
[ $code -ne 0 ] && [ "$(echo "$out" | err)" = REVIEW_NEEDED ] && [[ "$out" == *"0 callback(s) link a call of another business and 1 link a call that does not exist"* ]] && [ "$(fp)" = "$fp_seeded" ] \
  && ok "the migration stops on it too (REVIEW_NEEDED) and changes nothing" || bad "missing call row: code $code, $(echo "$out" | grep -m1 ERROR)"
"${P[@]}" -c "delete from public.callbacks where id = 'cf100000-0000-0000-0000-0000000000c1'; delete from public.calls where id = 'cf100000-0000-0000-0000-0000000000a1';
  delete from public.businesses where id in ('cf100000-0000-0000-0000-00000000000a', 'cf100000-0000-0000-0000-00000000000b')" > /dev/null
[ "$(counts)" = "0 0" ] && ok "the read only check counts 0 and 0 on clean data" || bad "clean counts [$(counts)]"

# ---- apply twice, the test passes; rollback twice restores production's structure; applies again
"${P[@]}" -f "$F" > /dev/null 2>&1 && after=$(fp) && "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && [ "$after" != "$before" ] \
  && ok "applies, and a second run changes nothing" || bad "apply twice"
"${P[@]}" -f "$T" 2>&1 | grep -o 'PASS .*' && passes=$((passes + 1)) || bad "the cross-business test with the migration: $("${P[@]}" -f "$T" 2>&1 | grep -m1 -E 'ERROR|Assert')"
rollback > /dev/null 2>&1 && rollback > /dev/null 2>&1 && [ "$(fp)" = "$before" ] \
  && ok "rollback twice restores production's structure exactly" || bad "rollback did not restore production's structure"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again after the rollback" || bad "reapply after rollback"

# ---- drift: the guard trigger switched off (disabled, or on for replica sessions only) is refused, not left as it is;
# a disabled trigger would turn the stable TENANT_MISMATCH (23514) into a raw foreign key error (CodeAnt on #710)
for mode in "disable trigger" "enable replica trigger"; do
  "${P[@]}" -c "alter table public.callbacks $mode zz_tenant_call_link" > /dev/null
  out=$("${P[@]}" -f "$F" 2>&1)
  [ $? -ne 0 ] && [ "$(echo "$out" | err)" = VERSION_MISMATCH ] && [ "$("${P[@]}" -c "select tgenabled from pg_trigger where tgname = 'zz_tenant_call_link'")" != O ] \
    && ok "the migration refuses a guard trigger set to '$mode' (VERSION_MISMATCH) and changes nothing" || bad "migration over '$mode': $out"
  "${P[@]}" -c "alter table public.callbacks enable trigger zz_tenant_call_link" > /dev/null
done

# ---- drift: the guard function changed since; zella_create_callback not a version this file knows
G="'public.zella_callback_call_guard()'::regprocedure"
"${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef($G), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
out=$("${P[@]}" -f "$F" 2>&1); [ $? -ne 0 ] && [ "$(echo "$out" | err)" = VERSION_MISMATCH ] && ok "the migration refuses a changed guard function (VERSION_MISMATCH)" || bad "migration over drifted guard: $out"
out=$(rollback 2>&1); [ $? -ne 0 ] && [ "$(echo "$out" | err)" = ROLLBACK_DRIFT ] && [ -n "$("${P[@]}" -c "select 1 from pg_constraint where conname = 'callbacks_business_call_fkey'")" ] \
  && ok "the rollback refuses a changed guard function (ROLLBACK_DRIFT) and keeps the key" || bad "rollback over drifted guard: $out"
rollback > /dev/null 2>&1   # refused again: the drifted guard is still there
build
"${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef($CB), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
d=$(fp); out=$("${P[@]}" -f "$F" 2>&1)
[ $? -ne 0 ] && [ "$(echo "$out" | err)" = VERSION_MISMATCH ] && [ "$(fp)" = "$d" ] && ok "the migration refuses a zella_create_callback it was not written for (VERSION_MISMATCH), changing nothing" || bad "create_callback drift: $out"

# ---- locks: taken without waiting while holding either table, so a call write in progress is never deadlocked
build
"${P[@]}" -c "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('cf200000-0000-0000-0000-00000000000a', 'Lock A', 'UTC', true, 'active');
  insert into public.calls (id, business_id, direction, status, from_number) values ('cf200000-0000-0000-0000-0000000000a1', 'cf200000-0000-0000-0000-00000000000a', 'inbound', 'completed', '+15555550151')" > /dev/null
# a call write in progress: it updates the call (holding calls), waits 2 s, then writes a callback (needing callbacks),
# the order the calls trigger uses; the migration starts in between and must neither deadlock it nor be refused
"${P[@]}" -c "begin; update public.calls set updated_at = now() where id = 'cf200000-0000-0000-0000-0000000000a1'; select pg_sleep(2);
  insert into public.callbacks (business_id, call_id, reason, priority, status, contact_number) values
  ('cf200000-0000-0000-0000-00000000000a', 'cf200000-0000-0000-0000-0000000000a1', 'other', 'normal', 'scheduled', '+15555550152'); commit;" > /dev/null 2>&1 & w=$!
sleep 0.5; "${P[@]}" -f "$F" > /dev/null 2>&1; mig=$?; wait $w; app=$?
[ $mig = 0 ] && [ $app = 0 ] && [ "$("${P[@]}" -c "select convalidated from pg_constraint where conname = 'callbacks_business_call_fkey'")" = t ] \
  && ok "a call write in progress (calls, then callbacks) is not deadlocked: it commits, then the migration applies" || bad "call write in progress: migration $mig, app $app"
rollback > /dev/null 2>&1
fp_l=$(fp)
"${P[@]}" -c "begin; lock table public.callbacks in row exclusive mode; select pg_sleep(13); commit;" > /dev/null 2>&1 & w=$!
sleep 0.5; out=$("${P[@]}" -f "$F" 2>&1); code=$?; wait $w
[ $code -ne 0 ] && [ "$(echo "$out" | err)" = LOCK_BUSY ] && [ "$(fp)" = "$fp_l" ] \
  && ok "callbacks busy for longer than 10 s: the migration stops (LOCK_BUSY) and changes nothing" || bad "busy callbacks: code $code, $(echo "$out" | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies once the tables are free" || bad "apply after busy"

# ---- read committed and the schema change lock
build
for f in "$F" "$RB"; do
  grep -qF "select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));" "$f" || bad "$(basename "$f") does not take the schema change lock"
  out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1)
  [ $? -ne 0 ] && [ "$(echo "$out" | err)" = ISOLATION_REQUIRED ] || bad "$(basename "$f") at repeatable read: $out"
done
[ "$(fp)" = "$before" ] && ok "both files take the schema change lock and refuse to run unless read committed (ISOLATION_REQUIRED), changing nothing" || bad "a refused run changed something"

# ---- on top of the pending files that change zella_create_callback (main's files, in their deploy order)
for f in zella_customer_timezone zella_reminder_times zella_usage_month zella_admin_access_safety zella_live_switches zella_contact_window; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { bad "apply sql/$f.sql"; break; }
done
[ "$(cbmd5)" = d64861c5e50e9318f02336baebd4c7e8 ] && "${P[@]}" -f "$F" > /dev/null 2>&1 && "${P[@]}" -f "$T" > /dev/null 2>&1 && rollback > /dev/null 2>&1 \
  && ok "applies, passes and rolls back on sql/zella_contact_window.sql's zella_create_callback (d64861c5)" || bad "on contact window ($(cbmd5))"
"${P[@]}" -f "$REPO/sql/zella_tool_policy_shared.sql" > /dev/null 2>&1 || bad "apply sql/zella_tool_policy_shared.sql"
[ "$(cbmd5)" = dc595ffe39f620c988125a160e835403 ] && "${P[@]}" -f "$F" > /dev/null 2>&1 && "${P[@]}" -f "$T" > /dev/null 2>&1 \
  && ok "applies and passes on sql/zella_tool_policy_shared.sql's zella_create_callback over contact window's (dc595ffe)" || bad "on tool policy shared ($(cbmd5))"
build
"${P[@]}" -f "$REPO/sql/zella_tool_policy_shared.sql" > /dev/null 2>&1 || bad "apply sql/zella_tool_policy_shared.sql on production"
[ "$(cbmd5)" = 0e45263acc10c0b8fbbee012f15d9f5f ] && "${P[@]}" -f "$F" > /dev/null 2>&1 && "${P[@]}" -f "$T" > /dev/null 2>&1 \
  && ok "applies and passes on sql/zella_tool_policy_shared.sql over production's (0e45263a)" || bad "on tool policy shared over production ($(cbmd5))"
build
"${P[@]}" -f "$F" > /dev/null 2>&1 && "${P[@]}" -f "$REPO/sql/zella_tool_policy_shared.sql" > /dev/null 2>&1 && [ "$(cbmd5)" = 0e45263acc10c0b8fbbee012f15d9f5f ] && "${P[@]}" -f "$T" > /dev/null 2>&1 \
  && ok "sql/zella_tool_policy_shared.sql still applies after this file (0e45263a), and the test passes" || bad "tool policy shared after this file"

echo; echo "$passes passed, $fails failed"; [ $fails = 0 ]
