# Owner decisions, 1 Dec 2026

The owner approved the lead's recommendations ("your recommendation, go ahead"). Rule changes are still proposals
until the owner edits `ZELLA_VOICE_RULES.md`. Production changes still need the owner's approval, one at a time (`NN-4`).

## After-setup controls (PR #169)

| # | Decision |
|---|---|
| A1 | The word typed to confirm a number request is REQUEST, not BUY. Nothing is bought until a second Zella Voice owner approves it. |
| A2 | The business app also refuses overlapping closed days; "past" uses the business's time zone. |
| A3 | Build the read-only stage for nonpayment (`BIL-6`) before payments go live. |
| A4 | Number requests made while ordering is off are recorded as requests, not refused. |

## Greeting (PR #167)

| # | Decision |
|---|---|
| G1 | The default greeting drops the industry word: "You're speaking with the Zella Voice AI receptionist." |

## Time zones and reminders (PR #168)

| # | Decision |
|---|---|
| T1 | Each business chooses its reminder times, at most 3. The screens cap at 3. |
| T2 | 15 and 30 minutes stay allowed. |
| T3 | A reminder moved out of the night goes at 20:00. |
| T4 | Reminders already waiting are recalculated when the change is applied. |
| T5 | Usage months for businesses without a subscription use the business's own month and time zone. |

## Earlier open recommendations, approved the same way

| # | Decision |
|---|---|
| E1 | Contact hours: an industry or a business may be stricter than the platform, never looser (`COM-4`). |
| E2 | Languages: English and Spanish only until plans add more (`AI-22`). |
| E3 | Industry changes reach businesses as a reviewed version they accept, not at once. |
| E4 | Every AI model change passes the evaluation set and is owner only (`AI-15`). |
| E5 | Safety lines: owner only, with legal review for regulated industries. |
| E6 | Retention per industry: decided with counsel before launch (`PRV-4`). |
| E7 | Every price the AI says is a structured, owner approved amount (`DB-11`). |
| E8 | Multi-location is not sold at launch; the plan's locations field is hidden until Locations is built. |
| E9 | "Document uploaded" events on the Overview show only to admins who can open the Verification desk. |
| E10 | The identity migration goes live before the edge functions that read `industries.identity`. |
| E11 | Overdue cancellations run from a database scheduled job, not from someone opening a page. |

## Industries (PR #170), approved the same way

| # | Decision |
|---|---|
| I1 | An industry update is accepted for a business by its owner, or by a Zella Voice admin with a written reason. |
| I2 | An owner-only "apply to all now" path exists for safety lines only, audited, for urgent safety fixes. |
| I3 | A business may stay on an old industry version for 90 days, with reminders; then the update applies automatically, keeping the business's own changes. |
| I4 | Regulated industries are the BIZ-8 list: healthcare, dental, legal, financial services, insurance and childcare. |
| I5 | The Pilot launch state shows grey, like Not launched. |

## Security (PR #171)

| # | Decision |
|---|---|
| S1 | Production's three `backup_20261104_*` tables are protected the same way (row security and the two-step sign-in rule) and kept. Deleting them needs a separate, explicit owner approval. |

## Pricing (2 Dec 2026): Zella Voice price list v11 and add-ons v3

The plans are Core, Nova and Apex, plus a Custom plan for large businesses priced per business (Enterprise). The old
Base and Pro plans don't exist. Prices and limits come from the owner's price documents (kept outside the repository;
internal costs, margins and vendor rates never go into code, screens or the repository).

| # | Decision |
|---|---|
| P1 | The add-ons list's 44 automations are the catalog: 9 essentials on every plan, the Follow-up Plus, Win-back and recall, and Membership and package packs, industry packs, and AI call-back on Apex and Custom. Nova includes every pack except other industries' packs; Apex includes all 44. |
| P2 | Nonpayment keeps the built timing: read only at 3 days unpaid, answering paused at 5 days. The price list's policy wording is updated to match. |
| P3 | A discount percentage can be entered when a business is created, by the admin creating it, at any percentage. It applies to the plan fee only, never the setup fee, usage, packs or add-ons. Every discount is recorded with who entered it. |
| P4 | Recordings are kept per plan (Nova 30 days, Apex 90 days, Custom 1 year; Core by add-on). Call recording stays switched off until counsel reviews consent and disclosures. |
| P5 | Apex: the lead's suggestion, which the owner accepted: $1,099 a month with 1,750 minutes (the price list's own recommended fix for the Apex margin). Yearly $10,990. Every other Apex value stays. |
| P6 | Data after cancellation follows the rulebook (PRV-4): export offered, deleted 30 days after cancellation. The price list's policy wording is updated to match. |

