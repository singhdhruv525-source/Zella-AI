# 22 Dec 2026: the renewal checkout read rule speed-up applied (owner approved, #943)

`zella_renewal_checkouts_policy_initplan` was applied through the migration log (20261222141954). It was rehearsed
first, with and without `zella_billing_stop_words`, which still applies cleanly after it.

Checked read only after:
- The condition of `renewal_checkouts_owner_read` is md5 `45816580…`, equal to the isolated build.
- The original rule is archived.
- The fingerprint is unchanged (256 groups, 8,311 items, `f00138af…`): it records a rule's name, not its condition.
  `tests/lib/live_check.sh` passes.

Who can read what is unchanged.

#943's exact supabase-js 2.118.0 pin needs 8 functions redeployed. It changes no behaviour and waits for the next edge
batch.
