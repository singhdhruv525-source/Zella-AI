# 15 and 16 Dec 2026: deploy batch 3 applied to production (owner approved)

**Live now.** In this order: `zella_owner_dates`, `zella_date_cosmetics`, `zella_american_dates` and `zella_pack_90_days`,
pasted by the owner into the SQL editor on 15 Dec (no migration log entry; `sql/MANIFEST` is their record);
`zella_extra_number_capacity` (migration log 20261215201614) and `zella_onboarding_pack_90_days` (migration log
20261216065931), through the Supabase connection, each after a read-only check that the text sent hashed exactly as
the file from `begin;`. After each file its functions and triggers were compared read only with an isolated build of
the same queue: all matched. At the end, production and that build had the same text for all 1,807 public functions
(aggregate `11da3c96...`) and the same fingerprint (7,127 items, `1e47e176...`). No business row was written (archive
rows only: 10); no live switch changed (`payments_live` and `voice_samples_live` were already on); nothing was sent.

**Who it touched.** Production then had 6 past appointments and none in the future, no billing periods, packs, phone
numbers, trials, milestones, time off requests or checkouts, and 1 open invitation. A backup of the 25 replaced
functions (exact text, md5s equal to production's) was kept outside the repository.

**What happened on the way.** The first try at `zella_onboarding_pack_90_days` through the Supabase connection on
15 Dec timed out on the connection's own confirmation prompt, unanswered; it changed nothing (checked read only).
The owner then held the batch overnight; on 16 Dec production and the file were checked unchanged first, then it was
applied. Lesson: when a file goes through the connection, tell the owner before the call that a confirmation prompt
will appear.

**Tests.** `tests/lib/live_check.sh`: PASS, 256 of 256 groups, 7,127 items (isolated local test database). Suites, on
the same queue before recording: datetime 292/0, pack_90_days 24/0, onboarding_pack_90_days 37/0,
extra_line_money_rules 68/0 (needs `deno`), billing_migration_order 64/1 (its own step undoing older applied files is
refused by the D-119 rollback approval guard; not a batch 3 file). The suites that start from
`tests/lib/pending_until.sh <applied file>` still refuse once their file is recorded (see the batch 2 entry).
