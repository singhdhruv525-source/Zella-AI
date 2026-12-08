#!/usr/bin/env bash
# sql/zella_released_number_moves.sql (owner decision D-89) on an ISOLATED copy of production's structure with the not
# yet applied number moves and routing identity files (tests/lib/aiphone_fixtures.sh), never production. Made up people,
# businesses and numbers only; nothing calls a provider. Checks:
#   - before the migration a number released from Maple (A) can be assigned straight to Birch (B) (the gap);
#   - the migration refuses any isolation level but read committed, applies, and applies again;
#   - a released number goes back to its own business as today; to another business it is refused
#     (NUMBER_RELEASED_ELSEWHERE) and nothing is written; through an approved move after the hold it arrives;
#   - nobody but the database owner sees or writes the released numbers, signed-in members of either business included;
#   - wrong roles are refused: members can't add numbers, a read only admin can't release, the preparer can't approve;
#   - a number removed with its whole business is not recorded, and a business's records go with it;
#   - the server key can't delete or TRUNCATE a number and insert it for another business; TRUNCATE ... CASCADE of
#     businesses still works;
#   - races, synchronized on locks: a release in progress (read committed and repeatable read), and the other order,
#     where the assignment holds the number's lock first (refused as in use, no deadlock);
#   - drift is refused by the migration and the rollback; the rollback runs twice and leaves the table's triggers as
#     before; the gap is back after it; the migration applies again.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Test databases (the name claim of tests/resend_lock_order/run.sh, #740): run-unique names by default, for the database
# and the template build_live keeps (never the shared zlive); a database that already exists is refused, never rebuilt;
# on exit this run drops only what it made, each checked by the OID recorded right after the build: the database, and
# the template only when this run made it (a template passed in ZPG_TEMPLATE that already existed is used, never dropped).
ZSFX="$$_$RANDOM"; DB=${DB:-zrel_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zrel_tpl_$ZSFX}
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$ZPG_TEMPLATE"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
[ "$DB" != "$ZPG_TEMPLATE" ] || { echo "REFUSED: the database and the template must differ"; exit 1; }
PQ=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
# $1 a database name: prints its OID, or nothing when there is no such database; fails when the lookup itself failed
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
lookup() {   # $1 a name, $2 the variable to set: its OID or ''; a failed lookup refuses the run, nothing dropped or made
  local o; o=$(dboid "$1") || { echo "REFUSED: could not check whether database $1 exists ($ZPG_HOST port $ZPG_PORT); nothing was dropped or made"; exit 1; }
  printf -v "$2" '%s' "$o"; }
# The names are claimed before they are checked, and held for the whole run: a session advisory lock per name, in one
# psql session kept open beside this run. A second run with the same name refuses at once, so two runs can never both
# pass the "doesn't exist" check below and then drop each other's database. Only an explicit "f" from the server means
# another run holds a name; no answer is reported as that, with psql's own message.
ZLKERR=$(mktemp)
coproc ZLK { exec "${PQ[@]}" 2> "$ZLKERR"; }
ZLK_PID=$ZLK_PID
trap 'kill "$ZLK_PID" 2> /dev/null; rm -f "$ZLKERR"' EXIT   # until the full cleanup below
zlock() {   # $1 a database name: 0 when this run now holds it; 1 when another run does; 2 when the server did not answer
  local got=""
  { echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$1', 0));" >&"${ZLK[1]}"; } 2> /dev/null
  read -r -t 10 got <&"${ZLK[0]}" 2> /dev/null
  case "$got" in t) return 0;; f) return 1;; esac
  echo "REFUSED: could not open the lock session to the test server ($ZPG_HOST port $ZPG_PORT)$(kill -0 "$ZLK_PID" 2> /dev/null || echo '; it has stopped'): $(head -3 "$ZLKERR")"
  return 2; }
