## Release rehearsal (QA-5; 5 Dec 2026)

The order of every pending file is now also kept machine readable in `docs/admin/deploy-order.d/`, one small file per
pending migration, which `scripts/deploy_order.mjs` assembles into one line per file in apply order. The sections above stay the explanation in words; the two change together, in the same pull request
as the migration they are about. The sections above give the order only for the files they cover, in prose, so they
can't be parsed reliably; the assembled order is the one the rehearsal reads.

- **Pending** means a file of `sql/` that is neither in `sql/MANIFEST` (applied after the baseline) nor in
  `docs/admin/before-baseline.txt` (the files from before the 4 Nov 2026 baseline: every file of the repository's
  first import that `sql/MANIFEST` doesn't list; none is "built, not applied" in `docs/SCHEMA_STATUS.md`). On 5 Dec 2026:
  114 pending files, 133 applied, 124 before the baseline. Merging main then added 3 pending files to the order, so 117:
  `zella_tool_policy_shared` (#235) and `zella_emergency_alert_email` (#248) right after `zella_business_clock` (each
  needs the files before it: `zella_transfer_numbers_us`, `zella_contact_window` and `zella_business_clock`), and
  `zella_invitation_resend_authorization` (#239) right after `zella_date_cosmetics`. Merging main bcc1d044 added 5 more,
  so 122 pending (133 applied, 124 before the baseline, 379 files in all), each after its prerequisites and before
  `zella_money_dates`, which stays last: `zella_erased_notes_cleanup` (#231, after
  `zella_erase_customer_resolution_note`), `zella_onboarding_pack_90_days` (#230, after `zella_stripe_owner_pay` and
  `zella_pack_90_days`), `zella_staff_sms_dry_run` (#246, after `zella_event_dispatch`), `zella_partner_equal_owner`
  and `zella_partner_equal_owner_pending` (#247, after `zella_admin_access_safety`, `zella_live_switches` and
  `zella_platform_approvers`; the second after every file whose owner checks it changes). Merging main 9156f3f7 added
  `zella_inbound_email_sender` (#256; it needs only production's receiver), before `zella_money_dates`: 123 pending
  (133 applied, 124 before the baseline, 380 files). Merging main 812766f6 added `zella_plan_step_guard` (#227, step
  9a of Plans and offers, right after `zella_pricing_versions`) and `zella_legal_hold_deletions` (#232; it needs only
  production's retention and legal hold functions), before `zella_money_dates`: 125 pending (133 applied, 124 before
  the baseline, 382 files). Merging main 59e971bb (6 Dec 2026) added 13: `zella_shared_number_stop` right before `zella_texting_inbound`
  (that file calls it); `zella_caller_lead_match_guard` and `zella_callback_call_tenant_fk` right after
  `zella_tool_policy_shared` (both accept its version); `zella_check_renewals_stripe` after `zella_business_clock`'s
  group; `zella_business_number_moves` after `zella_email_number_moves` and `zella_invite_email_gate` after
  `zella_invitation_resend_authorization` (each file says apply those first); and `zella_admin_member_role`,
  `zella_tenant_mismatch_log`, `zella_record_suggestion_tenant`, `zella_voice_model_list`, `zella_call_attempts_cap`,
  `zella_envelope_reminders` and `zella_dispatch_destination` before `zella_money_dates` (each depends only on
  production or on files before it): 138 pending. Merging main again on 6 Dec 2026 added 12, each before
  `zella_money_dates` after its prerequisites (the deploy order (`docs/admin/deploy-order.d/`) says why for each): the two erasure fixes,
  `zella_envelope_followup_texts`, `zella_reminder_retry_wait`, `zella_payment_stop` and `zella_payment_stop_writes`,
  `zella_auto_reload_cap_max`, `zella_calls_at_same_time`, `zella_owner_invitation_acceptance`,
  `zella_preset_field_privacy` and `zella_brand_name_full`; and `zella_rollback_approvals` right before
  `zella_platform_approvers`, since it guards that file's rollback and `zella_admin_mfa_enrollment`'s (its DEPLOY line).
  Those two rollbacks need a Zella Voice owner's approval: the rehearsal's fake owner admin gives it, in the run's own
  copy, just before each runs (printed as SEED). 150 pending.
- `tests/release_rehearsal/run.sh` first checks that the order lists every pending file exactly once, and no applied,
  unknown or before-baseline file, each with its rollback. Then, on its own isolated databases (QA-1; dropped on exit),
  it builds production (baseline plus `sql/MANIFEST`, fingerprint checked), applies each file in order in its own
  read committed transaction and runs it a second time (DB-2). `psql -f` wraps nothing, so each file must be one
  transaction itself (its first statement `begin`, its last `commit`, one of each), or it is refused unapplied; a failed
  apply that still left something behind (a commit the check can't see) is reported with what it left, and nothing more
  is applied, even with `--keep-going`. It runs the security suite (on copies named with a short prefix of its own, so every test's database name passes the isolation guard; a suite refused part way is a failure, never a partial result), rolls everything back newest
  first and checks the schema after each rollback against the snapshot taken before that file's apply (functions with
  their md5, tables, columns, constraints, indexes, policies, triggers, grants, scheduled jobs; a file's declared keeps
  hide only its own rollback's items), and applies everything
  again. It names the file, the step and the error. `--keep-going` applies every file to list all failures.
- `ZPG_COLLATION=icu:und` (21 Dec 2026) builds the base with ICU's root collation instead of the test server's `C`, so
  text sorts as it does in production. Production refused `sql/zella_pricing_v12.sql` (`VERSION_MISMATCH`, nothing
  changed) because its content md5 sorted rows by the database's collation; a rehearsal under `C` could not see that.
  Run it both ways before a release. `sql/baseline/restore.sh` and `tests/lib/build_live.sh` take the same setting.
- A line may say `skip: <reason>` (a file that needs data or an external precondition, or one `docs/SCHEMA_STATUS.md`
  marks "never apply"; the reason is printed. Three do: `zella_stripe_plan_guard`, superseded by
  `zella_plan_step_guard`; `zella_callback_customer_backfill`, skipped at the 7 Dec 2026 deploy under D-257 and never to
  be applied (the record stays, #725's step 4); and `zella_voice_model_list`, which needs the owner's platform setting
  `voice_llm_vapi_models`) or
  `keeps: <tables>; <reason>` (what its rollback keeps on purpose, DB-4; only what the rollback leaves of those objects
  is left out of the exact comparison, never a change to them, and they are printed: what the file's apply created is
  expected as that apply left it, and a kept table or column that existed before the apply is expected exactly as it
  was before it with only the declared renames applied, nothing taken from after the apply, so a rollback can't leave it
  with row security off, a grant, a new policy or index (one naming the renamed column included) or a lost one; QA-5,
  SEC-8). Every exit of the rehearsal prints exactly one `RESULT:` line (NN-11). Eleven rollbacks keep a table or
  a column with its rows; each says so in its header.
- What it compares (CodeAnt review of #284): the schema item by item (functions with their md5, owner and grants;
  tables, views, sequences and schemas with their owner; partition keys and strategies; every type's owner and grants,
  enums included; comments, rules, event triggers, publications, extended statistics, extensions, collations and other
  objects with their owners; column storage and statistics; clustering; database and Supabase role settings, attributes
  and memberships; internal (foreign key) triggers and their enabled state; aggregates; grants on built-in objects
  that differ from pg_init_privs; large objects; foreign table, server and wrapper options; the full list is in
  `tests/release_rehearsal/schema.sql`'s header; sequence values are compared by `run.sh`'s `rows()`, so a rollback that leaves a sequence's last value or is_called changed is reported at the second apply) and, for each file's second run and each rollback's second
  run, every table's number of rows (DB-2: a second run adds or removes no row). Apart from the sample data below (two
  fake businesses, D-134) the copy holds no customer rows, so whether a rollback keeps other customer data (DB-4) is
  also tested by each file's own suite. A
  security suite that exits without running any test (with an error, or with exit 0 and no PASS line) is a failure of its own, and so is a test whose database copy
  failed (it ran nowhere, so it is never read as failing on production). The suite copies only under the run's own
  prefix (`ZSEC_FROM` without `ZSEC_PREFIX` is refused).
- Sample data (owner decision D-134): two fake businesses with customers, bookings, text messages, consent and an
  opt-out (`tests/release_rehearsal/sample_data.sql`, `SEC-4` values) are loaded into the run's own copy only, and the
  run stops unless both businesses, at least the rows its `-- sample rows:` line counts and every row its
  `-- sample row ids:` line names (table and id) are there (CodeAnt on #695). Values are compared as read in one fixed
  form (UTC, fixed date, interval and number styles), so a setting that only changes how a value is shown is not a
  change. After every successful apply, second run, rollback, second rollback run and re-apply after the rollback, every row of
  those businesses must still exist with every value it had; a lost row, a lost column or a changed value fails the
  run. The copy and its sample data are removed at the end of every run, and on every exit (early ones too) the run
  fails if anything of it is left. On main 9156f3f7 (5 Dec 2026): 22 sample rows in 8 tables; 210 data checks passed
  and none failed (no apply or rollback lost or changed a sample row); removed with the copy, nothing left; the other
  results are the same as without sample data (105 of 123 apply, 21 failures from the same causes).
- The texting files follow the order above: registration, sender, range guard, inbound (the sender after contact
  window).
- Where two pending files change the same production function and neither accepts the other's version, one of them
  must be rebuilt on the other. Until then the order puts first the file more others build on: `zella_usage_month` before
  `zella_plan_limits_closed` (`zella_entitlement_allows`), `zella_plan_catalog_lock` before `zella_stripe_plan_guard`
  (`zella_admin_plan_save`), `zella_closures_local_day` before `zella_business_clock` (`zella_brain_context`).
  `zella_texting_sender` (`zella_prepare_sms`) is built on `zella_live_switches` then `zella_contact_window` (#237) and
  comes right after contact window. Which one is rebuilt is the owner's decision.

**Result on origin/main (812766f6, 5 Dec 2026, `--keep-going`): FAILED** (432 checks passed, 21 failed). 107 of 125
files apply, run twice, roll back exactly (with the 11 declared keeps), and apply again to the same state; the schema
after every rollback equals the start. 18 files fail at their apply (8 causes; the other 9 fail because a file they
build on failed), and 3 security tests that pass on production fail after the pending files. Before the rollbacks the
rehearsal adds one fake owner admin to its own copy (`rehearsal-owner@example.com`, role `zella_owner`, an invited
account that has never signed in; printed as SEED every run), because the copy has no data and
`zella_partner_equal_owner`'s rollback refuses on purpose without an active owner admin (`ROLLBACK_NO_OWNER_ROLE`).
`zella_texting_sender` and `zella_texting_range_guard` come right after `zella_contact_window` (messaging safety order,
#237) and apply. Nothing was fixed here; each needs its own pull request:

| File | Step | Cause |
|---|---|---|
| `zella_business_email_send` | apply | `VERSION_MISMATCH` on `zella_prepare_email`: it accepts production's 18 Nov version (169dc4af…) or caller verification's (d0d67a38…), but production has 4e6e89a8… since `zella_message_gate_no_plan` (in `sql/MANIFEST`). Must be rebuilt on production's version |
| `zella_email_action_buttons` | apply | builds on `zella_business_email_send`'s versions of `zella_prepare_email` (follows from the row above) |
| `zella_plan_limits_closed` | apply | `VERSION_MISMATCH` on `zella_entitlement_allows`: it and `zella_usage_month` both change production's version and neither accepts the other's |
| `zella_extra_number_capacity` | apply | needs `zella_plan_limits_closed` |
| `zella_stripe_plan_guard` | apply | `VERSION_MISMATCH` on `zella_admin_plan_save`: it and `zella_plan_catalog_lock` both change production's version and neither accepts the other's |
| `zella_business_clock` | apply | `VERSION_MISMATCH` on `zella_brain_context`: it and `zella_closures_local_day` (earlier in the order) both change production's version (7a874aec…); `zella_closures_local_day` makes dc1b2a02…, which `zella_business_clock` doesn't accept (it takes 7a874aec… or bbbffb62…) |
| `zella_ai_dates`, `zella_calendar_all_day`, `zella_overnight_hours`, `zella_owner_dates`, `zella_date_cosmetics`, `zella_american_dates`, `zella_money_dates` | apply | each needs `zella_business_clock` directly or through `zella_ai_dates` (`zella_money_dates` also needs rebuilding, section "Billing chain") |
| `zella_email_emergency_ack` | apply | `VERSION_MISMATCH` on `zella_emergency_ack_check`: written for the `claude/aiphone-backend` draft (45126269…); main's `zella_emergency_ack.sql` makes b09662f7… (the PR #277 pattern) |
| `zella_email_industry_updates`, `zella_email_safety_lines` | apply | need `sql/zella_admin_industries.sql` (branch `claude/industries-backend`), which is not on main |
| `zella_email_read_only` | apply | needs `sql/zella_billing_read_only.sql` (branch `claude/business-manage-backend`), which is not on main |
| `zella_email_texting_registration` | apply | needs the `claude/fix-texting-sender` version of `zella_admin_set_texting_registration`, not main's |
| `zella_industry_launch_gate` | security suite | `capabilities`, `presets_v2` and `store_orders` (`tests/security`) pass on production and fail with `INDUSTRY_NOT_LAUNCHED` after it (checked with this file alone): their fixtures create businesses in industries that are not launched. The tests or the fixtures need updating; which is the owner's decision |

The security suite (`tests/security/run.sh`) is written for `sql/baseline` plus its own `MIGRATIONS` list, not for
production as `sql/MANIFEST` rebuilds it, and 10 of its tests already fail on production's own state with no pending
file applied: `appointment_records`, `call_privacy`, `callback_scheduling`, `caller_and_courtesy`, `invitations`,
`lifecycle`, `mfa`, `platform_alerts`, `platform_roles`, `record_files`. The rehearsal lists them every run and fails only
on a test that passes on production and fails after the pending files. `callback_scheduling` passes after them.
