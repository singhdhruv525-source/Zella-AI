# 14 Dec 2026: number orders per business are built, not applied

- **Built on `claude/number-orders-per-business` (PR #832, based on `claude/setup-step3`), not applied, not deployed:**
  `sql/zella_number_orders_per_business.sql` and its rollback; `provider_overview` takes an optional business and the
  setup panel passes its own; the panel follows the business's newest main purchase; deploy steps
  `docs/admin/deploy-steps/202612142130-number-orders-per-business.md`.
- **Owner decisions (14 Dec 2026):** "They can have two number if they purchase": one open main number order per
  business, extra (add-on) and location numbers alongside it. "Our pricing plans includes that": a number is ordered
  only within the plan plus add-ons, checked when asked, approved and before buying.
- **Lesson:** a list of the newest rows of every business is not a list of one business's rows. The setup panel read
  the 50 newest orders of all businesses, so a business's open purchase dropped out once 50 newer orders existed
  elsewhere. And a limit checked only when a number becomes active is checked after the money is spent: check it before
  buying too.
- **Resolved:** the earlier open question (which purchases the one open order rule covers) is answered by
  `number_orders.purpose`: only main ones.
- **Resolved (CodeAnt on #832):** a completed purchase whose number isn't in Zella Voice yet counts against the
  allowance until it is (or the number is released), and requests, approvals and placings take the same per business
  capacity lock as a number made active.
- **Open:** any admin purchase through the Numbers page is classified main (the edge sends no purpose). A completed
  purchase whose number is removed again without a release record would count until someone settles it (refused, never
  bought: it fails safe).
