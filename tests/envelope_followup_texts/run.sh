#!/usr/bin/env bash
# The work envelope for follow-up texts (sql/zella_envelope_followup_texts.sql; F-06 queue 2, TEN-13): apply, apply again,
# guards, rollback (exact: production's structure fingerprint comes back), rollback again, apply again, and that it
# works in either order with the unapplied sql/zella_contact_window.sql (which replaces the claim base and both old
# completions this file wraps). The behavior checks are tests/tenant_isolation/suite/work_envelope_followup_texts_test.sql
# (run here too).
# Isolated server only, never production (QA-1); fake data only (SEC-4); nothing is sent (NN-3).
#   tests/envelope_followup_texts/run.sh   ZTEST_DB (default zt4_envelope_ft) and ZTEST_DB_cw are dropped by exact name
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt4_live}
DB=${ZTEST_DB:-zt4_envelope_ft}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
M="$REPO/sql/zella_envelope_followup_texts.sql"; R="$REPO/sql/rollback/zella_envelope_followup_texts_rollback.sql"
fails=0; passes=0
ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
err() { "${P[@]}" -d "$1" -f "$2" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1; }   # first error code of a file run, empty if none
fp() { "${P[@]}" -d "$1" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
q() { "${P[@]}" -d "$1" -c "$2" 2>&1 | tail -1; }
behavior() { { echo '\set ON_ERROR_STOP on'; echo 'begin;'; cat "$REPO/tests/tenant_isolation/suite/fixture.sql" "$REPO/tests/tenant_isolation/suite/work_envelope_followup_texts_test.sql"; echo 'rollback;'; } | "${P[@]}" -d "$1" -f - 2>&1 | grep -E '^PASS|ERROR' | head -1; }
# the service role's execute on the three claims that hand out a text without an envelope: the old text claim, its inner
# base and the generic claim of every channel ("fff" after the file, "ttt" after its rollback)
grants="select string_agg(left(has_function_privilege('service_role', f, 'execute')::text, 1), '' order by f) from unnest(array[
  'public.zella_claim_followup_tasks(integer,text[])', 'public.zella_claim_followup_texts(integer,text[])', 'public.zella_claim_followup_texts_base(integer,text[])']) f"

"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
before=$(fp "$DB")
[ "$(err "$DB" "$M")" = "" ] && ok "applies on production's state" || bad "apply"
[ "$(err "$DB" "$M")" = "" ] && ok "applies twice (DB-2)" || bad "second apply"
[ "$(q "$DB" "$grants")" = "fff" ] && ok "old claim, its base and the generic claim closed to the service role" || bad "a claim without an envelope still granted: $(q "$DB" "$grants")"
case "$(behavior "$DB")" in PASS*) ok "behavior (suite file)";; *) bad "behavior: $(behavior "$DB")";; esac
# isolation level guard
[ "$("${P[@]}" -d "$DB" -c 'set default_transaction_isolation = serializable' -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1)" = "ISOLATION_REQUIRED" ] \
  && ok "refuses outside read committed" || bad "isolation guard"
# a rollback never strands a live claim
Z=7e000000-0000-4000-8000-0000000009
"${P[@]}" -d "$DB" -c "insert into public.businesses (id, name) values ('${Z}0f', 'Rollback check business');
  insert into public.followup_tasks (business_id, kind, channel, due_at, status, claim_token_hash, claim_expires_at)
  values ('${Z}0f', 'reply_help', 'sms', now(), 'in_progress', repeat('a', 64), now() + interval '10 minutes')" > /dev/null \
  || bad "could not set up the ROWS_CLAIMED case"
[ "$(err "$DB" "$R")" = "ROWS_CLAIMED" ] && ok "rollback refuses while a task holds a claim" || bad "ROWS_CLAIMED"
"${P[@]}" -d "$DB" -c "delete from public.businesses where id = '${Z}0f'" > /dev/null
# drift guard: a changed new function stops the rollback
"${P[@]}" -d "$DB" -c "create or replace function public.zella_skip_followup_task(p_task_id uuid, p_business_id uuid, p_claim_token text, p_reason text) returns text language sql as \$\$ select 'x' \$\$" > /dev/null
[ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && ok "rollback refuses a drifted function" || bad "ROLLBACK_DRIFT"
[ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && ok "apply refuses a drifted function (DB-3)" || bad "VERSION_MISMATCH"
"${P[@]}" -d "$DB" -c "drop function public.zella_skip_followup_task(uuid,uuid,text,text)" > /dev/null && "${P[@]}" -d "$DB" -f "$M" > /dev/null 2>&1
[ "$(err "$DB" "$R")" = "" ] && ok "rolls back" || bad "rollback"
[ "$(fp "$DB")" = "$before" ] && ok "rollback is exact: production's fingerprint is back" || bad "rollback left a difference"
[ "$(q "$DB" "$grants")" = "ttt" ] && ok "the three claims granted again" || bad "claim grants not restored: $(q "$DB" "$grants")"
[ "$(err "$DB" "$R")" = "" ] && ok "rolls back twice" || bad "second rollback"
[ "$(err "$DB" "$M")" = "" ] && ok "applies again after rollback" || bad "reapply"
case "$(behavior "$DB")" in PASS*) ok "behavior after reapply";; *) bad "behavior after reapply";; esac
"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null

# either order with sql/zella_contact_window.sql (not applied yet; it replaces the inner claim, which this file wraps)
CW="${DB}_cw"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$CW" || exit 1
for order in "envelope first" "contact window first"; do
  "$REPO/tests/lib/build_live.sh" "$CW" > /dev/null || { bad "build $CW"; continue; }
  pre=""; for f in zella_customer_timezone zella_reminder_times zella_usage_month zella_admin_access_safety zella_live_switches; do
    [ "$(err "$CW" "$REPO/sql/$f.sql")" = "" ] || pre="$pre $f"; done
  if [ "$order" = "envelope first" ]; then a=$(err "$CW" "$M"); b=$(err "$CW" "$REPO/sql/zella_contact_window.sql")
  else a=$(err "$CW" "$REPO/sql/zella_contact_window.sql"); b=$(err "$CW" "$M"); fi
  [ -z "$pre$a$b" ] && ok "$order: both apply" || bad "$order: prerequisites [$pre] first [$a] second [$b]"
  [ "$(q "$CW" "$grants")" = "fff" ] && ok "$order: old claim stays closed" || bad "$order: old claim open"
  case "$(behavior "$CW")" in PASS*) ok "$order: behavior";; *) bad "$order: behavior: $(behavior "$CW")";; esac
  "${P[@]}" -d postgres -c "drop database if exists \"$CW\"" > /dev/null
done
echo "$passes passed, $fails failed"; [ $fails = 0 ]
