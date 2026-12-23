#!/usr/bin/env bash
# The stuck-send check of zella_dispatch_platform_emails() gets its index, sql/zella_platform_emails_sending_index.sql.
# Checks: before, the stuck-send count can't use an index on claimed_at (RED); refuses repeatable read, changing nothing;
# applies: exactly staff_notifications_sending_idx (claimed_at) where delivery_status = 'sending', its "created" record,
# the planner uses it, zella_dispatch_platform_emails unchanged; twice, unchanged; an index under that name with another
# definition is refused (VERSION_MISMATCH), changing nothing; with an insert into staff_notifications held open it gives
# up within seconds (lock_timeout), changing nothing; the rollback is exact (index and record gone, the catalog as before),
# twice, and refuses a changed index (ROLLBACK_DRIFT); an index the owner prebuilt CONCURRENTLY is taken over as it is
# and kept by the rollback; applies again.
# Isolated server only; never production (QA-1). No rows of any business are needed or made.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique names, claimed for the whole run; only what this run made is dropped, by its OID (tests/lib/name_claim.sh)
ZSFX="$$_$RANDOM"; DB=${DB:-zpesi_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpesi_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
ZCLAIM_REPO=$REPO
HOLD_PID=""
zclaim_on_exit() { [ -z "$HOLD_PID" ] || kill "$HOLD_PID" 2> /dev/null; }
# applied since (batch 4, 16 Dec 2026): production as it was just before it
zclaim_build --until zella_platform_emails_sending_index > /dev/null || { zclaim_fail "build_live.sh $DB"; ZCLAIM_STATUS=1; exit 1; }
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; ZCLAIM_STATUS=1; exit 1; }
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
F="$REPO/sql/zella_platform_emails_sending_index.sql"; RB="$REPO/sql/rollback/zella_platform_emails_sending_index_rollback.sql"
WANT="CREATE INDEX staff_notifications_sending_idx ON public.staff_notifications USING btree (claimed_at) WHERE (delivery_status = 'sending'::text)"
idx() { q "select coalesce(pg_get_indexdef(to_regclass('public.staff_notifications_sending_idx')), '-')"; }
rec() { q "select count(*) from public.zella_function_archive where migration = 'zella_platform_emails_sending_index'"; }
cat_() { q "select md5(string_agg(indexdef, ',' order by indexname)) from pg_indexes where tablename = 'staff_notifications'"; }
dmd5() { q "select md5(pg_get_functiondef('public.zella_dispatch_platform_emails()'::regprocedure))"; }
# the dispatcher's stuck-send half, with sequential scans off, so the plan shows whether an index can serve it
plan() { q "set enable_seqscan = off; explain (costs off) select count(*) from public.staff_notifications s
            where s.delivery_status = 'sending' and s.claimed_at < now() - interval '30 minutes'" | tr '\n' ' '; }
uses() { [[ "$(plan)" == *staff_notifications_sending_idx* ]]; }

BEFORE=$(cat_); D0=$(dmd5)
[ "$(idx)" = - ] && ! uses && ok "RED: before the file, no index serves the stuck-send count" || bad "RED: an index already serves it: $(plan)"

out=$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(idx)" = - ] && [ "$(rec)" = 0 ] && ok "refuses repeatable read, changing nothing" || bad "isolation: $out"

"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(idx)" = "$WANT" ] && [ "$(rec)" = 1 ] \
  && ok "applies: exactly the partial index on claimed_at where sending, and its created record" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR) idx $(idx) rec $(rec)"
uses && ok "the stuck-send count now uses staff_notifications_sending_idx" || bad "plan: $(plan)"
[ "$(dmd5)" = "$D0" ] && ok "zella_dispatch_platform_emails is unchanged (${D0:0:8})" || bad "dispatcher changed: $(dmd5)"
AFTER=$(cat_)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(cat_)" = "$AFTER" ] && [ "$(rec)" = 1 ] && ok "applies twice, nothing more changes" || bad "second apply"

# the rollback: exact, twice
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(idx)" = - ] && [ "$(rec)" = 0 ] && [ "$(cat_)" = "$BEFORE" ] \
  && ok "rolls back exactly: the index and its record gone, the table's indexes as before" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(cat_)" = "$BEFORE" ] && ok "the rollback runs twice" || bad "second rollback"

# an index under the name that isn't this one: refused, nothing changed
q "create index staff_notifications_sending_idx on public.staff_notifications (created_at) where delivery_status = 'sending'" > /dev/null
OTHER=$(idx); out=$("${P[@]}" -f "$F" 2>&1)
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(idx)" = "$OTHER" ] && [ "$(rec)" = 0 ] && ok "refuses another index under its name, changing nothing" || bad "other index: $out"
q "drop index public.staff_notifications_sending_idx" > /dev/null

