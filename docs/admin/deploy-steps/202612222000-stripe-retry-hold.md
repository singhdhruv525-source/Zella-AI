# Stripe commands with no clear answer (22 Dec 2026): deploy steps

Built, not applied: `sql/zella_stripe_retry_hold.sql` (rollback `sql/rollback/zella_stripe_retry_hold_rollback.sql`; order
`docs/admin/deploy-order.d/202612222000-zella_stripe_retry_hold.txt`, after `zella_stripe_cancel_with_schedule`). Each step needs the
owner's approval of that step (NN-4). It switches nothing on and sends nothing.

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file** in one go, right after
   `sql/zella_stripe_cancel_with_schedule.sql` (it refuses without it).
2. **Deploy the Edge Functions** that carry the Stripe client (`billing-api`, `billing-webhook`, `billing-worker`),
   after the file: the new worker holds sooner, and only the file makes that hold safe.
3. **Check after applying** (read only): `select count(*) from public.zella_function_archive where migration = 'zella_stripe_retry_hold'`
   answers 3.
4. **Rollback** (only if needed), before the cancel file's: brings the three functions back exactly.
