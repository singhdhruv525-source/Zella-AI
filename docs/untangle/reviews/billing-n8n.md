# Untangle review: billing and money SQL, n8n worker source

Checkout reviewed: /home/user/wtmain (origin/main 9835ed12). Read only. The one thing I ran was `n8n/src/build.mjs`, on a copy of
`n8n/src` plus `web/supabase/functions/_shared` in the scratchpad. Its output went to the scratchpad and I compared it with
`n8n/workflows` using `diff -rq`.

## Summary

- **Platform billing runs on three money models at once.**
  - Legacy: `plans.price_monthly/price_yearly` and `payments.amount` (numeric, whole dollars). The old webhook path writes
    them, and the offers trigger, `zella_settings_system`, the admin Plans panel and `owner-provision-business` still read them.
  - Per business: `business_plans.price_cents`, `pack_purchases.price_cents` and `auto_reload_settings.monthly_cap_cents`
    (cents, `'USD'` upper case).
  - Stripe: `payments.amount_minor`, `billing_invoices.*_minor` and the double-entry `money_ledger`, all `'usd'` lower case.
  - Every Stripe payment is written twice: once as a `payments` row (`amount` derived plus `amount_minor`) and once as ledger
    lines. The business-side `customer_charges` in `zella_money.sql` is a fourth, separate model, which is correct.
- **The old billing webhook path still exists next to the Stripe pipeline.** That path is `zella_process_billing_event`,
  `zella_apply_billing_event` and `zella_reconcile_billing_events`.
  - No edge function calls `zella_process_billing_event` any more: `billing-webhook` calls only `zella_stripe_event_store`.
  - The old reconciler is still the live 15-minute job. It is pinned by md5 in two later migrations.
  - Both paths share `billing_events` and tell their rows apart by a `pipeline` column and by which status values each one
    avoids.
- **The Stripe files extend each other by replacing whole function bodies.**
  - `zella_stripe_on_customer_subscription_updated` exists in 4 full copies.
  - Each file carries the same md5 archive-and-guard block and the same revoke/grant loop.
  - Handlers are found by naming convention (`zella_stripe_on_<type>`, `zella_stripe_after_<kind>`,
    `zella_stripe_failed_<kind>`, `zella_stripe_grant_<reason>`).
  - There is one outbox helper (`zella_billing_outbox_add`), so the outbox itself is not copied. The Price-creation command
    body is copied, though, and each command table repeats its own idempotency-key lookup.
- **Answer to the allowance question.** The browser does not compute the price or the margin: `zella_plan_evaluate` does.
  `PlanStep.jsx` and `BillingPanels.jsx` change with `zella_billing_allowances.sql` for other reasons:
  - The plan field list is written out by hand in about 6 places (table, evaluate, save, overview, `EMPTY/fromPlan/toValues`,
    `FIELD_TEXT`).
  - The pages copy rule values as literals: margin bands, 20% rollover, 80/100% alert levels, trial defaults, bucket order,
    auto-reload defaults.
- **n8n workers mostly follow claim, prepare, send, report, but several workers make decisions themselves:**
  - the consent purpose (marketing or transactional) per follow-up kind;
  - the opt-out purpose in the router;
  - retry delays;
  - which error categories count as temporary;
  - spam routing;
  - phone normalization;
  - Meta retry codes;
  - treating a lost provider answer as "failed" rather than "unknown".
- **n8n code is copied a lot.** About 25 copies of the HTTP response options, 4 decide files, 5 after-log and 5 after-send
  files, 3 copies of the AI-answer parser, 5 copies of the raw-body read, and 4 lists of workflow run names in different
  files.
- **The generated files have drifted from source.** `n8n/workflows/zella-call-intelligence.json` does not come from
  `build.mjs`: it was hand-made, it is still in the repo and the tests read it.

## Problems

### Money models and the old and new billing paths

- `sql/baseline/01_tables.sql:1287` / `sql/zella_billing_hardening.sql:36-43` `payments.amount` is still written next to
  `amount_minor` at every insert (`zella_stripe_pipeline.sql:633-637`, `zella_stripe_packs.sql:231-233`,
  `zella_billing_hardening.sql:107,122`), so the two must always be kept equal by hand. [hidden link]
- `sql/zella_stripe_pipeline.sql:633-640` invoice.paid writes the same money to `payments` and to `money_ledger`
  (`invoice:` and `payment:` keys). Nothing reconciles the two except `zella_billing_reconcile_objects`, which compares
  against Stripe, not against each other. [hidden link]
- `sql/zella_stripe_packs.sql:231-235` repeats invoice.paid's "insert payment + ledger_post payment:<id>" pair with a
  different on-conflict rule (`do nothing` here, `do update ... where status in (pending, processing, failed)` in the
  pipeline). The two writers of one table disagree on how a repeat is handled. [hidden link]
- `sql/zella_offers.sql:745-748` `zella_offer_on_payment` values a discount from legacy `plans.price_yearly/price_monthly * 100`.
  Since `zella_billing_allowances.sql:1007` made `subscriptions.plan_id` nullable and business-owned plans live in
  `business_plans.price_cents`, the percent discount is null for every business on the new model. [hidden link]
- `sql/zella_offers.sql:747` `v_price * 100` assumes 2 decimals, while `zella_currency_exponent`
  (`zella_billing_hardening.sql:47`) exists for exactly this conversion. [hidden link]
- `sql/zella_settings_system.sql:183-184` the settings payload still returns `plans.price_monthly/price_yearly` as "the plan",
  not the business's `business_plans` version that `zella_billing_overview` reports, so two screens can show different
  prices. [hidden link]
