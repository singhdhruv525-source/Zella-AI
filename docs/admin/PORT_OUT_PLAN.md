# Port-out plan: a business moves its number to another phone company

Status: **plan for the owner's approval.** Nothing here is built or applied. Written 5 Dec 2026 from `origin/main`
(`e4430847`), read only. No production system, live switch, provider or Supabase tool was touched, and no call, text
or email was made (`NN-3`, `NN-4`, `AGT-2`).

Rules that shape it: `NN-1`, `NN-3`, `NN-6`, `NN-10`, `NN-11`, `ARC-1` to `ARC-9`, `TEN-1` to `TEN-13`, `SEC-5` to
`SEC-18`, `DB-1` to `DB-15`, `BIL-6`, `COM-10`, `COM-11`, `UX-1` to `UX-24`, `DEC-2`.

---

## 1. Short answer for the owner

**Port-out is promised but not built.** REQ-BIL-50 and the draft Terms (`legal-drafts/..._Terms_and_Conditions_DRAFT.md`
12.8) both say a business can port its numbers out at no charge, and that Zella Voice numbers are released 30 days
after cancellation unless ported out. Nothing in the repository does either.

What I checked, and what I found:

| Claim | Confirmed? | Evidence |
|---|---|---|
| No request form for port-out | **Confirmed** | No table, function, edge action or screen mentions port-out. The only hits are the price list row `number_porting` ("Keep your existing number", $0, `sql/zella_pricing_v11.sql:400`) and the add-on table. |
| No PIN or account details step | **Confirmed** | Nothing stores, shows or sets a port-out PIN. No Telnyx porting API call exists (`owner-provision-business/providers.ts` buys and releases only). |
| No status tracking | **Confirmed** | There is no Telnyx webhook receiver at all today. Inbound texts are not wired to Telnyx yet either (`sql/zella_texting_inbound.sql` header). |
| No hold that stops the 30-day release while a port is in progress | **Confirmed, and it is worse:** the 30-day release itself is not built | `zella_cancel_due_batch` (`sql/zella_cancellations_job.sql`) turns off the receptionist and automations and cancels the subscription. It never touches a number. Nothing releases a cancelled business's numbers at Telnyx, after 30 days or ever. A release today is a person's manual step (`zella_admin_number_release` deletes the row only; `number_orders` kind `release` needs two owners). |
| Number moves between two Zella Voice businesses are built, not applied | **Confirmed** | `sql/zella_number_moves.sql` is not in `sql/MANIFEST`. It needs `sql/zella_platform_approvers.sql` first (also not applied). |
| "Stop a number move" is in draft PR #275 | **Confirmed** | #275 (`claude/number-move-stop`), draft, based on #272. Owners and admins of the losing business stop an open move; new consent is needed after a stop (D-93). |

Two more facts the plan depends on:

- **Draft PR #266** (released numbers go to another business only through a move, D-89) records released numbers in
  `released_phone_numbers`. A number removed together with its whole business is not recorded.
- **A closed location's numbers are already held 30 days** (`location_number_holds`, `sql/zella_location_lifecycle.sql`,
  not applied). Its "release" choice is only recorded; a person releases it at Telnyx by hand.

Consequences today, before this plan is built:

1. A business that asks to leave with its number has no way to do it in the product. A Zella Voice person would have to
   work in the Telnyx portal by hand, with no record in our database.
2. Telnyx creates a port-out order on our account whenever another carrier asks, and **approves it automatically if
   we do not answer** (section 3). So port-outs can already happen with no one at Zella Voice seeing them. The number
   then disappears from routing with no record, and the business's receptionist stops getting calls.
3. A cancelled business's numbers stay on our Telnyx account and keep costing money, with nothing to release them.

---

## 2. What porting out means for us

