# Admin redesign: deploy order

The order in which the admin redesign (pull requests #163 to #166) reaches production. Each step needs the owner's
approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`). Nothing here has been applied or deployed.
Owner decision E10, 1 Dec 2026.

## Why the order matters

The edge function `owner-provision-business` reads `industries.identity`, the column added by
`sql/zella_industry_identity.sql`:

- `industries_list` (Industry configuration) selects `identity`. Without the column the read fails and the page can't
  list industries.
- `dashboard_data` (the Businesses list fallback) selects `identity` from `industries`. Without the column it fails.
- `business_detail` (the business page) reads the industry name apart from its colors, so it still loads without the
  column (identity is then empty).

So the identity migration is applied **before** that edge function is deployed. The edge function is deployed
**before** the web app: a web app served by an older edge function shows the default colors in the editor, and a save
from there would replace the seeded colors.

## Steps

1. Apply `sql/zella_industry_identity.sql` (#163).
2. Apply `sql/zella_admin_industry_reads.sql` (#163). It refuses to run without step 1 (`VERSION_MISMATCH`).
3. Apply `sql/zella_admin_businesses_page.sql` (#164). The Businesses list falls back to the edge list until it is
   applied.
4. Apply `sql/zella_cancellations_job.sql` (#164). It needs `sql/zella_cancellations_scheduled.sql` (applied). Its
   job `zella_cancellations_due` is created switched off; switching it on is a separate owner approval, one change on
   its own, after this step. The page open path keeps cancelling due businesses until then.
5. Apply `sql/zella_admin_documents.sql` (#166). Until it is applied, the Verification desk says it needs the update
   (the edge answers `NOT_INSTALLED`).
6. Deploy `owner-provision-business` (#163, #164 and #166 change it). Its `identity` selects need step 1.
7. Deploy the web app (#163 to #166; #165 is web only).

Before steps 2, 3 and 5, the pages that need them say they need the latest Zella Voice update; nothing shows a false zero.

## Admin safety (owner decisions C2, R1, R2, D2, E4; 2 Dec 2026)

Each step needs its own approval. None of them turns a switch on or changes a setting's value.

1. Apply `sql/zella_admin_access_safety.sql`. From then on the server can't grant the owner role, Super admin
   without a reason, an approver, or a matrix change by writing the tables directly.
   Until step 4 is deployed, the edge function in production still writes `platform_admins` directly, and its invite
   form starts at Super admin with no reason: after step 1 that write is refused (`REASON_REQUIRED`), while the
   invitation email for a new account has already gone out. So no admin is invited, reactivated or given a new role
   between step 1 and step 4. Any invitation sent in that window is sent again after step 4, so its admin row exists.
2. Apply `sql/zella_live_switches.sql` (needs step 1). The spam automation page can no longer switch its alerts on
   alone; that becomes a request on Live switches.
2a. Apply `sql/zella_platform_approvers.sql` (needs step 2). From then on only the two owners (either of them) approve and
   switch off, switching on needs both, and nothing can be switched on until the owner names the partner. Until step 4
   other admins can neither switch off nor ask to stop (the earlier function has no "Ask to stop"), and the partner can
   be named only once step 4 is deployed, so deploy step 4 right after this one.
3. Apply `sql/zella_ai_model_gate.sql`. The model settings can then only change through a request with a passing
   evaluation; there is no evaluation runner yet, so none can apply.
4. Deploy `owner-provision-business`. Adding or changing an admin goes through `zella_admin_access_set`, so it fails
   closed ("needs a database update") if step 1 isn't applied; the Live switches and AI model panels say the same
   before steps 2 and 3.
5. Deploy the web app.
6. Check the audit log for admin invitations or role changes made between step 1 and step 4. Send each such invitation
   again from Users and access, and check the admin appears with the intended role.

## AI and phone (owner decisions AP1 to AP12, AA4 to AA16; 2 Dec 2026)

Each step needs its own approval; none turns a switch or a timed job on. After `zella_platform_approvers.sql`:

1. `sql/zella_setup_test_calls.sql`, `sql/zella_number_order_approvers.sql`, `sql/zella_number_moves.sql`,
   `sql/zella_emergency_ack.sql`, `sql/zella_call_samples.sql`, `sql/zella_call_search.sql`,
   `sql/zella_knowledge_gap_counts.sql`, `sql/zella_ai_rollouts.sql` (needs `zella_ai_model_gate.sql`),
   `sql/zella_provider_rates.sql`, in that order.
2. `sql/zella_aiphone_today.sql` (needs every file in step 1).
3. Deploy `owner-provision-business` (`aiphone.ts`; number order decisions and provider rates now ask the database for
   an owner (either of the two owners)). Provider rates and the usage summary fail closed until step 1 is applied.
4. The four timed jobs (`zella_number_orders_remind`, `zella_emergency_ack_check`, `zella_call_samples_build`,
   `zella_ai_rollouts_tick`) are created switched off; each is switched on separately with the owner's approval.

Rollback: newest first, each file's `sql/rollback/` counterpart, after redeploying the previous edge function.

The AI and phone web build (branch `claude/aiphone-ui`) goes last, after step 3 and with its own approval, so the new
area never runs ahead of its backend. Switching on the timed jobs stays a separate step (step 4). To undo it, redeploy
the previous web build first.

## Rollback

In reverse order: redeploy the previous web build, then the previous edge function, then run each migration's file in
`sql/rollback/` (newest first). The identity rollback refuses while an owner has changed an industry's colors
(`ROLLBACK_WOULD_LOSE_EDITS`).

## One schema change at a time (convention for every migration and rollback)

A migration or rollback that checks a definition and then replaces it starts, right after `begin`, by refusing to run
unless the transaction is read committed (`ISOLATION_REQUIRED`), then takes
`select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));` before its version check. Two such files
run at once then queue, and the second checks what the first committed, so nothing slips in between a check and its
change. The lock is held to the end of the transaction. First used by `sql/zella_callback_scheduling_edit.sql` (#238).

The lock orders transactions; it does not decide what the release should be. So one person owns each production change
from start to finish (`NN-4`): the same person runs the migration or its rollback, never both at once and never
alongside someone else's run of the same file, then checks the result (the file's VERIFY query and the function md5s)
and only then records it in `sql/MANIFEST` and `docs/SCHEMA_STATUS.md`. A rollback that ends with "already rolled
back, nothing to do" while an apply of the same file may still be running is not a result: wait for that run to end,
check the md5s again, and record what is there.

## Texting sender (owner decisions D1 and D8, separate from the steps above)

Four migrations, each its own approval (`NN-4`), in this order: `sql/zella_texting_registration.sql`,
`sql/zella_texting_sender.sql`, `sql/zella_texting_range_guard.sql`, `sql/zella_texting_inbound.sql`. Each refuses to
run before the one it needs (`VERSION_MISMATCH`). Before step 2, record the registration of every business that may
text (`zella_admin_set_texting_registration`): from step 2 on, a business without an own active number and an
approved registration has its customer texts skipped with the reason. Rollback newest first; the rollbacks refuse out
of order. Details: `docs/admin/TEXTING_SENDER.md`.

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

`sql/zella_email_must.sql` (after step 1) already builds on step 1's `zella_billing_usage_email_trg`. Then the
`billing-api` edge function and the web app, as in `docs/PAYMENTS_ARCHITECTURE.md` (apply order, review 5).
`sql/zella_business_addons.sql` comes after step 5 (`docs/admin/ADDONS_BACKEND.md`).

**One lock for the chain.** Every apply and rollback of steps 1 to 5 (3a included) first takes
`pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0))`. Two that overlap (for example step 5's apply and
step 3's rollback) run one after the other, and the second one's version check sees what the first committed: it
either builds on it or refuses, never half of each. Proof: `tests/billing_migration_order/run.sh`, both orders. Step 6
takes its own lock today (`zella_onboarding_pack_90_days`); it should take this one too.

**Open, not part of this chain:**
- `sql/zella_money_dates.sql` comes last. It replaces `zella_billing_email_invoice_trg`, `_pack_trg`,
  `_subscription_trg`, `_sweep` and `zella_stripe_on_payment_intent_succeeded` from production's versions, so it
  refuses after steps 1, 3 and 5, and it must be rebuilt on top of their versions before it can be applied. It is
  also waits on its own prerequisites: `zella_contact_window.sql` (needed through `zella_business_clock.sql` and
  `zella_ai_dates.sql`) and `zella_live_switches.sql` (step 0) both replace `zella_prepare_sms` and
  `zella_claim_callbacks`; that order is decided and built in pull request #237 (live switches first, contact window on
  top). money_dates itself is left for later.

Rollback, newest first: `sql/rollback/zella_onboarding_pack_90_days_rollback.sql` (if step 6 was applied),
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

## Plans and offers (branch `claude/plans-offers-backend`, 2 Dec 2026)

Every file below is built, not applied. Each step needs the owner's approval on its own, with a backup before and proof
after (`NN-4`, `DEC-1`). Each file refuses to run on the wrong state (`VERSION_MISMATCH`), so the order is enforced.

1. `sql/zella_admin_plans_page.sql` (the page reads).
2. `sql/zella_pricing_v11.sql` (price list v11, setup discount P3).
3. `sql/zella_offers_owner_only.sql` (offers owner only, one discount a year).
4. `sql/zella_offer_payment_confirm.sql` (claims confirmed only by the plan invoice that carried them). It depends only on
   production, so it can go first; it fixes a live defect.
5. `sql/zella_plan_discount_rule.sql` (O1, O2, R1 approvers, effective price; needs 2 and 3).
6. `sql/zella_plan_catalog_lock.sql` (O3, O4, Custom price requests; needs 5).
7. `sql/zella_plans_offers_reads.sql` (every business's discount and price; needs 6).
8. `sql/zella_discount_controls.sql` (claims kept while payments are off, codes, report, preview, support view; needs 7).
9. `sql/zella_pricing_versions.sql` (O5 price list versions; needs 8).
10. Deploy `owner-provision-business` (the new actions answer `{ "available": false }` or `NOT_INSTALLED` until their
    file is applied, so it may also go before step 1).
11. Deploy the web app.

Before step 6, check that the web app's plan step sends only `core`, `nova`, `apex` or `custom` (step 6 retires `base`
and `pro` for new plan versions) and reads `result: "pending_approval"` for Custom.

Right after step 5 (it installs `approver_grant`), and before anyone enters a setup discount above 10% or claims an
offer that needs approval, the owner grants `approvals.decide` to at least one other admin, or every request the owner
makes waits: nobody approves their own request (R1).

Rollback: newest first, each file's `sql/rollback/` script. Each refuses rather than lose a record (approval requests,
approver grants, Custom requests, catalog versions, price notices, a code turned off).

## Calendar link guard (owner decision, 4 Dec 2026; pull request #236)

`sql/zella_calendar_link_guard.sql` stops signed in members from setting an appointment's calendar event id or
changing its id or business, from the moment it is applied. It doesn't look at event ids already stored. Each step
needs the owner's approval (`NN-4`):

1. Read only, before applying: run `tests/calendar_link_guard/pre_apply_check.sql` on production. It returns three
   counts and nothing else: appointments with an event id, those whose event id no finished calendar sync recorded,
   and how many businesses they belong to. Zero means every stored link came from calendar sync. Above zero, a person
   looks at those appointments (with the business, through the audited admin tools) before calendar sync is switched
   on for them; the count alone is not proof of misuse. Nothing is changed by the check.
2. Apply `sql/zella_calendar_link_guard.sql`. Verify: `select tgname from pg_trigger where tgname = 'zella_appointment_link_guard';`
3. Rollback if needed: `sql/rollback/zella_calendar_link_guard_rollback.sql` (refuses if the trigger or its function
   changed since).

## One tool policy and emergencies always on (owner decisions, 4 Dec 2026; pull request #235)

The migration and the web app change together what the receptionist does and what the CRM promises, so the order keeps
the screens honest (UX-1, NN-11). Each step needs the owner's approval (`NN-4`), and the evaluation set runs before
step 2 (AI-15).

1. Deploy the web app (it can go first). Until the migration is applied, `zella_emergencies_always_on` doesn't exist:
   the receptionist settings keep showing the "Treat emergencies as urgent" switch and save it as today, and the
   settings summary says On or Off from it. Nothing about emergencies changes.
2. Apply `sql/zella_tool_policy_shared.sql`. From then on emergencies are always recorded and alerted; the screens ask
   the server, show "always urgent", and the editor stops writing `emergency_enabled` (a stored value is kept as it is).
   Screens already open update after a reload, or when their window comes back into view (they ask again at most every
   30 seconds; a window that comes back sooner asks once when the 30 seconds end); the editor also asks right before every save and writes the setting only if the server still uses it,
   so a screen opened before the migration never saves the old switch afterwards. An emergency never overrides a
   switched off "pass calls to a person" (owner decision D-81, 4 Dec 2026): it is recorded and alerted, and nobody is
   connected, also at the provider's destination check. With passing calls on and the business closed, an emergency
   still tries the on call person (owner decision D-83); if nobody answers, the email, the pop-up and the callback
   remain. If `sql/zella_transfer_numbers_us.sql` or `sql/zella_contact_window.sql` is to be applied too, apply it
   first: each refuses after this file.
   A draft saved in the minutes around this step can still carry an edited emergency flag; it is dormant while
   emergencies are always on, so check a draft staged then before publishing it ahead of a rollback.
   Verify: `select public.zella_emergencies_always_on();` returns true, and
   `select public.zella_tool_refusal(id, 'report_emergency') from public.businesses limit 5;` returns only nulls.
3. Rollback, if needed: `sql/rollback/zella_tool_policy_shared_rollback.sql`. While an emergency call is still in
   progress for a business whose old emergency setting is off, it stops with ROLLBACK_BLOCKED and changes nothing (the
   old destination check would honor that call's emergency marker); run it again once those calls have ended. It drops `zella_emergencies_always_on`,
   so the screens show the switch again and the business's stored setting decides again, matching what the server then
   does (open screens after a reload or when their window comes back into view). The web app can stay; no data needs
   changing either way.

## Emergency alert email (owner decisions, 4 Dec 2026; branch `claude/emergency-alert-email`)

Needs #235 first: `sql/zella_tool_policy_shared.sql` must be applied (the file refuses otherwise), and #235 must be
merged before this pull request. Its own approval (`NN-4`):

1. Deploy the `platform-emails` edge function with the new N2 email (it still writes every other notification as N1).
   Until step 2 the claim names no N2, so emergencies keep going out as N1 and nothing changes. The worker writes N1
   whenever the claim doesn't name N2 with its time, so after a rollback of step 2 emergencies are still emailed, and
   a copy an earlier worker already queued as N1 is never sent again as N2.
2. Apply `sql/zella_emergency_alert_email.sql`. If `sql/zella_business_clock.sql` is to be applied too, apply it first:
   it refuses after this file. From then on each emergency is emailed to the owners and admins (always; no preference
   stops it), as a dry run while `email_live` is off. Verify: `select public.zella_emergency_email_facts(id, null, now())
   from public.businesses limit 1;` returns a time with the zone named.
3. Deploy the web app (the call view's "Emergency email" section and the link that opens a call). Before step 2 the
   section shows nothing.
4. Rollback, if needed: `sql/rollback/zella_emergency_alert_email_rollback.sql`, before #235's rollback. The web app
   and the edge function can stay.

## Invitation resend authorization (pull request #239)

`sql/zella_invitation_resend_authorization.sql` is built, not applied. Each step needs the owner's approval on its own,
with a backup before and proof after (`NN-4`, `DEC-1`).

1. `sql/zella_date_cosmetics.sql` first (built, not applied; with the files it needs). It replaces
   `zella_resend_invitation` and accepts only production's current version of it, so applied after this fix it
   refuses (`VERSION_MISMATCH`, nothing changes) and the date cosmetics could not go out without rebuilding its guard.
2. `sql/zella_invitation_resend_authorization.sql`. It accepts production's version or the date cosmetics version, so it
   also applies if step 1 is postponed; then step 1's guard must be rebuilt to keep this check before step 1 is applied.

Both files and both rollbacks run only at read committed (`ISOLATION_REQUIRED` otherwise) and take the project's
schema change lock (`hashtextextended('zella_schema_change', 0)`) before their version checks, so two run at the same
time queue and the second sees the first's result. If this file's archive row is left while the function was
replaced, the file and its rollback refuse and give the recovery: one transaction that takes that lock and removes the
row only while the function is still an earlier version (run late, after someone repaired it, it removes nothing).

Rollback: either file on its own. `sql/rollback/zella_invitation_resend_authorization_rollback.sql` puts back the
version it replaced. `sql/rollback/zella_date_cosmetics_rollback.sql` with the check on top restores its own changes
and keeps the check (production's version plus it), so rolling back the date fixes never removes this security fix.
The date cosmetics rollback decides that from this file's archive row (under the lock), never from a session setting,
and refuses if that row is left over a function without the check.

`sql/zella_invitation_limits.sql` also replaces `zella_resend_invitation`. It is applied, so it is not changed
(DB-7) and does not take the lock: never run it, or anything else that replaces that function without the lock, in the
same window as these files. One person runs these changes, one at a time, from backup to verify. Its rollback,
`sql/rollback/zella_invitation_limits_rollback.sql`, takes the lock (never applied, so it could change), so run with
these files it waits and then refuses (`ROLLBACK_DRIFT`) rather than remove the check.


## Release rehearsal (QA-5; 5 Dec 2026)

The order of every pending file is now also kept machine readable in `docs/admin/deploy-order.txt`, one file per line
in apply order. The sections above stay the explanation in words; the two change together, in the same pull request
as the migration they are about. The sections above give the order only for the files they cover, in prose, so they
can't be parsed reliably; the text file is the one the rehearsal reads.

- **Pending** means a file of `sql/` that is neither in `sql/MANIFEST` (applied after the baseline) nor in
  `docs/admin/before-baseline.txt` (the files from before the 4 Nov 2026 baseline: every file of the repository's
  first import that `sql/MANIFEST` doesn't list; none is "built, not applied" in `docs/SCHEMA_STATUS.md`). On 5 Dec 2026:
  114 pending files, 133 applied, 124 before the baseline. Merging main then added 3 pending files to the order, so 117:
  `zella_tool_policy_shared` (#235) and `zella_emergency_alert_email` (#248) right after `zella_business_clock` (each
  needs the files before it: `zella_transfer_numbers_us`, `zella_contact_window` and `zella_business_clock`), and
  `zella_invitation_resend_authorization` (#239) right after `zella_date_cosmetics`.
- `tests/release_rehearsal/run.sh` first checks that the order lists every pending file exactly once, and no applied,
  unknown or before-baseline file, each with its rollback. Then, on its own isolated databases (QA-1; dropped on exit),
  it builds production (baseline plus `sql/MANIFEST`, fingerprint checked), applies each file in order in its own
  read committed transaction and runs it a second time (DB-2), runs the security suite, rolls everything back newest
  first and checks the schema after each rollback against the snapshot taken before that file's apply (functions with
  their md5, tables, columns, constraints, indexes, policies, triggers, grants, scheduled jobs), and applies everything
  again. It names the file, the step and the error. `--keep-going` applies every file to list all failures.
- A line may say `skip: <reason>` (a file that needs data or an external precondition; the reason is printed) or
  `keeps: <tables>; <reason>` (what its rollback keeps on purpose, DB-4; only those objects are left out of the exact
  comparison, and they are printed). Eleven rollbacks keep a table or a column with its rows; each says so in its header.
- Where two pending files change the same production function, the order puts first the file more others build on,
  and the second accepts the first's version (rebuilt on it, pull request "Pending migrations apply in deploy order",
  5 Dec 2026): `zella_live_switches` before `zella_texting_sender` (`zella_prepare_sms`), `zella_usage_month` before
  `zella_plan_limits_closed` and then `zella_extra_number_capacity` (`zella_entitlement_allows`),
  `zella_plan_catalog_lock` before `zella_stripe_plan_guard` (`zella_admin_plan_save`, `zella_admin_plan_get`), and
  `zella_email_action_buttons` before `zella_live_switches` (`zella_prepare_email`), and `zella_email_emergency_ack`
  before `zella_email_switch_on_cutoff` (`zella_claim_platform_emails`, owner decision D-110 below). Each keeps both
  files' behavior.

**Result on origin/main (e4430847, 5 Dec 2026, `--keep-going`): FAILED.** 93 of 114 files apply, run twice and roll
back exactly (with the 11 declared keeps), and apply again to the same state. 21 files fail at their apply (10 causes;
the other 11 fail because a file they build on failed), and 3 security tests that pass on production fail after the
pending files. Nothing was fixed here; each needs its own pull request:

| File | Step | Cause |
|---|---|---|
| `zella_business_email_send` | apply | `VERSION_MISMATCH` on `zella_prepare_email`: it accepts production's 18 Nov version (169dc4af…) or caller verification's (d0d67a38…), but production has 4e6e89a8… since `zella_message_gate_no_plan` (in `sql/MANIFEST`). Must be rebuilt on production's version |
| `zella_email_action_buttons` | apply | builds on `zella_business_email_send`'s versions of `zella_prepare_email` (follows from the row above) |
| `zella_texting_sender` | apply | `VERSION_MISMATCH` on `zella_prepare_sms`: it and `zella_live_switches` both change production's version and neither accepts the other's |
| `zella_texting_range_guard` | apply | needs `zella_texting_sender` |
| `zella_plan_limits_closed` | apply | `VERSION_MISMATCH` on `zella_entitlement_allows`: it and `zella_usage_month` both change production's version and neither accepts the other's |
| `zella_extra_number_capacity` | apply | needs `zella_plan_limits_closed` |
| `zella_stripe_plan_guard` | apply | `VERSION_MISMATCH` on `zella_admin_plan_save`: it and `zella_plan_catalog_lock` both change production's version and neither accepts the other's |
| `zella_contact_window` | apply | `VERSION_MISMATCH` on `zella_claim_callbacks`: on main it is written for production's version, but `zella_live_switches` comes first (section "Billing chain": live switches first, contact window rebuilt on top in pull request #237, not on main yet) |
| `zella_business_clock`, `zella_ai_dates`, `zella_calendar_all_day`, `zella_overnight_hours`, `zella_owner_dates`, `zella_date_cosmetics`, `zella_american_dates`, `zella_money_dates` | apply | each needs `zella_contact_window` through `zella_business_clock` or `zella_ai_dates` (`zella_money_dates` also needs rebuilding, section "Billing chain") |
| `zella_email_emergency_ack` | apply | `VERSION_MISMATCH` on `zella_emergency_ack_check`: written for the `claude/aiphone-backend` draft (45126269…); main's `zella_emergency_ack.sql` makes b09662f7… (the PR #277 pattern) |
| `zella_email_industry_updates`, `zella_email_safety_lines` | apply | need `sql/zella_admin_industries.sql` (branch `claude/industries-backend`), which is not on main |
| `zella_email_read_only` | apply | needs `sql/zella_billing_read_only.sql` (branch `claude/business-manage-backend`), which is not on main |
| `zella_email_texting_registration` | apply | needs the `claude/fix-texting-sender` version of `zella_admin_set_texting_registration`, not main's |
| `zella_industry_launch_gate` | security suite | `capabilities`, `presets_v2` and `store_orders` (`tests/security`) pass on production and fail with `INDUSTRY_NOT_LAUNCHED` after it (checked with this file alone): their fixtures create businesses in industries that are not launched. The tests or the fixtures need updating; which is the owner's decision |

**Result on `claude/pending-migration-conflicts` (5 Dec 2026, `--keep-going`): FAILED, 101 of 114 files apply**, run
twice and roll back exactly (with the 11 declared keeps), and apply again to the same state; no security test that
passes on production fails after the pending files (the same 10 fail on production's own state). Fixed there, each
with its own tests:

- `zella_business_email_send` and `zella_email_action_buttons`: rebuilt on production's `zella_prepare_email`
  (4e6e89a8…); `zella_live_switches` then also accepts the buttons' version (ee7dbc4c…), which now comes before it.
- The three pairs above: the second file accepts the first's version; `zella_texting_range_guard` and
  `zella_extra_number_capacity` apply after them.
- `zella_email_emergency_ack`: guards main's reviewed `zella_emergency_ack_check` (b09662f7…), not the first draft
  (45126269…); the draft's difference was not intended (PRs #180 and #181 review fixes).
- `zella_industry_launch_gate`: the three security tests' fixtures launch the industries their businesses use (where
  the gate's column exists), and each test also checks that a business in an industry that is not launched is
  refused (`INDUSTRY_NOT_LAUNCHED`). `call_privacy`, `caller_and_courtesy` and `record_files` also stop at
  `INDUSTRY_NOT_LAUNCHED` after the gate, but they already fail on production's own state.

- `zella_email_switch_on_cutoff` (owner decision **D-110**, 5 Dec 2026): it now makes two exact edits to
  `zella_claim_platform_emails`, on production's claim (37785b05…, giving f05db377…, the same as before) or on
  `zella_email_emergency_ack`'s (7d8b8b82…, giving 88d2e239…). The emergency file's withdrawal runs first, so an
  emergency email (M6) queued while email was off whose call was acknowledged afterwards ends withdrawn ("the
  emergency call was acknowledged") once email is switched on: never sent as a stale alert, never a dry run. Every
  other email queued before the switch still finishes as a dry run. Checked in `tests/waiting_emails/run.sh`.

Still failing (13), each waiting for its own pull request:

| File | Cause |
|---|---|
| `zella_contact_window` and 8 that need it: `zella_business_clock`, `zella_ai_dates`, `zella_calendar_all_day`, `zella_overnight_hours`, `zella_owner_dates`, `zella_date_cosmetics`, `zella_american_dates`, `zella_money_dates` | `zella_contact_window` is rebuilt on `zella_live_switches` in pull request #237, not merged |
| `zella_email_industry_updates`, `zella_email_safety_lines` | need `sql/zella_admin_industries.sql` (claude/industries-backend), not on main |
| `zella_email_read_only` | needs `sql/zella_billing_read_only.sql` (claude/business-manage-backend), not on main |
| `zella_email_texting_registration` | fixed in pull request #277, not merged |

The security suite (`tests/security/run.sh`) is written for `sql/baseline` plus its own `MIGRATIONS` list, not for
production as `sql/MANIFEST` rebuilds it, and 10 of its tests already fail on production's own state with no pending
file applied: `appointment_records`, `call_privacy`, `callback_scheduling`, `caller_and_courtesy`, `invitations`,
`lifecycle`, `mfa`, `platform_alerts`, `platform_roles`, `record_files`. The rehearsal lists them every run and fails only
on a test that passes on production and fails after the pending files. `callback_scheduling` passes after them.
