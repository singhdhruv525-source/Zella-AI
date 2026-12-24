#!/bin/bash
# The target checks of tests/onboarding_pack_90_days/run.sh: it refuses a database that already exists and the
# template, and leaves both untouched. Isolated server only (tests/lib/isolated_guard.sh); never production (QA-1).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
KEEP=zonbpack_keep_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$KEEP" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
RUN="$REPO/tests/onboarding_pack_90_days/run.sh"
"${P[@]}" -d postgres -c "create database $KEEP" > /dev/null || exit 1
"${P[@]}" -d $KEEP -c "create table marker (x int); insert into marker values (42)" > /dev/null

OUT=$(ZT_DB=$KEEP bash "$RUN" 2>&1); rc=$?
[ $rc -ne 0 ] && grep -q "REFUSED: $KEEP already exists" <<< "$OUT" && [ "$("${P[@]}" -d $KEEP -c "select x from marker")" = 42 ] \
  && ok "refuses a database that already exists and leaves it untouched" || bad "existing database: rc $rc, $OUT"
OUT=$(ZT_DB=$KEEP ZPG_TEMPLATE=$KEEP bash "$RUN" 2>&1); rc=$?
[ $rc -ne 0 ] && grep -qE "REFUSED: $KEEP is the template database|DB must not be the build template \($KEEP\)" <<< "$OUT" && [ "$("${P[@]}" -d $KEEP -c "select x from marker")" = 42 ] \
  && ok "refuses the template as its target and leaves it untouched" || bad "template target: rc $rc, $OUT"
N1=$(grep -o 'zonbpack90_\$\$_\${RANDOM}' "$RUN" | head -1)
[ -n "$N1" ] && ok "with no name given, each run uses a new name (process id and a random number)" || bad "default name"

"${P[@]}" -d postgres -c "drop database $KEEP" > /dev/null
echo "$passes passed, $fails failed"; [ $fails -eq 0 ]
