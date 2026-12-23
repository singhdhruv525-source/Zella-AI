# 16 Dec 2026: the two date files applied to production (owner approved)

**Live now.** After the two callback files: `zella_money_dates` (billing and account dates on the business's own clock,
American order; the auto-reload monthly cap on the business's month: 11 functions replaced, `zella_auto_reload_spent`
added), pasted by the owner into the SQL editor (no migration log entry; `sql/MANIFEST` is its record), then
`zella_business_email_dates` (migration log 20261216111706; the business email setup writes "Dec 15, 2026") through the
Supabase connection after a read-only check that the text sent hashed exactly as the file from `begin;`. Production then
had the same text for all 1,818 public functions as an isolated build of the same queue (aggregate `523c9ce8...`) and
the same fingerprint (7,143 items). Archive rows only (3); no business row written; payments, email and texts stay off;
nothing was sent.

**Worth knowing.** On production the new `zella_auto_reload_spent` may also be run by `service_role` (Supabase's
default privileges for new functions in `public`); the isolated build, without those defaults, shows `postgres` only.
Signed-in and signed-out users still cannot run it. The fingerprint does not cover grants.

**Tests.** `tests/datetime/run.sh` 292/0 (it applies `zella_money_dates` and checks its dates),
`tests/business_email_dates/run.sh` 11/0, from main; `tests/lib/live_check.sh` PASS 256 of 256 groups, 7,143 items
(all on the isolated local test database).
