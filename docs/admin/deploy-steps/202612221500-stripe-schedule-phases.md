# Stripe schedules keep every item (audit S1; 22 Dec 2026): deploy steps

Built, not applied: `sql/zella_stripe_schedule_phases.sql` (rollback `sql/rollback/zella_stripe_schedule_phases_rollback.sql`;
order `docs/admin/deploy-order.d/202612221500-zella_stripe_schedule_phases.txt`). Each step needs the owner's approval of
that step (NN-4). It switches nothing on and sends nothing.

**Why it goes before the first subscription:** `payments_live` has been on since 12 Dec 2026. Without this file the first
owner who switches to a smaller plan gets nothing: Stripe refuses the schedule, and the change waits for good and blocks
others. Production had 0 subscriptions, plan changes, schedules, renewal checkouts and Stripe commands on 22 Dec 2026.

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file** in one go. It refuses if any of
   the 21 functions it replaces is not production's version of 22 Dec 2026.
2. **Then deploy `billing-api`** (two new refusals in words) **and the web app** (the summary lists the add-ons and
   extras). In this order: the old page with the new database still shows the right total, only without those lines.
3. **Check after applying** (read only):
   - `select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f' and p.prosrc like '%''iterations''%'` answers 0;
   - `select md5(pg_get_functiondef('public.zella_extra_schedule_phases(billing_plan_changes)'::regprocedure))` is the
     second md5 in the file's guard;
   - `select count(*) from public.zella_function_archive where migration = 'zella_stripe_schedule_phases'` answers 21.
4. **Rollback** (only if needed): brings every function, check and column back exactly. It refuses (`ROLLBACK_IN_USE`) once
   a schedule or a renewal total was made with the file. After a rollback, downgrades fail again as before.
