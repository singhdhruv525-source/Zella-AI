# Owner review (step 1): every screen a business sees while paused for payment (#682, #683, #702)

Reviewer: owner-reviewer, 5 Dec 2026. Read only. Builds on my earlier files `683.md` and `702.md` (their MUST items
stand unless changed here) and the team's `ux/683.md`, `ux/702-mustfix.md`, `design/682-683-fe5.md`,
`design/702-recheck.md`. fe5's page and control inventory (`screen-team/683-inventory.md`) did not exist yet when I
wrote this; I used the designer's sweep list instead. Check it against the inventory when it lands.

## Docs read

- DECISIONS (claude/decision-log): D-63, D-76, D-112, D-123 to D-126, D-131, D-132, D-136, D-137, D-152.
  **D-201 and D-202 are not in the log yet** (main is recording D-202); I used D-202's words from #702 ("This bill
  can't be paid here. Contact Zella Voice support and we'll sort it out with you."). D-152 in the log still says
  "own phone"; main says it is updated to "fallback number". I follow main.
- Payments architecture v2 A8 (two ways into "stopped") and A9 (resume on payment).
- `sql/zella_payment_stop_writes.sql` (#676): what the server allows while paused. Allowed: paying and billing
  (invoices, checkouts, **pack purchases**, auto reload settings, plan changes), legal duties, support and leaving
  (**support tickets and their messages**, data requests, exports, deletion requests), opt-outs and consent, own
  notifications and profile. Everything else a member writes is refused.
- Rulebook: P1, P4, P6, BIZ-5, NN-8, NN-11, TEN-9, UX-1, UX-3, UX-7, UX-10, UX-11, BRD-4.

## Decided points I build on

- D-76: calls go to the business's fallback number. Every paused screen says where calls go (glossary).
- D-152 (updated): managers, staff and viewers see only "Service is paused. Calls are going to the business's
  fallback number. Your owner has the details." No billing words. **The stop's reason (past due, renewal unpaid and so
  on) goes to owners and admins only** (main, 5 Dec 2026).
- D-124, D-132: what a paused business may still do (above).
- D-202: an uncollectible bill can't be paid in the app; the owner contacts support.

## MUST, per screen

### #683 banner (CRM shell)
1. Owners and admins: the title follows the reason (UX writer's FINAL table in `ux/683.md`: past_due,
   paused_nonpayment, renewal_unpaid, not known), plus the uncollectible case (D-202): "Your plan bill can't be paid in
   the app. Calls are going to your fallback number." and the D-202 sentence with a **Contact support** action instead
   of Pay now.
2. Managers, staff, viewers: exactly the D-152 sentence, kicker "Service paused", no reason, no amount, no Pay now.
3. Owner: one primary action, Pay now, opening the unpaid bill itself (not just the Invoices list). Admin: "Only an
   owner can pay" with the owner's name if the server gives it.
4. Never two paused messages on one screen: the banner, and below it at most the short stand-alone line on pages
   where writes are hidden.

### #683 hidden or disabled writes (every CRM page)
5. Rule: a write the server refuses while paused is hidden (or disabled with the reason), and the page shows the
   stand-alone line; a write the server allows stays (opt-outs, consent, own notifications, data requests, exports,
   support, billing). Hidden is not forbidden (UX-3): the server already refuses.
6. "Call" (a tel: link that records nothing) stays: the owner may still phone customers back.

### #682 callback queue
7. "Paused: plan payment needed" contains "payment". Under D-152 staff must see no billing words, and this label is
   visible to staff. Use one label for every role: "Paused for payment" is still a billing word. **Recommend**
   "Paused: service paused" for managers, staff and viewers and "Paused for payment" for owners and admins, or one
   neutral label for all: "Paused until service resumes". UX writer to pick; it must match the banner per role.
8. The label stays whole at 360 (designer checked) and on desktop.

