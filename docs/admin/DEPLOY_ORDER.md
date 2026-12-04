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

## Rollback

In reverse order: redeploy the previous web build, then the previous edge function, then run each migration's file in
`sql/rollback/` (newest first). The identity rollback refuses while an owner has changed an industry's colors
(`ROLLBACK_WOULD_LOSE_EDITS`).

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
