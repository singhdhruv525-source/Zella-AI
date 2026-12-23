#!/usr/bin/env bash
# sql/zella_checkin_ends_reminders.sql (REQ-CHK-04; audit R5-2): checking in ends the waiting reminders of that appointment. On an
# isolated copy of production now, never production; nothing is sent. BEFORE=1 runs the same checks without the file.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zcheckin_$$}; . "$REPO/tests/lib/pending_cycle.sh"
pcy_start zella_checkin_ends_reminders; pcy_cycle
B=c4e00000-0000-4000-8000-0000000000b1; C=c4e00000-0000-4000-8000-0000000000c1; U=c4e00000-0000-4000-8000-000000000001
o=$(q "insert into auth.users (id, email) values ('$U', 'owner@checkin.test');
  alter table public.businesses disable trigger user; insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) select '$B', 'Checkin Salon', 'UTC', true, 'active', (select id from public.industries where slug = 'beauty-salon'); alter table public.businesses enable trigger user;
  insert into public.business_members (business_id, user_id, role, status) values ('$B', '$U', 'owner', 'active');
  insert into public.customers (id, business_id, first_name, phone) values ('$C', '$B', 'Pat', '+15555550123')"); [ -z "$o" ] || { bad "fixture: $o"; exit 1; }
A() { echo "c4e00000-0000-4000-8000-0000000000a$1"; }
# an appointment ahead with: a reminder 1 hour before, a booking message due now, one being sent, one unknown, one sent
appt() { local o; o=$(q "insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status) values ('$(A "$1")', '$B', '$C', 'Cut', now() + interval '2 hours' + interval '$1 days', now() + interval '3 hours' + interval '$1 days', 'scheduled');
  delete from public.appointment_reminders where appointment_id = '$(A "$1")';
  insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, hours_before, due_at, status) values
   ('$B', '$(A "$1")', '$C', 'reminder', 1, now() + interval '1 hour', 'pending'), ('$B', '$(A "$1")', '$C', 'confirmation', null, now(), 'pending'), ('$B', '$(A "$1")', '$C', 'reminder', 24, now(), 'sending'),
   ('$B', '$(A "$1")', '$C', 'reminder', 48, now(), 'unknown'), ('$B', '$(A "$1")', '$C', 'reminder', 72, now(), 'sent')"); [ -z "$o" ] || bad "appointment $1: $o"; }
st() { q "select string_agg(kind || coalesce(hours_before::int::text, '') || ':' || status || coalesce('/' || error, ''), ' ' order by kind, hours_before, created_at) from public.appointment_reminders where appointment_id = '$(A "$1")'"; }
act() { q "select public.zella_set_attendance('$(A "$1")', '$2')" ; }
LEFT="reminder24:sending reminder48:unknown reminder72:sent"
ENDED="confirmation:cancelled/appointment_checked_in reminder1:cancelled/appointment_checked_in $LEFT"; WAIT="confirmation:pending reminder1:pending $LEFT"
appt 1; act 1 arrived > /dev/null; is "arrived alone changes nothing" "$(st 1)" "$WAIT"
is "checked in" "$(act 1 checked_in)" checked_in; is "what waited is cancelled with its reason; being sent, unknown and sent stay" "$(st 1)" "$ENDED"
appt 2; act 2 in_service > /dev/null; is "taken straight into service: the same" "$(st 2)" "$ENDED"
appt 3; act 3 completed > /dev/null; is "completed keeps its own reason" "$(st 3)" "confirmation:cancelled/appointment_completed reminder1:cancelled/appointment_completed $LEFT"
appt 4; q "update public.appointments set checked_in_at = now() where id = '$(A 4)'" > /dev/null; is "a direct write of the check-in time: the same" "$(st 4)" "$ENDED"
appt 5; q "update public.appointments set title = 'Cut and color' where id = '$(A 5)'" > /dev/null; is "another change to the appointment ends nothing" "$(st 5)" "$WAIT"
act 1 undo > /dev/null; is "undone before the visit: both wait again, once" "$(st 1)" "$WAIT"
act 1 checked_in > /dev/null; act 1 undo > /dev/null; is "and after a second round" "$(st 1)" "$WAIT"
q "update public.appointment_reminders set due_at = now() - interval '1 minute' where appointment_id = '$(A 2)' and hours_before = 1" > /dev/null; act 2 undo > /dev/null
is "a reminder whose time passed meanwhile is never sent late" "$(st 2)" "confirmation:pending reminder1:cancelled/appointment_checked_in $LEFT"
q "update public.appointments set checked_in_at = now() where id = '$(A 5)'; update public.appointment_reminders set created_at = created_at - interval '1 day' where appointment_id = '$(A 5)' and hours_before = 1;
  update public.appointments set start_time = start_time + interval '3 hours', end_time = end_time + interval '3 hours' where id = '$(A 5)'; update public.appointments set checked_in_at = null where id = '$(A 5)'" > /dev/null
has "moved to another time, then undone: the reminder of the old time doesn't come back" "$(st 5)" "reminder1:cancelled/appointment_checked_in"
q "update public.appointment_reminders set status = 'cancelled' where status = 'pending'; update public.appointments set checked_in_at = now() where id = '$(A 5)'" > /dev/null
o=$(q "insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, hours_before, due_at, status) values ('$B', '$(A 5)', '$C', 'reminder', 5, now() - interval '1 minute', 'pending')"); [ -z "$o" ] || bad "late one: $o"
is "one queued after the check-in isn't handed out" "$(q "select public.zella_claim_reminders(25, 'sms')")" "[]"
has "it is cancelled with the reason" "$(st 5)" "reminder5:cancelled/appointment_checked_in"
appt 6; q "update public.appointments set status = 'cancelled', cancel_reason = 'x' where id = '$(A 6)'" > /dev/null; has "a cancelled appointment still ends them as before" "$(st 6)" "reminder1:cancelled/appointment_cancelled"
# the worker took one a moment before the check-in: it is the worker's
appt 7; ( "${PD[@]}" -c begin -c "update public.appointment_reminders set status = 'sending' where appointment_id = '$(A 7)' and hours_before = 1" -c "select pg_sleep(1.5)" -c commit > /dev/null 2>&1 ) & sleep 0.5; act 7 checked_in > /dev/null; wait
has "a check-in while the worker takes a reminder: that one stays with the worker" "$(st 7)" "reminder1:sending"
has "the other one is ended" "$(st 7)" "confirmation:cancelled/appointment_checked_in"
pcy_drift "do \$\$ begin execute replace(pg_get_functiondef('public.zella_claim_reminders(integer,text)'::regprocedure), 'cannot_contact', 'cannot_reach'); end \$\$"
pcy_end
