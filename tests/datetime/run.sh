#!/usr/bin/env bash
# Dates and time zones (the date and time zone review of 2 Dec 2026, findings F1 to F24; owner decisions AA20, AA21,
# AA23, AA27; DB-10, ARC-7): the migrations below, on production's state (tests/lib/build_live.sh) plus the pending
# time zone migrations (PR #168 and sql/zella_contact_window.sql, sql/zella_business_clock.sql).
# Every behavior check runs twice, with the session's TimeZone set to UTC and to Pacific/Honolulu, so nothing depends
# on the database's own clock zone. Businesses in New York, Chicago, Los Angeles, Phoenix and Honolulu, at the 2027
# daylight saving moments (14 March: 02:00-03:00 doesn't exist; 7 November: 01:00-02:00 happens twice).
# The database's clock can't be moved, so the checks put a test double in place of zella_business_local_now (as
# tests/business_clock/run.sh does): with the setting ztest.now it answers for that instant.
# Isolated server only, never production (QA-1); fake data only (SEC-4). Nothing is sent (NN-3).
#   tests/datetime/run.sh            apply, roll back, apply again (each migration), then every behavior check, twice
#   BEFORE=1 tests/datetime/run.sh   the behavior checks without the migrations (they should fail)
set -u
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique names claimed for the whole run; only what this run made is dropped, by its OID, and a failed drop
# fails the run (tests/lib/name_claim.sh: CodeAnt on #776 kept finding edge cases in a hand-written cleanup)
DB=${ZTEST_DB:-zdt_datetime_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zdt_datetime_tpl_$$_$RANDOM}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
unset PGHOSTADDR PGSERVICE PGSERVICEFILE PGHOST PGPORT PGDATABASE
# the date files in deploy order (scripts/deploy_order.mjs). zella_display_timezone is applied in production since
# 12 Dec 2026 (sql/MANIFEST), so it is part of the base, not a pending file here (deploy queue repair, 15 Dec 2026)
MIGS=(zella_ai_dates zella_calendar_all_day zella_overnight_hours zella_owner_dates zella_date_cosmetics zella_american_dates zella_money_dates)
# every file from zella_ai_dates to zella_money_dates in the order a deploy meets them: those in production in their
# sql/MANIFEST order (deploy batches 2 and 3, 15 Dec 2026), then the pending ones (not skipped) in deploy order: the date
# files and the files a deploy applies between them (zella_email_emergency_ack, zella_pack_90_days, ...), which they
# build on. Read first: a failed read stops the run (CodeAnt on #847: applied files left the deploy order)
ZORDER_IN=$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -v '^$') || { echo "FAIL sql/MANIFEST could not be read"; exit 1; }
ZORDER_PEND=$(node "$REPO/scripts/deploy_order.mjs") || { echo "FAIL scripts/deploy_order.mjs failed"; exit 1; }
ORDER=($(printf '%s\n%s\n' "$ZORDER_IN" "$(awk '$2 !~ /^skip:/ {print $1}' <<< "$ZORDER_PEND")" | awk '/^zella_ai_dates$/ {on = 1} on {print} /^zella_money_dates$/ {exit}'))
[ "${ORDER[0]:-}" = zella_ai_dates ] && [ "${ORDER[${#ORDER[@]} - 1]}" = zella_money_dates ] || { echo "FAIL the deploy order has no zella_ai_dates .. zella_money_dates"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_:]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|SQL statement\|NOTICE\)' | tail -1; }
fails=0; passes=0
ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
t() { local got; got=$(q "$2"); [ "$got" = "$3" ] && ok "$1" || bad "$1: got [$got] want [$3]"; }
run() { "${P[@]}" -f "$1" > /dev/null 2>&1; }
fresh() {
  # the base is production as it was just before zella_ai_dates (applied 15 Dec 2026, deploy batch 2: sql/MANIFEST up
  # to it, rebuilt; tests/lib/build_live.sh --until). ORDER then applies the files after it from the repository's text
  # (CodeAnt on #847: pending_until.sh refuses a file that is no longer pending)
  zclaim_build --until zella_ai_dates || exit 1
  AT=0
}
# AT = how many files of ORDER are applied (a prefix). goto n applies or rolls back (newest first) to exactly n of them
AT=0
idx() { local i; for i in "${!ORDER[@]}"; do [ "${ORDER[$i]}" = "$1" ] && { echo "$i"; return; }; done; echo -1; }
goto() {
  while [ "$AT" -lt "$1" ]; do run "$REPO/sql/${ORDER[$AT]}.sql" || { bad "apply ${ORDER[$AT]}: $("${P[@]}" -f "$REPO/sql/${ORDER[$AT]}.sql" 2>&1 | grep -m1 ERROR)"; return 1; }; AT=$((AT + 1)); done
  while [ "$AT" -gt "$1" ]; do AT=$((AT - 1)); run "$REPO/sql/rollback/${ORDER[$AT]}_rollback.sql" || { bad "rollback ${ORDER[$AT]}"; AT=$((AT + 1)); return 1; }; done
}
FP="select md5(string_agg(p.oid::regprocedure::text || ':' || md5(pg_get_functiondef(p.oid)), ',' order by p.oid::regprocedure::text))
      from pg_proc p where p.pronamespace = 'public'::regnamespace"
SCHEMA="select md5(string_agg(c.relname || '.' || a.attname || ':' || format_type(a.atttypid, a.atttypmod), ',' order by c.relname, a.attname))
          from pg_attribute a join pg_class c on c.oid = a.attrelid where c.relnamespace = 'public'::regnamespace and a.attnum > 0 and not a.attisdropped"
CONS="select md5(string_agg(conname || ':' || pg_get_constraintdef(oid), ',' order by conname)) from pg_constraint where connamespace = 'public'::regnamespace"
# each trigger's table, whole definition (event, timing, function, condition) and enabled state, not just its name
TRG="select md5(string_agg(t.tgrelid::regclass::text || '.' || t.tgname || ':' || t.tgenabled || ':' || pg_get_triggerdef(t.oid), ',' order by t.tgrelid::regclass::text, t.tgname))
       from pg_trigger t where not t.tgisinternal"
state() { echo "$(q "$FP")/$(q "$SCHEMA")/$(q "$CONS")/$(q "$TRG")"; }

# ---- each migration: applies, a second run changes nothing, the rollback puts back exactly what was there, twice
if [ "${BEFORE:-}" != 1 ]; then
  fresh
  for m in "${MIGS[@]}"; do
    M="$REPO/sql/$m.sql"; MRB="$REPO/sql/rollback/${m}_rollback.sql"
    goto "$(idx "$m")" || { echo "$passes passed, $fails failed"; exit 1; }   # the state a deploy meets it in
    before=$(state)
    run "$M" || { bad "$m: apply: $("${P[@]}" -f "$M" 2>&1 | grep -m1 ERROR)"; echo "$passes passed, $fails failed"; exit 1; }
    after=$(state); [ "$after" != "$before" ] && ok "$m: applies" || bad "$m: applied but nothing changed"
    run "$M" && [ "$(state)" = "$after" ] && ok "$m: a second run changes nothing (DB-2)" || bad "$m: second apply"
    out=$("${P[@]}" -f "$MRB" 2>&1); rc=$?   # the failure message comes from this run; the rollback is never run again to find it
    [ $rc -eq 0 ] && [ "$(state)" = "$before" ] && ok "$m: the rollback puts back every function, column, constraint and trigger exactly (DB-4)" || bad "$m: rollback: exit $rc, $(grep -m1 ERROR <<< "$out" || echo 'the state differs')"
    run "$MRB" && [ "$(state)" = "$before" ] && ok "$m: the rollback runs twice" || bad "$m: second rollback"
    run "$M" && [ "$(state)" = "$after" ] && ok "$m: applies again after the rollback" || bad "$m: re-apply"
    AT=$(( $(idx "$m") + 1 ))
  done
  # the helpers can't be taken away from under the later files
  # (each refusal must be the named guard: a syntax or permission error would also leave the state unchanged)
  st=$(state); out=$("${P[@]}" -f "$REPO/sql/rollback/zella_ai_dates_rollback.sql" 2>&1); rc=$?
  if [ $rc -ne 0 ] && grep -q 'ERROR: *DEPENDENT_FIRST' <<< "$out" && [ "$(state)" = "$st" ]; then ok "zella_ai_dates: its rollback refuses while a later date file uses its helpers (DEPENDENT_FIRST)"
  else bad "rollback order: exit $rc, $(grep -m1 ERROR <<< "$out")"; fi
  # zella_display_timezone never takes over a column or a trigger it didn't make: a reapply on a different definition
  # stops (VERSION_MISMATCH) and changes nothing
  DTZ="$REPO/sql/zella_display_timezone.sql"
  for change in "alter table public.profiles alter column display_timezone set default 'UTC'|alter table public.profiles alter column display_timezone drop default|a column with a default" \
                "update public.profiles set display_timezone = coalesce(display_timezone, 'UTC'); alter table public.profiles alter column display_timezone set not null|alter table public.profiles alter column display_timezone drop not null|a NOT NULL column" \
                "drop trigger zella_profile_timezone_check on public.profiles; create trigger zella_profile_timezone_check before insert or update on public.profiles for each row execute function public.zella_profile_timezone_trg()|drop trigger zella_profile_timezone_check on public.profiles; create trigger zella_profile_timezone_check before insert or update of display_timezone on public.profiles for each row execute function public.zella_profile_timezone_trg()|a trigger on other events"; do
    IFS='|' read -r make undo what <<< "$change"
    "${P[@]}" -c "$make" > /dev/null; st=$(state); out=$("${P[@]}" -f "$DTZ" 2>&1); rc=$?
    if [ $rc -ne 0 ] && grep -q 'ERROR: *VERSION_MISMATCH: .*display_timezone\|ERROR: *VERSION_MISMATCH: .*zella_profile_timezone_check' <<< "$out" && [ "$(state)" = "$st" ]; then ok "zella_display_timezone: a reapply over $what stops (VERSION_MISMATCH), nothing changed"
    else bad "zella_display_timezone over $what: exit $rc, $(grep -m1 ERROR <<< "$out")"; fi
    "${P[@]}" -c "$undo" > /dev/null
  done
  run "$DTZ" && ok "zella_display_timezone: the expected column and trigger are accepted on a reapply" || bad "zella_display_timezone reapply: $("${P[@]}" -f "$DTZ" 2>&1 | grep -m1 ERROR)"
  # a drifted function stops the first migration (DB-3) and nothing changes
  goto 0   # every file of ORDER rolled back, newest first
  # a rollback accepts only a whole state: never the earlier functions with a helper of this migration installed, nor
  # this migration with one of its helpers missing (ROLLBACK_DRIFT, nothing changed)
  AI="$REPO/sql/zella_ai_dates.sql"; AIRB="$REPO/sql/rollback/zella_ai_dates_rollback.sql"
  "${P[@]}" -c "$(awk '/^create or replace function public.zella_offset_instant/,/^end \$\$;/' "$AI")" > /dev/null
  st=$(state); out=$("${P[@]}" -f "$AIRB" 2>&1); rc=$?
  if [ $rc -ne 0 ] && grep -q 'ERROR: *ROLLBACK_DRIFT: a helper of this migration is installed' <<< "$out" && [ "$(state)" = "$st" ]; then ok "zella_ai_dates: its rollback refuses the earlier functions with one of its helpers installed (ROLLBACK_DRIFT), nothing changed"
  else bad "rollback over a mixed state: exit $rc, $(grep -m1 ERROR <<< "$out")"; fi
  # the same state never reaches a rollback: the migration itself refuses to adopt a helper it didn't make, so an
  # apply then rollback can't drop it (VERSION_MISMATCH, nothing changed)
  st=$(state); out=$("${P[@]}" -f "$AI" 2>&1); rc=$?
  if [ $rc -ne 0 ] && grep -q 'ERROR: *VERSION_MISMATCH: a helper of this file already exists while its functions are the earlier versions' <<< "$out" && [ "$(state)" = "$st" ]; then ok "zella_ai_dates: it refuses to apply over a helper of its own that is already there with the earlier functions (VERSION_MISMATCH), nothing changed"
  else bad "apply over a mixed state: exit $rc, $(grep -m1 ERROR <<< "$out")"; fi
  "${P[@]}" -c "drop function public.zella_offset_instant(text)" > /dev/null
  run "$AI"; "${P[@]}" -c "drop function public.zella_utc_offset(timestamptz, text)" > /dev/null
  st=$(state); out=$("${P[@]}" -f "$AIRB" 2>&1); rc=$?
  if [ $rc -ne 0 ] && grep -q 'ERROR: *ROLLBACK_DRIFT: this migration is applied but a helper of it is missing' <<< "$out" && [ "$(state)" = "$st" ]; then ok "zella_ai_dates: its rollback refuses this migration with a helper missing (ROLLBACK_DRIFT), nothing changed"
  else bad "rollback with a helper missing: exit $rc, $(grep -m1 ERROR <<< "$out")"; fi
  st=$(state); out=$("${P[@]}" -f "$AI" 2>&1); rc=$?
  if [ $rc -ne 0 ] && grep -q 'ERROR: *VERSION_MISMATCH: this file is applied but a helper of it is missing' <<< "$out" && [ "$(state)" = "$st" ]; then ok "zella_ai_dates: a reapply with a helper missing is refused too (VERSION_MISMATCH), nothing changed"
  else bad "reapply with a helper missing: exit $rc, $(grep -m1 ERROR <<< "$out")"; fi
  "${P[@]}" -c "$(awk '/^create or replace function public.zella_utc_offset/,/^\$\$;/' "$AI")" > /dev/null
  run "$AIRB" && [ -z "$(q "select to_regprocedure('public.zella_utc_offset(timestamptz,text)')")" ] || bad "zella_ai_dates: roll back once the helper is back"
  # zella_display_timezone never adopts a profiles.display_timezone it didn't make (its rollback would drop it)
  DTZ="$REPO/sql/zella_display_timezone.sql"
  goto "$(idx zella_overnight_hours)" || bad "apply zella_ai_dates and zella_calendar_all_day before the ownership checks"
  # zella_overnight_hours never takes over a check it didn't make: a business_hours_not_empty already there (with the
  # old closes > opens rule) stops it, and nothing changes
  OH="$REPO/sql/zella_overnight_hours.sql"
  "${P[@]}" -c "alter table public.business_hours add constraint business_hours_not_empty check (closes > opens)" > /dev/null
  st=$(state); out=$("${P[@]}" -f "$OH" 2>&1); rc=$?
  if [ $rc -ne 0 ] && grep -q 'ERROR: *VERSION_MISMATCH: .*business_hours' <<< "$out" && [ "$(state)" = "$st" ]; then ok "zella_overnight_hours: a business_hours_not_empty it didn't make stops it (VERSION_MISMATCH), nothing changed"
  else bad "overnight hours over a foreign check: exit $rc, $(grep -m1 ERROR <<< "$out")"; fi
  "${P[@]}" -c "alter table public.business_hours drop constraint business_hours_not_empty" > /dev/null
  # the date files up to zella_date_cosmetics (zella_money_dates now comes after zella_american_dates and the billing
  # files in the deploy order; the column check below is about zella_display_timezone alone)
  goto "$(idx zella_american_dates)" || bad "apply the date files before the column check"
  # zella_display_timezone is applied in production: take it back first (its own rollback, nothing saved), so the
  # column check meets the state it was written for
  [ "$(q "select count(*) from public.profiles where display_timezone is not null")" = 0 ] && run "$REPO/sql/rollback/zella_display_timezone_rollback.sql" \
    && [ "$(q "select count(*) from information_schema.columns where table_name = 'profiles' and column_name = 'display_timezone'")" = 0 ] \
    || bad "zella_display_timezone rollback before the column check: $("${P[@]}" -f "$REPO/sql/rollback/zella_display_timezone_rollback.sql" 2>&1 | grep -m1 ERROR)"
  "${P[@]}" -c "alter table public.profiles add column display_timezone text" > /dev/null
  st=$(state); out=$("${P[@]}" -f "$DTZ" 2>&1); rc=$?
  if [ $rc -ne 0 ] && grep -q 'ERROR: *VERSION_MISMATCH: profiles.display_timezone' <<< "$out" && [ "$(state)" = "$st" ]; then ok "zella_display_timezone: a display_timezone column it didn't make stops it (VERSION_MISMATCH), nothing changed"
  else bad "display zone over a foreign column: exit $rc, $(grep -m1 ERROR <<< "$out")"; fi
  "${P[@]}" -c "alter table public.profiles drop column display_timezone" > /dev/null
  # its own column, kept by a rollback because a zone was saved, is still its own: a reapply goes through
  "${P[@]}" -c "insert into auth.users (id, email) values ('d4000000-0000-0000-0000-000000000099', 'dt-zone@example.com') on conflict do nothing;
                insert into public.profiles (id) values ('d4000000-0000-0000-0000-000000000099') on conflict do nothing" > /dev/null
  if run "$DTZ" && "${P[@]}" -c "update public.profiles set display_timezone = 'America/Chicago' where id = 'd4000000-0000-0000-0000-000000000099'" > /dev/null \
     && run "$REPO/sql/rollback/zella_display_timezone_rollback.sql" && [ "$(q "select count(*) from public.profiles where display_timezone is not null")" = 1 ] && run "$DTZ"; then
    ok "zella_display_timezone: a column its rollback kept (a zone was saved) is reapplied over"
  else bad "display zone reapply over its kept column: $("${P[@]}" -f "$DTZ" 2>&1 | grep -m1 ERROR)"; fi
  "${P[@]}" -c "update public.profiles set display_timezone = null" > /dev/null; run "$REPO/sql/rollback/zella_display_timezone_rollback.sql" || bad "display zone rollback after the reapply"
  goto 0 || bad "rollback after the column check"
  "${P[@]}" -c "create or replace function public.zella_brain_prompt(p_business_id uuid) returns text language sql as 'select ''drifted''::text'" > /dev/null
  drifted=$(state)
  out=$("${P[@]}" -f "$REPO/sql/zella_ai_dates.sql" 2>&1); rc=$?
  if [ $rc -ne 0 ] && grep -q 'ERROR: *VERSION_MISMATCH: public.zella_brain_prompt(uuid) is not the version' <<< "$out" && [ "$(state)" = "$drifted" ]; then
    ok "zella_ai_dates: a drifted zella_brain_prompt stops it (VERSION_MISMATCH), nothing changed (DB-3)"
  else bad "drift not refused: exit $rc, $(grep -m1 ERROR <<< "$out")"; fi
