NAME = 'zella_calendar_all_day'
HEADER = r"""
-- Zella Voice: an all-day calendar event blocks the business's own day, from local midnight to local midnight
-- (date and time zone review of 2 Dec 2026, finding F4; owner decisions AA20, AA21; DB-10, ARC-7). Before this file
-- n8n sent a Google all-day event as "<day>T00:00:00Z" and the database kept it: in Los Angeles a day off became
-- 17:00 the day before to 17:00 on the day, so the evening of the day off stayed bookable. n8n now sends the days
-- ("2027-03-15" to "2027-03-16"); the database turns them into the business's midnights with zella_business_moment
-- (zella_subject_time_zone, the one zone lookup): 23 hours on 14 Mar 2027, 25 hours on 7 Nov 2027. An event in the
-- old shape (all_day with UTC midnights, from an n8n not yet updated) is read as its day the same way.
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
-- rewrites them). Tests: tests/datetime/run.sh, n8n/test.mjs.
"""
NEEDS = [('public.zella_business_moment(uuid,timestamp without time zone,uuid)', 'sql/zella_business_clock.sql')]
REPLACED = [
    ('public.zella_replace_calendar_busy(uuid,jsonb)', [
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
-- Undoes sql/zella_calendar_all_day.sql: puts back zella_replace_calendar_busy exactly as it was. Refuses
-- (ROLLBACK_DRIFT) when it has changed since. Busy times already stored stay as they are (DB-4); roll back
-- n8n/src/calendar-pull-map.js first, so the old function gets the old shape. Safe to run twice.
"""
