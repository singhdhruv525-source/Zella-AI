# CodeAnt duplicate-code issues: triage (5 Dec 2026)

Source: open issues by `codeant-ai[bot]` (state=open), scanned at commit bcc1d044 (origin/main). Total: **223** open issues.
Read only. No issue was closed, edited or commented on.

| Group | Count |
|---|---|
| 1. Must stay duplicated (migrations, rollbacks, frozen production snapshots) | 195 |
| 2. Test scripts | 17 (5 deferred) |
| 3. Product code | 11 (1 deferred) |

## Group 1: must stay duplicated (195)

### 1a. Only `sql/*.sql` and `sql/rollback/*.sql` (187)
Applied migrations are never edited (DB-7) and each stays self-contained; rollbacks restore the previous body exactly (DB-4).
The duplication is the expected "new version of a function" plus "exact rollback copy".

#305, #307, #309, #311, #313, #315, #317, #319, #321, #323, #325, #328, #329, #331, #333, #335, #337, #339, #343, #345, #347, #348, #349, #350, #351, #352, #353, #354, #355, #356, #357, #359, #360, #361, #362, #363, #364, #365, #366, #367, #368, #369, #370, #371, #372, #373, #374, #375, #376, #377, #379, #380, #381, #382, #383, #384, #385, #386, #387, #388, #389, #390, #391, #392, #393, #394, #395, #396, #397, #398, #399, #400, #402, #403, #404, #405, #406, #407, #408, #409, #410, #411, #413, #415, #416, #417, #418, #419, #420, #421, #422, #423, #424, #425, #426, #427, #428, #429, #430, #431, #433, #434, #435, #436, #437, #438, #439, #440, #441, #442, #443, #444, #445, #446, #447, #448, #449, #450, #451, #452, #453, #454, #455, #456, #457, #458, #459, #460, #461, #462, #463, #464, #465, #466, #467, #468, #469, #470, #471, #472, #473, #474, #475, #476, #477, #478, #479, #480, #481, #482, #483, #484, #485, #486, #487, #488, #490, #492, #494, #495, #496, #497, #498, #499, #500, #501, #502, #503, #504, #505, #506, #507, #508, #509, #510, #511, #512, #513, #514, #515, #516, #517, #518, #519, #521, #522, #523

