#!/usr/bin/env bash
# A suite never drops or changes the template tests/lib/build_live.sh copies from (ZPG_TEMPLATE; CodeAnt review of
# #288). Each suite below is run with ZPG_TEMPLATE set to a database name it would drop, create or migrate: it must
# refuse before touching anything. (build_live.sh itself may build a database onto its own template name, which the
# release rehearsal uses, and it already refuses to drop a database marked as another test's template.) Where the suite takes its database name from the
# environment, a sentinel database with that name (this test's own, zcc_tg_*) must still exist afterwards.
# Isolated server only (QA-1); the sentinels are dropped by exact name at the end.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" zcc_tg || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres)
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
SENT=(zcc_tg_ls_mail zcc_tg_pcl_sg zcc_tg_ncd_x zcc_tg_ncd_d zcc_tg_cld zcc_tg_plc zcc_tg_app)
trap 'for d in "${SENT[@]}"; do "${P[@]}" -c "drop database if exists $d" > /dev/null 2>&1; done' EXIT
for d in "${SENT[@]}"; do "${P[@]}" -c "drop database if exists $d" -c "create database $d" > /dev/null || { echo "could not create $d"; exit 1; }
  "${P[@]}" -d "$d" -c "create table zcc_tg_marker (x int)" > /dev/null; done
alive() { [ "$("${P[@]}" -d "$1" -c "select count(*) from pg_tables where tablename = 'zcc_tg_marker'" 2>/dev/null)" = 1 ]; }
check() { # label, sentinel or -, command...
  local label=$1 sent=$2; shift 2; local out rc
  out=$("$@" 2>&1); rc=$?
  if [ $rc -ne 0 ] && grep -q "is the template tests/lib/build_live.sh copies from" <<< "$out" && ! grep -q '^PASS' <<< "$out" \
     && { [ "$sent" = - ] || alive "$sent"; }; then ok "$label: refused before touching anything"
  else bad "$label: exit $rc, $(grep -m1 -E 'REFUSED|ERROR|PASS' <<< "$out")"; fi
}
check "live_switches: its second database" zcc_tg_ls_mail env DB=zcc_tg_ls ZPG_TEMPLATE=zcc_tg_ls_mail bash "$REPO/tests/live_switches/run.sh"
check "plan_catalog_lock: its second database" zcc_tg_pcl_sg env ZT_DB=zcc_tg_pcl ZPG_TEMPLATE=zcc_tg_pcl_sg bash "$REPO/tests/plan_catalog_lock/run.sh"
check "no_card_details: its drift copy" zcc_tg_ncd_x env DB=zcc_tg_ncd ZPG_TEMPLATE=zcc_tg_ncd_x bash "$REPO/tests/no_card_details/run.sh"
check "no_card_details: its ai_dates copy" zcc_tg_ncd_d env DB=zcc_tg_ncd ZPG_TEMPLATE=zcc_tg_ncd_d bash "$REPO/tests/no_card_details/run.sh"
# its only database is the template itself: build_live.sh would return at once and the suite would migrate the template
# (CodeAnt review of #288)
check "closures_local_day: the template as its database" zcc_tg_cld env ZT_DB=zcc_tg_cld ZPG_TEMPLATE=zcc_tg_cld bash "$REPO/tests/closures_local_day/run.sh"
check "plan_limits_closed: the template as its database" zcc_tg_plc env ZT_DB=zcc_tg_plc ZPG_TEMPLATE=zcc_tg_plc bash "$REPO/tests/plan_limits_closed/run.sh"
# the same mistake in any suite that takes its database from the environment (some 45 do): build_live.sh itself refuses
# to build its own template unless asked to (ZPG_BUILD_TEMPLATE=1), so the suite stops at its build. One stands for all
check "admin_plans_page (no guard of its own): the template as its database" zcc_tg_app env ZT_DB=zcc_tg_app ZPG_TEMPLATE=zcc_tg_app bash "$REPO/tests/admin_plans_page/run.sh"
# these two suites use fixed names, so no sentinel is made for them (another run may own those names)
check "business_email_send: its old base copy" - env ZPG_TEMPLATE=zbizemailsend_cv bash "$REPO/tests/business_email_send/run.sh"
check "email_action_buttons: its old base copy" - env ZPG_TEMPLATE=zemailbuttons_cv bash "$REPO/tests/email_action_buttons/run.sh"
for d in zcc_tg_ls zcc_tg_pcl zcc_tg_ncd; do "${P[@]}" -c "drop database if exists $d" > /dev/null 2>&1; done
echo; echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
