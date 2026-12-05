# R11 design v2: Upgrade plan (admin) and the owner's Pay for the upgrade (CRM), D-159 to D-161

Replaces `design/R11.md`. On the CURRENT `docs/DESIGN_SYSTEM.md` (origin/main) and conduct 14, 28; checked against
`design/rules-check-admin-patterns.md`. Words: `ux/R11-words.md` FINAL (writer).

## Mock-up build (conduct 28)
(a) the real admin business page, Billing tab, in the admin shell with TopTabs and PillTabs (Billing selected), the
upgrade opened as the real `Popup`; (b) the real CRM, Settings > Billing and subscription, in the CRM shell. Stand-in
data through the pages' hooks; states by scenario; no controls bar.

## (a) Admin: Upgrade plan (owner-reviewer recheck applied)
**Entry:** a `ManageMenu` item "Upgrade plan" (bold label + one line: "Move to a higher plan; the owner pays the
difference now"), and also a `.owner-secondary-button.sm` "Upgrade plan" on the Billing tab's plan card.

**Pop-up:** `Popup` side panel, narrow 480, tint `apex` (plans, money), icon `upgrade`, eyebrow business name with the
plan chip ("Nova"), title "Upgrade plan". Full screen on a phone with the drag strip and the sticky footer.
- Neutral info note (A8): start only while the business owner is on the phone (D-161). Payments off: the same note
  says it is a dry run.
- **Plan choice:** a radiogroup of compact rows (plan name, price a month, two key limits), higher plans enabled, the
  current plan with a "Current plan" chip and no radio, lower plans disabled with the D-160 line. (PlanCards don't fit
  480px; compact rows instead.) "Ask for a Custom plan" `.owner-link-button` under the rows.
- **Now and After:** `BeforeAfter` for each limit that changes (Now: Nova, After: Apex).
- **Money:** `Receipt` (apex band): big "Today $84.12" (exact, server), lines (the rest of this period at the new
  price, the setup fee difference, credits), the new monthly price; the card it is charged to.
- **Validity:** the footer's `FootNote` "Valid until 2:41 PM"; when it passes the FootNote turns red "This price
  expired", the Receipt greys, and the primary becomes "Get a new price".
- **Footer:** `CloseButton` "Cancel" left; primary "Send to the owner to pay" right. Pressing it opens
  **`GuardConfirm`** (ConfirmPopup preset): reason (who called and when), the typed word if the server wants one, and
  a new authenticator code when the server asks (SEC-18).
- **Waiting (in the same panel):** a short `Timeline`: Started by you (done, midnight) -> Waiting for the owner to pay
  (now, coral) -> Paid (to do); "Last checked 2:27 PM" as the FootNote; updates by itself (polite live region on state
  change only). Outcomes: `Done` check "Paid. Harbor Hair Studio is now on Apex."; red `Alert` for Failed ("The plan
  didn't change.") with Start again; neutral `Alert` for Declined and Expired with Start again; a warning line for
  "Couldn't check just now" (keeps the last state). While waiting the footer has "Close" (keeps waiting) and a quiet red
  "Cancel this upgrade" (A12) opening a ReasonConfirm (danger) with "Back" / "Cancel this upgrade".
- **Billing tab hint:** "Upgrade waiting" (warning chip beside the tab name, part of its name) while one is pending.

## (b) Business owner: pays on the existing CRM pay page (owner-reviewer recheck)
No new CRM layout. The in-app notice opens the existing CRM pay page (`BillingPayRoute`, GlassCheckout) for the
prorated upgrade invoice: the same receipt, "I agree" box, card handling and states, with only the upgrade's lines and
words (writer): "Upgrade to Apex", today's amount, then the new monthly price, "Pay within 15 minutes" with the
validity time. "Not now" is the pay page's existing way out, worded by the writer ("Skip this upgrade?" -> "Upgrade
skipped. Your plan stays Nova."). Expired: the pay page's expired state with no new price for the owner. CRM: function
and truth only (conduct 16); look from the industry configuration later (conduct 29).
