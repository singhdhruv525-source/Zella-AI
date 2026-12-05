## 4. The flow (owner decisions D-97 to D-101, 5 Dec 2026)

### 4.1 How a port-out starts (D-97)

1. **The business creates a port-out request in its CRM**, for one number. The business owner does this (owner role,
   `TEN-9`, the same person who alone may see the PIN, D-98).
2. **The request reaches the Zella Voice admin dashboard** with an alert (section 7.3).
3. **Zella Voice accepts it.** Only after this acceptance can the number be ported out.
4. The owner then gets the port-out PIN, once (D-98), and gives the details to the new phone company.
5. The new company sends its request to Telnyx. Telnyx tells us. If it matches an **accepted** CRM request, we approve
   it within 4 business hours (D-99).

**A carrier request with no accepted CRM request is not approved.** We reject it with Telnyx's matching code before
Telnyx's answer window ends (never left to silence, D-99), and the owners are told: "A phone company asked to move your
number, but there's no move request from you in Zella Voice. If it was you, create the request in your CRM and ask your
new phone company to send theirs again."

Porting out is still the business's right. Acceptance is a check, not a choice (proposed, for the owner to confirm):
Zella Voice accepts every request from the business's owner for a number the business holds. It never refuses for
money (D-100) or to keep a customer. A refusal needs a written reason and a second Zella Voice person, and the
business is told why.

The Zella Voice team may create the CRM request for an owner who can't sign in, after a support request and an identity
check (the REQ-LC-21 check). It then still needs acceptance by a second Zella Voice person, never the one who created it.

**Forwarding businesses:** a business that forwards its own number to us keeps that number with its own carrier and
has nothing to port. The CRM says so and points to turning forwarding off. Its Zella Voice forwarding target can be
ported like any Zella Voice number.

### 4.2 Steps the business owner sees

Settings, Phone system, Phone numbers, then the number, then **Move this number to another phone company**.

1. **Before you start.** Plain checks from the database, shown only when true:
   - **"This is your last Zella Voice number. When it moves, your Zella Voice plan is cancelled"** (D-101), with what
     that means: the receptionist stops answering, the plan ends at the end of the paid period, and data can be exported
     for 30 days after that.
   - "Your main line forwards to this number. Turn off forwarding at your phone company first, or your callers will
     not reach anyone after the move."
   - "Texts to your customers come from this number. After it moves, texts come from <your other number>." (or
     "texts from Zella Voice stop", when it is the last one)
   - "A move of this number to another Zella Voice business is open. Asking to port out stops that move."
   - Never a balance or a payment message: an unpaid bill doesn't block anything (D-100).
2. **Send the request.** A second confirmation: type the last 4 digits of the number (`SEC-18`). "Request sent.
   Zella Voice will accept it, usually within 4 business hours. We'll email you."
3. **Accepted. Get your details.** Owner only, a fresh two step sign in (within the last 5 minutes). The page shows:
   - the account number;
   - the port-out PIN for this number, **shown once** (D-98, section 5);
   - the name and service address on the account, as Telnyx holds them;
   - the number itself.
   A "Copy" button for each, and "Download as a PDF" for the new company (a `/documents` link, never an attachment).
4. **Waiting for your new phone company.** "Give these details to your new phone company. They send the request.
   Most moves take a few days to two weeks."
5. **Request received.** "Your new phone company asked to move (555) 555-0100 on <date>. Planned move date: <FOC date,
   business time zone>." Button: **This wasn't me** (section 5.4).
6. **Approved.** "We approved the move. It happens on <date>. Your AI receptionist keeps answering on this number
   until then."
7. **Moved.** "(555) 555-0100 moved to your new phone company on <date>. It no longer reaches Zella Voice." For the
   last number: "Your Zella Voice plan is cancelled and ends on <date>." (D-101)
8. **Not moved.** The reason in plain words and what to do: "The PIN didn't match. Get a new PIN and give it to your new
   company." Rejections never say "failed" without the reason (`UX-10`).

Every state is a word plus a color, never color alone (`UX-14`). A failed load is never shown as "no port-out"
(`UX-1`). The owner can withdraw the request until a carrier request arrives.

### 4.3 States (one row per port-out, in the database)