### The lead's calls on the remaining conflicts (owner may change any)

| # | Call |
|---|---|
| L1 | AI talk-back calls back missed callers and new leads (the price list). It stays off until counsel approves the consent wording (US calling law). |
| L2 | Apex includes 3 locations; more at $39 a month each, no limit. Custom includes 5, up to 10, more at $20 each. |
| L3 | Minute packs: Core up to 2 a month; extra minutes through packs are capped at 500, 1,500 and 3,000 a month (price list section 14). |
| L4 | Custom is for businesses with at least 10 users and either 4 or more locations or 3,000 or more minutes a month. |
| L5 | Email overage ($0.003) is stored in thousandths of a cent so no amount is rounded (DB-11). |
| L6 | Legal and financial services launch only after legal review (BIZ-8); healthcare and dental stay not launched until HIPAA is solved. |

## Pricing follow-ups (2 Dec 2026)

| # | Decision |
|---|---|
| P7 | Rollover is for minutes only, on monthly and yearly plans (corrected by the owner on 2 Dec 2026; the price list said yearly only and included texts and emails): up to 20% of unused minutes carries into the next month, used first, lasting one month. Caps: Core 40, Nova 120, Apex 350. Texts, emails and everything else never roll over. |
| P8 | The default spend cap ($100, $300, $600) is shown with a note that each business can change its own. |
| P9 | Minute packs last 90 days from purchase and never carry over; the 20% pack carry-over is removed (D-42). Only the plan's own minutes roll over (P7). |

## Plans and offers (2 Dec 2026)

| # | Decision |
|---|---|
| O1 | One discount at a time: a business with a setup discount (P3) can't also claim an offer. The setup discount wins and counts toward "one discount a year". Plan fee only. |
| O2 | A discount above 10% (setup discount or offer) waits for the owner's approval before it takes effect; up to 10% applies straight away. This refines P3. |
| O3 | Plan costs and margins are shown to the owner only, worked out after any discount. Other admins see prices only. |
| O4 | Core, Nova and Apex prices and limits are locked to the price list: choosing the plan fills them in and they can't be edited. The only way lower is the setup discount or an offer. Custom stays priced per business, never below its "from" price, and needs the owner's approval. |
| O5 | The owner edits the price list from the admin: an owner-only "Edit price list" opens a draft of the next version; a review shows every change and the businesses on each plan; publishing gives new businesses the new prices at once and keeps existing businesses on their price (the price list's 12 month hold with 30 days' notice) unless the owner chooses to move everyone. Every version is kept and every publish is recorded. |
| O6 | Offers can have coupon codes, created in Offers by the owner: a code typed or generated, with its value, who can use it, start and end dates, total and per-business limits. O1 still applies: a business with a setup discount can't use a code. |

## Running the platform (2 Dec 2026)

| # | Decision |
|---|---|
| R1 | Admins the owner adds can approve the same things the owner approves (discounts above 10%, Custom prices, number orders, switches). The owner grants this when adding the admin. Nobody approves their own request: approval always comes from a different person. Every approval is recorded. |
| R2 | Turning a live switch on needs two people (the owner or an approving admin, plus another). Turning one off can be done by any admin or on-call with a reason. |
| R3 | While a business is suspended, calls go to its fallback number; if none is set, the receptionist says the business can't take calls right now and takes no bookings. Calls are never left unanswered. |
| R4 | Moving a phone number from one business to another needs a second admin's approval, the losing business's recorded consent and a 24 hour hold the owner can override. |
| O7 | Creating a business has an Add ons step after the plan step: the admin picks the add ons the business wants (service add ons, automation packs, extra numbers, users or locations, usage packs), only those its plan allows, with prices from the price list, quantity limits per plan, and a monthly total before and after any discount (the discount applies to the plan fee only). Add ons can be changed later from the business page. |