fi

behavior() {   # $1 = the session TimeZone for every psql call of this pass
  export PGTZ=$1
  B=d1000000-0000-0000-0000-00000000000; K=d2000000-0000-0000-0000-0000000000; U=d4000000-0000-0000-0000-00000000000
  if [ "${BEFORE:-}" != 1 ] && grep -qx zella_money_dates <<< "$ZORDER_IN"; then
    # every date file is applied: the checks run on production now, whatever has replaced a function since (QA-5)
    zclaim_build || exit 1
  else
  fresh
  if [ "${BEFORE:-}" != 1 ]; then
    goto "${#ORDER[@]}" || return
    # these checks read every function (AA27 above all), so they run on the state after the whole queue, as production
    # will be once it is deployed: the pending files after zella_money_dates too (sql/zella_business_email_dates.sql
    # among them, which puts the three business email setup dates in American order)
    # the order is read first: a failed read fails this pass, never runs it on part of the queue
    ORDER_NOW=$(node "$REPO/scripts/deploy_order.mjs") || { bad "[$1] scripts/deploy_order.mjs failed"; return; }
    ORDER_NOW=$(awk '$2 !~ /^skip:/ {print $1}' <<< "$ORDER_NOW")
    grep -qx zella_money_dates <<< "$ORDER_NOW" || { bad "[$1] sql/zella_money_dates.sql is not in the deploy order"; return; }
    REST=$(awk 'on {print; exit} /^zella_money_dates$/ {on = 1}' <<< "$ORDER_NOW")
    # empty only when sql/zella_money_dates.sql is the last pending file
    [ -z "$REST" ] || "$REPO/tests/lib/pending_until.sh" "$DB" --all "$REST" || { bad "[$1] the pending files after sql/zella_money_dates.sql"; return; }
  fi
  fi
  "${P[@]}" -f "$REPO/tests/datetime/fixture.sql" > /dev/null 2>&1 || { bad "fixture"; return; }
  t "[$1] the session's own zone is $1" "show timezone" "$1"
  # the test double: zella_business_local_now answers for ztest.now when it is set (only for "now", never for a given time)
  q "create or replace function public.zella_business_local_now(p_business uuid, p_at timestamptz default now(), p_location uuid default null) returns timestamp
     language sql stable security definer set search_path = public as \$\$
       select (case when p_at = now() then coalesce(nullif(current_setting('ztest.now', true), '')::timestamptz, now()) else p_at end)
              at time zone public.zella_subject_time_zone(p_business, p_location) \$\$" > /dev/null

  # ---- F5: the receptionist is told the business's own date, and a start without its offset is refused
  # 00:30Z on 15 Mar 2027: the UTC date is the 15th; it is still Sunday the 14th in all five zones
  t "[$1] F5: the per-call prompt says today's date and time on each business's own clock (NY, Chicago, LA, Phoenix, Honolulu)" \
    "set ztest.now = '2027-03-15 00:30+00'; select string_agg(substring(public.zella_brain_prompt(('${B}' || n)::uuid) from '- It is ([^.]+ time)\.'), ' | ' order by n) from generate_series(1, 5) n" \
    "Sunday, Mar 14, 2027 at 8:30 PM, New York time | Sunday, Mar 14, 2027 at 7:30 PM, Chicago time | Sunday, Mar 14, 2027 at 5:30 PM, Los Angeles time | Sunday, Mar 14, 2027 at 5:30 PM, Phoenix time | Sunday, Mar 14, 2027 at 2:30 PM, Honolulu time"
  t "[$1] F5: just after New York's midnight the prompt says Monday the 15th there, Sunday the 14th in Honolulu" \
    "set ztest.now = '2027-03-15 04:05+00'; select string_agg(substring(public.zella_brain_prompt(('${B}' || n)::uuid) from '- It is ([^,]+, [A-Za-z]+ [0-9]+)'), ' | ' order by n) from unnest(array[1, 5]) n" \
    "Monday, Mar 15 | Sunday, Mar 14"
  t "[$1] F5: the prompt tells the receptionist to work out 'tomorrow' from that date and to pass start exactly as offered" \
    "select public.zella_brain_prompt('${B}3') like '%\"Today\", \"tomorrow\" and days of the week mean this business''s days%give start exactly as check_availability returned it%'" t
  t "[$1] F5: book with a start that has no offset ('2027-03-15T17:00:00') is refused as unclear (it would have been read as 17:00 UTC, 10:00 in Los Angeles)" \
    "select public.zella_ai_booking('', '${B}3', 'book', '{\"start\": \"2027-03-15T17:00:00\", \"confirmed\": true, \"first_name\": \"Ana\", \"phone\": \"+15555550231\"}') ->> 'say'" "The time was not clear. Ask the caller to choose one of the offered times."
  # a coming booking of the 24/7 locksmith and its own confirmation code (zella_caller_verification), moved by the receptionist
  MOVE="insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status)
          values ('db000000-0000-0000-0000-000000000006', '${B}6', '${K}61', 'Lock change', date_trunc('hour', now()) + interval '10 days', date_trunc('hour', now()) + interval '10 days 30 minutes', 'scheduled');
        create temp table mv on commit drop as select (select code from public.appointment_confirmation_codes where appointment_id = 'db000000-0000-0000-0000-000000000006') code,
          to_char((date_trunc('hour', now()) + interval '11 days') at time zone 'America/New_York', 'YYYY-MM-DD\"T\"HH24:MI:SS') wall,
          to_char((date_trunc('hour', now()) + interval '11 days') at time zone 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS\"Z\"') utc;"
  MOVED="create temp table mr on commit drop as select public.zella_ai_manage_booking('', '${B}6', 'reschedule', jsonb_build_object('confirmation_code', mv.code, 'start', mv.START)) r from mv;
         select (select r ->> 'status' from mr) || ' ' || (select case when a.start_time = date_trunc('hour', now()) + interval 'DAYS days' then 'exact' else to_char(a.start_time at time zone 'UTC', 'YYYY-MM-DD HH24:MI:SS') end
                                                        from public.appointments a where a.id = 'db000000-0000-0000-0000-000000000006')"
  # the exact start_time (to the microsecond, in the same transaction as now()), not just the day it falls on
  M10=${MOVED//DAYS/10}; M11=${MOVED//DAYS/11}
  t "[$1] F5: move with a start that has no offset is refused too (zella_ai_manage_booking): need_info, the booking keeps its exact start 10 days out" \
    "begin; $MOVE ${M10/START/wall}; rollback" "need_info exact"
  t "[$1] F5: the same move with its offset (Z) goes through: rescheduled to exactly the offered start, 11 days out" \
    "begin; $MOVE ${M11/START/utc}; rollback" "rescheduled exact"

  t "[$1] F5: zella_offset_instant reads only a time with Z or an offset" \
    "select string_agg(coalesce(public.zella_offset_instant(x)::text, 'refused'), ' | ' order by o) from unnest(array['2027-03-15T17:00:00', '2027-03-15T17:00:00Z', '2027-03-15T17:00:00-07:00', '2027-03-15 17:00:00+00', '2027-03-15', 'tomorrow 5pm', '2027-03-15T17:00:00.000+0530', null]) with ordinality u(x, o)" \
    "$(q "set timezone = '$1'; select string_agg(x, ' | ' order by o) from unnest(array['refused', (timestamptz '2027-03-15 17:00Z')::text, (timestamptz '2027-03-15 17:00-07')::text, (timestamptz '2027-03-15 17:00Z')::text, 'refused', 'refused', (timestamptz '2027-03-15 17:00+05:30')::text, 'refused']) with ordinality u(x, o)")"
  t "[$1] F5: a start with its offset goes on to the booking checks (not need_info)" \
    "select public.zella_ai_booking('', '${B}3', 'book', '{\"start\": \"2027-03-15T17:00:00-07:00\", \"confirmed\": true, \"first_name\": \"Ana\", \"phone\": \"+15555550231\"}') ->> 'say' not like 'The time was not clear%'" t
  # a party too large for the AI: no slots to copy, so the asked day's offset (test doubles: tables on, the AI seats up to 8).
  # The days are in the coming year, so these checks never depend on the day they run: 20 Jul (-04:00 in New York), the
  # day New York's clock springs forward, and the day Santiago's clock skips its midnight (00:00 to 01:00).
  Y=$(q "select extract(year from now())::int + 1")
  NYDST=$(q "select min(d)::date from generate_series(date '$Y-01-01', date '$Y-12-31', interval '1 day') d
              where ((d + interval '1 day')::timestamp at time zone 'America/New_York') - (d::timestamp at time zone 'America/New_York') <> interval '24 hours'")
  SCLDST=$(q "select min(d)::date from generate_series(date '$Y-01-01', date '$Y-12-31', interval '1 day') d
               where (d::timestamp at time zone 'America/Santiago') at time zone 'America/Santiago' <> d::timestamp")
  JUL="$(q "select to_char(date '$Y-07-20', 'Mon FMDD, YYYY')")"
  LARGE="create or replace function public.zella_table_mode(p_business_id uuid) returns boolean language sql stable as 'select true';
         create or replace function public.zella_max_party_ai(p_business_id uuid) returns integer language sql stable as 'select 8';"
  t "[$1] F5: a party of 10 is told the asked day's offset to put on start (New York, 20 Jul $Y: -04:00), not to copy an empty list" \
    "begin; $LARGE select public.zella_ai_booking('', '${B}1', 'availability', '{\"date\": \"$Y-07-20\", \"party_size\": 10}') ->> 'say'; rollback" \
    "Parties of more than 8 are arranged by the team. Ask for the preferred time on $JUL (for another day, call check_availability with that date), the name and a phone number, then call book_appointment with start as that date and time followed by -04:00, for example $Y-07-20T19:00:00-04:00: it is passed to the team to confirm. If the caller can't give one clear time, take a message instead. Do not say it is booked."
  t "[$1] F5: on the day the clock changes (New York, $NYDST) a party of 10 is a message for the team, not a guessed offset" \
    "begin; $LARGE select public.zella_ai_booking('', '${B}1', 'availability', '{\"date\": \"$NYDST\", \"party_size\": 10}') ->> 'say' like '%The clock changes on ' || to_char(date '$NYDST', 'Mon FMDD, YYYY') || ', so take a message%'; rollback" t
  t "[$1] F5: on the day Santiago's midnight doesn't exist ($SCLDST: 00:00 is 01:00) a party of 10 is a message too, not one offset for the whole day" \
    "begin; $LARGE update public.businesses set timezone = 'America/Santiago' where id = '${B}1';
     select public.zella_ai_booking('', '${B}1', 'availability', '{\"date\": \"$SCLDST\", \"party_size\": 10}') ->> 'say' like '%The clock changes on ' || to_char(date '$SCLDST', 'Mon FMDD, YYYY') || ', so take a message%'; rollback" t
  # the clock change is looked for inside the asked day itself: Havana's midnight happens twice on the day it falls back
  # (00:00 to 01:00 repeats), and the day before Santiago's skipped midnight has one offset all day
  HAVDST=$(q "select min(d)::date from generate_series(date '$Y-01-01', date '$Y-12-31', interval '1 day') d
               where (((d::date::timestamp at time zone 'America/Havana') - interval '1 microsecond') at time zone 'America/Havana')::date = d::date")
  t "[$1] F5: on the day Havana's midnight happens twice ($HAVDST) a party of 10 is a message, not the second midnight's offset" \
    "begin; $LARGE update public.businesses set timezone = 'America/Havana' where id = '${B}1';
     select public.zella_ai_booking('', '${B}1', 'availability', '{\"date\": \"$HAVDST\", \"party_size\": 10}') ->> 'say' like '%The clock changes on ' || to_char(date '$HAVDST', 'Mon FMDD, YYYY') || ', so take a message%'; rollback" t
  t "[$1] F5: the day before Santiago's skipped midnight has one offset all day (-04:00): it is not the clock-change day" \
    "begin; $LARGE update public.businesses set timezone = 'America/Santiago' where id = '${B}1';
     select public.zella_ai_booking('', '${B}1', 'availability', jsonb_build_object('date', date '$SCLDST' - 1, 'party_size', 10)) ->> 'say' like '%followed by -04:00, for example%'; rollback" t
  t "[$1] F5: a business with a stored zone Postgres doesn't know still gets the large-party instructions (the fallback zone), not an error" \
    "begin; $LARGE set session_replication_role = replica; update public.businesses set timezone = 'Mars/Olympus' where id = '${B}1'; set session_replication_role = origin;
     select public.zella_ai_booking('', '${B}1', 'availability', '{\"date\": \"$Y-07-20\", \"party_size\": 10}') ->> 'say' like 'Parties of more than 8 are arranged by the team.%followed by -04:00%'; rollback" t
  t "[$1] F5: the TODAY line reads the zone and the clock in one statement (one snapshot: never one zone's name with another's time)" \
    "select count(*) from pg_proc where proname = 'zella_brain_prompt' and prosrc ~ 'select z\.tz, public\.zella_business_local_now\(p_business_id\) into v_tz, v_now'" 1
  t "[$1] F5: the next day in Santiago has one offset again (-03:00)" \
    "begin; $LARGE update public.businesses set timezone = 'America/Santiago' where id = '${B}1';
     select public.zella_ai_booking('', '${B}1', 'availability', jsonb_build_object('date', date '$SCLDST' + 1, 'party_size', 10)) ->> 'say' like '%followed by -03:00, for example%'; rollback" t
  # the booking itself must fall inside the booking limits (after now, at most a year ahead): the first day 30 or more
  # days from today on which New York reads -04:00 all day (daylight time, no clock change); at most about 130 days out
  BOOK=$(q "select min(d)::date from generate_series(current_date + 30, current_date + 300, interval '1 day') d
             where ((d::date + 1)::timestamp at time zone 'America/New_York') - (d::date::timestamp at time zone 'America/New_York') = interval '24 hours'
               and ((d::date + time '19:00') at time zone 'America/New_York') = (d::date + time '23:00') at time zone 'UTC'")
  t "[$1] F5: the party of 10 with that start reaches the team as a request at 19:00 New York time ($BOOK, -04:00)" \
    "begin; $LARGE create temp table lp on commit drop as select public.zella_ai_booking('', '${B}1', 'book', jsonb_build_object('start', '${BOOK}T19:00:00-04:00', 'party_size', 10, 'confirmed', true, 'first_name', 'Ana', 'phone', '+15555550211')) r;
       select (r ->> 'status') || ' ' || to_char(a.start_time at time zone 'America/New_York', 'YYYY-MM-DD HH24:MI') from lp join public.appointments a on a.id = (r ->> 'appointment_id')::uuid; rollback" \
    "requested $BOOK 19:00"
  t "[$1] F5: the words helper (AA27): 'Feb 1, 2027 at 9:00 AM, Chicago time'; a date alone 'Feb 1, 2027'" \
    "select public.zella_when_words(timestamptz '2027-02-01 15:00Z', 'America/Chicago') || ' / ' || public.zella_when_words(timestamptz '2027-02-01 15:00Z', 'America/Chicago', false)" \
    "Feb 1, 2027 at 9:00 AM, Chicago time / Feb 1, 2027"
  t "[$1] F5: a fixed-offset zone is named by its real offset (IANA's Etc/GMT+5 is UTC-05:00), places keep their names" \
    "select public.zella_zone_place('Etc/GMT+5') || ' | ' || public.zella_zone_place('Etc/GMT-14') || ' | ' || public.zella_zone_place('Etc/GMT+0') || ' | ' || public.zella_zone_place('America/Los_Angeles')
            || ' | ' || public.zella_when_words(timestamptz '2027-02-01 15:00Z', 'Etc/GMT+5')" \
    "UTC-05:00 | UTC+14:00 | UTC | Los Angeles | Feb 1, 2027 at 10:00 AM, UTC-05:00 time"
  t "[$1] F10: a time in the repeated hour names its offset (both 1:30 AMs of 7 Nov 2027 in New York); other times and dates alone don't" \
    "select string_agg(public.zella_when_words(x, 'America/New_York', w), ' / ' order by o) from unnest(array[timestamptz '2027-11-07 05:30Z', '2027-11-07 06:30Z', '2027-11-07 07:30Z', '2027-11-07 04:30Z', '2027-11-07 05:30Z'], array[true, true, true, true, false]) with ordinality u(x, w, o)" \
    "Nov 7, 2027 at 1:30 AM, New York time (UTC-04:00) / Nov 7, 2027 at 1:30 AM, New York time (UTC-05:00) / Nov 7, 2027 at 2:30 AM, New York time / Nov 7, 2027 at 12:30 AM, New York time / Nov 7, 2027"

  # ---- the slot search starts at greatest(p_from, now()) and the database's clock can't be moved, so every slot
  # check below runs in the coming year (Y), never on a fixed date that will pass: the dates are counted from that
  # year's spring-forward Sunday (US: the second Sunday of March; D0, D1, ... are that Sunday, the Monday, ...) and its
  # fall-back Sunday (the first Sunday of November), so each weekday and clock change is the same every year.
  Y1=$((Y + 1))
  SPRING=$(q "select d::date from generate_series(date '$Y-03-08', date '$Y-03-14', interval '1 day') d where extract(dow from d) = 0")
  FALL=$(q "select d::date from generate_series(date '$Y-11-01', date '$Y-11-07', interval '1 day') d where extract(dow from d) = 0")
  NEXTMON=$(q "select min(d)::date from generate_series(date '$Y1-03-02', date '$Y1-03-08', interval '1 day') d where extract(dow from d) = 1")
  for n in $(seq 0 16); do
    IFS='|' read -r dd mm ll <<< "$(q "select to_char(date '$SPRING' + $n, 'YYYY-MM-DD|MM-DD|Mon FMDD')")"
    printf -v "D$n" '%s' "$dd"; printf -v "M$n" '%s' "$mm"; printf -v "L$n" '%s' "$ll"
  done
  MF=$(q "select to_char(date '$FALL', 'MM-DD')"); LF=$(q "select to_char(date '$FALL', 'Mon FMDD')")

  # ---- F4: an all-day calendar event blocks the business's own day, local midnight to local midnight
  q "insert into public.calendar_connections (id, business_id, provider, status) select ('d6000000-0000-0000-0000-00000000000' || n)::uuid, ('${B}' || n)::uuid, 'google', 'active' from generate_series(1, 5) n" > /dev/null
  ALLDAY="[{\"id\": \"day\", \"start\": \"${D1}\", \"end\": \"${D2}\", \"all_day\": true}, {\"id\": \"old\", \"start\": \"${D3}T00:00:00Z\", \"end\": \"${D4}T00:00:00Z\", \"all_day\": true}, {\"id\": \"dst\", \"start\": \"${D0}\", \"end\": \"${D1}\", \"all_day\": true}, {\"id\": \"timed\", \"start\": \"${D5}T14:00:00-05:00\", \"end\": \"${D5}T15:00:00-05:00\", \"all_day\": false}]"
  q "select public.zella_replace_calendar_busy(('d6000000-0000-0000-0000-00000000000' || n)::uuid, '$ALLDAY'::jsonb) from generate_series(1, 5) n" > /dev/null
  BLK="select string_agg(to_char(start_time at time zone 'UTC', 'MM-DD HH24:MI') || '>' || to_char(end_time at time zone 'UTC', 'MM-DD HH24:MI'), ' | ' order by business_id) from public.blocked_times where external_id ="
  t "[$1] F4: Monday ${L1} all day is local midnight to midnight in NY, Chicago, LA, Phoenix, Honolulu (was 00:00Z to 00:00Z)" \
    "$BLK 'day' and business_id::text like 'd1%'" "${M1} 04:00>${M2} 04:00 | ${M1} 05:00>${M2} 05:00 | ${M1} 07:00>${M2} 07:00 | ${M1} 07:00>${M2} 07:00 | ${M1} 10:00>${M2} 10:00"
  t "[$1] F4: the 23-hour spring-forward Sunday (${L0}) is 23 hours in NY, Chicago and LA, 24 in Phoenix and Honolulu" \
    "select string_agg(extract(epoch from end_time - start_time)::int / 3600 || 'h', ' ' order by business_id) from public.blocked_times where external_id = 'dst'" "23h 23h 23h 24h 24h"
  t "[$1] F4: an all-day event in the old shape (UTC midnights, from an n8n not yet updated) is read as its day too" \
    "$BLK 'old' and business_id = '${B}3'" "${M3} 07:00>${M4} 07:00"
  t "[$1] F4: a timed event is kept exactly" "$BLK 'timed' and business_id = '${B}3'" "${M5} 19:00>${M5} 20:00"
  t "[$1] F4: when the business's zone changes its active calendars are due to be read again (its all-day blocks were the old zone's midnights); the same zone again changes nothing" \
    "begin; update public.calendar_connections set busy_refresh_due_at = null where business_id in ('${B}3', '${B}4');
     update public.businesses set timezone = 'America/Denver' where id = '${B}3'; update public.businesses set timezone = timezone where id = '${B}4';
     select string_agg((busy_refresh_due_at is not null)::text, ' ' order by business_id) from public.calendar_connections where business_id in ('${B}3', '${B}4'); rollback" "true false"
  # the zone change itself moves the business's calendar all-day blocks to the new zone's midnights, so availability is
  # right before any pull, after a pull that fails and after one that succeeds; timed events stay exactly as they were.
  # Honolulu to New York: Monday's block was 10:00Z to 10:00Z the next day, it becomes 04:00Z to 04:00Z
  SLOT="(select count(*) from public.zella_available_slots('${B}5', timestamptz 'AT', timestamptz 'AT', 30, null, 30, 10))"
  NOWAV="(${SLOT//AT/${D1} 05:00+00} || ' ' || ${SLOT//AT/${D2} 06:00+00})"
  TIMED="(select to_char(start_time at time zone 'UTC', 'MM-DD HH24:MI') || '>' || to_char(end_time at time zone 'UTC', 'MM-DD HH24:MI') from public.blocked_times where business_id = '${B}5' and external_id = 'timed')"
  t "[$1] F4: a zone change moves the all-day blocks at once: New York's Monday 01:00 is blocked and Tuesday 02:00 free, before a pull, after a failed pull and after a good one; the timed event is unchanged" \
    "begin; insert into public.business_hours (business_id, weekday, opens, closes) select '${B}5', d, '00:00', '23:59' from generate_series(0, 6) d;
     select set_config('ztest.timed', $TIMED, true);
     update public.businesses set timezone = 'America/New_York' where id = '${B}5';
     select set_config('ztest.before_pull', $NOWAV, true);
     select public.zella_calendar_mark_error('d6000000-0000-0000-0000-000000000005', 'microsoft_bad_event_time', false);
     select set_config('ztest.failed_pull', $NOWAV, true);
     select public.zella_replace_calendar_busy('d6000000-0000-0000-0000-000000000005', '$ALLDAY'::jsonb);
     select current_setting('ztest.before_pull') || ' | ' || current_setting('ztest.failed_pull') || ' | ' || $NOWAV || ' | '
            || case when $TIMED = current_setting('ztest.timed') then 'timed kept' else 'timed moved: ' || $TIMED end; rollback" \
    "0 1 | 0 1 | 0 1 | timed kept"
  # a block whose midnight the old zone skips (Santiago, $SCLDST: 00:00 is 01:00) moves by its calendar date: New York's
  # midnight of that date, not 01:00 New York time; before a pull, after a failed pull and after a good one
  SKIP="[{\"id\": \"skip\", \"start\": \"$SCLDST\", \"end\": \"$(q "select date '$SCLDST' + 1")\", \"all_day\": true}]"
  SKB="(select to_char(start_time at time zone 'America/New_York', 'MM-DD HH24:MI') || '>' || to_char(end_time at time zone 'America/New_York', 'MM-DD HH24:MI') from public.blocked_times where business_id = '${B}4' and external_id = 'skip')"
  SKS="(select count(*) from public.zella_available_slots('${B}4', ('$SCLDST'::date::timestamp at time zone 'America/New_York'), ('$SCLDST'::date::timestamp at time zone 'America/New_York'), 30, null, 30, 10))"
  t "[$1] F4: Santiago to New York, the day Santiago's midnight is skipped ($SCLDST): the block starts at New York's midnight of that date and its 00:00 isn't bookable, before a pull, after a failed one and after a good one" \
    "begin; insert into public.business_hours (business_id, weekday, opens, closes) select '${B}4', d, '00:00', '23:59' from generate_series(0, 6) d;
     update public.businesses set timezone = 'America/Santiago' where id = '${B}4';
     select public.zella_replace_calendar_busy('d6000000-0000-0000-0000-000000000004', '$SKIP'::jsonb);
     update public.businesses set timezone = 'America/New_York' where id = '${B}4';
     select set_config('ztest.before_pull', $SKB || ' ' || $SKS, true);
     select public.zella_calendar_mark_error('d6000000-0000-0000-0000-000000000004', 'google_500', false);
     select set_config('ztest.failed_pull', $SKB || ' ' || $SKS, true);
     select public.zella_replace_calendar_busy('d6000000-0000-0000-0000-000000000004', '$SKIP'::jsonb);
     select current_setting('ztest.before_pull') || ' | ' || current_setting('ztest.failed_pull') || ' | ' || $SKB || ' ' || $SKS; rollback" \
    "$(q "select x || ' | ' || x || ' | ' || x from (select to_char(date '$SCLDST', 'MM-DD') || ' 00:00>' || to_char(date '$SCLDST' + 1, 'MM-DD') || ' 00:00 0' x) y")"
  # an all-day block an older writer stored at UTC midnights (not the business's midnights) is moved by its UTC date
  t "[$1] F4: an all-day block stored at UTC midnights by the older writer moves to the new zone's midnights of its own date on a zone change" \
    "begin; insert into public.blocked_times (business_id, title, start_time, end_time, all_day, source, external_id, connection_id)
       values ('${B}3', 'Busy', timestamptz '${D10} 00:00+00', timestamptz '${D11} 00:00+00', true, 'google', 'legacy-utc', 'd6000000-0000-0000-0000-000000000003');
     update public.businesses set timezone = 'America/New_York' where id = '${B}3';
     select to_char(start_time at time zone 'America/New_York', 'MM-DD HH24:MI') || '>' || to_char(end_time at time zone 'America/New_York', 'MM-DD HH24:MI') from public.blocked_times where external_id = 'legacy-utc'; rollback" \
    "${M10} 00:00>${M11} 00:00"
  # a pull claimed before the zone change doesn't clear the refresh the change asked for; an ordinary pull does
  t "[$1] F4: a pull claimed before a zone change leaves the connection due when it completes; an ordinary pull clears it" \
    "begin; update public.calendar_connections set busy_refresh_due_at = now() + interval '15 minutes' where id in ('d6000000-0000-0000-0000-000000000003', 'd6000000-0000-0000-0000-000000000004');
     update public.businesses set timezone = 'America/Denver' where id = '${B}3';
     select public.zella_replace_calendar_busy(('d6000000-0000-0000-0000-00000000000' || n)::uuid, '$ALLDAY'::jsonb) from generate_series(3, 4) n;
     select string_agg((busy_refresh_due_at is not null)::text, ' ' order by id) from public.calendar_connections where id in ('d6000000-0000-0000-0000-000000000003', 'd6000000-0000-0000-0000-000000000004'); rollback" \
    "true false"
  t "[$1] F4: the AI can't book Sunset-style 17:00 on the Los Angeles day off (the block covers ${L1} 17:00-19:00 PDT)" \
    "insert into public.business_hours (business_id, weekday, opens, closes) values ('${B}3', 1, '09:00', '19:00');
     select count(*) from public.zella_available_slots('${B}3', timestamptz '${D2} 00:00+00', timestamptz '${D2} 02:00+00', 30, null, 30, 10)" 0
  t "[$1] F4: without that block the same window offers its slots (17:00 to 18:30 PDT), so the check above is the block's doing" \
    "begin; delete from public.blocked_times where business_id = '${B}3' and external_id = 'day';
     select string_agg(to_char(slot_start at time zone 'America/Los_Angeles', 'HH24:MI'), ' ' order by slot_start) from public.zella_available_slots('${B}3', timestamptz '${D2} 00:00+00', timestamptz '${D2} 02:00+00', 30, null, 30, 10); rollback" \
    "17:00 17:30 18:00 18:30"

  # ---- F6: hours past midnight, slots that cross midnight, the skipped and the repeated hour
  as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
    set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | tail -1; }
  t "[$1] F6: a bar can store 18:00 to 02:00 (closing after midnight; was refused by closes > opens)" \
    "insert into public.business_hours (business_id, weekday, opens, closes) select '${B}7', d, '18:00', '02:00' from generate_series(0, 6) d; select count(*) from public.business_hours where business_id = '${B}7'" 7
  [ "$(as 7 "select public.zella_save_business_hours('${B}7', (select jsonb_agg(jsonb_build_object('weekday', d, 'opens', '18:00', 'closes', '02:00')) from generate_series(0, 6) d))")" = 7 ] \
    && ok "[$1] F6: saved through the owner's screen function: 7 rows" || bad "[$1] F6 save: $(as 7 "select public.zella_save_business_hours('${B}7', (select jsonb_agg(jsonb_build_object('weekday', d, 'opens', '18:00', 'closes', '02:00')) from generate_series(0, 6) d))")"
  [ "$(as 7 "select public.zella_save_business_hours('${B}7', '[{\"weekday\": 1, \"opens\": \"09:00\", \"closes\": \"09:00\"}]')")" = CLOSES_BEFORE_OPENS ] \
    && ok "[$1] F6: the same opening and closing time is still refused" || bad "[$1] F6 equal times"
  [ "$(as 7 "select public.zella_save_business_hours('${B}7', '[{\"weekday\": 6, \"opens\": \"22:00\", \"closes\": \"02:00\"}, {\"weekday\": 0, \"opens\": \"01:00\", \"closes\": \"09:00\"}]')")" = HOURS_OVERLAP ] \
    && ok "[$1] F6: Saturday 22:00-02:00 and Sunday 01:00-09:00 overlap across midnight and the week's end: refused" || bad "[$1] F6 overlap across midnight"
  t "[$1] F6: the bar offers 23:00, 23:30, 00:00, 00:30, 01:00 and 01:30 on Friday night (none ends after 02:00)" \
    "select string_agg(to_char(slot_start at time zone 'America/Chicago', 'HH24:MI'), ' ' order by slot_start) from public.zella_available_slots('${B}7', timestamptz '${D6} 04:00+00', timestamptz '${D6} 09:00+00', 30, null, 30, 20)" \
    "23:00 23:30 00:00 00:30 01:00 01:30"
  t "[$1] F6: a 24/7 locksmith offers 23:30 to 00:30 (was never offered: no slot crossed midnight)" \
    "select to_char(slot_start at time zone 'America/New_York', 'HH24:MI') || '-' || to_char(slot_end at time zone 'America/New_York', 'HH24:MI') from public.zella_available_slots('${B}6', timestamptz '${D6} 03:30+00', timestamptz '${D6} 04:00+00', 60, null, 30, 1)" \
    "23:30-00:30"
  t "[$1] F6: the bar is open at Saturday 01:00 (Friday's hours) and closed at 03:00, opening again at 18:00" \
    "select (public.zella_business_open('${B}7', timestamptz '${D6} 06:00+00') ->> 'open') || ' ' || (public.zella_business_open('${B}7', timestamptz '${D6} 08:00+00') ->> 'open') || ' '
            || to_char((public.zella_business_open('${B}7', timestamptz '${D6} 08:00+00') ->> 'next_open')::timestamptz at time zone 'America/Chicago', 'Dy HH24:MI')" \
    "true false Sat 18:00"
  q "insert into public.business_closures (business_id, starts_on, ends_on, label) values ('${B}7', date '${D13}', date '${D13}', 'Private party')" > /dev/null
  NYSLOTS="select string_agg(to_char(slot_start at time zone 'UTC', 'HH24:MI'), ' ' order by slot_start) from public.zella_available_slots('${B}1', timestamptz '$FALL 04:00+00', timestamptz '$FALL 09:00+00'"
  # owner decision (3 Dec 2026): hours belong to the day they start on. "Closed all day" on Saturday closes the hours
  # that start on Saturday; Friday's 18:00 to 02:00 shift still runs past midnight into it.
  t "[$1] F6: closed all day on Saturday ${L13}: Friday 23:30 and Saturday 01:30 are open (Friday's shift), Saturday 19:00 is holiday" \
    "select (public.zella_business_open('${B}7', timestamptz '${D13} 04:30+00') ->> 'open') || ' ' || (public.zella_business_open('${B}7', timestamptz '${D13} 06:30+00') ->> 'open')
            || ' ' || (public.zella_business_open('${B}7', timestamptz '${D14} 00:00+00') ->> 'reason')" \
    "true true holiday"
  t "[$1] F6: closed all day on Saturday ${L13}: Friday night still offers slots up to 02:00, and nothing from Saturday's own 18:00" \
    "select string_agg(to_char(slot_start at time zone 'America/Chicago', 'HH24:MI'), ' ' order by slot_start) from public.zella_available_slots('${B}7', timestamptz '${D13} 04:00+00', timestamptz '${D14} 09:00+00', 30, null, 30, 40)" \
    "23:00 23:30 00:00 00:30 01:00 01:30"
  t "[$1] F6: a date with no shift running into it, closed all day, is closed all day (New York Monday 09:00-17:00: no slot, holiday at 00:30 and 12:30)" \
    "begin; insert into public.business_hours (business_id, weekday, opens, closes) values ('${B}1', 1, '09:00', '17:00');
     insert into public.business_closures (business_id, starts_on, ends_on, label) values ('${B}1', date '${D15}', date '${D15}', 'Closed');
     select coalesce((select string_agg(to_char(slot_start at time zone 'America/New_York', 'HH24:MI'), ' ') from public.zella_available_slots('${B}1', timestamptz '${D15} 04:00+00', timestamptz '${D16} 04:00+00', 30, null, 30, 40)), 'none')
            || ' ' || (public.zella_business_open('${B}1', timestamptz '${D15} 04:30+00') ->> 'reason') || ' ' || (public.zella_business_open('${B}1', timestamptz '${D15} 16:30+00') ->> 'reason'); rollback" \
    "none holiday holiday"
  NYMON="begin; insert into public.business_hours (business_id, weekday, opens, closes) values ('${B}1', 1, '09:00', '17:00');
         insert into public.business_closures (business_id, starts_on, ends_on, label, opens, closes) values ('${B}1', date '${D8}', date '${D8}', 'Short day', '10:00', '14:00'), ('${B}1', date '${D8}', date '${D8}', 'Training', '12:00', '16:00');"
  MONSLOTS="select coalesce(string_agg(to_char(slot_start at time zone 'America/New_York', 'HH24:MI'), ' ' order by slot_start), 'none') from public.zella_available_slots('${B}1', timestamptz '${D8} 12:00+00', timestamptz '${D8} 22:00+00', 30, null, 30, 20)"
  t "[$1] F6: two special hours on Monday ${L8} (10:00-14:00 and 12:00-16:00) both apply: only 12:00 to 14:00 is offered" \
    "$NYMON $MONSLOTS; rollback" "12:00 12:30 13:00 13:30"
  t "[$1] F6: the same Monday also closed all day: nothing is offered, and it reads holiday at 12:30" \
    "$NYMON insert into public.business_closures (business_id, starts_on, ends_on, label) values ('${B}1', date '${D8}', date '${D8}', 'Closed');
     select ($MONSLOTS) || ' ' || (public.zella_business_open('${B}1', timestamptz '${D8} 16:30+00') ->> 'reason'); rollback" "none holiday"
  t "[$1] F6: fall back, New York open 01:00 to 02:00 on Sunday ${LF}: both 01:00s are offered (05:00Z and 06:00Z exactly, the change found to the instant)" \
    "begin; insert into public.business_hours (business_id, weekday, opens, closes) values ('${B}1', 0, '01:00', '02:00'); select ($NYSLOTS, 30, null, 30, 20))
       || ' ' || (public.zella_business_open('${B}1', timestamptz '$FALL 06:00+00') ->> 'open'); rollback" \
    "05:00 05:30 06:00 06:30 true"
  BOPEN="select set_config('request.jwt.claims', json_build_object('sub', 'USER', 'role', 'authenticated', 'aal', 'aal2')::text, true);
         grant execute on function public.zella_business_open(uuid, timestamptz) to authenticated; set local role authenticated;
         select public.zella_business_open('${B}7', timestamptz '${D6} 06:00+00') ->> 'open'"
  t "[$1] F6: zella_business_open refuses a signed-in caller who isn't a member of the business (TEN-3), even if a grant ever let one call it" \
    "begin; ${BOPEN/USER/${U}1}; rollback" NOT_ALLOWED
  ORNG="select set_config('request.jwt.claims', json_build_object('sub', 'USER', 'role', 'authenticated', 'aal', 'aal2')::text, true);
         grant execute on function public.zella_open_ranges(uuid, date, date) to authenticated; set local role authenticated;
         select not isempty(public.zella_open_ranges('${B}7', date '${D5}', date '${D6}'))"
  t "[$1] F6: zella_open_ranges itself refuses a signed-in caller who isn't a member (TEN-3); a member, an active admin and a server call read it" \
    "select '$(q "begin; ${ORNG/USER/${U}1}; rollback")' || ' ' || '$(q "begin; ${ORNG/USER/${U}7}; rollback")' || ' ' ||
            '$(q "begin; insert into public.platform_admins (user_id, is_active) values ('${U}1', true); ${ORNG/USER/${U}1}; rollback")' || ' ' ||
            (not isempty(public.zella_open_ranges('${B}7', date '${D5}', date '${D6}')))::text" \
    "NOT_ALLOWED t t true"
  t "[$1] F6: a member reads it; a server call (no session) and an active Zella Voice admin still do" \
    "select ('$(q "begin; ${BOPEN/USER/${U}7}; rollback")' || ' ' || (public.zella_business_open('${B}7', timestamptz '${D6} 06:00+00') ->> 'open')) || ' ' ||
            '$(q "begin; insert into public.platform_admins (user_id, is_active) values ('${U}1', true); ${BOPEN/USER/${U}1}; rollback")'" \
    "true true true"
  t "[$1] F6: spring forward, 24/7 New York: 01:00, 01:30, then 03:00, 03:30 EDT; nothing at the 02:00 to 03:00 that doesn't exist" \
    "select string_agg(to_char(slot_start at time zone 'America/New_York', 'HH24:MI'), ' ' order by slot_start) from public.zella_available_slots('${B}6', timestamptz '${D0} 06:00+00', timestamptz '${D0} 07:30+00', 30, null, 30, 20)" \
    "01:00 01:30 03:00 03:30"
  t "[$1] F6: a picked 02:30 on ${L0} (doesn't exist) is 03:30 EDT, never 01:30 EST; the repeated 01:30 on ${LF} is the second one, EST (the stated choice, the same in the browser)" \
    "select to_char(public.zella_business_moment('${B}1', timestamp '${D0} 02:30') at time zone 'UTC', 'HH24:MI') || ' ' || to_char(public.zella_business_moment('${B}1', timestamp '$FALL 01:30') at time zone 'UTC', 'HH24:MI')" \
    "07:30 06:30"
  t "[$1] F6: fall back, New York open 00:00 to 03:00 on Sunday ${LF}: four hours of 30-minute slots, both 01:00s (the slot from the first 01:30 to the second 01:00 stopped the search)" \
    "begin; insert into public.business_hours (business_id, weekday, opens, closes) values ('${B}1', 0, '00:00', '03:00'); $NYSLOTS, 30, null, 30, 20); rollback" \
    "04:00 04:30 05:00 05:30 06:00 06:30 07:00 07:30"
  t "[$1] F6: fall back, New York open from 09:00: the hour from the first 01:00 to the second 01:00 is not offered (it was, as an empty wall-clock range)" \
    "begin; insert into public.business_hours (business_id, weekday, opens, closes) values ('${B}1', 0, '09:00', '17:00'); select count(*) from public.zella_available_slots('${B}1', timestamptz '$FALL 05:00+00', timestamptz '$FALL 05:00+00', 60, null, 30, 20); rollback" 0
  t "[$1] F6: fall back, New York Saturday 22:00 to 01:15: closed at the first 01:45, open again at the second 01:00 (06:00Z), not next Saturday" \
    "begin; insert into public.business_hours (business_id, weekday, opens, closes) values ('${B}1', 6, '22:00', '01:15');
     select (public.zella_business_open('${B}1', timestamptz '$FALL 05:45+00') ->> 'open') || ' ' || to_char((public.zella_business_open('${B}1', timestamptz '$FALL 05:45+00') ->> 'next_open')::timestamptz at time zone 'UTC', 'MM-DD HH24:MI')
            || ' ' || (public.zella_business_open('${B}1', timestamptz '$FALL 06:10+00') ->> 'open'); rollback" \
    "false ${MF} 06:00 true"
  t "[$1] F6: the open days are counted without the session's zone: a Santiago session (midnight skipped on $SCLDST) still reads the last day" \
    "begin; set local timezone = 'America/Santiago';
     select to_char(max(upper(r)) at time zone 'UTC', 'MM-DD HH24:MI') from unnest(public.zella_open_ranges('${B}6', date '$SCLDST' - 1, date '$SCLDST' + 1)) r; rollback" \
    "$(q "select to_char(((date '$SCLDST' + 2)::timestamp at time zone 'America/New_York') at time zone 'UTC', 'MM-DD HH24:MI')")"
  # owner decision (4 Dec 2026): a stored zone Postgres doesn't know (from before the zone check) never breaks the
  # slot search or the open check: they read it through zella_subject_time_zone, which falls back to New York
  t "[$1] F6: the Chicago bar with a stored 'Mars/Olympus' still offers Friday night's slots, on New York's clock (the fallback), and reads open or closed" \
    "begin; set session_replication_role = replica; update public.businesses set timezone = 'Mars/Olympus' where id = '${B}7'; set session_replication_role = origin;
     select (select string_agg(to_char(slot_start at time zone 'America/New_York', 'HH24:MI'), ' ' order by slot_start) from public.zella_available_slots('${B}7', timestamptz '${D6} 03:00+00', timestamptz '${D6} 08:00+00', 30, null, 30, 20))
            || ' | ' || (public.zella_business_open('${B}7', timestamptz '${D6} 05:00+00') ->> 'open') || ' ' || (public.zella_business_open('${B}7', timestamptz '${D6} 08:00+00') ->> 'reason')
            || ' | ' || (not isempty(public.zella_open_ranges('${B}7', date '${D5}', date '${D6}')))::text; rollback" \
    "23:00 23:30 00:00 00:30 01:00 01:30 | true closed_hours | true"
  t "[$1] F6: a slot search past 400 days still finds the first opening (every day in the window is read)" \
    "begin; insert into public.business_hours (business_id, weekday, opens, closes) values ('${B}1', 1, '09:00', '10:00');
     insert into public.business_closures (business_id, starts_on, ends_on, label) values ('${B}1', date '$Y-01-01', date '$Y1-03-01', 'Long closure');
     select to_char(min(slot_start) at time zone 'America/New_York', 'YYYY-MM-DD HH24:MI') from public.zella_available_slots('${B}1', timestamptz '$Y-01-01 05:00+00', timestamptz '$Y1-03-31 05:00+00', 60, null, 60, 1); rollback" \
    "$NEXTMON 09:00"
  [ "$(as 7 "select public.zella_save_business_hours('${B}7', '[{\"weekday\": 6, \"opens\": \"24:00\", \"closes\": \"23:59\"}]')")" = CLOSES_BEFORE_OPENS ] \
    && ok "[$1] F6: opening at 24:00 leaves no time and is refused" || bad "[$1] F6 opens 24:00: $(as 7 "select public.zella_save_business_hours('${B}7', '[{\"weekday\": 6, \"opens\": \"24:00\", \"closes\": \"23:59\"}]')")"
  t "[$1] F6: the table refuses an opening at 24:00 too; 00:00 to 23:59 still stores" \
    "begin; insert into public.business_hours (business_id, weekday, opens, closes) values ('${B}1', 2, '00:00', '23:59'); do \$\$ begin insert into public.business_hours (business_id, weekday, opens, closes) values ('${B}1', 3, '24:00', '23:59'); raise exception 'STORED';
     exception when check_violation then raise exception 'REFUSED'; end \$\$; rollback" \
    REFUSED

  # ---- F3, F7, F8, F10: money and account dates on the business's clock
  LA="'America/Los_Angeles'"; WORDS="'Mon FMDD, YYYY \"at\" FMHH12:MI AM'"
  q "set session_replication_role = replica;
     insert into public.subscriptions (id, business_id, provider, status, trial_end_at, current_period_end)
     values ('d7000000-0000-0000-0000-000000000003', '${B}3', 'stripe', 'pending_payment', timestamptz '2027-01-01 03:00+00', null),
            ('d7000000-0000-0000-0000-000000000005', '${B}5', 'stripe', 'active', null, (date_trunc('day', now() at time zone 'UTC') + interval '2 days 3 hours') at time zone 'UTC')" > /dev/null
  q "update public.subscriptions set status = 'trial' where id = 'd7000000-0000-0000-0000-000000000003'" > /dev/null
  t "[$1] F3: the trial-start email says when the trial really ends in Los Angeles: 31 Dec at 7:00 PM (was '1 Jan 2027', the UTC date)" \
    "select data ->> 'trialEnd' from public.billing_email_intents where business_id = '${B}3' and code = 'A2'" "Dec 31, 2026 at 7:00 PM, Los Angeles time"
  q "insert into public.platform_settings (key, value) values ('payments_live', 'true'::jsonb) on conflict (key) do update set value = excluded.value" > /dev/null
  q "select public.zella_billing_email_sweep()" > /dev/null
  t "[$1] F3: the renewal email (sweep) gives the Honolulu date and time of a renewal at 03:00Z (still the day before there)" \
    "select (data ->> 'renewDate') = to_char(s.current_period_end at time zone 'Pacific/Honolulu', $WORDS) || ', Honolulu time'
              and to_char(s.current_period_end at time zone 'Pacific/Honolulu', 'DD') <> to_char(s.current_period_end at time zone 'UTC', 'DD')
       from public.billing_email_intents i join public.subscriptions s on s.business_id = i.business_id where i.business_id = '${B}5' and i.code = 'B1'" t
  t "[$1] F3: the trial notice gives the trial's end exactly and promises no charge time: a payment is only attempted after that (BIZ-5)" \
    "select count(*) from pg_proc where proname = 'zella_stripe_on_customer_subscription_trial_will_end' and prosrc like '%We''''ll try to charge your saved card after that, unless you cancel before.%' and prosrc not like '%charged then%' and prosrc not like '%card is charged%'" 1
  t "[$1] F3: an invoice period across New Year in Los Angeles names both years; one inside a year names it once" \
    "begin; insert into public.billing_invoices (business_id, stripe_invoice_id, status, livemode, period_start, period_end) values
       ('${B}3', 'in_dt_newyear', 'open', false, timestamptz '2027-01-01 00:00Z', timestamptz '2027-02-01 00:00Z'),
       ('${B}3', 'in_dt_spring', 'open', false, timestamptz '2027-03-01 08:00Z', timestamptz '2027-04-01 07:00Z');
     select string_agg(data ->> 'period', ' | ' order by dedupe_key) from public.billing_email_intents where business_id = '${B}3' and code = 'C1'; rollback" \
    "Dec 31, 2026 to Jan 31, 2027 | Mar 1 to Apr 1, 2027"
  # F3: a pack paid at 03:30 UTC on 1 Jan 2027 was paid on Dec 31 in Los Angeles; the intent carries that date and the
  # receipt the email catalogue renders from it shows it (web/supabase/functions/_shared/businessEmails.js, F3); the
  # reader's role is added per copy by the sender (_shared/billingEmails.ts: a billing intent goes to owners), as here
  PACK=$(q "begin; set session_replication_role = replica;
     insert into public.billing_periods (id, business_id, business_plan_id, period_start, period_end)
       values ('df100000-0000-0000-0000-000000000003', '${B}3', gen_random_uuid(), timestamptz '2026-12-01 08:00+00', timestamptz '2027-01-01 08:00+00');
     insert into public.pack_purchases (id, business_id, pack_code, resource, quantity, price_cents, status, source, reason, period_id, idempotency_key, purchased_at)
       values ('df000000-0000-0000-0000-000000000003', '${B}3', 'minutes_100', 'minutes', 100, 2900, 'pending', 'owner_purchase', 'Pack date test', 'df100000-0000-0000-0000-000000000003', 'pack-date-test', timestamptz '2027-01-01 03:00+00');
     set session_replication_role = origin;
     update public.pack_purchases set status = 'granted', settled_at = timestamptz '2027-01-01 03:30+00' where id = 'df000000-0000-0000-0000-000000000003';
     select data::text from public.billing_email_intents where business_id = '${B}3' and code = 'F3' and dedupe_key like '%df000000-0000-0000-0000-000000000003%'; rollback")
  t "[$1] F3: a pack paid at 03:30 UTC on 1 Jan 2027 has the date Dec 31, 2026 (Los Angeles), not the UTC date" "select '$PACK'::jsonb ->> 'date'" "Dec 31, 2026"
  RECEIPT=$(cd "$REPO/web" && node --input-type=module -e "import { renderEmail } from './supabase/functions/_shared/businessEmails.js';
    const d = JSON.parse(process.argv[1]); console.log(/^Dec 31, 2026$/m.test(renderEmail('F3', { ...d, card: '4242', role: 'owner' }, { strict: true }).text))" "$PACK" 2>&1)
  [ "$RECEIPT" = true ] && ok "[$1] F3: the receipt rendered from that intent shows the date line 'Dec 31, 2026'" || bad "[$1] F3 receipt render: $RECEIPT"
  # F3: a pack payment that succeeded at 23:58 PST on Nov 30 but is applied later (now) dates the receipt by the
  # payment's own time (the verified Stripe event's created time), not by when the worker applied it
  t "[$1] F3: a pack payment applied after it succeeded dates the receipt by the payment (Nov 30, 2026 in Los Angeles), not by now" \
    "begin; set session_replication_role = replica;
     insert into public.billing_periods (id, business_id, business_plan_id, period_start, period_end) values ('df100000-0000-0000-0000-000000000013', '${B}3', gen_random_uuid(), timestamptz '2026-11-01 07:00+00', timestamptz '2026-12-01 08:00+00');
     insert into public.pack_purchases (id, business_id, pack_code, resource, quantity, price_cents, status, source, reason, period_id, idempotency_key, purchased_at)
       values ('df000000-0000-0000-0000-000000000013', '${B}3', 'minutes_100', 'minutes', 100, 2900, 'pending', 'owner_purchase', 'Pack late event', 'df100000-0000-0000-0000-000000000013', 'pack-late-event', timestamptz '2026-12-01 07:50+00');
     insert into public.billing_stripe_links (stripe_id, kind, business_id, livemode) values ('cus_dt3', 'customer', '${B}3', false);
     insert into public.billing_stripe_links (stripe_id, kind, business_id, livemode, local_kind, local_id, expected_amount_minor) values ('pi_dt3', 'payment_intent', '${B}3', false, 'pack', 'df000000-0000-0000-0000-000000000013', 2900);
     set session_replication_role = origin;
     select public.zella_stripe_on_payment_intent_succeeded(jsonb_populate_record(null::public.billing_events, jsonb_build_object('event_created_at', '2026-12-01 07:58+00')),
              '{\"id\": \"pi_dt3\", \"status\": \"succeeded\", \"amount\": 2900, \"currency\": \"usd\", \"customer\": \"cus_dt3\"}'::jsonb);
     select (select to_char(settled_at at time zone 'UTC', 'YYYY-MM-DD HH24:MI') from public.pack_purchases where id = 'df000000-0000-0000-0000-000000000013') || ' ' ||
            (select data ->> 'date' from public.billing_email_intents where code = 'F3' and dedupe_key like '%df000000-0000-0000-0000-000000000013%'); rollback" \
    "2026-12-01 07:58 Nov 30, 2026"
  # the trial-end notice promises a card charge only when the subscription charges automatically
  TRIAL="begin; set session_replication_role = replica; insert into public.billing_stripe_links (stripe_id, kind, business_id, livemode) values ('sub_dt3', 'subscription', '${B}3', false); set session_replication_role = origin;
     select public.zella_stripe_on_customer_subscription_trial_will_end(null::public.billing_events, jsonb_build_object('id', 'sub_dt3', 'status', 'trialing', 'trial_end', extract(epoch from timestamptz '2027-01-01 03:00+00'), 'collection_method', 'METHOD'));
     select body from public.staff_notifications where business_id = '${B}3' and kind = 'trial_ending' order by created_at desc limit 1; rollback"
  t "[$1] F3: a trial that charges automatically: 'We'll try to charge your saved card after that'" "${TRIAL/METHOD/charge_automatically}" \
    "Your trial ends on Dec 31, 2026 at 7:00 PM, Los Angeles time. We'll try to charge your saved card after that, unless you cancel before."
  t "[$1] F3: a trial paid by invoice (auto-debit off): no card charge promised; an invoice to pay" "${TRIAL/METHOD/send_invoice}" \
    "Your trial ends on Dec 31, 2026 at 7:00 PM, Los Angeles time. After that we'll send you an invoice to pay by the link in the email or in the app, unless you cancel before."
  for f in zella_billing_email_invoice_trg zella_billing_email_pack_trg zella_stripe_on_customer_subscription_trial_will_end zella_stripe_on_payment_intent_succeeded; do
    t "[$1] F3: $f writes its dates on the business's clock, American style (no UTC date left)" \
      "select count(*) from pg_proc where proname = '$f' and prosrc ~ 'zella_when_words' and prosrc !~ 'at time zone ''UTC''' and prosrc !~ 'FMDD Mon'" 1
  done
  # F7: a pack bought 30 minutes before the business's month began is last month's; one 30 minutes after, this month's
  q "set session_replication_role = replica;
     insert into public.pack_purchases (business_id, pack_code, resource, quantity, price_cents, status, source, reason, period_id, idempotency_key, purchased_at)
     select '${B}3', 'minutes_100', 'minutes', 100, v.cents, 'granted', 'auto_reload', 'Auto reload test', gen_random_uuid(), 'reload-test-' || v.cents,
            (public.zella_business_month('${B}3', now())).month_start + v.shift
       from (values (2900, interval '-30 minutes'), (8900, interval '30 minutes')) v(cents, shift)" > /dev/null
  t "[$1] F7: the auto-reload cap counts the Los Angeles month: only the pack bought after its local midnight on the 1st (8900 cents, not 11800)" \
    "select public.zella_auto_reload_spent('${B}3')" 8900
  t "[$1] F7: Havana's 1 Nov 2037 midnight happens twice: a reload at the first 00:30 (04:30Z) and one at the second (05:30Z) both count, one at 23:30 on 31 Oct doesn't" \
    "begin; update public.businesses set timezone = 'America/Havana' where id = '${B}2'; set session_replication_role = replica;
     insert into public.pack_purchases (business_id, pack_code, resource, quantity, price_cents, status, source, reason, period_id, idempotency_key, purchased_at)
     select '${B}2', 'minutes_100', 'minutes', 100, v.cents, 'granted', 'auto_reload', 'Auto reload test', gen_random_uuid(), 'reload-havana-' || v.cents, v.at
       from (values (100, timestamptz '2037-11-01 03:30+00'), (2000, timestamptz '2037-11-01 04:30+00'), (30000, timestamptz '2037-11-01 05:30+00')) v(cents, at);
     select public.zella_auto_reload_spent('${B}2', timestamptz '2037-11-15 12:00+00'); rollback" 32000
  t "[$1] F7: asked for a moment in the month, a reload bought after that moment (20 Nov) doesn't count: only what was spent by then (CodeAnt on #838)" \
    "begin; update public.businesses set timezone = 'America/Havana' where id = '${B}2'; set session_replication_role = replica;
     insert into public.pack_purchases (business_id, pack_code, resource, quantity, price_cents, status, source, reason, period_id, idempotency_key, purchased_at)
     select '${B}2', 'minutes_100', 'minutes', 100, v.cents, 'granted', 'auto_reload', 'Auto reload test', gen_random_uuid(), 'reload-later-' || v.cents, v.at
       from (values (2000, timestamptz '2037-11-01 04:30+00'), (30000, timestamptz '2037-11-01 05:30+00'), (400000, timestamptz '2037-11-20 12:00+00')) v(cents, at);
     select public.zella_auto_reload_spent('${B}2', timestamptz '2037-11-15 12:00+00'); rollback" 32000
  t "[$1] F7: the cap check and the call gate both use it (no UTC month left)" \
    "select count(*) from pg_proc where proname in ('zella_billing_maybe_reload', 'zella_call_gate') and prosrc ~ 'zella_auto_reload_spent' and prosrc !~ 'date_trunc\(''month'', now\(\)\)'" 2
  # F8: AI caps count the business's month (sql/zella_business_clock.sql): a summary claimed 30 minutes before it doesn't count
  q "insert into public.platform_settings (key, value) values ('call_intel_live', 'true'::jsonb), ('call_intel_model', '\"test-model\"'::jsonb), ('call_intel_monthly_limit', '1'::jsonb)
       on conflict (key) do update set value = excluded.value;
     set session_replication_role = replica;
     insert into public.calls (id, business_id, direction, status) values ('d8000000-0000-0000-0000-000000000001', '${B}3', 'inbound', 'completed'), ('d8000000-0000-0000-0000-000000000002', '${B}3', 'inbound', 'completed');
     insert into public.call_insights (business_id, call_id, status, claimed_at, created_at) values
       ('${B}3', 'd8000000-0000-0000-0000-000000000001', 'done', (public.zella_business_month('${B}3', now())).month_start - interval '30 minutes', now() - interval '1 hour'),
       ('${B}3', 'd8000000-0000-0000-0000-000000000002', 'pending', null, now())" > /dev/null
  t "[$1] F8: with a cap of 1, last month's summary (claimed before Los Angeles's month began, after UTC's) doesn't use up this month's" \
    "select jsonb_array_length(public.zella_claim_call_insights(5))" 1
  # F10: cancellation, deletion and retention dates
  q "update public.businesses set cancel_at = (date_trunc('day', now() at time zone 'UTC') + interval '2 days 3 hours') at time zone 'UTC' where id = '${B}3'" > /dev/null
  q "select public.zella_apply_scheduled_cancellations()" > /dev/null
  t "[$1] F10: 'Your account will be cancelled on' the Los Angeles date and time (a 03:00Z cancellation is the evening before there)" \
    "select n.title = 'Your account will be cancelled on ' || to_char(b.cancel_at at time zone $LA, $WORDS) || ', Los Angeles time'
       from public.staff_notifications n join public.businesses b on b.id = n.business_id where n.business_id = '${B}3' and n.kind = 'cancellation_coming'" t
  q "update public.businesses set cancelled_at = now() where id = '${B}5'" > /dev/null
  t "[$1] F10: 'Your records are kept until' the Honolulu date of the retention end, American style" \
    "select n.body = 'Everything is stopped. Your records are kept until ' || to_char(b.retention_until at time zone 'Pacific/Honolulu', 'Mon FMDD, YYYY') || ' so you can ask for an export or come back.'
       from public.staff_notifications n join public.businesses b on b.id = n.business_id where n.business_id = '${B}5' and n.kind = 'account_cancelled'" t
  t "[$1] F10: the deletion notice gives the purge's date and time on the business's clock" \
    "select count(*) from pg_proc where proname = 'zella_admin_business_deletion_confirm' and prosrc ~ 'public.zella_when_words\(r.purge_after, public.zella_subject_time_zone\(p_business_id, null\)\)'" 1

  # ---- F17, F18, F19: dates the owner and team read
  q "insert into public.staff_members (id, business_id, name) values ('d5000000-0000-0000-0000-000000000003', '${B}3', 'Kim');
     insert into public.time_off_requests (id, business_id, staff_id, from_at, to_at, status, requested_by)
     values ('d9000000-0000-0000-0000-000000000003', '${B}3', 'd5000000-0000-0000-0000-000000000003', timestamptz '2027-03-13 02:00+00', timestamptz '2027-03-15 02:00+00', 'pending', '${U}3')" > /dev/null
  as 3 "select public.zella_decide_time_off('d9000000-0000-0000-0000-000000000003', true)" > /dev/null
  t "[$1] F17: time off from 18:00 PST on 12 Mar to 19:00 PDT on 14 Mar reads 'Kim: Mar 12 to Mar 14' (was Mar 13 to Mar 15, the UTC dates)" \
    "select body from public.staff_notifications where business_id = '${B}3' and kind = 'time_off_decision'" "Kim: Mar 12 to Mar 14"
  q "select public.zella_capture_lead('${B}3', 'Ana', null, '+15555550232', null, 'website', 'Asked about Saturday')" > /dev/null
  t "[$1] F17: a note added to an enquiry is stamped with the business's date, American style" \
    "select notes like '%' || to_char(now() at time zone 'America/Los_Angeles', 'Mon FMDD, YYYY') || ': Asked about Saturday%' from public.customers where id = '${K}32'" t
  as 3 "select public.zella_add_lead_note('${K}31', 'Called back')" > /dev/null
  q "select public.zella_capture_lead('${B}3', 'Bea', null, '+15555550239', null, 'website', 'First time asking about color')" > /dev/null
  q "select public.zella_capture_lead('${B}3', 'Cal', null, '+15555550238', null, 'website', '  ')" > /dev/null
  t "[$1] F17: a first-time enquiry's note is stamped with the business's date too; a blank one isn't stamped" \
    "select (select notes = to_char(now() at time zone 'America/Los_Angeles', 'Mon FMDD, YYYY') || ': First time asking about color' from public.customers where business_id = '${B}3' and phone = '+15555550239')::text
            || ' ' || (select coalesce(nullif(trim(notes), ''), 'blank') from public.customers where business_id = '${B}3' and phone = '+15555550238')" "true blank"
  t "[$1] F17: a note by the team reads '<date> at <time>, Los Angeles time, <name>: ...' (was a UTC stamp)" \
    "select notes like to_char(now() at time zone 'America/Los_Angeles', 'Mon FMDD, YYYY \"at\" ') || '%, Los Angeles time, Team member: Called back%' from public.customers where id = '${K}31'" t
  t "[$1] F17: 'Zella Voice found more than one possible match' (NN-12)" "select count(*) from pg_proc where proname = 'zella_capture_lead' and prosrc like '%Zella Voice found more than one%' and prosrc not like '%''Zella found%'" 1
  q "insert into public.appointments (business_id, customer_id, title, start_time, end_time, status)
     values ('${B}1', '${K}11', 'Late', timestamptz '2027-11-08 04:30+00', timestamptz '2027-11-08 04:45+00', 'scheduled'),
            ('${B}1', '${K}11', 'Next day', timestamptz '2027-03-15 04:15+00', timestamptz '2027-03-15 04:30+00', 'scheduled')" > /dev/null
  t "[$1] F18: the daily report on Sunday 7 Nov 2027 (25 hours) counts the 23:30 EST visit as today" \
    "select (public.zella_report_build('${B}1', 'yesterday', timestamptz '2027-11-07 17:00+00') ->> 'body') ~ 'booked; 1 today'" t
  t "[$1] F18: on Sunday 14 Mar 2027 (23 hours) the 00:15 visit on the 15th isn't today" \
    "select (public.zella_report_build('${B}1', 'yesterday', timestamptz '2027-03-14 17:00+00') ->> 'body') ~ 'booked; 0 today'" t
  t "[$1] F18: the team's 'Your day' and the table board end the day at the next local midnight" \
    "select count(*) from pg_proc where proname in ('zella_post_team_summaries', 'zella_table_board') and prosrc ~ 'next local midnight' and prosrc !~ 'v_(start|day_start) \+ interval ''1 day'''" 2
  q "insert into public.ai_tool_calls (business_id, tool, arg_keys, status, result_status, created_at)
     values ('${B}1', 'lookup_order', '{}', 'ok', 'found', timestamptz '2027-03-15 01:00+00'), ('${B}1', 'lookup_order', '{}', 'ok', 'found', timestamptz '2027-03-15 05:00+00')" > /dev/null
  t "[$1] F19: order lookups at 21:00 EDT on the 14th and 01:00 on the 15th count on New York's 14th and 15th (was both on the UTC 15th)" \
    "set ztest.now = '2027-03-16 12:00+00'; select string_agg((d ->> 'day') || '=' || (d ->> 'given_before_levels'), ' ' order by d ->> 'day') from jsonb_array_elements(public.zella_order_lookup_report('${B}1', 366)) d" \
    "2027-03-14=1 2027-03-15=1"

  # owner decision (3 Dec 2026): p_days is the last p_days calendar days on the business's clock, today included.
  # Chicago, the week of the spring-forward Sunday 14 Mar 2027 (a 23-hour day), "now" 07:00 CDT on Tuesday the 16th.
  LOOK="begin; set local ztest.now = '2027-03-16 12:00+00';
     insert into public.ai_tool_calls (business_id, tool, arg_keys, status, result_status, created_at) select '${B}2', 'lookup_order', '{}', 'ok', 'found', x::timestamptz
       from unnest(array['2027-03-14 05:30+00', '2027-03-14 06:30+00', '2027-03-16 04:50+00', '2027-03-16 05:10+00', '2027-03-08 05:59+00', '2027-03-08 06:01+00']) x;
     create temp table lr on commit drop as select 'UTC' z, public.zella_order_lookup_report('${B}2', DAYS) r;
     set local timezone = 'America/Los_Angeles';
     insert into lr select 'LA', public.zella_order_lookup_report('${B}2', DAYS);
     select (select count(distinct r::text) from lr) || ' ' || (select string_agg((d ->> 'day') || '=' || (d ->> 'given_before_levels'), ' ' order by d ->> 'day') from lr, jsonb_array_elements(lr.r) d where lr.z = 'UTC'); rollback"
  t "[$1] F19: order lookups for the last 3 days are Sunday 14 (from its 00:30 CST, not Saturday's 23:30) to Tuesday 16 in Chicago, the same in any session zone" \
    "${LOOK//DAYS/3}" "1 2027-03-14=1 2027-03-15=1 2027-03-16=1"
  t "[$1] F19: the last 1 day is today only: Tuesday from its local midnight (00:10 CDT counts, Monday 23:50 doesn't)" \
    "${LOOK//DAYS/1}" "1 2027-03-16=1"
  t "[$1] F19: the last 9 days start at local midnight on Monday 8 Mar (00:01 counts, Sunday 23:59 doesn't), across the clock change" \
    "${LOOK//DAYS/9}" "1 2027-03-08=1 2027-03-13=1 2027-03-14=1 2027-03-15=1 2027-03-16=1"
  t "[$1] F19: Havana's midnight happens twice on 7 Nov 2027: a lookup at the first 00:30 (04:30Z) is on the 7th and in the last 1 day" \
    "begin; set local ztest.now = '2027-11-07 18:00+00'; update public.businesses set timezone = 'America/Havana' where id = '${B}2';
     insert into public.ai_tool_calls (business_id, tool, arg_keys, status, result_status, created_at) values ('${B}2', 'lookup_order', '{}', 'ok', 'found', timestamptz '2027-11-07 04:30+00'), ('${B}2', 'lookup_order', '{}', 'ok', 'found', timestamptz '2027-11-07 03:59+00');
     select coalesce(string_agg((d ->> 'day') || '=' || (d ->> 'given_before_levels'), ' ' order by d ->> 'day'), 'none') from jsonb_array_elements(public.zella_order_lookup_report('${B}2', 1)) d; rollback" \
    "2027-11-07=1"
  t "[$1] F19: the report reads the business's zone once per call, not once per row" \
    "select (length(prosrc) - length(replace(prosrc, 'zella_subject_time_zone(', ''))) / length('zella_subject_time_zone(') from pg_proc where proname = 'zella_order_lookup_report'" 1
  t "[$1] F18: one business with a stored zone the database can't read (from before the zone check) doesn't stop 'Your day' for the others" \
    "begin; set session_replication_role = replica;
     insert into public.businesses (id, name, industry_id, timezone, is_active, onboarding_status) select '${B}8', 'DT Legacy Zone', i.id, 'Mars/Olympus', true, 'active' from public.industries i where i.slug = 'beauty-salon';
     insert into public.business_members (business_id, user_id, role, status) values ('${B}8', '${U}1', 'owner', 'active');
     insert into public.calls (id, business_id, direction, status, assigned_to, needs_human) values ('d8000000-0000-0000-0000-000000000011', '${B}1', 'inbound', 'completed', '${U}1', true);
     set session_replication_role = origin;
     insert into public.platform_settings (key, value) values ('team_summary_hour', to_jsonb(extract(hour from now() at time zone 'America/New_York')::int)) on conflict (key) do update set value = excluded.value;
     create temp table ts on commit drop as select public.zella_post_team_summaries() n;
     select (select n from ts) >= 1 and exists (select 1 from public.staff_notifications where business_id = '${B}1' and user_id = '${U}1' and kind = 'team_summary'); rollback" t
  t "[$1] F18: the daily report and the table board read a stored zone Postgres doesn't know (from before the zone check) through the fallback, without an error" \
    "begin; set session_replication_role = replica; update public.businesses set timezone = 'Mars/Olympus' where id in ('${B}1', '${B}3'); set session_replication_role = origin;
     select set_config('ztest.report', ((public.zella_report_build('${B}1', 'yesterday', timestamptz '2027-03-14 17:00+00') ->> 'body') is not null)::text, true);
     select set_config('request.jwt.claims', json_build_object('sub', '${U}3', 'role', 'authenticated', 'aal', 'aal2')::text, true); set local role authenticated;
     select current_setting('ztest.report') || ' ' || (public.zella_table_board('${B}3', timestamptz '2027-03-15 06:50+00') ->> 'timezone'); rollback" \
    "true America/New_York"
  t "[$1] F18: at 11:50 PM on 14 Mar in Los Angeles a table booked for 12:10 AM reads Reserved (the 30-minute look ahead crosses midnight); the 14th's list doesn't show it, after_midnight does (Seat and Move)" \
    "begin; set session_replication_role = replica;
     insert into public.restaurant_tables (id, business_id, name, max_party) values ('dc000000-0000-0000-0000-000000000003', '${B}3', 'T1', 4);
     insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status, booking_state, party_size, table_ids)
       values ('dc000000-0000-0000-0000-000000000013', '${B}3', '${K}31', 'Late table', timestamptz '2027-03-15 07:10+00', timestamptz '2027-03-15 08:40+00', 'confirmed', 'confirmed', 2, array['dc000000-0000-0000-0000-000000000003'::uuid]);
     set session_replication_role = origin;
     select set_config('request.jwt.claims', json_build_object('sub', '${U}3', 'role', 'authenticated', 'aal', 'aal2')::text, true); set local role authenticated;
     select (b -> 'tables' -> 0 ->> 'state') || ' ' || (b -> 'tables' -> 0 -> 'next' ->> 'appointment_id') || ' ' || jsonb_array_length(b -> 'reservations')
            || ' ' || (b -> 'after_midnight' -> 0 ->> 'id') || ' ' || (b -> 'after_midnight' -> 0 ->> 'status') || ' ' || jsonb_array_length(b -> 'after_midnight')
       from (select public.zella_table_board('${B}3', timestamptz '2027-03-15 06:50+00') b) x; rollback" \
    "reserved dc000000-0000-0000-0000-000000000013 0 dc000000-0000-0000-0000-000000000013 confirmed 1"
  t "[$1] F18: at 11:50 PM on 14 Mar in Los Angeles a table booked for exactly 12:20 AM (30 minutes ahead, the boundary) reads Reserved too; the 14th's list still doesn't show it" \
    "begin; set session_replication_role = replica;
     insert into public.restaurant_tables (id, business_id, name, max_party) values ('dc000000-0000-0000-0000-000000000003', '${B}3', 'T1', 4);
     insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status, booking_state, party_size, table_ids)
       values ('dc000000-0000-0000-0000-000000000013', '${B}3', '${K}31', 'Late table', timestamptz '2027-03-15 07:20+00', timestamptz '2027-03-15 08:50+00', 'confirmed', 'confirmed', 2, array['dc000000-0000-0000-0000-000000000003'::uuid]);
     set session_replication_role = origin;
     select set_config('request.jwt.claims', json_build_object('sub', '${U}3', 'role', 'authenticated', 'aal', 'aal2')::text, true); set local role authenticated;
     select (b -> 'tables' -> 0 ->> 'state') || ' ' || (b -> 'tables' -> 0 -> 'next' ->> 'appointment_id') || ' ' || jsonb_array_length(b -> 'reservations')
            || ' ' || (b -> 'after_midnight' -> 0 ->> 'id') || ' ' || (b -> 'after_midnight' -> 0 ->> 'status') || ' ' || jsonb_array_length(b -> 'after_midnight')
       from (select public.zella_table_board('${B}3', timestamptz '2027-03-15 06:50+00') b) x; rollback" \
    "reserved dc000000-0000-0000-0000-000000000013 0 dc000000-0000-0000-0000-000000000013 confirmed 1"

  # ---- F21, F22, F23: the small ones
  q "insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status) values
     ('da000000-0000-0000-0000-000000000003', '${B}3', '${K}31', 'Zone', timestamptz '2027-04-01 17:00+00', timestamptz '2027-04-01 17:30+00', 'scheduled'),
     ('da000000-0000-0000-0000-000000000021', '${B}2', '${K}21', 'Future', now() + interval '30 days', now() + interval '30 days 30 minutes', 'scheduled'),
     ('da000000-0000-0000-0000-000000000022', '${B}2', '${K}21', 'Past', now() - interval '30 days', now() - interval '30 days' + interval '30 minutes', 'completed')" > /dev/null
  t "[$1] F21: a new appointment carries its business's zone (Los Angeles), not the column's New York default" \
    "select timezone from public.appointments where id = 'da000000-0000-0000-0000-000000000003'" America/Los_Angeles
  q "update public.businesses set timezone = 'America/Denver' where id = '${B}2'" > /dev/null
  t "[$1] F21: when Chicago moves to Denver, its coming appointments follow; the past one keeps the zone it happened in" \
    "select string_agg(title || '=' || timezone, ' ' order by title) from public.appointments where business_id = '${B}2' and title in ('Future', 'Past')" "Future=America/Denver Past=America/Chicago"
  t "[$1] F21: a past appointment moved to the future while the business is in Denver takes Denver (the moved notice reads it)" \
    "update public.appointments set start_time = now() + interval '40 days', end_time = now() + interval '40 days 30 minutes', status = 'scheduled' where id = 'da000000-0000-0000-0000-000000000022';
     select timezone from public.appointments where id = 'da000000-0000-0000-0000-000000000022'" America/Denver
  q "update public.businesses set timezone = 'America/Chicago' where id = '${B}2'" > /dev/null
  t "[$1] F22: the double-booking note names the business's time, not UTC" \
    "select count(*) from pg_proc where proname = 'zella_appointment_conflict_guard' and prosrc ~ 'zella_when_words\(now\(\), public.zella_subject_time_zone\(new.business_id, null\)\)' and prosrc !~ ' UTC'" 1
  t "[$1] F22: the trial_ended alert key is the business's date" \
    "select count(*) from pg_proc where proname = 'zella_check_trials' and prosrc ~ 'to_char\(public.zella_business_local_now\(s.business_id, s.trial_end_at\)'" 1
  t "[$1] F23: a day limit of 2 in Los Angeles: 15:00 and 23:30 PST on the 11th count together (UTC's day turned at 16:00), the third is refused, 00:30 on the 12th starts again" \
    "select '$(for x in '2027-01-11 23:00' '2027-01-12 07:30' '2027-01-12 07:40' '2027-01-12 08:30'; do q "set ztest.now = '$x+00'; select public.zella_rate_limit_day('dt-test', 2, '${B}3')"; done | paste -sd' ')'" \
    "t t f t"
  t "[$1] F23: a zone change during the business's day keeps the day's count (Los Angeles to Denver, still 11 Jan in both)" \
    "select '$( (q "set ztest.now = '2027-01-11 23:00+00'; select public.zella_rate_limit_day('dt-zone', 1, '${B}3')"; q "update public.businesses set timezone = 'America/Denver' where id = '${B}3'"; q "set ztest.now = '2027-01-11 23:10+00'; select public.zella_rate_limit_day('dt-zone', 1, '${B}3')"; q "update public.businesses set timezone = 'America/Los_Angeles' where id = '${B}3'") | grep . | paste -sd' ')'" \
    "t f"
  t "[$1] F23: inviting and re-sending count the 60 a day on the business's day" \
    "select count(*) from pg_proc where proname in ('zella_invite_staff', 'zella_resend_invitation') and prosrc ~ 'zella_rate_limit_day' and prosrc !~ '86400'" 2

  # ---- AA23: a person's own zone, display only
  t "[$1] AA23: Sam saves Los Angeles as his own zone and reads it back from zella_my_profile" \
    "$(echo "select '$(as 3 "select public.zella_save_my_display_timezone('America/Los_Angeles') ->> 'display_timezone'")|$(as 3 "select public.zella_my_profile() ->> 'display_timezone'")'")" "America/Los_Angeles|America/Los_Angeles"
  [ "$(as 3 "select public.zella_save_my_display_timezone('Mars/Olympus')")" = BAD_TIMEZONE ] && ok "[$1] AA23: an unknown zone is refused (BAD_TIMEZONE)" || bad "[$1] AA23 bad zone"
  [ "$(as 1 "update public.profiles set display_timezone = 'UTC' where id = '${U}3' returning 'changed'")" != changed ] && [ "$(q "select display_timezone from public.profiles where id = '${U}3'")" = America/Los_Angeles ] \
    && ok "[$1] AA23: another person can't change it (row security: own row only)" || bad "[$1] AA23 other row"
  [ "$(as 3 "select coalesce(public.zella_save_my_display_timezone('  ') ->> 'display_timezone', 'device')")" = device ] && [ "$(as 3 "select coalesce(public.zella_my_profile() ->> 'display_timezone', 'device')")" = device ] \
    && ok "[$1] AA23: blank clears it (follow the device), and zella_my_profile reads it back cleared" || bad "[$1] AA23 clear: $(as 3 "select public.zella_my_profile() ->> 'display_timezone'")"
  t "[$1] AA23: display only: no rule reads it (only the trigger, the save and zella_my_profile mention it)" \
    "select string_agg(proname, ',' order by proname) from pg_proc where pronamespace = 'public'::regnamespace and prosrc ~ 'display_timezone'" \
    "zella_my_profile,zella_profile_timezone_trg,zella_save_my_display_timezone"
  t "[$1] AA23: the save is one upsert on the person's row (two first saves at once can't both insert)" \
    "select count(*) from pg_proc where proname = 'zella_save_my_display_timezone' and prosrc ~ 'on conflict \(id\) do update' and prosrc !~ 'if not found then insert'" 1
  q "delete from public.profiles where id = '${U}4'" > /dev/null
  [ "$(as 4 "select public.zella_save_my_display_timezone('America/Phoenix') ->> 'display_timezone'")|$(q "select display_timezone from public.profiles where id = '${U}4'")" = "America/Phoenix|America/Phoenix" ] \
    && ok "[$1] AA23: a person with no profile row yet gets one with the zone" || bad "[$1] AA23 no profile row: $(as 4 "select public.zella_save_my_display_timezone('America/Phoenix')")"
  t "[$1] AA23: signed-out callers can't save one" "select has_function_privilege('anon', 'public.zella_save_my_display_timezone(text)', 'execute')" f

  # ---- AA27: no text a person reads puts the day before the month (keys like YYYY-MM-DD are not text)
  t "[$1] AA27: no function writes a date day-before-month ('15 Mar 2027', '14 December')" \
    "select coalesce(string_agg(proname, ',' order by proname), 'none') from pg_proc where pronamespace = 'public'::regnamespace
       and prosrc ~* 'to_char\([^;]*''(FM)?DD[ ,./-]*(FM)?(Mon|Month|MM)'" none
  t "[$1] AA27: a milestone note reads '(due Mar 15, 2027)'" \
    "select count(*) from pg_proc where proname in ('zella_milestone_save', 'zella_milestone_done') and prosrc ~ 'Mon FMDD, YYYY'" 2
  t "[$1] AA27: the dispute alert's respond-by is on the business's clock, the place named" \
    "select count(*) from pg_proc where proname = 'zella_stripe_dispute_record' and prosrc ~ 'zella_local_words\(d.respond_by at time zone z.tz, z.tz\)' and prosrc ~ 'zella_utc_offset\(d.respond_by, z.tz\)' and prosrc !~ 'to_char\(d.respond_by at time zone ''UTC'''" 1
  DISPUTE="begin; set session_replication_role = replica;
     insert into public.payments (business_id, amount, provider, external_payment_id) values ('${B}3', 10, 'stripe', 'pi_dt_dispute');
     set session_replication_role = origin;
     select public.zella_stripe_dispute_record(null::public.billing_events, jsonb_build_object('id', 'dp_dt', 'payment_intent', 'pi_dt_dispute', 'amount', 1000, 'currency', 'usd', 'status', 'needs_response',
              'evidence_details', jsonb_build_object('due_by', DUEBY)));
     select detail from public.platform_alerts where kind = 'payment_disputed' and business_id = '${B}3'; rollback"
  DUE08="extract(epoch from timestamptz '2027-11-07 08:30+00')::bigint"; DUE09="extract(epoch from timestamptz '2027-11-07 09:30+00')::bigint"
  t "[$1] AA27: a dispute due at the first 1:30 AM of 7 Nov in Los Angeles names its offset (the hour repeats)" "${DISPUTE/DUEBY/$DUE08}" "Respond by Nov 7, 2027 at 1:30 AM, Los Angeles time (UTC-07:00)"
  t "[$1] AA27: one due at the second 1:30 AM reads differently (UTC-08:00)" "${DISPUTE/DUEBY/$DUE09}" "Respond by Nov 7, 2027 at 1:30 AM, Los Angeles time (UTC-08:00)"
  t "[$1] AA27: a dispute with no deadline still says 'the date in Stripe'" "${DISPUTE/DUEBY/null}" "Respond by the date in Stripe"
  t "[$1] AA27: the moments notice says 'since Dec 14, 2026'" \
    "select count(*) from pg_proc where proname = 'zella_check_business_moments' and prosrc ~ 'zella_local_words\(v_since::timestamp, b.tz, false\)'" 1

  PRIV=$(q "select count(*) from pg_proc p, unnest(array['anon','authenticated']) r where p.pronamespace = 'public'::regnamespace
    and p.proname in ('zella_zone_place','zella_local_words','zella_when_words','zella_offset_instant','zella_open_ranges','zella_wall_instants','zella_auto_reload_spent','zella_appointment_timezone_trg','zella_business_timezone_follow_trg','zella_rate_limit_day','zella_profile_timezone_trg','zella_utc_offset','zella_calendar_timezone_refresh_trg') and has_function_privilege(r, p.oid, 'execute')")
  [ "$PRIV" = 0 ] && ok "[$1] signed-in and signed-out callers can run none of the new functions (SEC-7)" || bad "[$1] execute grants: $PRIV"
  t "[$1] F4: zella_replace_calendar_busy checks no membership, so only service_role may run it (the trust boundary in its header; TEN-3, SEC-7)" \
    "select string_agg(r || '=' || has_function_privilege(r, 'public.zella_replace_calendar_busy(uuid,jsonb)', 'execute'), ' ' order by r)
       from unnest(array['anon', 'authenticated', 'public', 'service_role']) r" \
    "anon=false authenticated=false public=false service_role=true"
}

behavior UTC
behavior Pacific/Honolulu
echo "$passes passed, $fails failed"
[ $fails -eq 0 ]; ZCLAIM_STATUS=$?; exit "$ZCLAIM_STATUS"