- `web/src/BusinessSettings.jsx:559,568` reads `plans.price_monthly/price_yearly` straight from the table and prints
  `$${p.price_monthly}`, while the owner billing page (`settings/BillingPanels.jsx:82`) shows `business_plans.price_cents`.
  These are two "your plan price" views from two models. [hidden link]
- `web/src/settings/AdminPanels.jsx:477-511` and `web/supabase/functions/owner-provision-business/settings.ts:377-452` keep
  editing and reporting legacy `plans.price_*` (numeric dollars; `settings.ts:389` divides yearly by 12 in TypeScript).
  The pipeline header says plans "never" come from the old plans table (`zella_stripe_pipeline.sql:11`). [needless link]
- `web/supabase/functions/owner-provision-business/settings.ts:389` computes the monthly-equivalent price
  (`price_yearly / 12`) in an edge function. `zella_plan_evaluate` does the same at `zella_billing_allowances.sql:290`.
  The same rule is written twice, in two layers. [hidden link]
- `sql/zella_billing_allowances.sql:65,94,119` `business_plans`, `billing_pack_catalog` and `pack_purchases` check
  `currency = 'USD'`. `zella_stripe_pipeline.sql:156,188` `billing_invoices` and `money_ledger` check `currency = 'usd'`,
  and `zella_money.sql:24` requires `^[A-Z]{3}$`. Three case conventions for one value, so a join or comparison on currency
  has to know which table it is reading. [hidden link]
- `sql/zella_billing_allowances.sql:62` uses `price_cents`, `setup_fee_cents` and `overage_cents_per_minute`, while the Stripe
  tables use `*_minor`. Two names for one unit, so every Stripe command converts by knowing the units are the same
  (`zella_stripe_checkout.sql:168` `unit_amount = p.price_cents`). [hidden link]
- `sql/zella_billing_hardening.sql:100` keeps its own platform currency list `('USD','CAD','GBP','EUR','AUD')`, while the
  Stripe pipeline accepts only `usd` (`zella_stripe_pipeline.sql:523`) and `zella_business_currency`
  (`zella_money.sql:76-81`) maps further countries. Three lists of "our currencies". [hidden link]
- `web/src/BusinessMoney.jsx:20` `digits()` keeps its own zero- and three-decimal currency lists (it includes ISK and leaves
  out BIF, GNF, PYG and others). It disagrees with `zella_currency_exponent` (`sql/zella_billing_hardening.sql:47-53`), so
  browser and database convert some currencies differently. [hidden link]
- `sql/zella_stripe_emails.sql:58-62` `zella_usd_text` is one more money formatter, in SQL, fixed to 2 decimals and `$`. It
  does not use `zella_minor_to_amount`. [hidden link]

### Old billing path next to the Stripe pipeline

- `sql/zella_billing_hardening.sql:221-249` `zella_process_billing_event` has no caller left in the repository's edge
  functions (`billing-webhook/index.ts:58` calls only `zella_stripe_event_store`). It survives only through tests and
  `n8n/README.md:291`. [surplus]
- `sql/zella_billing_hardening.sql:255-273` `zella_reconcile_billing_events` is still the live 15-minute job, applying
  legacy rows. `zella_stripe_pipeline.sql:19-21` and `zella_stripe_reconcile.sql:27` pin its exact md5, so the dead path
  cannot be retired without touching two later migrations. [needless link]
- `sql/zella_stripe_pipeline.sql:83-88,346-358` both pipelines share `billing_events`. The new one must never use the
  'pending' or 'failed' status values that the old job reads, an unwritten rule each new handler has to know. [hidden link]
- `sql/zella_billing_hardening.sql:78` the old path takes `business_id` from the event's arguments (provider metadata) to pick
  the subscription. That is the identity-from-payload pattern `TEN-4`/`TEN-11` forbid, and it is still reachable through
  the old reconciler. [special case]
- `sql/zella_billing_hardening.sql:177-181` `plan_changed` maps a plan by `plans.slug`. Business plans have no slug, so the
  branch can only ever be 'ignored' for new-model businesses. [surplus]
- `sql/zella_billing_hardening.sql:90,158,193` and `sql/zella_stripe_pipeline.sql:357` repeat the same back-off expression
  4 times (`least(6 hours, 1 minute * 2^least(attempts,9))`). The outbox uses a different one (`:602`, 30 s up to 1 h) and
  the usage retry a third (`zella_billing_allowances.sql:785`). [hidden link]
- `sql/zella_billing_hardening.sql:190-195` and `sql/zella_stripe_pipeline.sql:399-410` are two "apply event, catch
  everything, retry later" implementations. They raise different alert kinds and dedupe keys (`billing_event_failed`
  fixed, versus `stripe_event:<id>`). [hidden link]
- `n8n/README.md:291` still documents `zella_process_billing_event` as the billing entry point, with "a failure removes the
  row". `zella_billing_hardening.sql` removed that behavior and the pipeline replaced the entry point. [hidden link]

### Stripe pipeline structure

- `sql/zella_stripe_pipeline.sql:649`, `sql/zella_stripe_packs.sql:63`, `sql/zella_stripe_cancel.sql:130` and
  `sql/zella_stripe_plan_change.sql:82` define `zella_stripe_on_customer_subscription_updated` 4 times. Each is a full copy
  of the previous body plus one addition (payment method, cancel check, item/price, downgrade applied), and each guards on
  the previous file's md5. A fix to the shared part needs a fifth full copy. [hidden link]
