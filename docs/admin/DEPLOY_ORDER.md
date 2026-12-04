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

## Texting sender (owner decisions D1 and D8, separate from the steps above)

Four migrations, each its own approval (`NN-4`), in this order: `sql/zella_texting_registration.sql`,
`sql/zella_texting_sender.sql`, `sql/zella_texting_range_guard.sql`, `sql/zella_texting_inbound.sql`. Each refuses to
run before the one it needs (`VERSION_MISMATCH`). Before step 2, record the registration of every business that may
text (`zella_admin_set_texting_registration`): from step 2 on, a business without an own active number and an
approved registration has its customer texts skipped with the reason. Rollback newest first; the rollbacks refuse out
of order. Details: `docs/admin/TEXTING_SENDER.md`.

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
   switched off "pass calls to a person" (owner, 4 Dec 2026): it is recorded and alerted, and nobody is connected.
   Verify: `select public.zella_emergencies_always_on();` returns true, and
   `select public.zella_tool_refusal(id, 'report_emergency') from public.businesses limit 5;` returns only nulls.
3. Rollback, if needed: `sql/rollback/zella_tool_policy_shared_rollback.sql`. It drops `zella_emergencies_always_on`,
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
