



## Actionable comments

<details>
<summary><sub></sub> 24</summary>
<br>

<dl><dd>
<ol>
<li><a href="sql/zella_business_addons.sql#L688-L696">Validate the automation cap before and after scheduled changes.</a></li>
<li><a href="web/src/admin/BusinessAddons.jsx#L101-L101">Let admins add a new extra from the business page.</a></li>
<li><a href="sql/rollback/zella_business_addons_rollback.sql#L48-L50">Lock the add-on tables before checking for customer data.</a></li>
<li><a href="sql/zella_business_addons.sql#L468-L470">The add-on quote shows approved discounts as pending.</a></li>
<li><a href="sql/zella_business_addons.sql#L582-L584">A setup save can insert a <code>chosen</code> monthly add-on after the business goes live.</a></li>
<li><a href="sql/zella_plan_discount_rule.sql#L591-L592">Refuse to approve a setup discount after the business has paid a plan invoice.</a></li>
<li><a href="web/src/admin/OffersDesk.jsx#L141-L141">Keep the confirmation before submitting a draft.</a></li>
<li><a href="web/src/OffersPage.jsx#L295-L297">Preserve a dirty draft when the user changes tabs.</a></li>
<li><a href="web/src/OffersPage.jsx#L303-L304">Refresh the lower detail after a hero action.</a></li>
<li><a href="sql/zella_offer_payment_confirm.sql#L49-L51">Require an invoice reference before confirming a claim.</a></li>
<li><a href="sql/zella_discount_controls.sql#L71-L73">Check each owned function before replacing it.</a></li>
<li><a href="web/src/admin/OffersDesk.jsx#L99-L99">A disabled coupon code shows as on after the offer reopens.</a></li>
<li><a href="web/src/admin/plansHome.js#L172-L173">Use authoritative approver status for grant and revoke actions.</a></li>
<li><a href="web/src/admin/plansHome.js#L154-L154">Label yearly fees as yearly.</a></li>
<li><a href="sql/zella_plan_catalog_lock.sql#L194-L198">Use only validated unit costs in the estimate.</a></li>
<li><a href="sql/zella_plan_catalog_lock.sql#L368-L374">Recognize a committed save before evaluating it against a new catalog.</a></li>
<li><a href="web/src/admin/PlansHome.jsx#L74-L74">Let approvers reach requests after the first 25.</a></li>
<li><a href="sql/zella_plan_catalog_lock.sql#L281-L283">Take the business lock before locking the Custom request row.</a></li>
<li><a href="sql/rollback/zella_plan_catalog_lock_rollback.sql#L17-L23">Rollback can drop Custom requests or catalog versions saved during the rollback.</a></li>
<li><a href="web/src/admin/PlansHome.jsx#L72-L75">An approver without <code>billing.view</code> can lose the approval queue.</a></li>
<li><a href="sql/zella_pricing_versions.sql#L249-L249">Lock the version row before the draft save checks its status.</a></li>
<li><a href="web/src/admin/PriceDraft.jsx#L169-L169">Restore cannot complete while the editor holds an open draft.</a></li>
<li><a href="web/src/admin/PriceDraft.jsx#L97-L99">Publishing does not bind to the reviewed draft.</a></li>
<li><a href="web/src/admin/priceDraft.js#L102-L102">Blank saved prices keep their old value while the editor reports &quot;Saved in the draft.&quot;</a></li>
</ol>
</dd></dl>
</details>

<details>
<summary><sub></sub> 39</summary>
<br>

