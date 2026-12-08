#!/usr/bin/env bash
# The failed payment stop, part R12e (#169 rebuild, docs/admin/PR169_REBUILD_PLAN.md section 5; D-63, D-112, D-123,
# D-125; #169 Q1), sql/zella_payment_stop_notice.sql: when a business is stopped for a failed plan payment and
# payment_stop_live is on, each of its active owners and admins gets one urgent notification (in the app, and by the
# existing email and text alerts), once per stop. While the switch is off only a dry run is recorded (ARC-8).
# Checks: before (nothing); refuses repeatable read; applies, twice; the job is created switched off and a re-run keeps
# the owner's choice; server only (signed in, signed out); while off: a dry run, no notification; while on: one
# notification for each active owner and admin, none for staff, a suspended owner or the whole business, the owner's
# says Pay now and the admin's says an owner pays, no amounts, the urgent text alert follows the person's setting, a
# staff member can't read them; never twice; batch limit; another business untouched; a new failure is a new notice;
# rollback (keeps the records), twice, applies again, without pg_cron; drift refused both ways.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Run-unique database and template names, claimed for the whole run; only what the run made is dropped, by its OID.
DB=${DB:-zr13_paynotice_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr13_paynotice_tpl_$$_$RANDOM}
# Test database names claimed for the whole run (handoff rule 8). Inline copy of #740's tests/lib/name_claim.sh (not
# merged yet; switch to ". tests/lib/name_claim.sh" once it is): the isolation check first; the database and template
# names claimed with a session advisory lock whether or not they exist; a failed lookup refuses; the OIDs recorded
# after every build, a failed one included; only what this run made is dropped, by its OID; a failed drop or fingerprint
# fails the run. ZELLA_NAME_CLAIMED and ZELLA_NAME_CLAIM_PID are exported for tests/lib/build_live.sh.
ZCLAIM_REPO=$REPO
. "$ZCLAIM_REPO/tests/lib/isolated_guard.sh"
ZCLAIM_READY=0; ZCLAIM_DB=""; ZCLAIM_TPL=""; ZCLAIM_TPL_NEW=0; ZCLAIM_DB_OID=""; ZCLAIM_TPL_OID=""; ZCLAIM_BACKEND=""; ZCLAIM_STATUS=""
ZCLAIM_FAILS=""; ZCLAIM_ERR=/dev/null   # made by zclaim_init
# the claims a session (pid) holds among the given quoted names: one row per name held, as tests/lib/build_live.sh checks
zclaim_held_sql() { local pid=$1; shift; local IFS=,
  echo "select v.n from (values ($(printf '%s' "$*" | sed 's/,/), (/g'))) v(n) cross join lateral (select hashtextextended('zella_test_db:' || v.n, 0) k) x
    join pg_locks l on l.locktype = 'advisory' and l.granted and l.pid = $pid and l.objsubid = 1
     and l.classid = ((x.k >> 32) & 4294967295)::oid and l.objid = (x.k & 4294967295)::oid"; }
zclaim_psql() { psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres "$@"; }
zclaim_fail() { [ -z "$ZCLAIM_FAILS" ] || echo "$*" >> "$ZCLAIM_FAILS"; echo "FAIL $*"; }
zclaim_oid() { zclaim_psql -c "select oid from pg_database where datname = '$1'"; }   # fails when the lookup failed
zclaim_ask() {   # one statement on the claim session; prints its one-line answer, or fails when the session didn't answer
  local got=""
  { echo "$1" >&"${ZCLAIM_LK[1]}"; } 2> /dev/null || return 1
  read -r -t 10 got <&"${ZCLAIM_LK[0]}" 2> /dev/null || return 1
  printf '%s' "$got"; }
zclaim_alive() {   # the claim session answers and still holds both names
  [ -n "$ZCLAIM_BACKEND" ] && kill -0 "$ZCLAIM_LK_PID" 2> /dev/null || return 1
  [ "$(zclaim_ask "select count(*) from ($(zclaim_held_sql "pg_backend_pid()" "'$ZCLAIM_DB'" "'$ZCLAIM_TPL'")) h;")" = 2 ]
}
zclaim_check() {
  zclaim_alive && return 0
  unset ZELLA_NAME_CLAIMED ZELLA_NAME_CLAIM_PID
  zclaim_fail "the session holding this run's name claims has ended; nothing more is built (another run may now own $ZCLAIM_DB)"
  exit 1; }
zclaim_init() {   # database, template
  ZCLAIM_DB=$1; ZCLAIM_TPL=$2
  local n o
  for n in "$ZCLAIM_DB" "$ZCLAIM_TPL"; do
    [[ "$n" =~ ^z[a-z0-9_]{1,40}$ ]] || { echo "REFUSED: database name '$n' (z, then lower case letters, digits and _)"; exit 1; }
  done
  [ "$ZCLAIM_DB" != "$ZCLAIM_TPL" ] || { echo "REFUSED: the database and the template must differ"; exit 1; }
  # the isolated test server only, before any connection of this run (CodeAnt on #740)
  for n in "$ZCLAIM_DB" "$ZCLAIM_TPL"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
  ZCLAIM_FAILS=$(mktemp); ZCLAIM_ERR=$(mktemp)
  trap zclaim_cleanup EXIT
  coproc ZCLAIM_LK { exec psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres 2> "$ZCLAIM_ERR"; }
  ZCLAIM_LK_PID=$ZCLAIM_LK_PID
  ZCLAIM_BACKEND=$(zclaim_ask "select pg_backend_pid();") && [[ "$ZCLAIM_BACKEND" =~ ^[0-9]+$ ]] \
    || { ZCLAIM_BACKEND=""; echo "REFUSED: could not open the claim session to the test server ($ZPG_HOST port $ZPG_PORT): $(head -3 "$ZCLAIM_ERR")"; exit 1; }
  for n in "$ZCLAIM_DB" "$ZCLAIM_TPL"; do
    o=$(zclaim_ask "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$n', 0));") \
      || { echo "REFUSED: the claim session stopped answering while claiming $n: $(head -3 "$ZCLAIM_ERR")"; exit 1; }
    [ "$o" = t ] || { echo "REFUSED: another run is using the name $n (choose another name)"; exit 1; }
  done
  o=$(zclaim_oid "$ZCLAIM_DB") || { echo "REFUSED: could not check whether database $ZCLAIM_DB exists; nothing was dropped or made"; exit 1; }
  [ -z "$o" ] || { echo "REFUSED: database $ZCLAIM_DB already exists; this run uses only a database it makes (choose another name)"; exit 1; }
  o=$(zclaim_oid "$ZCLAIM_TPL") || { echo "REFUSED: could not check whether database $ZCLAIM_TPL exists; nothing was dropped or made"; exit 1; }
  ZCLAIM_TPL_NEW=0; [ -z "$o" ] && ZCLAIM_TPL_NEW=1
  export ZELLA_NAME_CLAIMED="$ZCLAIM_DB $ZCLAIM_TPL" ZELLA_NAME_CLAIM_PID=$ZCLAIM_BACKEND
  ZCLAIM_READY=1   # both names held and checked: from here on, cleanup drops what this run makes
}
zclaim_record() {   # the OIDs of what this run made, as they are now (a failed lookup records nothing)
  local o
  o=$(zclaim_oid "$ZCLAIM_DB") && ZCLAIM_DB_OID=$o
  if [ "$ZCLAIM_TPL_NEW" = 1 ]; then o=$(zclaim_oid "$ZCLAIM_TPL") && ZCLAIM_TPL_OID=$o; fi
  return 0; }
zclaim_build() {   # build_live.sh for this run's database; its result, with the OIDs recorded either way
  zclaim_check
  ZPG_TEMPLATE=$ZCLAIM_TPL "$ZCLAIM_REPO/tests/lib/build_live.sh" "$ZCLAIM_DB" "$@"; local rc=$?
  zclaim_record
  return $rc; }
zclaim_drop() {   # name, recorded OID, may look up by name (1 when this run claimed it before it existed)
  local o; o=$(zclaim_oid "$1") || { zclaim_fail "cleanup: $1 could not be checked; it is kept"; return; }
  [ -n "$o" ] || return 0
  if [ -z "$2" ]; then
    [ "$3" = 1 ] || { zclaim_fail "cleanup: $1 has no recorded OID from this run; it is kept"; return; }
  elif [ "$o" != "$2" ]; then
    zclaim_fail "cleanup: $1 is not the database this run made (OID $o, made $2); it is kept"; return
  fi
  zclaim_psql -c "drop database \"$1\" with (force)" > /dev/null 2>&1 \
    || { zclaim_fail "cleanup: $1 could not be dropped; drop it by this exact name"; return; }
  # gone only when the lookup itself succeeded and found nothing: a failed lookup never reads as "dropped"
  o=$(zclaim_oid "$1") || { zclaim_fail "cleanup: $1 could not be checked after the drop; check it by this exact name"; return; }
  [ -z "$o" ] || zclaim_fail "cleanup: $1 is still there after the drop; drop it by this exact name"; }
zclaim_cleanup() {
  local rc=${ZCLAIM_STATUS:-$?} alive=0
  [ "$ZCLAIM_READY" = 1 ] && zclaim_alive && alive=1
  if [ "$ZCLAIM_READY" = 1 ] && [ "${KEEP:-}" != 1 ]; then
    [ "$alive" = 1 ] || zclaim_fail "the session holding this run's name claims ended before cleanup; only databases with a recorded OID are dropped"
    zclaim_drop "$ZCLAIM_DB" "$ZCLAIM_DB_OID" "$alive"
    [ "$ZCLAIM_TPL_NEW" = 1 ] && zclaim_drop "$ZCLAIM_TPL" "$ZCLAIM_TPL_OID" "$alive"
  fi
  declare -F zclaim_on_exit > /dev/null && { zclaim_on_exit || zclaim_fail "the run's own cleanup failed"; }
  kill "${ZCLAIM_LK_PID:-}" 2> /dev/null
  [ -n "$ZCLAIM_FAILS" ] && [ -s "$ZCLAIM_FAILS" ] && rc=1
  [ -n "$ZCLAIM_FAILS" ] && rm -f "$ZCLAIM_FAILS" "$ZCLAIM_ERR"
  exit "$rc"; }
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }   # tests/lib/aiphone_fixtures.sh builds it; its OIDs are recorded at once
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_payment_stop zella_payment_stop_automations
F="$REPO/sql/zella_payment_stop_notice.sql"; RB="$REPO/sql/rollback/zella_payment_stop_notice_rollback.sql"
FN='zella_payment_stop_notify_due(integer)'
fn() { q "select count(*) from pg_proc where oid = to_regprocedure('public.$FN')"; }
md() { q "select md5(pg_get_functiondef('public.$FN'::regprocedure))"; }
job() { q "select coalesce((select active::text || '|' || schedule || '|' || command from cron.job where jobname = 'zella_payment_stop_notify'), 'none')"; }
due() { srv "select public.zella_payment_stop_notify_due(${1:-50})"; }
switch() { q "update public.platform_settings set value = '$1'::jsonb where key = 'payment_stop_live'" > /dev/null; }
notices() { q "select coalesce(string_agg(mode || ':' || recipients, ',' order by mode), 'none') from public.payment_stop_notices where business_id = '$1'"; }
notes() { q "select count(*) from public.staff_notifications where business_id = '$1' and kind = 'payment_stopped'${2:+ and $2}"; }
OWN=${U}8; ADM=${U}9; STF=ca000000-0000-0000-0000-000000000010; OLD=ca000000-0000-0000-0000-000000000011; BOWN=ca000000-0000-0000-0000-000000000012
q "insert into auth.users (id, email, invited_at) values ('$OWN', 'own@aiphone.test', now()), ('$ADM', 'adm@aiphone.test', now()),
     ('$STF', 'stf@aiphone.test', now()), ('$OLD', 'old@aiphone.test', now()), ('$BOWN', 'bown@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status, sms_alerts) values ('$A', '$OWN', 'owner', 'active', true),
     ('$A', '$ADM', 'admin', 'active', false), ('$A', '$STF', 'staff', 'active', true), ('$A', '$OLD', 'owner', 'suspended', true),
     ('$B', '$BOWN', 'owner', 'active', true), ('$C', '$BOWN', 'owner', 'active', false);
   insert into public.subscriptions (business_id, status, past_due_since) values ('$A', 'past_due', now() - interval '1 hour'),
     ('$B', 'active', null), ('$C', 'paused_nonpayment', now() - interval '6 days')" > /dev/null || { bad fixtures; finish; exit 1; }
switch false

[ "$(fn)" = 0 ] && [ "$(q "select to_regclass('public.payment_stop_notices') is null")" = t ] && ok "before: nothing tells the business its service stopped" || bad "before"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fn)" = 0 ] \
  && ok "refuses repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fn)" = 1 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(md)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && [ "$(q "select count(*) from cron.job where jobname = 'zella_payment_stop_notify'")" = 1 ] \
  && ok "applies again (one job)" || bad "twice"
