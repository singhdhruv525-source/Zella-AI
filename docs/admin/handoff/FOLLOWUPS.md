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
- Screen words follow-up (docs closer, 6 Dec 2026): 'Couldn't reach the server' should become 'Couldn't reach Zella Voice' at web/src/admin/adminOps.jsx:54 and web/src/business/locations.js:311 and :713. Route it through the screen team later.
- #280 port-out PIN (deferred owner decision): now covers two parts, the manual path and the short-lived encrypted PIN copy in the vault (up to 24 h, for the worker). CodeAnt notes that copy is an exception to D-98 "stored only as a hash". Neither part is built until the owner decides (6 Dec).
- #259 D-91 scope (owner decision, deferred 6 Dec): staff work on items assigned "to them" only (a, docs agent recommends) or "to them or their team" (b, §27 legend). The D-91 cell marks it open.
- D-213 gap: build at 5fcb2662 lets owners AND admins change the fallback number while paused; D-213 says owner. Payments lead 2 is narrowing it.
- #681 note from tenant specialist: confirm only server code or admins can change ai_agent_configs.agent_id (RLS check). Two opposite agent_id moves can deadlock (Postgres cancels one, no wrong data).
- OWNER ANSWER 6 Dec (#692 export vs erasure): "First task first": an export already being made finishes; the erasure runs after it. Main's reading: erasure waits for the in-progress export, then erases (the finished export's files are covered by the erasure/purge, PRV-5).
- LATER (screen work, mock-up first): owner idea for a general popup: when a new action would interrupt a task already running, show "This is happening. Continue or cancel?"
- LATER owner question: security log shows Zella Voice staff emails to business owners/admins. Options: keep / show "Zella Voice" (recommended) / emails to Zella Voice owners only. Screen work.
- Main's call 6 Dec, #264 P2: option A (one server-only locked compare-and-insert function). Engineering choice, no screen change.
- Main's call 6 Dec, #269 P2: option (a) no backlog for export-ready emails made while email is off, same as the owner's invitation decision. Owner can still open the export in the CRM. Revisit if owner disagrees.
- #258 P1 held: export card words "for now nobody can download an export" vs old staff links up to 7 days. Screen work, mock-up first; link window already deferred.
- HELD screen findings (6 Dec, CodeAnt, D-227 mock-up first; server already refuses each action):
  - #682: paymentStop.js:9-10 uses updated_at for "paused" (needs immutable paused-at; backend specialist plans column/source first); BusinessCallbacks.jsx:111 still says "Your AI receptionist will call" when paused; BusinessProfile.jsx:498 generic CB_REASON title.
  - #683: BusinessProfile.jsx:348-395 offers Mark contacted/assign/Save while stopped (keep opt-out/consent); BusinessCheckIns.jsx:80-85 provider select enabled; BusinessLeads.jsx:319-324 open Mark lost form submittable.
  - #699: hide/disable Release for a held D5 in the admin email drawer (server refuses RETIRED_EMAIL).
  #682, #683 and #699 stay open until the screen team does these (with the approved paused-screens build, task 29).
- #672 timeout P2: "owner decision pending (ARC-4 vs D-129)", when to time out a stuck reminder (6 Dec).
- #279 optional: keep D-186 date rule for old model-name trailers (agent recommends) or a fixed SHA list (6 Dec).
- #603 P3 held (D-227): admin number orders page should show Expired only for release requests (numberOrders.js). Mock-up first.
- FIXED 12 Dec (branch claude/held-db-fixes): was DEPLOY BLOCKER (6 Dec, from #698): main pending sql/zella_record_suggestion_tenant.sql trigger restored the stored suggestion on any update, so customer erasure could not clear it. Now clearing a suggestion to null is allowed; setting a value is still refused.
- #268 held words (D-227, with #271 mock-up): Reviews page should say "some profiles were not listed" when google-profile returns complete:false (10 accounts / 100 locations cap).
- #274 held words (D-227): supportAccess.js:32 should not imply ending this grant blocks all future support access. Mock-up first.
- #401 held (D-227): keep Reject available while ordering is off (ProviderOrders.jsx:52); orders chip count must read the same data as the table. Mock-up first. #401 stays open until done.
- #273 / D-93 (owner decision, deferred 6 Dec): number move consent recorded in the same minute as the stop can predate it. Options: A strictly after the stop minute (recommended, one line in zella_number_move_prepare, no screen change); B record consent to the second; C keep built rule.
- #269 P2 held (D-227): CRM export card should show an error unless every file got a link (OwnerExport.jsx), existing words. Mock-up first.
- OWNER 6 Dec: "let one agent work at a time" (usage limit). Stopped docs, n8n, engineer 8. Only the erasure closer keeps running; next agents resumed one by one.
- PAUSED MID-WORK: engineer 8 (a9eb4cc365d3f0221) was fixing #703 withdrawal retry_wait (123/0 passing locally, maybe uncommitted in its worktree), then port into #708. Resume later.
- PAUSED: n8n closer (a424d6e5728082d7a) next: #604 P2, #672 P2, #677 P2, then #284, #288, #607, #678. Docs closer (a9911169c793b8169) next: #721 P2.
- Payment gap (from #296): zella_payment_stop does not cover auto pay off + unpaid prepaid checkout at renewal (D-137, D-218). payment_stop_live must stay off until the D-218 checkout covers it.
- LATER owner question: should export audit records keep file paths at all (expired and ready exports still log the path; #258 removed paths only from errors)? Small separate change if no.
- LATER (owner idea 6 Dec, after open PRs close): fix CodeAnt antipattern findings ourselves instead of its auto-fix (#724 rejected: broke n8n and 2 web tests). Plan: Blocker and Critical first, small PRs by rule, test first, keep intentional patterns (!= null for null+undefined), CodeAnt PR review on each.
- LATER: business app finalizer zella_staff_invite_finalize (on main) sets invited_at at creation, not at the real first send (same gap #705 fixed for the admin path). Small fix PR.
- LATER (MFA gap sweep): payment_stop_events (#671 R12a) has no zella_mfa_required restrictive policy; server-only, no grants. When added, also allow exactly that policy in R12a re-run check (as #287 does).
- #607 parked until #263 and #266 merge; then add md5 checks for their guards (fail closed), test first.
- OWNER DECISION 6 Dec (#259, D-91): staff work only on items assigned to them personally, not their team. Docs to record as new D-number; #259 cell updated.
- OWNER DECISION 6 Dec (#690, #696, late writers): late details for an already-erased customer are thrown away automatically (blocked). Fix in #690/#696 when the erasure closer gets a slot; record D-number.
- #280 PIN: owner asked for main's recommendation. Main recommends: Zella Voice never keeps a readable PIN; it emails the business owner the port-out steps and the owner gives the PIN to the new carrier. Applied unless owner says otherwise; record D-number.
- #273 D-93: owner did not follow the question twice; main applies the safer rule (consent must come after the stop) unless owner objects; record D-number.
- FOLLOW-UP (main decided by ARC-4, 6 Dec): reminder EMAIL provider timeout = hold + alert, never blind retry (same as #677 for texts). Small fix PR to email sender after open PRs.
- LATER (screen, mock-up first): staff/admin view to resolve reminders held in status unknown (from #677, ARC-4); until then resolved by staff from the alert.
- DEPLOY BLOCKER (from #284 full rehearsal, 6 Dec): applying all 150 pending files in order gives 18 apply refusals + INDUSTRY_NOT_LAUNCHED security test failure. One: zella_payment_stop_writes (#676, main) refuses until billing_checkout_addons, billing_extra_lines, ... are classified guarded/unguarded. Payments lead to classify; full list in #284 rehearsal output. Must be cleared before any production deploy.
- OWNER 6 Dec: approved fixing live callback weakness now (zella_create_callback cross-customer merge + receptionist emergency/failed-transfer D-128 hole) as one new PR, parallel; tenant closer a1e945923a72c6bf9 builds.
- OWNER DECISIONS 6 Dec (record as D-235..237): (1) two customers sharing one phone each get their own callback; (2) unknown callers' messages merge only when the same caller ID shows them; (3) website/Meta lead forms matching an existing customer by typed phone/email create a new lead + duplicate review, consent only on the new lead.
- #677 HELD for screen mock-up: booking screen line for reminder status 'unknown' (suggested words: "Sending not confirmed: Telnyx did not answer. Check before sending again."). Needs owner-approved mock-up (D-227).
- #676 member write guard: same subscription-side race as #705 (lock subscription row for share); payments lead to fix.
- Owner already decided: invitations sent before a payment stop can still be accepted.
- FOLLOW-UP: shared zella_usage_window helper (ARC-7), own PR (reopens zella_entitlement_allows md5 chain).
- FOLLOW-UP: #604 sweep runs in one transaction; if checkout starts wait on it, call it with smaller batches in a loop.
- When #677 merges: add zella_reminder_unknown after zella_envelope_reminders in #284/#288 deploy-order.txt.
- NEXT when a closer slot frees: #723 P2 (D-218 billing specs), #263/#266 findings (numbers closer), #687 main merge, then #607 after #263/#266.
- OWNER DECISION 6 Dec (record D-238): one-time backfill marks pre-fix live unlinked callbacks unverified when their caller ID differs from their number; runs only with owner approval at deploy, backup first.
- LATER screen (mock-up): hide Add callback for viewers on Work, Leads, Inbox (server now refuses, TEN-9).
- MERGE NOTE: whichever of #678 / callback fix merges second must let #678's undo keep a merge into a verified unknown caller's callback, with a test.
- LATER screen (mock-up): admin staff invite "Send again" message for PAYMENT_STOP_UNKNOWN should also say "try again" (#705).
- QUEUE: #705 P2 "record payment-stop attempts on admin Send again" (logic.ts:246-249) for #705 closer when a slot frees.
- OWNER DECISION 6 Dec (record D-239): a phone number staff typed into a callback counts as trusted; a later call from that number by an unknown caller combines into it.
- FOLLOW-UP: tests/security/run.sh builds on the 4 Nov baseline, not production's state; zella_ai_voice PRs (#678, #725, tool_policy_shared, emergency alert email) cannot join its list. Move the suite to production's state (build_live) in its own PR; 14 suite tests are written for the old baseline.
- FOLLOW-UP: sql/zella_callback_call_tenant_fk.sql rollback drops calls_business_id_id_key without checking this file made it; add "only if made here and unused" rule.
- LATER screen: admin customer merge should say when callbacks were skipped (from #725).
- OWNER DECISIONS 6 Dec (record D-240/241/242): lead forms matching an existing customer: no automatic contact until staff check; form consent saved as evidence, effective only after staff confirm; #677 "make sure this never happens": resolving an unknown reminder replans for the booking current time, no immediate stale text.
- DEPLOY PREREQ (#725 and every md5-guarded migration): guards were captured on the Postgres 16 test server; production runs 17. Before any deploy window, apply the pending files on an isolated Postgres 17 copy (never production) to confirm the version checks match; record in DEPLOY_ORDER.

## Owner decisions 6 Dec (lead-form PR) - docs owner to record
- D-243: lead-form opt-in is recorded under the business's authority once a member allowed to resolve reviews (staff and up) confirms the match; still skipped on opt-out / do-not-contact. (Owner: "Yes, record it")
- D-244: matched lead-form leads get no automatic AI callback after staff resolve; staff call. (Owner: "Staff calls")
- D-244 (amended by owner 6 Dec): no automatic callback after resolve, EXCEPT when the owner is the business's only active member: then the AI calls after the match is confirmed (system new_lead callback), within COM-3 hours, COM-4 limits, consent and opt-out. Owner: "if that business dont have staff so ai will do that" + "Owner is the only member".
- Screen follow-up (#726): show held lead-form leads distinctly (form consent stays pending; staff decide). Needs D-227 mock-up.
- #284 rehearsal (2bed8ecf): 3 new failures from pending files presets_v2 and store_orders (reached main after last run). Route to their owners; add to deploy-blocker list with the 18 known conflicts.
- Security suite: capabilities, presets_v2, store_orders tests fail with INDUSTRY_NOT_LAUNCHED once pending files applied (found by #284 rehearsal). Needs owner/agent; deploy blocker.
- Mechanical fix PR (after current PRs close): add zella_schema_change advisory lock to all pending files flagged by #284 lock check (106 migrations + 103 rollbacks; 78 replace shared functions) (found by #288 sweep); #284 rehearsal enforces it.
- appointment_reminders.customer_id has NO foreign key (TEN-5): add composite FK (business_id, customer_id) in a later fix PR (found in #677 tenant review).
- #677 owner decision 6 Dec: merge now; booking-screen 'unknown' reminder line becomes its own small screen PR with mock-up first (D-227).
- D-245 (owner 6 Dec): every text must tell people how to stop. (1) Saving any SMS template (business or admin, any purpose) without a stop line is refused; (2) safety net: at send time, add 'Reply STOP to opt out.' (Spanish locale: Spanish equivalent) to any text missing it. Owner: 'Fix both ways'. Screen refusal words need D-227 mock-up. Scope (owner): template texts always; typed Inbox replies at most once per conversation per day; team alert texts exempt.
- DEPLOY CHECKLIST (#725 merged 6 Dec): before deploy (a) apply + rollback once on isolated Postgres 17 copy; (b) owner approval + backup before the one-time old-callback backfill; (c) #678 must deploy first.
- D-246 (owner 6 Dec): a Zella Voice admin may resolve a lead-form review through support, but no opt-in is recorded and no callback made; audited (#726).
- D-247 (owner 6 Dec): customer merge must never undo an opt-out (NN-8): any opt-out on either record stays in force on the kept record. Own fix PR after #727.
- Lock sweep follow-up is now 223 findings (113 apply, 110 rollback).
- D-248 (owner 6 Dec, #726 staff words, Version A): task title 'Return call requested: <name>'; task body 'This customer asked to be called back through your website form. Please call them at your earliest convenience.' (kept separate adds ' The phone number they provided is in the notes.'); notification title 'New callback request', body 'A customer has requested a call back.' Meta leads: 'through your Facebook or Instagram lead form'.
- D-248 addition: #726 review notifications title 'New lead needs review'; match body '<name>'s details match an existing customer. Please review before contacting them.'; held body '<name> previously asked not to be contacted. We have not reached out. Please review.'
- D-248 additions (owner 6 Dec): #726 duplicate task 'Possible duplicate: <name>' + body; held task 'Review before contacting: <name>' + body; lead notes 'Phone provided/Email provided' + endings; admin alerts 'Callback could not be created' and 'Unrecognized lead form source' (unknown source resolves, skips task, alerts team).
- ARC-7 follow-up: after #726 and #728 both merge, switch #726's in-trigger consent lookup to zella_consent_latest (one shared rule).
- Test-debt fix PR (after current PRs): move the 132 test scripts that drop a fixed DB name onto the #288 helpers (zella_run_id / zella_own_db_*), rerun each suite (conduct 19, QA-1).
- Engineering ruling 6 Dec (#728/#726): future-dated opt-ins ignored until their time; opt-outs always count whatever their date (NN-8; only reduces contact). zella_consent_latest + #726 copy.

## Follow-ups noted 6 Dec, late
- #728: add one header line in sql/zella_merge_keeps_opt_out.sql: a START with an old id during an in-flight merge leaves the kept customer flagged until its next consent change (fails safe, NN-8). Only with a real fix commit.
- #726 product question for the owner later: a form repeat within 10 minutes matches on phone OR email, so a different person typing the same phone is recorded as the first person's duplicate (production's existing behavior, no consent recorded). Option: require both typed details to match.

## D-249 (owner, 7 Dec): one vault secret key for phone-derived hashes
- Owner chose "Add one secret key". #727's daily stop-line record and #726's held-lead key both use a keyed hash (HMAC) with one vault secret, entered by the owner once at deploy.
- One shared server-only helper, identical text in both PRs, created-or-verified by md5 so whichever merges second reuses it (ARC-7).
- Missing key: #727 always adds the stop line (fails safe). #726 stores a random token, no dedupe (fails safe).
- Deploy checklist: the owner enters the vault secret before applying #726/#727. Docs owner records D-249.
- Follow-up (from #728 backend review): web/src/BusinessProfile.jsx:251 writes do-not-contact flags straight to customers (breaks ARC-2); a stale profile save could clear flags a merge just carried. Move to a zella_* function via the lock helper. Own PR.
- Follow-up: merging an already-archived record again is allowed (only keep is checked); refuse drop that is already merged.
- Screen follow-up (needs mock-up, D-227): plain wording for MERGE_ALREADY_MERGED in the merge screen (#728 shows the app's general error for now).
- The re-merge refusal follow-up is now done in #728 (MERGE_ALREADY_MERGED).
- Follow-up (ARC-5, PRV-1): a scheduled purge for form-lead hashes (key, phone_key, email_key) past 10 minutes via zella_form_lead_release_keys. #726 has no job; header says KNOWN GAP. Needs owner approval for a new cron job.

## D-250 (owner, 7 Dec): only the exact standard stop line counts (#727)
- Owner chose "Add it automatically". No more detecting a business's own STOP wording. A text counts as carrying the stop line only if it contains our exact standard line (per language) word for word. Otherwise the line is added at send time (and in the preview). Template saves are not blocked for a missing line. Replaces the negation-detection approach. Docs owner records D-250.
- Follow-up: two zella_resolve_duplicate calls on reviews of the same pair in opposite directions can deadlock (pre-existing; fails a merge, never an opt-out). Fix: lock both review rows in id order.
- Release rehearsal on main 5be84de0 (from #288 run): 6 pending files fail at apply: zella_money_dates, zella_email_industry_updates, zella_email_safety_lines, zella_email_read_only (known); zella_payment_stop_writes (needs a per-table decision for 42 new tables: blocked during payment stop or not; owner/D-208); zella_brand_name_full (version guard misses zella_capture_lead 0d7e7c8b left by an earlier pending file). Each needs its own fix PR before release.
- Follow-up (#728 header 'not covered'): transactions holding FK key-share locks on several customers at once (e.g. bulk task inserts) can deadlock with a merge; victim is a batch job or the merge, never an opt-out.
- Screen follow-up (mock-up, D-227): web/src/admin/adminOps.jsx:39 maps SMS_NEEDS_STOP to 'Marketing texts must tell people how to stop…'; after D-250 template saves never return it (only server log path). Remove or reword.
- #728 deploy order: owner said 'Wait' (7 Dec) on (a) messaging safety first vs (b) live switches/contact window accept tie version 22353ecd. Undecided; ask again later.

## D-251 (owner, 7 Dec): language is handled by the AI, not by per-language templates
- Owner: "Spanish English are not different, they are language model which ai can change according to the customer." Templates are not selected per locale; prepare/preview keep resolving the default template. No per-business language setting is built. The exact stop line in either language still counts (D-250). Docs owner records D-251.
- D-251 clarified by owner (7 Dec): for any business, if a customer speaks Spanish anywhere (chat, call, message), the system adapts to that customer automatically.
- Follow-up PR (proposed): remember each customer's language from their calls and texts; use it so the AI replies and the added stop line match (Spanish line for a Spanish-speaking customer). Today #727 adds the English line when none is present.
- D-252 (owner, 7 Dec): voices under D-251: offer only voices that speak both English and Spanish, so one voice switches language with the caller.
- D-253 (owner, 7 Dec): retire the pre-D-251 per-business language setting (sql/zella_admin_languages.sql, plan 'languages' limit, plan step languages field, M24 email) in a follow-up PR; screen changes need a mock-up first (D-227).
- Follow-up PR: D-253 retirement. Follow-up PR: customer-language memory (AI replies and stop line follow the customer).
- D-254 (owner, 7 Dec): form lead held rule (#726). Held (no details kept, no review, consent or callback) when the typed details are blocked on every channel the form would use (its consent channels, plus calls if it asks for a callback), or anyone matching has do-not-contact. A partial opt-out keeps the normal review path, with D-243's per-channel skip at confirmation.
- D-254 detail (supervisor ruling from the owner's approved wording): with no current customer match and a partial opt-out, the form proceeds but skips each blocked channel's opt-in and a blocked callback; a form using no channel is held only for do-not-contact.
- D-255 (owner, 7 Dec): professional wording for the staff note when a form's callback is skipped because calls are blocked: "This customer previously asked not to be called, so we have not called them." (matches D-248's style).
- Follow-up: sql/zella_callback_customer_backfill.sql (#725, merged) may use the "make #676's payment_stop_tables list if missing" pattern; its rollback may delete pre-existing state. Needs the created-marker check (DB-4, NN-10).
- Follow-up: rows already stored before #728 with a planted valid-looking merged_at are not rewritten (would need DB-5 approval); effect is fail-safe (less contact).
- Follow-up (ARC-2, TEN-3): authenticated has table-level INSERT/UPDATE on public.customers (incl. metadata, status) and update_customer replaces metadata wholesale; move customer writes to zella_* functions with column checks. #728 protects only the merge keys via a trigger.
- Follow-up: pre-baseline files zella_automation_foundation, zella_inbound_replies, zella_reply_actions, zella_reschedule have no version guard and would silently overwrite #728's edits if re-run; add guards or mark them never-run (they are history per before-baseline.txt).
- Supervisor ruling (7 Dec, #726): do_not_call/do_not_text flags apply across purposes, within the one business, by design (NN-8 fail-safe); consent rows are purpose-scoped. A marketing call opt-out through zella_record_consent sets do_not_call and so blocks even a requested callback. Docs owner to record.
- Follow-up: tests/dispatch_destination has 2 pre-existing failures (stale 18 Nov prepare_email fixture); seen during #288 work, not caused by it.
- D-256 (owner, 7 Dec): deploy order A: ship #678 then #725 now; #235 (zella_tool_policy_shared.sql) and zella_emergency_alert_email.sql get rebuilt on top of #678 later (follow-up PRs).
- Docs fix needed: docs/SCHEMA_STATUS.md row for zella_message_caller_match.sql lists wrong result md5s (should be zella_ai_voice fa8c1422, zella_resolve_duplicate da85e9e8).
- D-257 (owner, 7 Dec): skip #725's one-time callback backfill if production still has 0 callbacks right before deploy; if any exist, ask the owner first.
- Deploy record (7 Dec): #678 zella_message_caller_match applied to production 18:12 UTC (+ exact-text fix 18:21, migration log zella_message_caller_match_exact_fix) after the MCP tool decoded \u escapes. Docs PR needed: sql/MANIFEST + SCHEMA_STATUS (applied, correct md5s fa8c1422 / da85e9e8 / a5303149).
- Process lesson: scan files for \u escapes before apply_migration; verify md5 of every function a file creates.
- Follow-up: shared test template zprod3 lacks tables sql/zella_writing_cleanup.sql needs (VERSION_MISMATCH on main); breaks alert_rules_email, cartesia_voices, most security_fixes. Rebuild suites on build_live production copies.
- D-258 (owner, 7 Dec): deploy #727 now; also build the rebuild PRs (live switches, contact window, texting sender on top of #727; #235 tool policy shared and emergency alert email on top of #678/#725), each through the whole team (closer, both specialists, CodeAnt, docs, deploy agent).
- Follow-up: structure fingerprint omits grants; production zella_admin_template_create has EXECUTE for service_role that a baseline+MANIFEST build lacks. Add grants to fingerprint.sql and reconcile.
- Follow-up (7 Dec, #729 review): backend_schema.py output depends on the session search_path; pin it in the generator.
- Follow-up (7 Dec, #288 specialists' rulings): convert the remaining build_live callers to a list plus the helper (zella_install_cleanup_trap, tests/lib/isolated_guard.sh), the 47 that still drop databases by name first (higher risk: they can drop another run's database; e.g. tests/no_card_details/run.sh, zlr_no_card_details), then the other 37 with no list, then the 9 list-keeping suites with fixed default names. Counts and the counting command: tests/README.md, "Test databases" (109 call build_live.sh, 84 keep no list, 47 of those drop by name; code lines only).
- tests/datetime/run.sh fails 2 checks on origin/main (de8376f3, 7 Dec 2026, isolated PG16): "[UTC] F3 receipt render" and "[Pacific/Honolulu] F3 receipt render", both `Error: MISSING_FIELD:F3:role` from web/supabase/functions/_shared/businessEmails.js:1206 (renderEmail('F3', ...) in strict mode; the test's payload has no `role`). 293 passed, 2 failed. Not caused by the D-258 rebuilds (#730 to #735 don't touch web/). Found by the D-258 rebuild closer.

- (7 Dec, tenant review of #733) "Nobody available" creates two callbacks for one caller (transfer_failed/urgent/system from the calls trigger plus needs_human/high/ai). Already on production, not caused by #733. Conflicts with AI-20 ("one urgent callback"). Needs its own fix PR.
- (7 Dec) Deploy order: #726's zella_customer_merges has business_id; if zella_merge_ledger is applied before #735, #735 refuses until the table is classified in payment_stop_tables. Decide guarded/not and add it in #735 or later.
- (7 Dec) Release rehearsal: zella_form_lead_match's rollback deliberately leaves three marked customers_form_lead_* indexes (dropped later CONCURRENTLY by the owner). deploy-order.txt "keeps:" covers only tables and columns, so the rehearsal reports "rollback not exact". Teach the rehearsal a declared "keeps: index <name>" (checked present after apply, exact otherwise), in its own small PR. Do not loosen the check generally (QA-2).
- Follow-up (7 Dec, #729 backend review): two tests/lib/build_live.sh builds running at once can collide at sql/zella_mfa_enforcement.sql:59 ("tuple concurrently updated"); serialize or retry that step.
- (7 Dec) #735 classes zella_customer_merges "not guarded", safe only while zella_merge_customers keeps a refused non-opt-out customers write in the same transaction. Once #728 and #735 are both on main, add a test: a payment-stopped member's merge leaves 0 ledger rows.
- Follow-up (7 Dec, #729 sweep): suites whose default database is a shared name another test or agent can hold, and which build_live then drops and rebuilds: admin_access_safety, ai_model_gate and live_switches (zella_fixc), billing (zbilling), workflows, review_sql, payment_stop_writes, reminder_unknown and others listed by `grep -nE "DB=\$\{DB:-z" tests/*/run.sh`. Give each a run-unique default and the MADE/dropmade guard (as texting_sender in #729). On 7 Dec the #729 sweep rebuilt zella_fixc through admin_access_safety before this was seen.

- tests/envelope_reminders/run.sh on main 9fbf3c47 (PG16, 7 Dec 2026): 18 passed, 2 failed, "envelope first: behavior"
  and "contact window first: behavior": "three reminders claimed, got 0". Same on #736's branch; the suite does not use
  the range guard, the log or zella_text_item_finish. Not investigated (outside D-258).
- (8 Dec) tests/callback_customer/run.sh (#731/#733/#734 share it): two cleanup drops are still by name (of names the run just made). Convert to OID-checked drops in one PR after all three merge, to avoid conflicts.
- (8 Dec) When #732 merges, merge main into #736 and replace #732's DEPLOY_ORDER line 86 with: "sql/zella_texting_range_guard.sql (#736) accepts #727's e0da1b39 too and gives 4e198fda."
- (8 Dec) tests/live_switches/run.sh and tests/texting_sender/run.sh on main default to shared DB names zella_fixc / zella_fixb; build_live drops and rebuilds a stale zlive template by default. Convert to run-unique defaults. Note: zella_fixc was clobbered by an agent's parallel run on 7 Dec 20:26 UTC.
- (8 Dec) dropmade retry fix (remove OID record only after a successful drop; failed cleanup before rebuild = FAIL) still needed in: tests/texting_sender/after_stop_line.sh + after_stop_line_db_test.sh (#732, on main); tests/callback_call_tenant_fk/after_callback_customer.sh, after_callback_customer_db_test.sh, run_db_test.sh, run.sh (#737, on main); tests/tool_policy_shared/after_caller_match.sh, after_caller_match_db_test.sh, tests/callback_customer/run.sh, run_db_test.sh (#733 after merge). One small PR after #733 merges.
- (8 Dec) tests/contact_window/run.sh on main defaults to ztzf_contact_window (exists on the server) and never drops its DB. Run-unique default + drop own DB.
- (8 Dec) contact window (zella_contact_window.sql) refuses to re-run after #728's tie files (accepts only 0852ba59/a02b3cdd for zella_claim_callbacks; tie_callbacks gives 31f7d800). Accept 31f7d800 as already applied (DB-2) in a follow-up. Order independence for #728 vs messaging safety (Fix 1: live_switches accepts 994dac91 -> 17e23e83; contact_window accepts 17e23e83 -> 31f7d800) deferred; #728 ships with mandatory order instead.
- (8 Dec) tests/dispatch_destination/run.sh:100-110 runs the texting sender chain cases only on the state before #678 (`build_live.sh --until zella_message_caller_match`), because the chain's files refused on production's state (D-258). Switch them back to the full manifest once the chain is rebuilt (live switches #730 merged; contact window #731; the texting files), so they test what production will have.
- (8 Dec) Pin `search_path` in `sql/live/fingerprint.sql` too (as `docs/generators/backend_schema.py` now does): with a database-level `search_path` (for example `alter database ... set search_path = pg_catalog`), all 256 groups of the structure fingerprint differ, so `tests/lib/live_check.sh` and every suite comparing fingerprints would read a setting as a schema change. Found by the backend specialist on #729.
- (8 Dec) Suites that source `tests/lib/aiphone_fixtures.sh` (`zr6_invitegate`, `zr7_memberrole`, `zaip_today`, ...) keep fixed database names and never drop them. Move them to run-unique names, record the OID through the `zella_after_build` hook, and drop by OID, as `tests/resend_lock_order/run.sh` does (#722).
- (8 Dec) Lint catalog drift on main (`tests/catalog/drift_test.mjs`: 8 problems, 7 kinds missing from `catalog.json`): `sql/zella_form_lead_match.sql` (#726) `review.closed_by_merge`, `consent.form_confirmed` (twice), `form_lead_source_unknown`, `form_lead_callback_failed`; `sql/zella_reminder_unknown.sql` (#677) `reminder.reconciled`, `reminder_unknown`; `sql/zella_checkout_never_sent.sql` (#604) `billing_checkout_release_failed`. Add each with a label.
- (8 Dec) `tests/security/run.sh` without `ZSEC_FROM` leaves its `<prefix><test>` databases behind.

## Deploy plan, 8 Dec 2026 (D-266): problems in DEPLOY_ORDER and deploy-order.txt
Found by the deploy agent on the isolated Postgres 16 (main 340fc66c with #729 ad1a685b; with #288 and #728 merged in for the open PR view). Nothing touched production. The first eleven are the deploy agent's list as the coordinator relayed it; the twelfth is the main order file gap from the same run.
1. `zella_brand_name_full` wants `zella_capture_lead` 28b4fdb9; once #288 lets `zella_ai_dates` and `zella_owner_dates` apply they leave 0d7e7c8b. Neither accepts the other: rebuild one guard. Not in DEPLOY_ORDER yet. Fix in: its own rebuild PR after #288.
2. `zella_money_dates`, with #288 merged in, refuses on `zella_billing_email_sweep` (`zella_billing_email_fixes`' version). Fix in: the Billing chain rebuild PR after #288.
3. DEPLOY_ORDER's rehearsal results table is stale (last recorded 812766f6, 5 Dec). Update it with the 8 Dec run (157 pending, 136 applied, 22 failed, 219 lock findings). Fix in: the next docs PR after #729 merges.
4. The rehearsal's stubs (`sql/baseline/00_supabase_stubs.sql`) lack the `supabase_auth_admin` role, so `zella_admin_mfa_enrollment` fails there and the result depends on the cluster's history; production has the role. Fix in: a small rehearsal PR.
5. Order hazards not written down: applying these early makes later pending files refuse until rebuilt: `zella_brand_name_full` (transfer numbers US, contact window and the texting files, business clock), `zella_caller_lead_match_guard` (tool policy shared, emergency alert email), `zella_staff_sms_dry_run` (event dispatch), `zella_invitation_resend_authorization` (date cosmetics), `zella_erase_customer_qualification` (resolution note, erasure hold, erased notes cleanup). Fix in: DEPLOY_ORDER, the next docs PR.
6. `zella_stripe_plan_guard` is listed as "skip: never apply" but #288 still edits it. Fix in: #288 (leave the file alone) or a PR that takes it out of the order.
7. `zella_callback_customer_backfill`: skipped on 7 Dec (D-257), where production had 0 callbacks, and not to be run (DEPLOY_ORDER, #725's step 4). Done in #729: a `skip:` line in `docs/admin/deploy-order.txt` (never apply, as `zella_stripe_plan_guard`), its SCHEMA_STATUS row marked never apply; DEPLOY_ORDER's step 4 and that row stay as the record. Card D5 no longer needs it.
8. Counted on #729's `docs/admin/deploy-order.txt` at 768990e7 (the true pending set): forward files only, a search for lock_timeout. Of its 159 pending files, 6 mention `lock_timeout` (`zella_event_dispatch`, `zella_live_switches`, `zella_texting_range_guard`, `zella_payment_stop_writes`, `zella_merge_ledger`, `zella_form_lead_match`), so 153 have none; 3 of those use NOWAIT retries (`zella_callback_call_tenant_fk`, `zella_record_suggestion_tenant`, `zella_dispatch_destination`), so 150 have no lock wait limit. Main's order file at 8fdb43cc gives 155 and 152, because it is out of date (item 12). Fix in: the lock sweep (D-265), with one timeout standard (below).
9. D2 (`zella_envelope_reminders`) re-imports the SMS Sender and Email Sender workflows, and D3 (`zella_envelope_followup_texts`) goes with the Follow-up Texts workflow; main's JSON for these workflows carries later changes (#736's range guard claim, #672 for the senders) that need BLOCKED files. Fix in: a workflow build that matches production, or the owner's D2/D3 answer.
10. DEPLOY_ORDER says `sql/zella_live_switches.sql` and its rollback don't take the schema change lock "yet (they are being changed in pull requests #240 and #247)"; #730 merged; the file already sets `lock_timeout = '5s'` (its rollback too) and takes a per-switch advisory lock, and only the `zella_schema_change` lock is missing (checked: 0 matches in the file and its rollback). Fix in: the lock sweep, and the DEPLOY_ORDER line.
11. HANDOFF's PR heads go stale between pushes. Fix in: #729 and each later docs PR (heads with a time).
12. Main's `docs/admin/deploy-order.txt` lacked four pending files (`zella_contact_key`, `zella_sms_stop_line`, applied 7 Dec; `zella_merge_ledger`, `zella_form_lead_match`, #726), so main's rehearsal refused before any database. Fixed by #729 (checked on its branch: the first two in `sql/MANIFEST`, the other two in the order file).

## Found 8 Dec (docs agent's notes)
- `zella_assistant_for_call` (production, unchanged md5): its live-call count joins calls on `external_call_id = provider_call_id` without `business_id`. `external_call_id` is unique, so probably safe; add `business_id` for defence in depth. Fix in: a small fix PR.
- `AI-12` lock timeout value: #285, #607, #679 and #691 use 2s at their current heads, as `zella_form_lead_match` does; #276 and #687 still use 5s. Open alignment item: decide one standard and align it. Fix in: the lock sweep follow-up (D-265).
- D-92's emailed export link is still described as valid 7 days; D-264 (on #692) makes export download links 24 hours. Whether it also covers D-92 (and D-176, D-177) is an open owner question, asked after the PRs close. Fix in: DECISIONS and ARCHITECTURE once the owner answers.
- D-263: remove the Zella Voice fallback from `zella_prepare_email` in `sql/zella_business_email_send.sql` (not applied) before it is applied; change production's `zella_prepare_email` before `email_live`; settle what happens at a mailbox's daily cap (owner question); reword the mailbox link and domain removed emails in `docs/BUSINESS_EMAILS.md`. Fix in: the business email rebuild (after #288) and the settings build (A11, S2).
- D-263: one notice to the owner when customer texts are skipped for want of an approved number. The skip is built (`sql/zella_texting_sender.sql` records the reason); no notice exists. #276's card says only "aren't sent", which is true. Fix in: its own PR (settings build S3).
- D-268: new Google reviews when they arrive, through Google Business Profile notifications (Pub/Sub `NEW_REVIEW`, `UPDATED_REVIEW`) pushed to Zella Voice. Decided, not built. Until then an hourly poll, built on #267 (merged into #270's branch) and #270, both open, not live, and the hourly poll stays as a safety net. Fix in: its own build PR after #267 and #270.
