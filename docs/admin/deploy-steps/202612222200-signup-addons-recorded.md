# Add-ons paid for at sign-up (22 Dec 2026): deploy steps

Built, not applied: `sql/zella_signup_addons_recorded.sql` (rollback `sql/rollback/zella_signup_addons_recorded_rollback.sql`; order
`docs/admin/deploy-order.d/202612222200-zella_signup_addons_recorded.txt`, after `zella_stripe_retry_hold`). Each step needs the owner's approval of that step
(NN-4). It switches nothing on and sends nothing.

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file** in one go (it refuses without
   `sql/zella_stripe_retry_hold.sql`).
2. **Deploy** `owner-provision-business` and the web app (two refusals in words).
3. **Check after applying** (read only): `select count(*) from public.zella_function_archive where migration = 'zella_signup_addons_recorded'`
   answers 10, and `select count(*) from public.billing_checkout_plan_addons x join public.billing_checkouts c on c.id = x.checkout_id where c.status = 'paid'`
   answers 0. If it doesn't, a sign-up was paid before the file: tell the owner, its add-ons aren't recorded.
4. **Rollback** (only if needed), before the retry file's. It refuses (`ROLLBACK_IN_USE`) once an add-on is recorded.
