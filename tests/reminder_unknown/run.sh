#!/usr/bin/env bash
# sql/zella_reminder_unknown.sql (ARC-4; CodeAnt on #677) on an isolated copy of production's structure
# (tests/lib/build_live.sh), after sql/zella_envelope_reminders.sql; never production. Test data only; nothing is sent.
# Checks: test.sql fails without the file; another constraint or function by these names stops the file
# (VERSION_MISMATCH, nothing changes), and so does another live index; applies twice; test.sql passes (hold, alert naming the reminder, envelope checks,
# the stuck-work sweep and the claim leave it alone, grants); the rollback refuses while a reminder is unknown and changes
# nothing, and so does a status constraint changed after it; the rollback (twice) restores the structure exactly; the
# file applies again.
#   tests/reminder_unknown/run.sh      (env ZPG_HOST ZPG_PORT DB)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
# #729 (tenant review of 85e6b8d6): this suite runs twice, on today's production (the full sql/MANIFEST, base "today")
# and on production just before #678 (--until zella_message_caller_match, base "before"), the state it was written for.
# A part that needs a file refusing on today's production (stale base, D-258) runs on "before" only and says so (NOTE)
if [ -z "${ZBASE:-}" ]; then
  zrc=0; for zb in today before; do echo "== base: $zb"; ZBASE=$zb bash "$0" "$@" || zrc=1; done; exit $zrc
fi
UNTIL=(); [ "$ZBASE" = before ] && UNTIL=(--until zella_message_caller_match)
# test.sql as written (before); on today's production a customer text is logged only with the exact stop line
# (#727, applied), so the logged resend's body gets it there, the only change ("Reminder" -> "Reminder. Reply STOP to
# opt out.")
T="$HERE/test.sql"
if [ "$ZBASE" = today ]; then T=$(mktemp)
  sed "s/'Reminder', 'reminder:/'Reminder. Reply STOP to opt out.', 'reminder:/" "$HERE/test.sql" > "$T"
  [ "$(grep -c "'Reminder. Reply STOP to opt out.', 'reminder:" "$T")" -ge 1 ] || { echo "FAIL could not add the stop line to test.sql's logged text"; exit 1; }
fi
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zlr_reminder_unknown}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
"$REPO/tests/lib/build_live.sh" "$DB" "${UNTIL[@]}" > /dev/null || { echo "FAIL could not build the copy"; exit 1; }
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1; [ "$T" = "$HERE/test.sql" ] || rm -f "$T"' EXIT
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
"${P[@]}" -f "$REPO/sql/zella_envelope_reminders.sql" > /dev/null 2>&1 || { echo "FAIL could not apply sql/zella_envelope_reminders.sql"; exit 1; }
F="$REPO/sql/zella_reminder_unknown.sql"; RB="$REPO/sql/rollback/zella_reminder_unknown_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
con() { "${P[@]}" -c "select pg_get_constraintdef(oid) from pg_constraint where conname = 'appointment_reminders_status_check'"; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }

# each guarded object, missing (CodeAnt and the tenant review on #677): a deliberate answer for each, never a guess.
# The apply needs production's constraint, index and messaging overview (missing: VERSION_MISMATCH, nothing changes);
# the rollback treats any of them, or the function archive, missing as a change since the file (ROLLBACK_DRIFT, nothing
# changes; it never recreates what someone removed). The two functions the file makes may be missing on both sides.
CONDEF=""; IDXDEF=""
take_con() { CONDEF=$(con | sed -E 's/^CHECK \((.*)\)$/\1/'); "${P[@]}" -c "alter table public.appointment_reminders drop constraint appointment_reminders_status_check" > /dev/null; }
put_con() { "${P[@]}" -c "alter table public.appointment_reminders add constraint appointment_reminders_status_check check ($CONDEF)" > /dev/null; }
take_idx() { IDXDEF=$("${P[@]}" -c "select pg_get_indexdef('public.appointment_reminders_one_live_idx'::regclass)"); "${P[@]}" -c "drop index public.appointment_reminders_one_live_idx" > /dev/null; }
put_idx() { "${P[@]}" -c "$IDXDEF" > /dev/null; }
take_ov() { "${P[@]}" -c "alter function public.zella_admin_messaging_overview(timestamptz,timestamptz) rename to zella_admin_messaging_overview_away" > /dev/null; }
put_ov() { "${P[@]}" -c "alter function public.zella_admin_messaging_overview_away(timestamptz,timestamptz) rename to zella_admin_messaging_overview" > /dev/null; }
take_claim() { "${P[@]}" -c "alter function public.zella_claim_reminders(integer,text) rename to zella_claim_reminders_away" > /dev/null; }
put_claim() { "${P[@]}" -c "alter function public.zella_claim_reminders_away(integer,text) rename to zella_claim_reminders" > /dev/null; }
missing_case() { # side (apply|rollback), object, code
  local side=$1 obj=$2 want=$3 st out; "take_$obj"; st=$(fp)
  if [ "$side" = apply ]; then out=$("${P[@]}" -f "$F" 2>&1); else out=$(rollback); fi
  echo "$out" | grep -q "$want: .*missing" && [ "$(fp)" = "$st" ] \
    && ok "$side with the $obj missing: refused ($want, missing), nothing changes" || bad "$side with the $obj missing: $(echo "$out" | grep -m1 -E 'ERROR|PASS' || echo 'ran')"
  "put_$obj"
}