```mermaid
stateDiagram-v2
  [*] --> requested: owner sends the CRM request
  [*] --> received_unrequested: carrier request, no accepted CRM request
  requested --> accepted: Zella Voice accepts
  requested --> refused: written reason, second person
  requested --> withdrawn: owner withdraws
  accepted --> received: carrier request arrives
  accepted --> withdrawn: owner withdraws, or 90 days pass
  received_unrequested --> rejecting: always, before the window ends
  received --> checking: checks run, business told at once
  checking --> authorizing: checks pass (within 4 business hours)
  checking --> rejecting: "This wasn't me", or a failed check confirmed by a second person
  authorizing --> authorized: Telnyx confirms
  authorizing --> unknown: answer lost
  rejecting --> rejected_pending: Telnyx confirms
  rejecting --> unknown: answer lost
  unknown --> authorized: reconciled
  unknown --> rejected_pending: reconciled
  unknown --> checking: reconciled as not sent
  rejected_pending --> rejected: Telnyx agrees
  rejected_pending --> authorized: Telnyx overrules
  received --> auto_approved: Telnyx approved on silence (a failure)
  received_unrequested --> auto_approved: Telnyx approved on silence (a failure)
  authorized --> completed: number ported
  auto_approved --> completed: number ported
  authorized --> carrier_cancelled: new carrier cancels
  received --> carrier_cancelled: new carrier cancels
  rejected --> [*]
  refused --> [*]
  completed --> [*]
  withdrawn --> [*]
  carrier_cancelled --> [*]
```

- A carrier request that arrives while the CRM request is still `requested` (not yet accepted) raises an urgent alert:
  accept it now, then it moves to `received`. If it is still not accepted 4 hours before Telnyx's window ends, it is
  rejected (D-97) and the owner is told the new company can send it again once accepted.
- `auto_approved` must never happen (D-99). It is its own state so reports never say "we approved" when Telnyx did
  (`NN-11`), and it raises a Sev2 alert.
- `unknown` follows `ARC-4`: a lost answer is reconciled with `GET /v2/portouts/{id}` before any retry. It is never
  sent twice blind.
- The FOC date is a field, updated on every FOC event, not a state.

### 4.4 How fast a business can leave

| Step | Who | Target |
|---|---|---|
| Send the CRM request | business owner, any hour | at once |
| Accept it | Zella Voice | within 4 business hours (proposed, same as D-99) |
| Get the PIN | business owner | at once after acceptance |
| New carrier sends its request | new carrier | their timing |
| Approve a genuine carrier request | Zella Voice | **within 4 business hours** (D-99), always before Telnyx's window ends |
| Port date | carriers | the FOC date the new carrier asked for |

We never use Telnyx's full 24 to 48 hours to delay, and we never wait for Telnyx to approve on silence (D-99).

---

## 5. Account security (against number theft)

Port-out fraud is how criminals steal a phone number to take over accounts that send codes by text. For a business,
losing its number means losing its customers' calls. The CRM request and its acceptance (D-97) are now the first
defense: a thief who only fools a carrier is rejected, because no accepted request exists.

### 5.1 The PIN (D-98)

- **One PIN per number**, set at Telnyx on that number only (section 3). Never one PIN for a business with several
  numbers, and **never an account-wide PIN shared across businesses** (`NN-1`).
