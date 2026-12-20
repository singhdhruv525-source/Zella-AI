## The admin Scheduler health view after the business clock copying slip (owner, 15 Dec 2026)

**Applied 15 Dec 2026** (owner approved; through the Supabase connection, migration log 20261215175119; only the header
comment above `begin;` was shortened; checked read only: md5 `d48abcf888e7fcc35e387969d1891c11`, one archive row).
Each step needed the owner's approval of that exact step (`NN-4`, `DEC-1`). Deploy batch 1 is applied (15 Dec 2026);
this puts back the one function change 4's apply left with a copying slip.
Needs `sql/zella_business_clock.sql` applied (it is, migration log 20261215152054); the deploy order puts it after it
(it was `docs/admin/deploy-order.d/202612151530-zella_scheduler_health_fix.txt`; now in `sql/MANIFEST`).

`sql/zella_scheduler_health_fix.sql` changes one line of one admin read function, `zella_admin_scheduler_health()`, back
to `zella_business_clock.sql`'s exact text. The only row written is the slipped definition it archives in
`zella_function_archive` (for the exact rollback); no business or customer row is written, nothing is sent, no edge
function deploy is needed. It is small (about 3 KB), so it can go through the Supabase connection, or the owner can
paste it into the SQL editor.

1. Before (read only): `select md5(pg_get_functiondef('public.zella_admin_scheduler_health()'::regprocedure));` is
   `1cda0f9aa2e5e4718f5874f39ccfe583`. If the file goes through the Supabase connection, first check its text read
   only: `select md5($zz$<the text from begin; to commit;>$zz$ || E'\n')` must equal the md5 of the file from `begin;`
   (`awk '/^begin;/{s=1} s' sql/zella_scheduler_health_fix.sql | md5sum`).
2. Apply at read committed. Verify: the same query gives `d48abcf888e7fcc35e387969d1891c11`, and
   `select count(*) from public.zella_function_archive where migration = 'zella_scheduler_health_fix';` is 1.
   Then record it in `sql/MANIFEST`, remove its deploy order file, refresh `sql/live/production.fingerprint` read only, and
   remove the `zella_admin_scheduler_health` block from `sql/live/production_text.sql`.
3. Rollback if needed: `sql/rollback/zella_scheduler_health_fix_rollback.sql` puts the slipped version back exactly as
   archived. It refuses (`ROLLBACK_DRIFT`) if the function changed since. With no archive row it changes nothing (the
   file archived nothing, or the rollback already ran), so never delete the row by hand.
