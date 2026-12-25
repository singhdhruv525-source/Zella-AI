# 25 Dec 2026: what a support ticket says reached admins without Support access

**The rule.** A support ticket's subject and description are the business's own words (an integration request's subject holds the first
80 characters of its note). On the admin dashboard, Support shows a ticket only to an admin with `support.manage` (`TEN-6`, `SUP-1`).

**What an independent audit found, all live in production (no customers yet).** The same words reached admins without `support.manage`:

| Where | Who could read it | How |
| --- | --- | --- |
| Audit logs page (`audit_logs`) | `audit.view` | `zella_business_request` writes the subject into the audit record (`new_data.subject`), and so does an admin's `ticket_create`; the page sent the record as stored |
| A business's Activity list (`business_detail`) | `businesses.view` and `audit.view` | the same record |
| Audit export (`audit_export`) | `audit.view` and a Zella Voice owner or super admin | the same record. Those two roles hold `support.manage` today, so nobody without it could export; the file now follows the same rule so it stays right if the list of roles is widened |
| Alerts list (`alerts_list`) | `businesses.view` | `zella_support_ticket_alert_trg` wrote "business: first 160 characters of the subject" into the alert of an urgent, a cancellation or a plan change request |
| The bell | every active admin, with no permission at all | it reads `platform_alerts` itself, and the table's policy asks only for an admin role. Found while tracing the alerts, not by the audit |
| The alert email | every active admin with alert emails on | `zella_claim_admin_alert_email` hands the detail to the digest. Only when `email_live` is on, which it was not (read 20 Dec 2026, `docs/HANDOFF.md`; not read again for this work) |

Two more reads of the same family were fixed in #1021 (`zella_admin_integration_asks`, and `business_detail`'s ticket list). A business's page now has
one rule for both its ticket list and its activity (`detail.ts` `ticketWords`, answered once as `ticketSubjectsShown`), and the sentence is written once
for every screen (`web/src/copy/ticketWords.js`).

**How it was found.** By reading each admin read against the rule, after CodeAnt's point on #1021 about the business page's ticket list.

**What changed (built, not applied or deployed).**

- `sql/zella_ticket_subjects.sql`: the trigger writes the business and the ticket's reference ("Maple Salon. Ticket ZV 1A2B3C4D, in Support.")
  and marks the alert `meta.words = 'none'`. An alert from before it is not rewritten: `zella_alert_ticket_words(kind, meta)` tells it apart, a
  restrictive policy keeps it from a direct read without `support.manage`, the alert email leaves its detail out, and
  `zella_admin_alerts_left_out()` gives the bell the number kept back.
