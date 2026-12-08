#!/usr/bin/env bash
# blive (tests/merge_keeps_opt_out/run.sh and tests/consent_tie_opt_out/run.sh) with two runs given the same, initially
# absent ZTEST_DB (CodeAnt on #728, thread 4835255493): the first run takes the name before it builds, so the second,
# starting while the first is still building, is refused before it builds anything, and the first run's copy is never
# dropped and rebuilt under it. And when a build fails after another run took the name in build_live.sh's drop and
# create gap, the database there is never recorded, so this run never drops it. No database is touched: a stub stands
# in for psql and tests/lib/build_live.sh. Usage: this script (checks both suites).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
pass=0; fail=0; ok() { echo "PASS $*"; pass=$((pass + 1)); }; bad() { echo "FAIL $*"; fail=$((fail + 1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/repo/tests/lib"
# the harness: one run of the suite's own blive (its text, taken from the suite) on the name zx, with psql stubbed over
# files in $T (oid: the database's OID while it exists; next: the next OID to give). Prints rc/recorded/builds to $T/out.<run>
cat > "$T/h.sh" <<'EOF'
set -u; T=$1; SUITE=$2; RUN=$3
fake() { case "$*" in
    *"select oid"*) cat "$T/oid" 2>/dev/null; return 0;;
    *"create database"*) [ -e "$T/oid" ] && return 1; n=$(cat "$T/next"); echo $((n + 1)) > "$T/next"; echo "$n" > "$T/oid";;
    *"drop database"*) rm -f "$T/oid";; esac; }
zella_require_isolated() { return 0; }
zella_messaging_safety_base() { return 0; }
P=(fake); REPO="$T/repo"; ZPG_HOST=stub; ZPG_PORT=0
declare -A MADE=()
eval "$(sed -n '/^blive()/,/^}/p' "$SUITE")"
dboid() { fake "select oid from pg_database where datname = '$1'"; }
trap 'echo "$rc/${MADE[zx]:-none}/$(grep -c "^$RUN$" "$T/builds" 2>/dev/null)" > "$T/out.$RUN"' EXIT
rc=x; blive zx production > /dev/null 2>&1; rc=$?
EOF
# the build_live.sh stub: records which run built; as build_live.sh does, drops the target and creates it again.
#   race: the first build starts the second run (same name) while it is building, then finishes its own build
#   slip: another run takes the name in the drop and create gap; this build's create then fails
cat > "$T/repo/tests/lib/build_live.sh" <<'EOF'
#!/usr/bin/env bash
T=$ZB_T; echo "$ZB_RUN" >> "$T/builds"
if [ "$ZB_MODE" = race ] && [ ! -e "$T/nested" ]; then touch "$T/nested"; ZB_RUN=B bash "$T/h.sh" "$T" "$ZB_SUITE" B; fi
rm -f "$T/oid"
if [ "$ZB_MODE" = slip ]; then echo 9999 > "$T/oid"; exit 1; fi
n=$(cat "$T/next"); echo $((n + 1)) > "$T/next"; echo "$n" > "$T/oid"
EOF
chmod +x "$T/repo/tests/lib/build_live.sh"
run() { # mode suite: run A on a fresh state; prints A's and (race) B's results
  rm -f "$T"/oid "$T"/builds "$T"/nested "$T"/out.*; echo 100 > "$T/next"
  ZB_T=$T ZB_MODE=$1 ZB_SUITE=$2 ZB_RUN=A bash "$T/h.sh" "$T" "$2" A
  echo "A=$(cat "$T/out.A" 2>/dev/null) B=$(cat "$T/out.B" 2>/dev/null) db=$(cat "$T/oid" 2>/dev/null)"; }
for s in tests/merge_keeps_opt_out/run.sh tests/consent_tie_opt_out/run.sh; do
  # A takes the name (OID 100), build_live remakes it (101); B, started meanwhile, is refused and stops before it builds
  # (x: its run ends inside blive, as a REFUSED run does)
  out=$(run race "$REPO/$s")
  [ "$out" = "A=0/101/1 B=x/none/0 db=101" ] && ok "$s: two runs with the same absent name: the second is refused before it builds anything; the first keeps its copy" \
    || bad "$s: same absent name: [$out] (want A=0/101/1 B=x/none/0 db=101: A built once and recorded its copy, B stopped by the refusal (x), never built)"
  # the build fails after another run took the name in the gap (OID 9999): never recorded, so never dropped by this run
  out=$(run slip "$REPO/$s")
  [ "$out" = "A=1/none/1 B= db=9999" ] && ok "$s: a build that fails after another run took the name: the database there is not recorded (never dropped by this run)" \
    || bad "$s: failed build: [$out] (want A=1/none/1 B= db=9999)"
done
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
