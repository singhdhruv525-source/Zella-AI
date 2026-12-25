# 25 Dec 2026: a review of the erasure and export pull requests (#692, #696, #269). Built, not applied

Eight points were raised. Two were real gaps and are fixed. Two were not reachable today and are closed as hardening.
Four pointed at code that is no longer in the branches. A ninth, found during the work and confirmed by a second
reviewer, was a real gap and is fixed too. Each change has a test that failed first.

- **#692, the export's file list.** `zella_export_files` listed every record file whose row was not removed, so a file the
  content check refused, and one not checked yet, went into a whole business export. It now lists a record file only while
  its row is `ready`. Fingerprint `47c98f01` -> `7886e278` (`tests/erase_customer_export_copies/files.sql`).
- **#696, workflow runs (hardening, not a leak today).** The erasure redacted a run's steps but left `current_step` and
  `provider_refs`. Today the only caller, the n8n event router, passes the last step's fixed name and never passes provider
  references (`n8n/src/build.mjs`, `n8n/src/router-result.js`), so neither held a customer's words. But
  `zella_finish_execution` stores whatever it is given, and the erasure already treats the steps that way. The step is now
  cleared and the references redacted, not emptied: same shape and keys, so which provider was called stays known and the
  retry checks that read `provider_refs` still see that a provider received a request. The function's
  fingerprints changed for this, and again for the retry fix below, which has the ones that stand.
  `tests/erase_customer_unkeyed_copies/race.sh` used to say the erasure keeps
  provider references: that note is gone.
- **#269, closing the mailed pop-up (hardening).** Through the API a password only session of an owner with a second
  factor was already refused before any function ran (`zella_pre_request`). `zella_owner_export_seen` itself had no
  `zella_mfa_satisfied()` check, unlike the owner's other functions in the file. It now refuses such a session itself and
  records nothing. Fingerprint `54510370` -> `0836b719` (`tests/export_owner_delivery/cases.sql`, which calls the function
  in the database, past the API's check).
- **#269, the admin list of exports.** `export_status` returned `decision_reason` as stored to everyone with
  `security.view`. It is free text from before owners asked for their own exports, and the page never showed it. It is no
  longer read or returned (`owner-provision-business/lifecycle_test.ts`).
- **Not in the branches any more:** the admin download dialog whose words about how long its links work were questioned
  (removed with staff downloads, D-84), and the owner's three screens (`OwnerExport.jsx`, `ExportMailedNotice.jsx`,
  `ExportLinkPage.jsx`: left out of #269 until their mock-up is approved). The points about them (a qualified promise, the
  export id's shape, clearing the notice only once the server confirms, 44px touch targets) are for those screens when they
  are built. The email's "works for 24 hours" follows D-368, and the link's endpoint answers a link that ended early in
  plain words, with how to ask for a new export (`export-link/logic.ts`).
- **#696, retries after an erasure (a real gap, found while fixing the above).** With a run's steps redacted, their
  statuses read `[removed]`, so the retries' check "a step already succeeded" counted none. A failed event stayed failed
  and its dead letter stayed open. An event whose run had already sent a text could then be sent back to run on a
  redacted payload, three ways: `zella_retry_event`, `zella_admin_run_retry` (it also takes a rejected event, so one the
  erasure had rejected with a failed run behind it) and the business's own `zella_retry_dead_letter`, which checks
  nothing about the event (it does with `sql/zella_dead_letter_retry.sql`, built, not applied). All three are live, so
  none is edited. The erasure makes the event final instead: a failed
  event is rejected too and marked `customer_erased`; its failed runs are cancelled; its dead letters lose their reason
  and the open ones are dismissed; and the new trigger `zella_erased_event_final` on `automation_events` refuses a change
  of such an event's status, which also stops a retry that read the event before the erasure and waited for its lock
  (without the trigger, `zella_admin_run_retry` put the event back in that case). A customer who was not erased is
  retried as before. `zella_erase_customer_records` is now `c163796f` after #696, `71910c4d` after #698 and `bbe17e9c`
  after #700; the trigger function is `bc2863bd`. Tests: `tests/erase_customer_unkeyed_copies/retry.sql` and `race.sh`,
  red first.
- **#692, its rollback (CodeAnt Security nitpick).** The rollback puts production's `zella_export_files` back, which
  lists every stored object. An erased customer's removed file, or one the content check refused, whose object still
  waits for the clean up would be offered to an export again. The rollback now refuses (`ROLLBACK_BLOCKED`) while such a
  file is still stored and runs once the clean up has deleted them (replaced the same day by one complete condition, and
  the clean up runs on no schedule: see the fourth round below). A refusal while any export is being made was
  considered and left out: it adds nothing once no such file is stored, and the rollback race test needs the rollback
  to go ahead beside a running export that no erasure marked (`tests/erase_customer_export_copies/run.sh`, red first).
- **Seen, not changed:** `zella_admin_run_reviewed` sets a dead letter's status to `resolved`, which the table's check
  does not allow (`open`, `retried`, `dismissed`), so marking a failed run reviewed fails when its event has a dead
  letter (tried on an isolated copy of production), and `zella_retry_dead_letter` puts any event back without looking at
  its status or its runs, also for a customer who was not erased. Both are live and outside this stack. Both have their
  fix since: `sql/zella_dead_letter_retry.sql`, built, not applied (`docs/memory.d/2026-12-25-dead-letter-retry.md`). It
  applies before or after this stack's files and changes none of their functions.
- **Lesson:** a state that must be final is made final where it is stored, not by each reader's check: three functions
  could put an event back, and one of them was not in the review.
- **Lesson:** a fingerprint that changes low in a stack changes every guard above it. Each was found by searching for the
  old value in `sql/`, `tests/` and `docs/`, and each file was applied and rolled back on a scratch copy before its suite ran.

**Third round, 25 Dec 2026 (CodeAnt on the new heads).**

- #698: a consent the erased person gave for someone else stays and still names them as the giver; a reason typed when it is revoked later
  was stored. `zella_consent_revoke` now waits for the giver's erasure too and throws that reason away (`tests/erase_customer_other_refs/late_text.sql`
  failed in all three cases before the fix).
