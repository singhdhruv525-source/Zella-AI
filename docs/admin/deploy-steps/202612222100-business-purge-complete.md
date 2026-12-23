# Deleting a business removes all of its data (22 Dec 2026)

Needs the owner's approval (NN-4). It deletes nothing by itself, and the purge switch (`retention_purge_enabled`) stays off.

1. Apply `sql/zella_business_purge_complete.sql` at read committed (it refuses otherwise, and refuses a database with a
   business table nobody listed: PURGE_LIST_INCOMPLETE, with its name).
2. Check: `select * from public.zella_business_purge_unlisted();` answers no rows, and the md5 of
   `zella_business_purge_execute` is `f3271b6986d71af939e0ae0c532e0e07`, `zella_business_deletion_purge_due` `ce0b5c27d155967f81d69f8e89d9cb47`,
   `zella_delete_draft_business` `115b05eb7105a5f3525e3ae1b894cf00`.
3. Then deploy `owner-provision-business` (a deleted draft's logo, and the words for the new refusals). Either order works;
   until it is deployed a deleted draft's logo stays in storage, as today.

**Before turning `retention_purge_enabled` on:** #700 (the files of ended exports) must be applied and on, and the owner's
open questions in `docs/memory.d/2026-12-22-business-purge-complete.md` answered.
**Proposed, awaiting the owner (not decided):** the emails in `billing_email_intents` that are not about money are deleted with
the business; those about money (A to I, P2, M1, U1 to U4) still stop a purge, as every billing record does. Whether A to I should
stop one at all is the owner's open question. A new kind of email must be placed in `zella_business_purge_email_codes()`.
A purge waits for its next run while the provider has one of the business's emails (`EMAIL_BEING_SENT`).
**A later file that adds a table with a business's data** must link it (on delete cascade) or add it to
`zella_business_purge_rules()`; until then a purge refuses.

Rollback: `sql/rollback/zella_business_purge_complete_rollback.sql` (exact; refused while the switch is on).