# a write in flight on staff_notifications: the build gives up after its 2 second lock wait, nothing changed (AI-12)
"${P[@]}" -c "begin; update public.staff_notifications set claimed_at = claimed_at where false; select pg_sleep(30); commit" > /dev/null 2>&1 &
HOLD_PID=$!
for _ in $(seq 1 100); do
  [ "$(q "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid where l.relation = 'public.staff_notifications'::regclass and l.mode = 'RowExclusiveLock' and l.granted and a.query like '%pg_sleep(30)%'")" = 1 ] && break
  sleep 0.1
done
t0=$(date +%s%N); out=$("${P[@]}" -f "$F" 2>&1); t=$(( ($(date +%s%N) - t0) / 1000000 ))
kill "$HOLD_PID" 2> /dev/null; wait "$HOLD_PID" 2> /dev/null; HOLD_PID=""
q "select pg_terminate_backend(pid) from pg_stat_activity where datname = current_database() and query like '%pg_sleep(30)%' and pid <> pg_backend_pid()" > /dev/null
[[ "$out" == *"lock timeout"* ]] && [ "$t" -lt 10000 ] && [ "$(idx)" = - ] && [ "$(rec)" = 0 ] \
  && ok "with a write held open it stops after its lock wait (${t} ms), nothing changed" || bad "held write: ${t} ms, $out"

# the rollback refuses a changed index (its record there, the index not the file's)
"${P[@]}" -f "$F" > /dev/null 2>&1
q "drop index public.staff_notifications_sending_idx; create index staff_notifications_sending_idx on public.staff_notifications (claimed_at, id) where delivery_status = 'sending'" > /dev/null
CHANGED=$(idx); out=$("${P[@]}" -f "$RB" 2>&1)
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(idx)" = "$CHANGED" ] && [ "$(rec)" = 1 ] && ok "the rollback refuses a changed index, changing nothing" || bad "rollback drift: $out"
q "drop index public.staff_notifications_sending_idx" > /dev/null
q "delete from public.zella_function_archive where migration = 'zella_platform_emails_sending_index'" > /dev/null
[ "$(cat_)" = "$BEFORE" ] && [ "$(rec)" = 0 ] || bad "cleanup after the drift check"

# the owner's CONCURRENTLY prebuild: taken over as it is (no record), kept by the rollback
q "create index concurrently staff_notifications_sending_idx on public.staff_notifications (claimed_at) where delivery_status = 'sending'" > /dev/null
OID0=$(q "select to_regclass('public.staff_notifications_sending_idx')::oid")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(idx)" = "$WANT" ] && [ "$(rec)" = 0 ] && [ "$(q "select to_regclass('public.staff_notifications_sending_idx')::oid")" = "$OID0" ] \
  && ok "takes over the owner's concurrent prebuild as it is (no second build, no created record)" || bad "prebuild take over"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(idx)" = "$WANT" ] && ok "the rollback keeps an index the file did not build" || bad "rollback dropped the prebuilt index"
q "drop index public.staff_notifications_sending_idx" > /dev/null

# the file's own index dropped by hand and prebuilt CONCURRENTLY: its record is stale (CodeAnt on #770). A re-run drops
# the stale record, and the rollback keeps the prebuilt index; a rollback straight after does the same
"${P[@]}" -f "$F" > /dev/null 2>&1; q "drop index public.staff_notifications_sending_idx" > /dev/null
q "create index concurrently staff_notifications_sending_idx on public.staff_notifications (claimed_at) where delivery_status = 'sending'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(rec)" = 0 ] && "${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(idx)" = "$WANT" ] \
  && ok "a re-run after a hand drop and prebuild drops the stale record; the rollback keeps the prebuilt index" || bad "stale record on re-run: rec $(rec) idx $(idx)"
q "drop index public.staff_notifications_sending_idx" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1; q "drop index public.staff_notifications_sending_idx" > /dev/null
q "create index concurrently staff_notifications_sending_idx on public.staff_notifications (claimed_at) where delivery_status = 'sending'" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(idx)" = "$WANT" ] && [ "$(rec)" = 0 ] \
  && ok "the rollback keeps an index prebuilt after the file's own was dropped, and removes the stale record" || bad "stale record on rollback: rec $(rec) idx $(idx)"
q "drop index public.staff_notifications_sending_idx" > /dev/null

"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(idx)" = "$WANT" ] && [ "$(rec)" = 1 ] && [ "$(cat_)" = "$AFTER" ] && ok "applies again after the rollback, as the first time" || bad "re-apply"

echo "$passes passed, $fails failed"
ZCLAIM_STATUS=$([ "$fails" = 0 ] && echo 0 || echo 1)
exit "$ZCLAIM_STATUS"
