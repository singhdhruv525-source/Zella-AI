#!/usr/bin/env bash
# The Staff page (sql/zella_staff_page.sql, D-383) on an ISOLATED copy of production now (tests/lib/pending_cycle.sh), never production (QA-1). Made up people
# and businesses only (SEC-4). BEFORE=1 runs the same checks without the file: they must fail. Checks: what each role reads, and nothing of another business;
# the link between a person and their sign in; an invitation for a person, and joining; roles changed by the owner only; time off asked for, approved, declined,
# withdrawn and removed; deactivating; two people at once; twice, exact rollback, drift.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zstaffpg_$$}
export ZLIVE_BUSINESSES=1
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_staff_page; pcy_cycle
Z=6db00000-0000-4000-8000-0000000000; U=6db00000-0000-4000-8000-0000000001; A=${Z}a1; B=${Z}b1; SM=${Z}c1; ST=${Z}c2; SN=${Z}c3; SB=${Z}c9
# A: 01 owner (not on the schedule), 02 admin, 03 manager (Maya on the schedule), 04 staff (Theo), 05 viewer, 06 left, 07 has an account and joins later. B: 09 owner. Nora has no sign in
o=$(q "set session_replication_role = replica;
insert into auth.users (id, email, email_confirmed_at) select ('$U' || lpad(n::text, 2, '0'))::uuid, 'p' || n || '@staff.test', now() from generate_series(1, 9) n;
insert into public.profiles (id, first_name, last_name) values ('${U}01','Olive','Example'), ('${U}03','Maya','Example'), ('${U}04','Theo','Example') on conflict (id) do update set first_name = excluded.first_name, last_name = excluded.last_name;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$A','Maple Test Salon','America/New_York',true,'active'), ('$B','Birch Test Salon','America/New_York',true,'active');
insert into public.business_members (business_id, user_id, role, status) values ('$A','${U}01','owner','active'), ('$A','${U}02','admin','active'), ('$A','${U}03','manager','active'), ('$A','${U}04','staff','active'), ('$A','${U}05','viewer','active'),
  ('$A','${U}06','staff','suspended'), ('$B','${U}09','owner','active');
insert into public.staff_members (id, business_id, name, title, phone, email, sort_order) values ('$SM','$A','Maya Example','Senior stylist','+12125550118','maya@staff.test',1), ('$ST','$A','Theo Example','Colorist','+12125550119','theo@staff.test',2),
  ('$SN','$A','Nora Example','Stylist',null,'p7@staff.test',3), ('$SB','$B','Birch Person','Stylist',null,null,1);
insert into public.customers (id, business_id, first_name, last_name, phone) values ('${Z}d1','$A','Ana','Example','+12125550131');
insert into public.appointments (id, business_id, customer_id, staff_id, title, status, start_time, end_time, booking_state) values
  ('${Z}e1','$A','${Z}d1','$SM','Haircut','confirmed', date_trunc('hour', now()) + interval '3 days', date_trunc('hour', now()) + interval '3 days 1 hour', 'confirmed'),
  ('${Z}e2','$A','${Z}d1','$ST','Color','scheduled', date_trunc('hour', now()) + interval '3 days', date_trunc('hour', now()) + interval '3 days 1 hour', 'confirmed'),
  ('${Z}e3','$A','${Z}d1','$ST','Old cut','completed', now() - interval '5 days', now() - interval '5 days' + interval '1 hour', 'confirmed'),
  ('${Z}e4','$A','${Z}d1','$ST','Missed','no_show', now() - interval '6 days', now() - interval '6 days' + interval '1 hour', 'confirmed'),
  ('${Z}e5','$A','${Z}d1','$SN','Trim','scheduled', now() + interval '9 days', now() + interval '9 days 1 hour', 'confirmed');" ); grep -m1 ERROR <<< "$o" && bad "fixtures"
said() { local o; o=$(cat); if [[ "$o" == *ERROR* ]]; then sed -nE 's/.*ERROR: +([A-Z_]+|permission denied|duplicate key).*/\1/p' <<< "$o" | head -1; else echo "$o"; fi; }
ask() { asq "$U$1" "select $2" | said; }
page() { ask "$1" "public.zella_staff_page('$A') #>> '{$2}'"; }
who() { ask "$1" "(select string_agg(coalesce(x ->> '$2', '-'), ' ' order by x ->> 'sort_order') from jsonb_array_elements(public.zella_staff_page('$A') -> 'people') x)"; }

echo "-- who reads it"
is "an owner, an admin, a manager and a team member" "$(page 01 role) $(page 02 role) $(page 03 role) $(page 04 role)" "owner admin manager staff"
is "a viewer, someone who left and another business don't" "$(page 05 role) $(page 06 role) $(page 09 role)" "NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED"
R="now(), now() + interval '7 days'"
is "nor the schedule, one person, or time off" "$(for n in 05 06 09; do for f in "zella_staff_schedule('$A', $R)" "zella_staff_person('$A','$SM')" "zella_time_off_list('$A')"; do ask $n "public.$f"; done; done | sort | uniq -c | xargs)" "9 NOT_ALLOWED"
is "without the second step it says so" "$(q "begin; $(as "${U}01" aal1) select public.zella_staff_page('$A'); commit" | grep -oE 'MFA_REQUIRED|NOT_ALLOWED' | head -1)" "$(q "begin; $(as "${U}01" aal1) select case when public.zella_mfa_satisfied() then '' else 'MFA_REQUIRED' end; commit" | sed 1d)"
is "a manager reads phones, a team member doesn't" "$(who 03 phone) | $(who 04 phone)" "+12125550118 +12125550119 - | - - -"
is "nor emails, or who has which access" "$(who 04 email) | $(who 04 role)" "- - - | - - -"
is "members not on the schedule are listed for managers, by name" "$(ask 03 "(select string_agg(x ->> 'role', ' ' order by x ->> 'role') from jsonb_array_elements(public.zella_staff_page('$A') -> 'members') x)") | $(page 04 members)" "admin manager owner staff viewer | []"
is "the helpers aren't for the app" "$(ask 01 "public.zella_staff_gate('$A','owner')") $(ask 01 "public.zella_staff_mine('$A')") $(ask 01 "public.zella_staff_name('${U}01')") $(ask 01 "public.zella_time_off_affects('$A','$SM',now(),now())")" "permission denied permission denied permission denied permission denied"

D=$(q "select ((now() at time zone 'America/New_York')::date + 20)"); day() { echo "(('$D'::date + $1)::timestamp at time zone 'America/New_York')"; }
echo "-- one person"
is "a manager can't link, a stranger can't, a business's person isn't linked from another" "$(ask 03 "public.zella_staff_link('$A','$SM','${U}03')") $(ask 09 "public.zella_staff_link('$A','$SM','${U}09')") $(ask 09 "public.zella_staff_link('$B','$SM','${U}09')")" "NOT_ALLOWED NOT_ALLOWED NOT_FOUND"
is "nor to somebody who isn't an active member here" "$(ask 02 "public.zella_staff_link('$A','$SM','${U}09')") $(ask 02 "public.zella_staff_link('$A','$SM','${U}06')")" "TARGET_NOT_ACTIVE TARGET_NOT_ACTIVE"
is "an admin links two people" "$(ask 02 "public.zella_staff_link('$A','$SM','${U}03')")$(ask 02 "public.zella_staff_link('$A','$ST','${U}04')")$(who 01 role)" "manager staff -"
is "one sign in is one person" "$(ask 02 "public.zella_staff_link('$A','$SN','${U}04')")" "ALREADY_LINKED"
is "they are no longer listed apart" "$(ask 03 "(select string_agg(x ->> 'role', ' ' order by x ->> 'role') from jsonb_array_elements(public.zella_staff_page('$A') -> 'members') x)")" "admin owner viewer"
is "the app can't write the link itself" "$(asq "${U}03" "update public.staff_members set user_id = '${U}03' where id = '$SN'" | said) $(asq "${U}01" "insert into public.staff_members (business_id, name, user_id) values ('$A','Fake','${U}05')" | said) $(asq "${U}03" "update public.staff_members set user_id = null where id = '$ST'" | said)" "NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED"
is "but a manager still changes a name and adds a person" "$(asq "${U}03" "update public.staff_members set title = 'Lead colorist' where id = '$ST'" | said)$(asq "${U}03" "insert into public.staff_members (business_id, name) values ('$A','Kai Example')" | said)$(q "select count(*) from public.staff_members where business_id = '$A'")" "4"
q "delete from public.staff_members where business_id = '$A' and name = 'Kai Example'" > /dev/null
is "a team member reads themselves, not another person" "$(ask 04 "public.zella_staff_person('$A','$ST') ->> 'completed'") $(ask 04 "public.zella_staff_person('$A','$SM')") $(ask 04 "public.zella_staff_page('$A') ->> 'my_staff_id'")" "1 NOT_ALLOWED $ST"
is "their results: booked, completed, no shows, seven weeks" "$(ask 03 "(select concat_ws(' ', x ->> 'booked', x ->> 'completed', x ->> 'no_shows', jsonb_array_length(x -> 'weeks')) from public.zella_staff_person('$A','$ST') x)")" "2 1 1 7"
is "a person of another business isn't found" "$(ask 01 "public.zella_staff_person('$A','$SB')")" "NOT_FOUND"
sch() { ask "$1" "(select string_agg(coalesce(x ->> 'who', '-'), ' ' order by x ->> 'staff_id') from jsonb_array_elements(public.zella_staff_schedule('$A', $R) -> 'bookings') x)"; }
is "the schedule: a manager reads who, a team member only for their own" "$(sch 03) | $(sch 04)" "Ana Example Ana Example | - Ana Example"
is "and the days of the business, in its own time" "$(ask 04 "jsonb_array_length(public.zella_staff_schedule('$A', $(day 0), $(day 7)) -> 'days')")" "7"
is "no longer than a week and a day" "$(ask 01 "public.zella_staff_schedule('$A', now(), now() + interval '30 days')") $(ask 01 "public.zella_staff_schedule('$A', now(), null)")" "BAD_DATES BAD_DATES"

echo "-- inviting"
inv() { ask "$1" "public.zella_staff_invite_person('$A','$2','$3') is not null"; }
is "not by a manager or a team member" "$(inv 03 "$SN" staff) $(inv 04 "$SN" staff)" "NOT_ALLOWED NOT_ALLOWED"
is "an admin isn't invited by an admin, an owner by nobody" "$(inv 02 "$SN" admin) $(inv 01 "$SN" owner)" "ONLY_OWNER_CAN_INVITE_ADMIN BAD_ROLE"
is "not somebody who has access, nor a person of another business" "$(inv 01 "$ST" staff) $(inv 01 "$SB" staff)" "ALREADY_A_MEMBER UNKNOWN_STAFF"
is "invited once" "$(inv 02 "$SN" staff) $(inv 02 "$SN" staff)" "t ALREADY_INVITED"
is "the invitation is theirs, and managers don't read it" "$(ask 02 "public.zella_staff_page('$A') #>> '{invitations,0,staff_id}'") $(page 03 invitations)" "$SN []"
q "update public.business_invitations set auth_user_id = '${U}07', status = 'sent' where staff_id = '$SN'" > /dev/null
q "begin; $(as "${U}07") select public.zella_accept_staff_invitations_v2(); commit" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values ('$A','${U}07','staff','active') on conflict do nothing; update public.business_invitations set status = 'accepted' where staff_id = '$SN' and status <> 'accepted'" > /dev/null
is "they join: their schedule is theirs" "$(q "select user_id from public.staff_members where id = '$SN'")" "${U}07"

echo "-- roles"
role() { ask "$1" "public.zella_staff_role_set('$A','$2','$3','$4')"; }
is "only the owner" "$(role 02 "${U}04" manager staff) $(role 03 "${U}04" manager staff) $(role 04 "${U}04" admin staff) $(role 09 "${U}04" manager staff)" "NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED"
is "never to owner, never an owner, never someone who left" "$(role 01 "${U}04" owner staff) $(role 01 "${U}01" admin owner) $(role 01 "${U}06" admin staff)" "BAD_ROLE ONE_OWNER_ONLY TARGET_NOT_ACTIVE"
is "only from what the page showed" "$(role 01 "${U}04" manager viewer)" "CHANGED_SINCE"
is "the owner changes it; the person is told and it is on record" "$(role 01 "${U}04" manager staff) $(q "select role from public.business_members where business_id = '$A' and user_id = '${U}04'") $(q "select count(*) from public.staff_notifications where user_id = '${U}04' and kind = 'member_role_changed'") $(q "select count(*) from public.audit_logs where business_id = '$A' and action = 'member.role_changed' and user_id = '${U}01'")" "manager manager 1 1"
is "back to staff" "$(role 01 "${U}04" staff manager)" "staff"

echo "-- time off"
D=$(q "select ((now() at time zone 'America/New_York')::date + 20)")
day() { echo "(('$D'::date + $1)::timestamp at time zone 'America/New_York')"; }
off() { ask "$1" "public.zella_request_time_off('$A','$2',$(day "$3"),$(day "$4"),'Family visit') is not null"; }
is "a team member asks for themselves only; a viewer and a stranger can't" "$(off 04 "$SM" 0 1) $(off 05 "$SM" 0 1) $(off 09 "$SM" 0 1) $(off 04 "$ST" 0 3)" "NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED t"
is "those who decide are told, one by one, never the team, and never the reason" "$(q "select count(*) || ' ' || count(*) filter (where user_id is null or user_id in ('${U}04','${U}05','${U}07')) || ' ' || count(*) filter (where body like '%Family%') from public.staff_notifications where business_id = '$A' and kind = 'time_off_request'")" "3 0 0"
is "it waits, nothing is blocked, the owner is told" "$(page 03 time_off_waiting) $(q "select count(*) from public.blocked_times where staff_id = '$ST'") $(q "select count(*) from public.staff_notifications where business_id = '$A' and kind = 'time_off_request' and user_id = '${U}01'")" "1 0 1"
is "not the same days twice" "$(off 04 "$ST" 2 5)" "TIME_OFF_OVERLAPS"
is "another person's request isn't a team member's to read" "$(q "delete from public.time_off_requests where staff_id = '$SN'")$(ask 07 "jsonb_array_length(public.zella_time_off_list('$A') -> 'requests')") $(ask 04 "jsonb_array_length(public.zella_time_off_list('$A') -> 'requests')")" "0 1"
RQ=$(q "select id from public.time_off_requests where staff_id = '$ST'")
is "a team member doesn't approve" "$(ask 04 "public.zella_decide_time_off('$RQ', true)") $(ask 09 "public.zella_decide_time_off('$RQ', true)")" "NOT_ALLOWED NOT_ALLOWED"
is "a manager approves, once" "$(ask 03 "public.zella_decide_time_off('$RQ', true)") $(ask 03 "public.zella_decide_time_off('$RQ', false)")" "approved ALREADY_DECIDED"
is "whole days are whole days, and the person is told the right last day" "$(q "select all_day from public.blocked_times where staff_id = '$ST'") $(q "select body from public.staff_notifications where user_id = '${U}04' and kind = 'time_off_decision'")" "t Theo Example: $(q "select to_char('$D'::date, 'Mon FMDD') || ' to ' || to_char('$D'::date + 2, 'Mon FMDD')")"
is "the reason is for managers and the person" "$(ask 07 "public.zella_time_off_list('$A') #>> '{approved,0,reason}'")|$(ask 03 "public.zella_time_off_list('$A') #>> '{approved,0,reason}'")" "|Family visit"
is "a manager's own entry is approved at once, and the person told" "$(off 03 "$SN" 0 1) $(q "select status from public.time_off_requests where staff_id = '$SN'") $(q "select count(*) from public.staff_notifications where user_id = '${U}07' and title = 'Time off added'")" "t approved 1"
is "how many appointments it moves is said before" "$(q "select public.zella_time_off_affects('$A','$SM', now(), now() + interval '5 days')")" "1"
is "the reason isn't on the calendar's block, which the team reads, nor in the notes of the appointments it moves" "$(q "select count(*) from public.blocked_times where business_id = '$A' and reason like '%Family%'") $(q "select count(*) from public.appointments where business_id = '$A' and conflict_note like '%Family%'")" "0 0"
is "the requests themselves are read by those who decide and the person" "$(for n in 01 03 04 07 05 09; do asq "$U$n" "select count(*) from public.time_off_requests where staff_id = '$ST'"; done | tr '\n' ' ')" "1 1 1 0 0 0 "
BL=$(q "select id from public.blocked_times where staff_id = '$SN'")
is "removed by a manager only, and never another business's" "$(ask 04 "public.zella_time_off_remove('$A','$BL')") $(ask 09 "public.zella_time_off_remove('$B','$BL')") $(ask 03 "public.zella_time_off_remove('$A','$BL')") $(q "select count(*) from public.blocked_times where id = '$BL'") $(q "select status from public.time_off_requests where staff_id = '$SN'")" "NOT_ALLOWED NOT_FOUND removed 0 cancelled"
off 07 "$SN" 30 31 > /dev/null; RN=$(q "select id from public.time_off_requests where staff_id = '$SN' and status = 'pending'")
is "a waiting request is withdrawn by the person, not by another team member" "$(ask 04 "public.zella_time_off_remove('$A','$RN')") $(ask 07 "public.zella_time_off_remove('$A','$RN')")" "NOT_ALLOWED withdrawn"
q "insert into public.blocked_times (business_id, title, start_time, end_time, staff_id, source) values ('$A','Lunch', now() + interval '1 day', now() + interval '25 hours', '$SM', null)" > /dev/null; LU=$(q "select id from public.blocked_times where title = 'Lunch' and business_id = '$A'")
is "an hour blocked in the calendar isn't time off" "$(ask 03 "(select count(*) from jsonb_array_elements(public.zella_time_off_list('$A') -> 'approved') x where x ->> 'id' = '$LU')") $(ask 03 "public.zella_time_off_remove('$A','$LU')")" "0 NOT_FOUND"
# two people at once: one session holds the person's row, both ask for the same days
for i in 1 2; do "${PD[@]}" -c "begin; $(as "${U}03") select public.zella_request_time_off('$A','$SM',$(day 40),$(day 42),null); select pg_sleep(0.7); commit" > "/tmp/zstaff_$$_$i" 2>&1 & done; wait
is "two managers at once: one entry" "$(cat /tmp/zstaff_$$_* | grep -c TIME_OFF_OVERLAPS) $(q "select count(*) from public.blocked_times where staff_id = '$SM' and source = 'time_off'")" "1 1"; rm -f /tmp/zstaff_$$_*

if [ "${BEFORE:-0}" != 1 ]; then echo "-- time off approved before this file (review of #1011)"
  q "insert into public.blocked_times (id, business_id, title, reason, start_time, end_time, staff_id, source) values ('${Z}f1','$A','Time off: Maya Example','Surgery', now() + interval '90 days', now() + interval '91 days', '$SM', 'time_off'), ('${Z}f2','$A','Lunch','Dentist', now() + interval '92 days', now() + interval '93 days', '$SM', null), ('${Z}f3','$A','Time off: Maya Example','Typed by hand', now() + interval '94 days', now() + interval '95 days', '$SM', 'time_off');
    insert into public.time_off_requests (business_id, staff_id, requested_by, from_at, to_at, reason, status, blocked_time_id) values ('$A','$SM','${U}03', now() + interval '90 days', now() + interval '91 days', 'Surgery', 'approved', '${Z}f1')" > /dev/null
  run "$F" > /dev/null
  is "its reason is gone from the block the whole team reads; a block no request explains is left alone" "$(asq "${U}07" "select string_agg(reason, ',' order by id) from public.blocked_times where id in ('${Z}f1','${Z}f2','${Z}f3')")" "Time off,Dentist,Typed by hand"
  is "it is still read by those who decide and the person, not by another team member" "$(for n in 03 07; do ask $n "coalesce((select x ->> 'reason' from jsonb_array_elements(public.zella_time_off_list('$A') -> 'approved') x where x ->> 'id' = '${Z}f1'), 'not told')"; done | tr '\n' ' ')" "Surgery not told "
  q "delete from public.time_off_requests where blocked_time_id = '${Z}f1'; delete from public.blocked_times where id in ('${Z}f1','${Z}f2','${Z}f3')" > /dev/null; echo; fi

echo "-- a payment stop (sql/zella_payment_stop_writes.sql; review of #1011): the database refuses every change of this page, whatever the page still shows"
off 04 "$ST" 60 61 > /dev/null; RS=$(q "select id from public.time_off_requests where staff_id = '$ST' and status = 'pending'"); BS=$(q "select id from public.blocked_times where staff_id = '$SM' and source = 'time_off'")
q "insert into public.on_call_shifts (business_id, staff_id, kind, weekday, starts, ends) values ('$A','$SM','weekly',1,'18:00','08:00')" > /dev/null; OC=$(q "select id from public.on_call_shifts where business_id = '$A' limit 1")
q "insert into public.staff_members (id, business_id, name, email, sort_order) values ('${Z}c8','$A','Ivy Example','ivy@staff.test',9); insert into public.business_invitations (business_id, email, owner_name, invited_by, role, status, expires_at) values ('$A','wait@staff.test','Wait Example','${U}01','staff','sent', now() + interval '2 days')" > /dev/null; IV=$(q "select id from public.business_invitations where email = 'wait@staff.test'")
WR=("public.zella_staff_link('$A','${Z}c8','${U}02')" "public.zella_staff_invite_person('$A','${Z}c8','staff')" "public.zella_staff_role_set('$A','${U}04','manager','staff')" "public.zella_staff_deactivate('$A','$ST',false,null)" "public.zella_staff_deactivate('$A','$ST',true,'${U}03')"
  "public.zella_request_time_off('$A','${Z}c8',$(day 70),$(day 71),null)" "public.zella_decide_time_off('$RS',true)" "public.zella_decide_time_off('$RS',false)" "public.zella_time_off_remove('$A','$RS')" "public.zella_time_off_remove('$A','$BS')"
  "public.zella_on_call_save('$A', jsonb_build_object('kind','weekly','staff_id','$SM','weekday',2,'starts','18:00','ends','08:00'))" "public.zella_on_call_delete('$A','$OC')" "public.zella_on_call_settings_save('$A',true,'after_hours')" "public.zella_create_handover('$A','${U}03',null,'${U}04')")
state() { q "select md5(concat((select string_agg(s::text, ',' order by id) from public.staff_members s where business_id = '$A'), (select string_agg(t::text, ',' order by id) from public.time_off_requests t where business_id = '$A'), (select string_agg(b::text, ',' order by id) from public.blocked_times b where business_id = '$A'),
  (select string_agg(m::text, ',' order by user_id) from public.business_members m where business_id = '$A'), (select string_agg(i::text, ',' order by id) from public.business_invitations i where business_id = '$A'), (select string_agg(c::text, ',' order by id) from public.on_call_shifts c where business_id = '$A')))"; }
