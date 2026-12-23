# Emails from Zella Voice to businesses

Every email Zella Voice sends to a business (its owner, billing contacts and team). The wording, the shared layout
and this list come from one file, `web/supabase/functions/_shared/businessEmails.js` (the app imports it through `web/src/emails/businessEmails.js`); the admin preview (Admin, Messaging, Emails to
businesses) and the server sender render from the same file. Billing emails keep their codes and rules from
`docs/BILLING_EMAILS.md`. Emails to a business's own customers are separate (`email_messages`).

## How an email will be sent (intended flow; no sender is connected yet)

Every entry is data only and the one shared layout draws it (owner decision MA4, `docs/DESIGN_SYSTEM.md`, Emails):
logos, tinted band, summary, parts, one button and the footer, with a plain text copy from the same facts. Documents
are links to a printable page (`/documents`), never attachments.

1. The server renders it (`renderEmail(code, values)`) and queues it with `zella_queue_platform_email`, keyed
   `email:<code>:<object id>:<occurrence>`, unique per business. The same key again changes nothing, so an email is
   never sent twice. Billing, location and number emails and the Must emails come in one step earlier: the database
   stores an intent in `billing_email_intents` (its facts, who it is for), and the worker renders it into the outbox.
   An intent missing a fact the email needs, or with no one to send it to, stays there as `held` with its error and
   gets no outbox row, so a held notice is found in `billing_email_intents`, not in `platform_emails`.
2. The sender claims due emails (`zella_claim_platform_emails`). While `email_live` is off, they are marked test mode
   (`dry_run`) and nothing is handed out.
3. The sender sends with `<business_id>:<key>` as the provider's idempotency key (unique across businesses) and reports back (`zella_finish_platform_email`)
   with the claim token it was handed, so a late answer from an older claim changes nothing.
   A failure waits 1, 4, 9 and 16 minutes; after 5 tries the email is held for a person and an admin alert is raised.
4. Optional emails respect the person's choice (`notification_preferences`, type `email:<code>`); emails marked
   always sent are about the account, the service or money and can't be switched off.

Status: the catalogue, layout and admin preview are built; the outbox (`sql/zella_platform_emails.sql`) is tested
on the isolated database and **not applied**; no sender is connected and nothing has been sent.

## Business email address emails (owner, 27 Nov 2026)

- **S8 Connect your mailbox** goes to the business's owner only (an active owner, else one still to accept the
  invitation), when a Zella Voice admin presses "Email the owner a link" in Create Business. The `business-email` edge
  function writes it (strict: a missing fact stops it) and queues it under `email:S8:<link>:1`. Its button opens
  `/app/settings/messages/business-email?business=<id>#mailbox_link=<token>`: the one time token is in the address
  fragment, and only its hash is stored (`business_email_mailbox_links`). It works once, for 7 days, only for that owner
  signed in; an invited owner is told to accept the invitation first. It says Zella Voice never sees the password or
  reads the mailbox, and that doing nothing is fine (customer emails keep coming from Zella Voice's address with the
  business name). That last line goes with the fallback D-263 superseded (8 Dec 2026: "Don't send until connected"):
  it is to be reworded in the build, since customer emails then wait until the business connects its email.
- **Notices sent as N1** (a warning in the bell, emailed to the business's owners and admins through
  `zella_claim_notification_emails`, so held as test mode while `email_live` is off):

