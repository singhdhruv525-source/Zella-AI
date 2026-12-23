#!/usr/bin/env bash
# sql/zella_legal_hold_deletions.sql on an isolated copy of production's schema: the test fails without the file and
# passes with it (applied twice); the rollback refuses while a deletion is cancelled, then (twice) restores everything
# exactly; the file applies again. Never production.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_legal_hold_deletions   # applied (sql/MANIFEST): the state just before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zpr_legal_hold_del_$$
# a run-unique template name: build_live.sh checks the template name even with --until (which builds none), so the
# shared default zlive, claimed by another run, would refuse this one (CodeAnt on #769)
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-${DB}_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
# on any exit: drop this run's own database, also while a session of a failed race is still connected (WITH (FORCE)
# ends connections to this database only). A cleanup that fails is reported and fails the run; never hidden.
cleanup() {
  local rc=$? err
  if ! err=$(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB with (force)" 2>&1); then
    echo "CLEANUP FAILED: test database $DB was not dropped (vapi_deletion_live may still be on in it): $err" >&2; rc=1
  fi
  exit $rc
}
# set before the database is created (CodeAnt on #232), so a build that stops halfway is cleaned up too
trap cleanup EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"}
F="$REPO/sql/zella_legal_hold_deletions.sql"; RB="$REPO/sql/rollback/zella_legal_hold_deletions_rollback.sql"
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
if ! zown_now; then
if "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
echo "PASS the test fails without the migration"
fi
# a business already on hold when the file is applied (review on #232): its queued and failed deletions are cancelled by
# the file itself, and a deletion the old worker had claimed is stamped and counts as may have been sent (the old
# worker sent right away)
H=f1000000-0000-0000-0000-000000000001; HB=f2000000-0000-0000-0000-00000000000a; OB=f2000000-0000-0000-0000-00000000000b
HO=f1000000-0000-0000-0000-000000000002; RLB=f2000000-0000-0000-0000-00000000000c
if ! zown_now; then
"${P[@]}" > /dev/null <<SQL
insert into auth.users (id, email, invited_at) values ('$H', 'pre-sec@example.com', now());
insert into auth.users (id, email, invited_at) values ('$HO', 'pre-owner@example.com', now());
insert into public.platform_admins (user_id, role) values ('$H', 'security_admin'), ('$HO', 'zella_owner');
insert into public.platform_role_permissions (role, permission) values ('security_admin', 'security.manage') on conflict do nothing;
insert into public.businesses (id, name) values ('$HB', 'On hold before'), ('$OB', 'No hold before'), ('$RLB', 'Released while the file applies');
select public.zella_legal_hold_place('$H', '$HB', 'Counsel asked before the file');
select public.zella_legal_hold_place('$H', '$RLB', 'Counsel asked before the file');
insert into public.provider_deletions (provider, object_kind, external_id, business_id, reason, status, attempts) values
  ('vapi', 'call', 'zp-q', '$HB', 'retention', 'queued', 0), ('vapi', 'call', 'zp-f', '$HB', 'retention', 'failed', 2),
  ('vapi', 'call', 'zp-s', '$HB', 'retention', 'sending', 1), ('vapi', 'call', 'zp-o', '$OB', 'retention', 'queued', 0),
  ('vapi', 'call', 'zp-r', '$RLB', 'retention', 'queued', 0),
  -- the worker-first window (review on #232): the earlier claim ran this row's counter up to 12 while the new worker
  -- sent nothing
  ('vapi', 'call', 'zp-w', '$OB', 'retention', 'sending', 12),
  -- the earlier result function left a tenth failure as failed, never claimed again (CodeAnt on #232): a dead letter on
  -- apply, unless its business is on hold (then cancelled)
  ('vapi', 'call', 'zp-d', '$OB', 'retention', 'failed', 10), ('vapi', 'call', 'zp-dh', '$HB', 'retention', 'failed', 10);
SQL
# read committed only: at repeatable read the file refuses and changes nothing
out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$F"; } | "${P[@]}" -f - 2>&1) && { echo "FAIL the file ran at repeatable read"; exit 1; }
[[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL isolation: $out"; exit 1; }
echo "PASS the file refuses at any isolation but read committed (ISOLATION_REQUIRED)"
before=$(fp)
# a release of RLB in progress while the file applies (review on #232), made deterministic: a gate session this test
# controls holds an advisory lock; the release session runs the release and then waits on that gate, so it is open and
# uncommitted at a known point. The test then sees the file blocked on legal_holds (pg_locks, not granted) before it
# opens the gate. The file waits for the release, so RLB's deletion, released, stays queued.
RH=$("${P[@]}" -c "select id from public.legal_holds where business_id = '$RLB'")
GK=232000001 GATE=zlhd_gate_$$ REL=zlhd_rel_$$ MIG=zlhd_mig_$$
# poll: wait up to 15 s for a query to answer t
until_t() { local i; for i in $(seq 1 150); do [ "$("${P[@]}" -c "$1" 2>/dev/null)" = t ] && return 0; sleep 0.1; done; return 1; }
pid_of() { "${P[@]}" -c "select pid from pg_stat_activity where application_name = '$1' and datname = current_database() limit 1"; }
PGAPPNAME=$GATE "${P[@]}" -c "select pg_advisory_lock($GK); select pg_sleep(60)" > /dev/null 2>&1 & GPID=$!
until_t "select exists (select 1 from pg_locks l join pg_stat_activity a using (pid) where a.application_name = '$GATE' and l.locktype = 'advisory' and l.granted)" \
  || { echo "FAIL the gate session never took its lock"; exit 1; }
{ printf "begin;\nselect public.zella_legal_hold_release('$HO', '$RH', 'Counsel released it');\nselect pg_advisory_xact_lock_shared($GK);\ncommit;\n" \
    | PGAPPNAME=$REL "${P[@]}" > /dev/null 2>&1; } & RPID=$!
until_t "select exists (select 1 from pg_stat_activity where application_name = '$REL' and wait_event_type = 'Lock')" \
  || { echo "FAIL the release session never reached the gate"; exit 1; }
[ "$("${P[@]}" -c "select released_at is null from public.legal_holds where id = '$RH'")" = t ] || { echo "FAIL the release committed before the gate"; exit 1; }
PGAPPNAME=$MIG "${P[@]}" -f "$F" > "${TMPDIR:-/tmp}/zlhd_mig.$$" 2>&1 & MPID=$!
waited=0
until_t "select exists (select 1 from pg_locks l join pg_stat_activity a using (pid) where a.application_name = '$MIG' and a.wait_event_type = 'Lock'
           and not l.granted and l.locktype = 'relation' and l.relation = 'public.legal_holds'::regclass)" && waited=1
# open the gate either way, so nothing is left waiting
"${P[@]}" -c "select pg_terminate_backend(pid) from pg_stat_activity where application_name = '$GATE'" > /dev/null
wait $RPID; wait $MPID || { echo "FAIL the file did not apply: $(grep -m1 ERROR "${TMPDIR:-/tmp}/zlhd_mig.$$")"; exit 1; }
rm -f "${TMPDIR:-/tmp}/zlhd_mig.$$"; wait $GPID 2> /dev/null || true
[ $waited = 1 ] || { echo "FAIL the file did not wait for the release in progress (no lock wait on legal_holds)"; exit 1; }
[ "$("${P[@]}" -c "select released_at is not null from public.legal_holds where id = '$RH'")" = t ] || { echo "FAIL the release did not commit"; exit 1; }
echo "PASS while a release is held open at a known point, the file waits on legal_holds (seen in pg_locks), then applies after it"
"${P[@]}" -f "$F"
r=$("${P[@]}" -c "select string_agg(external_id || '=' || status || '/' || (dispatched_at is not null), ',' order by external_id) from public.provider_deletions where external_id like 'zp-%'")
[ "$r" = "zp-d=dead_letter/false,zp-dh=cancelled/false,zp-f=cancelled/false,zp-o=queued/false,zp-q=cancelled/false,zp-r=queued/false,zp-s=sending/true,zp-w=sending/true" ] || { echo "FAIL a hold placed before the file: $r"; exit 1; }
echo "PASS a hold placed before the file: its queued and failed deletions are cancelled on apply, a claimed one counts as may have been sent, other businesses untouched"
echo "PASS a release in progress while the file applies: the file waits for it, and the released business's deletion stays queued"
# D-111 (CodeAnt on #232): the claimed row of a business already on hold may have been sent: applying the file raises
# the same urgent alert as placing a hold, once (the file ran twice above), naming the business and the count only
a=$("${P[@]}" -c "select count(*) || '/' || coalesce(max(severity), '') || '/' || coalesce(max(meta ->> 'may_have_been_sent'), '') from public.platform_alerts
  where kind = 'provider_deletion_sent_before_hold' and business_id = '$HB' and status <> 'resolved'")
o=$("${P[@]}" -c "select count(*) from public.platform_alerts where kind = 'provider_deletion_sent_before_hold' and business_id is distinct from '$HB'")
[ "$a" = "1/urgent/1" ] && [ "$o" = 0 ] || { echo "FAIL a hold placed before the file: may-have-been-sent alert $a, others $o"; exit 1; }
echo "PASS a hold placed before the file: its claimed deletion raises one urgent may-have-been-sent alert on apply, no other business"
# this setup's own alert is removed, so test.sql's "no alert for another business" checks only its own businesses
"${P[@]}" -c "delete from public.platform_alerts where kind = 'provider_deletion_sent_before_hold' and business_id = '$HB'" > /dev/null
# a tenth failure left as failed by the earlier result function is a dead letter with its alert, and an owner puts it back
DID=$("${P[@]}" -c "select id from public.provider_deletions where external_id = 'zp-d'")
d=$("${P[@]}" -c "select last_error like 'attempts_exhausted%' from public.provider_deletions where id = '$DID'")
a=$("${P[@]}" -c "select count(*) from public.platform_alerts where kind = 'provider_deletion_failed' and dedupe_key = '$DID' and detail like 'Stopped after 10 attempts%'")
t=$("${P[@]}" -c "select public.zella_provider_deletion_retry('$HO', '$DID', 'Checked at Vapi')")
[ "$d" = t ] && [ "$a" = 1 ] && [ "$t" = queued ] || { echo "FAIL a tenth failure before the file: error $d, alerts $a, retry $t"; exit 1; }
"${P[@]}" -c "delete from public.provider_deletions where id = '$DID'" > /dev/null
echo "PASS a tenth failure left as failed before the file becomes a dead letter with its alert on apply, and an owner puts it back"
else   # production now: the people, and one row whose counter an earlier worker ran past 10 (checked below)
"${P[@]}" > /dev/null <<SQL
insert into auth.users (id, email, invited_at) values ('$H', 'pre-sec@example.com', now()), ('$HO', 'pre-owner@example.com', now());
insert into public.platform_admins (user_id, role) values ('$H', 'security_admin'), ('$HO', 'zella_owner');
insert into public.platform_role_permissions (role, permission) values ('security_admin', 'security.manage') on conflict do nothing;
insert into public.businesses (id, name) values ('$OB', 'No hold before');
insert into public.provider_deletions (provider, object_kind, external_id, business_id, reason, status, attempts, dispatched_at, dispatched_attempt) values
  ('vapi', 'call', 'zp-w', '$OB', 'retention', 'sending', 12, now() - interval '1 hour', 12);
SQL
fi
out=$("${P[@]}" -f "$HERE/test.sql" 2>&1) || { echo "FAIL $(grep -m2 -E 'ERROR|CONTEXT' <<< "$out" | tr '\n' ' ')"; exit 1; }
echo "$out"
# the worker's claim hands out rows only while vapi_deletion_live is on: switched on here, in this run's own throwaway
# database (created above by build_live.sh, dropped on exit; .coderabbit.yaml exception); race.sh only checks it
"${P[@]}" -c "insert into public.platform_settings (key, value) values ('vapi_deletion_live', 'true'::jsonb)
  on conflict (key) do update set value = excluded.value" > /dev/null
# the worker-first window, after the file: that row is reclaimed (it may have been sent), let go, and its first real
# failed answer makes it a visible dead letter with its alert; a Zella Voice owner puts it back (D-118)
"${P[@]}" -c "update public.provider_deletions set next_attempt_at = now() - interval '11 minutes' where external_id = 'zp-w'" > /dev/null
WC=$("${P[@]}" -c "select x ->> 'claim' from jsonb_array_elements(public.zella_provider_deletions_claim(100)) x where x ->> 'external_id' = 'zp-w'")
WID=$("${P[@]}" -c "select id from public.provider_deletions where external_id = 'zp-w'")
# a worker holding an earlier claim of this row is never let go (CodeAnt on #232): 'stale', nothing stamped
s=$("${P[@]}" -c "select public.zella_provider_deletion_dispatch('$WID', $WC - 1) || '/' || (dispatched_attempt is not distinct from 12) from public.provider_deletions where id = '$WID'")
[ "$s" = "stale/true" ] || { echo "FAIL a stale claim was let go: $s"; exit 1; }
echo "PASS the dispatch step answers 'stale' to a worker holding an earlier claim, stamping nothing"
"${P[@]}" -c "select public.zella_provider_deletion_dispatch('$WID', $WC), public.zella_provider_deletion_result('$WID', 'failed', 'vapi 503', $WC)" > /dev/null
w=$("${P[@]}" -c "select status || '/' || attempts from public.provider_deletions where id = '$WID'")
a=$("${P[@]}" -c "select count(*) from public.platform_alerts where kind = 'provider_deletion_failed' and dedupe_key = '$WID' and detail like 'Stopped after 10 attempts%'")
t=$("${P[@]}" -c "select public.zella_provider_deletion_retry('$HO', '$WID', 'Checked at Vapi')")
[ "$w" = "dead_letter/13" ] && [ "$a" = 1 ] && [ "$t" = queued ] \
  && echo "PASS the worker-first window: a row the earlier counter ran past 10 ends, after one real failure, as a dead letter with its alert, and an owner puts it back" \
  || { echo "FAIL worker-first window: row $w, alerts $a, retry $t"; exit 1; }
bash "$HERE/race.sh" "$DB" || exit 1
# a row the worker can't send (an unsupported provider, kind or id) is never let go, yet each recorded failure uses an
# attempt: it ends as a visible dead letter with its alert after 10, never retried for ever (CodeAnt on #232; the
# documentation says so)
UID_=$("${P[@]}" -c "insert into public.provider_deletions (provider, object_kind, external_id, reason, status, attempts) values ('vapi', 'call', 'zu-1', 'retention', 'queued', 0) returning id")
for i in $(seq 1 10); do
  "${P[@]}" -c "update public.provider_deletions set next_attempt_at = now() - interval '1 hour' where id = '$UID_'" > /dev/null
  UC=$("${P[@]}" -c "select x ->> 'claim' from jsonb_array_elements(public.zella_provider_deletions_claim(100)) x where x ->> 'id' = '$UID_'")
  [ -n "$UC" ] || { echo "FAIL the unsupported row was not claimed on round $i"; exit 1; }
  "${P[@]}" -c "select public.zella_provider_deletion_result('$UID_', 'failed', 'unsupported', $UC)" > /dev/null
done
u=$("${P[@]}" -c "select status || '/' || attempts || '/' || (dispatched_at is null) from public.provider_deletions where id = '$UID_'")
a=$("${P[@]}" -c "select count(*) from public.platform_alerts where kind = 'provider_deletion_failed' and dedupe_key = '$UID_'")
[ "$u" = "dead_letter/10/true" ] && [ "$a" = 1 ] \
  && echo "PASS a row the worker can't send uses an attempt per recorded failure and ends as a dead letter with its alert, never let go" \
  || { echo "FAIL unsupported row: $u, alerts $a"; exit 1; }
"${P[@]}" -c "delete from public.provider_deletions where id = '$UID_'" > /dev/null
if ! zown_now; then
# a cancelled deletion blocks the rollback, and nothing changes
"${P[@]}" -c "insert into public.provider_deletions (provider, object_kind, external_id, reason, status) values ('vapi', 'call', 'zt-kept', 'retention', 'cancelled')"
applied=$(fp)
out=$("${P[@]}" -f "$RB" 2>&1) && { echo "FAIL the rollback ran with a cancelled deletion"; exit 1; }
[[ "$out" == *ROLLBACK_BLOCKED* ]] && [ "$(fp)" = "$applied" ] || { echo "FAIL rollback guard: $out"; exit 1; }
echo "PASS the rollback refuses while a deletion is cancelled, changing nothing"
"${P[@]}" -c "delete from public.provider_deletions where external_id = 'zt-kept' or external_id like 'zp-%' or external_id like 'zr-%'"
# a row a hold left in flight (held_at, still sending) blocks the rollback too: without held_at a failed answer after the
# release would be retried (review 6201847052 on #232)
"${P[@]}" -c "insert into public.provider_deletions (provider, object_kind, external_id, reason, status, held_at) values ('vapi', 'call', 'zt-held', 'retention', 'sending', now())"
applied=$(fp)
out=$("${P[@]}" -f "$RB" 2>&1) && { echo "FAIL the rollback ran with a held deletion in flight"; exit 1; }
[[ "$out" == *ROLLBACK_BLOCKED*"in flight"* ]] && [ "$(fp)" = "$applied" ] || { echo "FAIL rollback guard (held in flight): $out"; exit 1; }
echo "PASS the rollback refuses while a deletion a hold left in flight is still sending, changing nothing"
"${P[@]}" -c "delete from public.provider_deletions where external_id = 'zt-held'"
# the rollback checks the trigger and the status check themselves, not only the functions (review on #232)
"${P[@]}" -c "drop trigger zella_provider_deletion_hold on public.provider_deletions;
  create trigger zella_provider_deletion_hold before insert or update of status on public.provider_deletions
  for each row when (new.business_id is not null) execute function public.zella_provider_deletion_hold_trg()"
changed=$(fp)
out=$("${P[@]}" -f "$RB" 2>&1) && { echo "FAIL the rollback ran over a changed trigger"; exit 1; }
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$changed" ] || { echo "FAIL trigger drift: $out"; exit 1; }
"${P[@]}" -c "drop trigger zella_provider_deletion_hold on public.provider_deletions;
  create trigger zella_provider_deletion_hold before insert or update of status on public.provider_deletions
  for each row execute function public.zella_provider_deletion_hold_trg()"
echo "PASS the rollback refuses a changed trigger (ROLLBACK_DRIFT), changing nothing"
"${P[@]}" -c "alter table public.provider_deletions drop constraint provider_deletions_status_check;
  alter table public.provider_deletions add constraint provider_deletions_status_check
  check (status = any (array['queued', 'sending', 'done', 'failed', 'not_found', 'cancelled', 'dead_letter', 'paused']))"
out=$("${P[@]}" -f "$RB" 2>&1) && { echo "FAIL the rollback ran over a changed status check"; exit 1; }
[[ "$out" == *ROLLBACK_DRIFT* ]] && grep -q paused <<< "$("${P[@]}" -c "select pg_get_constraintdef(oid) from pg_constraint where conname = 'provider_deletions_status_check'")" \
  || { echo "FAIL status check drift: $out"; exit 1; }
"${P[@]}" -c "alter table public.provider_deletions drop constraint provider_deletions_status_check;
  alter table public.provider_deletions add constraint provider_deletions_status_check
  check (status = any (array['queued', 'sending', 'done', 'failed', 'not_found', 'cancelled', 'dead_letter']))"
echo "PASS the rollback refuses a changed status check (ROLLBACK_DRIFT), changing nothing"
out=$({ echo "set default_transaction_isolation = 'repeatable read';"; cat "$RB"; } | "${P[@]}" -f - 2>&1) && { echo "FAIL the rollback ran at repeatable read"; exit 1; }
[[ "$out" == *ISOLATION_REQUIRED* ]] || { echo "FAIL rollback isolation: $out"; exit 1; }
echo "PASS the rollback refuses at any isolation but read committed (ISOLATION_REQUIRED)"
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
[ "$(fp)" = "$before" ] && [ "$("${P[@]}" -c "select count(*) from public.zella_function_archive where migration = 'zella_legal_hold_deletions'")" = 0 ] \
  || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
echo "PASS rollback twice restores production's structure exactly"
"${P[@]}" -f "$F"
echo "PASS applies again after the rollback"
# a changed function stops the file, and nothing changes
"${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef('public.zella_provider_deletion_dispatch(uuid,bigint)'::regprocedure), 'begin', 'begin perform 1;'); end \$\$"
drifted=$(fp)
out=$("${P[@]}" -f "$F" 2>&1) && { echo "FAIL the file ran over a changed dispatch function"; exit 1; }
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(fp)" = "$drifted" ] || { echo "FAIL forward drift: $out"; exit 1; }
echo "PASS a changed function stops the file (VERSION_MISMATCH), changing nothing"
fi
