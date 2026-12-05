#!/usr/bin/env bash
# Two sessions at once against sql/zella_legal_hold_deletions.sql (review on #232). Never production: the caller
# (run.sh) passes its own isolated test database, already checked by tests/lib/isolated_guard.sh.
#   1. a dispatch in flight, then a hold: the hold waits; the row was let go, so it counts as "may have been sent",
#      not cancelled
#   2. a hold in flight, then a dispatch: the dispatch waits and is refused; the row never goes out
#   3. a deletion queued in flight, then a hold: the hold waits and cancels it (it never survives the release)
#   4. a hold in flight, then a deletion queued: the queue waits, sees the hold and stores it cancelled
#   5. the worker paused after "go", before its request, and a hold placed then (review on #232): the row counts as
#      "may have been sent" (never "already sent"); its result is recorded (done stays done, failed is cancelled and
#      never retried after the release)
#   6. a failed result racing a hold on a row never let go: the result takes the hold lock before the row, so the two
#      queue instead of deadlocking; the hold cancels the row and the late result changes nothing
# Usage: race.sh <db>     Prints PASS/FAIL lines; exits 1 on any failure.
set -uo pipefail
DB=$1; REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
FAILS=0; ok() { echo "PASS $1"; }; bad() { echo "FAIL $1"; FAILS=$((FAILS + 1)); }
SEC=e1000000-0000-0000-0000-000000000001 OWN=e1000000-0000-0000-0000-000000000002
B() { echo "e2000000-0000-0000-0000-00000000000$1"; }
"${P[@]}" > /dev/null <<SQL
insert into auth.users (id, email, invited_at) values ('$SEC', 'race-sec@example.com', now()) on conflict do nothing;
insert into auth.users (id, email, invited_at) values ('$OWN', 'race-owner@example.com', now()) on conflict do nothing;
insert into public.platform_admins (user_id, role) values ('$SEC', 'security_admin'), ('$OWN', 'zella_owner') on conflict do nothing;
insert into public.platform_settings (key, value) values ('vapi_deletion_live', 'true'::jsonb) on conflict (key) do update set value = excluded.value;
insert into public.platform_role_permissions (role, permission) values ('security_admin', 'security.manage') on conflict do nothing;
insert into public.businesses (id, name) values ('$(B 1)', 'Race 1'), ('$(B 2)', 'Race 2'), ('$(B 3)', 'Race 3'), ('$(B 4)', 'Race 4'),
  ('$(B 5)', 'Race 5'), ('$(B 6)', 'Race 6')
  on conflict do nothing;
insert into public.provider_deletions (id, provider, object_kind, external_id, business_id, reason, status, attempts) values
  ('e3000000-0000-0000-0000-000000000001', 'vapi', 'call', 'zr-1', '$(B 1)', 'retention', 'sending', 1),
  ('e3000000-0000-0000-0000-000000000002', 'vapi', 'call', 'zr-2', '$(B 2)', 'retention', 'sending', 1),
  ('e3000000-0000-0000-0000-000000000051', 'vapi', 'call', 'zr-5a', '$(B 5)', 'retention', 'sending', 1),
  ('e3000000-0000-0000-0000-000000000052', 'vapi', 'call', 'zr-5b', '$(B 5)', 'retention', 'sending', 1),
  ('e3000000-0000-0000-0000-000000000006', 'vapi', 'call', 'zr-6', '$(B 6)', 'retention', 'sending', 1)
  on conflict do nothing;
SQL
# background session: begin, one statement, hold the transaction open for 2 seconds, commit
bg() { { printf 'begin;\n%s;\nselect pg_sleep(2);\ncommit;\n' "$1" | "${P[@]}" > /dev/null 2>&1; } & BGPID=$!; sleep 0.6; }
hold() { echo "select public.zella_legal_hold_place('$SEC', '$(B "$1")', 'Counsel asked')"; }
q() { "${P[@]}" -c "$1" 2>&1; }

# 1. dispatch in flight, then the hold
bg "select public.zella_provider_deletion_dispatch('e3000000-0000-0000-0000-000000000001')"
q "$(hold 1)" > /dev/null; wait $BGPID
r=$(q "select status || '/' || (dispatched_at is not null) from public.provider_deletions where id = 'e3000000-0000-0000-0000-000000000001'")
a=$(q "select new_data ->> 'deletions_may_have_been_sent' from public.audit_logs where action = 'business.legal_hold_placed' and business_id = '$(B 1)'")
[ "$r" = "sending/true" ] && [ "$a" = 1 ] && ok "a dispatch in flight, then a hold: the hold waits and counts the row as may have been sent (alerted), never cancels it" \
  || bad "dispatch then hold: row $r, counted as may have been sent: $a"

# 2. hold in flight, then the dispatch
bg "$(hold 2)"
d=$(q "select public.zella_provider_deletion_dispatch('e3000000-0000-0000-0000-000000000002')"); wait $BGPID
r=$(q "select status || '/' || coalesce(last_error, '') || '/' || (dispatched_at is null) from public.provider_deletions where id = 'e3000000-0000-0000-0000-000000000002'")
[ "$d" = not_sending ] && [ "$r" = "cancelled/legal_hold/true" ] && ok "a hold in flight, then a dispatch: the dispatch waits and is refused; the row never goes out" \
  || bad "hold then dispatch: answer $d, row $r"

