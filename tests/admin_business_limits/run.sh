#!/bin/bash
# The business page's number and seat limits for Zella Voice admins (#169 rebuild R5, docs/admin/PR169_REBUILD_PLAN.md;
# ARC-7 one rule, TEN-7, SEC-7, SEC-9, UX-1), sql/zella_admin_business_limits.sql.
# Checks: refuses repeatable read; applies, twice, rollback exact and twice, re-apply; who may read (businesses.view
# admins through the server only; a business's own owner, no actor, signed in and signed out callers refused; an
# unknown business is NOT_FOUND); the numbers are the enforced ones and the same as zella_plan_limit_state (a saved plan's
# numbers and seats, paid extra numbers counted, a shared plan without a value and no plan give no limit, never 0), open
# number requests and open invitations of that business only; zella_plan_limit_state still refuses another business's
# member; drift stops the migration and the rollback.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Made up data only (SEC-4).
# Template: ZPG_TEMPLATE, database ZT_DB: run-unique by default (the #740 name claim); an existing database is refused. ZT_BEFORE=1 runs the reads without
# the new file (the failing run before the change, TDD).
set -u
ZSFX="$$_$RANDOM"
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zlimits_tpl_$ZSFX}
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../locations/lib.sh"
DB=${ZT_DB:-zlimits_$ZSFX}
# and the template build_live keeps (never the shared zlive); a database that already exists is refused, never rebuilt;
# on exit this run drops only what it made, each checked by the OID recorded right after the build: the database, and
# the template only when this run made it (a template passed in ZPG_TEMPLATE that already existed is used, never dropped).
ZSFX="$$_$RANDOM"; DB=${DB:-zlimits_$ZSFX}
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
TPL_NEW=0
lookup "$ZPG_TEMPLATE" have
if [ -z "$have" ]; then
  zlock "$ZPG_TEMPLATE"; claimed $? "$ZPG_TEMPLATE" ZPG_TEMPLATE
  lookup "$ZPG_TEMPLATE" have; [ -z "$have" ] && TPL_NEW=1
