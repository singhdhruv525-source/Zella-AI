# Plans and offers in the UI Kit (20 Dec 2026)

- The owner approved the mock-up and chose: one combined page "Plans and offers" (both `/plans` and `/offers` open it,
  `oneScreen` in `web/src/navigation/adminSections.js` hides the row of links); the old shared plans section is gone
  (plans come only from the published price list); approvals in their own tab with a count; offers in three tabs
  (Offers, Automation with monitoring folded in, Reports).
- "Every discount need approval" (owner, 20 Dec 2026): production had two rules that disagreed.
  `billing_discount_policy.approval_above_bp` was 0, so every plan discount already waited, but offers skipped approval
  under the `approval_thresholds` offer rule (30% off, $100 off, 200 uses). `sql/zella_offer_approval_always.sql`
  (built, not applied) makes every offer wait and makes that rule fixed (`RULE_FIXED`).
- Built in `web/src/admin/plansKit/`. An opened offer still uses today's `OfferTop`, `OfferDetail` and `OfferEditor`,
  and the price list draft still uses `PriceDraft`: follow up, rebuild them in the kit. `PlansPage.jsx` and
  `admin/PriceList.jsx` were removed; `OffersPage.jsx` now holds only the offer detail and editor.
- Lesson: the source-reading tests of the old pages encoded real review fixes (newest read wins, a draft survives a
  tab change, focus returns to the card, reports keep only the newest answer). They were moved to the new files and
  the new page was changed to meet them, not dropped.
