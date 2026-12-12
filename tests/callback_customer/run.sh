#!/usr/bin/env bash
# sql/zella_callback_customer.sql on ISOLATED copies of production's database (tests/lib/build_live.sh), never production
# (QA-1). Made up people and numbers (SEC-4); nothing is sent (NN-3). Checks:
#   - the behavior file (behavior.sql) fails on production as it is (the findings are real) and passes after the file;
#   - read committed only; applies twice; grants and owners of the two functions unchanged;
#   - a changed function or index stops the file and the rollback, changing nothing;
#   - two sessions at once: the same customer's second request waits and is merged; another customer's isn't blocked;
#   - the rollback refuses while two customers have live callbacks on one number (CALLBACKS_SPLIT), then restores
#     production's structure exactly, twice; the file applies again;
#   - every version it accepts (main's only, conduct 20): on sql/zella_contact_window.sql, sql/zella_tool_policy_shared.sql
#     (on production and on contact_window) and sql/zella_emergency_alert_email.sql the file applies and the behavior
#     passes; each of those files coming after it refuses (VERSION_MISMATCH) and changes nothing, unless it was rebuilt
#     on top of this file (owner decision D-258): then it applies, gives exactly this file's md5s on its versions, and the
#     behavior still passes (AFTER_OK, below).
#   ZTEST_DB (default zcb_cust_$$) and ZPG_TEMPLATE (default zlive) choose the names; every database made here is dropped.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; HERE="$REPO/tests/callback_customer"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zcb_cust_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
M="$REPO/sql/zella_callback_customer.sql"; R="$REPO/sql/rollback/zella_callback_customer_rollback.sql"
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# every database this run makes is recorded by its OID once it exists, and only that very database is dropped (the
# MADE/dropmade pattern of tests/security/run.sh): a name that already exists is refused, never dropped or rebuilt
# (build_live.sh drops its target first). Each name is taken with create database, which fails when it exists. Two
# drops (after the scheduling edit check and in the rebuilt files loop) are still by name: they sit next to the block
# #731, #733 and #734 share, so changing them here would stop those three merging in any order; each drops only a
# name this run took with create database moments before
declare -A MADE=()
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
mark() { local o; o=$(dboid "$1") || { echo "FAIL $1: its OID could not be read; if this run made it, drop it by this exact name"; exit 1; }
  if [ -n "$o" ]; then MADE[$1]=$o; else unset "MADE[$1]"; fi; }
claim() { zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$1" || exit 1
  [ -z "$(dboid "$1")" ] && "${P[@]}" -d postgres -c "create database \"$1\"" > /dev/null 2>&1 \
    || { echo "REFUSED: $1 already exists (or could not be made); this suite uses only databases it creates: set ZTEST_DB to a new name" >&2; exit 1; }
  mark "$1"; }
dropmade() { local o rec=${MADE[$1]:-}; unset "MADE[$1]"; [[ "$rec" =~ ^[0-9]+$ ]] || return 0
  o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked; drop it by this exact name if it is this run's"; return 1; }
  [ "$o" = "$rec" ] || return 0   # gone, or another database of that name since: never dropped
  "${P[@]}" -d postgres -c "drop database if exists \"$1\" with (force)" > /dev/null 2>&1 && [ -z "$(dboid "$1")" ] \
    || { echo "FAIL cleanup: $1 could not be dropped; drop it by this exact name"; return 1; }; }
