## Purpose

Text alerts to a business's own team (urgent alerts texted to owners and admins who turned text alerts on) now record a dry run while texting is off, and an emergency is never texted. Owner decisions, 4 Dec 2026. Rules: `ARC-8`, `AUT-4`, `ARC-4`, `DB-3`, `DB-4`, `TEN-7`.

**Before:** while `sms_live` was off, or no sender number was set, urgent alerts were still marked `pending` for a text. `zella_claim_staff_sms` returned nothing, and the dispatcher never woke the worker. So the rows sat pending and expired after 6 hours, with no dry run and no reason.

## What changes (`sql/zella_staff_sms_dry_run.sql`, new migration, nothing applied)

- `staff_notifications.sms_status` also allows `dry_run`. A new column, `sms_reason`, records why a text alert was not sent: `sms_live_off`, `no_sender`, `business_inactive`, `hourly_limit`, `emergency_not_texted`.
- `zella_staff_sms_off_reason()` is the one place for the switch check. It is server only.
- `zella_mark_staff_sms` (the insert trigger):
  - While texting is off, an alert that would be texted is recorded at once as `dry_run` with its reason, so nothing waits for a worker that never comes.
  - `emergency_call` is never marked for a text, even when `zella.notify_via` says `sms`.
  - Everything else is production's version.
- `zella_claim_staff_sms`:
  - While texting is off, each due alert is recorded as `dry_run` with its reason (at most `p_limit` per call), and nothing is handed out.
  - While it is on, the claim works as today: the same people, the Zella Voice platform number as sender (owner, 4 Dec 2026), and the same cap of 5 per business per hour.
  - Skips now keep a reason.
  - An emergency still waiting from before this file is skipped, never texted.
- Version guard: both functions must be production's versions (md5 31ec5d25 and 05a0f70f, archived first) or this file's. The status check must be production's or this file's. Anything else stops the file with `VERSION_MISMATCH`. The file is safe to run twice.

**Unchanged:** the dispatcher (`zella_dispatch_n8n`, so the guard in `sql/zella_event_dispatch.sql` still matches) and the n8n Staff Texts workflow.

**Separate, later work, not in this PR:**
- push notifications to phones (D-40, no push setup exists yet);
- the 15 minute emergency re-alert (`sql/zella_emergency_ack.sql`, built, not applied);
- the emergency alert email to the business (its own PR).

## Tests (isolated Postgres only)

`tests/staff_sms_dry_run/run.sh`: 6 PASS.
- The test fails on production's state without the file.
- It passes with the file applied twice. It covers:
  - switch off: recorded as `dry_run:sms_live_off`, nothing queued;
  - switched off after marking: the claim records the dry run;
  - no sender: `dry_run:no_sender`;
  - switch on: queued once, from the platform number, and a second claim queues nothing;
  - the cap: the 6th text in an hour is skipped with `hourly_limit`;
  - the other business still gets its text in the same claim;
  - an emergency is never marked (switch on, switch off, and `notify_via` sms), and an old waiting emergency is skipped;
  - info notices are not marked;
  - the claim and the reason are not callable by `authenticated` or `anon`.
- The rollback, run twice, restores production's structure exactly (fingerprint).
- The file applies again after the rollback.
- The rollback keeps recorded rows: `dry_run` becomes `skipped`, and the reason is kept.
- A changed function stops the rollback, and nothing changes.
- A changed function stops the file.

`tests/security/run.sh`: ALL PASSED (58 PASS). This file is not in that suite's migration list: the suite restores the baseline plus its own list, which has no `zella_function_archive`, so the file's guard would refuse there.

## Production impact

None until the owner approves applying it (`NN-4`). After that, with texting off as it is today, urgent team alerts show as dry runs with a reason instead of sitting pending. No text is sent.

**Warning:** never re-run `sql/zella_notify_via.sql` or `sql/zella_staff_sms.sql` after this file. They are not in `sql/MANIFEST`, their content is live through the baseline, they have no version guard, and they would put the old functions back.

## Rollback

`sql/rollback/zella_staff_sms_dry_run_rollback.sql` restores both functions exactly from the archive and refuses on drift. It also:
- drops the helper;
- restores the status check;
- turns `dry_run` rows into `skipped` with their reason kept;
- drops `sms_reason` only while no row holds a reason.

## Docs

`docs/ARCHITECTURE.md` (REQ-COM-ISO-09), `docs/SCHEMA_STATUS.md`, `docs/admin/DEPLOY_ORDER.md`, `docs/MEMORY.md` §5.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
