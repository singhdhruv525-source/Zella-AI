#!/usr/bin/env bash
# Checks tests/lib/local_voice.sh: a stand-in started elsewhere (another agent's run) survives the start, the stop and the
# exit of a run here, and what the run started is gone. No database is read: the stand-in only has to answer.
# Usage: tests/lib/local_voice_test.sh    (needs node and deno)
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; W=$(mktemp -d); export ZDB=${ZDB:-zlocal_voice_test}
for c in node deno curl; do command -v $c > /dev/null || { echo "FAIL $c is needed on PATH"; exit 1; }; done
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
. "$REPO/tests/lib/local_voice.sh"
other=$(zvoice_port); PORT=$other setsid node "$REPO/tests/browser/local-backend.mjs" > "$W/other.log" 2>&1 & otherpid=$!
trap 'kill -- "-$otherpid" 2>/dev/null; rm -rf "$W"' EXIT
answers() { curl -s -o /dev/null --max-time 5 "http://localhost:$1/"; }
for i in $(seq 1 30); do answers "$other" && break; sleep 0.5; done
answers "$other" || { echo "FAIL the other stand-in didn't start: $(tail -2 "$W/other.log")"; exit 1; }
# a run of its own: starts, stops, starts again and exits without stopping, its own EXIT trap still doing its part
cat > "$W/run.sh" <<RUN
REPO='$REPO'; . "\$REPO/tests/lib/local_voice.sh"
trap 'touch "$W/own trap ran"' EXIT
zvoice_start "\$REPO" "$W/a" || exit 1; echo "\$API \${ZVOICE_PIDS[*]}" > "$W/first"; zvoice_stop
zvoice_start "\$REPO" "$W/b" || exit 1; echo "\$API \${ZVOICE_PIDS[*]}" > "$W/second"
exit 7
RUN
bash "$W/run.sh"; rc=$?
[ "$rc" = 7 ] && ok "a run starts both twice, on free ports, and keeps its own result" || bad "the run ended with $rc, want 7"
[ -e "$W/own trap ran" ] && ok "the run's own EXIT trap still ran" || bad "the run's own EXIT trap was lost"
for r in first second; do
  read -r api pids < "$W/$r"; left=""
  [ "${api##*:}" != "$other" ] || bad "$r: the port of the other stand-in was taken"
  for p in $pids; do pgrep -g "$p" > /dev/null && left="$left $p"; done
  [ -z "$left" ] && ! answers "${api##*:}" && ok "$r: what the run started is gone" || bad "$r: still running:$left"
done
answers "$other" && kill -0 "$otherpid" 2>/dev/null && ok "the stand-in started elsewhere still answers" || bad "the stand-in started elsewhere was stopped"
! grep -rnE '\b(pkill|killall)\b' "$REPO/tests" --include='*.sh' | grep -v 'local_voice_test.sh' && ok "no test script stops processes by name" || bad "a script stops processes by name"
[ $fails -eq 0 ] && echo "all local voice checks passed" || { echo "$fails FAILED"; exit 1; }
