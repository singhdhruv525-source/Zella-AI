#!/usr/bin/env bash
# Two sessions at once against sql/zella_legal_hold_deletions.sql (review on #232). Never production: the caller
# (run.sh) passes its own isolated test database, already checked by tests/lib/isolated_guard.sh, and switches
# vapi_deletion_live on in it; this script only checks that setting. Each race is gated, never timed: session A stops at
# a gate this script holds, and B must be seen blocked by A on the legal hold lock before the gate opens (run_gated).
#   1. a dispatch in flight, then a hold: the hold waits; the row was let go, so it counts as "may have been sent",
#      not cancelled
#   2. a hold in flight, then a dispatch: the dispatch waits and is refused; the row never goes out
#   3. a deletion queued in flight, then a hold: the hold waits and cancels it (it never survives the release)
#   4. a hold in flight, then a deletion queued: the queue waits, sees the hold and stores it cancelled
#   5. the worker paused after "go", before its request, and a hold placed then: the row counts as "may have been
#      sent" (never "already sent"); its result is recorded (done stays done, failed is cancelled and never retried
#      after the release)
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
hold() { echo "select public.zella_legal_hold_place('$SEC', '$(B "$1")', 'Counsel asked')"; }
q() { "${P[@]}" -c "$1" 2>&1; }
# the claim hands out rows only while vapi_deletion_live is on; run.sh switches it on in its own database. Only checked here.
[ "$(q "select value from public.platform_settings where key = 'vapi_deletion_live'")" = true ] \
  || { echo "FAIL vapi_deletion_live is not on in this test database (run.sh sets it)"; exit 1; }

# Two sessions in a known order, no timing: a gate session this script controls holds an advisory lock. Session A runs
# its first statements, then waits at the gate with its transaction open: pg_blocking_pids shows A blocked by the gate's
# pid. Session B then starts; the script waits until pg_blocking_pids shows B blocked by A's pid, on the legal hold
# advisory lock (pg_locks: advisory, not granted, that key), before it opens the gate. WAITED=1 proves that order.
# run_gated <A before the gate> <A after the gate> <B>; sets WAITED, OUTB (B's answer) and OUTA (A's output).
GK=232000002 TAG=$$
# this script's own sessions only (application name zr_<role>_<this pid>): ended when the script ends, on any exit, so
# no session of a failed run keeps the database open (run.sh then drops it)
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -c "select pg_terminate_backend(pid) from pg_stat_activity
  where application_name in ('"'"'zr_gate_$TAG'"'"', '"'"'zr_a_$TAG'"'"', '"'"'zr_b_$TAG'"'"') and pid <> pg_backend_pid()" > /dev/null 2>&1; wait' EXIT
until_t() { local i; for i in $(seq 1 150); do [ "$(q "$1")" = t ] && return 0; sleep 0.1; done; return 1; }
pid_of() { q "select pid from pg_stat_activity where application_name = '$1' and datname = current_database() limit 1"; }
# the legal hold lock as pg_locks shows an advisory lock taken with a bigint key: high and low 32 bits, objsubid 1
HOLDLOCK="locktype = 'advisory' and objsubid = 1
  and classid::bigint = (hashtextextended('zella_legal_holds', 0) >> 32) & 4294967295
  and objid::bigint = hashtextextended('zella_legal_holds', 0) & 4294967295"
run_gated() {
  local G=zr_gate_$TAG A=zr_a_$TAG Bn=zr_b_$TAG out="${TMPDIR:-/tmp}/zr_race.$TAG" gp ap bp gpid apid bpid
  PGAPPNAME=$G "${P[@]}" -c "select pg_advisory_lock($GK); select pg_sleep(60)" > /dev/null 2>&1 & gp=$!
  until_t "select exists (select 1 from pg_locks l join pg_stat_activity a using (pid) where a.application_name = '$G' and l.locktype = 'advisory' and l.granted)" \
    || { echo "FAIL the gate session never took its lock"; exit 1; }
  gpid=$(pid_of "$G")
  { printf 'begin;\n%s;\nselect pg_advisory_xact_lock_shared(%s);\n%s\ncommit;\n' "$1" "$GK" "$2" | PGAPPNAME=$A "${P[@]}" > "$out.a" 2>&1; } & ap=$!
  until_t "select exists (select 1 from pg_stat_activity where application_name = '$A' and $gpid = any (pg_blocking_pids(pid)))" \
    || { echo "FAIL session A was never blocked by the gate session: $(cat "$out.a")"; exit 1; }
  apid=$(pid_of "$A")
  { PGAPPNAME=$Bn "${P[@]}" -c "$3" > "$out" 2>&1; } & bp=$!
  WAITED=0
  until_t "select exists (select 1 from pg_stat_activity a join pg_locks l on l.pid = a.pid and not l.granted and $HOLDLOCK
             where a.application_name = '$Bn' and $apid = any (pg_blocking_pids(a.pid)))" && WAITED=1
  q "select pg_terminate_backend($gpid)" > /dev/null
  wait $ap || true; wait $bp || true; wait $gp 2> /dev/null || true
  OUTA=$(cat "$out.a"); OUTB=$(cat "$out"); rm -f "$out" "$out.a"
}

