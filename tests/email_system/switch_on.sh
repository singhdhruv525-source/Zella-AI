#!/bin/bash
# Emails queued before email was switched on are never sent (sql/zella_email_switch_on_cutoff.sql, owner decision
# 4 Dec 2026, option A "Don't send old ones"): the moment email_live is turned on is recorded; at claim time a row
# created before that moment finishes as dry_run with a plain reason and is never handed out as sending; a row created
# after it is sent as before. Turning email_live on again moves the moment; on while already on does not. Apply, again,
# exact rollback, again, apply.
# Isolated server only (QA-1); fake businesses and people (SEC-4). Nothing is sent: the claim only hands rows to a
# worker, and no worker runs here (NN-3).
#   tests/email_system/switch_on.sh
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zemail_live}
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zemail_switch_on}
loc_people
B=$(mkbiz 'Test Acme Salons' 'America/Chicago'); member "$B" "${U}01" owner > /dev/null
M=zella_email_switch_on_cutoff
setlive() { q "insert into public.platform_settings (key, value, updated_at) values ('email_live', '$1'::jsonb, now())
               on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at" > /dev/null; }
queue() { # key, age: an email for the owner, created that long ago
  q "select public.zella_queue_platform_email('$B', 'M2', 'email:M2:$1:${U}01', 'person1@locations.test', 'A notice', '<p>x</p>', 'x', true, '${U}01', '{}')" > /dev/null
  q "update public.platform_emails set created_at = now() - interval '$2', next_attempt_at = now() - interval '$2' where dedupe_key = 'email:M2:$1:${U}01'" > /dev/null
}
st() { q "select status || '|' || coalesce(last_error, '-') from public.platform_emails where dedupe_key = 'email:M2:$1:${U}01'"; }
claimed() { q "select coalesce(string_agg(dedupe_key, ',' order by dedupe_key), 'none') from public.zella_claim_platform_emails(50)"; }
since() { q "select coalesce((select value #>> '{}' from public.platform_settings where key = 'email_live_on_at'), 'unset')"; }
OLDCLAIM=$(q "select md5(pg_get_functiondef('public.zella_claim_platform_emails(integer)'::regprocedure))")

setlive false
apply_cycle $M
[ "$(q "select count(*) from public.zella_function_archive where migration = '$M'")" = 1 ] && ok "the claim it replaces is archived first" || bad "archive"

# ---- an email queued 3 days before switch-on, whose claim never ran while email was off
queue old '3 days'
[ "$(st old)" = "queued|-" ] || bad "fixture: the old email is not waiting"
[ "$(since)" = unset ] && ok "no switch-on moment until email_live is turned on" || bad "since before: $(since)"
setlive true
S1=$(since)
[ "$(q "select ('$S1'::timestamptz between now() - interval '1 minute' and now())::text")" = true ] && ok "turning email_live on records the moment (email_live_on_at)" || bad "since $S1"
C=$(claimed)
[ "$C" = none ] && [ "$(st old)" = "dry_run|Queued before email was switched on" ] \
  && ok "the email queued 3 days before switch-on is never handed out: it ends dry_run, \"Queued before email was switched on\"" || bad "old email: $C $(st old)"
[ "$(claimed)/$(st old)" = "none/dry_run|Queued before email was switched on" ] && ok "and stays that way (final, never sent later)" || bad "old again"

# ---- an email created after switch-on is sent as before
queue new '0 seconds'
[ "$(claimed)/$(q "select status from public.platform_emails where dedupe_key = 'email:M2:new:${U}01'")" = "email:M2:new:${U}01/sending" ] \
  && ok "an email created after switch-on is handed out for sending" || bad "new email: $(st new)"

# ---- on while already on keeps the moment; off and on again moves it
setlive true
[ "$(since)" = "$S1" ] && ok "setting email_live on while it is already on keeps the first moment" || bad "moved while on: $(since)"
setlive false
queue whileoff '1 hour'
q "update public.platform_emails set next_attempt_at = now() + interval '1 hour' where dedupe_key = 'email:M2:whileoff:${U}01'" > /dev/null   # not due while off
claimed > /dev/null
[ "$(st whileoff)" = "queued|-" ] || bad "fixture: the email queued while off was finished early"
q "update public.platform_emails set next_attempt_at = now() - interval '1 minute' where dedupe_key = 'email:M2:whileoff:${U}01'" > /dev/null
sleep 1; setlive true
[ "$(q "select ('$(since)'::timestamptz > '$S1'::timestamptz)::text")" = true ] && ok "switched off and on again: the new moment is recorded" || bad "since not moved"
[ "$(claimed)/$(st whileoff)" = "none/dry_run|Queued before email was switched on" ] \
  && ok "an email queued while it was off (its try not yet due then) is not sent at the next switch-on" || bad "while off: $(st whileoff)"

# ---- queued and switched on in one transaction (CodeAnt on #288): now() is the same for the queued row and the switch-on,
# so the moment is read from the clock when email_live is turned on; the email queued first in that transaction is never sent
setlive false
q "begin;
   select public.zella_queue_platform_email('$B', 'M2', 'email:M2:sametxn:${U}01', 'person1@locations.test', 'A notice', '<p>x</p>', 'x', true, '${U}01', '{}');
   insert into public.platform_settings (key, value, updated_at) values ('email_live', 'true'::jsonb, now())
     on conflict (key) do update set value = excluded.value, updated_at = excluded.updated_at;
   commit;" > /dev/null
C=$(claimed)
[ "$(q "select ((select value #>> '{}' from public.platform_settings where key = 'email_live_on_at')::timestamptz > created_at)::text from public.platform_emails where dedupe_key = 'email:M2:sametxn:${U}01'")" = true ] \
  && [ "$(st sametxn)" = "dry_run|Queued before email was switched on" ] && [ "$C" = none ] \
  && ok "an email queued earlier in the transaction that switches email on is before the moment, and is not sent" || bad "same transaction: claimed $C, $(st sametxn)"

# ---- through the audited switch functions (the owner asks, the partner approves): the moment is recorded there too
setlive false
S2=$(since)
srv "select public.zella_platform_partner_set('${U}07', '${U}10', 'The owner names the partner')" > /dev/null
RID=$(srv "select public.zella_live_switch_request_on('${U}07', 'email_live', null, 'Email provider set up')")
D=$(srv "select public.zella_live_switch_decide('${U}10', '$RID', true, 'ON', 'Partner agrees')")
[ "$(q "select value #>> '{}' from public.platform_settings where key = 'email_live'")" = true ] && [ "$(q "select ('$(since)'::timestamptz > '$S2'::timestamptz)::text")" = true ] \
  && ok "switched on through the audited request and approval: the moment is recorded in that same change" || bad "audited switch: $RID / $D / $(since)"
# ---- who may write the moment; the original claim comes back exactly
[ -n "$(as "${U}01" "update public.platform_settings set value = to_jsonb(now()) where key = 'email_live_on_at'" | grep -i 'permission denied')" ] \
  && ok "signed in people can't change the switch-on moment" || bad "moment writable"
[ -n "$(as "${U}01" "select * from public.zella_claim_platform_emails(1)" | grep -i 'permission denied')" ] && ok "signed in people can't claim emails" || bad "claim grant"
rollback $M && [ "$(q "select md5(pg_get_functiondef('public.zella_claim_platform_emails(integer)'::regprocedure))")" = "$OLDCLAIM" ] \
  && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_email_live_on_at'")" = 0 ] && ok "rollback puts the claim back exactly and removes the trigger" || bad "rollback: $(rollback_err $M)"
[ "$(st old)" = "dry_run|Queued before email was switched on" ] && ok "emails already finished stay finished after the rollback" || bad "rollback changed rows"
apply $M && ok "applies again after the rollback" || bad "reapply: $(apply_err $M)"

# ---- installed while email is already on (CodeAnt P2s on #288; NN-3, P4): no trigger saw the switch, so the file seeds
# the moment from the recorded switch-on (the newest audited write that changed email_live's value), never from the
# row's updated_at, which a writer may leave behind. Here the switch-on was an hour ago and updated_at says five hours:
# an email queued three hours ago (after the stale updated_at, before the switch) is never sent; one queued after the
# switch is, as before; a second run keeps the moment
rollback $M || bad "rollback before the install-while-on case: $(rollback_err $M)"
setlive false
q "update public.platform_settings set value = 'true'::jsonb, updated_at = now() - interval '5 hours' where key = 'email_live'" > /dev/null
# the record, as it would read an hour later: the switch-on an hour ago, every earlier email_live write (this test's own
# switches above, the switch-off just now) before it
q "update public.audit_logs l set created_at = now() - case when l.id = (select id from public.audit_logs where entity_type = 'platform_settings'
                                   and new_data ->> 'name' = 'email_live' order by created_at desc limit 1) then interval '1 hour' else interval '2 hours' end
    where l.entity_type = 'platform_settings' and l.new_data ->> 'name' = 'email_live'" > /dev/null
queue beforeinstall '3 hours'
queue afterswitch '30 minutes'
apply $M || bad "install while on: $(apply_err $M)"
S3=$(since)
[ "$(q "select ('$S3'::timestamptz between now() - interval '61 minutes' and now() - interval '59 minutes')::text")" = true ] \
  && ok "installed while email is on: the moment is the recorded switch-on (audit), not the row's stale updated_at" || bad "seeded moment: $S3"
C=$(claimed)
[ "$C" = "email:M2:afterswitch:${U}01" ] && [ "$(st beforeinstall)" = "dry_run|Queued before email was switched on" ] \
  && ok "installed while on: the email queued before the recorded switch is never sent; the one queued after it is" || bad "install while on: $C / $(st beforeinstall)"
apply $M && [ "$(since)" = "$S3" ] && ok "a second run keeps the seeded moment" || bad "second run moved the moment: $(since)"
# the later of the two (coordinator's ruling on #288): an audited switch-on an hour ago but updated_at ten minutes ago gives
# a cutoff ten minutes ago, so an email queued thirty minutes ago is not sent. Both only ever move the cutoff later (NN-3)
rollback $M || bad "rollback before the later-of case: $(rollback_err $M)"
q "update public.platform_settings set updated_at = now() - interval '10 minutes' where key = 'email_live'" > /dev/null
queue between '30 minutes'
apply $M || bad "install while on, later of: $(apply_err $M)"
S5=$(since)
[ "$(q "select ('$S5'::timestamptz between now() - interval '11 minutes' and now() - interval '9 minutes')::text")" = true ] \
  && ok "the moment is the later of the audited switch-on and updated_at (ten minutes ago, not an hour)" || bad "later-of moment: $S5"
C=$(claimed)
[ "$(st between)" = "dry_run|Queued before email was switched on" ] && [ "$C" = none ] \
  && ok "an email queued thirty minutes ago, before the later moment, is not sent" || bad "later of: $C / $(st between)"
# no recorded switch-on (it predates the audit trail, or was purged): updated_at alone can be stale, so the moment is the
# install itself (coordinator's ruling on #288). An email queued after a stale updated_at but before the install is not
# sent; one queued after the install is
rollback $M || bad "rollback before the no-record case: $(rollback_err $M)"
q "delete from public.audit_logs where entity_type = 'platform_settings' and new_data ->> 'name' = 'email_live'" > /dev/null
q "update public.platform_settings set updated_at = now() - interval '2 hours' where key = 'email_live'" > /dev/null
queue norecord '1 hour'
T0=$(q "select now()::text")
apply $M || bad "install while on, no record: $(apply_err $M)"
S4=$(since)
[ "$(q "select ('$S4'::timestamptz >= '$T0'::timestamptz)::text")" = true ] \
  && ok "no recorded switch-on: the moment is the install itself, not a stale updated_at" || bad "no-record moment: $S4 (install from $T0)"
q "select public.zella_queue_platform_email('$B', 'M2', 'email:M2:afterinstall:${U}01', 'person1@locations.test', 'A notice', '<p>x</p>', 'x', true, '${U}01', '{}')" > /dev/null
C=$(claimed)
[ "$C" = "email:M2:afterinstall:${U}01" ] && [ "$(st norecord)" = "dry_run|Queued before email was switched on" ] \
  && ok "no recorded switch-on: an email queued after the stale updated_at but before the install is not sent; one after it is" || bad "no record: $C / $(st norecord)"
# queued and switched on in one transaction BEFORE the file was installed (CodeAnt on #288, thread 4834876328): no
# trigger saw that switch, so the seeded moment is that transaction's now() (its audit record and updated_at), exactly
# the email's created_at. An email at the moment is held, not only one before it
rollback $M || bad "rollback before the tie case: $(rollback_err $M)"
setlive false
q "begin;
   select public.zella_queue_platform_email('$B', 'M2', 'email:M2:tie:${U}01', 'person1@locations.test', 'A notice', '<p>x</p>', 'x', true, '${U}01', '{}');
   update public.platform_settings set value = 'true'::jsonb, updated_at = now() where key = 'email_live';
   commit;" > /dev/null
apply $M || bad "install after the one-transaction switch: $(apply_err $M)"
C=$(claimed)
[ "$(q "select ((select value #>> '{}' from public.platform_settings where key = 'email_live_on_at')::timestamptz = created_at)::text from public.platform_emails where dedupe_key = 'email:M2:tie:${U}01'")" = true ] \
  && [ "$(st tie)" = "dry_run|Queued before email was switched on" ] && [ "$C" = none ] \
  && ok "an email queued in the transaction that switched email on before the install (created_at equal to the seeded moment) is not sent" || bad "tie at the moment: claimed $C, $(st tie), moment $(since)"
# the install's moment is read after the schema change lock is taken (CodeAnt on #288): with no recorded switch-on, an
# email queued while the install waits for the lock (after its transaction began, before the moment) is not sent
rollback $M || bad "rollback before the lock-wait case: $(rollback_err $M)"
q "delete from public.audit_logs where entity_type = 'platform_settings' and new_data ->> 'name' = 'email_live'" > /dev/null
"${P[@]}" -c "select pg_advisory_lock(hashtextextended('zella_schema_change', 0)); select pg_sleep(4); select pg_advisory_unlock(hashtextextended('zella_schema_change', 0))" > /dev/null 2>&1 &
holder=$!; sleep 0.5
( apply $M ) & installer=$!; sleep 1.5
queue duringwait '0 seconds'
wait $installer; wait $holder
S5=$(since); C=$(claimed)
[ "$(q "select ('$S5'::timestamptz > (select created_at from public.platform_emails where dedupe_key = 'email:M2:duringwait:${U}01'))::text")" = true ] \
  && [ "$(st duringwait)" = "dry_run|Queued before email was switched on" ] \
  && ok "an email queued while the install waited for the lock is before its moment, and is not sent" || bad "lock wait: moment $S5, claimed $C, $(st duringwait)"
# ---- the shared lock (CodeAnt P2 on #288): this file and sql/zella_email_emergency_ack.sql both replace
# zella_claim_platform_emails, so both, and both rollbacks, take the zella_schema_change lock before their version check:
# while another session holds it, each waits (whatever it then finds)
for f in sql/zella_email_switch_on_cutoff.sql sql/zella_email_emergency_ack.sql sql/rollback/zella_email_switch_on_cutoff_rollback.sql sql/rollback/zella_email_emergency_ack_rollback.sql; do
  "${P[@]}" -c "select pg_advisory_lock(hashtextextended('zella_schema_change', 0)); select pg_sleep(3); select pg_advisory_unlock(hashtextextended('zella_schema_change', 0))" > /dev/null 2>&1 &
  holder=$!; sleep 0.5; t0=$(date +%s.%N)
  "${P[@]}" -f "$REPO/$f" > /dev/null 2>&1; t1=$(date +%s.%N); wait $holder
  [ "$(echo "$t1 - $t0 >= 2" | bc)" = 1 ] && ok "$(basename "$f") waits for the schema change lock" || bad "$(basename "$f") did not wait for the schema change lock"
done
apply $M > /dev/null 2>&1   # back to this file's state, whatever the waits above did
# ---- read committed only, checked before the lock (CodeAnt P2 on #288): under repeatable read the snapshot would be taken
# before the lock wait; each of the four files refuses it (ISOLATION_REQUIRED) and changes nothing
for f in sql/zella_email_switch_on_cutoff.sql sql/zella_email_emergency_ack.sql sql/rollback/zella_email_switch_on_cutoff_rollback.sql sql/rollback/zella_email_emergency_ack_rollback.sql; do
  st=$(snapshot); out=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$REPO/$f" 2>&1)
  grep -q ISOLATION_REQUIRED <<< "$out" && [ "$(snapshot)" = "$st" ] && ok "$(basename "$f") refuses repeatable read (ISOLATION_REQUIRED), nothing changes" \
    || bad "$(basename "$f") under repeatable read: $(grep -m1 ERROR <<< "$out" || echo ran)"
  python3 "$REPO/sql/rollback/validate.py" --lock "$REPO/$f" > /dev/null 2>&1 && ok "$(basename "$f") has the read committed check, then the shared lock" || bad "$(basename "$f") lock check: $(python3 "$REPO/sql/rollback/validate.py" --lock "$REPO/$f" 2>&1)"
done
# ---- platform_settings is read on the voice path (SCL-4; zella_vapi_authenticate, zella_assistant_for_call,
# zella_call_config; the backend specialist on #288): the file replaces its trigger in place (no drop, so an open
# reader never makes it wait) and waits at most 5 s for any lock (lock_timeout); the rollback must drop the trigger
# (ACCESS EXCLUSIVE), so it waits at most 300 ms: behind an open reader it stops, and a voice read queued behind it is
# not held. Each holder keeps its lock 8 seconds; nothing changes when a run stops
apply $M > /dev/null 2>&1
LCK_ERR() { sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p; t; s/^.*ERROR: +canceling statement due to lock timeout.*/LOCK_TIMEOUT/p; t; s/^.*ERROR: .*/ERROR/p' "$1" | head -1; }
hold() { # statement: run in the background for 8 s, returns once it holds a lock on platform_settings
  "${P[@]}" -c "begin" -c "$1" -c "select pg_sleep(8)" -c "commit" > /dev/null 2>&1 &
  for _ in $(seq 1 50); do
    [ "$(q "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid where l.relation = 'public.platform_settings'::regclass and a.query = 'select pg_sleep(8)'")" -gt 0 ] && return 0
    sleep 0.1
  done; return 1; }
timed() { local t0 o; o=$(mktemp); t0=$(date +%s%N); "${P[@]}" -f "$REPO/$1" > "$o" 2>&1; MS=$(( ($(date +%s%N) - t0) / 1000000 )); E=$(LCK_ERR "$o"); rm -f "$o"; }
LS=$(snapshot)
E="not run"; MS=""; hold "select count(*) from public.platform_settings" && timed sql/zella_email_switch_on_cutoff.sql
[ -z "$E" ] && [ -n "$MS" ] && [ "$MS" -lt 5000 ] && [ "$(snapshot)" = "$LS" ] \
  && ok "with a reader holding platform_settings, the file applies again in ${MS} ms without waiting for it (its trigger is replaced in place)" || bad "apply under a reader: [$E] ${MS} ms"
wait
E="not run"; MS=""; hold "update public.platform_settings set updated_at = updated_at where key = 'email_live'" && timed sql/zella_email_switch_on_cutoff.sql
[ "$E" = LOCK_TIMEOUT ] && [ "$MS" -ge 4500 ] && [ "$MS" -lt 6500 ] && [ "$(snapshot)" = "$LS" ] \
  && ok "with a writer holding platform_settings, the file stops in ${MS} ms (5 s lock timeout), nothing changed" || bad "apply under a writer: [$E] ${MS} ms"
wait
E=""; MS=""; VR=""; VMS=""; H=0
if hold "select count(*) from public.platform_settings"; then H=1
  RBO=$(mktemp); ( timed sql/rollback/zella_email_switch_on_cutoff_rollback.sql; echo "$E|$MS" > "$RBO" ) &
  for _ in $(seq 1 50); do [ "$(q "select count(*) from pg_locks l where l.relation = 'public.platform_settings'::regclass and not l.granted")" -gt 0 ] && break; sleep 0.02; done
  t0=$(date +%s%N); VR=$("${P[@]}" -c "set statement_timeout = '2s'" -c "select count(*) from public.platform_settings where key = 'email_live'" 2>&1 | tail -1); VMS=$(( ($(date +%s%N) - t0) / 1000000 ))
  wait $!; IFS='|' read -r E MS < "$RBO"; rm -f "$RBO"
fi
[ $H = 1 ] && [ "$E" = LOCK_TIMEOUT ] && [ -n "$MS" ] && [ "$MS" -lt 1500 ] && [ "$VMS" -lt 800 ] && [[ "$VR" =~ ^[0-9]+$ ]] && [ "$(snapshot)" = "$LS" ] \
  && ok "with a reader holding platform_settings, the rollback stops in ${MS} ms (300 ms lock timeout), nothing changed, and a voice read queued behind it finished in ${VMS} ms" \
  || bad "rollback under a reader: [$E] ${MS} ms, voice read [$VR] ${VMS} ms"
wait
rollback $M && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_email_live_on_at'")" = 0 ] && ok "with nothing holding it, the rollback then runs" || bad "rollback after the lock cases: $(rollback_err $M)"
apply $M && ok "and the file applies again" || bad "apply after the lock cases: $(apply_err $M)"
setlive false
loc_done
