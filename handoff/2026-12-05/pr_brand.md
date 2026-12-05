## What changed

The request (BRD-1, NN-12) named `zella_claim_owner_emails`, which ends staff notification emails with "Open Zella to see the details." and sends from "Zella".

**That function no longer does this in production.**
- On an isolated copy of production's structure (`tests/lib/build_live.sh` from `sql/MANIFEST`, 5 Dec 2026), it is retired: it returns `[]`, since `sql/zella_email_delivery.sql`, and has no brand text left (md5 `1ab71578…`).
- The old wording is only in `sql/zella_owner_emails.sql`, an applied migration. Applied migrations are never edited (DB-7). `sql/zella_brand_name.sql` had already fixed it before the function was retired.
- Notification emails now go through `zella_claim_notification_emails` and the platform-emails edge function, which already says "Open Zella Voice to see the details."
- No open PR replaces `zella_claim_owner_emails`.

**The wider check found more.** I read every function on that copy: **18 live functions still say "Zella" alone** in notices that staff and owners read. Running sentences like "Zella tried …" and "Zella lost access …" had been left in the short form by `sql/zella_brand_name.sql`, which BRD-1 doesn't allow.

`sql/zella_brand_name_full.sql` replaces exactly one phrase in each of **16** of them (two phrases in `zella_website_record_page`). It changes the wording only, never anything else in a body:

| Function | Now says |
|---|---|
| `zella_admin_message_retry_check` | Only messages Zella Voice sent can be retried. |
| `zella_business_welcome` | … open Zella Voice and go to Settings. |
| `zella_calendar_mark_error` | Zella Voice lost access to your calendar … |
| `zella_capture_lead` | Zella Voice found more than one possible match … |
| `zella_check_milestones` | Zella Voice is on the line for you. … |
| `zella_config_migration_apply` | Zella Voice brought these setup answers into your receptionist: … |
| `zella_detect_transfer_failures` | … so Zella Voice is now sending callers to your backup route. |
| `zella_finish_calendar_sync` | Zella Voice could not copy a booking to your calendar. … |
| `zella_meta_fail_event` | … check the Meta connection in Zella Voice. |
| `zella_meta_record_check` | Zella Voice lost access to your page … |
| `zella_performance_review` | … question(s) Zella Voice could not answer need your review. |
| `zella_record_callback_attempt` | Zella Voice tried N times without reaching them. |
| `zella_remind_integrations` | Zella Voice works best when these are connected. … |
| `zella_report_call_failure` | … Zella Voice has queued callbacks for them. |
| `zella_website_record_discovery` | Choose which ones Zella Voice may read. … |
| `zella_website_record_page` | the same, and "Zella Voice found answers on your website" |

The other 2 are changed by open PRs whose own versions already say "Zella Voice": `zella_review_ingest` (#267) and `zella_review_post_result` (#270). They are left to those PRs. #262 only calls `zella_capture_lead` and checks that it exists, so it is unaffected.

**How the file is guarded:**
- Each function must be production's version (md5 read from the copy; confirm against production read only before applying).
- It also accepts the versions left by the built, not applied `sql/zella_transfer_numbers_us.sql`, `sql/zella_contact_window.sql` and `sql/zella_business_clock.sql`. Those versions already say "Zella Voice" or have no such sentence, except `zella_config_migration_apply`, which is patched in both versions.
- A function already at this file's result is skipped.
- Each phrase must appear exactly once.
- Each original body is archived in `zella_function_archive` first.
- It runs at read committed under the `zella_schema_change` lock.
- Grants are unchanged (CREATE OR REPLACE). No table data changes.
- The rollback restores every archived body exactly, checked by md5, and removes the archive rows. It refuses if a function has changed since.

Order: if those three pending files go first, apply them before this one. Their own guards accept only production's versions, so after this file they would refuse (VERSION_MISMATCH, nothing changed). This is written in `docs/admin/DEPLOY_ORDER.md`.

**Other places checked:**
- `n8n/src`, `web/supabase/functions`: user-facing text already says "Zella Voice" (often `Zella&nbsp;Voice`). The only bare "Zella" left are internal n8n credential names (`Zella Supabase service role`, `Zella gateway secret`, `Zella Google mail client`, …) and the `Zella - Failure Alert` workflow name that its fixed id is derived from. Renaming these would unbind the live credentials or change the id, so they are not changed. Their names are visible only to operators in n8n.
- Table data on the production structure copy (every text, jsonb and array column of public tables): no bare "Zella". Rows added in production after the copy's migrations could not be checked from here.
- Docs: about 106 lines in `docs/*.md` say "Zella" alone (for example `docs/ZELLA_STATUS_LANGUAGE_GUIDE.md`). These are not templates and were not in the request, so they are not changed here.

## Tests

`tests/brand_name_full/run.sh`, on isolated copies of production's structure only: **16 passed, 0 failed**.
- Before the file: 16 functions say "Zella" alone, besides the 2 left to open PRs, and a business going live is told "open Zella".
- A changed function stops the file and nothing changes.
- The file applies twice, and all 16 functions end at the recorded md5s.
- After it: no bare "Zella" in any function except the 2 left to #267 and #270. A business going live is told "open Zella Voice and go to Settings." Every other function and every grant is unchanged. The 16 original bodies are archived.
- The rollback refuses a changed function and changes nothing. Run twice, it restores production's structure fingerprint exactly with no archive rows left. The file applies again.
- On a second copy with the pending chain applied (`zella_customer_timezone` … `zella_contact_window`, `zella_business_clock`, `zella_transfer_numbers_us`): the file applies twice, patches `zella_config_migration_apply`'s pending version, skips the 3 already fixed, leaves no bare "Zella", and rolls back exactly.

This suite was written after the migration, not before it. Its "before" checks run on production's version and confirm the problem; its "after" checks would fail without the file.

## Production impact and rollback

Nothing is applied by this PR. Applying it changes only the wording of staff and owner notices (NN-4: owner approval, backup before, proof after). Rollback: `sql/rollback/run.sh sql/rollback/zella_brand_name_full_rollback.sql …`.

Rules: BRD-1, NN-12, DB-1 to DB-4, DB-7, DB-13, NN-4, NN-10, QA-1.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
