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
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text; v text; n_after int := 0; n_before int := 0; n_added int := 0;
  replaced constant jsonb := '{
    "public.zella_replace_calendar_busy(uuid,jsonb)": [
        "0dcce697a56d6c3848fa78be5dac7a0c",
        "28323fe5c5351bfa9e1f579e3d5446de"
    ]
}';
  added constant jsonb := '{
    "public.zella_calendar_timezone_refresh_trg()": "d73baef6dbdd2e79eb10473a0aa2c3c7"
}';
begin
  if to_regprocedure('public.zella_business_moment(uuid,timestamp without time zone,uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_business_clock.sql first';
  end if;
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    v := md5(pg_get_functiondef(to_regprocedure(s)));
    if v = replaced -> s ->> 0 then n_before := n_before + 1;
    elsif v = replaced -> s ->> 1 then n_after := n_after + 1;
    else raise exception 'VERSION_MISMATCH: % is not the version this file was written against', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null then
      if md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then raise exception 'VERSION_MISMATCH: a different % already exists', s; end if;
      n_added := n_added + 1;
    end if;
  end loop;
  -- only a whole state: not applied (every function the earlier one, no helper of this file there), or applied
  -- (every function this file's, every helper there). A helper that exists before this file is never adopted, so
  -- its rollback can't drop something it didn't make
  if n_after > 0 and n_before > 0 then
    raise exception 'VERSION_MISMATCH: some functions are this file''s and some are the earlier versions';
  end if;
  if 1 > 0 and n_before = 1 and n_added > 0 then
    raise exception 'VERSION_MISMATCH: a helper of this file already exists while its functions are the earlier versions';
  end if;
  if 1 > 0 and n_after = 1 and n_added < 1 then
    raise exception 'VERSION_MISMATCH: this file is applied but a helper of it is missing';
  end if;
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
  update public.calendar_connections set last_pulled_at = now(), last_error = null,
         busy_refresh_due_at = case when busy_refresh_due_at <= now() then busy_refresh_due_at end   -- asked again since the claim: due
   where id = c.id;
  return n;
end $function$;

revoke all on function public.zella_calendar_timezone_refresh_trg() from public, anon, authenticated;

commit;
