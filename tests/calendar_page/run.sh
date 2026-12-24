#!/usr/bin/env bash
# The CRM's Calendar (sql/zella_calendar_page.sql, 24 Dec 2026) on an ISOLATED copy of production now (tests/lib/pending_cycle.sh), never production
# (QA-1). Made up people and businesses only (SEC-4). BEFORE=1 runs the same checks without the file: they must fail. Checks: the days on
# screen, with every state a booking has; how full a day is; the open times, which are exactly the times booking accepts (compared every five
# minutes over days with a clock change, breaks, closures, special hours, hours past midnight, blocks, holds, gaps and two other zones); tables;
# requests and the waitlist; offering a time, with every refusal, and two people at the same moment; nothing for anyone else, no phone number;
# the payment stop; the size the page must stay quick at (SCALE=0 leaves it out); read committed only, twice, exact rollback, drift refused.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zcalpage_$$}
export ZLIVE_BUSINESSES=1   # a business written as live goes live as a real one, with a fallback number (tests/lib/live_businesses.sql)
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_calendar_page
T=$(mktemp -d); trap '"${PG[@]}" -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1; rm -rf "$T"' EXIT
pcy_cycle
Z=6c900000-0000-4000-8000-0000000000; U=6c900000-0000-4000-8000-0000000001; C=6c900000-0000-4000-8000-0000000002; S=6c900000-0000-4000-8000-0000000003; P=6c900000-0000-4000-8000-0000000004; X=6c900000-0000-4000-8000-0000000005; W=6c900000-0000-4000-8000-0000000006
A=${Z}a1; B=${Z}b1; R=${Z}c1; N1=${Z}d1; N2=${Z}d2; N3=${Z}d3; N4=${Z}d4
# A a salon in New York: 01 owner, 03 manager, 04 staff, 05 viewer, 07 a manager who is also Zella Voice staff, 10 a member who left. B: 09 owner. R a
# restaurant (01 owner). N1 to N4: businesses only the comparison reads. 08 nobody. MON: a Monday, at least a week away.
q "create or replace function public.zt_mon() returns date language sql stable as \$\$ select ((now() at time zone 'America/New_York')::date + 7 + (8 - extract(isodow from (now() at time zone 'America/New_York')::date)::int) % 7) \$\$;
create or replace function public.zt(d date, t text, z text default 'America/New_York') returns timestamptz language sql stable as \$\$ select (d + t::time) at time zone z \$\$" > /dev/null
MON=$(q "select public.zt_mon()"); D() { q "select date '$MON' + $1"; }
q "set session_replication_role = replica;
insert into auth.users (id, email, email_confirmed_at) select ('$U' || lpad(n::text, 2, '0'))::uuid, 'p' || n || '@calendar.test', now() from generate_series(1, 10) n;
insert into public.profiles (id, first_name, last_name) select ('$U' || lpad(n::text, 2, '0'))::uuid, 'Person', 'N' || n from generate_series(1, 10) n on conflict (id) do nothing;
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) select v.id::uuid, v.n, v.z, true, 'active', (select id from public.industries where slug = v.i) from (values
  ('$A','Maple Test Salon','America/New_York','beauty-salon'), ('$B','Birch Test Salon','America/New_York','beauty-salon'), ('$R','Oak Test Bistro','America/New_York','restaurant'),
  ('$N1','Late Test Bar','America/Chicago','beauty-salon'), ('$N2','Always Test Clinic','Australia/Lord_Howe','beauty-salon'), ('$N3','No Hours Test','Asia/Kolkata','beauty-salon'), ('$N4','Mixed Test','America/New_York','beauty-salon')) v(id, n, z, i);
insert into public.business_members (business_id, user_id, role, status) values ('$A','${U}01','owner','active'), ('$A','${U}03','manager','active'), ('$A','${U}04','staff','active'), ('$A','${U}05','viewer','active'),
  ('$A','${U}07','manager','active'), ('$A','${U}10','staff','suspended'), ('$B','${U}09','owner','active'), ('$R','${U}01','owner','active');
insert into public.platform_admins (user_id, role, is_active) values ('${U}07', 'support_admin', true);
insert into public.customers (id, business_id, first_name, last_name, company_name, phone, email, address, do_not_contact) values ('${C}01','$A','Ana','Example',null,'+12125550101','ana@example.com','100 Example Street',false),
  ('${C}02','$A','Ben','Example',null,'+12125550102',null,null,false), ('${C}03','$A','+1 212 555 0103',null,'Acme Test Company','+12125550103',null,null,false), ('${C}04','$A','Cara','Quiet',null,'+12125550104',null,null,true),
  ('${C}05','$A','Dan','Nophone',null,null,'dan@example.com',null,false), ('${C}06','$A','Eva','Waits',null,'+12125550106',null,null,false), ('${C}09','$B','Bea','Theirs',null,'+12125550109',null,null,false), ('${C}11','$R','Rae','Guest',null,'+12125550111',null,null,false);
insert into public.business_hours (business_id, weekday, opens, closes) select '$A', d, '09:00', '18:00' from generate_series(1, 6) d;
insert into public.business_hours (business_id, weekday, opens, closes) select '$B', d, '09:00', '18:00' from generate_series(1, 6) d;
insert into public.business_hours (business_id, weekday, opens, closes) select '$R', d, '17:00', '23:00' from generate_series(0, 6) d where d <> 1;
insert into public.staff_members (id, business_id, name, is_active, sort_order, working_hours) values
  ('${S}01','$A','Maya Example',true,1,'{}'), ('${S}02','$A','Theo Example',true,2,'{\"mon\": {\"on\": true, \"start\": \"10:00\", \"end\": \"16:00\", \"break_start\": \"12:00\", \"break_end\": \"13:00\"}, \"tue\": {\"on\": true, \"start\": \"08:00\", \"end\": \"12:00\"}, \"sun\": {\"on\": false}}'),
  ('${S}03','$A','Gone Example',false,3,'{}'), ('${S}09','$B','Theirs',true,1,'{}');
