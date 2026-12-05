# Zella Voice screen team: words glossary (UX writer)

One label per state (BRD-4). Sources: docs/ZELLA_STATUS_LANGUAGE_GUIDE.md, docs/ZELLA_PRODUCT_VOICE.md,
web/src/copy/labels.js, rulebook Part 14. This file adds the terms the #169 rebuild and payments screens need.
Every OPEN item is now decided: see the "Decided" section at the end, which wins over the table. Where a term below was marked OPEN, main has been asked; builders use the "use now" column until main answers.

## House rules (apply everywhere)

- "Zella Voice" in full, always (BRD-1, NN-12). The product voice guide still allows short "Zella" in running
  sentences; the rulebook overrides it. "Couldn't reach Zella" must become "Couldn't reach Zella Voice".
- Sentence case. American English: canceled, canceling, cancellation; sign-in (noun), sign in (verb); two step sign in; e-mail is "email". No long dashes, no middle dots in UI text, no exclamation marks on working screens.
- Past tense only after the server confirms (UX-2). Queued is "queued", saved is "saved", emailed is "emailed".
- Errors answer: what happened, was anything saved, what to do next (UX-10). End every sentence with a period.
- Internal names (switch keys like number_orders_enabled, function names, codes) never appear in body text.
  On admin pages they may appear only as a tooltip or a "Setting:" detail line for Zella Voice staff.
- A dialog whose action is "Cancel ..." never has a second button that says "Cancel". The dismiss button becomes
  "Keep it" / "Keep the order" / "Keep the invitation".

## Terms

| Concept | Use | Don't use | Notes |
|---|---|---|---|
| The number ordering live switch (number_orders_enabled) | **Number ordering** (on / off): "Number ordering is off." | Number orders (as a switch), Number buying | One name in liveSwitches.js, Facts row, banners, server texts. "Buying" is wrong for releases. |
| A row on Orders and moves | **order** ("Buy order", "Release order") | request (in the status), purchase | The admin's action is "Ask to buy a number" / "Ask to release a number". |
| Order waiting for a decision (requested) | **Waiting for an owner** | Asked, Requested, Open | Already in numberOrders.js ORDER_STATUS. Use it in every count line too. |
| Order closed by the 7 day expiry (D-114) | Status **Expired**; Decided column "No one, expired after 7 days" | Canceled (for an expiry) | The pill says what happened. |
| Asking for a number from the business page | **Ask to buy a number** | Request a number | Same action name as the dialog and the Orders page. |
| A plan limit row | "**3 of 5**" + Pill **At limit** | Full | "At limit" says what it means; "Full" reads like storage. |
| Limit not readable | Value **Didn't load** + "Reload the page to try again." | Not known, 0 | Same pattern as the cards' NOT_AVAILABLE. |
| Business roles | Owner, Admin, Manager, Staff, **Viewer** | View only (OPEN) | labels.js says "View only", the admin role list says "Viewer". OPEN: main to pick. Recommend "Viewer" (rulebook TEN-9 word), with the hint "Read only, no amounts". |
| Invitation emails live switch | **Invitation emails** (on / off) | auth emails, invite gate | |
| Invitation saved while emails are off | Status **Saved, not emailed** | Pending, Held, Dry run | Outcome sentence names who turns emails on. |
| Invitation emailed | **Emailed** + date | Sent (alone), Delivered | "Emailed" = handed to the email provider, not delivered. |
| Invitation email failed | **Email failed** | Not sent, Failed | |
| Not known whether an email went out | "It isn't known whether the email went out." | | Never "sent". |
| The failed payment stop, as a state | **Paused for payment** (status pill and receptionist status) | Service paused, Stopped, Suspended | OPEN with main: owner's decisions say "service stops". Recommend "paused" in the UI (calm, reversible, BRD-2), and "stops" only inside the rule sentence. Both PRs (#683, #702) must use the same word. |
| Why a stop happened | "Your plan payment didn't go through." (payment failed) / "Your plan bill wasn't paid by your renewal date." (Auto pay off, D-137) | "Your plan payment failed." for every case | The banner must follow the stop's reason. |
| Where calls go while paused | "Calls go to your fallback number." only when one is set; else "Calls aren't being answered." | "Calls are being forwarded to your own phone." when no number is set | sql/zella_payment_stop_calls.sql closes the call when there is no number. |
| Auto pay | **Auto pay** (on / off) | Automatic payment, autopay | Owner decisions say "automatic payment"; the screen word is Auto pay. |
| The renewal bill with Auto pay off (D-138) | "Your bill is ready to pay 7 days before your renewal date." | "Your bill is ready" alone | |
| Two step sign in | **two step sign in** | two-step, MFA (to businesses) | BRD-6: no hyphen. |
| Sign-in link | **sign-in link** | sign in link | |
| Google (D-90) | **Google Business Profile**; "Connect Google", "Disconnect Google" | GBP, Google account (for the profile) | |
| Navigation paths in text | Exact labels joined with " > ": "AI and phone > Numbers > Orders and moves" | commas between path parts | |

