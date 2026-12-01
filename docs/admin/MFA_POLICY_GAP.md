# The two step sign in policy: tables that lacked it (1 Dec 2026)

**Status:** fix built, not applied (`sql/zella_mfa_policy_gap.sql`, needs the owner's approval, NN-4). Found on an
isolated build of production's structure (`tests/lib/build_live.sh`: the baseline plus every file in `sql/MANIFEST`),
never on production.

## How the policy works today

`sql/zella_mfa_enforcement.sql` (applied) enforces two step sign in in two layers:

1. `zella_pre_request()`, PostgREST's pre-request hook, refuses every API call (tables and functions) with
   `MFA_REQUIRED` when `zella_mfa_satisfied()` is false.
2. A policy named `zella_mfa_required` on each public table with row security, and on `storage.objects`:
   **RESTRICTIVE**, **for all**, **to authenticated**, `using ((select public.zella_mfa_satisfied())) with check (same)`.
   It covers paths that don't pass the API's hook (Realtime, Storage, direct connections as `authenticated`). Being
   restrictive, it is ANDed with the table's other policies and grants nothing on its own.

The file added it with a loop over **the tables that existed when it ran**. Tables made by later files got it only when
their file remembered (for example `zella_money`, `zella_record_files`, `zella_support_replies`). No later helper or
event trigger adds it.

`zella_mfa_satisfied()` (production version from `sql/zella_admin_mfa.sql`, md5 `2a448f1e…`) is true when:

- there is no user in the token (service role, server code, anonymous visitors); or
- the session is `aal2` (the code was entered); or
- the person has no **verified** authenticator **and** is not an active platform admin.

So a signed in business member **without** two step sign in (no factor, or only an unfinished one) is never affected.
It refuses only (a) a person who set up an authenticator but signed in without the code (`aal1`), and (b) an active
Zella Voice platform admin at `aal1`, set up or not. For those sessions a table with the policy reads 0 rows and
every write fails the row security check. Adding it to more tables can't lock out anyone it doesn't already lock out
everywhere else: the same sessions are already refused by layer 1 on every API call and by the policy on 155 tables.

## What was found

215 public tables have row security on. 155 carry `zella_mfa_required`; **60 don't**. All 60 were made after
`zella_mfa_enforcement`. None has row security off and no table here needs it turned off.

- **9 are readable by signed in people today** (SELECT grant plus a permissive policy). Through the API they are
  already covered by layer 1; on other paths an `aal1` session of a person the rule covers could read them. Before the
  fix such a session read its own business's `business_capabilities` and `platform_emails` rows and
  `industry_message_policy` (`tests/mfa_policy_gap/run.sh`, "before"). The five restaurant table tables were already
  shielded indirectly: their policy reads `business_members` as the caller, and `business_members` has the policy.
- **51 are server only**: row security on, no policy and no grant to `authenticated` or `anon`. No signed in
  person can reach them today; the policy changes nothing for them now. They get it so that a later grant and policy
  (the way the 9 above became readable) can't open a table without the two step rule.

Who can read which of the 9:

| Table | Read by |
|---|---|
| `automation_channel_reviews` | owner, admin, manager of that business (`zella_has_role`) |
| `business_capabilities` | any active member of that business (`zella_is_member`) |
| `industry_message_policy` | every signed in person (`using (true)`; platform configuration, no tenant data) |
| `platform_emails` | owner, admin of that business |
| `restaurant_tables`, `table_blocks`, `table_combinations`, `table_events`, `table_states` | active members of that business (policy reads `business_members`) |

No signed in person can write any of the 60; writes go through security definer functions or the service role.

## Every table

Scope per TEN-10: *tenant* = `business_id not null`; *mixed* = nullable `business_id`; *platform* = no `business_id`.
"Service role" is its table grant (it bypasses row security; the policy is only for `authenticated`). Every row: **gets
the policy**.

| Table | Scope | Signed in people today | Service role |
|---|---|---|---|
| `automation_channel_reviews` | tenant | SELECT through its policy (below) | read insert update delete |
| `business_capabilities` | tenant | SELECT through its policy (below) | read insert update delete |
| `industry_message_policy` | platform | SELECT through its policy (below) | read insert update delete |
| `platform_emails` | tenant | SELECT through its policy (below) | definer functions only |
| `restaurant_tables` | tenant | SELECT through its policy (below) | read insert update delete |
| `table_blocks` | tenant | SELECT through its policy (below) | read insert update delete |
| `table_combinations` | tenant | SELECT through its policy (below) | read insert update delete |
| `table_events` | tenant | SELECT through its policy (below) | read insert update delete |
| `table_states` | tenant | SELECT through its policy (below) | read insert update delete |
| `ai_call_verification_failures` | tenant | none (no grant, no policy) | read insert update delete |
| `ai_eval_runs` | tenant | none (no grant, no policy) | definer functions only |
| `allowance_buckets` | tenant | none (no grant, no policy) | read insert update delete |
| `assistant_deliveries` | mixed | none (no grant, no policy) | read insert delete |
| `auto_reload_settings` | tenant | none (no grant, no policy) | read insert update delete |
| `billing_checkouts` | tenant | none (no grant, no policy) | read insert update  |
| `billing_disputes` | tenant | none (no grant, no policy) | read insert update  |
| `billing_email_intents` | tenant | none (no grant, no policy) | read insert update  |
| `billing_invoices` | tenant | none (no grant, no policy) | read insert update  |
| `billing_outbox` | tenant | none (no grant, no policy) | read insert update  |
| `billing_pack_catalog` | platform | none (no grant, no policy) | read insert update delete |
| `billing_periods` | tenant | none (no grant, no policy) | read insert update delete |
| `billing_plan_changes` | tenant | none (no grant, no policy) | read insert update  |
| `billing_quarantine` | mixed | none (no grant, no policy) | read insert update  |
| `billing_reconcile_runs` | platform | none (no grant, no policy) | read insert  |
| `billing_refunds` | tenant | none (no grant, no policy) | read insert update  |
| `billing_stripe_links` | tenant | none (no grant, no policy) | read insert update  |
| `business_deletion_requests` | tenant | none (no grant, no policy) | read insert update delete |
| `business_document_cleanup` | platform | none (no grant, no policy) | read  |
| `business_export_jobs` | mixed | none (no grant, no policy) | read  |
| `business_export_rows` | platform | none (no grant, no policy) | definer functions only |
| `business_export_tables` | platform | none (no grant, no policy) | definer functions only |
| `business_plans` | tenant | none (no grant, no policy) | read insert update delete |
| `business_recording_policies` | tenant | none (no grant, no policy) | read insert update delete |
| `business_report_runs` | tenant | none (no grant, no policy) | read insert update delete |
| `business_report_schedules` | tenant | none (no grant, no policy) | read insert update delete |
| `config_migration_snapshots` | tenant | none (no grant, no policy) | read insert update delete |
| `data_retention_policies` | platform | none (no grant, no policy) | read insert update delete |
| `google_lead_events` | tenant | none (no grant, no policy) | read insert update delete |
| `google_lead_keys` | tenant | none (no grant, no policy) | read insert update delete |
| `ledger_operation_keys` | mixed | none (no grant, no policy) | read insert update  |
| `legal_holds` | tenant | none (no grant, no policy) | read insert update delete |
| `money_ledger` | mixed | none (no grant, no policy) | read insert update  |
| `number_orders` | mixed | none (no grant, no policy) | read insert update delete |
| `oauth_states` | tenant | none (no grant, no policy) | read insert update delete |
| `pack_purchases` | tenant | none (no grant, no policy) | read insert update delete |
| `platform_alert_rules` | platform | none (no grant, no policy) | read insert update delete |
| `platform_report_runs` | platform | none (no grant, no policy) | read insert update delete |
| `provider_deletions` | mixed | none (no grant, no policy) | read insert update delete |
| `record_workflow_presets` | platform | none (no grant, no policy) | read insert update delete |
| `retention_purge_runs` | mixed | none (no grant, no policy) | read insert update delete |
| `retention_removed_files` | platform | none (no grant, no policy) | read insert update delete |
| `scheduled_job_intents` | platform | none (no grant, no policy) | read insert update delete |
| `store_lookup_guards` | tenant | none (no grant, no policy) | definer functions only |
| `support_ticket_notes` | platform | none (no grant, no policy) | read insert update delete |
| `usage_charges` | tenant | none (no grant, no policy) | read insert update delete |
| `vapi_refusals` | platform | none (no grant, no policy) | read insert update delete |
| `zella_function_archive` | platform | none (no grant, no policy) | definer functions only |
| `zella_migration_settings` | platform | none (no grant, no policy) | definer functions only |
| `zella_migration_values` | platform | none (no grant, no policy) | definer functions only |
| `zella_text_archive` | platform | none (no grant, no policy) | definer functions only |

Totals: 34 tenant, 8 mixed, 18 platform. **60 found, 60 fixed, 0 excluded.**

## Why none is excluded

The architecture's rule is the policy on **every** table with row security (§6.13, and the existing check in
`tests/security/mfa_test.sql`). Excluding the 51 unreachable tables would leave exactly the trap that produced the 9:
a later file adds a grant and a permissive policy and forgets the two step rule. The policy can't widen access, so
adding it where nothing is granted is harmless.