### #702 billing panel (owners only; admins read only)
9. The paused alert per reason, as built (my PASS at c4db913d), plus the uncollectible case (D-202): no Pay now, no
   "will appear", the D-202 sentence, and **Contact support** as the one action. Hide "Update card" in the
   uncollectible case (a card can't settle it).
10. The Auto pay off dialog: as passed (reason field and Auto reload line are in G-21 and G-22).
11. Stale state: keeps the last answer with "We couldn't check just now..." and Try again (as built).

## Open points, for the owner (options and my recommendation)

**(a) Add-on packs ("Buy") during the stop.** The server allows pack purchases while paused (paying and billing).
But a pack doesn't bring calls back: the receptionist stays paused until the plan bill is paid, so an owner could pay
for minutes they can't use, and think they fixed it.
- Options: (1) hide Buy while paused, with "Add-ons can be bought again once your plan bill is paid."; (2) keep Buy
  with a warning line; (3) keep as is.
- **Recommendation: (1).** The one thing that restores service is paying the plan bill; nothing else should look
  like a fix (P6, UX-7). The server rule can stay as is (it is billing), the screen just doesn't offer it.

**(b) Contacting support from the alert.** The server allows a paused business to open a support ticket
(`support_tickets` and `support_ticket_messages` are on the allowed list in #676). The CRM has Help and support in
Settings.
- Options: (1) a **Contact support** button in the alert (uncollectible case: the primary action; other reasons: a
  secondary link) that opens the support request form, pre-filled with the topic "Billing: paused for payment" and no
  amounts; (2) a plain text line "Contact Zella Voice support in Settings, Help and support"; (3) email address only.
- **Recommendation: (1)** for owners and admins. Staff, managers and viewers don't get it (D-152: "Your owner has the
  details").

**(c) Every CRM page with writes in this round?** fe5 swept Calendar, Tables, Callbacks, Tasks, Waitlist, Check ins,
Leads, Customers, Inbox, Recurring visits, Resources. Not swept: Money, Records, Knowledge, Drafts, Team and access,
Approvals, Failed work, Attention, Integrations, Spam, Reviews, Automations, Receptionist settings, Dispatch, Settings
panels, the person drawer, the booking panel's Send again.
- Options: (1) all in this round; (2) this round the pages staff use daily (already done), the rest in a follow-up PR
  before `payment_stop_live` is turned on; (3) leave the rest, relying on the server's refusal message.
- **Recommendation: (2)**, with a hard rule in DEPLOY_ORDER: `payment_stop_live` is not turned on until every page in
  the inventory is swept. Meanwhile, any refused write on an unswept page must show the plain refusal ("Paused for
  payment. Nothing was saved.") and never a raw error (UX-10). This keeps #683 small without a lying screen reaching a
  real business.

## Order

1. Designer (step 2): this file plus the inventory; one paused pattern per role across banner, page line, queue label
   and billing alert.
2. UX writer (step 3): clickable mock-up for the owner, showing owner, admin and staff views, each reason, the
   uncollectible case, and the answers to (a) to (c).
3. Builders after the owner approves the mock-up.

## Update after the backend check (`screen-team/backend/paused-screens.md`, af315804cd595a916)

The backend checked 24 actions against the database with the stop on (13 allowed, 11 refused; 9 run on the isolated
server). This changes some words and adds server fixes. These are MUST items for the screens.

**Words the server doesn't back up (MUST, UX writer):**
1. "You can't add or change anything" is untrue: opt-outs, support requests, notifications, own profile and
   availability, data requests, exports, cancel and delete requests and billing still work. Use: "Most changes are
   paused until the plan bill is paid. Opt-outs, support requests and billing still work." (or the writer's shorter
   version), everywhere the old sentence appears (banner, page line, refusal).
2. "Your card couldn't be charged after several tries" (paused_nonpayment): the server doesn't know that. Drop it.
3. "Pay now, or update your card": updating the card isn't verified to end the pause. Drop "or update your card" from
   the paused words until it is; Pay now is the one way back.
4. The database's PAYMENT_REQUIRED message ("plan payment failed ... owner can pay") is wrong for renewal_unpaid and
   shows staff billing words (D-152). The screens must map it to the per-role words, never show the raw text; and the
   server message gets neutral words (#676).
5. "Calls are going to your fallback number": already gated (DEPLOY_ORDER: not live before D-131 #681 or G-37).
6. #702 "bill ready 7 days before renewal": already gated on #703 (D-138) in DEPLOY_ORDER 5b.

**Screen and server mismatches (MUST, builders):**
7. "Remove access" is shown but the server refuses it (PAYMENT_REQUIRED); D-132 allows removing a member. Fix the
   server in #676 (zella_offboard_member), keep the screen.
8. Invitation Send again: hidden on screen, but the server allows it (server key bypasses the guard). Fix the server
   (D-150, same follow-up as #705's MUST).
9. The booking panel's Send again for reminders and social messages: hide both while paused (owner decision (d)
   relayed by the backend check; a reminder ends skipped anyway and a social message would go out at once).
10. D-152 in #691: R12f re-creates `zella_payment_stop_state` without #682's role filter and its guard refuses #682's
    version. #691 must keep the filter (staff never get the reason). Blocks #691.

**Still going out while paused (for main, not the screens):** social replies (Meta outbox), social Send again and
public review replies; texts, emails and calls obey the stop. The backend sent main the questions on these, on
accepting an old invitation, cancelling invitations, disconnecting integrations and changing the fallback number.
