# Paused-for-payment screens: what the database really allows (backend check, step 1)

By the senior backend specialist, 5 Dec 2026. Read only. Branches read at: #671 1efeae9b, #676 ccb7f813,
#679 f63538cd, #682 70ca5628 (after the D-152 push), #683 f6f6ce10, #691 8a091812, #702 0c5f5bbc; fe5's local
17f1cabf (scratchpad/fe5/banner) for the planned words. Rules: NN-6, UX-1, UX-3, NN-8, NN-11, BIL-6, D-124, D-132,
D-152.

Probe: isolated test server only (databases `zbs_live` and `zbs_paused_probe`, both dropped by exact name afterwards).
Script: `scratchpad/backend-screen/probe/run.sh`, output `scratchpad/backend-screen/probe/out.txt`. It applied
R12a (`zella_payment_stop`), R12b (`zella_payment_stop_writes`) and R12d (`zella_payment_stop_automations`, the version
before 70ca5628) on production's schema, with business A past due and `payment_stop_live` on. File paths below are
on the #691 branch unless named.

## Summary (counts)

- Server truth table: 24 actions checked. 13 allowed, 11 refused. 9 were run on the probe database; the rest are from reading the code.
- Server gaps that break an owner decision: 4.
  - G1. Remove access is refused, but D-132 says it is allowed.
  - G2. Invitation "Send again" still works.
  - G3. A pending invitation can still be accepted. This may need an owner decision.
  - G4. Social (Meta) messages still go out.
- Screen vs server mismatches in fe5's inventory: 3.
  - Remove access is kept on screen, but the server refuses it.
  - Invitation Send again is hidden, but the server allows it.
  - Send again for reminders and social messages is kept "because they wait", but they don't (social sends at once).
- Words the server doesn't back up: 6 (section 5).
- Product questions for main: 4 (section 6).

## 1. During a payment stop: what a member can still write (D-124, D-132)

How it works:
- The guard is `zella_payment_stop_guard` (sql/zella_payment_stop_writes.sql:269-324). It is a trigger on 89 tables (list at :69-158).
- It refuses with PAYMENT_REQUIRED (:307-309) only when all of these are true:
  - `payment_stop_live` is on (`enforced`);
  - the write comes from a signed-in member's own session (:279);
  - that member belongs to the business (:290).
- It never refuses these writers:
  - the server key: workers, webhooks, edge functions using the server key (:279);
  - Zella Voice admins (:281);
  - writes that a trigger makes (:277);
  - non-members (:290);
  - the 8 consent and data-request functions named at :302.
- While the switch is off, nothing is refused. The write is only counted.
- `zella_payment_stop_state` answers `paused` only while the stop is enforced (sql/zella_payment_stop_automations.sql:80). So the screens and the server agree on when the stop applies.

