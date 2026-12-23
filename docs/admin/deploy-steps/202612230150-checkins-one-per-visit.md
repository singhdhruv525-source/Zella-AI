# Check-ins: at most 1 per visit (D-104): deploy steps

## Check-ins: at most 1 per visit (owner decision PL7, 5 Dec 2026, D-104)

`sql/zella_checkins_one_per_visit.sql` is built, not applied. It changes seven functions, adds one trigger (a retried
check-in is checked too), two server-only helpers (`zella_is_visit_checkin`, `zella_checkin_visit_taken`: one rule for
the trigger and Zella Voice's admin retry check) and one empty column (`message_drafts.review_request`, a draft's own
mark that it asks for a review), and rewrites no row (`DB-5`). It depends only on production (md5 checked), except
`zella_admin_message_retry_check`, which it accepts as production has it or as `sql/zella_brand_name_full.sql` leaves
it (applied to production since; its rollback refuses while this file is applied: roll this one back first), and
`zella_message_policy_trg`, which it accepts as production has it or as `sql/zella_text_unknown.sql` (#950) leaves it.
**Order (23 Dec 2026): `sql/zella_text_unknown.sql` goes first.** It refuses (`VERSION_MISMATCH`) once this file is applied,
and this file is rolled back before it. A check-in whose text may have gone (`unknown`, #950) counts as the visit's. CodeAnt on #285 (8 Dec 2026): a work order's or job's
"service completed" check-in now names the booking linked to it (`appointments.record_id`), so that booking gets no
second check-in after the customer window; a draft made from a message with the review link keeps its review mark
when the link changes or is removed before approval; and the admin retry check says "They already had a check in
after their visit." instead of offering a retry the trigger refuses. Each step needs the owner's approval (`NN-4`):

1. Read only, before applying: how many businesses saved "a check-in after every visit". It returns one count and
   nothing else:
   `select count(*) from public.businesses where setup_data -> 'message_policy' ->> 'after_visit' = 'all';`
   Their saved value is kept as it is and has no effect after step 2: those businesses get one check-in per visit, like
   every other business. Proposed: tell each of them (the owner or support, not an automatic message) before step 2.
   Also read only: check-ins queued before the file that it can't tie to their visit, or that sit beside another
   check-in for their visit. The file refuses with `CHECKINS_QUEUED` while any is pending (nothing changes); apply it
   once they have gone, or once a person has ended them with the owner's approval:
   `select count(*) from public.followup_tasks t where t.status = 'pending' and t.customer_id is not null and (t.kind in
   ('feedback_request', 'post_appointment_follow_up', 'service_completed') or (t.kind = 'record_status_update' and
   coalesce(t.vars ->> 'record_title', '') = 'your visit' and not coalesce((t.vars ->> 'review')::boolean, false))) and
   (t.appointment_id is null or exists (select 1 from public.followup_tasks f where f.business_id = t.business_id and
   f.customer_id = t.customer_id and f.appointment_id = t.appointment_id and f.id <> t.id and f.status in ('pending',
   'in_progress', 'done', 'unknown') and (f.kind in ('feedback_request', 'post_appointment_follow_up', 'service_completed') or
   (f.kind = 'record_status_update' and coalesce(f.vars ->> 'record_title', '') = 'your visit' and not
   coalesce((f.vars ->> 'review')::boolean, false)))));` is 0. The file locks `followup_tasks` against writes (reads go
   on) while it checks and changes the rule, so new messages wait for that part only. Adding the column takes an
   access exclusive lock on `message_drafts` under the same 2 second wait. It waits at most 2 seconds for
   that lock (`lock_timeout`), since appointment triggers write `followup_tasks` for the AI receptionist's bookings
   (AI-12), and the check for queued check-ins under it stops after 2 seconds (`statement_timeout`): if it stops with
   either timeout, nothing changed; run it again a little later. Its retry trigger is made with `CREATE OR REPLACE
   TRIGGER` under that same lock, so a re-run never takes an access exclusive lock or waits behind a reader.
2. Apply `sql/zella_checkins_one_per_visit.sql`. Verify: the md5s in the file's VERIFY line, and
   `select public.zella_message_policy_for(id) ->> 'after_visit' from public.businesses limit 5;` reads `one`.
3. Rollback if needed: `sql/rollback/zella_checkins_one_per_visit_rollback.sql` (refuses if any of the seven functions,
   the two helpers or the trigger changed since, `ROLLBACK_DRIFT`; runs each archived original only when its stored md5 and text md5 are production's,
   `ROLLBACK_ARCHIVE_MISSING` without its row; the retry check comes back as the version this file edited, production's
   or `sql/zella_brand_name_full.sql`'s). It runs and deletes only the archive rows of its seven functions, then drops
   the trigger, the helpers and the column, the column only when this file created it (recorded in
   `zella_function_archive`; one already there is kept). The drafts' review marks are lost with the column: drafts
   still pending then are judged by production's `zella_decide_draft` again; an
   archive row under the file's name for any other function makes it refuse (`ROLLBACK_DRIFT`) and is kept. Its
   `DROP TRIGGER` takes an access exclusive lock on `followup_tasks` and waits at most 2 seconds for it (`lock_timeout`,
   AI-12): if it stops with a lock timeout, nothing changed; run it again a little later.
