## What changed

CodeAnt's duplicate-code scan flagged setup blocks copied between test scripts. Each copied block now lives in one sourced helper, and the scripts call it (ARC-7). Nothing that is tested changes (QA-2): the same commands run in the same order with the same messages.

| Helper | Shared by | Addresses |
|---|---|---|
| `tests/lib/live_state.sh` | fk_indexes, unsubscribe_limit, tenant_business_id | #308, #298 |
| `tests/lib/pending_full.sh` | rollback_security, n8n_webhook_auth | #324 |
| `tests/lib/seventeen.sh` | messaging, orders | #318 |
| `tests/lib/admin_copy.sh` | plans_list, connection_state/pages, agent_delivery_admin, ai_eval_admin | #326, #303 |
| `tests/lib/provision_stand_in.sh` | plans_list, industry_modules | #326, #306 |
| `tests/lib/live_migration_check.sh` | calendar_link_guard, tool_policy_shared | #322 |
| `tests/lib/pick_template.sh` | call_routing_conflict, no_card_details | #320 |
| `tests/lib/cartesia_template.sh` | admin_languages/lib.sh, silence_timeout/lib.sh | #304 |
| `tests/lib/zbase_copy.sh` | business_email_pending_domains, business_email_mailbox_link | #302 |
| `tests/locations/lib.sh` (`race`) | location_reservations, owner_scenarios | #301 |

Two small side changes:
- Seven scripts with a fixed database name now read `DB` first (`DB=${DB:-zmsg}` and so on). The default name is unchanged. This lets them run under a separate name on the shared test server.
- `location_reservations` now uses owner_scenarios' `race()`, which also records `RACE_SEEN` at the end. location_reservations never reads that value, so its checks and output are unchanged.

Addresses #298
Addresses #301
Addresses #302
Addresses #303
Addresses #304
Addresses #306
Addresses #308
Addresses #318
Addresses #320
Addresses #322
Addresses #324
Addresses #326

Not in this PR: #300, #312, #314, #316 (`tests/extra_line_money_rules/run.sh` is changed by open PR #288). #310 is done in #675 (PR #293 has merged). Thirteen other suites still copy the same live file list. Only the three files CodeAnt named are switched here (AGT-3).

## Tests

All runs used the isolated test server only (socket `/var/lib/postgresql/zella-sec`, port 55433, databases named `zdup_*`). The suites ran on origin/main (ca00ac9b) first, then on this branch. Their PASS/FAIL lines were compared.

| Suite | origin/main | this branch |
|---|---|---|
| fk_indexes | 16 pass, 0 fail | 16 pass, 0 fail, identical |
| unsubscribe_limit | 14 / 0 | 14 / 0, identical |
| tenant_business_id | 14 / 0 | 14 / 0, identical |
| rollback_security | 9 / 0 | 9 / 0, identical |
| n8n_webhook_auth | 18 / 0 | 18 / 0, identical |
| messaging | 6 / 0 | 6 / 0, identical |
| orders | 5 / 0 | 5 / 0, identical |
| calendar_link_guard | 5 / 0 | 5 / 0, identical |
| tool_policy_shared | 6 / 0 | 6 / 0, identical |
| call_routing_conflict | 33 / 0 | 33 / 0, identical |
| no_card_details | 22 / 0 | 22 / 0, identical |
| business_email_pending_domains | 48 / 0 | 48 / 0, identical |
| business_email_mailbox_link | 33 / 0 | 33 / 0, identical |
| location_reservations | 43 / 0 | 43 / 0, identical |
| owner_scenarios | 15 / 0 | 15 / 0 (one message lists four table names in a different order; that list is unordered and varies between runs on main too) |

Not run end to end:
- plans_list, connection_state/pages, industry_modules, agent_delivery_admin and ai_eval_admin need the `zprod3` production schema copy. The test server's `zprod3` is an older copy, so on main and on this branch they stop at the same first step. With `TEMPLATE=zlive` they stop at the fixtures (`ADMIN_EMAIL_NOT_CONFIRMED`) on both. To check them anyway, each script ran on both sides with stub `psql`, `curl`, `node` and `deno` that record every call. The recorded commands and the output were identical. The only differences were line numbers, process IDs and the start order of the two background servers.
- admin_languages and silence_timeout need `zcar_main`, which this server does not have. Their `ensure_template` was run with a stub `psql` on both sides for three cases (no source copy, template current, template stale). The recorded calls and the output were identical.
- `bash -n` passes for every changed and new file.

## Production impact and rollback

Test scripts only. No migration, function, workflow or app change. Nothing is deployed. To roll back, revert this commit.

Rules: ARC-7, QA-1, QA-2, AGT-3.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
