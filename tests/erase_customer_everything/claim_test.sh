#!/usr/bin/env bash
# Zella Voice: tests/erase_customer_everything/run.sh when its name claim session is lost mid run (CodeAnt nitpick on
# #686: under set -u, bash unsets a coprocess's _PID variable once the coprocess has ended, so reading
# ZCLAIM_LK_PID then stopped the script with "unbound variable", in the middle of its own cleanup, and its databases
# were left behind). The claim session (run.sh's coprocess) is ended while run.sh runs; run.sh must say the claim was
# lost, fail, never stop on an unbound variable, and name any database it had to keep (#740's claim drops only by an
# OID recorded under a live claim).
# run.sh's name claim is the inline copy of #740's tests/lib/name_claim.sh (efdd987f), kept identical to it.
# Isolated server only (QA-1). Made-up names unique to this run; it drops only databases under those names.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=zer_clt_$ZSFX; TPL=zer_clt_tpl_$ZSFX; OUTF=$(mktemp)
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$TPL"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "$DB" "$TPL"; do [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
# whatever is left under this test's own names is dropped, a template unmarked first
cleanup() { local n; kill "${RPID:-}" 2> /dev/null; wait 2> /dev/null
  for n in "$DB" "$TPL"; do
    [ -n "$(dboid "$n")" ] || continue
    "${PQ[@]}" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2
  done; rm -f "$OUTF"; }
trap cleanup EXIT

ZER_DB=$DB ZPG_TEMPLATE=$TPL timeout 900 bash "$REPO/tests/erase_customer_everything/run.sh" > "$OUTF" 2>&1 &
RPID=$!
# once run.sh has built its database, end its claim session: the psql coprocess, a child of run.sh with no -c, -f or -v
killed=""
for _ in $(seq 1 3000); do
  if [ -n "$(dboid "$DB")" ]; then
    # run.sh runs under timeout: its processes are any descendants of $RPID
    killed=$(ps -e -o pid=,ppid=,args= | awk -v root="$RPID" '{ par[$1] = $2; line[$1] = $0 }
      END { for (p in par) { q = p; while (q in par && q != root && q > 1) q = par[q];
              if (q == root && line[p] ~ /psql/ && line[p] !~ / -c / && line[p] !~ / -f / && line[p] !~ /ON_ERROR_STOP/) print p } }' | head -1)
    [ -n "$killed" ] && { kill "$killed"; break; }
  fi
  kill -0 "$RPID" 2> /dev/null || break; sleep 0.1
done
wait "$RPID"; rc=$?
out=$(cat "$OUTF")
[ -n "$killed" ] && ok "(set up) run.sh's claim session ended while it ran (process $killed)" || bad "the claim session was never found: $(tail -3 <<< "$out")"
[ "$rc" != 0 ] && [[ "$out" == *"the session holding this run's name claims"* ]] \
  && ok "run.sh says its claim was lost and fails (rc $rc)" || bad "rc $rc: $(tail -5 <<< "$out")"
[[ "$out" != *"unbound variable"* ]] && ok "it never stops on an unbound variable" || bad "unbound: $(grep -m1 'unbound variable' <<< "$out")"
# what it made is dropped only by an OID recorded under a live claim; whatever is left under its names is named in its
# output (kept, never dropped blind: another run may hold the name now), and this test drops it at its end
left=""; for n in "$DB" "$TPL"; do [ -n "$(dboid "$n")" ] && left="$left $n"; done
named=1; for n in $left; do [[ "$out" == *"cleanup: $n "*"it is kept"* || "$out" == *"cleanup: $n "*"drop it by"* ]] || named=0; done
[ "$named" = 1 ] && ok "every database it left under its names is named in its output (left:${left:- none})" \
  || bad "left behind without a word:$left: $(grep -E 'cleanup' <<< "$out" | head -3)"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
