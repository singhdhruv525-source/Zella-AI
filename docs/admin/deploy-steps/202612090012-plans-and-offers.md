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
9a. `sql/zella_plan_step_guard.sql` (the plan step; owner approval of the design and owner decisions of 4 Dec 2026;
    needs 9). It supersedes `sql/zella_stripe_plan_guard.sql`, which is never applied: that file and step 6 refuse each
    other in either order (`VERSION_MISMATCH`). It adds the Stripe refusal (`STRIPE_PLAN_MANAGED`) to the save and to
    Custom approval, the plan step's read (`stripe_managed`, `read_only_reason`, `options`, `custom_request`, version
    ids), trials by an approver only (`TRIAL_OWNER_ONLY`), every plan-fee discount approved (threshold 0), costs and
    profit for the Zella Voice owner and the partner only (D-72; the owner only until `sql/zella_platform_approvers.sql`
    is applied), and Custom below the minimum only with a written reason (`CUSTOM_REASON_REQUIRED`). If
    `sql/zella_stripe_plan_guard.sql` was ever applied, run its rollback before step 6. It and its rollback run only at
    read committed (`ISOLATION_REQUIRED`) and take the billing chain lock
    (`pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0))`) first, so an apply and a rollback that overlap
    run one after the other.
    Before applying (read only): run `tests/plan_step_guard/pre_apply_check.sql`. It lists each waiting Custom request
    that lacks what 9a requires (the business's size and "Why Custom"), with what it lacks, and changes nothing. After
    9a such a request can't be approved as it is. For each one, the owner decides before 9a: approve or decline it now,
    or decline it with a note asking for the request to be sent again with the size and the reason. Apply 9a only when
    the check returns no rows. A missing below-minimum reason alone is not listed: from 9a the approver can write it
    while approving. The check is a snapshot: from the check until 9a commits, no new Custom request is sent (tell the
    billing admins; a request sent in between needs the same decision), and the check is run again right before 9a.
    Known issue (owner decision D-121, 5 Dec 2026): a Stripe Checkout that billing-api refused before reaching Stripe
    (a consent mismatch, an interrupted request) stays "preparing" and holds the plan (`CHECKOUT_IN_PROGRESS`) until the
    owner starts a checkout again. The fix is its own billing PR ("Checkout that never reached Stripe no longer locks
    the plan"): billing-api marks such a checkout failed, and old "preparing" rows that never reached Stripe are cleared.
10. Deploy `owner-provision-business` (the new actions answer `{ "available": false }` or `NOT_INSTALLED` until their
    file is applied, so it may also go before step 1).
11. Deploy the web app (the plan step reads step 9a's answer; without it the step is read only).

Before step 6, check that the web app's plan step sends only `core`, `nova`, `apex` or `custom` (step 6 retires `base`
and `pro` for new plan versions) and reads `result: "pending_approval"` for Custom.

Right after step 5 (it installs `approver_grant`), and before anyone enters a setup discount (from step 9a every
discount above 0% waits for an approver; before it, above 10%) or claims an
offer that needs approval, the owner grants `approvals.decide` to at least one other admin, or every request the owner
makes waits: nobody approves their own request (R1).

Rollback: the web app first, then newest first (9a, 9, 8, ...), each file's `sql/rollback/` script. Each refuses rather than lose a record (approval requests,
approver grants, Custom requests, catalog versions, price notices, a code turned off).
