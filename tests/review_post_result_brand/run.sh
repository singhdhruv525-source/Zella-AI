#!/usr/bin/env bash
# sql/zella_review_post_result_brand.sql on an ISOLATED copy of production's schema (tests/lib/build_live.sh; never
# production). Test data only. The owners' alert after 5 failed posts names "Zella Voice" in full (NN-12, BRD-1); nothing
# else in zella_review_post_result changes. Checks: runs only at read committed; a changed function stops it; applies
# twice; the alert's words; only that text differs from production's version; the rollback (twice) restores production's
# version byte for byte and refuses a function changed since.
#   tests/review_post_result_brand/run.sh      (env DB / ZT_DB and ZPG_TEMPLATE: run-unique names by default)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=${DB:-${ZT_DB:-zgbrand_$ZSFX}}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zgbrand_tpl_$ZSFX}
F="$REPO/sql/zella_review_post_result_brand.sql"; RB="$REPO/sql/rollback/zella_review_post_result_brand_rollback.sql"
PS=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
PQ=("${PS[@]}" -d postgres)
# Test database names claimed for the whole run, dropped only by the OIDs this run recorded: the shared name claim
# (tests/lib/name_claim.sh, #740), which owns the EXIT trap
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
n=0; fails=0; ok() { n=$((n + 1)); echo "PASS $*"; }; bad() { fails=$((fails + 1)); echo "FAIL $*"; }
check() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1: wanted [$3], got [$2]"; fi; }
q() { "${PS[@]}" -d $DB -c "$1"; }
SIG="public.zella_review_post_result(uuid,integer)"; PROD=1d925f2bb1c774a3fd2989c576e0484e
md5() { q "select md5(pg_get_functiondef('$SIG'::regprocedure))"; }
# a fresh copy of production under the claim: the last copy (if any) is dropped by the OID recorded at its build, then
# built again and its OID recorded (also after a failed build)
build() {
  zclaim_check
  zclaim_drop "$ZCLAIM_DB" "$ZCLAIM_DB_OID" 0
  local o; o=$(zclaim_oid "$ZCLAIM_DB") && [ -z "$o" ] || { echo "FAIL the last copy of $ZCLAIM_DB is still there; nothing more is built"; exit 1; }
  ZCLAIM_DB_OID=""
  zclaim_build > /dev/null || { echo "could not build $DB"; exit 1; }
  [ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
  [ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept"; exit 1; }; }

build
check "the copy has production's version" "$(md5)" "$PROD"
out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${PS[@]}" -d $DB -f "$F" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "runs only at read committed" || bad "isolation: $out"
"${PS[@]}" -d $DB -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${PS[@]}" -d $DB -f "$F" 2>&1 | grep -m1 ERROR)"; exit 1; }
AFTER=$(md5); "${PS[@]}" -d $DB -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "second apply"
check "the second apply changes nothing" "$(md5)" "$AFTER"
# a re-run accepts only the exact pair: this file's version and its archived original whole (as #267 and #291); a changed
# archive text or stored md5 is refused, nothing changed (owner review of #270). Each change is undone
AW="migration = 'zella_review_post_result_brand' and signature = '$SIG'"
q "update public.zella_function_archive set definition = definition || ' ' where $AW" > /dev/null
out=$("${PS[@]}" -d $DB -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(md5)" = "$AFTER" ] && ok "a re-run refuses an archived original whose text changed" || bad "re-run, archive text: $out"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where $AW" > /dev/null
q "update public.zella_function_archive set definition_md5 = md5('other') where $AW" > /dev/null
out=$("${PS[@]}" -d $DB -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(md5)" = "$AFTER" ] && ok "a re-run refuses an archived original whose stored md5 changed" || bad "re-run, archive md5: $out"
q "update public.zella_function_archive set definition_md5 = md5(definition) where $AW" > /dev/null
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

# the archived original is run only when its stored md5 and the md5 of its text are both production's (rollback
# hardening): a changed archive text, an archive row of another original, or a missing one is refused, nothing changed
rbo() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d $DB -q 2>&1; }
q "update public.zella_function_archive set definition = definition || ' ' where $AW" > /dev/null
out=$(rbo); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(md5)" = "$AFTER" ] && ok "a changed archive text is refused, nothing changed" || bad "archive text: $out"
q "update public.zella_function_archive set definition_md5 = md5(definition) where $AW" > /dev/null
out=$(rbo); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(md5)" = "$AFTER" ] && ok "an archive row of another original is refused, nothing changed" || bad "archive pair: $out"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1), definition_md5 = '$PROD' where $AW" > /dev/null
q "alter table public.zella_function_archive rename to zella_function_archive_held" > /dev/null
q "create table public.zella_function_archive as select * from public.zella_function_archive_held where not ($AW)" > /dev/null
out=$(rbo); [[ "$out" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(md5)" = "$AFTER" ] && ok "a missing archived original is refused, nothing changed" || bad "archive missing: $out"
q "drop table public.zella_function_archive" > /dev/null; q "alter table public.zella_function_archive_held rename to zella_function_archive" > /dev/null
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d $DB -q > /dev/null 2>&1 && ok "rolls back" || bad "rollback"
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d $DB -q > /dev/null 2>&1 && ok "rolls back again (nothing to do)" || bad "second rollback"
check "production's version, byte for byte" "$(md5)" "$PROD"
# a drifted archive row is refused even when the function is already the original
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_review_post_result_brand', '$SIG', 'select 1', md5('select 1'))" > /dev/null
out=$(rbo); [[ "$out" == *ROLLBACK_DRIFT* ]] && ok "a drifted archive row is refused when the function is already the original" || bad "drift at original: $out"
q "delete from public.zella_function_archive where $AW" > /dev/null
"${PS[@]}" -d $DB -f "$F" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "reapply"
q "do \$\$ begin execute replace(pg_get_functiondef('$SIG'::regprocedure), 'Open Reviews', 'Open the Reviews page'); end \$\$" > /dev/null
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d $DB -q 2>&1); [[ "$out" == *ROLLBACK_DRIFT* ]] && ok "the rollback refuses a function changed since" || bad "drift: $out"
build
# an archive row of this file already there that isn't production's version is refused at the first apply, never kept
# by "on conflict do nothing" (owner review of #270, as #267)
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_review_post_result_brand', '$SIG', 'stale', md5('stale'))" > /dev/null
out=$("${PS[@]}" -d $DB -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(md5)" = "$PROD" ] && ok "a stale archive row is refused at the first apply, nothing changed" || bad "stale archive: $out"
q "delete from public.zella_function_archive where $AW" > /dev/null
q "do \$\$ begin execute replace(pg_get_functiondef('$SIG'::regprocedure), 'Open Reviews', 'Open the Reviews page'); end \$\$" > /dev/null
out=$("${PS[@]}" -d $DB -f "$F" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && ok "a changed function stops the file" || bad "mismatch: $out"

echo; echo "$n passed, $fails failed"; ZCLAIM_STATUS=$([ $fails -eq 0 ] && echo 0 || echo 1); exit "$ZCLAIM_STATUS"
