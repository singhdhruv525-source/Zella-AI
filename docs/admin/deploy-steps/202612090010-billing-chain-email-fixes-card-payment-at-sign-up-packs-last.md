## Billing chain: email fixes, card payment at sign-up, packs last 90 days (owner decisions, 4 Dec 2026)

Every file below is built, not applied. Each step needs the owner's approval on its own, with a backup before and proof
after (`NN-4`, `DEC-1`). Where two files change the same function, the later one builds on the earlier one's version
(md5 checked), keeps every change of it and adds its own, and refuses any other version with `VERSION_MISMATCH` and an
"apply ... first" message, so the order is enforced. Each rollback restores the earlier file's version exactly.

0. The prerequisites of step 1, in this order: `zella_admin_plans_page`, `zella_pricing_v11`,
   `zella_admin_access_safety`, `zella_live_switches`, `zella_platform_approvers`, the locations files
   (`zella_locations` to `zella_location_emails`, as in `tests/locations/lib.sh`), `zella_location_number_billing`,
   then, **before** `zella_email_intents_one_queue`, deploy the billing worker and `platform-emails` with the shared
   email worker (`web/supabase/functions/_shared/billingEmails.ts`), then apply `zella_email_intents_one_queue`. That file
   moves every `location_email_intents` row into the one queue and drops that table; an older billing worker would also
   claim the location intents (`docs/SCHEMA_STATUS.md`: "deploy the shared worker first").
