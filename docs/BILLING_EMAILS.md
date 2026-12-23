# Zella Voice — Billing emails (structure)

Status: **design, not built.** Nothing here sends anything yet. It is built with the Stripe step (G-1), on top of
`docs/PAYMENTS_ARCHITECTURE.md` (§6.11 is the summary; this file is the full list). Every email is sent by Zella
Voice itself; Stripe's own customer emails are off, so the owner gets one copy of everything.

## 1. Who gets them

| Item | Rule |
|---|---|
| To | the business's **billing email** (the owner's email by default; changed in Settings › Billing) |
| Copy (optional) | up to 3 extra addresses (an accountant, a manager), set in Settings › Billing |
| Never | the business's own customers, or staff who are not on the billing list |
| From | `Zella Voice Billing <billing@…>`, reply-to support |
| Admin | a copy of the important ones (payment failed, service paused, dispute, refund) goes to the admin bell and the business's billing page, not to admin inboxes |

## 2. How the owner pays (their choice)

| Choice | What happens at each renewal | Where they can pay |
|---|---|---|
| **Auto-debit on** (default) | a payment on the saved card is attempted automatically after the plan renews (Stripe can take about an hour, so no charge date or time is promised); the owner only gets emails | nothing to do; if the charge fails: email link **or** in the app |
| **Auto-debit off** | an invoice is issued on the renewal date with a due date (3 days); the owner pays it themselves | the **Pay now** link in the email **or** **Settings › Billing › Invoices › Pay now** in the app |

- The switch is in **Settings › Billing › Payment method**; only the owner (or a billing admin) can change it, and the
  change is audited and confirmed by email.
- Paying in the app and paying by the email link open the same secure Stripe payment page for that invoice, so an
  invoice can never be paid twice; once it is paid, both show "Paid".
- Every unpaid invoice is shown in the app with a **Pay now** button (red banner on the Today page when one is due or
  overdue), whatever the choice.
- An unpaid plan bill follows the failed-payment path (section D): service stops at once (at the failed charge with
  auto-debit on, D-63; on the renewal date with auto-debit off, D-137) and is restored as soon as it is paid. D5 (the old
  day 5 pause) is retired.

## 3. Every email, by moment

**M** = mandatory (cannot be turned off: money moved or service changes). **O** = optional (on by default; the owner
can turn it off in Settings › Billing › Emails).

### A. Sign-up and trial

| # | Email | When it is sent | Main content | M/O |
|---|---|---|---|---|
| A1 | Welcome — payment received | first invoice paid | plan, amount, period, invoice PDF, what happens next | M |
| A2 | Trial started | card saved, trial begins | trial end date, amount and date of the first charge, how to cancel; **auto-debit off** (send_invoice): the invoice for $X is emailed on the trial end date, never a card charge (owner decision, 4 Dec 2026) | M |
| A3 | Trial ending soon | 3 days before the trial ends | **auto-debit on**: "we will charge card ending 4242 $X on <date>"; **payment needed**: no working card → "add a card" link; **auto-debit off** (send_invoice): "we will email your invoice for $X", never a card charge (owner decision, 4 Dec 2026) | M |
| A4 | Trial converted — paid | first charge after the trial succeeds | same as the Paid email (C3) | M |
| A5 | Trial ended without payment | trial end with no working card | service paused, "add a card to continue" | M |
| A6 | Setup fee charged | the setup fee is paid (with the first invoice or later for a trial business) | amount, what it covers, receipt | M |

### B. Before every renewal (monthly and yearly)

