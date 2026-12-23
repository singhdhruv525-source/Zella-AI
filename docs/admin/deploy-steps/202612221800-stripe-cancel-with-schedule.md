# Cancelling with a Stripe schedule attached (22 Dec 2026): deploy steps

Built, not applied: `sql/zella_stripe_cancel_with_schedule.sql` (rollback `sql/rollback/zella_stripe_cancel_with_schedule_rollback.sql`; order
`docs/admin/deploy-order.d/202612221800-zella_stripe_cancel_with_schedule.txt`, after `zella_stripe_schedule_phases`). Each step needs the owner's approval of that
step (NN-4). It switches nothing on and sends nothing.

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file** in one go, right after
   `sql/zella_stripe_schedule_phases.sql` (it refuses without it).
2. **Deploy the web app and `owner-provision-business`** (one new audit label, `billing.cancel_end_moved`; one new refusal in words: "Your plan is set to end. Keep your plan first, then switch. Nothing changed.").
3. **Check after applying** (read only): `select count(*) from public.zella_function_archive where migration = 'zella_stripe_cancel_with_schedule'`
   answers 11, and `select to_regprocedure('public.zella_stripe_cancel_resume(uuid)') is not null` answers true.
4. **Rollback** (only if needed), before the schedule file's: brings the eleven functions back exactly. It refuses
   (`ROLLBACK_IN_USE`) while a cancelling is held for a release or for a paid period, because nothing would send it afterwards.
