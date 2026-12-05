## What

#693, the decision log, was merged. This follow-up records the owner decisions of 5 Dec 2026 that came after it, with the same layout and places:

| D | Decision | Where built |
|---|---|---|
| D-201 | When a business has paid its early bill, the renewal hour belongs to the new period and is never charged as overage. With automatic payment on, usage after the renewal moment moves into the new period once Stripe confirms. G-44 is a go-live blocker. | #689 (design), #703 |
| D-202 | An uncollectible plan bill shows "This bill can't be paid here. Contact Zella Voice support and we'll sort it out with you." Support works through the bill with the business; no outcome is promised (BRD-5). Since D-217 a paused business resumes through the checkout. | #702 |
| D-203 | Revoking supabase_admin's default function grants from anon and authenticated, with the grants added to the version fingerprint, joins the small-PR queue. Applying it to production needs its own approval. | queued |
| D-204 | The gaps from the entry-point authentication sweep are fixed as small PRs after the payment-stop series. | queued |
| D-205 | Held: outbound calls use one shared Vapi assistant and number today (G-45). The owner's plan is one personal Vapi assistant per business; the scope question is held until the current work is done. | held |
| D-206 | While paused for non-payment, Buy for add-on packs is hidden, with a line saying it comes back once paid. | not built |
| D-207 | A paused owner or admin gets a Contact support button in the payment alert, pre-filled "Billing: paused for payment"; the main action for an uncollectible bill. | not built |
| D-208 | CRM pages not yet updated for the payment stop are swept in a follow-up PR; the payment-stop switch stays off until every page is swept; meanwhile they show "Nothing was saved". | follow-up PR |
| D-209 | While paused, Zella Voice refuses every customer-facing text and email, a manual "Send again" included; only opt-out and consent messages still go (NN-8). A business forwarding its own number can still call or text from its own phone, outside Zella Voice. | not built |
| D-210 | While paused, the server refuses add-on pack purchases and auto reload; the only payments are the plan bill or a chosen plan. | not built |
| D-211 | An invitation sent before the pause can still be accepted while paused; the person joins view only. | not built |
| D-212 | While paused, cancelling a pending invitation and disconnecting a calendar or integration are allowed. | not built |
| D-213 | While paused, the owner can change the fallback number through one narrow control. | not built |
| D-214 | The Auto pay off dialog drops "Your bill is ready to pay 7 days before your renewal date" until D-138 is built. | #702 |
| D-215 | Under D-209, social message replies and public review replies count as customer messages and are refused while paused. | not built |
| D-216 | While paused, the billing page shows the three plans; the owner chooses one and pays, and service resumes on it. Packs are not a way back. | not built |
| D-217 | A paused business resumes through a prepaid checkout on its billing page (Core, Nova, Apex, Custom plus add-ons, running total), not by paying an invoice; resumes at once on the chosen plan, a downgrade included; updates D-210 and D-216. | its own PR after the payment-stop series |
| D-218 | With automatic payment off and not paused, from 7 days before renewal the billing page offers the same prepaid checkout and an emailed link; paying before the renewal date keeps service on the chosen plan. No separate plan bill. Updates D-138; changes D-137, D-143, D-144, D-201 and D-214. | payments PR |

Updated entries:
- **D-152:** the paused notice now reads "Calls are going to the business's fallback number" (it said "own phone"). The stop's reason is shown to owners and admins only.
- **D-76:** reconfirmed. During a payment stop, calls go to the fallback number given at creation or sign-up.
- **D-149:** reconfirmed. All screen work goes through the 4-step screen team.

Recorded in `docs/DECISIONS.md`, `docs/ARCHITECTURE.md` §23.1g, `docs/MEMORY.md` and `docs/PRODUCT.md` section 19. Before taking the numbers I checked every remote branch updated in the last day. D-201 and D-202 match the payments lead's use, and no branch uses D-203 or higher (or D-206 or higher, checked again for the second commit).

## Checks

The log has 218 decision sections, numbered 1 to 218, and no long dashes. Docs only; no code, migration or live change. Rollback: revert the commit.

Rules: `DEC-3`, `AGT-9`, `ARC-11`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