Porting is always started by the **gaining** carrier (the business's new phone company), never by us. The business
gives its new company the details of its account with us. The new company sends the request to Telnyx. Telnyx asks
us, as the account holder, to approve or reject.

So "port-out in Zella Voice" is four jobs:

1. **Give the business what its new company needs**: the account number, the port-out PIN for that number, and the
   name and address on the account.
2. **Protect the business from theft**: a per-number PIN, and fast notice to the business when a request arrives.
3. **Answer Telnyx in time**: approve real requests quickly; reject only for a valid reason.
4. **Clean up after**: the number leaves routing, billing, texting registration and the receptionist, and the
   30-day release never fires on a number that is leaving.

**Only Zella Voice numbers can be ported out from us.** A business that forwards its own number to us (REQ-LC-10 (b))
keeps that number with its own carrier. To leave, it only turns forwarding off. The plan must say so in the owner
screen, because that business has nothing to port.

---

## 3. What Telnyx's public docs say (read as data, to confirm)

The session's network could not open `developers.telnyx.com` or `telnyx.com` directly. What follows comes from search
results quoting those pages (the port-out quickstart, port-out notifications, port-out PIN release note, support
article "Port Out Tracking", "Number Porting Rules and Guidelines"). **Every item must be confirmed against the live
Telnyx docs before PR 3 is written.** To let a later session read them, the owner adds `developers.telnyx.com` and
`telnyx.com` to the environment's allowed hosts.

| Topic | What the docs say |
|---|---|
| How a request reaches us | When another carrier asks, Telnyx **creates a port-out order on our account automatically**. |
| Time to answer | Telnyx asks for an answer within **24 to 48 hours**. |
| No answer | **The port is approved automatically** and goes ahead on the requested FOC date (Firm Order Commitment, the planned port date). |
| Approve | `PATCH /v2/portouts/{id}/authorized`. Status `authorized`: the number ports on the FOC date. |
| Reject | First `GET /v2/portouts/rejections/{portout_id}` for the codes allowed on that order, then `PATCH /v2/portouts/{id}/rejected-pending` with a `rejection_code` and a reason. Status `rejected-pending` means Telnyx's porting team is checking the reason. Code 1001 "Other" needs written words. Codes differ per order. Standardized codes since Oct 2025. |
| Statuses seen | `pending`, `authorized`, `rejected-pending`, `rejected`, plus ported and cancelled in examples. The full list is to confirm. |
| List orders | `GET /v2/portouts` with `filter[status]=pending`. Port-out events can be listed and republished (`/v2/portouts/events`). |
| Notices | Status changes and new comments arrive by **email or webhook**. Example event: `portout.status_changed`; FOC date changes are sent too. Set up under Port Out Notifications in the portal; a setting applies to every order. |
| PIN | **Port-out PIN protection**: a default PIN for the whole account, or **a PIN per number**. US on-net numbers only. The port-out event carries the PIN the gaining carrier tried. |
| After the FOC date | The gaining carrier has about **10 days of grace** to complete the port after the FOC date. |
| To confirm, not found | Whether per-number PINs can be set through the API (or only in the portal); how webhooks are signed (header names and key); whether a wrong PIN is rejected by Telnyx itself or left to us; the exact name and address Telnyx holds for our numbers; whether a per-number account number exists. |

**The single most important fact:** silence means approval. Every design choice below follows from it.

**Security fact that follows:** our Telnyx account holds every business's numbers. A **single account-wide PIN would
let any business that learned it port another business's number** (`NN-1`). So PINs must be **per number**, and the
account default PIN, if Telnyx requires one, is known only to Zella Voice and never shown to a business.

---

## 4. The flow

### 4.1 Who starts it

The business owner starts it in the app or on the web (recommended), and the Zella Voice team can start it for the
owner from the admin, for example when the owner cannot sign in, after a support request and an identity check. The
real start is always the new carrier's request; our "start" only gets the business ready.

Porting out is the business's right. **Nothing in our flow may block or slow a real request.** We never ask why
they are leaving before giving the details. A "Tell us why (optional)" box may come after.

### 4.2 Steps the business owner sees

Settings, Phone system, Phone numbers, then the number, then **Move this number to another phone company**.

1. **Before you start.** Plain checks from the database, shown only when true:
   - "Your main line forwards to this number. Turn off forwarding at your phone company first, or your callers will
     not reach anyone after the move."
   - "This is your only Zella Voice number. After it moves, your AI receptionist has no number and will stop answering."
   - "Texts to your customers come from this number. After it moves, texts from Zella Voice stop until you have another
     number." (or "move to your other number", when there is one)
   - "A move of this number to another Zella Voice business is open. Starting a port-out stops that move."
   - "Your Zella Voice account is not affected. Porting out doesn't cancel your plan. To cancel, use Billing."
2. **Get your details.** Owner role only (`TEN-9`), a fresh two step sign in (within the last 5 minutes), and a
   second confirmation ("Type the last 4 digits of the number", `SEC-18`). The page then shows:
   - the account number;
   - the port-out PIN for this number (shown once; see section 5);
   - the name and service address on the account, as Telnyx holds them;
   - the number itself.
   A "Copy" button for each, and "Download as a PDF" for the new company (a `/documents` link, never an attachment).
3. **Waiting for your new phone company.** "Give these details to your new phone company. They send the request.
   Most moves take a few days to two weeks."
4. **Request received.** "Your new phone company asked to move (555) 555-0100 on <date>. Planned move date: <FOC date,
   business time zone>." Button: **This wasn't me** (section 5.4).
5. **Approved.** "We approved the move. It happens on <date>. Your AI receptionist keeps answering on this number
   until then."
6. **Moved.** "(555) 555-0100 moved to your new phone company on <date>. It no longer reaches Zella Voice."
7. **Not moved.** The reason in plain words and what to do: "The PIN didn't match. Get a new PIN and give it to your new
   company." Rejections never say "failed" without the reason (`UX-10`).

Every state is a word plus a color, never color alone (`UX-14`). A failed load is never shown as "no port-out"
(`UX-1`).

### 4.3 States (one row per port-out, in the database)

```mermaid
stateDiagram-v2
  [*] --> preparing: owner or admin asks for details
  [*] --> received: carrier request arrives with no prior step
  preparing --> received: carrier request arrives
  preparing --> withdrawn: owner withdraws, or 90 days pass
  received --> checking: checks run, business told at once
  checking --> authorizing: checks pass, or the answer window is ending
  checking --> rejecting: valid reason, second person agrees
  authorizing --> authorized: Telnyx confirms
  authorizing --> unknown: answer lost
  rejecting --> rejected_pending: Telnyx confirms
  rejecting --> unknown: answer lost
  unknown --> authorized: reconciled
  unknown --> rejected_pending: reconciled
  unknown --> checking: reconciled as not sent
  rejected_pending --> rejected: Telnyx agrees
  rejected_pending --> authorized: Telnyx overrules
  received --> auto_approved: Telnyx approved on silence
  checking --> auto_approved: Telnyx approved on silence
  authorized --> completed: number ported
  auto_approved --> completed: number ported
  authorized --> carrier_cancelled: new carrier cancels
  received --> carrier_cancelled: new carrier cancels
  rejected --> [*]
  completed --> [*]
  withdrawn --> [*]
  carrier_cancelled --> [*]
```

- `auto_approved` is its own state so reports never say "we approved" when Telnyx did (`NN-11`).
- `unknown` follows `ARC-4`: a lost answer is reconciled with `GET /v2/portouts/{id}` before any retry. It is never
  sent twice blind.
- The FOC date is a field, updated on every FOC event, not a state.

### 4.4 How fast a business can leave

| Step | Who | Our target |
|---|---|---|
| Get the details | business owner, any hour | at once, in the app |
| New carrier sends the request | new carrier | their timing |
| We answer Telnyx | Zella Voice | **within 4 business hours**, and always before Telnyx's window ends |
| Port date | carriers | the FOC date the new carrier asked for |

We never use the full 24 to 48 hours to delay. The default answer is **approve**. Silence is a failure on our side,
not a strategy: an `auto_approved` port raises an alert so we learn we were slow.

---

## 5. Account security (against number theft)

Port-out fraud is how criminals steal a phone number to take over accounts that send codes by text. For a business,
losing its number means losing its customers' calls.

### 5.1 The PIN

- **One PIN per number**, set at Telnyx on that number only (section 3). Never one PIN for a business with several
  numbers, and never the account default.
- **Made by the server**, 8 random digits (to confirm Telnyx's length rule), from a secure random source.
- **Shown once.** The owner sees it on screen right after it is made. After that it can't be shown again, by anyone,
  including Zella Voice staff. Losing it means **Get a new PIN**, which replaces it at Telnyx.
- **Stored nowhere readable.** The database keeps only a salted hash, the last change time and who changed it, so we
  can tell whether a request used the current PIN without holding the PIN (`NN-2`, `SEC-1`). If Telnyx tells us the
  attempted PIN, we compare hashes; Telnyx's own check is the main gate.
- **Set before it is shown.** The PIN is shown only after Telnyx confirms it was set. While `port_out_live` is off, a
  Zella Voice person sets it in the Telnyx portal by hand, records "set" in the admin, and only then the owner can view
  it once (a dry run never shows a PIN that doesn't work, `NN-11`).

### 5.2 Who can see or reset the PIN

| Who | Get or reset a PIN | See the PIN later |
|---|---|---|
| Business owner | yes: fresh two step sign in, plus typing the last 4 digits | no (shown once) |
| Business admin, manager, staff, viewer | no | no |
| Zella Voice staff | reset only, for an owner who can't sign in: a support ticket, the owner's identity checked again (the REQ-LC-21 check), a second Zella Voice person approves, and the new PIN goes **only to the owner's verified email** as a one-time link, never to the staff member's screen | never |

Every PIN set, reset, view and failed attempt writes an audit row with who, which business and number, and when,
never the PIN itself (`DB-13`). Every reset sends the owners an always-sent email (section 8).

### 5.3 Second confirmation (`SEC-18`)

Getting a PIN, getting a new PIN, withdrawing, and any rejection are sensitive actions. Each needs a second
confirmation and leaves an audit record. A rejection by Zella Voice also needs **a second Zella Voice person**,
never the one who proposed it, because a wrong rejection blocks a customer's right to leave.

### 5.4 "This wasn't me"

When Telnyx's request arrives, the owners and admins get an email and an in-app alert **at once**, any hour (an account
and security notice, always sent). If the business did not ask for any details first (`received` with no `preparing`
step), the notice is marked **unexpected** and says so.

**This wasn't me** (owners and admins of that business) raises an urgent platform alert and moves the port to
`checking` with a fraud flag. A Zella Voice person then calls the owner on the number on file (not the number being
ported), and with a second person's agreement rejects with Telnyx's fraud or "not authorized" code before the window
ends. Without a press of the button, we approve.

### 5.5 What else we check before approving (server, never the screen)

1. The number is ours and belongs to an active or recently cancelled business (`TEN-3`: the business is read from
   the number, never from the request).
2. Telnyx reports the PIN as matched (or our hash matches the attempted one).
3. No "This wasn't me" is open.
4. The number is not already ported, released or in another open port.

A failed check is a reason to look, not to refuse automatically. Only a valid Telnyx rejection code, a written reason
and a second person make a rejection.

---

## 6. How it fits with existing work

### 6.1 Cancellation

- Porting out does **not** cancel a plan, and cancelling does **not** port a number (two separate choices). The owner
  screen links each to the other.
- The **Cancel** flow (REQ-BIL-44) adds one line: "Want to keep your Zella Voice number? Move it to another phone
  company before <release date>." E3 (cancellation confirmed) and E5 (subscription ended) carry the same line.
- After the plan ends, the owner keeps access to **Export** and **Move your number** for the 30 days (REQ-BIL-49
  already keeps export open). Nothing else is available.

### 6.2 The 30-day release (build it, with the hold)

- When a cancellation takes effect (`zella_cancel_due_batch`), each Zella Voice number of the business gets a release
  date: cancellation time plus 30 days.
- 7 days and 1 day before, the owners get an always-sent email (section 8).
- A database job (`ARC-5`), created switched off, turns each due date into a `number_orders` release request. Today
  each release needs an owner's approval (`zella_number_orders.sql`); owner decision PO7 asks whether cancellation
  releases may be approved in one batch.
- **The hold:** while a port-out of that number is in `preparing` (with a PIN issued in the last 30 days), `received`,
  `checking`, `authorizing`, `authorized`, `auto_approved`, `rejected_pending` or `unknown`, the release is **held**,
  not cancelled. When the port ends:
  - `completed`: the release is closed as "ported out" (the number is no longer ours);
  - `rejected`, `withdrawn` or `carrier_cancelled`: the release date becomes the later of the original date and 7 days
    after the port ended, so the business has time to fix a rejected request.
- A business that comes back before the release date (E7, plan reactivated) keeps its numbers: open releases are
  cancelled.
- **The data purge must wait for the number.** The purge at 30 days (M18, E8, REQ-BIL-49) must not remove the number,
  its port-out rows or its release order while a port or release is still open. The port-out record keeps no customer
  data, so it can stay until its own end. How this fits `tests/business_purge` is part of PR 5.

### 6.3 Unpaid bills (`BIL-6`) - counsel question

- When a plan payment fails, everything stops at once (REQ-BIL-33), but the business keeps its data and its right to
  leave. **The port-out flow stays available while unpaid, read only or suspended.**
- **We never reject or delay a port because money is owed.** Our understanding is that US number porting rules do not
  let a carrier hold a number for an unpaid bill, but **counsel must confirm** this, including after cancellation and
  for a chargeback (REQ-BIL-37). Until counsel answers, the build has no "owes money" check anywhere in the port path.
- The unpaid amount is still owed and collected the normal way. Porting out never writes off a debt and never adds a
  fee (REQ-BIL-50: no charge).

### 6.4 Number moves and #275

- **One open change per number.** A number with an open port-out can't get a number move or an order (`PORT_OUT_OPEN`),
  and a number with an open move can't start the `preparing` step until the move is stopped.
- **A carrier request always wins.** If Telnyx's request arrives for a number with an open move, the move is stopped
  by the system with #275's stop (`stopped_by` empty, reason "port-out request"), both businesses' admins are alerted,
  and completing the move is refused. A number never moves inside Zella Voice while it is leaving.
- **#266 released numbers:** a released number still on our Telnyx account belongs to no business. A port-out request
  for it is **quarantined** with an alert (`TEN-12`), never matched to its old business by guesswork. A person decides;
  the owner decision PO8 says what they decide.
- **Closed locations (`location_number_holds`):** a held number can be ported out. Its "release" choice waits while a
  port is open, the same as the 30-day release.

### 6.5 The AI receptionist and callbacks

- **While the port is pending** (up to the moment of the move), nothing changes. The number is still ours; calls are
  answered, callbacks and texts go out as usual. The owner screen says so.
- **At the move** (Telnyx reports ported):
  - Calls already in progress are not cut by us. New calls go to the new carrier from then on.
  - The number leaves `business_phone_numbers` through one server function, with the same audit as a release, and the
    Vapi phone number entry is removed by a worker step (a provider call, behind its switch).
  - Inbound events to that number after the move are quarantined with an alert (`TEN-12`), never routed to the old
    business.
  - **Callbacks and follow-ups** prepared later pick their caller ID and sender again at prepare time
    (`zella_text_sender`). With another active number of the business, they use it. With none, texts are refused with
    `no_own_number` (already built) and callbacks become staff tasks with the reason "no Zella Voice number" (`AUT-4`:
    nothing silently dropped).
  - **Texting registration** (`texting_registrations`, one registration for all of a business's numbers, LO12, AA8):
    the number is taken off the campaign. If it was the last number, the registration shows "No number" and the
    owners are told texts have stopped. Removing it at the carrier is a team task today (texting registration is
    manual, D-93).
  - **Forwarding:** if the business's own line forwarded to this number, its callers now reach nothing at our end.
    The owner was warned in step 1; at the move the owners get an urgent notice.
  - **Go live checks** (`zella_activation_report`): a business with no number fails "a phone number for your
    assistant", which is correct. The admin's "numbers needing attention" lists it.
- **Paid extra number** ($15, `billing_extra_lines`): the line ends at the period end, like a release (no mid-period
  refund, `zella_extra_number_release` pattern).

### 6.6 Locations with several numbers

- Each number is ported on its own: its own PIN, its own row, its own states. A business may port one location's
  number and keep the others.
- The owner screen shows every number with its location, and "Move all" is a list of single moves, never one PIN.
- Porting the **main location's** number with others left: the owner is asked to make another number the main one
  (or keep the location with no number, which fails its go-live check honestly).
- Members limited to one location (`TEN-14`) never see another location's numbers or port-outs.

---

## 7. What to build (names only, no code)

### 7.1 Database (rules engine, `ARC-2`, `NN-6`)

| Piece | Kind | What it holds or does |
|---|---|---|
| `port_out_requests` | tenant-owned table (`TEN-10`): `business_id` not null; `(business_id, phone_number_id)` composite foreign key (`TEN-5`); row security on, members of that business read their own, writes only by functions | one row per port-out: number (e164 kept for audit, shown masked), location, state, source (`owner`, `admin`, `carrier`), Telnyx order id (a reference, never a key, `VEN-5`), FOC date, rejection code and words, fraud flag, who did each step and when, `unexpected`. One open row per number (partial unique index). Indexes on (business_id, state) and (state, updated_at) for the job (`DB-15`) |
| `port_out_events` | tenant-owned, append-only (`SCL-3`) | every Telnyx event and every step, deduplicated by the provider's event id (unique), stored before acting (`VEN-3`); no PIN, no full phone numbers in free text |
| `port_out_pins` | tenant-owned, server only | per number: salted hash, set time, set by, Telnyx confirmation state. Never the PIN |
| `port_out_actions` | work items (`ARC-4`) | authorize, reject, set PIN, fetch status, remove from Vapi: status, due, attempts, claim token and timeout, `unknown` with reconcile |
| `number_release_schedule` | tenant-owned | per number of a cancelled business: release date, state (`scheduled`, `held_port_out`, `ordered`, `released`, `ported_out`, `cancelled_reactivated`), linked release order |
| Unmapped port-out events | existing quarantine pattern, platform-owned | events for numbers no business owns (`TEN-12`) |

Functions (every privileged one pins `search_path` and checks the caller first, `SEC-5`; stable codes, `DB-12`):

| Function | Who | Notes |
|---|---|---|
| `zella_port_out_prepare(number, reason)` | business owner; or admin with `telephony.manage`, a ticket reference and a reason | business read from the number (`TEN-3`); refuses `MOVE_OPEN`, `NOT_OURS` (forwarded line), `ALREADY_OPEN` |
| `zella_port_out_pin_issue(number, last4)` | business owner, fresh two step sign in | queues the "set PIN" action; returns the PIN once only after Telnyx confirms (`PIN_PENDING` until then) |
| `zella_admin_port_out_pin_reset(number, ticket, reason)` | admin with `telephony.manage`; a second person approves | the PIN goes only to the owner's verified email |
| `zella_port_out_withdraw(request)` | business owner | only in `preparing` |
| `zella_port_out_not_me(request)` | owners and admins of that business | fraud flag, urgent platform alert |
| `zella_port_out_status(business)` | members of that business (amounts and PIN never); admins with `telephony.view` and a reason | a page at a time (`SCL-1`) |
| `zella_port_out_ingest(event)` | server only (`SEC-7`) | maps the number to its business, quarantines unmapped, moves states, stops an open number move (#275), holds a release |
| `zella_admin_port_out_decide(request, authorize or reject, code, words)` | `telephony.manage`; a reject needs a second person (`zella_platform_is_approver`, never the proposer) | queues the Telnyx action |
| `zella_claim_port_out_actions(limit)` / `zella_finish_port_out_action(id, token, result)` | server only (worker) | `SKIP LOCKED`, batch limit (`SCL-2`), claim timeout |
| `zella_port_out_reconcile_due(limit)` | server only, database job created off | asks Telnyx for every open order not heard from in 6 hours, so a lost webhook never leaves a port unseen (`ARC-9`); and authorizes any port whose answer window ends within 4 hours with no fraud flag |
| `zella_port_out_complete(request)` | server only | the number leaves routing, extra line ends, texting registration and location tasks, releases closed, notices queued, one audit row per business |
| `zella_number_release_due(limit)` | server only, database job created off | the 30-day release (section 6.2), honoring the hold |
| Guards (new versions, md5 guarded) | | `zella_number_move_prepare` / `_complete`, `zella_number_order_request` (release), `zella_location_number_decide` (release) refuse `PORT_OUT_OPEN`; `zella_cancel_due_batch` schedules releases |

Switches (all default **off**, a dry run recorded while off, `ARC-8`, `NN-3`):

| Switch | Off means |
|---|---|
| `port_out_live` | no Telnyx porting call is made; every action becomes a task for a person in the admin, who does it in the Telnyx portal and records the result |
| `telnyx_events_live` | the webhook stores and verifies events but takes no step; the reconcile job does nothing |
| `number_release_live` | releases are scheduled and shown, never ordered |

### 7.2 Edge function and worker (adapters, `ARC-3`, `BE-1`)

- **`telnyx-webhook`** (new edge function, one parser for Telnyx, `ARC-7`): size limit, rate limit, then the Telnyx
  signature over the raw bytes with a timestamp window and replay protection (`SEC-11`), then `zella_port_out_ingest`.
  Nothing is read or written before the signature passes. Later, the same function carries Telnyx inbound texts, which
  are also unwired today (one adapter per provider, `VEN-1`).
- **Port-out worker:** claim, call Telnyx once (authorize, reject, set PIN, read status), report. A timeout on every
  call (`BE-3`); retries and back-off are the database's (`AUT-2`). It follows the number orders pattern in
  `owner-provision-business/providers.ts`, or runs as a small n8n workflow generated from `n8n/src` (`AUT-6`): owner
  decision PO9.

### 7.3 Admin screen (AI and phone, Numbers)

- A **Port-outs** list: state as a word, number masked to the last 4 digits, business, FOC date, time left to answer
  Telnyx, fraud flag. Default sort: time left. Pages of 50 (`UX-23`).
- "Waiting for you" on Today (`aiphone_today`): ports to answer, ports with "This wasn't me", ports approved on
  silence, quarantined events.
- Detail: the timeline of events, the checks of section 5.5, **Approve**, **Reject** (code from Telnyx's list, words,
  second person), **Record what Telnyx said** (while `port_out_live` is off), **Reset PIN** (section 5.2).
- Permissions: read with `telephony.view`, act with `telephony.manage`. Names masked; no PIN ever.

### 7.4 Owner screen (app and web, `UX-21`)

- Settings, Phone system, Phone numbers: each number shows "Move to another phone company"; the steps of section 4.2.
- A status card while a port is open, on the number and on Today (`UX-8`) when a request arrives.
- Phone first: one primary action per step, 44 px targets, the details as large copyable text. Phone design starts
  from UXKIN references (D-82), named in the UI PR.

---

## 8. Emails and notices to the business

All from Zella Voice to the business's email, through the existing outbox (`billing_email_intents` then
`platform_emails`, sent only while `email_live` is on). All are account and security notices: **always sent**, to
the owners (and admins where marked). Proposed codes in the "Locations and numbers" group of
`docs/BUSINESS_EMAILS.md`; the catalogue owner confirms them.

| Code | Email | Sent when | To |
|---|---|---|---|
| P17 | Your number move details | the owner gets a PIN (the PIN is **not** in the email; it says a PIN was made, when and from which device) | owners |
| P18 | A phone company asked to move your number | Telnyx's request arrives; marked "unexpected" when no details were asked for; button "This wasn't me" | owners and admins |
| P19 | Your number moves on <date> | approved (by us or by Telnyx on silence) or the FOC date changes | owners |
| P20 | Your number moved | completed; says what stopped (receptionist on that number, texts, forwarding) and what to do | owners and admins |
| P21 | Your number didn't move | rejected or cancelled, with the reason and the next step | owners |
| P22 | Your port-out PIN was reset | any reset, by the owner or by Zella Voice | owners |
| P23 | Your numbers will be released on <date> | 7 days and 1 day before a cancellation release | owners |

Changes to existing emails: E3, E5 and E8 add the line about moving the number before the release date. In-app notices
(`staff_notifications`) mirror P18 to P21. No customer of the business is ever contacted about a port-out
(`BIZ-2`).

---

## 9. Risks

| Risk | What protects against it |
|---|---|
| A thief ports a business's number | per-number PIN, shown once; instant P18 to the owners; "This wasn't me"; second-person rejection; audit |
| One business learns a PIN that works on another's number | no account-wide PIN is ever shown; per-number PINs only (`NN-1`) |
| We miss Telnyx's window and a fraud port goes through | reconcile job every hour; alert at half the window; `auto_approved` raises an alert |
| We reject a real request by mistake, or to keep a paying customer | rejection needs a valid code, words and a second person; no "owes money" check; the business is told why |
| A lost Telnyx answer makes us send twice | `unknown` state, reconcile before any retry (`ARC-4`) |
| A number is released at Telnyx while it is porting | the hold on every release path; one open change per number |
| Callers reach nothing after the move (forwarding) | step 1 warning and an urgent notice at the move |
| A cancelled business's numbers are never released and keep costing money | the 30-day release job (section 6.2) |
| Personal data in logs or alerts | numbers masked to the last 4 digits; no PIN anywhere (`PRV-7`) |

## 10. Rollback (`NN-10`, `DB-4`)

- Every migration has an exact, md5-guarded rollback that refuses while port-out rows exist (they are customer and
  audit records); then the way back is to switch off and roll forward.
- The switches are the kill switches (`INC-1`): `port_out_live` off returns every Telnyx action to a person;
  `telnyx_events_live` off stops automatic steps; `number_release_live` off stops releases.
- Edge function and worker: redeploy the previous version.
- Nothing already done at Telnyx can be undone by a rollback: a completed port belongs to the new carrier. That is why
  every Telnyx action goes through a switch and a work item.

## 11. Tests (`QA-3`, `TEN-7`, `TEN-15`)

On the isolated Postgres only, stubbed Telnyx (`QA-1`):

- **Cross-business:** business B can't read, prepare, withdraw, press "This wasn't me" or see the PIN state of A's
  number; a request body naming B for A's number is ignored; a Telnyx event for A's number never reaches B; an event
  for a number no business owns is quarantined.
- **Roles:** only the owner gets a PIN; admin, manager, staff and viewer are refused; staff reset needs a second person
  and never shows the PIN; a member limited to one location never sees another location's port.
- **States:** every arrow of section 4.3, including `unknown` reconcile, `auto_approved`, and `rejected_pending` to
  `authorized`.
- **Idempotency:** the same Telnyx event twice changes nothing; a retried authorize is never sent twice.
- **Holds:** cancellation release held during a port; resumes after a rejection with 7 days; closed when ported;
  cancelled on reactivation; purge waits for an open port.
- **Interactions:** a carrier request stops an open number move (#275) and blocks its completion; `PORT_OUT_OPEN` on
  move, order and location release; callbacks and texts after the move pick another number or become staff tasks.
- **Unpaid:** a read only, unpaid and suspended business can still prepare and its port is approved.
- **Webhook:** bad signature, old timestamp and replay refused before any read; oversized body refused.
- **Migrations:** repeatable read refused, apply twice, exact rollback, drift refused.
- **Screens:** every state at 360 and 1280, real browser, two step sign in step-up, "Copy" works, no PIN after reload.

## 12. Pull requests, small and in order

| PR | Contents | Depends on |
|---|---|---|
| 1 | This plan, plus `ARCHITECTURE.md` (REQ-BIL-50 status, a Port-out row in §18.5b, §27 rows) after the owner's answers | none |
| 2 | Database: `port_out_requests`, `port_out_events`, `port_out_pins`, states, owner and admin functions, guards on moves, orders and location holds, `PORT_OUT_OPEN`. Record only, no provider | `zella_number_moves.sql`, `zella_platform_approvers.sql` (both not applied), #275 |
| 3 | `telnyx-webhook` edge function (verify, store, ingest) and the reconcile job, behind `telnyx_events_live` | 2, and the Telnyx docs confirmed (section 3) |
| 4 | Port-out worker and Telnyx calls (PIN, authorize, reject, status, Vapi removal) behind `port_out_live` | 2, 3 |
| 5 | 30-day release: `number_release_schedule`, the job, the hold, the purge wait, reactivation | 2; `zella_cancellations_job.sql` (not applied) |
| 6 | Emails P17 to P23 and the E3, E5, E8 lines | 2, 5; the outbox (not applied) |
| 7 | Admin screens | 2 to 4 |
| 8 | Owner screens (app and web) | 2, 6 |

Each PR is built, tested and **not applied**. Applying each migration, deploying each function and turning on each
switch is a separate approval by the owner (`NN-4`, `DEC-1`). Suggested switch order: `telnyx_events_live` first
(we see requests), then `port_out_live` for one pilot number, then `number_release_live`.

**Interim step the owner may want now, before any build:** in the Telnyx portal, set port-out notifications to email
a monitored Zella Voice inbox, and check whether an account-wide port-out PIN is set and who knows it. This is a
production change at a provider, so it needs the owner's own decision (`NN-4`); this plan does not do it.

---

## 13. Decisions for the owner

Each in plain words, with options and a recommendation.

**PO1. Who can start a port-out?**
- A: only the business owner, in the app or on the web.
- B: the owner, or the Zella Voice team for the owner after a support request and an identity check.
- C: anyone on the Zella Voice team.
- **Recommended: B.** Owners who are locked out still need a way to leave.

**PO2. Who can get the port-out PIN?**
- A: only the business owner.
- B: owners and admins of the business.
- **Recommended: A.** Losing the number is like deleting the business; only owners do that (`TEN-9`).

**PO3. How do we keep the PIN?**
- A: never stored; shown once; a lost PIN means a new one.
- B: stored encrypted, so the owner can see it again after a fresh two step sign in.
- **Recommended: A.** Nothing to leak, and getting a new one takes seconds.

**PO4. When we get a request and nobody says "This wasn't me", what do we do?**
- A: approve within 4 business hours, and always before Telnyx's window ends.
- B: do nothing and let Telnyx approve on silence.
- C: wait for the owner to confirm each request.
- **Recommended: A.** Fast for honest businesses, and it keeps a person looking. C would trap businesses whose owner
  is slow to answer.

**PO5. Can unpaid bills ever stop a port-out? (counsel)**
- A: never.
- B: only if counsel says the law allows it.
- **Recommended: A, and ask counsel to confirm.** It keeps `BIL-6` and the promise in REQ-BIL-50.

**PO6. Does porting out the last number cancel the plan?**
- A: no; we tell the owner and they cancel if they want.
- B: yes, cancel at the end of the period.
- **Recommended: A.** Some businesses move to forwarding and stay.

**PO7. How are numbers released 30 days after cancellation?**
- A: each release is approved by an owner, as today.
- B: the job orders them; an owner approves the day's list in one step.
- C: released automatically.
- **Recommended: B.** One decision a day, still a person, and no forgotten numbers costing money.

**PO8. A port-out request for a released number (no business owns it).**
- A: approve if the old business's owner confirms it by email.
- B: reject; the number is no longer theirs.
- **Recommended: A,** after counsel agrees; until then a person decides each one.

**PO9. Where does the port-out worker run?**
- A: inside `owner-provision-business`, like number orders.
- B: a new n8n workflow.
- **Recommended: A.** One Telnyx adapter (`ARC-7`, `ARC-10`), and orders already work this way.

**PO10. What name and address does Telnyx hold for our numbers?**
- A: Zella Voice's own, for every number.
- B: each business's own name and address.
- **Recommended: ask Telnyx first.** The new carrier's request must match what Telnyx holds; this decides what the
  owner screen shows.

**PO11. Interim, before the build:** turn on Telnyx's port-out email notices to a monitored inbox now?
- A: yes, now (one provider change, approved by you).
- B: wait for the build.
- **Recommended: A.** Today a request is approved on silence and nobody sees it.
