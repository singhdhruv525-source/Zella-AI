# What a support ticket says, only with Support access (25 Dec 2026, audit)

A support ticket's subject is the business's own words. Support shows a ticket only to an admin with `support.manage`; other reads showed
the subject without it (`docs/memory.d/2026-12-25-ticket-subjects.md`). Three parts, in this order, each with the owner's approval of its
own (`NN-4`): **the edge function, then the web app, then the SQL file.** Nothing is sent to anybody, no money moves and no row is changed
or deleted by any of them.

Why this order: the SQL file's policy keeps an alert from before it away from the bell of an admin without Support access. Only the new
web app's bell asks how many are kept back and says so; an older one would say "All systems calm" over an alert it may not list, which is
not true (`NN-11`). So the web app that can say it is there first. Both new parts are right against the database as it is today.

## 1. The edge function `owner-provision-business`

No other function changes. It calls no new database function and reads no new column (`alerts_list` also reads `platform_alerts.meta`,
which is there), so it needs nothing from part 3.

After it, for an admin without `support.manage`:

- an audit entry about a ticket (`business.request_*`, `ticket.*`, record `support_ticket`) says "Not shown. Needs Support access." where a
  field held words, with `ticket_words_hidden: true`, in `audit_logs`, `audit_export` and `business_detail`'s activity;
- `alerts_list` says the same in the detail of every alert of the three support kinds. Until part 3 no alert is marked as holding no words,
  so every one of them is treated as one that may;
- each answer says so (`ticketWordsShown`; `ticketSubjectsShown` on a business's page, as for its ticket list since #1021; `ticketWordsHiddenRows`).

With `support.manage` every answer is as before.

Check after: as an admin with `audit.view` and without `support.manage`, open Audit logs, choose the action "Business reported an issue"
(or any other request a business sent) and open an entry: the subject reads "Not shown. Needs Support access.". As a Zella Voice owner the
subject is there. This is the same function #1021's steps deploy (`202612261100-integrations-page.md`): one deploy of the merged code covers both.

What the screens show meanwhile (older web app, older database): the entry and a business's activity read "Subject: Not shown. Needs
Support access."; the entry's raw record still says it is exactly what was stored, which is not so for those entries until part 2. The
bell is as today: it reads the alerts itself, so every admin still reads a subject in an urgent, cancellation or plan change alert.

## 2. The web app

The Audit logs entry, a business's Activity list and the bell say "You need Support access to see what a ticket says." where words were
left out; the export's notice says in how many entries.

Against the database as it is today the bell asks for `zella_admin_alerts_left_out`, which is not there yet: it takes that as nothing
left out, says nothing about it and shows no error (`bellLeftOut`, `web/tests/ticketWords.test.mjs`). That is true: until part 3 no alert
is kept from anybody, so "All systems calm" is said only when no alert is open. The browser's own console notes one refused request each
time the bell refreshes, until part 3.

What is still open after parts 1 and 2: the bell and the alert email. The trigger still writes the subject into a new alert, and every
admin still reads it in the bell. Part 3 closes that, so it follows soon.

An admin whose browser tab was opened before this part keeps the older bell until the page is loaded again. Ask the admins to reload
before part 3.

## 3. The database: `sql/zella_ticket_subjects.sql`

It follows no other pending file. It replaces `zella_support_ticket_alert_trg` and `zella_claim_admin_alert_email` (each must be
production's version or `VERSION_MISMATCH` changes nothing), and adds `zella_alert_ticket_words`, `zella_admin_alerts_left_out` and the
policy `zella_ticket_alert_words` on `platform_alerts`.

1. Read first, so the effect is known: `select kind, status, count(*) from public.platform_alerts where kind in ('support_urgent_ticket', 'support_cancellation_request', 'support_plan_change_request') group by 1, 2`.
   These are the alerts that may hold a subject. They stay as they are in the table.
2. Apply the file at read committed.
3. Check (reads): `select count(*) from pg_policies where tablename = 'platform_alerts' and policyname = 'zella_ticket_alert_words'` gives 1;
   `select public.zella_alert_ticket_words('support_urgent_ticket', '{}'), public.zella_alert_ticket_words('support_urgent_ticket', '{"words": "none"}'), public.zella_alert_ticket_words('provider_down', '{}')`
   gives `t`, `f`, `f`; the fingerprint is captured again.

After it:

- a new urgent, cancellation or plan change request raises an alert that names the business and the ticket ("Example Salon. Ticket ZV
  1A2B3C4D, in Support."), for every admin as before;
- an alert from before this file is listed in the bell only with `support.manage`. Anyone else is told how many are not listed and why,
  and is never told "All systems calm" over one;
- the alert email leaves the detail of such an alert out.

## Before email goes live: digests frozen earlier

An alert email that was put together before part 3 and never answered by the email provider is kept as it was and sent again
(`admin_alert_email_sends`, status `sending`). One that lists an alert from before part 3 holds the subject, and would go to every active
admin. Run this read before `email_live` is switched on (it needs nothing from part 3 and can be run at any time):

```sql frozen-digests
select count(*)
  from public.admin_alert_email_sends s
 where s.status = 'sending'
   and exists (select 1 from public.platform_alerts a
                where a.id = any (s.alert_ids)
                  and a.kind in ('support_urgent_ticket', 'support_cancellation_request', 'support_plan_change_request')
                  and coalesce(a.meta ->> 'words', '') <> 'none'
                  and a.detail is not null
                  and position(regexp_replace(left(a.detail, 400), '[\r\n]+', ' ', 'g') in coalesce(s.request ->> 'text', '')) > 0);
```

0: nothing more is needed. Email was off on 20 Dec 2026 (`docs/HANDOFF.md`), so 0 is expected. Anything else: stop, and the owner decides
what happens to those digests before email is switched on. `tests/ticket_subjects/run.sh` runs this same select: 0 on the copy, 1 after
one such digest is added.

## Record it

The row to `docs/SCHEMA_STATUS.md`, the name to `sql/MANIFEST`, the order file deleted, production's fingerprint captured again,
`docs/BACKEND_SCHEMA.md` regenerated in that pull request.

## Rollback

In the reverse order. `sql/rollback/zella_ticket_subjects_rollback.sql` first (exact, safe to run twice; `ROLLBACK_DRIFT` changes
nothing): after it an alert again holds the start of the subject and every admin reads it, so roll back only for a fault; an alert written
meanwhile keeps its detail without the subject, and the newer bell goes on without the function. Then the web app, then the edge function
to its earlier version (that shows the subjects again to admins without Support access). No data is touched.

What the newer web app does against the earlier edge function (after that last step, or if the web app ever lands first): the earlier
function sends no answer about a business's ticket subjects and marks no audit entry. The Support tab then shows a ticket's subject only to
an admin with Support access, by the web app's own check (`ticketSubjectsMayShow`, CodeAnt on #1025). The Audit logs entry and a
business's Activity list show whatever the earlier function sends, the ticket's words included, with no note: only the edge function keeps
those from an admin without Support access. So it is deployed first and rolled back last, and it is rolled back only for a fault.