<dl><dd>
<ol>
<li><a href="sql/zella_business_addons.sql#L732-L732">Resolve the over-limit notice when a scheduled reduction is cancelled.</a></li>
<li><a href="docs/admin/ADDONS_BACKEND.md#L145-L147">Make the quote totals match the listed add-ons.</a></li>
<li><a href="tests/business_addons/run.sh#L28-L28">Fail the migration test if the fingerprint query fails.</a></li>
<li><a href="tests/business_addons/run.sh#L288-L292">Test that an owner cannot approve their own number order.</a></li>
<li><a href="web/src/admin/BusinessAddons.jsx#L73-L73">Show when the quoted discount still needs approval.</a></li>
<li><a href="web/src/admin/BusinessAddons.jsx#L45-L45">Let admins cancel a scheduled reduction.</a></li>
<li><a href="web/src/admin/BusinessAddons.jsx#L57-L57">Prevent edits from being discarded during a save.</a></li>
<li><a href="web/src/wizard/AddonsStep.jsx#L131-L131">Prevent edits while an add-on save is pending.</a></li>
<li><a href="web/src/wizard/NumberPicker.jsx#L19-L20">Treat a missing search result as unavailable.</a></li>
<li><a href="web/tests/addonsStep.test.mjs#L99-L99">Set an explicit time zone for the date assertions.</a></li>
<li><a href="tests/plan_discount_rule/run.sh#L68-L68">Remove the error fallback that makes the alert assertion always pass.</a></li>
<li><a href="sql/zella_plan_discount_rule.sql#L103-L158">Three new tables have no matching doc updates.</a></li>
<li><a href="tests/offer_payment_confirm/run.sh#L46-L55">Require the negative payment fixtures to insert successfully.</a></li>
<li><a href="web/src/OffersPage.jsx#L358-L358">Move focus when a keyboard user opens or closes an offer.</a></li>
<li><a href="web/src/admin/offersDesk.js#L124-L124">Do not declare a coupon code free after checking one offer window.</a></li>
<li><a href="web/src/admin/offersDesk.js#L175-L178">Keep historical discount evidence when payments are off.</a></li>
<li><a href="web/src/admin/OffersDesk.jsx#L228-L228">Reject an incomplete claims response instead of showing zero.</a></li>
<li><a href="web/src/OffersPage.jsx#L304-L304">Copy the offer's terms, not just its name.</a></li>
<li><a href="sql/zella_discount_controls.sql#L289-L294">The plan-change preview can carry an offer that excludes the target tier.</a></li>
<li><a href="web/src/admin/OffersDesk.jsx#L143-L149">Confirmation can run a different action after the offer status changes.</a></li>
<li><a href="tests/plans_offers_reads/run.sh#L89-L89">Require a nonempty problems array.</a></li>
<li><a href="web/src/admin/PlansHome.jsx#L164-L165">Refresh the queue after a decision or a stale-request refusal.</a></li>
<li><a href="tests/plans_offers_reads/run.sh#L107-L110">Check the page result before passing the scale test.</a></li>
<li><a href="tests/plan_catalog_lock/run.sh#L102-L102">Assert that the owner receives a numeric estimate.</a></li>
<li><a href="web/src/admin/PlansHome.jsx#L280-L280">Add pagination to the plan's Businesses tab.</a></li>
<li><a href="web/src/admin/PlansHome.jsx#L239-L239">Clear the confirmation reason when the selected admin changes.</a></li>
<li><a href="web/src/admin/PlansHome.jsx#L346-L347">Show an error if the business rows are missing.</a></li>
<li><a href="sql/zella_plan_catalog_lock.sql#L70-L70">The schema change does not update the generated schema reference or the required product and memory docs.</a></li>
<li><a href="sql/zella_plan_catalog_lock.sql#L405-L405">A pending Custom save is reported as a saved plan.</a></li>
<li><a href="sql/zella_plans_offers_reads.sql#L95-L95">Plans with a non-whole-cent minute rate show <code>overage</code> as differing right after save.</a></li>
<li><a href="docs/admin/DEPLOY_ORDER.md#L66-L67">Grant the approver permission after step 5.</a></li>
<li><a href="web/tests/priceDraft.test.mjs#L85-L85">Make the scheduled-date assertion independent of the host time zone.</a></li>
<li><a href="web/src/admin/PriceDraft.jsx#L47-L47">Preserve input entered while the draft opens.</a></li>
<li><a href="web/src/admin/priceDraft.js#L158-L158">Describe <code>move_all</code> as notice records, not completed moves.</a></li>
<li><a href="web/src/settings/AdminPanels.jsx#L362-L362">Saving a price edit erases the stored locations limit.</a></li>
<li><a href="web/src/OffersPage.jsx#L246-L246">Monitoring can open an offer while its list is unavailable.</a></li>
<li><a href="web/src/admin/plansHome.js#L71-L71">The approval message says a discount is in effect, but it is only pending.</a></li>
<li><div>The new Review step displays changes for a mutable draft, but Publish confirms only the version name. An autosave already in flight or a save in another owner session can change that same draft after review, and the server can publish it without requiring a new review. The resulting catalog governs new plans and, with move_all, can also produce price-change notices for existing businesses.</div></li>
<li><div>The new add-on integration uses saved quantity both as an entitlement increment and as the baseline for requesting numbers. Number orders can reject, cancel, or fail an order without changing that quantity. The same quantity then looks identical whether the order completed or terminated without a number. Re-saving the target cannot request a replacement through Add ons because there is no positive quantity change, so recovery requires intervention outside the add-on save.</div></li>
</ol>
</dd></dl>
</details>

---


- [ ]  Ask CodeRabbit to fix comments on this review




<h6>
<details>
<summary> Review info</summary>
<dl>
<dd>
<br>

<details>
<summary> Run configuration</summary>
<dl>
<dd>
<br>

