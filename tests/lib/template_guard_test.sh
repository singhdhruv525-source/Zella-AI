#!/usr/bin/env bash
# A suite never drops or changes the template tests/lib/build_live.sh copies from (ZPG_TEMPLATE; CodeAnt review of
# #288). Each suite below is run with ZPG_TEMPLATE set to a database name it would drop, create or migrate: it must
# refuse before touching anything. (build_live.sh itself may build a database onto its own template name, which the
# release rehearsal uses, and it already refuses to drop a database marked as another test's template.) Where the suite takes its database name from the
# environment, a sentinel database with that name (this test's own) must still exist afterwards.
# Isolated server only (QA-1). Run-unique names (CodeAnt P2 on #288; conduct 19): a run refuses to start if one of its
# names exists, records the OID of each database it makes, and drops only those (tests/lib/isolated_guard.sh); another
# run of this test at the same time is never touched. ZTG_RUN sets the run id (this test's own overlap check).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" zcc_tg || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres)
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
RUN=${ZTG_RUN:-$(zella_run_id)}
[[ "$RUN" =~ ^[0-9a-f]{8}$ ]] || { echo "REFUSED: ZTG_RUN must be 8 hex characters"; exit 1; }
T="zcc_tg${RUN}"   # every name of this run starts with it
SENT=(${T}_ls_mail ${T}_pcl_sg ${T}_ncd_x ${T}_ncd_d ${T}_cld ${T}_plc ${T}_app)
TARGETS=(${T}_ls ${T}_pcl ${T}_ncd)   # the suites' own database names: never made here; any one a suite made is this run's
zella_own_db_absent "$ZPG_HOST" "$ZPG_PORT" "${SENT[@]}" "${TARGETS[@]}" || exit 1
zella_install_cleanup_trap 'for d in "${TARGETS[@]}"; do [ -z "$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qtAX -c "select 1 from pg_database where datname = '"'"'$d'"'"'")" ] || zella_own_db_track "$ZPG_HOST" "$ZPG_PORT" "$d"; done'
for d in "${SENT[@]}"; do zella_own_db_create "$ZPG_HOST" "$ZPG_PORT" "$d" || { echo "could not create $d"; exit 1; }
  "${P[@]}" -d "$d" -c "create table zcc_tg_marker (x int)" > /dev/null; done
# overlapping runs (CodeAnt P2 on #288): a second run given this run's id refuses to start, and this run's sentinels
# survive (same OIDs)
if [ -z "${ZTG_RUN:-}" ]; then
  before=$("${P[@]}" -c "select string_agg(oid::text, ',' order by datname) from pg_database where datname like '${T}\_%'")
  out=$(ZTG_RUN=$RUN bash "$0" 2>&1); rc=$?
  [ $rc -ne 0 ] && grep -q "REFUSED: database '${T}_" <<< "$out" \
    && [ "$("${P[@]}" -c "select string_agg(oid::text, ',' order by datname) from pg_database where datname like '${T}\_%'")" = "$before" ] \
    && ok "an overlapping run with the same names refuses to start; this run's sentinels survive (same OIDs)" \
    || bad "an overlapping run touched this run's databases (exit $rc: $(head -2 <<< "$out"))"
fi
# the helper as a command (as tests/lib/helpers_test.sh's scan reads it), never only its name in a comment or a string
helper_cmd() { # the stripped text in a variable first: grep -q at the end of a pipeline under pipefail can end it early
  # and fail its writer with SIGPIPE (the backend specialist on #288: it failed 2 runs in 5)
  local b; b=$(grep -vE '^[[:space:]]*#' "$1" | sed -E 's/(^|[[:space:]])#[^"'"'"']*$//')
  grep -qE '(^|[;&|{]|then|do|else)[[:space:]]*(zella_install_cleanup_trap|zella_live_copy)([[:space:];]|$)' <<< "$b"; }
