# #702 re-check (designer + owner-reviewer lists), 5 Dec 2026

**What I checked is NOT the PR head.** PR #702 still points at 08caad33 on GitHub. The fixes are local only, in the
engineer's worktree `scratchpad/fe-pay` at d0dafd11 (3 commits: merge of claude/payment-stop-renewal, 5db8a40f,
d0dafd11), unpushed. Checked from that worktree's diff and the engineer's shots
`scratchpad/payments/shots/fe2-702-{ahead,passed,paused,dialog-off}-{360,1280}.png` (looked at paused-360).

## Designer must-fix list (from 702.md)
| # | Item | Result |
|---|---|---|
| 1 | Paused only from the server's stop | PASS: `autopayOffView` shows "paused" only when `zella_payment_stop_state` says paused with reason renewal_unpaid; a passed date alone never claims a pause |
| 2 | Stopped state as an alert | PASS: `.zpay-alert.is-danger` (danger tokens, icon, role=status), lead stays factual ("Your renewal date was Nov 30, 2026.") |
| 3 | No "pay" without a listed bill | PASS: every "pay" line checks `hasOpenBill`; otherwise "Your bill will appear under Invoices shortly." |
| 4 | Release order in DEPLOY_ORDER | engineer says step 5b; not found in the diff I read (the DEPLOY_ORDER diff shows plan-step entries from the merged stack). Show me the line, or add it. OPEN |