# 1. dispatch in flight, then the hold
run_gated "select public.zella_provider_deletion_dispatch('e3000000-0000-0000-0000-000000000001', (select claim_seq from public.provider_deletions where id = 'e3000000-0000-0000-0000-000000000001'))" "" "$(hold 1)"
r=$(q "select status || '/' || (dispatched_at is not null) from public.provider_deletions where id = 'e3000000-0000-0000-0000-000000000001'")
a=$(q "select new_data ->> 'deletions_may_have_been_sent' from public.audit_logs where action = 'business.legal_hold_placed' and business_id = '$(B 1)'")
[ $WAITED = 1 ] && [ "$r" = "sending/true" ] && [ "$a" = 1 ] && ok "a dispatch in flight, then a hold: the hold waits and counts the row as may have been sent (alerted), never cancels it" \
  || bad "dispatch then hold: waited=$WAITED row $r, counted as may have been sent: $a"

# 2. hold in flight, then the dispatch
run_gated "$(hold 2)" "" "select public.zella_provider_deletion_dispatch('e3000000-0000-0000-0000-000000000002', (select claim_seq from public.provider_deletions where id = 'e3000000-0000-0000-0000-000000000002'))"; d=$OUTB
r=$(q "select status || '/' || coalesce(last_error, '') || '/' || (dispatched_at is null) from public.provider_deletions where id = 'e3000000-0000-0000-0000-000000000002'")
[ $WAITED = 1 ] && [ "$d" = not_sending ] && [ "$r" = "cancelled/legal_hold/true" ] && ok "a hold in flight, then a dispatch: the dispatch waits and is refused; the row never goes out" \
  || bad "hold then dispatch: waited=$WAITED answer $d, row $r"

# 3. a deletion queued in flight, then the hold
run_gated "select public.zella_queue_provider_deletion('$(B 3)', 'zr-3', 'retention')" "" "$(hold 3)"
r=$(q "select status from public.provider_deletions where external_id = 'zr-3'")
[ $WAITED = 1 ] && [ "$r" = cancelled ] && ok "a deletion queued in flight, then a hold: the hold waits and cancels it" || bad "queue then hold: waited=$WAITED the row is $r"

# 4. hold in flight, then a deletion queued
run_gated "$(hold 4)" "" "select public.zella_queue_provider_deletion('$(B 4)', 'zr-4', 'retention')"
r=$(q "select status from public.provider_deletions where external_id = 'zr-4'")
[ $WAITED = 1 ] && [ "$r" = cancelled ] && ok "a hold in flight, then a deletion queued: it waits, sees the hold and is stored cancelled" || bad "hold then queue: waited=$WAITED the row is $r"

# 5. the worker paused between "go" and its request; a hold is placed in that pause
g=$(q "select public.zella_provider_deletion_dispatch('e3000000-0000-0000-0000-000000000051', (select claim_seq from public.provider_deletions where id = 'e3000000-0000-0000-0000-000000000051')) || public.zella_provider_deletion_dispatch('e3000000-0000-0000-0000-000000000052', (select claim_seq from public.provider_deletions where id = 'e3000000-0000-0000-0000-000000000052'))")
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
# session A holds the legal hold lock at the gate, then places the hold; B records a failed result meanwhile and must
# wait for that lock before it touches the row (the old order deadlocked)
run_gated "select pg_advisory_xact_lock(hashtextextended('zella_legal_holds', 0))" "$(hold 6);" \
  "select public.zella_provider_deletion_result('e3000000-0000-0000-0000-000000000006', 'failed', 'unsupported')"
res=$OUTB; bgout=$OUTA
r=$(q "select status from public.provider_deletions where id = 'e3000000-0000-0000-0000-000000000006'")
h=$(q "select count(*) from public.legal_holds where business_id = '$(B 6)' and released_at is null")
[ $WAITED = 1 ] && [[ "$res$bgout" != *deadlock* ]] && [ "$res" = not_sending ] && [ "$h" = 1 ] && [ "$r" = cancelled ] \
  && ok "a failed result racing a hold on a row never let go: no deadlock; the hold cancels it and the late result changes nothing" \
  || bad "result vs hold: waited=$WAITED result=$res hold=$h row=$r session: $(echo "$bgout$res" | grep -m1 -E 'ERROR|deadlock')"

[ $FAILS = 0 ] || exit 1
