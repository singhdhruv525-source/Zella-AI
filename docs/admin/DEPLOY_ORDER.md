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

## Texting sender (owner decisions D1 and D8, separate from the steps above)

Four migrations, each its own approval (`NN-4`), in this order: `sql/zella_texting_registration.sql`,
`sql/zella_texting_sender.sql`, `sql/zella_texting_range_guard.sql`, `sql/zella_texting_inbound.sql`. Each refuses to
run before the one it needs (`VERSION_MISMATCH`). Before step 2, record the registration of every business that may
text (`zella_admin_set_texting_registration`): from step 2 on, a business without an own active number and an
approved registration has its customer texts skipped with the reason. Rollback newest first; the rollbacks refuse out
of order. Details: `docs/admin/TEXTING_SENDER.md`.
