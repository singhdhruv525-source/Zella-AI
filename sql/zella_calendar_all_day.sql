-- Zella Voice: an all-day calendar event blocks the business's own day, from local midnight to local midnight
-- (date and time zone review of 2 Dec 2026, finding F4; owner decisions AA20, AA21; DB-10, ARC-7). Before this file
-- n8n sent a Google all-day event as "<day>T00:00:00Z" and the database kept it: in Los Angeles a day off became
-- 17:00 the day before to 17:00 on the day, so the evening of the day off stayed bookable. n8n now sends the days
-- ("2027-03-15" to "2027-03-16"); the database turns them into the business's midnights with zella_business_moment
-- (zella_subject_time_zone, the one zone lookup): 23 hours on 14 Mar 2027, 25 hours on 7 Nov 2027. An event in the
-- old shape (all_day with UTC midnights, from an n8n not yet updated) is read as its day the same way.
-- A business's all-day blocks are its old zone's midnights until its calendars are read again, so when the business's
-- time zone changes, the trigger zella_business_timezone_calendar marks its active calendar connections due for a
-- refresh at once (zella_calendar_changed, as a calendar change does); the next pull writes the new zone's midnights.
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
begin;

do $$
declare s text;
  replaced constant jsonb := '{
    "public.zella_replace_calendar_busy(uuid,jsonb)": [
        "0dcce697a56d6c3848fa78be5dac7a0c",
        "9e725ecae924947e7943a63bc9b97ace"
    ]
}';
  added constant jsonb := '{
    "public.zella_calendar_timezone_refresh_trg()": "1f59e1dd770a20d15ff69585c88c0c55"
}';
begin
  if to_regprocedure('public.zella_business_moment(uuid,timestamp without time zone,uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_business_clock.sql first';
  end if;
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    if not (md5(pg_get_functiondef(to_regprocedure(s))) in (replaced -> s ->> 0, replaced -> s ->> 1)) then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written against', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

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
begin
  perform public.zella_calendar_changed(c.id) from public.calendar_connections c where c.business_id = new.id and c.status = 'active';
  return null;
end $$;
drop trigger if exists zella_business_timezone_calendar on public.businesses;
create trigger zella_business_timezone_calendar after update of timezone on public.businesses
  for each row when (new.timezone is distinct from old.timezone) execute function public.zella_calendar_timezone_refresh_trg();

-- ---- replaced: public.zella_replace_calendar_busy(uuid,jsonb)
CREATE OR REPLACE FUNCTION public.zella_replace_calendar_busy(p_connection_id uuid, p_events jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c record; e jsonb; n integer := 0; v_s timestamptz; v_e timestamptz;
begin
  select * into c from public.calendar_connections where id = p_connection_id and status = 'active';
  if c.id is null then return 0; end if;
  if jsonb_typeof(p_events) <> 'array' then raise exception 'BAD_EVENTS'; end if;
  -- refused before anything is removed: keeping only the first 500 would drop real busy times
  if jsonb_array_length(p_events) > 500 then raise exception 'TOO_MANY_EVENTS' using hint = 'More than 500 busy times in the window; nothing was changed.'; end if;
  delete from public.blocked_times where connection_id = c.id and source = 'google' and end_time >= now() - interval '1 day';
  for e in select * from jsonb_array_elements(p_events) loop
    begin
      if coalesce((e ->> 'all_day')::boolean, false) and (e ->> 'start') ~ '^\d{4}-\d{2}-\d{2}' and (e ->> 'end') ~ '^\d{4}-\d{2}-\d{2}' then
        -- an all-day event is its days on the business's clock (F4): local midnight to local midnight
        v_s := public.zella_business_moment(c.business_id, left(e ->> 'start', 10)::date::timestamp);
        v_e := public.zella_business_moment(c.business_id, left(e ->> 'end', 10)::date::timestamp);
      else
        v_s := (e ->> 'start')::timestamptz; v_e := (e ->> 'end')::timestamptz;
      end if;
    exception when others then continue; end;
    if v_s is null or v_e is null or v_e <= v_s or (e ->> 'id') is null then continue; end if;
    if exists (select 1 from public.appointments a where a.business_id = c.business_id and a.external_event_id = e ->> 'id') then continue; end if;
    insert into public.blocked_times (business_id, title, reason, start_time, end_time, all_day, source, external_id, connection_id)
    values (c.business_id, case when c.provider = 'outlook' then 'Busy (Outlook calendar)' else 'Busy (Google Calendar)' end, 'Busy in the business calendar', v_s, v_e, coalesce((e ->> 'all_day')::boolean, false), 'google', left(e ->> 'id', 200), c.id)
    on conflict (connection_id, external_id) where external_id is not null do update set start_time = excluded.start_time, end_time = excluded.end_time, all_day = excluded.all_day;
    n := n + 1;
  end loop;
  update public.calendar_connections set last_pulled_at = now(), busy_refresh_due_at = null, last_error = null where id = c.id;
  return n;
end $function$;

revoke all on function public.zella_calendar_timezone_refresh_trg() from public, anon, authenticated;

commit;
