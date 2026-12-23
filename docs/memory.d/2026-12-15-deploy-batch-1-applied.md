# 15 Dec 2026: deploy batch 1 applied to production (owner approved), one known slip

**Live now.** The seven files of deploy batch 1, in this order: `zella_plan_limits_closed` (migration log
20261215150218), `zella_industry_launch_gate` (20261215150415), `zella_document_second_person` (20261215150512),
`zella_business_clock` (20261215152054), each through the Supabase connection; then `zella_tool_policy_shared`,
`zella_caller_lead_match_guard` and `zella_emergency_alert_email`, pasted by the owner into the SQL editor (no migration
log entry; `sql/MANIFEST` is their record). For files 2 and 3 only the header comment above `begin;` was shortened.
Checked read only after each file and at the end: 43 of the 44 tested function md5s match; the time zone trigger
`zella_business_timezone_check` exists; the function archive holds the earlier versions for each rollback. No live
switch was changed (`payments_live` and `voice_samples_live` were already on, since 12 Dec and 28 Nov), nothing was
sent.

**The one difference.** `zella_admin_scheduler_health()` carries a copying slip from file 4 (live md5 `1cda0f9a...`,
tested `d48abcf8...`; see `2026-12-15-business-clock-copy-slip.md` on the fix branch). The admin Scheduler health view
fails until `sql/zella_scheduler_health_fix.sql` (branch `claude/scheduler-health-fix`) is reviewed and applied with
the owner's approval. `sql/live/production_text.sql` makes the same slip on the isolated build, so the build equals
production; remove that block when the fix is recorded as applied.

**Test tooling.** `tests/lib/build_live.sh` now runs `sql/live/production_text.sql` after every manifest file instead
of once at the end: `zella_business_clock`'s md5 guards need production's comment-free text of the functions before
it, which the end-only run gave too late once the file joined the manifest. Each block still acts only on the
repository's exact version. `tests/lib/live_check.sh`: PASS, 256 of 256 groups, 7,110 items (isolated local test
database, against `sql/live/production.fingerprint` captured read only on production after batch 1).

**Lesson.** Large files: the owner pastes the exact file into the SQL editor (it worked cleanly for files 5 to 7), and
each file is checked read only against an isolated build of the same queue before the next one is handed over.
