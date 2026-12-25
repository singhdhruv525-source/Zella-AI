# 25 Dec 2026: two suites went red when their files were recorded as applied

**What was red on main.** Both files went into `sql/MANIFEST` on 24 Dec 2026, and their tests still built production now and then
applied the file again, as if it were not there:

- `tests/industry_crm_dashboard/run.sh` (`sql/zella_industry_crm_dashboard.sql`): 14 failed, from "a database without the file to start with:
  got '4', want '0'" on. The file fills each industry's dashboard once, for the industries it finds, and the suite put its 28 industries in
  after the file had already run, so all 28 read `crm`.
- `tests/industry_crm_dashboard/function.sh`, the same file through the real edge function: 6 failed, for the same reason. Nobody had
  named this one; it showed when it was run.
- `tests/security_fixes/receptionist_problem_privacy.sh` (`sql/zella_receptionist_problem_privacy.sql`): 13 failed, from "before: only 0
  cases fail without the file" on, then its rollback and reset cases. Its claim test (`receptionist_problem_privacy_claim.sh`) was red with it.

No fault in production: the files and what they do are as applied. Only the tests assumed a database without them.

**What changed.** All three run in two parts now (`tests/lib/own_state.sh`), as every other applied file's suite does: production just before
the file, where everything runs as when it was built, then production now, where nothing is applied, changed for a refusal or rolled back.
No check was taken out; the checks on production now assert the applied state.

- `industry_crm_dashboard/run.sh`: 86 checks before the file, 68 on production now. Part 1 only (22): no file to start with, the three
  applies and the refusal outside read committed; the fill of this suite's 28 industries and the respelling of its three starting records
  (five checks), which the file does once to the rows it finds; the CRM's read compared with the one before the file; the rollback and the
  guards. Production now checks the same on the copy's own rows instead: its 19 industries have the family 18.4a.3 gives each slug, its
  two starting records that held "Cancelled" changed in that label only (the archive has them as they were), the five functions have this
  file's fingerprints, and the 28 industries seeded after the file all start with CRM. Then the two industries the checks use get their
  family by hand, and every other check runs as in part 1.
- `industry_crm_dashboard/function.sh`: 15 checks before the file, 13 on production now (the two answers before the migration are part 1 only).
- `receptionist_problem_privacy.sh`: 76 checks before the file (after its gap of 8 failing member cases), 25 on production now: the status
  function is this file's and its original is in the archive, all 19 member and column cases, and the four column checks that must fail
  with one grant taken away or added. Part 1 only (51): each refusal of the file and of its rollback, the rollbacks and re-applies, and
  "no row changed or removed", which asks what the file and its rollback did to the rows.
- Its harness and its claim test run the part on production now alone (`NOW=1`), under their own names (`ZRECERR_DB`, new: `ZTEST_DB` names
  part 1's database only). The claim test's second builder now starts when the suite first reads the function's fingerprint, since nothing
  is applied in that part.

**Proof (isolated local test databases, 25 Dec 2026).** On PostgreSQL 16 and on 17.6 with `ZPG_COLLATION=icu:und`, the same numbers on both:
`run.sh` 86 and 68 passed, `function.sh` 15 and 13, `receptionist_problem_privacy.sh` 76 and 25, its harness 5, its claim test 12; 0 failed.
`BEFORE=1 tests/industry_crm_dashboard/run.sh` fails as it should (14 passed, 55 failed). A planted fault on the copy of production now
fails each suite's second part (`tests/lib/plant.sh industry_crm_dashboard`: undone, refusals, open and missing are all caught; for the
receptionist file, the table wide SELECT given back, and the function put back to the archived version).

**Lesson.** When a file's name goes into `sql/MANIFEST`, its suite moves to `tests/lib/own_state.sh` in the same pull request, and so does
every other script that applies that file (`function.sh`, a load test, a clean-up test: `grep -rl "sql/<name>.sql" tests`). A suite that
builds production now and applies its own file is red from that commit on. What the file does once to the rows it finds (a fill, a
respelling) can't be checked on rows the suite adds afterwards: check it on the copy's own rows.