# 3. a deletion queued in flight, then the hold
bg "select public.zella_queue_provider_deletion('$(B 3)', 'zr-3', 'retention')"
q "$(hold 3)" > /dev/null; wait $BGPID
r=$(q "select status from public.provider_deletions where external_id = 'zr-3'")
[ "$r" = cancelled ] && ok "a deletion queued in flight, then a hold: the hold waits and cancels it" || bad "queue then hold: the row is $r"

# 4. hold in flight, then a deletion queued
bg "$(hold 4)"
q "select public.zella_queue_provider_deletion('$(B 4)', 'zr-4', 'retention')" > /dev/null; wait $BGPID
r=$(q "select status from public.provider_deletions where external_id = 'zr-4'")
[ "$r" = cancelled ] && ok "a hold in flight, then a deletion queued: it waits, sees the hold and is stored cancelled" || bad "hold then queue: the row is $r"

# 5. the worker paused between "go" and its request; a hold is placed in that pause
g=$(q "select public.zella_provider_deletion_dispatch('e3000000-0000-0000-0000-000000000051') || public.zella_provider_deletion_dispatch('e3000000-0000-0000-0000-000000000052')")
H5=$(q "select public.zella_legal_hold_place('$SEC', '$(B 5)', 'Counsel asked') ->> 'id'")
r=$(q "select string_agg(external_id || '=' || status, ',' order by external_id) from public.provider_deletions where business_id = '$(B 5)'")
a=$(q "select (new_data ->> 'deletions_may_have_been_sent') || '/' || (new_data ->> 'deletions_cancelled') from public.audit_logs where action = 'business.legal_hold_placed' and business_id = '$(B 5)'")
t=$(q "select title from public.platform_alerts where kind = 'provider_deletion_sent_before_hold' and business_id = '$(B 5)'")
d1=$(q "select public.zella_provider_deletion_result('e3000000-0000-0000-0000-000000000051', 'done', null)")
d2=$(q "select public.zella_provider_deletion_result('e3000000-0000-0000-0000-000000000052', 'failed', 'vapi 503')")
q "select public.zella_legal_hold_release('$OWN', '$H5', 'Counsel released it')" > /dev/null
q "update public.provider_deletions set next_attempt_at = now() - interval '1 hour' where business_id = '$(B 5)'" > /dev/null
c=$(q "select count(*) from jsonb_array_elements(public.zella_provider_deletions_claim(100)) x where x ->> 'external_id' like 'zr-5%'")
f=$(q "select string_agg(external_id || '=' || status || '/' || coalesce(last_error, ''), ',' order by external_id) from public.provider_deletions where business_id = '$(B 5)'")
[ "$g" = gogo ] && [ "$r" = "zr-5a=sending,zr-5b=sending" ] && [ "$a" = "2/0" ] && [ "$t" = "A call deletion may have been sent when a legal hold was placed" ] \
  && [ "$d1/$d2" = "done/failed" ] && [ "$c" = 0 ] && [ "$f" = "zr-5a=done/,zr-5b=cancelled/legal_hold: vapi 503" ] \
  && ok "the worker paused after go, a hold placed then: counted as may have been sent (never already sent), the results recorded, the failed one cancelled and never retried after the release" \
  || bad "pause after go: go=$g rows=$r audit=$a alert=$t results=$d1/$d2 claimed=$c final=$f"

# 6. a failed result racing a hold on a row never let go (the lock order that could deadlock)
{ printf "begin;\nselect pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0));\nselect pg_sleep(1.5);\n%s;\nselect pg_sleep(0.5);\ncommit;\n" "$(hold 6)" \
    | "${P[@]}" > "${TMPDIR:-/tmp}/zr6.$$" 2>&1; } & BGPID=$!; sleep 0.5
res=$(q "select public.zella_provider_deletion_result('e3000000-0000-0000-0000-000000000006', 'failed', 'unsupported')"); wait $BGPID
bgout=$(cat "${TMPDIR:-/tmp}/zr6.$$"); rm -f "${TMPDIR:-/tmp}/zr6.$$"
r=$(q "select status from public.provider_deletions where id = 'e3000000-0000-0000-0000-000000000006'")
h=$(q "select count(*) from public.legal_holds where business_id = '$(B 6)' and released_at is null")
[[ "$res$bgout" != *deadlock* ]] && [ "$res" = not_sending ] && [ "$h" = 1 ] && [ "$r" = cancelled ] \
  && ok "a failed result racing a hold on a row never let go: no deadlock; the hold cancels it and the late result changes nothing" \
  || bad "result vs hold: result=$res hold=$h row=$r session: $(echo "$bgout" | grep -m1 -E 'ERROR|deadlock')"

[ $FAILS = 0 ] || exit 1