trap 'rc=$?; for d in "${!MADE[@]}"; do dropmade "$d" || rc=1; done; exit $rc' EXIT
# every name this run will make (the longest suffix is _n678), checked before anything is built: a name too long or one
# that already exists stops the suite here, never halfway
for n in "$DB" "${DB}_n678" "${DB}_nd" "${DB}_ps1" "${DB}_ps2" "${DB}_se" "${DB}_v1" "${DB}_v2" "${DB}_v3" "${DB}_v4" "${DB}_v5" "${DB}_v6" "${DB}_v7" "${DB}_v8" "${DB}_now"; do
  zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || { echo "REFUSED: ZTEST_DB is too long for the names this suite derives from it ($n)" >&2; exit 1; }
  [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists; this suite uses only databases it creates: set ZTEST_DB to a new name" >&2; exit 1; }
done
err() { "${P[@]}" -d "$1" -f "$2" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: .*/ERROR/p' | head -1; }   # first error code of a file run (ERROR for one without a code), empty if none
q() { "${P[@]}" -d "$1" -c "$2" 2>&1 | tail -1; }
fp() { "${P[@]}" -d "$1" -f "$REPO/sql/live/fingerprint.sql" | md5sum; }
behavior() { "${P[@]}" -d "$1" -f "$HERE/behavior.sql" 2>&1 | grep -E '^ALL PASSED$|FAILED|ERROR' | head -1; }
acl="select string_agg(p.proname || ':' || coalesce(p.proacl::text, '') || ':' || p.proowner::regrole::text, ',' order by p.proname)
       from pg_proc p where p.oid in ('public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'::regprocedure,
                                      'public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure,
                                      'public.zella_staff_create_callback(uuid,text,text,timestamp with time zone,uuid,text)'::regprocedure)"
# the same unknown caller ID leaving two phone messages, each in its own transaction as real calls are: one callback,
# with the second message (owner, 6 Dec 2026). On #678's message path its check must keep this merge. With this file,
# #678's cases 16 and 16b change as the owner decided: the earlier callback keeps its words, and the said number (or
# the new lead) gets a callback of its own.
two_messages() {   # $1 database; echoes "count:second-message-kept"
  local d=$1 Y=0c900000-0000-0000-0000-0000000000
  "${P[@]}" -d "$d" -c "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('${Y}a1', 'Two messages', 'UTC', true, 'active');
    insert into public.calls (id, business_id, direction, status, from_number, external_call_id) values ('${Y}d1', '${Y}a1', 'inbound', 'answered', '+15555550668', 'two-msg-call')" > /dev/null
  for m in "First note" "Second note"; do
    "${P[@]}" -d "$d" -c "select public.zella_ai_voice('two-msg-call', '${Y}a1', 'message', '{\"message\": \"$m\", \"phone\": \"+15555550668\", \"name\": \"Sam Lowe\"}')" > /dev/null
  done
  # and a message saying a number nobody has, which already has an earlier caller's live callback: that callback keeps
  # its words; the said number is a callback of its own (owner, 6 Dec 2026: a spoken number stays separate)
  "${P[@]}" -d "$d" -c "insert into public.callbacks (business_id, customer_id, reason, status, contact_number, summary, due_at, created_by, created_at)
    select '${Y}a1', null, x, 'scheduled', '+15555550667', 'Earlier caller', now() + interval '1 hour', 'ai', now() - interval '1 hour' from unnest(array['requested', 'after_hours']) x" > /dev/null
  "${P[@]}" -d "$d" -c "select public.zella_ai_voice('two-msg-call', '${Y}a1', 'message', '{\"message\": \"Said number\", \"phone\": \"+15555550667\", \"name\": \"Al Fox\"}')" > /dev/null
  "${P[@]}" -d "$d" -c "select (select count(*) || ':' || coalesce(bool_and(summary like '%Second note%' and customer_id is null), false) from public.callbacks
      where business_id = '${Y}a1' and contact_number = '+15555550668' and status not in ('completed', 'cancelled', 'needs_review'))
    || ':' || (select count(*) filter (where summary = 'Earlier caller') || '/' || count(*) filter (where summary like '%Said number%' and contact_unverified)
      from public.callbacks where business_id = '${Y}a1' and contact_number = '+15555550667' and status not in ('completed', 'cancelled', 'needs_review'))" | tail -1
  "${P[@]}" -d "$d" -c "delete from public.callbacks where business_id = '${Y}a1'; delete from public.call_messages where business_id = '${Y}a1';
    delete from public.calls where business_id = '${Y}a1'; delete from public.businesses where id = '${Y}a1'" > /dev/null
}
# production's state plus main's files this one comes after: sql/zella_callback_scheduling_edit.sql (the viewer fix for
# Add callback, TEN-9, which this file's behavior checks) and sql/zella_message_caller_match.sql (#678: the message
# path never trusts a spoken number; this file requires it, CodeAnt P1 on #725). $2: "se" for production plus
# scheduling_edit only (the caller then applies #678 in its place in a chain), "bare" for production alone
SE="$REPO/sql/zella_callback_scheduling_edit.sql"; MCM="$REPO/sql/zella_message_caller_match.sql"
# the base is production just before #678 (--until), as before both were applied on 7 Dec 2026 (sql/MANIFEST lists them):
# this suite applies #678 itself, or leaves it out on purpose
fresh() { claim "$1"; "$REPO/tests/lib/build_live.sh" "$1" --until zella_message_caller_match > /dev/null; local rc=$?; mark "$1"; [ $rc = 0 ] || { bad "build $1"; return 1; }
  [ "${2:-}" = bare ] || [ -z "$(err "$1" "$SE")" ] || { bad "scheduling_edit on $1"; return 1; }
  [ -n "${2:-}" ] || [ -z "$(err "$1" "$MCM")" ] || { bad "message_caller_match on $1"; return 1; }; }

# a zella_ai_voice without #678 still links a phone message to whoever has the number the caller says: this file
# refuses it (VERSION_MISMATCH) and changes nothing, rather than leave that path open (CodeAnt P1 on #725)
V="${DB}_n678"; fresh "$V" se && {
  snap=$(fp "$V")
  [ "$(err "$V" "$M")" = "VERSION_MISMATCH" ] && [ "$(fp "$V")" = "$snap" ] \
    && ok "on a zella_ai_voice without #678 (a spoken number still picks a message's customer) the file refuses (VERSION_MISMATCH), changing nothing" || bad "no #678: $(err "$V" "$M")"
  dropmade "$V" || bad "cleanup of $V"; }

# callbacks already on file with numbers that have no digits ("unknown"; made before this file): the new index leaves
# them out, as the old one did (their key was null), so the file applies, and the rollback doesn't count them as a
# split (CodeAnt on #725)
V="${DB}_nd"; fresh "$V" && {
  q "$V" "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('0c700000-0000-0000-0000-0000000000a1', 'No digits', 'UTC', true, 'active');
    insert into public.callbacks (business_id, reason, status, contact_number, summary, due_at, created_by) values
      ('0c700000-0000-0000-0000-0000000000a1', 'requested', 'scheduled', 'unknown', 'one', now(), 'staff'),
      ('0c700000-0000-0000-0000-0000000000a1', 'requested', 'scheduled', 'n/a', 'two', now(), 'staff')" > /dev/null
  e1=$(err "$V" "$M"); e2=$(err "$V" "$R")
  [ -z "$e1" ] && [ -z "$e2" ] && [ "$(q "$V" "select count(*) from public.callbacks where business_id = '0c700000-0000-0000-0000-0000000000a1' and status = 'scheduled'")" = 2 ] \
    && ok "callbacks on file with numbers that have no digits neither stop the file nor make its rollback refuse; both stay" || bad "digitless rows: file [$e1] rollback [$e2]"
  dropmade "$V" || bad "cleanup of $V"; }

fresh "$DB" || exit 1
before=$(fp "$DB"); before_acl=$(q "$DB" "$acl")
[ "$(behavior "$DB")" != "ALL PASSED" ] && ok "the behavior fails on production as it is (a second customer's request is merged into the first's)" || bad "the behavior passed without the file"
[ "$("${P[@]}" -d "$DB" -c 'set default_transaction_isolation = serializable' -f "$M" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1)" = "ISOLATION_REQUIRED" ] \
  && [ "$(fp "$DB")" = "$before" ] && ok "refuses outside read committed, changing nothing" || bad "isolation guard"
[ "$(err "$DB" "$M")" = "" ] && ok "applies on production's state" || bad "apply: $("${P[@]}" -d "$DB" -f "$M" 2>&1 | grep -m1 ERROR)"
after=$(fp "$DB")
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] && ok "applies twice; the second run changes nothing (DB-2)" || bad "second apply"
[ "$(q "$DB" "$acl")" = "$before_acl" ] && ok "grants and owners of the functions unchanged" || bad "grants changed: $(q "$DB" "$acl")"
case "$(behavior "$DB")" in "ALL PASSED") ok "behavior: $("${P[@]}" -d "$DB" -f "$HERE/behavior.sql" 2>&1 | grep -c '^PASS ') checks pass";; *) bad "behavior: $(behavior "$DB")";; esac
[ "$(two_messages "$DB")" = "1:true:2/1" ] && ok "an unknown caller leaving two messages from the same caller ID (two transactions) gets one callback, with the second message; a said number beside an earlier caller's callback leaves it as it is and gets its own" || bad "two messages: $(two_messages "$DB")"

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