| Kind | Title | Sent when |
|---|---|---|
| `business_email_domain_pending` | Your email domain isn't verified yet | day 2 after an email domain was set up and is still not verified |
| `business_email_domain_pending` | Your email domain still isn't verified | day 5 (or the first run after it, when the daily job was off), with the date it is removed |
| `business_email_domain_removed` | Your email domain was removed from your setup | day 7, or when a Zella Voice admin removes it; customer emails keep coming from Zella Voice's address with the business name (that wording goes with the fallback D-263 superseded; to be reworded in the build: customer emails stop until a domain or mailbox is connected) |
| `business_email_daily_cap` | Your mailbox reached its daily sending limit | once a day, when a connected mailbox reaches its cap (80% of the provider's limit) or its provider refuses for its limit |
| `business_email_reconnect` | Reconnect your mailbox to send from your own address | once a day, when the mailbox's sign in no longer works |

## Writing

Creative but professional, the facts first, one clear button, the reason for the email in the footer. No dashes or
hyphens, no emoji, no caller data, card numbers only as the last 4 digits. Colours are copied from
`web/src/styles/tokens.css` (email clients can't read CSS variables); a test checks they still match.

## Links (owner, 4 Dec 2026)

Every button and link opens a real page of the app, on any host: a business app page (`/app`, `/app/<page>`,
`/app/settings/<section>/<page>` from the business Settings registry), the owner journey (`/welcome`,
`/welcome/setup`), Pay now (`/pay`), or a public page (`/privacy`, `/status`, `/terms`, `/documents`). Never a bare
`/settings/...` (that is the admin dashboard) or `/` (the admin dashboard on any host but `app.`).
Receipts, invoices, their PDFs, billing history and "Add a card" open Settings > Billing > Invoices and payments
(`/app/settings/billing/invoices`); plan, pack and price buttons open Current plan (`/app/settings/billing/plan`).
A link into the business app or the setup journey names the email's business (`?business=<id>`) whenever the email
knows it, so an owner or member of several businesses opens the one the email is about; the app ignores an id the
reader doesn't belong to. Billing emails, the notices (N1, N2), S4 and S8 carry it.
`web/tests/emailLinks.test.mjs` collects every link from every email, the notification links (`appPath`) and the
app links the edge functions build, and checks each against the app's own route table.

Out of this change's scope: the business app has no Locations page yet (owner, 6 Dec 2026: the screen team builds one,
and the location emails then link to it), so the buttons of P1, P3, P5, P7, P8 and P10 still point at
`/settings/locations`, which opens the admin dashboard. Those six links are broken until then. The test lists them by
name and fails if the list changes.

M14 (support acting as a team member) is not built and nothing sends it. Its "End it now" button opens Settings >
Security > Audit history, where the Support access card ends it (owners and admins, D-93,
`sql/zella_support_access_admin_end.sql`); a test fails if any code sends M14.


## Every email (109)

### Locations and numbers

Draft wording, waiting for the owner's approval: `docs/admin/EMAIL_DRAFTS_LOCATIONS.md`.

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| P1 | Location added | a new location is added and is setting up | No |
| P2 | Extra location requested | a paid extra location is asked for | No |
| P3 | Extra location not approved | a paid extra location request is declined | No |
| P4 | Location is live | a location passes its go live checks and starts taking calls | No |
| P5 | Location paused | a location is paused | No |
| P6 | Location resumed | a paused location is resumed | No |
| P7 | Location closed | a location is closed | No |
| P8 | Held number needs a choice | 7 days before a closed location's number hold ends | No |
| P9 | Held number decided | the owner keeps, moves or releases a closed location's number | No |
| P10 | Main location changed | a different location becomes the main one | No |
| P11 | New number ordered | a new number is ordered for a location | No |
| P12 | Forwarding verified | the setup test call to a forwarded location number passes | No |
| P13 | Number moved | a number moves to or from this business | No |
| P14 | Number released | a number is released | No |
| P15 | Your locations changed | where a team member works changes (sent only to that person) | No |
| P16 | Number order declined | a new number ordered for the business is declined or canceled (P11 promised a follow up) | No |

### Notifications

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| N1 | Notification | a notification someone gets by email (summaries, warnings, urgent alerts) | Yes |
| N2 | Emergency reported | an emergency is reported on a call: when, on the business's clock, and a link to the call, no caller details (owner decisions, 4 Dec 2026) | No, always sent to owners and admins |

### Account and setup

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| S1 | Welcome to Zella Voice | the business account is created | No, always sent |
| S2 | Team invitation | someone is invited to join a business | No, always sent |
| S3 | Finish setting up | setup is unfinished 3 days after the account was created | Yes |
| S4 | Documents needed | verification documents are missing or were not accepted | No, always sent |
| S5 | Business verified | verification is approved | No, always sent |
| S6 | Your AI receptionist is live | the receptionist starts answering real calls | No, always sent |
| S7 | Phone number connected | a phone number is connected or moved | No, always sent |
| S8 | Connect your mailbox | a Zella Voice admin sends the owner a one time link to connect Gmail or Outlook (Create Business) | No, always sent |

### Sign in and access

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| K1 | New sign in | someone signs in from a new device | No, always sent |
| K2 | Two step sign in changed | two step sign in is turned on or off | No, always sent |
| K3 | Password changed | the password is changed or reset | No, always sent |
| K4 | Your access changed | a person's role in the business changes or is removed | No, always sent |

### Summaries

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| R1 | Daily summary | 8:00 each morning, when there is something to report | Yes |
| R2 | Weekly review | Monday morning | Yes |
| R3 | Monthly report | the first of each month | Yes |

### Alerts

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| L1 | Urgent: a person is needed | an emergency or urgent call needs someone now | No, always sent |
| L2 | Callbacks waiting | callbacks are overdue | Yes |
| L3 | Calendar disconnected | the connected calendar stops syncing | No, always sent |
| L4 | A connection stopped working | an integration fails repeatedly | No, always sent |
| L5 | Google reviews disconnected | review syncing stops | Yes |
| L6 | Weekend on call cover | Thursday or Friday, when part of the weekend has nobody on call | Yes |
| L7 | Weekly spam report | Monday, when spam was stopped | Yes |
| L8 | Texts not delivered | several texts to customers fail | Yes |
| L9 | Questions your receptionist couldn't answer | weekly, when callers asked something it didn't know | Yes |

### Texts and emails used

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| U1 | 80% of texts used | texts reach 80% of the plan | Yes |
| U2 | Texts used up | texts reach 100% of the plan | No, always sent |
| U3 | 80% of emails used | emails reach 80% of the plan | Yes |
| U4 | Emails used up | emails reach 100% of the plan | No, always sent |

### Service, access and safety (the Must emails, owner decision MA4)

Queued by the database in each event's own transaction (`sql/zella_email_must.sql`), one key per event, to this
business's people only. "Waiting" in the name: the event's own function isn't on this branch; the template and its call
point (`zella_business_email`) are ready. M1, M6, M8 to M13, M22 and M23 are now built (next section, owner decisions
AA31 to AA34); M14 (impersonation) stays not built (C5). M7, M19, M20 and M26 of the email review are P16, E14,
E15 and D5. M18 is queued by the purge itself, just before the delete, in its own small queue that keeps the address
only until the notice is finished (`sql/zella_email_purge_notice.sql`, AA29): sent, recorded as a dry run (while
`email_live` is off the claim clears the address and sends nothing) or failed for good (after 5 tries, a claim that ran out of
time counting as one). The footer's legal line is "Zella Voice LLC", with
the postal address once it is set (AA30).

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| M1 | ~~Account read only (waiting)~~ **Retired (D-112):** there is no read only stage; a business whose plan is unpaid is paused for payment at once (D-63, D-112), and R10 of the #169 rebuild retires `zella_email_read_only.sql` | ~~an invoice is 3 days unpaid and the account becomes read only~~ never | n/a |
| M2 | Message only | Zella Voice switches the receptionist to taking messages only | No, always sent |
| M3 | Back to full service | message only ends | No, always sent |
| M4 | Account suspended | Zella Voice suspends the business (policy, a disputed payment, misuse) | No, always sent |
| M5 | Suspension lifted | a suspension by Zella Voice is lifted | No, always sent |
| M6 | Emergency not acknowledged (waiting) | an emergency call is not acknowledged for 15 minutes | No, always sent |
| M8 | Number move notice (waiting) | a move of the business's number to another account is approved | No, always sent |
| M9 | Texting approved (waiting) | the carriers approve the business's texting registration | No, always sent |
| M10 | Texting needs a change (waiting) | the carriers reject the texting registration or ask for changes | No, always sent |
| M11 | Texts paused (waiting) | outbound texts are paused for carrier spam flags or complaints | No, always sent |
| M12 | Ownership transfer (waiting) | a transfer of ownership is requested, and when it completes | No, always sent |
| M13 | Support access opened (waiting) | Zella Voice support opens part of the account for a ticket | No, always sent |
| M14 | Impersonation (waiting) | Zella Voice support starts or ends acting as a team member | No, always sent |
| M15 | New owner or admin | someone is made an owner or admin of the business | No, always sent |
| M16 | Data export started | an export of the business's data starts | No, always sent |
| M17 | Privacy request due | a privacy request is 21 days old, 28 days old, and when it's overdue | No, always sent |
| M18 | Data being deleted | just before an ended business's data is deleted (the purge's own job, owner decision AA29) | No, always sent |
| M21 | All texts or emails stopped | texts or emails reach 105%: the reserve is used too | No, always sent |
| M22 | Industry update (waiting) | an update to the business's industry setup is available, and its reminders | No, always sent |
| M23 | Safety wording updated (waiting) | Zella Voice changes a safety line for every business | No, always sent |
| M24 | Your receptionist's settings changed | Zella Voice changes the receptionist's languages or greeting; anyone changes its voice, or a new default voice reaches it | No, always sent |
| M25 | Where calls go changed | the transfer or fallback number changes | No, always sent |
| M27 | Invitation expired | an owner's invitation expires before it's accepted | No, always sent |

