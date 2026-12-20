# Failed payment stop R12e: the notification (#683 rebuilt, 20 Dec 2026)

Needs the owner's approval for this file (NN-4). Nothing is sent by applying it: the job is created switched off and
`payment_stop_live` stays off.

1. Apply `sql/zella_payment_stop_automations.sql` (202612202000) first.
2. Apply `sql/zella_payment_stop_notice.sql` at read committed (it refuses otherwise). It gives up after a 2 second lock
   wait on `subscriptions` or `businesses`, changing nothing; run it again then.
3. Check: `select jobname, schedule, active from cron.job where jobname = 'zella_payment_stop_notify';` shows `* * * * *`
   and `active = false`; `select md5(pg_get_functiondef('public.zella_payment_stop_notify_due(integer)'::regprocedure));`
   is `b87469d5717dcb1d1265743fb8e05b95`.
4. Do not switch the job on yet. Switching it on, and later `payment_stop_live`, are separate owner approvals, after
   D-131 (a fallback number required by the database, #681) is applied, so "calls are forwarded to your own phone" is
   always true.

Rollback: `sql/rollback/zella_payment_stop_notice_rollback.sql` (drops the job, function, index and table; the records
are kept only while the table exists).