# two sessions moving callbacks onto the same customer, number and reason at once (a customer merge, an end-of-call
# link), and a new request racing a move: the second waits on the key, then combines; never a unique error (CodeAnt P2
# on #725)
q "$DB" "insert into public.customers (id, business_id, first_name, phone) values ('0c600000-0000-0000-0000-0000000000c3', '0c600000-0000-0000-0000-0000000000a1', 'Three', '+15555550702')" > /dev/null
move_race() {   # $1 the held first statement, $2 the second statement; echoes "second's error|live for c3|combined"
  q "$DB" "delete from public.callbacks where business_id = '0c600000-0000-0000-0000-0000000000a1';
    insert into public.callbacks (id, business_id, customer_id, reason, status, contact_number, summary, due_at, created_by) values
      ('0c600000-0000-0000-0000-0000000000f1', '0c600000-0000-0000-0000-0000000000a1', '0c600000-0000-0000-0000-0000000000c1', 'requested', 'scheduled', '+15555550701', 'one', now(), 'staff'),
      ('0c600000-0000-0000-0000-0000000000f2', '0c600000-0000-0000-0000-0000000000a1', '0c600000-0000-0000-0000-0000000000c2', 'requested', 'scheduled', '+15555550701', 'two', now(), 'staff')" > /dev/null
  ( "${P[@]}" -d "$DB" -c "begin" -c "$1" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) & h=$!
  sleep 0.7
  e=$("${P[@]}" -d "$DB" -c "$2" 2>&1 | grep -o 'ERROR: .*' | head -1)
  wait $h
  echo "${e:-none}|$(q "$DB" "select count(*) from public.callbacks where customer_id = '0c600000-0000-0000-0000-0000000000c3' and status not in ('completed', 'cancelled', 'needs_review')")|$(q "$DB" "select count(*) from public.callbacks where business_id = '0c600000-0000-0000-0000-0000000000a1' and outcome = 'combined'")"
}
mv1="update public.callbacks set customer_id = '0c600000-0000-0000-0000-0000000000c3' where id = '0c600000-0000-0000-0000-0000000000f1'"
mv2="update public.callbacks set customer_id = '0c600000-0000-0000-0000-0000000000c3' where id = '0c600000-0000-0000-0000-0000000000f2'"
r=$(move_race "$mv1" "$mv2")
[ "$r" = "none|1|1" ] && ok "two sessions moving callbacks onto one customer, number and reason at once: the second waits, then combines; no error" || bad "move race: $r"
r=$(move_race "$(mk 3 held)" "$mv2")
[ "$r" = "none|1|1" ] && ok "a new request and a move onto the same key at once: the move waits, then combines; no error" || bad "insert then move race: $r"
r=$(move_race "$mv1" "$(mk 3 later)")
[ "$r" = "none|1|0" ] && ok "a move and then a new request onto the same key at once: the request waits, then merges into it; no error" || bad "move then insert race: $r"
# a merge keeping a customer (it locks that customer first, then moves callbacks onto it) and a request for that
# customer's key at the same moment: one lock order everywhere (the customer, then the key), so no deadlock (backend
# review of 60f5d6fa)
q "$DB" "delete from public.callbacks where business_id = '0c600000-0000-0000-0000-0000000000a1';
  insert into public.callbacks (id, business_id, customer_id, reason, status, contact_number, summary, due_at, created_by) values
    ('0c600000-0000-0000-0000-0000000000f2', '0c600000-0000-0000-0000-0000000000a1', '0c600000-0000-0000-0000-0000000000c2', 'requested', 'scheduled', '+15555550701', 'two', now(), 'staff')" > /dev/null
t2=$(mktemp)
( "${P[@]}" -d "$DB" -c "begin" -c "select 1 from public.customers where id = '0c600000-0000-0000-0000-0000000000c3' for update" -c "select pg_sleep(1.5)" -c "$mv2" -c "commit" > "$t2" 2>&1 ) & h=$!
sleep 0.5
o1=$("${P[@]}" -d "$DB" -c "$(mk 3 during)" 2>&1)
wait $h
o1="$o1 $(cat "$t2")"; rm -f "$t2"
dl=$(echo "$o1" | grep -c 'deadlock')
live=$(q "$DB" "select count(*) from public.callbacks where customer_id = '0c600000-0000-0000-0000-0000000000c3' and status not in ('completed', 'cancelled', 'needs_review')")
[ "$dl" = 0 ] && [ -z "$(echo "$o1" | grep ERROR)" ] && [ "$live" = 1 ] \
  && ok "a merge holding a customer and a request for that customer's key at once: no deadlock, one callback" || bad "merge vs request: deadlock [$dl] err [$(echo "$o1" | grep -m1 ERROR)] live [$live]"

