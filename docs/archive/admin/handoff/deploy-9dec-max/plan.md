# Zella Voice: the maximum safe deploy set (9 Dec 2026, afternoon)

Prepared by the deploy planner after the owner's input "there are no live calls now" (every `*_live` switch off, card 0).
**Nothing here touched production.** Isolated Postgres 16 only, run-unique names, everything dropped. Production runs
17.6: the version-sensitive parts were checked on 17 on 8 Dec (P17), not again here.

## Basis
- Production = baseline + #754's `sql/MANIFEST` (branch `claude/deploy-record-9dec-pm`, which contains main b53172dc).
  Isolated build: **256 groups, 5,073 items, agg `4490c7663f37c08f27feffa5cd5f6814`** = the coordinator's production read.
- Pending = #754's `docs/admin/deploy-order.txt`: 152 files.

## Method
1. Exclude up front: D1 to D6, #746's `zella_payment_stop_writes`, the held files (04c, `zella_tool_policy_shared`,
   `zella_record_suggestion_tenant`), `zella_stripe_plan_guard` (never). No pending file turns a switch on at apply
   (scanned: switch rows are only ever inserted `false ... on conflict do nothing`).
2. Walk the order on one copy, applying each remaining file; a file that refuses is excluded, and so is anything that
   then refuses for want of it.
3. Release rehearsal (`tests/release_rehearsal/run.sh --keep-going`, the order file with every non-included file as
   `skip:`): apply, second run unchanged, exact rollback, rollback twice, whole-run equality, second apply.
4. Each file's own suite (run-unique templates; failures re-run one at a time). A failing suite excludes the file,
   and its dependents.
5. Included files keep their deploy-order positions, so no included file runs earlier than in the full order. Proof that
   none makes a later included file refuse: the final chain applies all 98 in order with 0 refusals.

## Result: 98 files included, 54 not
Release rehearsal on the 98 (`logs-9dec-max/rehearsal-final.log`): every per-file check passed (395 checks: apply,
second run, rollback, rollback second run). 2 run-level findings, neither a per-file failure:
- security test `offer_code_attempts` step 7 now gets `one_per_year`. That is `zella_offers_owner_only`'s owner-decided
  one-discount-a-year rule (REQ-BIL-27), not a security loss; the test needs updating. Bisected to that file.
- "second apply wrote other values ... `zella_migration_values`": also in this morning's full rehearsal on main. A
  direct apply → rollback all → apply again of the 98 gave identical `zella_migration_values` rows, so not reproduced.
The other security failures in the full run (capabilities, presets_v2, store_orders, dispatch_destination:
`INDUSTRY_NOT_LAUNCHED`) are gone with `zella_industry_launch_gate` excluded.
Total apply time on the empty copy: 4.2 s for all 98 (slowest 118 ms).

