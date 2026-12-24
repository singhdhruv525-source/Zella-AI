#!/usr/bin/env bash
# The three business suite (TEN-15, ARCHITECTURE §6.12) on an ISOLATED copy of production's structure, never
# production. Builds once (tests/lib/build_live.sh), applies every migration the tests name in a header line
# "-- applies: sql/<file>.sql" (in file name order of the tests, each once), then runs each suite/*_test.sql with the
# fixture of Businesses A, B and C. Each fix group adds its own test file, so groups never edit a shared line.
#   tests/tenant_isolation/suite.sh            ZTI_SUITE_DB (default zti_suite) is dropped by exact name at the end.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZTI_SUITE_DB:-zti_suite}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
# production's applied files the records still list as pending (tests/lib/applied_unrecorded.sh): the suite meets
# what production really is
"$REPO/tests/lib/applied_unrecorded.sh" "$DB" > /dev/null || { echo "FAIL build: production's applied, unrecorded files"; exit 1; }
APPLIED=$(sed 's/#.*//; s/[[:space:]]//g' "$REPO/sql/MANIFEST")
fails=0; done_m=""
for t in "$HERE"/suite/*_test.sql; do
  for m in $(sed -n 's/^-- applies: //p' "$t"); do
    case " $done_m " in *" $m "*) continue;; esac
    # a file production already has is in the build: applying it again here would only meet a later version (VERSION_MISMATCH)
    n=${m#sql/}; n=${n%.sql}; if grep -qx "$n" <<< "$APPLIED"; then done_m="$done_m $m"; continue; fi
    "${P[@]}" -d "$DB" -f "$REPO/$m" > /dev/null || { echo "FAIL apply $m"; fails=$((fails + 1)); }
    done_m="$done_m $m"
  done
done
for t in "$HERE"/suite/*_test.sql; do
  out=$({ echo '\set ON_ERROR_STOP on'; echo 'begin;'; cat "$HERE/suite/fixture.sql" "$t"; echo 'rollback;'; } | "${P[@]}" -d "$DB" -f - 2>&1)
  if [ $? -eq 0 ]; then echo "$out" | grep '^PASS'; else echo "FAIL $(basename "$t"): $(echo "$out" | grep -m1 -E 'ERROR|Assert')"; fails=$((fails + 1)); fi
done
"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