1. `sql/zella_billing_email_fixes.sql` (billing email wording, card facts, dates on the business's clock).
2. `sql/zella_stripe_embedded_checkout.sql` (owner-pay needs it).
3. `sql/zella_stripe_owner_pay.sql` (card payment at sign-up). It changes `zella_billing_email_invoice_trg` as step 1
   makes it (`99a227f5…` to `9ed45258…`) and `zella_stripe_on_customer_subscription_updated` as
   `zella_location_number_billing` makes it (`2fb9b506…` to `9042c946…`). On production's versions it refuses with
   `VERSION_MISMATCH: apply sql/zella_billing_email_fixes.sql first` or `... apply sql/zella_location_number_billing.sql first`.
3a. `sql/zella_extra_line_money_rules.sql` (paid extras, R1 to R7). It replaces `zella_stripe_on_customer_subscription_updated`
   from step 3's version (`9042c946…` to `e6430626…`), keeping owner-pay's Auto pay facts and check, with
   `collection_method` kept once and validated (R4). Before step 3 it refuses with
   `VERSION_MISMATCH: apply sql/zella_stripe_owner_pay.sql first`. Apply it before paid extras are switched on.
4. `sql/zella_rollover_minutes_cap.sql` (independent of steps 1 to 3a; any time before step 5).
5. `sql/zella_pack_90_days.sql` (packs last 90 days). It changes `zella_stripe_on_payment_intent_succeeded` as step 3
   makes it (`aa9d3e91…` to `ae205132…`). Before step 3 it refuses with
   `VERSION_MISMATCH: apply sql/zella_stripe_owner_pay.sql first`; before step 4 with `... (apply sql/zella_rollover_minutes_cap.sql first)`.
6. `sql/zella_onboarding_pack_90_days.sql` (pull request #230: add-on packs bought at sign-up last 90 days), after 3 and 5.
7. `sql/zella_billing_email_autopay.sql` (owner decision D-136, G-05: the billing emails get `autoPayOn` from Stripe's
   `collection_method`). Needs step 1 (it replaces email fixes' `zella_billing_email_common`, `6ce59445…` to
   `f90bf266…`) and step 3: owner-pay's `zella_stripe_on_customer_subscription_updated` (`9042c946…`), or step 3a's on
   it (`e6430626…`), is the handler that records `collection_method`. Before step 1 it refuses with
   `VERSION_MISMATCH: ... apply sql/zella_billing_email_fixes.sql first`, before step 3 with
   `VERSION_MISMATCH: ... does not record collection_method yet (apply sql/zella_stripe_owner_pay.sql first)` (CodeAnt on
   #687). A subscription whose applied update recorded no mode (one applied before step 3) gets neutral words in A2,
   A3, B1 and C1 (`autoPayUnknown`), never a card charge. It adds the trigger `zella_billing_mode_new_subscription` on
   `subscriptions` (function md5 `a432439e7988d0081119cc4638d99a0f`): a new Stripe subscription on a row starts with no
   recorded mode. It adds the partial index `billing_events_subscription_reported_idx`, so each email's "reported"
   lookup reads only applied subscription updates. Building it holds webhook writes to `billing_events` for the build,
   at most 5 seconds (`statement_timeout`); a longer build fails the file, nothing changes, and the index is then built
   apart with CREATE INDEX CONCURRENTLY, with the owner's approval. It
   takes the schema change lock and then the chain lock (one lock order, PR #742). It creates the trigger with CREATE OR
   REPLACE TRIGGER (never ACCESS EXCLUSIVE, so the call gate's reads of `subscriptions` never wait behind it); the
   rollback's DROP TRIGGER does take ACCESS EXCLUSIVE. Both wait at most 2 seconds for their locks (`lock_timeout`, as
   the other call-path files): on `lock timeout` nothing changed; run it again when no webhook is mid-update. Its rollback goes first in the chain's rollback (email fixes' rollback refuses while it is applied).

`sql/zella_email_must.sql` (after step 1) already builds on step 1's `zella_billing_usage_email_trg`. Then the
`billing-api` edge function and the web app, as in `docs/PAYMENTS_ARCHITECTURE.md` (apply order, review 5).
`sql/zella_business_addons.sql` comes after step 5 (`docs/admin/ADDONS_BACKEND.md`).

**One lock for the chain.** Every apply and rollback of steps 1 to 6 (3a included) first takes
`pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0))`. Two that overlap (for example step 5's apply and
step 3's rollback) run one after the other, and the second one's version check sees what the first committed: it
either builds on it or refuses, never half of each. Proof: `tests/billing_migration_order/run.sh`, both orders. Step 6
takes it too (`tests/onboarding_pack_90_days/run.sh`).

**Open, not part of this chain:**
- `sql/zella_money_dates.sql` comes last. It replaces `zella_billing_email_invoice_trg`, `_pack_trg`,
  `_subscription_trg`, `_sweep` and `zella_stripe_on_payment_intent_succeeded` from production's versions, so it
  refuses after steps 1, 3 and 5, and it must be rebuilt on top of their versions before it can be applied. It is
  also waits on its own prerequisites: `zella_contact_window.sql` (needed through `zella_business_clock.sql` and
  `zella_ai_dates.sql`) and `zella_live_switches.sql` (step 0) both replace `zella_prepare_sms` and
  `zella_claim_callbacks`; that order is decided and built in pull request #237 (live switches first, contact window on
  top). money_dates itself is left for later. It is also applied after `sql/zella_payment_stop_calls.sql` (R12c,
  engineering order of 5 Dec 2026): when it is rebuilt, its `zella_call_gate` guard must accept R12c's version
  (`91549aa5a536820f8bc3cd4e1090551a`) and its new gate must keep the payment stop.

Rollback, newest first: `sql/rollback/zella_billing_email_autopay_rollback.sql` (if step 7 was applied), `sql/rollback/zella_onboarding_pack_90_days_rollback.sql` (if step 6 was applied),
`zella_pack_90_days_rollback.sql`, `zella_rollover_minutes_cap_rollback.sql`, `zella_extra_line_money_rules_rollback.sql`
(restores step 3's version of customer.subscription.updated exactly), `zella_stripe_owner_pay_rollback.sql`,
`zella_stripe_embedded_checkout_rollback.sql`, then, if `sql/zella_email_must.sql` was applied (it changes step 1's
`zella_billing_usage_email_trg`), `zella_email_must_rollback.sql` once no Must or usage email (an `M` or `U` code) is in
`billing_email_intents` (with one queued it refuses, `ROLLBACK_BLOCKED`: roll forward instead, and step 1 stays), then
`zella_billing_email_fixes_rollback.sql` (it refuses while email_must is applied, `ROLLBACK_DRIFT`), then step 0's in reverse.
In step 0's reverse, **before** `zella_email_intents_one_queue_rollback.sql`, redeploy the billing worker and
`platform-emails` from the revision deployed before step 0: that rollback moves the location intents back into
`location_email_intents`, which only the earlier workers claim (the new ones claim the one queue through
`zella_billing_email_claim` only). Then run that rollback and the rest of step 0's
(those keep their request tables with every row: `live_switch_*`, `platform_access_requests`, `platform_partner`).
A rollback out of order refuses (`ROLLBACK_DRIFT`), and re-running an earlier file over a later one refuses
(`VERSION_MISMATCH`); both change nothing. No balance, pack, email or customer row is touched (`DB-4`).

**Rolling back owner-pay while paid extras have history.** Once step 3a has been used (a line with an attempt key or a
`VOID_FAILED` reason), its rollback refuses (`ROLLBACK_HAS_DATA`) and keeps that history. Owner-pay's rollback then still
works: it takes only owner-pay's two changes out of `zella_stripe_on_customer_subscription_updated`, leaving step 3a's
own version on `zella_location_number_billing`'s (`3e960066…`, R4 kept), and points step 3a's saved starting version at
`zella_location_number_billing`'s, so step 3a's rollback restores exactly once a person has decided about the history.
No row is touched. Without such history, owner-pay's rollback refuses until step 3a is rolled back (`ROLLBACK_DRIFT`).
The way back (owner ruling, 4 Dec 2026): applying owner-pay again accepts step 3a's retained handler (`3e960066…`), puts
both changes back (`e6430626…`, md5 checked) and restores both saved versions, which is exactly the state before the
selective rollback, history kept. A retry of step 3a's rollback after it has restored location_number_billing's
handler changes nothing. Proof: `tests/billing_migration_order/run.sh`.
