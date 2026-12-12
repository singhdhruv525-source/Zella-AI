#!/usr/bin/env bash
# Assigning a number is a database rule, and nothing but an approved number move changes a number's business (#169
# rebuild R4, docs/admin/PR169_REBUILD_PLAN.md; ARC-2, NN-6, TEN-5, COM-11, DB-13), sql/zella_admin_number_assign.sql.
# Checks: before (a direct write moves a number silently; two adds at once both pass the plan limit); refuses repeatable
# read; applies, twice; the assign (wrong roles, signed in and signed out refused; bad number; unknown or cancelled
# business; a new number added active and audited on its business; an edit in its own business; another business's
# number refused as a number move, by id or by number; already assigned; the plan limit; an open release); the guard (a
# direct move refused, by the server key and by the database owner, also after an approved move's hold; an approved
# number move after its hold still completes through zella_number_move_complete); the assign guard of
# sql/zella_number_orders.sql required, enabled and as applied; the per-business lock (a second add
# waits for the first and then sees the limit); rollback exact and twice, keeping every row; drift refused.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Made up data only (SEC-4).
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Test databases: run-unique names by default, for the database and the template build_live keeps (never the shared
# zlive), claimed for the whole run by tests/lib/name_claim.sh (#740; this suite's own copy of the claim is gone): a
# database that already exists is refused; a name another run holds is refused, the template's whether or not it
# exists; only what this run made is dropped, its OID checked and the drop done in one step; a template passed in
# ZPG_TEMPLATE that already existed is used, never rebuilt or dropped.
ZSFX="$$_$RANDOM"; DB=${DB:-zr169_numberassign_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr169_numberassign_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
zella_after_build() { zclaim_record; }   # called by the fixtures right after build_live made the database
zclaim_check   # the claim session still holds the names, right before the fixtures build
# zella_admin_number_assign is applied (sql/MANIFEST): the copy is built just before it, its own file then applied here
export AIPHONE_UNTIL=${AIPHONE_UNTIL:-zella_admin_number_assign}
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_number_moves zella_phone_routing_identity zella_released_number_moves
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
loop_until() {   # SQL: loop until $1 holds, with no sleep (the snapshot cleared each time); up to 10 seconds
  echo "do \$\$ declare t timestamptz := clock_timestamp() + interval '10 seconds'; begin loop perform pg_stat_clear_snapshot(); exit when $1;
    if clock_timestamp() > t then raise exception 'RACE_TIMEOUT: $2'; end if; end loop; end \$\$"; }
await() { q "$(loop_until "$1" "$2")" > /dev/null 2>&1; }   # 0 once the condition holds, 1 after 10 seconds without it
F="$REPO/sql/zella_admin_number_assign.sql"; RB="$REPO/sql/rollback/zella_admin_number_assign_rollback.sql"
SIG='zella_admin_number_assign(uuid,uuid,text,text,text,uuid,text,text,text)'
mine() { q "select (to_regprocedure('public.$SIG') is not null)::text || '/' || (select count(*) from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname in ('zella_number_move_guard', 'zella_number_capacity_lock'))"; }
fp() { q "select md5(string_agg(md5(pg_get_functiondef(p.oid)), ',' order by p.proname)) from pg_proc p where proname in ('zella_admin_number_assign', 'zella_number_move_guard_trg', 'zella_number_capacity_lock_trg', 'zella_number_release_order_lock_trg')"; }
# the release order lock (CodeAnt Major on #607): its function and its trigger on number_orders
rlk() { q "select (to_regprocedure('public.zella_number_release_order_lock_trg()') is not null)::text || '/' || (select count(*) from pg_trigger where tgrelid = 'public.number_orders'::regclass and tgname = 'zella_number_release_order_lock' and tgenabled = 'O')"; }
assign() { srv "select public.zella_admin_number_assign('$1', '$2', '$3', ${4:-null}, ${5:-null}, ${6:-null}, ${7:-"'The business asked'"})${8:-->> 'id'}"; }
MEM=${U}8
q "insert into auth.users (id, email, invited_at) values ('$MEM', 'member@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$MEM', 'owner', 'active')" > /dev/null
session() { "${P[@]}" -c "set role $1" -c "$2" 2>&1 | head -1; }

# the gap: a direct write moves a number to another business with nothing recorded
q "update public.business_phone_numbers set business_id = '$B' where id = '$NS'" > /dev/null && [ "$(q "select business_id from public.business_phone_numbers where id = '$NS'")" = "$B" ] \
  && ok "before: a direct write moves a number to another business silently" || bad "before"
q "update public.business_phone_numbers set business_id = '$S' where id = '$NS'" > /dev/null

[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(mine)" = "false/0" ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
# it needs #263's routing guard and #266's release record, enabled and exactly their versions (CodeAnt P2 on #607): those
# refuse a direct server-key move and a delete and insert for another business, which this file's guard doesn't cover
# and the open-release guard of sql/zella_number_orders.sql (zella_number_assign_guard), which the assign relies on for
# NUMBER_RELEASE_OPEN (CodeAnt on #607, the file's line 62): disabled, or (below) another version, it is refused too
# and the plan limit's own trigger (zella_phone_capacity_trg): this file's capacity lock only makes two adds wait for
# each other; the limit itself is that trigger's, so a missing, disabled or other version stops the file (CodeAnt on #607)
for t in zella_phone_routing_identity_guard zella_released_number_guard zella_released_number_record_all zella_number_assign_guard zella_phone_capacity_trg; do
  q "alter table public.business_phone_numbers disable trigger $t" > /dev/null
  out=$("${P[@]}" -f "$F" 2>&1)
  q "alter table public.business_phone_numbers enable trigger $t" > /dev/null
  [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(mine)" = "false/0" ] && ok "refuses while $t is disabled (VERSION_MISMATCH), nothing created" || bad "prerequisite $t: $out"
done
G0=$(q "select pg_get_functiondef('public.zella_number_assign_guard()'::regprocedure)")
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_number_assign_guard()'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
out=$("${P[@]}" -f "$F" 2>&1)
printf '%s;\n' "$G0" | "${P[@]}" -f - > /dev/null
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(mine)" = "false/0" ] && [ "$(q "select pg_get_functiondef('public.zella_number_assign_guard()'::regprocedure)")" = "$G0" ] \
  && ok "refuses while zella_number_assign_guard is another version (VERSION_MISMATCH), nothing created" || bad "assign guard version: $(grep -m1 ERROR <<< "$out")"
C0=$(q "select pg_get_functiondef('public.zella_phone_capacity_trg()'::regprocedure)")
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_phone_capacity_trg()'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
out=$("${P[@]}" -f "$F" 2>&1)
printf '%s;\n' "$C0" | "${P[@]}" -f - > /dev/null
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(mine)" = "false/0" ] && [ "$(q "select pg_get_functiondef('public.zella_phone_capacity_trg()'::regprocedure)")" = "$C0" ] \
  && ok "refuses while zella_phone_capacity_trg is another version (VERSION_MISMATCH), nothing created" || bad "capacity trigger version: $(grep -m1 ERROR <<< "$out")"
# #288's version of the plan limit trigger (sql/zella_plan_limits_closed.sql rebuilt there, applied before this file by
# deploy-order.txt) is accepted: the file applies on it, and the rollback, then production's trigger put back as it was
CT0=$(q "select pg_get_triggerdef(oid) from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_phone_capacity_trg'")
"${P[@]}" -f "$REPO/tests/admin_number_assign/fixtures/capacity_trg_288.sql" > /dev/null 2>&1
c288=$(q "select md5(pg_get_functiondef('public.zella_phone_capacity_trg()'::regprocedure)) || '/' || md5(pg_get_triggerdef(oid)) from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_phone_capacity_trg'")
out=$("${P[@]}" -f "$F" 2>&1); r288=$(mine)
"${P[@]}" -f "$RB" > /dev/null 2>&1
printf '%s;\n' "$C0" | "${P[@]}" -f - > /dev/null
q "drop trigger zella_phone_capacity_trg on public.business_phone_numbers; $CT0" > /dev/null
[ "$c288" = f68cdceb46e3e92ee5dbe2f63d95f133/dc124c3ee8d1faaefded91e2e6358cf0 ] && [ "$r288" = true/2 ] && [ "$(mine)" = false/0 ] \
  && [ "$(q "select pg_get_functiondef('public.zella_phone_capacity_trg()'::regprocedure)")" = "$C0" ] \
  && [ "$(q "select pg_get_triggerdef(oid) from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = 'zella_phone_capacity_trg'")" = "$CT0" ] \
  && ok "applies on #288's zella_phone_capacity_trg (f68cdceb), which deploy-order.txt applies first; production's put back" \
  || bad "#288's capacity trigger: [$c288] [$r288] $(grep -m1 ERROR <<< "$out")"
# a trigger of this file's name that is defined differently (or switched off) is refused, never dropped and replaced
# (CodeAnt nitpick on #607): the file checks each trigger's definition first, as its rollback does
q "create function public.zr607_other_trg() returns trigger language plpgsql as \$\$ begin return new; end \$\$" > /dev/null
for tg in zella_number_capacity_lock zella_number_move_guard; do
  q "create trigger $tg before insert on public.business_phone_numbers for each row execute function public.zr607_other_trg()" > /dev/null
  d0=$(q "select pg_get_triggerdef(oid) from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = '$tg'")
  out=$("${P[@]}" -f "$F" 2>&1)
  [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(q "select pg_get_triggerdef(oid) from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname = '$tg'")" = "$d0" ] \
    && [ "$(q "select (to_regprocedure('public.$SIG') is not null)::text")" = false ] \
    && ok "a differently defined $tg trigger is refused (VERSION_MISMATCH) and kept as it is" || bad "foreign $tg trigger: $(grep -m1 ERROR <<< "$out")"
  q "drop trigger $tg on public.business_phone_numbers" > /dev/null
done
q "drop function public.zr607_other_trg()" > /dev/null
# The file and its rollback wait at most 2 seconds for their lock on business_phone_numbers (backend review of #607,
# AI-12): zella_business_for_number reads it to route every inbound call, so neither may queue behind a long write and
# then hold up the calls behind it. lock_timeout = 2s, as the other voice path files (zella_form_lead_match, #285). The
# holder is synchronized on the lock itself, never on timing: it answers only once its LOCK TABLE has returned, and
# pg_locks (after pg_stat_clear_snapshot(), by its run-unique application name) shows the lock granted. The wait must end
# with a lock timeout within 2 to 4 seconds, changing nothing; a file with no timeout would wait for the holder, so it is
# stopped at 10 seconds and that fails too. A re-run of the file never waits behind a reader (CREATE OR REPLACE TRIGGER
# takes share row exclusive; DROP TRIGGER took access exclusive, which waits for every reader).
HOLDAPP="zr169_hold_$ZSFX"
# a psql session fed through fifos, not a coproc: the claim library keeps the run's one coproc (ZCLAIM_LK), and a second
# one while it lives makes bash warn on every run (reviewer P3 on #607). $1 application name, $2 its stderr file; sets
# FS_IN (write), FS_OUT (read), FS_PID and FS_DIR. fsend writes from a subshell, so a session that ended can't SIGPIPE
# the run; a session is closed by its input, then its process, then its output
fsess() { FS_DIR=$(mktemp -d) && mkfifo "$FS_DIR/in" "$FS_DIR/out" || return 1
  PGAPPNAME=$1 "${P[@]}" < "$FS_DIR/in" > "$FS_DIR/out" 2> "$2" & FS_PID=$!
  exec {FS_IN}> "$FS_DIR/in"; exec {FS_OUT}< "$FS_DIR/out"; }
fsend() { ( printf '%s\n' "$2" >&"$1" ) 2> /dev/null; }
hold() {   # $1 the lock mode, $2 its pg_locks name: a session holding it on business_phone_numbers, seen granted
  local mode=$1 name=$2 got="" held
  HOLDERR=$(mktemp)
  fsess "$HOLDAPP" "$HOLDERR" || { bad "no fifo for the holding session"; return 1; }
  HOLD_IN=$FS_IN; HOLD_OUT=$FS_OUT; HOLD_PID_=$FS_PID; HOLD_DIR=$FS_DIR
  fsend "$HOLD_IN" "begin; lock table public.business_phone_numbers in $mode mode; select 'held';"
  read -r -t 30 got <&"$HOLD_OUT" || true
  held=$("${P[@]}" -c "select pg_stat_clear_snapshot()" -c "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid
    where a.datname = current_database() and a.application_name = '$HOLDAPP' and l.locktype = 'relation'
      and l.relation = 'public.business_phone_numbers'::regclass and l.mode = '$name' and l.granted" | tail -1)
  [ "$got" = held ] && [ "$held" = 1 ] && return 0
  bad "the session holding business_phone_numbers never held it ('$got', $held): $(head -3 "$HOLDERR")"; release; return 1; }
release() { fsend "$HOLD_IN" "rollback;"; exec {HOLD_IN}>&-; wait "$HOLD_PID_" 2> /dev/null; exec {HOLD_OUT}<&-; rm -rf "$HOLD_DIR"; rm -f "$HOLDERR"; }
during() {   # $1 the lock mode, $2 its pg_locks name, then the command: run while it is held; sets out, arc and took (ms)
  local mode=$1 name=$2; shift 2; out=""; arc=0; took=0
  hold "$mode" "$name" || { arc=-1; return 1; }
  local t0; t0=$(date +%s%N)
  out=$(timeout 10 "$@" 2>&1) || arc=$?
  took=$(( ($(date +%s%N) - t0) / 1000000 )); release; }
timedout() { [ "$arc" != 0 ] && [ "$arc" != -1 ] && [[ "$out" == *"canceling statement due to lock timeout"* ]] && [ "$took" -ge 2000 ] && [ "$took" -le 4000 ]; }
during "row exclusive" RowExclusiveLock "${P[@]}" -f "$F"
timedout && [ "$(mine)" = "false/0" ] \
  && ok "while a write holds business_phone_numbers, the file stops with a lock timeout after $took ms (2 to 4 s), creating nothing" \
  || bad "the file under a held write lock: exit $arc, $took ms, $(mine): $(grep -m1 -E 'ERROR|lock' <<< "$out")"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(mine)" = "true/2" ] && [ "$(rlk)" = "true/1" ] && ok "applies (the function and two triggers, and the release order lock)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(fp)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$M1" ] && [ "$(mine)" = "true/2" ] && ok "applies again (idempotent)" || bad "second apply"
during "access share" AccessShareLock "${P[@]}" -f "$F"
[ "$arc" = 0 ] && [ "$took" -lt 2000 ] && [ "$(fp)" = "$M1" ] && [ "$(mine)" = "true/2" ] \
  && ok "a re-run never waits behind a reader of business_phone_numbers ($took ms), and changes nothing" \
  || bad "a re-run behind a reader: exit $arc, $took ms: $(grep -m1 -E 'ERROR|lock' <<< "$out")"

# who may assign
[ "$(assign "${U}4" "$A" +15125550601)" = NOT_ALLOWED ] && ok "support (no telephony.manage) can't" || bad "support"
[ "$(assign "${U}5" "$A" +15125550601)" = NOT_ALLOWED ] && ok "a read only admin can't" || bad "read only"
[ "$(assign "$MEM" "$A" +15125550601)" = NOT_ALLOWED ] && ok "a business's own owner can't (no platform role)" || bad "member"
[[ "$(session authenticated "select public.zella_admin_number_assign('${U}3', '$A', '+15125550601', null, null, null, 'x')")" == *"permission denied"* ]] && ok "a signed in session can't run it (server only, SEC-7)" || bad "authenticated"
[[ "$(session anon "select public.zella_admin_number_assign('${U}3', '$A', '+15125550601', null, null, null, 'x')")" == *"permission denied"* ]] && ok "signed out callers can't run it" || bad "anon"
[ "$(assign "${U}3" "$A" 5550601)" = INVALID_NUMBER ] && ok "a number without its country code is refused" || bad "invalid"
[ "$(assign "${U}3" ca000000-0000-0000-0000-0000000000ff +15125550601)" = NOT_FOUND ] && ok "an unknown business is NOT_FOUND" || bad "unknown business"
[ "$(assign "${U}3" "$A" +15125550601 null null null "'$(printf 'x%.0s' $(seq 301))'")" = REASON_TOO_LONG ] && ok "a reason over 300 characters is refused" || bad "long reason"
# a blank or one- or two-character reason is refused, as the other privileged number actions refuse it (CodeAnt nitpick
# on #607): the audit row always says why
for r in null "''" "'  '" "'ok'"; do
  [ "$(assign "${U}3" "$A" +15125550601 null null null "$r")" = REASON_REQUIRED ] && [ "$(q "select count(*) from public.business_phone_numbers where e164 = '+15125550601'")" = 0 ] \
    && ok "a reason of $r is refused (REASON_REQUIRED), nothing added" || bad "short reason $r: $(assign "${U}3" "$A" +15125550601 null null null "$r")"
done
# a voice provider number ID over 100 characters or a label over 60 is refused, never cut short: a cut ID would be a
# wrong ID (CodeAnt on #607); nothing is added
V101=$(printf 'v%.0s' $(seq 101)); L61=$(printf 'l%.0s' $(seq 61)); V100=${V101:1}; L60=${L61:1}
[ "$(assign "${U}3" "$A" +15125550620 "'$V101'" "'Desk'")" = PHONE_ID_TOO_LONG ] && [ "$(q "select count(*) from public.business_phone_numbers where e164 = '+15125550620'")" = 0 ] \
  && ok "a voice provider number ID over 100 characters is refused (PHONE_ID_TOO_LONG), nothing added" || bad "long voice ID: $(assign "${U}3" "$A" +15125550620 "'$V101'" "'Desk'")"
[ "$(assign "${U}3" "$A" +15125550620 "'vapi-620'" "'$L61'")" = LABEL_TOO_LONG ] && [ "$(q "select count(*) from public.business_phone_numbers where e164 = '+15125550620'")" = 0 ] \
  && ok "a label over 60 characters is refused (LABEL_TOO_LONG), nothing added" || bad "long label: $(assign "${U}3" "$A" +15125550620 "'vapi-620'" "'$L61'")"
# exactly 100 and 60 characters, with spaces around them, are kept whole (trimmed only); in a transaction rolled back
[ "$("${P[@]}" -c "begin" -c "set local role service_role" -c "select (r -> 'after' ->> 'vapi_phone_number_id') = '$V100' and (r -> 'after' ->> 'label') = '$L60'
      from (select public.zella_admin_number_assign('${U}3', '$A', '+15125550620', '  $V100  ', '  $L60  ', null, 'The business asked') r) s" -c "rollback" 2>&1)" = t ] \
  && [ "$(q "select count(*) from public.business_phone_numbers where e164 = '+15125550620'")" = 0 ] \
  && ok "a 100 character voice ID and a 60 character label are kept whole, trimmed only" || bad "voice ID and label at their limits"
# an edit is held to the same limits: the label is never cut
q "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$A', '+15125550621', 'Short', 'paused')" > /dev/null
E621=$(q "select id from public.business_phone_numbers where e164 = '+15125550621'")
[ "$(assign "${U}3" "$A" +15125550621 null "'$L61'" "'$E621'")" = LABEL_TOO_LONG ] && [ "$(q "select label from public.business_phone_numbers where id = '$E621'")" = Short ] \
  && ok "an edit with a label over 60 characters is refused, the label kept" || bad "long label edit"
q "delete from public.business_phone_numbers where id = '$E621'" > /dev/null

N1=$(assign "${U}3" "$A" "+1 (512) 555-0601" "'vapi-new'" "'Front desk'")
[[ "$N1" =~ ^[0-9a-f-]{36}$ ]] && [ "$(q "select business_id || '/' || e164 || '/' || status || '/' || label from public.business_phone_numbers where id = '$N1'")" = "$A/+15125550601/active/Front desk" ] \
  && ok "a new number is added active to the business, written as +E.164" || bad "new: $N1"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_assigned' and entity_id = '$N1' and business_id = '$A' and user_id = '${U}3'
       and old_data is null and new_data ->> 'e164' = '+15125550601' and new_data ->> 'reason' = 'The business asked'")" = 1 ] && ok "audited once on that business, in the same transaction" || bad "audit new"
# the request's IP address and user agent, passed by the edge, are on the audit row, as the edge's own audit rows have
# them (CodeAnt nitpick on #607); an address that isn't one is left out, never refused
N2=$(srv "select public.zella_admin_number_assign('${U}3', '$A', '+15125550602', null, null, null, 'The business asked', '203.0.113.7', 'Test browser') ->> 'id'")
[[ "$N2" =~ ^[0-9a-f-]{36}$ ]] && [ "$(q "select host(ip_address) || '/' || user_agent from public.audit_logs where action = 'telephony.number_assigned' and entity_id = '$N2'")" = "203.0.113.7/Test browser" ] \
  && ok "the audit row keeps the request's IP address and user agent" || bad "audit origin: $N2 / $(q "select ip_address || '/' || user_agent from public.audit_logs where action = 'telephony.number_assigned' and entity_id = '$N2'" 2>&1)"
N3=$(srv "select public.zella_admin_number_assign('${U}3', '$A', '+15125550603', null, null, null, 'The business asked', 'not an address', 'Test browser') ->> 'id'")
[[ "$N3" =~ ^[0-9a-f-]{36}$ ]] && [ "$(q "select coalesce(host(ip_address), '-') || '/' || user_agent from public.audit_logs where action = 'telephony.number_assigned' and entity_id = '$N3'")" = "-/Test browser" ] \
  && ok "an IP address that isn't one is left out of the audit row, and the number is still added" || bad "bad address: $N3"
q "delete from public.business_phone_numbers where e164 in ('+15125550602', '+15125550603')" > /dev/null
[ "$(assign "${U}3" "$A" +15125550601)" = ALREADY_ASSIGNED ] && ok "a number the business already has is ALREADY_ASSIGNED" || bad "already"
[ "$(assign "${U}3" "$B" +15125550601)" = NUMBER_MOVE_REQUIRED ] && ok "another business's number (by number) needs a number move" || bad "move by e164"
[ "$(assign "${U}3" "$B" +15125550601 null null "'$N1'")" = NUMBER_MOVE_REQUIRED ] && [ "$(q "select business_id from public.business_phone_numbers where id = '$N1'")" = "$A" ] \
  && ok "another business's number (by id) needs a number move, and stays where it is" || bad "move by id"
[ "$(assign "${U}3" "$A" +15125550601 "'vapi-new'" "'Main line'" "'$N1'")" = "$N1" ] && [ "$(q "select label from public.business_phone_numbers where id = '$N1'")" = "Main line" ] \
  && [ "$(q "select old_data ->> 'label' from public.audit_logs where action = 'telephony.number_assigned' and entity_id = '$N1' order by created_at desc, id desc limit 1")" = "Front desk" ] \
  && ok "an edit in its own business is saved and audited with the value before" || bad "edit"
# an edit that leaves the voice provider ID out keeps the saved one (CodeAnt P2 on #607): a label change works
[ "$(assign "${U}3" "$A" +15125550601 null "'Desk'" "'$N1'")" = "$N1" ] \
  && [ "$(q "select label || '/' || vapi_phone_number_id from public.business_phone_numbers where id = '$N1'")" = "Desk/vapi-new" ] \
  && ok "a label edit with the voice provider ID left out keeps the saved ID" || bad "label edit without vapi: $(q "select label || '/' || coalesce(vapi_phone_number_id, 'none') from public.business_phone_numbers where id = '$N1'")"
# an edit that leaves the label out keeps the saved one too, as the voice provider ID (backend review of #607)
[ "$(assign "${U}3" "$A" +15125550601 null null "'$N1'")" = "$N1" ] \
  && [ "$(q "select label || '/' || vapi_phone_number_id from public.business_phone_numbers where id = '$N1'")" = "Desk/vapi-new" ] \
  && ok "an edit that leaves the label out keeps the saved label" || bad "edit without a label: $(q "select coalesce(label, 'none') from public.business_phone_numbers where id = '$N1'")"
q "update public.business_phone_numbers set label = 'Main line' where id = '$N1'" > /dev/null
[ "$(assign "${U}3" "$A" +15125550601 null null "'ca000000-0000-0000-0000-0000000001ff'")" = NOT_FOUND ] && ok "an unknown number id is NOT_FOUND" || bad "unknown number"
# an edit never changes a number's routing identity (owner decision for #263; CodeAnt on #607: changing e164 while a move
# is prepared or approved made it fail STALE): another number, or a different saved voice id, is refused, nothing changes
[ "$(assign "${U}3" "$A" +15125550699 "'vapi-new'" "'Main line'" "'$N1'")" = PHONE_ROUTING_ID_IMMUTABLE ] \
  && [ "$(q "select e164 from public.business_phone_numbers where id = '$N1'")" = "+15125550601" ] && ok "an edit can't change the number itself" || bad "e164 edit"
[ "$(assign "${U}3" "$A" +15125550601 "'vapi-other'" "'Main line'" "'$N1'")" = PHONE_ROUTING_ID_IMMUTABLE ] \
  && [ "$(q "select vapi_phone_number_id from public.business_phone_numbers where id = '$N1'")" = "vapi-new" ] && ok "an edit can't change a saved voice provider ID" || bad "vapi edit"
# a voice line ID that another business released (#266, folded into #263): the refusal passes through with its own code,
# PHONE_ID_RELEASED_ELSEWHERE, never the number's (CodeAnt on #266), and nothing is written
q "insert into public.business_phone_numbers (business_id, e164, vapi_phone_number_id, label, status) values ('$A', '+15125550698', 'vapi-607-rel', 'Old line', 'paused');
   delete from public.business_phone_numbers where e164 = '+15125550698'" > /dev/null
[ "$(assign "${U}3" "$B" +15125550697 "'vapi-607-rel'" "'Main'")" = PHONE_ID_RELEASED_ELSEWHERE ] \
  && [ "$(q "select count(*) from public.business_phone_numbers where e164 = '+15125550697' or vapi_phone_number_id = 'vapi-607-rel'")" = 0 ] \
  && ok "a voice line ID another business released is refused with its own code (PHONE_ID_RELEASED_ELSEWHERE), nothing written" \
  || bad "released voice line ID: $(assign "${U}3" "$B" +15125550697 "'vapi-607-rel'" "'Main'")"
q "update public.businesses set cancelled_at = now() where id = '$C'" > /dev/null
[ "$(assign "${U}3" "$C" +15125550602)" = BUSINESS_CLOSED ] && ok "a cancelled business gets no number" || bad "closed"
q "update public.businesses set cancelled_at = null where id = '$C'" > /dev/null
# a suspended business gets no number either (CodeAnt Major on #607, thread 4847784303): zella_business_for_number never
# routes a suspended business's number, and zella_register_phone_number refuses it the same way (BUSINESS_NOT_AVAILABLE);
# nor is a number it already has edited
q "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$C', '+15125550605', 'Front desk', 'paused');
   update public.businesses set suspended_at = now() where id = '$C'" > /dev/null
[ "$(assign "${U}3" "$C" +15125550606)" = BUSINESS_NOT_AVAILABLE ] && [ "$(q "select count(*) from public.business_phone_numbers where e164 = '+15125550606'")" = 0 ] \
  && ok "a suspended business gets no number (BUSINESS_NOT_AVAILABLE, as registration), nothing written" || bad "suspended: $(assign "${U}3" "$C" +15125550606)"
[ "$(assign "${U}3" "$C" +15125550605 null "'New label'" "(select id from public.business_phone_numbers where e164 = '+15125550605')")" = BUSINESS_NOT_AVAILABLE ] \
  && [ "$(q "select label from public.business_phone_numbers where e164 = '+15125550605'")" = "Front desk" ] \
  && ok "a suspended business's number isn't edited either (BUSINESS_NOT_AVAILABLE)" || bad "suspended edit"
q "update public.businesses set suspended_at = null where id = '$C'; delete from public.business_phone_numbers where e164 = '+15125550605'" > /dev/null
# The business's row is locked before its status is checked (CodeAnt on #607): a cancellation that commits while an
# assign runs must never leave a closed business with a new active number. A cancellation (an update of cancelled_at,
# which takes the row's FOR NO KEY UPDATE lock) is held open; an assign for that business starts and, synchronized on
# the locks, never on timing, is seen in pg_blocking_pids waiting for the cancelling session (within 10 seconds, else
# the check fails); the cancellation then commits, and the assign must refuse with BUSINESS_CLOSED, adding nothing.
CAPP="zr169_cancel_$$_$RANDOM"; AAPP="zr169_assign_$$_$RANDOM"; LA=$(mktemp); CERR=$(mktemp)
fsess "$CAPP" "$CERR" || bad "no fifo for the cancelling session"
CAN_IN=$FS_IN; CAN_OUT=$FS_OUT; CAN_PID_=$FS_PID; CAN_DIR=$FS_DIR
fsend "$CAN_IN" "begin; update public.businesses set cancelled_at = now() where id = '$C'; select 'held';"
cgot=""; read -r -t 30 cgot <&"$CAN_OUT" || true
( PGAPPNAME=$AAPP srv "select public.zella_admin_number_assign('${U}3', '$C', '+15125550604', null, null, null, 'The business asked') ->> 'id'" > "$LA" 2>&1 ) & ax=$!
waited=0
await "exists (select 1 from pg_stat_activity a, pg_stat_activity c where a.datname = current_database() and a.application_name = '$AAPP'
         and c.application_name = '$CAPP' and c.pid = any(pg_blocking_pids(a.pid)))" "the assign never waited for the cancellation" && waited=1
fsend "$CAN_IN" "commit;"; exec {CAN_IN}>&-; wait "$CAN_PID_" 2> /dev/null; exec {CAN_OUT}<&-; rm -rf "$CAN_DIR"; wait "$ax"
[ "$cgot" = held ] && [ "$waited" = 1 ] && [ "$(cat "$LA")" = BUSINESS_CLOSED ] \
  && [ "$(q "select count(*) from public.business_phone_numbers where e164 = '+15125550604'")" = 0 ] \
  && ok "an assign that waits for a cancellation of the business to commit is then refused (BUSINESS_CLOSED), adding nothing" \
  || bad "assign during a cancellation: held '$cgot', waited $waited, answer '$(cat "$LA")', $(q "select count(*) from public.business_phone_numbers where e164 = '+15125550604'") added: $(head -2 "$CERR")"
q "delete from public.business_phone_numbers where e164 = '+15125550604'; update public.businesses set cancelled_at = null where id = '$C'" > /dev/null
rm -f "$LA" "$CERR"
REL=$(srv "select public.zella_number_order_request('${U}3', 'release', '+15125550603', null, null, 'Release test', '$(cat /proc/sys/kernel/random/uuid)') ->> 'id'")
[ "$(assign "${U}3" "$A" +15125550603)" = NUMBER_RELEASE_OPEN ] && ok "a number with an open release order is refused" || bad "release open"
# CodeAnt Major on #607 (sql/zella_admin_number_assign.sql:216): a release request checks that the number isn't one of
# ours without the number's lock, so one made while an assign of that number was still open passed, and both
# committed: the number assigned with an open release order. A release order now takes the number's lock and looks
# again (zella_number_release_order_lock, before insert on number_orders), so it waits for the assign and is refused
# (RELEASE_IN_USE). Synchronized on the lock itself: the assign holds the number's lock (pg_locks) and commits only
# once the release request is seen waiting for that same lock (RACE_TIMEOUT after 10 seconds)
RR="+15125550620"; RAPP="zr169_ra_$ZSFX"; RQAPP="zr169_rq_$ZSFX"; LRA=$(mktemp); LRQ=$(mktemp)
numlk="l.locktype = 'advisory' and l.objsubid = 1 and l.database = (select oid from pg_database where datname = current_database())
    and l.classid = ((hashtextextended('zella_number:' || '$RR', 0) >> 32) & 4294967295)::oid
    and l.objid = (hashtextextended('zella_number:' || '$RR', 0) & 4294967295)::oid"
( PGAPPNAME=$RAPP "${P[@]}" -c "begin" -c "set local role service_role" \
    -c "select public.zella_admin_number_assign('${U}3', '$A', '$RR', null, null, null, 'The business asked') ->> 'id'" -c "reset role" \
    -c "$(loop_until "exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.datname = current_database() and a.application_name = '$RQAPP' and not l.granted and $numlk)" "the release request never waited for the number")" \
    -c "commit" > "$LRA" 2>&1; echo "rc $?" >> "$LRA" ) & ra=$!
RQ=""
await "exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.datname = current_database() and a.application_name = '$RAPP' and l.granted and $numlk)" "the assign never held the number" \
  && RQ=$(PGAPPNAME=$RQAPP srv "select public.zella_number_order_request('${U}3', 'release', '$RR', null, null, 'Release race test', '$(cat /proc/sys/kernel/random/uuid)') ->> 'id'")
wait $ra
grep -qx 'rc 0' "$LRA" && [ "$RQ" = RELEASE_IN_USE ] && [ "$(q "select count(*) from public.business_phone_numbers where e164 = '$RR' and business_id = '$A'")" = 1 ] \
  && [ "$(q "select count(*) from public.number_orders where e164 = '$RR'")" = 0 ] \
  && ok "a release request made while an assign of that number is open waits for it, then is refused (RELEASE_IN_USE): no open release on an assigned number" \
  || bad "release during an assign: assign [$(tr '\n' ' ' < "$LRA")], request [$RQ], assigned $(q "select count(*) from public.business_phone_numbers where e164 = '$RR'"), orders $(q "select count(*) from public.number_orders where e164 = '$RR'")"
# the other order: a release request that holds the number's lock first is waited for by the assign, which then sees
# the open release (NUMBER_RELEASE_OPEN, as before)
q "delete from public.business_phone_numbers where e164 = '$RR'" > /dev/null
( PGAPPNAME=$RQAPP "${P[@]}" -c "begin" -c "set local role service_role" \
    -c "select public.zella_number_order_request('${U}3', 'release', '$RR', null, null, 'Release race test two', '$(cat /proc/sys/kernel/random/uuid)') ->> 'status'" -c "reset role" \
    -c "$(loop_until "exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.datname = current_database() and a.application_name = '$RAPP' and not l.granted and $numlk)" "the assign never waited for the number")" \
    -c "commit" > "$LRQ" 2>&1; echo "rc $?" >> "$LRQ" ) & rq=$!
RA=""
await "exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.datname = current_database() and a.application_name = '$RQAPP' and l.granted and $numlk)" "the release request never held the number" \
  && RA=$(PGAPPNAME=$RAPP assign "${U}3" "$A" "$RR")
wait $rq
grep -qx 'rc 0' "$LRQ" && [ "$RA" = NUMBER_RELEASE_OPEN ] && [ "$(q "select count(*) from public.business_phone_numbers where e164 = '$RR'")" = 0 ] \
  && ok "an assign made while a release request of that number is open waits for it, then is refused (NUMBER_RELEASE_OPEN)" \
  || bad "assign during a release request: request [$(tr '\n' ' ' < "$LRQ")], assign [$RA]"
rm -f "$LRA" "$LRQ"
# CodeAnt Major on #607 (sql/zella_admin_number_assign.sql:262): an update that turns a closed release order back
# into an open one (any later path, or a direct write) takes the number's lock and checks again too, so an assigned
# number never gets an open release order that way either (RELEASE_IN_USE, the order unchanged)
RU="+15125550621"
[ -n "$(assign "${U}3" "$A" "$RU")" ] || bad "fixture: assign $RU"
RO=$(q "insert into public.number_orders (kind, e164, business_id, status, idempotency_key, requested_by, request_reason)
        values ('release', '$RU', '$A', 'cancelled', gen_random_uuid(), '${U}3', 'Closed release test') returning id" | head -1)
[[ "$(q "update public.number_orders set status = 'requested' where id = '$RO'" 2>&1)" == *RELEASE_IN_USE* ]] \
  && [ "$(q "select status from public.number_orders where id = '$RO'")" = cancelled ] \
  && ok "a closed release order of an assigned number can't be reopened by an update (RELEASE_IN_USE)" \
  || bad "reopened release order: $(q "select status from public.number_orders where id = '$RO'")"
q "update public.number_orders set request_reason = 'Closed release test, edited' where id = '$RO'" > /dev/null \
  && ok "an update that leaves a release order closed is not refused" || bad "closed order edit refused"
q "delete from public.number_orders where id = '$RO'; delete from public.business_phone_numbers where e164 = '$RU'" > /dev/null

# the guard: a direct write can't move a number any more
[[ "$(q "update public.business_phone_numbers set business_id = '$B' where id = '$NS'" 2>&1)" == *NUMBER_MOVE_REQUIRED* ]] && [ "$(q "select business_id from public.business_phone_numbers where id = '$NS'")" = "$S" ] \
  && ok "a direct write that moves a number is refused (NUMBER_MOVE_REQUIRED)" || bad "guard"
[[ "$(srv "update public.business_phone_numbers set business_id = '$B' where id = '$NS'")" == NUMBER_MOVE_REQUIRED ]] && ok "also with the server key" || bad "guard service"
q "update public.business_phone_numbers set label = 'Renamed' where id = '$NS'" > /dev/null && ok "other edits are unaffected" || bad "other edit"
# an approved number move still completes after its hold
MV=$(srv "select public.zella_number_move_prepare('${U}3', '$NS', '$B', 'Owner agreed on the phone', now() - interval '1 hour', 'Moving the line') ->> 'id'")
srv "select public.zella_number_move_decide('${U}1', '$MV', true, 'Checked consent')" > /dev/null
[ "$(srv "select public.zella_number_move_complete('${U}1', '$MV')")" = ON_HOLD ] && ok "during its hold, a number move can't complete" || bad "hold"
q "update public.number_moves set hold_until = now() - interval '1 minute' where id = '$MV'" > /dev/null
# with the move approved and its hold over, a direct write by the server key still can't move the number: only
# zella_number_move_complete finishes the move (CodeAnt P1 on #607; #263 refuses a business change by the server key or
# a signed-in session outside a database function, owner decision 6 Dec 2026, ARC-7)
dm=$(srv "update public.business_phone_numbers set business_id = '$B' where id = '$NS'")
[[ "$dm" == *MOVE_REQUIRED* ]] && [ "$(q "select business_id from public.business_phone_numbers where id = '$NS'")" = "$S" ] \
  && [ "$(q "select status from public.number_moves where id = '$MV'")" = approved ] \
  && ok "an approved move after its hold doesn't let the server key move the number directly; the move stays approved" || bad "direct move with an approved move: $dm"
# nor the database owner (postgres, as in the SQL editor), whom #263 lets through (CodeAnt on #607, the file's line 132):
# with the hold over, a direct update moved the number without pausing it or completing and auditing the move. Only
# zella_number_move_complete, which locks the move in its own transaction and moves the number paused, passes; a direct
# update is refused whether or not it pauses the number
NS0=$(q "select business_id || '/' || status from public.business_phone_numbers where id = '$NS'")
for set in "business_id = '$B'" "business_id = '$B', status = 'paused'"; do
  dm=$(q "update public.business_phone_numbers set $set where id = '$NS'" 2>&1)
  [[ "$dm" == *NUMBER_MOVE_REQUIRED* ]] && [ "$(q "select business_id || '/' || status from public.business_phone_numbers where id = '$NS'")" = "$NS0" ] && [ "${NS0%%/*}" = "$S" ] \
    && [ "$(q "select status from public.number_moves where id = '$MV'")" = approved ] \
    && ok "an approved move after its hold doesn't let the database owner move the number directly ($set); the move stays approved" || bad "direct owner move ($set): $dm"
done
[ "$(srv "select public.zella_number_move_complete('${U}1', '$MV') ->> 'status'")" = completed ] && [ "$(q "select business_id || '/' || status from public.business_phone_numbers where id = '$NS'")" = "$B/paused" ] \
  && ok "an approved number move after its hold still moves the number (paused at the new business)" || bad "move completes"
[[ "$(q "update public.business_phone_numbers set business_id = '$S' where id = '$NS'" 2>&1)" == *NUMBER_MOVE_REQUIRED* ]] && ok "a completed move doesn't open the door for another direct move" || bad "after move"
# zella_number_move_complete inside a savepoint (a PL/pgSQL exception block) is refused: its lock on the move's row then
# carries the subtransaction's id, not the transaction's, so the guard's check fails (#607 header; the note above the
# function in sql/zella_number_moves.sql). The move back stays approved; called plainly, it completes.
MV2=$(srv "select public.zella_number_move_prepare('${U}3', '$NS', '$S', 'Owner agreed again', now() - interval '1 hour', 'Moving it back') ->> 'id'")
srv "select public.zella_number_move_decide('${U}2', '$MV2', true, 'Checked consent')" > /dev/null
q "update public.number_moves set hold_until = now() - interval '1 minute' where id = '$MV2'" > /dev/null
sp=$(srv "do \$sp\$ begin begin perform public.zella_number_move_complete('${U}1', '$MV2'); exception when others then raise; end; end \$sp\$")
[[ "$sp" == *NUMBER_MOVE_REQUIRED* ]] && [ "$(q "select status from public.number_moves where id = '$MV2'")" = approved ] \
  && [ "$(q "select business_id from public.business_phone_numbers where id = '$NS'")" = "$B" ] \
  && ok "zella_number_move_complete inside a savepoint is refused (NUMBER_MOVE_REQUIRED), the move stays approved" || bad "complete in a savepoint: '$sp'"
[ "$(srv "select public.zella_number_move_complete('${U}1', '$MV2') ->> 'status'")" = completed ] && [ "$(q "select business_id from public.business_phone_numbers where id = '$NS'")" = "$S" ] \
  && ok "and called plainly, the same move completes" || bad "complete after the savepoint try"

# the per-business lock: A gets a plan with room for exactly one more active number; while one transaction adds it, a
# second add for A waits, then sees the first and is refused at the limit (CodeAnt on #607: the check, not only the wait)
q "with p as (insert into public.plans (name, slug, limits) values ('Test one more line', 'test-one-more-$$',
       jsonb_build_object('phone_numbers', (select count(*) + 1 from public.business_phone_numbers where business_id = '$A' and status = 'active'))) returning id)
   insert into public.subscriptions (business_id, plan_id, status, current_period_start, current_period_end)
   select '$A', id, 'active', now() - interval '1 day', now() + interval '29 days' from p" > /dev/null
# synchronized on the locks, never on timing: the first add holds A's capacity lock and commits only once the second
# add waits for that same lock (pg_locks after pg_stat_clear_snapshot(), this database and run-unique application
# names; RACE_TIMEOUT after 10 seconds). Both sides wait on the exact lock, hashtextextended('zella_phone_capacity:' ||
# A, 0), never on any advisory lock (CodeAnt nitpick on #607): zella_number_assign_guard takes the number's own lock
# before it, so "any advisory lock held" could let the second add start before the first held A's lock, and the second
# could then take A's lock first.
RID="$$_$RANDOM"; XAPP="zr169_x_$RID"; YAPP="zr169_y_$RID"; LX=$(mktemp); LY=$(mktemp)
zclaim_on_exit() { rm -f "$LX" "$LY"; }   # tests/lib/name_claim.sh owns the EXIT trap and runs this at exit
# A's capacity lock, as pg_locks shows a bigint advisory lock: its high and low 32 bits, objsubid 1, in this database
capa="l.locktype = 'advisory' and l.objsubid = 1 and l.database = (select oid from pg_database where datname = current_database())
    and l.classid = ((hashtextextended('zella_phone_capacity:' || '$A', 0) >> 32) & 4294967295)::oid
    and l.objid = (hashtextextended('zella_phone_capacity:' || '$A', 0) & 4294967295)::oid"
ywaits="exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.datname = current_database() and a.application_name = '$YAPP' and not l.granted and $capa)"
xholds() { await "exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid
    where a.datname = current_database() and a.application_name = '$XAPP' and l.granted and $capa)" "the first add never held the capacity lock of A" \
    || { echo "RACE_TIMEOUT: the first add never held A's capacity lock"; return 1; }; }
( PGAPPNAME=$XAPP "${P[@]}" -c "begin" -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15125550610', 'active')" \
    -c "$(loop_until "$ywaits" "the second add never waited")" -c "commit" > "$LX" 2>&1; echo "rc $?" >> "$LX" ) & x=$!
SECOND=""   # set even when the wait times out, so the check below counts a FAIL (set -u)
xholds && SECOND=$(PGAPPNAME=$YAPP q "insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15125550611', 'active')" 2>&1); wait $x
grep -qx 'rc 0' "$LX" && [[ "$SECOND" == *PHONE_NUMBER_LIMIT_REACHED* ]] \
  && [ "$(q "select count(*) from public.business_phone_numbers where business_id = '$A' and e164 in ('+15125550610', '+15125550611')")" = 1 ] \
  && ok "a second active number for the same business waits for the first, then is refused at the plan limit (one added)" || bad "lock: $SECOND / $(tr '\n' ' ' < "$LX")"
q "delete from public.business_phone_numbers where e164 = '+15125550610'" > /dev/null   # room for one more at A again
# another business never waits: the first add for A stays open until C's number is committed; C's add has a lock wait
# limit, so a wait on A's lock would end in a lock timeout (A's add never commits first)
( PGAPPNAME=$XAPP "${P[@]}" -c "begin" -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15125550612', 'active')" \
    -c "$(loop_until "exists (select 1 from public.business_phone_numbers where e164 = '+15125550613')" "the number of the other business never arrived")" -c "rollback" > "$LX" 2>&1; echo "rc $?" >> "$LX" ) & x=$!
OTHER=""
xholds && OTHER=$(PGAPPNAME=$YAPP "${P[@]}" -c "set lock_timeout = '10s'" -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$C', '+15125550613', 'active') returning business_id" 2>&1); wait $x
[ "$OTHER" = "$C" ] && grep -qx 'rc 0' "$LX" && ok "another business never waits (the lock is per business)" || bad "lock other: $OTHER / $(tr '\n' ' ' < "$LX")"

# newest first: with this file applied, #266's rollback refuses (ROLLBACK_DRIFT), its guards kept
rel() { q "select count(*) from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname like 'zella\\_released\\_number\\_%'"; }
R0=$(rel); out=$("${P[@]}" -f "$REPO/sql/rollback/zella_released_number_moves_rollback.sql" 2>&1)
[[ "$out" == *ROLLBACK_DRIFT*zella_admin_number_assign.sql* ]] && [ "$(rel)" = "$R0" ] && [ "$R0" -ge 1 ] && [ "$(mine)" = "true/2" ] \
  && ok "#266's rollback refuses while this file is applied, keeping its guards" || bad "#266 rollback first: $out"
# each trigger is checked before it is dropped: another definition (timing, events or function) or a disabled one stops
# the rollback, changing nothing
TD="select string_agg(tgname || ':' || tgenabled || ':' || md5(pg_get_triggerdef(oid)), ',' order by tgname) from pg_trigger where tgrelid = 'public.business_phone_numbers'::regclass and tgname in ('zella_number_move_guard', 'zella_number_capacity_lock')"
T0=$(q "$TD")
q "drop trigger zella_number_move_guard on public.business_phone_numbers;
   create trigger zella_number_move_guard after update of business_id on public.business_phone_numbers for each row execute function public.zella_number_move_guard_trg()" > /dev/null
T1=$(q "$TD"); [[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT*zella_number_move_guard* ]] && [ "$(q "$TD")" = "$T1" ] && [ "$(mine)" = "true/2" ] \
  && ok "a trigger with other timing stops the rollback, changing nothing" || bad "trigger timing drift"
q "drop trigger zella_number_move_guard on public.business_phone_numbers;
   create trigger zella_number_move_guard before update of business_id, status on public.business_phone_numbers for each row execute function public.zella_number_move_guard_trg()" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT*zella_number_move_guard* ]] && [ "$(mine)" = "true/2" ] && ok "a trigger with other events stops the rollback" || bad "trigger events drift"
q "drop trigger zella_number_move_guard on public.business_phone_numbers;
   create trigger zella_number_move_guard before update of business_id on public.business_phone_numbers for each row execute function public.zella_number_capacity_lock_trg()" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT*zella_number_move_guard* ]] && [ "$(mine)" = "true/2" ] && ok "a trigger calling another function stops the rollback" || bad "trigger function drift"
q "drop trigger zella_number_move_guard on public.business_phone_numbers;
   create trigger zella_number_move_guard before update of business_id on public.business_phone_numbers for each row execute function public.zella_number_move_guard_trg();
   alter table public.business_phone_numbers disable trigger zella_number_capacity_lock" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT*zella_number_capacity_lock* ]] && [ "$(mine)" = "true/2" ] && ok "a disabled trigger stops the rollback" || bad "trigger disabled drift"
q "alter table public.business_phone_numbers enable trigger zella_number_capacity_lock" > /dev/null
[ "$(q "$TD")" = "$T0" ] && ok "with both triggers as made again, nothing else changed" || bad "trigger restore: $(q "$TD")"
during "row exclusive" RowExclusiveLock "${P[@]}" -f "$RB"
timedout && [ "$(mine)" = "true/2" ] && [ "$(q "$TD")" = "$T0" ] \
  && ok "while a write holds business_phone_numbers, the rollback stops with a lock timeout after $took ms (2 to 4 s), changing nothing" \
  || bad "the rollback under a held write lock: exit $arc, $took ms, $(mine): $(grep -m1 -E 'ERROR|lock' <<< "$out")"
ROWS=$(q "select count(*) from public.business_phone_numbers"); AUD=$(q "select count(*) from public.audit_logs where action = 'telephony.number_assigned'")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(mine)" = "false/0" ] && [ "$(rlk)" = "false/0" ] && ok "rollback removes the function and both triggers, and the release order lock" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(mine)" = "false/0" ] && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) from public.business_phone_numbers")" = "$ROWS" ] && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_assigned'")" = "$AUD" ] \
  && ok "rollback keeps every number and audit row" || bad "rollback rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$M1" ] && ok "applies again after the rollback" || bad "re-apply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.$SIG'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(mine)" = "true/2" ] && ok "a changed function stops the rollback, changing nothing" || bad "rollback drift"
finish
