# 15 Dec 2026: Plan and pricing, step 2, rebuilt from the kit (owner: "yes i apprrove the plan and pricing mockups")

- **Built on `claude/setup-step2-plan` (from `claude/setup-step7-automations`), not applied, not deployed:** the plan
  choice from the kit's Pricing Table 4 (`plan/PlanCards.jsx`), the summary, options and Custom form on the kit's Card,
  Button, Switch and Checkbox, the notices on the kit's Alert, and **What it sets for the next steps**
  (`plan/nextSteps.js`, from `sql/zella_plan_step_next_steps.sql`, read only, with its rollback and
  `tests/plan_step_next_steps/run.sh`). The same parts show on the business's Billing tab.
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
