#!/usr/bin/env bash
# Runs every database test suite (tests/<name>/run.sh) on the ISOLATED test server and says, for each, green, red or not
# run with the reason. Never production (QA-1): what each suite builds checks that, and so does this script.
#   tests/run_all.sh                 all suites, 4 at a time
#   tests/run_all.sh <suite> ...     those only; <suite>/<script> runs a script that stands alone
#   tests/run_all.sh --solo          the scripts that stand alone and need only the test server (tests/not_run/standalone.txt):
#                                    load and scale tests, and the tests of the suites' own safety. Not in a full run: they time things
#   JOBS=<n>        how many at once (default 4; each needs a processor and about 60 MB for a copy of production)
#   LIMIT=<seconds> the longest one suite may take (default 1200)
#   OUT=<folder>    one log per suite and results.tsv (default a new temporary folder, printed at the start)
#   KEEP=1          keeps the shared copies of past states for a next run with the same RUN=<name>
# Each suite is counted by its own exit code. A suite built on tests/lib/own_state.sh ends with one line for its two
# parts (before its file; production now); that line is repeated here, so a part that means nothing on production now
# shows as not run, with its reason.
# green*: passed, but only with a file production doesn't have yet (ZLIVE_PENDING, tests/lib/pending_note.sh). The files are in its note, and
# the end counts these suites apart: they say nothing about production as it is until those files are applied.
# Suites run at the same time on one server, so two of them can clash while a role or a shared catalog row is written
# ("tuple concurrently updated"). Such a run is repeated, at most 3 times in all, and the repeat is reported.
# A script no suite runs and nobody listed is named at the end and fails the run (tests/not_run/find.mjs; also in the lint).
# Past states are kept for the whole run (ZPG_STATE_CACHE, tests/lib/build_live.sh) and dropped at the end.
# How long it takes, and what a CI job would need: the end of
# docs/memory.d/2026-12-22-suites-on-production-now.md. No CI job runs this.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZPG_COLLATION=${ZPG_COLLATION:-icu:und}
JOBS=${JOBS:-4}; LIMIT=${LIMIT:-1200}; RUN=${RUN:-zall$$}; OUT=${OUT:-$(mktemp -d "${TMPDIR:-/tmp}/zella-suites.XXXXXX")}
. "$HERE/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$RUN" || exit 1
[[ "$JOBS" =~ ^[1-9][0-9]?$ && "$LIMIT" =~ ^[1-9][0-9]*$ ]] || { echo "JOBS and LIMIT are whole numbers" >&2; exit 1; }
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qtAX)
export ZPG_STATE_CACHE=$RUN
TPL=${RUN}_tpl

alone() { [[ "$1" =~ \.(sh|mjs|cjs|py)$ ]]; }   # a script that stands alone, not a suite
file_of() { if alone "$1"; then echo "$HERE/$1"; else echo "$HERE/$1/run.sh"; fi; }
# why a suite can't run here, or nothing: only what this machine lacks, never what fails
cannot_run() {
  local f; f=$(file_of "$1")
  [ -f "$f" ] || { echo "there is no ${f#"$REPO/"}"; return; }
  if grep -rq plpgsql_check "$(alone "$1" && echo "$f" || echo "$HERE/$1")" && [ "$("${P[@]}" -c "select count(*) from pg_available_extensions where name = 'plpgsql_check'")" = 0 ]; then
    echo "the server has no plpgsql_check extension"; return; fi
  if grep -qE '(^|[^a-z_])deno |\$\{DENO:-deno\}|"\$DENO"' "$f" && ! command -v "${DENO:-deno}" > /dev/null; then echo "deno isn't installed"; return; fi
  if grep -qE '(^|[^a-z_.])node ' "$f" && ! command -v node > /dev/null; then echo "node isn't installed"; return; fi
  if grep -q 'REF:?' "$f" && [ -z "${REF:-}" ]; then echo "it needs REF, a read only export of production's reference data"; return; fi
}
one() {   # one suite: its log and one line of results.tsv (suite, result, seconds, runs, note)
  local s=$1 log="$OUT/${1//\//_}.log" f why rc try start=$SECONDS note tpl=$TPL noted="$OUT/${1//\//_}.pending" files result; f=$(file_of "$s")
  why=$(cannot_run "$s"); if [ -n "$why" ]; then printf '%s\tnot run\t0\t0\t%s\n' "$s" "$why" >> "$OUT/results.tsv"; return; fi
  # a suite that claims its database names for the run (tests/lib/name_claim.sh) can't share a template, and one that
  # builds its own template under its own name must not be handed another
  grep -rqE 'zclaim_init|locations/lib\.sh|billing_migration_order' "$f" 2> /dev/null && tpl=""
  # a script that stands alone may test the builds themselves: it gets no template and no kept states
  alone "$s" && { tpl=""; unset ZPG_STATE_CACHE; }
  # KEEP is this script's own setting: a suite that sees it (tests/lib/name_claim.sh) would leave its databases behind
  local with=(bash); case $f in *.mjs|*.cjs) with=(node --test);; *.py) with=(python3);; esac
  for try in 1 2 3; do
    rm -f "$noted"
    env -u KEEP -u RUN -u OUT ZLIVE_NOTED="$noted" ${tpl:+ZPG_TEMPLATE=$tpl} timeout "$LIMIT" "${with[@]}" "$f" > "$log" 2>&1 < /dev/null; rc=$?
    [ "$rc" != 0 ] && [ "$try" -lt 3 ] && grep -qE 'tuple concurrently (updated|deleted)|is being accessed by other users' "$log" || break
    sleep $((try * 3))
  done
  note=$(grep -E '^---- zella_[a-z0-9_]+: before the file' "$log" | tail -1 | sed 's/^---- //')
  result=$([ "$rc" = 0 ] && echo green || echo red)
  if [ -s "$noted" ]; then
    files=$(sort -u "$noted" | paste -sd, | sed 's/,/, /g'); [ "$rc" != 0 ] || result='green*'
    [[ "$note" == *" + pending "* ]] || note="${note:+$note; }production now + pending $files: $([ "$rc" = 0 ] && echo passed || echo FAILED)"
  fi
  if [ "$rc" = 124 ]; then note="stopped after $LIMIT seconds"; fi
  if [ "$rc" != 0 ]; then note="$note${note:+; }$(grep -m1 -aE '^ *FAIL|ERROR|REFUSED|^build_live: .*(failed|could not)' "$log" | tr '\t' ' ' | cut -c1-200)"; fi
  printf '%s\t%s\t%s\t%s\t%s\n' "$s" "$result" $((SECONDS - start)) "$try" "$note" >> "$OUT/results.tsv"
  printf '%-7s %4ss  %s%s\n' "${result/red/RED}" $((SECONDS - start)) "$s" "$([ "$try" -gt 1 ] && echo " ($try runs: clashed with another suite)")"
}
finish() {
  [ "${KEEP:-0}" = 1 ] && return
  "$HERE/lib/build_live.sh" --drop-states "$RUN" > /dev/null 2>&1; "${P[@]}" -c "drop database if exists \"$TPL\"" > /dev/null 2>&1; }