Not covered by this file: production's three manual backup tables `backup_20261104_presets`, `_records`, `_types`
(row security on, no policies, no API grants; outside the repo's build, so not tested here). The migration names its
60 tables explicitly and never loops over "every table", so it can't touch them. Adding the policy to them, or
dropping them, is the owner's decision.

## Observations, not changed here

- TEN-10: the 8 mixed tables have a nullable `business_id` but no explicit `scope` column; and
  `business_export_rows`, `business_export_tables`, `support_ticket_notes`, `retention_removed_files` and
  `business_document_cleanup` hold business data without a `business_id` of their own (they hang off a parent row).
  All are server only, so this is not an exposure today.
- `tests/security/run.sh` builds the 4 Nov baseline plus 23 listed migrations, not the full manifest, so its
  "every table carries the policy" check sees 139 tables and could not catch this gap. The guard in
  `tests/mfa_policy_gap/run.sh` runs on the full live build.

## The fix

`sql/zella_mfa_policy_gap.sql`: one transaction; version guard (helper md5, every existing `zella_mfa_required` is the
known pattern, every listed table exists with row security on, else `VERSION_MISMATCH` and nothing changes); then for
each of the 60 tables without the policy, the same `create policy` as `zella_mfa_enforcement`, plus a comment
`zella_mfa_policy_gap: …` that marks it as this file's. Idempotent.

Rollback `sql/rollback/zella_mfa_policy_gap_rollback.sql` (run with `sql/rollback/run.sh`): drops
`zella_mfa_required` only on the 60 tables and only where it carries this file's comment and still has its form;
refuses on a changed helper (`VERSION_MISMATCH`) or a changed policy (`DRIFT`). Tested to restore `pg_policies`
exactly.

Tests: `tests/mfa_policy_gap/run.sh` (34 checks).