## Decided (main, 5 Dec 2026) and settled terms

- **Payment stop state: "paused" everywhere** ("Paused for payment"; "your AI receptionist and automations are
  paused"). Never "stopped" or "service stops" in the UI. Wherever the receptionist is paused, also say where calls go:
  fallback number set: "Calls go to your fallback number." / "...the business's fallback number."; none set: "Calls
  aren't being answered. Add a fallback number in Settings so callers reach you." (owners/admins); not known: "Your AI
  receptionist isn't answering calls."
- **Stop reason, one source** (stop state reason): charge failed: "Your plan payment didn't go through." Auto pay off,
  renewal unpaid: "Your plan bill wasn't paid by your renewal date." Not known: "Your plan bill isn't paid." Admin
  Billing tab word: "Payment failed" (charge failed) / "Bill not paid" (renewal unpaid). "Failed" only when a charge failed.
- **Role name: "Viewer"**, line "Read only, no amounts". One list in labels.js. Role lines (R7 and R8 pickers):
  Admin "Settings and the team." / Manager "Money records, transcripts and approvals." / Staff "Daily work on items
  assigned to them." / Viewer "Read only, no amounts."
- **Held invitation, CRM:** "Zella Voice hasn't turned invitation emails on yet." No timing promise.
- **Resending an invitation: "Resend invitation"** in both apps (button, pop-up "Resend the invitation to {email}?",
  success "Invitation emailed to {email} again."). Replaces the CRM's "Send again" (BRD-4, owner-reviewer 704 MUST 3).
  Wait line: "You can resend at {time}." The wait differs (owner invitation 5 minutes, staff 10): the line shows the
  time, never a number of minutes, so one label fits both.
- **Approve on Reviews while Google reviews are off:** button "Approve" (not "Approve and post"); success "Approved. It
  posts when Google reviews are switched on." When on: "Approve and post" / "Approved and posted." only after the
  server confirms the post.
- **No fallback number words** ("Calls aren't being answered...") show only when the server says there is no number
  (D-126 makes one mandatory). Never inferred from a missing field; a missing answer uses the "not known" words.
- **Resend wait (main, 5 Dec 2026):** staff invitations 10 minutes, the owner's invitation 5 minutes. The wait line
  "You can resend at {time}." fits both and never states a number of minutes. R8's backend (#705) already says
  "Resend invitation".
- ~~Two-step, always hyphenated~~ (withdrawn, see BRD-6 below): "two-step sign-in" (the feature), "two-step code" (the 6 digits). Never "two step".
  Shipped screens still say "two step sign in": new screens use the hyphenated spelling; changing shipped text waits
  for main (a sweep across many PRs; owner-reviewer note).
- ~~Two-step sweep (a)~~ (withdrawn, see BRD-6 below): New screens use "two-step sign-in"; one sweep PR changes shipped text,
  audit labels and tests together (main assigns it).

## BRD-6 (owner): no hyphens in text people read
Allowed hyphenated words only: add-on, add-ons, one-time, 6-digit, 5-day, sign-in. So: "two step sign in", "two step
code", "read only", "follow up", "set up" as written in DESIGN_SYSTEM's word table. This replaces the earlier two-step
lines above. The docs owner sweeps shipped outliers; new screens (R8, R9, R11) follow this now.

## CURRENT docs/DESIGN_SYSTEM.md on origin/main (773 lines) wins over everything above (owner, conduct 14 and 28)
Source: `git show origin/main:docs/DESIGN_SYSTEM.md`, sections "Writing", "Writing guide", "Shared components",
"Tables", "Pop-ups". What changes in our words:
- **Action names:** "Try again" (never Retry); **"Send again" for a message**, so a resent invitation is "Send again"
  (replaces my "Resend invitation"; flagged to main); "Remove" takes something off a list; "Delete" only when data is
  gone; **"Cancel" closes a dialog without saving** (dismiss word), and the confirm button repeats the verb. Pop-up
  footers: "Back" or "Cancel" on the left. The "Keep ..." and "Go back" dismiss words I proposed are withdrawn unless
  the designer's v2 keeps them for a cancel-something dialog.
- **Dialog titles:** a question naming the object, then what is lost: "Cancel the invitation for jo@example.com?"
- **Times and dates:** full form "Nov 16, 2026 at 2:49 PM"; relative "5 days ago" with the exact time on hover;
  12-hour clock ("6 PM", "9:00 AM"). **Time zones read "Central Time (Chicago)"**, never "America/Chicago".
- **Empty values:** one quiet word: "None" (lists, counts), "Not set" (configuration), "Never" (times). So R9's Label
  empty is "None"; R8's Sent column for a held invite stays a sentence-free word: "Not emailed" is not one of the three,
  so use "Never" (time) with the status column carrying "Saved, not emailed".
- **Places in the app:** "Settings, Billing" (commas), never "Settings > Billing". Replaces my " > " rule.
- **Phone numbers:** spaces: "(555) 555 0102".
- **Errors:** "Couldn't load invitations. Nothing was changed." with Try again; an unknown code: "That didn't work. Try
  again, or contact Zella Voice support if it keeps happening. Reference: <code>." **Never "database update"** on
  screens: say "Not available yet". When something isn't switched on: say so and who can switch it on.
- **Table states:** plain text with a colored dot (`DotText`), never a colored pill: e.g. "Saved, not emailed",
  "Emailed", "Email failed", "Expired", "Canceled", "Accepted". Words unchanged; only the look changes.
- **Row actions:** at most one small button plus a `more_horiz` overflow menu; a danger action is quiet red text.
- **Lines joining facts:** commas, no middle dots ("Incoming call, Nov 16, 2:49 PM"). Plurals written out; "a month".
- **Money and billing words stay plain and serious** (no playful variants).
- **Hyphens:** only add-on, add-ons, one-time, 6-digit (in "6-digit code"), 5-day (in "5-day trial"), sign-in.
- **Owner notices about admin actions** (D-151 invite, #697 role change): "Open Team access to see who." Never "and
  why": the CRM's Security log (zella_security_log) shows action, time and who, not the reason (checked on main).
  Reason hints say "Kept in the audit log." without claiming the business can read it.
- **Who did it, as a business sees it (D-184, owner):** in the business's Security log (and any business facing view
  of an audit entry), an action by Zella Voice staff reads **"Zella Voice admin"**, never the staff member's email or
  name. Business members keep their own name or email as today.
- **"Try again"** for every failed load or step (busy "Trying again…"); never "Check again" or "Retry" (DESIGN_SYSTEM
  Buttons). This replaces "Check again" in #702 items and the pack purchase error.
- **D-152:** managers, staff and viewers of a paused business never see money or billing words: "Service is paused.
  Calls are going to the business's own phone. Your owner has the details." Kicker "Service paused". "Paused for
  payment" is for owners and admins only.
- **D-152 updated (owner, 5 Dec 2026):** the staff, manager and viewer banner reads "Service is paused. Calls are going
  to the business's fallback number. Your owner has the details." ("fallback number" for every role now.)
