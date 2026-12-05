# CodeAnt duplicate-code issues: triage part 2 (5 Dec 2026)

Scope: every open issue by `codeant-ai[bot]` not listed in `duplicates-triage.md` (that file covers up to #523).
Source: open issues #524 to #601, scanned at commit bcc1d044. Checked on origin/main cd4743e0: no file under `sql/` or
`tests/features/` changed between the two commits, so every cited line range is still current. Total: **78** open issues.
Read only. No issue was closed, edited, labelled or commented on. Re-polled at the end: no new issue after #601.

| Group | Count |
|---|---|
| 1. Must stay duplicated (migrations, rollbacks, frozen production snapshots) | 78 |
| 2. Test scripts | 0 |
| 3. Product code | 0 |

No fix PR is needed for this set: every location is a `sql/` migration, a `sql/rollback/` file, or a frozen test
snapshot of a production function body.

## Group 1: must stay duplicated (78)

### 1a. Only `sql/*.sql` and `sql/rollback/*.sql` (75)
Each migration replaces a whole function with `create or replace` and checks the md5 of the live body it was written
against (DB-3), so successive versions of one function repeat most of its body. Applied migrations are never edited
(DB-7), and each rollback restores the previous body exactly (DB-4). Some cited files are built but still queued in
`docs/admin/DEPLOY_ORDER.md` (for example `zella_extra_number_capacity.sql`, `zella_plan_limits_closed.sql`,
`zella_location_number_billing.sql`, `zella_number_order_approvers.sql`, `zella_staff_sms_dry_run.sql`). They are pinned
the same way: other files guard against their exact bodies and their rollbacks restore exact bodies. Moving shared
lines into a new helper function would change live function bodies and every guard in the chain, which is a new
migration and an owner decision, not a duplicate-code fix.

#524, #525, #526, #527, #528, #529, #530, #531, #532, #533, #534, #535, #536, #537, #538, #539, #541, #542, #543, #544, #545, #546, #547, #548, #549, #550, #551, #552, #553, #554, #555, #556, #558, #560, #561, #562, #563, #564, #565, #566, #567, #568, #569, #570, #571, #572, #573, #574, #575, #576, #577, #578, #579, #580, #581, #582, #583, #584, #585, #586, #587, #588, #589, #590, #591, #592, #593, #594, #595, #596, #597, #598, #599, #600, #601

### 1b. Test fixtures that are frozen copies of production function bodies (3)
`tests/features/extra_tables.sql` says it holds production function bodies "verbatim", copied from the production
catalog on 2026-10-28. Sharing them with a migration would change what is tested (QA-2), so they stay.

#540, #557, #559

| Issue | Locations | Action |
|---|---|---|
| #540 | sql/zella_automation_foundation.sql [368:384]<br>tests/features/extra_tables.sql [25:41]<br>sql/zella_automation_foundation_fix1.sql [9:25] | keep (fixture is production `zella_can_contact`, verbatim) |
| #557 | tests/features/extra_tables.sql [169:184]<br>sql/zella_notify_via.sql [9:25] | keep (fixture is production `zella_mark_staff_sms`, verbatim) |
| #559 | sql/zella_texting_sender.sql [169:186]<br>sql/zella_caller_verification.sql [840:857]<br>sql/rollback/zella_contact_window_rollback.sql [968:985]<br>tests/features/extra_tables.sql [62:79] | keep (fixture is production `zella_prepare_sms`, verbatim) |

### All issues in 1a with locations

| Issue | Locations | Action |
|---|---|---|
| #524 | sql/zella_owner_dates.sql [76:96]<br>sql/zella_ai_dates.sql [59:79]<br>sql/zella_overnight_hours.sql [70:90]<br>sql/zella_money_dates.sql [91:111]<br>sql/zella_american_dates.sql [46:66]<br>sql/zella_date_cosmetics.sql [66:86]<br>sql/zella_display_timezone.sql [35:55] | keep |
| #525 | sql/zella_location_number_billing.sql [540:560]<br>sql/zella_extra_line_money_rules.sql [336:355] | keep |
| #526 | sql/zella_record_links_secrets.sql [159:177]<br>sql/zella_industry_crm.sql [233:250] | keep |
| #527 | sql/zella_stripe_emails.sql [85:102]<br>sql/rollback/zella_money_dates_rollback.sql [107:124] | keep |
| #528 | sql/zella_extra_number_capacity.sql [56:77]<br>sql/zella_plan_limits_closed.sql [64:84] | keep |
| #529 | sql/rollback/zella_usage_month_rollback.sql [36:53]<br>sql/zella_settings_system.sql [171:188] | keep |
| #530 | sql/zella_caller_verification.sql [273:290]<br>sql/zella_ai_dates.sql [306:323] | keep |
| #531 | sql/zella_discount_controls.sql [53:71]<br>sql/rollback/zella_discount_controls_rollback.sql [10:27] | keep |
| #532 | sql/zella_caller_verification.sql [862:882]<br>sql/rollback/zella_contact_window_rollback.sql [990:1010]<br>sql/zella_texting_sender.sql [194:214] | keep |
| #533 | sql/zella_outbound_calls.sql [36:54]<br>sql/rollback/zella_contact_window_rollback.sql [150:168] | keep |
| #534 | sql/zella_texting_range_guard.sql [169:188]<br>sql/zella_texting_sender.sql [244:263] | keep |
| #535 | sql/rollback/zella_contact_window_rollback.sql [225:245]<br>sql/zella_callback_sms.sql [20:38]<br>sql/zella_followup_texts.sql [34:52]<br>sql/zella_followups.sql [204:224] | keep |
| #536 | sql/zella_admin_ops.sql [521:537]<br>sql/zella_admin_templates_manage.sql [56:72] | keep |
| #537 | sql/rollback/zella_ai_dates_rollback.sql [53:72]<br>sql/zella_no_card_details.sql [43:62] | keep |
| #538 | sql/zella_onboarding.sql [93:112]<br>sql/zella_followups.sql [390:410]<br>sql/rollback/zella_overnight_hours_rollback.sql [96:115] | keep |
| #539 | sql/zella_number_order_approvers.sql [21:38]<br>sql/rollback/zella_number_order_approvers_rollback.sql [5:22] | keep |
| #541 | sql/zella_american_dates.sql [71:91]<br>sql/rollback/zella_american_dates_rollback.sql [41:59] | keep |
| #542 | sql/zella_business_clock.sql [1206:1225]<br>sql/rollback/zella_business_clock_rollback.sql [988:1007] | keep |
| #543 | sql/zella_business_clock.sql [1057:1075]<br>sql/rollback/zella_business_clock_rollback.sql [844:862] | keep |
| #544 | sql/rollback/zella_business_clock_rollback.sql [691:709]<br>sql/zella_business_clock.sql [889:907] | keep |
| #545 | sql/rollback/zella_stripe_refunds_rollback.sql [6:22]<br>sql/zella_stripe_refunds.sql [22:38] | keep |
| #546 | sql/zella_record_workflows.sql [354:370]<br>sql/zella_american_dates.sql [110:126] | keep |
| #547 | sql/rollback/zella_stripe_plan_change_rollback.sql [6:22]<br>sql/zella_stripe_plan_change.sql [23:39] | keep |
| #548 | sql/zella_knowledge.sql [195:212]<br>sql/zella_knowledge_learning.sql [28:45] | keep |
| #549 | sql/zella_dispatcher.sql [134:154]<br>sql/zella_dispatch_response.sql [165:183]<br>sql/zella_staff_sms_dry_run.sql [321:339] | keep |
| #550 | sql/zella_followup_emails.sql [146:163]<br>sql/zella_followup_emails.sql [95:112]<br>sql/rollback/zella_contact_window_rollback.sql [358:375] | keep |
| #551 | sql/rollback/zella_owner_dates_rollback.sql [289:306]<br>sql/zella_order_lookup_v2.sql [48:65] | keep |
| #552 | sql/zella_dispatcher.sql [73:94]<br>sql/zella_dispatch_response.sql [55:76] | keep |
| #553 | sql/zella_business_clock.sql [614:630]<br>sql/zella_call_intelligence.sql [74:90] | keep |
| #554 | sql/zella_callback_sms.sql [35:52]<br>sql/zella_followup_emails.sql [118:137]<br>sql/zella_followup_emails.sql [174:194] | keep |
| #555 | sql/rollback/zella_business_clock_rollback.sql [879:894]<br>sql/zella_reconnect.sql [45:60] | keep |
| #556 | sql/zella_email_inbound.sql [60:79]<br>sql/zella_rollback_security.sql [26:44] | keep |
| #558 | sql/rollback/zella_display_timezone_rollback.sql [22:39]<br>sql/rollback/zella_calendar_all_day_rollback.sql [22:39] | keep |
| #560 | sql/zella_business_clock.sql [947:964]<br>sql/rollback/zella_business_clock_rollback.sql [747:764] | keep |
| #561 | sql/rollback/zella_business_clock_rollback.sql [659:676]<br>sql/zella_business_clock.sql [848:865] | keep |
| #562 | sql/rollback/zella_business_clock_rollback.sql [640:657]<br>sql/zella_business_clock.sql [824:841] | keep |
| #563 | sql/rollback/zella_business_clock_rollback.sql [222:237]<br>sql/zella_business_clock.sql [396:411] | keep |
| #564 | sql/zella_plan_limits_closed.sql [159:175]<br>sql/zella_extra_number_capacity.sql [83:99] | keep |
| #565 | sql/rollback/zella_american_dates_rollback.sql [22:39]<br>sql/rollback/zella_date_cosmetics_rollback.sql [50:67] | keep |
| #566 | sql/rollback/zella_extra_line_money_rules_rollback.sql [15:30]<br>sql/zella_extra_line_money_rules.sql [50:65] | keep |
| #567 | sql/zella_record_files.sql [171:188]<br>sql/rollback/zella_record_files_purge_retry_rollback.sql [10:26] | keep |
| #568 | sql/rollback/zella_date_cosmetics_rollback.sql [142:160]<br>sql/rollback/zella_business_clock_rollback.sql [789:807] | keep |
| #569 | sql/zella_spam_protection.sql [1204:1219]<br>sql/rollback/zella_business_clock_rollback.sql [588:603] | keep |
| #570 | sql/zella_n8n_webhook_auth.sql [32:49]<br>sql/zella_resend_signature.sql [13:29] | keep |
| #571 | sql/rollback/zella_ai_dates_rollback.sql [34:51]<br>sql/rollback/zella_overnight_hours_rollback.sql [30:47] | keep |
| #572 | sql/zella_reminder_minutes.sql [40:55]<br>sql/zella_crm_controls.sql [40:59] | keep |
| #573 | sql/rollback/zella_admin_access_safety_rollback.sql [5:21]<br>sql/zella_admin_access_safety.sql [28:44] | keep |
| #574 | sql/zella_email_switch_on_cutoff.sql [67:86]<br>sql/zella_email_delivery.sql [134:151] | keep |
| #575 | sql/zella_account_deletion.sql [117:135]<br>sql/zella_money_dates.sql [415:433] | keep |
| #576 | sql/zella_waitlist_offers.sql [97:112]<br>sql/zella_followup_emails.sql [149:164]<br>sql/rollback/zella_contact_window_rollback.sql [290:305]<br>sql/zella_inbound_replies.sql [76:91] | keep |
| #577 | sql/zella_owner_dates.sql [202:218]<br>sql/rollback/zella_owner_dates_rollback.sql [141:157] | keep |
| #578 | sql/rollback/zella_calendar_all_day_rollback.sql [45:60]<br>sql/zella_calendar_all_day.sql [111:126] | keep |
| #579 | sql/zella_number_orders.sql [25:39]<br>sql/rollback/zella_number_orders_rollback.sql [11:25] | keep |
| #580 | sql/zella_caller_verification.sql [441:457]<br>sql/zella_tool_policy_shared.sql [84:99] | keep |
| #581 | sql/rollback/zella_pricing_v11_rollback.sql [14:28]<br>sql/zella_pricing_v11.sql [56:70] | keep |
| #582 | sql/rollback/zella_tables_rollback.sql [205:219]<br>sql/rollback/zella_report_schedules_rollback.sql [58:72] | keep |
| #583 | sql/rollback/zella_email_intents_one_queue_rollback.sql [21:35]<br>sql/zella_location_emails.sql [62:76] | keep |
| #584 | sql/zella_extra_line_money_rules.sql [495:510]<br>sql/zella_location_number_billing.sql [663:678] | keep |
| #585 | sql/rollback/zella_business_clock_rollback.sql [813:827]<br>sql/zella_billing_events.sql [105:119] | keep |
| #586 | sql/zella_dispatch_response.sql [44:58]<br>sql/zella_staff_sms_dry_run.sql [188:206] | keep |
| #587 | sql/zella_business_clock.sql [1104:1120]<br>sql/rollback/zella_business_clock_rollback.sql [889:905] | keep |
| #588 | sql/zella_business_clock.sql [1080:1102]<br>sql/rollback/zella_business_clock_rollback.sql [866:888] | keep |
| #589 | sql/zella_business_email_caps.sql [152:166]<br>sql/zella_business_email.sql [374:388] | keep |
| #590 | sql/rollback/zella_callback_scheduling_edit_rollback.sql [2:18]<br>sql/zella_callback_scheduling_edit.sql [12:28] | keep |
| #591 | sql/rollback/zella_setup_actor_rollback.sql [117:133]<br>sql/zella_setup_actor.sql [145:161]<br>sql/zella_knowledge.sql [87:103] | keep |
| #592 | sql/rollback/zella_ai_dates_rollback.sql [58:73]<br>sql/rollback/zella_no_card_details_rollback.sql [17:32] | keep |
| #593 | sql/zella_callback_sms.sql [35:51]<br>sql/zella_followup_emails.sql [174:190]<br>sql/rollback/zella_contact_window_rollback.sql [381:397] | keep |
| #594 | sql/zella_sms_sender.sql [58:74]<br>sql/zella_caller_verification.sql [857:873]<br>sql/rollback/zella_contact_window_rollback.sql [985:1001] | keep |
| #595 | sql/zella_money_dates.sql [218:234]<br>sql/rollback/zella_money_dates_rollback.sql [137:153] | keep |
| #596 | sql/zella_money_dates.sql [174:190]<br>sql/rollback/zella_money_dates_rollback.sql [95:111] | keep |
| #597 | sql/rollback/zella_money_dates_rollback.sql [370:384]<br>sql/zella_lifecycle.sql [11:25] | keep |
| #598 | sql/zella_staff_extras.sql [53:67]<br>sql/rollback/zella_owner_dates_rollback.sql [58:72] | keep |
| #599 | sql/zella_record_workflows.sql [224:241]<br>sql/zella_business_clock.sql [290:307] | keep |
| #600 | sql/zella_followup_emails.sql [218:233]<br>sql/zella_email_sender.sql [165:181] | keep |
| #601 | sql/rollback/zella_business_clock_rollback.sql [836:850]<br>sql/zella_security_extras.sql [99:113] | keep |

## Group 2: test scripts (0)

None.

## Group 3: product code (0)

None.

## Deferred (an open PR touches the file)

None: no Group 2 or 3 issue in this set.
