# Zella Voice: payments architecture (v2)

> **Status: v2, for the owner's approval (5 Dec 2026).** This replaces the 12 Nov 2026 draft. Nothing in it is switched
> on: payments stay off (`payments_live` false, the webhook secret unset) until the owner approves each step (`NN-3`,
> `NN-4`). Real charges, refunds and auto reloads need the owner's explicit approval before they go live.
>
> **How it is organized.** Part A (sections A1 to A18) is the owner-readable design: the overview, the owner's
> decisions, one diagram per money flow, the trust boundaries, idempotency end to end, the payment page, the audit of
> the built code (5 Dec 2026) and the gap list. Part B (sections 1 to 17) is the detailed reference from the first
> draft, kept with its section numbers because code comments point to them (for example §6.0a, §8.1, §16.8). Where
> Part B and Part A disagree, Part A and the owner decisions in A2 win, and the disagreement is listed in A17.
>
> **Provider: Stripe (D-34).** Zella Voice is a Wyoming LLC; prices are in US dollars.

**Status words used in this document**

| Word | Meaning |
|---|---|
| **Built, off** | Code and tests are on `main`, not applied to production or deployed, and switched off. |
| **In review** | The code is in an open pull request, not merged. |
| **Proposed** | A design waiting for the owner's answer. Nothing is built. |
| **Not built** | Designed here; no code yet. |

