#!/usr/bin/env bash
# sql/zella_private_record_access.sql on an isolated copy of production's schema (never production): the behavior
# test (tests/security/private_record_access_test.sql) fails without the file and passes with it (applied twice); the
# rollback (twice) restores production's structure exactly; both files refuse a changed function or read rule
# (VERSION_MISMATCH) and change nothing; the file applies again after the rollback; both take the schema change lock
# and run only at read committed; with crm_records busy in another session (the voice path reads it) the file stops at
# its 2 second lock timeout and changes nothing (AI-12).
# Two parts (tests/lib/own_state.sh): production just before the file, then production now, where the behavior test, the grants
# and the two races run with nothing applied.
# Test databases: run-unique names (the database and build_live.sh's template), claimed for the whole run through
# tests/lib/name_claim.sh (#740): a name another run holds or that already exists is refused, only what this run made is
# dropped (by OID), and a failed drop or a lost claim session fails the run.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/own_state.sh" zella_private_record_access
ZSFX="$$_$RANDOM"; DB=${ZTEST_DB:-zpra_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpra_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
zclaim_build ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded"; exit 1; }
T="$REPO/tests/security/private_record_access_test.sql"
F="$REPO/sql/zella_private_record_access.sql"; RB="$REPO/sql/rollback/zella_private_record_access_rollback.sql"
N=0; pass() { N=$((N + 1)); echo "PASS $*"; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
# this file's objects and the read rule it was written for: definitions, grants and the trigger
objs() {
  "${P[@]}" -c "select coalesce(string_agg(md5(pg_get_functiondef(oid)) || ':' || coalesce(proacl::text, ''), ',' order by proname), 'none')
    from pg_proc where pronamespace = 'public'::regnamespace
      and proname in ('zella_record_private_grants', 'zella_private_record_access_trg', 'zella_record_type_link_check', 'zella_can_read_record_secrets', 'zella_can_see_record_file')"
  "${P[@]}" -c "select coalesce(string_agg(pg_get_triggerdef(oid), ','), 'none') from pg_trigger where tgname in ('zella_private_record_access', 'zella_record_type_link_check')"
}
TRG="'public.zella_private_record_access_trg()'::regprocedure"; READ="'public.zella_can_read_record_secrets(uuid)'::regprocedure"
drift() { "${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef($1), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; }
saved() { "${P[@]}" -c "select pg_get_functiondef($1)"; }

if ! zown_now; then
# docs/admin/deploy-steps/202612230100-private-record-access.md (Private record access, step 1), run exactly as written before the file: it counts every
# staff assignment that reaches private details today, the record itself and an open job that links to one, and not a
# closed job (the read rule ignores its links). A fixture made for the check, rolled back.
CQ=$(awk '/^## /{s = ($0 ~ /^## Private record access/)} s' "$REPO/docs/admin/deploy-steps/202612230100-private-record-access.md" | tr '\n' ' ' \
  | grep -o '`select count(\*) from public.crm_records r [^`]*`' | sed -e 's/^`//' -e 's/`$//' -e 's/  */ /g')
[ -n "$CQ" ] || { echo "FAIL no review count query in the deploy steps"; exit 1; }
c=$("${P[@]}" -c "begin" -f - -c "$CQ" -c "rollback" 2>&1 <<'SQL'
insert into public.industries (id, name, slug, launch_state) values ('c7b00000-0000-0000-0000-000000000001', 'Count PA', 'count-pa', 'launched');
insert into auth.users (id, email, email_confirmed_at) values ('c7b00000-0000-0000-0000-00000000000c', 'tech@count.test', now());
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id)
  values ('c7b00000-0000-0000-0000-0000000000a1', 'Count Co', 'UTC', true, 'active', 'c7b00000-0000-0000-0000-000000000001');
insert into public.business_members (business_id, user_id, role, status)
  values ('c7b00000-0000-0000-0000-0000000000a1', 'c7b00000-0000-0000-0000-00000000000c', 'staff', 'active');
insert into public.crm_record_types (business_id, key, singular, plural, statuses, closed_statuses, fields, enabled) values
 ('c7b00000-0000-0000-0000-0000000000a1', 'units', 'unit', 'units', '[{"key":"open","label":"Open"}]', '{}', '[]', true),
 ('c7b00000-0000-0000-0000-0000000000a1', 'jobs', 'job', 'jobs', '[{"key":"new","label":"New"},{"key":"done","label":"Done"}]', '{done}',
  '[{"key":"unit","label":"Unit","type":"record","target":"units"}]', true);
insert into public.crm_records (id, business_id, type_key, title, status) values
 ('c7b00000-0000-0000-0000-0000000000e1', 'c7b00000-0000-0000-0000-0000000000a1', 'units', 'Boiler', 'open');
insert into public.crm_record_files (business_id, record_id, path, file_name, mime_type, size_bytes, kind, private, status) values
 ('c7b00000-0000-0000-0000-0000000000a1', 'c7b00000-0000-0000-0000-0000000000e1',
  'c7b00000-0000-0000-0000-0000000000a1/c7b00000-0000-0000-0000-0000000000e1/x.jpg', 'code.jpg', 'image/jpeg', 100, 'photo', true, 'ready');
-- an open job assigned to staff that links to the unit (counted), and a closed one (not counted)
insert into public.crm_records (business_id, type_key, title, status, assigned_to, data, closed_at) values
 ('c7b00000-0000-0000-0000-0000000000a1', 'jobs', 'Service', 'new', 'c7b00000-0000-0000-0000-00000000000c',
  '{"unit":"c7b00000-0000-0000-0000-0000000000e1"}', null),
 ('c7b00000-0000-0000-0000-0000000000a1', 'jobs', 'Old service', 'done', 'c7b00000-0000-0000-0000-00000000000c',
  '{"unit":"c7b00000-0000-0000-0000-0000000000e1"}', now());
-- not counted, as the read rules give no access today (CodeAnt, PR #255): an open job linked to an archived unit with a
-- private file, a unit with a private file assigned to a staff member whose membership isn't active, and an open job
-- linked to a unit whose only private file is still being checked and was uploaded by someone else
insert into auth.users (id, email, email_confirmed_at) values ('c7b00000-0000-0000-0000-00000000000d', 'gone@count.test', now());
insert into public.business_members (business_id, user_id, role, status)
  values ('c7b00000-0000-0000-0000-0000000000a1', 'c7b00000-0000-0000-0000-00000000000d', 'staff', 'suspended');
insert into public.crm_records (id, business_id, type_key, title, status, archived_at, assigned_to) values
 ('c7b00000-0000-0000-0000-0000000000e2', 'c7b00000-0000-0000-0000-0000000000a1', 'units', 'Old boiler', 'open', now(), null),
 ('c7b00000-0000-0000-0000-0000000000e3', 'c7b00000-0000-0000-0000-0000000000a1', 'units', 'Gate', 'open', null, 'c7b00000-0000-0000-0000-00000000000d'),
 ('c7b00000-0000-0000-0000-0000000000e4', 'c7b00000-0000-0000-0000-0000000000a1', 'units', 'Shed', 'open', null, null);
insert into public.crm_record_files (business_id, record_id, path, file_name, mime_type, size_bytes, kind, private, status) values
 ('c7b00000-0000-0000-0000-0000000000a1', 'c7b00000-0000-0000-0000-0000000000e2', 'c7b00000-0000-0000-0000-0000000000a1/e2/x.jpg', 'old.jpg', 'image/jpeg', 100, 'photo', true, 'ready'),
 ('c7b00000-0000-0000-0000-0000000000a1', 'c7b00000-0000-0000-0000-0000000000e3', 'c7b00000-0000-0000-0000-0000000000a1/e3/x.jpg', 'gate.jpg', 'image/jpeg', 100, 'photo', true, 'ready'),
 ('c7b00000-0000-0000-0000-0000000000a1', 'c7b00000-0000-0000-0000-0000000000e4', 'c7b00000-0000-0000-0000-0000000000a1/e4/x.jpg', 'shed.jpg', 'image/jpeg', 100, 'photo', true, 'pending');
insert into public.crm_records (business_id, type_key, title, status, assigned_to, data) values
 ('c7b00000-0000-0000-0000-0000000000a1', 'jobs', 'Old boiler check', 'new', 'c7b00000-0000-0000-0000-00000000000c', '{"unit":"c7b00000-0000-0000-0000-0000000000e2"}'),
 ('c7b00000-0000-0000-0000-0000000000a1', 'jobs', 'Shed check', 'new', 'c7b00000-0000-0000-0000-00000000000c', '{"unit":"c7b00000-0000-0000-0000-0000000000e4"}');
SQL
) || { echo "FAIL the deploy order's review count query fails: $CQ: $c"; exit 1; }
[ "$(tail -n1 <<< "$c")" = "1" ] || { echo "FAIL the deploy order's review count missed an open staff job linked to private details, or counted one the read rules give no access to (a closed job, an archived target, an inactive member, a file still being checked): $c"; exit 1; }
pass "the deploy order's review count runs as written and counts open staff jobs linked to private details"

if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
pass "the test fails without the migration (staff assign records and reach a gate code)"
before=$(fp); before_objs=$(objs)
"${P[@]}" -f "$F" > /dev/null; after_objs=$(objs); "${P[@]}" -f "$F" > /dev/null
[ "$(objs)" = "$after_objs" ] && [ "$after_objs" != "$before_objs" ] || { echo "FAIL the first apply changed nothing or a second apply changed something"; exit 1; }
pass "applies twice; the second run changes nothing"
fi
out=$("${P[@]}" -f "$T"); echo "$out" | grep -o 'PASS .*'; N=$((N + 1))
[ "$("${P[@]}" -c "select string_agg(r, ',') from (select has_function_privilege(r, 'public.zella_record_private_grants(public.crm_records)', 'execute')::text
     || has_function_privilege(r, 'public.zella_private_record_access_trg()', 'execute')::text r from unnest(array['anon', 'authenticated']) r) x")" = "falsefalse,falsefalse" ] \
  || { echo "FAIL a signed-in user or visitor can call the new functions"; exit 1; }
pass "the new functions are server only (anon and authenticated can't call them)"
if ! zown_now; then
rollback > /dev/null; rollback > /dev/null
[ "$(objs)" = "$before_objs" ] && [ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
pass "rollback twice restores production's structure exactly"

# a changed read rule stops the file; a changed trigger function stops the file and the rollback; nothing changes
def=$(saved "$READ"); drift "$READ"
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration applied over a changed read rule"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null; [ "$(objs)" = "$before_objs" ] || { echo "FAIL the refused file changed something"; exit 1; }
"${P[@]}" -f "$F" > /dev/null; def=$(saved "$TRG"); drift "$TRG"
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration ran over its own changed function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
if out=$(rollback 2>&1); then echo "FAIL the rollback ran over a changed function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
[ "$(objs)" = "$after_objs" ] || { echo "FAIL a refused run changed something"; exit 1; }
pass "the migration and the rollback both refuse a changed function (VERSION_MISMATCH) and change nothing"
rollback > /dev/null; "${P[@]}" -f "$F" > /dev/null
[ "$(objs)" = "$after_objs" ] || { echo "FAIL the file did not apply again after the rollback"; exit 1; }
pass "applies again after the rollback"

LOCK="select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));"
for f in "$F" "$RB"; do grep -qF "$LOCK" "$f" || { echo "FAIL $(basename "$f") does not take the schema change lock"; exit 1; }; done
pass "the migration and the rollback take the schema change lock before their version check"
fi
# Lock-synchronized, never by sleeps: a second session (run-unique application_name) holds a lock in an open
# transaction until it is told to end; the apply runs under its own run-unique name, and pg_locks (read after
# pg_stat_clear_snapshot()) shows when that session holds its lock and when the apply waits for one.
q() { "${P[@]}" -c "$1"; }
hold() {   # $1 the statement taking the lock; the transaction stays open until unhold. A psql session fed through
  # fifos, not a coproc: the claim library keeps the run's one coproc (ZCLAIM_LK), and a second one while it lives makes
  # bash warn on every run (reviewer P3 on #255, as #288 and #607). Writes go from a subshell, so a session that ended
  # can't SIGPIPE the run
  HAPP="zpra_hold_${ZSFX}_$RANDOM"
  HDIR=$(mktemp -d) && mkfifo "$HDIR/in" "$HDIR/out" || { echo "FAIL no fifo for the holding session"; exit 1; }
  PGAPPNAME="$HAPP" "${P[@]}" < "$HDIR/in" > "$HDIR/out" 2>&1 & HOLD_PID=$!
  exec {HOLD_IN}> "$HDIR/in"; exec {HOLD_OUT}< "$HDIR/out"
  ( printf 'begin; %s select %s;\n' "$1" "'held'" >&"$HOLD_IN" ) 2> /dev/null
  local x="" got=""   # the lock statement may print a line of its own (a void result); the session answers "held" once it holds it
  while read -r -t 30 x <&"$HOLD_OUT"; do got+="$x "; [ "$x" = held ] && return 0; done
  echo "FAIL the holding session did not take its lock: $got"; exit 1
}
unhold() {   # $1 how the holding transaction ends: rollback (default) or commit
  ( printf '%s;\n\\q\n' "${1:-rollback}" >&"$HOLD_IN" ) 2> /dev/null; exec {HOLD_IN}>&-; wait "$HOLD_PID" 2> /dev/null || true
  exec {HOLD_OUT}<&-; rm -rf "$HDIR"; }
waits() {   # $1 application_name: that session is waiting for a lock now (1) or not (0)
  q "select pg_stat_clear_snapshot(); select count(*) from pg_locks l join pg_stat_activity a using (pid) where a.application_name = '$1' and not l.granted" | tail -1; }
until_waits() { local i; for i in $(seq 1 3000); do [ "$(waits "$1")" -ge 1 ] && return 0; kill -0 "$2" 2> /dev/null || return 1; done; return 1; }

if ! zown_now; then
# a session holding the schema change lock: the migration waits for it (pg_locks shows it waiting), then applies once
# the lock is released
rollback > /dev/null
hold "$LOCK"
MAPP="zpra_apply_${ZSFX}_$RANDOM"
PGAPPNAME=$MAPP "${P[@]}" -f "$F" > /dev/null & m=$!
until_waits "$MAPP" "$m" || { unhold; echo "FAIL the migration did not wait for the schema change lock"; exit 1; }
[ "$(objs)" = "$before_objs" ] || { unhold; echo "FAIL the migration changed something while it waited for the schema change lock"; exit 1; }
unhold; wait $m || { echo "FAIL the migration failed after the schema change lock was released"; exit 1; }
[ "$(objs)" = "$after_objs" ] || { echo "FAIL the migration did not finish after the lock was released"; exit 1; }
pass "the migration waits while another schema change holds the lock, then applies"

# crm_records busy in another session (a write in progress on it, as a record saved while a call books against it): the
# file's trigger needs a lock that waits for it, and the file waits at most its 2 second lock timeout, then stops and
# changes nothing (AI-12); it never queues the writes behind it. A file without its own timeout runs into the 60 s
# statement timeout given here instead and fails the check (never hangs)
rollback > /dev/null
hold "lock table public.crm_records in row exclusive mode;"
t0=$(date +%s)
if out=$(PGAPPNAME="zpra_busy_${ZSFX}_$RANDOM" PGOPTIONS="-c statement_timeout=60s" "${P[@]}" -f "$F" 2>&1); then unhold; echo "FAIL the migration applied while crm_records was locked"; exit 1; fi
t1=$(date +%s); unhold
[[ "$out" == *"lock timeout"* ]] && [ $((t1 - t0)) -lt 30 ] \
  || { echo "FAIL the migration did not stop at its own lock timeout on a busy crm_records ($((t1 - t0)) s): $out"; exit 1; }
[ "$(objs)" = "$before_objs" ] || { echo "FAIL the migration stopped by its lock timeout changed something"; exit 1; }
"${P[@]}" -f "$F" > /dev/null; [ "$(objs)" = "$after_objs" ] || { echo "FAIL the migration did not apply once crm_records was free"; exit 1; }
pass "with crm_records busy in another session the migration stops at its 2 second lock timeout, changing nothing (AI-12)"
# and the rollback the same: with crm_records busy it stops at its own 2 second lock timeout and changes nothing
hold "lock table public.crm_records in row exclusive mode;"
t0=$(date +%s)
if out=$(PGOPTIONS="-c statement_timeout=60s" "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1); then unhold; echo "FAIL the rollback ran while crm_records was locked"; exit 1; fi
t1=$(date +%s); unhold
[[ "$out" == *"lock timeout"* ]] && [ $((t1 - t0)) -lt 30 ] \
  || { echo "FAIL the rollback did not stop at its own lock timeout on a busy crm_records ($((t1 - t0)) s): $out"; exit 1; }
[ "$(objs)" = "$after_objs" ] || { echo "FAIL the rollback stopped by its lock timeout changed something"; exit 1; }
pass "with crm_records busy in another session the rollback stops at its 2 second lock timeout, changing nothing (AI-12)"
for f in "$F" "$RB"; do
  if out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1); then echo "FAIL $(basename "$f") ran at repeatable read"; exit 1; fi
  [[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL $(basename "$f") at repeatable read: $out"; exit 1; }
done
[ "$(objs)" = "$after_objs" ] || { echo "FAIL a refused run changed something"; exit 1; }
pass "the migration and the rollback refuse to run unless the transaction is read committed (ISOLATION_REQUIRED)"
fi
# A record type's field becoming a link races a staff member's write to their own assigned record (CodeAnt on #255,
# 9 Dec 2026): each side checks what the other has not committed yet, so without a lock both pass and the stored id
# becomes a link to a record with a private file. The record check takes its type's row FOR SHARE, which the type
# change's own row lock conflicts with, so whichever comes second waits and then checks what the first committed. Run
# both orders, lock-synchronized as above. A fixture of its own, committed (two sessions need to see it).
q "insert into public.industries (id, name, slug, launch_state) values ('c7c00000-0000-0000-0000-000000000001', 'Race PA', 'race-pa', 'launched');
insert into auth.users (id, email, email_confirmed_at) values ('c7c00000-0000-0000-0000-00000000000c', 'tech@race.test', now());
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id)
  values ('c7c00000-0000-0000-0000-0000000000a1', 'Race Co', 'UTC', true, 'active', 'c7c00000-0000-0000-0000-000000000001');
insert into public.business_members (business_id, user_id, role, status)
  values ('c7c00000-0000-0000-0000-0000000000a1', 'c7c00000-0000-0000-0000-00000000000c', 'staff', 'active');
insert into public.crm_record_types (business_id, key, singular, plural, statuses, closed_statuses, fields, enabled) values
 ('c7c00000-0000-0000-0000-0000000000a1', 'units', 'unit', 'units', '[{\"key\":\"open\",\"label\":\"Open\"}]', '{}', '[]', true),
 ('c7c00000-0000-0000-0000-0000000000a1', 'jobs', 'job', 'jobs', '[{\"key\":\"new\",\"label\":\"New\"}]', '{}', '[{\"key\":\"ref\",\"label\":\"Ref\",\"type\":\"text\"}]', true);
insert into public.crm_records (id, business_id, type_key, title, status) values
 ('c7c00000-0000-0000-0000-0000000000e1', 'c7c00000-0000-0000-0000-0000000000a1', 'units', 'Alarm', 'open');
insert into public.crm_record_files (business_id, record_id, path, file_name, mime_type, size_bytes, kind, private, status) values
 ('c7c00000-0000-0000-0000-0000000000a1', 'c7c00000-0000-0000-0000-0000000000e1',
  'c7c00000-0000-0000-0000-0000000000a1/c7c00000-0000-0000-0000-0000000000e1/x.jpg', 'code.jpg', 'image/jpeg', 100, 'photo', true, 'ready');
insert into public.crm_records (id, business_id, type_key, title, status, assigned_to) values
 ('c7c00000-0000-0000-0000-0000000000e2', 'c7c00000-0000-0000-0000-0000000000a1', 'jobs', 'Service', 'new', 'c7c00000-0000-0000-0000-00000000000c');" > /dev/null
RACE_LINK="update public.crm_record_types set fields = '[{\"key\":\"ref\",\"label\":\"Ref\",\"type\":\"record\",\"target\":\"units\"}]'
  where business_id = 'c7c00000-0000-0000-0000-0000000000a1' and key = 'jobs';"
RACE_UNLINK="update public.crm_record_types set fields = '[{\"key\":\"ref\",\"label\":\"Ref\",\"type\":\"text\"}]'
  where business_id = 'c7c00000-0000-0000-0000-0000000000a1' and key = 'jobs';"
RACE_STAFF="select set_config('request.jwt.claims', '{\"sub\":\"c7c00000-0000-0000-0000-00000000000c\",\"role\":\"authenticated\"}', true);
  update public.crm_records set data = '{\"ref\":\"c7c00000-0000-0000-0000-0000000000e1\"}' where id = 'c7c00000-0000-0000-0000-0000000000e2';"
RACE_RESET="update public.crm_records set data = '{}' where id = 'c7c00000-0000-0000-0000-0000000000e2'; $RACE_UNLINK"
# the stored id is a live link on the staff member's open job now (1) or not (0)
leaked() { q "select count(*) from public.crm_records r join public.crm_record_types t on t.business_id = r.business_id and t.key = r.type_key
  where r.id = 'c7c00000-0000-0000-0000-0000000000e2' and r.data ->> 'ref' = 'c7c00000-0000-0000-0000-0000000000e1'
    and t.fields @> '[{\"key\":\"ref\",\"type\":\"record\"}]'" | tail -1; }
SOUT=$(mktemp)
# 1. the type change first (open, not committed), then the staff write: the write waits, then is refused
hold "$RACE_LINK"
SAPP="zpra_staff_${ZSFX}_$RANDOM"
( PGAPPNAME=$SAPP "${P[@]}" -c "begin" -c "$RACE_STAFF" -c "commit" > "$SOUT" 2>&1 ) & s=$!
until_waits "$SAPP" "$s" || { unhold; wait $s || true; echo "FAIL a staff write did not wait for a record type's change to a link: $(cat "$SOUT")"; q "$RACE_RESET" > /dev/null; exit 1; }
unhold commit
if wait $s; then echo "FAIL a staff write stored a record id under a field that had just become a link"; exit 1; fi
grep -q PRIVATE_ACCESS_GRANT "$SOUT" || { echo "FAIL expected PRIVATE_ACCESS_GRANT, got: $(cat "$SOUT")"; exit 1; }
[ "$(leaked)" = 0 ] || { echo "FAIL the staff member's job links to a record with a private file"; exit 1; }
pass "a staff write racing a field's change to a link waits for it, then is refused (PRIVATE_ACCESS_GRANT)"
q "$RACE_RESET" > /dev/null
# 2. the staff write first (open, not committed), then the type change: the change waits, then is refused
hold "$RACE_STAFF"
TAPP="zpra_type_${ZSFX}_$RANDOM"
( PGAPPNAME=$TAPP "${P[@]}" -c "$RACE_LINK" > "$SOUT" 2>&1 ) & s=$!
until_waits "$TAPP" "$s" || { unhold; wait $s || true; echo "FAIL a field's change to a link did not wait for a staff write in progress: $(cat "$SOUT")"; exit 1; }
unhold commit
if wait $s; then echo "FAIL a field became a link over a record id a staff member had just stored"; exit 1; fi
grep -q PRIVATE_ACCESS_GRANT "$SOUT" || { echo "FAIL expected PRIVATE_ACCESS_GRANT, got: $(cat "$SOUT")"; exit 1; }
[ "$(leaked)" = 0 ] || { echo "FAIL the staff member's job links to a record with a private file"; exit 1; }
pass "a field's change to a link racing a staff write waits for it, then is refused (PRIVATE_ACCESS_GRANT)"
rm -f "$SOUT"
echo "ALL PASSED ($N checks)"
ZCLAIM_STATUS=0
