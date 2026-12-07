#!/usr/bin/env bash
# sql/zella_record_suggestion_tenant.sql on an ISOLATED copy of production's structure (never production): the cases
# fail before the file and pass after it; it runs twice; it stops on an existing mismatch and on another version; the
# rollback restores both functions and the trigger exactly; it applies again. Databases are dropped by exact name.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZRS_DB:-zti_suggestion}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
M="$REPO/sql/zella_record_suggestion_tenant.sql"; RB="$REPO/sql/rollback/zella_record_suggestion_tenant_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
md5s() { "${P[@]}" -d "$DB" -c "select md5(pg_get_functiondef('public.zella_appointment_record_trg()'::regprocedure)) || ' ' || md5(pg_get_functiondef('public.zella_appointments_needing_record(uuid,integer)'::regprocedure)) || ' ' || (select pg_get_triggerdef(oid) from pg_trigger where tgname = 'zella_appointment_record')"; }
# it builds the same database more than once (tests/lib/build_live.sh): its own list, exported before the first build, so
# build_live records each build and takes over its own database the next time (CodeAnt P1 on #288; conduct 19)
export ZELLA_OWN_DBS; ZELLA_OWN_DBS=$(mktemp)
trap '[ -n "${KEEP:-}" ] || zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" || { echo "FAIL cleanup: a database this run made is still there (see above)"; exit 1; }' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
before=$(md5s)
"${P[@]}" -d "$DB" -f "$HERE/cases.sql" > /dev/null 2>&1 && bad "the cases pass before the file (they must fail first)" || ok "the cases fail before the file (F-03 is open)"
"${P[@]}" -d "$DB" -f "$M" > /dev/null && ok "applies" || bad "apply"
after=$(md5s)
"${P[@]}" -d "$DB" -f "$M" > /dev/null && [ "$(md5s)" = "$after" ] && ok "safe to run twice" || bad "second run"
out=$("${P[@]}" -d "$DB" -f "$HERE/cases.sql" 2>&1) && ok "${out#PASS }" || bad "cases: $(echo "$out" | grep -m1 -E 'ERROR|Assert')"
echo "after: $after"
# a changed trigger (functions unchanged) stops the rollback, and nothing changes
"${P[@]}" -d "$DB" -c "drop trigger zella_appointment_record on public.appointments; create trigger zella_appointment_record before insert or update of record_id on public.appointments for each row execute function public.zella_appointment_record_trg()" > /dev/null
drifted=$(md5s); out=$("${P[@]}" -d "$DB" -f "$RB" 2>&1)
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(md5s)" = "$drifted" ] && ok "a changed trigger stops the rollback and nothing changes" || bad "trigger drift: $out"
# put this file's trigger back by hand (the file itself now refuses a changed trigger, below), then apply again
"${P[@]}" -d "$DB" -c "drop trigger zella_appointment_record on public.appointments; create trigger zella_appointment_record before insert or update of record_id, customer_id, record_suggested_id, business_id on public.appointments for each row execute function public.zella_appointment_record_trg()" > /dev/null
"${P[@]}" -d "$DB" -f "$M" > /dev/null && [ "$(md5s)" = "$after" ] || bad "re-apply after the drift case"
# a switched off trigger is drift too (pg_get_triggerdef doesn't show it): the rollback refuses, and so does the file over
# production's trigger switched off; each leaves it switched off (CodeAnt on #711)
tgstate() { "${P[@]}" -d "$DB" -c "select tgenabled from pg_trigger where tgname = 'zella_appointment_record'"; }
"${P[@]}" -d "$DB" -c "alter table public.appointments disable trigger zella_appointment_record" > /dev/null
out=$("${P[@]}" -d "$DB" -f "$RB" 2>&1)
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(tgstate)" = D ] && ok "a switched off trigger stops the rollback (ROLLBACK_DRIFT) and stays as it was" || bad "disabled trigger, rollback: $out"
"${P[@]}" -d "$DB" -c "alter table public.appointments enable trigger zella_appointment_record" > /dev/null
"${P[@]}" -d "$DB" -f "$RB" > /dev/null || bad "rollback before the apply case"
"${P[@]}" -d "$DB" -c "alter table public.appointments enable replica trigger zella_appointment_record" > /dev/null
out=$("${P[@]}" -d "$DB" -f "$M" 2>&1)
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(tgstate)" = R ] && ok "a switched off trigger stops the file (VERSION_MISMATCH) and stays as it was" || bad "replica trigger, apply: $out"
"${P[@]}" -d "$DB" -c "alter table public.appointments enable trigger zella_appointment_record" > /dev/null
# another version of production's trigger stops the file too, and stays as it was
"${P[@]}" -d "$DB" -c "drop trigger zella_appointment_record on public.appointments; create trigger zella_appointment_record before insert or update of record_id on public.appointments for each row execute function public.zella_appointment_record_trg()" > /dev/null
drifted=$(md5s); out=$("${P[@]}" -d "$DB" -f "$M" 2>&1)
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(md5s)" = "$drifted" ] && ok "another version of the trigger stops the file (VERSION_MISMATCH) and nothing changes" || bad "changed trigger, apply: $out"
"${P[@]}" -d "$DB" -c "drop trigger zella_appointment_record on public.appointments; create trigger zella_appointment_record before insert or update of record_id, customer_id on public.appointments for each row execute function public.zella_appointment_record_trg()" > /dev/null
"${P[@]}" -d "$DB" -f "$M" > /dev/null && [ "$(md5s)" = "$after" ] || bad "re-apply after the switched off cases"
# a member write still open on appointments: the file waits at most 10 s, then stops (LOCK_BUSY) before its check, so
# no write can land between the mismatch check and the trigger
"${P[@]}" -d "$DB" -f "$RB" > /dev/null
( "${P[@]}" -d "$DB" -c "begin; update public.appointments set updated_at = updated_at where false; lock table public.appointments in row exclusive mode; select pg_sleep(14); commit;" > /dev/null 2>&1 ) &
holder=$!; sleep 1
t0=$(date +%s); out=$("${P[@]}" -d "$DB" -f "$M" 2>&1); t1=$(date +%s)
[[ "$out" == *LOCK_BUSY* ]] && [ "$(md5s)" = "$before" ] && [ $((t1 - t0)) -le 13 ] && ok "an open write on appointments stops the file (LOCK_BUSY) and nothing changes" || bad "lock: $out"
wait "$holder"
"${P[@]}" -d "$DB" -f "$M" > /dev/null && [ "$(md5s)" = "$after" ] && ok "applies once appointments are free" || bad "apply after lock"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null && [ "$(md5s)" = "$before" ] && ok "rollback restores both functions and the trigger exactly" || bad "rollback: $(md5s)"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null && [ "$(md5s)" = "$before" ] && ok "rollback is safe to run twice" || bad "second rollback"
# a long read still open on appointments: the trigger change needs a lock no reader may hold, so each file waits at most
# 10 s for it and stops (LOCK_BUSY), never holding up booking writes for longer (CodeAnt on #711)
reader() { ( "${P[@]}" -d "$DB" -c "begin; select count(*) from public.appointments; select pg_sleep(14); commit;" > /dev/null 2>&1 ) & holder=$!; sleep 1; }
reader; t0=$(date +%s); out=$("${P[@]}" -d "$DB" -f "$M" 2>&1); t1=$(date +%s); wait "$holder"
[[ "$out" == *LOCK_BUSY* ]] && [ "$(md5s)" = "$before" ] && [ $((t1 - t0)) -le 13 ] && ok "an open read on appointments stops the file within 10 s (LOCK_BUSY) and nothing changes" || bad "read lock, apply ($((t1 - t0)) s): $out"
"${P[@]}" -d "$DB" -f "$M" > /dev/null || bad "apply after the read"
reader; t0=$(date +%s); out=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); t1=$(date +%s); wait "$holder"
[[ "$out" == *LOCK_BUSY* ]] && [ "$(md5s)" = "$after" ] && [ $((t1 - t0)) -le 13 ] && ok "an open read on appointments stops the rollback within 10 s (LOCK_BUSY) and nothing changes" || bad "read lock, rollback ($((t1 - t0)) s): $out"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null && [ "$(md5s)" = "$before" ] || bad "rollback after the read"
# an existing mismatch stops the file and changes nothing
"${P[@]}" -d "$DB" -c "insert into public.industries (id, name, slug) values ('7c000000-0000-4000-8000-000000000001', 'T', 'zti-mm') on conflict do nothing;
  insert into public.businesses (id, name, onboarding_status, industry_id) values ('7c000000-0000-4000-8000-00000000000a', 'A', 'active', '7c000000-0000-4000-8000-000000000001'), ('7c000000-0000-4000-8000-00000000000b', 'B', 'active', '7c000000-0000-4000-8000-000000000001');
  insert into public.crm_record_types (business_id, key, singular, plural, statuses) values ('7c000000-0000-4000-8000-00000000000b', 'pets', 'Pet', 'Pets', '[\"active\"]');
  insert into public.crm_records (id, business_id, type_key, title, status) values ('7c000000-0000-4000-8000-0000000003cb', '7c000000-0000-4000-8000-00000000000b', 'pets', 'x', 'active');
  insert into public.appointments (id, business_id, title, start_time, end_time) values ('7c000000-0000-4000-8000-0000000002ca', '7c000000-0000-4000-8000-00000000000a', 'v', now(), now() + interval '1 hour');
  update public.appointments set record_suggested_id = '7c000000-0000-4000-8000-0000000003cb' where id = '7c000000-0000-4000-8000-0000000002ca';" > /dev/null
