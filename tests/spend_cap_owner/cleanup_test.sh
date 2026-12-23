#!/usr/bin/env bash
# The two suites of #758 (tests/spend_cap_owner/run.sh, tests/pricing_v12/run.sh) never drop their own database by
# name: with BASE set, the copy is recorded with zclaim_record right after it is made, so tests/lib/name_claim.sh drops
# it only while the name still has that OID (a database made again under the name meanwhile is kept). CodeAnt on #758.
# Reads the scripts only; no database.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
fails=0
for s in tests/spend_cap_owner/run.sh tests/pricing_v12/run.sh; do
  f="$REPO/$s"
  hook=$(sed -n '/^zclaim_on_exit()/p' "$f")
  if [[ "$hook" == *'drop database if exists $DB"'* || "$hook" == *'drop database if exists $DB '* || "$hook" == *'drop database if exists $DB;'* ]]; then
    echo "FAIL $s: its exit hook drops \$DB by name, outside the name claim's OID check"; fails=$((fails + 1))
  else
    echo "PASS $s: its exit hook never drops \$DB by name"
  fi
  if grep -q 'zclaim_record' <<< "$(grep -A1 -E 'create database \$DB template \$BASE' "$f")"; then
    echo "PASS $s: the BASE copy is recorded (zclaim_record) right after it is made"
  else
    echo "FAIL $s: the BASE copy is not recorded with zclaim_record right after it is made"; fails=$((fails + 1))
  fi
done
[ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
