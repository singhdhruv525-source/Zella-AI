#!/bin/bash
# Plan limits read from each business's own saved plan, with or without a subscription, and never "unlimited"
# (sql/zella_plan_limits_closed.sql; SEC-9, BIL-8, TEN-7):
#   team seats (invitations), phone numbers (activation and moving a number to another business) and languages (which
#   ones, not only how many). A business with no saved plan has no plan-based seat or number limit (BIL-8) and is held
#   to English and Spanish (E2); zella_plan_limit_state says so (no_plan, limit null).
# Deploy order (docs/admin/deploy-order.txt): it applies after sql/zella_usage_month.sql (refused on production's own
#   zella_entitlement_allows), and a business without a subscription counts its usage in its own calendar month.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Test databases (the reviews of 10bdb5e5): run-unique names by default, for the database and the template build_live
# keeps (never the shared zlive, which this suite would otherwise copy from while it migrates its own database). The
# names, the isolation check, the claim held for the whole run, the OIDs and the cleanup are tests/lib/name_claim.sh's:
# a database that already exists is refused, a name another run holds is refused, and only what this run made is
# dropped, by its OID (KEEP=1 keeps them); a template passed in ZPG_TEMPLATE that already exists is used, never rebuilt.
ZSFX="$$_$RANDOM"; DB=${ZT_DB:-zplc_run_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zplc_tpl_$ZSFX}
# never the template build_live.sh copies from: this suite migrates its database (CodeAnt on #288)
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_not_template "$DB" || exit 1
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
zclaim_build || { echo "FAIL build"; exit 1; }   # what it made is dropped by its recorded OID
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
e() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_plan_limits_closed.sql"; RB="$REPO/sql/rollback/zella_plan_limits_closed_rollback.sql"
SIGS="'public.zella_entitlement_allows(uuid,text,numeric)','public.zella_phone_capacity_trg()','public.zella_team_capacity_trg()','public.zella_language_plan_info(uuid)','public.zella_language_allowance(uuid)','public.zella_business_language_plan(uuid)'"
fp() { q "select md5(string_agg(md5(pg_get_functiondef(s::regprocedure)), ',' order by s)) || ':' || (select pg_get_triggerdef(oid) from pg_trigger where tgname = 'zella_phone_capacity_trg') || ':' || (to_regprocedure('public.zella_plan_limit_state(uuid)') is not null)
  || ':' || (select coalesce(string_agg(pg_get_triggerdef(oid), ';' order by tgname), '') from pg_trigger where tgname in ('zella_team_capacity_stmt_trg', 'zella_phone_capacity_stmt_trg', 'zella_team_capacity_reopen_trg'))
  || ':' || coalesce((select string_agg(md5(pg_get_functiondef(oid)), ',' order by proname) from pg_proc where proname in ('zella_plan_seats_stmt_trg', 'zella_plan_numbers_stmt_trg')), '') from unnest(array[$SIGS]) s"; }
PROD=$(fp)
out=$("${P[@]}" -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH*zella_usage_month* ]] && [ "$(fp)" = "$PROD" ] \
  && ok "refused before sql/zella_usage_month.sql (production's own zella_entitlement_allows), nothing changed" || bad "applied without usage month: $out"
"${P[@]}" -f "$REPO/sql/zella_usage_month.sql" > /dev/null || { bad "sql/zella_usage_month.sql"; echo "$fails failed"; exit 1; }
ORIG=$(fp)