claimed() { case $1 in 0) return 0;; 1) echo "REFUSED: another run is using the name $2 (set $3 to a new name)";; esac; exit 1; }
zlock "$DB"; claimed $? "$DB" DB
lookup "$DB" have; [ -z "$have" ] || { echo "REFUSED: database $DB already exists; this run uses only a database it makes (set DB to a new name)"; exit 1; }
# the template name is claimed whether or not it exists (CodeAnt on #266, as on #278 and #740): a template another run
# has just made exists, and that run drops it at its end; and build_live drops and rebuilds a stale one. Seeing it is
# no reason to skip the claim: while another run holds it, this run refuses, so no other run's template is dropped or
# rebuilt under it. Only after the claim is "made by this run" decided, by whether it exists now. A template passed in
# that existed is never dropped by this run, even when build_live rebuilt it (it stays the caller's, refreshed).
# (tests/released_number_moves/claim_test.sh)
zlock "$ZPG_TEMPLATE"; claimed $? "$ZPG_TEMPLATE" ZPG_TEMPLATE
TPL_NEW=0; lookup "$ZPG_TEMPLATE" have; [ -z "$have" ] && TPL_NEW=1
# the names this run holds, the template always: build_live refuses a name another run has claimed (#740), never these
export ZELLA_NAME_CLAIMED="$DB $ZPG_TEMPLATE"
OWN_OID=""; TPL_OID=""
zdrop() {   # $1 a database this run made, $2 its OID as made ('' = not recorded: nothing is dropped)
  local o; o=$(dboid "$1") || { echo "cleanup: $1 could not be checked; it is kept" >&2; return 0; }
  [ -n "$o" ] || return 0
  [ -n "$2" ] || { echo "cleanup: $1 has no recorded OID from this run; it is kept" >&2; return 0; }
  if [ "$o" = "$2" ]; then
    "${PQ[@]}" -c "comment on database \"$1\" is null" > /dev/null 2>&1   # unmark a template before it is dropped
    "${PQ[@]}" -c "drop database \"$1\" with (force)" > /dev/null || echo "cleanup: could not drop $1" >&2
  else echo "cleanup: $1 is not the database this run made (OID $o, made $2); it is kept" >&2; fi
}
cleanup() { zdrop "$DB" "$OWN_OID"; [ "$TPL_NEW" = 1 ] && zdrop "$ZPG_TEMPLATE" "$TPL_OID"
  kill "$ZLK_PID" 2> /dev/null; rm -f "$ZLKERR"; return 0; }