out=$("${P[@]}" -d "$DB" -f "$M" 2>&1); [[ "$out" == *SUGGESTION_MISMATCH* ]] && [ "$(md5s)" = "$before" ] && ok "an existing mismatch stops the file and nothing changes" || bad "mismatch stop: $out"
"${P[@]}" -d "$DB" -c "delete from public.appointments where id = '7c000000-0000-4000-8000-0000000002ca'" > /dev/null
# another version of a function stops the file
"${P[@]}" -d "$DB" -c "comment on function public.zella_appointments_needing_record(uuid,integer) is null" > /dev/null
"${P[@]}" -d "$DB" -c "create or replace function public.zella_appointments_needing_record(p_business_id uuid, p_days integer default 14) returns jsonb language sql stable security definer set search_path = public as \$\$ select '[]'::jsonb \$\$" > /dev/null
out=$("${P[@]}" -d "$DB" -f "$M" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && ok "another version stops the file" || bad "version guard: $out"
"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null && "${P[@]}" -d "$DB" -f "$M" > /dev/null && "${P[@]}" -d "$DB" -f "$RB" > /dev/null && "${P[@]}" -d "$DB" -f "$M" > /dev/null \
  && [ "$(md5s)" = "$after" ] && ok "applies again after the rollback" || bad "reapply"
"${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
