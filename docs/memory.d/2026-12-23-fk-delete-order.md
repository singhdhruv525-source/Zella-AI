# 23 Dec 2026: deletes that failed depending on key numbers (built, not applied)

- **The fault:** 120 links have two foreign keys to the same parent: one clears or removes the row, the same-business one (`TEN-5`) only checked.
  Postgres fires them by trigger name, which ends in an object number as text (`100001` before `99999`). With the check first, the delete fails (23503).
- **Production, read only, 23 Dec 2026:** 2 links in the wrong order, `business_assistants.desired_version_id` and `synced_version_id`. A restore or a
  move to a new major version gives new numbers, so any of the 120 could follow.
- **Decision:** `sql/zella_fk_delete_order.sql` gives the second key the first one's delete rule. Making the check deferrable was rejected: only
  "initially deferred" would help, and that would also move the refusal of another business's row to the end of the transaction. One key instead of
  two was rejected: a row with no `business_id` would lose its check, and the app's embeds can name the first key.
- **Rule for new links:** a second same-business key takes the first one's delete rule: `on delete cascade`, or `on delete set null (column)`. Never
  `set null` alone, which would clear `business_id` too. `tests/fk_delete_order/depends.sql` finds the ones that don't.
- **The purge of a business worked in both orders:** it removes every row of the business before any check fires.
