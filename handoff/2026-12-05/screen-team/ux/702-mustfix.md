# #702 must-fix list (UX writer), head 08caad33

Full review with should-fix items: screen-team/ux/702.md. Glossary: screen-team/ux/glossary.md.

1. M1 (UX-1, NN-11, NN-6): "service is stopped" must come from the server's stop state (zella_payment_stop_state
   `paused`, as #683 reads it), never from the browser clock. While payment_stop_live is off (D-125) nothing stops.
   - Stop in force: "Your bill wasn't paid by your renewal date, so your service is paused. Pay it now to turn it back on."
   - Date passed, stop not in force or not known: "Your renewal date has passed and your bill isn't paid yet. Pay it now to keep your service on."
2. M2 (BRD-4): one word for the state with #683 ("Paused for payment"). Recommended "paused"; OPEN with main
   because D-137 says "stops". Until main answers, keep whichever word #683 ends with.
3. M3 (UX-10): before the renewal bill is issued, don't ask the owner to pay it:
   "Your plan renews on Jan 5. Your bill will be ready to pay on Dec 29." (or "...7 days before then." if the date
   isn't in the data). After it is issued: "Your plan renews on Jan 5. Pay your bill by then to keep your service on."

## Added after the designer's review (design/702.md), same head

4. Name what stops (D-137, D-138), and never use "it" for both the bill and the service:
   - Dialog rule (replaces autopayOffRule, with main's OK on the pinned sentence): "Your bill is ready to pay 7 days
     before your renewal date. If it isn't paid by your renewal date, your AI receptionist and automations pause until
     it is."
   - Lead, before renewal, bill issued: "Your plan renews on Jan 5. Pay your bill by then to keep your AI receptionist and automations on."
5. The three lines the designer asked for (replace M1's two sentences):
   - Stop in force (server says paused), alert style: "Your bill wasn't paid by your renewal date, so your AI
     receptionist and automations are paused. Pay the bill under Invoices to turn them back on."
   - Renewal date passed, bill open, server hasn't paused anything (neutral): "Your renewal date has passed and your
     bill isn't paid yet. Pay it under Invoices to keep your AI receptionist and automations on."
   - Renewal date passed, no payable bill listed yet (neutral): "Your renewal date has passed. Your new bill will
     appear under Invoices shortly. Nothing is paused."
     (Only say "Nothing is paused" if the server's stop state says not paused; if it isn't known, drop that sentence.)
6. Next payment line (S1 promoted, it repeats the date three times on screen): show the lead "Your plan renews on
   Jan 5." and the line "Next payment: $249. Auto pay is off, so pay it by your renewal date." Never repeat the date.

## Words for the owner-reviewer's MUST list (owner/702.md), same head

7. Turn Auto pay off dialog (owner MUST 1 and 2, D-140, D-141, UX-6):
   - Title: "Turn Auto pay off?"
   - Body: "You'll pay each bill yourself. Your bill is ready to pay 7 days before your renewal date. If it isn't
     paid by your renewal date, your AI receptionist and automations pause until it is."
     With real dates when the server gives them: "Your next bill will be ready on Nov 23. If it isn't paid by
     Nov 30, your AI receptionist and automations pause until it is."
   - Loss line (own paragraph): "Auto reload turns off too. Your minutes and texts won't top up on their own."
   - Reason field label: "Why are you turning Auto pay off?" Hint: "Required. Only Zella Voice sees this."
     If it's a choice list: "I prefer to pay each bill myself", "My card keeps getting declined",
     "I'm planning to change or cancel my plan", "Something else" (then a text box "Tell us more").
     Missing reason, inline: "Choose a reason to continue."
   - Buttons: "Keep Auto pay on" (dismiss), "Turn Auto pay off" (confirm). Busy: "Turning off…".
   - Turn on dialog buttons, for the same reason: "Keep Auto pay off" / "Turn Auto pay on".
8. Past due alert while stopped with Auto pay off (owner MUST 3): remove "A payment didn't go through." in that
   state; the lead (item 5) already says it. Keep the alert only when a charge actually failed (Auto pay on):
   "Your card payment didn't go through. Pay the bill below, or update your card."
9. Stopped: primary button in How you pay (owner MUST 4): "Pay $249 now" (amount from the server's invoice).
   Busy: "Opening payment…". If the server can't name the invoice, no button and the item 5 line.
10. Owner MUST 5 (early bill not built yet): until G-03 shows the bill, any sentence that promises it must be
    conditioned on an issued bill. Without one: "Your plan renews on Nov 30. Your bill will be ready to pay
    7 days before then." Never "Pay your bill by then" with no bill listed.
11. Owner SHOULD, ahead of renewal with the bill issued (replaces item 6 when the bill exists):
    "Your next bill, $249, is ready. Pay it by Nov 30 to keep your AI receptionist and automations on."

12. Main decided "paused" (Q1): every "stops/stopped" in this PR's UI becomes "pause/paused" as in items 4, 5 and 7.
    The stopped lead also says where calls go: "...so your AI receptionist and automations are paused. Calls go to
    your fallback number. Pay the bill under Invoices to turn them back on." (no-number and not-known variants in glossary).

13. Stale payment stop read (re-read failed; the panel keeps the last answer): show it (UX-1, stale = last data plus a
    warning), in the existing note style under the "How you pay" lead:
    "We couldn't check just now whether your AI receptionist and automations are paused, so this may be out of date."
    Button: "Check again" (busy "Checking…"). Never claims "not paused" on a failure.
    CORRECTION (designer, DESIGN_SYSTEM "Try again for a failed load or step"): the button is "Try again", busy
    "Trying again…". The existing Auto pay line's "Check again" should become "Try again" too (same rule, BRD-4).

14. Paused alert, unpaid bill Stripe marked uncollectible (listed "Unpaid", no Pay now): next step sentence after
    "...Calls go to your own phone.":
    "This bill can't be paid here. Contact Zella Voice support to pay it and turn your AI receptionist and automations back on."

14 (replaced by D-202, owner): "This bill can't be paid here. Contact Zella Voice support and we'll sort it out with you."
Signed off on condition: the paused alert's "Calls go to your own phone." becomes "Calls go to your fallback number."
(D-76; same words as #683, BRD-4).
Also: the Turn Auto pay off dialog's "While they're paused, calls go to your own phone." becomes "...calls go to your
fallback number." #702 depends on #683 shipping its "fallback number" words with or before it.