- `sql/zella_stripe_cancel.sql:129` and `sql/zella_stripe_plan_change.sql:81` the comments call the body "unchanged". Nothing
  checks that statement: the md5 guard pins the old body, not the shared part. [hidden link]
- `sql/zella_stripe_pipeline.sql:31-82`, `zella_stripe_packs.sql:20-50`, `zella_stripe_cancel.sql:18-45`,
  `zella_stripe_plan_change.sql:18-52` and `zella_stripe_reconcile.sql:16-34` copy the same guard block in every file: an
  md5 map of owned functions, archive into `zella_function_archive`, then raise `VERSION_MISMATCH`. The guard is not one
  helper. [hidden link]
- `sql/zella_stripe_pipeline.sql:712-721` (and the equivalent loops at the end of cancel, packs and plan_change) repeat the
  same "revoke from public, anon, authenticated; grant to service_role" loop over hand-written signature lists. A
  signature missed in a list stays at its default grant. [hidden link]
- `sql/zella_stripe_pipeline.sql:394-397,614-615` and `sql/zella_stripe_pipeline.sql:600-614` dispatch handlers by building a
  function name from data (`zella_stripe_on_` + type, `zella_stripe_after_` / `zella_stripe_failed_` + outbox kind).
  - A misspelled handler is silently 'ignored' (no_handler) or skipped.
  - The outbox kind strings in `zella_billing_outbox_add` calls must match function names in other files. [hidden link]
- `sql/zella_stripe_pipeline.sql:621-622` invoice.paid finds its grant through `zella_stripe_grant_<billing_reason>`, so adding
  a Stripe billing reason means adding a function with an exact name in another migration (`zella_stripe_checkout.sql:361`,
  `zella_stripe_renewals.sql:75`, `zella_stripe_plan_change.sql:318`). [hidden link]
- `sql/zella_stripe_checkout.sql:167-170` and `sql/zella_stripe_plan_change.sql:163-166` build the same Stripe Price command,
  under the same idempotency key `'price:' || p.id` but a different outbox kind (`price` versus `change_price`). Which
  after-hook runs depends on which caller got there first. [hidden link]
- `sql/zella_stripe_plan_change.sql:159-161` looks up the plan's Price link and the product without `livemode`, while
  `zella_stripe_checkout.sql:156-159` filters by `livemode`. In a database that holds both test and live links, plan change
  can pick the other mode's Price. [hidden link]
- `sql/zella_stripe_pipeline.sql:437-440` `zella_stripe_customer(business)` returns the oldest customer link with no `livemode`
  filter, although the unique index (`:104`) allows one customer per mode. It is used by `zella_stripe_plan_change.sql:172`
  and `zella_stripe_packs.sql:88,224`. [hidden link]
- `sql/zella_stripe_pipeline.sql:704-706` `zella_stripe_on_charge_refunded` raises the "refund outside Zella Voice" alert only
  `if to_regclass('public.billing_refunds') is null`. Its behavior depends on whether a later migration has run. [special case]
- `sql/zella_stripe_packs.sql:92`, `zella_stripe_checkout.sql:168,173` and `zella_stripe_pipeline.sql:523,634` hard-code `'usd'`
  in every command and binding check, although `business_plans.currency` is a column. The column is a configuration point
  that can never vary. [surplus]
- `sql/zella_stripe_packs.sql:111-116`, `zella_billing_allowances.sql:904-908` (`zella_admin_pack_grant`) and
  `zella_stripe_refunds.sql:126` (`zella_owner_refund_request`) each repeat "look up by (business, idempotency_key); same
  values returns the first, different values raises `IDEMPOTENCY_CONFLICT`", each with its own comparison fields.
  `zella_admin_plan_save` (`zella_billing_allowances.sql:326-330`) does it a fourth way, with a values hash. [hidden link]
- `sql/zella_stripe_packs.sql:229-230` grants a pack by inserting the `allowance_buckets` row directly, the same statement as
  `zella_billing_allowances.sql:912-913`. Two places own "a pack becomes a balance". [hidden link]
- `sql/zella_stripe_packs.sql:150-151` the auto-reload monthly cap counts from `date_trunc('month', now())` in the database
  session's time zone (UTC), not the business's time zone or billing period (`DB-10`). [special case]
- `sql/zella_stripe_pipeline.sql:239`, `zella_stripe_checkout.sql:114` and `zella_stripe_refunds.sql:83` all rely on the JSON
  convention `payments.metadata ->> 'bound' = 'true'` to tell Stripe-bound payments from legacy ones, instead of a column.
  [hidden link]
- `sql/zella_stripe_pipeline.sql:253-283` `zella_billing_worker_kick` decides when the worker's periodic steps run
  (`minute % 15`). The billing-worker edge function also has to know that those steps run then. [hidden link]

### Allowances, and the browser copies of them

- `sql/zella_billing_allowances.sql:62-80`, `:231-301` (`zella_plan_evaluate`), `:337-343` (insert), `:952-955`
  (`zella_billing_overview`), `web/src/PlanStep.jsx:21-48` (`FIELD_TEXT`, `EMPTY`, `fromPlan`, `toValues`) and
  `web/src/settings/BillingPanels.jsx:82-98` each write out the plan's field list by hand. This is why
  PlanStep and BillingPanels change together with the SQL 4 to 5 times in git (`9ab26a67`, `b65330cd`, `49b84ba6`,
  `aa873f8a`, `0211cbe0`). [hidden link]
- `web/src/PlanStep.jsx:109-114` sorts the margin into bad (below 0) or caution (below target), with `target ?? 60`.
  `zella_plan_evaluate` already returns warnings `loss` and `below_target_margin` (`zella_billing_allowances.sql:295-299`),
  so the bands live in both places. [hidden link]
