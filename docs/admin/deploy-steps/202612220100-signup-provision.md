# Signup setting up after approval (`sql/zella_signup_provision.sql`, D-351)

Built, not applied. Needs the owner's approval before production (NN-4).

1. Apply after `zella_signup_drafts` (deploy order file 202612220100), in the order `node scripts/deploy_order.mjs` prints.
   Rehearse first: `tests/release_rehearsal/run.sh --keep-going`.
2. Check: `select count(*) from cron.job where jobname = 'zella_signup_provision_sweep'` is 1, and each function's md5 is
   the file's (the file checks this itself before it commits).
3. It replaces `zella_signup_teach_save` (production's version `8122306fe4de648ce172893902980554`, kept in
   `zella_function_archive`): the hours card is then confirmed only with real opening times. The file refuses
   (VERSION_MISMATCH) if production's version is different.
3a. It also replaces `zella_number_orders_list(uuid,integer,uuid)` (production's `7ad690bfbdf14f324c7ab877f1d4e060`,
   archived; D-356: it names "Zella Voice automatic approval" for automatic orders), and adds a trigger
   `zella_audit_system_actor` on `audit_logs` (it only adds a label to rows written inside an automatic signup job's own transaction; `user_id` is never touched).
4. Nothing is switched on. The runner moves a job only for an approved signup whose payment is done; the number,
   receptionist and email steps wait for `number_orders_enabled`, `dedicated_receptionist_live` and `email_live`, each a
   separate owner decision (NN-3).
5. The number worker (D-356), each with the owner's approval of that step:
   - Deploy the edge function `signup-number-worker` (`verify_jwt = false`; it checks its own secret).
   - Put a new random secret in the Vault as `zella_signup_number_secret` and the same value in the function's
     `ZELLA_SERVER_SECRET_KEY` (never in a file or chat).
   - The function needs `TELNYX_API_KEY` and the Vapi Telnyx credential (`VAPI_TELNYX_CREDENTIAL_ID` or the setting), the
     same as owner-provision-business.
   - Set the platform setting `signup_number_worker_url` to the function's URL. The cron job
     `zella_signup_number_worker` (every minute) calls it only while `number_orders_enabled` is on, the URL and secret are
     set, and a job is due (`zella_dispatch_signup_number` says which).
   - **Before `number_orders_enabled` is ever turned on: redeploy `owner-provision-business`** (after this SQL). The deployed
     version doesn't record a purchase before sending it. The new one refuses to buy until this SQL is applied.
6. Rollback (refused, ROLLBACK_IN_USE, while a number purchase isn't settled): `sql/rollback/zella_signup_provision_rollback.sql` (removes both cron jobs, the trigger, the functions, the
   setting if this file created it and the three columns, and puts `zella_signup_teach_save` and `zella_number_orders_list`
   back as production had them; the jobs stay).