insert into public.business_closures (business_id, starts_on, ends_on, label, opens, closes) values ('$A', date '$MON' + 3, date '$MON' + 3, 'Staff training', null, null), ('$A', date '$MON' + 4, date '$MON' + 4, 'Short day', '10:00', '13:00');
insert into public.calendar_connections (id, business_id, provider, status, account_email) values ('${X}01','$A','google','active','owner@example.com'), ('${X}02','$A','outlook','disconnected','x@example.com');
insert into public.resources (id, business_id, name, kind) values ('${X}11','$A','Chair 2','chair');
insert into public.appointments (id, business_id, customer_id, title, appointment_type, status, booking_state, start_time, end_time, staff_id, metadata, party_size, external_event_id, conflict_note, resource_ids, hold_expires_at, crew_staff_ids) values
  ('${P}01','$A','${C}01','Cut and color','Color','confirmed','confirmed',zt('$MON','09:00'),zt('$MON','10:30'),'${S}01','{\"source\": \"zella\", \"recurring_plan_id\": \"x\"}',null,'ev1',null,'{${X}11}',null,null),
  ('${P}02','$A','${C}02','Beard trim, call (212) 555-0102',null,'scheduled','confirmed',zt('$MON','11:00'),zt('$MON','12:00'),'${S}02','{\"source\": \"staff\"}',null,null,'Booked over another',null,null,null),
  ('${P}03','$A','${C}03','Asked for',null,'scheduled','requested',zt('$MON','14:00'),zt('$MON','15:00'),'${S}01','{\"source\": \"ai_call\"}',null,null,null,null,null,null),
  ('${P}04','$A','${C}01','Canceled one',null,'cancelled','confirmed',zt('$MON','15:00'),zt('$MON','16:00'),'${S}01','{}',null,null,null,null,null,null),
  ('${P}05','$A','${C}01','Held',null,'scheduled','tentative',zt('$MON','16:00'),zt('$MON','17:00'),'${S}01','{}',null,null,null,null,now() + interval '1 hour',null),
  ('${P}06','$A','${C}01','Hold ran out',null,'scheduled','tentative',zt('$MON','17:00'),zt('$MON','18:00'),'${S}01','{}',null,null,null,null,now() - interval '1 hour',null),
  ('${P}07','$A',null,'Planned visit',null,'scheduled','tentative',zt(date '$MON' + 1,'09:00'),zt(date '$MON' + 1,'10:00'),'${S}01','{\"planned\": true}',null,null,null,null,null,null),
  ('${P}08','$A','${C}01','Missed',null,'no_show','confirmed',zt(date '$MON' + 1,'11:00'),zt(date '$MON' + 1,'12:00'),'${S}01','{}',null,null,null,null,null,null),
  ('${P}09','$A','${C}01','With a crew',null,'confirmed','confirmed',zt(date '$MON' + 1,'14:00'),zt(date '$MON' + 1,'15:00'),'${S}01','{}',null,null,null,null,null,'{${S}02}'),
  ('${P}10','$A','${C}02','Nobody yet',null,'confirmed','confirmed',zt(date '$MON' + 1,'15:00'),zt(date '$MON' + 1,'16:00'),null,'{}',null,null,null,null,null,null),
  ('${P}19','$B','${C}09','Theirs',null,'confirmed','confirmed',zt('$MON','09:00'),zt('$MON','10:00'),'${S}09','{}',null,null,null,null,null,null);
insert into public.blocked_times (id, business_id, title, reason, start_time, end_time, staff_id, resource_id, source, connection_id) values
  ('${X}21','$A','Lunch break',null,zt('$MON','12:00'),zt('$MON','13:00'),'${S}01',null,null,null), ('${X}22','$A','Busy (Google Calendar)','Busy in the business calendar',zt(date '$MON' + 2,'09:00'),zt(date '$MON' + 2,'11:00'),null,null,'google','${X}01'),
  ('${X}23','$A','Repair',null,zt(date '$MON' + 2,'13:00'),zt(date '$MON' + 2,'18:00'),null,'${X}11',null,null)" > "$T/fx" 2>&1; grep -m1 ERROR "$T/fx" && bad "fixtures"

code() { sed -nE 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Z_]+(:[a-z_]+)?|permission denied|function [a-z_.]+|relation "[a-z_.]+"|column "[a-z_]+").*/\2/p' | head -1; }
said() { local o; o=$(cat); [[ "$o" == *ERROR* ]] && code <<< "$o" || echo "$o"; }
a() { asq "$U$1" "$2;" "${3:-}" | said; }
range() { a "$1" "select $2 from (select public.zella_calendar_range('$A', '$MON', date '$MON' + ${3:-0}${4:+, '$4'}) j) x"; }
ids() { range "$1" "coalesce((select string_agg(right(b ->> 'id', 2), ' ' order by n) from jsonb_array_elements(j -> 'bookings') with ordinality y(b, n)), '')" "${2:-0}" "${3:-}"; }