- `owner-provision-business` (`ticket_words.ts`): an audit entry about a ticket keeps each field's name and says "Not shown. Needs Support
  access." where the field may hold words, for an admin without `support.manage`, in `audit_logs`, `audit_export` and `business_detail`'s
  activity. Only fields on a short list (status, priority, category, assignee, note added, reply added) are sent as stored, so a field added
  later is hidden until it is listed. `alerts_list` does the same for the detail of an alert from before the file. Each answer says so:
  `ticketWordsShown` (`ticketSubjectsShown` on a business's page), `ticketWordsHiddenRows`, and `ticket_words_hidden` on the row.
- The web app says "You need Support access to see what a ticket says." in the opened Audit logs entry, on a business's Activity line and
  in the bell (with how many alerts are not listed), and the export's notice says in how many entries words were left out.
- No audit row and no alert is changed or deleted.

**Where an alert's detail goes, path by path.**

| Path | Did the subject leave through it? | Does this change stop it? |
| --- | --- | --- |
| `alerts_list` (the Providers page reads it; it shows only alerts named after a provider, so the subject was in the answer, not on a screen) | Yes, to `businesses.view` | Yes: new alerts hold no subject; old ones are masked by the function |
| The bell, and the desktop notification it raises | Yes, to every active admin | Yes: new alerts hold no subject; old ones are kept back by the policy, and the bell says how many |
| The alert email (n8n "Zella Voice - Admin Alerts", through Resend) | Only if `email_live` was on; per the 20 Dec 2026 read it was not | Yes for new alerts and for old ones not yet sent. A digest frozen earlier and sent again (`admin_alert_email_sends`) goes as it was; only server code reads that table, and the deploy steps count such digests before email goes live |
| `zella_claim_platform_alerts` (the whole row, with the admins' addresses) | No: server only, and no workflow calls it | Not changed |
| The admin phone's count, Monitoring's counts, the weekly report | No: counts only | Nothing to stop |
| A business's page and the Businesses list (alert kind, title, severity) | No: no detail is read | Nothing to stop |
| Voice, Messaging and Scheduler alerts, Spam alerts | No: their own kinds only | Nothing to stop |
| The audit record of acknowledging or resolving an alert | No: title and note, not the detail | Nothing to stop |
| Texts | No: no alert is sent as a text | Nothing to stop |

**Checked and not a leak.** `zella_admin_call_detail` returns a callback's reason without `zella_hide_phone_numbers`. The reason is one of
nine fixed words (`callbacks_reason_check`, in the schema since the baseline), so no number can be in it. The function is left alone:
replacing a live function would change no answer. `tests/ticket_subjects/run.sh` fails instead if that check is ever loosened or dropped
(its allowed values are exactly the nine words, and a reason with a phone number in it is refused), and says the reason then has to go
through `zella_hide_phone_numbers` in the same change.

**The landing order: edge function, web app, SQL file** (`docs/admin/deploy-steps/202612261400-ticket-subjects.md`). The SQL file's policy
keeps an old alert from the bell, and only the new web app's bell says so. An older bell would say "All systems calm" over an alert it
may not list, which is not true even for a short while (`NN-11`). So the new bell is there first: against today's database it finds no
`zella_admin_alerts_left_out`, takes that as nothing left out and shows no error, which is right because nothing is kept from anybody
yet. It also waits for that count before it says calm. The price of this order: until the SQL file lands the trigger still writes subjects
and the bell still shows them to every admin, as today, so the SQL file follows soon.

**The bell's own words (owner's review of the pictures).** The header counted only the alerts listed ("4 open") over a notice that 2 more
were not listed: it now counts every open alert and says how many are listed ("6 open, 4 listed here"), and says nothing until the kept
count has come. "Got it" was shown to every admin although the database lets only `support.manage` acknowledge an alert, whatever its
kind (`zella_admin_acknowledge_alert`): it is offered only to an admin who has it (`mayAcknowledgeAlerts`).

**Alert emails frozen earlier.** A digest put together before the SQL file and never answered by the provider is sent again as it was. The
deploy steps hold a read only count of such digests that carry an old support alert's detail, to run before `email_live` is switched on:
0 needs nothing more, anything else is the owner's decision. The suite runs that same select (0 on the copy, 1 after one is added).

**What else was read (nothing found).** Every database function that names `support_tickets` (10) or reads `audit_logs` (41), every edge
function read of `support_tickets`, `support_ticket_messages`, `support_ticket_notes`, `audit_logs` and `platform_alerts`, the views, and the
tables' grants: an admin has no select on `audit_logs` or `support_ticket_notes`, and row security gives an admin no row of `support_tickets`
or `support_ticket_messages`. `tests/ticket_subjects/run.sh` calls the admin functions that read the audit record as an admin with every
permission but `support.manage` and searches the answers.

**For the owner to decide: should a new audit row hold the subject at all?** Recommended: no. The audit record is kept 7 years and outlives
the business's own data (`PRV-4`), and it is not meant to hold what people wrote (`DB-13` keeps a field's name and that it changed for
sensitive data). The ticket itself holds the subject, and the record names the ticket (`entity_id`). So `zella_business_request` and
`ticket_create` would write `subject_length` instead. Not done here for two reasons: `sql/zella_integrations_page.sql` (pending, #1021)
is built on `zella_business_request` by its md5 and would refuse to apply after such a change, so it belongs after
that file; and it is a change to what is recorded, which is the owner's call. Rows written before would stay as they are, masked on reading.
It goes to the owner as its own later change (lead, 25 Dec 2026); nothing of it is built.

**Lesson.** A permission on a screen protects that screen only. Words copied into another table (an audit record, an alert, an email) carry
the same rule with them, and each read of that table has to ask for it. When a function writes somebody's words anywhere but their own row,
list who reads the place it writes to.
