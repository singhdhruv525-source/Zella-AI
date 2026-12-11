# One-part deploy operator (owner approved 9 Dec: 98-file deploy, one confirmation prompt per part)

**Record only, do not run again.** All 98 files are applied. Parts B1 and B2 went in with this procedure; the owner
then pasted B3 to B5 into the Supabase SQL editor themselves, which writes no `schema_migrations` row (HANDOFF section 2,
`deploy-log.md`). So step 2's "newest migration is the previous part's" check and step 3's apply do not describe B3 to
B5, and running this procedure now would try to apply applied files again. Check production with the fingerprint
instead (`fingerprint-query.sql`).
Supabase project pffqxlumqhjdbzvvoszm. Scratchpad = /tmp/claude-0/-home-user-zella-ai/58823c8d-9af3-5361-a674-6d6aa3bb79c6/scratchpad.
Parts (in order): b3_part1..4, b4_part1..5, b5_part1..2 in deploy-plan/. Migration name = zella_max_<part> (e.g. zella_max_b3_part1).
Expected file md5s: see deploy-plan/parts.md5.
Steps for YOUR part:
1. md5 of the part file must equal parts.md5; else STOP.
2. Read-only pre-checks (mcp__Supabase__execute_sql): the newest migration in supabase_migrations.schema_migrations must be the PREVIOUS part's (zella_max_b2_part4 for b3_part1; otherwise the part before yours); busy check `select count(*) from pg_stat_activity where state <> 'idle' and xact_start < now() - interval '1 minute'` = 0; every platform_settings key ending _live is false. Bad Gateway on a READ-ONLY query: re-run once.
3. SendMessage "main": "<part> ready (files a-b), confirm prompt coming"; then mcp__Supabase__apply_migration name zella_max_<part>, query = the part file's exact full text (read whole, unchanged; never truncate/retype/split).
4. Apply error or timeout: DO NOT retry; check read-only whether it is in schema_migrations and whether md5(statements) = file md5; report.
5. After success: stored md5 = file md5; _live still false; busy 0. If your part is the LAST of its batch (b3_part4, b4_part5, b5_part2): run the batch post-check: fingerprint via exact text of scratchpad/fpq.sql must equal the plan (B3 256/6041/dd12a014e3ead7bbecbbd0906d0c14e5, B4 256/6433/d5c04272e613510e96ebdfa50f011207, B5 256/6530/5020a1bbbcf2adee03aa55f46eac0e0d), and every signature|md5 in logs-9dec-max/postcheck-bN.txt must match (adapt scratchpad/pc_b2_query.sql). Mismatch: STOP, never roll back.
6. Append an entry to deploy-plan/deploy-log.md (PASS/STOP, migration version, md5s, counts only) and report back. Do nothing else.
Rules: production reads = catalog/counts/md5 only; no customer rows or secrets; no switches; no sends; no commits.