# the server role changing a callback's customer directly: the combine trigger's key lock works for it (tenant review)
q "$DB" "update public.callbacks set customer_id = '0c600000-0000-0000-0000-0000000000c1' where business_id = '0c600000-0000-0000-0000-0000000000a1'" > /dev/null
sr=$("${P[@]}" -d "$DB" -c "begin" -c "set local role service_role" \
       -c "update public.callbacks set customer_id = '0c600000-0000-0000-0000-0000000000c2' where business_id = '0c600000-0000-0000-0000-0000000000a1' and customer_id = '0c600000-0000-0000-0000-0000000000c1'" -c "commit" 2>&1 | grep -m1 ERROR)
[ -z "$sr" ] && [ "$(q "$DB" "select count(*) from public.callbacks where customer_id = '0c600000-0000-0000-0000-0000000000c2'")" -ge 1 ] \
  && ok "the server role can change a callback's customer directly (the key lock is open to it, not to members)" || bad "service_role move: $sr"
q "$DB" "delete from public.callbacks where business_id = '0c600000-0000-0000-0000-0000000000a1'; delete from public.customers where id = '0c600000-0000-0000-0000-0000000000c3'" > /dev/null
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
# the combine trigger's function changed: the file and the rollback stop, changing nothing
CT="'public.zella_callback_combine_trg()'::regprocedure"
ct_def=$("${P[@]}" -d "$DB" -c "select pg_get_functiondef($CT)")
q "$DB" "do \$\$ begin execute regexp_replace(pg_get_functiondef($CT), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
drift=$(fp "$DB")
[ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && [ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$drift" ] \
  && ok "a changed combine trigger stops the file (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT), changing nothing" || bad "combine trigger drift"
printf '%s;\n' "$ct_def" | "${P[@]}" -d "$DB" -f - > /dev/null
[ "$(fp "$DB")" = "$after" ] || bad "could not restore the combine trigger"
q "$DB" "drop index public.callbacks_one_live_customer_idx; create unique index callbacks_one_live_customer_idx on public.callbacks (business_id, reason) where contact_number is not null" > /dev/null
drift=$(fp "$DB")
[ "$(err "$DB" "$M")" = "VERSION_MISMATCH" ] && [ "$(fp "$DB")" = "$drift" ] && ok "a different index under the new name stops the file (VERSION_MISMATCH), changing nothing" || bad "index drift"
q "$DB" "drop index public.callbacks_one_live_customer_idx; create unique index callbacks_one_live_customer_idx on public.callbacks
  (business_id, (public.zella_digits(contact_number)), reason, customer_id, (case when contact_unverified then id end)) nulls not distinct
  where contact_number is not null and public.zella_digits(contact_number) is not null and status not in ('completed', 'cancelled', 'needs_review')" > /dev/null
[ "$(err "$DB" "$M")" = "" ] && [ "$(fp "$DB")" = "$after" ] || bad "could not restore after the drift checks"

# the rollback checks every object it restores, recreates or drops (CodeAnt P2 on #725): a drifted, missing or mixed
# state refuses (ROLLBACK_DRIFT) and changes nothing; each case is undone after
rb_drift() {   # $1 a change to make, $2 its undo, $3 the case
  q "$DB" "$1" > /dev/null; local d; d=$(fp "$DB")
  [ "$(err "$DB" "$R")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$d" ] && ok "the rollback refuses $3 (ROLLBACK_DRIFT), changing nothing" || bad "rollback with $3: $(err "$DB" "$R")"
  q "$DB" "$2" > /dev/null; [ "$(fp "$DB")" = "$after" ] || bad "could not undo $3"
}
NEWIDX="create unique index callbacks_one_live_customer_idx on public.callbacks (business_id, (public.zella_digits(contact_number)), reason, customer_id, (case when contact_unverified then id end)) nulls not distinct
  where contact_number is not null and public.zella_digits(contact_number) is not null and status not in ('completed', 'cancelled', 'needs_review')"
rb_drift "drop index public.callbacks_one_live_customer_idx; create unique index callbacks_one_live_customer_idx on public.callbacks (business_id, reason) where contact_number is not null" \
         "drop index public.callbacks_one_live_customer_idx; $NEWIDX" "a drifted new index"
rb_drift "drop index public.callbacks_one_live_customer_idx" "$NEWIDX" "a missing new index"
rb_drift "create unique index callbacks_one_live_idx on public.callbacks (business_id, reason, id)" "drop index public.callbacks_one_live_idx" "an altered index under the old name"
rb_drift "drop trigger zella_callback_combine on public.callbacks" \
         "create trigger zella_callback_combine before update of customer_id on public.callbacks for each row execute function public.zella_callback_combine_trg()" "a missing combine trigger"
rb_drift "alter table public.callbacks disable trigger zella_callback_combine" "alter table public.callbacks enable trigger zella_callback_combine" "a disabled combine trigger"
rb_drift "grant execute on function public.zella_callback_key_lock(uuid, text, text, uuid) to authenticated" \
         "revoke execute on function public.zella_callback_key_lock(uuid, text, text, uuid) from authenticated" "a key-lock function granted to members"
rb_drift "create table public.zz_cbc_archive as select * from public.zella_function_archive where migration = 'zella_callback_customer';
          delete from public.zella_function_archive where migration = 'zella_callback_customer' and signature like 'public.zella_ai_voice%'" \
         "insert into public.zella_function_archive select * from public.zz_cbc_archive where signature like 'public.zella_ai_voice%'; drop table public.zz_cbc_archive" "a missing archived original"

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

# the one-time backfill (sql/zella_callback_customer_backfill.sql, owner decision 6 Dec 2026, DB-5): live callbacks with
# no customer made before the fix from a number the caller only said are marked unverified; nothing else changes
BF="$REPO/sql/zella_callback_customer_backfill.sql"; BR="$REPO/sql/rollback/zella_callback_customer_backfill_rollback.sql"
X=0c800000-0000-0000-0000-0000000000
q "$DB" "insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('${X}a1', 'Backfill A', 'UTC', true, 'active'), ('${X}a2', 'Backfill B', 'UTC', true, 'active');
  insert into public.customers (id, business_id, first_name, phone) values ('${X}c1', '${X}a1', 'Kim', '+15555550682');
  insert into public.calls (id, business_id, direction, status, from_number, external_call_id) values
    ('${X}d1', '${X}a1', 'inbound', 'answered', '+15555550689', 'bf-stranger'), ('${X}d2', '${X}a1', 'inbound', 'answered', '+15555550682', 'bf-verified'),
    ('${X}d3', '${X}a1', 'inbound', 'answered', '+15555550681', 'bf-owner'), ('${X}d4', '${X}a2', 'inbound', 'answered', '+15555550679', 'bf-other'),
    ('${X}d5', '${X}a1', 'inbound', 'answered', 'anonymous', 'bf-withheld');
  -- made before the fix: every flag is the default (false)
  insert into public.callbacks (id, business_id, customer_id, call_id, reason, status, contact_number, summary, due_at, created_by) values
    ('${X}f1', '${X}a1', null, '${X}d1', 'needs_human', 'scheduled', '+15555550681', 'A stranger said this number', now(), 'ai'),
    ('${X}f2', '${X}a1', null, '${X}d2', 'requested', 'scheduled', '+15555550682', 'Caller ID is the number', now(), 'ai'),
    ('${X}f3', '${X}a1', '${X}c1', '${X}d1', 'requested', 'scheduled', '+15555550683', 'A customer', now(), 'ai'),
    ('${X}f4', '${X}a1', null, '${X}d1', 'after_hours', 'completed', '+15555550684', 'Done already', now(), 'ai'),
    ('${X}f5', '${X}a1', null, null, 'other', 'scheduled', '+15555550685', 'No call', now(), 'staff'),
    ('${X}f6', '${X}a2', null, '${X}d4', 'needs_human', 'scheduled', '+15555550686', 'Another business, said number', now(), 'ai'),
    -- no row linked to another business's call: since 8 Dec 2026 (sql/zella_callback_call_tenant_fk.sql, card 03) the
    -- database refuses one, and production had none; the test never loosens the key to make one
    -- a withheld caller whose number is digitless too: no digits never verify each other (CodeAnt P2 on #725)
    ('${X}f9', '${X}a1', null, '${X}d5', 'missed_call', 'scheduled', 'anonymous', 'Withheld, no digits', now(), 'system')" > /dev/null
owner_call="select public.zella_create_callback('${X}a1', '+15555550681', 'needs_human', 'high', 'The number''s real owner', null, null, '${X}d3', null, 'system')"
rows_hash="select md5(string_agg(c.id || ':' || coalesce(c.customer_id::text, '') || ':' || coalesce(c.summary, '') || ':' || c.status || ':' || c.priority || ':' || coalesce(c.call_id::text, ''), ',' order by c.id)) from public.callbacks c where c.business_id in ('${X}a1', '${X}a2')"
flags="select string_agg(right(id::text, 2) || '=' || contact_unverified, ',' order by id) from public.callbacks where business_id in ('${X}a1', '${X}a2')"
[ "$("${P[@]}" -d "$DB" -c "begin" -c "$owner_call" -c "select count(*) from public.callbacks where business_id = '${X}a1' and contact_number = '+15555550681' and status = 'scheduled'" -c "rollback" | tail -1)" = 1 ] \
  && ok "before the backfill, a verified call from a number's real owner merges into a stranger's old callback (the gap)" || bad "backfill: the gap isn't shown"
before_rows=$(q "$DB" "$rows_hash"); before_flags=$(q "$DB" "$flags")
[ "$("${P[@]}" -d "$DB" -c 'set default_transaction_isolation = serializable' -f "$BF" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1)" = "ISOLATION_REQUIRED" ] \
  && [ "$(q "$DB" "$flags")" = "$before_flags" ] && ok "the backfill refuses outside read committed, changing nothing" || bad "backfill isolation"
[ "$(err "$DB" "$BF")" = "" ] && [ "$(err "$DB" "$BF")" = "" ] && ok "the backfill applies, and again (DB-2)" || bad "backfill apply"
[ "$(q "$DB" "$flags")" = "f1=true,f2=false,f3=false,f4=false,f5=false,f6=true,f9=true" ] \
  && [ "$(q "$DB" "select string_agg(right(callback_id::text, 2) || '@' || right(business_id::text, 2), ',' order by callback_id) from public.zella_callback_unverified_backfill")" = "f1@a1,f6@a2,f9@a1" ] \
  && ok "it marks only live callbacks with no customer whose number isn't their own call's caller ID (a said number or no call), never a number staff typed in, and records each once" || bad "backfill marks: $(q "$DB" "$flags")"
[ "$(q "$DB" "$rows_hash")" = "$before_rows" ] && ok "it changes nothing else on any callback" || bad "backfill changed other columns"
[ "$(q "$DB" "select has_table_privilege('service_role', 'public.zella_callback_unverified_backfill', 'select') or has_table_privilege('authenticated', 'public.zella_callback_unverified_backfill', 'select')
        or not (select relrowsecurity from pg_class where oid = 'public.zella_callback_unverified_backfill'::regclass)")" = f ] \
  && [ "$(q "$DB" "select to_regclass('public.zella_callback_unverified_backfill_business_idx') is not null")" = t ] \
  && ok "its record table is tenant owned (each row's business, indexed) and server only (row security on, no grants)" || bad "backfill record table"
[ "$("${P[@]}" -d "$DB" -c "insert into public.zella_callback_unverified_backfill (callback_id, business_id) values ('${X}f2', '${X}a2')" 2>&1 | grep -o 'violates foreign key constraint' | head -1)" = "violates foreign key constraint" ] \
  && ok "a record row can't name another business than its callback's (composite foreign key, TEN-5)" || bad "record row business not tied to its callback"
[ "$(q "$DB" "select guarded::text || ':' || why from public.payment_stop_tables where table_name = 'zella_callback_unverified_backfill'")" = "false:written by the server, or a record of another write" ] \
  && ok "the record table is listed in the failed payment stop's list as not guarded (D-124)" || bad "payment_stop_tables row"
q "$DB" "$owner_call" > /dev/null
[ "$(q "$DB" "select count(*) || ':' || bool_and(summary <> 'The number''s real owner' or not contact_unverified) from public.callbacks where business_id = '${X}a1' and contact_number = '+15555550681' and status = 'scheduled'")" = "2:true" ] \
  && [ "$(q "$DB" "select summary from public.callbacks where id = '${X}f1'")" = "A stranger said this number" ] \
  && ok "after it, the real owner's call gets its own callback and the stranger's is untouched" || bad "after backfill"
[ "$(err "$DB" "$R")" = "ROLLBACK_BLOCKED" ] && ok "the main rollback refuses while the backfill is in place (ROLLBACK_BLOCKED)" || bad "main rollback not blocked: $(err "$DB" "$R")"
# the backfill rollback checks its objects too (CodeAnt P2 on #725): each drift refuses, changing nothing, and is undone
bf_drift() {   # $1 change, $2 undo, $3 case
  local b; b=$(fp "$DB"); q "$DB" "$1" > /dev/null; local d; d=$(fp "$DB"); local f0; f0=$(q "$DB" "$flags")
  [ "$(err "$DB" "$BR")" = "ROLLBACK_DRIFT" ] && [ "$(fp "$DB")" = "$d" ] && [ "$(q "$DB" "$flags")" = "$f0" ] \
    && ok "the backfill rollback refuses $3 (ROLLBACK_DRIFT), changing nothing" || bad "backfill rollback with $3: $(err "$DB" "$BR")"
  q "$DB" "$2" > /dev/null; [ "$(fp "$DB")" = "$b" ] || bad "could not undo $3"
}
bf_drift "alter table public.zella_callback_unverified_backfill add column note text" "alter table public.zella_callback_unverified_backfill drop column note" "a changed record table"
bf_drift "grant select on public.zella_callback_unverified_backfill to authenticated" "revoke select on public.zella_callback_unverified_backfill from authenticated" "a record table granted to members"
bf_drift "update public.payment_stop_tables set why = 'changed' where table_name = 'zella_callback_unverified_backfill'" \
         "update public.payment_stop_tables set why = 'written by the server, or a record of another write' where table_name = 'zella_callback_unverified_backfill'" "a changed payment stop row"
bf_drift "delete from public.payment_stop_tables where table_name = 'zella_callback_unverified_backfill'" \
         "insert into public.payment_stop_tables values ('zella_callback_unverified_backfill', false, 'written by the server, or a record of another write')" "a missing payment stop row"
[ "$(err "$DB" "$BR")" = "BACKFILL_CONFLICT" ] && [ "$(q "$DB" "$flags")" != "$before_flags" ] \
  && ok "the backfill rollback refuses while a marked callback would share its number with another live one (BACKFILL_CONFLICT), changing nothing" || bad "backfill conflict: $(err "$DB" "$BR")"
q "$DB" "update public.callbacks set status = 'cancelled' where business_id = '${X}a1' and summary = 'The number''s real owner'" > /dev/null
# a marked callback later linked to a customer who has a live callback on that number and reason: turning it back would
# make the two collide, so the rollback refuses first (CodeAnt P2 on #725)
q "$DB" "update public.callbacks set customer_id = '${X}c1' where id = '${X}f1';
  insert into public.callbacks (id, business_id, customer_id, reason, status, contact_number, summary, due_at, created_by)
  values ('${X}f8', '${X}a1', '${X}c1', 'needs_human', 'scheduled', '+15555550681', 'Kim''s own', now(), 'staff')" > /dev/null
lf=$(q "$DB" "$flags")
[ "$(err "$DB" "$BR")" = "BACKFILL_CONFLICT" ] && [ "$(q "$DB" "$flags")" = "$lf" ] \
  && ok "the backfill rollback refuses when a marked callback, since linked to a customer, would collide with that customer's live callback (BACKFILL_CONFLICT), changing nothing" || bad "linked backfill conflict: $(err "$DB" "$BR")"
q "$DB" "delete from public.callbacks where id = '${X}f8'; update public.callbacks set customer_id = null where id = '${X}f1'" > /dev/null
[ "$(err "$DB" "$BR")" = "" ] && [ "$(err "$DB" "$BR")" = "" ] && [ "$(q "$DB" "$flags" | sed -E 's/,?[0-9a-f]{2}=false$//')" != "" ] \
  && [ "$(q "$DB" "select string_agg(right(id::text, 2) || '=' || contact_unverified, ',' order by id) from public.callbacks where id::text like '${X}f%'")" = "f1=false,f2=false,f3=false,f4=false,f5=false,f6=false,f9=false" ] \
  && [ "$(q "$DB" "select to_regclass('public.zella_callback_unverified_backfill') is null and to_regclass('public.payment_stop_tables') is null and to_regclass('public.callbacks_business_id_id_key') is null")" = t ] \
  && ok "the backfill rollback, run twice, turns back exactly the rows it marked and drops its record (and the payment stop list it made)" || bad "backfill rollback: $(q "$DB" "$flags")"
# an index callbacks_business_id_id_key the backfill didn't make (made before it) stays after the backfill's rollback
q "$DB" "create unique index callbacks_business_id_id_key on public.callbacks (business_id, id)" > /dev/null
[ "$(err "$DB" "$BF")" = "" ] && [ "$(err "$DB" "$BF")" = "" ] && [ "$(q "$DB" "update public.callbacks set status = 'cancelled' where business_id = '${X}a1' and summary = 'The number''s real owner' returning 1" | wc -l)" -ge 0 ] \
  && [ "$(err "$DB" "$BR")" = "" ] && [ "$(err "$DB" "$BR")" = "" ] \
  && [ "$(q "$DB" "select to_regclass('public.callbacks_business_id_id_key') is not null and obj_description(to_regclass('public.callbacks_business_id_id_key'), 'pg_class') is null and to_regclass('public.zella_callback_unverified_backfill') is null")" = t ] \
  && ok "an index on callbacks (business_id, id) the backfill didn't make is kept, unchanged, by its rollback" || bad "backfill rollback dropped an index it didn't make"
q "$DB" "drop index public.callbacks_business_id_id_key" > /dev/null
q "$DB" "delete from public.callbacks where business_id in ('${X}a1', '${X}a2'); delete from public.calls where business_id in ('${X}a1', '${X}a2');
  delete from public.customers where business_id in ('${X}a1', '${X}a2'); delete from public.businesses where id in ('${X}a1', '${X}a2')" > /dev/null

chain() {   # $1 database, then file paths in order; echoes the first failing file and its error code
  local d=$1; shift; for f in "$@"; do e=$(err "$d" "$f"); [ -z "$e" ] || { echo "$(basename "$f"):$e"; return; }; done; }
# the failed payment stop (#676, sql/zella_payment_stop_writes.sql) in either order with the backfill: its list keeps
# #676's rows and this table's row; the backfill's rollback removes only its own row
PSPRE="zella_admin_access_safety zella_live_switches zella_platform_approvers zella_invite_email_gate zella_payment_stop"
for order in "payment stop first" "backfill first"; do
  V="${DB}_ps$( [ "$order" = "payment stop first" ] && echo 1 || echo 2)"; fresh "$V" || continue
  ps=(); for f in $PSPRE zella_payment_stop_writes; do ps+=("$REPO/sql/$f.sql"); done
  if [ "$order" = "payment stop first" ]; then r=$(chain "$V" "${ps[@]}" "$M" "$BF"); else r=$(chain "$V" "$M" "$BF" "${ps[@]}"); fi
  again=$(err "$V" "$REPO/sql/zella_payment_stop_writes.sql")
  row=$(q "$V" "select guarded::text || ':' || why from public.payment_stop_tables where table_name = 'zella_callback_unverified_backfill'")
  others=$(q "$V" "select count(*) from public.payment_stop_tables where table_name <> 'zella_callback_unverified_backfill'")
  [ -z "$r$again" ] && [ "$row" = "false:written by the server, or a record of another write" ] && [ "${others:-0}" -gt 10 ] \
    && ok "$order: both apply, the payment stop's file runs again, and its list holds #676's rows and this table's" || bad "$order: chain [$r] again [$again] row [$row] others [$others]"
  [ "$(err "$V" "$BR")" = "" ] && [ "$(q "$V" "select count(*) from public.payment_stop_tables where table_name = 'zella_callback_unverified_backfill'")" = 0 ] \
    && [ "$(q "$V" "select count(*) from public.payment_stop_tables")" = "$others" ] \
    && ok "$order: the backfill rollback removes only its own row; #676's list stays" || bad "$order: backfill rollback with the payment stop"
  dropmade "$V" || bad "cleanup of $V"
done

# every version the file accepts (main's only, conduct 20), and the files it must come after refusing when they come later
CWPRE="zella_customer_timezone zella_reminder_times zella_usage_month zella_admin_access_safety zella_live_switches"
chain() {   # $1 database, then file paths in order; echoes the first failing file and its error code
  local d=$1; shift; for f in "$@"; do e=$(err "$d" "$f"); [ -z "$e" ] || { echo "$(basename "$f"):$e"; return; }; done; }
s() { echo "$REPO/sql/$1.sql"; }
n=0
for combo in "m" "cw" "t" "cwt" "e"; do   # each with #678 last, as it must be
  n=$((n + 1)); V="${DB}_v$n"; fresh "$V" se || continue
  files=()
  case $combo in cw|cwt) for f in $CWPRE zella_contact_window; do files+=("$(s $f)"); done;; esac
  case $combo in t|cwt|e) files+=("$(s zella_tool_policy_shared)");; esac
  case $combo in e) files+=("$(s zella_emergency_alert_email)");; esac
  files+=("$MCM")
  r=$(chain "$V" "${files[@]}" "$M")
  b=$(behavior "$V")
  t2=$(two_messages "$V")
  [ -z "$r" ] && [ "$b" = "ALL PASSED" ] && [ "$t2" = "1:true:2/1" ] && ok "on [$combo]: applies after those files, the behavior passes, and two messages from one unknown caller ID make one callback" || bad "on [$combo]: chain [$r] behavior [$b] two messages [$t2]"
  # #678's undo check stays strict when the caller ID is withheld: the kept case compares with coalesce(..., false), so
  # a null caller ID can never turn the whole check null (unreachable through the paths today: a withheld caller ID
  # makes the request unverified, keyed by its own id; this keeps it so if the index changes)
  case $combo in *)
    ns=$(q "$V" "select (d like '%not (not cb.contact_unverified and coalesce(public.zella_digits(v_call.from_number) = public.zella_digits(v_cphone), false))%')::text
                       || ':' || (d like '%and public.zella_digits(v_call.from_number) = public.zella_digits(v_cphone))%')::text
                  from (select pg_get_functiondef('public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure) d) x")
    [ "$ns" = "true:false" ] && ok "on [$combo]: #678's undo check compares the caller ID null-safely (withheld caller ID keeps it strict)" || bad "on [$combo]: null-safe undo check [$ns]";;
  esac
  dropmade "$V" || bad "cleanup of $V"
done
# main's viewer fix (sql/zella_callback_scheduling_edit.sql) applies after this file too (the other order is every
# fresh copy above): both apply, and a viewer can neither add a callback nor schedule one from a call (TEN-9)
V="${DB}_se"; fresh "$V" bare && {
  r=$(chain "$V" "$MCM" "$M" "$SE")
  vw=$(q "$V" "begin;
    insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('0c900000-0000-0000-0000-0000000000a1', 'SE', 'UTC', true, 'active');
    insert into auth.users (id, email, email_confirmed_at) values ('0c900000-0000-0000-0000-0000000000e1', 'viewer@se.test', now());
    insert into public.profiles (id) values ('0c900000-0000-0000-0000-0000000000e1') on conflict do nothing;
    insert into public.business_members (business_id, user_id, role, status) values ('0c900000-0000-0000-0000-0000000000a1', '0c900000-0000-0000-0000-0000000000e1', 'viewer', 'active');
    insert into public.calls (id, business_id, direction, status, from_number) values ('0c900000-0000-0000-0000-0000000000d1', '0c900000-0000-0000-0000-0000000000a1', 'inbound', 'completed', '+15555550671');
    create function pg_temp.no(p text) returns text language plpgsql as \$f\$ begin execute p; return 'allowed'; exception when others then return sqlerrm; end \$f\$;
    select set_config('request.jwt.claims', '{\"sub\":\"0c900000-0000-0000-0000-0000000000e1\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', true);
    set local role authenticated;
    select pg_temp.no('select public.zella_staff_create_callback(''0c900000-0000-0000-0000-0000000000a1'', ''+15555550671'', ''x'')') || ','
        || pg_temp.no('select public.zella_call_schedule_callback(''0c900000-0000-0000-0000-0000000000d1'')');")
  [ -z "$r" ] && [ "$vw" = "NOT_ALLOWED,NOT_ALLOWED" ] && [ "$(behavior "$V")" = "ALL PASSED" ] \
    && ok "main's viewer fix (zella_callback_scheduling_edit.sql) applies after this file; viewers are refused on both callback functions" || bad "scheduling_edit after: chain [$r] viewer [$vw]"
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null; }
# the other order: each of those files coming after this one refuses and changes nothing, unless it was rebuilt on top
# of this file (owner decision D-258). Then it applies, gives exactly the md5s in AFTER_OK (this file's md5s on that
# file's versions, from this file's own lists) and the fix stays. A file counts as rebuilt when its text names the
# version of this file's it now accepts (REBUILT_FROM): contact window #731, tool policy #733, the emergency alert email
# #734. One block for all three, so the three pull requests merge in any order and each passes on its own
declare -A AFTER_OK REBUILT_FROM SIGS=([zella_create_callback]='public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)'
                                      [zella_ai_voice]='public.zella_ai_voice(text,uuid,text,jsonb)')
REBUILT_FROM[zella_contact_window]=da0bf254779526bd621399be81e823ed
AFTER_OK[zella_contact_window]="zella_create_callback=3a3e563f928e427288c628068d48d32d"
REBUILT_FROM[zella_tool_policy_shared]=cf2dacc9d7958f11191ad1307821428c
AFTER_OK[zella_tool_policy_shared]="zella_ai_voice=45d405b31af1e3115ab2bbabd7ca8296 zella_create_callback=9285ad0b3f7c8b23739b5e597fdc54fc"
REBUILT_FROM[zella_emergency_alert_email]=45d405b31af1e3115ab2bbabd7ca8296
AFTER_OK[zella_emergency_alert_email]="zella_ai_voice=84dc18a8196ec588cd2b9141eda69f60"
for f in zella_contact_window zella_tool_policy_shared zella_emergency_alert_email; do
  n=$((n + 1)); V="${DB}_v$n"; fresh "$V" se || continue
  pre=(); [ $f = zella_contact_window ] && for x in $CWPRE; do pre+=("$(s $x)"); done
  [ $f = zella_emergency_alert_email ] && pre+=("$(s zella_tool_policy_shared)")
  pre+=("$MCM")
  r=$(chain "$V" "${pre[@]}" "$M"); [ -z "$r" ] || bad "order check for $f: $r"
  snap=$(fp "$V")
  e=$(err "$V" "$(s $f)")
  if grep -q "${REBUILT_FROM[$f]}" "$(s $f)"; then
    got=""; for x in ${AFTER_OK[$f]}; do got+="${x%%=*}=$(q "$V" "select md5(pg_get_functiondef('${SIGS[${x%%=*}]}'::regprocedure))") "; done
    [ -z "$e" ] && [ "${got% }" = "${AFTER_OK[$f]}" ] && [ "$(behavior "$V")" = "ALL PASSED" ] \
      && ok "$f after this file applies (D-258): ${AFTER_OK[$f]}, and the fix stays" || bad "$f after this file: [$e] ${got% }"
  else
    [ "$e" = "VERSION_MISMATCH" ] && [ "$(fp "$V")" = "$snap" ] && [ "$(behavior "$V")" = "ALL PASSED" ] \
      && ok "$f after this file refuses (VERSION_MISMATCH) and the fix stays" || bad "$f after this file: [$e]"
  fi
  "${P[@]}" -d postgres -c "drop database if exists \"$V\" with (force)" > /dev/null
done

# today's production (the full sql/MANIFEST: #678 and this file applied on 7 Dec 2026, then #727): its functions are this
# file's, and with main's scheduling_edit (still pending) the behavior passes
V="${DB}_now"; claim "$V"; "$REPO/tests/lib/build_live.sh" "$V" > /dev/null; rc=$?; mark "$V"
if [ $rc = 0 ]; then
  got=$(q "$V" "select md5(pg_get_functiondef('public.zella_ai_voice(text,uuid,text,jsonb)'::regprocedure)) || ' ' || md5(pg_get_functiondef('public.zella_create_callback'::regproc))")
  [ "$got" = "cf2dacc9d7958f11191ad1307821428c da0bf254779526bd621399be81e823ed" ] && [ -z "$(err "$V" "$SE")" ] && [ "$(behavior "$V")" = "ALL PASSED" ] \
    && ok "on today's production (the full manifest) its functions are this file's and the behavior passes" || bad "on today's production: [$got] $(behavior "$V")"
else bad "build of today's production"; fi
dropmade "$V" || bad "cleanup of $V"

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
