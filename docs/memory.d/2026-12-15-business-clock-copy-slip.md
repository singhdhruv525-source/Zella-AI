# 15 Dec 2026: deploy batch 1 stopped after change 4 (a copying slip), on hold

**What happened.** Deploy batch 1 (owner approved, 7 files, through the Supabase connection). Changes 1 to 3 were
applied and checked (migration log 20261215150218, 20261215150415, 20261215150512). Change 4,
`sql/zella_business_clock.sql` (88 KB), was applied as migration log 20261215152054. The Supabase connection needs each
file's text sent by hand, and one slip went in: in `zella_admin_scheduler_health()`, `jsonb_each(v_jobs) e(k, v)` where
the file has `jsonb_each(v_intents) e(k, v)`. Checked read only: the stored migration text with that one substring put
back hashes exactly as main's file from `begin;`; the other 35 functions match the tested md5s and the time zone
trigger exists. Effect: the admin Scheduler health view fails (jsonb_each of an array), and
`zella_business_clock_rollback.sql` refuses (`ROLLBACK_DRIFT`) until it is fixed. Nothing customer facing, no job, no
switch, nothing sent. The owner then pasted changes 5 to 7 into the SQL editor (each checked read only against an
isolated build); batch 1 is recorded as applied on `claude/batch1-applied-docs`.

**Now.** `sql/zella_scheduler_health_fix.sql` (built here, tested on the isolated copy) needs review and the owner's
yes. Until it is applied, `sql/live/production_text.sql` makes the same slip on the isolated build; its pull request
that records the fix as applied removes that block.

**Lesson.** Never send a large file's text by hand without checking it first. Before each apply through the Supabase
connection, check the text read only (`select md5($zz$...$zz$ || E'\n')` against the file's md5 from `begin;`), or give
the owner the exact file to paste into the SQL editor (the owner offered this on 15 Dec 2026 for the large files). An
after the fact check finds a slip only once it is live.