alive() { [ "$("${P[@]}" -d "$1" -c "select count(*) from pg_tables where tablename = 'zcc_tg_marker'" 2>/dev/null)" = 1 ]; }
check() { # label, sentinel or -, command...
  local label=$1 sent=$2; shift 2; local out rc
  out=$("$@" 2>&1); rc=$?
  if [ $rc -ne 0 ] && grep -q "is the template tests/lib/build_live.sh copies from" <<< "$out" && ! grep -q '^PASS' <<< "$out" \
     && { [ "$sent" = - ] || alive "$sent"; }; then ok "$label: refused before touching anything"
  else bad "$label: exit $rc, $(grep -m1 -E 'REFUSED|ERROR|PASS' <<< "$out")"; fi
}
# live_switches and plan_catalog_lock: their second database had a fixed name (<db>_mail, <db>_sg) that a template could
# share; since #288's ownership round it is run-unique, and every database they make is recorded and dropped only by its
# OID. Checked in the scripts themselves: running them with ZPG_TEMPLATE set to such a name would only build a template
for s in live_switches:_mail_ plan_catalog_lock:_sg_; do
  f="$REPO/tests/${s%%:*}/run.sh"; suf=${s#*:}
  # (plan_catalog_lock cuts DB to 29 characters first, so the name always fits; CodeAnt on #288)
  if grep -qE "DB2=\\\$\\{DB(:0:[0-9]+)?\\}${suf}\\\$RID" "$f" && grep -q 'export ZELLA_OWN_DBS' "$f" && helper_cmd "$f" && ! grep -qiE 'drop database' "$f"; then
    ok "${s%%:*}: its second database is run-unique, made and dropped only as this run's own"
  else bad "${s%%:*}: a fixed second database name, or a drop by name, is back"; fi
done
check "no_card_details: its drift copy" ${T}_ncd_x env DB=${T}_ncd ZPG_TEMPLATE=${T}_ncd_x bash "$REPO/tests/no_card_details/run.sh"
check "no_card_details: its ai_dates copy" ${T}_ncd_d env DB=${T}_ncd ZPG_TEMPLATE=${T}_ncd_d bash "$REPO/tests/no_card_details/run.sh"
# its only database is the template itself: build_live.sh would return at once and the suite would migrate the template
# (CodeAnt review of #288)
check "closures_local_day: the template as its database" ${T}_cld env ZT_DB=${T}_cld ZPG_TEMPLATE=${T}_cld bash "$REPO/tests/closures_local_day/run.sh"
check "plan_limits_closed: the template as its database" ${T}_plc env ZT_DB=${T}_plc ZPG_TEMPLATE=${T}_plc bash "$REPO/tests/plan_limits_closed/run.sh"
# the same mistake in any suite that takes its database from the environment (some 45 do): build_live.sh itself refuses
# to build its own template unless asked to (ZPG_BUILD_TEMPLATE=1), so the suite stops at its build. One stands for all
check "admin_plans_page (no guard of its own): the template as its database" ${T}_app env ZT_DB=${T}_app ZPG_TEMPLATE=${T}_app bash "$REPO/tests/admin_plans_page/run.sh"
# these two suites' old base copy had a fixed name (<db>_cv) that a template could share; since #288's ownership round
# (CodeAnt P2, conduct 19) it is run-unique, made with zella_own_db_copy, and no database is dropped by name, only by
# its recorded OID (zella_own_db_cleanup). Checked in the scripts themselves: running them with ZPG_TEMPLATE set to
# the old name would only build a stray template under it
for s in business_email_send email_action_buttons; do
  f="$REPO/tests/$s/run.sh"
  if grep -q 'RID=$(zella_run_id)' "$f" && grep -q 'zella_own_db_copy "$ZPG_HOST" "$ZPG_PORT"' "$f" && helper_cmd "$f" \
     && ! grep -qiE 'drop database' "$f"; then ok "$s: its old base copy is run-unique, made and dropped only as this run's own"
  else bad "$s: a fixed copy name, or a drop by name, is back"; fi
done
echo; echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
