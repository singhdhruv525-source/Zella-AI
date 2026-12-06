#!/usr/bin/env bash
# sql/zella_callback_customer.sql on ISOLATED copies of production's database (tests/lib/build_live.sh), never production
# (QA-1). Made up people and numbers (SEC-4); nothing is sent (NN-3). Checks:
#   - the behavior file (behavior.sql) fails on production as it is (the findings are real) and passes after the file;
#   - read committed only; applies twice; grants and owners of the two functions unchanged;
#   - a changed function or index stops the file and the rollback, changing nothing;
#   - two sessions at once: the same customer's second request waits and is merged; another customer's isn't blocked;
#   - the rollback refuses while two customers have live callbacks on one number (CALLBACKS_SPLIT), then restores
#     production's structure exactly, twice; the file applies again;
#   - every version it accepts: on sql/zella_contact_window.sql, sql/zella_tool_policy_shared.sql (on production and on
#     contact_window), sql/zella_emergency_alert_email.sql and #678's sql/zella_message_caller_match.sql (from its branch,
#     on each of production, tool_policy_shared and the emergency alert email file) the file applies and the behavior
#     passes; any of those files coming after it refuses (VERSION_MISMATCH) and changes nothing.
#   ZTEST_DB (default zcb_cust_$$) and ZPG_TEMPLATE (default zlive) choose the names; every database made here is dropped.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; HERE="$REPO/tests/callback_customer"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zcb_cust_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
M="$REPO/sql/zella_callback_customer.sql"; R="$REPO/sql/rollback/zella_callback_customer_rollback.sql"
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
made=()
cleanup() { for d in "${made[@]}"; do "${P[@]}" -d postgres -c "drop database if exists \"$d\" with (force)" > /dev/null 2>&1; done; }
trap cleanup EXIT
err() { "${P[@]}" -d "$1" -f "$2" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1; }   # first error code of a file run, empty if none
q() { "${P[@]}" -d "$1" -c "$2" 2>&1 | tail -1; }
fp() { "${P[@]}" -d "$1" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
behavior() { "${P[@]}" -d "$1" -f "$HERE/behavior.sql" 2>&1 | grep -E '^ALL PASSED$|FAILED|ERROR' | head -1; }
acl="select string_agg(p.proname || ':' || coalesce(p.proacl::text, '') || ':' || p.proowner::regrole::text, ',' order by p.proname)
       from pg_proc p where p.oid in ('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'::regprocedure,
                                      'public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure)"
fresh() { zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$1" || exit 1; made+=("$1"); "$REPO/tests/lib/build_live.sh" "$1" > /dev/null || { bad "build $1"; return 1; }; }

fresh "$DB" || exit 1
before=$(fp "$DB"); before_acl=$(q "$DB" "$acl")
[ "$(behavior "$DB")" != "ALL PASSED" ] && ok "the behavior fails on production as it is (a second customer's request is merged into the first's)" || bad "the behavior passed without the file"
[ "$("${P[@]}" -d "$DB" -c 'set default_transaction_isolation = serializable' -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1)" = "ISOLATION_REQUIRED" ] \
  && [ "$(fp "$DB")" = "$before" ] && ok "refuses outside read committed, changing nothing" || bad "isolation guard"
[ "$(err "$DB" "$M")" = "" ] && ok "applies on production's state" || bad "apply: $("${P[@]}" -d "$DB" -f "$M" 2>&1 | grep -m1 ERROR)"
after=$(fp "$DB")
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies twice; the second run changes nothing (DB-2)" || bad "second apply"
[ "$(q "$DB" "$acl")" = "$before_acl" ] && ok "grants and owners of both functions unchanged" || bad "grants changed: $(q "$DB" "$acl")"
case "$(behavior "$DB")" in "ALL PASSED") ok "behavior: $("${P[@]}" -d "$DB" -f "$HERE/behavior.sql" 2>&1 | grep -c '^PASS ') checks pass";; *) bad "behavior: $(behavior "$DB")";; esac

# two sessions at once (read committed, as every request runs)
seed="insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('0c600000-0000-0000-0000-0000000000a1', 'Race', 'UTC', true, 'active');
  insert into public.customers (id, business_id, first_name, phone) values
    ('0c600000-0000-0000-0000-0000000000c1', '0c600000-0000-0000-0000-0000000000a1', 'One', '+15555550701'),
    ('0c600000-0000-0000-0000-0000000000c2', '0c600000-0000-0000-0000-0000000000a1', 'Two', '+15555550701');"
mk() { echo "select public.zella_create_callback('0c600000-0000-0000-0000-0000000000a1', '+15555550701', 'requested', 'normal', '$2', null, '0c600000-0000-0000-0000-0000000000c$1', null, null, 'staff');"; }
race() {   # $1 customer of the first (held) session, $2 customer of the second
  q "$DB" "delete from public.callbacks where business_id = '0c600000-0000-0000-0000-0000000000a1'" > /dev/null
  ( "${P[@]}" -d "$DB" -c "begin" -c "$(mk "$1" first)" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) & h=$!
  sleep 0.7
  start=$(date +%s%N); "${P[@]}" -d "$DB" -c "$(mk "$2" second)" > /dev/null 2>&1; waited=$(( ($(date +%s%N) - start) / 1000000 ))
  wait $h
  echo "$waited $(q "$DB" "select count(*) || ':' || string_agg(right(customer_id::text, 2) || '=' || summary, ',' order by summary) from public.callbacks
                            where business_id = '0c600000-0000-0000-0000-0000000000a1' and status = 'scheduled'")"
}
q "$DB" "$seed" > /dev/null
set -- $(race 1 1)
[ "${1:-0}" -ge 900 ] && [ "${2:-}" = "1:c1=second" ] && ok "two requests at once from the same customer: the second waits, then is merged (one callback)" || bad "same customer race: waited ${1:-?} ms, rows ${2:-?}"
set -- $(race 1 2)
[ "${1:-9999}" -lt 900 ] && [ "${2:-}" = "2:c1=first,c2=second" ] && ok "two requests at once from two customers on one number: neither waits for the other or is merged" || bad "two customers race: waited ${1:-?} ms, rows ${2:-?}"

q "$DB" "delete from public.callbacks where business_id = '0c600000-0000-0000-0000-0000000000a1'" > /dev/null
after=$(fp "$DB")   # the applied state, with the race's business and customers kept for the rollback check below
# drift: a changed function or index stops the file and the rollback, changing nothing
CC="'public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'::regprocedure"
cc_def=$("${P[@]}" -d "$DB" -c "select pg_get_functiondef($CC)")
q "$DB" "do \$\$ begin execute regexp_replace(pg_get_functiondef($CC), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
drift=$(fp "$DB")
[ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && [ "$(fp "$DB")" = "$drift" ] && ok "a changed zella_create_callback stops the file (VERSION_MISMATCH), changing nothing" || bad "function drift (file)"
[ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$drift" ] && ok "and stops the rollback (ROLLBACK_DRIFT), changing nothing" || bad "function drift (rollback)"
printf '%s;\n' "$cc_def" | "${P[@]}" -d "$DB" -f - > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not restore the function"
q "$DB" "drop index public.callbacks_one_live_customer_idx; create unique index callbacks_one_live_customer_idx on public.callbacks (business_id, reason) where contact_number is not null" > /dev/null
drift=$(fp "$DB")
[ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && [ "$(fp "$DB")" = "$drift" ] && ok "a different index under the new name stops the file (VERSION_MISMATCH), changing nothing" || bad "index drift"
q "$DB" "drop index public.callbacks_one_live_customer_idx; create unique index callbacks_one_live_customer_idx on public.callbacks
  (business_id, (public.zella_digits(contact_number)), reason, (coalesce(customer_id, '00000000-0000-0000-0000-000000000000'::uuid)))
  where contact_number is not null and status not in ('completed', 'cancelled', 'needs_review')" > /dev/null
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] || bad "could not restore after the drift checks"

# a pre-baseline bootstrap file run again (sql/zella_run_all.sql, sql/zella_workflows.sql) brings the old index back; this
# file run again drops it and the behavior holds (senior backend review)
q "$DB" "create unique index if not exists callbacks_one_live_idx on public.callbacks (business_id, public.zella_digits(contact_number), reason)
  where contact_number is not null and status not in ('completed','cancelled','needs_review')" > /dev/null
[ "$(err "$DB" "$M")" = "" ] && [ "$(q "$DB" "select to_regclass('public.callbacks_one_live_idx') is null")" = t ] && [ "$(behavior "$DB")" = "ALL PASSED" ] \
  && ok "if the old index comes back, running the file again drops it and the behavior holds" || bad "old index back"
# rollback: refused while two customers have live callbacks on one number; then exact, twice; the file applies again
"${P[@]}" -d "$DB" -c "$(mk 1 one)" -c "$(mk 2 two)" > /dev/null
split=$(fp "$DB")
[ "$(err "$DB" "$R")" = "CALLBACKS_SPLIT" ] && [ "$(fp "$DB")" = "$split" ] && ok "the rollback refuses while two customers have live callbacks on one number (CALLBACKS_SPLIT), changing nothing" || bad "split refusal: $(err "$DB" "$R")"
q "$DB" "delete from public.callbacks where business_id = '0c600000-0000-0000-0000-0000000000a1'; delete from public.customers where business_id = '0c600000-0000-0000-0000-0000000000a1'; delete from public.businesses where id = '0c600000-0000-0000-0000-0000000000a1'" > /dev/null
[ "$(err "$DB" "$R")" = "" ] && [ "$(err "$DB" "$R")" = "" ] && [ "$(fp "$DB")" = "$before" ] && [ "$(q "$DB" "$acl")" = "$before_acl" ] \
  && ok "the rollback, run twice, restores production's structure exactly (grants and owners too)" || bad "rollback not exact"
[ "$(q "$DB" "select count(*) from public.zella_function_archive where migration = 'zella_callback_customer'")" = 0 ] && ok "the rollback leaves no archive row" || bad "archive rows left"
[ "$(behavior "$DB")" != "ALL PASSED" ] && ok "after the rollback the findings are back (the behavior fails)" || bad "behavior passed after the rollback"
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies again after the rollback" || bad "reapply"

# every version the file accepts, and the files it must come after refusing when they come later
SRC=$(mktemp -d); trap 'cleanup; rm -rf "$SRC"' EXIT
git -C "$REPO" show origin/claude/message-caller-match:sql/zella_message_caller_match.sql > "$SRC/zella_message_caller_match.sql" 2> /dev/null \
  || bad "could not read #678's file from origin/claude/message-caller-match"
CWPRE="zella_customer_timezone zella_reminder_times zella_usage_month zella_admin_access_safety zella_live_switches"
chain() {   # $1 database, then file paths in order; echoes the first failing file and its error code
  local d=$1; shift; for f in "$@"; do e=$(err "$d" "$f"); [ -z "$e" ] || { echo "$(basename "$f"):$e"; return; }; done; }
s() { echo "$REPO/sql/$1.sql"; }
n=0
git -C "$REPO" show origin/claude/one-callback-per-transfer:sql/zella_one_callback_per_transfer.sql > "$SRC/zella_one_callback_per_transfer.sql" 2> /dev/null \
  || bad "could not read #278's file from origin/claude/one-callback-per-transfer"
for combo in "cw" "t" "cwt" "e" "m" "mt" "me" "t8" "cwt8"; do
  n=$((n + 1)); V="${DB}_v$n"; fresh "$V" || continue
  files=()
  case $combo in *cw*) for f in $CWPRE zella_contact_window; do files+=("$(s $f)"); done;; esac
  case $combo in t|cwt|e|mt|me|t8|cwt8) files+=("$(s zella_tool_policy_shared)");; esac
  case $combo in *8) files+=("$SRC/zella_one_callback_per_transfer.sql");; esac
  case $combo in e|me) files+=("$(s zella_emergency_alert_email)");; esac
  case $combo in m|mt|me) files+=("$SRC/zella_message_caller_match.sql");; esac
  r=$(chain "$V" "${files[@]}" "$M")
  b=$(behavior "$V")
  [ -z "$r" ] && [ "$b" = "ALL PASSED" ] && ok "on [$combo]: applies after those files and the behavior passes" || bad "on [$combo]: chain [$r] behavior [$b]"
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null
done
# the other order: each of those files coming after this one refuses and changes nothing
for f in zella_contact_window zella_tool_policy_shared zella_message_caller_match zella_one_callback_per_transfer; do
  n=$((n + 1)); V="${DB}_v$n"; fresh "$V" || continue
  pre=(); [ $f = zella_contact_window ] && for x in $CWPRE; do pre+=("$(s $x)"); done
  [ $f = zella_one_callback_per_transfer ] && pre+=("$(s zella_tool_policy_shared)")
  r=$(chain "$V" "${pre[@]}" "$M"); [ -z "$r" ] || bad "order check for $f: $r"
  snap=$(fp "$V"); src=$(s $f); case $f in zella_message_caller_match|zella_one_callback_per_transfer) src="$SRC/$f.sql";; esac
  e=$(err "$V" "$src")
  [ "$e" = "VERSION_MISMATCH" ] && [ "$(fp "$V")" = "$snap" ] && [ "$(behavior "$V")" = "ALL PASSED" ] \
    && ok "$f after this file refuses (VERSION_MISMATCH) and the fix stays" || bad "$f after this file: [$e]"
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null
done

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