[ "$(job)" = "false|* * * * *|select public.zella_payment_stop_notify_due(50)" ] && ok "the job is created switched off, every minute, batch 50" || bad "job $(job)"
q "update cron.job set active = true where jobname = 'zella_payment_stop_notify'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [[ "$(job)" == true\|* ]] && ok "a re-run keeps the owner's choice for the job" || bad "rerun job $(job)"
q "update cron.job set active = false where jobname = 'zella_payment_stop_notify'" > /dev/null
[[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_payment_stop_notify_due(50)" 2>&1)" == *"permission denied"* ]] \
  && [[ "$("${P[@]}" -c "set role anon" -c "select public.zella_payment_stop_notify_due(50)" 2>&1)" == *"permission denied"* ]] \
  && [[ "$("${P[@]}" -c "set role authenticated" -c "select count(*) from public.payment_stop_notices" 2>&1)" == *"permission denied"* ]] \
  && ok "server only: signed in and signed out can't run it or read the record (SEC-7)" || bad "grants"

# off: a dry run only (D-125)
due > /dev/null
[ "$(notices "$A")" = "dry_run:0" ] && [ "$(notices "$C")" = "dry_run:0" ] && [ "$(notes "$A")" = 0 ] && [ "$(notes "$C")" = 0 ] \
  && ok "while off: a dry run is recorded, no notification" || bad "off $(notices "$A") $(notes "$A")"