if [ "${1:-}" = --solo ]; then mapfile -t SUITES <<< "$(node "$HERE/not_run/find.mjs" --db)"; [ -n "${SUITES[0]}" ] || { echo "tests/not_run/find.mjs gave no script" >&2; exit 1; }
elif [ $# -gt 0 ]; then SUITES=("$@"); else SUITES=(); for f in "$HERE"/*/run.sh; do s=${f%/run.sh}; SUITES+=("${s##*/}"); done; fi
echo "${#SUITES[@]} suites, $JOBS at a time; logs in $OUT"; : > "$OUT/results.tsv"; began=$SECONDS
trap 'trap - EXIT; kill $(jobs -p) 2> /dev/null; wait; finish' EXIT; trap 'exit 130' INT TERM
# production now once, first: every suite's second part copies it
ZPG_TEMPLATE=$TPL "$HERE/lib/build_live.sh" "${RUN}_now" > "$OUT/build.log" 2>&1 || { echo "FAIL could not build production's copy: $(tail -2 "$OUT/build.log")"; exit 1; }
"${P[@]}" -c "drop database if exists \"${RUN}_now\"" > /dev/null
for s in "${SUITES[@]}"; do
  while [ "$(jobs -rp | wc -l)" -ge "$JOBS" ]; do wait -n; done
  one "$s" &
done
wait
echo; n() { awk -F'\t' -v r="$1" '$2 == r' "$OUT/results.tsv" | wc -l; }
echo "green $(n green), green* $(n 'green*'), red $(n red), not run $(n "not run"); $(( (SECONDS - began) / 60 )) min $(( (SECONDS - began) % 60 )) s"
[ "$(n red)" = 0 ] || { echo; echo "red:"; awk -F'\t' '$2 == "red" { print "  " $1 ": " $5 }' "$OUT/results.tsv" | sort; }
[ "$(n 'green*')" = 0 ] || { echo; echo "green*, passed only with files production does not have yet:"
  for s in $(awk -F'\t' '$2 == "green*" { print $1 }' "$OUT/results.tsv" | sort); do echo "  $s: $(sort -u "$OUT/${s//\//_}.pending" | paste -sd, | sed 's/,/, /g')"; done; }
[ "$(n "not run")" = 0 ] || { echo; echo "not run:"; awk -F'\t' '$2 == "not run" { print "  " $1 ": " $5 }' "$OUT/results.tsv" | sort; }
part=$(awk -F'\t' '$5 ~ /NOT RUN|not run/ && $2 != "not run" { sub(/.*production now: /, "", $5); print "  " $1 ": " $5 }' "$OUT/results.tsv" | sort)
[ -z "$part" ] || { echo; echo "production now not checked, by design:"; echo "$part"; }
again=$(awk -F'\t' '$4 > 1 { print "  " $1 ": " $4 " runs" }' "$OUT/results.tsv" | sort); [ -z "$again" ] || { echo; echo "run again after a clash with another suite:"; echo "$again"; }
unrun=$(node "$HERE/not_run/find.mjs" 2>&1); lost=$?
[ "$lost" = 0 ] || { echo; echo "scripts nothing runs (name each in its suite's run.sh, or in tests/not_run/standalone.txt with why):"; echo "$unrun" | sed 's/^/  /'; }
[ "$(n red)" = 0 ] && [ "$lost" = 0 ]