- `web/src/PlanStep.jsx:157` and `web/src/settings/BillingPanels.jsx:118` hard-code "20%" rollover. The value is
  `billing_rules.rollover_percent` (`zella_billing_allowances.sql:40`), and the overview already returns the per-pack
  rollover amount (`:972`). [hidden link]
- `web/src/PlanStep.jsx:189` falls back to `trial_days ?? 5`, `trial_minutes ?? 20` and so on, copies of the SQL defaults at
  `zella_billing_allowances.sql:42`. [hidden link]
- `web/src/settings/BillingPanels.jsx:40-41,57,93` hard-code the 80% and 100% alert levels (meter tone, "Over 80%" pill,
  wording), while the database has `alert_percents`. [hidden link]
- `sql/zella_billing_allowances.sql:40-42` `alert_percents` looks like a setting but is removed from the override
  (`v - 'unit_costs' - 'alert_percents'`), so it can never change. It is a configuration point that never varies, and its
  literal copies elsewhere just repeat it. [surplus]
- `web/src/BusinessSettings.jsx:525` sends `p_thresholds: [80, 100]`, which the patched `zella_save_usage_preferences`
  ignores (`zella_billing_allowances.sql:1072-1073` stores `'{80,100}'` whatever arrives). [surplus]
- `web/src/settings/BillingPanels.jsx:114` the text "rolled over minutes, your plan, then packs (oldest first)" copies
  `zella_billing_bucket_rank` (`zella_billing_allowances.sql:528-531`). [hidden link]
- `web/src/settings/BillingPanels.jsx:145-146` the auto-reload defaults (threshold 10, 50 or 500 per resource; a cap of two
  packs) are chosen in the browser. [hidden link]
- `web/src/settings/BillingPanels.jsx:150-152` checks "cap at least one pack price" on the client, a copy of
  `zella_auto_reload_save` (`zella_billing_allowances.sql:926-928`). The check is done twice, but the server stays
  authoritative. [hidden link]
- `sql/zella_billing_allowances.sql:878` the alert text hard-codes "(5%)", while `buffer_percent` is a setting (`:40`).
  [hidden link]
- `web/src/PlanStep.jsx:25`, `web/src/settings/BillingPanels.jsx:14`, `web/src/businessPlans.js:4`,
  `web/src/onboarding/steps.js:306`, `web/src/business/OverviewCards.jsx:46`, `web/src/OffersPage.jsx:126` and
  `web/src/admin/billingRecords.js:4` are 7 cents-to-dollars formatters with different empty text ("None", "Not set",
  "Not known", null) and different decimals. PlanStep and BillingPanels are byte-for-byte copies. [hidden link]
- `web/src/settings/SettingsKit.jsx:308` `money(n)` takes major units while every other `money(cents)` takes cents. The same
  name means a different unit, and the admin Plans panel depends on it (`settings/AdminPanels.jsx:477`). [hidden link]
- `sql/zella_billing_allowances.sql:1011-1100` patches 7 live functions by text `replace()` of their current definition
  (`zella_entitlement_allows`, `zella_call_allowance`, `zella_save_usage_preferences` and others). The resulting bodies keep
  both the legacy `plans.limits` path and the new path, and the next migration has to know the patched text exactly.
  [hidden link]
- `sql/zella_call_usage.sql:303` (patched at `zella_billing_allowances.sql:1041-1053`) `zella_call_allowance` holds two minute
  allowances: `business_plans` balances when a plan exists, otherwise `plans.limits ->> 'voice_minutes'`. `zella_plan_limits`
  (`:370-389`) repeats the same either/or. [hidden link]
- `sql/zella_billing_allowances.sql:1093-1097` the patched `zella_check_usage_thresholds` adds a second
  `exception when others then null` around period opening and charge retry. Errors there are dropped with no alert.
  [special case]
- `sql/zella_billing_allowances.sql:803` `zella_billing_open_current_periods` uses `exception when others then null`, so a
  business that keeps failing is never reported. [special case]
- `sql/zella_billing_allowances.sql:845-859` `zella_message_allowance` reports `enforced: false` and, as its own comment says,
  nothing calls it. It is kept for a future switch. [surplus]

### n8n: decisions made in workflow nodes (`AUT-2`, `ARC-2`)

- `n8n/src/sms-task-plan.js:7-31` and `n8n/src/email-task-plan.js:7-24` decide, per follow-up kind, the template key and
  whether the message is marketing or transactional. `zella_prepare_sms` trusts the `p_purpose` the worker sends and
  defaults to transactional (`sql/zella_sms_sender.sql:31,38`), so the `COM-2` consent rule is decided in a workflow node. A
  new marketing kind added in SQL is sent as transactional unless this table is edited too. [hidden link]
- `n8n/src/router-route.js:35` an opt-out event without `purpose: 'transactional'` is recorded as a marketing opt-out only.
  The router decides the scope of an opt-out, against `NN-8` ("STOP stops that business's texts"). [special case]
- `n8n/src/router-route.js:14-55` the router's switch on `event_type` decides which database function handles each event,
  validates each payload's fields and lists the allowed opt-out channels (`:28`). This routing table belongs in the
  database (`zella_claim_events` could return the handler). [hidden link]
- `n8n/src/router-result.js:24-37` sorts HTTP status codes and error text into error categories, then decides which are
  temporary (`:37`). The same temporary list is in SQL (`sql/zella_automation_foundation.sql:215`,
  `sql/zella_review_sql_fixes.sql:1925`). [hidden link]
