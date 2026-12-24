#!/usr/bin/env bash
# sql/zella_slot_seconds.sql: a time that is offered is never before the time asked from, whatever the second.
# On an ISOLATED copy of production now (tests/lib/pending_cycle.sh), never production. Made up data only (SEC-4). BEFORE=1 leaves the file
# out: the check marked "before" must then hold. The times asked from are given, so the result doesn't depend on when it runs.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zslotsec_$$}
export ZLIVE_BUSINESSES=1   # a business written as live goes live as a real one, with a fallback number (tests/lib/live_businesses.sql)
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_slot_seconds
A=6b900000-0000-4000-8000-0000000000a1
q "insert into public.businesses (id, name, timezone, onboarding_status) values ('$A', 'Open All Day', 'UTC', 'started');
   insert into public.business_hours (business_id, weekday, opens, closes) select '$A', d, '00:00', '23:59' from generate_series(0, 6) d" | grep ERROR && { bad setup; exit 1; }
DAY=$(q "select (now() at time zone 'UTC')::date + 2")
first() { q "select to_char(min(slot_start) at time zone 'UTC', 'HH24:MI:SS') from public.zella_available_slots('$A', '$DAY $1+00', '$DAY 20:00+00', 30, null, ${2:-30}, 5)"; }
# every second of an hour and a half, three step sizes: how many first offers are before the time asked from, and how many skip a time that was free
sweep() { q "select count(*) filter (where s.first < f.t) || ' early, ' || count(*) filter (where s.first >= f.t + make_interval(mins => m)) || ' late, ' || count(*) filter (where s.first is null) || ' none'
  from generate_series(timestamptz '$DAY 10:00+00', timestamptz '$DAY 11:29:59+00', interval '1 second') f(t), unnest(array[15, 30, 60]) m,
  lateral (select min(slot_start) first from public.zella_available_slots('$A', f.t, f.t + interval '3 hours', 30, null, m, 1)) s"; }
whole() { q "select md5(string_agg(f.t::text || m || s.slot_start::text, ',' order by f.t, m, s.slot_start)) from generate_series(timestamptz '$DAY 00:00+00', timestamptz '$DAY 23:59+00', interval '1 minute') f(t),
  unnest(array[15, 30, 60]) m, lateral (select slot_start from public.zella_available_slots('$A', f.t, f.t + interval '3 hours', 30, null, m, 5)) s"; }
is "before: at 10:30:20 the first time offered is 10:30:00, already gone" "$(first 10:30:20)" 10:30:00
W0=$(whole); [ ${#W0} = 32 ] && ok "the times for every whole minute of a day are read" || bad "whole minutes: $W0"
if [ "${BEFORE:-0}" = 1 ]; then echo "every second, before: $(sweep)"; pcy_end; exit; fi
pcy_cycle
is "at 10:30:20 the first time offered is 11:00" "$(first 10:30:20)" 11:00:00
is "at 10:30:00 exactly it is still 10:30" "$(first 10:30:00)" 10:30:00
is "at 10:00:01 it is 10:30, and a part of a second counts" "$(first 10:00:01) $(first 10:30:00.2)" "10:30:00 11:00:00"
is "at 10:59:59 it is 11:00" "$(first 10:59:59)" 11:00:00
is "every second of an hour and a half, steps of 15, 30 and 60 minutes: never early, never a free time skipped" "$(sweep)" "0 early, 0 late, 0 none"
is "a time asked from on a whole minute gives exactly the times it gave before, all day" "$(whole)" "$W0"
pcy_drift "create or replace function public.zella_available_slots(p_business_id uuid, p_from timestamptz default now(), p_to timestamptz default now() + interval '7 days', p_duration_minutes integer default 30, p_staff_id uuid default null, p_step_minutes integer default 30, p_limit integer default 12, p_ignore_appointment uuid default null) returns table(slot_start timestamptz, slot_end timestamptz, staff_id uuid, staff_name text) language sql stable security definer set search_path to 'public' as \$\$ select now(), now(), null::uuid, null::text \$\$"
pcy_end