## (1) Included, in apply order
| # | File | PR | Plain words | Visible effect | Suite |
|---|---|---|---|---|---|
| 1 | `zella_event_dispatch` | #140 | event based n8n dispatch (the missing section 5 of sql/zella_dispatcher.sql). | none for business users (server, admin or not yet called) | PASS `event_dispatch` (ALL PASSED) |
| 2 | `zella_business_email` | #139 | the business's own email address (owner, 26 Nov 2026; docs/ARCHITECTURE.md §14.4, "Business email | none for business users (server, admin or not yet called) | PASS `business_email` (ALL PASSED) |
| 3 | `zella_business_email_mailbox` | #139 | the business's own email address, part 5: connecting a Gmail or Outlook mailbox (owner, 26 Nov 2026; | none for business users (server, admin or not yet called) | PASS `business_email_mailbox` (ALL PASSED) |
| 4 | `zella_call_routing_conflict` | #146 | an inbound call whose called number and Vapi phone ID belong to two different businesses is refused and | callers: a call whose number and voice line ID point to two businesses is refused (none live now) | PASS `call_routing_conflict` (ALL PASSED) |
| 5 | `zella_no_card_details` | #146 | the receptionist never takes card or bank details (owner's decision, 27 Nov 2026; NN-9, BIZ-6, | callers: the receptionist never takes card or bank details | PASS `no_card_details` (ALL PASSED) |
| 6 | `zella_business_email_caps` | #139 | the business's own email address, part 6: a connected mailbox's daily limits and pacing (owner, 27 Nov | none for business users (server, admin or not yet called) | PASS `business_email_caps` (ALL PASSED) |
| 7 | `zella_business_email_mailbox_link` | #139 | the business's own email address, part 7: a Zella Voice admin emails the owner a "Connect your | none for business users (server, admin or not yet called) | PASS `business_email_mailbox_link` (ALL PASSED) |
| 8 | `zella_business_email_pending_domains` | #139 | the business's own email address, part 8: pending email domains expire after 7 days (owner, 27 Nov | none for business users (server, admin or not yet called) | PASS `business_email_pending_domains` (ALL PASSED) |
| 9 | `zella_business_staff_notes` | #156 | private staff notes about a business (admin dashboard review, 29 Nov 2026, business page step 2). | admin only | PASS `business_staff_notes` (fails=0 (rerun with a run-unique production-shape template)) |
| 10 | `zella_go_live_payment_wording` | #162 | the go live checklist's payment row says what really happened (admin dashboard review, 30 Nov 2026; | business users: go-live checklist payment row wording | PASS `go_live_payment_wording` (0 failed) |
| 11 | `zella_admin_industry_reads` | #162 | what the admin's industry spaces and "Happening now" show (admin redesign "industry spaces", | none for business users (server, admin or not yet called) | PASS `admin_industry_reads` (0 failed) |
| 12 | `zella_admin_businesses_page` | #195 | the admin Businesses list in one database read (admin redesign "industry spaces", page 2; owner decision | none for business users (server, admin or not yet called) | PASS `admin_businesses_page` (0 failed) |
| 13 | `zella_admin_setup_state` | #195 | the Setup builder's one read (admin redesign, screen 3; docs/admin/SETUP_BACKEND_MAP.md). | none for business users (server, admin or not yet called) | PASS `admin_setup_state` (0 failed) |
| 14 | `zella_customer_timezone` | #199 | a customer's own time zone, optional (owner decision 1 Dec 2026: Zella Voice works across time zones, | business users: optional customer time zone field (once the web build uses it) | PASS `business_clock` (86 passed, 0 failed) |
| 15 | `zella_reminder_times` | #199 | appointment reminders at the times each business chooses, inside 07:00-21:00 in the recipient's local | customers: reminders only at the business's chosen times, 07:00-21:00 local (when texts/emails are live) | PASS `business_clock` (86 passed, 0 failed) |
| 16 | `zella_greeting_brand` | #195 | the default greetings say the brand in full (NN-12, BRD-1; owner approved preparing it, 1 Dec 2026). | **data change**: stored default greetings get "Zella Voice" in full; callers hear it (no live calls now) | PASS `greeting_brand` (0 failed) |
| 17 | `zella_usage_month` | #199 | the usage month of a business without a subscription is its own calendar month in its own time zone | business users: usage month without a subscription follows the business's own calendar month | PASS `usage_month` (22 passed, 0 failed) |
| 18 | `zella_cancellations_job` | #195 | overdue cancellations run from their own scheduled database job (owner decision E11, 1 Dec 2026; | adds a scheduled database job that runs overdue cancellations (disables agents and automations of cancelled businesses) | PASS `cancellations_job` (0 failed) |
| 19 | `zella_admin_documents` | #195 | the Verification desk's documents in database functions (owner controls review V1, V2 and V4; run a | none for business users (server, admin or not yet called) | PASS `admin_documents` (0 failed) |
| 20 | `zella_admin_plans_page` | #195 | the Plans and offers page's reads in database functions (admin redesign page 5; BIL-1 to BIL-9, DB-11, | none for business users (server, admin or not yet called) | PASS `admin_plans_page` (0 failed) |
| 21 | `zella_pricing_v11` | #195 | the price list v11 and add-ons v3 as platform configuration (ARC-6), the new plan tiers, and the plan-fee | **billing configuration**: price list v11 and add-ons v3; plan screens show the new tiers; nothing is charged (payments_live off) | PASS `pricing_v11` (80 passed, 0 failed) |
| 22 | `zella_offers_owner_only` | #195 | offers and discounts are set only by the owner (owner controls audit for Plans, 1 Dec 2026, item 7; | admins: offers owner-only; businesses: one discount a year (security test offer_code_attempts step 7 now gets one_per_year, by design) | PASS `offers_owner_only` (0 failed) |
| 23 | `zella_offer_payment_confirm` | #195 | a claimed offer is confirmed only by the plan invoice that carried it (owner controls audit for Offers, | billing: a claimed offer is confirmed only by the invoice that carried it | PASS `offer_payment_confirm` (22 passed, 0 failed) |
| 24 | `zella_plan_discount_rule` | #195 | one plan-fee discount at a time, owner approval above 10%, and the effective plan price (owner decisions | billing: one plan discount at a time, owner approval above 10% | PASS `plan_discount_rule` (91 passed, 0 failed) |
| 25 | `zella_plan_catalog_lock` | #195 | Core, Nova and Apex locked to the price list; Custom priced per business by the owner; plan costs and | billing: Core, Nova, Apex locked to the price list | PASS `plan_catalog_lock` (56 passed, 0 failed) |
| 26 | `zella_plans_offers_reads` | #195 | the reads the Plans and offers page still needs (admin redesign page 5; owner decisions O1 to O4; owner | none for business users (server, admin or not yet called) | PASS `plans_offers_reads` (36 passed, 0 failed) |
| 27 | `zella_discount_controls` | #195 | offers and discounts an owner can run at scale (owner controls review "plans-offers-missing", sections 3, | none for business users (server, admin or not yet called) | PASS `discount_controls` (47 passed, 0 failed) |
| 28 | `zella_pricing_versions` | #195 | the owner edits the price list from the admin (owner decision O5, 2 Dec 2026; BIL-1, BIZ-7, SEC-18, DB-13, | none for business users (server, admin or not yet called) | PASS `pricing_versions` (44 passed, 0 failed) |
| 29 | `zella_plan_step_guard` | #227 | the Create Business plan step, finished (owner approval of the plan step design and owner decisions of | **data change**: billing_discount_policy approval threshold set to 0 (every discount needs approval) | PASS `plan_step_guard` (156 passed, 0 failed) |
| 30 | `zella_texting_registration` | #195 | texting registration (US 10DLC brand and campaign) recorded per business (owner decision D1, | business users: texting registration status per business | PASS `texting_registration_email` (18 passed, 0 failed) |
| 31 | `zella_admin_access_safety` | #195 | safer admin access (owner decisions C2 and R1, 2 Dec 2026; docs/admin/ADMIN_GAPS.md #5 and #14; | admins: access requests need approval | PASS `admin_access_safety` (0 failed) |
| 32 | `zella_live_switches` | #195 | kill switches that switch, and a per-business "message only" mode (owner decisions D2 and R2, | switch catalog and per-business "message only" mode; **no switch is turned on** (they stay off) | PASS `live_switches` (0 failed) |
| 33 | `zella_closures_local_day` | #201 | the receptionist reads closed days in the business's own day (ADMIN_GAPS #1, gaps-A R-1, | callers: closed days read in the business's own day | PASS `closures_local_day` (0 failed) |
| 34 | `zella_transfer_numbers_us` | #201 | transfer and fallback numbers are US numbers only at launch (ADMIN_GAPS #7, gaps-B AI-4; owner decision | business users: transfer and fallback numbers must be US numbers (setup refuses others) | SQL checks PASS (95); the deno part could not run (no deno here) `transfer_numbers_us` |
| 35 | `zella_honest_numbers` | #201 | honest numbers on the admin's Voice page (ADMIN_GAPS #10, gaps-B AI-15 and AI-16; NN-11, UX-1). | admin Voice page numbers | PASS `honest_numbers` (0 failed) |
| 36 | `zella_platform_approvers` | #195 | one rule for who approves on the platform: the owner or the owner's partner (owner decisions AA1, AA2, | admins: approvals by the owner or the partner only | PASS `platform_approvers` (130 passed, 0 failed) |
| 37 | `zella_ai_model_gate` | #195 | an AI model changes only from an owner kept list, after a recorded passing evaluation, with the owner's | admins: AI model changes only from an owner list after a passing evaluation | PASS `ai_model_gate` (0 failed) |
| 38 | `zella_locations` | #195 | locations, step 1 (expand, DB-6). Every business gets exactly one location, named after the business | **data change**: every business gets exactly one location named after it (expand step) | PASS `locations` (89 passed, 0 failed) |
| 39 | `zella_location_reservations` | #195 | locations, step 2. The double-booking guard in the database (LO15, DB-9, REQ-APT-ISO-01/02/07): one | none for business users (server, admin or not yet called) | PASS `location_reservations` (43 passed, 0 failed) |
| 40 | `zella_location_pilot` | #195 | locations, step 3. The LO14 pilot switch: Locations works for one business only, named by the owner or | Locations pilot switch, off | PASS `location_pilot` (36 passed, 0 failed) |
| 41 | `zella_setup_test_calls` | #195 | the "Setup test calls" live switch and the record of each test call asked for (owner decision AA6, | "Setup test calls" switch, off | PASS `aiphone_setup_test_calls` (35 passed, 0 failed) |
| 42 | `zella_number_order_approvers` | #195 | number orders are approved by the owner or the partner, never the person who asked, and a waiting | none for business users (server, admin or not yet called) | PASS `aiphone_number_orders` (35 passed, 0 failed) |
| 43 | `zella_number_moves` | #195 | moving a phone number from one business to another (owner decisions R4 and AA14, 2 Dec 2026; rulebook | none for business users (server, admin or not yet called) | PASS `aiphone_number_moves` (42 passed, 0 failed) |
| 44 | `zella_emergency_ack` | #195 | every emergency call is acknowledged by a person within 15 minutes, otherwise on call is alerted again | staff: an emergency call must be acknowledged within 15 minutes or on-call is alerted again (alerts go out only when messaging is live) | PASS `waiting_emails` (164 passed, 0 failed) |
| 45 | `zella_location_lifecycle` | #195 | locations, step 4. Adding, renaming, pausing, resuming, closing and choosing the main location; the | none for business users (server, admin or not yet called) | PASS `location_lifecycle` (99 passed, 0 failed) |
| 46 | `zella_call_samples` | #195 | the weekly call sample queue (owner decisions D6, AP12 and AA5, 2 Dec 2026; rules AI-17, SUP-1, PRV-3, | none for business users (server, admin or not yet called) | PASS `aiphone_call_samples` (31 passed, 0 failed) |
| 47 | `zella_call_search` | #195 | finding a call across businesses, with a reason, audited (owner decision AA5, 2 Dec 2026; design | none for business users (server, admin or not yet called) | PASS `aiphone_call_search` (24 passed, 0 failed) |
| 48 | `zella_knowledge_gap_counts` | #195 | knowledge gaps across businesses as counts only (owner decision AA9, 2 Dec 2026; rules TEN-8, PRV-7). | none for business users (server, admin or not yet called) | PASS `aiphone_knowledge_gaps` (12 passed, 0 failed) |
| 49 | `zella_location_go_live` | #195 | locations, step 5. Each new location's own go-live checklist (SUP-4, AA11): the ten steps of the | none for business users (server, admin or not yet called) | PASS `location_go_live` (43 passed, 0 failed) |
| 50 | `zella_ai_rollouts` | #195 | how a platform AI change reaches businesses, as states only (owner decisions AP11 and AA4, 2 Dec 2026; | none for business users (server, admin or not yet called) | PASS `aiphone_ai_rollouts` (43 passed, 0 failed) |
| 51 | `zella_provider_rates` | #195 | provider rates are seen and changed only by the owner and the partner (owner decisions AP10, O3 and | none for business users (server, admin or not yet called) | PASS `aiphone_provider_rates` (20 passed, 0 failed) |
| 52 | `zella_aiphone_today` | #195 | the AI and phone Today view in one read (owner decisions AP1, AP4, AP9 and AA1, 2 Dec 2026; design | none for business users (server, admin or not yet called) | PASS `aiphone_today` (25 passed, 0 failed) |
| 53 | `zella_location_book_anyway` | #195 | "book anyway" is off by default (owner decision AA17, 2 Dec 2026; DB-9, REQ-APT-ISO-06, SEC-18). | business users: "book anyway" off by default | PASS `location_book_anyway` (41 passed, 0 failed) |
| 54 | `zella_location_time_zone` | #195 | the time zone an appointment's reminders and contact hours use (REQ-LOC-07, DB-10, COM-3). | none for business users (server, admin or not yet called) | PASS `location_time_zone` (12 passed, 0 failed) |
| 55 | `zella_location_screens` | #195 | locations, the reads the approved Locations screens need (open now, waiting, staff, calls today, | none for business users (server, admin or not yet called) | PASS `location_screens` (55 passed, 0 failed) |
| 56 | `zella_location_close_choices` | #195 | closing a location with choices (LO13 flow, design "Close" steps 2 and 4; COM-5, COM-6, COM-7, NN-3). | none for business users (server, admin or not yet called) | PASS `location_close_choices` (45 passed, 0 failed) |
| 57 | `zella_location_numbers` | #195 | each location's number choice (COM-11, LO2, LO3, AA1, AP6, design "Add a location" step 3). | none for business users (server, admin or not yet called) | PASS `location_numbers` (50 passed, 0 failed) |
| 58 | `zella_contact_window` | #199 | every message and call to a customer keeps its window on the business's own clock, with the customer's | customers: every message and call keeps its window on the business's clock (applies when texts/calls are live) | PASS `contact_window` (322 passed, 0 failed (rerun sequentially)) |
| 59 | `zella_location_emails` | #195 | a confirmation email for every location and number change, through the existing path only (ARC-7): | none for business users (server, admin or not yet called) | PASS `location_emails` (58 passed, 0 failed) |
| 60 | `zella_location_number_billing` | #195 | paying for a paid extra location and an extra phone number (owner decision AA24 with LO1, LO2, LO5, | billing: paid extra location and extra number (nothing charged while payments are off) | PASS `location_number_billing` (78 passed, 0 failed) |
| 61 | `zella_email_intents_one_queue` | #195 | one email intent queue (ARC-7). The location and number emails (sql/zella_location_emails.sql, codes P1 | emails: one intent queue (nothing sent while email_live is off) | PASS `email_system` (88 passed, 0 failed) |
| 62 | `zella_billing_email_fixes` | #195 | billing email fixes (email review of 2 Dec 2026, section 3) and the missing billing emails it found. | billing emails queued correctly (none sent while email is off) | PASS `billing_email_fixes` (31 passed, 0 failed) |
| 63 | `zella_email_must` | #195 | the Must emails of the email review (2 Dec 2026, M1 to M27) and usage emails at 80% and 100% for texts | the "Must" emails queued (none sent while email is off) | PASS `email_system` (88 passed, 0 failed) |
| 64 | `zella_email_documents` | #195 | our own documents (owner decision MA4): receipts with no Stripe invoice, plan change confirmations and | none for business users (server, admin or not yet called) | PASS `billing_tab_reads` (70 passed, 0 failed) |
| 65 | `zella_email_purge_notice` | #195 | the data deletion notice (M18, owner decision AA29). Just before a cancelled business is purged, in the | none for business users (server, admin or not yet called) | PASS `billing_tab_reads` (70 passed, 0 failed) |
| 66 | `zella_billing_admin_reads` | #195 | the billing screens' server reads (claude/billing-screens showed them as "Not built yet"). | none for business users (server, admin or not yet called) | PASS `billing_admin_reads` (35 passed, 0 failed) |
| 67 | `zella_email_number_moves` | #198 | M8, "A move of {phone} was approved: it moves on {date}", queued for the losing business when the owner | none for business users (server, admin or not yet called) | PASS `waiting_emails` (164 passed, 0 failed) |
| 68 | `zella_email_texting_registration` | #198 | M9, "Texting is approved for {business}", and M10, "Your texting registration needs a change", queued | none for business users (server, admin or not yet called) | PASS `texting_registration_email` (18 passed, 0 failed) |
| 69 | `zella_invite_email_gate` | #704 | the invitation emails switch (#169 rebuild R6, docs/admin/PR169_REBUILD_PLAN.md item 8; owner decision | invitation emails switch, off | PASS `invite_emails_switch` (54 passed, 0 failed) |
| 70 | `zella_resend_lock_order` | #722 | Send again and Invite on one business can't deadlock (owner approved 5 Dec 2026; DB-9, REL-1). | none for business users (server, admin or not yet called) | PASS `resend_lock_order` (18 passed, 0 failed) |
| 71 | `zella_ownership_transfer` | #198 | ownership transfer with a code sent to the owner's email, the new owner's acceptance and a 48 hour wait, | business owners: ownership transfer with a code and a 48 hour wait (once the web build uses it) | PASS `waiting_emails` (164 passed, 0 failed) |
| 72 | `zella_support_access` | #198 | ticket-scoped, time-limited, read only support access to one business, visible to it and audited, with | business users: support access is ticket-scoped, visible to the business | PASS `waiting_emails` (164 passed, 0 failed) |
| 73 | `zella_texting_pause` | #198 | a per-business texting pause for carrier spam flags (owner decision AA33; rules COM-10, NN-3, AUT-4, | per-business texting pause | PASS `waiting_emails` (164 passed, 0 failed) |
| 74 | `zella_email_texting_pause` | #198 | M11, "Texts from {business} are paused", queued when Zella Voice pauses a business's texts for carrier | none for business users (server, admin or not yet called) | PASS `waiting_emails` (164 passed, 0 failed) |
| 75 | `zella_rollover_minutes_cap` | #195 | minutes rollover after a downgrade uses the lower plan's cap (owner decision P7, final, 2 Dec 2026; | billing: rollover after a downgrade uses the lower cap | PASS `rollover_minutes` (23 passed, 0 failed) |
| 76 | `zella_business_addons` | #195 | a business's add-ons (owner decision O7, 2 Dec 2026). Creating a business gets an Add ons step after the | admins: Create business gets an Add-ons step | PASS `business_addons` (125 passed, 0 failed) |
| 77 | `zella_billing_tab_reads` | #195 | the server reads and the one action the business Billing tab needs (mock-up MA5, approved 2 Dec 2026, | business users: the Billing tab's reads (once the web build uses them) | PASS `billing_tab_reads` (70 passed, 0 failed) |
| 78 | `zella_setup_actor` | #195 | The inner audit writers name the platform admin a server-side setup save acts for (owner decision, 3 Dec 2026; | none for business users (server, admin or not yet called) | PASS `setup_saves` (0 failed) |
| 79 | `zella_setup_saves` | #195 | The setup wizard's nine saves, each one database transaction (owner decision, 3 Dec 2026; PR #167). | admins: the setup wizard's nine saves, one transaction each | PASS `setup_saves` (0 failed) |
| 80 | `zella_email_switch_on_cutoff` | #195 | Emails queued before email was switched on are never sent (owner decision, 4 Dec 2026, option A: "Don't send | emails queued before email is switched on are never sent | PASS `email_system/switch_on.sh` (20 passed, 0 failed) |
| 81 | `zella_erase_customer_resolution_note` | #215 | erasing a customer also scrubs customer_requests.resolution_note (PRV-5; CodeRabbit security fix, | privacy: erasure also scrubs resolution notes | PASS `erase_customer_resolution_note` (PASS: erasure scrubs resolution notes, queues Vapi deletion, and supports exact rollback and reapply) |
| 82 | `zella_payments_read_access` | #221 | close direct client reads of recorded payments (TEN-9, PRV-2, SEC-8). | **business users**: direct reads of recorded payments closed; screens must use server reads (check the live web build does) | PASS `payments_read_access` (PASS rollback evidence: drift and independent restrictions are refused) |
| 83 | `zella_customer_erasure_hold` | #223 | no customer erasure while the business is under a legal hold (PRV-4; CodeRabbit security fix, PR #223). | privacy: no erasure while under legal hold | PASS `erase_customer_lost_reason` (erase_customer_lost_reason: 45 passed, 0 failed) |
| 84 | `zella_admin_mfa_enrollment` | #226 | a second admin authenticator needs a fresh code from one the admin already has (ACC-19, ACC-30, | admins: a second authenticator needs a code from the first | PASS `admin_mfa_enrollment` (PASS admin MFA enrollment guard, rollback and re-apply; a changed permits table (column, forced row security, ) |
| 85 | `zella_message_code_mask` | #234 | booking confirmation codes are masked when message history is read, never rewritten where it is stored | **business users**: booking confirmation codes masked in message history | PASS `message_code_mask` (PASS applies again after the rollback) |
| 86 | `zella_calendar_link_guard` | #236 | team members can't set an appointment's calendar event, or change its id or business once it exists | team members can't set or change an appointment's calendar event | PASS `calendar_link_guard` (PASS applies again after the rollback) |
| 87 | `zella_erased_notes_cleanup` | #231 | a one time, owner run clean up of the resolution notes left behind by customer erasures done before | adds an owner-run cleanup function (not run by the apply) | PASS `erased_notes_cleanup` (35 passed, 0 failed) |
| 88 | `zella_partner_equal_owner` | #247 | two owners with exactly the same platform rights (owner decision D-80 and its follow up, 4 Dec 2026; | admins: the two owners have the same rights | PASS `partner_equal_owner` (100 passed, 0 failed) |
| 89 | `zella_partner_equal_owner_pending` | #247 | two owners with exactly the same platform rights, for the functions that live in files not applied to | none for business users (server, admin or not yet called) | PASS `partner_equal_owner/pending.sh` (41 passed, 0 failed) |
| 90 | `zella_erase_customer_qualification` | #680 | a customer erasure completes and clears the customer's qualification answers (PRV-5). | privacy: erasure clears qualification answers | PASS `erase_customer_qualification` (erase_customer_qualification: 31 passed, 0 failed) |
| 91 | `zella_erase_customer_lost_reason` | #684 | erasing a customer also clears customers.lost_reason (owner decision D-135, 5 Dec 2026; PRV-5). | privacy: erasure clears lost_reason | PASS `erase_customer_lost_reason` (erase_customer_lost_reason: 45 passed, 0 failed) |
| 92 | `zella_payment_stop` | #671 | the failed payment stop, part R12a: the switch, the one check and the dry run (#169 rebuild, | payment_stop_live switch (off) and dry-run records only | PASS `payment_stop` (53 passed, 0 failed) |
| 93 | `zella_brand_name_full` | #685 | staff and owner notices name the brand in full, "Zella Voice", never "Zella" alone (BRD-1, NN-12). | staff and owner notices say "Zella Voice" in full | PASS `brand_name_full` (ALL PASSED) |
| 94 | `zella_phone_routing_identity` | #263 | a registered number's routing identifiers never change in place (TEN-11, NN-6; owner decision: a number | admins: a saved number's routing IDs can't be rewritten in place (card A4) | PASS `phone_routing_identity` (ALL PASSED) |
| 95 | `zella_released_number_moves` | #263 | a released number goes to a different business only through an approved number move (owner decision | admins: a released number goes to another business only by a move (card A5) | PASS `released_number_moves` (46 passed, 0 failed) |
| 96 | `zella_texting_registration_send_again` | #276 | the business asks Zella Voice to send its texting registration again (M10 "Fix the registration", owner | business users: "Send it again" for texting registration | PASS `texting_send_again` (48 passed, 0 failed) |
| 97 | `zella_admin_number_assign` | #607 | assigning a number is a database rule, and only an approved number move changes a number's business | admins: assigning a number is a database rule; only a move changes its business | PASS `admin_number_assign` (81 passed, 0 failed) |
| 98 | `zella_number_move_closed_destination` | #607 | a number move whose receiving business was canceled or paused after approval is canceled when someone | a move to a business closed after approval is cancelled; admin alerted | PASS `number_move_closed_destination` (21 passed, 0 failed) |

