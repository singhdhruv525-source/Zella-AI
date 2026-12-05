## What this is

**The Zella Voice price list v11 and add-ons v3,** built in as configuration. The plans are Core, Nova and Apex, plus Custom (Enterprise), priced per business. Base and Pro are retired.

Stacked on the Plans and offers PR (`claude/admin-plans-page`). The decisions are in `docs/admin/OWNER_DECISIONS.md`, "Pricing (2 Dec 2026)": P1 to P6, and the lead's calls L1 to L6.

The owner's price documents stay outside the repository. Internal costs, margins and vendor rates aren't in this PR.

## Backend (`sql/zella_pricing_v11.sql`, built, not applied)

- **Tiers:** plans save as core, nova, apex or custom; old base and pro rows keep working until a later contract step (`docs/admin/PRICING_BUILD.md` §2). No data is deleted.
- **Catalog**, in integer cents and USD, with a page reference on each row:
  - 4 plans with every price and limit. Apex is $1,099 a month ($10,990 a year) with 1,750 minutes (P5).
  - 6 automation add-ons, 22 service add-ons, 12 usage packs and overage. Email overage is stored in thousandths of a cent (L5).
  - The 44 automations, with per-plan inclusion (P1).
- **No in-place edits:** catalog rows can't be edited. A price change is a new version the owner publishes, with an audit row.
- **Pack prices:** the existing pack grant now uses the v11 pack prices; 7 of 11 change.
- **Discount (P3):** an admin with billing.manage and two-step sign-in enters 0 to 100%.
  - It applies to the plan fee only, rounded to whole cents, half up.
  - It's stored with who entered it, with an audit row holding the before and after values.
- **Edge actions:** `pricing_catalog`, `business_plan_pricing` and `plan_discount_save`; `plans_page` accepts the new tiers.
- **Rollback:** it restores everything exactly, and refuses while any business is on a new tier or has a discount.

## Screens

- **Tiers:** `web/src/lib/tiers.js` is the one tier list. Base and Pro are gone from every screen; a saved old tier still shows its name.
- **"Price list" tab** on Plans, read only:
  - the four plans;
  - every limit, with unenforced ones marked "Not built yet" and unstated ones "Not stated", never 0;
  - add-ons in four groups;
  - the 44 automations by pack.
- **Setup plan step:** "Discount on the plan fee" shows the server's fee before, the discount, the fee after, the unchanged setup fee and who entered it.
- **Fixes:** the plan step has one primary button, and the free trial switch is 44 px on phones.

## Tests

- **Database:** `tests/pricing_v11/run.sh` 72 of 72. It covers:
  - every price and limit, plan by plan;
  - the discount at 0, 10, 33 and 100%, half-up rounding, and the setup fee never changing;
  - audit rows;
  - wrong roles and other businesses;
  - old tiers;
  - the exact rollback.
- **Edge:** deno 250 of 250; `check.sh` 20 of 20.
- **Web:** 611 of 611. Lint passes; three audit labels were added by the lead. The build passes.
- **Browser:** 62 of 62 checks, with every save refused (403).

## Owner decisions needed

- **Costs and margins** in the setup plan step: keep them for the owner only, or remove them?
- **Price checking:** should Core, Nova and Apex prices be required to match the price list, so only the discount lowers them? Today the plan step's names are "labels only" and any price can be typed.
- **Rollover doesn't match the price list:** the system rolls over minutes on monthly plans too, and not texts or emails. The price list says yearly only, for all three.
- **Not enforced yet** (`PRICING_BUILD.md` §5):
  - texts per day;
  - automation runs;
  - CRM contacts;
  - custom fields;
  - knowledge size;
  - monthly pack limits;
  - calls at the same time (a per-business setting, not per plan);
  - the 10-minute limit (one platform setting).
- **Not connected yet:** the discount isn't taken off Stripe charges, and it doesn't count toward offers' "one discount a year".
- **Merges:** `billing_state` gains the discount once #169 merges, and `zella_admin_businesses_page` (#164) still filters only base and pro.

## Production

Nothing was applied, deployed or sent to Stripe.

## Rollback

Revert this PR. `sql/rollback/zella_pricing_v11_rollback.sql` restores everything exactly.

## Update: Price list redesign and the owner's rollover rule

- **Price list redesigned in the house design** after the owner rejected the first version, with the UX and dashboard design reviews folded in:
  - plan chips (Core, Nova, Apex, Custom, All plans);
  - a section rail like the business page (Summary, Limits, Automation add ons, Service add ons, Usage packs, Overage, Automation packs);
  - one plan at a time, with All plans comparing one section at a time (sticky header and row names on phones);
  - the "Not built yet" limits folded into a closed group;
  - one source per pack price;
  - "Price list v11" in the head, with Updated and Refresh;
  - popular add ons tagged.
- **Rollover (owner decision P7, final):** minutes only, on monthly and yearly plans, up to 20% of the plan's included minutes (Core 40, Nova 120, Apex 350). It's used first and lasts one month. Texts and emails never roll over.
  - The existing behavior already matched, except a downgrade kept the higher cap. `sql/zella_rollover_minutes_cap.sql` fixes that (built, not applied); `tests/rollover_minutes/run.sh` 23 of 23.
  - The catalog has minute rollover caps only.
- **Spend cap note (P8):** "Each business can change its own."
- **Checks after the merge:** web all pass, lint ok, deno 250 of 250, browser 105 of 105, `tests/pricing_v11` 72 of 72.
- **Packs (owner decision P9, settling D-42):** minute packs last 90 days from purchase and never carry over. Only the plan's own minutes roll over.
  - `sql/zella_pack_90_days.sql` (built, not applied) changes 7 functions and is applied after `zella_rollover_minutes_cap.sql`. Packs granted before it keep their old end, so no past balance changes.
  - `tests/pack_90_days/run.sh` 23 of 23.
  - **Edge case to fix next:** if no usage month is opened for a business during a pack's 90 days, the unused pack is lost early, the same way rollover is.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
