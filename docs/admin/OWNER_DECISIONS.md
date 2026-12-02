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