stop() { q "update public.platform_settings set value = '$1'::jsonb where key = 'payment_stop_live'; delete from public.subscriptions where business_id = '$A'" > /dev/null; [ "$1" = false ] || q "insert into public.subscriptions (business_id, status, past_due_since) values ('$A','past_due', now() - interval '1 hour')" > /dev/null; }
stop true; WAS=$(state)
is "each of the page's functions, for the owner" "$(for x in "${WR[@]}"; do r=$(ask 01 "$x"); [ "$r" = PAYMENT_REQUIRED ] || echo "$x: $r"; done)" ""
is "and the app's own writes: add, change, take off, bring back" "$(for x in "insert into public.staff_members (business_id, name) values ('$A','Kai Example')" "update public.staff_members set title = 'Lead' where id = '$ST'" "update public.staff_members set is_active = false where id = '$ST'" "delete from public.staff_members where id = '$ST'"; do asq "${U}01" "$x" | said; done | sort | uniq -c | xargs)" "4 PAYMENT_REQUIRED"
is "nothing of it was done, and the page still reads" "$([ "$(state)" = "$WAS" ] && echo same) $(page 01 role)" "same owner"
is "taking access away stays possible (D-132): an invitation canceled, a member removed" "$(ask 01 "public.zella_cancel_invitation('$IV')")$(ask 01 "public.zella_offboard_member('$A','${U}07',null) is not null") $(q "select status from public.business_invitations where id = '$IV'") $(q "select status from public.business_members where business_id = '$A' and user_id = '${U}07'")" "t revoked suspended"
q "update public.business_members set status = 'active', accepts_work = true where business_id = '$A' and user_id = '${U}07'" > /dev/null
stop false; is "paid: they work again" "$(ask 03 "public.zella_decide_time_off('$RS', false)")" "declined"
q "delete from public.on_call_shifts where business_id = '$A'; delete from public.staff_members where id = '${Z}c8'; delete from public.business_invitations where email = 'wait@staff.test'" > /dev/null

