# R11 words: change a business's plan from the admin dashboard (D-116)

Words for the screen team (step 3), from owner/R11.md. Admin business page > Billing tab > "Change plan" for a
business paying through Stripe. Draft until the designer's R11 design exists. Waiting on main: L5 (how long an upgrade waits for the owner; {7 days} is a placeholder), L1 (who confirms an
upgrade; these words assume (a), the business owner confirms and pays in the CRM), L2/D-78 (web CRM access after a
downgrade), L3 (downgrade over a limit), L4. Every amount, date and limit comes from the server (Stripe preview or
price list); none is computed in the page. Money: "$249" for whole dollars, "$249.50" otherwise. Glossary: ux/glossary.md.

## Pop-up / page "Change plan"

| Element | Words |
|---|---|
| Title | Change {business name}'s plan |
| Intro | Pick a plan. Prices come from the price list. The business owner confirms and pays any upgrade in their app. |
| Plan cards | {Core / Nova / Apex}, "{$249} a month" (or "a year"), then the limits: "{1,000} AI minutes a month", "{500} texts a month", "{3} team seats", "{1} phone number" |
| Current plan marker | Current plan |
| Interval (fixed text) | Billed monthly. Changing between monthly and yearly isn't available yet. |
| Custom link | Ask for a Custom plan (opens the existing Custom request) |
| Usage hint (owner SHOULD) | Last 2 months: about {3,100} AI minutes a month. {Nova} includes {1,000}. |
| No plan picked | Pick a plan to see what changes. |
| Same plan picked | This is the current plan. Nothing to change. |
| Load failed | Plans didn't load. Nothing changed. Try again. |

## Money summary, upgrade (owner MUST 3)

| Element | Words |
|---|---|
| Heading | What the business pays |
| Today line (an estimate, owner MUST 10) | About {$84.20} today if confirmed now. The business owner sees the exact amount when they confirm. |
| Today breakdown | The rest of this period at the new price{, plus the {$100} setup fee difference}{, less {$30} for add-ons {Nova} includes}. |
| From line | From {Jan 5}: {$449} a month. |
| Estimate time line | Estimated at {2:41 PM}. |
| Stale estimate (older than 15 minutes, while the pop-up is open) | This estimate is out of date. (button "Update the estimate") |
| Refreshing | Updating the estimate… |
| Preview failed | The price couldn't be worked out right now. Nothing changed. Try again in a moment. |
| Owner step line | The business owner confirms and pays in their app, at the price shown when they open it. The plan changes only when that payment goes through. The change waits {7 days} for them (L5). |
| Early bill voided (D-143, server says the early bill exists and is unpaid) | The renewal bill already issued for {Jan 5} is voided, and a new one is issued for {Nova}. |
| Early bill paid (D-144) | The renewal bill for {Jan 5} is already paid, so the difference for the rest of the period is charged with this change. |

## Money summary, downgrade

| Element | Words |
|---|---|
| Today line | No charge today. |
| From line | From {Jan 5} (the next renewal): {$149} a month. |
| Refund line | This period isn't refunded. The business keeps {Apex} until {Jan 5}. |
| Early bill (D-143, issued and unpaid) | The renewal bill already issued for {Jan 5} is voided, and a new one is issued for {Core}. |
| Early bill already paid (server answer) | Use the server's words. If none: "The renewal bill for {Jan 5} is already paid. A Zella Voice owner needs to check this bill first. Nothing was changed." |

## What changes on a downgrade (owner MUST 4), list under "What the business loses"

- Limits: "Team seats: {5} to {3}. The business has {4} people." / "Phone numbers: {2} to {1}." / "AI minutes: {3,000}
  to {1,000} a month." / "Unused minutes carried over: up to {1,000} instead of {3,000}."
