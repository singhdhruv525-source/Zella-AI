# 14 Dec 2026: the number order list for one business is built, not applied

- **Built on `claude/number-orders-per-business` (based on `claude/setup-step3`), not applied, not deployed:**
  `sql/zella_number_orders_per_business.sql` and its rollback; `provider_overview` takes an optional business and the
  setup panel (`web/src/wizard/NumberOrderPanel.jsx`) passes its own; deploy steps
  `docs/admin/deploy-steps/202612142100-number-orders-per-business.md`.
- **Lesson:** a list of the newest rows of every business is not a list of one business's rows. The setup panel read
  the 50 newest orders of all businesses, so a business's open purchase dropped out once 50 newer orders existed
  elsewhere, and the panel offered to ask again.
- **Open (owner decision needed):** refusing a second open purchase for the same business in
  `zella_number_order_request` (the owner's part c, code `BUSINESS_ORDER_OPEN`) is not built. Two applied features ask
  for more than one open purchase for one business through that function: the extra phone number add on
  (`zella_addons_request_numbers`, one order per extra number, `sql/zella_business_addons.sql`) and each location's own
  number (`zella_location_number_order`, `sql/zella_location_numbers.sql`). A refusal for every purchase would break
  both; which purchases it covers is the owner's choice.
