NAME = 'zella_date_cosmetics'
HEADER = r"""
-- Zella Voice: the small date and time zone fixes (date and time zone review of 2 Dec 2026, findings F21, F22, F23;
-- owner decisions AA20, AA21, AA27; DB-10, ARC-7). Before this file:
--   F21 appointments.timezone was copied at booking (default New York) and never followed the business when it moved
--       zone, and the "moved" notice (zella_appointment_moved_trg) reads that copy first;
--   F22 "Booked over another appointment by the team (2026-12-02 19:05 UTC)" was shown to staff; the trial_ended alert
--       was keyed on the UTC date;
--   F23 the 60 invitations a day limit restarted at UTC midnight (19:00 EST).
--
--   zella_appointment_timezone_trg (trigger zella_appointment_timezone, before insert on appointments and before an
--     update of start_time): a new or moved appointment carries its business's current zone (zella_subject_time_zone,
--     the one lookup), so the "moved" notice never reads a zone the business has left
--   zella_business_timezone_follow_trg (trigger zella_business_timezone_follow, after its time zone changes): the
--     business's appointments from now on carry the new zone; past ones keep the zone they happened in
--   zella_rate_limit_day(key, max, business): a limit per business day, from local midnight to local midnight (23 and
--     25 hour days exact); one counter per business day, whatever the zone: a zone change during the day keeps the
--     day's count. Its row is stamped two UTC days after the date, after that day has ended in every zone, so
--     zella_rate_limit's clean-up (rows a day old) keeps it until a day after
-- Replaced (each must be exactly the version of production plus sql/zella_business_clock.sql, or this file's; else
-- VERSION_MISMATCH and nothing changes, DB-3):
--   zella_appointment_conflict_guard   "(Dec 2, 2026 at 11:05 AM, Los Angeles time)"
--   zella_check_trials                 the trial_ended alert key is the business's date
--   zella_invite_staff, zella_resend_invitation   60 a day on the business's day (20 an hour unchanged)
-- Who: no grant changes; the new functions are server only (SEC-7). Needs sql/zella_ai_dates.sql. Safe to run twice.
-- No existing row is rewritten (DB-5). Verify: insert an appointment on an isolated copy; its timezone is the
-- business's. Needs the owner's approval before it is applied to production (NN-4).
-- Rollback: sql/rollback/zella_date_cosmetics_rollback.sql. Tests: tests/datetime/run.sh.
"""
NEEDS = [('public.zella_when_words(timestamptz,text,boolean)', 'sql/zella_ai_dates.sql')]
ADDED_SIGS = ['public.zella_appointment_timezone_trg()', 'public.zella_business_timezone_follow_trg()', 'public.zella_rate_limit_day(text,integer,uuid)']
ADDED = r"""
-- ---- F21: an appointment carries its business's current zone
create or replace function public.zella_appointment_timezone_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.start_time is not distinct from old.start_time then return new; end if;
  new.timezone := coalesce(public.zella_subject_time_zone(new.business_id, null), new.timezone);
  return new;
end $$;
drop trigger if exists zella_appointment_timezone on public.appointments;
create trigger zella_appointment_timezone before insert or update of start_time on public.appointments
  for each row execute function public.zella_appointment_timezone_trg();

create or replace function public.zella_business_timezone_follow_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_tz text := public.zella_subject_time_zone(new.id, null);
begin
  update public.appointments set timezone = v_tz
   where business_id = new.id and start_time >= now() and timezone is distinct from v_tz;
  return null;
end $$;
drop trigger if exists zella_business_timezone_follow on public.businesses;
create trigger zella_business_timezone_follow after update of timezone on public.businesses
  for each row when (new.timezone is distinct from old.timezone) execute function public.zella_business_timezone_follow_trg();

-- ---- F23: a limit per business day (local midnight to local midnight)
create or replace function public.zella_rate_limit_day(p_key text, p_max integer, p_business uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_day date := public.zella_business_today(p_business); h integer;
begin
  -- one counter per business date: the stamp comes from the date alone (two UTC days on, after the day has ended in
  -- every zone), so a zone change keeps the count and zella_rate_limit's clean-up (rows a day old) keeps the row
  insert into public.rate_limits as r (key, window_start, hits) values (left(p_key || ':' || v_day::text, 200), (v_day + 2)::timestamp at time zone 'UTC', 1)
    on conflict (key, window_start) do update set hits = r.hits + 1 returning hits into h;
  return h <= p_max;
end $$;
"""
REPLACED = [
    ('public.zella_appointment_conflict_guard()', [
        ("'Booked over another appointment by the team (' || to_char(now(), 'YYYY-MM-DD HH24:MI') || ' UTC).'",
         "'Booked over another appointment by the team (' || public.zella_when_words(now(), public.zella_subject_time_zone(new.business_id, null)) || ').'"),
    ]),
    ('public.zella_check_trials()', [
        ("'warning', s.business_id, to_char(s.trial_end_at, 'YYYY-MM-DD'));",
         "'warning', s.business_id, to_char(public.zella_business_local_now(s.business_id, s.trial_end_at), 'YYYY-MM-DD'));"),
    ]),
    ('public.zella_invite_staff(uuid,text,text,text)', [
        ("or not public.zella_rate_limit('invite:business:' || p_business_id::text || ':d', 60, 86400)",
         "or not public.zella_rate_limit_day('invite:business:' || p_business_id::text || ':d', 60, p_business_id)"),
    ]),
    ('public.zella_resend_invitation(uuid)', [
        ("or not public.zella_rate_limit('invite:business:' || i.business_id::text || ':d', 60, 86400)",
         "or not public.zella_rate_limit_day('invite:business:' || i.business_id::text || ':d', 60, i.business_id)"),
    ]),
]
AFTER = r"""
do $$
declare s text;
begin
  for s in select unnest(array['public.zella_appointment_timezone_trg()', 'public.zella_business_timezone_follow_trg()', 'public.zella_rate_limit_day(text,integer,uuid)']) loop
    execute format('revoke all on function %s from public, anon, authenticated', s::regprocedure);
  end loop;
end $$;
"""
ROLLBACK_HEADER = r"""
-- Undoes sql/zella_date_cosmetics.sql: puts back the four functions exactly as they were, drops the triggers
-- zella_appointment_timezone and zella_business_timezone_follow and the three new functions. Appointments keep the
-- zone they carry; no row is changed (DB-4). Refuses (ROLLBACK_DRIFT) when a function has changed since. Safe to
-- run twice.
"""
ROLLBACK = r"""
drop trigger if exists zella_appointment_timezone on public.appointments;
drop trigger if exists zella_business_timezone_follow on public.businesses;
drop function if exists public.zella_appointment_timezone_trg();
drop function if exists public.zella_business_timezone_follow_trg();
drop function if exists public.zella_rate_limit_day(text, integer, uuid);
"""
