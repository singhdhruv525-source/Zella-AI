#!/usr/bin/env bash
# tests/run_all.sh: a suite that passes only with a file production doesn't have yet is never counted as plain green. Made up suites in a
# temporary folder and a build that builds nothing: the isolated server is only asked whether it is the isolated one.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
mkdir -p "$T/tests/lib" "$T/tests/not_run"; echo "process.exit(Number(process.env.LOST || 0))" > "$T/tests/not_run/find.mjs"   # what it finds has its own test
cp "$REPO/tests/run_all.sh" "$T/tests/"; cp "$REPO/tests/lib/isolated_guard.sh" "$T/tests/lib/"
printf '#!/usr/bin/env bash\nexit 0\n' > "$T/tests/lib/build_live.sh"; chmod +x "$T/tests/lib/build_live.sh"
mk() { mkdir -p "$T/tests/$1"; printf '#!/usr/bin/env bash\nREPO=%q\n%s\n' "$REPO" "$2" > "$T/tests/$1/run.sh"; }
note='"$REPO/tests/lib/pending_note.sh"'
own='. "$REPO/tests/lib/own_state.sh" zella_payment_stop'
mk plain 'echo "PASS x"'
mk quiet "$note zella_made_up_a > /dev/null 2>&1; echo 'PASS x'"
mk parts "$own
zown_now && $note zella_made_up_b; echo 'PASS x'"
mk partsplain "$own
echo 'PASS x'"
mk redpend "$note zella_made_up_c; echo 'FAIL y'; exit 1"
mk design "ZOWN_ONLY_BEFORE='a test reason'
$own
echo 'PASS x'"
mk clash "f=$T/clashed; [ -e \$f ] || { touch \$f; $note zella_made_up_d; echo 'ERROR: tuple concurrently updated'; exit 1; }; echo 'PASS x'"
run() { rm -f "$T/clashed"; O=$(env -u ZLIVE_NOTED RUN=zruntest$$ OUT="$T/out" JOBS=4 bash "$T/tests/run_all.sh" "$@" 2>&1); RC=$?; }
row() { awk -F'\t' -v s="$1" '$1 == s { print $2 "|" $5 }' "$T/out/results.tsv"; }
is() { [ "$2" = "$3" ] && ok "$1" || bad "$1: $2"; }
run plain quiet parts partsplain design clash nosuch
is "nothing pending: plain green" "$(row plain)" "green|"
is "a pending file marks the suite, with its name, even when the suite hides the note" "$(row quiet)" "green*|production now + pending zella_made_up_a: passed"
is "so does one applied in the part on production now" "$(row parts)" "green*|zella_payment_stop: before the file: passed; production now + pending zella_made_up_b: passed"
is "a suite with both parts and nothing pending is plain green" "$(row partsplain)" "green|zella_payment_stop: before the file: passed; production now: passed"
is "a note of an earlier run that clashed doesn't mark the run that counts" "$(row clash)" "green|"
is "nothing red: the run passes" "$RC" 0
grep -qE '^green 4, green\* 2, red 0, not run 1; ' <<< "$O" && ok "the end counts them apart" || bad "end: $(grep -m1 '^green [0-9]*,' <<< "$O")"
is "and lists each with its files" "$(grep -A2 '^green\*, passed only with files production does not have yet:$' <<< "$O" | grep -c '^  \(parts\|quiet\): zella_made_up_[ab]$')" 2
is "a part that means nothing on production now is still listed with its reason" "$(grep -A1 '^production now not checked, by design:$' <<< "$O" | tail -1)" "  design: NOT RUN: a test reason"
LOST=1 run plain
is "a script nothing runs fails a run whose suites are green" "$RC|$(row plain)" "1|green|"
run redpend
is "a failing suite stays red, its pending file named" "$RC|$(row redpend)" "1|red|production now + pending zella_made_up_c: FAILED; FAIL y"
echo "$fails failed"; [ $fails = 0 ]
