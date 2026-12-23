# 15 Dec 2026: Plan and pricing, step 2, rebuilt from the kit (owner: "yes i apprrove the plan and pricing mockups")

- **Built on `claude/setup-step2-plan` (from `claude/setup-step7-automations`), not applied, not deployed:** the plan
  choice from the kit's Pricing Table 4 (`plan/PlanCards.jsx`), the summary, options and Custom form on the kit's Card,
  Button, Switch and Checkbox, the notices on the kit's Alert, and **What it sets for the next steps**
  (`plan/nextSteps.js`, from `sql/zella_plan_step_next_steps.sql`, read only, with its rollback and
  `tests/plan_step_next_steps/run.sh`). On the business's Billing tab, Change plan opens this step for a business
  without a Stripe subscription; a Stripe managed business changes plan in its own dialog (`PlanChangeDialog`: plan,
  price and minutes), which doesn't show the next step rows (CodeAnt on #848).
- **Kept on purpose:** every word, refusal and save the step had (the tests that pin them still pass). The owner's
  billing words of 4 Dec 2026 win over the mock-up's: "$239/month" beside a price, not "$239 a month".
- **Changed tests, with the owner's approved design as the reason:** the narrow screen's card track (swipe with
  Previous and Next) is replaced by one column of plans; two tests now read the kit's Alert and outline button instead
  of the old classes.
- **Lesson:** the wizard's phone rule (44px on every button) also stretched the kit's radio; it is exempt like the
  switch and checkbox, and the billing tabs grow to the tap size instead.
- **Open:** two way AI texting isn't in the price list yet, so the plan step doesn't show it; the texting session
  owns its price list entry. Kit motion (Counter for prices, Shimmer while loading) was offered, not yet asked for.
- **CodeAnt on #848 (16 Dec 2026):** the plan's automations row now gives another industry's pack at the price list's
  price beside the business's own ("another industry's pack $19/month" on Core and Nova); the next steps are read again
  whenever the price list shown changes and are shown only when they come from that same price list (`nextRowsFor`);
  Custom shows no price list row there (its terms are set on the form and approved), it says the later steps follow them;
  the kit's switch and link button have a 44px touch area in the wizard and on the plan step (`components.css`); the
  Apex test fixture has Apex's own 6,000 automation runs, and a test checks the plan list is one column below 760px.
  Local web tests (failing first for the rows, the read and the touch area).
- **CodeAnt on #848 (16 Dec 2026, later review):** the read gives each extra's most a business may add
  (`max_quantity`: Core adds up to 2 more numbers) and says when automation runs are unlimited
  (`automation_runs_unlimited`), and the rows say both ("More numbers: $15/month each, up to 2 more.", "Unlimited
  runs."). The Billing tab sentence above now says what a Stripe managed business sees. md5 then
  `200b6d5f06a98d201708e50e100518ca` (since replaced; the file's own guard holds the current md5, see below). Isolated database (`tests/plan_step_next_steps/run.sh`: 3 new checks failed
  before the fix), local web tests (2 new, failed before the fix).

- **CodeAnt on #848 (20 Dec 2026):** the read listed only packs with a row for the plan (an inner join), so the page
  could say "Every industry pack" from the packs that had rows. Now a left join lists every pack, with no inclusion
  when the plan has no row, and the page never counts that pack as included. The version check of the rows also needs a
  version on both sides now. Current md5 `a6547973f8cb40b29a2d2c469a2a6e77` (the users_unlimited change of 20 Dec made
  `717ecce4b26f3d6dff6d72f22e7afd83`). Isolated database (`tests/plan_step_next_steps/run.sh`, the new check failed
  first), local web tests.
