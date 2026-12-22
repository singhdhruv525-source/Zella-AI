# Signup setting up after approval (`sql/zella_signup_provision.sql`, D-351)

Built, not applied. Needs the owner's approval before production (NN-4).

1. Apply after `zella_signup_drafts` (deploy order file 202612220100), in the order `node scripts/deploy_order.mjs` prints.
   Rehearse first: `tests/release_rehearsal/run.sh --keep-going`.
2. Check: `select count(*) from cron.job where jobname = 'zella_signup_provision_sweep'` is 1, and each function's md5 is
   the file's (the file checks this itself before it commits).
3. Nothing is switched on. The runner moves a job only for an approved signup whose payment is done; the number,
   receptionist and email steps wait for `number_orders_enabled`, `dedicated_receptionist_live` and `email_live`, each a
   separate owner decision (NN-3).
4. Rollback: `sql/rollback/zella_signup_provision_rollback.sql` (removes the cron job, the functions and the two columns;
   the jobs stay).