| # | Email | When | Main content | M/O |
|---|---|---|---|---|
| B1 | Your plan renews on <date> | scheduled by our worker from the subscription's period end: 3 days before each renewal; **yearly plans also 7 days before** | plan, period, estimated amount (plan + expected pay-as-you-go), and **one of three**: auto-debit on → "we will charge card ending 4242, nothing to do"; auto-debit off → "your invoice will be due on <date>, pay by the link or in the app"; payment needed (auto-debit on but no card or last charge failed) → "pay now / update card" | M |
| B2 | Card expiring soon (held pending owner decision: rewrite without card expiry, rely on Stripe's own expiring card email, or remove) | Pending: the card's expiry is not stored (R59) | Pending | M, unless disabled because the owner chose Stripe's own expiring card email |
| B3 | No card on file | auto-debit is on and the saved card was removed or is unusable | "add a card before <next renewal>" | M |
| B4 | Price change notice | 30 days before a plan's price changes for this business | old and new price, from which renewal, how to change plan or cancel | M |
| B5 | Discount ending | 7 days before a discount or promo stops | renewal amount without the discount | M |

### C. Invoice and payment (every charge)

| # | Email | When | Main content | M/O |
|---|---|---|---|---|
| C1 | Your invoice | an invoice is issued (`invoice.finalized`) | invoice number, period, every line (plan, setup fee, packs, pay-as-you-go minutes, credits, tax), total; auto-debit on: the card it will be charged to; auto-debit off: due date and **Pay now** (link and "or pay in the app"); links: invoice page, PDF | M |
| C2 | Receipt (no Stripe invoice) | a yearly pay-as-you-go or pack charge succeeds | same detail from our own `invoices` rows | M |
| C3 | Paid | every successful payment (`invoice.paid`): auto-debit, first payment, the owner paying by the email link, or paying in the app | "paid", amount, card, date, PDF receipt | M |
| C4 | Invoice canceled | an invoice we already emailed is voided | "you don't need to pay it", reason if given | M |
| C5 | Invoice due soon (auto-debit off) | 1 day before the due date, if still unpaid | amount, due date, Pay now (link or in the app) | M |
| C6 | Replacement invoice | an admin re-bills usage after an invoice was cancelled (§6.9) | which invoice it replaces, what changed | M |
| C7 | Credit note | an issued invoice is reduced by a credit note | invoice number, amount reduced, new total, PDF | M |

### D. Failed payment and the stop

| # | Email | When | Main content | M/O |
|---|---|---|---|---|
| D1 | Payment failed / invoice overdue | first failed charge (auto-debit on) or due date passed unpaid (auto-debit off) | amount, reason in plain words from Stripe's decline reason (for example declined, expired card or insufficient funds), "pay now / update card" link; the next retry date only with `autoPayOn: true`; "stopped answering" (and where calls go, only with `callsForwarded: true`) only with `stopped: true` | M |
| D2 | Action needed: confirm payment | the bank asks for confirmation (3-D Secure) | "confirm on Stripe's page" link; with `stopped: true`, "stopped answering until the payment is confirmed" (and where calls go, only with `callsForwarded: true`) | M |
| D3 | Retry failed | each failed retry, with automatic payment on | attempt number, pay link; the next try on the card only with `autoPayOn: true`; "stopped answering" only with `stopped: true`; never a pause date | M |
| D4 | Final notice (owner decision D-197, 5 Dec 2026) | **not queued by anything yet** (the producer, with its SMS, is G-42 in `docs/PAYMENTS_ARCHITECTURE.md`); when built: the day before Stripe's last automatic retry on the card, **only when automatic payment is on**; never sent with it off or unknown | "we try your card one last time tomorrow", pay link; never "service pauses tomorrow" | M |
| D5 | Service paused (retired, historical) | never sent: retired 5 Dec 2026 (D-63), service stops at the first failed payment and D1 says so; nothing queues it and a D5 already queued is held | (the row stays in the catalogue only) | none (retired) |
| D6 | Payment recovered — service restored | the past-due invoice is paid | Paid detail (as C3) + "everything is back on" | M |
| D7 | Payment partly refunded or reversed by the bank | a payment is reversed outside a dispute | amount, what to do | M |
| D8 | Account suspended for payment | the business is suspended because a payment is overdue | date (business's zone), where calls go (or what callers hear with no fallback), data kept, Pay now | M |
| D9 | Account active again | a suspension for an overdue payment is lifted | date (business's zone) | M |

### E. Plan changes and cancel

| # | Email | When | Main content | M/O |
|---|---|---|---|---|
| E1 | Plan upgraded | upgrade applied | new plan, prorated amount charged today, next renewal amount | M |
| E2 | Downgrade scheduled | downgrade chosen | new plan from <date>, what changes (minutes, features) | M |
| E3 | Cancellation confirmed | cancel chosen | service continues until <date>, final pay-as-you-go invoice, "change my mind" link | M |
| E4 | Cancellation withdrawn | the owner continues before the end | plan stays, next renewal date and amount | M |
| E5 | Subscription ended | the period ends after a cancel | what stops, data kept for <N> days, final invoice to follow | M |
| E6 | Switched monthly ↔ yearly | billing period changed | new period, amount, next renewal date, credit for unused time | M |
| E7 | Plan reactivated | a cancelled or ended business subscribes again | plan, amount, next renewal | M |
| E8 | Data deletion warning | 7 days before an ended business's data is deleted | date, how to export or reactivate | M |
| E9 | Account paused by an admin / restored | an admin pauses or restores the account for billing reasons | reason, what stops, how to restore | M |
| E10 | Please confirm a charge | a paid extra location or number is approved and waits for the business owner (AA24) | what it is, Stripe's exact amount today, the monthly price, confirm by (business's zone), nothing charged until confirmed | M |
| E11 | Added to your plan | the paid invoice adds the extra location or number | what, monthly price, new monthly total, date | M |
| E12 | Ends on <date> | an extra location is closed or an extra number released | what, the period end date (business's zone), no refund for the days left | M |
| E13 | Nothing was added | an approved extra waited 7 days without payment, or Stripe says it was paid after that day (the payment is refunded, owner rule R6 of 3 Dec 2026) | what, the date, nothing owed, the open invoice canceled | M |
| E14 | Zella Voice changed your plan | Zella Voice saves a new version of a paying business's plan | price and allowances before and after, from when (business's zone) | M |
| E15 | A discount is on your plan | a discount on the plan fee is entered | percent, from when, plan fee only | M |

### F. Usage, packs, auto-reload

| # | Email | When | Main content | M/O |
|---|---|---|---|---|
| F1 | 80% of minutes used | allowance reaches 80% | used / included, days left, options (pack, upgrade, pay-as-you-go) | O |
| F2 | Minutes used up | allowance reaches 100% | what happens now (pay-as-you-go rate or packs), monthly spending limit | M |
| F3 | Pack purchased | pack paid | receipt (C2: pack, amount, card, the purchase date on the business's clock) + new balance | M |
| F4 | Auto-reload charged | auto-reload succeeds | receipt (C2), monthly cap and how much is left | M |
| F5 | Auto-reload failed | auto-reload charge fails | reason, "update card" link, what happens to calls | M |
| F6 | Spending limit reached | the monthly limit stops new pay-as-you-go | limit, how to raise it | M |
| F7 | Pay-as-you-go statement | at each period's close, when pay-as-you-go minutes were used | minutes, rate, amount, which invoice it goes on | O |
| F8 | Pack expiring | 7 days before unused pack minutes expire (if packs expire) | minutes left, expiry date | O |
| F9 | Allowance renewed | at each renewal | new included minutes, texts, emails; rolled-over amounts | O |

### G. Refunds, credits, disputes

| # | Email | When | Main content | M/O |
|---|---|---|---|---|
| G1 | Refund requested | the owner asks for a refund | what was asked, when to expect an answer | M |
| G2 | Refund issued | the refund succeeds | amount, card, 5–10 business days to appear | M |
| G3 | Refund declined | an admin declines | reason | M |
| G4 | Credit applied | a correction credit is used on an invoice (§6.9) | which calls were corrected, amount taken off | O |
| G5 | Dispute opened | the bank opens a chargeback | what it means for the service, how to respond | M |
| G6 | Dispute closed | won or lost | outcome, effect on the account | M |
| G7 | Usage waived | an admin waives usage after a cancelled invoice (§6.9) | which usage, amount, "nothing to pay" | M |
| G8 | Refund partly issued | only part of a requested refund is approved | amount refunded, the rest and why | M |

### H. Billing settings and security (confirmations)

| # | Email | When | Main content | M/O |
|---|---|---|---|---|
| H1 | Auto-debit switched off / on | the owner or a billing admin changes it | who changed it, when, what happens at the next renewal | M |
| H2 | Card updated | the saved card is added, replaced or removed | new card's last 4, who changed it | M |
| H3 | Billing email changed | the billing email or copy list changes | sent to the **old and the new** address, who changed it | M |
| H4 | Spending limit or auto-reload changed | the monthly limit or auto-reload settings change | old and new values, who changed it | M |
| H5 | Billing details changed | business name, address or tax ID on invoices changes | new details, from which invoice | M |
| H6 | Billing role added / removed | someone is given or loses access to billing | who, by whom | M |

### I. Statements

| # | Email | When | Main content | M/O |
|---|---|---|---|---|
| I1 | Yearly billing summary | each January (for the year before) | every invoice and refund, totals, tax, one PDF for the accountant | O |
| I2 | Monthly statement | first of each month | invoices, payments, credits and balance for the month before | O |

### SMS copies of the urgent ones

D1 (payment failed / overdue), A5 (trial ended without payment) and E8 (data deletion warning) are also sent as a
short SMS to the owner's mobile number (Settings › Billing), from the platform's own sender number, never the
business's receptionist number. D4 (final notice) will have the same SMS copy once its producer is built (G-42); until
then nothing queues D4, so no D4 SMS is sent.
The SMS has the amount, the date and a link to the billing page; no invoice details. Once per email (key
`sms:<kind>:<object id>:<occurrence>`, the same object as the email: the invoice when there is one, otherwise
our own row, e.g. the data-deletion schedule for E8), only to an owner who has given a mobile number, and never from development or tests.

## 4. What every email contains (one template)

Every billing email is a catalogue entry of data only, rendered by the one shared email layout
(`web/supabase/functions/_shared/businessEmails.js`, owner decision MA4): the Zella Voice logo, the business's own
logo or initials, a tinted band with a label chip, the summary with stats, a **receipt card** wherever money moved or
will move (lines, period, total, "Amounts in US dollars"), **Now and After** for a monthly total that changes, a
**timeline** for what happens next, one button and at most two quiet links, and the footer. Plain words in every tone,
no exclamation marks. Our own documents (a receipt with no Stripe invoice, the plan change confirmation that E11 links)
are a printable page behind a signed link that works for 7 days (`/documents`, `sql/zella_email_documents.sql`); no
email attaches a file or says one is attached. Stripe's PDF stays the link for invoices (C1) and credit notes (C7).

- Zella Voice header, business name, the email's title in plain words.
- The key facts first (amount, date, card ending, what the owner must do or "nothing to do").
- Invoice details where there is an invoice: number, period, lines, credits, tax, total, currency (USD).
- Buttons: **Pay now** (opens the payment page; "or pay in the app" next to it) and **Update card**, only when action is needed; **View invoice**, **Download PDF**,
  **Billing settings**.
- Dates in the business's own time zone; amounts as `$1,234.56`.
- Automatic payment as Stripe has it (D-136): `autoPayOn` comes from the subscription's `collection_method`
  (`send_invoice` is off), as Stripe last reported it, so an auto-pay-off business with a card on file isn't told its
  card will be charged. Exception: H1 (the auto pay change itself) carries the owner's chosen value. The mode is
  only as new as the last `customer.subscription.updated` applied: the worker claims each subscription's events oldest
  first and a failing one holds later ones back, but one waiting for its parent (`WAITING`) doesn't, so while it waits
  (retries up to 6 hours apart, quarantined after 7 days) a C1 or A2 made from a later Stripe event reads the earlier
  `collection_method`; a scheduled email (B1 and A3, from `zella_billing_email_sweep`) before Stripe's event is applied
  uses the earlier mode too. The recorded mode counts only once a `customer.subscription.updated` for the row's
  current Stripe subscription was applied: Checkout can put a new subscription on a cancelled business's row and keep
  the old one's `collection_method`, so until then the new one's mode is "not reported yet" (on; CodeAnt on #687).
  The trigger `zella_billing_mode_new_subscription` takes that old mode off the row when the subscription id changes
  and the statement leaves the mode at the value it had (a different value written in the same statement is kept),
  so a mode on the row is always the current subscription's; a new one whose applied update recorded no mode is not
  known (CodeAnt nitpick on #687).
  An applied update that recorded no mode (one applied before owner-pay's handler recorded `collection_method`) is
  not known: the facts carry `autoPayUnknown` and no `autoPayOn`, and A2, A3, B1 and C1 use neutral words ("You can see
  how you pay in Zella Voice, under Settings > Billing"), never a card charge or an emailed invoice, and never a
  promise that the plan continues or renews: A2 and A3 say when the trial ends and the price after it, B1 the next
  billing date and the amount (CodeAnt on #687). B1's label, subject, headline and date tile follow it ("Billing",
  "Your next billing date is {date}", "Your next billing date is soon", "Next billing date"; NN-11, tenant review on #687). The SQL file
  refuses to apply before that handler is in place (CodeAnt on #687). C1 checks for an unknown mode before its no-card
  line, so with no card on file and the mode unknown it still uses the neutral words.
- The stop at once (D-63, D-142; `sql/zella_billing_stop_words.sql`): D1 never says the receptionist keeps answering; it says
  it stopped only when the database passes `stopped: true` (an actual stop that is enforced), and the retry date only
  when the database passes `autoPayOn: true` (D1 carries it from the same subscription row as the failure; with no
  such row it is left out, and a missing fact promises no retry). It says calls go to the fallback number only when the database passes `callsForwarded:
  true` (the call gate's action is `forward`, D-76, D-126, G-37); otherwise only that the receptionist stopped
  answering. D2 says the same stop words, "until the payment is confirmed". D3 promises a card retry only with
  `autoPayOn: true` (no "pauses on"). D4 exists only with `autoPayOn: true` (owner decision D-197): off or unknown, it is
  never rendered, so a queued D4 is held and no email or SMS is sent. Nothing queues a D4 yet: the template and the
  hold are built, the producer (with its SMS) is G-42, so no owner receives D4 until G-42 is built. D5 is retired (5 Dec 2026, D-63:
  service stops at the first failed payment, D1 says so); its row stays in the catalogue and nothing sends it.
- Footer: who it was sent to and their real role (a billing intent goes to the business's owners, so "the owner"), why they get this email, how to stop or change it, support.
- For card details, show only the card brand and last 4 digits from Stripe (owner decision R59, 27 Nov 2026); no full addresses, no customer (caller) data.

## 5. Settings the owner sees (Settings › Billing)

- **Payment method**: saved card, **Auto-debit on/off**, update card.
- **Invoices**: every invoice with its status (due, paid, overdue, cancelled), **Pay now** on unpaid ones, PDF.
- Billing email and up to 3 copy addresses.
- Optional emails on/off (F1, F7, F8, F9, G4, I1, I2). Mandatory ones are listed as "always sent".
- **Billing history**: every invoice and receipt with its PDF, and every billing email sent (when, to whom,
  delivered / bounced), with **Resend** for a past invoice email.

## 6. Admin side

- Per business: the same billing history and email log, and a **Resend** button (audited).
- Alerts: a bounced billing email (the owner may miss a failed payment), an email held because the amounts did not
  match, a send that failed after all retries.

## 7. Rules that make it safe

| Rule | How |
|---|---|
| Never twice | each email is one outbox row, key `email:<kind>:<object id>:<occurrence>` (unique). The object is the business object the notice is about, never a Stripe event id (Stripe can send two events for one change): the invoice; for renewal notices the subscription and renewal date; otherwise our own row (refund, dispute, purchase, settings change, deletion schedule). The occurrence names the notice (`d7`, `d3`, `retry2`…`retry4`, or `1`) |
| A lost reply | the outbox row stores the exact request body at its first send attempt; every retry sends the same bytes with Resend's `Idempotency-Key` = the row's key, so a retry returns the first result; a `409 invalid_idempotent_request`, or an outcome still unknown after Resend's idempotency window, holds the row and alerts an admin, never a blind resend |
| Billing email changed | queued emails not yet attempted are rebuilt for the new address in the same transaction; emails already attempted keep their body (they may have been delivered); a held one whose recipient is no longer on the billing list is never resent, only resolved by a person |
| Never lost | failed sends retry with backoff; after the last try an admin alert |
| Never a wrong amount | amounts are fetched from Stripe (the invoice; for charges without one — yearly pay-as-you-go, packs, auto-reload — the PaymentIntent, after the binding check) and must match our `invoices` / `invoice_lines` rows; a mismatch holds the email and alerts |
| Bounces | Resend's delivery and bounce events are recorded; a bounce alerts the admin and shows a banner in the owner's billing page |
| Order | a Paid email is never sent before its Invoice email for the same invoice |
| Not in dev or tests | staging uses Stripe's sandbox and a test inbox; real owners only in production, after the owner's approval |

## 8. Data

- `billing_emails`: `id`, `business_id`, `kind` (A1…G6), `key` (unique), `invoice_id` / `stripe_event_id`,
  `to`, `cc`, `subject`, `status` (`queued` → `sending` → `sent` / `failed` / `held`), `provider_message_id`,
  `delivered_at`, `bounced_at`, `attempts`, `created_at`. Business-scoped, readable by the business's billing
  roles, written by the server only.
- `billing_contacts`: `business_id`, `billing_email`, `cc` (≤ 3), `optional_emails` (which optional kinds are on).

## 9. Tests (before anything goes live)

- SMS copies: D1 sends one SMS (and D4 once G-42 builds its producer; D5 is retired and never sent) to the owner's mobile, none when no mobile is set, none from tests.
- D4 is sent only with automatic payment on (D-197): none with it off or unknown. Today this is tested on a D4 intent
  inserted by hand (rendering and the hold); the test that a real final notice is queued comes with G-42.
- One test per email (every active email; D5 is retired): the right event sends exactly one email with the right
  content; a repeated event sends none. D5: nothing queues it (tests/billing_stop_words/run.sh).
- Paying the same invoice by the email link and in the app at once charges it once.
- Auto-debit off (D-137, D-138): service stops at once on the renewal date while the plan bill is unpaid, and comes back
  as soon as it is paid; no day 4 path and no day 5 pause. Auto-debit on (D-63, D-142): service stops at once when the
  charge fails.
- Renewal notice: auto-debit text with a working card; auto-debit-off text; payment-needed text with no card or a failed last charge.
- Mismatch held; bounce recorded and alerted; optional email off → not sent, mandatory → always sent.
- Stripe sandbox proof that Stripe itself sends no customer email, except its expiring card email if the owner chooses that for B2 (then Zella Voice's B2 stays disabled, and the test checks that it is never sent).

## 10. Open choices for the owner

B2 stays held until the owner decides whether to revise its trigger and copy to work without card expiry, rely on Stripe's own expiring card email, or remove the template. If the owner chooses Stripe's own expiring card email, Zella Voice's B2 notice stays disabled.

Decided by the owner (14 Nov 2026): owners can switch auto-debit off and pay by the email link or in the app;
renewal reminder 3 days before, and also 7 days before for yearly plans; urgent ones (D1, and D4 once G-42 is built) also by SMS.

Optional (on by default, owner can turn off): F1, F7, F8, F9, G4, I1, I2. Everything else is always sent.
The list is complete for every money and billing-settings event in `docs/PAYMENTS_ARCHITECTURE.md`; any new money flow
adds its email here in the same change.

**Facts and dates (sql/zella_billing_email_fixes.sql, 2 Dec 2026).** Applied before `sql/zella_stripe_owner_pay.sql`,
which adds `invoiceId` to the invoice emails on this file's trigger (owner decision, 4 Dec 2026;
`docs/admin/DEPLOY_ORDER.md`). Every billing email gets `hasCard` and, only when
Stripe sent one, the card's brand and last 4 digits (nothing more, NN-9); with no card the email uses its own words and
never names one. `hasFallback` likewise (D5 and D8 say what callers hear when there is no fallback number). Every date
is on the business's own clock in American style ("Feb 1, 2027", AA21, AA27); a business with no known zone gets no
date, so the email is held for a person, never sent in UTC. D1 gives the bank's own reason (Stripe's decline code in
plain words, else "Your bank didn't say why.") and a retry date only when Stripe set one; an unfinished bank check sends
D2. F2 follows the owner's choice at 100%; F3 names the pack's unit and says when Zella Voice added it. Not built:
coupons. **Superseded (D-112, 5 Dec 2026): there is no read only stage; a business whose plan is unpaid is paused for
payment at once (D-63), and R10 of the #169 rebuild retires M1 and `sql/zella_email_read_only.sql`.** Was: the read only stage after 3 days unpaid is built on claude/business-manage-backend
(`sql/zella_billing_read_only.sql`); its email M1 is `sql/zella_email_read_only.sql` (next paragraph).

**Usage at 80% and 100% (sql/zella_email_must.sql, owner decision MA4).** Minutes keep F1 and F2. Texts and emails get
U1 and U2 (texts) and U3 and U4 (emails) at 80% and 100% (BIL-5, REQ-BIL-21; ARCHITECTURE §28 now says 80% and 100%),
and M21 at 105%, when the small reserve for reminders is used too and every text or email stops. 80% is optional; 100%
and 105% are always sent. The other Must emails that touch money are E14 (plan changed by Zella Voice), E15 (discount),
D5 without a fallback number and M1 (the read only stage, retired by D-112 as above). **M1, superseded (sql/zella_email_read_only.sql, built, not applied, being retired;
needs sql/zella_billing_read_only.sql from claude/business-manage-backend first):** a database sweep every 15 minutes
queues it once per unpaid spell, when the source's own read only moment has come (3 days, `read_only_after_days`) and
the pause (5 days, `pause_after_days`; the owner decided on 4 Dec 2026 that everything stops at the first failed plan payment, `BIL-6`, so the read only stage and this email must change) has not, with the unpaid invoice's number and amount due, the read only day and
the pause moment on the business's clock; Stripe subscriptions only; no unpaid invoice on file means no email and an
alert for a person; the start is audited (`billing.read_only_started`).

**Legal line and go live item (owner decision AA30).** Every email's footer and every document name the legal name,
"Zella Voice LLC" (with a non breaking space in "Zella Voice"). The postal address is not given yet, so it is left
out; it is the optional platform setting `legal_postal_address` and appears in every footer and document once it is
set. **Go live item:** set `legal_postal_address` before `email_live` is switched on.

**Emails queued while email was off are never sent (owner decision, 4 Dec 2026, "Don't send old ones").** While
`email_live` is off, every email (billing ones included) finishes as a dry run when its claim runs. One still waiting
when email is switched on is not sent either: it finishes as a dry run with the reason "Queued before email was
switched on" (`sql/zella_email_switch_on_cutoff.sql`, built, not applied). Only emails created after the switch-on are
sent.