## Accepted recommendations (2 Dec 2026, "accept all")

The owner accepted every recommendation below and approved the Plans and offers mock-up
(https://claude.ai/artifact/6Q5dRcnae1avJKrVqcMwsC, version 3) for building.

**Plans and offers**
- A1 New prices reach new businesses only; current businesses keep their price for 12 months with 30 days' notice.
- A2 Offers above 10% are approved once, for the offer, not per claim.
- A3 An upgrade charges the setup fee difference, never discounted.
- A4 A setup discount stays at the same percent through a plan change.
- A5 One-time code batches for sales: later. One code per offer for campaigns.
- A6 Codes ignore upper and lower case.
- A7 Offer claims never expire while payments are off.
- A8 Yearly plans take only offers made for yearly plans.
- A9 A refunded discounted invoice doesn't give back the one discount a year.
- A10 A business returning within 12 months still counts its old discount.
- A11 Support staff see discounts and claims, read only, no costs, audited.

**Businesses**
- B1 Cancelling a yearly plan ends at the end of the paid year, no automatic refund; refunds are the owner's call.
- B2 Free packs: up to $50 a month per business and $500 a month per admin without approval; above that needs approval (R1).
- B3 Regulated industries: a second reviewer for documents, 1 business day target with an alert.
- B4 Every admin change on a business shows in its activity, with the role (not the name) and the reason.
- B5 Ownership transfer: requested from the current owner's account; if they can't sign in, ID matching the verified ID, a ticket, approval and a 48 hour wait.
- B6 Exporting the businesses list needs a new permission, with no contact details, every export audited.

**Operations and security**
- C1 Incident notices go to affected businesses only; all businesses needs a Sev1 and the owner.
- C2 New admins start as read only; Super admin needs a reason and is reviewed quarterly.
- C3 The owner reviews access every 90 days; an admin not reviewed within 14 days of the due date is suspended, with notice.
- C4 On-call paging by text or phone to Zella Voice staff only, behind its own switch.
- C5 Impersonation later; first, ticket-scoped read access.
- C6 Support access needs a ticket for transcripts, recordings and contact details; a typed reason to open a business page.
- C7 Data requests: the business owns the 30 days; Zella Voice reminds at 21 and 28 days and escalates overdue ones (counsel to confirm).
- C8 Billing stage wording: "Read only after 3 days unpaid" and "Answering paused after 5 days unpaid".
- C9 A backup restore drill every quarter, timed and recorded.
- C10 AI cost caps: a platform cap with alerts at 80% and 100%, never cutting the receptionist; per-plan caps once AI usage is measured.

**Configuration**
- D1 A business sends texts only after it has its own number and approved texting registration; until then texts go to the business owner only. The shared platform number is for Zella Voice staff alerts only.
- D2 Live switches can be turned off from the app (typed word, reason); turning on needs two people (R2).
- D3 Transfer and fallback numbers are US numbers only at launch; no premium or international numbers.
- D4 Industry publishing: a second admin reviews every publish; the owner publishes anything touching safety lines, the booking model or regulated industries.
- D5 The old live industry save is removed once drafts cover every section.
- D6 Call samples: 5 per live business or 2%, whichever is smaller, up to 200 a week, reviewed by admins with a content permission, transcripts masked by default.
- D7 Template changes need a second approver for marketing and regulated industries; platform service templates go live with an undo.
- D8 Text pumping: texts to a number range pause automatically after a burst (20 in 10 minutes), with an alert; only a person lifts the pause.

## Add ons follow-ups (2 Dec 2026, accepted)

| # | Decision |
|---|---|
| AD1 | Core's automation allowance is shared: up to 2 packs or 4 single automations, a pack using half. |
| AD2 | Add ons take effect: an extra user raises the business's seat limit; an extra phone number creates a number order request that is approved (R1) before anything is bought. |
| AD3 | Usage packs chosen at setup are granted when the business goes live, recorded, lasting 90 days from then. |
| AD4 | On a downgrade, add ons the new plan doesn't offer stop at the end of the billing period, with a notice record. |

## Roadmap (2 Dec 2026)

| # | Decision |
|---|---|
| RM1 | Locations is its own project, started after the current work (plans and offers build, the ten live risk fixes, add ons): each location with its own number, hours, time zone, staff, calendar and greeting, calls routed to the right location, staff limited to their locations (TEN-14), priced as the price list says (Apex 3 included, extra $39; Custom 5 included, up to 10, extra $20). Same team, a mock-up for the owner first. Until then a second branch is set up as a second business, and "Extra location" shows "Not offered yet" (E8). |

## Launch and numbers (2 Dec 2026)

| # | Decision |
|---|---|
| L7 | When the launch gate goes live, every industry is launched except the regulated ones: legal, financial services, insurance and childcare wait for legal review; healthcare and dental stay closed until HIPAA is solved. |
| L8 | A phone number that isn't a valid US number is refused with a clear message, never converted (for example "+33 12345678" is not turned into a US number). |

## AI and phone (2 Dec 2026, accepted)

| # | Decision |
|---|---|
| AP1 | One "AI and phone" area merges AI receptionists, Voice and numbers and the AI and switch panels; Settings keeps only provider keys. |
| AP2 | Changing the platform default voice or adding to the approved list needs a passing evaluation and the owner; a business picking from the approved list doesn't. |
| AP3 | A paused number sends callers to the business's fallback number, else a short "can't take calls right now" message; never silence. |
| AP4 | Number orders are approved by R1 approvers, never the requester, escalating to the owner after 48 hours. |
| AP5 | Spam labels: a manual "reported as spam" flag per number and "request a new number"; no new provider for now. |
| AP6 | Forwarding first; porting a number in is a tracked request handled by staff. |
| AP7 | Calls at once per business stay 10; peak use is shown; raising above 10 needs the owner. |
| AP8 | Synthetic test calls to Zella Voice owned test numbers, later, behind their own switch, first switched on by the owner. |
| AP9 | Every emergency call is acknowledged by a person within 15 minutes, otherwise on-call is alerted. |
| AP10 | Provider rates are owner only; other admins see usage, not rates. |
| AP11 | Platform AI changes roll out to 5% of live, non-regulated businesses for 48 hours, with an automatic hold on an evaluation or failure-rate regression. |
| AP12 | Admins with the content permission review the weekly call samples; the owner sees the weekly summary and every "wrong fact" verdict. |

## Locations (2 Dec 2026, accepted)

| # | Decision |
|---|---|
| LO1 | Locations follow the price list: Core 1, Nova 1 with up to 2 extra at $39, Apex 3 included with more at $39, Custom 5 included up to 10 with more at $20. |
| LO2 | Each location includes its own phone number in its price; extra numbers beyond one per location stay $15. |
| LO3 | Each location answers on its own number at launch; a main number where the AI asks which location comes later. |
| LO4 | When a location is closed, the AI offers the nearest open location and takes a message for the one called; no transfer to another location unless its destinations allow it. |
| LO5 | An extra location is charged by the day from go-live and stops at the period end. |
| LO6 | A downgrade below the location count is refused until the business chooses which locations to close or pause; never closed automatically. |
| LO7 | A location can go live without bookable staff, with a warning: it answers and takes messages, no bookings. |
| LO8 | Seats are per business. |
| LO9 | A business owner or admin adds a location within the limit; only the owner closes one, with typed confirmation; platform admins act through audited functions with a reason. |
| LO10 | The first location is named after the business by default, editable; "Main" shows only in admin screens. |
| LO11 | Existing members keep access to all locations; limits are set explicitly; new staff get a location picker. |
| LO12 | One texting registration per business covering every location's number. |
| LO13 | A closed location's number is held 30 days with a "this location has closed" message, then the business owner chooses keep, move or release. |
| LO14 | Pilot: one Apex business with two locations in different time zones, after the migration runs silently for 2 weeks with no change to what any receptionist knows; switched on by two people. |
| LO15 | The double-booking guard (resource exclusion constraint, DB-9) is built as part of Locations. |

## Architecture alignment (2 Dec 2026)

Standing instruction from the owner: every design and build follows `docs/ARCHITECTURE.md` and `ZELLA_VOICE_RULES.md`.
When anything collides with them, the team stops and asks the owner; nobody picks a side.

| # | Conflict | Decision |
|---|---|---|
| AA1 | R1, R2, AP4 against `NN-3` and Part 3 (owner approves live switches and money) | The owner and the owner's partner are both "owner" under the rulebook. **Only the two of them approve:** switching on, number orders, discounts above 10%, anything that costs money. Other platform admins can ask and do daily work, never approve. Replaces R1's "admins the owner adds can approve". |
| AA2 | R2 two-person switch on | Switching on needs **the owner and the partner**: one asks, the other approves. Neither switches on alone. Anyone may still switch off (R2). |
| AA3 | LO9 against `TEN-9` (only the business owner changes billing) | A business admin adds locations the plan already includes. A paid extra location needs the **business owner**. |
| AA4 | AP11 against Part 3 ("one business first") and `AI-15` | A platform AI change passes evaluation and is approved by the owner, goes to **one pilot business**, then 5% of live non-regulated businesses for 48 hours with an automatic hold on regression, then needs the **owner's approval again** before it reaches every business. |
| AA5 | AP12 against `SUP-1` and `PRV-3` | Call samples are masked (names and numbers), opening a transcript asks for a reason and is audited under a named permission, and regulated industries are never sampled. Cross-business call search also asks for a reason and is audited. |
| AA6 | `COM-11` test call against `NN-3` | A "Setup test calls" live switch, off by default, switched on by the owner and partner (AA2). When on, admins can place a test call only to the business's own number during setup; every test call is logged. AP8 synthetic calls keep their own switch. |
| AA7 | AP5 against the architecture's "spam-label monitoring" | AP5 stands; the architecture is updated in the build PR (`ARC-11`). |
| AA8 | Texting registration per number (architecture) against per business (LO12, built code) | Per business, covering every number (LO12); the architecture is updated in the build PR. |
| AA9 | Cross-business knowledge gaps against `TEN-8` | Cross-business views show counts per business and industry only; question text appears only inside one business. |
| AA10 | "Same as Main" against `ARC-6` | Settings resolve platform → industry → business → location → record; a location uses the business's setting unless changed for it. Screens say "Same as the business". |
| AA11 | Locations mock-up against `SUP-4`, AA1, `COM-5`, `BIZ-8` | Per-location go-live adds services, location knowledge and owner sign-off; a platform admin only submits a paid location for owner or partner approval; closure messages in sensitive industries are drafts a person approves; the LO14 pilot is a non-regulated business. |
| AA12 | R2 "anyone switches off" against REQ-ADM-16 (owner only) | **Only the owner or the partner turns a switch off.** Other admins see "Ask to stop", which alerts both at once. Replaces R2's "off: anyone". |
| AA13 | An admin asks to switch on | Both the owner and the partner approve. |
| AA14 | R4 number move against AA1 | Any admin prepares it; the owner or the partner approves, with consent and the 24 hour hold. |
| AA15 | AP4 48 hour escalation now that only the owner and partner approve | My call: after 48 hours the request reminds both of them again; nothing approves itself. |
| AA16 | Architecture lists Voice and numbers and Providers as separate admin pages against AP1 | My call: the architecture is updated to the one "AI and phone" area in the build PR (`ARC-11`). |
| AA17 | "Book anyway" lets any editor book over an appointment, against `DB-9` | Off by default. The business owner can turn it on for the team; each use is recorded. Double booking is otherwise blocked by the database. |
| AA18 | LO6 downgrade and paused locations | A paused location still counts against the plan and still bills (it keeps its number and future bookings). To downgrade, the business closes a location. |
| AA19 | Owner's notes (2 Dec 2026): double booking, two businesses, time zones | (1) One staff member, chair or room can't be booked twice at the same time; **different stylists, and different restaurant tables, of one business can book the same time** (owner confirmed, `DB-9`); the same table twice, or a combination using a booked table, is refused. (2) Two businesses booking the same time both succeed, and each one's automations act on its own booking only. (3) Automations run in each business's own time zone, and a location's own zone when it has one (REQ-LOC-07). Each is pinned by a named test in `tests/owner_scenarios`. |
| AA20 | "Every automation should work according to that business's time zone" | **Every** automation (reminders, missed-call texts, callbacks, lead calls, follow-ups, check-ins, review requests, waitlist offers, marketing, daily summaries, scheduled reports, "today", opening hours) is planned on the business's time zone, or the location's when it has its own. Kept on top (owner chose "keep both", `COM-3`): when the customer's own time zone is known, nothing reaches them before 7 AM or after 9 PM there; it moves to the nearest allowed time, never dropped. |
| AA21 | Which clock decides each message's allowed hours (`COM-3` said the recipient's) | **The business's own time zone** (the location's when it has one): "the automation will act according to that specific business time zone". Each message type keeps its window (calls in opening hours, reminders 07:00 to 21:00, other service and marketing 09:00 to 19:00) on the business's clock. The AA20 night check in the customer's own zone stays on top, and calls also meet US calling-time rules. `COM-3` text updated in PR #178. |
| AA22 | A reminder that can't fit (booked 10 PM for 8 AM) | Reminders follow how far ahead the booking was made (`COM-15`): booked for now, no reminder (the confirmation is enough); booked the day before, one; booked days ahead, two. A reminder that can't land in its window before the visit is skipped with its reason recorded, never sent at night. |
| AA23 | A time zone on each person's profile against `DB-10` and AA21 | **Display only.** Business screens stay on the business's clock and name it once ("Times in Eastern Time"); the person's own time shows beside it when it differs ("9:00 AM ET, 6:00 AM your time"). The platform admin, which has no business clock, uses the person's zone, labelled. It never decides "today", day or month totals, what a picked date means or opening hours. |
| AA24 | How a business pays for a paid extra location or number (2 Dec 2026) | Added as their own lines on the business's existing Stripe subscription ("Extra location", $39 a month, $20 on Custom; "Extra number", $15 a month; a location's own number is included). **Charged prorated at go live** for the days left in the period, then on every monthly bill (LO5). After the owner or partner approves (AA1), **the business owner sees the exact amount and confirms** (TEN-9, like a plan upgrade); only a paid invoice adds it; a failed card changes nothing and says why. Closing or releasing stops the line at the period end, no mid-period refund. Nothing is charged while payments are off. |
| AA25 | Night check against replies (`COM-3`, AA20) | Supervisor's call on the recommended option, owner may change it: replies to the customer's own message and confirmations of a booking they just made go at once, any hour (`COM-3`). The 07:00 to 21:00 night check covers everything Zella Voice starts itself. |
| AA26 | Calling hours that never overlap the customer's 07:00 to 21:00 | Supervisor's call on the recommended option, owner may change it: no automated call; marked "no allowed time" and a staff task is created (`AUT-4`, nothing silently dropped). |
| AA27 | Date style in emails and PDFs (`BRD-3`) | American style everywhere, "Feb 1, 2027", in every email, PDF and screen, changed at once. |
| AA28 | Location and number email wording (P1 to P15, `docs/admin/EMAIL_DRAFTS_LOCATIONS.md`) | Approved together with the new email design, not before (`COM-9`). |
| AA29 | The "your data has been deleted" email (M18) when the purge removes the owner's address | Sent to the owner's email **just before** the purge runs: what will be deleted and that it is final. Then the address is deleted with everything else; only the audit record stays (PRV-4, PRV-5). |
| AA30 | Legal line in every email footer | The legal name is **Zella Voice LLC**. The postal address is still to come from the owner; until then the footer shows the legal name only, and the address is a go-live checklist item. |
| AA31 | Ownership transfer (M12) | The current owner asks and confirms with a code sent to their email (SEC-18); the new owner must accept; a 48 hour wait that the current owner, the Zella Voice owner or the partner can cancel; afterwards the old owner stays as an admin. Audited. |
| AA32 | Support access (M13) | Needs a ticket and a reason; lasts 2 hours; only admins with the support permission open it; read only; the business owner is emailed at once and can close it; no prior approval (SUP-1, TEN-6). Impersonation stays later (C5, SUP-2). |
| AA33 | Texting registration and pauses (M10, M11) | The "needs a change" email shows no fix-by date (carriers give none). Build a per-business texting pause for carrier spam flags; only the Zella Voice owner or partner switches it back on; its email (M11) then sends. |
| AA34 | Emergency not acknowledged (M6) | Supervisor's call: the email is checked again just before sending and withdrawn if the call was acknowledged meanwhile (NN-11). |
| AA35 | Ownership transfer details (AA31) | The new owner must already be a member of the business. A request nobody accepts expires after 7 days, with an email to both people. |
| AA36 | Email wording for ownership transfer (requested, code, accepted, completed, canceled, expired), support access opened and "industry update applied" (claude/waiting-email-features) | Approved as written (`COM-9`). |
| AA37 | Business Billing tab redesign ("too plain, separate tables, unorganised") | Next bill: Stripe's exact preview, labelled, says so while payments are off. Discounts and price differences visible to all billing admins; costs and margins still owner and partner only (O3). Admins may send the existing "update your card" email, at most once a day, audited. Setup progress moves off this tab to the business Overview. Supervisor's calls: status words follow BIL-6 (Paid up, Payment failed, Read only, Paused, Canceled); disputes visible to billing admins; credits out of scope (no credit feature exists). |
| Merge note | Number orders and Locations | `zella_number_order_approvers.sql` (claude/aiphone-backend, owner or partner) is applied before the Locations number functions; the Locations branch still carries the older owner-only `zella_number_order_decide`. |