# 1. the days on screen
is "the day's bookings in order: a request, a hold and a canceled one too, not a hold that ran out" "$(ids 05)" "01 02 03 04 05"
is "two days, and one person's (with a crew they are on)" "$(ids 05 1) / $(ids 05 1 "${S}02")" "01 02 03 04 05 07 08 09 10 / 02 09"
b() { range 05 "(select ${2:-b ->> '$3'} from jsonb_array_elements(j -> 'bookings') b where right(b ->> 'id', 2) = '$1')" 1; }
is "what a booking says" "$(b 01 "concat_ws('|', b ->> 'first_name', b ->> 'title', b ->> 'appointment_type', b ->> 'status', b ->> 'booking_state', b ->> 'location', b ->> 'by_ai', b ->> 'repeats', b ->> 'synced', b ->> 'conflict', b ->> 'planned', b -> 'resources')")" 'Ana|Cut and color|Color|confirmed|confirmed|100 Example Street|true|true|true|false|false|["Chair 2"]'
is "one booked by the team over another; a planned visit" "$(b 02 "concat_ws('|', b ->> 'by_ai', b ->> 'conflict', b ->> 'synced', b ->> 'location')") $(b 07 "concat_ws('|', b ->> 'planned', b ->> 'booking_state', b ->> 'customer_id')")" "false|true|false true|tentative"
is "no phone number or email in any answer, not even one typed as a name or a title" "$( (range 05 "j" 3; a 05 "select public.zella_calendar_waiting('$A')"; a 05 "select public.zella_calendar_days('$A', '$MON', date '$MON' + 6)") | grep -cE '555.?010|@example' ) $(b 03 "concat_ws('|', b ->> 'first_name', b ->> 'company_name')")" "0 Acme Test Company"
# words the team typed anywhere else on the page: a closure's label, a chair's name, a place (review of #1005). An address stays whole, its ZIP code too
typed() { q "begin; set local session_replication_role = replica; $1; $(as "${U}05") $2; rollback" | tail -1; }
RANGE="public.zella_calendar_range('$A', '$MON', date '$MON' + 6)"; TOLD="call (212) 555-0190 or 212-555-0191 or x.y@example.com"
is "a closure's label, in the days and in how full they are" "$(typed "update public.business_closures set label = 'Closed, $TOLD' where business_id = '$A'" "select ($RANGE -> 'days')::text ~ '555|@' or public.zella_calendar_days('$A', '$MON', date '$MON' + 6)::text ~ '555|@' or ($RANGE -> 'days')::text !~ 'Closed, call or or'")" f
is "a chair's name" "$(typed "update public.resources set name = 'Chair 2, $TOLD' where business_id = '$A'" "select string_agg(b ->> 'resources', '') from jsonb_array_elements($RANGE -> 'bookings') b where b ->> 'resources' <> '[]'")" '["Chair 2, call or or"]'
place() { typed "update public.appointments set location = $1 where id = '${P}01'" "select b ->> 'location' from jsonb_array_elements($RANGE -> 'bookings') b where b ->> 'id' = '${P}01'"; }
is "a place: no number, no email; the address whole" "$(place "'100 Example Street, Springfield, IL 62704-1234, $TOLD'")" "100 Example Street, Springfield, IL 62704-1234, call or or"
is "an address of digits stays, a number written any usual way doesn't" "$(place "'Suite 400 62704-1234'") / $(place "'Gate +1 212.555.0190'") / $(place "'Gate +44 20 7946 0018'") / $(place "'2125550190'")" "Suite 400 62704-1234 / Gate / Gate / 100 Example Street"
is "a number written loosely goes too; a loose address doesn't" "$(place "'Gate 212 - 555 - 0190'") / $(place "'Gate +1  (212)  555 - 0190'") / $(place "'Unit 12 - 340 Main, IL  62704 - 1234'")" "Gate / Gate / Unit 12 - 340 Main, IL 62704 - 1234"
is "and never more than 200 letters" "$(place "repeat('a', 500)" | tr -d '\n' | wc -c)" 200
is "the customer's own address, when the booking names no place" "$(typed "update public.customers set address = '5 Test Road, 212-555-0190' where id = '${C}01'; update public.appointments set location = ' ' where id = '${P}01'" "select b ->> 'location' from jsonb_array_elements($RANGE -> 'bookings') b where b ->> 'id' = '${P}01'")" "5 Test Road,"
is "an email typed as a title, a note or a block's reason" "$(typed "update public.appointments set title = 'Cut x.y@example.com' where business_id = '$A'; update public.blocked_times set reason = 'Ask x.y@example.com' where business_id = '$A'; update public.waitlist_entries set notes = 'x.y@example.com' where business_id = '$A'" "select ($RANGE)::text ~ '@' or public.zella_calendar_waiting('$A')::text ~ '@'")" f
days() { a "${2:-05}" "select string_agg(concat_ws(' ', case when d ->> 'closed' = 'true' then 'closed' end, d ->> 'opens', d ->> 'closes', d ->> 'label'), ', ' order by d ->> 'day') from jsonb_array_elements(public.zella_calendar_range('$1', '$MON', date '$MON' + 6) -> 'days') d"; }
is "each day's hours: a closure, special hours, someone who starts before opening, a closed Sunday" "$(days "$A")" "09:00 18:00, 08:00 18:00, 09:00 18:00, closed Staff training, 10:00 13:00 Short day, 09:00 18:00, closed"
is "blocked times, and which calendar a busy time came from" "$(range 05 "(select string_agg(concat_ws('|', y ->> 'title', y ->> 'from_calendar', case when y ->> 'staff_id' is not null then 'person' when y ->> 'resource_id' is not null then 'resource' end), ', ' order by n) from jsonb_array_elements(j -> 'blocks') with ordinality z(y, n))" 2)" "Lunch break|person, Busy (Google Calendar)|google, Repair|resource"
is "one person's: not another's lunch" "$(range 05 "jsonb_array_length(j -> 'blocks')" 2 "${S}02")" 2
is "connected calendars, without whose account; booking over another only where the owner allows it" "$(range 05 "(j ->> 'calendars') || (j ->> 'book_anyway') || (j ->> 'time_zone') || (j ->> 'more')") $(q "insert into public.business_book_anyway (business_id, reason, enabled_by) values ('$A', 'A test reason', '${U}01')" > /dev/null; range 05 "j ->> 'book_anyway'"; q "delete from public.business_book_anyway" > /dev/null)" '["google"]falseAmerica/New_Yorkfalse true'
is "a range it doesn't take" "$(range 05 j 14) $(a 05 "select public.zella_calendar_range('$A', '$MON', date '$MON' - 1)") $(a 05 "select public.zella_calendar_range('$A', null, '$MON')") $(a 05 "select public.zella_calendar_days('$A', '$MON', date '$MON' + 42)") $(a 05 "select public.zella_calendar_openings('$A', null)")" "BAD_RANGE BAD_RANGE BAD_RANGE BAD_RANGE BAD_RANGE"