| # | Action (screen) | Enforced by | Server | Evidence |
|---|---|---|---|---|
| 1 | Read anything | row security only, no guard on select | allowed | writes.sql:334 (insert/update/delete only) |
| 2 | Opt-out toggles on a customer (do_not_*, email_suppressed_*) | guard customers exemption | allowed when nothing else changes | writes.sql:293; probe 5 (the profile form's full update with unchanged values passed) |
| 3 | Any other customer change, add customer | customers guarded | refused | writes.sql:111; tests/payment_stop_writes/run.sh "through row security" |
| 4 | Consent record or revoke, unsubscribe, data request log, fulfil or reject, erase | function list | allowed | writes.sql:302 |
| 5 | Support request (Settings > Help and support), plan change and cancellation requests | `zella_business_request` writes support_tickets and audit_logs, both unguarded | allowed (owner and staff) | writes.sql:237-238; sql/zella_settings_system.sql:655; probe 2, 2b, 2c |
| 6 | Reply on a support ticket | `zella_business_ticket_reply`, support_ticket_messages unguarded | allowed | writes.sql:237; probe 2d |
| 7 | Mark notifications read | notifications and staff_notifications unguarded | allowed | writes.sql:216, 234; probe 3 |
| 8 | Own profile (name, phone, time zone) | profiles has no business_id | allowed | probe 4 |
| 9 | Own availability (accepts_work, away_until, sms_alerts) | guard own row exemption | allowed | writes.sql:297; probe 11 |
| 10 | Notification preferences | notification_preferences unguarded | allowed | writes.sql:215 |
| 11 | Pay, billing, Auto pay, usage preferences | billing tables unguarded | allowed (pack buy: see 3) | writes.sql:165-192, 236, 240-244 |
| 12 | Export request, business deletion request or cancel | business_export_jobs, business_deletion_requests unguarded | allowed (functions not run) | writes.sql:186-187 |
| 13 | Remove access (Team) | `zella_offboard_member` also sets accepts_work = false and unassigns customers, callbacks and requests (all guarded) | **REFUSED** (G1) | sql/baseline/05_functions_3.sql:278, 282-284; writes.sql:296 only lets a status-only change through; probe 1: PAYMENT_REQUIRED, staff still active |
| 14 | Remove access with hand over | same, plus `zella_move_open_work` | **REFUSED** | 05_functions_3.sql:280 |
| 15 | Invite someone | `zella_invite_staff`, business_invitations guarded | refused | writes.sql:82; probe 6 |
| 16 | Cancel a pending invitation | `zella_cancel_invitation`, business_invitations guarded | refused | probe 7 (Q3 below) |
| 17 | Invitation Send again | staff-invite calls `zella_staff_invite_resend` with the server key | **ALLOWED** (G2) | web/supabase/functions/staff-invite/index.ts:120; origin/main sql/zella_invite_email_gate.sql:142-180; probe 7b: answered ok and re-dated the invitation while enforced |
| 18 | Invitee accepts an invitation sent before the stop | the invitee is not a member yet, so the guard skips them | **ALLOWED** (G3) | writes.sql:290; probe 8 |
| 19 | Change a role, put a removed member back | business_members guarded | refused | run.sh "a role change is refused", "putting them back is refused" |
| 20 | Handover, time off, staff hours, blocked time | guarded | refused | writes.sql:149, 154, 78; probe 12 |
| 21 | Fallback (forwarding) number | stored in ai_agent_configs.escalation_rules (guarded) | refused (Q4) | sql/zella_payment_stop_calls.sql:122; writes.sql:71 |
| 22 | Disconnect a calendar or an integration | calendar_connections, integrations guarded | refused (Q3) | writes.sql:91, 117 |
| 23 | Inbox replies, notes, social staff reply | conversation_messages guarded (the Meta staff reply also inserts it) | refused | writes.sql:97-98; 05_functions_2.sql:4245 |
| 24 | Send again: follow-up task / reminder / social | `zella_retry_failed` | task refused; reminder allowed but then skipped at prepare; **social allowed and sent** (G4) | 05_functions_3.sql:4334; section 4 |

### Compared with fe5's inventory (scratchpad/screen-team/683-inventory.md)
- **Shown but refused:** Access and Approvals keeps "Remove access" ("removing a member is allowed"). The server refuses it (row 13). Fix the server (G1), not the screen. D-132 says removal stays allowed, and it is a security action.
- **Hidden but allowed:** invitation "Send again" is hidden, and the server still allows it (row 17). The screen matches D-132; the server must be fixed (G2).
- **Shown, and the inventory's reason is wrong:** "Sending failed" and the booking panel keep Send again for reminders and social messages "(allowed; automations are paused, so they wait)" (inventory rows 73 and 87). They don't wait:
  - a reminder is reset to pending, then refused at prepare, and ends **skipped**;
  - a social message is **sent at once**, because the Meta Sender ignores the stop (section 4).
  - Owner decision (d) says manual Send again is refused while paused. Hide both kinds on screen, and B5 makes the server refuse them.
- **Person drawer:** the inventory's "opt-out-only mode" is right. Today's form sends every field back (web/src/BusinessProfile.jsx:240-253).
  - It passes only when every other field is byte for byte unchanged (probe 5).
  - Any normalization difference is refused. The form trims, lowercases the email and splits tags, so a stored email with capitals is one example.
  - Build the opt-out-only mode so it sends the four opt-out fields and updated_at only.
- **Settings > Help and support, Delete account, Data requests, Export, Notifications, Your profile and Billing must stay** when the Settings panels are swept. The server allows all of them (rows 5-12).
- Every other row in the inventory matches the server.

## 2. Can a paused business open a support request?

Yes. The server allows it today for owners, admins, managers and staff (probe 2, 2b, 2c).
- `zella_business_request` writes only support_tickets and audit_logs. Neither is guarded (writes.sql:237, `why` = "legal duties, support and leaving").
- Ticket replies also work (probe 2d).
- Viewers: the function is security definer, so `zella_viewer_no_insert` doesn't apply. Not changed by the stop.
- Settings isn't wrapped in `PaymentStopped`, so the page shows it.
- **No server change is needed** (owner decision (b)).
- Screen requirement for the Settings sweep (follow-up PR, owner decision (c)): keep "Support requests" and the request forms visible while paused.
- Add a test in #676's run.sh that calls `zella_business_request` while enforced. Today it is covered only by the unguarded-table sweep, not by the function.

## 3. Add-on packs while paused (owner decision (a): Buy is hidden)

Today:
- The owner path is `zella_owner_pack_buy(5 args)` (sql/zella_stripe_owner_pay.sql:848). It calls the 3-argument version.
- The 3-argument version (sql/zella_stripe_packs.sql:102) refuses NO_ACTIVE_PLAN when the subscription status isn't `active` (:119).
  - That refuses past_due and paused_nonpayment stops.
  - It does **not** refuse the renewal_unpaid stop (#691). With Auto pay off, the subscription stays `active` after the renewal moment.
  - In that case the next check is `zella_billing_open_period(now())` (:120-121). After the paid period ends this most likely finds no period and refuses NO_CURRENT_PERIOD. **Not tested.**
  - `checkoutMachine.js:122` doesn't list NO_CURRENT_PERIOD, so the screen would show it as a generic error.
- Auto reload (`zella_billing_maybe_reload`, stripe_packs.sql:145) checks only `status = 'active'`. It has the same gap.
- Minutes, if a pack were bought while paused:
  - The 90-day life starts at purchase (sql/zella_pack_90_days.sql).
  - The minutes can't be used while calls are forwarded.
  - Nothing pauses the 90-day clock.

Recommendation: yes, the server should refuse too (UX-3, "hidden is not forbidden").
- In the 3-argument `zella_owner_pack_buy` and in `zella_billing_maybe_reload`, refuse with PAYMENT_REQUIRED when `zella_payment_stop(business) ->> 'enforced'` is true (enforced, so the dry run stays a dry run, D-125).
- Exempt only the "add-on agreed with Pay now" path (`p_invoice_id` not null). It runs after our record says the plan bill is paid, but the subscription may not yet be updated to active.
  - I did not verify whether `zella_stripe_on_invoice_paid` (sql/zella_stripe_pipeline.sql) moves the subscription to active itself.
  - If it doesn't, that path can already fail with NO_ACTIVE_PLAN today. The payments lead should check this.
- Tests first:
  - the owner buys while enforced: PAYMENT_REQUIRED;
  - the switch off: allowed and counted;
  - the renewal_unpaid case;
  - auto reload while enforced: returns null with no purchase.
- Owner: the payments lead. It belongs with the stop series (a new small file after R12f) or with the billing chain under `zella_billing_chain`.

## 4. Every server path that sends to customers, and whether it obeys the stop (owner decision (d))

The stop reaches customer messages only through `zella_message_only`. #682 makes it answer yes while the stop is enforced (zella_payment_stop_automations.sql:60-69). sql/zella_live_switches.sql:310-336 patches 5 functions to ask it.

| Path | Worker / function | Obeys the stop? | Evidence |
|---|---|---|---|
| Appointment confirmations and reminders, text | SMS Sender: `zella_claim_reminders_enveloped` then `zella_prepare_sms` | yes, refused at prepare (message_only); the reminder ends skipped | n8n/src/build.mjs:287-293; live_switches.sql:315-318 |
| Same, email | Email Sender: `zella_prepare_email` | yes | build.mjs:296-302; live_switches.sql:319-322 |
| Follow-up texts (missed call text, lead texts, after-call texts) | Follow-up Texts: `zella_prepare_sms` | yes | build.mjs:350-355 |
| Follow-up emails | Follow-up Emails: `zella_prepare_email` | yes | build.mjs:342-347 |
| Callback calls and follow-up calls (Vapi) | Outbound Calls: `zella_claim_callbacks` (via `zella_claim_callback_calls`), `zella_claim_followup_calls` | yes | build.mjs:360-366; live_switches.sql:323-336 |
| AI receptionist inbound calls | `zella_assistant_for_call` | yes, forwarded (R12c) | sql/zella_payment_stop_calls.sql:181-195 |
| **Social replies (Messenger, Instagram, WhatsApp): AI replies, comment auto-replies** | `zella_meta_process_event` inserts into meta_outbox; Meta Sender `zella_meta_claim_outbox` sends | **NO** | sql/baseline/05_functions_2.sql:3920 (inserts at ~3949, ~4029, ~4036), :3869 (claim has no stop or message_only check); build.mjs:828-838 |
| **Manual Send again, kind social** | `zella_retry_failed` sets meta_outbox to queued (unguarded), then the same Meta Sender | **NO: it sends** | 05_functions_3.sql:4334 (kind social); writes.sql:213 |
| Manual Send again, kind reminder | `zella_retry_failed`, then the SMS/Email Sender | the message is refused at prepare, but the Send again itself is allowed and the reminder ends "skipped" | 05_functions_3.sql:4334 |
| Manual Send again, kind task | followup_tasks guarded | refused (PAYMENT_REQUIRED) | writes.sql:114 |
| Staff Meta reply or template | inserts conversation_messages (guarded) | refused for members | 05_functions_2.sql:4245; sql/zella_meta_window.sql |
| **Public replies to reviews (Google)** | Review Replies: `zella_review_claim_posts` | **NO** (only `reviews_live`). New approvals are refused (reviews guarded), but replies approved before the stop still post | sql/zella_reviews.sql:340-345; build.mjs:1100-1119 |
| Customer self-service links (reschedule, cancel, waitlist answer) | reschedule-appointment edge function, server key | the appointment change goes through (the guard skips the server key); any confirmation is refused at prepare | web/supabase/functions/reschedule-appointment/index.ts:75-87 |
| Owner, staff and platform emails and texts | Owner Emails, Staff Texts, Admin Alerts, platform-emails | not customer-facing; not in scope | build.mjs:305, 1004, 1029 |
| Opt-out or consent confirmations | none found sent by Zella Voice (a carrier STOP reply is not ours) | n/a | searched sql, n8n/src |

Other details:
- **Dispatch boundary:** message_only is asked at prepare. `zella_log_outbound_sms` and `zella_log_outbound_email` (the dispatch boundary) don't ask again (sql/zella_texting_sender.sql header). A stop that starts between prepare and send lets that one message out. Part 12 wants consent and cancellation re-checked at the boundary. The payments lead should decide whether the stop joins that check.
- **Inbound AI text replies:** no separate inbound SMS AI-reply sender was found in n8n/src or the edge functions.
- **Spam Response workflow:** posts to a URL (build.mjs:1056-1099). It looks like reporting, not customer messaging. Not checked in detail.

Server changes for the payments lead, tests first:
1. `zella_meta_claim_outbox`: while the stop is enforced, ask `zella_message_only(o.business_id)` and leave the item queued (or skipped with reason payment_stopped). Never drop it (AUT-4). Count it as a dry run when the switch is off.
2. `zella_retry_failed`: refuse kinds reminder and social with PAYMENT_REQUIRED while enforced. Then a manual Send again is refused, not accepted and later skipped (owner decision (d), UX-2).
3. `zella_review_claim_posts`: skip businesses with message_only, if the owner counts review replies as customer-facing (Q2).
4. Optional: ask the stop at the dispatch boundary (`zella_log_outbound_sms`, `zella_log_outbound_email`).

## 5. Other things the screens say that the server doesn't back up

1. **D-152 reason to staff (Q4 of the brief).**
   - Done in #682 by 70ca5628: `reason` goes only to active owners and admins and Zella Voice admins. Test: payment_stop_automations 29 passed (commit message; I did not run it).
   - **Still open in #691.** R12f replaces `zella_payment_stop_state` again with a version that gives `reason` to every member (sql/zella_payment_stop_renewal.sql:177-190).
   - Its version guard accepts only R12d's old md5 e0faec91 (:55). So #691 now refuses to apply on top of the new #682 (VERSION_MISMATCH).
   - Once that guard is updated, the renewal version must keep the role filter, or staff see renewal_unpaid again.
   - Needed in #691: the guard accepts c4312b3fd449bd6b1407155d0d26083d, the function keeps the owner/admin filter, and the test adds the staff/manager/viewer and owner/admin cases for renewal_unpaid.
   - `since` (the stop's start time) still goes to every role. I read D-152 ("no money or billing details") as allowing it. Flagging it only so the reviewer can confirm.
2. **PAYMENT_REQUIRED words** (web/src/BusinessShared.jsx:158): "The Zella Voice plan payment failed ... The owner can pay on the Billing page."
   - Staff, managers and viewers get this too, which breaks D-152.
   - It says "payment failed" for renewal_unpaid, where nothing was charged (NN-11).
   - The server returns one code for every role, so the CRM should choose words by role and reason. No server change is needed.
3. **"You can't add or change anything"** (banner and page line, fe5 17f1cabf paymentStop.js). Not true. Opt-outs, support requests and replies, notification read, own profile and availability, data requests, exports, cancellation and deletion requests, billing, and (after G1) removing a member all stay allowed (section 1). Suggest "most things" or name what stays.
4. **"Calls are going to your fallback number"** (owner and team words).
   - True only when a valid fallback number exists. Otherwise the call gate ends the call politely (zella_payment_stop_calls.sql:136-146, 186-195).
   - Safe only if D-131 (`zella_fallback_number_required.sql`) is applied first. R12e's header requires that order (zella_payment_stop_notice.sql:26-27).
   - `zella_payment_stop_state` doesn't say whether forwarding works. Keep the apply order as a hard deploy step.
5. **paused_nonpayment words** (fe5 local): "Your card couldn't be charged after several tries". The server only knows the status, not that several tries failed. Use the general past-due words.
6. **#702 Auto pay off words** (web/src/billing/payState.js:21, 75): "Your bill is ready to pay 7 days before your renewal date" and "will be ready to pay 7 days before then". D-138 (the early bill) is not built: sql/zella_payment_stop_renewal.sql:19-21 says so. Until it is, the bill isn't issued 7 days early (NN-11, NN-6).
   - Also "Pay the bill or update your card to turn them back on" (payState.js:40). I didn't verify that a card update alone charges the open bill. D-153 (charge at once when Auto pay is turned back on) is not built. Only a paid invoice ends the stop (sql/zella_payment_stop.sql:11-13).

## 6. Questions for main (plain words, options, my recommendation)

- **Q1 (G1, a fix, not a decision):** D-132 already says removing a member stays allowed. Today the server refuses it.
  - Fix in #676 (R12b), test first with the real `zella_offboard_member`, with and without hand over.
  - Let writes made inside `zella_offboard_member` through, like the consent functions at writes.sql:302. The function already checks owner or admin.
  - This also lets "hand over their open work" through. Option: allow only the unassign branch.
  - Recommend: allow the whole function, since removal without hand over leaves work unassigned. Stacked branches pick it up by merge.
- **Q2: Accepting an invitation sent before the stop (G3).** Today the invitee can join a paused business.
  - Options: (A) refuse in the accept functions while enforced, with words for the invitee; (B) allow it (they only get read access, and writes are refused anyway); (C) refuse, and let the invitation wait until paid.
  - Recommend C: the invitation stays pending, not expired, and the invitee is told the business will be ready soon. It keeps D-132's "invitations refused" without losing the invitation.
  - Also G2: `zella_staff_invite_resend` (and `zella_staff_invite_finalize` for a first send) should refuse PAYMENT_REQUIRED while enforced. That function is on main, so the change is a new file in the stop series (#676 or a follow-up). Admin invitations are D-150, in R8 of #296.
- **Q3: Security removals while paused.** Cancelling a pending invitation and disconnecting a calendar or integration are refused today.
  - Options: (A) allow them, like removing a member (they only take access away); (B) keep them refused until paid.
  - Recommend A. Removing access is never a reason to make someone pay first (NN-1 spirit, D-132's security exception).
- **Q4: Fallback number while paused.** It is the only thing keeping calls answered (P1), and the owner can't change it during the stop (row 21).
  - Options: (A) allow changing just the fallback number while paused; (B) keep it refused.
  - Recommend A, through one narrow function. A wrong number during a stop means missed customers.
- **Q5 (from section 4): review replies.** Are public replies to reviews "customer-facing messages" under decision (d)?
  - Recommend yes: hold them while paused.

## 7. Backend work to plan (test first), and where

| # | Change | PR | Test first |
|---|---|---|---|
| B1 | Let `zella_offboard_member` through the guard | #676 | real function, no hand over and with hand over, while enforced: allowed; role change still refused |
| B2 | Invitation resend, finalize (and accept, per Q2) refuse while enforced | #676 or a new stop file | staff-invite resend while enforced: PAYMENT_REQUIRED, invitation unchanged |
| B3 | `zella_payment_stop_state` in #691 keeps D-152 and accepts c4312b3f | #691 | staff, manager and viewer get no reason for renewal_unpaid |
| B4 | Pack buy and auto reload refuse while enforced (except the Pay now add-on) | payments lead | section 3 |
| B5 | Meta outbox claim and `zella_retry_failed` (reminder, social) obey the stop; reviews per Q5 | payments lead | Meta reply while enforced: held, not sent; Send again: PAYMENT_REQUIRED |
| B6 | A function test for `zella_business_request` while enforced | #676 | allowed |
| B7 | Per Q3 and Q4: narrow exemptions | #676 | each one allowed, everything else on those tables refused |

## What I did not check

- `zella_business_deletion_request`, the export request and `zella_save_usage_preferences`: not run (row 12 is from the table list only; my usage-preferences call failed its own input check).
- I didn't run any repository test suite. The 29-pass count for 70ca5628 is the commit message's.
- Pack buy in the renewal_unpaid case (the period lookup): code only.
- Whether `zella_stripe_on_invoice_paid` makes the subscription active.
- Whether a card update charges the open bill.
- The Spam Response workflow's outbound request.
- Edge functions other than staff-invite, reschedule-appointment and billing-api.
- Screens: no screenshots. Word checks are from source only.
