#!/usr/bin/env bash
# sql/zella_inbox_messages_filters.sql on an ISOLATED copy (never production): production as of 5 Nov
# (ZPG_TEMPLATE, default zfull, tests/lib/build_full.sh) plus sql/zella_batch3_pagination.sql, which must reproduce production's zella_inbox_page (md5
# bdbd7f014990698f05da3c8d159812c5, read only from production on 9 Dec 2026), and batch 3's synthetic fixture
# (tests/batch3/fixture.sql: business Alpha with 360 calls and 260 conversations) plus a chat conversation. Test data only.
# Checks: before, the two new filters are refused (red); the file applies, and applies again; every old filter (all,
# unread, calls, sms, email, missed, human) returns exactly the same rows in the same order, totals and unread_total;
# messages returns every conversation and no call, messages_human only open conversations handed to a person and no
# call, both paged to the end; the owner and grants are unchanged; a changed function, owner or grant is refused with
# VERSION_MISMATCH and changes nothing; the rollback (twice) puts production's version back byte for byte and refuses the
# new filters again; it refuses a changed function; the file applies again after it.
#   tests/inbox_messages_filters/run.sh      (env ZPG_HOST ZPG_PORT ZPG_TEMPLATE; the database name is unique per run)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# zfull: the baseline plus the 28 industries and their modules (tests/lib/build_full.sh), so calls_view shows the calls
TEMPLATE=${ZPG_TEMPLATE:-zfull}; DB=${DB:-zbinbox_$$_$RANDOM}
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$TEMPLATE" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
MIG="$REPO/sql/zella_inbox_messages_filters.sql"; RB="$REPO/sql/rollback/zella_inbox_messages_filters_rollback.sql"
PROD_MD5=bdbd7f014990698f05da3c8d159812c5; NEW_MD5=72b6a96f6b82a90f1b6ab93759f9576b
F="public.zella_inbox_page(uuid,text,integer,jsonb)"
OLD="'all','unread','calls','sms','email','missed','human'"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1"; }
apply() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -f "$1" 2>&1; }
md5now() { q "select md5(pg_get_functiondef('$F'::regprocedure))"; }
acl() { q "select proowner::regrole || ' ' || array(select x::text from unnest(proacl) x order by 1)::text from pg_proc where oid = '$F'::regprocedure"; }
prints() { "${P[@]}" -d "$DB" -v filters="$1" -f "$HERE/fingerprint.sql" 2>&1 | grep -v '^$' | grep -v '^b3000000' | grep -v '^{"sub"'; }
cleanup() { "${P[@]}" -d postgres -c "set client_min_messages = warning" -c "drop database if exists $DB" > /dev/null 2>&1; }
trap cleanup EXIT

"${P[@]}" -d postgres -c "set client_min_messages = warning" -c "create database $DB template $TEMPLATE" > /dev/null || { echo "FAIL could not create $DB from $TEMPLATE"; exit 1; }
out=$(apply "$REPO/sql/zella_batch3_pagination.sql") || { echo "FAIL batch 3: $out"; exit 1; }
[ "$(md5now)" = "$PROD_MD5" ] && ok "the repo's batch 3 file reproduces production's zella_inbox_page ($PROD_MD5)" \
  || { bad "the isolated build's zella_inbox_page is $(md5now), not production's $PROD_MD5: stop"; exit 1; }