trap cleanup EXIT
# called right after build_live made the database (and the template, when this run made it); a failed lookup records
# nothing, so nothing is dropped, and the checks below then fail the run
zella_after_build() { OWN_OID=$(dboid "$DB") || OWN_OID=""
  if [ "$TPL_NEW" = 1 ]; then TPL_OID=$(dboid "$ZPG_TEMPLATE") || TPL_OID=""; fi; return 0; }
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_number_moves zella_phone_routing_identity
[ -n "$OWN_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
[ "$TPL_NEW" = 0 ] || [ -n "$TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
MIG="$REPO/sql/zella_released_number_moves.sql"; RB="$REPO/sql/rollback/zella_released_number_moves_rollback.sql"
# the error code of a failed command, else its last output line
code() { awk '/^ERROR:/ { sub(/^ERROR: +/, ""); sub(/[^A-Z_].*/, ""); print; f = 1; exit } { last = $0 } END { if (!f) print last }'; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null 2>&1; }
fp() { q "select coalesce(string_agg(tgname || ':' || md5(pg_get_triggerdef(oid)), ',' order by tgname), '') || '|' || (to_regclass('public.released_phone_numbers') is not null)
          from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and not tgisinternal"; }
# a signed-in platform admin (aal2) calling an admin function; prints the result or the error code
as_admin() { "${P[@]}" -c "set client_min_messages = warning" -c "begin; set local role authenticated;
  select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true) is null;
  $2; commit;" 2>&1 | code; }
release() { q "update public.business_phone_numbers set status = 'paused' where id = '$1'" > /dev/null; as_admin "${U}3" "select public.zella_admin_number_release('$1', 'Test release of a made up number') ->> 'released'"; }
assign() { srv "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$1', '$2', 'Main', 'active') returning business_id"; }
owner_of() { q "select coalesce(string_agg(business_id::text || '/' || status, ','), 'none') from public.business_phone_numbers where e164 = '$1'"; }
EA=+15125550201; EB=+15125550202
before=$(fp)

# the gap, in a transaction that is rolled back
gap() { "${P[@]}" -c "set client_min_messages = warning" -c "begin;
  update public.business_phone_numbers set status = 'paused' where id = '$1';
  delete from public.business_phone_numbers where id = '$1';
  set local role service_role;
  insert into public.business_phone_numbers (business_id, e164, status) values ('$3', '$2', 'active') returning business_id;
  rollback;" 2>&1 | code; }
[ "$(gap "$NA" "$EA" "$B")" = "$B" ] && ok "before: Maple's released number can be assigned straight to Birch (the gap)" || bad "before: $(gap "$NA" "$EA" "$B")"

out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$MIG"; } | "${P[@]}" -f - 2>&1)
[[ "$out" == *ISOLATION_REQUIRED* ]] && [ "$(fp)" = "$before" ] && ok "refuses repeatable read (ISOLATION_REQUIRED), nothing changed" || bad "isolation: $out"
# the routing guard it relies on must be enabled and exactly its file's version, not just present (CodeAnt, PR #266)
q "alter table public.business_phone_numbers disable trigger zella_phone_routing_identity_guard" > /dev/null
out=$("${P[@]}" -f "$MIG" 2>&1)
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(q "select to_regclass('public.released_phone_numbers') is null")" = "t" ] \
  && ok "refuses while the routing guard is disabled (VERSION_MISMATCH), nothing created" || bad "disabled routing guard: $out"
q "alter table public.business_phone_numbers enable trigger zella_phone_routing_identity_guard" > /dev/null
"${P[@]}" -f "$MIG" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$MIG" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
after=$(fp)
"${P[@]}" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again (idempotent)" || bad "second apply"
[ "$(gap "$NA" "$EA" "$B")" = "NUMBER_RELEASED_ELSEWHERE" ] && ok "after: the same steps are refused (NUMBER_RELEASED_ELSEWHERE)" || bad "after gap: $(gap "$NA" "$EA" "$B")"
# the same with the server key doing both steps (CodeAnt on #263): service_role deletes the row and inserts the number
# for another business; the record is kept whoever deletes, and the insert is refused
EK=+15125550212
q "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$A', '$EK', 'Key', 'paused')" > /dev/null
skey=$("${P[@]}" -c "set client_min_messages = warning" -c "begin; set local role service_role;
  delete from public.business_phone_numbers where e164 = '$EK';
  insert into public.business_phone_numbers (business_id, e164, status) values ('$B', '$EK', 'active') returning business_id;
  commit;" 2>&1 | code)
[ "$skey" = NUMBER_RELEASED_ELSEWHERE ] && [ "$(owner_of "$EK")" = "$A/paused" ] && ok "the server key can't delete a number and insert it for another business either" || bad "service role delete and insert: $skey $(owner_of "$EK")"

# The refusal names the voice provider phone ID, not the number (CodeAnt on #266): the number itself was never released
# here, so the admin is pointed at the right item (PHONE_ID_RELEASED_ELSEWHERE).
# A released number's voice provider phone ID routes calls too: production's zella_business_for_number matches on it
# alone and prefers it (tenant review of #266, P1). Released with Maple, it can't go to Birch with another number, on a
# new row or as the first voice link of one of Birch's rows; Maple can take it back.
EV=+15125550215; VID=vapi-test-rel-a
q "insert into public.business_phone_numbers (business_id, e164, vapi_phone_number_id, label, status) values ('$A', '$EV', '$VID', 'Voice', 'paused')" > /dev/null
q "delete from public.business_phone_numbers where e164 = '$EV'" > /dev/null
vid_new=$("${P[@]}" -c "set client_min_messages = warning" -c "begin; set local role service_role;
  insert into public.business_phone_numbers (business_id, e164, vapi_phone_number_id, status) values ('$B', '+15125550299', '$VID', 'active') returning business_id;
  select coalesce(public.zella_business_for_number(null, '$VID', null)::text, 'none');
  rollback;" 2>&1 | code)
[ "$vid_new" = PHONE_ID_RELEASED_ELSEWHERE ] && [ "$(q "select count(*) from public.business_phone_numbers where vapi_phone_number_id = '$VID'")" = 0 ] \
  && ok "a released voice provider phone ID can't come back for another business on a new number" || bad "released phone ID on a new row: $vid_new"
EL=+15125550216
NL=$(q "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$B', '$EL', 'No voice yet', 'paused') returning id")
vid_link=$("${P[@]}" -c "set client_min_messages = warning" -c "begin; set local role service_role;
  update public.business_phone_numbers set vapi_phone_number_id = '$VID' where id = '$NL' returning business_id;
  rollback;" 2>&1 | code)
[ "$vid_link" = PHONE_ID_RELEASED_ELSEWHERE ] && [ "$(q "select coalesce(vapi_phone_number_id, 'none') from public.business_phone_numbers where id = '$NL'")" = none ] \
  && ok "nor as the first voice link of another business's number" || bad "released phone ID as a first link: $vid_link"
vid_back=$(srv "insert into public.business_phone_numbers (business_id, e164, vapi_phone_number_id, label, status) values ('$A', '+15125550217', '$VID', 'Voice', 'paused') returning business_id")
[ "$vid_back" = "$A" ] && ok "Maple can take its released phone ID back" || bad "phone ID back to Maple: $vid_back"
q "delete from public.business_phone_numbers where id = '$NL'" > /dev/null

# TRUNCATE removes every row without the row trigger (CodeAnt on #263: service_role holds TRUNCATE on the table); the
# numbers it removes are recorded the same way, whoever runs it. Here the database owner empties it (with CASCADE, as
# the table is referenced): the server key is refused that here only because it can't truncate number_moves
# (sql/zella_number_moves.sql), and production's own grants are not this test's to rely on. Then the server key inserts
# the number for another business: refused.
ET=+15125550213
q "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$A', '$ET', 'Trunc', 'paused')" > /dev/null
trc=$("${P[@]}" -c "set client_min_messages = warning" -c "begin;
  truncate public.business_phone_numbers cascade;
  set local role service_role;
  insert into public.business_phone_numbers (business_id, e164, status) values ('$B', '$ET', 'active') returning business_id;
  rollback;" 2>&1 | code)
[ "$trc" = NUMBER_RELEASED_ELSEWHERE ] && [ "$(owner_of "$ET")" = "$A/paused" ] \
  && ok "the server key can't empty the table (TRUNCATE) and insert a number for another business either" || bad "truncate and insert: $trc $(owner_of "$ET")"
# emptying businesses together with their numbers (TRUNCATE ... CASCADE, as some test fixtures do) still works, and
# records nothing: the records go with their businesses
ctr=$("${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "truncate public.businesses cascade" \
  -c "select (select count(*) from public.business_phone_numbers) || '/' || (select count(*) from public.released_phone_numbers)" -c "rollback" 2>&1 | tail -1)
[ "$ctr" = "0/0" ] && ok "TRUNCATE of businesses with CASCADE still works and leaves no record" || bad "truncate cascade: $ctr"

# The races below are synchronized on the locks themselves, never on timing (no fixed sleeps): each session waits until
# the other holds, or waits for, a lock, read from pg_locks after pg_stat_clear_snapshot(), limited to this run's
# database and run-unique application names; a wait longer than 10 seconds fails the check (RACE_TIMEOUT).
RID="$$_$RANDOM"; DAPP="zrel_rel_$RID"; IAPP="zrel_asg_$RID"; L1=$(mktemp); L2=$(mktemp)
trap 'rm -f "$L1" "$L2"; cleanup' EXIT
# SQL: loop until session $1 has a lock it waits for ("waits") or holds an advisory lock ("holds")
until_sql() { local c="not l.granted"; [ "$2" = holds ] && c="l.granted and l.locktype = 'advisory'"
  echo "do \$\$ declare n integer := 0; begin loop perform pg_stat_clear_snapshot();
    exit when exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid
                       where a.datname = current_database() and a.application_name = '$1' and $c);
    n := n + 1; if n > 200 then raise exception 'RACE_TIMEOUT: % never % a lock', '$1', '$2'; end if;
    perform pg_sleep(0.05); end loop; end \$\$"; }
# the same from this script, up to 10 seconds
lockwait() { local n=0 c="not l.granted"; [ "$2" = holds ] && c="l.granted and l.locktype = 'advisory'"
  [ "$2" = sleeping ] && c="a.wait_event = 'PgSleep'"
  until [ "$(q "select count(*) from (select pg_stat_clear_snapshot()) s, pg_locks l join pg_stat_activity a on a.pid = l.pid
               where a.datname = current_database() and a.application_name = '$1' and $c")" -gt 0 ]; do
    n=$((n + 1)); [ $n -gt 200 ] && { echo "RACE_TIMEOUT waiting for $1 ($2)"; return 1; }; sleep 0.05; done; }

# a release still in progress when another business is given the number: the assignment waits for it and is refused
# (CodeAnt, PR #266). The release holds the number's lock and commits only once the assignment waits for it.
ER=+15125550210
NR=$(q "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$A', '$ER', 'Race', 'paused') returning id")
( PGAPPNAME=$DAPP "${P[@]}" -c "begin" -c "delete from public.business_phone_numbers where id = '$NR'" -c "$(until_sql "$IAPP" waits)" \
    -c "commit" > "$L1" 2>&1; echo "rc $?" >> "$L1" ) & rel=$!
if lockwait "$DAPP" holds; then raced=$(PGAPPNAME=$IAPP assign "$B" "$ER"); else raced=none; fi
wait $rel
[ "$raced" = "NUMBER_RELEASED_ELSEWHERE" ] && [ "$(owner_of "$ER")" = "none" ] && grep -qx 'rc 0' "$L1" \
  && ok "a number being released meanwhile is still refused to another business" || bad "release race: $raced $(owner_of "$ER") $(cat "$L1")"

# the same race with the assignment at repeatable read, its snapshot taken before the release: the record is not in
# that snapshot, so the assignment must fail rather than go through (CodeAnt, PR #266 P2)
ER2=+15125550211
NR2=$(q "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$A', '$ER2', 'Race', 'paused') returning id")
( PGAPPNAME=$IAPP "${P[@]}" -c "set client_min_messages = warning" -c "begin isolation level repeatable read" \
    -c "select count(*) from public.business_phone_numbers" -c "$(until_sql "$DAPP" holds)" -c "set local role service_role" \
    -c "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$B', '$ER2', 'Main', 'active') returning business_id" \
    -c "commit" > "$L2" 2>&1 ) & asg=$!
lockwait "$IAPP" sleeping && PGAPPNAME=$DAPP "${P[@]}" -c "begin" -c "delete from public.business_phone_numbers where id = '$NR2'" \
  -c "$(until_sql "$IAPP" waits)" -c "commit" > "$L1" 2>&1
wait $asg; rr=$(grep -m1 -oE "ERROR: +[A-Za-z_ ]+" "$L2" | sed -E 's/ERROR: +//')
[ "$(owner_of "$ER2")" = "none" ] && [[ "$rr" == "could not serialize access"* ]] && ok "at repeatable read, an assignment whose snapshot predates the release is refused too ($rr)" || bad "repeatable read race: $(owner_of "$ER2") ${rr:-no error} $(cat "$L1")"

# the other order (CodeAnt P2 on #266): the assignment holds the number's lock first, as its guard takes it before the
# insert's unique check; the release then locks the row and waits for that lock in its trigger. The assignment's
# unique check meets a row that is only locked, not deleted, so it is refused at once (the number is in use), never a
# deadlock; then the release finishes and records Maple.
ER3=+15125550214
NR3=$(q "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$A', '$ER3', 'Race', 'paused') returning id")
( PGAPPNAME=$IAPP "${P[@]}" -c "set client_min_messages = warning" -c "begin" \
    -c "select pg_advisory_xact_lock(hashtextextended('zella_phone_number:' || '$ER3', 0))" -c "$(until_sql "$DAPP" waits)" \
    -c "set local role service_role" \
    -c "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$B', '$ER3', 'Main', 'active') returning business_id" \
    -c "commit" > "$L2" 2>&1 ) & asg=$!
lockwait "$IAPP" holds && { PGAPPNAME=$DAPP "${P[@]}" -c "begin" -c "delete from public.business_phone_numbers where id = '$NR3'" -c "commit" > "$L1" 2>&1; echo "rc $?" >> "$L1"; }
wait $asg
[ "$(owner_of "$ER3")" = "none" ] && grep -q 'duplicate key value violates unique constraint' "$L2" && ! grep -q 'deadlock' "$L1" "$L2" \
  && grep -qx 'rc 0' "$L1" && [ "$(q "select business_id from public.released_phone_numbers where e164 = '$ER3'")" = "$A" ] \
  && ok "the assignment holding the number's lock first: refused as in use, no deadlock, the release finishes and records Maple" \
  || bad "inverse race: $(owner_of "$ER3") / $(tr '\n' ' ' < "$L2") / $(tr '\n' ' ' < "$L1")"

# released, then back to the same business: allowed, as today
[ "$(release "$NA")" = "true" ] && ok "platform operations releases Maple's paused number" || bad "release A"
[ "$(q "select business_id from public.released_phone_numbers where e164 = '$EA'")" = "$A" ] && ok "the release records that it last belonged to Maple" || bad "record A"
[ "$(assign "$B" "$EA")" = "NUMBER_RELEASED_ELSEWHERE" ] && [ "$(owner_of "$EA")" = "none" ] && ok "assigning it to Birch is refused and nothing is written" || bad "to B: $(owner_of "$EA")"
[ "$(assign "$A" "$EA")" = "$A" ] && [ "$(q "select count(*) from public.released_phone_numbers where e164 = '$EA'")" = "0" ] && ok "assigning it back to Maple works and clears the record" || bad "back to A"

# to another business through an approved move after the hold
NA2=$(q "select id from public.business_phone_numbers where e164 = '$EA'")
M=$(srv "select public.zella_number_move_prepare('${U}3', '$NA2', '$B', 'Owner Pat agreed by email, ticket 1001', now() - interval '1 hour', 'Business changed hands') ->> 'id'")
[ "$(srv "select public.zella_number_move_decide('${U}3', '$M', true, 'Consent checked')")" = "APPROVER_REQUIRED" ] && ok "the admin who prepared the move can't approve it" || bad "preparer approves"
[ "$(srv "select public.zella_number_move_decide('${U}2', '$M', true, 'Consent checked') ->> 'status'")" = "approved" ] && ok "the partner approves the move" || bad "approve"
[ "$(srv "select public.zella_number_move_complete('${U}1', '$M')")" = "ON_HOLD" ] && ok "it can't complete during the 24 hour hold" || bad "hold"
q "update public.number_moves set hold_until = now() - interval '1 minute' where id = '$M'" > /dev/null
[ "$(srv "select public.zella_number_move_complete('${U}1', '$M') ->> 'number_status'")" = "paused" ] && [ "$(owner_of "$EA")" = "$B/paused" ] \
  && ok "after the hold the owner completes it: the number arrives at Birch, paused" || bad "move: $(owner_of "$EA")"
NB2=$(q "select id from public.business_phone_numbers where e164 = '$EA'")
[ "$(release "$NB2")" = "true" ] && [ "$(assign "$A" "$EA")" = "NUMBER_RELEASED_ELSEWHERE" ] && [ "$(assign "$B" "$EA")" = "$B" ] \
  && ok "released by Birch, it can go back to Birch but not to Maple" || bad "after move: $(owner_of "$EA")"

# nobody else sees or writes the record
U8=ca000000-0000-0000-0000-000000000008; U9=ca000000-0000-0000-0000-000000000009
q "insert into auth.users (id, email) values ('$U8', 'member-b@aiphone.test'), ('$U9', 'member-a@aiphone.test');
   insert into public.business_members (business_id, user_id, role, status) values ('$B', '$U8', 'owner', 'active'), ('$A', '$U9', 'owner', 'active')" > /dev/null
[ "$(release "$NB")" = "true" ] || bad "release NB"
as_member() { "${P[@]}" -c "set client_min_messages = warning" -c "begin; set local role authenticated;
  select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true) is null;
  $2; rollback;" 2>&1 | sed -E 's/^ERROR: +(permission denied).*/\1/' | tail -1; }
r1=$(as_member "$U8" "select count(*) from public.released_phone_numbers"); r2=$(as_member "$U9" "select count(*) from public.released_phone_numbers")
[ "$r1" = "permission denied" ] && [ "$r2" = "permission denied" ] && ok "members of either business can't read released numbers" || bad "member read: $r1 / $r2"
r3=$(srv "select count(*) from public.released_phone_numbers"); r4=$(as_member "$U9" "delete from public.released_phone_numbers")
[[ "$r3" == *"permission denied"* ]] && [ "$r4" = "permission denied" ] && ok "the service role can't read them and members can't clear them" || bad "service read: $r3 / $r4"
r5=$(as_member "$U9" "insert into public.business_phone_numbers (business_id, e164) values ('$A', '+15125550202')")
[ "$r5" = "permission denied" ] && ok "a member can't add a number to their own business" || bad "member insert: $r5"
r6=$(as_member "$U9" "select public.zella_released_number_guard()")
[ "$r6" = "permission denied" ] && ok "members can't call the trigger functions" || bad "member fn: $r6"
q "update public.business_phone_numbers set status = 'paused' where id = '$NS'" > /dev/null
ro=$(as_admin "${U}5" "select public.zella_admin_number_release('$NS', 'Test release of a made up number')")
[ "$ro" = "NOT_ALLOWED" ] && ok "a read only admin can't release a number" || bad "read only release: $ro"

# a business removed with its numbers leaves no record; a removed business's records go with it
q "insert into public.businesses (id, name) values ('ca000000-0000-0000-0000-0000000000e1', 'Elm Test Salon');
   insert into public.business_phone_numbers (business_id, e164, status) values ('ca000000-0000-0000-0000-0000000000e1', '+15125550209', 'active')" > /dev/null
# the delete must succeed and the business must be gone, not only "no record" (CodeAnt on #266)
del=$(q "delete from public.businesses where id = 'ca000000-0000-0000-0000-0000000000e1'" 2>&1); drc=$?
[ "$drc" = 0 ] && [ "$(q "select count(*) from public.businesses where id = 'ca000000-0000-0000-0000-0000000000e1'")" = "0" ] \
  && [ "$(q "select count(*) from public.business_phone_numbers where e164 = '+15125550209'")" = "0" ] \
  && [ "$(q "select count(*) from public.released_phone_numbers where e164 = '+15125550209'")" = "0" ] \
  && ok "a business removed with its number can be removed, and records nothing" || bad "cascade: rc $drc $del"
# a release recorded earlier goes when its business is removed (business_id on delete cascade)
q "insert into public.businesses (id, name) values ('ca000000-0000-0000-0000-0000000000e2', 'Fir Test Salon');
   insert into public.business_phone_numbers (business_id, e164, status) values ('ca000000-0000-0000-0000-0000000000e2', '+15125550208', 'paused')" > /dev/null
q "delete from public.business_phone_numbers where e164 = '+15125550208'" > /dev/null
[ "$(q "select business_id from public.released_phone_numbers where e164 = '+15125550208'")" = "ca000000-0000-0000-0000-0000000000e2" ] || bad "record before removal"
del=$(q "delete from public.businesses where id = 'ca000000-0000-0000-0000-0000000000e2'" 2>&1); drc=$?
[ "$drc" = 0 ] && [ "$(q "select count(*) from public.businesses where id = 'ca000000-0000-0000-0000-0000000000e2'")" = "0" ] \
  && [ "$(q "select count(*) from public.released_phone_numbers where e164 = '+15125550208'")" = "0" ] \
  && ok "a removed business's earlier release records go with it" || bad "record cascade: rc $drc $del"

# drift, rollback, reapply
q "create or replace function public.zella_released_number_guard() returns trigger language plpgsql security definer set search_path = '' as 'begin return new; end'" > /dev/null
drift=$(fp); fdrift=$(q "select md5(pg_get_functiondef('public.zella_released_number_guard()'::regprocedure))")
out=$("${P[@]}" -f "$MIG" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && ok "the migration refuses a drifted function (VERSION_MISMATCH)" || bad "migration drift: $out"
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(q "select md5(pg_get_functiondef('public.zella_released_number_guard()'::regprocedure))")" = "$fdrift" ] && ok "the rollback refuses a drifted function (ROLLBACK_DRIFT), nothing changed" || bad "rollback drift: $out"
q "drop function public.zella_released_number_guard() cascade" > /dev/null 2>&1
"${P[@]}" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again over the removed drift" || bad "reapply after drift: $(fp)"
KEPT="select (select count(*) from public.released_phone_numbers) || '/' || (select count(*) from public.released_phone_ids) || '/' ||
       (select md5(string_agg(e164 || business_id::text || released_at::text, ',' order by e164)) from public.released_phone_numbers) || '/' ||
       (select md5(string_agg(vapi_phone_number_id || business_id::text || released_at::text, ',' order by vapi_phone_number_id)) from public.released_phone_ids)"
kept=$(q "$KEPT")
# newest first: while sql/zella_admin_number_assign.sql (#607) has a trigger or function installed, the rollback refuses
# (stand-ins with #607's names; tests/admin_number_assign/run.sh checks it with #607's real file)
rb607() { local out f0; f0=$(fp); out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
  [[ "$out" == *ROLLBACK_DRIFT*zella_admin_number_assign.sql* ]] && [ "$(fp)" = "$f0" ] && [[ "$f0" == *zella_released_number_guard* ]] && [ "$(q "$KEPT")" = "$kept" ]; }
q "create function public.zella_number_move_guard_trg() returns trigger language plpgsql as 'begin return new; end'" > /dev/null
rb607 && ok "the rollback refuses while #607's move guard function remains (ROLLBACK_DRIFT), nothing changed" || bad "rollback with #607's function"
q "create trigger zella_number_capacity_lock before insert on public.business_phone_numbers for each row execute function public.zella_number_move_guard_trg();
   alter function public.zella_number_move_guard_trg() rename to zt_stand_in_trg" > /dev/null
rb607 && ok "the rollback refuses while #607's capacity lock trigger remains, nothing changed" || bad "rollback with #607's trigger"
q "drop trigger zella_number_capacity_lock on public.business_phone_numbers; drop function public.zt_stand_in_trg();
   create function public.zella_admin_number_assign(uuid) returns void language sql as 'select'" > /dev/null
rb607 && ok "the rollback refuses while #607's assign function remains (any signature), nothing changed" || bad "rollback with #607's assign"
q "drop function public.zella_admin_number_assign(uuid)" > /dev/null
rollback && rollback && ok "the rollback runs twice" || bad "rollback"
trg() { q "select coalesce(string_agg(tgname || ':' || md5(pg_get_triggerdef(oid)), ',' order by tgname), '') from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and not tgisinternal"; }
[ "${before%|*}" = "$(trg)" ] && ok "the rollback leaves the table's triggers as before" || bad "triggers after rollback: $(trg)"
# release history is a record (DB-4, backend review of #266): both tables stay, with every record, still server only
[ "$(q "$KEPT")" = "$kept" ] && [[ "$kept" != 0/0/* ]] \
  && [ "$(q "select count(*) from pg_class where oid in ('public.released_phone_numbers'::regclass, 'public.released_phone_ids'::regclass) and relrowsecurity and relacl is not null and array_to_string(relacl, ',') !~ '(anon|authenticated|service_role)='")" = 2 ] \
  && ok "the rollback keeps both released tables with every record, row security on and nothing granted" || bad "kept tables: $kept -> $(q "$KEPT")"
NB3=$(q "select id from public.business_phone_numbers where e164 = '$EA'")
[ "$(gap "$NB3" "$EA" "$A")" = "$A" ] && ok "after the rollback the gap is back" || bad "gap after rollback: $(gap "$NB3" "$EA" "$A")"
# applied again over the kept tables, their records count again: the number Birch released can't go to Maple
read -r RE RB_ < <(q "select e164 || ' ' || business_id from public.released_phone_numbers order by e164 limit 1")
OTHER=$([ "$RB_" = "$A" ] && echo "$B" || echo "$A")
"${P[@]}" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && [ "$(q "$KEPT")" = "$kept" ] \
  && [ "$("${P[@]}" -c "set client_min_messages = warning" -c "begin; set local role service_role;
        insert into public.business_phone_numbers (business_id, e164, status) values ('$OTHER', '$RE', 'paused') returning business_id; rollback;" 2>&1 | code)" = NUMBER_RELEASED_ELSEWHERE ] \
  && ok "applied again, the file reuses the kept tables: a number released before the rollback is still refused to another business" || bad "reapply over kept tables: $(fp) $(q "$KEPT")"
rollback
# the migration and the rollback never take over a released table that isn't this file's (CodeAnt, PR #266)
q "drop table public.released_phone_numbers, public.released_phone_ids" > /dev/null
q "create table public.released_phone_numbers (e164 text primary key, note text); insert into public.released_phone_numbers values ('+15555550199', 'kept')" > /dev/null
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(q "select note from public.released_phone_numbers")" = "kept" ] && ok "the rollback refuses a released_phone_numbers table that isn't this file's, and keeps it" || bad "foreign table: $out"
q "drop table public.released_phone_numbers" > /dev/null
# a table with this file's comment but without its unique key (CodeAnt on #266): the triggers' ON CONFLICT would fail on
# every release and assignment, so the migration refuses it (VERSION_MISMATCH) and keeps it, for either table
for t in "released_phone_numbers:e164 text not null, business_id uuid not null, released_at timestamptz not null default now():released numbers" \
         "released_phone_ids:vapi_phone_number_id text not null, business_id uuid not null, released_at timestamptz not null default now():released phone IDs"; do
  IFS=: read -r tn cols what <<< "$t"
  q "create table public.$tn ($cols); comment on table public.$tn is 'Zella Voice $what (sql/zella_released_number_moves.sql)'" > /dev/null
  out=$("${P[@]}" -f "$MIG" 2>&1)
  [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(q "select count(*) from pg_trigger where tgname like 'zella_released_number%'")" = 0 ] && [ -n "$(q "select to_regclass('public.$tn')")" ] \
    && ok "a $tn table with this file's comment but no unique key is refused (VERSION_MISMATCH) and kept" || bad "$tn without its key: $(grep -m1 ERROR <<< "$out")"
  q "drop table public.$tn" > /dev/null
done
"${P[@]}" -f "$MIG" > /dev/null 2>&1 && [ "$(fp)" = "$after" ] && ok "applies again after the rollback" || bad "reapply"
finish