- #269, the export email: the sender escaped only the link's first `&` for the HTML copy and checked only the start of the app address. The
  app address is a server setting, so nobody outside could use it; still, the whole link is now escaped, and an app address with a quote, a
  bracket, `&`, `?`, `#`, a backslash or a space makes no link and sends nothing (`platform-emails/logic_test.ts`, which failed first).
- The screen's "Until <date>" beside a ready export is the export's own end, read from the database, and an erasure sets the export to
  ended in the same step, so the screen never shows a time that an erasure breaks. The email promised "works for 24 hours", which an
  erasure can cut short: it now says "works for up to 24 hours" (#269), and a link that ended earlier opens the page's own sentence
  ("This link has stopped working, because the export it opened has ended.").

**Fourth round, 25 Dec 2026 (the audit's ruling on #692's rollback, and main's fifteen applied files).**

- **#692's rollback, one complete condition.** The guard counted only removed and refused rows whose object was stored. The
  audit showed on copies that the rollback then ran with an upload not checked yet (`pending`, `checking`) or an object with
  no row stored, and production's file list, which the rollback puts back, offers those to an export. It now refuses
  (`ROLLBACK_BLOCKED`, with the count) while any object in the `record-files` bucket has no `crm_record_files` row that is
  `ready`, matched by path as `zella_export_files` matches: exactly what the restored list offers and this file's does
  not. No guard about exports approved or running was added. Tests: one case per state (checking, pending, purged with
  the object still stored, rejected, removed, no row), each on its own copy; red first against the old guard (58 passed,
  6 failed on the isolated PostgreSQL 16 server: the rollback ran with a checking file, a pending file and an object
  with no row; the other three were the old message), then 64 passed on both isolated servers.
- **The record-files clean-up is not scheduled in production yet.** No cron job and no workflow calls the `cleanup`
  action of the `record-files` function (`zella_record_file_cleanup`). So the rollback's message, its header and the
  deploy steps no longer say a clean-up will delete the files. They name what a person does before the rollback: delete
  the listed objects from storage, by running the clean-up by hand, and by a manual delete for an object whose row has
  `purged_at` set but which is still stored (the clean-up never lists those), then run the rollback again. A separate
  change will add the schedule, off until the owner approves it.
- **The suites' two earlier states.** After main recorded fifteen files as applied (25 Dec 2026), five suites were red in
  their "#728 rolled back" and "zella_staff_own_work rolled back" cases: `erase_customer_call_metadata` (6),
  `erase_customer_export_copies` (4), `erase_customer_unkeyed_copies` (4), `erase_customer_other_refs` (4) and
  `export_file_purge` (1). Not a product fault: the cases ran `zella_merge_keeps_opt_out_rollback.sql` and
  `zella_staff_own_work_rollback.sql` on production now, and both refuse now (`ROLLBACK_DRIFT`), because the new files
  replaced `zella_merge_customers` and `zella_complete_task`. Each case is now built as production just before the file
  (`tests/lib/build_live.sh --until`), with every check kept. One expected value changed: #255 came before #728, so the
  state before #255 has `zella_erase_customer` before #728 too (`a278daab` after the files, where the old case had
  `e41f3d8b`). Each suite was fixed on the branch where it first exists (#692: the first two; #696; #698; #700).
- **Lesson:** a test that reaches an earlier state by running an applied file's rollback breaks as soon as a later file
  replaces what that rollback checks. Build the state before the file instead.

**Fifth round, 25 Dec 2026 (CodeAnt on #269 at 2090c319a).** The app address check let a name before an `@` through
(`https://trusted.example@evil.example` is evil.example). Reachable only by someone who can change the server setting, hardened all the same: an
address with an `@`, or one the URL parser reads with a user name or password, makes no link and nothing is sent (four addresses added to the
refusal test, which failed first). Three other notes named screens (`ExportLinkPage.jsx`, `ExportMailedNotice.jsx`, `OwnerExport.jsx`) that are
not on the branch: they were taken out until the owner approves their mock-up, so the notes go into that build: the notice clears only once
the server recorded it, the export id is checked with the endpoint's full shape, and every button is at least 44px on a phone.