# 2. how full
full() { a 05 "select string_agg(concat_ws('/', d ->> 'booked', coalesce(d ->> 'full', '-'), case when d ->> 'closed' = 'true' then 'closed' end), ' ' order by d ->> 'day') from jsonb_array_elements(public.zella_calendar_days('$1', ${3:-"'$MON'"}, ${3:-"date '$MON'"} + ${4:-6}${2:+, '$2'})) d"; }
# Monday: Maya 9 to 6 less lunch (8 h), Theo 10 to 4 less his break (5 h): 13 h; booked 1.5 + 1 + 1 (the hold) = 3.5 h: 27%. Tuesday: 9 h + 4 h; 1 + 1 + 1 = 3 h: 23%
is "booked and how full; requests, canceled, no shows and a hold that ran out don't count" "$(full "$A")" "3/27 3/23 0/0 0/-/closed 0/0 0/0 0/-/closed"
is "one person: Theo" "$(full "$A" "${S}02" '' 1)" "1/20 1/25"
is "six weeks is the most, one row a day" "$(a 05 "select jsonb_array_length(public.zella_calendar_days('$A', '$MON', date '$MON' + 41))")" 42

# 3. open times are what booking accepts
opens() { a "${3:-05}" "select coalesce(string_agg(case o ->> 'staff_id' when '${S}01' then 'M' when '${S}02' then 'T' else coalesce(right(o ->> 'table_id', 2), '-') end || to_char((o ->> 'start')::timestamptz at time zone 'America/New_York', 'HH24:MI') || '-' || to_char((o ->> 'end')::timestamptz at time zone 'America/New_York', 'HH24:MI'), ' ' order by n), '') from jsonb_array_elements(public.zella_calendar_openings('$1', date '$MON' + $2)) with ordinality z(o, n)"; }
is "Monday's, each person's, in order" "$(opens "$A" 0)" "M10:30-12:00 M13:00-16:00 M17:00-18:00 T10:00-11:00 T13:00-16:00"
is "Tuesday's: a person on another booking's crew isn't free; nor a planned visit's time" "$(opens "$A" 1)" "M10:00-14:00 M15:00-18:00 T08:00-12:00"
is "a business block takes everyone, a resource's block no one" "$(opens "$A" 2)" "M11:00-18:00"
is "closed, special hours, a past day" "$(opens "$A" 3)/$(opens "$A" 4)/$(opens "$A" -30)" "/M10:00-13:00/"
q "insert into public.ai_agent_configs (agent_id, business_id, appointment_rules) select id, business_id, '{\"buffer_minutes\": 10}' from public.ai_agents where business_id = '$A' and is_default on conflict do nothing" > /dev/null
q "set session_replication_role = replica; insert into public.ai_agents (id, business_id, name, is_default, agent_type) select gen_random_uuid(), b, 'R', true, 'receptionist' from unnest(array['$A', '$N4']::uuid[]) b where not exists (select 1 from public.ai_agents x where x.business_id = b and x.is_default);
   insert into public.ai_agent_configs (agent_id, business_id) select a.id, a.business_id from public.ai_agents a where a.business_id in ('$A', '$N4') and a.is_default and not exists (select 1 from public.ai_agent_configs c where c.agent_id = a.id)" | grep ERROR
gap() { q "set session_replication_role = replica; update public.ai_agent_configs c set appointment_rules = jsonb_build_object('buffer_minutes', $2) from public.ai_agents a where a.id = c.agent_id and a.business_id = '$1'" > /dev/null; }
gap "$A" 10; is "with ten minutes kept between bookings, from the next quarter hour" "$(opens "$A" 0)" "M10:45-12:00 M13:00-15:50 M17:15-18:00 T10:00-10:50 T13:00-16:00"; gap "$A" 0
bk() { a 04 "select public.zella_book_appointment('$A', '${C}02', 'Haircut', zt(date '$MON' + $1, '$2'), $3, '$4') is not null"; }
is "one shown is booked from end to end, and is gone; the same again is refused" "$(bk 0 10:30 90 "${S}01") $(opens "$A" 0) $(bk 0 10:30 30 "${S}01")" "t M13:00-16:00 M17:00-18:00 T10:00-11:00 T13:00-16:00 SLOT_TAKEN"
is "one the crew's booking takes is refused by booking too" "$(q "update public.staff_members set working_hours = '{}' where id = '${S}02'" > /dev/null; opens "$A" 1 | grep -o 'T.*') $(bk 1 14:00 30 "${S}02")" "T09:00-14:00 T15:00-18:00 SLOT_TAKEN"

# the comparison: every start of five minutes, two lengths, over days that hold a clock change, made up bookings and blocks
q "set session_replication_role = replica;
insert into public.business_hours (business_id, weekday, opens, closes) select '$N1'::uuid, d, '18:00'::time, '02:00'::time from generate_series(0, 6) d where d <> 2 union all select '$N1', 5, '11:00', '14:00';
insert into public.business_hours (business_id, weekday, opens, closes) select '$N2', d, '00:00', '23:59' from generate_series(0, 6) d;
insert into public.business_hours (business_id, weekday, opens, closes) select '$N4', d, '08:30', '17:15' from generate_series(1, 5) d;
insert into public.staff_members (id, business_id, name, is_active, working_hours) values ('${S}31','$N3','A',true,'{}'), ('${S}32','$N3','B',true,'{\"sat\": {\"on\": true, \"start\": \"06:20\", \"end\": \"23:59\", \"break_start\": \"12:10\", \"break_end\": \"12:55\"}, \"sun\": {\"on\": true}}'),
  ('${S}41','$N4','C',true,'{}'), ('${S}42','$N4','D',true,'{\"sat\": {\"on\": true, \"start\": \"00:00\", \"end\": \"23:30\"}, \"sun\": {\"on\": true, \"start\": \"00:00\", \"end\": \"23:59\", \"break_start\": \"01:30\", \"break_end\": \"03:15\"}, \"mon\": {\"on\": true, \"start\": \"07:00\", \"end\": \"19:00\"}}');
