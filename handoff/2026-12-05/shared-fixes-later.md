# Shared admin fixes, after the PRs are closed (owner: close PRs first)
- Admin A6: weight 700 on the TopTabs band title, the selected tab, the Popup title and the role labels (designer, 5 Dec).
- axe label-content-name-mismatch on the sidebar "Platform status" button at 1280 (designer, 5 Dec).
- R8 v2 shared component changes, to land with the R8 UI build: ManageMenu trigger/triggerLabel, ActionConfirm cancelLabel, CloseButton props, DataTable row Enter, TopTabs hint naming, .op-card heading wrap under 600px, .sp-bmain fix from #688.
- Only the business owner can deactivate a business Admin (owner, 5 Dec; zella member status function on production). Own small PR after PR closing.
- Security log shows "Zella Voice admin" instead of staff email (owner, 5 Dec). Tenant specialist sizing it.
- Reminders stuck in `sending` never return to the queue or become unknown (ARC-4), found by G4.
- sql/zella_business_email_send.sql guard expects zella_prepare_email 169dc4af or d0d67a38; build_live has 4e6e89a8: it can't apply to production as is (G5 found it). Deploy blocker; owner of that file to fix.
- tests/workflows/salon_launch.mjs calls the old reminder claim; change it before #713 reaches staging.
- Export content: only the business's own data, a closed list (owner, 5 Dec, F-18).

