# Port-out plan: a business moves its number to another phone company

Status: **plan, with the owner's decisions of 5 Dec 2026 (D-97 to D-102).** Nothing here is built or applied. Written 5 Dec 2026 from `origin/main` (`e4430847`), read only. No production system, live switch, provider or Supabase tool was touched, and no call, text
or email was made (`NN-3`, `NN-4`, `AGT-2`).

Rules that shape it: `NN-1`, `NN-3`, `NN-6`, `NN-10`, `NN-11`, `ARC-1` to `ARC-9`, `TEN-1` to `TEN-13`, `SEC-5` to
`SEC-18`, `DB-1` to `DB-15`, `BIL-6`, `COM-10`, `COM-11`, `UX-1` to `UX-24`, `DEC-2`.

---

## 1. Short answer for the owner

**Port-out is promised but not built.** REQ-BIL-50 and the draft Terms (`legal-drafts/..._Terms_and_Conditions_DRAFT.md`
12.8) both say a business can port its numbers out at no charge. On release, REQ-BIL-50 now follows D-102 (5 Dec
2026): a cancelled business's numbers are released when the cancellation takes effect, after a plain warning to port
them out first; only the draft Terms still say "released 30 days after cancellation unless ported out", and need the
same change. Nothing in the repository does either yet.

What I checked, and what I found:

| Claim | Confirmed? | Evidence |
|---|---|---|
| No request form for port-out | **Confirmed** | No table, function, edge action or screen mentions port-out. The only hits are the price list row `number_porting` ("Keep your existing number", $0, `sql/zella_pricing_v11.sql:400`) and the add-on table. |
| No PIN or account details step | **Confirmed** | Nothing stores, shows or sets a port-out PIN. No Telnyx porting API call exists (`owner-provision-business/providers.ts` buys and releases only). |
| No status tracking | **Confirmed** | There is no Telnyx webhook receiver at all today. Inbound texts are not wired to Telnyx yet either (`sql/zella_texting_inbound.sql` header). |
| No hold that stops the 30-day release while a port is in progress | **Confirmed, and it is worse:** the 30-day release itself is not built | `zella_cancel_due_batch` (`sql/zella_cancellations_job.sql`) turns off the receptionist and automations and cancels the subscription. It never touches a number. Nothing releases a cancelled business's numbers at Telnyx, after 30 days or ever. A release today is a person's manual step. **The "Release" on Numbers (`zella_admin_number_release`, `sql/zella_admin_ops.sql`) only deletes our row; the number stays on our Telnyx account.** The only path that releases at Telnyx is a separate `number_orders` release (applied), placed by `owner-provision-business/providers.ts` (`placeRelease`) behind `number_orders_enabled` and approved by two owners. |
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
   release at cancellation (D-102) never fires on a number that is leaving.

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

## 4. The flow (owner decisions D-97 to D-101, 5 Dec 2026)

### 4.1 How a port-out starts (D-97)

1. **The business creates a port-out request in its CRM**, for one number. The business owner does this (owner role,
   `TEN-9`, the same person who alone may see the PIN, D-98).
2. **The request reaches the Zella Voice admin dashboard** with an alert (section 7.3).
3. **Zella Voice support calls the business to verify it and to ask the reason** (confirmed by the owner, 5 Dec
   2026; section 4.1a). **Only then does Zella Voice accept it.** Only after this acceptance can the number be ported
   out.
4. The owner then gets the port-out PIN, once (D-98), and gives the details to the new phone company.
5. The new company sends its request to Telnyx. Telnyx tells us. If it matches an **accepted** CRM request, we approve
   it within 4 business hours (D-99).

**A carrier request with no accepted CRM request is not approved.** We reject it with Telnyx's matching code **4 hours
before Telnyx's deadline** (confirmed by the owner, 5 Dec 2026; never left to silence, D-99), and the owners are told
how to request properly: "A phone company asked to move your
number, but there's no move request from you in Zella Voice. If it was you, create the request in your CRM and ask your
new phone company to send theirs again."

Porting out is still the business's right. The verification call checks that the business really asked; it is not a
chance to talk the business out of leaving. Zella Voice accepts every verified request from the business for a number
it holds. It never refuses for money (D-100) or to keep a customer. A refusal needs a written reason and a second
Zella Voice person, and the business is told why. The reason the business gives on the call is recorded, never
required: "Prefer not to say" is a valid answer and never delays acceptance.

The Zella Voice team may create the CRM request for an owner who can't sign in, after a support request and an identity
check (the REQ-LC-21 check). It then still needs acceptance by a second Zella Voice person, never the one who created it.

### 4.1a The verification call (D-97, confirmed by the owner 5 Dec 2026)

Before Zella Voice accepts a CRM port-out request, Zella Voice support calls the business to verify it and to ask the
reason. The admin screen has a **Verify by phone** step on the request (section 7.3):

1. **Which number to call.** The screen lists only numbers from the business's own records, chosen by the server:
   the business owner's phone on their profile and the business's contact phone, masked to the last 4 digits until the
   person presses Call. **Never a number given in the request**, and never the number being ported (a thief who took
   it would answer). Staff pick from the list; they can't type a number.
2. **Record the call.** Who called (from the signed-in session), which record number was called (its source, kept with
   the last 4 digits), when, the outcome, and the reason the business gave (short text, or "Prefer not to say").
   Outcomes:
   - **Verified**: the person who answered is the business owner (or an owner the business names in its records) and
     confirms the request. The request moves to `accepted`, the PIN can be made (D-98), and the owners get P17.
   - **Couldn't reach them**: no answer, voicemail, or wrong person. The request stays `verifying` and Zella Voice
     emails the business owner a confirmation link at once (step 3).
   - **They didn't ask**: the business says it made no such request. The request is flagged as possible fraud, an
     urgent platform alert is raised, and it goes to refusal (a written reason and a second person, as for any
     refusal).
