#!/usr/bin/env bash
# Sourced after tests/locations/lib.sh by a suite that sourced tests/lib/own_state.sh first. In its second part (production
# now) loc_build copies production now and nothing is applied: the files are there already, so apply and apply_cycle do
# nothing. In both parts the suite's database is dropped when it ends; give it a name of its own (…_$$).
# Isolated databases only (QA-1), made up data only (SEC-4).
# (a suite that claims its names, tests/lib/name_claim.sh, sources this after the claim: that library drops them instead)
declare -F zclaim_init > /dev/null || trap '[ -z "${DB:-}" ] || "${P[@]}" -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1; rm -rf "$ZLOG"' EXIT
if zown_now; then
  loc_build() {
    # as in lib.sh: a refused name is never the one the clean up drops
    zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$1" || { unset DB; exit 1; }
    DB=$1; "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
    declare -F zella_after_build > /dev/null && zella_after_build
    P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
    . "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries; }
  apply() { :; }; apply_cycle() { :; }; apply_until() { :; }
fi
