# Words for the paused for payment pattern (#682, #683, #702), for design/paused-pattern.md

CRM: truth and clarity only. Owners and admins: billing words allowed. Managers, staff, viewers: D-152 (no billing
words). Per reason banner words, stand alone lines and the receptionist card stay as in ux/683.md (FINAL sections).
New words below. Plain, serious (money and service kinds are never playful).

| Key | Owner and admin | Manager, staff, viewer |
|---|---|---|
| banner.uncollectible.title | Your plan bill is still unpaid. Calls are going to your fallback number. | (D-152 sentence) |
| banner.uncollectible.body | Your AI receptionist and automations are paused. This bill can't be paid here. Contact Zella Voice support and we'll sort it out with you. | |
| banner.action.pay (owner) | Pay now | |
| banner.action.support | Contact support | |
| banner.admin_line | Only an owner can pay. (with a name from the server: "Only an owner can pay. Ask {Morgan Hale}.") | |
| page_line (hidden writes, list hint) | Paused for payment. You can still see everything, but you can't add or change anything until the plan bill is paid. | Service is paused. You can still see everything, but you can't add or change anything right now. |
| refused_write (pages not swept yet) | Paused for payment. Nothing was saved. | Service is paused. Nothing was saved. |
| queue_label (#682 Pill) | Paused for payment | Service paused |
| inbox_selects description | the page_line of the role | the page_line of the role |
| drawer.optout_mode note | Paused for payment. You can still change opt outs. Other details can't be changed until the plan bill is paid. | Service is paused. You can still change opt outs. Other details can't be changed right now. |
| drawer.save (opt outs only) | Save opt outs | Save opt outs |
| addons.line (option 1, Buy hidden) | You can buy add ons again once your plan bill is paid. | (not reachable) |
| addons.warning (option 2, Buy kept) | Your AI receptionist and automations are paused. Buying an add on doesn't turn them back on; paying your plan bill does. | (not reachable) |
| alert.support_link (#702, other reasons) | Contact Zella Voice support | |
| support.topic prefill | Billing: paused for payment | |
| after_payment notice (owner, only after the server lifts the stop) | Paid. Your AI receptionist and automations are back on. | (banner simply goes) |

Note: "add on" is written "add-on"/"add-ons" (owner's allowed hyphen): use "add-ons" in addons.line and
"add-on" in addons.warning: "You can buy add-ons again once your plan bill is paid." / "...Buying an add-on doesn't
turn them back on; paying your plan bill does."

## FINAL after the backend check and the owner's decisions (5 Dec 2026); wins over the table above
- Shared line, owners and admins (banner body tail, page line after "Paused for payment."): "Most changes are paused
  until the plan bill is paid. Opt outs, support requests and billing still work." ("Opt outs", no hyphen, BRD-6)
- Staff, managers, viewers page line: "Service is paused. Most changes are paused right now. Opt outs and support
  requests still work." Banner: D-152 as updated ("...business's fallback number. Your owner has the details.").
- Banner bodies (owner, admin): past_due, paused_nonpayment, not known: "Your AI receptionist and automations are
  paused. {shared line}". No "after several tries", no "or update your card"; Pay now is the one way back (plus the
  plans, below). Uncollectible: D-202 with Contact support.
- PAYMENT_REQUIRED / PAYMENT_STOPPED refusal, never raw: owners and admins "Paused for payment, so this wasn't saved.
  Opt outs, support requests and billing still work."; staff "Service is paused, so this wasn't saved. Opt outs and
  support requests still work."
- #702 alert, past_due: "...Pay the bill under Invoices to turn them back on." (no "or update your card").
- #702 Auto pay off dialog: "If your bill isn't paid by your renewal date, your AI receptionist and automations pause
  until it is. While they're paused, calls go to your fallback number." (no 7 day line until D-138 is built)
- Add-ons: Buy hidden, line "You can buy add-ons again once your plan bill is paid." (option 2 words dropped)
- Choose a plan to continue (owner decision): title "Choose a plan to continue"; owner sub "Pay for any plan below and
  your AI receptionist and automations come back on, on that plan. Or pay your current plan bill under Invoices.";
  rows "{Core}", "{1,000 AI minutes a month, 3 team seats}", "{$149} a month", current marked "(current plan)";
  owner button "Pay and continue on {Core}"; admin sub "The owner can pay for any plan below to bring your AI
  receptionist and automations back on. Only an owner can choose a plan and pay." (no buttons). Staff: not shown.
- Hidden while paused: Send again (reminders, social and review replies), add-on Buy, Test your AI receptionist.
  Kept: Cancel invitation, disconnect a calendar or integration, the fallback number control.

## FINAL after D-217 (owner, 5 Dec 2026: prepaid; resume by paying through one checkout). Wins over everything above.
No "bill" or "invoice" wording for resuming.
- Shared line (owners, admins): "Most changes are paused until you pay to resume. Opt outs, support requests and billing still work."
- Banner titles + "Calls are going to your fallback number.": past_due "Your plan payment didn't go through.";
  paused_nonpayment / not known "Your plan isn't paid."; renewal_unpaid "Your plan wasn't renewed by your renewal
  date."; uncollectible "Your last plan payment couldn't be collected." Body: "Your AI receptionist and automations
  are paused. {shared line}". Owner button: "Pay and resume" (opens the checkout). Admin: "Only an owner can pay."
  + "Contact support". (D-202's "This bill can't be paid here..." no longer fits: the checkout works for every reason;
  Contact Zella Voice support stays as a quiet link. Flagged to main.)
- Receptionist card note (owners, admins): "Calls are going to your fallback number until you pay to resume."
- #702 alert tail: "Choose a plan below and pay to resume." Titles in the alert follow the banner's.
- Checkout card: title "Pay to resume"; owner sub "Choose a plan and any add-ons. When it's paid, your AI receptionist
  and automations come back on at once, on the plan you choose."; admin sub "Only an owner can pay. When the owner pays,
  the AI receptionist and automations come back on at once." (read only); legends "Plan", "Add-ons (optional)";
  current plan "{Nova} (your plan)"; Custom "Priced for your business by Zella Voice" / "Ask for a price"; add-on line
  "One time, for this month"; total "Total today: ${249}"; a lower or higher plan adds "You move to {Core} now.";
  Custom chosen: "Custom plans are priced for your business. Contact Zella Voice support to set one up." (no Pay);
  the one primary "Pay ${249} and resume".
- While paused: Pay now on invoice rows and the standalone Add ons card are hidden (history rows stay).
- Staff, managers, viewers: unchanged (D-152, no billing words).

## Held messages while paused (main, 5 Dec 2026): payment_stopped and payment_stopped_unconfirmed
Status word (DotText or Pill as the screen already uses) + one detail line. Owners and admins / managers, staff, viewers (D-152).

| Reason | Owner and admin | Manager, staff, viewer |
|---|---|---|
| payment_stopped, social reply (canceled) | Status "Canceled: paused for payment". Detail "Not sent, because service was paused for payment. It won't be sent later." | Status "Canceled: service paused". Detail "Not sent, because service was paused. It won't be sent later." |
| payment_stopped, review reply (skipped; text kept) | Status "Skipped: paused for payment". Detail "Not posted, because service was paused for payment. Your text is kept. Approve it again to post it." | Status "Skipped: service paused". Detail "Not posted, because service was paused. The text is kept. It can be approved again to post it." |
| payment_stopped_unconfirmed, social reply | Status "Check this reply" (warning). Detail "This reply may have gone out just before service was paused. Check it on {Facebook}. It won't be sent again on its own." | Same words (no billing words in them). |
Never "failed" for these (nothing went wrong with the message itself), never "sent" for the unconfirmed one (NN-11).
- Staff banner: no kicker (it repeated "Service paused Service is paused."); the D-152 sentence stands alone. The
  receptionist card and queue label keep "Service paused" as their status word.