# apply, again, roll back (exactly what was there), again, apply again
"${P[@]}" -f "$F" > /dev/null && [ "$(fp)" != "$ORIG" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
NEW=$(fp)
[ "$(q "select count(*) from pg_proc where oid in ('public.zella_plan_limit_state(uuid)'::regprocedure, 'public.zella_entitlement_allows(uuid,text,numeric)'::regprocedure)
      and pg_get_functiondef(oid) like '%zella_business_month(p_business_id, now())%' and pg_get_functiondef(oid) not like '%date_trunc(''month'', now())%'")" = 2 ] \
  && ok "the usage shown (zella_plan_limit_state) counts the same month as the limit enforced: the business's own (zella_business_month; CodeAnt on #288)" \
  || bad "zella_plan_limit_state and zella_entitlement_allows count different months"
"${P[@]}" -f "$F" > /dev/null && [ "$(fp)" = "$NEW" ] && ok "applies again (no change)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null && [ "$(fp)" = "$ORIG" ] && ok "rollback restores the six functions and the trigger exactly, and drops the new read and the two per-statement lock triggers" || bad "rollback: $(fp)"
"${P[@]}" -f "$RB" > /dev/null && [ "$(fp)" = "$ORIG" ] && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_plan_limits_closed'")" = 0 ] && ok "rollback clears its archive rows" || bad "archive left"
"${P[@]}" -f "$F" > /dev/null && [ "$(fp)" = "$NEW" ] && ok "applies again after the rollback" || bad "re-apply"

# ---- lock waits (AI-12, the reviews of 10bdb5e5): business_phone_numbers is read on every inbound call
# (zella_business_for_number), so the file and its rollback wait at most 2 seconds (lock_timeout) for a table lock, then
# fail and change nothing, rather than queue behind a busy table and hold every call behind themselves. A holder session
# keeps a lock open in a transaction; the file is seen waiting in pg_locks (after pg_stat_clear_snapshot(), by its
# run-unique application_name), then fails on its lock timeout. Synced on locks, never on sleeps
LKAPP="zplc_lk_$$_$RANDOM"
hold() { # table, lock mode: a holder session keeps it in an open transaction until unhold (fed through a fifo: the
  # claim library keeps the run's one coprocess); seen holding it in pg_locks before this returns
  HW=""; HP=""; HF=$(mktemp -u); mkfifo "$HF" || { HF=""; return 1; }
  PGAPPNAME=${LKAPP}_h "${P[@]}" < "$HF" > /dev/null 2>&1 & HP=$!
  exec {HW}> "$HF"; echo "begin; lock table public.$1 in $2 mode;" >&$HW
  local i; for i in $(seq 1 3000); do
    [ "$(q "select pg_stat_clear_snapshot(); select count(*) > 0 from pg_locks l join pg_stat_activity a on a.pid = l.pid where l.granted and l.relation = 'public.$1'::regclass and a.application_name = '${LKAPP}_h'" | tail -1)" = t ] && return 0
    kill -0 $HP 2> /dev/null || return 1
  done; return 1; }
HW=""; HP=""; HF=""
# safe when hold failed part way (CodeAnt nitpick on 96709d79): under set -u an unset HW used to abort the suite.
# A holder that has died gets nothing (reviewer P3 on #288): a write to a fifo nobody reads raises SIGPIPE, which would
# end the suite (exit 141) before its cleanup. Written only while the holder runs, and from a subshell, so a holder that
# dies between the check and the write ends only that subshell (tests/plan_limits_closed/unhold_test.sh)
unhold() { if [ -n "${HW:-}" ]; then
    if [ -n "${HP:-}" ] && kill -0 "$HP" 2> /dev/null; then ( echo "commit;" >&"$HW" ) 2> /dev/null; fi
    exec {HW}>&-; fi
  [ -z "${HP:-}" ] || wait "$HP" 2> /dev/null; [ -z "${HF:-}" ] || rm -f "$HF"; HW=""; HP=""; HF=""; }
lockrun() { # file: "<milliseconds>|<its first ERROR line>|<t once seen waiting on a lock>"
  local o t0 t1 p w=f i; o=$(mktemp); t0=$(date +%s%N)
  PGAPPNAME=${LKAPP}_f timeout 20 "${P[@]}" -f "$1" > "$o" 2>&1 & p=$!
  for i in $(seq 1 3000); do
    [ "$(q "select pg_stat_clear_snapshot(); select count(*) > 0 from pg_locks l join pg_stat_activity a on a.pid = l.pid where not l.granted and a.application_name = '${LKAPP}_f'" | tail -1)" = t ] && { w=t; break; }
    kill -0 $p 2> /dev/null || break
  done
  wait $p; t1=$(date +%s%N)
  echo "$(( (t1 - t0) / 1000000 ))|$(grep -m1 ERROR "$o")|$w"; rm -f "$o"; }
timed_out() { # lockrun's answer: waited, then failed on its lock timeout after about 2 seconds (not before 1.9, well before 20)
  local ms=${1%%|*} rest=${1#*|}; [[ "${rest##*|}" = t && "$rest" == *"lock timeout"* ]] && [ "$ms" -ge 1900 ] && [ "$ms" -lt 10000 ]; }
"${P[@]}" -f "$RB" > /dev/null && [ "$(fp)" = "$ORIG" ] || bad "lock waits: could not roll back first"
r="no holder"; if hold business_phone_numbers 'row exclusive'; then r=$(lockrun "$F"); else bad "lock waits: no holder on business_phone_numbers"; fi; unhold
timed_out "$r" && [ "$(fp)" = "$ORIG" ] && ok "a busy business_phone_numbers: the file waits, gives up after about 2 s on its lock timeout, changes nothing (${r%%|*} ms)" \
  || bad "file, busy business_phone_numbers: $r; $( [ "$(fp)" = "$ORIG" ] && echo unchanged || echo CHANGED)"
r="no holder"; if hold business_invitations 'row exclusive'; then r=$(lockrun "$F"); else bad "lock waits: no holder on business_invitations"; fi; unhold
timed_out "$r" && [ "$(fp)" = "$ORIG" ] && ok "a busy business_invitations: the file gives up after about 2 s on its lock timeout, changes nothing (${r%%|*} ms)" \
  || bad "file, busy business_invitations: $r; $( [ "$(fp)" = "$ORIG" ] && echo unchanged || echo CHANGED)"
"${P[@]}" -f "$F" > /dev/null && [ "$(fp)" = "$NEW" ] || bad "lock waits: could not apply"
r="no holder"; if hold business_phone_numbers 'row exclusive'; then r=$(lockrun "$RB"); else bad "lock waits: no holder on business_phone_numbers"; fi; unhold
timed_out "$r" && [ "$(fp)" = "$NEW" ] && ok "a busy business_phone_numbers: the rollback gives up after about 2 s on its lock timeout, changes nothing (${r%%|*} ms)" \
  || bad "rollback, busy business_phone_numbers: $r; $( [ "$(fp)" = "$NEW" ] && echo unchanged || echo CHANGED)"
# a call reading the table (access share) never makes a run of the file wait: its triggers are replaced in place
# (create or replace trigger, share row exclusive), never dropped (access exclusive)
r="no holder"; if hold business_phone_numbers 'access share'; then r=$(lockrun "$F"); else bad "lock waits: no reader on business_phone_numbers"; fi; unhold
[[ "$r" == *"||f" ]] && [ "$(fp)" = "$NEW" ] && ok "a call reading business_phone_numbers never makes the file wait: it runs again at once (${r%%|*} ms)" \
  || bad "file, reader on business_phone_numbers: $r"

# businesses (fake): A plan of its own (2 seats, 1 number, Spanish only), NO subscription; B no plan, no subscription;
# C plan of its own (5 seats, 2 numbers, English and Spanish), no subscription; D a shared plan subscription (2 languages)
mk() { q "insert into public.businesses (name, onboarding_status) values ('$1', 'active') returning id" | head -1; }
BA=$(mk 'Limits Alpha'); BB=$(mk 'Limits Beta'); BC=$(mk 'Limits Gamma'); BD=$(mk 'Limits Delta'); BX=$(mk 'Limits Echo')
plan() { q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash)
            values ('$1', 1, 'base', 'monthly', 100, 10, 10, 10, $2, $3, 1, array[$4], 'limits-key-$1', 'h')" > /dev/null; }
plan "$BA" 2 1 "'es'"; plan "$BC" 5 2 "'en','es'"
SH=$(q "insert into public.plans (name, slug, limits) values ('Limits shared', 'limits-shared', '{\"languages\": \"2\", \"team_members\": 3}') returning id" | head -1)
SHB=$(q "insert into public.plans (name, slug, limits) values ('Limits shared bad', 'limits-shared-bad', '{\"languages\": \"lots\"}') returning id" | head -1)
q "insert into public.subscriptions (business_id, plan_id, status, current_period_start, current_period_end) values ('$BD', '$SH', 'active', now() - interval '1 day', now() + interval '29 days'),
   ('$BX', '$SHB', 'active', now() - interval '1 day', now() + interval '29 days')" > /dev/null
[ "$(q "select count(*) from public.subscriptions where business_id in ('$BA','$BB','$BC')")" = 0 ] && ok "A, B and C have no subscription" || bad "setup"
U=c7000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email) select ('${U}' || g)::uuid, 'member' || g || '@limits.test' from generate_series(1, 8) g" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}1','owner','active'),
   ('$BC','${U}2','owner','active'), ('$BC','${U}3','staff','active'), ('$BC','${U}4','staff','active'), ('$BC','${U}5','staff','active')" > /dev/null
inv() { e "insert into public.business_invitations (business_id, email, owner_name, invited_by, role) values ('$1', '$3@limits.test', 'Fake Person', '${U}1', '$2') returning 'ok'"; }

# ---- team seats
# CodeAnt Major on #288 (9 Dec): one statement inviting two people with one seat free is refused, nothing added: each
# row is counted with the rows the same statement added before it
M2=$(e "insert into public.business_invitations (business_id, email, owner_name, invited_by, role) values ('$BA', 'm1@limits.test', 'Fake Person', '${U}1', 'staff'), ('$BA', 'm2@limits.test', 'Fake Person', '${U}1', 'staff') returning 'ok'")
[ "$M2" = TEAM_LIMIT_REACHED ] && [ "$(q "select count(*) from public.business_invitations where email in ('m1@limits.test', 'm2@limits.test')")" = 0 ] \
  && ok "seats: a two-row invitation insert with one seat free is refused (TEAM_LIMIT_REACHED), nothing added" || bad "multi-row seats: [$M2] $(q "select count(*) from public.business_invitations where email in ('m1@limits.test', 'm2@limits.test')")"
q "delete from public.business_invitations where email in ('m1@limits.test', 'm2@limits.test')" > /dev/null
[ "$(inv "$BA" staff s1)" = ok ] && ok "seats: A (2 seats, 1 member) may invite one more, without a subscription" || bad "A first invite: $(inv "$BA" staff s1b)"
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}6','staff','active')" > /dev/null
[ "$(inv "$BA" staff s2)" = TEAM_LIMIT_REACHED ] && ok "seats: A at 2 of 2 is refused with no subscription (was allowed before: fail open)" || bad "A over seats: $(inv "$BA" staff s2)"
[ "$(inv "$BA" owner s3)" = ok ] && ok "seats: an owner invitation is never counted (unchanged)" || bad "owner invite"
# CodeAnt on #688 (limits.js:37), the coordinator's ruling: sending a failed or expired invitation again reopens it
# (pending), and an open invitation holds a seat, so the reopen takes the seat check too (TEAM_LIMIT_REACHED); an
# owner invitation is never counted. R: 1 seat; a staff invitation made while it was free, then failed; the seat is
# then filled by a member
BRS=$(mk 'Limits Resend'); plan "$BRS" 1 1 "'en'"
[ "$(inv "$BRS" staff rs1)" = ok ] && [ "$(inv "$BRS" owner rs2)" = ok ] || bad "(set up) resend invitations"
q "update public.business_invitations set status = 'failed' where email in ('rs1@limits.test', 'rs2@limits.test');
   insert into public.business_members (business_id, user_id, role, status) values ('$BRS','${U}7','staff','active')" > /dev/null
reopen() { e "update public.business_invitations set status = 'pending' where email = '$1@limits.test' returning 'ok'"; }
[ "$(reopen rs1)" = TEAM_LIMIT_REACHED ] && [ "$(q "select status from public.business_invitations where email = 'rs1@limits.test'")" = failed ] \
  && ok "seats: sending a failed staff invitation again while every seat is taken is refused (TEAM_LIMIT_REACHED), nothing changed" || bad "resend over seats: $(q "select status from public.business_invitations where email = 'rs1@limits.test'")"
q "update public.business_invitations set status = 'expired' where email = 'rs1@limits.test'" > /dev/null
[ "$(e "update public.business_invitations set status = 'sent' where email = 'rs1@limits.test' returning 'ok'")" = TEAM_LIMIT_REACHED ] \
  && ok "seats: nor an expired one (to sent)" || bad "expired reopen over seats"
[ "$(reopen rs2)" = ok ] && ok "seats: an owner invitation sent again is never counted" || bad "owner reopen"
q "delete from public.business_members where business_id = '$BRS' and user_id = '${U}7'" > /dev/null
[ "$(reopen rs1)" = ok ] && ok "seats: with the seat free again, it is sent again" || bad "reopen with a free seat"
[ "$(inv "$BB" staff s4)" = ok ] && ok "seats: B with no saved plan can still add a seat (BIL-8: no plan-based limit)" || bad "B no plan: $(inv "$BB" staff s4)"
[ "$(inv "$BC" staff s5)" = ok ] && ok "cross-tenant: C (5 seats, 4 members) isn't counted with A's members" || bad "C invite: $(inv "$BC" staff s5)"
[ "$(inv "$BD" staff s6)" = ok ] && ok "seats: a shared plan subscription keeps its shared plan's limit" || bad "D invite: $(inv "$BD" staff s6)"
[ "$(inv "$BX" staff s7)" = ok ] && ok "seats: a shared plan without a seats value sets no limit (as before)" || bad "X invite: $(inv "$BX" staff s7)"

# ---- concurrent adds (CodeAnt on #288): two adds at the same moment for the last seat or number. The first holds its
# insert open (a gate: until told to go on) while the second arrives; the second must wait for it (seen waiting on a lock in pg_locks,
# never on timing) and then be refused, so the business never ends above its saved plan's limit
RID="zplc_$$_$RANDOM"
waiting() { # application_name: t once that session waits on a lock it was not granted, in this database
  local i; for i in $(seq 1 100); do
    [ "$(q "select pg_stat_clear_snapshot(); select count(*) > 0 from pg_locks l join pg_stat_activity a on a.pid = l.pid
           where not l.granted and a.datname = current_database() and a.application_name = '$1'" | tail -1)" = t ] && { echo t; return; }
    sleep 0.1; done; echo f; }
# A holder keeps its transaction open until it is told to go on (CodeAnt nitpick on #288: a timer, pg_sleep, could end
# before a slow poll saw the waiter): its statements are fed through a fifo, then it waits, idle in its transaction,
# until gate_go sends the rest and the commit. One gate at a time
GW=""; GP=""; GF=""
gate_open() { # application_name, output file, statements run in the open transaction
  GF=$(mktemp -u); mkfifo "$GF" || { GF=""; return 1; }
  PGAPPNAME=$1 "${P[@]}" < "$GF" > "$2" 2>&1 & GP=$!
  exec {GW}> "$GF"; ( printf 'begin;\n%s;\n' "$3" >&"$GW" ) 2> /dev/null; }
gate_go() { # statements to run before the commit (may be empty); the holder's exit status
  local rc=0; [ -n "${GW:-}" ] || return 1
  if [ -n "${GP:-}" ] && kill -0 "$GP" 2> /dev/null; then ( printf '%s\ncommit;\n' "${1:+$1;}" >&"$GW" ) 2> /dev/null; fi
  exec {GW}>&-; wait "$GP" 2> /dev/null || rc=$?; rm -f "$GF"; GW=""; GP=""; GF=""; return $rc; }
holding() { # application_name: t once that session has run its statements and waits, idle in its transaction
  local i; for i in $(seq 1 100); do
    [ "$(q "select pg_stat_clear_snapshot(); select count(*) > 0 from pg_stat_activity where datname = current_database() and application_name = '$1' and state = 'idle in transaction'" | tail -1)" = t ] && { echo t; return; }
    sleep 0.1; done; echo f; }
race() { # label, first statement, second statement, refusal code, count query, limit
  local o1 o2 w s; o1=$(mktemp); o2=$(mktemp)
  gate_open "${RID}_$1_a" "$o1" "$2"
  s=$(holding "${RID}_$1_a")
  PGAPPNAME="${RID}_$1_b" "${P[@]}" -c "$3" > "$o2" 2>&1 & local p2=$!
  w=$(waiting "${RID}_$1_b"); gate_go; wait $p2
  local got; got=$(sed -nE 's/^.*ERROR: +([A-Z_]+).*/\1/p' "$o2" | head -1); rm -f "$o1" "$o2"
  [ "$s" = t ] && [ "$w" = t ] && [ "$got" = "$4" ] && [ "$(q "$5")" -le "$6" ] \
    && ok "$1: two adds at the same moment for the last one: the second waits for the first (seen in pg_locks) and is refused ($4); $(q "$5") of $6 used" \
    || bad "$1 race: first in its insert $s, second waited $w, second got [${got:-ok}], used $(q "$5") of $6"
}
BR=$(mk 'Limits Race'); plan "$BR" 2 1 "'en'"
q "insert into public.business_members (business_id, user_id, role, status) values ('$BR','${U}7','owner','active')" > /dev/null
race seats "insert into public.business_invitations (business_id, email, owner_name, invited_by, role) values ('$BR', 'r1@limits.test', 'Fake Person', '${U}1', 'staff')" \
     "insert into public.business_invitations (business_id, email, owner_name, invited_by, role) values ('$BR', 'r2@limits.test', 'Fake Person', '${U}1', 'staff')" \
     TEAM_LIMIT_REACHED "select (public.zella_usage_counts('$BR', m.month_start, m.month_end) ->> 'team_members') from public.zella_business_month('$BR', now()) m" 2
race numbers "insert into public.business_phone_numbers (business_id, e164, status) values ('$BR', '+15555550181', 'active')" \
     "insert into public.business_phone_numbers (business_id, e164, status) values ('$BR', '+15555550182', 'active')" \
     PHONE_NUMBER_LIMIT_REACHED "select count(*) from public.business_phone_numbers where business_id = '$BR' and status = 'active'" 1

# ---- two bulk adds across the same two businesses, rows in opposite order (CodeAnt nitpick on #288): each row's
# trigger locks its business as the row is reached, so without one lock per statement the second statement could hold
# Y while waiting for X, and the first hold X while waiting for Y: PostgreSQL then aborts one with a deadlock. Synced on
# locks, never on timing: a holder session takes X's business lock and holds it until told to go on; the X-first statement is seen waiting,
# then the Y-first one is seen waiting, and only then does the holder end. Both must finish (no plan: no limit).
BL1=$(mk 'Limits Bulk One'); BL2=$(mk 'Limits Bulk Two')
bulk() { # label, lock name, the X-first statement, the Y-first statement, count query, count expected
  local o1 o2 oh w1 w2 hs; o1=$(mktemp); o2=$(mktemp); oh=$(mktemp)
  gate_open "${RID}_$1_h" "$oh" "select pg_advisory_xact_lock(hashtextextended('$2|$BL1', 0))"
  hs=$(holding "${RID}_$1_h")
  PGAPPNAME="${RID}_$1_x" "${P[@]}" -c "begin" -c "$3" -c "commit" > "$o1" 2>&1 & local p1=$!
  w1=$(waiting "${RID}_$1_x")
  PGAPPNAME="${RID}_$1_y" "${P[@]}" -c "begin" -c "$4" -c "commit" > "$o2" 2>&1 & local p2=$!
  w2=$(waiting "${RID}_$1_y")
  # both were seen waiting while the holder still held X's lock
  local held; held=$(q "select pg_stat_clear_snapshot(); select count(*) from pg_stat_activity where datname = current_database() and application_name = '${RID}_$1_h' and state = 'idle in transaction'" | tail -1)
  gate_go; wait $p1; local r1=$?; wait $p2; local r2=$?
  local err; err=$(grep -h -m1 ERROR "$o1" "$o2" | head -1); rm -f "$o1" "$o2" "$oh"
  [ "$hs" = t ] && [ "$w1" = t ] && [ "$w2" = t ] && [ "$held" = 1 ] && [ $r1 = 0 ] && [ $r2 = 0 ] && [ -z "$err" ] && [ "$(q "$5")" = "$6" ] \
    && ok "$1: two bulk adds across the same two businesses in opposite row order both finish, no deadlock ($(q "$5") added)" \
    || bad "$1 bulk: holder $hs, X-first waited $w1, Y-first waited $w2, still held $held, exits $r1/$r2, error [${err}], added $(q "$5") of $6"
}
bulk seats zella_plan_seats \
  "insert into public.business_invitations (business_id, email, owner_name, invited_by, role) values ('$BL1', 'b1@limits.test', 'Fake Person', '${U}1', 'staff'), ('$BL2', 'b2@limits.test', 'Fake Person', '${U}1', 'staff')" \
  "insert into public.business_invitations (business_id, email, owner_name, invited_by, role) values ('$BL2', 'b3@limits.test', 'Fake Person', '${U}1', 'staff'), ('$BL1', 'b4@limits.test', 'Fake Person', '${U}1', 'staff')" \
  "select count(*) from public.business_invitations where business_id in ('$BL1', '$BL2')" 4
bulk numbers zella_plan_numbers \
  "insert into public.business_phone_numbers (business_id, e164, status) values ('$BL1', '+15555550191', 'active'), ('$BL2', '+15555550192', 'active')" \
  "insert into public.business_phone_numbers (business_id, e164, status) values ('$BL2', '+15555550193', 'active'), ('$BL1', '+15555550194', 'active')" \
  "select count(*) from public.business_phone_numbers where business_id in ('$BL1', '$BL2') and status = 'active'" 4

# ---- an invitation and a number add in one transaction, against the same in the opposite order (CodeAnt on #288,
# sql/zella_plan_limits_closed.sql:269): with a lock per table, X holds the seats lock and waits for the numbers lock
# while Y holds the numbers lock and waits for the seats one, and PostgreSQL aborts one with a deadlock. Both statement
# triggers take the one lock (zella_plan_adds), so Y waits at its first add until X commits, and both finish. Synced on
# the sessions' state: X holds its transaction open between its two adds until told to go on; Y is seen waiting before X goes on (no plan: no limit)
BCX=$(mk 'Limits Cross')
cross() {
  local ox oy xs w; ox=$(mktemp); oy=$(mktemp)
  gate_open "${RID}_cross_x" "$ox" "insert into public.business_invitations (business_id, email, owner_name, invited_by, role) values ('$BCX', 'x1@limits.test', 'Fake Person', '${U}1', 'staff')"
  xs=$(holding "${RID}_cross_x")
  PGAPPNAME="${RID}_cross_y" "${P[@]}" -c "begin" \
    -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$BCX', '+15555550172', 'active')" \
    -c "insert into public.business_invitations (business_id, email, owner_name, invited_by, role) values ('$BCX', 'y1@limits.test', 'Fake Person', '${U}1', 'staff')" -c "commit" > "$oy" 2>&1 & local py=$!
  w=$(waiting "${RID}_cross_y")
  gate_go "insert into public.business_phone_numbers (business_id, e164, status) values ('$BCX', '+15555550171', 'active')"; local rx=$?; wait $py; local ry=$?
  local err; err=$(grep -h -m1 ERROR "$ox" "$oy" | head -1); rm -f "$ox" "$oy"
  local n; n=$(q "select (select count(*) from public.business_invitations where business_id = '$BCX') + (select count(*) from public.business_phone_numbers where business_id = '$BCX' and status = 'active')")
  [ "$xs" = t ] && [ "$w" = t ] && [ $rx = 0 ] && [ $ry = 0 ] && [ -z "$err" ] && [ "$n" = 4 ] \
    && ok "an invitation then a number, against a number then an invitation: the second waits, both finish, no deadlock ($n added)" \
    || bad "cross: X between its adds $xs, Y waited $w, exits $rx/$ry, error [${err}], added $n of 4"
}
cross

# ---- a reopened invitation and a number add, against the same in the opposite order (the coordinator's ruling on
# #688's thread): the reopen's seat check takes the one lock first (zella_plan_adds), as an insert does, so the second
# waits at its first add until the first commits, and both finish, no deadlock. X reopens then adds a number; Y adds a
# number then reopens (no plan: no limit). Synced on the sessions' state
BRX=$(mk 'Limits Reopen Cross')
q "insert into public.business_invitations (business_id, email, owner_name, invited_by, role, status) values
   ('$BRX', 'rx1@limits.test', 'Fake Person', '${U}1', 'staff', 'pending'), ('$BRX', 'ry1@limits.test', 'Fake Person', '${U}1', 'staff', 'pending');
   update public.business_invitations set status = 'failed' where business_id = '$BRX'" > /dev/null
rcross() {
  local ox oy xs w; ox=$(mktemp); oy=$(mktemp)
  gate_open "${RID}_rcross_x" "$ox" "update public.business_invitations set status = 'pending' where email = 'rx1@limits.test'"
  xs=$(holding "${RID}_rcross_x")
  PGAPPNAME="${RID}_rcross_y" "${P[@]}" -c "begin" \
    -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$BRX', '+15555550175', 'active')" \
    -c "update public.business_invitations set status = 'pending' where email = 'ry1@limits.test'" -c "commit" > "$oy" 2>&1 & local py=$!
  w=$(waiting "${RID}_rcross_y")
  gate_go "insert into public.business_phone_numbers (business_id, e164, status) values ('$BRX', '+15555550176', 'active')"; local rx=$?; wait $py; local ry=$?
  local err; err=$(grep -h -m1 ERROR "$ox" "$oy" | head -1); rm -f "$ox" "$oy"
  local n; n=$(q "select (select count(*) from public.business_invitations where business_id = '$BRX' and status = 'pending') + (select count(*) from public.business_phone_numbers where business_id = '$BRX' and status = 'active')")
  [ "$xs" = t ] && [ "$w" = t ] && [ $rx = 0 ] && [ $ry = 0 ] && [ -z "$err" ] && [ "$n" = 4 ] \
    && ok "a reopened invitation then a number, against a number then a reopened invitation: the second waits, both finish, no deadlock ($n done)" \
    || bad "reopen cross: X between its two $xs, Y waited $w, exits $rx/$ry, error [${err}], done $n of 4"
}
rcross

# ---- phone numbers
num() { e "insert into public.business_phone_numbers (business_id, e164, status) values ('$1', '$2', '$3') returning 'ok'"; }
[ "$(num "$BA" +15555550101 active)" = ok ] && ok "numbers: A's first active number" || bad "A first number: $(num "$BA" +15555550191 active)"
[ "$(num "$BA" +15555550102 active)" = PHONE_NUMBER_LIMIT_REACHED ] && ok "numbers: A's second active number is refused with no subscription" || bad "A second number: $(num "$BA" +15555550102 active)"
[ "$(num "$BA" +15555550103 paused)" = ok ] && ok "numbers: a paused number isn't counted" || bad "inactive number"
[ "$(e "update public.business_phone_numbers set status = 'active' where e164 = '+15555550103' returning 'ok'")" = PHONE_NUMBER_LIMIT_REACHED ] && ok "numbers: activating it is refused" || bad "activate over limit"
[ "$(num "$BB" +15555550104 active)" = ok ] && ok "numbers: B with no saved plan can still add a number (BIL-8)" || bad "B number: $(num "$BB" +15555550104 active)"
[ "$(num "$BC" +15555550105 active)" = ok ] && [ "$(num "$BC" +15555550106 active)" = ok ] && ok "numbers: C has two of its own" || bad "C numbers"
[ "$(e "update public.business_phone_numbers set business_id = '$BC' where e164 = '+15555550101' returning 'ok'")" = PHONE_NUMBER_LIMIT_REACHED ] \
  && ok "cross-tenant: moving A's active number to C (at its limit) is refused (was a bypass)" || bad "move number: $(e "update public.business_phone_numbers set business_id = '$BC' where e164 = '+15555550101' returning 'ok'")"
[ "$(q "select business_id from public.business_phone_numbers where e164 = '+15555550101'")" = "$BA" ] && ok "the refused move changed nothing" || bad "move changed"
[ "$(e "update public.business_phone_numbers set label = 'Front desk' where e164 = '+15555550101' returning 'ok'")" = ok ] && ok "numbers: editing a label is never refused" || bad "label edit"

# ---- usage month (sql/zella_usage_month.sql): A has no subscription, so its usage counts in its own calendar month
# (Los Angeles), not the server's. 10 minutes recorded at a time inside the server's month but outside A's month
q "update public.businesses set timezone = 'America/Los_Angeles' where id = '$BA'" > /dev/null
# one call, so the record's time and the check read the same now() (the transaction's start): Los Angeles's midnight
# passing between two calls can't move A's month under the test (CodeAnt nitpick on #288)
[ "$(q "insert into public.usage_records (business_id, usage_type, quantity, unit, period_start, period_end, occurred_at, status, provider_call_id, duration_seconds, billable_seconds, policy)
   select '$BA', 'ai_call', 10, 'minutes', t, t, t, 'recorded', 'test-call-1', 600, 600, '{}' from (
     select case when u0 < m.month_start then u0 else m.month_end end as t
       from public.zella_business_month('$BA', now()) m, (select date_trunc('month', now() at time zone 'UTC') at time zone 'UTC' as u0) x) y;
   select public.zella_entitlement_allows('$BA', 'voice_minutes', 1)")" = t ] \
  && ok "usage month: minutes outside A's own month are not counted against its plan (10 of 10 would refuse one more)" || bad "usage month: $(q "select public.zella_usage_counts('$BA', m.month_start, m.month_end) from public.zella_business_month('$BA', now()) m")"
# one call, so the record and the check read the same now() (the transaction's start): never a month apart
[ "$(q "insert into public.usage_records (business_id, usage_type, quantity, unit, period_start, period_end, occurred_at, status, provider_call_id, duration_seconds, billable_seconds, policy)
   values ('$BA', 'ai_call', 10, 'minutes', now(), now(), now(), 'recorded', 'test-call-2', 600, 600, '{}');
   select public.zella_entitlement_allows('$BA', 'voice_minutes', 1)")" = f ] && ok "usage month: 10 minutes inside it reach the plan's 10 (fails closed past it)" || bad "usage month: in-month usage not counted"

# ---- languages: which ones, not only how many
ref() { q "select coalesce(public.zella_language_plan_refusal('$1', '$2', $3), 'ok')"; }
[ "$(ref "$BA" es "'{}'")" = ok ] && [ "$(ref "$BA" en-US "'{}'")" = PLAN_LANGUAGES ] && ok "languages: A (Spanish only, no subscription) may use Spanish, not English" || bad "A languages: $(ref "$BA" en-US "'{}'")"
[ "$(ref "$BC" en-US "'{es}'")" = ok ] && [ "$(ref "$BC" hi "'{}'")" = PLAN_LANGUAGES ] && ok "languages: C (English and Spanish) can't use Hindi, though it is one language" || bad "C hindi: $(ref "$BC" hi "'{}'")"
[ "$(ref "$BB" es "'{en-US}'")" = ok ] && [ "$(ref "$BB" fr "'{}'")" = PLAN_LANGUAGES ] && ok "languages: B (no plan) is held to English and Spanish (E2), never any language" || bad "B languages: $(ref "$BB" fr "'{}'")"
[ "$(ref "$BD" en-US "'{es}'")" = ok ] && [ "$(ref "$BD" hi "'{}'")" = PLAN_LANGUAGES ] && ok "languages: a shared plan allowing 2 still means English and Spanish only" || bad "D hindi: $(ref "$BD" hi "'{}'")"
[ "$(ref "$BX" es "'{}'")" = PLAN_LANGUAGES ] && [ "$(ref "$BX" en-US "'{}'")" = ok ] && ok "languages: a shared plan with an unreadable value is English only (fails closed)" || bad "X bad value: $(ref "$BX" es "'{}'")"
[ "$(q "select public.zella_language_allowance('$BA')")/$(q "select public.zella_language_allowance('$BB')")/$(q "select public.zella_language_allowance('$BC')")" = 1/2/2 ] \
  && ok "allowance without a subscription: A 1, B 2 (E2), C 2 (never null, which meant unlimited)" || bad "allowance: $(q "select public.zella_language_allowance('$BA')")/$(q "select public.zella_language_allowance('$BB')")"
q "insert into public.business_languages (business_id, primary_language, extra_languages) values ('$BA', 'es', '{en-US}'), ('$BC', 'en-US', '{hi,es}')" > /dev/null
[ "$(q "select public.zella_business_language_plan('$BA') ->> 'languages'")" = '["Spanish"]' ] && ok "at call time A speaks only the plan's Spanish (English stored earlier is dropped)" || bad "A call languages: $(q "select public.zella_business_language_plan('$BA')")"
[ "$(q "select public.zella_business_language_plan('$BC') ->> 'languages'")" = '["English (US)", "Spanish"]' ] && ok "at call time C drops Hindi, keeps Spanish" || bad "C call languages: $(q "select public.zella_business_language_plan('$BC') ->> 'languages'")"
[ "$("${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub','${U}2','role','authenticated')::text, true); set local role authenticated; select public.zella_language_allowance('$BA'); commit;" 2>&1 | grep -c NOT_ALLOWED)" = 1 ] \
  && ok "cross-tenant: C's owner can't read A's allowance (NOT_ALLOWED, unchanged)" || bad "allowance cross-tenant"

# ---- what is enforced, visible to screens (never a number that isn't enforced)
st() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub','$1','role','authenticated')::text, true); set local role authenticated; select public.zella_plan_limit_state('$2'); commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep . | head -1; }
SA=$(st "${U}1" "$BA"); SB=$(q "select public.zella_plan_limit_state('$BB')" 2>&1 | head -1)
[ "$(echo "$SA" | jq -c '[.status, .plan_version, .team_seats.limit, .phone_numbers.limit, .languages.allowed]')" = '["plan",1,2,1,["es"]]' ] && ok "limit state: A shows its own plan's limits" || bad "A state: $SA"
SB=$(st "${U}1" "$BB" 2>/dev/null); [ "$SB" = NOT_ALLOWED ] && ok "cross-tenant: A's owner can't read B's limit state" || bad "B state cross-tenant: $SB"
q "insert into public.business_members (business_id, user_id, role, status) values ('$BB','${U}7','owner','active')" > /dev/null
SB=$(st "${U}7" "$BB")
[ "$(echo "$SB" | jq -c '[.status, .team_seats.limit, .phone_numbers.limit, .languages.limit, .languages.allowed]')" = '["no_plan",null,null,2,["en","es"]]' ] && ok "limit state: B says no_plan with limit null (no number shown), languages English and Spanish" || bad "B state: $SB"
[ "$(st "${U}8" "$BA")" = NOT_ALLOWED ] && ok "limit state: a signed in stranger is refused" || bad "stranger state"

# ---- trigger drift (CodeAnt on #288, 092efeb8): the rollback checks each trigger it drops or replaces (its definition
# and its enabled state) before anything changes; a trigger changed or disabled since the file is ROLLBACK_DRIFT,
# never dropped quietly
TRG="'zella_team_capacity_stmt_trg','zella_phone_capacity_stmt_trg','zella_phone_capacity_trg','zella_team_capacity_reopen_trg'"
tgs() { q "select string_agg(tgname || ':' || tgenabled || ':' || md5(pg_get_triggerdef(oid)), ',' order by tgname) from pg_trigger where tgname in ($TRG)"; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$NEW" ] || bad "(set up) applied before the trigger drift checks: $(fp)"
TG1=$(tgs)
tdrift() { # label, statement making the drift, statement undoing it
  q "$2" > /dev/null || { bad "$1: set up"; return; }
  local before; before="$(fp)|$(tgs)"
  local out; out=$("${P[@]}" -f "$RB" 2>&1)
  [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(fp)|$(tgs)" = "$before" ] \
    && ok "rollback refuses $1 (ROLLBACK_DRIFT), changing nothing" || bad "trigger drift, $1: $(grep -m1 ERROR <<< "$out") $( [ "$(fp)|$(tgs)" = "$before" ] && echo unchanged || echo CHANGED)"
  q "$3" > /dev/null; [ "$(tgs)" = "$TG1" ] || bad "$1: not undone: $(tgs)"; }
tdrift "a disabled seat statement trigger" "alter table public.business_invitations disable trigger zella_team_capacity_stmt_trg" \
  "alter table public.business_invitations enable trigger zella_team_capacity_stmt_trg"
tdrift "a number statement trigger set to replica only" "alter table public.business_phone_numbers enable replica trigger zella_phone_capacity_stmt_trg" \
  "alter table public.business_phone_numbers enable trigger zella_phone_capacity_stmt_trg"
tdrift "a disabled reopen trigger (an invitation sent again)" "alter table public.business_invitations disable trigger zella_team_capacity_reopen_trg" \
  "alter table public.business_invitations enable trigger zella_team_capacity_reopen_trg"
tdrift "a changed reopen trigger" "create or replace trigger zella_team_capacity_reopen_trg before update of status on public.business_invitations for each row when (new.status = 'pending') execute function public.zella_team_capacity_trg()" \
  "create or replace trigger zella_team_capacity_reopen_trg before update of status on public.business_invitations for each row when (old.status not in ('pending', 'sent') and new.status in ('pending', 'sent') and new.role <> 'owner') execute function public.zella_team_capacity_trg()"
tdrift "a disabled number row trigger" "alter table public.business_phone_numbers disable trigger zella_phone_capacity_trg" \
  "alter table public.business_phone_numbers enable trigger zella_phone_capacity_trg"
tdrift "a changed seat statement trigger" "create or replace trigger zella_team_capacity_stmt_trg before insert or update on public.business_invitations for each statement execute function public.zella_plan_seats_stmt_trg()" \
  "create or replace trigger zella_team_capacity_stmt_trg before insert on public.business_invitations for each statement execute function public.zella_plan_seats_stmt_trg()"
tdrift "a changed number row trigger" "create or replace trigger zella_phone_capacity_trg before insert on public.business_phone_numbers for each row execute function public.zella_phone_capacity_trg()" \
  "create or replace trigger zella_phone_capacity_trg before insert or update of status, business_id on public.business_phone_numbers for each row execute function public.zella_phone_capacity_trg()"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$ORIG" ] && ok "with the triggers as the file made them, the rollback still runs" || bad "rollback after trigger checks: $(fp)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$NEW" ] || bad "(set up) applied again after the trigger drift checks"
# ---- drift
q "create or replace function public.zella_phone_capacity_trg() returns trigger language plpgsql as \$\$ begin return new; end \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && ok "rollback refuses a changed function (ROLLBACK_DRIFT)" || bad "rollback drift"
echo "$fails failed"; ZCLAIM_STATUS=$([ $fails -eq 0 ] && echo 0 || echo 1); exit "$ZCLAIM_STATUS"
