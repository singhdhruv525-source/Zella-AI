# 12 Dec 2026: the 12 held database files fixed and tested (branch `claude/held-db-fixes`)

Not applied to production; each still needs the owner's approval of its own step (`NN-4`, `DEC-1`).

- **Test copy now equals production exactly.** Production holds 11 functions with their comments removed (same
  logic). The fingerprint ignores comments, so the isolated build matched it, but md5 version guards saw a different
  version: 04c was held for that reason, and `zella_business_clock` would also have refused. `sql/live/production_text.sql`
  (test builds only) fixes the copy: 1,711 functions, every md5 equal to production's.
- **Files changed:** 04c (accepts production's version 13e7b4a7); MFA policy gap (130 tables, was 60); the suggestion
  record (clearing a suggestion is allowed: the FOLLOWUPS blocker from #698); the texting range guard's rollback
  (accepts production's logger e33b6272 on a repeat run).
- **Tests changed, files not:** admin attention, Stripe embedded checkout (helper read errors from `\i`), erase customer
  everything, payment stop calls, texting sender/range guard/inbound, datetime (role). All were written on bases from
  before the 7 to 9 Dec deploys; they now start from production as it is, except datetime, which still builds production
  before 7 Dec (`--until zella_message_caller_match`) until the `zella_business_clock` rebuild. Extra-line money rules
  only needed Deno.
- **Results on the exact copy:** every held file's own suite passes. The display time zone suite still has 2 failures,
  in `zella_money_dates`'s checks, which wait on the `zella_business_clock` rebuild.
- **The set (16 files) applies in order without any file that waits on an owner decision** (deploying it still needs
  the owner's approval of each part): the 12, plus `zella_texting_range_guard`,
  `zella_stripe_owner_pay`, `zella_billing_email_autopay` and `zella_payment_stop_calls_validate`, which waited on
  them. The range guard and owner pay now add the two step sign in rule to the five tables they create (found in
  self-review of #776). Left out: owner
  decisions (D1 to D6, #746, the industry launch gate, the shared tool policy), `zella_business_clock` and the ~10
  date files behind it (needs a rebuild: production's `zella_brain_context` changed on 9 Dec), and files that are
  their own steps (`zella_platform_emails_sending_index`, `zella_export_no_model`).
- **Not on main:** #773's test harness fix (merged into `claude/deploy-record-9dec-max`, not main). This branch
  carries it; it needs its own pull request to main.
- Lesson: compare exact function md5s with production (`sql/live/README.md`), not only the fingerprint, before
  rehearsing a set.
- **Release rehearsal of the 16** (`tests/release_rehearsal/run.sh` with every other pending file marked skip):
  69 checks passed, 0 failed (apply, second run, security suite before and after, exact rollback, rollback twice).
  The first run found one real test gap: `tests/dispatch_destination/cases.sql` no longer reached the destination check
  after the texting sender (a live text without the business's own approved number is blocked earlier; nothing was
  written to the other business's customer). Fixed in the test; checked by hand that the guard still refuses.
  Still marked FAILED only for 14 lock findings: 7 files without the `zella_schema_change` lock, all covered by #742.
- **Owner decision D-279:** #742 first; then rebuild the 16 on it, rehearse again, hand over 4 parts of at most 150 KB.
- **Pre-existing failures, not caused by this branch** (same with and without the Stripe helper change):
  `stripe_disputes` ("admin"), `stripe_invoices` ("admin read"), `billing_migration_order` (the platform approvers
  rollback needs an approval, ROLLBACK_NOT_APPROVED). Not investigated yet.
- **Lock added in #776 (D-279 carried out):** the 7 files without the `zella_schema_change` lock now take it, with
  #742's exact lines (applied cleanly); their suites pass. #742 must drop its changes to these 7.
- **MFA policy gap guard (CodeAnt on #776):** a backup table that already carries this file's policy but has no
  record row stops the file (VERSION_MISMATCH), so a re-run never records the protected state as the previous one.
