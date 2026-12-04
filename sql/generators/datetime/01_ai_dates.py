NAME = 'zella_ai_dates'
HEADER = r"""
-- Zella Voice: the receptionist knows the business's own date, and a booking time without its offset is refused
-- (date and time zone review of 2 Dec 2026, finding F5; owner decisions AA20, AA21 and AA27; AI-1, AI-3, AI-10,
-- DB-10, ARC-7). Before this file the per-call prompt named the business's time zone but not today's date, so
-- "tomorrow" or "next Friday" was the model's guess; and a `start` such as "2027-03-15T17:00:00" (no Z, no offset)
-- was read in the database session's zone (UTC): 17:00 UTC, which is 10:00 in Los Angeles, was booked.
--
--   zella_zone_place(tz)                       'America/Los_Angeles' -> 'Los Angeles'; a fixed-offset zone by its real
--                                              offset: 'Etc/GMT+5' -> 'UTC-05:00' (IANA reverses the sign in the name)
--   zella_local_words(local, tz, with_time)    a wall-clock time in words, American style (AA27):
--                                              'Feb 1, 2027 at 9:00 AM, Chicago time'; 'Feb 1, 2027' without the time
--   zella_utc_offset(at, tz)                   the zone's offset at that instant: '-07:00'
--   zella_when_words(at, tz, with_time)        the same for an instant, on that zone's clock; a time in the repeated
--                                              hour of a fall-back night also names its offset, so it names one
--                                              instant: 'Nov 7, 2027 at 1:30 AM, New York time (UTC-04:00)'
--   zella_offset_instant(text)                 an ISO time only when it carries Z or an offset; otherwise null
-- Replaced (each must be exactly the version of production plus sql/zella_business_clock.sql, or this file's; else
-- VERSION_MISMATCH and nothing changes, DB-3):
--   zella_brain_prompt        adds "TODAY": the business's date and time from zella_business_local_now (its zone
--                             through zella_subject_time_zone, the one zone lookup), built per call (AI-10)
--   zella_ai_booking, zella_ai_manage_booking   read `start` with zella_offset_instant: without an offset the answer
--                             is need_info ("The time was not clear"), never a guess. A party too large for the AI
--                             gets no slots to copy, so check_availability tells the receptionist the asked day's offset
--                             ("start as that date and time followed by -04:00"); on a day the clock changes, a message
--                             for the team instead: a day whose midnight is skipped or happens twice, or whose offset
--                             changes before its end (the day before a skipped midnight has one offset all day)
-- Who: no grant changes; the five new functions are server only (SEC-7). Needs sql/zella_business_clock.sql.
-- Safe to run twice. Verify: select public.zella_brain_prompt(<business>) shows "- It is <day>, <date> at <time>".
-- Needs the owner's approval before it is applied to production (NN-4); deploy the receptionist's tool check
-- (web/supabase/functions/_shared/vapi-brain-tools.js, which refuses the same) with it. Rollback:
-- sql/rollback/zella_ai_dates_rollback.sql. Tests: tests/datetime/run.sh.
"""
NEEDS = [('public.zella_business_local_now(uuid,timestamptz,uuid)', 'sql/zella_business_clock.sql')]
ADDED_SIGS = ['public.zella_zone_place(text)', 'public.zella_local_words(timestamp without time zone,text,boolean)',
              'public.zella_utc_offset(timestamp with time zone,text)',
              'public.zella_when_words(timestamp with time zone,text,boolean)', 'public.zella_offset_instant(text)']
