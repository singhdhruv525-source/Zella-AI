#!/usr/bin/env bash
# run.sh's unhold() with a holder that has already died (reviewer P3 on #288): the "commit;" must not be written to a
# fifo nobody reads any more, or the write's SIGPIPE ends the whole suite (exit 141) before its exit cleanup runs.
# Takes unhold() from run.sh itself; no database, no psql. Each case runs in its own bash, so a SIGPIPE shows as its
# exit code; the shell must go on to its next line.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
pass=0; fail=0
ok() { echo "PASS $*"; pass=$((pass + 1)); }
bad() { echo "FAIL $*"; fail=$((fail + 1)); }
FN=$(sed -n '/^unhold() {/,/; }$/p' "$REPO/tests/plan_limits_closed/run.sh")
[ -n "$FN" ] && ok "unhold() is found in run.sh" || { bad "unhold() not found in run.sh"; echo "$pass passed, $fail failed"; exit 1; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
case_run() {   # $1: the holder's body (it reads the fifo); prints "<exit code>|<the line after unhold, if reached>|<fifo left>"
  local out rc
  out=$(bash -c "
$FN
HF=\"$T/f\"; rm -f \"\$HF\"; mkfifo \"\$HF\"
$1 < \"\$HF\" > /dev/null 2>&1 & HP=\$!
exec {HW}> \"\$HF\"
$2
unhold
echo after
[ -e \"$T/f\" ] && echo left || echo gone" 2> /dev/null); rc=$?
  echo "$rc|$(echo "$out" | tr '\n' ' ')"; }
# the holder ends before unhold (a holder session that died: here, one that reads nothing and exits)
r=$(case_run "true" "wait \$HP")
[ "$r" = "0|after gone " ] && ok "a dead holder: unhold returns, the suite goes on, the fifo is removed" || bad "dead holder: '$r' (141 is SIGPIPE)"
# the holder alive: it gets the commit and ends
r=$(case_run "cat" "")
[ "$r" = "0|after gone " ] && ok "a live holder: unhold sends the commit, waits for it and removes the fifo" || bad "live holder: '$r'"
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
