# The renewal checkout read rule, read once per query (audit SB2, 22 Dec 2026)

Needs the owner's approval (NN-4). It changes no table and no data, and nobody's access; nothing waits for it.

1. Apply `sql/zella_renewal_checkouts_policy_initplan.sql` at read committed (it refuses otherwise). It takes a short
   exclusive lock on `renewal_checkouts` (it waits at most 2 seconds, then stops with nothing changed: run it again).
2. Check: `select md5(qual) from pg_policies where policyname = 'renewal_checkouts_owner_read';` is
   `45816580d36875841794a8c287b39a03` (before: `0ad2c66130a96f681d7a54a44b9cb7c2`).

Rollback: `sql/rollback/zella_renewal_checkouts_policy_initplan_rollback.sql` (exact).

The file that adds the two step rule `zella_mfa_required` to `renewal_checkouts` may be applied or rolled back before or
after this one, in any order. Any other rule on that table stops this file (VERSION_MISMATCH).