- Over a new limit (only from the server's answer, L3): "The business is over the new seat limit by {1}." then the
  server's outcome, for example "The extra seat stays as a paid add-on at {$15} a month." Never a guess.
- Add-ons the new plan doesn't sell: "{Review replies} stops on {Jan 5}, unless kept as a paid add-on ({$20} a month)."
- Web CRM access (D-78 open): refused for now with "Moving from {Apex} to {Nova} or {Core} waits for an owner decision
  about web CRM access. Nothing was changed." (or the server's word once decided)
- Nothing lost: "Nothing is lost. Every limit stays the same or goes up."

## Confirm (owner MUST 5)

| Element | Words |
|---|---|
| Reason | Reason (10 to 300 characters, kept in the audit log) |
| Reason placeholder | For example: the owner asked by phone to move to Nova from next month. |
| Raise-the-bill check box | I checked this with the business owner. They see the exact amount and confirm it before anything is charged. |
| Two step | Authenticator code (6 digits) |
| Upgrade button | Send upgrade to the owner |
| Downgrade button | Schedule downgrade |
| Busy | Sending… / Scheduling… |
| Dismiss | Keep current plan |

## Payments off (owner MUST 7), shown at the top and as the outcome

- Banner: "Payments are off. Changes are recorded as a dry run: nothing is charged and the plan doesn't change."
- Buttons while off: "Record dry run".
- Outcome: "Recorded as a dry run. Nothing was charged and the plan didn't change."

## Outcomes and the pending change (owner MUST 8); one pending change per business

| State | Status word | Line |
|---|---|---|
| Upgrade sent | Waiting for the owner | Upgrade to {Nova} is waiting for the business owner to confirm and pay. It expires on {Dec 12} if they don't. |
| Downgrade scheduled | Scheduled | Downgrade to {Core} is scheduled for {Jan 5}. |
| Upgrade paid | Done | Upgraded to {Nova} on {Dec 5}. |
| Upgrade payment failed | Failed | Upgrade to {Nova} failed: the payment didn't go through. The plan didn't change. |
| Owner didn't confirm | Expired | Expired: the business owner didn't confirm within {7 days}. The plan didn't change. |
| Canceled | Canceled | Change to {Nova} canceled. The plan didn't change. |
| Action on a pending change | | Cancel this change (pop-up "Cancel the change to {Nova}?", body "The plan stays {Apex}. Nothing is charged.", buttons "Keep the change" / "Cancel the change", success "Change to {Nova} canceled.") |
| Another change pending | | A change to {Nova} is already pending. Cancel it first to pick another plan. |

## Refusals (each ends "Nothing was changed.")

| Code | Words |
|---|---|
| INTERVAL_CHANGE_NOT_BUILT | Changing between monthly and yearly isn't available yet. Nothing was changed. |
| CHANGE_PENDING | A plan change is already pending for this business. Cancel it first. Nothing was changed. |
| SAME_PLAN | The business is already on {Nova}. Nothing was changed. |
| NOT_ALLOWED | Your admin role doesn't allow changing a business's plan. Nothing was changed. |
| TWO_STEP | Confirm it's you with your two step code, then try again. Nothing was changed. |
| PREVIEW_EXPIRED | The estimate went out of date before you sent it. Update the estimate and try again. Nothing was changed. |
| NOT_ON_STRIPE | This business doesn't pay through Stripe, so its plan is changed on the plan step instead. Nothing was changed. |
| Unknown / network | It isn't known whether the change was sent. Reload the page to check before trying again. |

## Business owner's notice (owner SHOULD)

- Upgrade waiting: title "Confirm your plan change"; body "Zella Voice set up a move to {Nova}. Open it to see the exact amount, then confirm and pay by {Dec 12}." Link opens the CRM confirm screen (not built yet, L1). No amount in the notice: it would be out of date.
- Downgrade scheduled: title "Your plan changes on {Jan 5}"; body "Zella Voice scheduled your move to {Core} from {Jan 5}. Questions? Contact Zella Voice support."

## Final, aligned with design/R11.md and owner MUST 10 (wins over the sections above)

| Element | Words |
|---|---|
| Panel title | Change plan for {business name} |
| Back link | Billing |
| Interval | Monthly (fixed), line "Changing between monthly and yearly isn't available yet." |
| Usage line | Usage, last 2 months: about {3,100} AI minutes a month ({Nova} includes {1,000}). |
| Summary heading | From {Nova} to {Apex} with Pill "Upgrade" / "Downgrade" |
| Upgrade today | Today: about {$84.20} if confirmed now |
| Upgrade note | The business owner sees the exact amount when they confirm. |
| Estimate time (replaces "Price valid until") | Estimated at {2:41 PM}. (text button "Update") |
| Stale estimate (after 15 minutes) | This estimate is out of date. Update it to see today's figure. (figures grey, primary disabled) |
| Loading | Getting the estimate… |
| Preview failed | The estimate couldn't be worked out right now. Nothing changed. (button "Try again") |
| From line | From {Jan 5}: {$449} a month |
| What changes heading | What changes |
| What the business loses heading (downgrade) | What the business loses |
| Check box (only when the bill goes up) | The business owner asked for this change. |
| Primary, upgrade | Send to the owner to confirm |
| Primary, downgrade | Schedule downgrade |
| Primary, payments off | Record dry run |
| Phone bar | "Today: about {$84}" or "No charge today", line "Estimated at {2:41 PM}", button "Details", then the primary |
| Pending: cancel | Cancel this change (confirm "Keep this change" / "Cancel this change") |
| Failed / Expired action | Start again |
| Costs disclosure (two owners only) | Costs |

## After the owner's answers (D-159, D-160); wins over everything above

### Admin screen: upgrades only (D-160)
- Removed from the admin: the downgrade money summary, "What the business loses", "Schedule downgrade", the D-78
  refusal, the downgrade outcome "Scheduled".
- Lower plan cards: shown greyed, not selectable, with the line under the cards:
  "Lower plans are chosen by the business owner in Billing and subscription, and start at the next billing period."
- Refusal if a lower plan reaches the server: DOWNGRADE_NOT_HERE "Lower plans are chosen by the business owner in
  Billing and subscription. Nothing was changed."
- Pending states left: waiting for the owner, done, failed, expired ({N days}, L5), canceled (by the admin or by the owner's "Not now").
  - Owner chose Not now: Pill "Declined"; line "The business owner chose not to upgrade to {Nova} on {Dec 6}. The plan didn't change."

### CRM confirm screen for the business owner (D-159), CRM > Billing and subscription
| Element | Words |
|---|---|
| In-app notice (opens the screen) | Title "Confirm your plan change"; body "Zella Voice set up a move to {Nova}. Open it to see the exact amount, then confirm and pay by {Dec 12}." |
| Page title | Confirm your move to {Nova} |
| Intro | Zella Voice set this up for you on {Dec 5}. Nothing changes until you confirm and pay. |
| Loading the price | Getting today's price… |
| Today line | Today: {$84.20} |
| Breakdown | The rest of this period at the {Nova} price{, plus the {$100} setup fee difference}{, less {$30} for add-ons {Nova} includes}. |
| From line | From {Jan 5}: {$449} a month. |
| Valid line (this is the exact price) | Price valid until {2:41 PM}. (text button "Refresh") |
| Expired price | This price expired. Refresh to see today's price. (figures grey, Confirm disabled) |
| What changes | {Seats: 5 to 10}, {Phone numbers: 2 to 3}, {AI minutes: 1,000 to 3,000 a month} |
| Early bill (D-143/D-144, server says so) | Same lines as the admin's, in "you" form: "Your renewal bill for {Jan 5} is voided and a new one is issued for {Nova}." / "Your renewal bill for {Jan 5} is already paid, so you pay the difference for the rest of this period now." |
| Card line | Paid with your {Visa ending 4242}. (button "Update card") |
| Primary | Confirm and pay {$84.20} |
| Secondary | Not now |
| Not now confirm | Title "Not now?"; body "Your plan stays {Core}. The move to {Nova} is canceled, and Zella Voice is told."; buttons "Go back" / "Not now" |
| Busy | Paying… |
| Paid | You're on {Nova}. {$84.20} paid on {Dec 5}. |
| Failed | The payment didn't go through, so your plan didn't change. Try another card or try again. (buttons "Try again", "Update card") |
| Not known | It isn't known yet whether the payment went through. Please don't pay again: this page updates on its own. |
| Expired (after {N days}) | This plan change expired on {Dec 12}. Your plan didn't change. Contact Zella Voice support to set it up again. |
| Canceled by Zella Voice | Zella Voice canceled this plan change. Your plan didn't change. |
| Payments off (dry run) | Payments are off, so nothing is charged and your plan doesn't change. (Confirm disabled) |
| Not the owner (admin, staff) | Only the business owner can confirm a plan change. |

### Kept for the CRM downgrade screen (L6, scope open)
The downgrade money summary, "What the business loses" list and "Schedule downgrade" words above are parked for that
screen, rewritten in "you" form when its scope is decided.

## Final labels, aligned with the revised design/R11.md (wins over everything above)

### (a) Admin "Upgrade plan"
| Element | Words |
|---|---|
| Billing tab button (was "Change plan") | Upgrade plan |
| Panel title | Upgrade plan for {business name} |
| Lower plan card note | Lower plans are chosen by the business owner in Billing and subscription, and start at the next billing period. |
| Estimate | About {$84} today if the owner confirms now. |
| Estimate note | The owner sees the exact amount when they confirm. |
| Refresh (no countdown) | Refresh estimate (busy "Refreshing…") |
| Check box | The business owner asked for this upgrade. |
| Primary | Send to the owner to confirm (payments off: "Record dry run") |
| Pending | Pill "Waiting for the owner"; "Upgrade to {Apex} is waiting for the business owner to confirm and pay. Sent by {name} on {Dec 5}. Expires on {Dec 12}." |
| Cancel | Cancel this upgrade (confirm title "Cancel the upgrade to {Apex}?", body "The plan stays {Nova}. The owner's request to confirm is withdrawn.", buttons "Keep this upgrade" / "Cancel this upgrade"; success "Upgrade to {Apex} canceled. The plan didn't change.") |
| Confirmed | Pill "Done"; "Upgraded to {Apex} on {Dec 6}. The owner paid {$84.12}." |
| Not now | Pill "Declined"; "The business owner chose not to upgrade to {Apex} on {Dec 6}. The plan didn't change." + "Start again" |
| Expired | Pill "Expired"; "The business owner didn't confirm by {Dec 12}. The plan didn't change." + "Start again" |
| Failed | Pill "Failed"; "The owner's payment didn't go through. The plan didn't change." |
| Sent success notice | Sent to the owner. They see the exact amount in their app and confirm it by {Dec 12}. |

### (b) CRM "Upgrade to {Apex}"
| Element | Words |
|---|---|
| Billing row | Upgrade waiting for you: {Apex}. (button "Review") |
| Title | Upgrade to {Apex} |
| Sender line | Zella Voice set this up for you on {Dec 5}. Confirm by {Dec 12}, or it expires. Nothing changes until you pay. |
| Boxes | What you get / What you pay |
| What you get rows | {Team seats}: {5} to {10} (one row per limit that changes) |
| Pay rows | Today: {$84.12} / From {Jan 5}: {$449} a month / Charged to your {Visa ending 4242} |
| Valid | Price valid until {2:41 PM}. (text button "Get a new price") |
| Expired price | This price expired. Get a new price to continue. (figures grey, Confirm disabled) |
| Loading | Getting your price… |
| Price failed | Your price couldn't be worked out right now. Nothing was charged. (button "Try again") |
| Primary | Confirm and pay {$84.12} (busy "Paying…") |
| Secondary | Not now |
| Not now confirm (owner-reviewer: Not now cancels the pending upgrade) | Title "Skip this upgrade?"; body "Your plan stays {Nova}. The upgrade is canceled and Zella Voice is told."; buttons "Go back" / "Skip upgrade"; result "Upgrade skipped. Your plan stays {Nova}." |
| No saved card | Add a card to pay. (button "Add a card") |
| Paid | Your plan is now {Apex}. {$84.12} paid on {Dec 6}. |
| Declined | The payment didn't go through, so your plan didn't change. Try again or use another card. (buttons "Try again", "Update card") |
| Not known | It isn't known yet whether the payment went through. Don't pay again: this page updates on its own. |
| Expired offer | This upgrade expired on {Dec 12}. Your plan didn't change. Contact Zella Voice support to set it up again. |
| Canceled by Zella Voice | Zella Voice canceled this upgrade. Your plan didn't change. |
| Payments off | Payments are off, so nothing is charged and your plan doesn't change. (Confirm disabled) |
| Not the owner | Your business owner can confirm this upgrade. |

## After D-161 (wins over everything above): the business asked, the owner pays at once, short pending window

- No {N days}. The pending upgrade lasts about 15 minutes (the server's time), then "Start again".
- Admin pending: "Upgrade to {Apex} is waiting for the business owner to confirm and pay. Sent by {name} at {2:41 PM}.
  It expires at {2:56 PM} if they don't."
- Admin sent notice: "Sent to the owner. They see the exact amount in their app and have until {2:56 PM} to confirm and pay."
- Admin expired: "The business owner didn't confirm within 15 minutes. The plan didn't change." + "Start again".
- Check box (D-161: only when the business asked): "The business owner asked for this upgrade." stays required.
- Owner's notice: title "Confirm your plan upgrade"; body "Zella Voice set up your move to {Apex}. Confirm and pay by {2:56 PM}."
- Owner's sender line: "Zella Voice set this up at your request at {2:41 PM}. Confirm and pay by {2:56 PM}, or it expires. Nothing changes until you pay."
- Owner's expired: "This upgrade expired at {2:56 PM}. Your plan didn't change. Ask Zella Voice to set it up again."

## FINAL after D-161 and the rewritten design/R11.md (wins over everything above)
No estimate, no {N days}. The admin and the owner see the same exact amount from the server. The plan changes only
when the payment succeeds.

### Admin "Upgrade plan"
| Element | Words |
|---|---|
| Banner (always, info) | Start an upgrade only while the business owner is on the phone with you. They pay in their app within 15 minutes, and the plan changes only once they've paid. |
| Today | Today: {$84.12} |
| Breakdown | The rest of this period at the {Apex} price{, plus the {$100} setup fee difference}{, less {$30} for add-ons {Apex} includes}. |
| From | From {Jan 5}: {$449} a month |
| Valid | Price valid until {2:56 PM}. |
| Price expired | This price expired. (button "Get a new price", busy "Getting a new price…"; primary disabled until then) |
| Reason placeholder | For example: Sam Lee called at 2:30 PM and asked to move to Apex now. |
| Check box | The business owner is on the phone and asked for this upgrade. |
| Primary | Send to the owner to pay (payments off: "Record dry run") |
| Busy | Sending… |
| Waiting box title | Waiting for the owner to pay {$84.12}. Valid until {2:56 PM}. |
| How the owner finds it | Ask them to open the Zella Voice app. A notice at the top, "Pay for your plan upgrade", takes them straight to it. |
| Last checked | Last checked {2:44 PM}. This updates on its own. |
| Couldn't check | Couldn't check just now. Trying again. (the last known state stays shown) |
| Cancel | Cancel this upgrade (confirm "Cancel the upgrade to {Apex}?" / "The plan stays {Nova}. The owner can no longer pay for it." / "Keep this upgrade" / "Cancel this upgrade"; success "Upgrade to {Apex} canceled. The plan didn't change.") |
| Paid | Paid. {Harbor Hair Studio} is on {Apex} from now. The owner paid {$84.12} at {2:47 PM}. |
| Failed | The owner's payment didn't go through. The plan didn't change. They can try again until {2:56 PM}. (after the window: Expired) |
| Declined (Not now) | The owner chose Not now. The plan didn't change. (button "Start again") |
| Expired | Expired. The plan didn't change. (button "Start again") |

### Owner's app
| Element | Words |
|---|---|
| Notice (top of the app) | Pay for your plan upgrade: {$84.12} for {Apex}. Pay within 15 minutes. (opens the screen) |
| Title | Upgrade to {Apex} |
| Sender line | Zella Voice set this up at your request at {2:41 PM}. Nothing changes until you pay. |
| Valid | Valid until {2:56 PM}. Pay within 15 minutes. |
| Primary | Pay {$84.12} now (busy "Paying…") |
| Secondary | Not now (confirm "Skip this upgrade?" / "Your plan stays {Nova}. Zella Voice is told." / "Go back" / "Skip upgrade") |
| Expired | This upgrade expired at {2:56 PM}. Your plan didn't change. Ask Zella Voice to set it up again. |
| Paid / Declined / Not known / Payments off / Not the owner | as in the D-159 table above |
