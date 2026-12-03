NAME = 'zella_american_dates'
HEADER = r"""
-- Zella Voice: American date order in every date a person reads (owner decision AA27, 2 Dec 2026: "Feb 1, 2027",
-- in every email, PDF and screen; BRD-3). The last day-before-month texts in the database, after
-- sql/zella_money_dates.sql changed the billing ones:
--   zella_milestone_save, zella_milestone_done   "(due 15 Mar 2027)" -> "(due Mar 15, 2027)" (a calendar date, no zone)
--   zella_check_business_moments                 "more than on any day since 14 December" -> "since Dec 14, 2026"
--   zella_stripe_dispute_record                  "Respond by March 20" (UTC) -> "Respond by Mar 20, 2027 at 7:59 PM,
--                                                Los Angeles time (UTC-07:00)" (the business's clock, zella_when_words,
--                                                and its offset, so a time in the repeated hour names one instant)
-- Internal keys (dedupe keys, YYYY-MM-DD stamps) are not text a person reads and stay as they are.
-- Replaced (each must be exactly the version of production plus the earlier date files, or this file's; else
-- VERSION_MISMATCH and nothing changes, DB-3). Who: no grant changes. Needs sql/zella_ai_dates.sql. Safe to run twice.
-- Rows already written keep their words (DB-5). Needs the owner's approval before it is applied to production (NN-4).
-- Rollback: sql/rollback/zella_american_dates_rollback.sql. Tests: tests/datetime/run.sh.
"""
NEEDS = [('public.zella_local_words(timestamp without time zone,text,boolean)', 'sql/zella_ai_dates.sql')]
REPLACED = [
    ('public.zella_milestone_save(uuid,uuid,text,date,text,uuid,text)', lambda t: (
        t.count("to_char(p_due_on, 'FMDD Mon YYYY')") == 2 or (_ for _ in ()).throw(SystemExit('milestone_save'))) and
        t.replace("to_char(p_due_on, 'FMDD Mon YYYY')", "to_char(p_due_on, 'Mon FMDD, YYYY')")),
    ('public.zella_milestone_done(uuid,boolean,date)', [
        ("to_char(p_next_due_on, 'FMDD Mon YYYY')", "to_char(p_next_due_on, 'Mon FMDD, YYYY')"),
    ]),
    ('public.zella_check_business_moments(timestamp with time zone)', [
        ("to_char(v_since, 'FMDD FMMonth')", "public.zella_local_words(v_since::timestamp, b.tz, false)"),
    ]),
    ('public.zella_stripe_dispute_record(billing_events,jsonb)', [
        # the offset names the instant: the repeated 1:30 AM of a fall-back night reads (UTC-07:00) or (UTC-08:00)
        ("to_char(d.respond_by at time zone 'UTC', 'FMMonth FMDD')",
         "public.zella_when_words(d.respond_by, public.zella_subject_time_zone(p.business_id, null))\n"
         "                                          || ' (UTC' || (select case when x.off < interval '0' then '-' || to_char(-x.off, 'HH24:MI') else '+' || to_char(x.off, 'HH24:MI') end\n"
         "                                                         from (select (d.respond_by at time zone z.tz) - (d.respond_by at time zone 'UTC') off\n"
         "                                                                 from (select public.zella_subject_time_zone(p.business_id, null) tz) z) x) || ')'"),
    ]),
]
ROLLBACK_HEADER = r"""
-- Undoes sql/zella_american_dates.sql: puts back the four functions exactly as they were. Refuses (ROLLBACK_DRIFT)
-- when one has changed since. No row is changed (DB-4). Safe to run twice.
"""