- **Source mode**: Auto
- **Repository**: [singhdhruv525-source/Zella-AI](<https://github.com/singhdhruv525-source/Zella-AI>)
- **Branch**: [claude/plans-offers-ui](<https://github.com/singhdhruv525-source/Zella-AI/tree/claude%2Fplans-offers-ui>)
- **File**: [.coderabbit.yaml](<.coderabbit.yaml>)
- **Commit**: [2c88a4b](<https://github.com/singhdhruv525-source/Zella-AI/commit/2c88a4b53a249104be261bea68da0e76d16a03a5>)
- **Layers**: Repository YAML
- **Review profile**: ASSERTIVE
- **Plan**: Advanced
- **Run ID**: `c7616b44-fd49-4945-a1a9-d4e3d0500eeb`

</dd>
</dl>
</details>

<details>
<summary> Commits</summary>
<dl>
<dd>
<br>

Reviewing files that changed from the base of the PR and between 3bf569e995e8e34891fcd3bcafdc74ece114232f and 2c88a4b53a249104be261bea68da0e76d16a03a5.

</dd>
</dl>
</details>

<details>
<summary> Files selected for processing: 63</summary>
<dl>
<dd>
<br>

* `docs/ARCHITECTURE.md`
* `docs/SCHEMA_STATUS.md`
* `docs/admin/ADDONS_BACKEND.md`
* `docs/admin/DEPLOY_ORDER.md`
* `docs/admin/OFFERS_BACKEND_MAP.md`
* `docs/admin/PLANS_OFFERS_BACKEND.md`
* `docs/admin/PRICING_BUILD.md`
* `sql/rollback/zella_business_addons_rollback.sql`
* `sql/rollback/zella_discount_controls_rollback.sql`
* `sql/rollback/zella_offer_payment_confirm_rollback.sql`
* `sql/rollback/zella_plan_catalog_lock_rollback.sql`
* `sql/rollback/zella_plan_discount_rule_rollback.sql`
* `sql/rollback/zella_plans_offers_reads_rollback.sql`
* `sql/rollback/zella_pricing_versions_rollback.sql`
* `sql/zella_business_addons.sql`
* `sql/zella_discount_controls.sql`
* `sql/zella_offer_payment_confirm.sql`
* `sql/zella_plan_catalog_lock.sql`
* `sql/zella_plan_discount_rule.sql`
* `sql/zella_plans_offers_reads.sql`
* `sql/zella_pricing_versions.sql`
* `tests/business_addons/run.sh`
* `tests/discount_controls/run.sh`
* `tests/offer_payment_confirm/run.sh`
* `tests/plan_catalog_lock/run.sh`
* `tests/plan_discount_rule/run.sh`
* `tests/plans_offers_reads/run.sh`
* `tests/pricing_versions/run.sh`
* `web/src/BusinessOffers.jsx`
* `web/src/OffersPage.jsx`
* `web/src/PlansPage.jsx`
* `web/src/admin/BusinessAddons.jsx`
* `web/src/admin/OffersDesk.jsx`
* `web/src/admin/PlansHome.jsx`
* `web/src/admin/PriceDraft.jsx`
* `web/src/admin/offersDesk.js`
* `web/src/admin/plans.js`
* `web/src/admin/plansHome.js`
* `web/src/admin/plansOffers.css`
* `web/src/admin/priceDraft.js`
* `web/src/business/BillingTab.jsx`
* `web/src/business/OverviewCards.jsx`
* `web/src/onboarding/FinishScreens.jsx`
* `web/src/settings/AdminPanels.jsx`
* `web/src/settings/BillingPanels.jsx`
* `web/src/styles/components.css`
* `web/src/styles/tokens.css`
* `web/src/wizard/AddonsStep.jsx`
* `web/src/wizard/NumberPicker.jsx`
* `web/src/wizard/addonsRules.js`
* `web/src/wizard/api.js`
* `web/supabase/functions/_shared/catalog.json`
* `web/supabase/functions/owner-provision-business/addons_test.ts`
* `web/supabase/functions/owner-provision-business/discount_rules_test.ts`
* `web/supabase/functions/owner-provision-business/index.ts`
* `web/supabase/functions/owner-provision-business/platform.ts`
* `web/tests/addonsStep.test.mjs`
* `web/tests/locationsHidden.test.mjs`
* `web/tests/offersDesk.test.mjs`
* `web/tests/pillColors.test.mjs`
* `web/tests/plansDesk.test.mjs`
* `web/tests/plansHome.test.mjs`
* `web/tests/priceDraft.test.mjs`

</dd>
</dl>
</details>

<details>
<summary> Files with no reviewable changes: 3</summary>
<dl>
<dd>
<br>

* web/src/admin/plans.js
* web/src/onboarding/FinishScreens.jsx
* web/src/settings/BillingPanels.jsx

</dd>
</dl>
</details>

**Included review availability:** This review used your included allowance. 7 included reviews remain after this review. Your included PR review attempts over the past 7 days set your current allowance at 10 reviews per hour.

</dd>
</dl>
</details>
</h6>




