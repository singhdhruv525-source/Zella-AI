=== #704
Answer:
- **[P1] Keep the switch check valid through the email dispatch** — `web/supabase/functions/staff-invite/logic.ts:144-145`  
  For resends, the code treats `resendStep`’s `{ live: true }` as the final check and skips `emailGate`. But `zella_staff_invite_resend` holds its shared advisory lock only for the RPC transaction; that lock is released before the function calls Supabase Auth. A switch-off can therefore wait for the RPC, commit after it returns, and still happen **before** the email is handed to Auth. The resend has already consumed its limits and re-dated the invitation, and the email is then sent with the switch off—contrary to D-187/D-199. Coordinate switch-off with in-flight dispatches, or otherwise make the final switch decision cover the actual dispatch boundary; a check that ends when the RPC returns leaves this race open.


=== #705
Answer:
- **[P1] Refresh the seat-count snapshot after acquiring the business lock** — `sql/zella_admin_staff_invite.sql:187–189`  
  The trigger takes a lock on the business row and then calls `zella_entitlement_allows`, which is `STABLE` and counts open invitations. A concurrent `INSERT` can take its statement snapshot before waiting for that lock. Once the first transaction commits, the waiting trigger may still check the old snapshot, miss the newly committed invitation, and admit another invitation for the last seat. This can overrun the plan’s seat limit for business-app inserts too, despite the lock. Perform the capacity count with a fresh snapshot after the lock (for example, in a suitable volatile check), and verify with a concurrent last-seat test that only one writer succeeds.


=== #709
Answer:
## Findings

- **[P1] F-03 can pass without refusing the cross-business write** — `tests/tenant_isolation/proof_test.sql:179–192`  
  If a trigger silently resets or ignores the attempted `record_suggested_id` update, `v_saved` remains equal to `v_db` and the test reports `PASS`. That does not prove the request was refused or the mismatch recorded, as the audit’s stated pass criteria require. Require a recognized tenant refusal or the intended column-permission error (with the control write succeeding); if silent reset is an accepted fix, separately assert that the mismatch is recorded.

- **[P2] F-23 is documented as reproduced but has no checked-in proof case** — `docs/TENANT_ISOLATION_AUDIT.md:16,252`; `tests/tenant_isolation/run.sh:22`  
  The audit says F-23 was shown on the isolated copy, and its proof section promises a case for every finding that can be shown there. But `proof_test.sql` has no invitation/role-change case, and `run.sh`’s expected finding set omits F-23. Add a case covering the suspended-owner/Admin invitation scenario and include it in the runner, or clarify why this finding is intentionally outside the proof suite.


=== #712
Answer:
- **[P2] Redact refusal details for anonymous callers too** — `sql/zella_tenant_mismatch_log.sql:245–246`  
  Redaction is conditional only on `auth.uid() IS NOT NULL`. An anonymous JWT normally has no user ID, so a `SECURITY DEFINER` guard trigger that calls this helper for an anonymous write will include `other_business_id` and `ids` in the resulting error detail. If that error reaches the caller, it can disclose foreign tenant or record identifiers. Redact for anonymous and otherwise untrusted request contexts as well, and preserve full details only for explicitly trusted server contexts; add an anonymous-trigger case to the security test.


=== #717
Answer:
- **[P2] Refuse to apply when `voice_llm_model` is missing or blank** — `sql/zella_voice_model_list.sql:70–72`  
  `v_model` becomes `NULL` for a missing or blank setting, but the guard raises `SETTING_MISMATCH` only when it is non-null and absent from the list. The migration can therefore apply without a configured voice model, even though `pre_apply_check.sql` requires the model setting to exist and be listed. Reject a null `v_model` as well, and add a test that applies the migration with the list present but the model setting missing.