insert into public.business_closures (business_id, starts_on, ends_on, label, opens, closes) select b, d, d, 'x', o, c from (values ('$N1'::uuid, date '2027-03-12', time '19:00', time '23:30'), ('$N2', date '2027-04-05', null, null), ('$N3', date '2027-03-13', time '08:00', time '15:00'), ('$N4', date '2027-03-15', time '09:15', time '16:00'), ('$N4', date '2027-03-15', time '10:00', time '18:00')) v(b, d, o, c)" | grep ERROR && bad "comparison fixtures"
q "set session_replication_role = replica; select setseed(0.42);
insert into public.appointments (business_id, title, status, booking_state, start_time, end_time, staff_id, hold_expires_at)
 select b.id, 'x', (array['scheduled', 'confirmed', 'completed', 'cancelled', 'no_show'])[1 + n % 5], (array['confirmed', 'confirmed', 'tentative', 'requested'])[1 + (n / 5) % 4], s, s + make_interval(mins => 15 + 5 * (n % 20)),
        (select m.id from public.staff_members m where m.business_id = b.id order by md5(m.id::text || n) limit 1), case when n % 3 = 0 then now() - interval '1 hour' when n % 3 = 1 then now() + interval '90 days' end
   from (values ('$N1'::uuid, timestamptz '2027-03-11 00:00+00'), ('$N2', timestamptz '2027-04-02 00:00+00'), ('$N3', timestamptz '2027-03-11 00:00+00'), ('$N4', timestamptz '2027-03-11 00:00+00')) b(id, d)
   cross join generate_series(1, 120) n cross join lateral (select b.d + floor(random() * 1400) * interval '5 minutes' s where n > 0) t;
insert into public.blocked_times (business_id, title, start_time, end_time, staff_id, resource_id)
 select b.id, 'x', s, s + make_interval(mins => 20 + 25 * (n % 4)), case when n % 3 = 0 then (select m.id from public.staff_members m where m.business_id = b.id order by md5(m.id::text || n) limit 1) end, case when n % 3 = 1 then '${X}11'::uuid end
   from (values ('$N1'::uuid, timestamptz '2027-03-11 00:00+00'), ('$N2', timestamptz '2027-04-02 00:00+00'), ('$N3', timestamptz '2027-03-11 00:00+00'), ('$N4', timestamptz '2027-03-11 00:00+00')) b(id, d)
   cross join generate_series(1, 18) n cross join lateral (select b.d + floor(random() * 1400) * interval '5 minutes' s where n > 0) t" | grep ERROR && bad "comparison bookings"
