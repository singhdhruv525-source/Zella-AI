# Entry point auth sweep (read only, origin/main 6b09ed7)

These are the auth sweep agent's results, condensed by main. The full text is in that agent's hand-back message.

Counts:
- Edge functions: 22 checked, 15 OK, 7 GAP.
- Functions callable without sign-in: 19 checked, 16 OK, 3 GAP.
- SECURITY DEFINER functions signed-in users can call: 464 checked, 463 OK, 1 GAP. All 1,112 SECURITY DEFINER functions pin their search_path.
- Webhooks: 9 checked, 6 OK, 1 GAP, 2 UNSURE.
- n8n: 3 checked, 1 OK, 2 GAP.

GAPs (all Sev3):
- E1 billing-api:
  - index.ts:242: a server-key call on the body's business runs before the owner check at :251 (SEC-11).
  - :176-178: the rate limit is keyed on an unverified JWT `sub`.
- E6 calendar-connect:
  - CORS is `*` at :20 (SEC-15).
  - The GET redirect has no rate limit at :128-140 (SEC-12).
- E7 continue-plan, index.ts:143-172: the un-cancel and its audit row are direct server-key table writes (ARC-2, NN-6, DB-13). The token is not single use.
- E11 owner-onboarding: no rate limit (SEC-12).
- E12 owner-provision-business:
  - No rate limit (SEC-12).
  - The permission is decided in the edge function from platform_role_permissions at :3179 (ARC-2, TEN-6).
- E15 record-files:
  - CORS is `*` at :16.
  - No rate limit.
  - The key compare uses `!==` at :74 and :87.
- E19 voice-rules: no rate limit before the signature check (SEC-12, SCL-4).
- D5 zella_platform_public_info, D6 zella_public_status, D7 zella_legal_current: not rate limited (SEC-6). D7 is also missing from the SEC-6 list and returns unpublished drafts.
- S1 zella_module_on, sql/baseline/05_functions_3.sql:39: no membership check (NN-1, TEN-3).
- W5 Meta, 05_functions_2.sql:4073: entries for an unknown page are dropped with no quarantine or alert (TEN-12).
- N2 n8n gateway, gateway-validate.js:12:
  - Takes business_id from the body behind one shared secret (TEN-4, TEN-11).
  - No rate limit.
- N3 claim token: missing in sms-task-plan.js:5, owner-plan.js:4, call-plan.js:18-21 and the other workers (TEN-13).

UNSURE:
- U1: production function grants are not in the fingerprint. Could be Sev1.
- U2: create_zella_ai_agent (05_functions_1.sql:426) has no grant line. If its ACL is null, PUBLIC can run it. Could be Sev2.
- U3: vapi_auth_mode bearer mode has no signature, window or replay protection.
- U4: no Telnyx inbound adapter is built.

Minor notes:
- billing-worker and business-export compare secrets with a non-constant-time compare.
- platform-emails and billing-api are missing from config.toml.
- ARCHITECTURE.md:4088 still lists the unsubscribe rate limit as a known gap, which is out of date.

Fix order:
1. U1 and U2 production grant read.
2. S1.
3. U3.
4. E1.
5. N3 and N2.
6. W5.
7. E7.
8. Rate limits and CORS.
9. Docs.

Owner decisions (5 Dec 2026):
- Production read-only grant check: approved.
- Fix the gaps as small PRs, one per gap, test first, with a tenant specialist check, started after the payment-stop series lands.

## Production vs repo comparison (sweep agent, repo only, 5 Dec 2026)
- The 11 extra anon functions are SECURITY INVOKER helpers with no table reads: holds_time, b3_like, capability_catalog, channel_supported, escalation_trigger_keys, slot_say, stripe_event_types, subscription_transition_ok, currency_exponent, minor_to_amount, usd_text.
  - Cause: supabase_admin's default ACL in public gives functions to anon and authenticated.
  - Sev3 today. It becomes Sev1 if a SECURITY DEFINER function is ever created that way without a revoke.
  - stripe_event_types, subscription_transition_ok and usd_text are missing from the SEC-6 list.
- All 422 authenticated SECURITY DEFINER functions are granted by applied repo files. Every one checks its caller except zella_module_on (S1, confirmed in production, Sev3). zella_payments_live is re-granted on purpose (a platform flag).
- The old (uuid,text) versions of owner_billing_checkout_start and owner_pack_buy stay callable until zella_stripe_owner_pay.sql is applied. They don't need the consent hash. Sev3.
- zella_book_appointment: which version production allows (8 or 9 arguments) is UNSURE.
- U1 is mostly closed. U2 is closed.
- Proposed fixes: revoke the supabase_admin default ACL for anon and authenticated (a production change, owner), add grants to the fingerprint, and the S1 PR.