"${P[@]}" -f "$T" > /dev/null 2>&1 && bad "test.sql passed without the file" || ok "test.sql fails without the file"
before=$(fp); before_con=$(con)
# a constraint by that name that isn't production's: the file stops, nothing changes
out=$("${P[@]}" -c "begin" -c "alter table public.appointment_reminders drop constraint appointment_reminders_status_check" \
  -c "alter table public.appointment_reminders add constraint appointment_reminders_status_check check (status in ('pending','sending','sent','failed','cancelled','skipped','other'))" \
  -c "commit" -f "$F" 2>&1)
echo "$out" | grep -q VERSION_MISMATCH && ok "another status constraint stops the file (VERSION_MISMATCH)" || bad "constraint guard: $out"
"${P[@]}" -c "alter table public.appointment_reminders drop constraint appointment_reminders_status_check" -c "alter table public.appointment_reminders add constraint appointment_reminders_status_check check ($(echo "$before_con" | sed -E 's/^CHECK \((.*)\)$/\1/'))" > /dev/null
[ "$(fp)" = "$before" ] || bad "could not restore the constraint"

# a live index by that name that is neither production's nor this file's: the file stops, nothing changes (CodeAnt P2
# on #677: the file widens it to 'unknown' only from production's definition)
IDX="create unique index appointment_reminders_one_live_idx on public.appointment_reminders (appointment_id, kind, coalesce(hours_before, 0))"
"${P[@]}" -c "drop index public.appointment_reminders_one_live_idx" -c "$IDX where status = 'pending'" > /dev/null
od=$(fp); out=$("${P[@]}" -f "$F" 2>&1)
echo "$out" | grep -q "VERSION_MISMATCH: appointment_reminders_one_live_idx" && [ "$(fp)" = "$od" ] && ok "another live index stops the file (VERSION_MISMATCH), nothing changes" || bad "index guard: $out"
"${P[@]}" -c "drop index public.appointment_reminders_one_live_idx" -c "$IDX where status in ('pending', 'sending')" > /dev/null
[ "$(fp)" = "$before" ] || bad "could not restore the live index"
# a messaging overview that is neither production's nor this file's, though it has the line this file edits: refused
OV="public.zella_admin_messaging_overview(timestamptz,timestamptz)"
ovdef=$("${P[@]}" -c "select pg_get_functiondef('$OV'::regprocedure)")
"${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef('$OV'::regprocedure), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
od=$(fp); out=$("${P[@]}" -f "$F" 2>&1)
echo "$out" | grep -q VERSION_MISMATCH && [ "$(fp)" = "$od" ] && ok "a messaging overview that isn't production's is refused (VERSION_MISMATCH), nothing changes" || bad "overview guard: $out"
printf '%s;\n' "$ovdef" | "${P[@]}" -f - > /dev/null; [ "$(fp)" = "$before" ] || bad "could not restore the overview"
for o in con idx ov claim; do missing_case apply $o VERSION_MISMATCH; done
[ "$(fp)" = "$before" ] || bad "could not restore production's objects after the missing cases"
"${P[@]}" -f "$F" > /dev/null && "${P[@]}" -f "$F" > /dev/null && ok "applies twice" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
out=$("${P[@]}" -f "$T" 2>&1); n=$(echo "$out" | grep -c 'NOTICE:  PASS')
[ "$n" = 19 ] && ! echo "$out" | grep -q FAIL && ok "test.sql: 19 checks pass (hold and alert, second hold, envelope, sweep, claim, reconcile access and not sent, resend, sent, email refused, started appointment never queued again, replan beside an unknown reminder, reconcile replans for the current time, catch-up reads only its business's templates, a reminder in flight blocks the catch-up, a reminder on a changed channel is never sent, a channel switch replans, the stale check reads only its business's customer, overview, grants)" || bad "test.sql: $(echo "$out" | grep -m1 -E 'FAIL|ERROR')"