gap "$N4" 25
same() { q "with f as materialized (select staff_id, range_agg(free) r from public.zella_calendar_free('$1', array(select date '$2' + i from generate_series(0, 5) i)) group by 1),
  who as (select id from public.staff_members where business_id = '$1' and is_active union all select null where not exists (select 1 from public.staff_members where business_id = '$1' and is_active)),
  span as (select (date '$2' + 1)::timestamp at time zone b.timezone a, (date '$2' + 5)::timestamp at time zone b.timezone z from public.businesses b where b.id = '$1'),
  t as (select g t from span cross join lateral generate_series(a, z - interval '5 minutes', interval '5 minutes') g), len as (select unnest(array[30, 85]) m),
  theirs as materialized (select w.id, l.m, x.slot_start t from who w cross join len l cross join span cross join lateral generate_series(a, z - interval '5 minutes', interval '4 hours') g
      cross join lateral public.zella_available_slots('$1', g, least(g + interval '3 hours 55 minutes', z - interval '5 minutes'), l.m, w.id, 5, 50, null) x),
  mine as (select w.id, l.m, t.t from who w cross join len l cross join t join f on f.staff_id is not distinct from w.id where f.r @> tstzrange(t.t, t.t + make_interval(mins => l.m)))
 select (select count(*) > 200 from theirs) || ' ' || (select count(*) from (table theirs except table mine) x) || ' missing ' || (select count(*) from (table mine except table theirs) x) || ' extra'"; }
is "past midnight, two spans a day, no staff, the clock goes forward" "$(same "$N1" 2027-03-11)" "true 0 missing 0 extra"
is "open day and night where the clock goes back half an hour" "$(same "$N2" 2027-04-01)" "true 0 missing 0 extra"
is "no hours written, half an hour off the hour, a person's own hours and break" "$(same "$N3" 2027-03-11)" "true 0 missing 0 extra"
is "a gap of 25 minutes, two closures on one day, a break over the hour the clock skips" "$(same "$N4" 2027-03-11)" "true 0 missing 0 extra"
# zella_available_slots compares a break by the wall clock, so in the hour that comes twice it offers 13 starts that run over D's break at night; an
# opening leaves them out. Never one more than booking takes.
is "and over the hour that comes twice" "$(same "$N4" 2027-11-04) $(same "$N1" 2027-11-04)" "true 13 missing 0 extra true 0 missing 0 extra"
is "hours past midnight say so" "$(q "select string_agg(day || ' ' || closed || ' ' || coalesce(opens, 0) || ' ' || coalesce(closes, 0), ', ' order by day) from public.zella_calendar_hours('$N1', array[date '2027-03-15', date '2027-03-16'])")" "2027-03-15 false 1080 1560, 2027-03-16 true 0 0"

# 4. tables
q "set session_replication_role = replica; insert into public.business_capabilities (business_id, capability, enabled) values ('$R', 'tables', true), ('$R', 'waitlist', true) on conflict (business_id, capability) do update set enabled = true;
insert into public.restaurant_tables (id, business_id, name, section, min_party, max_party, active, position) values ('${X}31','$R','Table 1','Window',1,2,true,1), ('${X}32','$R','Table 2','Main',2,6,true,2), ('${X}33','$R','Old','Main',1,2,false,3);
insert into public.appointments (id, business_id, customer_id, title, status, booking_state, start_time, end_time, party_size, table_ids) values ('${P}21','$R','${C}11','Dinner','confirmed','confirmed',zt(date '$MON' + 1,'18:00'),zt(date '$MON' + 1,'19:30'),2,'{${X}31}');
insert into public.table_blocks (business_id, table_id, starts_at, ends_at, reason) values ('$R','${X}32',zt(date '$MON' + 1,'17:00'),zt(date '$MON' + 1,'18:00'),'Setup')" | grep ERROR && bad "tables"
is "tables: each one's own open times, its bookings and blocks taken out; closed Monday" "$(opens "$R" 1 01)/$(opens "$R" 0 01)" "3117:00-18:00 3119:30-23:00 3218:00-23:00/"
is "its block shows by table; the day's guests and how full (1.5 of 12 table hours)" "$(a 01 "select (j #>> '{blocks,0,title}') || right(j #>> '{blocks,0,table_id}', 2) || (j #> '{bookings,0,table_ids}') from (select public.zella_calendar_range('$R', date '$MON' + 1, date '$MON' + 1) j) x") $(a 01 "select (j #>> '{0,booked}') || ' ' || (j #>> '{0,guests}') || ' ' || (j #>> '{0,full}') from (select public.zella_calendar_days('$R', date '$MON' + 1, date '$MON' + 1) j) x")" "Setup32[\"${X}31\"] 1 2 13"
is "a party is booked at a table shown open; the time is gone" "$(a 01 "select public.zella_book_appointment('$R', '${C}11', 'Dinner', zt(date '$MON' + 1, '18:00'), 90, null, 5) is not null") $(opens "$R" 1 01)" "t 3117:00-18:00 3119:30-23:00 3219:30-23:00"

# 5. what waits
q "set session_replication_role = replica; update public.appointments set status = 'cancelled' where business_id = '$A' and title = 'Haircut';
insert into public.appointments (id, business_id, customer_id, title, status, booking_state, start_time, end_time, staff_id, metadata, created_at) values ('${P}31','$A','${C}02','Taken time','scheduled','requested',zt('$MON','09:30'),zt('$MON','10:00'),'${S}01','{\"source\": \"zella\"}',now() - interval '1 day'),
  ('${P}32','$A','${C}02','Anyone','scheduled','requested',zt('$MON','09:15'),zt('$MON','10:15'),null,'{}',now()), ('${P}33','$A','${C}02','Already past','scheduled','requested',now() - interval '2 days',now() - interval '47 hours',null,'{}',now()), ('${P}34','$A','${C}02','Withdrawn','cancelled','requested',zt('$MON','09:15'),zt('$MON','10:15'),null,'{}',now());
insert into public.callbacks (business_id, customer_id, appointment_id, reason, status, contact_number, created_by) values ('$A','${C}02','${P}31','appointment_request','scheduled','+12125550102','ai');
insert into public.waitlist_entries (id, business_id, customer_id, title, duration_minutes, earliest_at, latest_at, staff_id, notes, status, created_at) values
  ('${W}01','$A','${C}06','Haircut',60,zt('$MON','00:00'),zt('$MON','23:00'),'${S}02','Mornings, or call 212-555-0102','waiting',now() - interval '3 days'), ('${W}02','$A','${C}01','Color',120,zt(date '$MON' + 3,'00:00'),zt(date '$MON' + 3,'23:00'),null,null,'waiting',now() - interval '2 days'),
  ('${W}03','$A','${C}04','Quiet',30,zt('$MON','00:00'),null,null,null,'waiting',now() - interval '1 day'), ('${W}04','$A','${C}05','No phone',30,zt('$MON','00:00'),null,null,null,'waiting',now() - interval '20 hours'),
  ('${W}05','$A','${C}01','Offered',30,zt('$MON','00:00'),null,null,null,'offered',now() - interval '19 hours'), ('${W}06','$A','${C}01','Done',30,null,null,null,null,'booked',now()), ('${W}09','$B','${C}09','Theirs',30,null,null,null,null,'waiting',now())" > "$T/fx" 2>&1; grep -m1 ERROR "$T/fx" && bad "waiting fixtures"
req() { a "${2:-04}" "select string_agg($1, ', ' order by n) from jsonb_array_elements(public.zella_calendar_waiting('$A') #> '{requests,rows}') with ordinality z(r, n)"; }
wl() { a "${2:-04}" "select string_agg($1, ', ' order by n) from jsonb_array_elements(public.zella_calendar_waiting('$A') #> '{waitlist,rows}') with ordinality z(w, n)"; }
is "requests, the soonest first, one already past last: can it be booked as asked?" "$(req "right(r ->> 'id', 2) || ' ' || (r ->> 'open') || ' ' || (r ->> 'minutes') || coalesce(' ' || (r ->> 'how'), '') || case when r ->> 'by_ai' = 'true' then ' ai' else '' end || coalesce(' ' || (r ->> 'staff_name'), '')")" "32 true 60, 31 false 30 ai Maya Example, 03 true 60 call ai Maya Example, 33 false 60"
is "what says open is approved, what doesn't is refused" "$(a 04 "select public.zella_confirm_requested_appointment('${P}03', zt('$MON','14:00'), 60, '${S}01') is not null") $(a 04 "select public.zella_confirm_requested_appointment('${P}31', zt('$MON','09:30'), 30, '${S}01')")" "t SLOT_TAKEN"
OFF="select w is null from public.zella_waitlist_offer('${W}01', zt('$MON','15:00')) w"
is "nobody offers while the business has offers switched off" "$(wl "right(w ->> 'id', 2) || ' ' || (w ->> 'can_offer')") $(a 04 "$OFF")" "01 false, 02 false, 03 false, 04 false, 05 false OFFERS_OFF"
q "set session_replication_role = replica; delete from public.automations where business_id = '$A' and trigger_type = 'waitlist_offer'; insert into public.automations (business_id, name, trigger_type, trigger_config, actions, status) values ('$A','Waitlist offer','waitlist_offer','{\"channel\": \"sms\", \"offer_minutes\": 45, \"offers\": 1}','[]','active')" > "$T/fx" 2>&1; grep -m1 ERROR "$T/fx" && bad "automation"
is "the first time that fits each: their person, their length, their days; who can be offered it" "$(wl "right(w ->> 'id', 2) || ' ' || coalesce(to_char((w #>> '{fits,start}')::timestamptz at time zone 'America/New_York', 'Dy HH24:MI') || ' ' || (w #>> '{fits,staff_name}'), 'none') || ' ' || (w ->> 'can_offer')")" "01 Mon 09:00 Theo Example true, 02 none false, 03 Mon 09:00 Theo Example false, 04 Mon 09:00 Theo Example false, 05 Mon 09:00 Theo Example false"
is "a viewer sees them and offers nothing" "$(wl "w ->> 'can_offer'" 05) $(a 05 "$OFF")" "false, false, false, false, false NOT_ALLOWED"
is "the counts are the whole number, the rows the first fifty" "$(q "begin; set local session_replication_role = replica; insert into public.appointments (business_id, title, status, booking_state, start_time, end_time) select '$A', 'x', 'scheduled', 'requested', zt('$MON', '10:00'), zt('$MON', '11:00') from generate_series(1, 60); insert into public.waitlist_entries (business_id, customer_id, title, duration_minutes, status) select '$A', '${C}01', 't' || n, 30, 'waiting' from generate_series(1, 60) n; $(as "${U}05") select concat_ws(' ', j #>> '{requests,n}', jsonb_array_length(j #> '{requests,rows}'), j #>> '{waitlist,n}', jsonb_array_length(j #> '{waitlist,rows}')) from (select public.zella_calendar_waiting('$A') j) x; rollback" | tail -1)" "63 50 65 50"

# 6. offering a time
offer() { a "${3:-04}" "select w ${4:-is not null} from public.zella_waitlist_offer('$W$1', $2) w"; }
is "every refusal in its own word" "$(offer 03 "zt('$MON','15:00')") $(offer 04 "zt('$MON','15:00')") $(offer 05 "zt('$MON','15:00')") $(offer 06 "zt('$MON','15:00')") $(offer 01 "now() - interval '1 hour'" | sed 's/BAD_TIME/TOO_LATE/') $(offer 01 "zt('$MON','15:02')") $(offer 01 "zt(date '$MON' + 1,'15:00')") $(offer 01 "zt('$MON','15:00'), '${S}01'") $(offer 01 "zt('$MON','11:00')") $(offer 09 "zt('$MON','15:00')")" "NOT_REACHABLE NOT_REACHABLE NOT_WAITING NOT_WAITING TOO_LATE BAD_TIME NOT_ASKED_FOR NOT_ASKED_FOR SLOT_TAKEN NOT_ALLOWED"
is "a time before anyone may be written to" "$(q "begin; set local session_replication_role = replica; update public.business_hours set opens = '00:00', closes = '23:59' where business_id = '$A'; delete from public.business_closures where business_id = '$A'; create or replace function public.zella_contact_window(p_class text, p_business uuid, p_customer uuid, p_at timestamptz, p_location uuid default null, p_start time default null, p_end time default null) returns timestamptz language sql stable as 'select now() + interval ''90 days'''; $(as "${U}04") select public.zella_waitlist_offer('${W}01', zt('$MON','15:00'))" | code)" TOO_LATE
q "set session_replication_role = replica; insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts, entity_ref, status) values ('$A','${C}06','waitlist_offer','sms',now(),1,'${W}01','pending')" > /dev/null
(q "begin; $(as "${U}04") select public.zella_waitlist_offer('${W}01', zt('$MON','15:00')) is not null; select pg_sleep(1.5); commit" > "$T/o1") & h=$!; sleep 0.5; O2=$(offer 01 "zt('$MON','14:00')" 03); wait $h
is "two people offer the same one at the same moment: one does" "$(grep -c '^t$' "$T/o1") $O2" "1 NOT_WAITING"
is "the entry, 45 minutes to answer, one text and the earlier one withdrawn" "$(q "select status || ' ' || to_char(offered_start at time zone 'America/New_York', 'Dy HH24:MI') || ' ' || right(offered_staff_id::text, 2) || ' ' || (select count(*) from public.followup_tasks f where f.entity_ref = e.id and f.status = 'pending' and f.due_at + interval '45 minutes' = e.offer_expires_at) || ' ' || (select count(*) from public.followup_tasks f where f.entity_ref = e.id and f.outcome = 'offer_replaced') from public.waitlist_entries e where id = '${W}01'")" "offered Mon 15:00 02 1 1"
is "nothing is reserved; a yes books it" "$(opens "$A" 0 | grep -c 'T12:00-18:00') $(q "select public.zella_accept_waitlist_offer('${W}01') is not null") $(opens "$A" 0 | grep -o 'T.*')" "1 t T09:00-11:00 T12:00-15:00 T16:00-18:00"
is "with tables, offers are the Tables page's" "$(q "set session_replication_role = replica; insert into public.waitlist_entries (id, business_id, customer_id, title, duration_minutes, party_size, status) values ('${W}11','$R','${C}11','Dinner',90,2,'waiting'); insert into public.automations (business_id, name, trigger_type, trigger_config, actions, status) values ('$R','Waitlist offer','waitlist_offer','{}','[]','active')" | grep ERROR; a 01 "select public.zella_waitlist_offer('${W}11', zt(date '$MON' + 1,'21:00'))") $(a 01 "select concat_ws(' ', w ->> 'can_offer', w #>> '{fits,start}' is not null) from jsonb_array_elements(public.zella_calendar_waiting('$R') #> '{waitlist,rows}') w")" "OFFERS_OFF false t"
q "update public.waitlist_entries set status = 'waiting' where id = '${W}05'" > /dev/null
is "a business without a waitlist, and one that is suspended" "$(q "begin; insert into public.business_capabilities (business_id, capability, enabled) values ('$A', 'waitlist', false) on conflict (business_id, capability) do update set enabled = false; $(as "${U}04") select public.zella_waitlist_offer('${W}05', zt('$MON','17:00'))" | code) $(q "begin; set local session_replication_role = replica; update public.businesses set suspended_at = now() where id = '$A'; $(as "${U}04") select public.zella_waitlist_offer('${W}05', zt('$MON','17:00'))" | code)" "CAPABILITY_OFF:waitlist OFFERS_OFF"
NOTE=$(q "select pg_get_functiondef(oid) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_payment_stop_note'")
q "$(q "select 'create or replace function public.zella_payment_stop_note(' || pg_get_function_arguments(oid) || ') returns ' || pg_get_function_result(oid) || ' language sql as ''select jsonb_build_object(''''enforced'''', true)''' from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_payment_stop_note'")" > /dev/null
is "a business whose payment stopped offers nothing and still reads" "$(offer 05 "zt('$MON','17:00')") $(ids 04 | wc -w)" "PAYMENT_REQUIRED 10"; q "$NOTE" > /dev/null

# 7. nobody else
all() { for f in "range('$A', '$MON', '$MON')" "days('$A', '$MON', '$MON')" "openings('$A', '$MON')" "waiting('$A')"; do a "$1" "select public.zella_calendar_$f is not null" "${2:-}"; done; }
is "every member reads" "$( (all 01; all 03; all 04; all 05; all 07) | sort | uniq -c | tr -s ' ')" " 20 t"
is "another business's owner, someone who left, a stranger" "$( (all 09; all 10; all 08) | sort | uniq -c | tr -s ' ')" " 12 NOT_A_MEMBER"
is "signed out, and the server key" "$(for r in anon service_role; do for f in "range('$A', '$MON', '$MON')" "waiting('$A')"; do q "begin; set local role $r; select public.zella_calendar_$f" | code; done; done | sort | uniq -c | tr -s ' ')" " 4 permission denied"
is "what they share with each other is nobody's to call" "$(a 01 "select * from public.zella_calendar_free('$A', array[date '$MON'])") $(a 01 "select * from public.zella_calendar_work('$A', array[date '$MON'])") $(a 01 "select * from public.zella_calendar_hours('$A', array[date '$MON'])")" "permission denied permission denied permission denied"
q "insert into auth.mfa_factors (id, user_id, factor_type, status, created_at, updated_at) values (gen_random_uuid(), '${U}01', 'totp', 'verified', now(), now())" | grep ERROR
aal1() { q "begin; $(as "${U}01" aal1) select public.$1" | code; }
is "a member with a second step who hasn't done it" "$( (for f in "zella_calendar_range('$A', '$MON', '$MON')" "zella_calendar_days('$A', '$MON', '$MON')" "zella_calendar_openings('$A', '$MON')" "zella_calendar_waiting('$A')" "zella_waitlist_offer('${W}05', now())"; do aal1 "$f"; done) | sort | uniq -c | tr -s ' ')" " 5 MFA_REQUIRED"
is "asked for with another business's person: nothing" "$(ids 05 0 "${S}09")" ""

# 8. quick with 200,000 bookings (made up; milliseconds on this machine, generous so a busy one passes)
[ "${SCALE:-1}" = 0 ] || [ "${BEFORE:-0}" = 1 ] || {
  "${PD[@]}" -f "$HERE/scale.sql" > "$T/scale" 2>&1 || bad "scale: $(grep -m1 ERROR "$T/scale")"; G=6c900000-0000-4000-8000-0000000000e1
  took() { local t; t=$("${PD[@]}" -c "select set_config('request.jwt.claims', '{\"sub\":\"6c900000-0000-4000-8000-0000000001e1\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', false)" -c "set role authenticated" -c '\o /dev/null' -c "select $1" -c '\timing on' -c "select $1" 2>&1 | sed -nE 's/^Time: ([0-9]+).*/\1/p'); echo "$1 ${t:-error}" >> "$T/times"; [ -n "$t" ] && [ "$t" -lt "$2" ] && echo ok || echo "$1 took ${t:-an error}"; }
  is "every read" "$(for x in "range('$G', current_date, current_date + 6)" "range('$G', current_date + 1, current_date + 1)" "days('$G', current_date - 20, current_date + 21)" "openings('$G', current_date + 1)" "waiting('$G')"; do took "public.zella_calendar_$x" 1500; done | sort -u)" ok
  echo "  ms: $(sed -E 's/public.zella_calendar_([a-z]+).* ([0-9a-z]+)$/\1 \2/' "$T/times" | tr '\n' ' ')"
  is "more than 1,500 says so" "$(q "begin; select set_config('request.jwt.claims', '{\"sub\":\"6c900000-0000-4000-8000-0000000001e1\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', true); set local role authenticated; select (j ->> 'more') || ' ' || jsonb_array_length(j -> 'bookings') from (select public.zella_calendar_range('$G', current_date - 13, current_date) j) x; commit" | tail -1)" "true 1500"; }

# 9. drift, a held table
(q "begin; lock table public.appointments in access exclusive mode; select pg_sleep(4); commit" > /dev/null) & h=$!; sleep 0.5; "${PD[@]}" -c "drop index if exists public.zz_none" > /dev/null 2>&1
[ "${BEFORE:-0}" = 1 ] || is "a table held by someone stops the file in two seconds, nothing changed" "$(s=$(date +%s); run "$RB" | grep -c 'lock timeout'; [ $(($(date +%s) - s)) -le 3 ] && echo quick)" "1
quick"; wait $h
pcy_drift "create or replace function public.zella_calendar_openings(p_business_id uuid, p_day date) returns jsonb language sql as 'select null::jsonb'"
pcy_end