3. **Email confirmation when we can't reach them** (owner decision, 5 Dec 2026; replaces the earlier retries,
   choose-a-time and 30-day design). Zella Voice emails the business, and the business clicks **Confirm** to verify the
   request. Built securely:
   - **Where it goes:** only to the email of the business's owner already on record: each active owner's verified
     sign-in email. Never an address given in the request or typed by staff. Each owner gets their own link; the first
     decision by any of them ends every link (`TEN-4`: identity from our records, never from the request).
   - **The link** (`SEC-16`): a long random token for **one** port-out request, usable **once**, for one decision on
     that request (Confirm or "This wasn't me"). It is signed with a server secret held only in function secrets
     (`SEC-1`), like the existing signed "continue my plan" link (`continue-plan`), and the database keeps only the
     token's hash with its request, purpose, expiry and used time, so it can be spent and revoked. It is void as soon
     as it is used, when the request is withdrawn, accepted or refused, when the owner's email changes, or when a newer
     link is sent for the same request.
   - **Expiry (confirmed by the owner, 5 Dec 2026):** the link works for **48 hours** from sending. Long enough for a busy owner over a weekend day, short enough
     that an old email in a stolen mailbox is useless.
   - **Our page first** (`SEC-20`): the link opens a small Zella Voice page (no admin code, `UX-22`) that shows the
     business name, the number masked to its last 4 digits, when the request was made, and two buttons, **Confirm**
     and **This wasn't me**. Opening the page changes nothing; only pressing a button sends a POST with the token, so a
     mail scanner that opens the link does nothing. An optional "Why are you moving? (optional)" box records the reason;
     leaving it empty never blocks.
   - **Confirm:** the server checks the token (signature, hash, purpose, request, not used, not expired, request still
     `verifying`), marks it used, records the verification with the method `email`, and the request moves to
     `accepted`. The PIN is still shown only to the owner signed in with a fresh two step sign in (D-98), so a
     confirmed link alone never gives anyone the PIN.
   - **This wasn't me:** marks the token used, flags the request as possible fraud, raises an urgent platform alert
     (the dashboard), and emails every owner that someone asked to move the number and it was reported. The request
     goes to refusal (a written reason and a second person, as for any refusal).
   - **Abuse limits** (`SEC-12`, `SEC-14`): the page's endpoint has a size limit and a rate limit per token and per
     address; a wrong, used or expired token gets one plain message ("This link has expired or was already used. Open
     your CRM or contact Zella Voice."), never the reason in detail or any internal id.
   - **Never clicked (confirmed by the owner, 5 Dec 2026):** after 24 hours with no click, a reminder email goes out
     with a new link (the old one voided), then support makes one more phone call (the job puts it on Today once the
     reminder link has expired unused). With no call and no click after 7 days, the request ends as `expired`, and the
     owner is emailed how to start again. Nothing is accepted without a call or a
     click, and nothing is refused only because nobody answered.
4. **Every step is audited** (`DB-13`): each call attempt, its outcome, the reason recorded, each confirmation email
   queued and sent, each page open (time only), Confirm, "This wasn't me", expiry, voiding, the acceptance or
   refusal, with who and when. The token itself is never in an audit row or a log. The audit row keeps the number's source and last 4 digits only, never the
   full number (`PRV-7`).
5. **Who may verify and accept:** an admin with `telephony.manage`. The verifying caller may accept a request the owner
   made; a request the Zella Voice team created for an owner (section 4.1) still needs a second person to accept.

**The 4-business-hour target and a business we can't reach.** The target stays: verify and accept within 4 business
hours. A business that doesn't answer the phone may miss it. The link's 48 hours, the 24-hour reminder, the last
call and the 7-day expiry are confirmed (step 3). Still proposed, **to confirm**:
- the target is measured to the first call attempt, with the confirmation email sent at once after it; time waiting
  for the business's click is shown separately and doesn't count as Zella Voice being late;
- if a carrier request arrives while the CRM request is still `verifying`, an urgent alert asks support to call again
  at once; the email link still works; if it still isn't verified 4 hours before Telnyx's deadline, the carrier request
  is rejected under D-97 and the owners are told the new company can send it again once the request is confirmed.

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
   Zella Voice support will call you at the number in your account to confirm it, usually within 4 business hours.
   We'll email you."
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
  [*] --> received_unrequested: carrier request, no open CRM request
  requested --> verifying: support calls the business
  verifying --> verifying: couldn't reach them, confirmation email sent
  verifying --> accepted: verified on the call, or Confirm in the email
  verifying --> refused: they didn't ask, This wasn't me, or another reason (written, second person)
  verifying --> expired: no call and no click, 7 days
  requested --> withdrawn: owner withdraws
  verifying --> withdrawn: owner withdraws
  accepted --> received: carrier request arrives
  requested --> requested: carrier request arrives, kept on this row, urgent alert
  verifying --> verifying: carrier request arrives, kept on this row, urgent alert
  verifying --> received: accepted while its carrier request waits
  requested --> rejecting: carrier request waiting, still not accepted 4 hours before Telnyx's deadline
  verifying --> rejecting: carrier request waiting, still not accepted 4 hours before Telnyx's deadline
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
  rejected --> received: corrected carrier request within 7 days
  rejected --> rejected_closed: 7 days, no corrected request (at once if never accepted)
  rejected_closed --> [*]
  refused --> [*]
  expired --> [*]
  completed --> [*]
  withdrawn --> [*]
  carrier_cancelled --> [*]
```

- A carrier request that arrives while the CRM request is still `requested` or `verifying` is that request's, never
  `received_unrequested` (CodeAnt on #280): ingest records the carrier order (Telnyx order id, deadline) on the open
  row, which keeps its state, and raises an urgent alert: make the verification call now; once accepted it moves
  straight to `received` (its carrier request is already there) and the checks run. If it is still not accepted 4 hours before
  Telnyx's deadline, it is rejected (D-97, confirmed by the owner 5 Dec 2026) and the owners are told how to request
  properly and that the new company can send it again once accepted.
- **A rejection waits 7 days (D-102, confirmed by the owner 5 Dec 2026).** `rejected` is not an end: the row stays
  the number's one open row (the partial unique index counts it) with `hold_until` 7 days after the rejection. A
  carrier request for that number in those 7 days is a corrected request: it matches this row (the CRM acceptance
  stands), the row's `attempt` goes up by one, the new Telnyx order id replaces the old one (the old stays in
  `port_out_events`), and it goes through `received` and the checks again. With no corrected request after 7 days the
  row ends as `rejected_closed`; a later move needs a new CRM request. A rejected request that was never accepted gets no
  7 days: one that started as `received_unrequested`, and one whose CRM request was still `requested` or `verifying`
  when it was rejected, end as `rejected_closed` at once. A later carrier request for that number is then a new
  `received_unrequested` row, so the owner needs a new CRM request (and its verification) before the number can move.
- `auto_approved` must never happen (D-99). It is its own state so reports never say "we approved" when Telnyx did
  (`NN-11`), and it raises a Sev2 alert.
- `unknown` follows `ARC-4`: a lost answer is reconciled with `GET /v2/portouts/{id}` before any retry. It is never
  sent twice blind.
- The FOC date is a field, updated on every FOC event, not a state.

### 4.4 How fast a business can leave

| Step | Who | Target |
|---|---|---|
| Send the CRM request | business owner, any hour | at once |
| Verification call and acceptance | Zella Voice support | within 4 business hours (D-97); a business we can't reach may take longer (section 4.1a) |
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
- **How the PIN gets from the server to Telnyx and to the owner (the handoff). Open, owner decides before it is
  built:** D-98 says the PIN is stored only as a hash, and this design also keeps a reversible encrypted copy for up
  to 24 hours and hands it to the worker. That copy is an exception to D-98 and needs the owner's approval, together
  with the manual path question below. The design, for that decision: a hash can't be turned back into
  digits, so between making the PIN and the owner's one view the digits live in one place only: a short-lived
  encrypted secret in the database vault (`SEC-1`), one per number, server only, never in a table a person or worker
  can read, never logged (`PRV-7`), never in a work item, audit row or alert.
  1. Making the PIN writes its salted hash to `port_out_pins` and its encrypted copy to the vault, and queues the "set
     PIN" work item, which carries only a reference, never the digits.
  2. The port-out worker's claim hands that one item's digits to the worker inside the claim answer, only from the
     item's own pin row when its business and number match the item (section 7.1; server only,
     `SEC-7`); the worker sends them to Telnyx and reports. It keeps nothing: no log line, no stored run data
     (`AUT-10`).
  3. When Telnyx confirms the PIN is set, the encrypted copy is kept **24 hours** for the owner's one view.
  4. `zella_port_out_pin_issue` returns the digits once and deletes the encrypted copy in the same transaction. If the
     owner doesn't view it within 24 hours, or the "set PIN" item ends without Telnyx confirming it (dead letter, or an
     `unknown` reconciled as not set), the copy is deleted and the owner makes a new PIN. A new PIN deletes the old
     copy first.
  5. A staff renewal for an owner who can't sign in (section 5.2) uses the same copy: the one-time link in the owner's
     email shows it once and deletes it.
- **Set before it is shown.** The PIN is shown only after Telnyx confirms it was set (a dry run never shows a PIN that
  doesn't work, `NN-11`).
- **While `port_out_live` is off (the manual path): open, owner to decide.** A person setting the PIN in the Telnyx
  portal has to type the digits, and D-98 says nobody but the owner ever sees them. The options, for the owner:
  A. no manual PIN: a port-out that needs a new PIN waits for the API path (PR 4, `port_out_live` on), and until then
  the number keeps the PIN it has at Telnyx; B. one exception to D-98: a Zella Voice person sees the digits once on a
  one-time admin reveal (a second person approves, audited without the digits, the reveal deletes nothing the owner
  still needs), types them into the portal and records "set"; C. the PIN is made in the Telnyx portal by the person,
  who enters it once into the admin form, which stores it in the vault copy above and never shows it again (the person
  still saw it once). Recommendation: **B**: the smallest exception, approved by a second person, audited, and only
  until the API path exists. Until the owner decides, neither the vault copy nor the manual path is built, and PR 4's "set PIN" waits.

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
     CRM access, export and billing pages until the period ends, then the 30-day export window (REQ-BIL-49). There is
     no number left to release (D-102).
- **Not "last":** a business that still holds another number, or adds one before the move completes, is not
  cancelled.
- **Confirmed by the owner (5 Dec 2026):** a cancellation by D-101 ends at the end of the paid period, the same as
  every cancellation, with no refund for the rest of it (REQ-BIL-42).
- After the plan ends, the owner keeps access to **Export**, and to a port-out that was already open when the plan
  ended. A new port-out request can't be made after that, because the numbers are released (D-102).
- **Warning at the point of cancelling (D-102).** Before the owner's cancellation goes through, the **Cancel** step
  (REQ-BIL-44) says plainly, as its own required step, not small print: "When your plan ends on <date>, your Zella
  Voice numbers (555) 555-0100 and ... are released and you lose them. To keep a number, ask to move it to another phone
  company first (Phone numbers, Move to another phone company)." The owner ticks "I understand" before Cancel is
  enabled; the server checks the tick was sent with the cancellation, records it, and refuses a cancellation without
  it (`NN-6`). The same words are in E3 (cancellation confirmed). A cancellation started by Zella Voice for the owner
  carries the same warning in the email to the owner. A cancellation by D-101 (last number ported) has no number left,
  so it shows no warning.

### 6.2 Release at cancellation (D-102, replaces the 30-day release)

**Owner decision D-102 (5 Dec 2026):** when a business cancels, its Zella Voice numbers are released from our side
**at once**. Only the records are kept, visible in our records. The business is warned plainly at the point of
cancelling (section 6.1). A number with a port-out in progress is not released until that port finishes or is
withdrawn. This replaces "released 30 days after cancellation" in REQ-BIL-50.

- **When "at once" is (confirmed by the owner, 5 Dec 2026):** at the moment the cancellation **takes effect**,
  which is the end of the paid period (REQ-BIL-44; `zella_cancel_due_batch` runs it), not the moment the owner presses
  Cancel. Releasing on the press would cut the receptionist off during a period the business already paid for, and
  a withdrawal (E4) could no longer give the number back.
- **What "released" means.** For each number, in the same transaction as the cancellation:
  1. the number leaves routing (`business_phone_numbers`), so inbound events to it are quarantined (`TEN-12`);
  2. a release work item is queued (`ARC-4`), which the worker turns into a **real release at Telnyx** and the removal
     of its Vapi entry, behind the switch `number_release_live` (default **off**, `ARC-8`, `NN-3`). While the switch is
     off, the item is recorded as a dry run and a person sees "release at Telnyx by hand" in the admin.
  3. The records stay: a release record per number (number, business, released time, outcome at Telnyx) and the audit
     rows (`DB-13`), visible to Zella Voice admins with `telephony.view`. They are audit and security records under
     `PRV-4`, and the #266 `released_phone_numbers` record keeps the number from going to another business without a
     move.
- **No owner approval per release.** D-102 says "at once", so these releases skip the two-owner `number_orders`
  approval that a one-off release needs today. The owner's control is the switch and its dry run. The Telnyx call
  itself reuses the existing release adapter (`placeRelease` in `providers.ts`, `ARC-7`), not a second copy.
- **The admin "Release" button must release at Telnyx too.** Today `zella_admin_number_release` only deletes our row,
  so a number "released" in the admin keeps costing money and stays reachable at Telnyx. PR 5 makes it queue the same
  Telnyx release work item, behind the same switch (off by default), so every release path ends at Telnyx.
- **The hold.** A number with **any open port-out row** when the cancellation takes effect is **not released**: every
  state that is not an end state (`completed`, `withdrawn`, `refused`, `expired`, `carrier_cancelled`,
  `rejected_closed`). That is `requested`, `verifying`, `accepted`, `received_unrequested`, `received`, `checking`,
  `rejecting`, `authorizing`, `authorized`, `auto_approved`, `rejected_pending`, `unknown` and `rejected` (in its 7
  days), so an unrequested carrier order still being rejected holds the number too. It stays reachable on the business's number until the port ends:
  - `completed`: nothing to release (the number is no longer ours); the record says "ported out";
  - `withdrawn`, `refused`, `expired` or `carrier_cancelled`: released at once (a request that expires after 7 days
    with no call and no click, section 4.1a, releases a held number the same way);
  - `rejected`: the number is kept **7 days** so the business can fix the details (for example a PIN typo), then it is
    released (confirmed by the owner, 5 Dec 2026). **A corrected carrier request in those 7 days holds the number
    again until that port finishes** (owner decision, 5 Dec 2026): the same row goes back to `received` (section
    4.3), so the hold above applies again. The release runs when the row reaches `rejected_closed`.
- **Reactivation.** A business that comes back (E7) after its numbers were released does not get them back
  automatically: a released number may already be gone at Telnyx. It gets a new number, or asks Zella Voice to buy
  the old one back if it is still free.
- **The data purge.** The purge 30 days after cancellation (M18, E8, REQ-BIL-49) skips the release records and the
  port-out records of a port still open; neither holds customer data. How this fits `tests/business_purge` is part of
  PR 5.
- **Closed locations** keep their own rule (a 30-day hold, then the business owner chooses, LO13). D-102 is about a
  cancelled business.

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
  under D-97 before the window ends, through the platform-owned path: `zella_port_out_ingest` records the order and
  its deadline in `port_out_unowned_orders` and queues its reject at once; the port-out worker claims it with
  `zella_claim_port_out_unowned(limit)` and reports with `zella_finish_port_out_unowned(id, token, result)` (token
  checked, `CLAIM_LOST` otherwise); `unknown` is reconciled with Telnyx before any retry (`ARC-4`); the reconcile job
  raises an urgent alert for any still open 4 hours before the deadline. While `port_out_live` is off, a person
  rejects it in the Telnyx portal from the admin task and records the result, the same as a tenant request.
- **Closed locations (`location_number_holds`):** a held number can be ported out. Its "release" choice waits while a
  port is open, the same as the release at cancellation.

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
    `no_own_number` (already built). Callbacks become staff tasks with the reason "no Zella Voice number" (`AUT-4`:
    nothing silently dropped). **That part is not built:** today `zella_claim_callbacks` and
    `zella_claim_callback_calls` would still hand out a due automatic callback. It matters most after the last number
    moves, because the cancellation waits for the end of the paid period (D-101) and callbacks stay due until then. The
    new claim versions in section 7.1 build it.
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
| `port_out_requests` | tenant-owned table (`TEN-10`): `business_id` not null; `(business_id, phone_number_id)` composite foreign key (`TEN-5`), `on delete restrict` and nullable: the one server function that takes a number out of `business_phone_numbers` (completion, release, cancellation) first sets `phone_number_id` to null on that number's port-out rows, in the same transaction, so the record stays with its `business_id`, its e164 and its Telnyx references, and nothing cascades or blocks (the audit trail is kept, `PRV-4`); a null `phone_number_id` turns the composite check off for that row (`MATCH SIMPLE`), so only that function ever changes it, only to null, and nothing sets it back; a value is only ever set when the row is made, where the key enforces a number of the same business; `number_releases` keeps its own copy of the number the same way; row security on, members of that business read their own, writes only by functions | one row per port-out: number (e164 kept for audit, shown masked), location, state, source (`crm`, `admin_for_owner`, `carrier_unrequested`), who requested and accepted and when, Telnyx order id (a reference, never a key, `VEN-5`), FOC date, rejection code and words, fraud flag, `cancels_plan` (set when it was the last number). `attempt` (starts at 1, up by one for each corrected carrier request) and `hold_until` (set at a rejection). One open row per number (partial unique index; a `rejected` row counts as open until `rejected_closed`). Indexes on (business_id, state) and (state, updated_at) (`DB-15`) |
| `port_out_raw_events` | platform-owned, server only, append-only (`SCL-3`) | every Telnyx port-out event, after its signature check and before mapping (`VEN-3`), unique on the provider's event id, so a duplicate is dropped once for the whole platform; no business column (`TEN-10`). **Never the PIN:** the edge function checks the signature over the original request bytes, then removes the attempted PIN (and any other PIN field) from the payload before anything is stored; the database keeps only whether it matched the number's hash (`NN-2`, `SEC-1`). The full raw bytes are never stored |
| `port_out_events` | tenant-owned, append-only (`SCL-3`) | every Telnyx event mapped to its business and every step, unique on `(business_id, provider_event_id)` (`TEN-10`), written before acting; no PIN, no full phone numbers in free text |
| `port_out_verifications` | tenant-owned, append-only, row security on, no member reads (support records) | one row per verification step: request, method (`phone`, `email`), who called or which owner clicked, which record number was called (source and last 4 digits), when, outcome (`verified`, `unreachable`, `did_not_ask`, `confirmed_by_email`, `not_me_by_email`), the reason the business gave or "prefer not to say". Index on (business_id, request) |
| `port_out_confirm_links` | tenant-owned, server only, row security on, no grants | one row per confirmation link: request, owner it was sent to, token hash (never the token), purpose `port_out_confirm`, sent, expires (48 hours, confirmed), opened, used and voided times. Unique on the hash; index on (request) and (expires_at) for the job |
| `port_out_pins` | tenant-owned, server only | per number: salted hash, set time, set by, Telnyx confirmation state, and a reference to the short-lived encrypted copy in the database vault while one exists (section 5.1). Never the PIN |
| `port_out_actions` | tenant-owned work items (`ARC-4`, `TEN-13`) | authorize, reject, set PIN, fetch status, remove from Vapi: `business_id not null`, composite foreign key `(business_id, request_id)` to `port_out_requests`, and for "set PIN" `(business_id, pin_id)` to `port_out_pins` (`TEN-5`); status, due, attempts, idempotency key, `claim_token_hash` (sha256, never the token), claim expiry, `unknown` with reconcile |
| `number_releases` | tenant-owned record, kept as an audit record (`PRV-4`) | one row per released number: number, business, reason (`cancelled`, `admin`), released time, state (`queued`, `held_port_out`, `dry_run`, `released`, `ported_out`, `failed`), Telnyx outcome; the work item for the Telnyx call is a linked tenant-owned queue with `business_id not null` and a composite foreign key `(business_id, release_id)` to this row (`ARC-4`, `TEN-5`, `TEN-13`), carrying the same envelope fields as `port_out_actions` |
| `port_out_unowned_orders` | platform-owned (`TEN-10`: no `business_id`, a number no business owns), server only, row security on, no grants; the admin reads it through an audited function (`telephony.view`) | a carrier order for a number on our Telnyx account that no business owns (a released number, #266): Telnyx order id (unique), number (masked when shown), Telnyx's deadline, state (`quarantined`, `rejecting`, `rejected_pending`, `rejected`, `unknown`), and its own reject work item fields (status, due, attempts, idempotency key, `claim_token_hash`, claim expiry). The event itself is quarantined as well (`TEN-12`). It is never turned into a tenant row and never approved (D-97). A later claim re-checks the number's mapping: if a business owns the number by then (for example after an approved number move), the order stays on this unowned path and an alert is raised; it never switches to that business's tenant path, because it arrived before that business owned the number |

Functions (every privileged one pins `search_path` and checks the caller first, `SEC-5`; stable codes, `DB-12`):

| Function | Who | Notes |
|---|---|---|
| `zella_port_out_request(number, last4)` | business owner (CRM) | business read from the number (`TEN-3`); refuses `MOVE_OPEN`, `NOT_OURS` (forwarded line), `ALREADY_OPEN`; raises the admin alert |
| `zella_admin_port_out_request_for_owner(number, ticket, reason)` | admin with `telephony.manage` | for an owner who can't sign in; needs acceptance by another person |
| `zella_admin_port_out_call_numbers(request)` | `telephony.manage` | the numbers support may call, from the business's records only (owner profile phone, business contact phone), never the request's or the ported number; masked until Call |
| `zella_admin_port_out_verify(request, number_source, outcome, reason)` | `telephony.manage` | records one call attempt; `verified` accepts (except a team-created request, which needs a second person); `unreachable` queues the confirmation email (P24) to each owner on record; `did_not_ask` flags fraud and alerts; audited |
| `zella_port_out_confirm_link_preview(token_hash)` | server only, called by the link page's edge function | business name, number's last 4 digits, request time; records "opened"; changes nothing else |
| `zella_port_out_confirm_link_use(token_hash, action, reason)` | server only, called by the link page's edge function after it checks the signature | one decision: `confirm` accepts the request; `not_me` flags fraud, alerts and emails the owners; spends the link and voids the others; audited; checks first that the link's `business_id` is the request's before acting (`TEN-3`); refuses used, expired, voided or out-of-state links with one code |
| `zella_port_out_confirm_due(limit)` | server only, database job created off | sends the 24-hour reminder with a new link, puts the final phone call on Today, ends requests with no call or click as `expired` after 7 days (confirmed) |
| `zella_admin_port_out_accept(request)` | admin with `telephony.manage`, never the person who created it | used only for a team-created request after a verified call; queues "set PIN" |
| `zella_admin_port_out_refuse(request, reason)` | `telephony.manage` plus a second person | written reason; never a billing reason (D-100) |
| `zella_port_out_pin_issue(request, last4)` | business owner, fresh two step sign in | returns the PIN once, only after Telnyx confirms (`PIN_PENDING` until then), from the vault copy, which it deletes in the same transaction; after 24 hours the copy is gone and it answers `PIN_EXPIRED` (make a new PIN); a second call makes a new PIN |
| `zella_admin_port_out_pin_renew(request, ticket, reason)` | `telephony.manage`; a second person approves | the PIN goes only to the owner's verified email |
| `zella_port_out_withdraw(request)` | business owner | until a carrier request arrives |
| `zella_port_out_not_me(request)` | owners and admins of that business | fraud flag, urgent platform alert |
| `zella_port_out_status(business)` | members of that business (never the PIN or amounts); admins with `telephony.view` | a page at a time (`SCL-1`) |
| `zella_port_out_ingest(event)` | server only (`SEC-7`) | stores the raw event once in `port_out_raw_events` (a duplicate stops here), then maps the number to its business; matches the number's open CRM request: an `accepted` one moves to `received`; a `requested` or `verifying` one keeps its state with the carrier order recorded on it (urgent alert, verify now), moves to `received` once accepted, and is rejected 4 hours before Telnyx's deadline if still not accepted (section 4.3; CodeAnt on #280); only with no open CRM request, `received_unrequested` and a reject action (D-97); quarantines unmapped and, for a carrier order on a number no business owns, records it in `port_out_unowned_orders` and queues its reject (section 6.4, #266 released numbers); alerts the dashboard; stops an open number move (#275); holds a release |
| `zella_admin_port_out_record_carrier_request(number, telnyx_order, foc, reason)` | `telephony.manage` | while `telnyx_events_live` is off, a person records a request seen in Telnyx's email notice; same path as ingest |
| `zella_admin_port_out_decide(request, authorize or reject, code, words)` | `telephony.manage`; a reject of a matched request needs a second person | the approver's view includes the unpaid balance as information only (D-100) |
| `zella_claim_port_out_actions(limit)` / `zella_finish_port_out_action(business, id, token, result)` | server only (worker) | `SKIP LOCKED`, batch limit (`SCL-2`), claim timeout. The claim returns an envelope per item (`TEN-13`): business, item, request, number, idempotency key, claim token and expiry. For "set PIN" it hands out digits only from the vault copy of the item's own `port_out_pins` row, and only when that row's business and number match the item's; otherwise it refuses that item with `TENANT_MISMATCH` and hands out no digits. The finisher checks the business first (`TENANT_MISMATCH`, nothing changes), then the token (`CLAIM_LOST`) |
| `zella_port_out_reconcile_due(limit)` | server only, database job created off | asks Telnyx for every open order not heard from in 6 hours (`ARC-9`), and on every run also lists Telnyx's open orders (`GET /v2/portouts` with `filter[status]=pending`, section 3) and passes any order it has never seen to `zella_port_out_ingest` as a sanitized event, deduplicated by Telnyx's order id, so an order whose webhook never arrived is still found, matched or rejected under D-97; escalates any request near its 4 business hours (D-99); queues the D-97 rejection 4 hours before Telnyx's window ends for an unmatched request, or for a carrier request whose CRM request is still not accepted |
| `zella_port_out_complete(request)` | server only | the number leaves routing, extra line ends, texting registration and location tasks, releases closed, notices queued; if it was the last number, schedules cancellation through the existing path (D-101) |
| `zella_cancel_due_batch` (new version) | server only | in the same transaction as each cancellation: numbers without an open port-out leave routing and get a `number_releases` row; numbers with one are held (D-102) |
| `zella_admin_number_release` (new version) | `telephony.manage`, as today | also queues the Telnyx release, so the admin button no longer only deletes our row |
| `zella_claim_number_releases(limit)` / `zella_finish_number_release(business, id, token, result)` | server only (worker) | the same envelope and the same checks as the port-out queue (`TEN-13`: business first, then token); the Telnyx release and Vapi removal, through the existing `placeRelease` adapter; `unknown` reconciled with Telnyx before any retry |
| `zella_claim_callbacks` / `zella_claim_callback_calls` (new versions, md5 guarded) | server only (worker), as today | a due automatic callback of a business with no active Zella Voice number is never handed to a worker: it ends `skipped` with reason `no_own_number` and one staff task "no Zella Voice number" (`AUT-4`); this covers the time between the last number's move and the cancellation at the end of the paid period (D-101) |
| Guards (new versions, md5 guarded) | | `zella_number_move_prepare` / `_complete`, `zella_number_order_request` (release), `zella_location_number_decide` (release) refuse `PORT_OUT_OPEN` |

Switches (all default **off**, a dry run recorded while off, `ARC-8`, `NN-3`):

| Switch | Off means |
|---|---|
| `port_out_live` | no Telnyx porting call is made; every action becomes a task for a person in the admin, who does it in the Telnyx portal and records the result |
| `telnyx_events_live` | the webhook stores and verifies events but takes no step; the reconcile job does nothing; a person records carrier requests from Telnyx's email notices |
| `number_release_live` | numbers leave routing and the records are written, but nothing is released at Telnyx: a dry run, and a person releases by hand |

### 7.2 Edge function and worker (adapters, `ARC-3`, `BE-1`)

- **`telnyx-webhook`** (new edge function, one parser for Telnyx, `ARC-7`): size limit, rate limit, then the Telnyx
  signature over the raw bytes with a timestamp window and replay protection (`SEC-11`), then `zella_port_out_ingest`.
  Nothing is read or written before the signature passes. Later, the same function carries Telnyx inbound texts, which
  are also unwired today (one adapter per provider, `VEN-1`).
- **`port-out-confirm`** (new edge function, the P24 link page, D-97): size limit, rate limit, then the token's
  signature checked first (`SEC-11`), then `zella_port_out_confirm_link_preview` (GET shows the page, changes nothing)
  or `zella_port_out_confirm_link_use` (POST from the Confirm or "This wasn't me" button). It follows the
  `continue-plan` pattern (preview, then one action) with its own secret; plain errors only (`SEC-14`).
- **Port-out worker:** claim, call Telnyx once (authorize, reject, set PIN, read status), report. For "set PIN" the
  claim answer carries that item's digits (section 5.1); the worker never logs or stores them. A timeout on every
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
  **Verify by phone** (section 4.1a: pick a number from the business's records, record the outcome and the reason;
  "couldn't reach them" sends the confirmation email), the confirmation link's status (sent, opened, used, expired; never
  the link itself), **Accept**, **Approve**, **Reject** (code from Telnyx's list, words; second person when a CRM request matches),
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
| P17 | We got your request to move your number | the owner sends the CRM request ("Support will call you to confirm"), and when Zella Voice accepts it ("You can now get your details") | owners |
| P24 | Please confirm your request to move your number | support couldn't reach the business by phone (D-97); and the reminder after 24 hours with no click, with a new link (confirmed). Zella Voice email to the business owner's email on record only. Says: who asked and when, the number's last 4 digits, "We couldn't reach you by phone", one button **Review the request** to our page (Confirm or This wasn't me), when the link expires, and "If you didn't ask, choose This wasn't me or contact Zella Voice." Never the PIN, never a reply-to-confirm | each owner, own link |
| P18 | A phone company asked to move your number | a carrier request arrives; when no accepted request exists it says so and what to do (D-97); button "This wasn't me" | owners and admins |
| P19 | Your number moves on <date> | approved, or the FOC date changes | owners |
| P20 | Your number moved | completed; what stopped (receptionist on that number, texts, forwarding); for the last number, that the plan is cancelled and when it ends (D-101) | owners and admins |
| P21 | Your number didn't move | rejected, refused or cancelled, with the reason and the next step | owners |
| P22 | A new port-out PIN was made | any new PIN (the PIN is never in the email; it says when and from which device) | owners |
| P23 | Your numbers were released | the cancellation takes effect and the numbers are released (D-102); a held number is named with "released when your move finishes" | owners |

Changes to existing emails: E3 (cancellation confirmed) carries the D-102 warning: the numbers are released when the
plan ends on <date>, so move any number to keep first. E3 is also sent for a D-101 cancellation, without that line. In-app notices (`staff_notifications`) mirror P17 to P21. No customer of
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
| A business loses its number by cancelling without reading | the required "I understand" step at the point of cancelling, checked by the server; the warning in E3 (D-102) |
| A "released" number keeps costing money or stays reachable | every release path, including the admin button, ends in a Telnyx release work item (switch off until approved) |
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
  B's accepted request; an event for a number no business owns is quarantined, its order is recorded in
  `port_out_unowned_orders` with no business and rejected before the deadline (never approved, never a tenant row).
- **D-102 and expiry:** a cancelled business's number held by a request that then expires is released at once.
- **Missed webhooks and the PIN in events:** an order that Telnyx lists but whose webhook was dropped is found by the
  reconcile job, ingested once, and rejected if it has no accepted CRM request; a PIN-bearing event leaves no PIN
  anywhere in the database (every table and column searched for the test PIN); a number taken out of
  `business_phone_numbers` keeps its port-out rows, with `phone_number_id` null and the e164 kept.
- **D-97:** a carrier request with no accepted CRM request is rejected 4 hours before the deadline, never approved;
  one waiting on acceptance alerts, and is approved once accepted; the admin who created a request for an owner can't
  accept it; no request is accepted without a verified call or a Confirm press; the call list never holds the request's
  number or the ported number, and a typed number is refused; `unreachable` sends P24 only to owners' emails on record,
  never to an address in the request; the link page's GET changes nothing (a scanner opening it leaves the request
  `verifying`); a link works once, for its own request only, not after 48 hours, not after a newer link, a withdrawal
  or an email change; a link for business A's request can't act on B's; "This wasn't me" flags fraud, alerts and emails
  the owners; tokens never appear in audit rows or logs; never refused for being unreachable;
  `did_not_ask` alerts and needs a second person to refuse; every attempt writes an audit row with the last 4 digits
  only; business B's staff and members can't read A's verification rows.
- **D-98:** only the owner gets the PIN; it is returned once; a second call makes a new PIN; only a hash is stored;
  admin, manager, staff and viewer refused; a staff renewal needs a second person and never shows the PIN.
- **The PIN handoff:** no table, work item, audit row, log or alert holds the digits; the vault copy is deleted by the
  owner's one view, after 24 hours, when the "set PIN" item ends unconfirmed, and by a new PIN; a view after 24 hours
  answers `PIN_EXPIRED`; a "set PIN" item whose PIN reference names another business's or another number's pin row hands out no digits and is refused (`TENANT_MISMATCH`); a finish naming another business, for either queue, is refused (`TENANT_MISMATCH`) and changes nothing; a wrong or stale token answers `CLAIM_LOST`; the same Telnyx event delivered twice is stored once in `port_out_raw_events`, and two businesses' event rows never collide.
- **D-99:** escalation before 4 business hours, in the business's time zone (`DB-10`).
- **D-100:** read only, unpaid and suspended businesses can request, get accepted and be approved; a refusal with a
  billing reason is refused; the balance appears in the admin read only.
- **D-101:** the last number's move schedules exactly one cancellation through the existing path, with reason
  `ported_out` and the owners' notices; two numbers finishing together cancel once; a business with another number is
  not cancelled; an already-cancelled business is unchanged.
- **States:** every arrow of section 4.3, including `unknown` reconcile, `auto_approved`, and `rejected_pending` to
  `authorized`.
- **Idempotency:** the same Telnyx event twice changes nothing; a retried authorize is never sent twice.
- **D-102:** a cancellation taking effect releases every number without an open port in the same transaction; a
  number with an open port is held, released at once when the port is withdrawn, refused, expired or cancelled, and 7 days after a rejection unless a corrected carrier request arrives, which holds it until that port finishes (the same row back in `received` with `attempt` 2, released only at `rejected_closed` or when that port ends, never a second open row); a ported
  number is not released; a cancellation without the "I understand" tick is refused; with `number_release_live` off,
  a dry run is recorded and Telnyx is never called; the admin button queues a Telnyx release; records survive the
  purge.
- **Interactions:** a carrier request stops an open number move (#275) and blocks its completion; `PORT_OUT_OPEN` on
  move, order and location release; callbacks and texts after the move pick another number or become staff tasks.
- **Dashboard:** every incoming request (CRM, carrier, recorded by a person) raises exactly one alert.
- **Webhook:** bad signature, old timestamp and replay refused before any read; oversized body refused.
- **Migrations:** repeatable read refused, apply twice, exact rollback, drift refused.
- **Screens:** every state at 360 and 1280, real browser, two step sign in step-up, "Copy" works, no PIN after reload.

## 12. Pull requests, small and in order

| PR | Contents | Depends on |
|---|---|---|
| 1 | This plan; the decisions D-97 to D-102 in `ARCHITECTURE.md` (§23.1f, §23.2, REQ-BIL-50); the `PRV-4` proposal | none |
| 2 | Database: `port_out_requests`, `port_out_raw_events`, `port_out_events`, `port_out_pins`, `port_out_actions`, states, CRM request and acceptance, PIN, admin functions, dashboard alerts, guards on moves, orders and location holds, `PORT_OUT_OPEN`. Record only, no provider | `zella_number_moves.sql`, `zella_platform_approvers.sql` (both not applied), #275 |
| 3 | `telnyx-webhook` edge function (verify, store, ingest) and the reconcile job, behind `telnyx_events_live` | 2, and the Telnyx docs confirmed (section 3) |
| 4 | Port-out worker and Telnyx calls (PIN, authorize, reject, status, Vapi removal) behind `port_out_live` | 2, 3 |
| 5 | Completion: the number leaves, the last number cancels the plan through the existing path (D-101); release at cancellation with the hold, the warning at the point of cancelling, the records, and the admin release button releasing at Telnyx too (D-102) | 2; `zella_cancellations_job.sql` (not applied) |
| 6 | Emails P17 to P23 and the E3, E5, E8 lines | 2, 5; the outbox (not applied) |
| 7 | Admin dashboard screens and alerts | 2 to 4 |
| 8 | Owner screens in the CRM (app and web) | 2, 6 |

Each PR is built, tested and **not applied**. Applying each migration, deploying each function and turning on each
switch is a separate approval by the owner (`NN-4`, `DEC-1`). Suggested switch order: `telnyx_events_live` first
(we see requests), then `port_out_live` for one pilot number, then `number_release_live`.

**Prerequisites before `port_out_live` or `number_release_live` is turned on** (each its own owner approval; this plan
turns nothing on):
- **Email delivery.** The outbox is applied and `email_live` is on. Without it the confirmation link (P24) and the
  carrier request notice (P18) are only recorded, never delivered, so a business couldn't confirm by email or learn
  of a request in time. Until then `port_out_live` stays off and Zella Voice support reaches the owners by phone only.
- **Cancellation at the paid period's end.** `sql/zella_cancellations_job.sql` is applied and its job
  `zella_cancellations_due` switched on (`docs/admin/DEPLOY_ORDER.md`, step 4). Until then a cancellation, and so the
  release that follows it, waits for the page open fallback; `number_release_live` stays off until the job is on.

---

## 13. Decisions

### 13.1 Decided by the owner (5 Dec 2026)

| ID | Was | Decision |
|---|---|---|
| D-97 | PO1, and the dashboard alert | A business creates a port-out request from its CRM. It reaches the Zella Voice admin dashboard. Before Zella Voice confirms it, Zella Voice support calls the business to verify it and to ask the reason, from a number in the business's records, never one given in the request; only then does Zella Voice accept it (confirmed 5 Dec 2026; section 4.1a). If support can't reach the business by phone, Zella Voice emails the business owner's email on record a signed, one-time, expiring link to our page, and the owner clicks Confirm to verify the request; a mail scanner opening the link does nothing, a "This wasn't me" button flags fraud and alerts the owners, and every step is audited (owner decision 5 Dec 2026; email P24; confirmed 5 Dec 2026: the link works 48 hours; after 24 hours with no click a reminder with a new link, then one more phone call; with no call and no click after 7 days the request ends as `expired` and the owner is emailed how to start again). Only after that acceptance can the number be ported out. A carrier request with no accepted CRM request is not approved. Every incoming port-out request, including Telnyx's notices, shows in the admin dashboard with an alert, besides the owners' email. The owner turns on Telnyx's port-out email notifications themselves (this was PO11). Confirmed 5 Dec 2026: a carrier request with no accepted CRM request is rejected 4 hours before Telnyx's deadline, and the business is told how to request properly; a refusal needs a written reason and a second person, never money; target 4 business hours |
| D-98 | PO2, PO3 | Only the business owner sees the port-out PIN, once. It is stored only as a hash; a lost PIN means making a new one. One PIN per number, never an account-wide PIN shared across businesses (`NN-1`) |
| D-99 | PO4 | A genuine request is approved within 4 business hours. Zella Voice never waits for Telnyx to approve on silence |
| D-100 | PO5 | Unpaid bills never block a port-out. The balance stays owed and is collected separately; the approver sees it as information only |
| D-101 | PO6 | Porting out a business's last Zella Voice number cancels its Zella Voice plan, through the existing cancellation path, with the owner notified (section 6.1). Confirmed 5 Dec 2026: it ends at the end of the paid period, with no refund |
| D-102 | PO7 | When a business cancels, its numbers are released from our side at once; only the records are kept, visible in our records. Before the cancellation goes through, the business is warned plainly, at the point of cancelling, that it must port its number out first or lose it. A number with a port-out in progress is not released until that port finishes or is withdrawn. Replaces the 30-day release in REQ-BIL-50. Confirmed 5 Dec 2026: "at once" means when the cancellation takes effect, at the end of the paid period, not when Cancel is pressed; a rejected port-out keeps its number 7 days so the business can fix the details, then it is released, and a corrected carrier request in those 7 days holds the number again until it finishes (section 6.2) |

### 13.2 Still open

**PO8. A carrier request for a released number (no business owns it).** Under D-97 it is rejected, because no CRM
request can exist. Proposed: keep it that way; a former business that wants its released number back asks Zella Voice
first. Owner to confirm.

**PO9. Where does the port-out worker run?** A: inside `owner-provision-business`, like number orders. B: a new n8n
workflow. Recommended: A (`ARC-7`, `ARC-10`).

**PO10. What name and address does Telnyx hold for our numbers?** A: Zella Voice's own for every number. B: each
business's own. Recommended: ask Telnyx first; it decides what the owner screen shows.

**Confirmed by the owner (5 Dec 2026), part of D-97:**
- Before Zella Voice confirms a CRM port-out request, support calls the business, from a number in the business's
  records, to verify it and to ask the reason. Only then is it accepted (section 4.1a: who called, which record number,
  when, the outcome, the reason; every step audited).
- If support can't reach the business by phone, Zella Voice emails the business owner and the owner clicks **Confirm**
  to verify the request (replaces the retries, choose-a-time and 30-day design). Built securely (section 4.1a step 3):
  only to the owner's email on record; a signed, one-time token for one request and one decision, that expires; our page
  with a Confirm button, so a mail scanner opening the link does nothing (`SEC-20`); a **This wasn't me** button that
  flags fraud and alerts the owners; every step audited. Email P24.
- The link works for 48 hours. After 24 hours with no click, a reminder goes out with a new link, then one more phone
  call. With no call and no click after 7 days, the request ends as `expired`, and the owner is emailed how to start
  again.
- A refusal needs a written reason and a second person, and is never about money (D-100).
- The target is 4 business hours.
- A carrier request with no accepted CRM request is rejected 4 hours before Telnyx's deadline, and the business is told
  how to request properly.

**Confirmed by the owner (5 Dec 2026), part of D-101:**
- A D-101 cancellation ends at the end of the paid period, with no refund for the rest (REQ-BIL-42).

**Confirmed by the owner (5 Dec 2026), part of D-102:**
- D-102's "at once" means when the cancellation takes effect, at the end of the paid period, not when Cancel is pressed.
- A rejected port-out keeps its number for 7 days so the business can fix the details, then it is released.
- During those 7 days, a corrected carrier request holds the number again until that port finishes.

**Flag: a business we can't reach by phone may miss the 4-business-hour target.** The link timing is confirmed
(above). Still proposed, **to confirm** (section 4.1a):
- the target is measured to the first call attempt (the email goes at once after it); waiting for the click is shown
  separately;
- a carrier request that arrives while the request is still not confirmed is rejected 4 hours before Telnyx's
  deadline (the confirmed rule above), and the owners are told the new company can send it again once the request is
  confirmed.

### 13.3 Documents updated for D-102 in this pull request

- `docs/ARCHITECTURE.md` REQ-BIL-50: "released 30 days after cancellation" replaced by the D-102 rule.
- `ZELLA_VOICE_RULES.md` `PRV-4`: one sentence on numbers at cancellation. Only the owner changes the rulebook, so this
  is a **proposal** in this pull request for the owner to accept or drop when merging.
- `legal-drafts/Zella_Voice_Terms_and_Conditions_DRAFT.md` 12.8 still says 30 days. It is a draft for counsel, so it
  is **not** changed here; counsel updates it to match D-102.
