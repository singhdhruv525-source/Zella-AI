#!/usr/bin/env bash
# The structure fingerprint of tests/merge_keeps_opt_out/run.sh, tests/consent_tie_opt_out/run.sh and
# tests/merge_opt_out_backfill/run.sh when psql fails (CodeAnt-prep review on #728): fp() piped psql straight into
# md5sum, so two failed reads hashed alike and every "changing nothing" check passed vacuously. Each suite's own fp() (its text, taken from the suite) is run with psql
# replaced by a stub that fails: the two reads must differ, the failure must be recorded so the run fails, and a read
# that works must still give the same value twice. No database is touched. Usage: this script (checks the three suites).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
pass=0; fail=0; ok() { echo "PASS $*"; pass=$((pass + 1)); }; bad() { echo "FAIL $*"; fail=$((fail + 1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
# the harness: the suite's fp() with P a stub; MODE fail (psql exits 1, printing nothing) or ok (prints a fixed text)
cat > "$T/h.sh" <<'H'
set -u; SUITE=$1; MODE=$2; REPO=/nonexistent; ZCLAIM_FAILS=$3; FPFAIL=$3; DB=zdb
stub() { [ "$MODE" = ok ] && { echo "table a"; echo "table b"; return 0; }; echo "ERROR: stub refused" >&2; return 1; }
zclaim_fail() { [ -z "$ZCLAIM_FAILS" ] || echo "$*" >> "$ZCLAIM_FAILS"; echo "FAIL $*"; }
P=(stub)
eval "$(sed -n '/^fp() /,/; }$/p' "$SUITE")"
a=$(fp zdb); b=$(fp zdb); echo "$a|$b"
H
for s in tests/merge_keeps_opt_out/run.sh tests/consent_tie_opt_out/run.sh tests/merge_opt_out_backfill/run.sh; do
  : > "$T/fails"; out=$(bash "$T/h.sh" "$REPO/$s" fail "$T/fails" 2> /dev/null)
  [ -n "$out" ] && [ "${out%%|*}" != "${out#*|}" ] && ok "$s: two failed fingerprint reads never compare equal" \
    || bad "$s: two failed fingerprint reads compare equal ([$out]): a \"changing nothing\" check would pass vacuously"
  [ -s "$T/fails" ] && ok "$s: a failed fingerprint read is recorded, so the run fails" || bad "$s: a failed fingerprint read is not recorded; the run could still pass"
  : > "$T/fails"; out=$(bash "$T/h.sh" "$REPO/$s" ok "$T/fails" 2> /dev/null)
  [ -n "${out%%|*}" ] && [ "${out%%|*}" = "${out#*|}" ] && [ ! -s "$T/fails" ] && ok "$s: a read that works gives the same value twice, recording nothing" \
    || bad "$s: working reads: [$out], recorded [$(cat "$T/fails")]"
done
# the three suites hold their name claim on a coprocess (a background job, tests/lib/name_claim.sh): a bare wait would
# wait for it forever
for s in tests/merge_keeps_opt_out/run.sh tests/consent_tie_opt_out/run.sh tests/merge_opt_out_backfill/run.sh; do
  code=$(sed -e 's/#.*//' "$REPO/$s") && [ -n "$code" ] || { bad "$s: could not be read"; continue; }
  grep -qE '(^|[;&|[:space:]])wait[[:space:]]*(;|$)' <<< "$code" && bad "$s: a bare wait (it would wait for the claim session forever)" \
    || ok "$s: every wait names its job (never the claim session)"
done
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