# the rollback refuses while a reminder is unknown (staff resolve it first; nothing recorded is deleted, DB-4)
"${P[@]}" -c "insert into public.businesses (id, name) values ('d6770000-0000-0000-0000-0000000000f1', 'Test Unknown Keep');
  insert into public.appointments (id, business_id, title, status, start_time, end_time) values ('d6770000-0000-0000-0000-0000000000f2', 'd6770000-0000-0000-0000-0000000000f1', 'Visit', 'confirmed', now() + interval '2 days', now() + interval '2 days 1 hour');
  delete from public.appointment_reminders where appointment_id = 'd6770000-0000-0000-0000-0000000000f2';
  insert into public.appointment_reminders (business_id, appointment_id, kind, channel, hours_before, due_at, status) values ('d6770000-0000-0000-0000-0000000000f1', 'd6770000-0000-0000-0000-0000000000f2', 'reminder', 'sms', 24, now(), 'unknown')" > /dev/null
held=$(fp); out=$(rollback)
echo "$out" | grep -q UNKNOWN_REMINDERS && [ "$(fp)" = "$held" ] && ok "the rollback refuses while a reminder is unknown (UNKNOWN_REMINDERS), nothing changes" || bad "rollback with unknown: $out"
"${P[@]}" -c "delete from public.appointment_reminders where business_id = 'd6770000-0000-0000-0000-0000000000f1';
  delete from public.appointments where business_id = 'd6770000-0000-0000-0000-0000000000f1'; delete from public.businesses where id = 'd6770000-0000-0000-0000-0000000000f1'" > /dev/null

# the rollback refuses a status constraint changed after the file (neither production's nor this file's) and changes
# nothing: it never overwrites a later change (CodeAnt P2 on #677)
NEWCON=$(con)
"${P[@]}" -c "alter table public.appointment_reminders drop constraint appointment_reminders_status_check" \
  -c "alter table public.appointment_reminders add constraint appointment_reminders_status_check check (status in ('pending','sending','sent','failed','cancelled','skipped','unknown','later'))" > /dev/null
changed=$(fp); out=$(rollback)
echo "$out" | grep -q "ROLLBACK_DRIFT: appointment_reminders_status_check" && [ "$(fp)" = "$changed" ] \
  && ok "the rollback refuses a status constraint changed after the file (ROLLBACK_DRIFT), nothing changes" || bad "rollback over a changed constraint: $out"
"${P[@]}" -c "alter table public.appointment_reminders drop constraint appointment_reminders_status_check" \
  -c "alter table public.appointment_reminders add constraint appointment_reminders_status_check check ($(echo "$NEWCON" | sed -E 's/^CHECK \((.*)\)$/\1/'))" > /dev/null
[ "$(con)" = "$NEWCON" ] || bad "could not put this file's constraint back"

for o in con idx ov claim; do missing_case rollback $o ROLLBACK_DRIFT; done
"${P[@]}" -c "alter table public.zella_function_archive rename to zella_function_archive_away" > /dev/null; st=$(fp); out=$(rollback)
echo "$out" | grep -q "ROLLBACK_DRIFT: .*missing" && [ "$(fp)" = "$st" ] && ok "rollback with the function archive missing: refused (ROLLBACK_DRIFT, missing), nothing changes" || bad "rollback with the archive missing: $(echo "$out" | grep -m1 ERROR || echo ran)"
"${P[@]}" -c "alter table public.zella_function_archive_away rename to zella_function_archive" > /dev/null