- `n8n/src/sms-task-after-send.js:16`, `email-task-after-send.js:16`, `sms-task-decide.js:6`, `email-task-decide.js:6`,
  `sms-task-after-log.js:7` and `email-task-after-log.js:7` choose the retry delay (`p_retry_in_minutes: 15`, or 30 on
  429). The worker sets the back-off instead of the database (`ARC-4`, `AUT-2`). [special case]
- `n8n/src/call-plan.js:21` a dry run is released with `p_defer_minutes: 720`. The worker decides when the call is tried
  again. [special case]
- `n8n/src/meta-send-after.js:12-13` decides which Meta error codes are retryable (`[1, 2, 4, 17, 32, 613]`, 5xx, 429) and
  which mean auth failure (401 or code 190), then hands the database a `p_retry` flag. [special case]
- `n8n/src/meta-send-request.js:6` decides that a missing token is retryable (`p_retry: true`). [special case]
- `n8n/src/spam-severity.js:20-27` routes each spam incident: risk level and "seen before" give alert, investigate or log.
  The flood threshold falls back to 20 (`:21`). The header says the database re-checks the result, but the routing policy
  is here. [hidden link]
- `n8n/src/spam-investigate.js:13` "repeat offender" means 2 or more confirmations, decided in the worker. [special case]
- `n8n/src/sms-decide.js:11`, `email-decide.js:11`, `sms-task-decide.js:10`, `email-task-decide.js:10` and
  `owner-plan.js:8` decide in the worker that a live send without a sender fails. `prepare` should answer
  `allowed=false, reason=sender_not_set` itself. [special case]
- `n8n/src/sms-after-log.js:11-15`, `owner-after-log.js:9-13` (and the email copies) decide that a duplicate with status
  sent or delivered counts as success, and that dry-run ends as `zella_skip_reminder` "dry_run". `ARC-4` has a separate
  `dry_run` end state, which the worker cannot reach this way. [special case]
- `n8n/src/sms-after-send.js:7-9` and `email-after-send.js:7-9` mark a send `failed` when the provider's answer is lost or
  the request times out (no status). `ARC-4` requires `unknown` and reconciliation, because the text may have gone out. A
  retry can send it twice. [special case]
- `n8n/src/call-after.js:10-19` counts a Vapi timeout or lost answer as a failed attempt (`failed_connection`). The call may
  have been placed, and the normal retry can then dial the customer again. [special case]
- `n8n/src/build.mjs:180-215` the send pipeline is log (`zella_log_outbound_*`, insert as queued), then provider, then
  update. No step between log and send re-checks consent under the recipient's consent lock (the dispatch boundary in
  Part 12). `zella_log_outbound_sms` (`sql/zella_sms_sender.sql:85-110`) only stores what the worker passes, and the
  worker supplies `p_to`, `p_from`, `p_body` and the `queued`/`dry_run` choice. [hidden link]
- `n8n/src/call-plan.js:9-14` normalizes phone numbers to E.164, assuming a 10-digit number is US (+1). This is a parser
  rule in a worker, separate from the database's phone handling. [hidden link]
- `n8n/src/sms-plan.js:6`, `email-plan.js:6` map reminder kinds to template keys (`reminder` and `confirmation_request` both
  to `appointment_reminder`) in the worker. Template choice is configuration (`ARC-6`). [hidden link]
- `n8n/src/sms-plan.js:11-15`, `email-plan.js:11-15`, `sms-task-plan.js:51-55`, `call-plan.js:23-28` and
  `calendar-sync-plan.js:46-47` format dates and times in the worker, `en-US` only, with the fallback time zone
  `'America/New_York'` copied 6 times. There is no Spanish formatting (`AI-22`), and the wording of the message is decided
  outside the template. [hidden link]
- `n8n/src/calendar-sync-plan.js:5,13-19,29-49` two providers (Google and Outlook) are handled by `if (provider === 'outlook')`
  branches in one code node, and `build.mjs:570-600` wires both through one workflow. This breaks one adapter per provider
  (`VEN-1`). [special case]
- `n8n/src/gateway-validate.js:3,14-15` the event-type allow-list (`events.json`) exists only in n8n. `zella_ingest_event`
  (`sql/zella_automation_foundation.sql:159-172`) stores any `event_type`, so the database is not the enforcer. [hidden link]
- `n8n/src/gateway-validate.js:14` `business_id` is taken from the request body. The only authentication is the shared
  gateway header, so the business is chosen by the caller (`TEN-4`, `TEN-11`). [special case]
- `n8n/src/vapi-tool-plan.js:27-32` the instructions the assistant speaks after a tool call are hard-coded strings in a worker
  (what to tell the caller, what not to confirm). AI behavior text should come from settings (`AI-10`). [hidden link]
- `n8n/src/knowledge-draft-plan.js:7-14,18`, `n8n/src/review-draft-plan.js:5-14,19` and
  `n8n/workflows/zella-call-intelligence.json` ("Call plan" node) hold AI system prompts and a fallback model id
  a hard-coded AI model name inside worker code (`AI-19`: model names come from settings). [hidden link]
- `n8n/src/meta-send-request.js:1-7` and `n8n/src/calendar-sync-plan.js:3,10` pass provider tokens (Meta access token,
  calendar refresh token) through n8n execution data. Their safety depends on the per-workflow `NO_SAVED_RUNS` setting in
  `build.mjs:56`, a rule the build has to remember for each workflow. [hidden link]

### n8n: copies between workflows

- `n8n/src/build.mjs:39,179,184,249,302,356,476,550,563,580,588,595,599,616,664,702,769,777,865,895,946,970,1005,1031,1048` repeat
  the HTTP response block `{ response: { response: { fullResponse: true, neverError: true, responseFormat: 'json' } } }` about
  25 times. `rpcNode` covers it only for Supabase calls, and there is no provider-call helper. [hidden link]
