NAME = 'zella_owner_dates'
HEADER = r"""
-- Zella Voice: dates the owner and team read, on the business's own clock (date and time zone review of 2 Dec 2026,
-- findings F17, F18 and F19; owner decisions AA20, AA21, AA27; DB-10, UX-1, ARC-7). Before this file:
--   F17 a time-off notice, the note stamped on a new enquiry and a note added by the team carried the UTC date ("Mar 13"
--       for time off from 18:00 PDT on 12 Mar; a note added at 21:00 PST on 1 Dec stamped "2026-12-02" forever);
--   F18 "today's appointments" in the daily report, the team's "Your day" and the restaurant table board ended "today"
--       24 hours after local midnight: on 7 Nov 2027 (25 hours) a 23:30 visit was left out, and on 14 Mar 2027
--       (23 hours) the first visit after midnight on the 15th was counted as today;
--   F19 the order lookup report grouped lookups by the UTC date (from 19:00 EST they counted as the next day).
-- F16 (expiry and due checks) is already done by sql/zella_business_clock.sql (tests/business_clock/run.sh).
-- Replaced (each must be exactly production's version, or this file's; else VERSION_MISMATCH and nothing changes,
-- DB-3):
--   zella_decide_time_off       "Kim: Mar 12 to Mar 14" in the business's zone
--   zella_capture_lead          the enquiry note is stamped with the business's date ("Dec 1, 2026: ..."); "Zella Voice
--                               found more than one possible match" (NN-12)
--   zella_add_lead_note         "Dec 1, 2026 at 9:05 PM, Los Angeles time, Kim: ..." (was "2026-12-02 05:05 UTC, ...")
--   zella_report_build, zella_post_team_summaries, zella_table_board   a local day ends at the next local midnight;
--                               each reads the business's zone through zella_subject_time_zone, so one stored zone
--                               Postgres doesn't know falls back instead of raising
--   zella_order_lookup_report   grouped by the business's own date (its zone read once per call); p_days is the last
--                               p_days calendar days on the business's clock, today included (owner decision, 3 Dec
--                               2026), whatever the session's zone. The first day is worked out once per call (today
--                               from zella_business_local_now, the business clock); a lookup counts when its business
--                               date, the same one it is grouped by, is that day or later, so a midnight that happens
--                               twice (Havana, 7 Nov 2027) loses no lookup. The created_at bound from the midnight before
--                               that day only lets the index narrow the rows
--   zella_post_team_summaries   each business's zone through zella_subject_time_zone, so one stored zone Postgres
--                               doesn't know falls back instead of stopping every business's summary
--   zella_table_board           the reservations list ends at the next local midnight; a table's state still looks 30
--                               minutes ahead across it, inclusive (a 12:10 or 12:20 AM booking reads Reserved at 11:50 PM),
--                               and those bookings past midnight come back in after_midnight, in the same shape, so the
--                               table panel can still seat or move them
-- Every zone through zella_subject_time_zone (the one lookup). Notes already stamped keep their text (DB-5).
-- Who: no grant changes. Needs sql/zella_ai_dates.sql. Safe to run twice. Verify: zella_report_build on 7 Nov 2027
-- counts a 23:30 visit. Needs the owner's approval before it is applied to production (NN-4).
-- Rollback: sql/rollback/zella_owner_dates_rollback.sql. Tests: tests/datetime/run.sh.
"""
NEEDS = [('public.zella_when_words(timestamptz,text,boolean)', 'sql/zella_ai_dates.sql')]
REPLACED = [
    ('public.zella_decide_time_off(uuid,boolean)', [
        ("to_char(r.from_at, 'Mon FMDD') || ' to ' || to_char(r.to_at, 'Mon FMDD')",
         "to_char(r.from_at at time zone public.zella_subject_time_zone(r.business_id, null), 'Mon FMDD') || ' to '\n"
         "        || to_char(r.to_at at time zone public.zella_subject_time_zone(r.business_id, null), 'Mon FMDD')"),
    ]),
    ('public.zella_capture_lead(uuid,text,text,text,text,text,text,jsonb)', [
        ("to_char(now(), 'YYYY-MM-DD') || ': ' || v_note_add",
         "public.zella_when_words(now(), public.zella_subject_time_zone(p_business_id, null), false) || ': ' || v_note_add"),
        ("'Zella found more than one possible match", "'Zella Voice found more than one possible match"),
        # a first-time enquiry's note is stamped too (a blank one stays unstamped); the 2000-character limit is kept
        ("          left(p_notes, 2000), 'new', now() + make_interval(mins => v_minutes))",
         "          case when nullif(trim(coalesce(p_notes, '')), '') is null then left(p_notes, 2000)\n"
         "               else left(public.zella_when_words(now(), public.zella_subject_time_zone(p_business_id, null), false) || ': ' || trim(p_notes), 2000) end,\n"
         "          'new', now() + make_interval(mins => v_minutes))"),
    ]),
    ('public.zella_add_lead_note(uuid,text)', [
        ("set notes = to_char(now() at time zone 'utc', 'YYYY-MM-DD HH24:MI') || ' UTC, ' || coalesce(v_name, 'Team member')",
         "set notes = public.zella_when_words(now(), public.zella_subject_time_zone(c.business_id, null)) || ', ' || coalesce(v_name, 'Team member')"),
    ]),
    ('public.zella_report_build(uuid,text,timestamp with time zone)', [
        ("  select x.id, x.name, coalesce(nullif(x.timezone, ''), 'America/New_York') tz,",
         "  select x.id, x.name, public.zella_subject_time_zone(x.id, null) tz,"),
        ("and a.start_time >= v_day_start and a.start_time < v_day_start + interval '1 day'",
         "and a.start_time >= v_day_start and a.start_time < (date_trunc('day', p_now at time zone v_tz) + interval '1 day') at time zone v_tz   -- the next local midnight (F18)"),
    ]),
    ('public.zella_post_team_summaries()', [
        # a stored zone Postgres doesn't know (from before the zone check) falls back like everywhere else, instead of
        # stopping every business's summary in the run
        ("  for m in select bm.business_id, bm.user_id, coalesce(b.timezone, 'America/New_York') tz from public.business_members bm",
         "  for m in select bm.business_id, bm.user_id, public.zella_subject_time_zone(bm.business_id, null) tz from public.business_members bm"),
        ("    v_end := v_start + interval '1 day';",
         "    v_end := (date_trunc('day', now() at time zone m.tz) + interval '1 day') at time zone m.tz;   -- the next local midnight: 23 or 25 hours (F18)"),
    ]),
    ('public.zella_table_board(uuid,timestamp with time zone)', [
        # the panel's Seat and Move for a table Reserved across midnight: the reservations the 30-minute look ahead reaches
        # past the day's end come back separately (after_midnight); the day's own list stays midnight to midnight
        ("declare v_tz text; v_day_start timestamptz; v_day_end timestamptz; v_tables jsonb; v_res jsonb; v_wait jsonb;",
         "declare v_tz text; v_day_start timestamptz; v_day_end timestamptz; v_tables jsonb; v_res jsonb; v_wait jsonb; v_late jsonb;"),
        ("""  select coalesce(jsonb_agg(jsonb_build_object('id', r.id, 'at', r.start_time, 'until', r.end_time, 'guest', r.guest, 'phone', r.guest_phone, 'party', r.party_size,""",
         """  select coalesce(jsonb_agg(j.o order by r.start_time) filter (where r.start_time < v_day_end), '[]'::jsonb),
         coalesce(jsonb_agg(j.o order by r.start_time) filter (where r.start_time >= v_day_end), '[]'::jsonb)
    into v_res, v_late from (select a.*, nullif(trim(concat_ws(' ', c.first_name, c.last_name)), '') guest, c.phone guest_phone
                       from appointments a left join customers c on c.id = a.customer_id
                      where a.business_id = p_business_id and (a.start_time < v_day_end or a.start_time <= p_at + interval '30 minutes') and a.end_time > v_day_start
                        and a.status in ('scheduled', 'confirmed', 'completed', 'no_show')) r
   cross join lateral (select jsonb_build_object('id', r.id, 'at', r.start_time, 'until', r.end_time, 'guest', r.guest, 'phone', r.guest_phone, 'party', r.party_size,"""),
        ("""           'preferences', r.metadata ->> 'seating', 'notes', r.internal_notes, 'requests', r.description) order by r.start_time), '[]'::jsonb)
    into v_res from (select a.*, nullif(trim(concat_ws(' ', c.first_name, c.last_name)), '') guest, c.phone guest_phone
                       from appointments a left join customers c on c.id = a.customer_id
                      where a.business_id = p_business_id and a.start_time < v_day_end and a.end_time > v_day_start
                        and a.status in ('scheduled', 'confirmed', 'completed', 'no_show')) r;""",
         """           'preferences', r.metadata ->> 'seating', 'notes', r.internal_notes, 'requests', r.description) o) j;"""),
        ("""    'tables', v_tables, 'reservations', v_res, 'waitlist', v_wait);""",
         """    'tables', v_tables, 'reservations', v_res, 'after_midnight', v_late, 'waitlist', v_wait);"""),
        ("  select coalesce(nullif(timezone, ''), 'America/New_York') into v_tz from businesses where id = p_business_id;",
         "  v_tz := public.zella_subject_time_zone(p_business_id, null);   -- the one zone lookup (falls back for a zone Postgres doesn't know)"),
        ("  v_day_end := v_day_start + interval '1 day';",
         "  v_day_end := ((p_at at time zone v_tz)::date + 1)::timestamp at time zone v_tz;   -- the next local midnight (F18)"),
        # a table's state looks 30 minutes ahead, past midnight too, and includes a booking exactly 30 minutes ahead (the
        # state's own test is <= p_at + 30 minutes); the reservations list below keeps the exclusive midnight bound
        ("     where a.business_id = p_business_id and a.start_time < v_day_end and a.end_time > v_day_start and a.status in ('scheduled', 'confirmed', 'completed', 'no_show')\n  ),",
         "     where a.business_id = p_business_id and (a.start_time < v_day_end or a.start_time <= p_at + interval '30 minutes') and a.end_time > v_day_start\n"
         "       and a.status in ('scheduled', 'confirmed', 'completed', 'no_show')\n  ),"),
    ]),
    ('public.zella_order_lookup_report(uuid,integer)', [
        ("AS $function$\nbegin\n", "AS $function$\ndeclare v_tz text; v_first date;\nbegin\n"),
        ("    raise exception 'NOT_ALLOWED';\n  end if;\n",
         "    raise exception 'NOT_ALLOWED';\n  end if;\n  v_tz := public.zella_subject_time_zone(p_business_id, null);   -- once per call\n"
         "  -- the first of the last p_days calendar days on the business's clock, today included, worked out once per call\n"
         "  v_first := public.zella_business_local_now(p_business_id)::date - (least(greatest(coalesce(p_days, 30), 1), 366) - 1);\n"),
        ("    select jsonb_build_object('day', created_at::date,",
         "    select jsonb_build_object('day', (created_at at time zone v_tz)::date,   -- the business's date (F19)"),
        # owner decision (3 Dec 2026): the last p_days calendar days on the business's clock, today included. A lookup
        # counts by its business date, the one it is grouped by (a repeated midnight loses nothing); the created_at
        # bound, the midnight before the first day, is looser and only lets the index narrow the rows
        ("       and created_at > now() - make_interval(days => least(greatest(coalesce(p_days, 30), 1), 366))",
         "       and created_at >= (v_first - 1)::timestamp at time zone v_tz and (created_at at time zone v_tz)::date >= v_first"),
        ("     group by created_at::date) x)",
         "     group by (created_at at time zone v_tz)::date) x)"),
    ]),
]
ROLLBACK_HEADER = r"""
-- Undoes sql/zella_owner_dates.sql: puts back the seven functions exactly as they were. Refuses (ROLLBACK_DRIFT)
-- when a function has changed since. Notes and notices already written keep their words; no row is changed (DB-4).
-- Safe to run twice.
"""