due > /dev/null
[ "$(notices "$A")" = "dry_run:0" ] && ok "while off: one dry run per stop" || bad "off twice $(notices "$A")"
[ "$(notices "$B")" = none ] && ok "a business that isn't stopped gets nothing" || bad "B"

# on
switch true
[ "$(due 1)" = 1 ] && [ "$(notes "$C")" = 1 ] && [ "$(notes "$A")" = 0 ] && ok "batch limit: one business a run, the oldest stop first" || bad "limit $(notes "$C") $(notes "$A")"
due > /dev/null
[ "$(notices "$A")" = "dry_run:0,sent:2" ] && [ "$(notes "$A")" = 2 ] && ok "while on: one notification for each active owner and admin" || bad "on $(notices "$A") $(notes "$A")"
[ "$(notes "$A" "user_id = '$OWN'")/$(notes "$A" "user_id = '$ADM'")/$(notes "$A" "user_id = '$STF'")/$(notes "$A" "user_id = '$OLD'")/$(notes "$A" "user_id is null")" = "1/1/0/0/0" ] \
  && ok "none for staff, a suspended owner or the whole business (TEN-9)" || bad "recipients"
[ "$(notes "$A" "severity = 'urgent' and page_key = 'settings/billing/invoices' and user_id = '$OWN' and body like '%Pay now%'")" = 1 ] \
  && ok "the owner's is urgent, opens Billing and subscription, and says Pay now" || bad "owner note $(q "select page_key || ' ' || body from public.staff_notifications where user_id = '$OWN'")"
