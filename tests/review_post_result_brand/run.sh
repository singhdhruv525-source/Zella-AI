#!/usr/bin/env bash
# sql/zella_review_post_result_brand.sql on an ISOLATED copy of production's schema (tests/lib/build_live.sh; never
# production). Test data only. The owners' alert after 5 failed posts names "Zella Voice" in full (NN-12, BRD-1); nothing
# else in zella_review_post_result changes. Checks: runs only at read committed; a changed function stops it; applies
# twice; the alert's words; only that text differs from production's version; the rollback (twice) restores production's
# version byte for byte and refuses a function changed since.
#   tests/review_post_result_brand/run.sh      (env ZPG_TEMPLATE: build_live.sh's template name, default zlive)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZT_DB:-zgbrand_$$}   # one database per run (concurrent runs never share one)
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
# never the shared template build_live.sh keeps: this script changes its database and drops it at the end
[ "$DB" != "${ZPG_TEMPLATE:-zlive}" ] || { echo "REFUSED: ZT_DB is build_live.sh's template ($DB); choose another name" >&2; exit 1; }
F="$REPO/sql/zella_review_post_result_brand.sql"; RB="$REPO/sql/rollback/zella_review_post_result_brand_rollback.sql"
PS=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${PS[@]}" -d postgres -c "drop database if exists $DB" > /dev/null 2>&1' EXIT
n=0; fails=0; ok() { n=$((n + 1)); echo "PASS $*"; }; bad() { fails=$((fails + 1)); echo "FAIL $*"; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: wanted [$3], got [$2]"; fi; }
q() { "${PS[@]}" -d $DB -c "$1"; }
SIG="public.zella_review_post_result(uuid,integer)"; PROD=1d925f2bb1c774a3fd2989c576e0484e
md5() { q "select md5(pg_get_functiondef('$SIG'::regprocedure))"; }
build() { "$REPO/tests/lib/build_live.sh" $DB > /dev/null || { echo "could not build $DB"; exit 1; }; }

build
check "the copy has production's version" "$(md5)" "$PROD"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${PS[@]}" -d $DB -f "$F" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "runs only at read committed" || bad "isolation: $out"
"${PS[@]}" -d $DB -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${PS[@]}" -d $DB -f "$F" 2>&1 | grep -m1 ERROR)"; exit 1; }
AFTER=$(md5); "${PS[@]}" -d $DB -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "second apply"
check "the second apply changes nothing" "$(md5)" "$AFTER"
check "only the alert's words differ from production's version" \
  "$(q "select md5(replace(pg_get_functiondef('$SIG'::regprocedure), 'Zella Voice tried 5 times', 'Zella tried 5 times'))")" "$PROD"

B=$(q "insert into public.businesses (name, industry_id) select 'Brand Test', id from public.industries limit 1 returning id" | head -1)
q "insert into auth.users (id, email) values ('f9000000-0000-4000-8000-000000000001', 'owner.brand@example.com')" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values ('$B', 'f9000000-0000-4000-8000-000000000001', 'owner', 'active')" > /dev/null
R=$(q "insert into public.reviews (business_id, provider, external_id, rating, status, reply, post_attempts) values ('$B', 'google', 'gb1', 5, 'posting', 'Thanks', 5) returning id" | head -1)
check "the fifth failure fails the reply" "$(q "select public.zella_review_post_result('$R', 500)")" "failed"
check "and the owners' alert says Zella Voice in full" \
  "$(q "select body from public.staff_notifications where business_id = '$B' and kind = 'review_reply_failed'")" \
  "Zella Voice tried 5 times to post your approved reply on Google. Open Reviews to try again or post it yourself."

"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d $DB -q > /dev/null 2>&1 && ok "rolls back" || bad "rollback"
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d $DB -q > /dev/null 2>&1 && ok "rolls back again (nothing to do)" || bad "second rollback"
check "production's version, byte for byte" "$(md5)" "$PROD"
"${PS[@]}" -d $DB -f "$F" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "reapply"
q "do \$\$ begin execute replace(pg_get_functiondef('$SIG'::regprocedure), 'Open Reviews', 'Open the Reviews page'); end \$\$" > /dev/null
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d $DB -q 2>&1); [[ "$out" == *ROLLBACK_DRIFT* ]] && ok "the rollback refuses a function changed since" || bad "drift: $out"
build
q "do \$\$ begin execute replace(pg_get_functiondef('$SIG'::regprocedure), 'Open Reviews', 'Open the Reviews page'); end \$\$" > /dev/null
out=$("${PS[@]}" -d $DB -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && ok "a changed function stops the file" || bad "mismatch: $out"

echo; echo "$n passed, $fails failed"; [ $fails -eq 0 ]
