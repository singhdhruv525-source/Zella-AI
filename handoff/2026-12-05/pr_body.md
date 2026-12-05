## Purpose

The release rehearsal (PR #284, `tests/release_rehearsal/run.sh`) found pending files that can't apply in deploy order. This PR fixes the four causes it was asked to fix, one commit each. Every touched migration is unapplied (none is in `sql/MANIFEST`), so editing it is allowed (DB-7 covers applied files only). Every rollback stays exact. Base: `claude/release-rehearsal`, so the rehearsal script is here.

## Release rehearsal (`--keep-going`, isolated Postgres)

- **Before:** 93 of 114 files apply. 21 files fail, plus 3 security tests that regress.
- **After:** 100 of 114 files apply. No security test regresses: the same 10 tests fail as on production's own state.
- **Newly passing (7 files):** `zella_business_email_send`, `zella_email_action_buttons`, `zella_texting_sender`, `zella_texting_range_guard`, `zella_plan_limits_closed`, `zella_extra_number_capacity`, `zella_stripe_plan_guard`.
- `zella_email_emergency_ack` passes too, which makes 8 fixed. But it now exposes one new failure, `zella_email_switch_on_cutoff`, so the net gain is 7. See "Stopped on" below.

## Changes

1. **`zella_business_email_send` and `zella_email_action_buttons`**
   - Both are rebuilt on production's `zella_prepare_email` (4e6e89a8…, since `zella_message_gate_no_plan`), with the same exact edits.
   - Version chain: send d24d05b9…, then buttons ee7dbc4c….
   - Side effect: `zella_live_switches` comes later in the order, so it now sees the buttons' version. It now also accepts ee7dbc4c… and produces 4e9eeb46…. This is the same message-only check, on a line the email files don't change.
2. **Three pairs that patch the same function.** The order is unchanged, and the second file accepts the first's version:
   - **`zella_prepare_sms`:** `zella_texting_sender` now uses three exact edits instead of writing the whole function. On production's version it still produces e1ea44e8…. On `zella_live_switches`' version d4d29b8c… it produces 217d514d…, which keeps the message-only check and then the business's own sender. `zella_texting_range_guard` then applies.
   - **`zella_entitlement_allows`:** `zella_plan_limits_closed` is rebuilt on `zella_usage_month`'s version 07da4511… and produces a205b26b…. It keeps its limit rules plus usage_month's own-month line (T5), and it now needs usage_month applied first. `zella_extra_number_capacity` then goes from a205b26b… to 14ce7596…. The two files changed different lines, so there was no behavior conflict.
   - **`zella_admin_plan_save` and `zella_admin_plan_get`:** `zella_stripe_plan_guard` also accepts `zella_plan_catalog_lock`'s bodies (a2965190… to acb07242…, 4999f3e4… to d5afbad0…) with the same edits. The Stripe refusal still comes before anything is saved, Custom requests included.
3. **`zella_email_emergency_ack`**
   - It required 45126269…, which is the first draft of `zella_emergency_ack.sql` (commit 4c958cea).
   - Main's file is that draft plus the PR #180 and #181 review fixes (b09662f7…): a re-check under lock, and alert resolution by key.
   - The draft's difference was not intended (the same pattern as PR #277). The guard now names b09662f7….
   - `tests/waiting_emails` applies main's own file, following PR #277's pattern.
4. **The launch gate**
   - The `capabilities`, `presets_v2` and `store_orders` fixtures mark the industries their businesses use as launched. They only do this where `industries.launch_state` exists, because the suite also runs on the bare baseline.
   - No assertion is removed or loosened.
   - Each test adds one case: a business in an industry that is not launched is refused with `INDUSTRY_NOT_LAUNCHED`, and nothing is created.
   - Where the gate isn't installed, the case prints SKIP. `tests/security/run.sh` now shows SKIP lines, so a case that didn't run never shows as passed.

## Tests (each failed before its fix)

| Suite | Result |
|---|---|
| `tests/business_email_send/run.sh` | 21 passed, 0 failed |
| `tests/email_action_buttons/run.sh` | 26 passed, 0 failed |
| `tests/live_switches/run.sh` | 83 passed, 0 failed (2 new) |
| `tests/texting_sender/run.sh` | 73 passed, 0 failed (4 new) |
| `tests/plan_limits_closed/run.sh` | 41 passed, 0 failed (3 new) |
| `tests/extra_line_money_rules/run.sh` | 72 passed, 0 failed (including the fake Stripe flow) |
| `tests/plan_catalog_lock/run.sh` | 61 passed, 0 failed (56 before, 5 new) |
| `tests/billing/run.sh` (Stripe guard on production's versions) | 35 passed, ALL PASSED |
| `tests/waiting_emails/run.sh` | 164 passed, 0 failed |
| Security suite, default mode (own prefix) | 59 PASS, 0 failed, 3 SKIP (no gate in that build) |
| Security suite on a production copy with the gate | the 3 pass with their new cases; the other 10 fail exactly as on production |

Some changes to the earlier tests:

- The business email tests now run on a production copy (`tests/lib/build_live.sh`) instead of the baseline plus an old fixture.
- Their caller verification base checks are replaced by checks that the old 18 Nov versions are refused, because those versions are no longer production's.

## Owner decision D-110 (commit 7daf2ad7)

`zella_email_switch_on_cutoff` and `zella_email_emergency_ack` both replaced `zella_claim_platform_emails`. The owner decided (5 Dec 2026, D-110): an emergency email (M6) queued while email was off, whose call was acknowledged afterwards, ends **withdrawn** once email is switched on. It is never sent as a stale alert and not recorded as a dry run.

- The cutoff file now makes two exact edits. On production's claim it gives the same version as before (f05db377…). On the emergency file's claim (7d8b8b82…) it gives 88d2e239….
- The emergency file's withdrawal runs first, then the cutoff. Every other email queued before the switch still ends as a dry run.
- Tests: `tests/waiting_emails/run.sh` 168/168 (the owner's case failed first), `tests/email_system/switch_on.sh` 20/20.
- **Rehearsal now: 101 of 114 apply.** The 13 left wait for PRs #237 and #277 and two branches not on main. Security suite (own prefix): 59 PASS, 0 failed, 3 SKIP.
- D-110 is recorded in the decisions table, §23.1f, DEPLOY_ORDER and SCHEMA_STATUS.

## Left alone (they wait for other pull requests)

- `zella_contact_window` and its 8 dependents (PR #237)
- `zella_email_industry_updates` and `zella_email_safety_lines` (they need `zella_admin_industries.sql`)
- `zella_email_read_only` (it needs `zella_billing_read_only.sql`)
- `zella_email_texting_registration` (PR #277)

## Also noticed (not changed)

- After the gate, `call_privacy`, `caller_and_courtesy` and `record_files` also stop at `INDUSTRY_NOT_LAUNCHED`. They already fail on production's own state, so the rehearsal doesn't count them.
- `tests/waiting_emails/run.sh` changes the same source line as PR #277. Expect a small merge conflict there.

## Production impact and rollback

- Nothing was applied anywhere but the isolated Postgres. No Supabase tool or live switch was used. Every file still needs the owner's approval before production (NN-4).
- Each rollback maps every version back to the version it was applied to. The rehearsal checks every rollback for an exact schema.

## Docs

- `docs/SCHEMA_STATUS.md`: new md5s, test counts, and the rehearsal note.
- `docs/admin/DEPLOY_ORDER.md`: the "Release rehearsal" section has the result on this branch and the 14 files still failing.
- `docs/admin/deploy-order.txt`: header only. The order itself is unchanged.

Rules: DB-2, DB-3, DB-4, DB-7, QA-2, QA-3, QA-5, BIZ-8, NN-11, AGT-4.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