- `n8n/src/build.mjs:353-354,1002-1003,1045-1046` (and the hand-made call-intelligence workflow) repeat the Anthropic request
  node, with the `anthropic-version` header written out 3 times in the build and once by hand. [hidden link]
- `n8n/src/build.mjs:175-185,238-243` the Resend send node is written twice (in `smsFlow` and in Owner Emails), and the
  Telnyx node once more in Staff Texts. [hidden link]
- `n8n/src/sms-decide.js`, `email-decide.js`, `sms-task-decide.js` and `email-task-decide.js` are 4 near-identical files
  (they differ only in id field, finish function name and email fields). [hidden link]
- `n8n/src/sms-after-log.js`, `email-after-log.js`, `sms-task-after-log.js`, `email-task-after-log.js` and
  `owner-after-log.js` are 5 near-identical files with the same duplicate and dry-run branches. [hidden link]
- `n8n/src/sms-after-send.js`, `email-after-send.js`, `sms-task-after-send.js`, `email-task-after-send.js` and
  `owner-after-send.js` are 5 near-identical files. Only the task variants say "trying again later" on 429 or timeout, so
  reminders and tasks treat the same provider failure differently. [hidden link]
- `n8n/src/sms-plan.js` and `email-plan.js` differ only in the channel check, and `sms-task-plan.js` and `email-task-plan.js`
  share the same `kinds` table, the same `byReason` map and the same skip logic. [hidden link]
- `n8n/src/build.mjs:269-271` `FOLLOWUP_KINDS` / `FOLLOWUP_EMAIL_KINDS`, the `kinds` maps in `sms-task-plan.js:7` and
  `email-task-plan.js:7`, and `v_text_kinds` in `sql/zella_dispatch_response.sql:56` (also in `zella_dispatcher.sql:74` and
  `zella_review_sql_fixes.sql:2152`) are lists of follow-up kinds that must agree.
  - They already disagree: `reply_after_hours` is in the n8n lists but missing from all three SQL `v_text_kinds`.
  - So the dispatcher's due count never wakes Follow-up Texts for after-hours replies (`sql/zella_after_hours_reply.sql:19`
    creates them). [hidden link]
- `n8n/src/build.mjs` (`runTrigger('<name>')` calls), `sql/zella_dispatch_response.sql` (the `values ('event-router'), ...`
  list, also in `zella_dispatcher.sql:95` and `zella_review_sql_fixes.sql:2170`) and `n8n/test.mjs:112` (`RUN_PATHS`) all
  hold the workflow run-name list. A rename must happen in each one. [hidden link]
- `n8n/src/build.mjs:1069-1100` the build has two hand-maintained workflow lists: the `writeFileSync` calls (some inline
  earlier, the rest here) and the `console.log` list. Failure Alert is written but left out of the log list. [hidden link]
- `n8n/src/knowledge-draft-after.js:9-10`, `review-draft-read.js:9-10` and `spam-ai-read.js:10-11` (plus "Read answer" in
  `zella-call-intelligence.json`) parse an AI answer the same way (text blocks, fence strip, `JSON.parse`): 4 copies.
  [hidden link]
- `n8n/src/vapi-auth-read.js:12`, `resend-auth-read.js:8`, `email-event-plan.js:14`, `inbound-email-plan.js:13` and
  `meta-receive-plan.js:11` read the raw body with `try { ... } catch (e) { raw = '' }`. That is 5 copies, and each swallows
  the read error, which shows up later as a signature failure. [special case]
- `n8n/src/voice-tool-plan.js:12,27-29` and `vapi-tool-plan.js:11,33-35` define their own `nameOf` and argument parsing,
  although the inlined `_shared/vapi-brain-tools.js` (`build.mjs` via `__VAPI_BRAIN_TOOLS__`) exports `toolName` and
  `toolArgs` for exactly this. [hidden link]
- `n8n/src/voice-tool-reply.js:1-30` says itself that "the same reply is built by the voice-rules edge function
  (web/supabase/functions/voice-rules/logic.ts)". The Voice Rules reply, including the screening decision on
  blocked/restricted/screened (`:16-18`), is implemented twice, in n8n and in Deno. [hidden link]
- `n8n/src/calendar-pull-map.js:8,16` and `calendar-sync-after.js:10` read a node that may not exist with
  `try { $(node) } catch {}`, so a missing node is treated as "no token". [special case]

### n8n: build, timers, retries and drift

- `n8n/workflows/zella-call-intelligence.json` has no source in `n8n/src` or `build.mjs`. Rebuilding produces every other file
  byte-for-byte (checked with `diff -rq` against a scratch build) but not this one. Its prompt, AI-answer parser and nodes are
  hand-edited generated output (`AUT-6`, `REL-10`), and `n8n/test.mjs:112,1448` and `n8n/README.md:446` treat it as
  generated. [hidden link]
- `n8n/src/build.mjs:9-10` the build only writes files and never removes stale ones, so a workflow deleted from source stays
  in `n8n/workflows` and in the tests. [hidden link]
- `n8n/src/build.mjs:12,53` the production Supabase project URL is hard-coded in generated workflows (every `rpcNode`), so
  test and production builds cannot differ (`VEN-2`). The hand-made call-intelligence file repeats it. [hidden link]
- `n8n/src/build.mjs:53` the Failure Alert id is derived from its old name `'Zella - Failure Alert'` while the workflow is
  named `'Zella Voice - Failure Alert'`. Callers have to know never to "fix" the string. [hidden link]