### 1b. Test fixtures that are frozen copies of production function bodies (8)
`tests/features/extra_tables.sql` ("function bodies verbatim" from the production catalog, 2026-10-28),
`tests/security_fixes/prod_claim_reminders.sql` (production's zella_claim_reminders at md5 50d4d7b4) and
`tests/voice-reliability/live_two.sql` are pinned snapshots that tests apply to reproduce a specific production version.
Sharing them with a migration would change what is tested (QA-2), so they stay.

#341, #378, #412, #414, #432, #489, #493, #520

| Issue | Locations | Action |
|---|---|---|
| #341 | tests/security_fixes/prod_claim_reminders.sql [19:45]<br>sql/rollback/zella_contact_window_rollback.sql [431:457]<br>sql/zella_reminder_times.sql [268:294] | fix |
| #378 | tests/features/extra_tables.sql [50:76]<br>sql/zella_sms_sender.sql [32:58] | fix |
| #412 | tests/security_fixes/prod_claim_reminders.sql [2:45]<br>sql/zella_caller_verification.sql [768:811]<br>sql/rollback/zella_reminder_times_rollback.sql [106:149] | fix |
| #414 | sql/rollback/zella_overnight_hours_rollback.sql [158:204]<br>tests/voice-reliability/live_two.sql [0:46] | fix |
| #432 | sql/rollback/zella_overnight_hours_rollback.sql [164:204]<br>sql/zella_voice_rules.sql [81:124]<br>tests/voice-reliability/live_two.sql [6:46] | fix |
| #489 | sql/zella_sms_sender.sql [58:80]<br>tests/features/extra_tables.sql [79:101] | fix |
| #493 | tests/features/extra_tables.sql [61:95]<br>sql/rollback/zella_contact_window_rollback.sql [967:1001]<br>sql/zella_caller_verification.sql [839:873] | fix |
| #520 | tests/features/extra_tables.sql [44:62]<br>sql/rollback/zella_contact_window_rollback.sql [945:963]<br>sql/zella_caller_verification.sql [819:837] | fix |

## Group 2: test scripts (17)

| Issue | Locations | Action |
|---|---|---|
| #298 | tests/tenant_business_id/run.sh [10:20]<br>tests/unsubscribe_limit/run.sh [9:19]<br>tests/fk_indexes/run.sh [8:20] | fix |
| #300 | tests/location_number_billing/run.sh [50:70]<br>tests/extra_line_money_rules/run.sh [58:80] | DEFER: open PR #288 |
| #301 | tests/location_reservations/run.sh [97:116]<br>tests/owner_scenarios/run.sh [36:55] | fix |
| #302 | tests/business_email_pending_domains/run.sh [25:41]<br>tests/business_email_mailbox_link/run.sh [23:40] | fix |
| #303 | tests/agent_delivery_admin/run.sh [13:27]<br>tests/ai_eval_admin/run.sh [12:26] | fix |
| #304 | tests/admin_languages/lib.sh [12:25]<br>tests/silence_timeout/lib.sh [12:25] | fix |
| #306 | tests/industry_modules/run.sh [25:38]<br>tests/plans_list/run.sh [18:30] | fix |
| #308 | tests/fk_indexes/run.sh [7:20]<br>tests/unsubscribe_limit/run.sh [8:19] | fix |
| #310 | tests/callback_scheduling_edit/run.sh [60:77]<br>tests/security_fixes/invitation_resend_authorization.sh [142:159] | DEFER: open PR #293 (tests/security_fixes/invitation_resend_authorization.sh) |
| #312 | tests/location_number_billing/run.sh [235:246]<br>tests/extra_line_money_rules/run.sh [41:52] | DEFER: open PR #288 |
| #314 | tests/location_number_billing/run.sh [51:63]<br>tests/billing_email_fixes/run.sh [28:39]<br>tests/extra_line_money_rules/run.sh [59:73] | DEFER: open PR #288 (tests/extra_line_money_rules/run.sh) |
| #316 | tests/extra_line_money_rules/run.sh [29:39]<br>tests/location_number_billing/run.sh [24:34] | DEFER: open PR #288 (tests/extra_line_money_rules/run.sh) |
| #318 | tests/messaging/run.sh [6:15]<br>tests/orders/run.sh [6:15] | fix |
| #320 | tests/call_routing_conflict/run.sh [25:36]<br>tests/no_card_details/run.sh [21:31] | fix |
| #322 | tests/calendar_link_guard/run.sh [25:34]<br>tests/tool_policy_shared/run.sh [14:26] | fix |
| #324 | tests/rollback_security/run.sh [7:16]<br>tests/n8n_webhook_auth/run.sh [7:16] | fix |
| #326 | tests/plans_list/run.sh [11:20]<br>tests/connection_state/pages.sh [9:18] | fix |

## Group 3: product code (11)

| Issue | Locations | Action |
|---|---|---|
| #299 | web/supabase/functions/business-email/oauth.ts [26:42]<br>web/supabase/functions/calendar-connect/logic.ts [19:32] | fix |
| #327 | n8n/src/sms-task-plan.js [3:25]<br>n8n/src/email-task-plan.js [3:24] | fix |
| #330 | n8n/src/email-plan.js [8:31]<br>n8n/src/sms-plan.js [8:29] | fix |
| #332 | n8n/src/email-task-decide.js [29:42]<br>n8n/src/email-decide.js [30:43] | fix |
| #334 | n8n/src/email-task-after-send.js [4:16]<br>n8n/src/email-after-send.js [4:16] | fix |
| #336 | n8n/src/sms-decide.js [15:26]<br>n8n/src/sms-task-decide.js [14:25] | fix |
| #338 | web/src/formFields.jsx [130:145]<br>web/src/formFields.jsx [103:118] | fix |
| #340 | web/src/IndustryConfiguration.jsx [596:606]<br>web/src/wizard/TerminologyStep.jsx [30:40] | fix |
| #342 | web/src/styles/components.css [847:859]<br>web/src/IndustryConfiguration.css [49:62] | fix |
| #344 | web/src/OwnerDashboard.css [592:604]<br>web/src/OwnerDashboard.css [1296:1308] | fix |
| #346 | web/src/CreateBusinessWizard.css [94:105]<br>web/src/OwnerPages.css [76:88] | DEFER: open PR #286 (CreateBusinessWizard.css), #401 and #269 (OwnerPages.css) |

## Deferred (an open PR touches the file)
- #300: #288
- #310: #293 (tests/security_fixes/invitation_resend_authorization.sh)
- #312: #288
- #314: #288 (tests/extra_line_money_rules/run.sh)
- #316: #288 (tests/extra_line_money_rules/run.sh)
- #346: #286 (CreateBusinessWizard.css), #401 and #269 (OwnerPages.css)

## Outcome (5 Dec 2026)

Draft PRs (none merged, no issue touched):
- #606 tests/lib helpers: addresses #298 #301 #302 #303 #304 #306 #308 #318 #320 #322 #324 #326 (head 5f1c74f2)
- #608 n8n shared parts: addresses #327 #330 (head c9d428ec); generated workflows byte-identical
- #609 edge signing helpers: addresses #299 (head 1fa2e2cd); calendar-connect and business-email need a redeploy to match source
- #640 web: addresses #338 #340 #344 (head 0c4e15d8)

Group 3 items left as they are, with reasons in the PRs: #332, #336 (reminder vs follow-up workers: different ids, RPCs, retries);
#334 (behavior differs: only follow-up emails name 429/timeouts, owner question); #342 (cascade change, needs the real page).
Deferred: #300 #312 #314 #316 (PR #288), #310 (PR #293), #346 (PRs #286, #401, #269).

## Follow-up (owner: "fix it", 5 Dec 2026)
- #672 D-129: reminder emails name a rate limit or timeout and wait 30 minutes after a 429 (n8n + sql/zella_reminder_retry_wait.sql, built, not applied); then one copy of the provider result: addresses #334
- #673 one copy of the Decide result: addresses #332 #336
- #674 .ic-apply joins the shared info banner rule (0 computed style differences in Chrome): addresses #342
- #675 schema lock race helpers: addresses #310 (PR #293 merged)
- Still deferred: #300 #312 #314 #316 (PR #288 open), #346 (PRs #286, #401, #269 open)
- #677 D-129 extended to texts (stacked on #672)