fi
# the names this run holds: build_live refuses a name another run has claimed (#740), never these
export ZELLA_NAME_CLAIMED="$DB$([ "$TPL_NEW" = 1 ] && echo " $ZPG_TEMPLATE")"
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
trap 'cleanup; rm -rf "$ZLOG"' EXIT   # this run's databases by recorded OID, and the locations lib's log directory
loc_build "$DB"   # calls zella_after_build right after build_live
[ -n "$OWN_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
[ "$TPL_NEW" = 0 ] || [ -n "$TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
M=zella_admin_business_limits
loc_people
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_plan_limits_closed zella_extra_number_capacity; do
  apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }
done
BA=$(mkbiz 'Test Maple Salon' 'America/Chicago'); BB=$(mkbiz 'Test Birch Salon' 'America/Denver'); BN=$(mkbiz 'Test No Plan Salon')
industry "$BA" beauty-salon; industry "$BB" beauty-salon; industry "$BN" beauty-salon
plan "$BA" apex 2 > /dev/null; plan "$BB" apex 1 > /dev/null
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BB" "${U}06" owner > /dev/null
MA=$(q "select id from public.locations where business_id = '$BA' and is_main")
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BA', '+15555550181', 'active'), ('$BA', '+15555550182', 'paused'), ('$BB', '+15555550183', 'active')" > /dev/null
# open and closed number requests and invitations, for A and for B
order() { q "insert into public.number_orders (kind, e164, business_id, status, idempotency_key, requested_by, request_reason) values ('$1', '$2', '$3', '$4', gen_random_uuid(), '${U}09', 'Test request')" > /dev/null; }
order purchase +15555550191 "$BA" requested; order purchase +15555550192 "$BA" approved; order purchase +15555550193 "$BA" completed
order release +15555550181 "$BA" requested; order purchase +15555550194 "$BB" requested
inv() { q "insert into public.business_invitations (business_id, email, owner_name, role, status, expires_at, invited_by) values ('$1', '$2', 'Test Person', '$3', '$4', now() + interval '7 days', '${U}07')" > /dev/null; }
inv "$BA" staff1@example.com staff sent; inv "$BA" staff2@example.com manager pending; inv "$BA" old@example.com staff revoked; inv "$BB" staff3@example.com staff sent

SIG='zella_admin_business_limits(uuid,uuid)'
lim() { srv "select public.zella_admin_business_limits('$1', '$2')${3:-}"; }
mine() { q "select (to_regprocedure('public.$SIG') is not null)::text || '/' || (to_regprocedure('public.zella_plan_limit_state_read(uuid)') is not null)::text"; }

if [ "${ZT_BEFORE:-0}" = 1 ]; then
  echo "BEFORE: $M is not applied"
  [ "$(lim "${U}08" "$BA" " ->> 'business_id'")" = "$BA" ] && ok "an admin with businesses.view reads the limits" || bad "admin read: $(lim "${U}08" "$BA")"
  loc_done; exit
fi

[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$REPO/sql/$M.sql" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(mine)" = "false/false" ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
apply_cycle $M

# who may read
[ "$(lim "${U}08" "$BA" " ->> 'business_id'")" = "$BA" ] && ok "an admin with businesses.view (support) reads the limits" || bad "support read: $(lim "${U}08" "$BA")"
[ "$(lim "${U}07" "$BA" " ->> 'business_id'")" = "$BA" ] && ok "a Zella Voice owner reads the limits" || bad "owner read"
[ "$(lim "${U}01" "$BA")" = NOT_ALLOWED ] && ok "the business's own owner (no platform role) can't use the admin read" || bad "member: $(lim "${U}01" "$BA")"
[ "$(srv "select public.zella_admin_business_limits(null, '$BA')")" = NOT_ALLOWED ] && ok "no actor is refused (SEC-9)" || bad "null actor"
q "update public.platform_admins set is_active = false where user_id = '${U}08'" > /dev/null
[ "$(lim "${U}08" "$BA")" = NOT_ALLOWED ] && ok "a deactivated admin is refused" || bad "inactive admin: $(lim "${U}08" "$BA")"
q "update public.platform_admins set is_active = true where user_id = '${U}08'" > /dev/null
[ "$(lim "${U}08" ca000000-0000-0000-0000-0000000000ff)" = NOT_FOUND ] && ok "an unknown business is NOT_FOUND" || bad "unknown business"
[[ "$(as "${U}07" "select public.zella_admin_business_limits('${U}07', '$BA')" aal2)" == *"permission denied"* ]] && ok "a signed in session can't run it (server only, SEC-7)" || bad "authenticated"
[[ "$("${P[@]}" -c "set role anon" -c "select public.zella_admin_business_limits('${U}07', '$BA')" 2>&1)" == *"permission denied"* ]] && ok "signed out callers can't run it" || bad "anon"
[[ "$(as "${U}01" "select public.zella_plan_limit_state_read('$BA')")" == *"permission denied"* ]] && ok "the internal read isn't callable by a signed in member" || bad "internal read open"

# the numbers: the enforced ones, the same as zella_plan_limit_state
[ "$(lim "${U}08" "$BA" " #>> '{phone_numbers,limit}'")/$(lim "${U}08" "$BA" " #>> '{phone_numbers,used}'")" = 2/1 ] && ok "numbers: 1 of 2 on the plan (a paused number isn't counted)" || bad "numbers: $(lim "${U}08" "$BA" " -> 'phone_numbers'")"
[ "$(lim "${U}08" "$BA" " #>> '{team_seats,limit}'")/$(lim "${U}08" "$BA" " #>> '{team_seats,used}'")/$(lim "${U}08" "$BA" " #>> '{team_seats,invitations}'")" = 5/4/2 ] \
  && ok "seats: 4 of 5, of which 2 are open staff invitations (a revoked one isn't counted)" || bad "seats: $(lim "${U}08" "$BA" " -> 'team_seats'")"
[ "$(lim "${U}08" "$BA" " ->> 'open_number_requests'")" = 2 ] && ok "open number requests: the two open purchases for this business (not a release, a done one or another business's)" || bad "requests: $(lim "${U}08" "$BA" " ->> 'open_number_requests'")"
[ "$(lim "${U}08" "$BA" " ->> 'open_invitations'")" = 2 ] && ok "open invitations: this business's two" || bad "invitations: $(lim "${U}08" "$BA" " ->> 'open_invitations'")"
[ "$(lim "${U}08" "$BA" " ->> 'status'")" = plan ] && ok "status says the business's own saved plan" || bad "status"
S_MEMBER=$(as "${U}01" "select public.zella_plan_limit_state('$BA') - 'languages'")
S_ADMIN=$(lim "${U}08" "$BA" " - 'business_id' - 'open_number_requests' - 'open_invitations' - 'languages' #- '{team_seats,invitations}'")
[ -n "$S_MEMBER" ] && [ "$S_MEMBER" = "$S_ADMIN" ] && ok "the admin read gives exactly what the business's members see (one rule, ARC-7)" || bad "differs: member $S_MEMBER admin $S_ADMIN"
X=$(q "insert into public.billing_extra_lines (business_id, kind, location_id, catalog_version, price_cents, status, reason, requested_by, requested_as, stripe_price, stripe_item, activated_at)
       values ('$BA', 'extra_phone_number', '$MA', 'v-test', 1500, 'active', 'Test fixture line', '${U}01', 'business_owner', 'price_XNA', 'si_XNA', now()) returning id" | head -1)
[ "$(lim "${U}08" "$BA" " #>> '{phone_numbers,limit}'")" = 3 ] && [ "$(as "${U}01" "select public.zella_plan_limit_state('$BA') #>> '{phone_numbers,limit}'")" = 3 ] \
  && ok "a paid extra number counts on both reads (2 + 1)" || bad "extra: $(lim "${U}08" "$BA" " #>> '{phone_numbers,limit}'")"
[ "$(lim "${U}08" "$BN" " ->> 'status'")/$(lim "${U}08" "$BN" " #>> '{phone_numbers,limit}'")/$(lim "${U}08" "$BN" " #>> '{team_seats,limit}'")" = "no_plan//" ] \
  && ok "no saved plan: no limit is enforced, so none is given (null, never 0)" || bad "no plan: $(lim "${U}08" "$BN")"
[ "$(lim "${U}08" "$BB" " #>> '{phone_numbers,limit}'")/$(lim "${U}08" "$BB" " ->> 'open_number_requests'")/$(lim "${U}08" "$BB" " ->> 'open_invitations'")" = 1/1/1 ] \
  && ok "another business has its own numbers (nothing from A)" || bad "B: $(lim "${U}08" "$BB")"
[ "$(as "${U}06" "select public.zella_plan_limit_state('$BA')")" = NOT_ALLOWED ] && ok "zella_plan_limit_state still refuses another business's owner (TEN-7)" || bad "cross read"
[ "$(as "${U}01" "select public.zella_plan_limit_state('$BA') ->> 'status'")" = plan ] && ok "zella_plan_limit_state still answers the business's own owner" || bad "own read"
q "delete from public.billing_extra_lines where id = '$X'" > /dev/null

# the archived original of zella_plan_limit_state: a forward re-run and the rollback check the pair (stored md5 and
# md5 of its text), and neither trusts a missing or changed row; a stale row with the earlier version in place is refused
ARCW="migration = '$M' and signature = 'public.zella_plan_limit_state(uuid)'"
PLS() { q "select md5(pg_get_functiondef('public.zella_plan_limit_state(uuid)'::regprocedure))"; }
P1=$(PLS)
q "create table public.zt_arc as select * from public.zella_function_archive where $ARCW; delete from public.zella_function_archive where $ARCW" > /dev/null
[[ "$("${P[@]}" -f "$REPO/sql/$M.sql" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a re-run refuses when the archived original is missing" || bad "re-run, archive missing"
[ "$(rollback_try $M)" = ROLLBACK_ARCHIVE_MISSING ] && [ "$(mine)" = "true/true" ] && [ "$(PLS)" = "$P1" ] \
  && ok "the rollback refuses a missing archive row (ROLLBACK_ARCHIVE_MISSING), changing nothing" || bad "rollback, archive missing: $(rollback_try $M)"
q "insert into public.zella_function_archive select * from public.zt_arc; update public.zella_function_archive set definition = definition || ' ' where $ARCW" > /dev/null
[[ "$("${P[@]}" -f "$REPO/sql/$M.sql" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a re-run refuses a changed archived text" || bad "re-run, archive text"
[ "$(rollback_try $M)" = ROLLBACK_DRIFT ] && [ "$(mine)" = "true/true" ] && [ "$(PLS)" = "$P1" ] \
  && ok "the rollback never runs a changed archived text (ROLLBACK_DRIFT), changing nothing" || bad "rollback, archive text"
q "delete from public.zella_function_archive where $ARCW; insert into public.zella_function_archive select * from public.zt_arc" > /dev/null
rollback $M && [ "$(mine)" = "false/false" ] && ok "with the archive put back, the rollback restores and drops" || bad "rollback after restore"
q "insert into public.zella_function_archive select * from public.zt_arc; drop table public.zt_arc" > /dev/null
[[ "$("${P[@]}" -f "$REPO/sql/$M.sql" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(mine)" = "false/false" ] \
  && ok "an archive row left with the earlier version in place is refused, never overwritten" || bad "stale archive row"
q "delete from public.zella_function_archive where $ARCW" > /dev/null
apply $M && [ "$(PLS)" = "$P1" ] && ok "applies once the stale row is gone" || bad "re-apply after stale row: $(apply_err $M)"

# drift
q "do \$\$ begin execute replace(pg_get_functiondef('public.$SIG'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$REPO/sql/$M.sql" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[ "$(rollback_try $M)" = ROLLBACK_DRIFT ] && [ "$(mine)" = "true/true" ] && ok "a changed function stops the rollback, changing nothing" || bad "rollback drift"
loc_done