- `n8n/src/build.mjs:916-918` Failure Alert uses n8n's own retry (`retryOnFail: true, maxTries: 3, waitBetweenTries: 5000`),
  the one place n8n retries and waits by itself instead of the database (deliberate, but it is a special case). [special case]
- `n8n/src/build.mjs:39` `...(opts.timeout ? {} : {})` is a no-op left in `rpcNode`. [surplus]
- `n8n/src/build.mjs:21-26` timeouts are chosen by matching `'api.anthropic.com'` in the URL. Several nodes override them by
  hand (`:476` 15000, `:664` 10000, `:702` 15000, `:777` 15000, `:895` 20000), so no single place sets the time limit for
  each provider. [special case]
- `n8n/src/build.mjs:581,896` `onError: 'continueRegularOutput'` on "Find existing event" and "Fetch page" sends node
  failures down the success path. The next code node has to recognize a failure from the shape of the item. [special case]

## Fix ideas

- **Pick one money model for platform billing (new migration).** Make the `*_minor` integer columns plus `money_ledger` the
  record. Treat `payments` as a view, or derive `payments.amount` in a generated column. Move offers, settings and admin
  plan screens onto `business_plans`. Then the copies and the legacy readers can go.
  - `sql/zella_offers.sql:745-748`; `sql/zella_settings_system.sql:183`; `web/src/BusinessSettings.jsx:559`;
    `web/src/settings/AdminPanels.jsx:477-511`; `owner-provision-business/settings.ts:377-452`
  - `zella_stripe_pipeline.sql:633-640`; `zella_stripe_packs.sql:231-235` (one `zella_record_stripe_payment` helper writing
    the payment and its ledger lines)
  - currency case and names: `zella_billing_allowances.sql:65,94,119` versus `zella_stripe_pipeline.sql:156,188`;
    `price_cents` versus `*_minor`
- **Retire the old webhook path (new migration, needs owner approval: it is a live job).** Unschedule
  `zella_reconcile_billing_events` once its pending and failed rows are drained. Drop `zella_process_billing_event`,
  `zella_apply_billing_event` and `zella_apply_waiting_billing_events`. Remove the md5 pins and the "never use pending or
  failed" rule.
  - `zella_billing_hardening.sql:64-273` (including `:78` business id from args, `:177` slug mapping)
  - `zella_stripe_pipeline.sql:19-21,59`; `zella_stripe_reconcile.sql:11-12,27`; `n8n/README.md:291`
- **One currency module per layer: `zella_currency_exponent` in SQL, one `money(minor, currency)` in the web.** Have the
  database return the exponent, so the browser stops keeping lists.
  - `web/src/BusinessMoney.jsx:20`; the 7 web formatters; `web/src/settings/SettingsKit.jsx:308` (rename the major-unit one)
  - `sql/zella_stripe_emails.sql:58`; `sql/zella_billing_hardening.sql:100`; `zella_money.sql:76-81` (new migration)
- **Make subscription-event handling composable instead of copied (new migration).** Keep one
  `zella_stripe_on_customer_subscription_updated` that records state, then calls a short list of named hooks from a table
  (`stripe_subscription_hooks`). Packs, cancel and plan change then each add a hook, not a fifth copy.
  - `zella_stripe_pipeline.sql:649`; `zella_stripe_packs.sql:63`; `zella_stripe_cancel.sql:130`; `zella_stripe_plan_change.sql:82`
- **Register handlers explicitly (new migration).** Replace name-built dispatch with a table: event type to function, outbox
  kind to after and failed functions, billing reason to grant. A missing handler then becomes a constraint error, not a
  silent 'ignored'.
  - `zella_stripe_pipeline.sql:394-397,600-614,621-622`; `zella_stripe_pipeline.sql:704` (`to_regclass` special case)
- **One migration-guard and grant helper (new migration).** Add `zella_guard_versions(migration, owned jsonb, replaced jsonb)`
  and `zella_service_only(signatures text[])`, so each Stripe file stops carrying its own copy.
  - `zella_stripe_pipeline.sql:31-82,712-721`; `zella_stripe_packs.sql:20-50`; `zella_stripe_cancel.sql:18-45`;
    `zella_stripe_plan_change.sql:18-52`; `zella_stripe_reconcile.sql:16-34`
- **Make the Stripe link lookups mode-aware in one function (new migration).** Use `zella_stripe_link_for(business, kind,
  local_id, livemode)`, and build Price commands with one `zella_stripe_price_command(plan, livemode)`.
  - `zella_stripe_pipeline.sql:437`; `zella_stripe_plan_change.sql:159-166`; `zella_stripe_checkout.sql:156-170`;
    `zella_stripe_packs.sql:88,224`
- **One idempotent-command helper (new migration).** Add `zella_idem_replay(table, business, key, values_hash)` so pack buy,
  pack grant, plan save and refund request share the "same key, same values" rule.
  - `zella_stripe_packs.sql:111-116`; `zella_billing_allowances.sql:326-330,904-908`; `zella_stripe_refunds.sql:126`
- **One back-off function in SQL (new migration).** Add `zella_backoff(attempts, base, cap)`, used by every queue, and drop
  the inline expressions.
  - `zella_billing_hardening.sql:90,158,193`; `zella_stripe_pipeline.sql:357,602`; `zella_billing_allowances.sql:785`