## Held follow-ups (5 Dec, from payments lead)
- G-37 (claude/payment-stop-fallback 54a43192, no PR): has_fallback_number must use the call gate's action = 'forward', not the number (same flaw as #699 P2).
- #701 (held): its Billing tab read must require both 'stopped' and 'enforced' from zella_payment_stop (same pattern as #699 P1). Tell #701's owner when #701 resumes.
- New tenant finding (from #705 engineer): business-app invitation acceptance (zella_invitation_hardening.sql, role = excluded.role) can give a suspended owner/Admin the invited role. Specialist to add to the audit list.
- Owner 5 Dec, round 5: KEEP "Fix everything" (re-confirmed). A finding may be answered with a verified reason (conduct 33).
- Dispatch boundary for texts and emails (rulebook Part 12, REQ-AUT-06) is NOT built anywhere: final check just before the provider call, same transaction as the move to sending, consent row locked. Raised by G5 on #715 round 5. New PR, held. Planned test in G5's message (phone change, email change, suspended member, opt-out in the gap).
- G-42: nothing queues D4 yet (D-197). Held.
- Owner 5 Dec (triage answers): #269 UPDATE to D-175/D-176/D-177/D-196 (no approval step, owner only, one-time link). #282: Zella Voice owners AND admins may change a business's AI model (D-147); model change never changes price unless the owner sets that. Both are confirmations of existing decisions, applied when their group is worked.
- #275 merged into #272's branch by mistake (my error: I didn't check the base). Owner approved re-open to main.

- Owner, 5 Dec 2026: add to the small-PRs queue (after the payment-stop series) one PR that:
  - revokes the supabase_admin default function ACL in public from anon and authenticated;
  - takes the 11 helpers back from anon;
  - adds function grants to sql/live/fingerprint.sql.
  Repo only and tested on isolated Postgres. Applying it to production needs separate owner approval.

- G-45 (found by main, 5 Dec 2026): outbound calls use ONE platform-wide Vapi assistant and ONE phone number.
  - Source: platform_settings vapi_assistant_id and vapi_phone_number_id (sql/zella_outbound_calls.sql:12-22, n8n/src/call-plan.js:38-48). Only business_name, first_name, reason and appointment details are passed as variables.
  - Breaks COM-11 (each business's own number as caller ID) and REQ-VOX-ISO-02 (outbound per business). Off today because calls_live is false.
  - Must be fixed before outbound calls go live.

- Owner, 5 Dec 2026, on G-45: "we planned one Vapi assistant that will be personal for that business". The scope (both directions, two per business, or outgoing only) is not decided yet.
  - The owner said "First fix what is going on now", so it's held until the current PRs are done.
  - Then: ask the scope question again, record the D-number, and update AI-10, REQ-VOX-01 and ARCHITECTURE §3140 to agree. Note the rulebook is owner-only, so an agent only proposes the change in a PR.

- Correction (main, 5 Dec 2026): D-76 IS decided. During a payment stop, calls go to the business's fallback number, given at business creation or signup (owner reconfirmed). Related: D-126 makes the fallback number mandatory, and D-131 has the database enforce it. All are on #296 (open), so main still shows D-76 as open. I wrongly asked the owner again. Always check docs/DECISIONS.md on claude/decision-log before asking.

- Owner, 5 Dec 2026: update to D-152's words. The staff, manager and viewer banner now reads "Service is paused. Calls are going to the business's fallback number. Your owner has the details." It needs recording in docs/DECISIONS.md (a D-152 update) and in #683.
- Owner, 5 Dec 2026: conduct point 34. Every screen change goes through the screen team.

- Owner decisions, 5 Dec 2026, on a business paused for non-payment:
  - Pack purchases: "It's a prepaid service, so they can pay for the plan service or the plan they would like to continue." The server refuses pack purchases and auto reload; the only payments are the plan bill or a plan they choose to continue with.
  - An invitation sent before the pause can still be accepted, and the person can join (view only).
  - Cancelling a pending invitation and disconnecting a calendar or integration are allowed, since they only remove access.
  - Changing the fallback number is allowed, through one narrow control.
  - #702's "Your bill is ready to pay 7 days before your renewal date" is dropped until D-138 is built.
  - Social replies and public review replies count as customer messages under D-209, so they are refused too.

- OWNER, 5 Dec 2026, the paused-business payment model (verbatim intent, said "multiple times"):
  "It's a prepaid service, so there will be no bill. The customer pays first, then the services run. If auto charge is not enabled, he goes to the billing option, or gets our email and clicks it, which takes him straight to the billing page. It shows all the plans and also the add-ons. He selects, the amount adds up accordingly, then he pays and services resume. At checkout the three plans are shown along with Custom, and he can choose add-ons and everything. If he likes it, he pays and services resume."
  Meaning:
  - A resume CHECKOUT (plan + optional add-ons, with a running total), not paying an invoice.
  - Service resumes on the chosen plan at once, a downgrade included (an exception to D-160 while paused).
  - The email link goes to the billing page.
  - Standalone add-on purchase stays refused while paused (D-210), but add-ons are selectable inside the resume checkout.
  - Any open Stripe invoice for the lapsed period must not be charged as well (no double payment, BIL-3).
  To be recorded as D-217 (updates D-210 and D-216), designed by a new payments lead as its own PR after the series.
- Payments lead aea0878b276c71939 is out of context (handoff in its final report). New lead to take: the chain merge-up, packs on #691, #689 P1s, #699 P1, and the resume-checkout design.

- G-47 (engineer 8, 5 Dec 2026): staff inbox replies (texts and emails) are queued, but nothing on main ever sends them, so a staff reply in Inbox never reaches the customer. This needs an owner decision and its own PR, and ties to the dispatch boundary (REQ-AUT-06).

- OWNER, 5 Dec 2026: "First close the remaining PRs before building anything new." Held until the open PRs are closed:
  - the resume-checkout design (D-217, D-218);
  - the uncollectible question (recommendation: Stripe leaves the bill past due, never uncollectible; a hand-marked one resumes through the checkout; D-202 is updated);
  - G-45 (personal Vapi assistant);
  - G-46 and G-47 (inbox sender);
  - the dispatch boundary;
  - the auth-sweep small PRs;
  - the default-ACL PR;
  - the follow-up page sweep for #683.
  Only work on open PRs (fixes, CodeAnt findings, merge-ups, mock-up approval for screens already in open PRs) continues.