# the overview's archived production version is what the rollback puts back (CodeAnt P2 on #677): while the live
# overview is this file's, the archive row must be there and exactly as saved (production's md5, its own md5 matching
# its text); missing or altered, the rollback refuses before anything changes, and never leaves the patched overview
# behind while dropping the rest
"${P[@]}" -c "create table public.zt_arch_hold as select * from public.zella_function_archive where migration = 'zella_reminder_unknown'" > /dev/null
"${P[@]}" -c "delete from public.zella_function_archive where migration = 'zella_reminder_unknown'" > /dev/null
st=$(fp); out=$(rollback)
echo "$out" | grep -q "ROLLBACK_DRIFT: .*archive" && [ "$(fp)" = "$st" ] && [ -n "$("${P[@]}" -c "select to_regprocedure('public.zella_hold_reminder(uuid,uuid,text,text)')")" ] \
  && ok "rollback with the overview's archive row missing: refused (ROLLBACK_DRIFT), nothing changes" || bad "rollback without the archive row: $(echo "$out" | grep -m1 ERROR || echo ran)"
"${P[@]}" -c "insert into public.zella_function_archive select * from public.zt_arch_hold" > /dev/null
"${P[@]}" -c "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_reminder_unknown'" > /dev/null
st=$(fp); out=$(rollback)
echo "$out" | grep -q "ROLLBACK_DRIFT: .*archive" && [ "$(fp)" = "$st" ] && [ -n "$("${P[@]}" -c "select to_regprocedure('public.zella_hold_reminder(uuid,uuid,text,text)')")" ] \
  && ok "rollback with the overview's archive row altered: refused (ROLLBACK_DRIFT), nothing changes" || bad "rollback with an altered archive row: $(echo "$out" | grep -m1 ERROR || echo ran)"
"${P[@]}" -c "delete from public.zella_function_archive where migration = 'zella_reminder_unknown'" -c "insert into public.zella_function_archive select * from public.zt_arch_hold" > /dev/null
# the claim's archived version the same way (CodeAnt P2 on #677: every object restored from the archive is guarded)
CL="public.zella_claim_reminders(integer,text)"
"${P[@]}" -c "delete from public.zella_function_archive where migration = 'zella_reminder_unknown' and signature = '$CL'" > /dev/null
st=$(fp); out=$(rollback)
echo "$out" | grep -q "ROLLBACK_DRIFT: .*zella_claim_reminders" && [ "$(fp)" = "$st" ] && ok "rollback with the claim's archive row missing: refused (ROLLBACK_DRIFT), nothing changes" || bad "rollback without the claim's archive row: $(echo "$out" | grep -m1 ERROR || echo ran)"
"${P[@]}" -c "insert into public.zella_function_archive select * from public.zt_arch_hold where signature = '$CL'" -c "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_reminder_unknown' and signature = '$CL'" > /dev/null
st=$(fp); out=$(rollback)
echo "$out" | grep -q "ROLLBACK_DRIFT: .*zella_claim_reminders" && [ "$(fp)" = "$st" ] && ok "rollback with the claim's archive row altered: refused (ROLLBACK_DRIFT), nothing changes" || bad "rollback with the claim's archive row altered: $(echo "$out" | grep -m1 ERROR || echo ran)"
"${P[@]}" -c "delete from public.zella_function_archive where migration = 'zella_reminder_unknown'" -c "insert into public.zella_function_archive select * from public.zt_arch_hold" -c "drop table public.zt_arch_hold" > /dev/null

# the rollback refuses a changed function and changes nothing
"${P[@]}" -c "create or replace function public.zella_hold_reminder(p_reminder_id uuid, p_business_id uuid, p_claim_token text, p_reason text) returns text language sql as \$\$ select 'x' \$\$" > /dev/null
changed=$(fp); out=$(rollback)
echo "$out" | grep -q ROLLBACK_DRIFT && [ "$(fp)" = "$changed" ] && ok "the rollback refuses a changed function (ROLLBACK_DRIFT), nothing changes" || bad "rollback drift: $out"
"${P[@]}" -c "drop function public.zella_hold_reminder(uuid,uuid,text,text)" > /dev/null; "${P[@]}" -f "$F" > /dev/null || bad "could not put this file's version back"

rollback > /dev/null && rollback > /dev/null && [ "$(fp)" = "$before" ] && [ "$(con)" = "$before_con" ] \
  && ok "the rollback (twice) restores the structure exactly" || bad "rollback: $(con)"
"${P[@]}" -f "$T" > /dev/null 2>&1 && bad "test.sql passed after the rollback" || ok "after the rollback test.sql fails again"
"${P[@]}" -f "$F" > /dev/null && "${P[@]}" -f "$T" > /dev/null 2>&1 && ok "applies again after the rollback, and test.sql passes" || bad "reapply"
echo
[ $fails -eq 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
