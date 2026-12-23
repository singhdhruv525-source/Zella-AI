# 15 Dec 2026: deploy batch 2 applied to production (owner approved), and the scheduler health fix recorded

**Live now.** `zella_scheduler_health_fix` (migration log 20261215175119, applied earlier the same day; it put back the
tested `zella_admin_scheduler_health()`, md5 `d48abcf8...`). Then deploy batch 2, in this order: `zella_check_renewals_stripe`
(migration log 20261215190851, through the Supabase connection after a read-only check that the text sent hashed exactly
as the file from `begin;`), then `zella_ai_dates`, `zella_calendar_all_day`, `zella_overnight_hours` and
`zella_email_emergency_ack`, pasted by the owner into the SQL editor (no migration log entry; `sql/MANIFEST` is their
record). After each file, its functions, triggers and the `business_hours_not_empty` check were compared read only with
an isolated build of the same queue: all matched. At the end, production and that build had the same text for all
1,803 public functions (aggregate `8cd6e8fa...`) and the same fingerprint (7,121 items, `6423b736...`). No business row
was written (archive rows only); no live switch changed (`payments_live` and `voice_samples_live` were already on);
nothing was sent.

**Who it touched.** Production then had 5 businesses (4 open), 0 subscriptions, 0 calendar connections, 6 opening hours
rows (none past midnight), 0 emergency acknowledgement alerts, 0 queued platform emails and 0 future appointments.
A backup of the 9 replaced functions (exact text, md5s equal to production's) was kept outside the repository.

**Still to do, outside the database (each with the owner's approval):** `zella_ai_dates` wants the `voice-rules` edge
function and the n8n workflows that inline `_shared/vapi-brain-tools.js` deployed; `zella_calendar_all_day` ships with
`n8n/src/calendar-pull-map.js` (calendar sync is off); `zella_overnight_hours` goes before the web release whose hours
message reads an earlier closing time as the next morning.

**Test tooling.** `sql/live/production_text.sql` keeps the scheduler health slip (it runs once, before the fix's archive
row exists), so the build follows production's history and the fix archives its row as it did there.
`tests/lib/live_check.sh`: PASS, 256 of 256 groups, 7,121 items (isolated local test database). Open: suites that set
up with `tests/lib/pending_until.sh <applied file>` (for example `tests/business_clock`, `tests/check_renewals_stripe`,
`tests/datetime`, `tests/waiting_emails`, `tests/scheduler_health_fix`) now refuse ("not pending") once their file is in
`sql/MANIFEST`; they need a base for an applied file (for example `build_live.sh --until`).
