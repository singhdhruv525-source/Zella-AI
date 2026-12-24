#!/usr/bin/env bash
# Zella Voice: sourced by a suite whose own file is already applied (in sql/MANIFEST). A suite that builds production now
# and applies its file again tests nothing: the file refuses, or finds itself already there. So each run has two parts:
#   1. the state just before the file (build_live.sh --until), for before, apply, after and rollback, as when it was built
#   2. production now, where only the "after" checks run, with nothing applied: later files may have replaced the same
#      functions, and what production does today is what counts (QA-5)
# Sourcing this file runs both: it starts the suite again as part 1, then as part 2, and ends with their result. The suite
# itself has nothing to call, so it can't report success without its second part: a part that fails, or that checked
# nothing (no PASS line), fails the run.
# Usage, before the database is built:   . "$REPO/tests/lib/own_state.sh" <file without .sql> [<state>]
#   zown_until   the name for --until, or empty in part 2: build with ${zown_until:+--until "$zown_until"}; also set as
#                AIPHONE_UNTIL. <state> is given when the checks need an earlier state than just before the file
#   zown_now     true in part 2; wrap what applies, re-applies or rolls the file back in: if ! zown_now; then ... fi
#   a part that had a file production doesn't have yet (ZLIVE_PENDING, tests/lib/pending_note.sh) says so in the last line:
#                "production now + pending <files>: passed" is no pass of production as it is
#   ZOWN_ONLY_BEFORE="<why>", set before sourcing: this file's checks mean nothing on production now, for that reason; it
#                is printed on every run as NOT RUN
# From outside: NOW=1 runs part 2 alone, and says so; BEFORE=1 (the failing run without the file) runs part 1 alone. The
# suite's own settings come from the environment, never from arguments. Isolated databases only (QA-1): what builds the
# database checks that. Its own tests: tests/lib/own_state_test.sh
zown_file=${1:?own_state.sh <file> [<state>]}; zown_until=${2:-$zown_file}
for zown_n in "$zown_file" "$zown_until"; do
  grep -qxF -- "$zown_n" <<< "$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST")" \
    || { echo "FAIL own_state: sql/$zown_n.sql is not in sql/MANIFEST, so there is no state before it to build" >&2; exit 1; }
done
zown_part() {   # 1 or 2: the suite again as that part, in a process and with database names of its own; its result
  local out rc n; out=$(mktemp) || return 1; : > "$zown_noted"
  if [ "$1" = 1 ]; then ZLIVE_NOTED=$zown_noted ZOWN_PART=1 ZOWN_DRIVER=$$ NOW="" bash "$0" 2>&1 | tee "$out"; rc=${PIPESTATUS[0]}
  else   # never the names or the past-state settings given for part 1
    env -u DB -u ZT_DB -u ZTEST_DB -u OPC_DB -u AIPHONE_UNTIL -u PSW_STATE ZLIVE_NOTED="$zown_noted" ZOWN_PART=2 ZOWN_DRIVER=$$ NOW=1 bash "$0" 2>&1 | tee "$out"; rc=${PIPESTATUS[0]}
  fi
  n=$(grep -cE '^(PASS|ok) ' "$out"); rm -f "$out"
  [ "$n" -gt 0 ] || { echo "FAIL own_state: part $1 checked nothing (no PASS line)"; return 1; }
  return "$rc"; }
# " + pending <files>" when the part just run had files production doesn't have yet (tests/lib/pending_note.sh), told on to who runs this too
zown_pending() {
  [ -s "$zown_noted" ] || return 0
  [ -z "${ZLIVE_NOTED:-}" ] || cat "$zown_noted" >> "$ZLIVE_NOTED"
  echo " + pending $(sort -u "$zown_noted" | paste -sd, | sed 's/,/, /g')"; }
# only the driver's own child is a part: a suite started from inside another suite's part runs both of its own
[ "${ZOWN_DRIVER:-}" = "$PPID" ] || unset ZOWN_PART
if [ -z "${ZOWN_PART:-}" ] && [ "${BEFORE:-0}" != 1 ]; then
  zown_rc1=0; zown_rc2=0; zown_p1=""; zown_p2=""; zown_noted=$(mktemp) || exit 1; trap 'rm -f "$zown_noted"' EXIT
  if [ "${NOW:-0}" = 1 ]; then zown_w1="not run (NOW=1)"
  else
    echo "---- part 1: production just before sql/$zown_until.sql"
    zown_part 1 || zown_rc1=$?; zown_p1=$(zown_pending)
    [ "$zown_rc1" = 0 ] && zown_w1=passed || zown_w1=FAILED
  fi
  if [ -n "${ZOWN_ONLY_BEFORE:-}" ]; then
    zown_w2="NOT RUN: $ZOWN_ONLY_BEFORE"
    [ "${NOW:-0}" != 1 ] || { echo "FAIL own_state: this suite has no part on production now: $ZOWN_ONLY_BEFORE"; exit 1; }
  else
    echo "---- part 2: production now (every file of sql/MANIFEST); a file added to it is named in a NOTE"
    zown_part 2 || zown_rc2=$?; zown_p2=$(zown_pending)
    [ "$zown_rc2" = 0 ] && zown_w2=passed || zown_w2=FAILED
  fi
  echo "---- $zown_file: before the file$zown_p1: $zown_w1; production now$zown_p2: $zown_w2"
  [ "$zown_rc1" = 0 ] && [ "$zown_rc2" = 0 ]; exit
fi
zown_now() { [ "${ZOWN_PART:-1}" = 2 ]; }
# production now refuses a business written as live without a fallback number: the part on production now makes them as a real
# one is made (tests/lib/live_businesses.sql), unless the suite says ZLIVE_BUSINESSES=0
if zown_now; then zown_until=""; unset AIPHONE_UNTIL; export ZLIVE_BUSINESSES=${ZLIVE_BUSINESSES:-1}; else export AIPHONE_UNTIL=$zown_until; fi