- **Made by the server**, 8 random digits (to confirm Telnyx's length rule), from a secure random source, only after
  Zella Voice accepts the request.
- **The business owner only sees it, once.** After that it can't be shown again, by anyone, including Zella Voice
  staff. **A lost PIN means making a new one**, which replaces it at Telnyx.
- **Stored only as a hash.** The database keeps a salted hash, the last change time and who changed it, never the
  PIN (`NN-2`, `SEC-1`). If Telnyx tells us the attempted PIN, we compare hashes; Telnyx's own check is the main gate.
- **Set before it is shown.** The PIN is shown only after Telnyx confirms it was set. While `port_out_live` is off, a
  Zella Voice person sets it in the Telnyx portal by hand and records "set" in the admin. Only then can the owner view
  it once (a dry run never shows a PIN that doesn't work, `NN-11`). How a person types a PIN into the portal without
  seeing it is a detail for PR 4; until the API path exists, the person who sets it must not be able to keep it.

### 5.2 Who can see or reset the PIN

| Who | Get or make a new PIN | See the PIN later |
|---|---|---|
| Business owner | yes: an accepted request, a fresh two step sign in, plus typing the last 4 digits | no (shown once) |
| Business admin, manager, staff, viewer | no | no |
| Zella Voice staff | a new PIN only, for an owner who can't sign in: a support ticket, the owner's identity checked again, a second Zella Voice person approves, and the new PIN goes **only to the owner's verified email** as a one-time link, never to the staff member's screen | never |

Every PIN set, renewal, view and failed attempt writes an audit row with who, which business and number, and when,
never the PIN itself (`DB-13`). Every new PIN sends the owners an always-sent email (section 8).

### 5.3 Second confirmation (`SEC-18`)

Sending a request, getting a PIN, making a new PIN, withdrawing, and any rejection are sensitive actions. Each needs a
second confirmation and leaves an audit record. A rejection by Zella Voice of a request that matches an accepted CRM
request also needs **a second Zella Voice person**, never the one who proposed it. The rejection of a carrier request
with **no** accepted CRM request is decided by the rule (D-97), so it needs no second person and is never held up
waiting for one.

### 5.4 "This wasn't me"

When a carrier request arrives, the owners and admins get an email and an in-app alert **at once**, any hour (an
account and security notice, always sent), and the Zella Voice admin dashboard shows an alert (section 7.3).

**This wasn't me** (owners and admins of that business) raises an urgent platform alert and moves the port to
`checking` with a fraud flag. A Zella Voice person calls the owner on the number on file (not the number being ported),
and with a second person's agreement rejects with Telnyx's fraud or "not authorized" code before the window ends.

### 5.5 Checks before approving (server, never the screen)

1. An **accepted** CRM request exists for this number (D-97).
2. The number is ours and belongs to that business (`TEN-3`: the business is read from the number, never from the
   carrier's request).
3. Telnyx reports the PIN as matched (or our hash matches the attempted one).
4. No "This wasn't me" is open.
5. The number is not already ported, released or in another open port.

**Never checked:** money owed. The approver sees the business's unpaid balance **as information only** (D-100); it is
not a check and has no button.

---

## 6. How it fits with existing work

### 6.1 Cancellation, and the last number (D-101)

- **Porting out the business's last Zella Voice number cancels its Zella Voice plan** (D-101). Cancelling alone does
  not port a number.
- **How it runs, through the existing cancellation path (proposed):**
  1. When Telnyx reports the last number ported (`zella_port_out_complete`), the same transaction checks whether the
     business has any other active or paused Zella Voice number, or another open port-out. "Last" is decided there,
     under the business's row lock, never by the screen, so two numbers finishing together cancel once.
  2. If it was the last number, it schedules cancellation the same way the owner's **Cancel** button does
     (REQ-BIL-44): the end of the current paid period, with the cancellation reason `ported_out`, through the existing
     path (`businesses.cancel_at`; with Stripe, the cancel at period end in `sql/zella_stripe_cancel.sql`). The due
     cancellation is then run by `zella_cancel_due_batch` like any other (receptionist and automations off,
     subscription cancelled, audited).
  3. Already cancelled, or a cancellation already scheduled earlier: nothing changes (idempotent).
  4. The owners are notified: P20 "Your number moved" says the plan is cancelled and when it ends, and the existing E3
     "Cancellation confirmed" is sent through the same intent as a normal cancel. E5 and E8 follow as usual.
  5. Between the move and the period end the business has no number, so its receptionist answers nothing. It keeps
     CRM access, export and billing pages until the period ends, then the 30-day export window (REQ-BIL-49).
- **Not "last":** a business that still holds another number, or adds one before the move completes, is not
  cancelled.
- Open question for the owner (proposed answer in brackets): does a cancellation by D-101 take effect at the end of
  the paid period (yes, the same as every cancellation) and is there no refund for the rest of it (yes, REQ-BIL-42)?
- After the plan ends, the owner keeps access to **Export** and to an open port-out for the 30 days.
- The **Cancel** flow (REQ-BIL-44) adds one line: "Want to keep your Zella Voice number? Ask to move it to another phone
  company before <release date>." E3, E5 and E8 carry the same line.

### 6.2 The 30-day release (PO7 is open)

**How numbers are released after cancellation is still open (PO7).** The owner is deciding it. What follows is the
part that does not depend on that answer.

- When a cancellation takes effect (`zella_cancel_due_batch`), each Zella Voice number of the business gets a release
  date: cancellation time plus 30 days.
- 7 days and 1 day before, the owners get an always-sent email (section 8).
- A database job (`ARC-5`), created switched off, turns each due date into a release. **Who approves the releases
  (each one, a daily list, or none) is PO7, open.**
- **The hold:** while a port-out of that number is `requested`, `accepted` (with a PIN made in the last 30 days),
  `received`, `checking`, `authorizing`, `authorized`, `auto_approved`, `rejected_pending` or `unknown`, the release
  is **held**, not cancelled. When the port ends:
  - `completed`: the release is closed as "ported out" (the number is no longer ours);
  - `rejected`, `refused`, `withdrawn` or `carrier_cancelled`: the release date becomes the later of the original date
    and 7 days after the port ended, so the business has time to fix a rejected request.
- A business that comes back before the release date (E7, plan reactivated) keeps its numbers: open releases are
  cancelled.
- **The data purge must wait for the number.** The purge at 30 days (M18, E8, REQ-BIL-49) must not remove the number,
  its port-out rows or its release while a port or release is still open. The port-out record keeps no customer data,
  so it can stay until its own end. How this fits `tests/business_purge` is part of PR 5.

### 6.3 Unpaid bills (D-100)

- **An unpaid bill never blocks a port-out** (D-100). The flow stays available while unpaid, read only or suspended,
  and acceptance (D-97) never depends on money.
- **The balance stays owed and is collected separately**, the normal way. Porting out never writes off a debt and
  never adds a fee (REQ-BIL-50: no charge).
- **The approver sees the balance as information only:** the admin's port-out detail shows "Unpaid: $X (information
  only; it doesn't affect this move)". There is no button or check that uses it.
- The admin's words for a refusal can't name money; the database refuses a refusal reason category of "billing".

### 6.4 Number moves and #275

- **One open change per number.** A number with an open port-out (from `requested` on) can't get a number move or an
  order (`PORT_OUT_OPEN`), and a number with an open move can't get a CRM request until the move is stopped. The CRM
  offers the stop (#275) in the same step.
- **A carrier request always wins.** If Telnyx's request arrives for a number with an open move, the move is stopped
  by the system with #275's stop (`stopped_by` empty, reason "port-out request"), both businesses' admins are alerted,
  and completing the move is refused. A number never moves inside Zella Voice while it is leaving.
- **#266 released numbers:** a released number still on our Telnyx account belongs to no business, so no CRM request
  can exist for it. A carrier request for it is shown in the admin with an alert, quarantined (`TEN-12`), and rejected
  under D-97 before the window ends.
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
    the number is taken off the campaign. If it was the last number, the registration shows "No number". Removing it at
    the carrier is a team task today (texting registration is manual, D-93).
  - **Forwarding:** if the business's own line forwarded to this number, its callers now reach nothing at our end.
    The owner was warned in step 1; at the move the owners get an urgent notice.
  - **Last number:** the plan is cancelled (D-101, section 6.1).
  - **Go live checks** (`zella_activation_report`): a business with no number fails "a phone number for your
    assistant", which is correct. The admin's "numbers needing attention" lists it.
- **Paid extra number** ($15, `billing_extra_lines`): the line ends at the period end, like a release (no mid-period
  refund, `zella_extra_number_release` pattern).

### 6.6 Locations with several numbers

- Each number is ported on its own: its own CRM request, its own PIN, its own row, its own states. A business may port
  one location's number and keep the others.
- The owner screen shows every number with its location. "Move all" sends one CRM request per number, never one PIN;
  the last of them to complete cancels the plan (D-101).
- Porting the **main location's** number with others left: the owner is asked to make another number the main one
  (or keep the location with no number, which fails its go-live check honestly).
- Members limited to one location (`TEN-14`) never see another location's numbers or port-outs.

---

## 7. What to build (names only, no code)

### 7.1 Database (rules engine, `ARC-2`, `NN-6`)

| Piece | Kind | What it holds or does |
|---|---|---|
| `port_out_requests` | tenant-owned table (`TEN-10`): `business_id` not null; `(business_id, phone_number_id)` composite foreign key (`TEN-5`); row security on, members of that business read their own, writes only by functions | one row per port-out: number (e164 kept for audit, shown masked), location, state, source (`crm`, `admin_for_owner`, `carrier_unrequested`), who requested and accepted and when, Telnyx order id (a reference, never a key, `VEN-5`), FOC date, rejection code and words, fraud flag, `cancels_plan` (set when it was the last number). One open row per number (partial unique index). Indexes on (business_id, state) and (state, updated_at) (`DB-15`) |
| `port_out_events` | tenant-owned, append-only (`SCL-3`) | every Telnyx event and every step, deduplicated by the provider's event id (unique), stored before acting (`VEN-3`); no PIN, no full phone numbers in free text |
| `port_out_pins` | tenant-owned, server only | per number: salted hash, set time, set by, Telnyx confirmation state. Never the PIN |
| `port_out_actions` | work items (`ARC-4`) | authorize, reject, set PIN, fetch status, remove from Vapi: status, due, attempts, claim token and timeout, `unknown` with reconcile |
| `number_release_schedule` | tenant-owned | per number of a cancelled business: release date, state (`scheduled`, `held_port_out`, `due`, `released`, `ported_out`, `cancelled_reactivated`). How `due` becomes a release waits for PO7 |
| Unmapped port-out events | existing quarantine pattern, platform-owned | events for numbers no business owns (`TEN-12`) |

Functions (every privileged one pins `search_path` and checks the caller first, `SEC-5`; stable codes, `DB-12`):

| Function | Who | Notes |
|---|---|---|
| `zella_port_out_request(number, last4)` | business owner (CRM) | business read from the number (`TEN-3`); refuses `MOVE_OPEN`, `NOT_OURS` (forwarded line), `ALREADY_OPEN`; raises the admin alert |
| `zella_admin_port_out_request_for_owner(number, ticket, reason)` | admin with `telephony.manage` | for an owner who can't sign in; needs acceptance by another person |
| `zella_admin_port_out_accept(request)` | admin with `telephony.manage`, never the person who created it | accepts; queues "set PIN" |
| `zella_admin_port_out_refuse(request, reason)` | `telephony.manage` plus a second person | written reason; never a billing reason (D-100) |
| `zella_port_out_pin_issue(request, last4)` | business owner, fresh two step sign in | returns the PIN once, only after Telnyx confirms (`PIN_PENDING` until then); a second call makes a new PIN |
| `zella_admin_port_out_pin_renew(request, ticket, reason)` | `telephony.manage`; a second person approves | the PIN goes only to the owner's verified email |
| `zella_port_out_withdraw(request)` | business owner | until a carrier request arrives |
| `zella_port_out_not_me(request)` | owners and admins of that business | fraud flag, urgent platform alert |
| `zella_port_out_status(business)` | members of that business (never the PIN or amounts); admins with `telephony.view` | a page at a time (`SCL-1`) |
| `zella_port_out_ingest(event)` | server only (`SEC-7`) | maps the number to its business; matches an accepted request, else `received_unrequested` and a reject action (D-97); quarantines unmapped; alerts the dashboard; stops an open number move (#275); holds a release |
| `zella_admin_port_out_record_carrier_request(number, telnyx_order, foc, reason)` | `telephony.manage` | while `telnyx_events_live` is off, a person records a request seen in Telnyx's email notice; same path as ingest |
| `zella_admin_port_out_decide(request, authorize or reject, code, words)` | `telephony.manage`; a reject of a matched request needs a second person | the approver's view includes the unpaid balance as information only (D-100) |
| `zella_claim_port_out_actions(limit)` / `zella_finish_port_out_action(id, token, result)` | server only (worker) | `SKIP LOCKED`, batch limit (`SCL-2`), claim timeout |
| `zella_port_out_reconcile_due(limit)` | server only, database job created off | asks Telnyx for every open order not heard from in 6 hours (`ARC-9`); escalates any request near its 4 business hours (D-99); queues the D-97 rejection for an unmatched request 4 hours before Telnyx's window ends |
| `zella_port_out_complete(request)` | server only | the number leaves routing, extra line ends, texting registration and location tasks, releases closed, notices queued; if it was the last number, schedules cancellation through the existing path (D-101) |
| `zella_number_release_schedule_due(limit)` | server only, database job created off | the 30-day release dates and the hold; the release step itself waits for PO7 |
| Guards (new versions, md5 guarded) | | `zella_number_move_prepare` / `_complete`, `zella_number_order_request` (release), `zella_location_number_decide` (release) refuse `PORT_OUT_OPEN`; `zella_cancel_due_batch` writes release dates |

Switches (all default **off**, a dry run recorded while off, `ARC-8`, `NN-3`):

| Switch | Off means |
|---|---|
| `port_out_live` | no Telnyx porting call is made; every action becomes a task for a person in the admin, who does it in the Telnyx portal and records the result |
| `telnyx_events_live` | the webhook stores and verifies events but takes no step; the reconcile job does nothing; a person records carrier requests from Telnyx's email notices |
| `number_release_live` | releases are scheduled and shown, never made |

### 7.2 Edge function and worker (adapters, `ARC-3`, `BE-1`)

- **`telnyx-webhook`** (new edge function, one parser for Telnyx, `ARC-7`): size limit, rate limit, then the Telnyx
  signature over the raw bytes with a timestamp window and replay protection (`SEC-11`), then `zella_port_out_ingest`.
  Nothing is read or written before the signature passes. Later, the same function carries Telnyx inbound texts, which
  are also unwired today (one adapter per provider, `VEN-1`).
- **Port-out worker:** claim, call Telnyx once (authorize, reject, set PIN, read status), report. A timeout on every
  call (`BE-3`); retries and back-off are the database's (`AUT-2`). Recommended inside `owner-provision-business`, like
  number orders (PO9, still open).

### 7.3 Admin dashboard (AI and phone)

**Every incoming port-out request shows in the admin dashboard with an alert** (owner decision, 5 Dec 2026, D-97):
the business's CRM requests, every carrier request Telnyx sends us, and every request a person records from Telnyx's
email notices. This is besides the owners' email. The owner is turning on Telnyx's port-out email notifications
themselves; those emails go to a Zella Voice inbox and are data (`DEC-3`): a person records each one in the admin
until `telnyx_events_live` is on, and the reconcile job then catches any the webhook missed.

- **Alerts:** one platform alert per request (kinds such as `port_out_requested`, `port_out_carrier_request`,
  `port_out_unrequested`, `port_out_not_me`, `port_out_auto_approved`), grouped per number (`OBS-2`), each saying what
  to do and by when. Labels go in `_shared/catalog.json` (the drift check).
- **Today, "Waiting for you"** (`aiphone_today`): CRM requests to accept, carrier requests to approve, unrequested
  requests being rejected, "This wasn't me", anything near its 4 business hours.
- **Port-outs list** (Numbers): state as a word, number masked to the last 4 digits, business, FOC date, time left,
  fraud flag. Default sort: time left. Pages of 50 (`UX-23`).
- **Detail:** the timeline, the checks of section 5.5, the unpaid balance marked "information only" (D-100),
  **Accept**, **Approve**, **Reject** (code from Telnyx's list, words; second person when a CRM request matches),
  **Record a carrier request**, **Record what Telnyx said** (while `port_out_live` is off), **New PIN for the owner**
  (section 5.2).
- Permissions: read with `telephony.view`, act with `telephony.manage`. No PIN ever.

### 7.4 Owner screen (CRM, app and web, `UX-21`)

- Settings, Phone system, Phone numbers: each number shows "Move to another phone company"; the steps of section 4.2.
- A status card while a port is open, on the number and on Today (`UX-8`) when a carrier request arrives.
- Phone first: one primary action per step, 44 px targets, the details as large copyable text. Phone design starts
  from UXKIN references (D-82), named in the UI PR.

---

## 8. Emails and notices to the business

All from Zella Voice to the business's email, through the existing outbox (`billing_email_intents` then
`platform_emails`, sent only while `email_live` is on). All are account and security notices: **always sent**.
Proposed codes in the "Locations and numbers" group of `docs/BUSINESS_EMAILS.md`; the catalogue owner confirms them.

| Code | Email | Sent when | To |
|---|---|---|---|
| P17 | We got your request to move your number | the owner sends the CRM request, then again when Zella Voice accepts it ("You can now get your details") | owners |
| P18 | A phone company asked to move your number | a carrier request arrives; when no accepted request exists it says so and what to do (D-97); button "This wasn't me" | owners and admins |
| P19 | Your number moves on <date> | approved, or the FOC date changes | owners |
| P20 | Your number moved | completed; what stopped (receptionist on that number, texts, forwarding); for the last number, that the plan is cancelled and when it ends (D-101) | owners and admins |
| P21 | Your number didn't move | rejected, refused or cancelled, with the reason and the next step | owners |
| P22 | A new port-out PIN was made | any new PIN (the PIN is never in the email; it says when and from which device) | owners |
| P23 | Your numbers will be released on <date> | 7 days and 1 day before a cancellation release (timing set once PO7 is decided) | owners |

Changes to existing emails: E3, E5 and E8 add the line about moving the number before the release date, and E3 is
sent for a D-101 cancellation like any other. In-app notices (`staff_notifications`) mirror P17 to P21. No customer of
the business is ever contacted about a port-out (`BIZ-2`).

---

## 9. Risks

| Risk | What protects against it |
|---|---|
| A thief ports a business's number | no approval without an accepted CRM request (D-97); per-number PIN, owner only, once (D-98); instant P18 and dashboard alert; "This wasn't me"; audit |
| One business learns a PIN that works on another's number | per-number PINs only, never an account-wide PIN shared across businesses (`NN-1`) |
| Telnyx approves on silence | reconcile job every hour; escalation before 4 business hours; the D-97 rejection queued 4 hours before the window ends; `auto_approved` is a Sev2 alert |
| A genuine business is rejected because its CRM request wasn't accepted in time | 4 business hour target for acceptance, urgent alert when a carrier request is waiting on acceptance; the rejection email tells the owner exactly how to try again |
| We hold a number for money | no money check anywhere; the balance is information only (D-100) |
| The last number moves and the business is still billed | the cancellation is scheduled in the same transaction as the move (D-101) |
| A lost Telnyx answer makes us send twice | `unknown` state, reconcile before any retry (`ARC-4`) |
| A number is released at Telnyx while it is porting | the hold on every release path; one open change per number |
| Callers reach nothing after the move (forwarding) | step 1 warning and an urgent notice at the move |
| Personal data in logs or alerts | numbers masked to the last 4 digits; no PIN anywhere (`PRV-7`) |

## 10. Rollback (`NN-10`, `DB-4`)

- Every migration has an exact, md5-guarded rollback that refuses while port-out rows exist (they are customer and
  audit records); then the way back is to switch off and roll forward.
- The switches are the kill switches (`INC-1`): `port_out_live` off returns every Telnyx action to a person;
  `telnyx_events_live` off stops automatic steps; `number_release_live` off stops releases.
- Edge function and worker: redeploy the previous version.
- A cancellation made by D-101 can be withdrawn the normal way (E4) before the period ends.
- Nothing already done at Telnyx can be undone by a rollback: a completed port belongs to the new carrier. That is why
  every Telnyx action goes through a switch and a work item.

## 11. Tests (`QA-3`, `TEN-7`, `TEN-15`)

On the isolated Postgres only, stubbed Telnyx (`QA-1`):

- **Cross-business:** business B can't read, request, withdraw, press "This wasn't me" or see the PIN state of A's
  number; a request body naming B for A's number is ignored; a Telnyx event for A's number never reaches B or matches
  B's accepted request; an event for a number no business owns is quarantined.
- **D-97:** a carrier request with no accepted CRM request is rejected before the window, never approved; one waiting
  on acceptance alerts, and is approved once accepted; the admin who created a request for an owner can't accept it.
- **D-98:** only the owner gets the PIN; it is returned once; a second call makes a new PIN; only a hash is stored;
  admin, manager, staff and viewer refused; a staff renewal needs a second person and never shows the PIN.
- **D-99:** escalation before 4 business hours, in the business's time zone (`DB-10`).
- **D-100:** read only, unpaid and suspended businesses can request, get accepted and be approved; a refusal with a
  billing reason is refused; the balance appears in the admin read only.
- **D-101:** the last number's move schedules exactly one cancellation through the existing path, with reason
  `ported_out` and the owners' notices; two numbers finishing together cancel once; a business with another number is
  not cancelled; an already-cancelled business is unchanged.
- **States:** every arrow of section 4.3, including `unknown` reconcile, `auto_approved`, and `rejected_pending` to
  `authorized`.
- **Idempotency:** the same Telnyx event twice changes nothing; a retried authorize is never sent twice.
- **Holds:** cancellation release held during a port; resumes after a rejection with 7 days; closed when ported;
  cancelled on reactivation; purge waits for an open port.
- **Interactions:** a carrier request stops an open number move (#275) and blocks its completion; `PORT_OUT_OPEN` on
  move, order and location release; callbacks and texts after the move pick another number or become staff tasks.
- **Dashboard:** every incoming request (CRM, carrier, recorded by a person) raises exactly one alert.
- **Webhook:** bad signature, old timestamp and replay refused before any read; oversized body refused.
- **Migrations:** repeatable read refused, apply twice, exact rollback, drift refused.
- **Screens:** every state at 360 and 1280, real browser, two step sign in step-up, "Copy" works, no PIN after reload.

## 12. Pull requests, small and in order

| PR | Contents | Depends on |
|---|---|---|
| 1 | This plan, and the decisions D-97 to D-102 in `ARCHITECTURE.md` (§23.1f and §23.2) | none |
| 2 | Database: `port_out_requests`, `port_out_events`, `port_out_pins`, states, CRM request and acceptance, PIN, admin functions, dashboard alerts, guards on moves, orders and location holds, `PORT_OUT_OPEN`. Record only, no provider | `zella_number_moves.sql`, `zella_platform_approvers.sql` (both not applied), #275 |
| 3 | `telnyx-webhook` edge function (verify, store, ingest) and the reconcile job, behind `telnyx_events_live` | 2, and the Telnyx docs confirmed (section 3) |
| 4 | Port-out worker and Telnyx calls (PIN, authorize, reject, status, Vapi removal) behind `port_out_live` | 2, 3 |
| 5 | Completion: the number leaves, the last number cancels the plan through the existing path (D-101); 30-day release dates, the hold and the purge wait (the release step itself after PO7) | 2; `zella_cancellations_job.sql` (not applied) |
| 6 | Emails P17 to P23 and the E3, E5, E8 lines | 2, 5; the outbox (not applied) |
| 7 | Admin dashboard screens and alerts | 2 to 4 |
| 8 | Owner screens in the CRM (app and web) | 2, 6 |

Each PR is built, tested and **not applied**. Applying each migration, deploying each function and turning on each
switch is a separate approval by the owner (`NN-4`, `DEC-1`). Suggested switch order: `telnyx_events_live` first
(we see requests), then `port_out_live` for one pilot number, then `number_release_live` once PO7 is decided.

---

## 13. Decisions

### 13.1 Decided by the owner (5 Dec 2026)

| ID | Was | Decision |
|---|---|---|
| D-97 | PO1, and the dashboard alert | A business creates a port-out request from its CRM. It reaches the Zella Voice admin dashboard, and Zella Voice accepts it. Only after that acceptance can the number be ported out. A carrier request with no accepted CRM request is not approved. Every incoming port-out request, including Telnyx's notices, shows in the admin dashboard with an alert, besides the owners' email. The owner turns on Telnyx's port-out email notifications themselves (this was PO11) |
| D-98 | PO2, PO3 | Only the business owner sees the port-out PIN, once. It is stored only as a hash; a lost PIN means making a new one. One PIN per number, never an account-wide PIN shared across businesses (`NN-1`) |
| D-99 | PO4 | A genuine request is approved within 4 business hours. Zella Voice never waits for Telnyx to approve on silence |
| D-100 | PO5 | Unpaid bills never block a port-out. The balance stays owed and is collected separately; the approver sees it as information only |
| D-101 | PO6 | Porting out a business's last Zella Voice number cancels its Zella Voice plan, through the existing cancellation path, with the owner notified (section 6.1) |

### 13.2 Still open

**D-102 (PO7). How are numbers released 30 days after cancellation?** The owner is asking. Options in the first
version of this plan:
- A: each release is approved by an owner, as today.
- B: the job lists them; an owner approves the day's list in one step.
- C: released automatically.
- The recommendation was B. Nothing in this plan depends on the answer except the release step itself.

**PO8. A carrier request for a released number (no business owns it).** Under D-97 it is rejected, because no CRM
request can exist. Proposed: keep it that way; a former business that wants its released number back asks Zella Voice
first. Owner to confirm.

**PO9. Where does the port-out worker run?** A: inside `owner-provision-business`, like number orders. B: a new n8n
workflow. Recommended: A (`ARC-7`, `ARC-10`).

**PO10. What name and address does Telnyx hold for our numbers?** A: Zella Voice's own for every number. B: each
business's own. Recommended: ask Telnyx first; it decides what the owner screen shows.

**Proposed with D-97, for the owner to confirm:**
- Acceptance is a check, not a choice: every request from the business's owner for a number it holds is accepted; a
  refusal needs a written reason and a second person, never money.
- Acceptance target: 4 business hours, the same as D-99.
- A carrier request still waiting on acceptance 4 hours before Telnyx's window ends is rejected, and the owner is told
  to have the new company send it again once accepted.
- A D-101 cancellation takes effect at the end of the paid period, with no refund for the rest (REQ-BIL-42), like
  every cancellation.
