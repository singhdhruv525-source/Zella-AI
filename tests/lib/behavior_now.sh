#!/usr/bin/env bash
# A suite's behavior file on production now (QA-5): an ISOLATED copy (tests/lib/build_live.sh), nothing applied, never production
# (QA-1). For a suite whose other runs build the states its files were made for. Each file ends with "ALL PASSED".
#   tests/lib/behavior_now.sh <file.sql>...
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZLIVE_BUSINESSES=1
DB=zbnow_$$; . "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${P[@]}" -d postgres -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1' EXIT
rc=0; for f in "$@"; do
  "$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
  out=$("${P[@]}" -d "$DB" -f "$f" 2>&1)
  if grep -qx 'ALL PASSED' <<< "$out"; then echo "PASS on production now: $(basename "$f"), $(grep -c '^PASS ' <<< "$out") checks"
  else echo "FAIL on production now: $(basename "$f"): $(grep -m2 -E 'FAIL|ERROR' <<< "$out" | tr '\n' ' ')"; rc=1; fi
done; exit $rc