[ "$(notes "$A" "user_id = '$ADM' and body like '%An owner can pay%' and body not like '%Pay now%'")" = 1 ] && ok "the admin's says an owner can pay (the pay page is the owner's)" || bad "admin note"
[ "$(notes "$A" "(title || body) ~ '[[:digit:]\$]'")" = 0 ] && [ "$(notes "$A" "title like '%forwarded to your own phone%' and body like '%automations are paused%'")" = 2 ] \
  && ok "says calls are forwarded and automations paused; no amounts, numbers or personal data (UX-24)" || bad "words $(q "select title || ' / ' || body from public.staff_notifications where business_id = '$A' limit 1")"
[ "$(notes "$A" "user_id = '$OWN' and sms_status = 'pending'")/$(notes "$A" "user_id = '$ADM' and sms_status is null")/$(notes "$A" "delivery_status = 'pending'")" = "1/1/2" ] \
  && ok "the existing urgent channels: email for each, a text only for who turned text alerts on" || bad "channels"
[ "$("${P[@]}" -c "set request.jwt.claims to '{\"sub\": \"$STF\", \"role\": \"authenticated\"}'" -c "set role authenticated" -c "select count(*) from public.staff_notifications where kind = 'payment_stopped'")" = 0 ] \
  && [ "$("${P[@]}" -c "set request.jwt.claims to '{\"sub\": \"$OWN\", \"role\": \"authenticated\"}'" -c "set role authenticated" -c "select count(*) from public.staff_notifications where kind = 'payment_stopped'")" = 1 ] \
  && ok "in the app the owner sees one, a staff member none" || bad "rls"