### The waiting emails: triggers on other branches' events (built, not applied)

Each event lives on another branch, so each email has its own migration whose header and md5 version guard require
the source migration: applied before it, the file stops with VERSION_MISMATCH and changes nothing. Tests:
`tests/waiting_emails/run.sh` builds the isolated database with the source files read by `git show` from the pinned
commits below into a scratch folder (never into this branch). Nothing is sent while `email_live` is off.

| Code | Event (source) | File | To | Key |
|---|---|---|---|---|
| M1 | **Retired (D-112), see above.** Was: the computed read only stage, 3 days unpaid (`zella_billing_read_only.sql`, claude/business-manage-backend `ed54cc14`) | `zella_email_read_only.sql`: the sweep `zella_email_read_only_sweep`, every 15 minutes, at most 200 a run, Stripe only, until the pause; audited `billing.read_only_started` | owners (billing rule) | `email:M1:<subscription>:<past due since>` |
| M6 | first alert for an emergency not acknowledged in 15 minutes (`zella_emergency_ack.sql`, claude/aiphone-backend `e5720ad8`) | `zella_email_emergency_ack.sql` | owners | `email:M6:<call>` |
| M8 | a number move approved, 24 hour hold (`zella_number_moves.sql`, claude/aiphone-backend `e5720ad8`) | `zella_email_number_moves.sql` | the losing business's owners; never the receiving business. Its "Stop the move" button opens Phone numbers, where owners and admins stop it until it is completed (D-93, `zella_business_number_moves.sql`) | `email:M8:<move>` |
| M9 | texting registration approved (main's `zella_texting_registration.sql`, from claude/fix-texting-sender, PR #174) | `zella_email_texting_registration.sql`; not queued without an own active number (D1) | owners and admins | `email:M9:<business>:<approved at>` |
| M10 | texting registration rejected (same source) | `zella_email_texting_registration.sql`; what the carriers said, no fix-by date (AA33). Its "Fix the registration" button opens Messaging setup, where owners and admins read what the carriers said and tap "Send it again"; the Zella Voice team resubmits by hand (D-93, `zella_texting_registration_send_again.sql`) | owners | `email:M10:<business>:<rejected at>` |
| M11 | a per-business texting pause for carrier spam flags (`zella_texting_pause.sql`, this branch, after the registration source, AA33) | `zella_email_texting_pause.sql` | owners | `email:M11:<pause>` |
| M12 | ownership transfer: code, requested, accepted, cancelled, completed (`zella_ownership_transfer.sql`, this branch, AA31) | the same file | code: the asking owner; completed: owners, the new owner and the old owner (now an admin); the rest: owners and the new owner | `email:M12:<transfer>:<stage>` |
| M13 | support access opened (`zella_support_access.sql`, this branch, AA32) | the same file | owners | `email:M13:<grant>` |
| M22 | industry update available; reminders at 30, 14 and 3 days; applied by itself after 90 days (`zella_admin_industries.sql`, claude/industries-backend `6a39a09d`) | `zella_email_industry_updates.sql` | owners (I1) | `email:M22:<update>:available`, `:d30`, `:d14`, `:d3`, `:applied` |
| M23 | safety lines applied to every business of an industry (same source) | `zella_email_safety_lines.sql` | each business's owners | `email:M23:<application>:<business>` |

Facts never made up (NN-11): M1 needs an unpaid invoice of that subscription with a number on file (businesses held for
a missing invoice never crowd out the others in the 200 a run), M8 is not emailed when the consent note names the
receiving business (a name under 3 characters as a whole word, TEN-8), M9 is not emailed when the business has no number of its own; each raises the
platform alert `business_email_held` for a person instead. M22 says what changes in words worked out from the two
version documents, never an admin's note; M23 shows the new safety wording, never the owner's free text reason.
**New wording for the owner's review (COM-9):** M22's "applied" stage ("An update to how your AI receptionist works was
applied", with the time and "You can undo it until"); M12's code, accepted, cancelled and expired stages and its requested
wording (it now waits for the new owner); M10 without the fix-by date (AA33).

**The features built here (owner decisions AA31 to AA34).**

- **Ownership transfer (AA31, `sql/zella_ownership_transfer.sql`).** An active owner asks for an active member of the
  same business who isn't an owner yet. A 6 digit code goes to that owner's email (only its hash is kept; 15 minutes;
  5 tries; a new code at most once a minute, 5 in all); entering it is the second confirmation (SEC-18). The new owner
  accepts while signed in; a 48 hour wait starts, which an owner of the business, or the Zella Voice owner or the
  partner (with a reason), can cancel. A database job every 15 minutes completes it: the new owner becomes owner and
  the old owner admin, or, if either person changed or the business was canceled meanwhile, it is canceled. It locks
  the business and both people's rows first, so a suspension at that moment waits and is seen. Every step is audited.
  The new owner reads the transfer only while still an active member. The new owner must already be a member (AA35). A request nobody accepts expires after 7 days (AA35): the
  same job marks it expired and emails the owner and the new owner once (stage expired; not when the code was never
  entered), and accepting it is refused with TRANSFER_EXPIRED. With `email_live` off the code never
  arrives, so no transfer can be confirmed before email goes live.
- **Support access (AA32, `sql/zella_support_access.sql`).** A platform admin with `support.manage` and two step sign
  in opens read only access to one business for an open ticket of that business, with a reason, for exactly 2 hours,
  covering call transcripts, customer contact details or both (C6's list; recordings stay off). No prior approval. The
  owners are emailed at once (M13); owners and admins see up to 50 open grants (the page says when there are more; each one ended brings the next in) and the 50 newest (CodeAnt on #274) and end an open one with "End it now" (D-93, `sql/zella_support_access_admin_end.sql`). Only the admin who
  opened it reads, at most 50 rows a page, and every view is audited before it returns. Impersonation (M14) is not
  built (C5).
- **Texting pause (AA33, `sql/zella_texting_pause.sql`).** An admin with `comms.manage` and two step sign in pauses one
  business's texts for a carrier spam flag, with a reason; only the Zella Voice owner or the partner switch them back
  on; both are audited. At the dispatch boundary (`sms_messages` insert) a live text to a customer of a paused business
  is held, never logged as sent (its reminder or task goes back to pending in 15 minutes, "held: texting_paused");
  texts to the business's own team and dry runs are not held.
- **M6 withdrawn (AA34).** `zella_claim_platform_emails` (replaced in `sql/zella_email_emergency_ack.sql`, archived;
  restored exactly by its rollback) withdraws a queued M6 whose call was acknowledged or resolved meanwhile, as
  "suppressed: withdrawn", just before it would be handed over or recorded as a dry run. The handover step checks the
  call again, so an acknowledgement that lands between the two steps is never missed.

**Apply order** (each step its own approval, NN-4; roll back in reverse, the email file before its source):

1. This branch's email stack in its own order, ending with `zella_email_must.sql`.
2. claude/aiphone-backend: `zella_platform_approvers.sql` (identical on this branch), `zella_emergency_ack.sql`, then
   `zella_email_emergency_ack.sql`; `zella_number_moves.sql`, then `zella_email_number_moves.sql`.
3. Main's `zella_texting_registration.sql` (from claude/fix-texting-sender), then `zella_email_texting_registration.sql`. The
   email file accepts only main's `zella_admin_set_texting_registration` (`cced591a…`, no submission date for an approval
   or rejection recorded without a submission); the older `b82b84cf…` is refused with VERSION_MISMATCH.
4. claude/business-manage-backend: `zella_billing_read_only.sql`, then `zella_email_read_only.sql`.
   After step 3: `zella_texting_pause.sql`, then `zella_email_texting_pause.sql`. Any time after step 1:
   `zella_support_access.sql` and `zella_ownership_transfer.sql` (no other branch needed).
5. claude/industries-backend: `zella_industry_identity.sql`, `zella_industry_rule_list.sql`, `zella_admin_industries.sql`,
   then `zella_email_industry_updates.sql` and `zella_email_safety_lines.sql`.

**Known limits.** M6 goes to the owners: on call people are staff records with no account, so the queue can't address
them (the source's own alert reaches them). M1 covers Stripe subscriptions only (the decided 3 and 5 days are Stripe's).
The texting pause guards new rows only: `zella_log_outbound_sms` (production's version, and the one on
claude/fix-texting-sender, PR #174) requeues a failed text with the same key by updating its row, which the guard does
not see, so a retried failed text of a paused business can still go. The fix belongs in that function (owner's
decision, not changed here).

**Merge notes.** `zella_texting_sender.sql` (claude/fix-texting-sender) and `zella_live_switches.sql` (on this branch and
claude/aiphone-backend) both replace `zella_prepare_sms`, so whichever is applied second stops with VERSION_MISMATCH;
the texting pause doesn't depend on either (it checks at the `sms_messages` insert). `zella_email_emergency_ack.sql`
replaces `zella_claim_platform_emails`; any other branch replacing it must be rebased on this version.

**Not built:** impersonation (C5, SUP-2; not now, D-93). M14 is never queued; its "End it now" button opens the Support access card, which ends support access grants.

### Service and privacy

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| V1 | Service incident | a problem affects calls or messages | No, always sent |
| V2 | Incident resolved | the incident is fixed | No, always sent |
| V3 | Scheduled maintenance | 7 days before planned maintenance | No, always sent |
| V4 | Terms updated | 30 days before the terms or privacy policy change | No, always sent |
| V5 | Privacy request received | a customer asks to see or delete their data | No, always sent |
| V6 | Data export ready | an export the owner asked for is ready | No, always sent |

### Billing: sign up and trial

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| A1 | Welcome, payment received | the first invoice is paid | No, always sent |
| A2 | Trial started | a card is saved and the trial begins | No, always sent |
| A3 | Trial ending soon | 3 days before the trial ends | No, always sent |
| A4 | Trial converted, paid | the first charge after the trial succeeds | No, always sent |
| A5 | Trial ended without payment | the trial ends with no working card | No, always sent |
| A6 | Setup fee charged | the setup fee is paid | No, always sent |

### Billing: before each renewal

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| B1 | Your plan renews soon | 3 days before each renewal (yearly plans also 7 days before) | No, always sent |
| B2 | Card expiring soon | 30 days before the saved card expires | No, always sent |
| B3 | No card on file | automatic payment is on but the card was removed or can't be used | No, always sent |
| B4 | Price change notice | 30 days before the plan's price changes | No, always sent |
| B5 | Discount ending | 7 days before a discount ends | No, always sent |

### Billing: invoices and payments

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| C1 | Your invoice | an invoice is issued | No, always sent |
| C2 | Receipt | a pay as you go or pack charge succeeds without a Stripe invoice | No, always sent |
| C3 | Paid | every successful payment | No, always sent |
| C4 | Invoice canceled | an invoice already emailed is canceled | No, always sent |
| C5 | Invoice due tomorrow | 1 day before the due date, if unpaid and automatic payment is off | No, always sent |
| C6 | Replacement invoice | usage is billed again after an invoice was cancelled | No, always sent |
| C7 | Credit note | an issued invoice is reduced | No, always sent |

### Billing: failed payments

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| D1 | Payment failed | the first charge fails, or the due date passes unpaid | No, always sent |
| D2 | Confirm your payment | the bank asks for confirmation (3D Secure) | No, always sent |
| D3 | Retry failed | each failed retry | No, always sent |
| D4 | Final notice | the day before the pause | No, always sent |
| D5 | Service paused | 5 days after the failed payment | No, always sent |
| D6 | Payment recovered | the overdue invoice is paid | No, always sent |
| D7 | Payment reversed by the bank | a payment is reversed outside a dispute | No, always sent |
| D8 | Account suspended for payment | the business is suspended because a payment is overdue | No, always sent |
| D9 | Account active again | a suspension for an overdue payment is lifted | No, always sent |

### Billing: plan changes and cancelling

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| E1 | Plan upgraded | an upgrade is applied | No, always sent |
| E2 | Downgrade scheduled | a downgrade is chosen | No, always sent |
| E3 | Cancellation confirmed | the owner cancels | No, always sent |
| E4 | Cancellation withdrawn | the owner continues before the end | No, always sent |
| E5 | Subscription ended | the period ends after a cancellation | No, always sent |
| E6 | Billing period changed | the plan switches between monthly and yearly | No, always sent |
| E7 | Plan reactivated | an ended business subscribes again | No, always sent |
| E8 | Data deletion warning | 7 days before an ended business's data is deleted | No, always sent |
| E9 | Account paused or restored | an admin pauses or restores the account for billing reasons | No, always sent |
| E10 | Please confirm a charge | a paid extra location or number waits for the business owner's confirmation | No, always sent |
| E11 | Added to your plan | the paid invoice adds an extra location or number | No, always sent |
| E12 | Ends at the end of this period | a paid extra location is closed or an extra number is released | No, always sent |
| E13 | Nothing was added | a paid extra waited 7 days without payment | No, always sent |
| E14 | Plan changed by Zella Voice | Zella Voice saves a new version of a paying business's plan | No, always sent |
| E15 | Discount on your plan | a discount on the plan fee is entered | No, always sent |

### Billing: minutes, packs and auto reload

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| F1 | 80% of minutes used | minutes reach 80% of the plan | Yes |
| F2 | Minutes used up | minutes reach 100% of the plan | No, always sent |
| F3 | Pack purchased | a pack is paid | No, always sent |
| F4 | Auto reload charged | auto reload succeeds | No, always sent |
| F5 | Auto reload failed | the auto reload charge fails | No, always sent |
| F6 | Spending limit reached | the monthly limit stops new pay as you go minutes | No, always sent |
| F7 | Pay as you go statement | at each period's close, if pay as you go minutes were used | Yes |
| F8 | Pack expiring | 7 days before unused pack minutes expire | Yes |
| F9 | Allowance renewed | at each renewal | Yes |

### Billing: refunds, credits and disputes

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| G1 | Refund requested | the owner asks for a refund | No, always sent |
| G2 | Refund issued | the refund succeeds | No, always sent |
| G3 | Refund declined | an admin declines the refund | No, always sent |
| G4 | Credit applied | a correction credit is used on an invoice | Yes |
| G5 | Dispute opened | the bank opens a chargeback | No, always sent |
| G6 | Dispute closed | the dispute is won or lost | No, always sent |
| G7 | Usage waived | an admin waives usage after a cancelled invoice | No, always sent |
| G8 | Refund partly issued | only part of a refund is approved | No, always sent |

### Billing: settings changed

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| H1 | Automatic payment changed | automatic payment is switched on or off | No, always sent |
| H2 | Card updated | the saved card is added, replaced or removed | No, always sent |
| H3 | Billing email changed | the billing email or copy list changes (sent to the old and new address) | No, always sent |
| H4 | Spending limit or auto reload changed | the limit or auto reload settings change | No, always sent |
| H5 | Billing details changed | the name, address or tax ID on invoices changes | No, always sent |
| H6 | Billing access changed | someone gains or loses billing access | No, always sent |

### Billing: statements

| Code | Email | Sent when | Can be switched off |
|---|---|---|---|
| I1 | Yearly billing summary | each January | Yes |
| I2 | Monthly statement | the first of each month | Yes |
