# 23 Dec 2026: sign-up setup, tenant isolation and the retention fix applied, and 10 edge functions deployed (owner approved)

Eleven database files went into production in this order:
1. `zella_signup_provision` (#940), pasted by the owner with no migration log row.
2. `zella_quarantined_events` (20261223083700).
3. `zella_inbound_text_binding` (20261223083749).
4. `zella_tenant_writer_links` (20261223083929).
5. `zella_tenant_link_arrays` (20261223084108).
6. `zella_invitation_keeps_role` (20261223084208).
7. `zella_store_lookup_log_business` (20261223084223).
8. `zella_export_list` (20261223084336).
9. `zella_admin_reads_audited` (20261223084431).
10. `zella_tenant_server_links` (20261223090236).
11. `zella_retention_real_transcripts` (#963, 20261223090353).

Files 2 to 10 are #957, and files 2 to 11 went through the migration log.

**Rehearsed first:**
- All 12 pending files together: rollbacks exact, security suite 101.
- The 11 without `zella_billing_stop_words`: none depends on it, and it still applies cleanly after them. It stays held for `payment_stop_live`.

**Read only before:**
- Public functions 2179 `f3d6899b`.
- 0 rows linking two businesses.
- The retention guard md5s matched.
- 0 sign-up applications.

**Read only after each file:** the functions equalled the isolated build at every step.

**Read only at the end:**
- Public functions 2222 `84309dd5`.
- 339 `zella_mfa_required` policies.
- The fingerprint is 256 groups and 8,488 items, equal to the isolated build. `tests/lib/live_check.sh` passes.
- `number_orders_enabled`, `retention_purge_enabled`, `self_signup_live`, `email_live` and `payment_stop_live` are all off.

**Edge functions:** the owner deployed 10 from `5aa3ed2c8` on 23 Dec 2026, 09:21 to 09:23 UTC. A first attempt didn't land, and the rerun did. All files are md5-equal to git, and verify_jwt matches `config.toml`:
- owner-provision-business v41: records a number order before sending it, and includes the #964 alert labels.
- signup-number-worker v1: new, and inert until its Vault secret, `signup_number_worker_url` and `number_orders_enabled` are set.
- billing-api v16.
- continue-plan v22.
- document-link v9.
- platform-emails v18.
- reschedule-appointment v18.
- staff-invite v21.
- voice-rules v25.
- google-lead v17: #966, leads over the limit get 503 so Google retries them. Tested locally with Deno only, not with Google.

Seven of the redeploys are #943's supabase-js 2.118.0 pin.

**Read only for the audit:**
- Production runs PostgreSQL 17.6, while the rehearsal server is 16.15.
- `call_usage_policy` bills usage records by the second. The charge itself (`zella_billing_charge_call`) rounds up to the minute, so REQ-BIL-14 holds for money (R5-1).

**Still to do:** the number worker's secret and URL go with the later `number_orders_enabled` step.