due > /dev/null; due > /dev/null
[ "$(notes "$A")" = 2 ] && [ "$(notices "$A")" = "dry_run:0,sent:2" ] && ok "never twice for the same stop" || bad "dup $(notes "$A")"
[ "$(notes "$B")" = 0 ] && [ "$(notes "$C" "user_id = '$BOWN'")" = 1 ] && ok "another business untouched; each business only tells its own people (TEN-8)" || bad "cross"
# CodeAnt on #671 (P1), the same here: a past_due subscription the old daily policy job moved to grace_period, still
# unpaid, is still stopped (R12a), so the notice job finds it too
G=ca000000-0000-0000-0000-0000000000f6
q "insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
     ('$G', 'Grace Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550196', 'America/Chicago');
   insert into public.business_members (business_id, user_id, role, status) values ('$G', '$BOWN', 'owner', 'active');
   insert into public.subscriptions (business_id, status, past_due_since) values ('$G', 'grace_period', now() - interval '8 days')" > /dev/null || bad "grace seed"
due > /dev/null
[ "$(notes "$G" "user_id = '$BOWN'")" = 1 ] && [ "$(notices "$G")" = "sent:1" ] && ok "a grace_period stop (still unpaid) gets its notice" || bad "grace $(notices "$G") $(notes "$G")"
# paid, then a new failure: a new notice
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$A'" > /dev/null
due > /dev/null; [ "$(notes "$A")" = 2 ] && ok "paid: nothing new" || bad "paid"
q "update public.subscriptions set status = 'past_due', past_due_since = now() where business_id = '$A'" > /dev/null
due > /dev/null; [ "$(notes "$A")" = 4 ] && ok "a new failed payment is told again" || bad "new stop $(notes "$A")"

# rollback
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fn)" = 1 ] && ok "rollback refuses repeatable read" || bad "rb iso"
# CodeAnt on #676, the same rule for every part: never rolled back while the stop is switched on (the switch would
# report enforcement this part no longer gives); under the switch's own lock
SW0=$(fn); switch true
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(fn)" = "$SW0" ] && ok "rollback refuses while the stop is switched on, changing nothing" || bad "rollback while on"
switch false
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && [ "$(job)" = none ] && [ "$(q "select to_regclass('public.subscriptions_payment_stop_idx') is null")" = t ] \
  && [ "$(q "select count(*) from public.payment_stop_notices")" -ge 4 ] && [ "$(notes "$A")" = 4 ] \
  && ok "rollback removes the job, function and index, keeps the records and the notifications" || bad "rb"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && ok "rollback twice" || bad "rb twice"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && [[ "$(job)" == false\|* ]] && ok "applies again" || bad "reapply"
q "delete from public.payment_stop_notices" > /dev/null
nocron_cycle "$F" "$RB" && [ "$(fn)" = 0 ] && [ "$(q "select to_regclass('public.payment_stop_notices') is null")" = t ] && ok "applies and rolls back without pg_cron; an empty record is dropped" || bad "nocron"
"${P[@]}" -f "$F" > /dev/null 2>&1
q "do \$\$ begin execute replace(pg_get_functiondef('public.$FN'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "apply refuses a changed function" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fn)" = 1 ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rb"
finish; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