# batch 3 grants as production has them (owner postgres; EXECUTE for postgres, authenticated, service_role)
q "revoke all on function $F from public; grant execute on function $F to authenticated, service_role" > /dev/null
ACL0=$(acl); [ "$ACL0" = "postgres {authenticated=X/postgres,postgres=X/postgres,service_role=X/postgres}" ] && ok "owner and grants are production's: $ACL0" || bad "owner and grants: $ACL0"
out=$("${P[@]}" -d "$DB" -c "set client_min_messages = warning" -f "$REPO/tests/batch3/fixture.sql" 2>&1) || { echo "FAIL fixture: $out" | head -3; exit 1; }
# a chat conversation (a written channel that is neither a text nor an email), handed to a person and open
q "insert into public.conversations (business_id, channel, status, ai_handled, last_message_at, created_at, last_inbound_at, handover_at)
   values ('b3000000-0000-0000-0000-0000000000a1', 'webchat', 'open', false, now() - interval '7 minutes', now() - interval '1 hour', now() - interval '7 minutes', now() - interval '6 minutes')" > /dev/null
CONVOS=$(q "select count(*) from public.conversations x where business_id = 'b3000000-0000-0000-0000-0000000000a1' and x.channel <> 'call'
            and not exists (select 1 from public.calls c where c.conversation_id = x.id)")
HUMAN=$(q "select count(*) from public.conversations x where business_id = 'b3000000-0000-0000-0000-0000000000a1' and x.channel <> 'call'
           and not coalesce(ai_handled, false) and handover_at is not null and status <> 'closed' and not exists (select 1 from public.calls c where c.conversation_id = x.id)")
CALLS_HUMAN=$(q "select count(*) from public.calls where business_id = 'b3000000-0000-0000-0000-0000000000a1' and needs_human and escalation_resolved_at is null")
echo "FIXTURE conversations=$CONVOS handed to a person=$HUMAN calls needing a person=$CALLS_HUMAN"
[ "$HUMAN" -gt 0 ] && [ "$CALLS_HUMAN" -gt 0 ] || bad "the fixture needs conversations and calls handed to a person"

# red: before the file, the new filters are refused
for f in messages messages_human; do
  out=$(prints "'$f'"); echo "$out" | grep -q BAD_FILTER && ok "before: $f is refused (BAD_FILTER)" || bad "before: $f was accepted: $out"
done
BEFORE=$(prints "$OLD"); [ "$(echo "$BEFORE" | grep -c ' total=')" = 7 ] || bad "could not walk the old filters: $BEFORE"
echo "$BEFORE" | sed 's/ rows=[0-9a-f]*//'
echo "$BEFORE" | grep -q '^human .*calls=0$' && bad "human should include calls in the fixture (it is what the new filter leaves out)" || true

# the file: refused when the function, its owner or its grants differ (nothing changes); then applies, twice
q "alter function $F owner to service_role" > /dev/null
out=$(apply "$MIG"); OWNER_NOW=$(acl)
q "alter function $F owner to postgres; grant execute on function $F to service_role" > /dev/null   # the grant merged into the owner's
if echo "$out" | grep -q VERSION_MISMATCH && [ "$(md5now)" = "$PROD_MD5" ]; then ok "a different owner is refused (VERSION_MISMATCH), nothing changes"; else bad "different owner: $out ($OWNER_NOW)"; fi
q "grant execute on function $F to anon" > /dev/null
out=$(apply "$MIG"); q "revoke execute on function $F from anon" > /dev/null
echo "$out" | grep -q VERSION_MISMATCH && [ "$(md5now)" = "$PROD_MD5" ] && ok "an extra grant (anon) is refused, nothing changes" || bad "extra grant: $out"
for i in 1 2; do out=$(apply "$MIG") || { bad "apply run $i: $out"; continue; }; ok "the file applies (run $i)"; done
[ "$(md5now)" = "$NEW_MD5" ] && ok "zella_inbox_page is this file's version ($NEW_MD5)" || bad "md5 after apply: $(md5now)"
[ "$(acl)" = "$ACL0" ] && ok "owner and grants unchanged" || bad "owner and grants after apply: $(acl)"

# every old filter is unchanged: same rows, same order, same totals
AFTER=$(prints "$OLD")
[ "$BEFORE" = "$AFTER" ] && ok "all, unread, calls, sms, email, missed and human return exactly what they returned before" \
  || { bad "an old filter changed"; diff <(echo "$BEFORE") <(echo "$AFTER"); }

# the new filters: written conversations only
M=$(prints "'messages','messages_human'")
echo "$M" | grep -q "^messages total=$CONVOS .* calls=0$" && ok "messages: all $CONVOS conversations (texts, email and chat), no call, paged to the end" || bad "messages: $M (expected $CONVOS)"
echo "$M" | grep -q "^messages_human total=$HUMAN .* calls=0$" && ok "messages_human: the $HUMAN open conversations handed to a person, no call" || bad "messages_human: $M (expected $HUMAN)"
UT=$(echo "$AFTER" | sed -n 's/^all .*unread_total=\([0-9]*\).*/\1/p'); echo "$M" | grep -q "^messages .*unread_total=$UT " && ok "unread_total is the same on every filter ($UT)" || bad "unread_total: $M"
chat=$("${P[@]}" -d "$DB" -c "set role authenticated" -c "select set_config('request.jwt.claims', '{\"sub\":\"b3000000-0000-0000-0000-00000000000a\",\"role\":\"authenticated\",\"aal\":\"aal1\"}', false)" \
  -c "select count(*) from jsonb_array_elements(public.zella_inbox_page('b3000000-0000-0000-0000-0000000000a1', 'messages_human', 100) -> 'rows') r where r -> 'row' ->> 'channel' = 'webchat'" 2>&1 | tail -1)
[ "$chat" = 1 ] && ok "a chat handed to a person is in messages_human" || bad "chat in messages_human: $chat"
out=$("${P[@]}" -d "$DB" -c "set role authenticated" -c "select set_config('request.jwt.claims', '{\"sub\":\"b3000000-0000-0000-0000-00000000000e\",\"role\":\"authenticated\",\"aal\":\"aal1\"}', false)" \
  -c "select public.zella_inbox_page('b3000000-0000-0000-0000-0000000000a1', 'messages')" 2>&1)
echo "$out" | grep -q NOT_A_MEMBER && ok "an outsider is refused on the new filters (NOT_A_MEMBER)" || bad "outsider: $out"
out=$(prints "'nonsense'"); echo "$out" | grep -q BAD_FILTER && ok "an unknown filter is still refused" || bad "unknown filter: $out"

# the rollback: refuses a changed function; then puts production's version back, twice
q "alter function $F set work_mem = '4MB'" > /dev/null
out=$(apply "$RB"); q "alter function $F reset work_mem" > /dev/null
echo "$out" | grep -q VERSION_MISMATCH && [ "$(md5now)" = "$NEW_MD5" ] && ok "the rollback refuses a changed function, nothing changes" || bad "rollback on a changed function: $out"
for i in 1 2; do out=$(apply "$RB") || { bad "rollback run $i: $out"; continue; }; ok "the rollback runs (run $i)"; done
[ "$(md5now)" = "$PROD_MD5" ] && ok "the rollback restores production's version byte for byte ($PROD_MD5)" || bad "md5 after rollback: $(md5now)"
[ "$(acl)" = "$ACL0" ] && ok "owner and grants unchanged by the rollback" || bad "grants after rollback: $(acl)"
[ "$(prints "$OLD")" = "$BEFORE" ] && ok "after the rollback every old filter returns what it did before" || bad "old filters after rollback"
out=$(prints "'messages'"); echo "$out" | grep -q BAD_FILTER && ok "after the rollback messages is refused again" || bad "messages after rollback: $out"
out=$(apply "$MIG") && [ "$(md5now)" = "$NEW_MD5" ] && ok "the file applies again after the rollback" || bad "apply after rollback: $out"
grep -q "set local lock_timeout = '5s'" "$MIG" && grep -q "set local lock_timeout = '5s'" "$RB" && ok "the file and its rollback wait at most 5 seconds for a lock" || bad "lock_timeout missing"

echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