`zella_transfer_numbers_us` (34) is included on its SQL checks; dropping it changes nothing else (all 97 others still
apply). Many suites are shared by two or three files, and the suite named is the file's own, or the one that tests it.

## (2) Not included (54), with the reason
| File | Reason |
|---|---|
| `zella_business_email_send` | refuses without an excluded or blocked file: VERSION_MISMATCH: public.zella_prepare_email(uuid,uuid,text,jsonb,text) is not a version this file was written for |
| `zella_email_action_buttons` | refuses without an excluded or blocked file: VERSION_MISMATCH: public.zella_prepare_email(uuid,uuid,text,jsonb,text) is not a version this file was written for |
| `zella_admin_attention` | own suite fails (3): its fixture's outgoing text is refused by card 08's dispatch destination check (DESTINATION_MISMATCH); suite needs updating |
| `zella_mfa_policy_gap` | own suite fails (4): 5 tables created since it was written (auto_reload_cap_overrides, payment_stop_tables, rollback_approvals, zella_customer_merges, zella_sms_stop_line_days) are not covered; needs a rebuild |
| `zella_plan_limits_closed` | refuses without an excluded or blocked file: VERSION_MISMATCH: public.zella_entitlement_allows(uuid,text,numeric) is not a version this file was written for |
| `zella_stripe_plan_guard` | excluded up front: never apply (superseded by zella_plan_step_guard) |
| `zella_industry_launch_gate` | owner decision: after it, a business can't be created in or moved to an industry that isn't launched (signup and admin flows); 3 security tests (capabilities, presets_v2, store_orders) and dispatch_destination's fail with INDUSTRY_NOT_LAUNCHED; DEPLOY_ORDER: "the tests or the fixtures need updating; which is the owner's decision" |
| `zella_document_second_person` | refuses without an excluded or blocked file: VERSION_MISMATCH: industries.regulated is missing (apply sql/zella_industry_launch_gate.sql first) |
| `zella_texting_sender` | own suite fails (62): its base stops before #678 and lacks card 08's zella_sms_destination, which the rebuilt file needs; suite needs updating |
| `zella_texting_range_guard` | refuses without an excluded or blocked file: VERSION_MISMATCH: something this file needs is missing (apply sql/zella_texting_sender.sql first) |
| `zella_texting_inbound` | its only suite (`texting_sender`) fails (62), see `zella_texting_sender` |
| `zella_business_clock` | refuses without an excluded or blocked file: VERSION_MISMATCH: public.zella_brain_context(uuid) is not the version this file was written against |
| `zella_tool_policy_shared` | excluded up front: held (AI evaluation set, AI-15/AI-16) |
| `zella_caller_lead_match_guard` | excluded up front: D6b owner decision (would make tool_policy_shared chain refuse) |
| `zella_emergency_alert_email` | refuses without an excluded or blocked file: VERSION_MISMATCH: public.zella_ai_voice(text,uuid,text,jsonb) is not a version this file was written for (apply sql/zella_tool_policy_shared.sql first) |
| `zella_callback_customer_backfill` | excluded up front: D5 skip for good (D-257, 0 callbacks) |
| `zella_check_renewals_stripe` | refuses without an excluded or blocked file: VERSION_MISMATCH: public.zella_check_renewals() is not a version this file was written for (apply sql/zella_business_clock.sql first) |
| `zella_stripe_embedded_checkout` | own suite can't build (expects the old zprod3 template; its build re-applies zella_stripe_pipeline and refuses) |
| `zella_stripe_owner_pay` | refuses without an excluded or blocked file: VERSION_MISMATCH: needs zella_stripe_checkout.sql, zella_stripe_embedded_checkout.sql and zella_stripe_pipeline.sql |
| `zella_ai_dates` | refuses without an excluded or blocked file: VERSION_MISMATCH: apply sql/zella_business_clock.sql first |
| `zella_calendar_all_day` | refuses without an excluded or blocked file: VERSION_MISMATCH: apply sql/zella_business_clock.sql first |
| `zella_overnight_hours` | refuses without an excluded or blocked file: VERSION_MISMATCH: apply sql/zella_ai_dates.sql first |
| `zella_email_emergency_ack` | refuses without an excluded or blocked file: VERSION_MISMATCH: public.zella_emergency_ack_check() is missing or not the version this file was written against: apply sql/zella_emergency_ack.sql (claude/aiphone-backend) first |
| `zella_email_industry_updates` | refuses without an excluded or blocked file: VERSION_MISMATCH: industry versions are missing: apply sql/zella_admin_industries.sql (claude/industries-backend) first |
| `zella_business_number_moves` | own suite can't run here (name claim harness: "the template's OID was not recorded") |
| `zella_email_read_only` | refuses without an excluded or blocked file: VERSION_MISMATCH: public.zella_billing_read_only_at(uuid) is missing or not the version this file was written against: apply sql/zella_billing_read_only.sql (claude/business-manage-backend) first |
| `zella_email_safety_lines` | refuses without an excluded or blocked file: VERSION_MISMATCH: industry_safety_applications is missing: apply sql/zella_admin_industries.sql (claude/industries-backend) first |
| `zella_owner_dates` | refuses without an excluded or blocked file: VERSION_MISMATCH: apply sql/zella_ai_dates.sql first |
| `zella_date_cosmetics` | refuses without an excluded or blocked file: VERSION_MISMATCH: apply sql/zella_ai_dates.sql first |
| `zella_invitation_resend_authorization` | excluded up front: D6a owner decision (date cosmetics rebuild) |
| `zella_display_timezone` | own suite (tests/datetime) fails 2: receipt render MISSING_FIELD in _shared/businessEmails.js |
| `zella_american_dates` | refuses without an excluded or blocked file: VERSION_MISMATCH: apply sql/zella_ai_dates.sql first |
| `zella_extra_line_money_rules` | own suite fails 1: the fake Stripe flow |
| `zella_pack_90_days` | refuses without an excluded or blocked file: VERSION_MISMATCH: apply sql/zella_stripe_owner_pay.sql first (this file builds on its version of zella_stripe_on_payment_intent_succeeded) |
| `zella_extra_number_capacity` | refuses without an excluded or blocked file: VERSION_MISMATCH: apply sql/zella_plan_limits_closed.sql and sql/zella_location_number_billing.sql first |
| `zella_onboarding_pack_90_days` | refuses without an excluded or blocked file: VERSION_MISMATCH: public.zella_billing_checkout_addons_grant(billing_checkouts,billing_periods) is missing (apply sql/zella_stripe_owner_pay.sql first) |
| `zella_billing_email_autopay` | refuses without an excluded or blocked file: VERSION_MISMATCH: public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb) does not record collection_method yet (apply sql/zella_stripe_owner_pay.sql first) |
| `zella_staff_sms_dry_run` | excluded up front: D6c owner decision (would make event_dispatch refuse) |
| `zella_record_suggestion_tenant` | excluded up front: held (FOLLOWUPS deploy blocker: erasure cannot clear a suggestion) |
| `zella_voice_model_list` | excluded up front: D6d owner decision (needs the platform setting voice_llm_vapi_models) |
| `zella_call_attempts_cap` | excluded up front: D1 owner decision (data change: callback attempts capped at 2) |
| `zella_envelope_reminders` | excluded up front: D2 owner decision (work envelope, reminder workflows) |
| `zella_envelope_followup_texts` | excluded up front: D3 owner decision (work envelope, follow-up texts workflow) |
| `zella_reminder_retry_wait` | refuses without an excluded or blocked file: VERSION_MISMATCH: the work envelope completion is missing: apply sql/zella_envelope_reminders.sql first |
| `zella_reminder_unknown` | refuses without an excluded or blocked file: VERSION_MISMATCH: apply sql/zella_envelope_reminders.sql first (appointment_reminders.claim_token_hash, zella_platform_alert) |
| `zella_payment_stop_writes` | excluded up front: #746 per-table payment stop decision |
| `zella_payment_stop_calls` | own suite fails 40 (isolation, call gate off/on); also in the payment stop chain whose #746 decision is open |
| `zella_payment_stop_calls_validate` | refuses without an excluded or blocked file: VERSION_MISMATCH: assistant_deliveries_outcome_check is not sql/zella_payment_stop_calls.sql's check (CHECK ((outcome = ANY (ARRAY['served'::text, 'not_ready'::text, 'unknown_number'::text, 'forwarded |
| `zella_owner_invitation_acceptance` | excluded up front: held (04c: production md5 13e7b4a7, needs a reviewed guard rebuild) |
| `zella_money_dates` | refuses without an excluded or blocked file: VERSION_MISMATCH: apply sql/zella_ai_dates.sql first |
| `zella_one_callback_per_transfer` | refuses without an excluded or blocked file: VERSION_MISMATCH: public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text) is not a version this file was written for (3a3e563f928e427288c628068d48d32d) |
| `zella_emergency_callback_late_failure` | refuses without an excluded or blocked file: VERSION_MISMATCH: public.zella_calls_to_callbacks() (d806852d3bbdfa0a6e8e99e80ac7f370) or public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text) (3a3e |
| `zella_erase_customer_everything` | own suite fails 22: its fixtures' late emails are refused by card 08's dispatch destination check (fails before the file too); suite needs updating |
| `zella_form_lead_match` | excluded up front: D4 owner decision (changes live lead forms; 10-minute question) |

**If the set is applied, three excluded files will need a rebuild before they can go** (they refuse after the set,
checked by applying them after it): `zella_invitation_resend_authorization` (D6a; `zella_resend_invitation` changed by
the set), `zella_pack_90_days` (`zella_billing_overview` is changed by included billing files to a version it doesn't
accept) and `zella_onboarding_pack_90_days` (needs `zella_pack_90_days`). All three are excluded today anyway.

## (3) Batches, with read-only post-checks
Fingerprint = `sql/live/fingerprint.sql` run read only, as card 0 C: groups / items / agg md5 (same formula as the
9 Dec pm capture). Every function each batch adds or changes, with its md5, is in
`logs-9dec-max/postcheck-b<N>.txt` (`signature|md5`); the coordinator compares them with one SELECT of
`p.oid::regprocedure::text || '|' || md5(pg_get_functiondef(p.oid))` for those signatures. Before B1: 256 / 5073 / 4490c7663f37c08f27feffa5cd5f6814.

### B1 messaging plumbing and admin reads (files 1 to 13, 13 files)
Files: `zella_event_dispatch`, `zella_business_email`, `zella_business_email_mailbox`, `zella_call_routing_conflict`, `zella_no_card_details`, `zella_business_email_caps`, `zella_business_email_mailbox_link`, `zella_business_email_pending_domains`, `zella_business_staff_notes`, `zella_go_live_payment_wording`, `zella_admin_industry_reads`, `zella_admin_businesses_page`, `zella_admin_setup_state`

- After the batch: fingerprint **256 / 5189 / 49b3826cc554315750fef9857d2a8442**.
- 41 functions added or changed (`postcheck-b1.txt`). Key md5s: `zella_business_for_number(text,text,uuid) 5f066cb575f536698873724a6e4b65ef (call routing)`.
- Also: `select key, value from public.platform_settings where key ~ '_live$'` all false.

### B2 time zones, greetings, plans and offers (files 14 to 29, 16 files)
Files: `zella_customer_timezone`, `zella_reminder_times`, `zella_greeting_brand`, `zella_usage_month`, `zella_cancellations_job`, `zella_admin_documents`, `zella_admin_plans_page`, `zella_pricing_v11`, `zella_offers_owner_only`, `zella_offer_payment_confirm`, `zella_plan_discount_rule`, `zella_plan_catalog_lock`, `zella_plans_offers_reads`, `zella_discount_controls`, `zella_pricing_versions`, `zella_plan_step_guard`

- After the batch: fingerprint **256 / 5473 / bf9da7a3008f1683aed2360f24f06a64**.
- 98 functions added or changed (`postcheck-b2.txt`). Key md5s: `zella_admin_plan_save(uuid,jsonb,jsonb,text) cd933153048125f9e3973829538ed054`; `zella_claim_reminders(integer,text) cbe05693c4237422400b37b7abe4dff2`; `zella_entitlement_allows(uuid,text,numeric) 07da4511fcc637e856e9ba3ac1835937`.
- Also: `select key, value from public.platform_settings where key ~ '_live$'` all false.

### B3 admin safety, switches, AI and phone, locations (files 30 to 57, 28 files)
Files: `zella_texting_registration`, `zella_admin_access_safety`, `zella_live_switches`, `zella_closures_local_day`, `zella_transfer_numbers_us`, `zella_honest_numbers`, `zella_platform_approvers`, `zella_ai_model_gate`, `zella_locations`, `zella_location_reservations`, `zella_location_pilot`, `zella_setup_test_calls`, `zella_number_order_approvers`, `zella_number_moves`, `zella_emergency_ack`, `zella_location_lifecycle`, `zella_call_samples`, `zella_call_search`, `zella_knowledge_gap_counts`, `zella_location_go_live`, `zella_ai_rollouts`, `zella_provider_rates`, `zella_aiphone_today`, `zella_location_book_anyway`, `zella_location_time_zone`, `zella_location_screens`, `zella_location_close_choices`, `zella_location_numbers`

- After the batch: fingerprint **256 / 6041 / dd12a014e3ead7bbecbbd0906d0c14e5**.
- 166 functions added or changed (`postcheck-b3.txt`). Key md5s: `zella_brain_context(uuid) dc1b2a0247fd05cffd11698fccd9ea9b`; `zella_live_switch_request_on(uuid,text,uuid,text) b824d2db878752c0b21849b62680cb49`; `zella_prepare_email(uuid,uuid,text,jsonb,text) 7e84a439c90b9ef1733638854c756d6f`; `zella_prepare_sms(uuid,uuid,text,jsonb,text) 4724dbb5adca331d7074fdfdd2b59f17`.
- Also: `select key, value from public.platform_settings where key ~ '_live$'` all false.

### B4 contact window, emails, billing reads, setup (files 58 to 80, 23 files)
Files: `zella_contact_window`, `zella_location_emails`, `zella_location_number_billing`, `zella_email_intents_one_queue`, `zella_billing_email_fixes`, `zella_email_must`, `zella_email_documents`, `zella_email_purge_notice`, `zella_billing_admin_reads`, `zella_email_number_moves`, `zella_email_texting_registration`, `zella_invite_email_gate`, `zella_resend_lock_order`, `zella_ownership_transfer`, `zella_support_access`, `zella_texting_pause`, `zella_email_texting_pause`, `zella_rollover_minutes_cap`, `zella_business_addons`, `zella_billing_tab_reads`, `zella_setup_actor`, `zella_setup_saves`, `zella_email_switch_on_cutoff`

- After the batch: fingerprint **256 / 6433 / d5c04272e613510e96ebdfa50f011207**.
- 212 functions added or changed (`postcheck-b4.txt`). Key md5s: `zella_claim_reminders(integer,text) f43db5aebd8b19abd1189a7423478cab`; `zella_prepare_sms(uuid,uuid,text,jsonb,text) 57a87a76d551898afe5d6c8c6ade47e0`.
- Also: `select key, value from public.platform_settings where key ~ '_live$'` all false.

### B5 privacy fixes, owners, payment stop R12a, phone numbers (files 81 to 98, 18 files)
Files: `zella_erase_customer_resolution_note`, `zella_payments_read_access`, `zella_customer_erasure_hold`, `zella_admin_mfa_enrollment`, `zella_message_code_mask`, `zella_calendar_link_guard`, `zella_erased_notes_cleanup`, `zella_partner_equal_owner`, `zella_partner_equal_owner_pending`, `zella_erase_customer_qualification`, `zella_erase_customer_lost_reason`, `zella_payment_stop`, `zella_brand_name_full`, `zella_phone_routing_identity`, `zella_released_number_moves`, `zella_texting_registration_send_again`, `zella_admin_number_assign`, `zella_number_move_closed_destination`

- After the batch: fingerprint **256 / 6530 / 5020a1bbbcf2adee03aa55f46eac0e0d**.
- 83 functions added or changed (`postcheck-b5.txt`). Key md5s: `zella_admin_number_assign(uuid,uuid,text,text,text,uuid,text,text,text) 4a287ef28b95ca174d76eb210c353547`; `zella_erase_customer(uuid,uuid) 6448460379d947aa784efe481b965caa`; `zella_phone_routing_identity_guard() c65bb7d1ee170217a6c6a45e946dcc06`.
- Also: `select key, value from public.platform_settings where key ~ '_live$'` all false.

Rollback: each file's own rollback, newest first (rehearsed exact for all 98, twice). Two rollbacks need an owner's
approval through `zella_rollback_approve` first (`zella_platform_approvers`, `zella_admin_mfa_enrollment`), and
`zella_partner_equal_owner`'s needs an active owner admin.

## (4) Lock timeouts at apply time
94 of the 98 have no lock_timeout or NOWAIT of their own: apply each with `set lock_timeout = '5s';` before the file
text (no change to the file). The 4 with their own: `zella_event_dispatch`, `zella_live_switches`,
`zella_texting_registration_send_again`, `zella_admin_number_assign`. List: `logs-9dec-max/needs-lt.txt`.

**Owner should know:** 84 of the 98 lack the `zella_schema_change` lock, and 72 of them are edited by the open lock
sweep #742. Once applied they can't be edited (DB-7), so #742 must drop its changes to those 72 files (or the owner waits
for #742 and this set is rebuilt on it). Safe to apply without the lock only because one person applies one file at a
time.

## (5) Edge functions and n8n workflows (listed only; none deployed)
Name-level check (every database function the code calls exists after the set; it doesn't check argument shapes or
behaviour, so each still needs its own review and deploy card):
- edge `billing-api`: STILL BLOCKED. missing after the set: zella_billing_address_prefill, zella_billing_autopay_next_command, zella_billing_card_checked, zella_billing_checkout_session, zella_billing_checkout_use_hosted ...
- edge `business-email`: BECOMES DEPLOYABLE (names). needs from the set: zella_business_email_status (1)
- edge `document-link`: BECOMES DEPLOYABLE (names). needs from the set: zella_document_open (1)
- edge `owner-provision-business`: BECOMES DEPLOYABLE (names). needs from the set: zella_access_cancel, zella_access_decide, zella_access_request, zella_access_requests, zella_admin_access_set, zella_admin_addons_quote ... (55)
- edge `platform-emails`: BECOMES DEPLOYABLE (names). needs from the set: zella_purge_notice_claim, zella_purge_notice_finish (2)
- edge `reschedule-appointment`: STILL BLOCKED. missing after the set: zella_reschedule_attend
- edge `staff-invite`: BECOMES DEPLOYABLE (names). needs from the set: zella_invite_email_gate (1)
- n8n `zella-email-sender`: STILL BLOCKED. missing after the set: zella_claim_reminders_enveloped
- n8n `zella-followup-emails`: BECOMES DEPLOYABLE (names). needs from the set: zella_business_email_mailbox_credentials (1)
- n8n `zella-followup-texts`: STILL BLOCKED. missing after the set: zella_claim_followup_texts_enveloped
- n8n `zella-meta-sender`: STILL BLOCKED. missing after the set: zella_meta_send_token
- n8n `zella-sms-sender`: STILL BLOCKED. missing after the set: zella_claim_reminders_enveloped

Edge functions and workflows not listed call only functions production already has. That is not proof they are ready
(the 8 Dec inventory: `voice-rules` and the voice workflows need `zella_business_clock`'s behaviour, which is excluded).

## Files
- Logs, scripts, order files, suite logs: `logs-9dec-max/` (`final.txt` is the ordered list; `order-final.txt` the
  rehearsal's order with skips).
