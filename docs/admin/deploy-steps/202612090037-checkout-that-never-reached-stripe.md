## Checkout that never reached Stripe (owner decision D-121, 5 Dec 2026)

**Done, 8 Dec 2026 (owner's approval, card 12; migration log 20261208192223).** `sql/zella_checkout_never_sent.sql` is applied (five functions, `billing_checkout_holds`). Checked read only afterwards; every value is in `docs/archive/admin/handoff/deploy-8dec/evidence/deploy-log.md`. **What an operator does now: nothing.** The steps below are kept as the record of the apply, not as instructions: their pre-checks describe production before it. A rollback needs the owner's approval.

1. `sql/zella_checkout_never_sent.sql` (needs only `billing_checkouts` and `billing_outbox`, both applied). It adds two
   server-only functions plus the hold and unhold pair, and the server-only table `billing_checkout_holds`; it changes
   no existing function; it runs only at read committed and takes the billing chain lock
   (`zella_billing_chain`), so it never overlaps a step of the billing chain above. It builds one unique index on
   `billing_checkouts (business_id, id)` for the holds' composite key; that blocks checkout writes while it builds (the
   table is small), so apply it outside a burst of checkouts. The index is marked as this file's; when the same index
   is already there (made before), it is used as it is, left unmarked and kept by the rollback.
2. Deploy `billing-api` and the billing worker (`billing-worker`, which runs `_shared/billingWorker.ts`). Either order
   is safe: before step 1 their calls to the new functions fail softly and nothing is released.

Rollback: billing-api and the billing worker first, then `sql/rollback/zella_checkout_never_sent_rollback.sql` (drops
the five functions, the holds table and the index if this file made it; every checkout, command and audit row stays as
it is).
