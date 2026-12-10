NAME = 'zella_calendar_all_day'
HEADER = r"""
-- Zella Voice: an all-day calendar event blocks the business's own day, from local midnight to local midnight
-- (date and time zone review of 2 Dec 2026, finding F4; owner decisions AA20, AA21; DB-10, ARC-7). Before this file
-- n8n sent a Google all-day event as "<day>T00:00:00Z" and the database kept it: in Los Angeles a day off became
-- 17:00 the day before to 17:00 on the day, so the evening of the day off stayed bookable. n8n now sends the days
-- ("2027-03-15" to "2027-03-16"); the database turns them into the business's midnights with zella_business_moment
-- (zella_subject_time_zone, the one zone lookup): 23 hours on 14 Mar 2027, 25 hours on 7 Nov 2027. An event in the
-- old shape (all_day with UTC midnights, from an n8n not yet updated) is read as its day the same way.
-- When the business's time zone changes, the trigger zella_business_timezone_calendar moves its calendar all-day
-- blocks (all_day, from a connection) by calendar date, from the old zone's midnights to the new zone's (a skipped
-- midnight is the day's first instant in either zone), in the same transaction, so
-- availability is right at once, before any pull and whether or not the next pull succeeds; timed events are
-- instants and stay as they are. It also marks the active connections due (zella_calendar_changed), so the next pull
-- confirms the blocks from the calendar itself; a pull claimed before the change leaves that marker in place when it
-- completes (only a marker still leased into the future by the claim is cleared). The old zone is read with the fallback zella_subject_time_zone uses
-- (missing or unknown: America/New_York).
--   zella_calendar_timezone_refresh_trg()   that trigger's function, server only (SEC-7). A reapply stops
--                                           (VERSION_MISMATCH) when a different trigger of that name is there.
-- Replaced (must be exactly the version of sql/zella_review_sql_fixes.sql, or this file's; else VERSION_MISMATCH
-- and nothing changes, DB-3): zella_replace_calendar_busy. Timed events are kept exactly as before.
-- Who: no grant changes. Trust boundary: zella_replace_calendar_busy runs as its owner and checks no membership; it
-- trusts its caller, so only service_role (the n8n Calendar Sync worker, which takes the connection id from
-- zella_claim_calendar_pulls) may run it, and anon, authenticated and public may not (TEN-3, SEC-7; tests/datetime/run.sh
-- checks these grants). Granting it to a signed-in role would need a membership check on the connection's business
-- first. Needs sql/zella_business_clock.sql. Safe to run twice. Verify: an all-day event's
-- blocked_times row starts at the business's local midnight. Needs the owner's approval before it is applied to
-- production (NN-4); calendar sync is switched off (calendar_sync_live). Ship n8n/src/calendar-pull-map.js with it.
-- Rollback: sql/rollback/zella_calendar_all_day_rollback.sql (rows already stored are not changed; the next refresh
-- rewrites them; the trigger and its function are dropped). Tests: tests/datetime/run.sh, n8n/test.mjs.
"""
NEEDS = [('public.zella_business_moment(uuid,timestamp without time zone,uuid)', 'sql/zella_business_clock.sql')]
# the trigger or table change locks a table the voice and call path uses: lock_timeout 2s (gen.py, lock_block)
LOCK_TIMEOUT_TABLES = ['businesses']
ADDED_SIGS = ['public.zella_calendar_timezone_refresh_trg()']
ADDED = r"""
-- ---- a business's time zone changes: its all-day blocks were the old zone's midnights, so its calendars are read
-- again now (each active connection due at once, as zella_calendar_changed marks a calendar change)
do $$
begin
  if exists (select 1 from pg_trigger t where t.tgrelid = 'public.businesses'::regclass and t.tgname = 'zella_business_timezone_calendar'
              and (t.tgenabled <> 'O' or pg_get_triggerdef(t.oid) !~ '^CREATE TRIGGER zella_business_timezone_calendar AFTER UPDATE OF timezone ON public\.businesses FOR EACH ROW WHEN \(\(new\.timezone IS DISTINCT FROM old\.timezone\)\) EXECUTE FUNCTION (public\.)?zella_calendar_timezone_refresh_trg\(\)$')) then
    raise exception 'VERSION_MISMATCH: a different trigger zella_business_timezone_calendar already exists';
  end if;
end $$;
create or replace function public.zella_calendar_timezone_refresh_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_old text := nullif(trim(coalesce(old.timezone, '')), ''); v_new text := public.zella_subject_time_zone(new.id, null);
begin
  -- the zone the stored midnights were read in: the same fallback zella_subject_time_zone gives the old value
  if v_old is null then v_old := 'America/New_York'; end if;
  begin perform now() at time zone v_old; exception when others then v_old := 'America/New_York'; end;
  if v_old is distinct from v_new then
    -- by calendar date: each bound's date in the old zone, then that date's midnight in the new zone, read as
    -- zella_replace_calendar_busy reads it (a midnight the new zone skips is its first instant, 01:00). Never the old
    -- wall time: a midnight the old zone skipped was stored as 01:00 (Santiago, 5 Sep 2027). 23 and 25 hour days
    -- exact; timed events are untouched
    -- A bound an older writer stored at a UTC midnight that is not a midnight (or the 01:00 of a skipped one) on the
    -- old zone's clock is that UTC date, as zella_replace_calendar_busy reads the old shape
    update public.blocked_times b
       set start_time = (case when (b.start_time at time zone 'UTC')::time = '00:00' and (b.start_time at time zone v_old)::time not in ('00:00', '01:00')
                              then (b.start_time at time zone 'UTC')::date else (b.start_time at time zone v_old)::date end)::timestamp at time zone v_new,
           end_time = (case when (b.end_time at time zone 'UTC')::time = '00:00' and (b.end_time at time zone v_old)::time not in ('00:00', '01:00')
                            then (b.end_time at time zone 'UTC')::date else (b.end_time at time zone v_old)::date end)::timestamp at time zone v_new
     where b.business_id = new.id and b.all_day and b.connection_id is not null;
  end if;
  perform public.zella_calendar_changed(c.id) from public.calendar_connections c where c.business_id = new.id and c.status = 'active';
  return null;
end $$;
drop trigger if exists zella_business_timezone_calendar on public.businesses;
create trigger zella_business_timezone_calendar after update of timezone on public.businesses
  for each row when (new.timezone is distinct from old.timezone) execute function public.zella_calendar_timezone_refresh_trg();
"""
AFTER = r"""
revoke all on function public.zella_calendar_timezone_refresh_trg() from public, anon, authenticated;
"""
REPLACED = [
    ('public.zella_replace_calendar_busy(uuid,jsonb)', [
        # a pull claimed before a change (a zone change, a calendar change) doesn't clear the refresh that change asked
        # for: the claim leased the marker into the future; a change pulled it to now or earlier, and that stays
        ("  update public.calendar_connections set last_pulled_at = now(), busy_refresh_due_at = null, last_error = null where id = c.id;",
         "  update public.calendar_connections set last_pulled_at = now(), last_error = null,\n"
         "         busy_refresh_due_at = case when busy_refresh_due_at <= now() then busy_refresh_due_at end   -- asked again since the claim: due\n"
         "   where id = c.id;"),
        ("    begin v_s := (e ->> 'start')::timestamptz; v_e := (e ->> 'end')::timestamptz; exception when others then continue; end;",
         "    begin\n"
         "      if coalesce((e ->> 'all_day')::boolean, false) and (e ->> 'start') ~ '^\\d{4}-\\d{2}-\\d{2}' and (e ->> 'end') ~ '^\\d{4}-\\d{2}-\\d{2}' then\n"
         "        -- an all-day event is its days on the business's clock (F4): local midnight to local midnight\n"
         "        v_s := public.zella_business_moment(c.business_id, left(e ->> 'start', 10)::date::timestamp);\n"
         "        v_e := public.zella_business_moment(c.business_id, left(e ->> 'end', 10)::date::timestamp);\n"
         "      else\n"
         "        v_s := (e ->> 'start')::timestamptz; v_e := (e ->> 'end')::timestamptz;\n"
         "      end if;\n"
         "    exception when others then continue; end;"),
    ]),
]
ROLLBACK_HEADER = r"""
-- Undoes sql/zella_calendar_all_day.sql: puts back zella_replace_calendar_busy exactly as it was, and drops the trigger
-- zella_business_timezone_calendar and its function (connections already marked due stay due; blocks already moved to
-- a new zone stay there, which is that zone's day). Refuses
-- (ROLLBACK_DRIFT) when it has changed since. Busy times already stored stay as they are (DB-4); roll back
-- n8n/src/calendar-pull-map.js first, so the old function gets the old shape. Safe to run twice.
"""
ROLLBACK = r"""
drop trigger if exists zella_business_timezone_calendar on public.businesses;
drop function if exists public.zella_calendar_timezone_refresh_trg();
"""
