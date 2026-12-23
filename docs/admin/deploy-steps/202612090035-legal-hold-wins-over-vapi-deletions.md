## Legal hold wins over Vapi deletions (owner decision, 4 Dec 2026; pull request #232)

**Done, 8 Dec 2026 (owner's approval, card 05; migration log 20261208184950).** 05a deployed the `provider-deletions` edge function v6 to v7 (main's code, `verify_jwt` false as before); after 10 minutes 05b applied `sql/zella_legal_hold_deletions.sql` (the first try timed out on the confirmation prompt and was checked not applied). `vapi_deletion_live` stays off. Checked read only afterwards; every value is in `docs/archive/admin/handoff/deploy-8dec/evidence/deploy-log.md`. **What an operator does now: nothing.** The steps below are kept as the record of the apply, not as instructions: their pre-checks describe production before it. A rollback needs the owner's approval.

`sql/zella_legal_hold_deletions.sql` and the `provider-deletions` edge function ship together. Each step needs the
owner's approval (`NN-4`). `vapi_deletion_live` stays as it is throughout.

1. Deploy the `provider-deletions` and `owner-provision-business` edge functions from this pull request.
   - Until step 3 the worker's dispatch call has no function to ask, so it sends nothing (it fails closed); claimed rows
     are picked up again after 10 minutes, and from step 3 on such a claim uses no attempt.
   - Until step 3 the new `provider_deletion_retry` action fails with a server error (its database function doesn't
     exist yet). From step 3 only a Zella Voice owner can use it, with a fresh two step code (D-118).
2. Wait at least 10 minutes after step 1, so no run of the earlier worker (which sends a claimed row without the
   dispatch step) is still going: it never runs with this file (CodeAnt on #232).
3. Apply `sql/zella_legal_hold_deletions.sql` (read committed; it takes the schema change lock and the legal hold lock).
   Rows already in sending are stamped: they may have been sent (the file can't tell an earlier worker's claim from an
   unsent one, so it assumes the worst: a later hold alerts for them and never cancels them silently). A business
   already on hold has its queued and failed deletions cancelled now, its rows in sending marked held, and one urgent
   "may have been sent" alert raised (D-111). A tenth failure the earlier code left as failed becomes a dead letter with
   its alert, so a Zella Voice owner can retry it (D-118). Verify:
   `select md5(pg_get_functiondef('public.zella_legal_hold_place(uuid,uuid,text)'::regprocedure));` returns
   `c9e3588829277923f422ac0e2e3bde52`, and `select count(*) from public.provider_deletions d where d.status in
   ('queued', 'failed') and public.zella_retention_on_hold(d.business_id);` returns 0.
4. Rollback, if needed, in this order (review 6201847052):
   1. `sql/rollback/zella_legal_hold_deletions_rollback.sql` first, while the guarded worker from step 1 stays in place.
      It refuses while any deletion is cancelled or a dead letter (a person decides about those first), while a deletion
      a hold left in flight is still sending, and when a function, the trigger or the status check changed since.
   2. Only if it succeeded: put the earlier `provider-deletions` function back. Until then the guarded worker sends
      nothing (no dispatch step any more, it fails closed).
   3. If the SQL rollback refused: keep the guarded worker. The earlier one would send rows the hold sweep cancelled.