## Owner-reviewer MUST list (owner/702.md)
| # | Item | Result |
|---|---|---|
| M1 | Reason when turning Auto pay off (D-140) | NOT DONE (waits for G-21's server field). Blocks merge per the owner-reviewer |
| M2 | Dialog says Auto reload turns off too (D-141) | NOT DONE: the off dialog doesn't mention Auto reload |
| M3 | No "payment didn't go through" with Auto pay off | PASS: that alert no longer shows when Auto pay is off |
| M4 | One clear way to pay in How you pay when paused | NOT DONE: the alert says "Pay the bill under Invoices". Design: put a primary "Pay $249 now" button inside the paused alert, opening the same invoice as the row's Pay now (server-chosen invoice); the Invoices row keeps its button |
| M5 | 7-day bill: words not promised before G-03 | PARTLY: the "ahead" line now says "Your bill will be ready to pay 7 days before then." when no bill is listed, which is true only after G-03. Needs the hard merge order (same as my item 4) |
| M6 | G-27 server stop | PASS (= my item 1) |

## New findings
1. **The branch now carries the whole payment-stop and plan-step stack** (31 files, +2411 lines vs 08caad33: plan step
   files, `usePaymentStop.js`, ...). When pushed, set the PR's base to `claude/payment-stop-renewal` so the PR shows only
   #702's own change; otherwise reviewers and CodeAnt review other PRs' code here (REL-5).
2. **Auto pay ON and the server says paused (failed card):** the panel shows only "Your card payment didn't go through"
   and nothing about the pause; Auto pay off with a paused reason other than renewal_unpaid shows no alert at all.
   Show the paused alert for any server stop, with words per reason (should).
3. Copy (to the UX writer): the paused alert says the receptionist is paused and then "Your AI receptionist isn't
   answering calls": the same fact twice.

## Verdict
Designer items 1 to 3 PASS; item 4 open. Owner-reviewer M1, M2, M4 not done; M5 needs the merge order. So: **3 must
open** for me (push the fixes to the PR, DEPLOY_ORDER line, M4 pay button in the alert) plus the owner-reviewer's M1
and M2. Re-check after the push.

## Post-build check at c627636b (base claude/payment-stop-renewal), 5 Dec 2026
Read: `payments/fe3-702-postbuild.md`, shots `payments/shots/fe3-702-*-{360,1280}.png` (looked at
paused-failed-autopay-on-360), D-76 in the decisions snapshot.
- One danger alert for every server stop reason, words per reason, no second (yellow) alert while paused: PASS.
- Lead "Your renewal date was Nov 30, 2026." while paused; never "renews on" a passed date: PASS.
- Past due with Auto pay off from the server's status, not the browser date: PASS.
- No "pay" line without a listed bill: PASS. DEPLOY_ORDER 5b names every reason, hard order kept: PASS.
- Pay button inside the alert: dropped by main's ruling (G-32). Not a fail.
- Phone targets (Update card, Pay now) 44px in the 360 shot; no sideways scroll: PASS.
**Verdict: PASS (0 must).**
One truth note for main (not a #702 fail; same words as #683): "Calls go to your own phone." follows D-76 (forward to
the business's own number). It is only true for a business that has that number; `zella_payment_stop_calls` ends the
call when none is set. If any business can be without one, the state read needs a field for it (raised on #683).

## Re-check at c4db913d (5 Dec 2026)
Web change since c627636b: `nextPaymentLine` returns nothing while the server's status is past_due (no deadline, no
passed date; the lead or the alert says what to do). Removes a line, adds no words or CSS; truthful (UX-1). The other
files in the diff are docs and the merged base's SQL, no UI. The c627636b shots still stand.
Verdict: **PASS (0 must).**

## Re-check at d3f2a5d6 (5 Dec 2026)
Change: the lead shows the renewal date for every paid plan status (active, past_due, renewal_due, paused_nonpayment);
past due and not paused with Auto pay on or unknown: "Your renewal date was <date>." once it has passed, never "renews
on" a passed date or "We'll charge" the card that just failed. Existing sentences only; no CSS. The browser date only
picks the tense ("was" / "renews"); the state (past due) comes from the server. Shot fe4-702-pastdue-autopay-on-360:
lead "Your renewal date was Nov 30, 2026." above the card-failed alert. PASS (UX-1, NN-11).
Known, unchanged, fixed on the page-states branch (already passed): Pay now / View / Buy 32px, Update card 36px.
Verdict: **PASS (0 must).**

## Re-check at b92159dc (5 Dec 2026): the stale payment-stop line
Shot `payments/shots/fe4-702-stop-stale-360.png`; engineer's measurements (contrast 0 fails, axe 0, target 46-59 x 48,
no sideways scroll at 1x, every look, 360 and 1280).
- Truthful: keeps the last answer and says it may be out of date (UX-1 stale state). PASS.
- Tone: `.zpay-alert` warning with `history` icon (not the green note). PASS.
- **Must 1 (DESIGN_SYSTEM writing guide, "Buttons"): the action is "Try again".** "One name per action: **Try again**
  for a failed load or step (never Retry)". This is a failed read, so "Check again" -> "Try again"; working state
  "Trying again…". (The UX writer's item 13 chose "Check again"; the design system is the owner's rule.)
- Should: the stale line qualifies the paused alert but sits above it, with Auto pay between them (360 shot). Put it
  directly under the paused alert (or as that alert's last line) so the reader sees the fact, then that it may be out of
  date (UX-8). When there's no paused alert, its current place under the lead is right.
Verdict: **1 must.**

## Re-check at 816f8477 (5 Dec 2026)
- Must 1 PASS: "Try again" / "Trying again…"; no "Check again" left in `web/src/billing` (grep on the head).
- Should PASS: when paused, the stale line sits directly under the paused alert (fe4-702-stop-stale-360, retaken).
Verdict: **PASS (0 must).**

## Check of local d867a005 + ce2182e6 (not pushed): uncollectible plan bill (D-202), 5 Dec 2026
Shots `payments/shots/fe4-702-uncollectible{,-invoices}-360.png`.
- PASS: the alert no longer promises a bill "will appear under Invoices shortly" (untrue for an uncollectible bill);
  the bill shows "Unpaid" with no Pay now; same danger alert, no CSS; owner's own words (D-202).
- **Must 1 (UX-10, blocked task):** the alert tells a paused owner to "Contact Zella Voice support" but gives no way to
  do it, and this is the only way out of the pause. Add the existing route as an action in the alert: a `ba-btn sm`
  "Contact support" opening Settings > Help and support > Support requests (`settings/help/tickets`). And confirm the
  server lets a paused business open a support request (it must be one of the writes the stop allows, with opt-outs,
  data requests and billing); if not, that's a backend must for #691/#683.
- Question for main (not a #702 fail): while paused with an uncollectible bill, Add ons still offer "Buy" (charged to
  the saved card). Buying AI minutes while the receptionist is paused gives the owner nothing; should packs be hidden
  during the stop?
Verdict: **1 must.**
