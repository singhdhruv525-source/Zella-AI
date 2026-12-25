# What a support ticket says, only with Support access (25 Dec 2026, audit)

A support ticket's subject is the business's own words. Support shows a ticket only to an admin with `support.manage`; three other reads
showed the subject without it (`docs/memory.d/2026-12-25-ticket-subjects.md`). Three parts, in this order, each with the owner's approval
of its own (`NN-4`). Nothing is sent to anybody, no money moves and no row is changed or deleted by any of them.

## 1. The database: `sql/zella_ticket_subjects.sql`

It follows no other pending file. It replaces `zella_support_ticket_alert_trg`, `zella_claim_admin_alert_email` and `zella_admin_call_detail`
(each must be production's version or `VERSION_MISMATCH` changes nothing), adds `zella_alert_ticket_words`, `zella_admin_alerts_left_out` and
the policy `zella_ticket_alert_words` on `platform_alerts`.

1. Read first, so the effect is known: `select kind, status, count(*) from public.platform_alerts where kind in ('support_urgent_ticket', 'support_cancellation_request', 'support_plan_change_request') group by 1, 2`.
   These are the alerts that may hold a subject. They stay as they are in the table.
2. Apply the file at read committed.
3. Check (reads): `select count(*) from pg_policies where tablename = 'platform_alerts' and policyname = 'zella_ticket_alert_words'` gives 1;
   `select public.zella_alert_ticket_words('support_urgent_ticket', '{}'), public.zella_alert_ticket_words('support_urgent_ticket', '{"words": "none"}'), public.zella_alert_ticket_words('provider_down', '{}')`
   gives `t`, `f`, `f`; the fingerprint is captured again.

What changes at once, with the older edge function and web app still running:

- a new urgent, cancellation or plan change request raises an alert that names the business and the ticket ("Maple Salon. Ticket ZV 1A2B3C4D,
  in Support."), for every admin as before;
- the bell no longer lists an alert from before this file to an admin without `support.manage`, and does not yet say so (the older web app
  does not ask how many are kept back): it may read "All systems calm" over one. Deploy part 3 soon after;
- the alert email leaves the detail of such an alert out;
- **not yet closed:** the alerts list of `owner-provision-business` (`alerts_list`, `businesses.view`) still sends the old details, and the
  audit log, its export and a business's activity still send a ticket's subject with `audit.view`, until part 2.

## 2. The edge function `owner-provision-business`

No other function changes. It does not depend on part 1 and may go first: without the SQL file no alert is marked, so it treats every
support ticket alert as one that may hold words.

After it, for an admin without `support.manage`: an audit entry about a ticket (`business.request_*`, `ticket.*`, record `support_ticket`)
says "Not shown. Needs Support access." where a field held words, with `ticket_words_hidden: true`, in `audit_logs`, `audit_export` and
`business_detail`'s activity; `alerts_list` says the same in the detail of an alert from before part 1. Each answer says so
(`ticketWordsShown`, `activityTicketWordsShown`, `ticketWordsHiddenRows`). With `support.manage` every answer is as before.

Check after: as an admin with `audit.view` and without `support.manage`, open Audit logs, filter Record to Support ticket and open an entry:
the subject reads "Not shown. Needs Support access.". As a Zella Voice owner the subject is there.

An older web app with the new function shows "Subject: Not shown. Needs Support access." in the entry and in a business's activity, and the
raw record still says it is exactly what was stored, which is not so for those entries until part 3.

## 3. The web app

The Audit logs entry, a business's Activity list and the bell say "You need Support access to see what a ticket says." where words were left
out; the export's notice says in how many entries. The newer web app with an older function or database shows everything as before: it only
reads what the server marks, and the bell says nothing when `zella_admin_alerts_left_out` is not there.

## Record it

The row to `docs/SCHEMA_STATUS.md`, the name to `sql/MANIFEST`, the order file deleted, production's fingerprint captured again,
`docs/BACKEND_SCHEMA.md` regenerated in that pull request.

## Rollback

The web app first, then the edge function to its earlier version (that shows the subjects again to admins without Support access), then
`sql/rollback/zella_ticket_subjects_rollback.sql` (exact, safe to run twice; `ROLLBACK_DRIFT` changes nothing). After it an alert again
holds the start of the subject and every admin reads it, so roll back only for a fault. No data is touched: an alert written meanwhile keeps
its detail without the subject.
