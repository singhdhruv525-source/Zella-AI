# Deploy steps: a renewal plan change's paid invoice (`sql/zella_renewal_change_invoice.sql`)

Built, not applied. Part of the one payments go-live (with the renewal checkout), after `zella_renewal_checkout`.

1. Rehearse first: `tests/release_rehearsal/run.sh --keep-going` (applies, re-runs and rolls back the file on an isolated
   copy of production).
2. With the owner's approval of this exact step, apply the file in the SQL editor at read committed. It archives
   production's `zella_stripe_grant_subscription_update` (`9c569e32…`) and inserts one line at the top of its body;
   anything else there stops it (`VERSION_MISMATCH`), changing nothing.
3. Check: `select md5(pg_get_functiondef('public.zella_stripe_grant_subscription_update(jsonb,jsonb)'::regprocedure))`
   is `884a143da2028b0d938fd90c8945fcbb`.
4. Nothing to deploy outside the database; no switch. The path is used only once a renewal checkout with a plan change
   is paid (payments live, the renewal checkout applied).

Rollback: `sql/rollback/zella_renewal_change_invoice_rollback.sql` (exact; refuses while an invoice was granted through
it, so a person decides first).
