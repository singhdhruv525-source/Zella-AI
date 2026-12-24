#!/usr/bin/env bash
# tests/lib/own_state.sh: both parts always run, and a suite can't report success without its second one. No database.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F=zella_payment_stop
mk() { printf '#!/usr/bin/env bash\nREPO=%q\n%s\n. "$REPO/tests/lib/own_state.sh" %s\n%s\n' "$REPO" "${2:-}" "$F" "$1" > "$T/s.sh"; }
go() { OUT=$(env -u NOW -u BEFORE "$@" bash "$T/s.sh" 2>&1); RC=$?; }
mk 'zown_now && echo "PASS now [$zown_until] ${AIPHONE_UNTIL:-unset} ${PSW_STATE:-unset} ${DB:-unset}" || echo "PASS before [$zown_until] $AIPHONE_UNTIL ${PSW_STATE:-unset} ${DB:-unset}"'
go PSW_STATE=727 DB=zx
[ $RC = 0 ] && grep -qx "PASS before \[$F\] $F 727 zx" <<< "$OUT" && grep -qx 'PASS now \[\] unset unset unset' <<< "$OUT" \
  && ok "a plain run runs both parts; the second gets no past state and none of the first part's names" || bad "plain: $RC $OUT"
go NOW=1; [ $RC = 0 ] && ! grep -q 'PASS before' <<< "$OUT" && grep -q 'PASS now' <<< "$OUT" && grep -q 'before the file: not run (NOW=1)' <<< "$OUT" && ok "NOW=1 runs the second part alone and says so" || bad "NOW: $RC $OUT"
go BEFORE=1; [ $RC = 0 ] && ! grep -q 'PASS now' <<< "$OUT" && ok "BEFORE=1 runs the first part alone" || bad "BEFORE: $RC $OUT"
mk 'zown_now && { echo "PASS x"; echo "FAIL y"; exit 1; }; echo "PASS before"'; go; [ $RC != 0 ] && grep -q 'production now: FAILED' <<< "$OUT" && ok "a failing second part fails the run" || bad "second fails: $RC"
mk 'zown_now && { echo "PASS now"; exit 0; }; echo "FAIL x"; exit 1'; go; [ $RC != 0 ] && grep -q 'PASS now' <<< "$OUT" && ok "a failing first part fails the run, and the second still runs" || bad "first fails: $RC"
mk 'zown_now && exit 0; echo "PASS before"'; go; [ $RC != 0 ] && grep -q 'part 2 checked nothing' <<< "$OUT" && ok "a second part that checks nothing fails the run" || bad "empty second: $RC $OUT"
mk 'echo "PASS before"' 'ZOWN_ONLY_BEFORE="a test reason"'; go; [ $RC = 0 ] && grep -q 'production now: NOT RUN: a test reason' <<< "$OUT" && ok "a suite with no second part names the reason on every run" || bad "only before: $RC $OUT"
go NOW=1; [ $RC != 0 ] && ok "and refuses NOW=1" || bad "only before, NOW=1: $RC"
mk 'zown_now || { mk2=1; bash "$(dirname "$0")/in.sh"; }; echo "PASS outer"'
printf '#!/usr/bin/env bash\nREPO=%q\n. "$REPO/tests/lib/own_state.sh" %s\nzown_now && echo "PASS inner now" || echo "PASS inner before"\n' "$REPO" "$F" > "$T/in.sh"
go; [ "$(grep -c 'PASS inner now' <<< "$OUT")" = 1 ] && [ "$(grep -c 'PASS inner before' <<< "$OUT")" = 1 ] && ok "a suite started from another suite's part runs both of its own" || bad "nested: $OUT"
mk 'zown_now && "$REPO/tests/lib/pending_note.sh" zella_made_up_b && "$REPO/tests/lib/pending_note.sh" zella_made_up_a > /dev/null 2>&1; echo "PASS x"'
go; [ $RC = 0 ] && grep -qx -- "---- $F: before the file: passed; production now + pending zella_made_up_a, zella_made_up_b: passed" <<< "$OUT" && ok "files production doesn't have yet are named in the last line, a hidden note too" || bad "pending: $RC $OUT"
go ZLIVE_NOTED="$T/noted"; [ "$(sort -u "$T/noted" | xargs)" = "zella_made_up_a zella_made_up_b" ] && ok "and told to whoever runs the suite" || bad "forwarded: $(cat "$T/noted" 2>&1)"
go NOW=1; grep -q 'not run (NOW=1); production now + pending zella_made_up_a, zella_made_up_b: passed$' <<< "$OUT" && ok "with NOW=1 too" || bad "pending, NOW=1: $OUT"
mk 'zown_now && { "$REPO/tests/lib/pending_note.sh" zella_made_up_a; echo "PASS x"; exit 1; }; echo "PASS x"'; go; [ $RC != 0 ] && grep -q 'production now + pending zella_made_up_a: FAILED$' <<< "$OUT" && ok "and when it fails" || bad "pending, failing: $RC $OUT"
mk 'echo "PASS x"'; go; grep -q 'production now: passed$' <<< "$OUT" && ok "nothing pending: production now, as before" || bad "none pending: $OUT"
echo "$fails failed"; [ $fails = 0 ]
