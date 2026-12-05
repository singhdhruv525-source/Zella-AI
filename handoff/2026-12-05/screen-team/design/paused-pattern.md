# Design (step 2): one paused-for-payment pattern across the CRM (#682, #683, #702)

From: `owner/paused-screens.md` (step 1, MUST 1 to 11, open points a to c), fe5's `screen-team/683-inventory.md`
(pages, controls, the server's allow list, 17f1cabf local), the CURRENT `docs/DESIGN_SYSTEM.md` (fetched; "CRM look",
"CRM polish", "Phone navigation", writing guide). CRM: function and truthfulness only (conduct 16), CRM components
only (the CRM keeps its own pop-ups and banners). Words: the UX writer (step 3) from `ux/683.md` FINAL and
`ux/702-mustfix.md`; quotes here are the decided words or placeholders. The open points (a) to (c) are drawn for the
owner-reviewer's recommendations and marked so the mock-up can show the alternative.

## 0. The pattern in one table (one paused message per screen, per role)
| Place | Owner | Admin | Manager, staff, viewer |
|---|---|---|---|
| Shell banner (every page except Invoices and payments) | reason words + where calls go; primary **Pay now** (opens the unpaid bill itself); uncollectible: D-202 words + **Contact support** instead | reason words + where calls go; "Only an owner can pay" (+ owner's name if the server sends it); **Contact support** secondary | D-152 sentence only, kicker "Service paused"; no reason, amount or action |
| Page line (pages with hidden writes) | the short stand-alone line, owners/admins version | same | the D-152-safe version (no billing words) |
| Callback queue label (#682) | the owners/admins label | same | a neutral label with no billing word (UX writer picks; owner-reviewer MUST 7) |
| Receptionist card / Today | "Paused for payment" | same | "Service paused" |
| Invoices and payments (#702) | the panel's paused alert by reason (as built) and the panel IS the message: the shell banner does not show on this page (MUST 4) | read only: the alert without Pay, with "Only an owner can pay" | not reachable (billing is owner/admin) |

## 1. Shell banner (#683), CRM `ba-banner`
- Danger tone for owners and admins, neutral (info) tone for the D-152 version (no money words, nothing to fix for
  them). Title line in the tone colour, body in body text colour (fixes my earlier note: the whole body was red).
- `role="status"` for the standing banner (not `alert`; my #683 should 2), placed first in the shell's banner region,
  above any other shell banner (it wins over "Couldn't check whether any callers are waiting").
- Actions: `ba-btn primary sm` Pay now (owner). Uncollectible (D-202): no Pay now; `ba-btn primary sm` Contact support.
  Admin: `ba-btn sm` Contact support (open point b), no Pay.
- Phone: actions full width under the text, 44px; the banner never covers the bottom bar.
- Pay now opens the unpaid bill's own pay page (`settings/billing/pay/<invoice>`), not the list (MUST 3).
- After a confirmed payment the banner refreshes at once (my #683 should 1: bump `refreshKey` on the pay page's
  confirmed state).

## 2. Hidden writes on CRM pages (#683 sweep)
- Rule (MUST 5): a write the server refuses while paused is hidden; the page shows the stand-alone line once, in the
  place the hidden primary action used to be (page header row) or as the list's hint line; never a second banner.
  Writes the server allows stay (opt-outs and consent, own availability and notifications, data requests, exports,
  support, billing, removing a member, the dispatch checklist, Send again for reminders and social messages).
- Look of the stand-alone line: the CRM's quiet note (`ba-muted` text with the `pause_circle` icon), one line on
  desktop, wraps on a phone; not a coloured banner (the banner above already carries the tone).
- Disabled instead of hidden only where a control also shows state the person needs to read (the Inbox selects):
  `disabled` with the line as its description (`aria-describedby`).
- "Call" (tel:) and "Text" (opens the phone's messages) stay.
- The person drawer (inventory: mixed): an opt-out-only mode while paused: the opt-out boxes stay editable, every other
  field shows as read-only text, and Save saves the opt-outs only.
- Pages not swept in this round (open point c, recommended option 2): until their follow-up PR, a refused write shows
  the CRM's existing error banner with the plain refusal (writer: "Paused for payment. Nothing was saved."; staff
  version without billing words), never a raw error; and DEPLOY_ORDER says `payment_stop_live` stays off until the
  inventory's "Not done yet" table is empty.

## 3. Callback queue label (#682)
Same place and size as built (its own line under the name at 360; the warning Pill on desktop). Two words by role
(owner-reviewer MUST 7); the writer picks them so they match the banner per role. The Pill keeps its warning tone.

## 4. Invoices and payments (#702), owners (admins read only)
- The paused alert by reason, as built and passed (`.zpay-alert.is-danger`), is the one paused message on this page
  (the shell banner is not shown here, MUST 4).
- Uncollectible (D-202): the alert ends with the D-202 sentence and carries **Contact support** as its one action
  (`ba-btn sm` inside the alert, opening Settings > Help and support > Support requests with the topic pre-filled
  "Billing: paused for payment", no amounts; owner-reviewer point b). "Update card" is hidden in this case (a card
  can't settle it). The bill row shows "Unpaid" with no Pay now (as built).
- Other reasons: Pay is on the bill's row (Pay now) as today; Contact support as a quiet text link
  (`ba-link`) at the end of the alert.
- **Add-ons while paused (open point a, recommended option 1):** the Add ons card stays visible with its prices, the Buy
  buttons are hidden, and the card's sub line is replaced by the writer's line (add-ons can be bought again once the
  plan bill is paid). Option 2 for the mock-up's alternative: Buy stays with a warning line above the list.
- Stale state: as built ("We couldn't check just now..." + Try again, directly under the paused alert).

## 5. Phone (360) and UXKIN
- Banner: text then actions full width, 44px; page line under the page title; queue label on its own line (as
  built); the billing alert's Contact support full width inside the alert.
- UXKIN references used for the pattern (account hold in subscription apps): DailyArt and Vocabulary "Canceling
  subscription", Airbnb and REKKI "Add a payment card": one status block at the top with one action, read-only content
  below it, no repeated warnings further down. Studied as patterns only.

## 6. States the mock-up must show (step 3)
Owner, admin and staff views; each reason (past_due, paused_nonpayment, renewal_unpaid, not known, uncollectible);
the banner on Today, Callbacks (queue label), Calendar (hidden writes + line), Inbox (disabled selects), the person
drawer (opt-out-only), Invoices and payments (the panel alert instead of the banner; Add ons with and without Buy);
the stale state; after a confirmed payment (banner gone, actions back). 360 and 1280, the default Zella Voice look and
Glass.

## 7. Update after the backend check (`screen-team/backend/paused-screens.md`, af315804cd595a916), 5 Dec 2026
- Allowed and kept visible: opt-out-only mode in the person drawer (any other field in the same save is refused, so
  the mode is required, as designed); Settings > Help and support; Delete account, Data requests, Export;
  Notifications; own profile and availability; Billing; Remove access (D-132; the server is being fixed to allow it).
- **Changed:** Send again for reminders and social messages is now **hidden** (owner decision d), not kept as in
  section 2. Invite and invitation Send again / Cancel hidden (Cancel pending Q3 with main). Buy for add-ons hidden
  (owner decision a): section 4's option 1 is now decided; drop option 2 from the mock-up.
- **Words to avoid** (to the UX writer): "You can't add or change anything" (some things still work: say "most
  things" or name what stays); "payment failed" for an unpaid renewal; any billing words for managers, staff, viewers
  (D-152); "after several tries"; "ready 7 days before your renewal" (D-138 not built).
- Open with main: changing the fallback number while paused (backend recommends one narrow control). If yes, it is the
  one Settings control left enabled on the receptionist page, with the page line explaining the rest.
- Owner-reviewer MUST additions (end of `owner/paused-screens.md`), all already in this section except one, now added:
  when the Settings panels are swept, Settings > Help and support (Support requests, Help center, System status,
  Feedback) stays fully usable while paused; it is also where the alert's Contact support lands.

## 8. Owner decisions of 5 Dec 2026 (relayed by main via the UX writer) and how they are drawn
- **Choose a plan to continue (new, owner's way back):** on Invoices and payments, directly under the paused alert,
  one SettingsKit `Card` "Choose a plan to continue", built from the existing CRM plan comparison (`PlanChanges` in
  `BusinessSettings.jsx`: the same `Table` columns Plan / Monthly / AI minutes / Team seats, the "Current" Pill) so the
  owner sees the same plan facts as on Plan changes. Each row's action: `zs-btn sm` "Pay and continue on {plan}";
  the row of the plan they are on gets the card's ONE primary (`zs-btn primary sm`), the others stay secondary (one
  primary per card, UX-7). The paused alert's own sentence points down to this card ("Choose a plan below..."), so the
  page still has one paused message. Phone: the table becomes stacked rows (plan name, price, two limits), the button
  full width under each, 44px. Admins: the same card with no buttons and the line "Only an owner can choose a plan and
  pay." Staff: not shown (they don't reach billing).
- **Add-ons:** Buy hidden (server refuses too); the Add ons card's sub line becomes the writer's line. Option 2 dropped.
- **Invitations sent before the pause** can still be accepted (joins view only); Cancel invitation stays visible.
- **Disconnecting a calendar or integration** stays visible (allowed).
- **Fallback number:** one narrow control in the receptionist settings stays editable while paused; every other
  control on that page hidden, with the page line above it naming what still works.
- **#702:** "ready to pay 7 days before your renewal" removed from the Auto pay off dialog until D-138 is built (the
  dialog is reworded by the writer).
- **Hidden:** social and review replies (customer messages), booking Send again, "Test your AI receptionist".
- **PAYMENT_REQUIRED** on unswept pages shows the per-role words.

## 9. D-217 (owner, 5 Dec 2026): prepaid, resume by paying one checkout. Replaces section 8's plan comparison
- **One "Pay to resume" card** (SettingsKit `Card`) on Invoices and payments, directly under the paused alert; the alert
  points to it; it is the page's one primary action. Built from existing billing parts, not a new layout:
  1. Plan choice: a radiogroup of the four plans (Core, Nova, Apex, Custom) as the CRM's option rows (44px+, round
     radio, plan name, price a month, two key limits), preselected to the current plan with its "Current" Pill; moving
     up or down is allowed.
  2. Optional add-ons: the existing add-on rows and consent from `billing/addons.js` (`addonRows`, `addonsTotal`,
     `consentHash`), checkboxes, each with its price.
  3. "Total today": one line, live, from the server's price for the chosen plan + add-ons (never computed in the
     browser beyond showing the server's figures).
  4. One `zs-btn primary` "Pay $249 and resume" (amount in the label), opening the existing pay page and checkout
     (`settings/billing/pay/...`, GlassCheckout) for that total; success only after the server confirms (UX-2).
  - Custom selected: the button is replaced by the text line pointing to Zella Voice support (with the Contact support
    link), no Pay.
- **Hidden while paused:** Pay now on invoice rows; the standalone Add ons card (its packs live in the checkout card).
- **Banner:** the owner's button is "Pay and resume", opening this card (scrolls to it / navigates to the page with
  the card focused).
- **Admins:** the same card read only (radios disabled, no button) with "Only an owner can pay." **Staff:** nothing.
- **Words:** no "bill" or "invoice" for resuming, anywhere (writer's last section).
- **Phone (360):** options stacked, the total and the primary pinned as the card's last block; the primary full width
  48px (`--zella-tap-primary`).

## 10. Held messages while paused (main's two server reasons), drawn
- Where: the existing status cell of each message's row (social replies, review replies) and its detail line; the CRM
  `Pill` with the word, as those lists already use.
- Tones (DESIGN_SYSTEM badge tones): "Canceled: paused for payment" / "Canceled: service paused" neutral; "Skipped:
  paused for payment" (and the staff version) neutral; "Check this reply" warning (something may need the person).
- The detail sentence sits on the row's second line (`ba-muted`), whole at 360 (wraps, never truncated, since it says
  what to do).
- The review reply says "Approve it again to post it" while Approve is hidden during the pause: the writer should add
  when ("...once service resumes"), or the person looks for a button that isn't there (UX-10). Sent to the writer.
- Uncollectible case: the mock-up shows both owner options, (a) the D-217 checkout and (b) D-202's support-only alert
  (`&variant=d202`), for the owner to choose; the design for each is section 9 and section 4.