echo "-- leaving"
gone() { ask "$1" "public.zella_staff_deactivate('$A','$2',$3,$4)"; }
is "a manager deactivates, but doesn't take access away; nobody removes themselves" "$(gone 04 "$SM" false null) $(gone 03 "$ST" true null) $(ask 02 "public.zella_staff_link('$A','$SM','${U}02')")$(gone 02 "$SM" true null)" "NOT_ALLOWED NOT_ALLOWED NOT_YOURSELF"
# 01 owner, 02 admin and 03 manager get a place on the schedule each; $SM is 02's from the check above
PO=${Z}c5; PM=${Z}c6; q "insert into public.staff_members (id, business_id, name, sort_order, user_id) values ('$PO','$A','Olive Example',5,'${U}01'), ('$PM','$A','Mia Example',6,'${U}03'); insert into public.time_off_requests (business_id, staff_id, requested_by, from_at, to_at) values ('$A','$PO','${U}01', now() + interval '50 days', now() + interval '51 days')" > /dev/null
on() { q "select string_agg(is_active::text, ' ' order by sort_order) from public.staff_members where id in ('$SM','$PO','$PM')"; }
is "nobody but the owner takes the owner or an Admin off the schedule, and nobody else themselves" "$(gone 02 "$PO" false null) $(gone 03 "$PO" false null) $(gone 03 "$SM" false null) $(gone 03 "$PM" false null) $(gone 02 "$SM" false null)" "OWNER_ONLY OWNER_ONLY OWNER_ONLY NOT_YOURSELF NOT_YOURSELF"
is "nor by writing the table, or deleting the row" "$(for x in "03 $PO" "03 $PM" "03 $SM" "02 $PO"; do set -- $x; asq "$U$1" "update public.staff_members set is_active = false where id = '$2'" | said; asq "$U$1" "delete from public.staff_members where id = '$2'" | said; done | sort | uniq -c | xargs)" "2 NOT_YOURSELF 6 OWNER_ONLY"
is "and nothing of it was done: still on the schedule, the owner's request still waits" "$(on) $(q "select status from public.time_off_requests where staff_id = '$PO'")" "true true true pending"
is "the owner takes an Admin, a manager and themselves off, their access stays" "$(gone 01 "$SM" false null) $(gone 01 "$PM" false null) $(gone 01 "$PO" false null) $(on) $(q "select string_agg(status, ' ') from public.business_members where business_id = '$A' and user_id in ('${U}01','${U}02','${U}03')")" "1 0 0 false false false active active active"
# not linked yet: whose place it is, is told by its email address (review of #1011). 01 owner p1@, 02 admin p2@, 03 manager p3@, 04 staff p4@
UO=${Z}d5; UA=${Z}d6; UM=${Z}d7; US=${Z}d8; q "insert into public.staff_members (id, business_id, name, email, sort_order) values ('$UO','$A','Olive Two',' P1@staff.test',7), ('$UA','$A','Ada Two','p2@staff.test',8), ('$UM','$A','Mia Two','p3@staff.test',9), ('$US','$A','Theo Two','p4@staff.test',10)" > /dev/null
is "the owner's or an Admin's place that isn't linked yet is theirs too, and one's own" "$(gone 03 "$UO" false null) $(gone 02 "$UO" false null) $(gone 03 "$UA" false null) $(gone 03 "$UM" false null) $(gone 02 "$UA" false null)" "OWNER_ONLY OWNER_ONLY OWNER_ONLY NOT_YOURSELF NOT_YOURSELF"
is "nor by writing the table, deleting the row, or changing its email first" "$(for x in "update public.staff_members set is_active = false where id = '$UO'" "delete from public.staff_members where id = '$UA'" "update public.staff_members set email = null where id = '$UO'" "update public.staff_members set email = 'x@staff.test', is_active = false where id = '$UA'"; do asq "${U}03" "$x" | said; done | sort | uniq -c | xargs)" "4 OWNER_ONLY"
is "the page says which places are kept, to who asks" "$(for n in 01 02 03; do ask $n "(select string_agg(x ->> 'kept', ' ' order by x ->> 'sort_order') from jsonb_array_elements(public.zella_staff_page('$A') -> 'people') x where x ->> 'id' in ('$UO','$UA','$UM'))"; done | tr '\n' '/') $(who 04 kept | tr -d ' -')" "false false false/true true false/true true true/ "
is "nor by giving the place to somebody else first, or taking its link off (the audit of #1011)" "$(ask 02 "public.zella_staff_link('$A','$UO','${U}04')") $(ask 02 "public.zella_staff_link('$A','$UO',null)" | grep -c NOT_ALLOWED; q "update public.staff_members set user_id = null where id in ('$PO','$PM'); update public.staff_members set user_id = '${U}01' where id = '$UO'" > /dev/null) $(ask 02 "public.zella_staff_link('$A','$UO','${U}04')") $(ask 02 "public.zella_staff_link('$A','$UO',null)") $(asq "${U}02" "update public.staff_members set email = 'x@staff.test' where id = '$UO'" | said) $(gone 02 "$UO" false null) $(q "select user_id = '${U}01' and is_active and btrim(email) = 'P1@staff.test' from public.staff_members where id = '$UO'")" "OWNER_ONLY 0 OWNER_ONLY OWNER_ONLY OWNER_ONLY OWNER_ONLY t"
is "an Admin doesn't give their own place away to get off the schedule either" "$(ask 02 "public.zella_staff_link('$A','$UA','${U}04')")" "NOT_YOURSELF"
is "an Admin links a place to the person whose email it has, the owner included; the owner moves any" "$(q "update public.staff_members set user_id = null where id = '$UO'" > /dev/null; ask 02 "public.zella_staff_link('$A','$UO','${U}01')")$(q "select user_id from public.staff_members where id = '$UO'") $(ask 01 "public.zella_staff_link('$A','$UO',null)")$(q "select user_id is null from public.staff_members where id = '$UO'")" "${U}01 t"
is "everything else of it is still a manager's: its name, hours, and a team member's email" "$(asq "${U}03" "update public.staff_members set name = 'Olive Three', email = 'p1@staff.test' where id = '$UO'" | said)$(asq "${U}03" "update public.staff_members set email = 'new@staff.test' where id = '$US'" | said)$(q "select name || ' ' || (select email from public.staff_members where id = '$US') from public.staff_members where id = '$UO'")" "Olive Three new@staff.test"
is "the owner takes them off; a manager the team member's" "$(gone 01 "$UO" false null) $(gone 01 "$UA" false null) $(gone 01 "$UM" false null) $(gone 03 "$US" false null)" "0 0 0 0"
q "delete from public.staff_members where id in ('$UO','$UA','$UM','$US')" > /dev/null
is "a manager still takes a team member off, who has no place above theirs" "$(gone 03 "$ST" false null) $(asq "${U}03" "update public.staff_members set is_active = true where id = '$ST'" | said)$(q "select is_active from public.staff_members where id = '$ST'")" "$(q "select count(*) from public.appointments where staff_id = '$ST' and status in ('scheduled','confirmed') and start_time > now()") t"
is "with their access: their appointments are counted and go to Tasks" "$(gone 01 "$SN" true "'${U}03'") $(q "select is_active from public.staff_members where id = '$SN'") $(q "select status from public.business_members where business_id = '$A' and user_id = '${U}07'") $(q "select count(*) from public.crm_tasks where business_id = '$A' and title like 'Reschedule%'")" "1 f suspended $(q "select count(*) from public.appointments where business_id = '$A' and conflict_note is not null")"
is "once" "$(gone 01 "$SN" false null)" "ALREADY_INACTIVE"
is "a team member no longer sees them, a manager does, without access" "$(ask 04 "(select count(*) from jsonb_array_elements(public.zella_staff_page('$A') -> 'people') x where x ->> 'id' = '$SN')") $(ask 03 "(select concat_ws(' ', x ->> 'is_active', x ->> 'role') from jsonb_array_elements(public.zella_staff_page('$A') -> 'people') x where x ->> 'id' = '$SN')")" "0 false"
o=$(q "delete from public.business_members where business_id = '$A' and user_id = '${U}04'"); is "a member who goes leaves the schedule in place" "$(grep -c ERROR <<< "$o") $(q "select (user_id is null)::text from public.staff_members where id = '$ST'")" "0 true"
o=$(q "delete from public.businesses where id = '$B'"); is "a business with people still deletes" "$(grep -m1 ERROR <<< "$o")$(q "select count(*) from public.staff_members where id = '$SB'")" "0"
pcy_drift "create or replace function public.zella_staff_mine(p_business_id uuid) returns uuid language sql stable security definer set search_path = public as 'select null::uuid'"
pcy_end
