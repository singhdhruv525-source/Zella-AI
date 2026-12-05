## What this is

**Plans and offers, built from the owner-approved mock-up** (https://claude.ai/artifact/6Q5dRcnae1avJKrVqcMwsC, version 3), on top of the price list PR (#173). It includes the plans and offers backend (`claude/plans-offers-backend`) and the add ons backend (`claude/business-addons-backend`). The owner decisions are in `docs/admin/OWNER_DECISIONS.md`: P, O1 to O7, R1 to R4, A to D and AD1 to AD4.

## Screens

- **Plans home:**
  - "Waiting for you": approvals one at a time, with Approve and Decline only where the server allows (SECOND_PERSON_REQUIRED in words);
  - four big numbers;
  - plan cards in their own tints;
  - "How discounts work";
  - the plan detail rail;
  - the owner's Approvers area.
- **Edit price list (owner only):** a draft that saves as you type, review, the two publish choices with the version typed again, history and restore.
- **Offers:**
  - Running now, Coming up and Ended (folded);
  - value cards with a claims bar;
  - one action per state;
  - New offer with blank amounts and a typed or generated code, checked, then review;
  - Copy by click, falling back to selecting the text;
  - turn one code off; who used it.
  - Six screens that claimed a discount was applied are reworded.
- **Add ons step** (`web/src/wizard/AddonsStep.jsx`): it shows the server's live quote and notices, with a number picker for extra numbers (hidden without telephony.manage). There's also an Add ons card on the business page's Billing tab.
- **Fix:** success pills are green again across the admin (a CSS override bug).

## Tests

- **Web:** 692 of 692 node tests, including 48 new. Lint passes with 274 warnings, the same as before; check-dashes 0; the build passes.
- **Edge:** 267 of 267.
- **Browser:** 251 of 251 checks at 1440, 768 and 375 px, with every save refused (403).
- **Backend suites:** plans and offers 239 checks, add ons 99.

## Known gaps

- **Not wired yet:** the Add ons step isn't wired into the setup wizard on this branch, because the redesigned wizard is #167. It's wired when the stack merges (`addons` after `plan` in WIZARD_STEPS). Its screenshots come from a test page.
- **Differs from the mock-up:** the Plans page keeps an Overview, Businesses and Price list tab row, and the plan detail shows no monthly revenue figure (no read provides it yet).
- **Approvers:** `admins_list` doesn't return who is an approver yet, so it shows "Not shown by this server".
- **Two approver flags:** R1 approvers must be unified with `can_approve` from #176 when merging.
- **Stripe:** charges still use the full list price; only previews carry discounts.

## Production

Nothing was applied, deployed or sent to Stripe. The apply order is in `docs/admin/DEPLOY_ORDER.md`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