The rulebook text for AA1, AA2, AA10, AA12 to AA14 is proposed in https://github.com/singhdhruv525-source/Zella-AI/pull/178 for the owner to merge.

## Mock-ups approved (2 Dec 2026)

| # | Decision |
|---|---|
| MA1 | The AI and phone mock-up (https://claude.ai/artifact/4WuoiYZHxNy389Z3qysFMb) is approved as the design to build ("Go ahead"). |
| MA2 | The Locations mock-up (https://claude.ai/artifact/QP3PV7L2r6v7QGkzwm5nT9) is approved as the design to build ("Go ahead"). |
| MA3 | The pop-up system mock-up (https://claude.ai/artifact/65QE2tHZypQ7m1uEa7xZeu) is approved ("I like the side pop up now"): the owner liked the "Applied to every pop-up" tab most: its 7 side panels and 3 dialogs are the reference for every pop-up (Direction A's wide panel only where a live preview helps), lively, no plain text, one shared component for every side panel, dialog and phone sheet in the admin (`ARC-7`, `UX-15`). |
| MA4 | The email and PDF mock-up (https://claude.ai/artifact/Pe3Q9Sk55x9rzMT5He2H1R) is approved, wording included (AA28), with all seven recommendations: PDFs linked with a signed link that expires after 7 days, never attached; Stripe's PDF for invoices and credit notes, ours only for receipts and confirmations; start with a printable page, no PDF library yet (ARC-10); one neutral wording for every industry (COM-5, BIZ-10); both logos served from the app's own domain; Gmail dark mode accepted as it is; usage alerts at 80% and 100% (BIL-5, fix ARCHITECTURE §28). Open copy choices use the mock-up's defaults: the confirm-a-charge link works 24 hours; the pack refund line waits for the owner's wording. |
| MA5 | The business Billing tab mock-up (https://claude.ai/artifact/31DinFt4Lp1mGXF87deqZ7) is approved. On phones, everything below the standing band and Needs attention opens as collapsible sections (supervisor's recommendation, approved with the mock-up). An open dispute shows in Needs attention and on its invoice but doesn't change the standing word. |
| MA6 | The top-tabs mock-up (https://claude.ai/artifact/B6Xdt3GjHzmdJwgJDR1ZAQ) is approved: wherever an admin page has a second sidebar it moves to a top header band plus one pinned row of grouped tabs, and the content gets the full width (business page, setup wizard as a top stepper, price list, plan detail, Settings, Industries). Screens that already use top tabs get the same pill style. Tab names stay as they are ("Phone and integrations" not shortened); the row scrolls sideways when narrow. |

Build order for both: backend first (isolated databases only), then the builder; nothing is applied to production without
the owner's approval of that specific change.