Contents (Part A): [A1 Overview](#a1-the-overview-in-plain-words) · [A2 Owner decisions](#a2-the-owners-decisions-this-design-keeps)
· [A3 Money map](#a3-the-money-map) · [A4 Trust boundaries](#a4-trust-boundaries) · [A5 First payment](#a5-first-payment)
· [A6 Trial](#a6-trial) · [A7 Renewal](#a7-renewal-automatic-payment-on-and-off) · [A8 Failed payment](#a8-failed-payment-and-the-payment-stop)
· [A9 Resume](#a9-resume-on-payment) · [A10 Packs](#a10-packs-and-auto-reload) · [A11 Plan changes](#a11-upgrade-and-downgrade)
· [A12 Refunds](#a12-refunds) · [A13 Disputes](#a13-disputes) · [A14 Idempotency](#a14-the-webhook-inbox-the-outbox-and-idempotency-end-to-end)
· [A15 Payment page](#a15-the-payment-page-secure-frontend-and-our-design) · [A16 Audit](#a16-audit-of-the-built-code-5-dec-2026)
· [A17 Gaps](#a17-gaps-and-risks-with-proposed-fixes) · [A18 Not verified](#a18-what-could-not-be-verified)

---

## A1. The overview in plain words

- **Card numbers never touch Zella Voice** (`NN-9`). The owner types the card into Stripe's own card fields, which sit
  inside Stripe's frames on our payment page. Our page can't read them. We keep only Stripe's ids and, for notices,
  the card brand and last 4 digits.
- **Our database decides every amount** (`NN-6`, `ARC-2`). The browser says *what* the owner wants (pay this bill,
  buy this pack), never *how much*. Prices come from the owner's plan and the pack catalog.
- **Every Stripe write our servers start goes through a queue (the outbox).** Each is stored with its exact body and an
  idempotency key before it is sent, so a retry can never charge twice. The one write the browser makes is confirming a
  payment object our server already created and bound to its amount (a Checkout Session or a PaymentIntent, A5, A9),
  with Stripe.js; a retry, a second tab or a reload confirms that same object, so it can never become a second
  payment. The billing worker sends the queue; when
  the owner is waiting on a page, billing-api sends the row the database just queued through the same shared code
  (`sendOutboxNow`, same body, same key). billing-api also reads from Stripe and makes three direct calls that move no
  money: a card-update page (Customer Portal), expiring an open checkout, and the next-bill preview (§8.1 rule 1).
- **Only Stripe's verified word grants anything.** Stripe's signed webhook is stored once (the inbox). The worker then
  fetches the real object from Stripe and the database checks it is ours, for this business, at our amount, before it
  marks anything paid. A page saying "payment done" never grants anything (`NN-11`).
- **Service follows the plan bill** (D-63, D-123, D-136, D-137, D-138). Automatic payment on: Stripe charges the card on
  the renewal date and retries. Automatic payment off: the plan bill is issued 7 days before the renewal date and the
  owner pays it. With automatic payment on, service keeps running during Stripe's charge window and stops at once if
  the charge fails (D-142). With automatic payment off, service stops on the renewal date while the plan bill is unpaid
  (D-137). Either way it comes back as soon as the bill is paid. A live call is never cut (`BIL-5`).
- **Everything can be repeated safely**: a double click, a second tab, a lost reply, a crashed worker, a webhook sent
  twice or out of order. Section A14 shows the key that stops each one.

---

## A2. The owner's decisions this design keeps

| Decision | What it says | Where in this design | State |
|---|---|---|---|
| D-34 (13 Nov 2026) | Stripe, US LLC, USD | all | decided |
| Card fields in our page (27 Nov 2026, review M4) | Stripe Elements card fields and Address Element in our Zella Voice look (Checkout Sessions, `ui_mode: custom`); approved on the condition of an **enforcing CSP** on those pages, a go live gate | A15, §6.1, §14 | built, off |
| Hosted fallback (27 Nov 2026, review M3) | Stripe's own page only when our page can't load Stripe.js, or by the `onboarding_checkout_mode` setting | A5, §6.1 | built, off |
| "I agree" box (27 Nov 2026) | required, unticked, words rebuilt by the server; stored with its sha256 | A15, §6.12 | built, off |
| Auto pay on by default (27 Nov 2026) | the owner (only the business owner) turns it on or off; Stripe's `collection_method` | A7, §6.11 | built, off |
| R59 (27 Nov 2026) | only brand and last 4 of the card are stored | §9 | built, off |
| International cards (27 Nov 2026) | any country, prices in USD | §6.1 | built, off |
| P9 | packs last 90 days, no rollover | A10, §4 | built, off |
| Refund policy (4 Dec 2026) | plan fee within 24 hours of payment; setup fee and unused packs within the same 24 hours if no work started; usage never; no 30 day guarantee | A12 | **code still has the old rules (G-08)** |
| **D-190: refunds are owner-run (5 Dec 2026, answering Q-7)** | "we will call the business and first retention will be done; every refund will be processed from the Zella Voice owner end from the dashboard": **no automatic refunds anywhere.** Every refund is processed by a Zella Voice owner from the admin dashboard, after a retention call. Where a design said "refunded automatically", it now raises an urgent alert and records what is owed back, and a Zella Voice owner decides | A12 | partly built (G-08, G-39) |
| D-63 (4 Dec 2026), D-123 | everything stops at once on a failed plan payment and resumes when the current invoice is paid | A8, A9 | in review (#671 to #683) |
| D-76, D-126 | while stopped, calls forward to the business's own number; with no number the call ends politely and Zella Voice is alerted | A8 | in review (#679) |
| D-112, D-124, D-132 | while stopped, members can't change business data, with listed exceptions (opt-outs, paying, data requests, removing a team member) | A8 | in review (#676) |
| D-125 | the stop has its own live switch `payment_stop_live`, off; off means dry run only | A8 | in review (#671) |
| D-121 (decided 5 Dec 2026, PR #604) | a checkout stuck "preparing" that never reached Stripe is released after 1 hour | A5 | decided; built in #604, in review |
| D-122 | CodeAnt reviews every pull request | process | decided |
| **D-136 (5 Dec 2026)** | automatic payment ON: Stripe charges and retries. OFF: Stripe charges nothing; the business pays the bill itself. Either way service is off while the current plan bill is unpaid and back on as soon as it is paid. (With D-142: auto pay ON stops only once Stripe's charge fails; with D-137: auto pay OFF stops on the renewal date while unpaid.) | A7, A8 | partly built (G-01 to G-05) |
| **D-137 (5 Dec 2026)** | automatic payment OFF: service stops **on the renewal date** if the new plan bill is unpaid, and comes back as soon as it is paid | A7, A8 | not built (G-01, G-02) |
| **D-138 (5 Dec 2026)** | "It's a prepaid service." Automatic payment OFF: the next period's plan bill is issued **7 days before the renewal date**, with the email and reminders, and can be paid then. Paid by the renewal date means no break. This replaces the 27 Nov "no paying early" rule **for the plan's renewal bill** | A7 | proposed design (A7.2), not built (G-03) |

| **D-140 (5 Dec 2026)** | automatic payment is ON by default at onboarding; turning it off asks the owner for a reason, stored and audited; one line says why on helps: no break at renewal | A7.1 | not built (G-21) |
| **D-141 (5 Dec 2026)** | with automatic payment off, auto reload is off too: nothing is charged automatically | A10 | not built (G-22) |
| **D-142 (5 Dec 2026)** | with automatic payment on, service keeps running during Stripe's charge window and stops at once only if the charge fails | A7.1, A8 | in review with the payment stop (#671 to #691): stops on `invoice.payment_failed`; `main` still pauses after 5 days (G-07) |
| **D-143 (5 Dec 2026)** | a plan change inside the 7 days before renewal, with automatic payment off, voids the early bill and issues a new one for the new plan: the old bill is voided first, never two payable bills at once; a payment on a voided bill is refunded automatically and alerted (the automatic refund is replaced by the 5 Dec rule that refunds are owner-run: an urgent alert and a Zella Voice owner refunds it from the dashboard); the owner is emailed the new bill | A7.3 | not built (G-23) |
| **D-144 (5 Dec 2026)** | an upgrade or a new extra line while a prepaid renewal credit is waiting is allowed, prorated and paid with the change; the change never absorbs the credit; the early bill is corrected (void and reissue if unpaid, a top-up bill if paid) | A7.3 | not built (G-23) |
| **D-160 (5 Dec 2026)** | downgrades start only from the business's own app, effective at the next period | A11.2 | not built (G-35) |
| **D-161 (5 Dec 2026)** | an admin-started upgrade only when the business asked; the prorated bill is paid at once by the business owner on the confirm screen (D-159); the plan changes only when paid; unpaid, the pending upgrade ends within the preview window | A11.1 | not built (G-33) |
| **D-162 (5 Dec 2026)** | a downgrade over the new plan's limits shows the lost benefits and the price to keep the extras; accepted extras are added to the bill | A11.2 | not built (G-34) |
| **D-200 (5 Dec 2026)** | unpaid pay-as-you-go usage alone never stops service; only an unpaid plan bill does (D-137); usage gets the normal unpaid-invoice reminders | A7.2 | the stop rule already follows it (#691); #703's grant is being aligned |
| **D-201 (5 Dec 2026), "New period, never overage"** | when the early bill is verified paid, the new period opens at the renewal moment from our scheduler; Stripe's renewal events only confirm and record. With automatic payment on, the renewal hour's usage is counted and moved into the new period once Stripe's paid event opens it. Usage timestamped after the renewal moment is never charged as pay-as-you-go | A7.2, §6.3 | not built: G-44 |
| **D-202 (5 Dec 2026)** | a plan bill Stripe marks uncollectible is listed but not payable in the app, and the paused alert says only: "This bill can't be paid here. Contact Zella Voice support and we'll sort it out with you." No promise to take the payment or turn service back on | A8 | #702 |
| **D-197 (5 Dec 2026)** | keep the D4 final notice: sent the day before Stripe's last automatic card retry, only when automatic payment is on, with its SMS; only D5 (the old day 5 pause) is retired | `docs/BILLING_EMAILS.md` | in review (#699) |
| **D-153 (5 Dec 2026)** | turning automatic payment back on while stopped charges the open plan bill at once (idempotent); service resumes when it is paid | A9 | not built (G-28) |
| **D-154 (5 Dec 2026)** | grace for a stopped business: the Zella Voice owners can grant any number of days from the admin dashboard, other Zella Voice admins at most 2 days; audited; the stop check honors it | A8 | not built (G-29) |
| **D-155 (5 Dec 2026)** | paid extras added from the admin dashboard: requested by the team, approved by a Zella Voice owner, and the business owner is told before being charged | §6.6a | partly built (G-30) |

The 27 Nov 2026 rule "no paying before Stripe has made the renewal invoice" still holds for everything else (packs are
bought when wanted; there is no "pay ahead" for usage).

---

## A3. The money map

Every way money moves, who starts it, and who decides.

```mermaid
flowchart LR
  subgraph Owner["Business owner (browser, untrusted)"]
    o1[Pay the first bill<br/>or start a trial]
    o2[Pay a plan bill<br/>Pay now]
    o3[Buy a pack]
    o4[Auto pay on or off]
    o5[Ask for a refund]
    o6[Update card<br/>Stripe's page]
  end
  subgraph ZA["Zella Voice admin"]
    a1[Plan change<br/>upgrade or downgrade]
    a2[Approve a refund<br/>Zella Voice owner only]
  end
  subgraph ZV["Zella Voice (trusted)"]
    api[billing-api<br/>who is asking, what they want]
    db[(Postgres rules engine<br/>prices · binding · ledger ·<br/>inbox · outbox · payment stop)]
    wk[billing-worker<br/>sends the outbox, applies the inbox]
    wh[billing-webhook<br/>signature, store once]
    use[Usage<br/>calls · texts · emails]
  end
  subgraph ST["Stripe"]
    cs[Checkout Session<br/>first payment]
    sub[Subscription<br/>renewals · retries]
    inv[Invoices<br/>plan bills · prepaid bills]
    pi[PaymentIntents<br/>packs · auto reload]
    rf[Refunds]
    dp[Disputes]
    portal[Customer Portal<br/>card update only]
  end
  o1 & o2 & o3 & o4 & o5 --> api --> db
  o6 --> portal
  a1 & a2 --> db
  use --> db
  db --> wk
  wk -->|stored body + key| cs & sub & inv & pi & rf
  cs & sub & inv & pi & rf & dp & portal -->|signed events| wh --> db
```

Three rules on every path: **the browser never sends an amount**; **every money command goes through the outbox**
(the worker sends it, or billing-api sends the row the database just queued through the same shared `sendOutboxNow`,
with the same stored body and key; billing-api's own direct calls are reads and three calls that move no money: the
Customer Portal, expiring a checkout, the next-bill preview); **only a verified, fetched and bound Stripe object grants
anything** (§6.0a, §6.0b).

---

## A4. Trust boundaries

```mermaid
flowchart LR
  subgraph B["1 · Browser: untrusted"]
    page[Our payment page<br/>Zella Voice look]
    frames[Stripe's card and address fields<br/>Stripe's iframes · js.stripe.com]
  end
  subgraph E["2 · Edge functions: thin adapters"]
    api[billing-api<br/>size limit · rate limit · sign in ·<br/>owner check in the database<br/>one migration check runs before it, G-10]
    wh[billing-webhook<br/>size limit · HMAC over raw bytes ·<br/>5 minute window · mode check]
    wk[billing-worker<br/>secret header · restricted key]
  end
  subgraph D["3 · Database: decides everything"]
    fn[security definer functions<br/>pinned search_path · role check first]
    tb[(tables · row security on ·<br/>no client policies on money tables)]
  end
  subgraph S["4 · Stripe"]
    sapi[Stripe API]
  end
  page -- "session token, WHAT not how much" --> api
  page -. "card typed only here" .-> frames
  frames -- "card data, tokenized" --> sapi
  api --> fn --> tb
  sapi -- "signed webhook" --> wh --> fn
  wk -- "claim SKIP LOCKED" --> fn
  wk -- "restricted key · Idempotency-Key · 10 s timeout" --> sapi
  api -- "client_secret: checked ours, passed through, never stored" --> page
```

| Boundary | What crosses | What protects it | Built? |
|---|---|---|---|
| Browser → billing-api | the action, our ids, the consent hash, an idempotency key | 4 KB body limit, per-person rate limit, the owner's own sign in checked by the database function first (`TEN-3`, `TEN-4`), except one server-key migration check that `checkout_start` runs before it (G-10) | built, off (G-10, G-11) |
| billing-api → browser | the client secret of a session or PaymentIntent we checked is ours, the publishable key | binding checks before any secret leaves; never stored or logged | built, off |
| Browser → Stripe | the card, typed into Stripe's frames | Stripe.js only from `js.stripe.com/clover`, enforcing CSP on the pay pages | built, off (G-13, G-14) |
| Stripe → billing-webhook | signed events | HMAC SHA-256 over the raw body, every `v1`, constant time, 5 minute window, 500 KB limit, mode check | built, off (G-12) |
| billing-worker → Stripe | stored commands | restricted key, `Idempotency-Key` on every POST, 10 s timeout, stored body resent unchanged | built, off |
| Edge → database | RPC | money tables: row security on, no client policies, server-only functions revoked from `anon` and `authenticated` | built, off |

---

## A5. First payment

The owner pays on the onboarding Pay step, in our page, with Stripe's card fields (a Checkout Session, `ui_mode:
custom`). Built, off.

```mermaid
sequenceDiagram
  autonumber
  actor BO as Business owner
  participant PG as Our Pay page
  participant API as billing-api
  participant DB as Postgres
  participant ST as Stripe
  participant WH as billing-webhook
  participant WK as billing-worker
  BO->>PG: tick "I agree", press Pay
  PG->>API: checkout_start (business, page key, packs, auto pay, consent hash)
  API->>DB: zella_owner_billing_checkout_start AS THE OWNER (owner check, plan, price, consent words rebuilt)
  DB-->>API: checkout (one open per business, same key and selection = same checkout)
  API->>DB: queue customer, product, prices, session (each its own key)
  API->>ST: send each stored command (Idempotency-Key = its key)
  API->>ST: GET the session: ours? this business? open? custom? amount = ours? same mode?
  API-->>PG: client_secret + publishable key (memory only)
  PG->>ST: Stripe.js mounts card fields, createPaymentMethod (no charge), confirm
  Note over PG,ST: 3-D Secure opens in Stripe's own frame
  PG->>PG: "Confirming your payment" (never "paid")
  ST->>WH: checkout.session.completed, invoice.paid (signed)
  WH->>DB: store once (unique event id), answer 200
  WK->>ST: fetch the invoice
  WK->>DB: binding check → paid amount = our amount, lines = our prices → active, period, allowances, ledger
  PG->>API: checkout_return (polling with backoff)
  API-->>PG: confirmed → "Payment received"
```

**A checkout stuck "preparing"** (D-121, decided 5 Dec 2026, PR #604): if billing-api stops after reserving the checkout but
before anything reached Stripe, the row would hold the plan. The proposal releases it after 1 hour (or at once on a
consent mismatch), only when no session command was ever tried.

---

## A6. Trial

A trial is turned on per business by an approver with `billing.manage` (D-79). The card is saved at the start and
nothing is charged for 5 days; the setup fee and the first plan payment are charged at the trial's end. Built, off.

```mermaid
sequenceDiagram
  autonumber
  actor BO as Business owner
  participant DB as Postgres
  participant ST as Stripe
  participant WK as billing-worker
  BO->>DB: Pay step with a trial: amount today $0, consent recorded
  WK->>ST: Checkout Session, mode subscription, trial_end = now + 5 days
  BO->>ST: card saved in Stripe's fields (3-D Secure if asked)
  ST-->>DB: checkout.session.completed + the $0 first invoice (fetched, bound)
  DB->>DB: subscription "trial", trial allowances
  DB->>ST: setup fee as a pending invoice item (key setupfee:{checkout})
  ST-->>DB: customer.subscription.trial_will_end (2 days before) → reminder
  alt owner cancels in the trial
    DB->>ST: DELETE the subscription (key cancelnow:{subscription}:{version}), nothing charged
  else trial ends, charge succeeds
    ST-->>DB: invoice.paid (plan + setup fee) → active, first period
  else charge fails
    ST-->>DB: invoice.payment_failed → past due → the payment stop (A8)
  end
```

---

## A7. Renewal: automatic payment on and off

### A7.1 The two modes (D-136, D-137, D-138)

| | Automatic payment ON (default) | Automatic payment OFF |
|---|---|---|
| Stripe setting | `collection_method: charge_automatically` | `collection_method: send_invoice` |
| When the plan bill exists | Stripe makes it on the renewal date | **7 days before the renewal date** (D-138, A7.2) |
| Who pays | Stripe charges the saved card, then retries (days 2, 3 and 4) | the owner, with Pay now in the email or the CRM |
| Paid by the renewal date | (charged on it) | no break in service |
| Unpaid on the renewal date | service keeps running during Stripe's charge window (about an hour) and stops at once only if the charge fails (D-142) | **service stops on the renewal date** (D-137) |
| Comes back | as soon as the current plan bill is paid | as soon as the current plan bill is paid |
| Turning it off | | asks the owner for a reason, stored and audited; the dialog says "Automatic payment avoids a break at renewal" (D-140) |
| Auto reload | allowed, as set by the owner | off: nothing is charged automatically (D-141) |

```mermaid
flowchart TD
  r([Renewal coming]) --> m{Automatic payment?}
  m -- ON --> on1[Renewal date: Stripe makes the bill<br/>and charges the saved card]
  on1 --> on2{Charge succeeded?}
  on2 -- yes --> ok([Service continues<br/>new period, new allowances])
  on2 -- no --> stop
  m -- OFF --> off1[7 days before: our prepaid bill<br/>issued, email + in-app notice]
  off1 --> off2[Reminders: 3 days before, 1 day before]
  off2 --> off3{Paid by the renewal date?}
  off3 -- yes --> ok
  off3 -- no --> stop[Service stops on the renewal date<br/>calls forward · automations pause ·<br/>members read only · paying always works]
  stop --> pay{Owner pays the current plan bill}
  pay --> back([Service back on at once])
```

### A7.2 The prepaid bill 7 days early (D-138): proposed design, not built

Stripe makes a subscription's renewal invoice only on the renewal date, so a bill 7 days earlier is ours to create.
Three ways were weighed:

| Option | How | Double billing avoided by | Weak points |
|---|---|---|---|
| **A, chosen: early bill + credit item made with it** | 7 days before renewal our worker creates a one-off invoice for the next period's plan price (`send_invoice`, due on the renewal date) **and**, in the same chain, a negative pending invoice item for the same amount on the subscription. At renewal Stripe puts that item on its usual renewal invoice, which totals $0 (plus any pay-as-you-go) | the renewal invoice is always $0 for the plan; the early bill is the only plan bill that can be paid | the credit item must be removed before any other invoice for that subscription can sweep it up (a plan change, an extra line, a cancel, auto pay turned on), see the rules below |
| B: credit added to the renewal draft | add the negative item only after the early bill is paid, while Stripe's renewal draft is open | one credit per renewal invoice | depends on our worker acting inside Stripe's draft hour; needs a fallback when it doesn't |
| C: customer balance, pause collection, or shifting Stripe's billing date | a credit balance; Stripe voiding its own invoices; Stripe's period running 7 days ahead | as named | a balance can be used up by an upgrade invoice; pausing voids upgrade and extra invoices too; shifting dates breaks on every auto pay change |

Option A replaces the first draft's option B (5 Dec 2026, review with the backend engineer): it doesn't depend on
the worker's timing.

```mermaid
sequenceDiagram
  autonumber
  participant DB as Postgres (scheduler)
  participant WK as billing-worker
  participant ST as Stripe
  actor BO as Business owner
  Note over DB: 7 days before the renewal date, auto pay OFF, no early bill for this period yet
  DB->>DB: one prepaid_bills row (unique business + period, version 1) · outbox chain
  WK->>ST: POST /v1/invoices (send_invoice, due on the renewal date, pending items excluded, draft) · key prepay:{sub}:{period}:v1:invoice
  WK->>ST: POST /v1/invoiceitems (the recurring total, invoice = that draft) · key prepay:{sub}:{period}:v1:item
  WK->>ST: POST /v1/invoiceitems (minus the same total, subscription = ours, pending) · key prepay:{sub}:{period}:v1:credit
  WK->>ST: POST /v1/invoices/{id}/finalize · key prepay:{sub}:{period}:v1:finalize
  ST-->>DB: invoice.finalized → "Your plan bill" email (owner-paid words), in-app notice
  Note over DB: reminders 3 days and 1 day before the renewal date, while unpaid
  BO->>ST: Pay now (the bill's own PaymentIntent, our page)
  ST-->>DB: invoice.paid (manual, fetched, bound to the prepaid_bills row) → "Paid in advance", receipt
  Note over ST: renewal date: Stripe's renewal invoice = plan price + our credit item = $0 (plus pay-as-you-go)
  ST-->>DB: invoice.finalized (subscription_cycle, our credit line on it, invoice.paid follows at once when it is $0)
  alt early bill paid
    DB->>DB: new period, new allowances, no break
  else early bill unpaid
    DB->>DB: no new period: the stop holds from the renewal moment (D-137) · paying the early bill later opens the period at once
  end
```

Rules that make it safe:
- **Exactly one item on the early bill.** The draft invoice is created first with pending items excluded
  (`pending_invoice_items_behavior: exclude`), and the plan item is attached to that draft by its id, so the early bill
  never sweeps in pending pay-as-you-go or other items, and never misses its own. The credit is created before the
  bill is finalized, so the bill can't be paid while its credit is missing (#703). If the finalize fails, the credit
  and the draft are removed and the normal renewal invoice becomes the bill.
- **One payable plan bill.** The early bill is the only plan bill with money due; Stripe's renewal invoice is $0 for the
  plan. The `prepaid_bills` row (unique business + period, with a version) ties them together.
- **The grant (D-201, owner, 5 Dec 2026: "New period, never overage").** When the period's early bill is verified paid
  (its own `invoice.paid`, fetched and bound to the `prepaid_bills` row and amount), our scheduler opens the new plan
  period at the renewal moment itself, with its allowances, so usage after the renewal moment never lands in the old
  period or as pay-as-you-go. Stripe's renewal invoice (`invoice.finalized` and `invoice.paid`, billing reason
  `subscription_cycle`, the plan line netted to $0 by our credit, bound to the `prepaid_bills` row) only confirms and
  records it; a mismatch there raises an alert and changes nothing already granted (G-44). Before G-44 is built, the
  period opens from that finalized renewal invoice, as #703 builds it. It never waits for the rest of that invoice to be paid:
  pay-as-you-go usage on it is a separate charge. With automatic payment off, an invoice that still has usage on it
  stays open for the owner to pay, and that never holds back the plan period or its allowances. The early bill's own
  `invoice.paid` (billing reason `manual`, bound to the `prepaid_bills` row and amount) opens the period at once when the
  renewal has already passed. A renewal invoice that is $0 is paid by Stripe at once; its `invoice.paid` finds the period
  already open and changes nothing.
- **A $0 renewal never grants on its own.** Our credit makes the renewal invoice $0 whether or not the early bill was
  paid, and Stripe marks a $0 invoice paid at once. So a `subscription_cycle` invoice that carries our credit line,
  bound to a `prepaid_bills` row, opens the period (from `invoice.finalized` or `invoice.paid`, whichever comes first)
  only when that early bill is verified paid (its own `invoice.paid`, fetched and bound to the row and amount). With
  the early bill unpaid it grants nothing, and the stop holds from the renewal moment (D-137) until the early bill is
  paid. Test: an unpaid early bill, then the $0 renewal's `invoice.finalized` and `invoice.paid`: no new period, still
  stopped; then the early bill paid: the period opens once (#703; CodeAnt on #689).
- **Unpaid usage is not the plan bill (D-200, owner, 5 Dec 2026).** Unpaid pay-as-you-go usage alone never stops
  service; only an unpaid plan bill does (D-137). Usage gets the normal unpaid-invoice reminders.
- **No stop and no overage in the gap.** Between the renewal moment and Stripe's $0 renewal invoice (about an hour) the
  stop check treats "early bill for the next period paid" as not stopped, and with D-201 the new period is already open,
  so that hour's usage counts against the new allowances. Test (G-44): a call just after the renewal moment with the
  early bill paid and Stripe's renewal not yet arrived is counted in the new period, never charged as pay-as-you-go.
- **The credit item never lands anywhere else.** Before any other invoice for the subscription can be created (a plan
  change, an extra line, a final invoice after a cancel, auto pay turned on), the worker deletes the pending credit item
  (`DELETE /v1/invoiceitems/{id}`) and voids or reissues the early bill. If Stripe says the item is already on an
  invoice (renewal already happened), the change waits for the next period.
- **Deletes are reconciled, not keyed.** Stripe's idempotency keys apply to POST requests only, so a `DELETE` (the
  credit item, a draft early bill) has no Stripe-side protection. Our outbox key (`prepay_credit_delete:{item}`) only
  makes sure we store and send the command once. When the reply is lost, the worker never assumes either way: it reads
  the item back (`GET /v1/invoiceitems/{id}`). Deleted, or `resource_missing`, counts as done; still pending, the delete
  is sent again; on an invoice, the change waits as above. A draft invoice is reconciled the same way with
  `GET /v1/invoices/{id}` (`ARC-4`: an unknown result is reconciled with the provider before any retry).
- **Auto pay turned on in the window**: an unpaid early bill is voided and its credit deleted (Stripe charges at
  renewal, D-136); a paid one stays, with its credit. **Turned off in the window**: the early bill is issued at once.
- **Cancel at period end in the window**, two cases:
  - **Unpaid early bill:** void it (`prepay_void:{invoice}`) and delete its pending credit
    (`prepay_credit_delete:{item}`). Nothing was paid, so nothing is owed back.
  - **Paid early bill:** Stripe won't void a paid invoice, so it stays as it is, paid. Its pending credit is deleted
    (it would otherwise land on the final pay-as-you-go invoice after the cancel, §6.9). The payment is for a period
    that never starts, so a refund obligation is recorded: a `billing_refunds` row in status `requested` (kind
    `plan_prepay`, the amount paid, the reason) and an urgent alert. **Owner, 5 Dec 2026 (Q-7):** the business gets a
    retention call first, and a Zella Voice owner decides and processes any refund from the admin dashboard (A12).
    Nothing is refunded automatically (G-08).
- **Emails.** The early bill uses the invoice email (C1) with owner-paid words; reminders at 3 days and 1 day before
  ("Pay by {date} to keep your service on"); "Paid in advance, thank you" on payment; on the renewal date, if unpaid,
  "Your service is paused until your bill is paid". No invoice or "paid" email for the $0 renewal invoice, whether the early bill is paid or not (the early bill's own
  C9 or C10 says where things stand). Dates on the
  business's own clock (`DB-10`).
- **Auto pay ON is unchanged**: no early bill; Stripe charges at renewal.
- **Sandbox proofs** (A18): a subscription-scoped pending negative item lands on the renewal invoice; a $0
  `send_invoice` renewal invoice is marked paid without an email; deleting a pending item; voiding an open one-off
  invoice; what Stripe answers when a PaymentIntent is processing on a bill we void.

### A7.3 A plan change inside the 7 days (D-143, D-144): proposed design, not built

**D-144: an upgrade or a new extra line while the credit waits.** The change is allowed and paid with its own
prorated invoice, and must never absorb the prepaid credit. The worker deletes the credit
(`prepay_credit_delete:{item}`), sends the change with its unchanged body, and as soon as Stripe returns the change's
invoice re-creates the credit for the bill's **unchanged** total, the old plan's (`prepay:{sub}:{period}:v{n}:credit_r{k}`):
the change is `pending_if_incomplete` (A11.1), so the subscription keeps the old price until the change is paid.
Only once the change is verified paid and applied are the credit and the early bill corrected to the new total. If the
change's payment fails, or the pending change expires, nothing more happens: the credit stays at the old total, which
matches the price the renewal will charge (#708 tests both; CodeAnt on #689). Two credits are never on the subscription at once: the swap happens only more
than an hour before renewal. A change confirmed in the last hour before renewal, while
the credit is placed, is refused (`CHANGE_AFTER_RENEWAL`, with the renewal time on the business's clock): nothing is
queued or held, because its 15-minute quote would be stale after the renewal (D-161). The owner makes it after the
renewal, with a new quote. (Changed 5 Dec 2026 from "made just after the renewal"; built in #708.) A downgrade or an extra line ending at
the period end corrects the credit to the lower total; the excess paid raises an urgent alert for a Zella Voice owner to refund from the dashboard (G-08).

**D-143: the plan change voids and reissues an unpaid early bill.**

```mermaid
sequenceDiagram
  autonumber
  actor A as Admin or owner
  participant DB as Postgres
  participant WK as billing-worker
  participant ST as Stripe
  actor BO as Business owner
  A->>DB: plan change confirmed, auto pay OFF, early bill v1 issued and unpaid
  DB->>DB: lock the prepaid_bills row · status replacing · Pay now refuses BILL_REPLACED
  DB->>DB: outbox void v1 only (its credit stays for now) · key prepay_void:{old invoice}
  WK->>ST: POST /v1/invoices/{old}/void
  alt Stripe voided it
    ST-->>DB: invoice.voided (fetched) → v1 void
    DB->>DB: only now: delete v1's credit (prepay_credit_delete:{item}), then v2 in the #703 order · keys prepay:{sub}:{period}:v2:invoice, :item, :credit, :finalize
    WK->>ST: create and finalize v2 (the new plan's price, due on the renewal date)
    ST-->>DB: invoice.finalized → email "Your new plan bill, it replaces the earlier one"
  else Stripe refused: v1 was paid a moment before
    ST-->>DB: invoice.paid for v1 → v1 stays paid, nothing is voided, v1's credit stays in place for now
    DB->>DB: the D-144 paid path: higher total → top-up bill for the difference, then the credit swapped to the NEW total · lower total → credit swapped to the new total, excess raised to a Zella Voice owner (urgent alert)
  end
  Note over DB,ST: a payment that still lands on a voided bill → urgent alert, a Zella Voice owner refunds it from the dashboard
```

- **Never two payable bills.** The new bill is created only by the after-void step, after Stripe confirmed the void, and
  the `prepaid_bills` row (unique business + period, with a version number) is locked for the whole change. Pay now
  always reads the row's current version.
- **Idempotent.** Each version has its own keys (`:v<n>:`); a repeated plan-change confirm finds the row already
  `replacing` and does nothing; a void retried after a lost reply reuses its key.
- **Void first, credit after.** The old bill's credit is deleted only after Stripe confirms the void. So if the owner's
  payment wins the race, Stripe refuses the void, the paid bill keeps its credit, and the renewal stays covered: the
  renewal can never charge the full price on top of a paid early bill.
- **Paid at the same moment.** Stripe refuses to void a paid invoice; the paid bill wins and the change follows the
  D-144 paid path (A7.3 above): a higher new total gets a top-up bill for the difference, and the renewal credit is
  swapped to the new total, so the renewal nets to $0 and the difference is billed once (on the top-up), never again at
  renewal; the period opens only when v1 and the top-up are both paid. A lower new total swaps the credit down to the
  new total, so no excess Stripe credit is left, and the excess paid is raised to a Zella Voice owner (A12). The swap
  happens only more than an hour before renewal; inside that hour the change itself is refused (`CHANGE_AFTER_RENEWAL`).
  Test-mode proofs to run with the owner's approval (A18): an upgrade and a downgrade where the paid old bill wins the
  void race.
  A payment Stripe reports on a bill our record holds as void raises an urgent alert with the amount; a Zella Voice
  owner refunds it from the admin dashboard (A12). Nothing is refunded automatically (owner, 5 Dec 2026).
- **Emails.** The new bill's email says it replaces the earlier one and gives the same renewal date; the reminders
  follow the new bill.

---

## A8. Failed payment and the payment stop

```mermaid
stateDiagram-v2
  [*] --> active
  active --> stopped: auto pay ON · charge failed (invoice.payment_failed)
  active --> stopped: auto pay OFF · renewal date passed, current plan bill unpaid (D-137)
  stopped --> active: the current plan bill paid (invoice.paid, bound)
  stopped --> stopped: Stripe retries fail · reminders
  stopped --> alert_30: 30 days unpaid
  alert_30: alert for a person · nothing cancelled or deleted automatically
  note right of stopped
    one check: zella_payment_stop(business) (PR 671)
    calls forward to the business's own number (PR 679)
    automations pause, nothing dropped (PR 682)
    members read only, exceptions D-124 and D-132 (PR 676)
    banner, notice, Pay now (PR 683)
    a live call is never cut (BIL-5)
    switch payment_stop_live off = dry run only (D-125)
  end note
```

Built today on `main` (off): `zella_billing_nonpayment_sweep` pauses only after **5 days** past due
(`sql/zella_stripe_renewals.sql:164-181`), which D-63 replaced. The payment-stop pull requests #671 to #683 (in review)
build the stop at once for `past_due` and `paused_nonpayment`. For automatic payment OFF, D-137 needs the same check
to treat an open current-period plan bill as stopped from the renewal date (G-01), and the legacy daily
`zella_check_renewals` must stop marking Stripe subscriptions past due on its own 2-day rule (G-02).

What callers hear while stopped is D-76: calls go to the business's own number.

**Grace (D-154, not built, G-29).** From the admin dashboard, a Zella Voice owner can give a stopped business any number
of days of grace; any other Zella Voice admin at most 2 days. Each grant is audited (who, business, days, until when,
reason), needs the admin's two-step sign in, and the one stop check (`zella_payment_stop`) answers "not stopped,
reason grace, until {time}" while it lasts. When grace ends and the bill is still unpaid, the stop starts again at
once. Grace never changes what is owed and never marks a bill paid.

---

## A9. Resume on payment

```mermaid
sequenceDiagram
  autonumber
  actor BO as Business owner
  participant PG as Pay page
  participant ST as Stripe
  participant WH as billing-webhook
  participant DB as Postgres
  BO->>PG: Pay now on the open plan bill (banner, email, or the CRM)
  PG->>ST: confirm the bill's own PaymentIntent (one per invoice: never a second charge)
  ST->>WH: invoice.paid
  WH->>DB: store once
  DB->>DB: fetch, bind → subscription active, past_due_since cleared, new period opened
  DB->>DB: zella_payment_stop answers "not stopped": calls, automations, writes back at once
  DB-->>BO: "Payment received. Your service is fully back on." (notice, and email when email is live)
```

**Turning automatic payment back on while stopped (D-153, not built, G-28).** The owner agrees to the amount ("I
agree ... to charge this card $X now"), the switch is sent to Stripe as today, and once Stripe confirms the change
(`customer.subscription.updated`) the worker pays the open plan bill on the saved card at once:
`POST /v1/invoices/{id}/pay`, key `autopay_pay:{invoice}:{autopay version}`, one per invoice and choice. A repeated
switch, a second tab or a lost reply never charges twice: the key and Stripe's invoice (paid once) stop it. Service
resumes from the verified `invoice.paid`, as above; a declined card leaves the business stopped with the bank's reason.

Only the **current** period's plan bill resumes service. An older period's bill, paid late, is recorded only
(`sql/zella_stripe_renewals.sql:87`). Updating the card on Stripe's page does not resume service by itself; the next
Stripe retry or Pay now does.

---

## A10. Packs and auto reload

```mermaid
sequenceDiagram
  autonumber
  participant U as Usage entry
  participant DB as Postgres
  participant WK as billing-worker
  participant ST as Stripe
  alt owner buys a pack
    DB->>DB: zella_owner_pack_buy (owner, key, consent) → one pending purchase per key
  else balance at the owner's threshold, auto reload on
    U->>DB: zella_billing_maybe_reload: settings row lock + advisory lock + one pending reload index + monthly cap
  end
  DB->>DB: outbox PaymentIntent (saved card, off_session) · key pack:{purchase} or reload:{purchase}
  WK->>ST: POST /v1/payment_intents
  alt succeeded
    ST-->>DB: payment_intent.succeeded → bound (ours, amount, customer) → pack granted once, ledger
  else card declined or bank asks to confirm
    ST-->>DB: purchase failed, nothing added · owner can finish it on the pack page (same PaymentIntent)
  end
```

Built, off (`sql/zella_stripe_packs.sql`, `sql/zella_stripe_owner_pay.sql`). **D-141:** with automatic payment off,
auto reload is off too; nothing is charged automatically (not built, G-22). Buying a pack by pressing Buy stays allowed.

---

## A11. Upgrade and downgrade

**Owner decisions (5 Dec 2026):**
- **D-160:** a downgrade starts only from the business's own app (the business owner), and takes effect at the next
  period.
- **D-161:** an upgrade started by a Zella Voice admin happens only when the business asked for it. The prorated bill is
  made at once and the business owner pays it at once, on the confirm screen with the exact amount (D-159). The plan
  changes only when that payment succeeds. Unpaid means nothing changes, and the pending upgrade ends within the preview
  window (about 15 minutes).
- **D-162:** a downgrade below what the business uses today (locations, numbers, seats, languages and other limits)
  first shows a pop-up listing the benefits that will be lost and the monthly charge to keep the extras. If the owner
  accepts, those extras are added to the bill from the next period.

### A11.1 Upgrade (D-161): proposed changes to the built flow

```mermaid
sequenceDiagram
  autonumber
  actor BO as Business owner
  actor ZA as Zella Voice admin
  participant DB as Postgres
  participant WK as billing-worker
  participant ST as Stripe
  BO->>DB: asks for a higher plan (in the app, or recorded by the team with the request's source)
  ZA->>DB: zella_admin_plan_change_start, naming that request (refused without one)
  WK->>ST: POST /v1/invoices/create_preview (proration_date T) · key preview:{change}:{T}
  ST-->>DB: the exact prorated amount, valid 15 minutes
  BO->>DB: confirm screen (D-159): the exact amount, "I agree" words, Pay
  WK->>ST: POST /v1/subscriptions/{id} (new Price, always_invoice, proration_date T, pending_if_incomplete) · key upgrade:{change}
  ST-->>BO: the proration invoice's PaymentIntent, confirmed in our page (saved card or another card, 3-D Secure in Stripe's frame)
  alt paid within the window
    ST-->>DB: invoice.paid (subscription_update) = the preview → new plan now, prorated extra allowance
  else not paid when the window ends
    WK->>ST: POST /v1/invoices/{id}/void · key upgrade_void:{change}
    ST-->>DB: the pending update is dropped → change expired, nothing changed, the owner is told
  end
```

Changes to the built flow (`sql/zella_stripe_plan_change.sql`):
- **The request comes first.** `zella_admin_plan_change_start` for an upgrade needs a recorded business request (who
  asked, when, how); without one it refuses (`NO_BUSINESS_REQUEST`).
- **Paid at once, on our page.** After the owner confirms, the proration invoice's own PaymentIntent opens in the glass
  checkout (as Pay now, A15), whatever the auto pay setting. "Upgraded" shows only after the verified `invoice.paid`.
- **The window is ours.** Stripe keeps a pending update much longer than 15 minutes, so when the preview window ends
  unpaid the worker voids the proration invoice (`upgrade_void:{change}`) and marks the change expired. A payment
  Stripe takes in the same moment wins: a void refused because the invoice was paid follows the paid path. Sandbox proof
  needed: that voiding the invoice drops the pending update (A18).

### A11.2 Downgrade (D-160, D-162): proposed changes to the built flow

```mermaid
sequenceDiagram
  autonumber
  actor BO as Business owner
  participant DB as Postgres
  participant WK as billing-worker
  participant ST as Stripe
  BO->>DB: chooses a lower plan in the app (owner only)
  DB->>DB: zella_owner_downgrade_preview: today's use vs the lower plan's limits
  alt within the lower plan's limits
    DB-->>BO: confirm: the new price from the next period
  else over the limits
    DB-->>BO: pop-up: the benefits that will be lost, and the monthly price to keep each extra (price list)
    BO->>DB: keep the extras (I agree to $X a month) or let them go
  end
  BO->>DB: zella_owner_downgrade_confirm (key, consent)
  WK->>ST: POST /v1/subscription_schedules (next phase: lower Price + kept extras) · key downgrade:{change}
  Note over DB,ST: nothing is charged now · the lower plan and any kept extras start at the next period · extras let go end then
```

- **Only the business owner starts a downgrade**, from the app; the admin path refuses downgrades
  (`DOWNGRADE_BY_OWNER_ONLY`).
- **The pop-up's figures come from the server**: the lost benefits from the lower plan's limits against today's use,
  and each extra's monthly price from the price list (`pricing_addon_plans`). Kept extras become extra lines in the
  schedule's next phase (`zella_extra_schedule_phases`), so they are on the bill from the next period, never charged now.
- With an early bill already issued for the next period (auto pay off, A7.2), the downgrade corrects it (A7.3).

---

---

## A12. Refunds

```mermaid
sequenceDiagram
  autonumber
  actor BO as Business owner
  participant DB as Postgres
  actor ZO as Zella Voice owner
  participant WK as billing-worker
  participant ST as Stripe
  BO->>DB: asks for a refund (zella_owner_refund_request: key, second confirmation, amount reserved), or an alert asks a person
  ZO->>BO: retention call first (owner, 5 Dec 2026)
  ZO->>DB: zella_admin_refund_decide from the admin dashboard (reason) → the amount checked again
  DB->>DB: outbox POST /v1/refunds · key refund:{refund id}
  WK->>ST: send
  ST-->>DB: refund.created / refund.updated → settled once, ledger refund:{stripe id}
  Note over ST,DB: a refund made in Stripe's Dashboard is recorded, audited and raises an urgent alert
```

**Target design (owner, 5 Dec 2026): every refund is processed by a Zella Voice owner from the admin dashboard, after
a retention call, and nothing refunds automatically.** Built today (switched off): the owner-run approval path above,
but two extra-line functions still refund automatically until G-39 replaces them
(`zella_extra_line_refund_payment`, `zella_extra_line_refund_late`). Reserved amounts (requested, approved, sending, uncertain) count
against the payment, so two requests can never refund more than was paid. **Gap G-08:** the code still has the 30 day guarantee, a 48 hour setup fee window and a 14 day
pack window (`sql/zella_stripe_refunds.sql:92-110`); the owner's 4 Dec 2026 policy is 24 hours. Not built: the owner's
Refund button and the admin approval screen.

---

## A13. Disputes

```mermaid
stateDiagram-v2
  [*] --> open: charge.dispute.created (fetched)
  open --> open: dispute.updated · funds_withdrawn (ledger dispute:{id}:withdrawn)
  open --> won: dispute.closed won → funds_reinstated
  open --> lost: dispute.closed lost → loss posted
  won --> [*]: restore the saved state if no other dispute is open
  lost --> [*]: stays suspended until settled
  note right of open
    subscription suspended_dispute
    the state before it is saved once
    payments during the dispute move the saved state
    evidence: a person, in Stripe
  end note
```

Built, off (`sql/zella_stripe_disputes.sql`).

---

## A14. The webhook inbox, the outbox, and idempotency end to end

```mermaid
flowchart LR
  subgraph Browser
    k1["page key (one per Pay page)<br/>add-on keys (sessionStorage)<br/>button locked while sending"]
  end
  subgraph billing-api
    k2["owner check first ·<br/>passes the key on"]
  end
  subgraph DB["Postgres"]
    k3["the operation's own row:<br/>checkout selection key k-md5-n ·<br/>pack purchase key · refund key ·<br/>auto pay version"]
    ob[("billing_outbox<br/>unique idempotency_key ·<br/>stored body · lease 2 min")]
    ib[("billing_events (inbox)<br/>unique provider + event id")]
    gr["grant: binding check ·<br/>ledger_operation_keys ·<br/>unique payment per Stripe id"]
  end
  subgraph Stripe
    s1["Idempotency-Key = the outbox key<br/>(same key + same body = same result)"]
    s2["signed event, at least once,<br/>any order"]
  end
  k1 --> k2 --> k3 --> ob --> s1
  s2 --> ib --> gr
```

| What could happen | What stops a second effect | Where |
|---|---|---|
| Double click on Pay | a ref guard and the disabled button; the same checkout or PaymentIntent anyway | `web/src/billing/GlassCheckout.jsx:165-186` |
| Two tabs | one open checkout per business (business row lock); one PaymentIntent per invoice; one pending owner purchase per pack | `sql/zella_stripe_owner_pay.sql:1000`, §8.1a |
| Lost reply, then retry | the same key reaches the same row; Stripe replays the first answer for the same key and body | `sql/zella_stripe_pipeline.sql:543-556` |
| Worker crash mid-send | the lease lapses after 2 minutes; the same stored body and key are sent again within 23 hours; after that the row is held for a person | `sql/zella_stripe_pipeline.sql:563-580` |
| A late answer from an earlier claim | each result names its attempt number; a stale one changes nothing | `sql/zella_stripe_pipeline.sql:592` |
| Same key, different body (a bug) | `IDEMPOTENCY_CONFLICT` locally, Stripe `idempotency_error` → held and alerted | `sql/zella_stripe_pipeline.sql:552`, `_shared/stripe.ts:29` |
| Webhook delivered twice | unique `(provider, external_event_id)` | `sql/zella_stripe_pipeline.sql:319` |
| Two events for one payment | grants keyed on the Stripe object: unique payment per Stripe id, ledger keys `invoice:` and `payment:` | `sql/zella_stripe_pipeline.sql:617-647`, `:443-457` |
| Events out of order | the oldest waiting event per subscription first; WAITING for a parent; state moves forward only | `sql/zella_stripe_pipeline.sql:326-344`, `:461-470` |
| Two workers on the same event | `FOR UPDATE SKIP LOCKED` on claim, row lock and status check on apply | `sql/zella_stripe_pipeline.sql:340`, `:385-390` |
| Two usage entries cross the reload threshold | settings row lock, advisory lock, one pending reload per resource | `sql/zella_stripe_packs.sql:133-167` |

**The key map of §8.1 was checked against the code on 5 Dec 2026.** It matches, with three corrections now made in
§8.1: the checkout key is `checkout:<checkout id>` (not the outbox id), the trial's setup fee item is
`setupfee:<checkout id>`, and a trial cancel is `cancelnow:<subscription>:<cancel version>`. Keys for the prepaid
bill (A7.2) are added as "not built".

---

## A15. The payment page: secure frontend, and our design

**Secure frontend (built, off):**
- No secret in the bundle. The browser only ever gets the publishable key, from billing-api, after the owner check;
  the page checks its mode matches the server's before mounting (`web/src/billing/stripeEmbedded.js:53-58`).
- Stripe.js is loaded once, only after Pay with payments live, only from `https://js.stripe.com/clover/stripe.js`
  (`stripeEmbedded.js:25-50`). Stripe requires loading it from its own address, so there is no Subresource Integrity.
- The client secret lives in a React ref and is dropped once Stripe's fields are mounted (`GlassCheckout.jsx:88`,
  `:204`). It is never in the address, storage or logs. Stripe's return parameters are removed from the address at
  once and never trusted (`BillingPayRoute.jsx:20-26`).
- "Paid" shows only after our server confirms from Stripe's verified event (`GlassCheckout.jsx:227-246`, `UX-2`,
  `NN-11`). When Stripe doesn't answer, the page says "Checking your payment" and never "nothing was charged".
- An enforcing CSP is on `/welcome/setup`, `/app/settings/billing/pay/*` and `/app/settings/billing/pack/*`
  (`web/public/_headers`); those pages are opened as full page loads so the header applies (`BillingPanels.jsx:137`).
- 3-D Secure opens in Stripe's frame (`confirmCardPayment`, or `checkout.confirm` with `redirect: "if_required"` and a
  `return_url`).

**Our design (owner, 27 Nov 2026):** the glass checkout: the card illustration (filled only from Stripe's events), the
Payment details panel with Stripe's fields styled from our tokens, and the receipt. Every state has its own words:

| State | What the owner sees |
|---|---|
| Loading | "Opening the secure payment form" |
| Ready | Stripe's fields, the "I agree" box, Pay |
| Card error (before paying) | Stripe's own words under the field; Pay stays disabled |
| Declined | the bank's reason in our words, "Try another card" (same PaymentIntent) |
| 3-D Secure | "Waiting for your bank to confirm" |
| Processing / confirming | "Confirming your payment", then "Still confirming" (never paid, never failed) |
| Paid | "Payment received", the card's brand and last 4 from Stripe |
| Failed | "The payment didn't go through. You weren't charged." only when Stripe's answer is definite |
| Expired | "This payment form expired. You weren't charged. Start again." |
| Payments off | "Payment opens here soon" |

Screenshots for this review were taken from the real app with its stylesheets, with the stand-in billing API (no
Stripe, no money); see A16.

---

## A16. Audit of the built code (5 Dec 2026)

Read only, against `main` at `9156f3f7`. OK = follows the design and best practice; GAP = missing or different from an
owner decision; RISK = works but could fail or mislead in a case named. G numbers point to A17.

### (a) Idempotency

| # | Item | Result | Evidence |
|---|---|---|---|
| a1 | Every Stripe POST needs an Idempotency-Key; printable, at most 255 | OK | `web/supabase/functions/_shared/stripe.ts:108` |
| a2 | Outbox stores body and key before sending; same key + other body refused | OK | `sql/zella_stripe_pipeline.sql:543-556` |
| a3 | Lost reply: resend the same bytes within 23 h, then hold | OK | `sql/zella_stripe_pipeline.sql:563-580` |
| a4 | Retry only on 429, 5xx, timeout, `idempotency_key_in_use` | OK | `_shared/stripe.ts:27` |
| a5 | Inbox unique per event id; duplicate answers 200 | OK | `sql/zella_stripe_pipeline.sql:319`, `billing-webhook/index.ts:37-41` |
| a6 | Fetch before grant; object id and mode must match the stored event | OK | `_shared/billingWorker.ts:73-93`, `sql/zella_stripe_pipeline.sql:388-392` |
| a7 | Ledger posts once per operation key, balanced, integers | OK | `sql/zella_stripe_pipeline.sql:443-457` |
| a8 | Checkout: one open per business; key = page key + sorted selection | OK | `sql/zella_stripe_owner_pay.sql:1000-1060` |
| a9 | Pack buy and refund request: same key returns the first answer; other body = conflict | OK | `sql/zella_stripe_packs.sql:102-130`, `sql/zella_stripe_refunds.sql:131-143` |
| a10 | First-payment grant has no "already granted" guard: a second distinct event for the first invoice would run it again, and could move a later `past_due` back to `active` | RISK (G-06) | `sql/zella_stripe_checkout.sql:389-396` |
| a11 | Generic `idempotency_keys` table of §4 not built; each operation keeps its own key instead | OK (different, equivalent) | §4 vs a8, a9 |
| a12 | Daily reconciliation reads only the first 100 invoices, refunds and disputes of the week | RISK (G-09) | `_shared/billingWorker.ts:142-147` |

### (b) Backend security

| # | Item | Result | Evidence |
|---|---|---|---|
| b1 | Webhook: raw body, every `v1`, constant time, 5 minute window, 500 KB, size before signature | OK | `_shared/stripe.ts:163-179`, `billing-webhook/index.ts:15-54` |
| b2 | Webhook: sandbox/live mode must match the key | OK | `sql/zella_stripe_pipeline.sql:306-308` |
| b3 | Webhook: Stripe account id not checked (the design's `provider_accounts` table is not built) | GAP, low (G-12) | `sql/zella_stripe_pipeline.sql:298-321` |
| b4 | Webhook not rate limited | RISK, low (G-12) | `billing-webhook/index.ts:43-69` |
| b5 | Restricted secret key only in edge secrets; live key refuses the fake Stripe base URL | OK | `billing-worker/index.ts:93-94`, `billing-api/index.ts:183` |
| b6 | Amounts computed by the database; the browser sends pack codes and our ids only | OK | `billing-api/index.ts:236-237`, `sql/zella_stripe_owner_pay.sql:1011-1017` |
| b7 | Binding: our links, our customer, USD, fully paid, mode; lines are our prices; total = sum of lines | OK | `sql/zella_stripe_pipeline.sql:517-539`, `sql/zella_stripe_renewals.sql:45-73` |
| b8 | billing-api checks the session, invoice and PaymentIntent are ours and the amount equals our record before giving a client secret | OK | `billing-api/index.ts:129-138`, `:290-295`, `:395-407`, `:492-493` |
| b9 | `checkout_start` calls a server-key function before the owner check | GAP, low (G-10) | `billing-api/index.ts:242` before `:251` |
| b10 | Rate-limit key comes from the token's `sub` before the token is verified | RISK, low (G-11) | `billing-api/index.ts:93`, `:176-181` |
| b11 | `next_bill_preview` has no per-person limit (the database caches 15 minutes) | GAP, low (G-11) | `billing-api/index.ts:91-92` |
| b12 | Owner RPCs (pack buy, invoice pay start) are callable directly, outside billing-api's rate limits; the database still checks owner, consent and one pending purchase | RISK, low (G-11) | `sql/zella_stripe_owner_pay.sql:1216-1222` |
| b13 | Errors to the browser are stable codes with our words; no SQL, ids or Stripe text | OK | `billing-api/index.ts:140`, `:146-157` |
| b14 | `client_secret` removed before the outbox stores a response (top level only) | OK, low RISK (G-15) | `sql/zella_stripe_pipeline.sql:588` |
| b15 | Money tables: row security on, no client grants; server functions revoked from `anon`, `authenticated` | OK | `sql/zella_stripe_pipeline.sql:193-199`, `:714-722` |
| b16 | Tenant isolation: owner functions authorize THIS business (`zella_onboarding_authorize`); invoice actions derive the business from the invoice | OK | `sql/zella_stripe_owner_pay.sql:994`, `billing-api/index.ts:169-173` |
| b17 | Refund amounts reserved; only the Zella Voice owner approves; Dashboard refunds alerted | OK | `sql/zella_stripe_refunds.sql:126-154`, `sql/zella_stripe_pipeline.sql:694-712` |
| b18 | Refund rules are still 30 days, 48 hours and 14 days | GAP (G-08) | `sql/zella_stripe_refunds.sql:92-110` |
| b19 | The "guarantee" refund amount is the first payment minus the setup fee, so it includes onboarding add-ons | GAP, medium (G-08) | `sql/zella_stripe_refunds.sql:89` |
| b20 | Audit records: checkout, pack, refund, auto pay, pause, first payment | OK | `sql/zella_stripe_owner_pay.sql:1060-1062`, `sql/zella_stripe_renewals.sql:175-176` |
| b21 | No card data, client secret or keys in logs; logs carry step names and short messages | OK | `_shared/billingWorker.ts:42-43`, `billing-api/index.ts:554` |
| b22 | Auto reload's monthly cap counts from the 1st of the month in UTC, not the business's time zone | GAP, low (G-16) | `sql/zella_stripe_packs.sql:151` |

### (c) Frontend security

| # | Item | Result | Evidence |
|---|---|---|---|
| c1 | No secret key in the web bundle; only the publishable key at run time | OK | `grep` of `web/src` for `sk_`, `rk_`, `pk_`: none |
| c2 | Publishable key mode checked in the server and the page | OK | `billing-api/index.ts:187-199`, `stripeEmbedded.js:53-58` |
| c3 | Stripe.js only from `js.stripe.com/clover`, loaded on demand, once | OK | `stripeEmbedded.js:25-50` |
| c4 | Enforcing CSP on the pay pages; report-only elsewhere | OK | `web/public/_headers` |
| c5 | The CSP has no `report-to`: violations reach no one; `api.vapi.ai` is allowed on the pay pages though unused there | GAP, low (G-13) | `web/public/_headers` |
| c6 | The Address Element's autocomplete host is not in the CSP and was never proven | RISK (G-14) | `web/public/_headers`, §16.10 |
| c7 | Client secret in memory only; Stripe return parameters stripped and never trusted | OK | `GlassCheckout.jsx:88`, `BillingPayRoute.jsx:20-26` |
| c8 | Paid only after the server confirms | OK | `GlassCheckout.jsx:227-246` |
| c9 | Double submit locked (ref + disabled) | OK | `GlassCheckout.jsx:165-186` |
| c10 | 3-D Secure and `return_url` handled | OK | `stripeEmbedded.js:199-215` |
| c11 | Session swap: the server binds the session to our record and this business before handing out the secret | OK | `billing-api/index.ts:129-138` |
| c12 | Wrong words about the stop: the auto-pay-off dialog says "pauses your AI receptionist 5 days after it's due" | GAP (G-05) | `web/src/billing/PaymentsPanel.jsx:160` |

### (d) The payment page design

| # | Item | Result | Evidence |
|---|---|---|---|
| d1 | Our look, from tokens, the existing buttons and states | OK | `web/src/billing/glassCheckout.css`, `GlassCheckout.jsx` |
| d2 | Every state has its own words (A15) | OK | `web/src/billing/checkoutMachine.js` |
| d3 | Stripe's field styles use tokens with raw fallbacks; the Address Element's radius is a fixed 10px | GAP, low (G-17) | `stripeEmbedded.js:61-78` |
| d4 | 360 px and 1280 px, no sideways scroll, axe, contrast | see the screenshot report in the pull request | `tests/browser/crm-payments.cjs` run at 1280 and 360 |
| d5 | UXKIN references for the phone layout | not re-run for this review (A18) | D-82 |

### D-136 and D-137 checks (forwarded review, verified 5 Dec 2026)

| # | Item | Result | Evidence |
|---|---|---|---|
| e1 | Auto pay switch built, owner only; off = `send_invoice`, due in 3 days | OK | `sql/zella_stripe_owner_pay.sql:498-533` |
| e2 | Docs said "owner (or billing admin)" | GAP, fixed in this pull request | §6.11, `docs/BILLING_EMAILS.md` |
| e3 | Auto pay OFF: the stop starts only at the due date (renewal + 3 days), not the renewal date (D-137) | GAP (G-01) | #671 `zella_payment_stop` |
| e4 | The legacy daily `zella_check_renewals` marks subscriptions past due 2 days after the period end, a second rule | GAP (G-02) | `sql/baseline/05_functions_2.sql:161-164` |
| e5 | Auto pay ON: service runs about an hour after renewal until Stripe's charge fails | RISK (G-04) | Stripe's draft hour, §6.3 |
| e6 | Emails C1, B1, A3 say "Automatic payment is on, we'll charge your Visa" even when it is off: the triggers never pass `autoPayOn` | GAP (G-05) | `web/supabase/functions/_shared/businessEmails.js:680`, `:701`; `sql/zella_billing_email_fixes.sql:164`, `:215`, `:222` |
| e7 | In-app notice "so your receptionist is not paused"; D1 "keeps answering calls"; D3 to D5 and the 5-day sweep | GAP (G-05) | `sql/zella_stripe_renewals.sql:131`, `web/supabase/functions/_shared/businessEmails.js:736` |
| e8 | Stripe Dashboard setting for owner-paid invoices past due missing from §16.6 | GAP, fixed in this pull request | §16.6: "leave past due, never cancel" |

---

## A17. Gaps and risks, with proposed fixes

Nothing here is fixed in this pull request except the document lines marked "doc". Each fix is a small pull request
after the owner's OK. Severity: **High** = could charge wrongly, stop a paying business, or tell an owner something
untrue about money or service; **Medium** = wrong in an edge case or against an owner decision; **Low** = hardening.

| # | Severity | In plain words | Proposed fix |
|---|---|---|---|
| G-01 | High | With automatic payment off, service keeps running for 3 days after the renewal date while the bill is unpaid. The owner decided it stops on the renewal date (D-137). | In the one stop check (`zella_payment_stop`, #671): also stopped (reason `renewal_unpaid`) when the subscription is `send_invoice`, active, not cancelling, and `now() >= current_period_end` (only a paid plan bill moves the period), **unless the early bill for the next period is paid** (A7.2, the gap before Stripe's $0 renewal invoice). Tests for on, off, paid early, paid late, the one-hour gap. |
| G-02 | High | An old daily job marks a business past due 2 days after its period ends, separately from Stripe. Two rules can disagree (`ARC-7`, `NN-6`). | Remove Stripe subscriptions from the second loop of `zella_check_renewals` (`provider = 'stripe'` excluded); keep it for any non-Stripe rows. |
| G-03 | High | The 7-day early bill (D-138) is not built. Without it an auto-off business is stopped at every renewal. | Build A7.2 option A: `prepaid_bills` table, scheduler 7 days before each renewal, the outbox chain in A7.2's order (draft invoice with pending items excluded, the plan item attached to it, the credit item, then finalize) with the keys in §8.1, the grant rules (D-201: when the early bill is verified paid, our scheduler opens the new period at the renewal moment, and Stripe's renewal events only confirm and record; never waiting on usage), the credit-removal rule, the emails and reminders. **Depends on G-44**, which builds that scheduler grant: until G-44 is built, the period opens only from Stripe's renewal invoice, about an hour late, and that interim behavior is not the target. Sandbox proofs first (A18). |
| G-04 | Closed by D-142 | With automatic payment on, service keeps running during Stripe's charge window and stops at once only if the charge fails. | Nothing to build; keep a test that the stop starts on `invoice.payment_failed`, not at renewal. |
| G-05 | High | Emails and screens say untrue things: "we'll charge your Visa" when auto pay is off; "your receptionist is not paused"; "keeps answering calls"; "pauses 5 days after it's due"; "due in 3 days". | One pass over every billing email (A3, B1, C1, D1, D3 to D5, H1), the in-app notices in `sql/zella_stripe_renewals.sql`, the auto pay dialog and its words: "Service stops on your renewal date until the bill is paid" (D-137), and the 7-day bill (D-138). Pass `autoPayOn` from the triggers. |
| G-06 | Medium | If Stripe ever sent a second, different event for the first invoice, the first-payment grant would run again and could switch a business that is now past due back to active without payment. | In `zella_stripe_grant_subscription_create`: return at once when the checkout is already `paid`. Test with a replayed first invoice after a failed renewal. |
| G-07 | High | The built pause still waits 5 days (`zella_billing_nonpayment_sweep`), against D-63. | Merged with the payment stop (#671 to #683): the stop is at once; the sweep's 5-day pause is retired in the same chain. |
| G-08 | High | Refunds don't follow the owner's rules: the code still has the old windows (30 days, 48 hours, 14 days, not the 24 hours of 4 Dec 2026), the plan-fee refund includes onboarding add-ons, and refunds are not yet owner-run from the dashboard (5 Dec 2026: every refund processed by a Zella Voice owner after a retention call, none automatic). | Rewrite `zella_refund_options` to the 4 Dec policy (plan amount from the plan price); the dashboard refund screen for Zella Voice owners (rule 27) with the retention call recorded (who, when, outcome) before `zella_admin_refund_decide`; every "refund needed" alert (early bill cancelled, excess after a downgrade, payment on a voided bill, owed differences) lands in that queue. No refund is ever queued without a Zella Voice owner's decision. |
| G-09 | Medium | The daily reconciliation reads only the first 100 Stripe invoices, refunds and disputes of the week; with more, some are never checked. | Page through every list (`starting_after`, `has_more`), with a page cap and an alert when cut short, as the event scan already does. |
| G-10 | Low | `checkout_start` asks the database a server-key question before checking who is asking (`SEC-11`). | Move the migration check after the owner check, or make it a startup check. |
| G-11 | Low | Rate limits count by a user id read from an unverified token; one action has no limit; the owner functions can be called directly. | Verify the token first (`auth.getUser`) and limit by the verified id and by business; add `next_bill_preview`; add database-side limits to `zella_owner_pack_buy` and `zella_owner_invoice_pay_start`. |
| G-12 | Low | The webhook doesn't check the Stripe account id and has no rate limit. | Store the account id at go live and compare it when present; add a per-IP rate limit after the size check. |
| G-13 | Low | The enforcing CSP reports violations nowhere, and allows a voice host the pay pages don't use. | Add `report-to` with a reporting endpoint; drop `api.vapi.ai` from the pay-page policy. |
| G-14 | Medium | The Address Element's autocomplete may need hosts our enforcing CSP blocks; not proven. | Sandbox proof with the enforcing CSP; add only the hosts Stripe documents. |
| G-15 | Low | The outbox drops `client_secret` only at the top level of a stored answer. | Strip it at every depth (`confirmation_secret`, `latest_invoice.payment_intent`). |
| G-16 | Low | Auto reload's monthly cap resets on the 1st in UTC. | Use the business's time zone (`DB-10`). |
| G-17 | Low | Stripe field styles carry raw fallback values and a fixed radius. | Read the radius and font from tokens; keep fallbacks only for a missing token. |
| G-18 | Medium | An event that keeps failing holds every later event for the same subscription (including the payment that would resume service) for up to 7 days; an alert fires after 5 attempts. | Keep the order rule; page a person at once for a held money event and add a runbook line. |
| G-19 | Medium | A renewal paid at Stripe but quarantined (for example a coupon or tax line we didn't create) leaves a paying business stopped. | Keep quarantining, but alert urgently with "paid but held" and let an admin release it after checking. |
| G-24 | Low | The legacy `zella_check_renewals` first loop moves Stripe subscriptions to `renewal_due` 3 days ahead, while the renewal notice (B1) sweep reads only `active`: B1 can be skipped. | Skip `provider = 'stripe'` in both loops of `zella_check_renewals` (with G-02). |
| G-25 | Medium | The admin Billing tab still shows "answering pauses on" (`sql/zella_billing_tab_reads.sql:147`, `web/src/business/billingTab.js:36`). | Show the stop state from `zella_payment_stop`: stopped since, reason, grace until (D-154). |
| G-26 | Medium | `sql/zella_email_read_only.sql` M1 says calls are still answered and computes a pause from `pause_after_days`. | Use the stop state; words per D-63, D-137. |
| G-27 | High | The Payments panel decides "stopped" from the renewal date (#702); with the early bill live it would wrongly say stopped in the hour before Stripe's $0 renewal invoice. | Read `zella_payment_stop_state` (stopped, reason, since) once #691 is on main; show nothing rather than guess when it is missing (`NN-6`). Go-live blocker. |
| G-28 | High | D-153: turning auto pay back on while stopped must charge the open bill at once. | Backend: after Stripe confirms `charge_automatically`, queue `POST /v1/invoices/{id}/pay` (key `autopay_pay:{invoice}:{version}`) for the open current plan bill, with the owner's agreement to the amount recorded first; tests for repeat, two tabs, decline. Frontend: the auto pay dialog shows the amount charged now and the "I agree" words, then confirming until the server says paid. |
| G-29 | High | D-154: grace for a stopped business is not built. | Backend: `payment_stop_grace` (business, until, days, granted_by, role, reason), `zella_admin_payment_grace_grant` (Zella Voice owner any days, other admins at most 2, two-step sign in, audit, cancels or replaces an earlier grant), `zella_payment_stop` honors it (reason grace), the stop starts again when it ends. Frontend: the admin dashboard action (rule 27: owner-reviewer, designer, UX writer's mock-up, owner approval) and the business's banner "Service is on until {date} while you pay". |
| G-30 | Medium | D-155: paid extras added from the admin dashboard. Mostly built (§6.6a: approval by either of the two owners, never on their own request; the business owner confirms Stripe's amount before any charge, E10). Missing: a request action for team members, and a check that every path tells the business owner before a charge. | Backend: `zella_admin_extra_line_request` for team members (permission named), then the existing approval and confirm; a test that no extra is charged without the owner's confirm. Frontend: the request form and the approval queue (rule 27). |
| G-33 | High | D-161: an admin can start an upgrade without the business asking, and the upgrade's bill is charged by Stripe without being paid on our page within a window. | Backend: a recorded business request required by `zella_admin_plan_change_start` (`NO_BUSINESS_REQUEST`); the proration invoice's PaymentIntent handed to the confirm screen; the window enforced by voiding the invoice (`upgrade_void:{change}`), the paid-meanwhile path, tests. Frontend: the confirm screen (D-159) pays the exact amount in the glass checkout; "Upgraded" only after the server confirms; "Nothing changed" when the window ends (rule 27). |
| G-34 | High | D-162: no warning before a downgrade below today's use, and no way to keep extras. | Backend: `zella_owner_downgrade_preview` (lost benefits, extras with monthly prices from the price list) and `zella_owner_downgrade_confirm` (key, consent, kept extras into the schedule's next phase). Frontend: the pop-up with the lost benefits and the keep-extras choice, the "I agree to $X a month" words (rule 27). |
| G-35 | Medium | D-160: downgrades are started by an admin today (`zella_admin_plan_change_start`), not from the business's own app. | Backend: an owner-only start for downgrades, the admin path refuses them (`DOWNGRADE_BY_OWNER_ONLY`). Frontend: the plan choice in the CRM (rule 27), effective at the next period. |
| G-31 | High | The early bill's go-live emails are not built: the 3-day reminder, "Paid in advance, thank you" and "Your service is paused until your bill is paid" (D-138 says "with the email and reminders"; #703 queues only C1, C5 at 1 day and C3). | Backend: codes C8, C9 and C10 (`docs/BILLING_EMAILS.md`, with the early bill's full email map) and their data in the email intents, one per bill and occurrence (`email:prepay:{bill}:d3`, `:paid`, `:stopped`); words and templates in `_shared/businessEmails.js` with email screenshots (rule 27 for the words). Go-live blocker. |
| G-32 | Medium | While paused, the owner's one needed action (Pay now) sits below the alert, under Invoices (`UX-7`). Kept out of #702 by main's ruling (5 Dec 2026). | Frontend, its own small PR after the screen team (owner-reviewer, designer, UX writer's mock-up, owner approval): a Pay now button in the paused alert, opening the open plan bill's pay page, only when a payable bill is listed. |
| G-39 | High | Two built paths refund automatically, against the owner's 5 Dec 2026 rule: `zella_extra_line_refund_payment` (`sql/zella_extra_line_money_rules.sql:174-187`) and `zella_extra_line_refund_late` (`sql/zella_location_number_billing.sql:627-639`) queue `POST /v1/refunds` for a payment that arrives after an extra line was withdrawn or not paid in time ("refunded automatically"). Both are on `main`, built and off. | Backend: replace the automatic refund with a `billing_refunds` row in status `requested` (kind `error`, the amount, the reason) and an urgent alert; a Zella Voice owner decides it from the dashboard (G-08). Tests that no refund command is queued without that decision. |
| G-42 | Medium | D-197 keeps D4 (the day before Stripe's last automatic retry, auto pay on only), but nothing queues D4 today: #699 only gates its renderer (autoPayOn === true), and `docs/BILLING_EMAILS.md` says D4 is not queued by anything yet (CodeAnt round 10 on #699). | Backend: the email sweep queues D4 once per failed invoice, the day before Stripe's last scheduled retry (Stripe's `next_payment_attempt` on the fetched invoice, when it is the last of the schedule), only when the subscription's collection is automatic; key `email:D4:{invoice}:1`; never after the invoice is paid; SMS copy as D1. Tests. |
| G-43 | High | Part A and Part B disagreed on the early bill's `invoice.paid`: A7.2 opens the plan period from it (billing reason `manual`), while §16.5 mapped `manual` only to the final pay-as-you-go invoice and quarantined the rest, so a paid early bill could leave the owner stopped (CodeAnt round 11 on #689). | Docs: §16.5 now routes `manual` to the early bill too (bound to `prepaid_bills` and amount) and routes the renewal's `invoice.finalized` with our credit line (A7.2 wins). Build: #703's webhook routing follows A7.2, with a test that a paid early bill after the renewal opens the period and is never quarantined. Also (CodeAnt round 13): `subscription_cycle` with our credit line grants nothing while the early bill is unpaid, though Stripe marks the $0 invoice paid; §16.5 and A7.2 say so, and #703 tests an unpaid early bill followed by the $0 renewal's events. |
| G-44 | High | D-201 ("New period, never overage", owner, 5 Dec 2026) is not built: the early-bill period opens only from Stripe's renewal invoice, about an hour after the renewal moment, and with automatic payment on the renewal hour's usage can land in the old period or as pay-as-you-go. | Backend: the scheduler opens the new period at the renewal moment when the early bill is verified paid (Stripe's renewal events then only confirm and record, alerting on a mismatch); with automatic payment on, usage timestamped in the renewal hour is moved into the new period when Stripe's paid event opens it (a re-bucketing step, idempotent), never charged as pay-as-you-go. Boundary tests: a call one second after the renewal moment in both modes; a failed auto-pay charge (usage waits, stop applies). Go-live blocker. |
| G-20 | Low | The 30 day unpaid alert repeats; nothing is cancelled (correct), but there is no runbook entry. Part A and Part B disagreed: Part B's state machine (§16) still showed `paused_nonpayment --> cancelled: 30 days unpaid`, against A8 and the built sweep, which only alert a person (CodeAnt on #689). | Doc: Part B's transition is marked retired; A8 wins. Build: add the runbook line (`OBS-2`). |
| G-21 | Medium | D-140: turning automatic payment off must ask for a reason, stored and audited, and the dialog must say why on helps. | `zella_owner_autopay_set` takes a reason (required when turning off, 3 to 300 characters) into the audit entry; the dialog adds the reason field and the line "Automatic payment avoids a break at renewal." Onboarding keeps the switch on by default. |
| G-22 | High | D-141: auto reload still charges the saved card when automatic payment is off. | `zella_billing_maybe_reload` returns at once when the subscription is `send_invoice` (or the owner's desired auto pay is off); turning auto pay off also turns the owner's auto reload settings off, audited, with a notice; the settings screen says why. |
| G-23 | High (in review, #708) | D-143: a plan change inside the 7 days must void the early bill and issue a new one, race-free. | Build A7.3 with G-03: the `prepaid_bills` version, the void-then-reissue chain, the paid-meanwhile path, an urgent alert for a payment on a voided bill (a Zella Voice owner refunds it, A12), the email. |

**Build order after G-23 (main session, 5 Dec 2026):**

| Order | Backend engineer | Frontend engineer |
|---|---|---|
| 0 | G-23 | |
| 1 | G-29 grace (the stop check depends on it) | G-27 stop state from the server |
| 2 | G-28 auto pay back on charges the open bill | G-28 the auto pay dialog with the amount and agreement |
| 3 | G-30 admin-requested extras | G-29 admin grace action and the business banner (rule 27) |
| 4 | G-31 early-bill emails (go-live blocker); G-25 and G-26 are covered by #701 (#169 rebuild R10) | G-30 request form and approval queue (rule 27) |
| 5 | G-33, G-34, G-35 (D-160 to D-162), then G-08, G-06, G-22, G-21 and the rest by severity | G-32, G-33 and G-34 screens (rule 27), G-35 plan choice, G-21, G-22, G-03/G-23 screens, G-13, G-17 |

Screens follow rule 27: the owner-reviewer, the designer, the UX writer's mock-up, then the owner's approval, before
the PR.

**Owner questions:**

| # | Question | Answer |
|---|---|---|
| Q-1 | Recommend automatic payment ON at onboarding? | **D-140:** on by default; turning it off asks for a reason (stored, audited); one line on why on helps (G-21) |
| Q-2 | Auto reload with automatic payment OFF? | **D-141:** off too; nothing is charged automatically (G-22) |
| Q-3 | Stop at renewal or only when the charge fails (auto pay ON)? | **D-142:** only when the charge fails (G-04 closed) |
| Q-4 | Plan change inside the 7 days, auto pay OFF? | **D-143:** void the early bill and issue a new one (G-23, A7.3) |
| Q-5 | D-121: release a checkout stuck "preparing" after 1 hour? | **decided:** yes, 1 hour |
| Q-6 | A plan change or extra line while a prepaid credit waits? | **D-144:** allowed, paid with the change, the credit never absorbed (G-23, A7.3) |
| Q-7 | A paid early bill when the owner cancels at period end before the renewal (no service given for that period): refund in full outside the 24-hour plan-fee rule? | **answered 5 Dec 2026, wider:** a retention call first; every refund is processed by a Zella Voice owner from the admin dashboard; no automatic refunds anywhere (G-08, G-39) |
| Q-8 | With automatic payment off and the early bill paid, the renewal invoice can still carry pay-as-you-go usage. If that usage stays unpaid, should service stop? | **D-200 (5 Dec 2026):** no. Usage alone never stops service; only an unpaid plan bill does (D-137); usage gets the normal unpaid-invoice reminders |

---

## A18. What could not be verified

- **Stripe's behavior**: `docs.stripe.com` could not be reached from this session. Everything Stripe does in A7.2 and A7.3 (a
  pending negative invoice item landing on the renewal invoice, a $0 renewal invoice paid without an email, deleting a
  pending item, voiding an open one-off invoice, the Dashboard setting for owner-paid invoices past due) needs a sandbox proof with the owner's test keys (§16.8).
- **The CSP on real pages** with Stripe.js and the Address Element: only the stand-in was used.
- **Contrast at 2x**: the repository's pixel contrast check assumes a 1x screenshot, so the 2x screenshots were checked
  by eye; the contrast numbers come from a 1x run of the same harness.
- **UXKIN** phone references (D-82) were not looked up again for this review; the page design is the approved one of
  27 Nov 2026.
- **The payment-stop pull requests** (#671 to #683) were read from their descriptions, not their code, for this
  document.

---

# Part B: detailed reference (from the 12 Nov 2026 draft, kept with its section numbers)

## 1. Goals and non-negotiables

| # | Goal | How |
|---|---|---|
| G1 | **No card data ever touches Zella Voice** (`NN-9`) | Cards are entered only into Stripe's own fields: Stripe **Elements** card fields (owner, 27 Nov 2026: card number, expiry and security code, each served by Stripe inside Stripe's own iframe on our page; our page can't read them), or the Customer Portal for card changes. We have no card field of our own, and we store provider IDs, never card numbers, CVV, expiry or bank details. **Owner decision (27 Nov 2026, review M4): Stripe's Elements frames inside Zella Voice pages are approved, on one condition: an ENFORCING Content Security Policy on the pages that hold them (the onboarding Pay step and the CRM's payment pages) is a go live gate (§14).** Stripe's PCI FAQ says Checkout or Elements qualify for SAQ A because the card inputs sit in an iframe served from Stripe's domain; with the card fields in our own pages, our page's scripts and CSP are part of what the attestation relies on, so SAQ A eligibility holds only with that enforcing CSP in place, and is to be confirmed with Stripe's Dashboard questionnaire (§16.10). The enforcing header is built (`web/public/_headers`, those paths only; the rest of the site stays report only). |
| G2 | **No money movement is applied twice, and none is lost silently** | Layers that work together (§8): scoped idempotency keys, a de-duplicating webhook inbox, an outbox for every provider call, unique keys on provider object IDs and local operations, and reconciliation; an outcome we cannot confirm is held and alerted, never guessed. |
| G3 | **The database decides; screens only ask** (`NN-6`, `SEC-5`) | Prices, eligibility, proration and limits are computed in database functions. The browser never sends an amount. |
| G4 | **The provider is the source of truth for money; we are the source of truth for entitlement** | A payment is "paid" only when a verified webhook (or a server-side fetch from Stripe) says so. Minutes, texts and emails are granted only by our ledger. |
| G5 | **Nothing is lost and nothing is guessed** | Unknown outcomes are reconciled with the provider before any retry. Every change is an append-only ledger entry with its source. |
| G6 | **A live call is never cut** (`BIL-5`) | Entitlement checks happen before a call is answered by the AI; a call in progress always finishes. |
| G7 | **Same speed with 1 or 10,000 people** | Stateless functions, pooled connections, per-business balance rows, queues with `SKIP LOCKED`, indexes on every tenant query (§11). |
| G8 | **Every sensitive action is audited and reversible where money allows** | Refunds, credits, plan changes and admin adjustments need a reason, a second confirmation and leave an audit record (`SEC-18`). |

---

## 2. System context

```mermaid
flowchart LR
  subgraph People
    ZO[Zella Voice owner<br/>platform admin]
    BO[Business owner<br/>CRM]
    CA[Caller]
  end
  subgraph ZV[Zella Voice]
    WEB[Web apps<br/>admin + CRM<br/>Cloudflare]
    EDGE[Edge functions<br/>Supabase]
    DB[(Postgres<br/>single source of truth)]
    WK[Workers<br/>billing jobs]
  end
  RZ[Stripe<br/>Checkout · Billing subscriptions ·<br/>saved cards · refunds · disputes]
  VAPI[Vapi + Telnyx<br/>calls · texts]
  RS[Resend<br/>receipts and notices]

  ZO -->|create business, plan, credits| WEB
  BO -->|pay, buy packs, cancel, refund request| WEB
  WEB -->|signed-in requests| EDGE
  EDGE --> DB
  BO -. card entered only here .-> RZ
  RZ -->|signed webhooks| EDGE
  WK -->|outbox commands| RZ
  WK --> DB
  CA --> VAPI -->|usage events| EDGE
  WK --> RS
```

---

## 3. Components and trust boundaries

```mermaid
flowchart TB
  subgraph Browser[Untrusted: browser]
    UI[CRM Billing & Subscription page<br/>admin Create Business step 11]
    RZJS[Stripe Elements card fields<br/>and billing address, in Stripe's iframes<br/>on our Pay page: card entry]
  end
  subgraph Edge[Trusted: edge functions · stateless]
    BAPI[billing-api<br/>session + role checked<br/>idempotency key required]
    BWH[billing-webhook<br/>raw-body HMAC · size limit ·<br/>inbox write only]
    BWK[billing-worker<br/>outbox sender · reconciler]
  end
  subgraph Data[Trusted: Postgres · RLS on every table]
    FN[Billing functions<br/>security definer · role check first ·<br/>pinned search_path]
    T[(plans · business_plans · subscriptions ·<br/>invoices · payments · refunds ·<br/>packs · balances · ledgers ·<br/>inbox · outbox · idempotency_keys)]
  end
  RZ[Stripe API]

  UI -->|HTTPS + JWT + Idempotency-Key| BAPI
  UI --> RZJS
  RZJS -->|confirm in the page, or return_url after a redirect method:<br/>only a prompt to ask the server| BAPI
  BAPI -->|rpc| FN --> T
  RZ -->|webhook| BWH -->|rpc: inbox insert| FN
  BWK -->|claim SKIP LOCKED| FN
  BWK -->|server key, timeout 10s| RZ
```

| Boundary | Rule |
|---|---|
| Browser → edge | Signed-in session required. The function re-checks the role in the database (owner for billing, `billing.manage` + MFA for admins). The browser sends **what** it wants (plan change, pack ID), never **how much** it costs. |
| Stripe → edge | `Stripe-Signature` header: HMAC-SHA256 with the endpoint secret over `<t>.<raw body>`, compared in constant time against every `v1` value, timestamp within 5 minutes; body limit 500 KB; unknown event types acknowledged and ignored; the function only writes to the inbox, so it answers fast. |
| Edge → Stripe | Only workers call Stripe, with a restricted secret key from edge secrets, an `Idempotency-Key` on every POST, a 10 s timeout and the per-operation idempotency and recovery rules of §8. |
| Edge → database | Server key used only by workers and the webhook. User requests run as the user, so row security applies. |
| Admin actions | Platform-admin functions with a named permission, MFA, a reason and an audit row. |

---

## 4. Data model

Existing tables are kept and extended; nothing is dropped (`DB` rules: expand, then contract).

```mermaid
erDiagram
  businesses ||--o{ business_plans : "has versions"
  businesses ||--|| subscriptions : has
  business_plans ||--o{ subscriptions : "current version"
  subscriptions ||--o{ invoices : bills
  invoices ||--o{ invoice_lines : contains
  invoices ||--o{ payments : "paid by"
  payments ||--o{ refunds : "refunded by"
  payments ||--o{ disputes : "disputed by"
  businesses ||--o{ pack_purchases : buys
  businesses ||--o{ allowance_buckets : "has balances"
  allowance_buckets ||--o{ usage_records : "consumed by"
  businesses ||--o{ service_credits : earns
  businesses ||--o| auto_reload_settings : sets
  billing_events }o--|| businesses : "about"
  billing_outbox }o--|| businesses : "commands for"
  money_ledger }o--|| businesses : "posts for"
```

| Table | New or existing | Purpose | Key rules |
|---|---|---|---|
| `business_plans` | new (built, step 2, not applied) | The business's own plan, **versioned**. **Built model (step 2):** tier label (Base or Pro), interval, price, setup fee, allowances, languages, caps, trial on/off; every value entered per business, no presets. **Planned model, changed by the owner on 4 Dec 2026** (`docs/ARCHITECTURE.md` REQ-BIL-01): a version is now a ready plan (Core, Nova or Apex, values from the price list) or an approved Custom plan; the owner changes it from the CRM, upgrades prorated at once, downgrades next period | append a new version per change, never edit; `effective_from`; integer cents |
| `plans` | existing | stays for compatibility; prices move to integer cents (`BIL-7`) | its "anyone can view active plans" policy must not expose per-business prices |
| `subscriptions` | existing | state machine (§7) | one per business (existing unique key); state changes only through functions |
| `invoices`, `invoice_lines` | new | what was charged and why: plan, setup fee, pack, overage, proration, credit, tax | immutable once `issued`; corrections are credit notes |
| `payments` | existing | provider payments; add unique `(provider, external_payment_id)`; amounts in cents | status moves forward only |
| `refunds` | new | requested → approved → sending → processed, failed or uncertain | unique `(provider, external_refund_id)`; **reserved amount** counted while requested, approved, sending or uncertain; sum of reserved and processed ≤ captured; every refund approved by the Zella Voice owner |
| `disputes` | new | chargebacks; suspend while open (`REQ-BIL-37`) | from webhooks only |
| `pack_purchases` | new (built, step 2, not applied) | each pack bought: kind, quantity, price, purchased_at, expires_at (90 days after purchase, owner decision P9; was the end of the period it was bought in, REQ-BIL-20), no rollover (P9; was 20% of a minutes pack, 0 for texts and emails), remaining. P9 is built for the admin grant and paid packs in `sql/zella_pack_90_days.sql`; the follow-up for add-ons granted with the onboarding payment (`zella_billing_checkout_addons_grant`) is now built in `sql/zella_onboarding_pack_90_days.sql` (built, not applied) | refundable only if unused and within 24 hours of purchase with no work started (owner, 4 Dec 2026; was 14 days) |
| `allowance_buckets` | new (built, step 2, not applied) | **current balances** per business and resource: rollover, plan, each pack | one row per bucket; updated in the same transaction as the ledger entry (§11) |
| `billing_periods` | new (built, step 2, not applied) | one row per business per monthly allowance period (yearly plans too, D-46) | every change to a business's balances locks this row, so concurrent usage is serialised |
| `usage_charges` | new (built, step 2, not applied) | every subtraction from, or return to, a balance: quantity, the buckets used, what no balance covered | idempotency key unique (`call:`, `sms:`, `email:`); never edited; serves as the usage key registry until partitioning |
| `billing_pack_catalog` | new (built, step 2, not applied) | the fixed pack prices of §17.3 | platform-owned |
| `usage_records` | existing | append-only usage ledger | idempotency key unique; adjustments, never edits; if partitioned (§11), uniqueness is kept in `usage_keys` |
| `service_credits` | new | outage credits (`REQ-BIL-46`) | capped at one month's fee; applied to next invoices |
| `auto_reload_settings` | new (built, step 2, not applied) | threshold, pack, monthly spend cap, on/off | owner only; changes audited |
| `billing_events` | existing | **webhook inbox**; unique `(provider, external_event_id)` | applied once, in order, never backwards; **never partitioned** (processed events are archived after a retention period, keeping their keys) |
| `provider_accounts` | new | the Stripe account and mode (live or sandbox) each event and object must match (`livemode`, account id) | platform admin only; no secrets stored here |
| `payment_quarantine` | new | events or payments that failed the binding check (§6.0a) or arrived during a secret-compromise window | nothing is granted until a person resolves it; audited |
| `usage_keys` | new, when partitioning | one row per usage idempotency key, **not partitioned** | inserted in the same transaction as the usage entry, so a duplicate is rejected across all months |
| `billing_outbox` | new | **commands to Stripe** (Checkout Session, subscription change, off-session charge, invoice item, refund, cancel) | written in the same transaction as the business change (§8) |
| `idempotency_keys` | new | user request keys: unique `(business_id, operation, key)`, request-body hash, stored response | 24 h retention; same key + different body = 409; authorisation re-checked before a stored response is returned |
| `money_ledger` | new | **double-entry** journal: every cent in or out (charge, payment, refund, credit, tax) | each posting balances to zero; the books can be rebuilt from it; each posting has an operation key |
| `ledger_operation_keys` | new, **not partitioned** | one row per ledger operation key (`invoice:`, `payment:`, `refund:`, `credit:` …) | inserted in the same transaction as the postings, so the same operation can never be posted twice in any month |

**Why a double-entry money ledger:** each invoice, payment, refund and credit posts two or more balancing lines,
for example *receivable +$299 / revenue −$299*, then *cash +$299 / receivable −$299*. Any mismatch shows up as a
non-zero balance, which makes reconciliation with Stripe exact and auditable.

---

## 5. Money rules

| Rule | Detail |
|---|---|
| Amounts | `bigint` cents plus a currency code (`BIL-7`). Never floats. Display in the business's locale. |
| Currency | Customers are charged in USD (`REQ-BIL-28`); Stripe amounts are integer cents, so no conversion inside our code. Payouts go in **USD to the LLC's US bank account**; each payment stores the amount charged and, from its balance transaction, Stripe's fee and the net, so reconciliation (§10) matches both. |
| Rounding | Proration and per-day credits use integer maths, rounding **half up to the cent once, at the line level**; the invoice total is the sum of rounded lines. |
| Proration (upgrade) | `charge = round((new_price − old_price) × remaining_seconds / period_seconds)`; extra allowance for the rest of the cycle is prorated the same way (`REQ-BIL-30`). |
| Service credit | `round(monthly_fee / 30) × affected_days`, capped at `monthly_fee` (`REQ-BIL-46`). |
| Tax | A separate invoice line whose rule is **not built until D-50 is decided**. The design leaves a tax line and a tax ID on the invoice. |
| Prices come from | `business_plans` (plan, setup fee) and a fixed `pack_catalog` (§17.3 prices). Never from the request. |

---

## 6. Flows

### 6.0 The money map: every way money moves, and who decides

```mermaid
flowchart LR
  subgraph Owner[Business owner]
    o1[Start plan or trial]
    o2[Buy a pack]
    o3[Upgrade or downgrade]
    o4[Cancel or continue]
    o5[Ask for a refund]
  end
  subgraph ZV[Zella Voice]
    api[billing-api<br/>role check · Idempotency-Key]
    db[(Postgres<br/>business_plans · invoices ·<br/>outbox · inbox · ledger)]
    wk[billing-worker<br/>outbox sender · reconciler]
    wh[billing-webhook<br/>signature · inbox only]
    use[Usage counted<br/>calls · texts · emails]
  end
  subgraph ST[Stripe]
    co[Checkout]
    sub[Subscription<br/>renewals · retries]
    pi[PaymentIntent<br/>off-session]
    inv[Invoice + items]
    rf[Refund]
    dp[Dispute]
  end
  o1 & o2 & o3 & o4 & o5 --> api --> db
  db --> wk
  wk -->|create session| co
  wk -->|update · schedule · cancel at period end| sub
  wk -->|auto-reload · yearly pay as you go| pi
  wk -->|pay as you go · final invoices| inv
  wk -->|after owner approval| rf
  use --> db
  co & sub & pi & inv & rf & dp -->|signed events| wh --> db
  sub -->|renewal invoice| inv
```

Three rules hold on every path: **the browser never sends an amount** (the database computes it), **every money command
goes through the outbox** (stored body and key, sent by the worker or by billing-api through the same `sendOutboxNow`,
§8.1; billing-api's direct calls are reads and three no-money calls, §8.1 rule 1), and **only a verified, fetched and bound Stripe
object grants anything** (§6.0a, §6.0b).

### 6.0b One Stripe event, from delivery to grant

```mermaid
sequenceDiagram
  autonumber
  participant ST as Stripe
  participant WH as billing-webhook
  participant DB as Postgres
  participant WK as billing-worker

  ST->>WH: POST event (Stripe-Signature, raw body)
  WH->>WH: verify every v1 HMAC over t.body, t within 5 min, livemode and account match
  alt signature or account wrong
    WH-->>ST: 400 (nothing stored)
  else valid
    WH->>DB: insert inbox row, unique (provider, event id)
    alt already in the inbox
      DB-->>WH: conflict, no new row
    end
    WH-->>ST: 200 within milliseconds
  end
  WK->>DB: claim unapplied inbox rows (FOR UPDATE SKIP LOCKED)
  WK->>ST: GET the invoice or PaymentIntent the event names (fetch before grant)
  WK->>DB: one transaction: binding check (§6.0a) → grant keyed on the Stripe object → ledger postings keyed on the operation → inbox row applied
  alt binding fails
    WK->>DB: quarantine row + platform alert, nothing granted
  else grant already exists for this Stripe object
    WK->>DB: inbox row applied, no second effect
  end
```

The webhook does only two things: prove the event came from Stripe, and store it once. Everything that changes money
or allowances happens in one database transaction in the worker, on the object fetched from Stripe, guarded by unique
keys. A crash at any step leaves either nothing done or everything done; the next run continues from the inbox.

### 6.1 Create Business → first payment

```mermaid
sequenceDiagram
  autonumber
  actor ZO as Zella Voice owner
  participant ADM as Admin app
  participant DB as Postgres
  actor BO as Business owner
  participant API as billing-api
  participant RZ as Stripe
  participant WH as billing-webhook
  participant WK as billing-worker

  ZO->>ADM: Plan & pricing step: pick Core, Nova or Apex (price list) or request Custom (owner, 4 Dec 2026), trial on/off (only an approver with billing.manage, D-79)
  ADM->>DB: margin and limit checks (REQ-BIL-55, 56) → warnings acknowledged with a reason
  ZO->>ADM: review screen → confirm (REQ-BIL-57)
  ADM->>DB: zella_admin_plan_save (audited) → business_plans v1
  WK->>RZ: Product for the business + Price for v1 (prices are never edited, a new version gets a new Price)
  DB-->>ADM: plan saved · invite owner
  BO->>DB: open invite link, create password
  BO->>API: GET checkout summary
  API->>DB: zella_billing_checkout_quote(business) → amounts from business_plans
  BO->>API: POST start checkout (Idempotency-Key K1)
  API->>DB: zella_billing_start_checkout(K1) → invoice draft + outbox "create Checkout Session"
  WK->>RZ: Checkout Session (mode subscription · our Price · setup fee as a one-time item · metadata = our ids)
  RZ-->>WK: session id (stored at once, the client_secret is never stored)
  API->>RZ: retrieve the session (ours? open? ui_mode custom? same mode?)
  API-->>BO: client_secret + publishable key (memory only)
  BO->>RZ: Stripe.js mounts Stripe's card fields and billing address in our page, card typed into Stripe's iframes (3-D Secure when the bank asks)
  RZ-->>BO: confirm succeeds (or return_url after a redirect method) → "Confirming your payment"
  RZ->>WH: checkout.session.completed · invoice.paid (signed)
  WH->>DB: inbox insert (dedupe on event id) → 200
  DB->>DB: binding check (§6.0a) → invoice paid, subscription active, buckets granted, ledger postings
  DB-->>BO: CRM shows "Active"
```

**Built (lane F, switched off, `sql/zella_stripe_checkout.sql`, `billing-api`, the onboarding Pay screen):** the owner's
`checkout_start` computes the amount from the accepted plan (price + setup fee, or $0 for the saved card trial); the
customer, product, prices and session are outbox commands sent at once by `billing-api`, each with its own key
(`customer:<business>`, `product:<business>`, `price:<plan version>`, `price:<plan version>:setup`, `checkout:<id>`);
one open Checkout per business; `checkout.session.completed` links the subscription from our stored session; the
first `invoice.paid` must equal our amount with only our prices; the trial puts the setup fee on the first paid
invoice (a pending invoice item), so nothing is charged at the start (REQ-BIL-12). Tested end to end against the local
fake Stripe (`tests/stripe_checkout/flow_test.ts`).

**Card entry in our page (owner, 27 Nov 2026; built switched off, not applied: `sql/zella_stripe_embedded_checkout.sql`,
`billing-api`, `web/src/billing/GlassCheckout.jsx`, `stripeEmbedded.js`).** The Pay step is a glass checkout: the
card illustration, a Payment details panel with Stripe's own card fields and billing address, and an order summary, in
the owner's Zella Voice look. Only the place and the shape of the form changed; the money path above did not:

- **The session body** (stored in the outbox with key `checkout:<id>`, §8.1) asks for `ui_mode: "custom"` (a Checkout
  Session for Stripe Elements in our own page, on the pinned `2025-09-30.clover`) and a `return_url` back to the Pay
  step, instead of `success_url` and `cancel_url`. Metadata carries the business, the checkout and the plan version;
  `client_reference_id` is our checkout id. One open checkout per business, as before: a double click, a retry, a
  second tab or a reload gets the same session. (An earlier draft of this branch used `ui_mode: "embedded"`, Stripe's
  whole Checkout form in one iframe; it could not report the card's brand as it is typed, so the owner's live fill
  moved it to `custom`, which the pinned version and Stripe.js `clover` both offer, §16.10.)
- **`checkout_start`** answers `{ status: "open", client_secret, publishable_key, livemode, mode, amount_minor,
  currency, expires_at, billing_prefill }`, or `{ status: "processing" }` when Stripe already took the payment. Before
  any secret leaves the server, it retrieves the session from Stripe and checks it is ours (our stored session id, our
  checkout, this business, the key's mode), open and `custom`; an expired one answers `CHECKOUT_EXPIRED` (start again,
  nothing charged). The publishable key comes from `STRIPE_PUBLISHABLE_KEY` (not a secret) and must be in the same
  mode as the secret key, otherwise the step stays closed (`PAYMENTS_MISCONFIGURED`) and an urgent platform alert
  `stripe_key_mode_mismatch` is raised. The browser checks the modes again before mounting.
- **The client secret** goes from Stripe's answer to the owner's browser and into Stripe.js: never stored (the
  outbox drops `client_secret` from every stored response), never logged, never in the address bar or browser storage.
- **Stripe.js** loads only when the form opens, only after Pay is pressed with payments live, once, from
  `https://js.stripe.com/clover/stripe.js` (the release for our pinned API version). The stand in api used for local
  previews brings its own stand in form (static text, no inputs, fake data) and never loads it.
- **The card fields** are Stripe Elements' split card fields (`cardNumber`, `cardExpiry`, `cardCvc`), each in Stripe's
  own iframe in our Payment details panel, styled from the look's tokens. We have no card field of our own (`NN-9`).
- **Live fill (owner, 27 Nov 2026).** The illustration follows the typing using only what Stripe tells the page: each
  field's `change` event (the card number's brand as soon as Stripe knows it, empty, complete) and its `focus` and
  `blur` (the field being typed is highlighted on the card; focusing the security code turns the card over to its
  back, where the CVC box shows "•••"). Once all three are complete, `stripe.createPaymentMethod` (no charge) returns
  the card's brand, last 4 and expiry month and year, and the card shows "•••• •••• •••• 4242" and "12/28". These are
  not the card number; they live only in the checkout's view state, in memory, and are never sent to our server or
  logged. Nothing is guessed: until Stripe returns them the card shows dots. The issuing bank is never shown while
  typing (only after the server confirms, below).
- **Billing address (owner, 27 Nov 2026).** Under the card fields, Stripe's **Address Element** in `mode: "billing"`
  (Stripe's autocomplete and each country's own format), with the full name: country, address lines 1 and 2, city,
  state or region, ZIP or postal code. The country defaults to the United States; **any country** can be chosen (no
  `allowedCountries`). It is prefilled from the business's own address (`zella_billing_address_prefill`, server only,
  sent as `billing_prefill` with the open reply of `checkout_start`, `invoice_pay_start` and `pack_act_start`), and
  the owner can change it there. Its value goes to Stripe as the PaymentMethod's `billing_details` (`name` and
  `address`; a new PaymentMethod is made if the address changed after the preview) and, for the Checkout Session, as
  `billingAddress` on confirm. **We do not store it**: it is kept in memory only, never logged, and nothing is written
  back to the business (whether a changed billing address should update the business record is an owner decision,
  not built). The cardholder name from it is mirrored on the card in capitals; the address never shows on the card.
  Pay is enabled only when the card fields and the address are complete. The Customer Portal is unchanged.
- **Stripe's own page as the fallback (owner decision, 27 Nov 2026, review M3).** If the sandbox proof of `custom` fails,
  billing setting `onboarding_checkout_mode` = `hosted` makes every new onboarding checkout a hosted session
  (`ui_mode: hosted`, `success_url` and `cancel_url` back to the Pay step); `checkout_start` answers
  `{ status: "redirect", url }` (only `https://checkout.stripe.com/`) and the Pay step goes there, with the same key,
  binding, one open checkout and server confirmation. The mode is fixed per checkout (`billing_checkouts.ui_mode`). When
  Stripe.js can't load on the Pay step, the page asks for hosted at once (`hosted: true`): a checkout not yet made becomes
  hosted (`zella_billing_checkout_use_hosted`); an open in page session is first expired at Stripe
  (`/v1/checkout/sessions/:id/expire`, key `expire:<session>`) so there is never more than one open session, and the next
  start (a new key) makes the hosted one. Default `custom`.
- **Confirming.** On Pay the same PaymentMethod confirms the payment: the Checkout Session through Stripe.js's
  `checkout.loadActions()` then `actions.confirm({ paymentMethod, billingAddress, returnUrl, redirect: "if_required" })`;
  a PaymentIntent (Pay now, finishing a pack, §6.11) through `stripe.confirmCardPayment(clientSecret, { payment_method })`.
  3D Secure opens in Stripe's own frame. Whether `custom` Checkout accepts a PaymentMethod made by the split card
  fields is a sandbox proof (§16.8); if it does not, the fallback is the first invoice's own PaymentIntent, which needs
  the owner's go ahead before it is built.
- **Card problems, in every pay flow (owner question, 27 Nov 2026; `web/src/billing/declines.js`).** *Wrong details before
  any charge:* Stripe's fields say so inline (an invalid number, an expiry in the past, an incomplete security code, an
  incomplete ZIP or postal code); the page shows Stripe's words under the field, Pay stays disabled until every field
  is complete, and the card shows no last 4 until Stripe's preview of a valid card. *Declined at payment:* Stripe's
  `decline_code` in our words in the Payment details panel (`generic_decline`, and `lost_card` and `stolen_card` shown
  as the same generic decline; `insufficient_funds`; `incorrect_cvc`), with **Try another card** (Stripe's fields are
  emptied; the same session or the invoice's same PaymentIntent is kept, so a new card is never a second payment);
  the receipt and the agree box stay. "Nothing was charged" is said only when Stripe's answer is definite (a card
  error, or the bank's check failing); when Stripe doesn't answer the outcome is unknown: the page says "Checking
  whether the payment went through", asks our server, and for an invoice the server's answer (Stripe has a payment, or
  none: "The payment didn't go through" with Pay again) decides. *The bank's own check (3D Secure, a code or an app
  approval):* live, Stripe.js opens the bank's real page in Stripe's overlay during the confirm; we never draw it. Our
  page says "Waiting for your bank to confirm" (from the stand in's signal, or after a confirm takes over 1.5 seconds)
  and holds the card still; approved goes to confirming, failed or closed says "Your bank didn't confirm the payment.
  Nothing was charged." The local preview has a clearly labelled "Preview of your bank's verification" (Approve, Fail,
  Close). A redirect back (`?payment_intent=…&redirect_status=…`) is never trusted: removed from the address, the server
  confirms. *A bank that takes time* (processing, an authorization held): the confirming and then "Still confirming"
  states, which say the bank may still be approving it and that there's no need to pay again. A pack's saved card
  declined: its `failure_reason` in the same words, with Pay with another card.
- **After Stripe finishes** (the confirm, or the `return_url` after a payment method that redirects) the page only
  shows "Confirming your payment" and asks our server (`checkout_return`) with backoff (1, 2, 3, 5, 8, 13, 20 and
  30 seconds), then calmly once a minute ("Still confirming": never failed, never paid). The session id is removed
  from the address bar. "Payment received" shows only when the server confirms a verified, bound payment.
- **The card picture after payment.** After a confirmed payment `checkout_return` adds `card: { brand, last4, issuer }`
  when Stripe returns them for the subscription's saved card (fetched with the server key, a known brand and exactly
  four digits only, never stored).

The return to our page, or Stripe's confirm in the page, only shows "processing". **Access is granted only when the verified
webhook (or the worker's fetch from Stripe) confirms the paid invoice, and the payment passes the binding check
below.** A lost redirect never loses a payment, and a forged redirect or a faked confirm never grants anything.

**Add ons on the Pay step: one single payment (owner decisions, 27 Nov 2026). Built switched off, not applied**
(`sql/zella_stripe_owner_pay.sql` section 10, `billing-api` `checkout_start`, `web/src/billing/addons.js`). The right
panel is a receipt; under it the packs on offer (`zella_owner_addon_catalog`, the server's `billing_pack_catalog`) are
tick box rows. The page sends **pack codes only**; nothing about a price comes from it.

- **The start** `zella_owner_billing_checkout_start(business, key, packs, autopay, consent hash)` (the two argument
  version is server only now) prices the packs from the catalogue, refuses an unknown or inactive one (`UNKNOWN_PACK`)
  and any with a trial (`ADDONS_NOT_IN_TRIAL`: nothing is charged today then), and stores them as
  `billing_checkout_addons` rows at their catalogue price; the checkout's `first_amount_minor` is the plan price, the
  setup fee and the packs. Its key is deterministic: `k<md5(page key | sorted codes)>-<attempt>` (`selection_key`),
  so the same selection gets the same checkout (a double click, a second tab, a reload) and an expired or failed one
  is followed by a new attempt.
- **One open session at a time, even when the selection changes.** A different selection while a session is open marks
  it `expiring` and queues `POST /v1/checkout/sessions/:id/expire` (`checkoutexpire:<checkout>`, the existing path);
  billing-api sends that command at once and asks again; only after Stripe expired it does the new selection get its
  own checkout and session. If the old session was paid meanwhile, Stripe refuses the expiry and that payment is
  processed with the add ons recorded for THAT checkout. On the page, a change while Stripe's form is open goes back
  to Pay for the new total (and unticks the agreement).
- **The session.** `zella_billing_checkout_continue` (the embedded file's version, three exact text changes, archived
  first) first makes each add on a one time Price at its catalogue amount (outbox kind `addon_price`, key
  `price:addon:<add on id>`, body stored; `zella_stripe_after_addon_price` links it with its amount, local kind
  `addon_price`), then queues the Checkout Session with the plan, the setup fee and those Prices as `line_items`, and
  `metadata.addons` = the sorted codes. It refuses to queue the session until the owner's agreement for this checkout is
  recorded (`CONSENT_REQUIRED`).
- **The grant, only from the verified, bound first payment, exactly once.** `checkout.session.completed` checks the
  fetched session's `metadata.addons` against our record (one exact text change). `invoice.paid` (subscription_create)
  keeps every earlier check (the amount paid equals our amount, every line is one of our prices) and adds
  `zella_billing_checkout_addons_bind`: each recorded add on is on the fetched invoice exactly once, quantity 1, at the
  recorded price, through the Price we made for it, and that price is still the catalogue's for the same pack. Then, in
  the same transaction as the plan's grant, `zella_billing_checkout_addons_grant` adds each as a granted pack
  (`pack_purchases.source` `checkout_addon`, key `addon-<add on id>`, unique per business) with its balance until the
  first period ends; with `sql/zella_onboarding_pack_90_days.sql` (built, not applied) until 90 days after its purchase,
  never rolled over (owner decision P9). A replayed event finds them and adds nothing. **Any mismatch** (an unknown or inactive pack, a
  price that differs from ours or the catalogue's, a line missing or twice, other session metadata) raises BINDING:
  quarantined with an urgent alert, nothing granted, never guessed (three exact text changes of
  `zella_stripe_grant_subscription_create`, archived first). Renewals can never carry an add on:
  `zella_stripe_renewals.sql`'s line check already refuses any line that isn't the plan Price or our invoice item
  (tested, unchanged). A refund of an add on bought at onboarding is not offered separately (owner decision if wanted).

**International cards (owner decision, 27 Nov 2026).** Customers can pay with a card from any country. There is no
card country restriction anywhere: no `allowedCountries` on the Address Element, no check of the card's issuing
country, and the billing address can be in any country (the United States first). Prices stay in US dollars; the
card's issuing country plays no part in what is charged or granted. Stripe charges its own extra fee for cards issued
outside the United States, and another when a currency conversion is needed; Stripe's US pricing page has listed
these as 1.5% for international cards and 1% for currency conversion, but that page could not be read from the build
session, so **the exact fees are to be confirmed on Stripe's pricing page or in the Dashboard** before go live.
**Owner action:** review Stripe Radar's rules (for example any rule that blocks or reviews cards by country) so they
match this decision.

**Owner decision (16 Nov 2026), built in `sql/zella_stripe_payment_gate.sql`:** the first payment is required for go live only while `payments_live` is true. While it is false, `zella_onboarding_rules().first_payment` is `not_until_payments_live`, the go live gate doesn't wait for a payment, and onboarding step 6 shows "Payment opens here soon" with Continue. Switching payments on applies "pay before going live" to every business not live yet.

### 6.0a Payment binding (applies to every paid grant)

Before any paid access, allowance, pack or invoice status is granted, one database function checks that the paid
invoice or PaymentIntent belongs to exactly what we expected. **All of these must match a row we created ourselves:**

| Check | Against |
|---|---|
| Account and mode | the configured Stripe account; `livemode` must match the environment, so a sandbox event can never grant in live, and the reverse |
| Business | derived from **our own** mapping (the Checkout Session, subscription, customer or PaymentIntent we created and stored for that business), never from browser input or Stripe `metadata` alone |
| Stripe object | a Checkout Session, subscription, invoice or PaymentIntent ID stored by us before the customer paid |
| Invoice | the local invoice that Stripe invoice or PaymentIntent was created for |
| Amount and currency | the invoice total in cents, in USD |
| Status | invoice `paid`, or PaymentIntent `succeeded` (a subscription becoming `active` or `trialing` alone is **not** proof that an invoice was paid) |

**Fetch before grant:** the webhook payload is only a notice. Before any money grant the worker retrieves the invoice
or PaymentIntent from Stripe's API with our key, and the binding check runs on that fetched object, so a stale,
replayed or reordered payload can never grant. **Stripe-computed totals** (proration, tax): the local invoice records
Stripe's lines and total from our own API response when the invoice is created, and the paid amount must equal that.

Any missing, ambiguous or mismatched field puts the event in **quarantine** (no grant, platform alert, a person
decides). A trial start (§6.2) is a separate, unpaid confirmation and never marks an invoice paid. The grant, the
invoice update and the ledger postings happen in **one transaction**, guarded by unique keys on the Stripe invoice,
PaymentIntent and charge IDs and on the local operation (invoice, pack purchase), so the same money can never be
applied twice.

### 6.2 Trial: card at the start, charged at the end (`REQ-BIL-11`, `REQ-BIL-12`)

Owner, 4 Dec 2026: no plan includes a trial; only an approver (either of the two Zella Voice owners or an admin an owner chose,
with `billing.manage`; D-79) turns one on, per business and on
any plan. The owner adds a card on the setup link, nothing is charged during the 5 days, and the setup fee and first
payment are charged when it ends unless the owner cancelled. Which invoice carries the setup fee is still proven in the
sandbox (§15).

```mermaid
sequenceDiagram
  autonumber
  actor BO as Business owner
  participant DB as Postgres
  participant WK as billing-worker
  participant RZ as Stripe
  participant WH as billing-webhook

  BO->>DB: accept trial (5 days · 20 min · 5 texts · 5 emails)
  DB->>DB: trial requested · subscription stays pending_payment · nothing granted yet
  WK->>RZ: Checkout Session (mode subscription · trial_end = now + 5 days · card always collected)
  RZ-->>BO: hosted page: card saved (3-D Secure if the bank asks) · no plan charge now
  RZ->>WH: checkout.session.completed · customer.subscription.created (status trialing)
  WH->>DB: inbox → subscription = trialing, trial_end_at = Stripe's trial_end, trial buckets granted
  Note over DB: abandoned Checkout → still pending_payment, no trial, no buckets
  RZ->>WH: customer.subscription.trial_will_end (set to 2 days before, = day 3)
  Note over DB: our trial reminders at day 3 and day 4 (email + in-app)
  alt owner cancels before trial end
    BO->>DB: cancel → outbox "cancel subscription now" · no plan charge
  else trial ends, charge succeeds
    RZ->>WH: invoice.paid (first plan invoice)
    WH->>DB: inbox → subscription active, billing date = trial end, plan buckets granted
  else trial ends, charge fails
    RZ->>WH: invoice.payment_failed
    WH->>DB: trialing → past_due · trial buckets end · service stops at once (D-63, A8), the old 5-day pause is retired
  end
```

**Trial dates stay aligned:** the local `trial_end_at` is always Stripe's stored `trial_end`, so the trial end and
the first charge are the same moment. A Checkout Session that is never completed expires and charges nothing; a new
one is created when the owner returns. **Setup fee during a trial:** a one-time item on a trial subscription goes on
its first invoice. **The owner decided on 4 Dec 2026** that the setup fee is charged when the trial ends, with the first
payment, never at the start; what is still proven in the sandbox before the trial ships is which invoice carries it, so
that the $0 invoice at the start never charges it (§15).

Trial abuse guard (D-48, proposed): one trial per business, per phone number and per owner email domain. **No
card-derived identifier is used** (not even a fingerprint), because full card numbers are never collected (`NN-9`); the card brand and last 4 digits kept for billing notices (R59) are not used for it either. A repeat
is offered a paid plan instead.

### 6.3 Renewal and failed payment (`REQ-BIL-33`)

> **Replaced in part (5 Dec 2026):** the 5-day pause below is replaced by the payment stop at once (D-63, D-123,
> #671 to #683, in review) and, for auto-debit off, by D-137 and D-138 (A7, A8). The text is kept as the record of
> what is built today.
>
> **The renewal hour (D-201, owner, 5 Dec 2026: "New period, never overage"):** with automatic payment on, Stripe
> charges about an hour after the renewal moment and the new period opens on its paid event. Usage in that hour is
> counted and, when the period opens, moved into the new period (its allowances, never the old period's, never
> pay-as-you-go). Usage timestamped after the renewal moment is never charged as pay-as-you-go. If the charge fails,
> the stop applies as usual (D-142) and that usage waits with the period. Not built: G-44.

**Stripe retries a failed renewal itself** (Smart Retries, on by default). We set a **custom retry schedule** in the
Dashboard to match `REQ-BIL-33` (days 2, 3 and 4 after the due date), and "after all retries fail" to **leave the
subscription past due**, so our rule decides the stop: the one check (`zella_payment_stop`, A8) stops service at once while the plan bill is unpaid (the 5-day pause is retired by `sql/zella_billing_stop_words.sql`, #699). **Owner, 4 Dec 2026 (D-63, `BIL-6`):** everything stops at the first failed plan payment, the AI answering included, and resumes as soon as the current period's invoice is paid (an older period's paid invoice is recorded only); the 5-day rule is retired (#699). Our worker never charges a renewal itself; it only sends
the owner our in-app notice and email on each failure event.

```mermaid
sequenceDiagram
  autonumber
  participant RZ as Stripe
  participant WH as billing-webhook
  participant DB as Postgres
  actor BO as Business owner

  RZ->>WH: invoice.created (draft, about 1 hour before it is charged)
  WH->>DB: add pay-as-you-go minutes of the closing period as an invoice item (§6.9) · 200
  RZ->>WH: invoice.paid
  WH->>DB: binding check (§6.0a) · billing_reason subscription_cycle → invoice paid · new period · reset monthly buckets · rollover bucket (up to 20% of plan minutes, expires next period, packs never roll over since P9)
  RZ->>WH: invoice.payment_failed · customer.subscription.updated (past_due)
  WH->>DB: subscription past_due (past_due_since set) · notice + email
  DB->>DB: everything stops at once, AI receptionist included (BIL-6, owner 4 Dec 2026, through the one check, the 5-day pause retired by #699) · what callers hear is D-76 · data kept
  loop Stripe retries on days 2, 3 and 4, while service is stopped
    RZ->>WH: invoice.paid for the current period → active, service back on (same grant as above, once per invoice)
    RZ->>WH: or invoice.payment_failed again → notice + email, still stopped
  end
  alt owner updates the card (Customer Portal) or pays now
    RZ->>WH: current period's open invoice paid → invoice.paid → active, service back on (an older period's invoice is recorded only)
  end
```

**Built (lane F, switched off, `sql/zella_stripe_renewals.sql`):** the renewal grant checks every line (our plan Price at its amount, or an invoice item we created at its stored amount) and that they add up to the paid total, then opens the new period (fresh balances, 20% rollover, unchanged `zella_billing_open_period`); an older period's invoice is recorded only. Failures set past due once and notify the owner; a failure fetched after the invoice was paid changes nothing. The worker runs `zella_billing_nonpayment_sweep` each minute: 5 days past due (`billing_rules.pause_after_days`; the owner decided on 4 Dec 2026 that it is at once, so this must change) is `paused_nonpayment`, which the call gate already treats as inactive (forwarding needs `usage_enforcement.calls`); 30 days unpaid raises an alert for a person and nothing is cancelled automatically.

`invoice.payment_action_required` (the bank asks for 3-D Secure on a renewal) sends the owner a link to Stripe's page
to confirm the payment. Which unpaid invoices must be settled before a `past_due` subscription returns to `active` is
a Dashboard setting; we set it to the most recent invoice, and service is restored only when the current period's
invoice is paid.

### 6.4 Packs and auto-reload, race-free (`REQ-BIL-23`)

```mermaid
sequenceDiagram
  autonumber
  participant CALL as Call finalised
  participant DB as Postgres
  participant WK as billing-worker
  participant RZ as Stripe

  CALL->>DB: usage entry (idempotent) → consume buckets in order: rollover → plan → packs (oldest first)
  DB->>DB: balance ≤ owner's threshold AND auto-reload on?
  DB->>DB: lock auto_reload_settings row (FOR UPDATE) · reload already pending? spend this month + pack ≤ cap?
  DB->>DB: create pack_purchase (pending) + outbox "charge saved card" — one per threshold crossing
  WK->>RZ: PaymentIntent (customer, saved card, off_session, confirm · Idempotency-Key reload:purchase-id)
  RZ-->>DB: webhook payment_intent.succeeded → binding check → pack bucket granted, receipt emailed
  Note over DB: authentication_required → no pack, owner gets a link to confirm on Stripe's page
  Note over DB: if the cap would be exceeded: no charge, owner alerted · at 100% calls go to the fallback number
```

A unique partial index `(business_id) where status = 'pending'` on auto-reload purchases makes a second reload
impossible while one is in flight, however many calls finish at the same moment. A pack bought by the owner on the
Billing page is a Checkout Session in payment mode (or a confirmed PaymentIntent on the saved card), granted the same
way on `payment_intent.succeeded` / `checkout.session.completed` after the binding check.

**Built (lane F, switched off, `sql/zella_stripe_packs.sql`):** an owner pack and an auto reload are both one pending `pack_purchases` row and one PaymentIntent on the saved card (`off_session`, the subscription's default payment method id recorded from the fetched subscription), keyed `pack:<id>` or `reload:<id>`. Only `payment_intent.succeeded` for our own PaymentIntent, at the catalog amount, grants the pack (until the end of the period it was bought in). Auto reload is checked after each usage entry under the settings row lock, with a partial unique index for one pending reload, and stops at the monthly spend limit with a notice. The Billing page's buy button is not built yet (the API is `billing-api` `pack_buy`).

### 6.5 Entitlement check at call time (`REQ-BIL-22`)

```mermaid
flowchart LR
  in[Inbound call] --> a{assistant assembly:<br/>minutes left > 0?<br/>a pending reload does not count}
  a -- yes --> ai[AI answers<br/>call never cut]
  a -- no --> fb[Forward to the business's<br/>fallback number]
  ai --> end1[Call finalised → usage entry]
  end1 --> th{crossed 80% / 100%?}
  th -- yes --> al[Alert once per period<br/>unique threshold event]
```

The check reads **one balance row** per business (indexed, no summing), so it costs the same at any scale.

### 6.6 Upgrade and downgrade (`REQ-BIL-30`)

```mermaid
sequenceDiagram
  autonumber
  actor BO as Business owner
  participant API as billing-api
  participant DB as Postgres
  participant WK as billing-worker
  participant ST as Stripe
  participant WH as billing-webhook

  BO->>API: choose a higher plan
  API->>WK: preview request
  WK->>ST: POST /v1/invoices/create_preview (new Price, always_invoice, proration_date T)
  ST-->>BO: the exact prorated amount, shown before confirming
  BO->>API: confirm (Idempotency-Key, second confirmation)
  API->>DB: plan change row (pending, with T and the previewed total) · outbox "upgrade" · one pending change per subscription
  WK->>ST: update subscription (new Price, always_invoice, proration_date T, pending_if_incomplete · key upgrade:change-id)
  ST-->>WK: latest_invoice id and total (stored on the local invoice)
  alt payment succeeds
    ST->>WH: invoice.paid (billing_reason subscription_update)
    WH->>DB: fetch, bind → new business_plans version now · prorated extra allowance for this period
  else payment fails or needs 3-D Secure and is abandoned
    ST->>WH: invoice.payment_failed · the pending update expires
    WH->>DB: change marked failed · plan unchanged · owner told why
  end
  BO->>API: choose a lower plan
  API->>DB: plan change row · outbox "downgrade"
  WK->>ST: subscription schedule, next phase = lower Price from the period end (key downgrade:change-id)
  Note over DB: features above the lower plan stay until the period end, then the lower version applies
```

**Plan changes for a business paying through Stripe must go through this flow:** a new version saved without starting
the change gives the new allowances from the next period while Stripe still bills the old Price.

**Built (lane F, switched off, `sql/zella_stripe_plan_change.sql`):** an admin saves the new version and starts the change (`zella_admin_plan_change_start`); for an upgrade the owner sees Stripe's previewed amount and confirms within 15 minutes; the paid `subscription_update` invoice must equal the preview with only the old and new Prices of this business; a downgrade is a schedule from the period end. Switching between monthly and yearly is refused (`INTERVAL_CHANGE_NOT_BUILT`). The owner's confirm screen in the CRM is not built (the functions exist).

**Stripe mechanics (§16.2):** a Stripe Price cannot change its amount, so each sold `business_plans` version gets
its own Price. An **upgrade** updates the subscription item to the new Price with `proration_behavior: always_invoice`
and `payment_behavior: pending_if_incomplete`: Stripe invoices the prorated difference at once, and **applies the new
Price only if that invoice is paid** (otherwise the update expires and nothing changes). `invoice.paid` for that
invoice, after the binding check (§6.0a), applies the new `business_plans` version and the prorated extra allowance.
Our quote uses Stripe's preview of the invoice (`POST /v1/invoices/create_preview` with the change), so the owner sees
the amount that is really charged. A **downgrade** is a subscription schedule whose next phase, starting at the end of
the current period, uses the lower Price: no credit and no refund now.

**One proration time.** The preview fixes it: the worker calls `create_preview` with
`subscription_details.proration_date` set to now (Unix seconds), stores that time and the previewed total on the
pending plan change, and passes the **same** `proration_date` to the subscription update, so Stripe prorates the update
exactly as previewed. A preview is valid for 15 minutes. Confirming later, or after the subscription has changed (another
Price, period or pending update), requires a fresh preview. `proration_date` is among the parameters a
`pending_if_incomplete` update accepts; check it again against Stripe's pending-updates list when step 4 is built.

### 6.6a Paid extra locations and numbers (AA24; built, switched off, `sql/zella_location_number_billing.sql`)

The plan upgrade's pattern (§6.6), for a line of its own on the same subscription: "Extra location" ($39 a month, $20 on
Custom) and "Extra number" ($15 a month; a location's own number is included). Prices come from the price list
(`pricing_addon_plans`), integer cents. One Stripe Price per business, kind and amount (key
`price:<kind>:<business>:<cents>`); one subscription item per Price, quantity = the business's active lines of it.

```mermaid
sequenceDiagram
  autonumber
  actor A as Either owner (AA1)
  actor BO as Business owner (TEN-9)
  participant DB as Postgres
  participant WK as billing-worker
  participant ST as Stripe
  A->>DB: approve (zella_location_request_decide · zella_extra_line_decide)
  Note over DB: line "approved": waiting for payment, pay_by = +7 days · nothing created or counted · payments off: dry run
  DB->>WK: outbox extra_price (once per Price) · extra_preview (items: quantity + 1, always_invoice, proration_date T)
  WK->>ST: POST /v1/prices · POST /v1/invoices/create_preview
  ST-->>DB: total → line "previewed" (15 minutes) · email E10
  BO->>DB: zella_owner_extra_line_confirm (code verified session, the subscription still as previewed)
  DB->>WK: outbox extra_update (key extra:<line>:<T>)
  WK->>ST: POST /v1/subscriptions/:id (same items, always_invoice, proration_date T, pending_if_incomplete)
  alt invoice.paid (subscription_update)
    ST->>DB: total = preview, every line this line's Price of this business → "active" · location created · email E11
  else payment failed / bank check not finished
    ST->>DB: "payment_failed" PAYMENT_FAILED / PAYMENT_NEEDS_ACTION · nothing added · D1 / D2
    BO->>DB: retry (POST /v1/invoices/:id/pay, key extra_pay:<line>:<n>) or cancel (POST /v1/invoices/:id/void)
  else pending update dropped by Stripe
    ST->>DB: PAYMENT_NOT_COMPLETED · a fresh amount may follow (zella_owner_extra_line_refresh)
  end
  Note over DB: pay_by passed: NOT_PAID, invoice voided, email E13 (zella_extra_line_expire_due, hourly)
  Note over DB: paid after that: refunded (billing_refunds kind error, refund:<id>), item put back, urgent alert
  BO->>DB: close the location / zella_extra_number_release → "ending" at the period end · quantity down, proration none · E12
```

**Refunds here are owner-run since 5 Dec 2026 (D-190, A12, G-39):** where R2, R5 and R6 below say a late payment is
"refunded", the built code refunds it automatically; that is replaced by an urgent alert and a Zella Voice owner's
refund from the dashboard.

**The owner's money rules of 3 Dec 2026 (R1 to R8, `sql/zella_extra_line_money_rules.sql` and
`sql/zella_extra_number_capacity.sql`, built, not applied; `tests/extra_line_money_rules/run.sh` with the fake Stripe
flow):**
- R1 **One key per payment attempt.** Every start and every refresh of a line's Stripe side is a new attempt with its own
  key `<line id>:<n>` (`attempt_key`, `attempt_no`) and no invoice bound yet. The update sends it as the subscription's
  metadata `zella_extra_attempt`, so Stripe's invoice for it carries it (`parent.subscription_details.metadata`). The
  grant, the failed payment handlers and the update's answer find the line by that key, never by the Price alone; only
  the current key is granted. An earlier attempt's paid invoice is refunded (the current attempt is left as it is, and a
  person checks the item at Stripe); an update invoice with no key is quarantined. Check that Stripe keeps `metadata` on
  a `pending_if_incomplete` update when step 4 is built, as for `proration_date` above.
- R2 **Cancel while the update is on its way** stays allowed. An invoice that arrives for a cancelled line (the update's
  answer, or a failed payment event) is voided at once (`extra_void`, key `extra_void:<line>:<invoice>`); a payment for
  it is refunded (`LATE_PAYMENT_REFUNDED`).
- R3 **The confirm names the quote** the owner saw (`quote`, the preview's proration time, read as `quote_id`); another
  quote is refused `QUOTE_CHANGED` and nothing is sent; the same quote again changes nothing.
- R4 **Automatic payment off** (Stripe's `collection_method` is not `charge_automatically`, kept on the subscription by
  `zella_stripe_on_customer_subscription_updated`): no quote is asked for. An approved line waits with reason
  `AUTO_DEBIT_OFF`; refresh and confirm refuse `AUTO_DEBIT_OFF`. Unknown counts as on (Checkout always charges
  automatically).
- R5 **A void Stripe refuses** (`zella_stripe_failed_extra_void`): the line goes to `cancelled` with reason `VOID_FAILED`
  and an urgent alert (`billing_extra_void_failed`) tells an admin to void the invoice by hand in Stripe. A payment that
  still arrives is refunded.
- R6 **Late payment:** the grant compares Stripe's `status_transitions.paid_at` with `pay_by`. On time: granted, even when
  the event arrives after `pay_by`. Late: withdrawn `NOT_PAID` with E13 and refunded, as the hourly sweep does. No paid
  time: quarantined.
- R7 **Release during a scheduled downgrade:** the release also sends the schedule both phases again
  (`extra_schedule`, key `extra_schedule:<line>:<change>`, `proration_behavior: none`) with the extras still active, so
  the next phase can't bring the released one back. Both this and the downgrade itself build the phases with
  `zella_extra_schedule_phases` (ARC-7). A refusal raises `billing_extra_schedule_failed`.
- R8 **A paid extra number raises the number limit:** `zella_entitlement_allows(business, 'phone_numbers')` (the check of
  `sql/zella_plan_limits_closed.sql`) adds the business's paid extra numbers in force (active, or ending before its end,
  `zella_extra_numbers_paid`) to the plan's; `zella_plan_limit_state` shows the same sum.

| Status | Shown to the owner as | Reason codes |
|---|---|---|
| `requested` | waiting for approval (numbers) | |
| `approved`, `preparing`, `previewed`, `confirmed`, `payment_failed` | waiting for payment | `PAYMENT_FAILED`, `PAYMENT_NEEDS_ACTION`, `PAYMENT_NOT_COMPLETED`, `STRIPE_REFUSED` |
| `active` | on your plan | |
| `ending` → `ended` | ends on the period end | |
| `cancelling` → `cancelled` | canceled, nothing added | `CANCELLED_BY_OWNER`, `NOT_PAID`, `LATE_PAYMENT_REFUNDED`, `LOCATION_NOT_CREATED`, `VOID_FAILED` |
| `dry_run`, `rejected` | not added | |

Binding (§6.0a): the router `zella_stripe_grant_subscription_update` sends an update invoice with an extra Price of
this business to `zella_stripe_grant_extra_line`, anything else to the plan change grant (unchanged). Monthly bills:
`zella_stripe_bind_lines` accepts an extra Price of this business at its amount and never more units than lines sold
and not ended (BIL-4). A downgrade schedule keeps the extra items in both phases. Failed monthly bills follow §6.3 for
the whole account (BIL-6); a live call is never cut (BIL-5).

**Admin and Payments reads (`sql/zella_billing_admin_reads.sql`).** `zella_admin_business_billing(business)` gives one
business's plan, extra lines (kind, unit price, quantity, ending), monthly total, card and every paid extra request with
its state (`requested` = waiting for either of the two owners, `waiting_for_confirm` = the business owner,
`waiting_for_payment`, `failed` + reason code, `added`, `expired` = not paid in 7 days, nothing added, `declined`,
`cancelled`, `dry_run`) and `can_decide` (an owner (either of the two owners), never on their own request).
`zella_admin_billing_payments(business, state, limit, offset)` is the Payments list: invoices with their lines, plus
`waiting_for_payment` and `expired_nothing_added`, newest first, at most 200 a page. `zella_owner_billing_card(business)`
gives the business owner's card for the confirm card: "Visa ending 4242", or "No card on file" (brand and last 4 only).

**Billing tab reads (`sql/zella_billing_tab_reads.sql`).** `zella_admin_business_billing(business, limit, offset)`,
`zella_admin_billing_next_bill(business)` (and the billing-api action `next_bill_preview`: `POST /v1/invoices/create_preview`
for our customer and subscription, key `next_bill:<subscription>:<minute>`, no money moves, never while `payments_live`
is false; `lines_truncated` when Stripe's `lines.has_more` was true), `zella_admin_billing_payments(business, state, limit, offset)` with owed and in dispute totals and documents,
`zella_admin_document_link(document, reason)`, `zella_admin_disputes(business, limit)`, `zella_admin_billing_timeline(business,
limit, offset)`, `zella_billing_overview(business)` with packs, rollover and spend, `zella_admin_card_reminder(business,
reason)` (queues the card email; reports "queued", never "sent") and the owner and partner only `zella_owner_billing_costs(business, periods)`.

**The business owner's confirm screen (CRM, built on the screens only, `web/src/settings/BillingPanels.jsx`; look approved separately).** RPCs, all for the business owner
only (`zella_onboarding_authorize`: active owner, two step sign in; confirm, retry, refresh and cancel need a code
verified session): `zella_owner_extra_lines(business)` (read), `zella_owner_extra_line_confirm(business, line, quote)`,
`zella_owner_extra_line_refresh(business, line)`, `zella_owner_extra_line_retry(business, line)`,
`zella_owner_extra_line_cancel(business, line)`; numbers released with `zella_extra_number_release(line, reason)`.
The read returns `{business_id, currency, time_zone, payments_live, plan_monthly_minor, extras_monthly_minor, items[]}`,
each item `{line_id, kind, what, location_id, stage, status, reason_code, monthly_price_minor, amount_today_minor,
quote_id, confirm_by, pay_by, ends_at, pay_url, can_confirm, can_refresh, can_retry, can_cancel, created_at}`, and the
read also gives `auto_debit_on`. The screen passes the `quote_id` it showed back to confirm; `QUOTE_CHANGED` means
another tab asked for a new amount (show the new one). `AUTO_DEBIT_OFF` (a reason code, and a refusal of refresh and
confirm) is worded "Turn on automatic payment to add an extra." `VOID_FAILED` is worded like a cancel (nothing was
added). The screen must show:
1. what it is ("Extra location: Bayside", "Extra number for Main") and that a person at Zella Voice approved it;
2. Stripe's exact amount charged today (`amount_today_minor`, "for the rest of this billing period"), then the monthly
   price ("$39.00 a month on each bill") and the new monthly total (plan + extras + this line);
3. "Nothing is charged until you confirm", the confirm-by time (`confirm_by`) on the business's clock with the zone named,
   and the last day to pay (`pay_by`, 7 days);
4. one primary action, Confirm (only when `can_confirm`), disabled while working (UX-4); "Get a new amount" when
   `can_refresh`; Pay again when `can_retry`; Finish with your bank (`pay_url`) for `PAYMENT_NEEDS_ACTION`; Cancel when
   `can_cancel`, saying nothing was added;
5. every status in words, never only a colour (UX-14): waiting for payment, on your plan, ends on <date>, canceled, with
   each reason code in plain words (the card was declined, your bank needs you to confirm, the payment was not
   completed, nothing was added because it wasn't paid by <date>);
6. success only after the server confirms (UX-2): after Confirm, "Confirmed. We'll add it when the payment goes
   through", and "Added" only once `stage` is active;
7. for an ending line: "Ends on <date>. Nothing is refunded for the days left";
8. a business admin or anyone else gets no screen (the read refuses: NOT_ALLOWED).

**The screens (branch claude/billing-screens; words in `web/src/lib/extraLines.js`, tested in
`web/tests/extraLines.test.mjs`; screenshots in `docs/admin/screenshots/billing/`).** Only additions inside the three
existing screens. CRM, Current plan: a "Please confirm a charge" card per previewed line with the card from
`zella_owner_billing_card`, a card for each line that needs the owner (pay again, finish with the bank, get a new
amount), the extra lines and monthly total on the plan card, the other lines with what happens next, and Documents
(`zella_owner_invoices` with Stripe's PDF, and our own `business_documents` opened through `zella_document_link_new`).
Admin, a business's Billing tab (`web/src/business/BillingExtras.jsx`): "On each monthly bill" and every paid extra
with its state from `zella_admin_business_billing`; approve and decline in the pop-up only where its `can_decide`
allows. Admin, Payments: a Paid extras tab with the requests waiting for a decision and `zella_admin_billing_payments`
(state filter including "Waiting for payment" and "Expired, nothing added", invoice lines, pages of 50). **Still not
built:** the admin's receipt or confirmation column (our documents are readable only by the business's own owners,
admins and managers; there is no admin read), shown as "Not built yet".

### 6.7 Refund request with server-side eligibility (`REQ-BIL-38`…`45`)

```mermaid
sequenceDiagram
  autonumber
  actor BO as Business owner
  participant API as billing-api
  participant DB as Postgres
  actor ZO as Zella Voice owner
  participant WK as billing-worker
  participant RZ as Stripe

  BO->>API: GET refund eligibility
  API->>DB: zella_refund_eligibility(business) → {eligible, amount, reason_code}
  API-->>BO: button active, or greyed with the reason
  BO->>API: POST refund request (Idempotency-Key, second confirmation)
  API->>DB: re-check eligibility in the transaction · reserve the amount → refund "requested"
  ZO->>DB: approve (billing.manage + MFA + reason) → outbox "refund"
  WK->>RZ: create refund (POST /v1/refunds · Idempotency-Key refund:refund-id)
  RZ->>DB: webhook refund.updated / charge.refunded (succeeded) → refund done, ledger postings, receipt
```

Eligibility is computed again at approval and at sending: a stale screen can never cause a refund that the policy no
longer allows. **Refundable amounts are reserved** when a refund is requested: requested, approved, sending and
uncertain refunds all count against the payment, so concurrent requests can never refund more than was captured.

**A refund made outside this flow** (for example in the Stripe Dashboard) still arrives as `refund.created` /
`charge.refunded`. It is recorded against the payment (unique refund id), matched to an approved request if one exists,
and otherwise raises a platform alert and an audit entry, so no refund goes unnoticed or bypasses `REQ-BIL-45` silently.

**Built (lane F, switched off, `sql/zella_stripe_refunds.sql`):** `zella_refund_options` decides eligibility (the guarantee covers the plan fee of the first payment only, so the setup fee is its own 48 hour option; **the owner changed the policy on 4 Dec 2026**: the plan fee within 24 hours of payment, the setup fee and unused packs within the same 24 hours if no work has started, usage never, no 30 day guarantee, so these rules must change before payments go live, REQ-BIL-38 to 42); a request locks the payment row and reserves the amount; only the Zella Voice owner (`zella_admin_role() = 'zella_owner'`) approves, with a reason, and approval re-checks the rules with the request itself set aside; `refund.created` / `refund.updated` / `refund.failed` settle it and post `refund:<stripe id>` once. Not built: the owner's Refund button on the CRM Billing page and the admin approval screen (the functions and `billing-api` `refund_options` / `refund_request` exist).

### 6.9 Pay as you go (D-44), billed with the next renewal

```mermaid
flowchart LR
  subgraph P[Period N: allowance used, then pay-as-you-go minutes, up to the spending limit]
    u1[usage entries<br/>keyed call:, sms:, email:]
  end
  P --> E{period end}
  E -- renews --> R[invoice.created draft<br/>add item payg:N] --> RP[renewal invoice charged<br/>plan + period N minutes]
  E -- cancelled --> F[customer.subscription.deleted<br/>final:N:main invoice · pay at once]
  E -- yearly plan --> Y[at the 72 h close:<br/>one PaymentIntent payg:N<br/>all minutes before the close]
  E --> W[72 h billing close window]
  W -- late usage, renewing --> L1[at the close: one pending item payg:N:late<br/>all late minutes · next renewal invoice]
  W -- late usage, cancelled --> L2[one final:N:late invoice<br/>at the close · pay at once]
  W -- after the close --> X[counted, never billed]
```

When the owner chose pay as you go (D-44), minutes past the allowance are counted at the business's own rate, up to
the monthly spending limit. They are billed **on the next renewal invoice**: when Stripe creates that invoice as a
draft (`invoice.created`), the webhook stores the event and answers 200 at once (§5). The worker then fetches the
invoice (fetch before grant). If it is **still a draft**, it adds one invoice item for the closing period's
pay-as-you-go minutes to it (`POST /v1/invoiceitems` with that `invoice`, Idempotency-Key `payg:<period id>`). If it is
**no longer a draft** (Stripe finalises a subscription draft about an hour after the webhook succeeds, so a delayed
worker can miss it), it creates the same amount as a **pending** invoice item instead (no `invoice`, Idempotency-Key
`payg:<period id>:pending`), which Stripe puts on the following invoice.

**Exactly one item per monthly period.** Each monthly-plan period's pay-as-you-go amount has one local billing row,
changed only under the period lock: `uninvoiced` → `sending` → `attached` (with the Stripe item id). The send goes
through the outbox sending protocol (§8): the key, the kind (draft or pending) and the amount are written together
**before** the call, under the period lock, and the amount is made by **claiming** rows (below). A lost
reply goes to `reconcile`, which looks the item up by `metadata.period_id` and `metadata.kind` in the pending items
**and** in the lines of every invoice created for the customer since the send (every page of each invoice's lines,
until `has_more` is false, before an item counts as not found) (an accepted pending item may already sit
on the next invoice). **Attaching, on every path** (a successful send reply or the reconcile finding the item): the
worker takes the lock on our `invoices` row for that Stripe invoice id (creating the row if it is the first we hear of
that invoice), reads its status, and only then writes `attached` with both the item id and the invoice id. If the status
is already `void` or `deleted`, the row goes to `held` with an alert and a finance task instead, exactly as for a void
that arrives after attaching (below). The void and delete handler takes the same `invoices` row lock first, before it
looks for attached rows, so an attach and a void of the same invoice can never interleave: either the attach is first
and the void finds and holds it, or the void is first and the attach sees it and holds itself. **A pending item has no
invoice yet**: it is `attached` with its item id and an empty invoice id; when Stripe places it on an invoice
(`invoice.created` / `invoice.finalized`: a line with our `metadata.period_id` and `metadata.kind`; the lines list is
read **page by page** with `starting_after` until `has_more` is false, because items added after the invoice was
created are listed last), the worker records
that invoice id on the row under the same `invoices` row lock, with the same status check. Not found, within Stripe's 24-hour idempotency window: the **same send with
the same key** again. Not found after that window, or still unknown: `held` for a person, with an alert, never a fresh
send. A row in `sending`, `reconcile` or `held` is never switched to the other kind and never
sent again under another key. An hourly reconcile acts only on monthly-plan periods past their end that are still
`uninvoiced`, and creates the pending item through the same steps, so recorded usage is never left off every invoice
and never billed twice.

**An invoice carrying the item is voided unpaid.** We never void an invoice ourselves without a person's decision;
a void (from the admin screen or the Stripe dashboard) arrives as `invoice.voided` / `invoice.deleted`. In the same
transaction that records it, **every** billing row attached to that invoice (a renewal can carry the closing period's
main item and an earlier period's late or re-billed item), under their period locks taken in ascending period id,
goes `attached` → `held` with an alert and a finance task, and its claimed rows stay claimed (so nothing else bills them meanwhile). The usage is neither
re-billed nor forgiven automatically: an admin chooses, audited, either **re-bill** (the rows are released, the billing
row returns to `uninvoiced` with a new key `payg:<period id>:r<n>`, and the steps above send it again) or **waive**
(the rows are marked `waived` and a ledger entry records the amount and the reason). Either way the usage is never
silently lost and never billed twice. The credit lines that invoice claimed return to open (step 4 below).

**What an item bills: claimed rows, never a position.** The billable amounts are the pay-as-you-go rows of
`usage_charges` (minutes past the allowance, and their later corrections). Every such row is written by
`zella_usage_consume` / `zella_usage_release` **while holding the period row lock** (`zella_billing_open_period` takes it
`for update` before the insert). An item's amount is made under that same lock by claiming rows: each row still
unclaimed, recorded **before the billing close** (period end + 72 h), gets the item's id in `billed_item`, and the
item's amount is the sum of exactly the rows it claimed. A writer that has not committed yet holds the lock, so the
claim waits for it; a row can never fall between two items, and no row is claimed twice. A row recorded after the
close is never claimed (counted, never billed). The hourly reconcile uses the same rule, so an item it creates late can
never bill past the close.

**Corrections are never cut off, and are credited exactly once.** The close stops only **new** usage. Negative rows
(a call shortened or marked spam) follow one rule, for monthly and yearly plans alike:

1. **Only corrections to billable usage count.** A negative row corrects the positive rows of the same source
   (`source_kind`, `source_id`: the same call, text or email) in the same period. It is billable only up to what those
   positive rows recorded **before the close** add up to, less the corrections already counted for that source. A
   correction to usage recorded after the close (never billable), or beyond what was billable, is counted and never
   billed or credited: the claim records its billable part (often zero) on the row and marks the rest
   `unbillable`, so it is never looked at again.
2. **Net only against the same item.** A claim (main, late, or yearly) takes, under the period lock, the positive
   rows before the close and, for each source among them, that source's unclaimed billable corrections, up to what
   **this item** bills for that source. A correction recorded while its original is still unclaimed is therefore
   netted in the same item, whichever arrives first. A correction is never netted into an item that does not bill its
   source: a correction to a row claimed by an earlier item can never reduce a later item (step 3).
3. **Otherwise a ledger credit.** A billable correction (or its part) not netted that way, because its source was
   claimed by an earlier item, becomes **one credit entry in our money ledger** (`credit:<row id>`, unique per row),
   written under the business's lock. No Stripe customer balance is used. The credit is **allocated** to the charges
   that billed its source (invoice item or yearly PaymentIntent), newest first, each up to what that charge billed for
   the source less what earlier credits already took from it. Each allocation line (`credit:<row id>:<charge id>`)
   is consumed exactly once, by step 4 or step 5 (or re-opened by step 6).
4. **Used once.** While the subscription is active, open allocation lines are consumed, under the business's lock, by
   the next charge for that business: the next renewal draft (one negative invoice item, key
   `credit:<renewal invoice id>`, claiming the lines it uses) or the next yearly pay-as-you-go charge (its amount is
   reduced by the lines it claims). A charge never goes below zero; lines left over stay open for the next one.
   Lines claimed by a renewal invoice that is **voided without being paid** (`issued → void`, or a draft deleted
   before finalising) return to open in the same transaction that records the void, from the `invoice.voided` /
   `invoice.deleted` webhook only (the pay-as-you-go item on the same invoice is handled as described above); never
   while the invoice can still be paid (`open`, `uncollectible` can still be
   paid, so their lines stay claimed until it is paid or voided).
   **Yearly charges below Stripe's minimum.** If the reduced yearly amount is zero, no PaymentIntent is created: the
   period's local charge row is marked `settled_by_credit` with its claimed rows and lines, so nothing is lost or
   claimed again. If it is positive but below Stripe's minimum charge for the currency, no PaymentIntent is created
   either: the amount is carried as one open debit (`carry:<period id>`) that the next yearly charge adds and claims.
   A carried debit still open when the subscription ends is written off in the ledger (`writeoff:<period id>`, shown
   to admins), never charged on its own.
5. **After the subscription has ended** (checked when the lines are consumed, not when the credit was recorded), each
   open allocation line is refunded once to **its own** charge's payment, through the refund flow (§6.7). A refund
   request claims, in the same transaction that creates it, the payment's lines that are open at that moment; a
   correction that arrives later gets its own later request for the same payment. Several requests per payment are
   normal; what each line can never do is be claimed twice, and a payment's refunds never exceed what it was paid. A
   $10 correction whose source was billed $4 on one invoice and $6 on another is refunded as $4 and $6. A line is
   either applied to a charge or refunded, never both. A correction never needs approval to reduce what the owner
   pays, and is never used to raise it.
6. **Charges paid partly or wholly by credit.** A charge records what funded it: its payment, and the allocation lines
   it consumed (step 4). A correction's share for that charge is taken from the payment first, up to what is still **unreserved** on that
   payment for that charge (paid, less the shares earlier corrections and refunds already took from it),
   and the rest **re-opens** the credit that funded it: new allocation lines pointing to the charges those consumed
   lines were allocated to, for the same amounts. So a correction to a yearly charge `settled_by_credit` (no
   PaymentIntent) gives the credit back to where it came from, and is then used by step 4 or refunded by step 5 to
   the original payment. Following funding back always ends at a payment, because credits are only ever allocated to
   charges that billed something; the amounts are conserved at every step. A share of a carried debit that was never
   collected (`carry:` or `writeoff:`) reduces that debit instead, and nothing is refunded for it.

Each yearly PaymentIntent claims its rows the same way as an invoice item (`billed_item` = the PaymentIntent's local
charge row), so its corrections follow the same steps.

**Late usage** (rows the main item did not claim, recorded before the close) is billed **once, at the close**: one
pending item that claims all of them together (Idempotency-Key `payg:<period id>:late`, its own billing row, the same
states and lookups),
which Stripe puts on the following invoice. Nothing late is billed before the close, so a second late report can never
miss the item. Yearly plans have no invoice items: their one PaymentIntent per period (described next) claims rows the
same way, under the same lock and close.
The webhook must answer `invoice.created` quickly and with 2xx, because Stripe holds the invoice back from being charged
until it does (up to 72 hours). Yearly plans have no monthly invoice, so their pay-as-you-go minutes are charged
**once per monthly allowance period, at its billing close** (period end + 72 h, below): one off-session PaymentIntent on
the saved card (§6.4 rules, Idempotency-Key `payg:<period id>`) for every minute recorded before the close. Nothing is
charged at the period end itself, so late usage needs no second charge and the one-charge-per-period rule holds.

**Billing close:** pay-as-you-go minutes belong to the period their call happened in (step 2). For billing, a period
**closes 72 hours after it ends**: usage for that period that arrives before the close is billed; usage that arrives
later is still counted against balances but **not billed** (recorded and reported, so a late provider report can never
surprise the owner with a charge weeks later).

**After a cancellation** there is no renewal invoice. Two final invoices at most, each created once:

| Invoice | When | Contents | Keys |
|---|---|---|---|
| `main` | on `customer.subscription.deleted` (period end) | pay-as-you-go minutes recorded so far for the closing period | `final:<period id>:main:item`, `:main:invoice`, `:main:finalize`, `:main:pay` |
| `late` | **once, at the billing close** (period end + 72 h), only if more minutes arrived after `main` | all of those later minutes together | the same with `late` |

Each is built the same way: `POST /v1/invoiceitems`, then `POST /v1/invoices` for the customer with
`pending_invoice_items_behavior: include`, `collection_method: charge_automatically` and `auto_advance: true` (a
manually created invoice is a draft that Stripe doesn't advance by default), then `POST /v1/invoices/:id/finalize`
(the invoice becomes `open`), then `POST /v1/invoices/:id/pay` to attempt payment on the saved card **at once**
instead of waiting for automatic collection. The outcome arrives as `invoice.paid` or `invoice.payment_failed`
(`billing_reason: manual`, matched to our stored invoice id). A failed payment is retried on Stripe's **one-time invoice** retry schedule (a separate Dashboard setting from subscription retries, §16.6);
still unpaid after the last retry, it becomes a finance task for a person; service has already ended, so nothing is
paused. Each final invoice is stored locally with its kind before the first call, unique by (period, kind).

The rate field and the owner's choice are stored already (step 2); nothing is billed until payments are switched on.

### 6.10 Cancel and continue (the owner can change their mind until the period ends)

```mermaid
sequenceDiagram
  autonumber
  actor BO as Business owner
  participant API as billing-api
  participant DB as Postgres
  participant WK as billing-worker
  participant ST as Stripe
  participant WH as billing-webhook

  BO->>API: Cancel (Idempotency-Key)
  API->>DB: lock subscription row · desired_cancel = true · version 7 · state cancel_scheduled · outbox row (one per subscription)
  BO->>API: Continue my plan, seconds later
  API->>DB: lock subscription row · desired_cancel = false · version 8 · state active
  WK->>DB: claim the outbox row · lock subscription · read the LATEST desired value (false, version 8)
  WK->>ST: cancel_at_period_end = false (key cancel:sub:8:1)
  ST-->>WK: subscription
  WK->>ST: GET subscription → compare with desired version 8
  alt Stripe differs (an older send landed last)
    WK->>ST: resend the latest value with a new attempt key (cancel:sub:8:2)
  end
  Note over WK: version 7 is never sent on its own: the worker always sends the latest version
  ST->>WH: customer.subscription.updated → state recorded only
  Note over ST,DB: if the owner leaves it cancelled: at period end Stripe sends customer.subscription.deleted
  ST->>WH: customer.subscription.deleted
  WH->>DB: cancelled · paid service ended at current_end · final pay-as-you-go invoices (§6.9)
```

**Built (lane F, switched off, `sql/zella_stripe_cancel.sql`):** the source of the owner's choice stays `businesses.cancel_at` (the merged scheduled cancellations, Settings, the admin, the Continue my plan link and `zella_owner_continue_plan` all write it); a trigger on it raises the version and queues the command, cancelling older versions still waiting; the check after each send and on each subscription event resends the latest value with a new attempt key when Stripe disagrees. The daily cancellation job still does the full business cancellation at `cancel_at`.

A trial is cancelled at once instead (`DELETE /v1/subscriptions/:id`, key `cancelnow:<subscription id>`), because nothing has
been paid. A cancelled subscription is never restarted; a returning owner starts a new one through Checkout.

### 6.11 Invoice emails: sent automatically by Zella Voice

Every time the business pays, and every time its plan comes up for renewal, it gets an email automatically from
**our** system. Every invoice is emailed to the business automatically by **our** system (Resend, the Zella Voice name and
address), not only by Stripe. Nobody has to press a button.

| When | What the owner gets | Sent from |
|---|---|---|
| Renewal notice, scheduled by **our worker** from our subscription row (period end): 3 days before every renewal, monthly and yearly; also 7 days before a yearly renewal; also before a trial ends. Not driven by Stripe's `invoice.upcoming`, which has one lead time and only covers auto-charged invoices; the worker reads the amount from Stripe's upcoming-invoice preview when it sends | **Your plan renews on <date>**: plan, amount, and exactly one of three cases: **auto-debit on, working card** — "after that we'll try to charge the card ending 4242, nothing to do" (a payment is attempted after the plan renews; Stripe can take about an hour, so no charge date is promised); **auto-debit off** — "your invoice will be due on <date>; pay by the link in the invoice email or in the app"; **payment needed** — auto-debit on but no working card (none saved or the last charge failed) — "pay now" with the link to pay or update the card. Sent in every case, so the owner is never charged without notice | the worker, from the event and our subscription row |
| `invoice.finalized` (every invoice: first payment, renewal, upgrade proration, pay-as-you-go, final invoice after a cancel), **except** a $0 renewal invoice carrying our early-bill credit (A7.2), whether that early bill is paid or not: no C1 for it | **Your invoice**: number, period, every line (plan, setup fee, packs, pay-as-you-go minutes, credits, tax), total, and links to Stripe's hosted invoice page and PDF. **Automatic collection** (`charge_automatically`, auto-debit on): the card a payment will be attempted on, with no charge date or time promised (C1). **Owner-paid** (`send_invoice`, auto-debit off): no card payment is attempted; the notice names the due date and the **Pay now** link (or paying in the app). That owner-paid content is **pending**: today the C1 trigger queues the same notice for every open invoice, and it stays held (`MISSING_FIELD:C1:card`) until card fields are stored, so no card wording reaches an owner-paid invoice; its own wording is built with the email behavior | the worker, after the event is stored and the invoice fetched (§5, §6.0b) |
| `invoice.paid` (every payment: card auto-debit at renewal, first payment, or the owner paying by the link), **except** a $0 renewal invoice carrying our early-bill credit (A7.2), whether that early bill is paid or not: no C3 for it, because Stripe marks it paid while the plan bill may still be unpaid (`NN-11`); the early bill has its own emails, C9 when paid and C10 when still unpaid on the renewal date (`docs/BILLING_EMAILS.md`) | **Paid**: the same invoice marked paid, with the PDF receipt link | the same worker |
| `invoice.payment_failed` | **Payment failed**: what happens next and the link to pay (§6.3) | the same worker |
| `invoice.voided` after the invoice email was sent | **Invoice cancelled**: that invoice no longer needs paying | the same worker |
| Yearly pay-as-you-go and pack charges (PaymentIntents, no Stripe invoice) | **Receipt** with the same detail, from our own `invoices` / `invoice_lines` rows | on `payment_intent.succeeded` |

**Auto-debit on or off (the owner's choice).** By default a payment on the saved card is attempted
automatically after the trial ends or the plan renews (`collection_method: charge_automatically`). Stripe can
attempt it about an hour after renewal, so no charge date is promised, and a payment can fail, so nothing calls it
charged until Stripe confirms it. The business owner (only the owner: `zella_owner_autopay_set` refuses anyone else) can switch auto-debit off in
Settings › Billing › Payment method (audited, confirmed by email): the subscription is then updated to
`collection_method: send_invoice` with `days_until_due: 3`, and each invoice is paid by the owner, either by the
**Pay now** link in our email or in the app (Settings › Billing and subscription › Invoices and payments). Both open
the owner's own Zella Voice page for that one invoice (owner, 27 Nov 2026; below), which confirms the invoice's one
PaymentIntent, so it can never be paid twice. Stripe's hosted invoice page is an error fallback only (owner, 27 Nov 2026; below). **Changed 5 Dec 2026 (D-137, D-138; A7):** with auto-debit off, the plan bill is issued 7 days before the renewal
date and service stops on the renewal date while it is unpaid, until it is paid. The "due in 3 days" and "pause on
day 5" rules here are replaced; the build is G-01 to G-03 in A17. Switching back on needs a working saved card.

**Auto pay switch, on by default (owner decision, 27 Nov 2026). Built switched off, not applied**
(`sql/zella_stripe_owner_pay.sql` extended, since it is not applied yet; `billing-api` `autopay_set`;
`web/src/billing/`). The design above, built as "Auto pay":

- **In the checkout** (onboarding and Pay now), Payment details has a switch "Pay automatically each renewal", on by
  default. On: "Stripe charges this card on each renewal date" (Pay now: "your saved card"). Off: "We'll email your
  invoice; pay it within 3 days in the CRM", or, while billing emails are held (`email_live` off), "Your invoice
  appears in the CRM; pay it there within 3 days". The choice goes to the server **with the payment's start** (review
  M2): onboarding keeps it on the checkout (`billing_checkouts.desired_autopay`) and, once Stripe's subscription is
  linked, a trigger makes it the subscription's desired value and sends it through `zella_stripe_autopay_sync`; Pay now
  records it with `invoice_pay_start` (a refusal there, such as no saved card, never blocks paying). Closing the tab
  can't lose it. Pay now starts from the current mode.
- **In CRM › Payments › How you pay**, the owner (only) has an Auto pay switch. Each direction asks first in a short
  dialog. Turning it on needs a working saved card (Stripe's saved card for the subscription, not expired, checked by
  `billing-api` with Stripe, and a default card in our record); without one the dialog offers Update card instead.
  The text shows the mode: on, "Your plan renews on <date>. We'll charge your Visa •••• 4242"; off, "Your next invoice
  is due <date>. Pay it with Pay now below" (the renewal date plus `days_until_due`).
- **Server.** `billing-api` `autopay_set { business_id, on, idempotency_key }` runs `zella_owner_autopay_set` (active
  owner of that business, code verified session, payments live; the same key, or the same choice again, changes
  nothing). Each change raises the subscription's `autopay_version`, writes one audit entry `billing.autopay_changed`,
  queues the H1 email (held while `email_live` is off; its card wording waits for the card at render decision) and
  one outbox command `POST /v1/subscriptions/:id` with key `autopay:<subscription>:<version>:<attempt>` and the stored
  body `{ collection_method: send_invoice, days_until_due: 3 }` or `{ collection_method: charge_automatically }`
  (§8.1); older waiting choices are cancelled, so the latest wins. **Our record changes only from
  `customer.subscription.updated`** (its fetched object's `collection_method` and `days_until_due`), never from the
  browser or our own command; while they differ the page says the change is waiting for Stripe. A mismatch with
  nothing waiting is resent with the next attempt (after a send and on each event).

**Paying from inside the CRM: "auto charge plus Pay now" (owner decision, 27 Nov 2026). Built switched off, not
applied** (`sql/zella_stripe_owner_pay.sql`, `billing-api`, `web/src/billing/`). Every payment the owner makes uses the
same glass checkout (`GlassCheckout.jsx`) and its motion; "paid" shows only when the server confirms it.

- **Auto charge stays the default** (unchanged): Stripe charges the saved card on the renewal date. Settings ›
  Billing and subscription › Invoices and payments (and `/pay?business=<id>`) says so plainly: "Your plan renews on
  <date>. We'll charge your Visa ending 4242", with the brand and last 4 from Stripe (`card_summary`: the
  subscription's default payment method, ours checked) and no card words when Stripe has none.
- **Pay now** on an open invoice (the list, or the emailed link `/pay/invoice/<our invoice id>`, sign in first; the
  invoice emails now carry our id for it). The id alone grants nothing: `zella_owner_invoice_pay_status` answers only
  the active owner of the invoice's business, and anyone else gets the same NOT_FOUND as a made up id.
  `invoice_pay_start` (code verified session, payments live, invoice open or failed) retrieves the invoice from Stripe
  with `expand[]=confirmation_secret`, checks it is ours (our invoice id, our customer, the key's mode) and that its
  amount due equals our record (otherwise it refuses and raises the urgent alert `billing_invoice_amount`), then hands
  the client secret of the invoice's own PaymentIntent to Stripe's card fields and billing address in the Payment
  details panel (live fill as in §6.1); our Pay button confirms it (`stripe.confirmCardPayment` with the PaymentMethod
  from the preview, 3D Secure inside Stripe's frame). It
  creates nothing at Stripe, so a double start, a second tab and the emailed link reach the same intent, and Stripe
  having it already answers "processing". Paid comes only from `invoice.paid` through the binding check (§6.0a), read
  back by `invoice_pay_return` with the same confirming and pending polling as the Pay step. An invoice already paid
  opens "This invoice is paid", with **Download PDF** (Stripe's `invoice_pdf` URL from our stored invoice, in a new tab,
  `rel="noopener"`; hidden when there is none).
- **Each payment has its own page in the CRM (owner, 27 Nov 2026).** Settings › Billing and subscription › Invoices
  and payments stays the overview (how you pay, Auto pay, invoices, packs). Pay now opens
  `/app/settings/billing/pay/<invoice id>` and Buy opens `/app/settings/billing/pack/<code>`: pages inside the CRM shell
  with a back link "Billing and subscription", the title ("Pay for your plan", "Buy 100 AI minutes"; owner, 27 Nov 2026: no invoice number or invoice details on these pages or in the invoice list, which shows the period, amount and status; the number stays in the PDF), a simple summary (the plan, "Monthly plan, Nov 20 to Dec 20", "Due today"), the glass
  checkout filling the page, and "Back to Billing and subscription" once the server confirms. Deep links and reloads
  open the same page; Back in the browser returns to the overview. The emailed link `/pay/invoice/<id>` and `/pay`
  now only redirect there (`location.replace`); Stripe's card update page returns to
  `/app/settings/billing/invoices?card=updated`. Owner only: anyone else, and an invoice of another business, get the
  same "couldn't open" page (the server refuses too).
- **When Pay now appears, and no paying early (owner decision, 27 Nov 2026; for the plan's renewal bill with Auto pay
  off, replaced by D-138 on 5 Dec 2026, A7.2).** Built today: Pay now appears only once Stripe has made the period's
  invoice: with Auto pay off, at the renewal date, due within 3 days; with Auto pay on, Stripe charges it, so Pay now
  appears only if that charge fails, and paying before the renewal invoice exists is not offered. **Changing (D-138, not
  built):** with Auto pay off, the plan's early bill is issued 7 days before the renewal date and Pay now appears on it
  from then; with Auto pay on nothing changes. Paying early stays not allowed for anything else. When nothing is open the overview shows, as information only, "Next payment: $249 on
  <date>" with the Auto pay status.
- **Stripe's hosted invoice page is an error fallback only (owner decision, 27 Nov 2026).** The CRM shows no "On
  Stripe" link on the invoice rows and no "Pay on Stripe's invoice page" line under the checkout. Only when Stripe.js
  fails to load or our checkout can't be shown does the error state offer "Pay on Stripe's secure page", using the
  invoice's `hosted_invoice_url` (https only, new tab, `rel="noopener"`). Nowhere else in the CRM.
- **Update card** opens Stripe's **Customer Portal**, card update only (`flow_data.type: payment_method_update`), the
  design §16.1 and §16.2 already named: Stripe hosts the card page and needs no SetupIntent handling of ours. The
  portal sets the new card as the **customer's** default (`invoice_settings.default_payment_method`); whether it also
  changes the **subscription's** own `default_payment_method` (which wins over the customer's for renewals when set,
  and Checkout sets it) could not be confirmed from Stripe's pages in this session, so it is a sandbox proof (§16.8)
  and nothing relies on it (review, round 1): `customer.updated` (now one of our events, fetched from Stripe) with a new
  default card on OUR customer queues one command `POST /v1/subscriptions/:id { default_payment_method }` (key
  `defaultpm:<subscription>:<our event id>`, body stored, §8.1; the latest card wins), so the replacement card is the one charged at
  renewal. Our record of the saved card still changes only from `customer.subscription.updated`. It returns to the Payments page. **An open
  past due invoice after a card update:** Smart Retries (§16.6, days 2, 3 and 4) try again on their schedule with the
  new default card, and the owner can also press Pay now at once. Whether the portal also retries the open invoice
  immediately after the update is to be proven in the sandbox (§16.8); nothing of ours depends on it.
- **Buying a pack** (`pack_buy`, already built on the saved card) runs in the same checkout: a confirm panel with
  the pack, the price from the server and the card it is charged to, our Pay button, then the processing and confirmed
  motion, confirmed only when `pack_status` reads the purchase granted. If the bank wants to confirm (3D Secure) or the
  saved card is declined, `pack_act_start` first checks (owner only, nothing changes), then billing-api verifies THAT
  purchase's PaymentIntent with Stripe (ours, this purchase, the price, still open), and only then
  `zella_billing_pack_reopen` moves it back to pending on ITS PaymentIntent and **links** that intent with the price, so
  Stripe's `payment_intent.succeeded` grants it (review B1; audited `billing.pack_owner_action`); a reopened purchase not
  paid within a day goes back to failed once Stripe says the payment wasn't taken. Any succeeded pack payment that has
  no link is held for a person (quarantine, urgent alert), never ignored. Stripe's card fields and billing address open
  in the same panel; it is granted only by
  `payment_intent.succeeded` and the binding check, unchanged. No usable card: "There's no card to charge" with Update
  card.
- **Add ons with Pay now (owner decision, 27 Nov 2026): separate charges.** Stripe can't add items to a finalized
  invoice, so ticked packs are separate receipt lines with the note "Add ons are charged separately right after your
  plan payment"; there is one Pay button for the total. `invoice_pay_start` takes the packs as `{ code, key }`: each key
  is made by the page when Pay is first pressed and kept on retry and reload (sessionStorage), and the agreement names
  them (`billing_payment_consents.addons`). Stripe takes only the invoice's own amount on its PaymentIntent. Once OUR
  record says the invoice is paid (from `invoice.paid`), the page buys each pack through the existing pack path:
  `pack_buy { invoice_id, consent_hash }` reaches `zella_owner_pack_buy(business, code, key, hash, invoice)`, which
  refuses before the invoice is paid (`INVOICE_NOT_PAID`) and unless that invoice's agreement named this pack and this
  key (`CONSENT_MISMATCH`); the same key always reaches the same purchase. `invoice_pay_status` lists the agreed add ons
  and each one's purchase, so a reload mid way resumes them. **Two tabs (review round 2):** the Pay press sends
  `submit: true`, marking that agreement as the one that went to Stripe; a second Pay with other add ons while that one
  may be paying (10 minutes) is refused (`ADDONS_IN_PROGRESS`), unless Stripe says the earlier attempt failed (its
  intent has a payment error or was cancelled), when billing-api clears it (`zella_billing_invoice_attempts_clear`).
  Add ons are bought only under the submitted agreement. **Review round 4 (enforced attribution):** the Pay press
  names the invoice's PaymentIntent (billing-api reads it from Stripe first, then submits with `p_payment_intent`; the
  press is refused when the invoice was paid or stopped being payable meanwhile, checked again under the invoice's
  lock, or when we already know a different intent for it), and `submitted_at` is the moment of the press
  (`clock_timestamp()`). Once the invoice is paid, its add ons come only from the agreement submitted with the intent
  that paid it (our record's `payment_intent`, from the verified `invoice.paid`; `zella_billing_invoice_agreement`):
  an agreement only shown, or sent with another intent, lists nothing and buys nothing. Within one intent (two tabs
  confirm the same one), the 10 minute guard above decides which agreement goes with it. **Review round 3:** an agreement is its words (their sha256,
  the proof of the wording) AND its exact add ons, keys and prices (`billing_payment_consents` is unique on kind,
  payment, sha256 and add ons): two selections with the same total are two agreements, the same payload again reaches
  its own row, and a different one can never reuse or overwrite it; `zella_owner_pack_buy` buys only the pack, key and
  price the submitted agreement names (a price changed since: `CONSENT_MISMATCH`). The clear is bound to the failed
  attempt: billing-api passes the intent it read and when Stripe says it failed (the failed charge's `created`, or
  `canceled_at`), and only agreements submitted up to then are cleared, for the invoice's own intent, never once it is
  paid; with no failure time from Stripe nothing is cleared. The onboarding checkout reads the selected packs once
  (held `for share`), and the total, the agreement's words and the add on lines all come from that one read, so a price
  changed since the owner agreed is refused before any Stripe session. (Refusing was chosen over binding to the attempt: the invoice
  has ONE PaymentIntent, so two tabs confirm the same intent and Stripe can't say which tab paid.) A pack that fails says "Plan paid. 100 minutes not added"
  with Try again for that pack only (a declined card opens that pack's own page on THAT purchase: "Pay with another
  card"); the invoice is never charged again. A pack purchase that ends **cancelled** is final (owner, review round 3):
  "This add on wasn't bought. You weren't charged." with Try again, which buys it as a new purchase with a new key.
  If the saved card can't be looked up, the pack page says "We couldn't load your saved card" with Try again (never
  "your saved card"); `card_summary` returns only the brand and last 4 (the issuer is shown only for a confirmed
  payment's card) and a failed Stripe lookup is an error, not "no card". **Note for the owner:** these packs are charged to the saved card (the
  pack path), not necessarily the card typed for the invoice; see `docs/MEMORY.md`.
- **The card's issuing bank** (owner, 27 Nov 2026) is shown after a confirmed payment only as Stripe's own
  `card.issuer` on the PaymentMethod the payment used (`checkout_return`, `invoice_pay_return`, `pack_status`), as
  plain text, trimmed, at most 40 characters; never guessed from the card number and never a logo. The pinned types
  say this field is "for internal use only and not typically available in standard API requests" (§16.10), so it is
  usually absent and nothing is shown.

**Built (lane F, switched off, `sql/zella_stripe_emails.sql`, `_shared/billingEmails.ts`):** the database decides each notice from our own records (one key per business object, so doubled events never send twice); the worker renders it strictly with the shared catalogue and queues one copy per owner in the platform outbox, which stays in test mode while `email_live` is off. **Owner decision (R59, 27 Nov 2026), "brand and last 4":** the templates that say "card ending 4242" (A2, A3, A4, A6, B1, C1, C2, C3, D1, and H2 in `docs/BILLING_EMAILS.md`) may show the card brand and last 4 digits read from Stripe, which §9 now allows us to keep in billing records and the email log; those emails stay held with `MISSING_FIELD:<code>:card` until the fields are stored and the templates updated. B2 stays held until the owner decides whether to revise its trigger and copy to work without card expiry or remove the template. A1, C4, D2, D5 and similar card free notices are queued.

The full list of billing emails, their content, the SMS copies of the urgent ones, settings and tests is in
`docs/BILLING_EMAILS.md`.

Rules:
- **Once per notice.** Each email is an outbox row with the key `email:<kind>:<object id>:<occurrence>` (unique).
  The object is the **business object** the notice is about, never a Stripe event id (Stripe can send two events for
  one change): the invoice id; for a renewal notice the subscription id and the renewal date; otherwise our own row
  (refund, dispute, pack purchase, settings change, data-deletion schedule). The occurrence names which notice it is
  (`d7` or `d3` for the renewal notices, `retry2`…`retry4` for the failed-payment retries, `1` when there is only one).
  Different notices differ; a repeated event or a retry of the same notice reuses its key and never sends twice.
- **A lost reply is never resent blindly.** The outbox row stores the **exact request body** (recipients, subject,
  content) at its **first send attempt** (`queued` → `sending`), built from the billing contacts at that moment; every send of that row sends those same bytes with the same provider idempotency key
  (Resend's `Idempotency-Key` header = the row's key), so a retry after a lost reply returns the first result instead of
  sending again, even if the billing email or the template changed meanwhile. A `409 invalid_idempotent_request` holds
  the row and alerts.
- **A billing-email change never sends to the old address.** The change locks the business's `queued` email rows and
  rebuilds their recipients from the new contacts in the same transaction (they were never sent, so Resend has never
  seen their key). Rows already attempted (`sending`, `held`) keep their frozen body, because the first attempt may
  have been delivered; a `held` row whose recipients are no longer on the billing list is never resent, only resolved
  by a person. The change itself is confirmed to the old and the new address (H3 in `docs/BILLING_EMAILS.md`). If the outcome is still unknown after Resend's idempotency window, the row is `held` and an admin is
  alerted; it is not sent again without a person's decision.
- **One sender.** Stripe's own invoice and receipt emails are turned **off** (§16.6) so the owner never gets two copies;
  Stripe's hosted page and PDF stay as the links in our email.
- **To whom.** The business's billing email (owner by default, editable in Settings › Billing); never a customer of
  the business.
- **The amounts come from Stripe, fetched, never from the event payload.** Invoice emails use the fetched invoice;
  receipts for charges without a Stripe invoice (yearly pay-as-you-go, packs, auto-reload) use the fetched
  PaymentIntent, after the payment binding check (§6.0a). Either must match our `invoices` / `invoice_lines` rows; a
  mismatch holds the email and alerts instead of sending a wrong amount.
- **No real email from development or tests.** Staging uses Stripe's sandbox and a test inbox; sending to real owners
  happens only in production after the owner's approval (§14).

**Built (lane F, switched off, `sql/zella_stripe_invoices.sql`):** `invoice.created`, `invoice.finalized` and `invoice.voided` record the fetched invoice; `invoice.deleted` follows the §16.5 rule (our draft only, else held). Admins read them on Plans & subscriptions, Payments (`web/src/admin/BillingRecords.jsx`, invoices, refunds with the owner's decision, disputes); owners through `zella_owner_invoices`. The invoice, receipt and payment emails are queued by the billing emails step.

**One queue, true facts (2 Dec 2026, built, not applied).** Billing and location emails share one intent queue, claim
and worker (`sql/zella_email_intents_one_queue.sql`, `_shared/billingEmails.ts`). Billing emails name the card only
from Stripe's brand and last 4 (`hasCard`), date everything on the business's own clock in American style, give the
bank's own decline reason, and add D8, D9, E10 to E15 (`sql/zella_billing_email_fixes.sql`,
`sql/zella_location_number_billing.sql`; `docs/BILLING_EMAILS.md`).

### 6.12 The owner's agreement before Pay (owner decision, 27 Nov 2026)

Every payment the owner starts has a required "I agree" box above Pay: a real, labelled checkbox, unticked by
default; Pay stays disabled (`aria-disabled`, still focusable) until it is ticked, and pressing it first announces "Please
tick the box to continue." through the box's live region. The words come from the server's figures, with Terms
(`/terms`) and Privacy Policy (`/privacy`) opening in a new tab:

| Case | Words |
|---|---|
| Auto pay on | I agree to the Terms and Privacy Policy and authorize Zella Voice to charge this card $X today and $Y each renewal until I cancel. |
| Auto pay off | I agree to the Terms and Privacy Policy and authorize Zella Voice to charge this card $X today. |
| Pay now with add ons | I agree to the Terms and Privacy Policy and authorize Zella Voice to charge $A to this card and $B for add ons to my saved card today, and $Y each renewal until I cancel. (Auto pay off: "... to my saved card today.") |
| A pack on its own | I agree to the Terms and Privacy Policy and authorize Zella Voice to charge $X today for this add on. |
| Add ons in the receipt | the wording above, then "Add ons are one time." |

(Copy pass, owner 27 Nov 2026: shorter words, the same authorization. Pay now with add ons names which card pays what,
because the add ons go through the pack path on the saved card: the owner's decision 1, resolved by the wording.)

$X is the total due today (onboarding: the plan, the setup fee and the packs; Pay now: the invoice's amount due and
the packs; a pack: its price). $Y is the plan's renewal price only (the latest plan version); packs never renew.
Money is written "$249" for whole dollars and "$29.50" otherwise. Words that change (a new total, Auto pay switched)
untick the box.

**The server is never trusting the page alone.** `checkout_start`, `invoice_pay_start`, `pack_buy` and
`pack_act_start` refuse without `consent: true` and a sha256 (`CONSENT_REQUIRED`). The database rebuilds the words
from its own figures (`zella_billing_consent_text`, `zella_billing_consent_money`) and refuses another sha256
(`CONSENT_MISMATCH`); billing-api rebuilds them again from the figures the database answered
(`_shared/paymentConsent.js`, the same module the page uses) before anything reaches Stripe or the browser gets a
client secret. A test keeps the database's and the page's words identical (`tests/stripe_owner_pay/stub_run.sh`).

**The consent record** `billing_payment_consents` (row security on; the business's active owner reads its own; no
client writes; written only by the owner payment functions in the same transaction as the start): the time, the user,
the business, the payment kind (`checkout`, `invoice`, `pack`, `pack_act`) and its id, the exact words and their
sha256, the terms version (`zella_billing_terms_version()`, a constant until the legal documents are published and
versioned), the amount today, whether it recurs and the recurring amount, and the add ons it covers (codes, prices and,
for Pay now, the keys). One row per distinct agreement for a payment: the same agreement again (a double click, a
retry, a reload) writes nothing. A rollback keeps the table while it holds rows.

### 6.8 Disputes (chargebacks)

```mermaid
sequenceDiagram
  autonumber
  participant ST as Stripe
  participant WH as billing-webhook
  participant DB as Postgres
  actor ZO as Zella Voice owner

  ST->>WH: charge.dispute.created
  WH->>DB: fetch dispute · dispute row (unique dispute id) · save the subscription's current state · suspended_dispute · ledger: disputed amount held
  DB-->>ZO: alert with respond-by date
  ZO->>ST: evidence through the dispute API or Dashboard (a person decides)
  ST->>WH: charge.dispute.funds_withdrawn → ledger posting (key dispute:id:withdrawn)
  ST->>WH: charge.dispute.closed (won or lost)
  alt won
    WH->>DB: dispute closed · funds_reinstated posting · restore the saved state if no other dispute is open
  else lost
    WH->>DB: loss posted · stays suspended until settled
  end
```

`charge.dispute.created` → dispute row, account suspended while open (`REQ-BIL-37`), owner alerted.
`charge.dispute.closed` with status `won` → that dispute is closed; the account is restored **only when no other
dispute on the subscription is still open** (§7). Status `lost` → ledger postings for the loss; the account stays
suspended until settled. `charge.dispute.updated` and `charge.dispute.funds_withdrawn` / `funds_reinstated` are
recorded and alert a platform admin; evidence is submitted through Stripe's dispute API or Dashboard by a person.

---

**Built (lane F, switched off, `sql/zella_stripe_disputes.sql`):** as above, with the saved state kept in `subscriptions.metadata.saved_status`; a renewal paid during a dispute moves the saved state (step 4a). Evidence stays a person's job in Stripe.

## 7. State machines

```mermaid
stateDiagram-v2
  [*] --> pending_payment: plan set, owner invited
  pending_payment --> trialing: trial accepted (card authorised)
  pending_payment --> active: first payment confirmed
  trialing --> active: trial-end charge confirmed
  trialing --> cancelled: cancelled during trial
  trialing --> past_due: trial-end charge failed
  active --> past_due: renewal failed
  past_due --> active: paid
  past_due --> paused_nonpayment: retired, nothing moves here since #699, older rows keep it
  paused_nonpayment --> active: balance paid
  paused_nonpayment --> cancelled: retired, 30 days unpaid only alerts a person, nothing is cancelled (A8, G-20)
  active --> cancel_scheduled: owner cancels (cancel_at_period_end = true)
  cancel_scheduled --> active: "continue my plan" (cancel_at_period_end = false)
  cancel_scheduled --> cancelled: period ends (customer.subscription.deleted)
  active --> suspended_dispute: chargeback opened
  past_due --> suspended_dispute: chargeback opened
  paused_nonpayment --> suspended_dispute: chargeback opened
  cancel_scheduled --> suspended_dispute: chargeback opened
  trialing --> suspended_dispute: chargeback opened
  suspended_dispute --> restored: last open dispute won or settled
  restored --> [*]: back to the saved previous state
  suspended_dispute --> cancelled: dispute lost and unpaid 30 days
  cancelled --> [*]: data exportable 30 days, then deleted
```

Transitions are allowed only by a table of `(from, to, cause)` checked in one database function. An event that would
move a subscription backwards (an older event arriving late) is recorded and ignored.

**Disputes from any state.** A chargeback can arrive in any state except `cancelled`. The subscription moves to
`suspended_dispute`, and the state it came from is saved **on the subscription** (not on each dispute) when the first
dispute opens.
- **Several disputes:** open disputes are tracked in `disputes`; the subscription stays suspended until **every** one
  is won, settled or lost. A second dispute never overwrites the saved state.
- **Events while suspended:** payment and lifecycle events still apply to the **saved state**, which keeps moving as
  normal; only service stays suspended. For example, a `past_due` subscription whose balance is paid during the dispute
  has its saved state moved to `active`, so it is restored as `active` with no retries or pause; a `cancel_scheduled`
  one whose period ended moves its saved state to `cancelled` (Stripe's scheduled cancellation is unaffected by the
  dispute).
- **Restore:** when the last dispute closes in the business's favour, the subscription takes the saved state as it is
  then. A lost dispute follows the `dispute lost` path in the diagram.
- A dispute on a `cancelled` subscription is recorded and handled by money only (ledger postings), with no state change.

```mermaid
stateDiagram-v2
  [*] --> draft
  draft --> issued
  issued --> paid
  issued --> payment_failed
  payment_failed --> paid
  issued --> void: never charged
  paid --> partially_refunded
  paid --> refunded
  partially_refunded --> refunded
```

---

## 8. Idempotency and safe retries

Four layers that work **together**; no single layer is relied on alone. Each money operation also has its own
idempotency and recovery rule (table below).

```mermaid
flowchart TB
  subgraph L1[Layer 1 · user requests]
    k[Idempotency-Key header required<br/>idempotency_keys: key + request hash + response]
  end
  subgraph L2[Layer 2 · provider commands]
    ob[billing_outbox row written in the SAME transaction<br/>as the business change · provider IDs stored at once]
  end
  subgraph L3[Layer 3 · provider events]
    ib[billing_events unique provider + event id<br/>out-of-order safe · never backwards]
  end
  subgraph L4[Layer 4 · database constraints]
    uc[unique external_payment_id · external_refund_id ·<br/>one pending auto-reload · one renewal invoice per period ·<br/>at most one final main + one final late invoice per period ·<br/>usage idempotency_key]
  end
  L1 --> L2 --> L3 --> L4
```

| Situation | What happens |
|---|---|
| Owner double-clicks "Buy pack" | Same `Idempotency-Key` → the stored response is returned; one purchase. Keys are scoped to **(business, operation, key)**, stored with a hash of the request body, and the caller's authorisation is **checked again** before a stored response is returned. |
| Same key, different body | `409 idempotency_key_reused`. |
| Worker crashes after Stripe accepted the charge but before saving | The outbox row is still `sending`. Every Stripe POST carries an **Idempotency-Key** derived from the outbox row, so resending within 24 hours returns the original result instead of charging again; after that, the reconciler looks the PaymentIntent up by our `metadata.outbox_id` before any retry and records the real outcome. A receipt is only a label, never relied on as a lookup or a guarantee. Never blind-retry a charge; an outcome that stays uncertain is held and alerted. |
| Worker loses the reply to **create a Checkout Session or subscription** | Resend with the same Idempotency-Key (same parameters) within 24 hours: Stripe returns the original object. Later, the reconciler searches by `metadata.outbox_id`; an unpaid, never-completed session or `incomplete` subscription charges nothing and is expired or cancelled. |
| Stripe sends a webhook twice | Stripe delivers at least once and may create two events for one change. The event ID (`evt_…`) is a **delivery de-duplication aid**, not a replay guarantee. The real protection is semantic: unique keys on the provider payment, refund and dispute IDs and on the local operation, so a repeated event has no second effect. |
| Webhooks arrive out of order | Each event carries the provider's creation time; state only moves forward (§7). An event for an unknown payment is kept and applied when its parent arrives. |
| Our webhook handler times out | Stripe retries with exponential back-off for **up to 3 days** in live mode (a few hours in a sandbox), and doesn't guarantee order. The handler only inserts, so it answers in milliseconds; events missed for longer are fetched by the reconciler from the Events API (events can be resent for up to 30 days). |
| Two calls cross the threshold at once | The auto-reload row lock and the unique pending index allow one reload. |

**Per-operation rules:**

| Operation | Idempotency | Recovery when the reply is lost |
|---|---|---|
| Create order (checkout, pack, upgrade) | one order per local operation; order ID stored at once | an unpaid order charges nothing: mark it unused and create a new one |
| Renewal and its retries | done by Stripe (Smart Retries, our schedule), never by us (§6.3) | fetch the subscription's invoices and their PaymentIntents |
| Charge a saved card later (auto-reload, yearly pay as you go) | one charge attempt row per purchase; Idempotency-Key `reload:<purchase id>` or `payg:<period id>` (§8.1) | resend with the same key, or find the PaymentIntent by `metadata.purchase_id` |
| Add pay-as-you-go to a renewal (invoice item) | Idempotency-Key = `payg:<period id>`; one item per period | list the invoice's lines |
| Final pay-as-you-go invoices after a cancel | Idempotency-Keys `final:<period id>:<main\|late>:<item\|invoice\|finalize\|pay>`; unique (period, kind) locally; `late` made once, at the billing close | list the customer's invoices by `metadata.final_kind` |
| Upgrade (update subscription) | one pending update per subscription; Idempotency-Key `upgrade:<change id>` | fetch the subscription's `pending_update` and latest invoice |
| Create Checkout Session or subscription | Idempotency-Key `checkout:<outbox id>`; `metadata.outbox_id` | §8 table above |
| Refund | Idempotency-Key `refund:<refund id>` | resend with the same key, or list the PaymentIntent's refunds |
| Cancel at period end / continue | the owner's **latest** choice wins: each click stores `desired_cancel_at_period_end` with an increasing version on the subscription row; one outbox row per subscription (unique), and the worker locks that row, sends the current desired value (not the value of the click that queued it), then fetches the subscription and resends if Stripe's `cancel_at_period_end` differs from the latest desired value. **Each send has its own Idempotency-Key** `cancel:<subscription id>:<desired version>:<attempt>`; the same key is reused only to retry that same uncertain send (same body), and a resend after reconciliation takes a new attempt number | fetch the subscription and compare with the latest desired value |

Each flow is enabled only after its provider behaviour is proven in a Stripe sandbox (§16.8).

**Outbox sending protocol:** claim with `FOR UPDATE SKIP LOCKED` → mark `sending` with a lease → call Stripe → store the
provider ID at once → mark `sent`. A lease that expires sends the row to **reconcile**, not to retry.

```mermaid
stateDiagram-v2
  [*] --> pending: written in the same transaction as the business change (body + key stored)
  pending --> sending: worker claims (SKIP LOCKED) · lease set
  sending --> sent: Stripe answered · object id stored
  sending --> retry_wait: 429, 5xx or timeout
  retry_wait --> sending: back-off ends · SAME body and key
  sending --> reconcile: lease expired · reply lost
  reconcile --> sent: object found (same key within 24 h, or metadata search)
  reconcile --> pending_new_attempt: nothing exists and the operation is safe to repeat
  pending_new_attempt --> sending: new attempt key
  reconcile --> held: outcome still unknown (charges, refunds)
  sending --> held: idempotency_error or another 4xx
  held --> [*]: a person decides · audited
  sent --> [*]
```

### 8.1 Idempotency key map (every money path, one rule each)

**Rules for every Stripe call**

1. The outbox row stores the **exact request body** and its **Idempotency-Key** before the first send, in the same
   transaction as the business change. A retry resends that stored body with that key, never a rebuilt one.
   **Exception:** the Customer Portal pages (`portal:<business>:<attempt key>`) are made directly by billing-api, not
   from the outbox: they move no money and are short lived, and a new one per attempt is harmless. Expiring an open
   Checkout Session for the hosted fallback (`expire:<session>`) is also direct: expiring twice is harmless. The next-bill preview (`POST /v1/invoices/create_preview`, key
   `next_bill:<subscription>:<minute>`) is direct too: it is a read in Stripe's terms and moves no money. Money commands
   sent by billing-api while the owner waits go through the outbox row and the shared `sendOutboxNow`, never directly.
2. Keys are **deterministic** from the local operation (below), so a crashed worker, a second worker or a manual retry
   all produce the same key.
3. Stripe keeps a key for **at least 24 hours**. Within that time, a lost reply is retried with the same key. After
   it, the reconciler first **searches Stripe by our `metadata`** (`outbox_id`, `purchase_id`, `refund_id`,
   `period_id`); only if nothing exists is a **new attempt** (key suffix `:a2`, `:a3` …) allowed, and only for
   operations that are safe to repeat (never a refund or charge whose outcome stays unknown: those are held and alerted).
4. A Stripe `idempotency_error` (same key, different body) means a bug: the row is held and alerted; no new key is
   made automatically.
5. Every object we create carries `metadata` with our ids, so it can always be found again.

| Operation | Stripe call | Idempotency-Key | Local uniqueness | Lookup when the reply is lost |
|---|---|---|---|---|
| Customer | `POST /v1/customers` | `customer:<business id>` | one per business | search by `metadata.business_id` |
| Price for a plan version | `POST /v1/prices` | `price:<business_plans id>` | one per version | search by `metadata.plan_version_id` |
| First checkout / trial | `POST /v1/checkout/sessions` | `checkout:<checkout id>` (checked against the code 5 Dec 2026) | one open session per business | session by stored id |
| Trial setup fee | `POST /v1/invoiceitems` (pending, on the subscription) | `setupfee:<checkout id>` | one per checkout | the subscription's pending items |
| Early plan bill, auto pay off (D-138; in review, #703, A7.2) | `POST /v1/invoices` (draft, pending items excluded), then `POST /v1/invoiceitems` with `invoice` = that draft, then the credit item, then `POST /v1/invoices/:id/finalize` | `prepay:<subscription>:<period>:v<n>:invoice`, `:item`, `:credit`, `:finalize`, in that order | one `prepaid_bills` row per business and period, a version per reissue (D-143) | invoices by `metadata.prepaid_bill_id` |
| Its credit item on the subscription (in review, #703; created before the finalize) | `POST /v1/invoiceitems` (negative, pending, `subscription`) | `prepay:<subscription>:<period>:v<n>:credit` | one per version | the subscription's pending items, then the renewal invoice's lines |
| Removing them (plan change, auto pay on, cancel; **not built**) | `POST /v1/invoices/:id/void`, `DELETE /v1/invoiceitems/:id` | `prepay_void:<early invoice id>`, `prepay_credit_delete:<item id>` | one per invoice or item | the invoice, the pending items |
| Pack bought by the owner | Checkout (payment) or `POST /v1/payment_intents` | `pack:<purchase id>` | one per purchase | PaymentIntent by `metadata.purchase_id` |
| Pack finished by the owner (bank confirmation, another card) | none: the same PaymentIntent is confirmed in Stripe's form | (no POST of ours) | the same purchase, back to pending once | the PaymentIntent by `metadata.purchase_id` |
| Pay now on an open invoice | none: the invoice's own PaymentIntent is confirmed in Stripe's form | (no POST of ours) | the invoice's one intent | the invoice and its intent |
| Add on Price for an onboarding checkout (27 Nov 2026) | `POST /v1/prices` (one time, the catalogue amount) | `price:addon:<add on id>` | one per add on row (unique checkout and pack) | the link `addon_price` with its amount |
| Add on bought after Pay now (27 Nov 2026) | `POST /v1/payment_intents` (the pack path) | `pack:<purchase id>`; the purchase's own key is the page's per add on key, made when Pay is pressed and kept on retry and reload | one purchase per key; one pending owner purchase per pack | PaymentIntent by `metadata.purchase_id` |
| A card set on Stripe's card page becomes the subscription's default (review, 27 Nov 2026) | `POST /v1/subscriptions/:id` (`default_payment_method`) | `defaultpm:<subscription>:<our event id>` (review round 2: keyed by the customer event, so A, B, A sends three) | one command per event; the same card already on its way queues nothing; the latest card wins | the subscription's `default_payment_method` from `customer.subscription.updated` |
| Auto pay on or off (27 Nov 2026) | `POST /v1/subscriptions/:id` (`collection_method`, `days_until_due`) | `autopay:<subscription>:<version>:<attempt>` | one command per choice; older waiting ones cancelled | the subscription's `collection_method` from `customer.subscription.updated` |
| Card update page (Customer Portal) | `POST /v1/billing_portal/sessions` | `portal:<business id>:<attempt key>` | none needed: a short lived page, no money; a new one per attempt | not needed |
| Auto-reload | `POST /v1/payment_intents` (`off_session`) | `reload:<purchase id>` | one pending reload per business (partial unique index) | same |
| Yearly pay as you go | `POST /v1/payment_intents` | `payg:<period id>` | one per period | PaymentIntent by `metadata.period_id` |
| Monthly pay as you go | `POST /v1/invoiceitems` on the draft renewal invoice | `payg:<period id>` | one billing row per period (`uninvoiced` → `attached`) | the invoice's lines |
| Monthly pay as you go, draft already finalised | `POST /v1/invoiceitems` (pending, no `invoice`) | `payg:<period id>:pending` | the same billing row: only one of the two is created | pending items and the lines of invoices created since the send, by `metadata.period_id` and `metadata.kind` |
| Monthly pay as you go, late usage | `POST /v1/invoiceitems` (pending), once at the billing close | `payg:<period id>:late` | one per period: every row still unclaimed at the close | pending items and the lines of invoices created since the send, by `metadata.period_id` and `metadata.kind` |
| Monthly pay as you go, re-billed after its invoice was voided unpaid (admin decision) | `POST /v1/invoiceitems` (pending) | `payg:<period id>:r<n>` | the same billing row, `held` → `uninvoiced` by an audited admin action; or `waived` with a ledger entry | pending items and the lines of invoices created since the send, by `metadata.period_id` |
| Invoice and receipt emails (§6.11) | outbox email row; Resend `Idempotency-Key` = the row's key | `email:<kind>:<object id>:<occurrence>` (the business object, never a Stripe event id) | one per notice (unique); a lost reply never resends blindly (held after the idempotency window) | the outbox row and Resend's message id |
| Credit for a correction to billed usage | one negative invoice item on the next renewal draft, or a reduced yearly pay-as-you-go PaymentIntent; after the subscription ended, a refund (§6.7) | `credit:<renewal invoice id>`; the PaymentIntent's own `payg:<period id>`; `refund:<refund id>` | one ledger credit per correcting row (`credit:<row id>`), split into allocation lines (`credit:<row id>:<charge id>`), each consumed once, returned to open if the renewal invoice that claimed it is voided unpaid; a yearly charge reduced to zero is `settled_by_credit`, one below Stripe's minimum is carried (`carry:<period id>`) or written off (`writeoff:<period id>`) | the invoice's lines, the PaymentIntent, refunds per original payment (each line once); a charge's funding (payment + consumed lines) |
| Final invoices after a cancel | invoice item + `POST /v1/invoices` + finalize + pay | `final:<period id>:<main\|late>:<item\|invoice\|finalize\|pay>` | unique (period, kind) | invoices by `metadata.final_kind` |
| Upgrade | `POST /v1/subscriptions/:id` | `upgrade:<change id>` | one pending change per subscription | subscription `pending_update`, latest invoice |
| Upgrade window ended unpaid (D-161, **not built**) | `POST /v1/invoices/:id/void` (the proration invoice) | `upgrade_void:<change id>` | one per change | the invoice; a refusal because it was paid follows the paid path |
| Downgrade with kept extras (D-162, **not built**) | `POST /v1/subscription_schedules` (next phase: lower Price + kept extras) | `downgrade:<change id>` | one scheduled change per subscription | the subscription's schedule |
| Extra line Price | `POST /v1/prices` | `price:<kind>:<business>:<cents>` | one per business, kind and amount | prices by `metadata.business_id` and `metadata.kind` |
| Extra line preview | `POST /v1/invoices/create_preview` | `extra_preview:<line>:<proration time>` | one change in flight per business | (a read: repeat) |
| Extra line added | `POST /v1/subscriptions/:id` | `extra:<line>:<proration time>` | one change in flight per business | subscription `pending_update`, latest invoice |
| Extra line paid again | `POST /v1/invoices/:id/pay` | `extra_pay:<line>:<attempt>` | one open per line | the invoice |
| Extra line withdrawn | `POST /v1/invoices/:id/void` | `extra_void:<line>` | one per line | the invoice |
| Extra line ended / put back | `POST /v1/subscriptions/:id` (quantity, proration none) | `extra_end:<line>`, `extra_revert:<line>` | one per line | the subscription's items |
| Downgrade | `POST /v1/subscription_schedules` | `downgrade:<change id>` | one scheduled change per subscription | the subscription's schedule |
| Cancel / continue | `POST /v1/subscriptions/:id` | `cancel:<subscription id>:<desired version>:<attempt>` | one outbox row per subscription; latest choice wins | fetch the subscription |
| Trial cancel now | `DELETE /v1/subscriptions/:id` | `cancelnow:<subscription id>:<cancel version>` | one per cancel version | fetch the subscription |
| Refund | `POST /v1/refunds` | `refund:<refund id>` | reserved amount ≤ captured | refunds of the PaymentIntent by `metadata.refund_id` |

**Rules for every grant (webhook side)**

| What could repeat | Protection |
|---|---|
| The same event delivered twice | inbox unique `(provider, event id)` |
| Two events for one payment (`invoice.paid` and `payment_intent.succeeded`) | the grant is keyed on the **Stripe object**: unique `invoice id` for plan and pay-as-you-go grants, unique `payment_intent id` for packs and reloads; the second event finds the grant done |
| The same money posted twice | `ledger_operation_keys`: `invoice:<id>`, `payment:<pi id>`, `refund:<id>`, `dispute:<id>`, inserted with the postings in one transaction |
| Events out of order | state moves forward only (§7); an event for an unknown object waits for its parent or is fetched from Stripe |
| Usage counted twice | `usage_charges` idempotency key (`call:`, `sms:`, `email:`) — built (step 2) |
| User double-click | `Idempotency-Key` header, scoped (business, operation, key), body hash, stored response (§8) |


### 8.1a Double payment protections (owner priority, 27 Nov 2026)

On the onboarding Pay step, the CRM's pay invoice and pack pages and the emailed link. Every guard is on the server or
at Stripe; the page also never offers Pay while a payment for the same thing is processing or done.

| # | Case | What prevents a second charge | Test |
|---|---|---|---|
| 1 | Reload while processing or confirming | onboarding: the checkout row says processing; Pay now: `invoice_pay_status` asks Stripe and answers `processing`; a pack: its purchase id in the address | browser `stripe-pay-screen`, `crm-payments` |
| 2 | Back after success, then Forward or Pay again | the server answers confirmed or already paid (`ALREADY_PAID`); nothing payable is shown | browser `stripe-pay-screen` |
| 3 | Same page in two tabs, Pay in both | one open checkout per business; the invoice's ONE PaymentIntent (`confirmation_secret`); one pending owner purchase per pack (the second tab gets that purchase) | Deno `handle_test`, SQL `stub_run` |
| 4 | Emailed link after Auto pay paid it | the invoice is paid in our record: "This invoice is paid", nothing payable | browser `crm-payments` (already paid) |
| 5 | Edited invoice id or pack code | `NOT_FOUND` for anything not this owner's or unknown, `ALREADY_PAID` for a paid one; an unknown pack opens nothing | SQL `stub_run`, browser `crm-payments` |
| 6 | Lost reply, then Try again | the same idempotency key is kept unless the server says the attempt is over (`keyIsSpent`); deterministic keys; the same intent | unit `glassCheckout`, SQL `stub_run` |
| 7 | Double click or Enter twice on Pay | one confirm in flight (a ref guard, the button disabled); the same intent anyway | browser (confirm count) |
| 8 | Leave mid payment, come back from the menu | as 1: the server's answer, never a new Pay | browser `crm-payments` |
| 9 | Stale or duplicate 3D Secure return parameters | never trusted: removed from the address, the server is asked | browser `stripe-pay-screen`, `crm-payments` |
| 10 | Two invoices in two tabs | each start returns its own invoice's PaymentIntent and the amount from our record, checked against Stripe's | Deno `handle_test` |
| 11 | Auto pay charges while the owner presses Pay now | Stripe's invoice PaymentIntent succeeds once; invoice.paid is granted once (unique keys, §6.0a); the page then shows processing | Deno `handle_test` (fake Stripe) |
| 12 | Pack buy while auto reload fires | one pending auto reload per resource (index) and the owner's buy refused (`PACK_PENDING`) while it is pending; one pending owner purchase per pack | SQL `stub_run` |
| 13 | Onboarding add ons, a double click or a second tab | the key is the page key and the sorted selection: the same checkout and session; the agreement recorded once | SQL `stub_run`, Deno `handle_test` |
| 14 | Onboarding add ons changed while a session is open | the old session is expired at Stripe first (`expiring`), the new selection gets its own checkout only then; only the paid checkout's add ons are granted | SQL `stub_run` (old expired, only the new one granted), browser `stripe-pay-screen` |
| 15 | The first invoice's `invoice.paid` delivered twice, or applied by the reconciler too | each add on granted once (`addon-<id>` unique per business), in the plan grant's transaction | SQL `stub_run` (replay) |
| 16 | An add on's price or line differs on the first invoice | quarantined with an alert, nothing granted (the plan isn't granted either) | SQL `stub_run` (price mismatch, catalogue changed, pack inactive, line missing) |
| 17 | Pay now with add ons: a pack fails after the plan payment | the plan stays paid; the invoice can't be charged again (`ALREADY_PAID`); Try again for that pack only, with its own key: the same purchase | SQL `stub_run`, unit `addonsConsent`, browser `crm-payments` |
| 18 | Pay now add ons: a reload mid way, a retry, a double click | the server lists the agreed add ons and their purchases; each key reaches one purchase; one confirm of the plan payment | SQL `stub_run`, unit `addonsConsent`, browser `crm-payments` |
| 19 | An add on bought before the plan payment is confirmed, or not in the agreement | refused (`INVOICE_NOT_PAID`, `CONSENT_MISMATCH`) | SQL `stub_run`, Deno `handle_test` |
| 20 | Pay now in two tabs (or the emailed link) with different add ons (review rounds 2 to 4) | the Pay press marks its agreement submitted with the invoice's PaymentIntent; another submitted agreement with other add ons in the last 10 minutes refuses the second Pay (`ADDONS_IN_PROGRESS`) unless Stripe says that attempt failed (billing-api clears it, bound to that attempt's intent and time); once paid, add ons come only from the agreement submitted with the intent that paid, so exactly the paying tab's, once; an agreement never pressed buys nothing | SQL `stub_run`, Deno `handle_test`, unit `addonsConsent` |
| 21 | A card set on Stripe's card page, then another, then the first again | each `customer.updated` event its own command (`defaultpm:<subscription>:<event>`); the latest card wins, an older one waiting is cancelled | SQL `stub_run` (A, B, A) |

### 8.2 Every way something could happen twice, and what stops it

| Scenario | What stops a second effect |
|---|---|
| Owner double-clicks Pay, Buy pack, Upgrade or Refund | request `Idempotency-Key` (business, operation, key) returns the first response; one local row |
| Owner opens two tabs and starts checkout in both | one open Checkout Session per business; the second request gets the same session |
| Two workers claim the same outbox row | `FOR UPDATE SKIP LOCKED` plus a lease: only one holds it |
| Worker crashes after Stripe charged, before saving | same key resend returns the original object; after 24 h, metadata search; unknown → held |
| Stripe delivers an event twice, or two events for one change | inbox unique event id; grant unique on the Stripe object id |
| `invoice.paid` and `payment_intent.succeeded` for the same money | one grant per invoice id, one per PaymentIntent id; ledger operation key per payment |
| The webhook and the reconciler apply the same payment at the same moment | both run the same grant function in a transaction; the unique key on the Stripe object makes the second a no-op |
| Events arrive out of order (paid before created) | state only moves forward; an event for an unknown object is fetched or waits |
| Two calls cross the auto-reload threshold together | row lock on `auto_reload_settings` + one pending reload per business (partial unique index) |
| The same call reported twice, or re-reported with a new duration | `usage_charges` key per call state; a changed duration posts only the difference (built, step 2) |
| Renewal draft gets the pay-as-you-go item twice | key `payg:<period>`; one item per period locally |
| Two final invoices for one period | unique (period, kind); keys `final:<period>:main` / `:late` |
| Cancel and continue clicked quickly | versioned desired state; worker sends only the latest; reconciliation resend with a new attempt key |
| A refund approved twice, or two refunds that exceed the payment | refund key `refund:<id>`; reserved amount ≤ captured, checked in the same transaction |
| A forged or replayed webhook | signature + 5-minute timestamp; replay finds the event id or the grant already done |
| A sandbox event sent to production | `livemode` and account checked before anything else |
| A stale payload after a later change | fetch before grant: the binding check runs on the current Stripe object |
| A key reused with a different body (a bug) | Stripe `idempotency_error` → held and alerted, never a new key automatically |

---

## 9. Security

| Area | Control |
|---|---|
| Card data | Stripe's own fields only: Stripe Elements card fields (each in Stripe's iframe on our page; our page can't read them; owner approved 27 Nov 2026 on the condition of an ENFORCING CSP on those pages, a go live gate, §14) and the Customer Portal, or Stripe's hosted Checkout page as the onboarding fallback. No card fields of ours in our pages, logs, analytics or support tools (`NN-9`); the card picture never mirrors typed digits: it shows only the brand from Stripe's events and the last 4 and expiry from Stripe's PaymentMethod preview. |
| Billing name and address | typed into Stripe's Address Element and sent to Stripe as the card's billing details; prefilled from the business address we already hold; kept in the browser's memory only, never stored, logged or written back by us. The Privacy Policy draft must say billing details go to Stripe (see `docs/MEMORY.md`). |
| Webhook authenticity | `Stripe-Signature`: HMAC-SHA256 with the endpoint secret over `<t>.<raw body>` (never parsed and re-serialised), constant-time compare against every `v1` value, timestamp within 5 minutes; reject on any mismatch. The event ID only de-duplicates deliveries; replays have no effect because of unique keys on Stripe object IDs and local operations (§8). During a secret roll both secrets are valid for the overlap Stripe allows. |
| Checkout return | Not verified or trusted: Stripe.js's confirm result and the session id on the return URL only show "processing" and make the page ask the server; the webhook or the server-side fetch grants access (§6.1). |
| Client secret | The session's (or the PaymentIntent's) `client_secret` is handed from Stripe's answer to the owner's browser only after the server checked it is ours, open and, for a session, `ui_mode: custom`; never stored, logged, put in the address bar or browser storage. |
| Stripe.js and the CSP | Loaded only from `https://js.stripe.com`, only on the Pay step with payments live. `web/public/_headers` (report only today) allows `js.stripe.com` and `*.js.stripe.com` for scripts, those plus `hooks.stripe.com` and `checkout.stripe.com` for frames, and `api.stripe.com` and `checkout.stripe.com` for connections, as Stripe's integration security guide lists (§16.10). No Subresource Integrity: Stripe requires loading it from its own address, not bundled or hosted by us, and updates it there. |
| Amount tampering | The browser never sends an amount. Every amount is computed in the database from `business_plans` and the pack catalog. |
| Authorization | Business billing: **owner role only** (`TEN-9`), checked in the database. Admin billing: `billing.view` / `billing.manage`, MFA, audit. Row security on every billing table; server-only tables have no client policies. |
| Sensitive actions | Refunds, credits, plan overrides, trial extensions: reason, second confirmation, audit (`SEC-18`). **Every provider refund needs the Zella Voice owner's approval** (REQ-BIL-45); there is no automatic or threshold-based refund. |
| Secrets | Stripe restricted secret key and webhook signing secret only in edge function secrets; never in tables, code, logs or chat (`NN-2`). Routine rotation: the old and new webhook secrets overlap for a short, planned window. **Suspected compromise is different:** the old secret is revoked at once with no overlap; events received during the exposure window are quarantined and each is re-checked against Stripe's API (fetch the invoice, PaymentIntent, refund or subscription) before anything is applied. |
| Restricted API key | The worker's key has only the permissions it uses (write: Customers, Checkout Sessions, Subscriptions, Subscription Schedules, Invoices, Invoice Items, PaymentIntents, Refunds, Billing Portal sessions; read: Events, Charges, Balance Transactions, Disputes). No secret key with full access is used by code. The webhook needs no API key except for fetch-before-grant reads. |
| Stripe metadata | Our ids only (`business_id`, `outbox_id`, `purchase_id`, `refund_id`, `period_id`, `plan_version_id`); never names, emails, phone numbers or call content. |
| Database access | Inbox, outbox, ledger, idempotency and quarantine tables have **no client policies** and no grants to `anon` or `authenticated`; only `security definer` functions with a pinned `search_path` and a role check first touch them. The service role is used only by the webhook and the worker. Owners read their billing only through owner-checked functions (`TEN-9`). Every money function is tested for cross-tenant denial in the isolated database. |
| Data minimisation | **Card fields (owner decision, 27 Nov 2026):** the only card fields Zella Voice may store are the brand and last 4 digits that Stripe returns. On screen during a payment it may also show the expiry from Stripe's preview, the cardholder name the owner typed (in the browser's memory only), and the issuing bank's name when Stripe provides it; it never stores those. Never a full card number, a security code, or card details spoken on a call (`NN-9`). Store only provider IDs, status and amounts, plus, for billing notices only, the card brand and last 4 digits read from Stripe (owner decision R59, 27 Nov 2026: "brand and last 4"). The card's expiry may be shown on screen during payment from Stripe's preview. The billing worker may receive it inside Stripe objects (for example a Charge or PaymentMethod), but never stores or logs it. **Never a full card number or security code** (`NN-9`); Stripe holds the card, and the owner manages it on Stripe's own page. The issuing bank's name is shown after a confirmed payment when Stripe's `card.issuer` gives it, as plain text, never stored. **Card display while paying (owner approved, 27 Nov 2026):** the card illustration shows the brand, the last 4 and the expiry from Stripe's PaymentMethod preview, on screen only, in the browser's memory; never sent to our server, stored or logged. |
| Rate limits | Checkout start, pack purchase and refund request: per user and per business limits; 429 with retry-after. |
| Fraud | Trial guard (D-48); velocity checks on pack purchases; spend cap on auto-reload; alerts on unusual refund or dispute rates. |
| Logging | Structured logs with business ID and correlation ID; no personal data, no tokens, no full provider payloads. |
| Availability attacks | Webhook body limit 500 KB; JSON bodies limited (`SEC-12`); timeouts on every outbound call (`BE-3`). |

---

## 10. Reconciliation and audit

```mermaid
flowchart LR
  rz[Stripe: invoices, charges, refunds,<br/>disputes, balance transactions, payouts] --> rec[Daily reconciler<br/>worker]
  db[(payments · refunds · invoices ·<br/>money_ledger)] --> rec
  rec --> ok{match?}
  ok -- yes --> done[Mark reconciled]
  ok -- no --> alert[Platform alert + finance task<br/>never auto-corrects money]
```

- **Daily:** every Stripe invoice, charge, refund and dispute of the last 7 days is matched to our rows by provider ID and
  amount. A mismatch raises an alert; a person decides.
- **Ledger check:** the money ledger balances to zero overall and per invoice.
- **Usage check:** allowance balances equal the sum of their ledger entries (rebuilt nightly in a read-only check).
- **Audit:** every admin billing action is in the audit log with who, when, why and before/after values.

---

**Built (lane F, switched off, `sql/zella_stripe_reconcile.sql`, `reconcile` in `_shared/billingWorker.ts`):** as above, run by the billing worker; the live `zella_reconcile_billing_events` job keeps production's exact body (the file's guard checks its md5). The end to end test `tests/stripe_e2e/journey_test.ts` runs Checkout, a renewal, a failed payment and the pause, recovery, a pack, a refund, invoices, held emails and a clean reconciliation through the fake Stripe.

## 11. Scalable architecture: 1 to 10,000 people

The same design serves one owner or 10,000 people at once because every request is stateless, every tenant query is
indexed by `business_id`, hot counters live in one row per business, and slow work goes through queues.

```mermaid
flowchart TB
  users[1 … 10,000 people<br/>admin + CRM] --> cdn[Cloudflare CDN<br/>static app, cached at the edge]
  users --> edge[Edge functions<br/>stateless · scale out automatically]
  edge --> pool[Connection pooler<br/>transaction mode]
  pool --> pg[(Postgres primary<br/>RLS · indexes · per-business balance rows)]
  pg -. later .-> rr[(Read replica<br/>reports and exports)]
  rz[Stripe webhooks<br/>bursts] --> edge
  edge -->|insert only| inbox[(inbox / outbox / work items)]
  inbox --> wk[Workers<br/>claim with SKIP LOCKED<br/>scale by adding workers]
  wk --> pg
  calls[Vapi call events] --> edge
```

| Concern | Design | Why it scales |
|---|---|---|
| Web app | Static build on Cloudflare's CDN | Pages are served from the edge; no server per user. |
| API | Edge functions are stateless | More traffic → more instances; no session state to share. |
| Database connections | Pooler in transaction mode | Thousands of requests share a small pool of connections. |
| Tenant queries | Every billing and CRM table indexed on `business_id` (plus time) | Each query touches one business's rows, whatever the total size. |
| Hot path at call time | `allowance_buckets`: one balance row per business and resource, updated with the ledger in one transaction | O(1) reads; locks are per business, so businesses never wait for each other. |
| Webhook bursts | Handler only inserts into the inbox; workers apply | Thousands of events a minute are absorbed; processing catches up safely. |
| Background work | Queues with `FOR UPDATE SKIP LOCKED`, leases and back-off | Add workers to go faster; no double processing. |
| Large tables | `usage_records` and `money_ledger` partitioned by month when they pass ~10 M rows. PostgreSQL enforces uniqueness only within a partition, so each gets a small non-partitioned key registry written in the same transaction: `usage_keys` for usage entries, and `ledger_operation_keys` for money-ledger postings (every posting carries an operation key such as `invoice:<id>`, `payment:<id>`, `refund:<id>` or `credit:<id>`, including postings that have no provider ID, like service credits). The webhook inbox `billing_events` is not partitioned. | Old months stay cold; indexes stay small; duplicates are still rejected across months. |
| Reports and exports | Run against a read replica when load requires | Heavy reads never slow down calls or payments. |
| Realtime screens | Subscriptions filtered by row security, only on the pages that need them | No broadcast of other businesses' data, bounded fan-out. |
| Limits | Per-user and per-business rate limits on write endpoints | One noisy business cannot starve others. |

**Capacity plan (to verify with load tests before launch, §13):**

| Stage | People at once | What is needed |
|---|---|---|
| Pilot | 1–50 | Current setup. |
| Launch | 50–1,000 | Pooler on; indexes checked with `EXPLAIN`; workers outside n8n for billing jobs. |
| Growth | 1,000–10,000 | Larger database compute; read replica for reports; partitioned ledgers; more workers; alerting on queue age and p95 latency. |

**One known bottleneck today:** n8n Cloud Starter allows about 2,500 runs a month (`docs/MEMORY.md`). Billing jobs
(outbox sender, renewals, dunning, reconciliation) must therefore run as database-claimed workers in edge functions,
not as n8n runs. n8n stays for messaging workflows, or moves to a larger plan before scale.

**Targets (SLOs, proposed):** checkout start p95 < 500 ms; webhook acknowledgement p95 < 200 ms; entitlement check
p95 < 20 ms; outbox queue age < 60 s; zero unreconciled payments older than 24 h.

---

## 12. Failure modes

| Failure | Effect | Handling |
|---|---|---|
| Stripe down | Checkout and charges unavailable | Outbox waits with back-off; owners see "payment provider unavailable, we'll retry"; existing access unaffected. |
| Webhook delayed for hours | Payment shown as "processing" | After 15 min the reconciler fetches the Checkout Session, invoice or PaymentIntent we stored, applies it through the binding check (§6.0a), and alerts if Stripe and we still disagree. |
| Our database down | Nothing can be granted | Stripe retries webhooks for up to 3 days; inbox applies them when back. |
| Duplicate charge by the provider | Customer charged twice | Daily reconciliation finds it; a full **refund request** is raised at once and sent after the Zella Voice owner's approval (`REQ-BIL-45`), within the 5–10 business days of `REQ-BIL-43`. |
| Worker crash mid-send | Unknown outcome | Lease expiry → reconcile with the per-operation lookup (§8.1: same key within 24 hours, otherwise the `metadata` search), never blind retry; held and alerted if still unclear. |
| Stripe API error | Call not done or unknown | `429`, `5xx` and timeouts: retry the **stored request with the same key** with exponential back-off and jitter (§8.1); `409` / `idempotency_error` and other `4xx`: no retry, the row is held and alerted. |
| Clock skew | Wrong period boundaries | All periods computed in the database clock, stored in UTC. |
| Secret leaked | Forged webhooks possible | Incident: revoke the old secret immediately (no overlap), set a new one, quarantine events from the exposure window and apply only those confirmed by fetching the object from Stripe; rotate the API key too if it may be exposed; review grants made in the window. |

---

## 13. Testing

| Level | What is proven | Where |
|---|---|---|
| Unit | proration, rounding, eligibility rules, signature checks, event mapping | Deno tests, Node tests |
| Database | state machine, uniqueness, ledger balance, row security per role, cross-tenant isolation | isolated test database only |
| Idempotency drills | double click, duplicate webhooks, out-of-order webhooks, crash after send, concurrent threshold crossing, concurrent refund requests that would exceed the captured amount | isolated database + mocked provider |
| Binding and abuse | wrong amount, wrong currency, wrong business mapping, test-mode event in live, `subscription.activated` without a captured payment, forged webhook with a leaked secret: each is quarantined, nothing granted | isolated database + mocked provider |
| Provider sandbox | a real Stripe **sandbox**: checkout, trial, renewal, failure, refund, dispute | staging, test keys only |
| Load | 10,000 virtual users on CRM reads; 1,000 webhooks/min burst; 500 concurrent call finalisations | staging, synthetic data |
| Reconciliation | seeded mismatches are detected and alerted, never auto-corrected | isolated database |

No real card, real charge or real customer data is used in any test.

---

## 14. Rollout and gates

```mermaid
flowchart LR
  a[1 · Data model + functions<br/>isolated DB] --> b[2 · Admin step 11 +<br/>CRM billing page, display only]
  b --> c[3 · Stripe sandbox<br/>staging]
  c --> d[4 · Owner approval:<br/>live keys, one pilot business]
  d --> e[5 · Watch reconciliation<br/>for 2 billing cycles]
  e --> f[6 · Open to all businesses]
```

**Go live gates for card entry in our pages (owner decision, 27 Nov 2026):**
1. The **enforcing** Content Security Policy is live on `/welcome/setup` and the CRM's payment pages
   (`/app/settings/billing/pay/*`, `/app/settings/billing/pack/*`) and a release ran clean on them.
2. The sandbox proofs in §16.8 passed, including that a `custom` session accepts the split fields' PaymentMethod and
   that the subscription's default payment method is set from it; if they fail, `onboarding_checkout_mode` = `hosted`.
3. Stripe's SAQ A questionnaire in the Dashboard is completed with that CSP in place.
4. The Terms and Privacy Policy the "I agree" box links to are published at `/terms` and `/privacy`, and the terms
   version recorded with each agreement is real (today a constant, `terms-draft-2026-11-27`; §6.12).

Each step: its own pull request reviewed by CodeAnt (D-122), tests green, the owner's approval for anything that touches
production or real money (`NN-3`, `NN-4`).

---

## 15. Open points

| # | Point | Needed for |
|---|---|---|
| D-51 | Stripe account for the Wyoming LLC: account verified (EIN, the owner's identity, a US bank account for USD payouts), Billing enabled, sandbox keys made; then the sandbox proofs in §16.8 | step 3 |
| open | Setup fee for a trial business: charged at the trial's end with the first payment (owner, 4 Dec 2026); still to prove in the sandbox which Stripe invoice carries it (§6.2) | before the trial ships |
| D-54 | ~~Variable charges in USD~~ **closed 13 Nov 2026:** with Stripe, auto-reload and yearly pay as you go are off-session charges on the saved card, and monthly pay as you go is an invoice item on the renewal invoice (§6.4, §6.9) | — |
| D-50 | Tax rules for a US LLC (US state sales tax on software; Stripe Tax can calculate and collect it) | invoices with tax |
| D-45…D-48 | fair-use multiple, annual allowances, founding customers and the 12-month price hold, trial limits | step 1 |
| D-63 | decided 4 Dec 2026: everything stops at the first failed plan payment, back on when a payment succeeds; the 5-day `pause_after_days` is retired (#699) and the 3-day read only stage must change (payment stop #671 to #691, in review) | before payments go live |
| D-136, D-137, D-138 | decided 5 Dec 2026: auto pay on, Stripe charges and retries; off, the plan bill is issued 7 days early and service stops on the renewal date while unpaid (A7, A8; gaps G-01 to G-05) | before payments go live |
| D-76 | what callers hear while service is stopped for a failed plan payment | before payments go live |
| open | refund rules to the 24 hours of 4 Dec 2026 (`sql/zella_stripe_refunds.sql` still has the 30 day guarantee and 48 hours) | before payments go live |
| open | add-ons (owner, 4 Dec 2026): on yearly plans billed monthly at the monthly price; on an upgrade an included add-on credited at once on the prorated charge; every add-on is paid first and starts only once paid, a failed payment starts nothing (round 3; Core recordings hidden until recording is approved) | before add-ons are charged |
| — | Event names, endpoints and limits: **checked against Stripe's docs on 13 Nov 2026** (§16); check again at build time and pin the API version | step 3 |

---

## 17. Does the built code follow this design? (checked 13 Nov 2026)

What exists today was compared with this document, line by line: the `billing-webhook` edge function (deployed
4 Nov, **off**: it answers 503 because `STRIPE_WEBHOOK_SECRET` is not set), `sql/zella_billing_hardening.sql`
(applied in production, with the 15-minute `zella_billing_reconcile` job, which has no events to process), and the
step 2 and step 3 work in PR #59 (built and tested on the isolated database, not applied or deployed).

**Already follows the design**

| Rule | Where |
|---|---|
| Stripe signature: every `v1`, `<t>.<raw body>`, constant time, 5-minute window, 500 KB limit | `billing-webhook/logic.ts`, `index.ts` |
| Off until the owner sets the secret | `billing-webhook/index.ts` (503) |
| Inbox unique `(provider, event id)`; a redelivery returns `duplicate`; never moves backwards; an event for an unknown object waits and is applied later; unmatched after 7 days → alert | `zella_process_billing_event`, `zella_reconcile_billing_events` |
| `security definer` functions with a pinned `search_path`; execute revoked from `anon` and `authenticated`, granted to `service_role` | hardening and step 2 SQL |
| Usage counted once per key; period row lock; earlier-to-later lock order; pack grants by admins only; auto-reload stored and inactive | step 2 (`sql/zella_billing_allowances.sql`, 33 isolated-database checks) |
| No card data anywhere; the browser never sends an amount | step 3 pages; plan amounts computed in the database |

**Does not follow it yet (must be rebuilt in step 4, before payments are switched on)**

| # | Gap | Design | Risk if switched on as is |
|---|---|---|---|
| C-1 | The webhook applies grants itself, from the payload, in the request | webhook stores the event only; the worker fetches the object and grants (§6.0b) | a stale or reordered payload could grant |
| C-2 | Uses `invoice.payment_succeeded`, no `billing_reason`; no `checkout.session.completed`, `payment_intent.*`, `refund.*`, `invoice.created` | §16.5 | upgrades treated as renewals; packs and pay as you go not handled |
| C-3 | `customer.subscription.updated` with status `active` opens a period | a status alone grants nothing (§6.0a) | a period granted without a paid invoice |
| C-4 | No binding check (account and `livemode`, our stored ids, amount equal to the stored invoice) | §6.0a | money from the wrong business, mode or amount could grant |
| C-5 | An event it can't map gets `422`, so Stripe keeps retrying it for 3 days | store it, quarantine it and answer 200 (§6.0a, §8) | an endpoint full of failing retries |
| C-6 | Plans by slug from the old `plans` table | per-business `business_plans` versions and their Stripe Prices (§4, §16.2) | wrong plan applied |
| C-7 | No outbox, money ledger, idempotency-key, quarantine or provider-account tables; no Stripe API calls | §4, §8, §8.1 | — (nothing calls Stripe yet) |
| C-8 | A refund made directly in the Stripe Dashboard arrives only as `charge.refunded` | every refund needs the owner's approval (`REQ-BIL-45`); a Dashboard refund is recorded, matched to an approved request if one exists, otherwise alerted and audited | a refund outside the approval rule goes unnoticed |

**Rebuilt (lane F, 16 Nov 2026, built and tested locally, not applied or deployed):** `sql/zella_stripe_pipeline.sql`
with the rebuilt `billing-webhook` and the new `billing-worker` close C-1 to C-8: the webhook verifies the signature
and the key's mode and only stores the event; the worker claims events oldest first per subscription (an event waiting
for its parent doesn't hold the others back), fetches each object from Stripe and hands it to the database, where one
handler per event type (`zella_stripe_on_<type>`) and one grant per billing reason (`zella_stripe_grant_<reason>`)
apply it after the binding check (`zella_stripe_bind_invoice`: our own links, customer, `usd`, fully paid, mode);
anything unbound is quarantined and answered 200; subscription events record state only; every refund is recorded
and one made outside Zella Voice is alerted. The old functions, including the live `zella_reconcile_billing_events`
job, keep their exact bodies and never see the new rows. Tests: `tests/stripe_pipeline/run.sh` (database) and
`tests/stripe_pipeline/flow.sh` (signed events from a local fake Stripe through the webhook and worker).

**Until step 4 is built and its tests pass, `STRIPE_WEBHOOK_SECRET` stays unset**, so the old webhook can't process
anything. Step 4 replaces the webhook's mapping with the §6.0b pipeline, adds the §4 tables with the §9 database rules,
and keeps everything listed as "already follows".

## 16. Stripe integration reference

Checked against Stripe's documentation on **13 Nov 2026** (pages in §16.9). Nothing here was tested against Stripe yet:
every flow is proven in a **sandbox** before it ships (§16.8). Amounts are integer cents in `usd`. The API version is
pinned in the request header and changed only on purpose.

### 16.1 Which Stripe product does what

| Need | Stripe product | Notes |
|---|---|---|
| Monthly or yearly plan charge | **Billing** subscription (a Product per business, a Price per plan version) | Stripe creates and charges each invoice and retries failures (Smart Retries) |
| First payment and card entry | **Checkout Sessions with Elements** (`ui_mode: custom`, mode `subscription`; owner, 27 Nov 2026) | card entered into Stripe's card fields (Elements, in Stripe's iframes) on our Pay page, with Stripe's Address Element for the billing address; saved for later charges |
| Setup fee | one-time line item on the Checkout Session | on the first invoice |
| Trial | subscription `trial_end` | card collected at the start, first charge at `trial_end` |
| Upgrade / downgrade | subscription update with `pending_if_incomplete` / subscription schedule | §6.6 |
| Pay as you go | invoice item on the renewal invoice | §6.9 |
| Auto-reload, packs | PaymentIntent on the saved card (`off_session`), or Checkout in payment mode | §6.4 |
| Card change, receipts | **Customer Portal** (card update only); invoices and receipts emailed by us (§6.11) with Stripe's hosted invoice and PDF links | no card data in our pages |
| Refunds | **Refunds** API | partial allowed, never above the charge |
| Chargebacks | **Disputes** | events + evidence API |
| US sales tax | **Stripe Tax** (optional, D-50) | |

### 16.2 API calls we make (server side only, restricted secret key from edge secrets)

| Call | Endpoint | Key fields | Our rule |
|---|---|---|---|
| Customer | `POST /v1/customers` | email, name, `metadata.business_id` | one per business, stored |
| Product and Price | `POST /v1/products`, `POST /v1/prices` | `unit_amount` cents, `currency: usd`, `recurring.interval` month or year | a new Price per sold `business_plans` version; Prices are never edited |
| Checkout Session | `POST /v1/checkout/sessions` | `mode: subscription`, `ui_mode: custom`, `return_url`, our Price, setup fee item, `subscription_data.trial_end` (trial), `customer`, `client_reference_id`, `metadata` | §6.1, §6.2 |
| Checkout Session, retrieve | `GET /v1/checkout/sessions/:id` (with `expand[]=subscription.default_payment_method` once paid) | | `billing-api`: the `client_secret` for Stripe.js after the binding checks; the saved card's brand and last 4 |
| Update subscription | `POST /v1/subscriptions/:id` | item `price`, `proration_behavior: always_invoice`, `proration_date` (the preview's), `payment_behavior: pending_if_incomplete` | upgrade (§6.6) |
| Subscription schedule | `POST /v1/subscription_schedules` | `from_subscription`, next phase with the lower Price | downgrade at period end |
| Preview invoice | `POST /v1/invoices/create_preview` | the proposed change, `subscription_details.proration_date` | the upgrade quote |
| Cancel at period end | `POST /v1/subscriptions/:id` with `cancel_at_period_end: true` (and `false` to continue) | | owner cancel; reversible until the period ends |
| Cancel now | `DELETE /v1/subscriptions/:id` | | trial cancel only |
| Invoice item | `POST /v1/invoiceitems` | `customer`, `invoice` (the renewal draft) or `subscription`, `amount`, `currency`, `description` | pay as you go (§6.9) |
| Off-session charge | `POST /v1/payment_intents` | `customer`, `payment_method`, `amount`, `currency`, `off_session: true`, `confirm: true`, `metadata` | auto-reload, yearly pay as you go; `authentication_required` → the owner confirms on Stripe's page |
| Customer Portal | `POST /v1/billing_portal/sessions` | `customer`, `return_url`, `flow_data: { type: payment_method_update, after_completion: { type: redirect } }`; portal configured for card update only | Update card (owner, 27 Nov 2026) |
| Invoice, retrieve | `GET /v1/invoices/:id` with `expand[]=confirmation_secret` | | Pay now: the client secret of the invoice's own PaymentIntent, after the binding checks |
| PaymentIntent, retrieve | `GET /v1/payment_intents/:id` (with `expand[]=payment_method` once paid) | | Pay now and finishing a pack: its status and client secret; the card it used (brand, last 4, issuer) |
| Subscription, retrieve | `GET /v1/subscriptions/:id` with `expand[]=default_payment_method` | | the saved card on the renewal line |
| Refund | `POST /v1/refunds` | `payment_intent`, `amount`, `metadata.refund_id` | after the Zella Voice owner's approval (`REQ-BIL-45`, §6.7) |
| Dispute evidence | `POST /v1/disputes/:id` | evidence fields, `submit` | a person decides |
| Look-ups | `GET` invoices, PaymentIntents, refunds, events, balance transactions | | reconciler (§10) |

**Built (lane F, switched off):** one client for every call, `web/supabase/functions/_shared/stripe.ts`: plain
`fetch` to the REST API, form encoded, the API version pinned (`STRIPE_API_VERSION`, confirm in the sandbox), a 10 s
timeout, an `Idempotency-Key` required on every POST, errors classified for the outbox (429, 5xx and network are the
only retries; `idempotency_error` is held), live mode read from the key prefix (`sk_live_`/`rk_live_`), and field
access that works on both invoice shapes (`parent.subscription_details` and the older `subscription`). The base URL is
injectable: tests run against the in-memory fake in `tests/stripe_fake/fake_stripe.ts`, which refuses live keys and
models Stripe's idempotency (same key and body replays, another body is an `idempotency_error`). No test reaches
api.stripe.com.

**Every POST carries `Idempotency-Key`**, built as in §8.1 (at most 255 characters, no personal data). A key is reused only to retry the identical request.
Stripe returns the first result for a repeated key with the same parameters, errors if the parameters differ, and may
forget keys after 24 hours.

### 16.3 What changed from the Razorpay design

| Before (Razorpay, India) | Now (Stripe, US LLC) |
|---|---|
| No USD off-session charge for a variable amount; auto-reload and pay as you go blocked (D-54) | off-session PaymentIntents and invoice items: both automatic |
| A cancel couldn't be undone, so it was kept local until 6 hours before the charge | `cancel_at_period_end` is reversible until the period ends; the owner's cancel is sent at once |
| Plan changes only on international cards, Razorpay's proration | `pending_if_incomplete` applies an upgrade only when its prorated invoice is paid |
| Payouts in INR at the payment-time exchange rate | payouts in USD to the LLC's bank account |
| Refund idempotency through a refund-only header | one `Idempotency-Key` header on every POST |

### 16.4 Signatures

| What | How |
|---|---|
| Webhook | `Stripe-Signature: t=<unix>,v1=<hex>[,…]`; HMAC-SHA256(endpoint secret, `<t>.<raw body>`); compare in constant time with **every** `v1`; reject if `t` is more than 5 minutes from now; ignore other entries (`v0` and debug metadata are never trusted). Already built this way in `billing-webhook/logic.ts` (`verifySignature`). |
| Return from Checkout | not trusted: Stripe.js's confirm result and the session id on the `return_url` are only used to show "processing" and to make the server look again |
| De-duplication | the event `id`, unique in the inbox; `created` is not used for ordering |

### 16.5 Webhook events we subscribe to

| Event | We do |
|---|---|
| `checkout.session.completed` | link the Stripe customer and subscription to the business (our stored session id) |
| `customer.subscription.created`, `.updated` | state only (trialing, active, past_due, cancel at period end); a status alone grants nothing |
| `customer.subscription.trial_will_end` | our trial reminder (§6.2) |
| `customer.subscription.deleted` | `cancelled` at period end, or a trial cancel |
| `customer.subscription.pending_update_expired` | Stripe dropped an unpaid pending upgrade: the confirmed plan change fails, the plan stays (§6.6) |
| `customer.updated` | a new `invoice_settings.default_payment_method` on our customer (Stripe's card page) is made the subscription's default card through the outbox (§6.11, review 27 Nov 2026) |
| `invoice.created` | add pay as you go to the renewal draft, then 200 quickly (§6.9) |
| `invoice.paid` | binding check (§6.0a), then by the invoice's `billing_reason`: `subscription_create` → first period and buckets (§6.1, §6.2); `subscription_cycle` → renewal: new period, monthly reset, rollover (§6.3), except a renewal that carries our early-bill credit line (bound to its `prepaid_bills` row, A7.2): it grants only when that early bill is verified paid, otherwise nothing, even though Stripe marks the $0 invoice paid; `subscription_update` → the paid upgrade: new plan version and the prorated extra allowance for the **current** period, no reset (§6.6); `manual` → an invoice we created, matched by our stored invoice id: the final pay-as-you-go invoice (§6.9), or the **early bill** (A7.2), bound to its `prepaid_bills` row and amount, which opens the new plan period at once when the renewal has already passed (otherwise the renewal's `invoice.finalized` opens it). Any other reason is quarantined; then the Paid email (§6.11; "Paid in advance" for the early bill, `docs/BILLING_EMAILS.md` C9), **except** for a $0 `subscription_cycle` invoice carrying our early-bill credit line: no Paid email (C3) for it, whether the early bill is paid or not (A7.2, `NN-11`) |
| `invoice.voided`, `invoice.deleted` | find, **from our own records**, every billing row (main, pending, late, re-bill) and every credit line attached to that invoice id; lock their periods in ascending period id, then in one transaction: each billing row `attached` → `held` with one alert and finance task, each claimed credit line back to open (§6.9). `invoice.voided`: the invoice is fetched first and nothing is done if it was paid. `invoice.deleted`: no fetch (Stripe deletes only drafts, and a deleted invoice may not be retrievable). It acts only if **our** `invoices` row for that id is still `draft`: we record `invoice.created` (draft) and every later status from `invoice.finalized`, `invoice.paid` and `invoice.voided`, and the event's own payload must also say `status: draft`. If our row says finalised or paid, or we have no row, nothing is changed: the event is held with an alert for a person. To be confirmed in the Stripe sandbox with the pinned API version before this goes live. `invoice.voided` for an invoice already emailed also sends the Invoice cancelled email (§6.11) |
| `invoice.finalized` | invoice email (§6.11), except a $0 renewal covered by our early-bill credit, whether that early bill is paid or not (no C1); a `subscription_cycle` invoice that carries our credit line, bound to its `prepaid_bills` row, opens the new plan period when the early bill is paid (A7.2) |
| `invoice.payment_failed`, `invoice.payment_action_required` | `past_due`, notice + email; link to confirm on Stripe's page |
| `payment_intent.succeeded`, `payment_intent.payment_failed` | packs and auto-reload (§6.4) |
| `refund.created`, `refund.updated`, `refund.failed`, `charge.refunded` | §6.7 |
| `charge.dispute.created`, `.updated`, `.closed`, `.funds_withdrawn`, `.funds_reinstated` | §6.8 |

Unknown events are acknowledged and ignored. Stripe doesn't guarantee order, so an event for an object we haven't seen
yet is kept and applied when its parent arrives, fetching the object from the API when needed.

### 16.6 Settings we choose (Stripe Dashboard)

| Setting | Value | Why |
|---|---|---|
| Smart Retries for **subscription** invoices (Billing > Revenue recovery > Retries) | custom schedule: days 2, 3 and 4 after the due date | `REQ-BIL-33` |
| Retries for **one-time** invoices (Settings > Billing > Invoices > Advanced invoicing features, a separate setting) | on, the same days 2, 3 and 4 | the final pay-as-you-go invoices after a cancel (§6.9) are one-time invoices; *prove* in the sandbox that a declined one is retried |
| After all retries fail | leave the subscription past due | the payment stop decides service (A8) |
| Owner-paid (`send_invoice`) invoices past their due date (5 Dec 2026, D-136) | leave the subscription past due; **never cancel** it and never mark the invoice uncollectible | the payment stop decides service; cancelling is a person's decision |
| Past-due resolution | the most recent invoice | §6.3 |
| Trial ending events | 2 days before the end (day 3) | our reminders |
| Upcoming renewal events (`invoice.upcoming`) | not used for notices: the renewal notices (3 days before every renewal, also 7 days before yearly) are scheduled by our worker from our own subscription rows (§6.11) | — |
| Customer emails | Stripe's invoice, receipt and failed-payment emails **off**: Zella Voice sends every invoice, receipt and payment notice itself (§6.11) | *prove* in the sandbox that Stripe sends none |
| Customer Portal | card update only (no plan changes or cancel there) | plan changes go through our checks |
| Payment methods | cards, from any country (owner, 27 Nov 2026) | prices in USD; no card country restriction; Stripe's international card and conversion fees apply (§6.1, to confirm) |
| Radar rules | **owner action**: review | no rule should block or review cards by country, to match the any country decision |
| Checkout branding (Settings, Branding) | not needed for card entry since `ui_mode: custom`: the card fields take a style object and the Address Element takes the Appearance API, both from the current look's tokens, so Stripe's fields follow each person's Zella Voice look | the account's branding still applies to Stripe's hosted pages (Customer Portal, hosted invoice page) |
| Separate sandbox and live webhook endpoints | sandbox → staging, live → production; each endpoint pinned to the same API version as our requests | a sandbox event can never grant in live (§6.0a: `livemode` and account checked); payload shapes stay what we tested |

### 16.7 The owner's account checklist (needs the owner; nothing here is done by Claude)

**Apply order (review 5):** the migrations first (`zella_billing_email_fixes.sql` on its prerequisites, then
`zella_stripe_embedded_checkout.sql`, then `zella_stripe_owner_pay.sql`, which builds on email_fixes' invoice email
trigger; then `zella_rollover_minutes_cap.sql` and `zella_pack_90_days.sql`, which builds on owner-pay's
`zella_stripe_on_payment_intent_succeeded`; each refuses to run before the one it builds on, owner decisions 4 Dec 2026,
steps and the shared chain lock in `docs/admin/DEPLOY_ORDER.md`), then the `billing-api` edge function, then the web app. billing-api refuses a checkout
(`PAYMENTS_MISCONFIGURED`, urgent alert `billing_migration_missing`) while the checkout migration isn't applied, so no
session is ever made that the database can't use.

1. Stripe account in the name of the **Wyoming LLC**: EIN, the owner's identity, the business address, a **US bank
   account** for USD payouts. Stripe verifies these before live payouts.
2. Billing on; the settings in §16.6.
3. A sandbox restricted key (only the permissions the worker needs) and a sandbox webhook signing secret, saved by the
   owner as edge function secrets on **staging only** (never pasted in chat, code or docs, `NN-2`).
4. A sandbox webhook endpoint pointing at the staging `billing-webhook`, with the events in §16.5.
5. After the sandbox proofs (§16.8) and the owner's approval: live keys, live webhook, one pilot business (§14).

**Going live, once the lane F work is applied and deployed (each step needs the owner's approval).** The flows of
lane F (Checkout, renewals, packs, refunds, cancel, invoices, disputes, billing emails, reconcile, plan changes) are
built and switched off. Still not built, and not covered by these steps: pay as you go charging (§6.9), switching
between monthly and yearly, and the owner screens listed as not built in this document.

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:56bd2f809f4c076e236a3bd9fcdd2657b71332911297aff75fe096ec2da02943 -->

First, before setting `STRIPE_WEBHOOK_SECRET` in either environment, verify that its deployed `billing-webhook` is
the step 4 rebuild and its tests pass; record the deployed version and date from Supabase. Complete steps 1–3 below
on staging with sandbox keys, then run the §16.8 sandbox proofs on staging. Only after the proofs pass and the owner
approves, follow the same steps in production, including setting any live key.

<!-- /coderabbit-ai-generated:v1 -->

1. **Secrets and price IDs.** In Supabase, Edge Functions, Secrets: `STRIPE_SECRET_KEY` (the restricted key of §9;
   `rk_test_` on staging, `rk_live_` in production) and `STRIPE_WEBHOOK_SECRET` (the endpoint's signing secret from
   step 2). Also `STRIPE_PUBLISHABLE_KEY` (not a secret: Stripe.js uses it in the owner's browser; `pk_test_` on
   staging, `pk_live_` in production). It must be in the same mode as the secret key: otherwise the Pay step stays
   closed and an urgent `stripe_key_mode_mismatch` alert is raised. Plan prices need no IDs: the worker creates a Stripe Product per business and a Price per plan version.
   Pack prices come from `billing_pack_catalog` and need no IDs either; `STRIPE_API_BASE` stays unset (tests only).
2. **The webhook.** In Stripe, Developers, Webhooks: add an endpoint at
   `https://<project>.supabase.co/functions/v1/billing-webhook`, pinned to the API version in
   `_shared/stripe.ts` (`STRIPE_API_VERSION`), with the events of §16.5. Copy its signing secret into step 1.
3. **The switch.** In the SQL editor: `select public.zella_payments_switch(true,
   'https://<project>.supabase.co/functions/v1/billing-worker');`. It sets `payments_live`, saves the worker's
   address and turns the `zella_billing_worker` job on. `select public.zella_payments_switch(false);` turns it all
   off again; stored events wait and nothing is lost.

**Defaults chosen pending owner decision (20 Nov 2026).** Where the review found a product choice, the most
conservative default that matches production today was built (money never moves twice, nothing is charged or refunded
automatically that wasn't before, the code refuses rather than guesses). The owner decides each before go live:
1. A downgrade already scheduled at Stripe stays; no other plan change starts until it takes effect (Stripe bills its
   lower Price) or a person cancels it (`zella_admin_plan_change_cancel`: Stripe releases the schedule first)
   (`DOWNGRADE_SCHEDULED`). Both are never applied.
2. Missed events are read from a stored watermark (the last complete scan, less an hour); it moves only when a scan
   read every page. A scan cut short raises an alert; a longer backfill is a separate, manual step a person approves.
3. A pack can't be used while its refund is pending: its units are held at approval and freed if the refund fails.
4. A Checkout session that expires is not paid: the owner starts again and nothing is charged automatically. A session
   for a plan that changed while it was open is expired at Stripe before a new one opens.
5. An owner who finished onboarding step 6 while payments were off is not blocked afterwards: switching payments on
   flags each such business for the owner (alert `onboarding_unpaid_before_live`) and changes no access.

### 16.8 Sandbox proofs before each flow ships

**None of these flows or tests exist yet**; they are built in step 4, which needs the owner's approval. Each flow
ships only with database tests in the isolated test database for its state rules **and** the sandbox proof below.
For cancellation the database tests are: cancel then continue then cancel (latest choice wins, versions increase);
two clicks while the worker holds the lock (the worker sends the latest value); a lost reply retried with the same
key; a mismatch found by reconciliation resent with a new key; a scheduled cancel on a disputed subscription (the
dispute suspension is kept, the cancel still takes effect at period end); the final pay-as-you-go invoice after
`customer.subscription.deleted`. (The Razorpay-era cut-off and late-cancel tests no longer apply: Stripe's
`cancel_at_period_end` is reversible until the period ends.)

| Flow | Prove in a Stripe sandbox |
|---|---|
| First payment | Checkout in USD with a 3-D Secure test card; `invoice.paid` carries the invoice and PaymentIntent; binding check passes |
| Pay now and Update card (27 Nov 2026) | a finalised invoice's `confirmation_secret` comes back with `expand[]=confirmation_secret` on the pinned version and its intent is confirmed with `confirmCardPayment` and the card fields' PaymentMethod (3D Secure in Stripe's frame); `invoice.paid` follows; the portal's `payment_method_update` flow sets the customer's default card, whether it also sets the subscription's `default_payment_method` (if not, our `customer.updated` follow up does), and whether a past due invoice is retried at once after it; a pack's `authentication_required` intent confirmed by the owner is granted by `payment_intent.succeeded`; `card.issuer` is absent or present |
| Card problems (27 Nov 2026) | the Element `change` events carry Stripe's inline errors; `confirmCardPayment` and Checkout's `confirm` return `type: card_error` with `decline_code` `generic_decline`, `insufficient_funds`, `lost_card`, `stolen_card`, `incorrect_cvc` for Stripe's test cards; a failed or closed 3D Secure check returns `payment_intent_authentication_failure`; a held authorization or a slow bank leaves the intent `processing` or `requires_capture`, and our server confirms from the events |
| Add ons in the first payment (27 Nov 2026) | a `ui_mode: custom` subscription session accepts one time Prices beside the plan Price and charges them on the first invoice only; the first invoice's lines carry each one time Price with quantity 1 at its amount (our binding check reads them); expiring a session for a changed selection, then a new one for the same customer; the session's `metadata.addons` comes back on `checkout.session.completed` |
| Card entry in our page (27 Nov 2026) | the pinned version accepts `ui_mode: custom` with `return_url`; retrieving the session returns its `client_secret`; Stripe.js `clover` `initCheckout` accepts it, and `loadActions().confirm({ paymentMethod, billingAddress })` accepts a PaymentMethod made by the split card fields (if not, report: the fallback is the first invoice's PaymentIntent, owner's go ahead); `createPaymentMethod` returns brand, last 4 and expiry and charges nothing; the Address Element in `mode: billing` prefills, changes format by country (United States, Canada) and its value arrives as the PaymentMethod's `billing_details`; whether its autocomplete calls any host beyond Stripe's (the CSP must allow it, and the privacy notes name it); a card issued outside the United States pays in USD and the fee Stripe shows; 3D Secure completes in Stripe's frame; the saved card's brand and last 4 come back with `expand[]=subscription.default_payment_method`; the report only CSP logs nothing for the Pay step; a test publishable key with a live secret key keeps the step closed |
| Trial | `trial_end` 5 days ahead; no plan charge at the start; setup-fee timing; first charge at `trial_end` (test clock) |
| Failed renewal | declining test card → `past_due`; retries on days 2, 3 and 4 (test clock); card update in the Customer Portal pays the open invoice |
| Pay as you go | invoice item added on `invoice.created` appears on the renewal invoice; a late item goes on the next one |
| Auto-reload | off-session PaymentIntent succeeds; `authentication_required` test card leads to the confirm link; a double threshold crossing makes one purchase |
| Upgrade | `pending_if_incomplete` applies the new Price only after payment; a failed payment leaves the plan unchanged; quote equals the preview |
| Cancel | `cancel_at_period_end` true then false keeps the subscription; true at period end sends `customer.subscription.deleted`; a fast cancel-continue-cancel sequence ends in the owner's last choice; the `main` invoice is finalised and paid at once; several late usage events before the close all land on one `late` invoice made at the close; usage after the close is counted but billed nowhere; a declined card on a final invoice follows the retries, then a finance task |
| Refund | partial refund with an Idempotency-Key; a resend returns the same refund |
| Webhooks | forged or stale signature rejected; duplicate and out-of-order events have no second effect |

### 16.9 Pages read (Stripe documentation, 13 Nov 2026)

Billing: subscriptions overview, subscription webhooks, trials, change price, prorations, pending updates, cancel,
billing cycle, collection method, subscription invoices, invoices overview, revenue recovery and Smart Retries,
usage-based (legacy). Payments: save and reuse a payment method (off-session), creating PaymentIntents, 3-D Secure.
Webhooks: receive events, signatures. API: idempotent requests, create and update subscription, create invoice item.
Refunds, disputes, Stripe Tax for subscriptions, go-live checklist. All under `docs.stripe.com`. The earlier Razorpay
reading (also 13 Nov 2026) is kept in `docs/MEMORY.md` as a lesson.

### 16.10 Card entry in our page: what was read (27 Nov 2026)

`docs.stripe.com` could not be reached from the build session (the host was outside its network allowlist), so the
pages themselves were not opened. What was read instead, on 27 Nov 2026:

| Source | What it says that we rely on |
|---|---|
| Stripe's Node SDK `stripe@19.0.0` (pinned to `2025-09-30.clover`, our version), `types/Checkout/SessionsResource.d.ts` and `Sessions.d.ts`: Stripe's API reference text for Checkout Sessions | `ui_mode` is `hosted`, `embedded` or `custom`; `return_url` "is required if `ui_mode` is `embedded` or `custom` and redirect-based payment methods are enabled"; `cancel_url` and `success_url` are "not allowed if ui_mode is `embedded`"; `redirect_on_completion` is `always` (default), `if_required` or `never`; `client_secret` "for `ui_mode: embedded` ... is to be used when initializing Stripe.js embedded checkout"; `branding_settings` (background and button colour, border style, font family, display name, icon or logo) |
| The latest `stripe@23.2.0` (`2026-11-18.endive`) and its changelog | from API version `2026-03-25.dahlia` the values are `hosted_page`, `embedded_page`, `elements`, `form`: **when the pinned version is raised, `custom` must become `elements`** (the newer types: "For `ui_mode: elements`, use the client secret with initCheckout"; `embedded` became `embedded_page`) |
| `@stripe/stripe-js@8.11.0` (release train `clover`) types and README | Stripe.js URL `https://js.stripe.com/clover/stripe.js`; `stripe.initEmbeddedCheckout({ fetchClientSecret, onComplete })` returns a Promise of an instance with `mount`, `unmount` and `destroy`, one instance at a time; **no appearance option** (only the client secret and callbacks); README: "To be PCI compliant, you must load Stripe.js directly from https://js.stripe.com. You cannot include it in a bundle or host it yourself." |
| `stripe@19.0.0` `types/Invoices.d.ts` | `confirmation_secret`: "Currently, this contains the client_secret of the PaymentIntent that Stripe creates during invoice finalization" (the Pay now design above) |
| Search excerpts of Stripe's integration security guide (`docs.stripe.com/security/guide`) | CSP for Stripe.js: `script-src` and `frame-src` `https://js.stripe.com` and `https://*.js.stripe.com`, `frame-src https://hooks.stripe.com` (3D Secure and redirects), `connect-src https://api.stripe.com`; for Checkout: `https://checkout.stripe.com` in `frame-src` and `connect-src` (also `script-src`, and `img-src https://*.stripe.com`, which our page itself doesn't load). A third party note (report-uri.com) says Stripe now asks merchants to attest to a CSP, in line with PCI DSS v4's SAQ A eligibility about script attacks on the payment page |
| Search excerpts of Stripe's PCI compliance FAQ (`support.stripe.com/questions/pci-compliance-faq`), its PCI guide (`stripe.com/guides/pci-compliance`) and security page | "Using Stripe Elements, Checkout, or a mobile SDK qualifies you for SAQ A"; Checkout and Elements host the card inputs "within an iframe served from Stripe's domain (not yours)"; Stripe helps complete the questionnaire in the Dashboard; "you remain responsible for your own environment" (our page, its scripts and its CSP) |

Read the same day for paying from inside the CRM (owner, 27 Nov 2026):

| Source | What it says that we rely on |
|---|---|
| `stripe@19.0.0` `types/BillingPortal/SessionsResource.d.ts` | `flow_data.type` can be `payment_method_update` (with `after_completion`), so the portal can open straight on the card update |
| `stripe@19.0.0` `types/PaymentMethods.d.ts`, `types/Charges.d.ts` | `card.issuer`: "The name of the card's issuing bank. (For internal use only and not typically available in standard API requests.)", on the PaymentMethod's card and the Charge's `payment_method_details.card` |
| `@stripe/stripe-js@8.11.0` types | `stripe.elements({ appearance })` with `appearance.theme` and `variables` (colour, font, radius): what the Address Element uses to follow the look; the split card fields take a `style` object. (An earlier reading here was for the Payment Element and Embedded Checkout, which this design no longer uses.) |

Read the same day for the live fill and the billing address (owner, 27 Nov 2026):

| Source | What it says that we rely on |
|---|---|
| `stripe@19.0.0` `types/Checkout/SessionsResource.d.ts` | `ui_mode: custom` exists on the pinned version (`hosted`, `embedded`, `custom`); `return_url` is required with it when redirect based methods are on; `redirect_on_completion` applies to `embedded` only |
| `@stripe/stripe-js@8.11.0` `checkout.d.ts` | `stripe.initCheckout({ clientSecret })` for a `custom` session; `loadActions()` then `actions.confirm({ returnUrl, redirect, paymentMethod, billingAddress })`; `billingAddress` is `{ name, address: { country, line1, line2, city, state, postal_code } }`; the Checkout instance creates the Payment Element (no split card fields of its own) |
| `@stripe/stripe-js@8.11.0` `stripe.d.ts`, `elements/card-number.d.ts` | `createConfirmationToken({ elements, params })` **exists**, but takes an Elements group built for the Payment Element, whose `change` event carries no card brand; the split card fields' `change` event carries `brand`, `empty`, `complete`, with `focus` and `blur`; `createPaymentMethod({ type: "card", card, billing_details })` returns the PaymentMethod (brand, last 4, expiry) without charging. So the live fill uses the split fields and `createPaymentMethod`, and that PaymentMethod pays |
| `@stripe/stripe-js@8.11.0` `elements/address.d.ts` | `elements.create("address", { mode: "billing", display: { name: "full" }, autocomplete: { mode: "automatic" }, defaultValues })`; `allowedCountries` is optional (left out: any country); the `change` event gives `{ name, address }` and `complete` |
| Card network marks | no licensed source for Visa, Mastercard, American Express or Discover artwork was available to the build session (icon packages under MIT carry no trademark licence), so the card shows the brand as plain text, as Stripe names it |

**Go live gate (owner decision, 27 Nov 2026):** the enforcing CSP on the payment pages (§14). **To confirm on the live pages before go live** (needs the network or the owner): the SAQ A wording for Elements on
the security guide's "Validating PCI compliance" section; the exact CSP list for Elements and the Address Element
(including any autocomplete host); that retrieving a `custom` session returns its `client_secret` (§16.8); Stripe's
current international card and currency conversion fees; and whether our report only CSP must be enforcing for the
SAQ A attestation (owner decision; today it is report only).