- **Let the database describe the plan form and the billing rules, and have the browser only render.** `zella_admin_plan_get`
  and `zella_billing_overview` would return the field list, labels' keys, rule values (rollover, buffer and alert
  percents, trial allowances, bucket order, auto-reload defaults) and a margin `level`.
  - `web/src/PlanStep.jsx:21-48,109-114,157,189`; `web/src/settings/BillingPanels.jsx:40-41,57,93,114,118,145-152`
  - `sql/zella_billing_allowances.sql:40-42` (`alert_percents` either becomes a real setting or a constant), `:878`
    (new migration)
  - `web/src/BusinessSettings.jsx:525` (stop sending thresholds the server ignores)
- **Replace text-patched legacy functions with clean new versions (new migration).** Rewrite the 7 patched functions as
  plain bodies that read only `zella_plan_limits` and balances. Remove the `plans.limits` fallback once no business uses it,
  and replace the `exception when others then null` blocks with alerts.
  - `zella_billing_allowances.sql:803,1011-1100`; `sql/zella_call_usage.sql:303`
- **Move every send decision into the prepare/dispatch call, so workers only carry it out (new migration plus n8n).**
  - `zella_prepare_*` decides purpose from the template or kind, the template key, the sender check and the formatted
    variables in the recipient's language.
  - A new `zella_dispatch_*` does the final consent check, moves the message to `sending` under the consent lock, and
    returns the exact to/from/body.
  - `zella_finish_*` takes the raw provider status and decides sent, failed, unknown or retry and the delay.
  - This removes:
    - `n8n/src/sms-task-plan.js:7-31`; `email-task-plan.js:7-24`; `sms-plan.js:6-15`; `email-plan.js:6-15`
    - all `*-decide.js`, `*-after-log.js` and `*-after-send.js` decisions (retry minutes, dry-run as skip, "failed" on
      a lost answer)
    - `call-plan.js:9-14,21,23-28`; `call-after.js:10-19`; `meta-send-after.js:12-13`; `meta-send-request.js:6`
    - `sql/zella_sms_sender.sql:31,85-110` (purpose default and worker-supplied body)
- **Put the event routing and categorization in the database (new migration plus n8n).** `zella_claim_events` returns each
  event with its handler function and validated arguments. `zella_finish_execution` takes the raw HTTP status and does the
  categorization. `zella_ingest_event` checks event types against a table and derives the business from the verified
  caller, not the body.
  - `n8n/src/router-route.js:14-55` (including the opt-out purpose at `:35`); `router-result.js:24-37`;
    `gateway-validate.js:3-15`; `n8n/src/events.json`; `sql/zella_automation_foundation.sql:159,215`
- **Make spam routing a database policy result.** The claim returns `route` and `repeat_offender`, and the worker only
  fetches the AI opinion when told to.
  - `n8n/src/spam-severity.js:20-27`; `spam-investigate.js:13`
- **One source for shared lists, produced from SQL into the build (or the reverse).** Generate the follow-up kind lists and
  the workflow run-name list once (for example a `zella_worker_catalog()` read by `build.mjs` and `test.mjs`), and add
  `reply_after_hours` to the dispatcher's due count (new migration).
  - `n8n/src/build.mjs:269-271`; `sql/zella_dispatch_response.sql:56` (and the earlier copies); `n8n/test.mjs:112`;
    `build.mjs` `runTrigger` names
- **Give `build.mjs` provider-node helpers and a workflow registry.**
  - Add `providerNode(name, pos, {method, url, body, timeout, auth})` for the response block and timeout, `anthropicNode`,
    `resendNode` and `telnyxNode`.
  - Keep one `WORKFLOWS` array that drives writing, logging and removing stale files.
  - Take the Supabase base URL from the environment at build time.
  - These cover `n8n/src/build.mjs:12,21-26,39,53,175-185,238-243,353,1002,1045,1069-1100` and the 25 response-block copies.
- **Collapse the send code files into one parameterized set**: one plan, decide, after-log and after-send file with
  channel and target variables filled by `loadCode`.
  - `n8n/src/{sms,email,sms-task,email-task,owner}-{plan,decide,after-log,after-send}.js`
- **Share the AI-answer parser and the raw-body read through `_shared` and `loadCode`**, as is already done for the Vapi
  parsers. Use the shared `toolName` and `toolArgs`.
  - `knowledge-draft-after.js:9-10`; `review-draft-read.js:9-10`; `spam-ai-read.js:10-11`
  - `vapi-auth-read.js:12`; `resend-auth-read.js:8`; `email-event-plan.js:14`; `inbound-email-plan.js:13`;
    `meta-receive-plan.js:11`
  - `voice-tool-plan.js:12,27-29`; `vapi-tool-plan.js:11,33-35`
- **Choose one Voice Rules implementation.** Keep the edge function and drop the n8n copy, or have both import one shared
  reply builder.
  - `n8n/src/voice-tool-plan.js`; `n8n/src/voice-tool-reply.js:1-30`; `web/supabase/functions/voice-rules/logic.ts`
- **Bring Call Intelligence under the build.** Add its sources to `n8n/src`, generate the JSON, and move prompts and model
  names into settings returned by the claim calls.
  - `n8n/workflows/zella-call-intelligence.json`; `knowledge-draft-plan.js:7-18`; `review-draft-plan.js:5-19`;
    `vapi-tool-plan.js:27-32`
- **Split calendar sync into one adapter per provider.** Add `calendar-google-*.js` and `calendar-outlook-*.js`, chosen by
  the database's queue row. Keep tokens out of execution data by having an edge function exchange them.
  - `n8n/src/calendar-sync-plan.js:5-49`; `calendar-sync-after.js:10`; `calendar-pull-map.js:8,16`; `build.mjs:570-600`;
    `meta-send-request.js:1-7`
