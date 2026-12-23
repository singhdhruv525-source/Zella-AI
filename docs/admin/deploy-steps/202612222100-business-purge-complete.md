# Deleting a business removes all of its data (22 Dec 2026)

Needs the owner's approval (NN-4). It deletes nothing by itself, and the purge switch (`retention_purge_enabled`) stays off.

1. Apply `sql/zella_business_purge_complete.sql` at read committed (it refuses otherwise, and refuses a database with a
   business table nobody listed: PURGE_LIST_INCOMPLETE, with its name).
2. Check: `select * from public.zella_business_purge_unlisted();` answers no rows, and the md5 of
   `zella_business_purge_execute` is `f3271b6986d71af939e0ae0c532e0e07`, `zella_business_deletion_purge_due` `24ea93376c5257363951dd24ffe27c2d`,
   `zella_delete_draft_business` `115b05eb7105a5f3525e3ae1b894cf00`.
3. Then deploy `owner-provision-business` (a deleted draft's logo, and the words for the new refusals). Either order works;
   until it is deployed a deleted draft's logo stays in storage, as today.

**Before turning `retention_purge_enabled` on:** #700 (the files of ended exports) must be applied and on, and the owner's
open questions in `docs/memory.d/2026-12-22-business-purge-complete.md` answered.
**Decided (D-364, owner, 23 Dec 2026):** the emails in `billing_email_intents` that are not about money are deleted with
the business; those about money (A to I, P2, M1, U1 to U4) still stop a purge, as every billing record does. How long
billing records are kept after a deletion is still open. A new kind of email must be placed in `zella_business_purge_email_codes()`.
A purge waits for its next run while a worker has something of the business at a provider: an account email (`EMAIL_BEING_SENT`), a
text, customer email, call, social or review reply, calendar entry, receptionist or texting set up (`WORK_IN_PROGRESS`, at most 45
minutes; a call being looked up at Vapi, at most a day), a number being bought (`NUMBER_BEING_BOUGHT`, until it is settled),
or an email domain still to be removed at Resend (`EMAIL_DOMAIN_BEING_REMOVED`, at most a week). A new queue must be placed in
`zella_business_purge_sending()` or, with its reason, in `tests/business_purge_complete/claimed_tables.txt`.
**A later file that adds a table with a business's data** must link it (on delete cascade) or add it to
`zella_business_purge_rules()`; until then a purge refuses.

**Phone number orders:** none is asked for, approved, placed or sent again for a business being deleted (`BUSINESS_BEING_DELETED`) or
closed (`BUSINESS_CLOSED`). One still waiting when the business is deleted becomes `cancelled`, with the reason, and is kept.
**Alerts a person must settle** (they stay after the business is gone, ids only, and nothing is deleted at a provider by itself):
`business_email_domain_removal_failed` (remove the domain in Resend) and `assistant_copy_unconfirmed` (look for a receptionist whose
saving at Vapi never got an answer, by the `zella_create_key` the alert gives, and remove it) and `call_copy_unconfirmed` (the same for a
call, by its name, which is our id).

Rollback: `sql/rollback/zella_business_purge_complete_rollback.sql` (exact; refused while the switch is on).
