# The renewal checkout, server side, part 2 (D-217, D-218; 20 Dec 2026)

Needs the owner's approval (NN-4). Applying it charges nobody: the CRM screen that calls billing-api's renewal actions
comes with the CRM rebuild.

1. Apply `sql/zella_renewal_checkout.sql` (202612202340) first, then `sql/zella_renewal_checkout_part2.sql` at read
   committed.
2. Deploy billing-api (its renewal_checkout, renewal_checkout_start and renewal_checkout_status actions).
3. Check: `select active from cron.job where jobname = 'zella_renewal_link';` is false: the file always leaves its own job off, also when it runs again over a job that was switched on, and refuses (`JOB_NAME_TAKEN`, nothing applied) when a job of that name runs something else.
4. Switching the job on is its own owner approval, at the same time as the renewal stop (still held with `skip:` until the
   CRM screen exists).

Rollback: `sql/rollback/zella_renewal_checkout_part2_rollback.sql` (exact; removes only its own job).
