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