ADDED = r"""
-- ---- words for a time, American style (AA27): "Feb 1, 2027 at 9:00 AM, Chicago time"
create or replace function public.zella_zone_place(p_tz text) returns text
language sql immutable set search_path = public as $$
  -- IANA's fixed-offset zones carry the sign reversed (Etc/GMT+5 is UTC-05:00), so they are named by the real offset
  select case when p_tz ~ '^Etc/GMT[+-][0-9]{1,2}$' then
           case when substring(p_tz from '[0-9]+$')::int = 0 then 'UTC'
                else 'UTC' || case when substring(p_tz from 8 for 1) = '+' then '-' else '+' end || lpad(substring(p_tz from '[0-9]+$'), 2, '0') || ':00' end
         else replace(split_part(p_tz, '/', array_length(string_to_array(p_tz, '/'), 1)), '_', ' ') end;
$$;
create or replace function public.zella_local_words(p_local timestamp, p_tz text, p_with_time boolean default true) returns text
language sql immutable set search_path = public as $$
  select to_char(p_local, 'Mon FMDD, YYYY')
         || case when p_with_time then ' at ' || to_char(p_local, 'FMHH12:MI AM') || ', ' || public.zella_zone_place(p_tz) || ' time' else '' end;
$$;
create or replace function public.zella_utc_offset(p_at timestamptz, p_tz text) returns text
language sql stable set search_path = public as $$
  select case when x.o < interval '0' then '-' || to_char(-x.o, 'HH24:MI') else '+' || to_char(x.o, 'HH24:MI') end
    from (select (p_at at time zone p_tz) - (p_at at time zone 'UTC') o) x;
$$;
create or replace function public.zella_when_words(p_at timestamptz, p_tz text, p_with_time boolean default true) returns text
language sql stable set search_path = public as $$
  -- a wall-clock time that happens twice (the repeated hour of a fall-back night) names its offset too: another
  -- offset within 3 hours of the instant gives an instant with the same wall-clock time
  select public.zella_local_words(p_at at time zone p_tz, p_tz, p_with_time)
         || case when p_with_time and exists (
                   select 1 from (values (p_at - interval '3 hours'), (p_at + interval '3 hours')) v(a)
                    cross join lateral (select (v.a at time zone p_tz) - (v.a at time zone 'UTC') o) n
                    where n.o <> (p_at at time zone p_tz) - (p_at at time zone 'UTC')
                      and ((((p_at at time zone p_tz) - n.o) at time zone 'UTC') at time zone p_tz) = p_at at time zone p_tz)
                 then ' (UTC' || public.zella_utc_offset(p_at, p_tz) || ')' else '' end;
$$;
-- ---- a time the AI passes back must carry its offset (the slots it was offered do: "2027-03-15T17:00:00+00:00")
create or replace function public.zella_offset_instant(p text) returns timestamptz
language plpgsql stable set search_path = public as $$
begin
  if p is null or p !~ '^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2}(\.\d+)?)?(Z|z|[+-]\d{2}(:?\d{2})?)$' then return null; end if;
  return p::timestamptz;
exception when others then return null;
end $$;
"""
REPLACED = [
    ('public.zella_brain_prompt(uuid)', [
        ("declare t text; n text;", "declare t text; n text; v_now timestamp; v_tz text;"),
        ("  t := public.zella_brain_prompt_base(p_business_id);\n",
         "  t := public.zella_brain_prompt_base(p_business_id);\n"
         "  -- the business's own date and time, built for this call (F5, AI-10, DB-10)\n"
         "  -- the zone and the clock in one statement, so one snapshot: never one zone's name with another zone's time\n"
         "  select z.tz, public.zella_business_local_now(p_business_id) into v_tz, v_now from (select public.zella_subject_time_zone(p_business_id, null) tz) z;\n"
         "  t := t || E'\\nTODAY\\n- It is ' || to_char(v_now, 'FMDay') || ', ' || public.zella_local_words(v_now, v_tz) || E'.\\n'\n"
         "         || E'- \"Today\", \"tomorrow\" and days of the week mean this business''s days. Give check_availability dates as YYYY-MM-DD for those days, and give start exactly as check_availability returned it (for a large party, as its instruction says).\\n';\n"),
    ]),
    ('public.zella_ai_booking(text,uuid,text,jsonb)', [
        ("v_tables boolean; v_party integer; v_pref jsonb;", "v_tables boolean; v_party integer; v_pref jsonb; v_off interval; v_offtxt text; v_s timestamptz; v_e timestamptz;"),
        ("""    if p_action = 'availability' and v_party > public.zella_max_party_ai(v_biz) then
      return jsonb_build_object('ok', true, 'status', 'large_party', 'slots', '[]'::jsonb, 'say',
        'Parties of more than ' || public.zella_max_party_ai(v_biz) || ' are arranged by the team. Ask for the preferred day and time, the name and a phone number, then call book_appointment with that time: it is passed to the team to confirm. Do not say it is booked.');
    end if;""", """    if p_action = 'availability' and v_party > public.zella_max_party_ai(v_biz) then
      -- no slots to copy, so start is the asked day's time with that day's offset (F5); a day the clock changes on
      -- has no single offset, so a message instead. The change is looked for inside the day itself: its midnight
      -- doesn't exist (Santiago springs forward from 00:00 to 01:00), its midnight happens twice (Havana falls back
      -- from 01:00 to 00:00: the instant just before the midnight Postgres picks is still that date), or the offset
      -- at its last instant differs from its midnight's. The day before a skipped midnight has one offset all day.
      begin v_day := nullif(v_args ->> 'date', '')::date; exception when others then v_day := null; end;
      v_day := greatest(coalesce(v_day, (now() at time zone v_tz)::date), (now() at time zone v_tz)::date);
      v_s := v_day::timestamp at time zone v_tz;
      v_e := (v_day + 1)::timestamp at time zone v_tz;
      v_off := (v_s at time zone v_tz) - (v_s at time zone 'UTC');
      if (v_s at time zone v_tz) <> v_day::timestamp
         or ((v_s - interval '1 microsecond') at time zone v_tz)::date >= v_day
         or v_off <> ((v_e - interval '1 microsecond') at time zone v_tz) - ((v_e - interval '1 microsecond') at time zone 'UTC') then
        return jsonb_build_object('ok', true, 'status', 'large_party', 'slots', '[]'::jsonb, 'say',
          'Parties of more than ' || public.zella_max_party_ai(v_biz) || ' are arranged by the team. The clock changes on ' || public.zella_local_words(v_day::timestamp, v_tz, false)
          || ', so take a message with the preferred time, the name and a phone number for the team instead of booking. Do not say it is booked.');
      end if;
      v_offtxt := case when v_off < interval '0' then '-' else '+' end || to_char(case when v_off < interval '0' then -v_off else v_off end, 'HH24:MI');
      return jsonb_build_object('ok', true, 'status', 'large_party', 'slots', '[]'::jsonb, 'say',
        'Parties of more than ' || public.zella_max_party_ai(v_biz) || ' are arranged by the team. Ask for the preferred time on ' || public.zella_local_words(v_day::timestamp, v_tz, false)
        || ' (for another day, call check_availability with that date), the name and a phone number, then call book_appointment with start as that date and time followed by '
        || v_offtxt || ', for example ' || to_char(v_day, 'YYYY-MM-DD') || 'T19:00:00' || v_offtxt
        || ': it is passed to the team to confirm. If the caller can''t give one clear time, take a message instead. Do not say it is booked.');
    end if;"""),
        ("  begin v_start := nullif(v_args ->> 'start', '')::timestamptz; exception when others then v_start := null; end;",
         "  v_start := public.zella_offset_instant(v_args ->> 'start');   -- without its offset a time is not clear (F5)"),
        ("  select b.id, coalesce(b.timezone, 'America/New_York') into v_biz, v_tz from public.businesses b", "  select b.id, public.zella_subject_time_zone(b.id, null) into v_biz, v_tz from public.businesses b   -- falls back for a stored zone Postgres doesn't know"),
    ]),
    ('public.zella_ai_manage_booking(text,uuid,text,jsonb)', [
        ("  select b.id, coalesce(b.timezone, 'America/New_York') into v_biz, v_tz from public.businesses b", "  select b.id, public.zella_subject_time_zone(b.id, null) into v_biz, v_tz from public.businesses b   -- falls back for a stored zone Postgres doesn't know"),
        ("  begin v_start := nullif(v_args ->> 'start', '')::timestamptz; exception when others then v_start := null; end;",
         "  v_start := public.zella_offset_instant(v_args ->> 'start');   -- without its offset a time is not clear (F5)"),
    ]),
]
AFTER = r"""
do $$
declare s text;
begin
  for s in select unnest(array['public.zella_zone_place(text)', 'public.zella_local_words(timestamp without time zone,text,boolean)',
                               'public.zella_utc_offset(timestamp with time zone,text)',
                               'public.zella_when_words(timestamp with time zone,text,boolean)', 'public.zella_offset_instant(text)']) loop
    execute format('revoke all on function %s from public, anon, authenticated', s::regprocedure);
  end loop;
end $$;
"""
ROLLBACK_HEADER = r"""
-- Undoes sql/zella_ai_dates.sql: puts back zella_brain_prompt, zella_ai_booking and zella_ai_manage_booking exactly as
-- they were, and drops zella_zone_place, zella_local_words, zella_utc_offset, zella_when_words and
-- zella_offset_instant. Refuses
-- (ROLLBACK_DRIFT) when a function has changed since, or while a later date file that uses the words helpers is
-- applied (roll those back first). No row is changed (DB-4). Safe to run twice.
"""
ROLLBACK_FIRST = r"""
do $$
begin
  if exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and prosrc ~ 'zella_(when|local)_words|zella_zone_place|zella_offset_instant|zella_utc_offset'
              and proname not in ('zella_brain_prompt', 'zella_ai_booking', 'zella_ai_manage_booking', 'zella_when_words', 'zella_local_words')) then
    raise exception 'DEPENDENT_FIRST: roll back the later date and time zone files first';
  end if;
end $$;
"""
ROLLBACK = r"""
drop function if exists public.zella_offset_instant(text);
drop function if exists public.zella_when_words(timestamptz, text, boolean);
drop function if exists public.zella_utc_offset(timestamptz, text);
drop function if exists public.zella_local_words(timestamp, text, boolean);
drop function if exists public.zella_zone_place(text);
"""
