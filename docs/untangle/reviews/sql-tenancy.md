# SQL rules engine: tenancy, auth and platform (review of /home/user/wtmain/sql, read only)

## Summary

The area is about 120 migration files plus a live snapshot (`sql/baseline/05_functions_*.sql`, 663 functions, 4 Nov). No manifest in `sql/` says what order they apply in. The order is spread across `tests/lib/build_full.sh:13-17` (LIVE, APPLIED), `tests/deploy/run_all.sh:12-20` (PENDING, LATER), `docs/SCHEMA_STATUS.md` and the "Needs:" comments in each file header. About 140 files arrived in one import commit, so Git can't order them. My order (git date, then baseline, then those lists, then later files) finds 219 functions defined in two or more files; 119 of them are in this area (map at the end).

Live bodies often don't exist as text in any file. 123 files rewrite live functions with `pg_get_functiondef` + `replace()`. `zella_admin_permissions.sql` does this to 22 functions and `zella_viewer_read_only.sql` to 35, so feature files show stale bodies. Re-running any of several "safe to re-run" older files (`zella_ops_extras`, `zella_workflows`, `zella_staff_invites_approvals`, `zella_call_content_privacy`, `zella_run_all`) silently brings back fixed security bugs.

**Authorization is not one shared check.** There are 9 membership/role helpers. They give different answers for a server caller (no `auth.uid()`). There are 2 platform-permission evaluators in SQL and 2 more in the edge function. On top of that:
- 104 inline "no user means server, allow" bypasses in 48 files;
- about 55 inline `business_members` role queries;
- about 145 hard-coded role arrays, with no business permission table. One already disagrees with the §27 matrix.

**Audit has no single writer:** 6 helpers, 3 triggers, 144 direct `insert into audit_logs` and edge-function inserts. One platform-admin change writes up to 3 rows.

**Industry rules mostly come from configuration**, with these exceptions:
- the industry key is worked out from the industry's name, inline, 5 times;
- three different identifiers name one industry (slug, squashed name, preset key);
- a hard-coded "regulated" list drops insurance;
- capability catalogues live inside function bodies.

**The hidden links the task asked about:**
- `zella_admin_sessions` / `zella_support_replies` / `zella_incident_updates`: each file carries its own copy of the migration-guard toolkit (function md5, install owner, EXECUTE ACL, replay-index shape). "Lane A" review rounds hardened the three copies by hand in the same commits. Replies and incidents also share an unwritten "client_ref replay" pattern and an "app-only notice" convention.
- `zella_account_deletion` / `zella_privacy_retention`: account deletion patches the scheduler by searching for text that privacy_retention inserted. It also copies the business purge's refusals and file list.
- `zella_relationships` / `peopleLogic.js`: the kind, permission, method and consent lists, the consent-giver rule and the constraint names are copied into the browser.

## Problems

### A. Authorization: many checks, no shared one (TEN-3, SEC-5, SEC-9, ARC-7)

- sql/baseline/05_functions_1.sql:871: `is_business_member()` and sql/zella_workflows.sql:15 `zella_is_member()` are the same membership check under two names. 14 and 174 callers use them, and `zella_relationships.sql:134` picks the baseline one. [hidden link]
- sql/zella_role_check_hardening.sql:28: `zella_has_role` returns TRUE when there is no user (server), while `zella_is_member` (zella_workflows.sql:15) and `zella_can_manage` (zella_workflows.sql:1680) return FALSE. So "is the server allowed?" depends on which helper a function happens to call. [hidden link]
- sql/zella_viewer_read_only.sql:15: `zella_can_edit` wraps `zella_has_role(...owner,admin,manager,staff)`, and `zella_can_manage` (zella_workflows.sql:1680) re-implements `zella_has_role(...owner,admin,manager)` with its own query and opposite server behaviour. These are two shallow helpers over one rule. [surplus]
- sql/zella_ops_extras.sql:4: still holds the old `zella_has_role` (`auth.uid() is null or ...`, which lets anon in). The file says "Safe to run more than once", so re-running it undoes zella_role_check_hardening.sql. [hidden link]
- sql/zella_capabilities.sql:104 (and 103 more sites in 48 files, for example zella_staff_ops.sql:29,80,98,152, zella_readiness.sql:20, zella_industry_data.sql:174): inline `if auth.uid() is not null and not ...` / `auth.uid() is null or ...` keeps the exact anon bypass that zella_role_check_hardening.sql fixed only inside `zella_has_role`. Each site relies on its grant alone to keep anon out (SEC-9: fail closed). [special case]
- sql/zella_support_replies.sql:144: `zella_business_ticket_reply` re-implements the owner/admin/manager membership query inline. The comment says "the same people who may update their business's tickets", which is a copy of the RLS policy at sql/baseline/09_policies.sql:216. [hidden link]
- sql/zella_account_deletion.sql:84: an inline owner query instead of `zella_has_role(..., array['owner'])`. The same inline owner check appears at zella_owner_onboarding.sql:209, :483, :705, :923. [hidden link]
- sql/zella_staff_ops.sql:82,98: inline role queries next to `zella_is_member` calls in the same file. The live version (zella_review_sql_fixes.sql:2475-2481) has two more inline copies. [hidden link]
- sql/zella_customer_requests.sql:83: the privacy-request close check is an inline owner/admin query. It is re-copied in zella_review_sql_fixes.sql:1381. [hidden link]
- sql/zella_has_role call sites: about 145 hard-coded role arrays (54×`owner,admin,manager`, 49×`owner,admin`, 19×`…staff`, 16×`owner`). No business permission table exists, so the §27 matrix (docs/ARCHITECTURE.md:2333) lives as array literals copied into every function. [hidden link]
- sql/zella_business_settings.sql:57,129,161,181: managers may save hours and closures (`owner,admin,manager`), but §27 says "Hours, services, booking rules, locations: Manager = R". The matrix and the code already disagree. [hidden link]
- sql/zella_business_settings.sql:56-57: the `can_edit_profile` / `can_edit_hours` flags repeat the role lists of `zella_save_business_profile` (:86) and `zella_save_business_hours` (:129). Changing who may save means editing both. [hidden link]
- sql/zella_relationships.sql:131: `zella_is_authorized` uses `is_business_member` plus an `auth.uid() is not null` guard. That is yet another membership style inside the same feature, which otherwise uses `zella_people_can_edit` (→`zella_can_edit`). [hidden link]

### B. Platform admins, permissions, MFA, sessions

- sql/zella_settings_system.sql:76: `zella_admin_can(permission)` (on `auth.uid()`) and sql/zella_number_orders.sql:92 `zella_actor_can(actor, permission)` are two copies of the same role→permission rule. The second takes the caller id from the edge function, so identity is accepted rather than derived (TEN-4). [hidden link]
- web/supabase/functions/owner-provision-business/index.ts:3496 and detail.ts:310: a third and fourth copy of the zella_owner / super_admin minus admins.manage, roles.manage / `platform_role_permissions` rule, in TypeScript. The database rule is repeated in the adapter (ARC-3). [hidden link]
- sql/zella_cartesia_voices.sql:117-119: a fifth copy, inline, of the platform-permission check (`v_role in ('zella_owner','super_admin') or exists platform_role_permissions ...`). It gives super_admin everything, without the admins/roles exception. [hidden link]
- sql/baseline/05_functions_1.sql:886: `is_platform_admin()` (owner + super_admin only) still guards about 40 functions, while `zella_admin_can` guards the rest. Examples: zella_offers.sql:391-1046, zella_monitoring.sql:95-159, zella_industry_rule_list.sql:26-79, zella_brain.sql:448, zella_messaging_status.sql:56, zella_notification_extras.sql:175, zella_status.sql:24. Two platform authorization models are live at once. [hidden link]
- sql/zella_offers.sql:212: `zella_is_zella_owner()` is a third owner test, next to `zella_actor_role(p_actor) = 'zella_owner'` (zella_data_retention.sql:222,240,280, zella_recording_policy.sql:142, zella_retention_purge.sql:124) and `pa.role = 'zella_owner'` inline (zella_offers.sql:475). [hidden link]
- sql/zella_admin_permissions.sql:58-69: 22 functions are rewritten by text replacement of `public.is_platform_admin()`. Their source files still show the old check: zella_capabilities.sql:170, zella_monitoring.sql:142,159, zella_offers.sql:391+. The file that seems to define a function is not its live body, and re-running a source file reverts the permission. [hidden link]
- sql/zella_viewer_read_only.sql:23-40: 35 writer functions are rewritten by regex (`zella_is_member|is_business_member` → `zella_can_edit`) inside whatever body is live. Their source files (zella_workflows.sql, zella_industry_crm.sql, ...) still say `zella_is_member`, so a later re-run silently lets viewers write again. [hidden link]
- sql/zella_settings_system.sql:43-44: the platform role list exists as a check constraint, as a second list in `zella_platform_admin_trigger` (zella_platform_roles_fix.sql:15) and as `RESTRICTED_ROLES` in the edge function. The restricted subset is repeated at zella_settings_system.sql:47. [hidden link]
- sql/zella_workflows.sql:2094: the old `zella_platform_admin_trigger` (accepts only owner/super_admin) is still in a "safe to run again" file. zella_platform_roles_fix.sql:11 replaced it and the trigger also duplicates the check constraint, so re-running zella_workflows.sql breaks restricted roles. [surplus]
- sql/zella_workflows.sql:1512: the source still creates `platform_alerts_admin_select` as "any active platform_admins row". zella_platform_alerts_policy_fix.sql replaced it and re-running brings it back. [hidden link]
- sql/zella_admin_mfa.sql:30 `zella_mfa_satisfied` and web/supabase/functions/owner-provision-business/mfa_gate.ts:14 `mfaGate` are the same MFA rule (an admin needs aal2; no factor means set-up only). The DB version returns TRUE for service-role calls, so the edge function has to keep its own copy. [hidden link]
- sql/zella_owner_onboarding.sql:212-213: `zella_onboarding_authorize` calls `zella_mfa_satisfied()` and then repeats its own `auth.jwt() ->> 'aal'` test. The aal2 rule now lives in three places. [hidden link]
- sql/zella_settings_system.sql:125: `zella_revoke_my_session` (audit `session.revoked`) and sql/zella_admin_sessions.sql:93 `zella_revoke_my_other_sessions` (audit `session.revoked_others`) are two session-revocation functions with separate checks and audit shapes. [needless link]
- sql/zella_admin_sessions.sql:81,112: `zella_end_user_sessions` and `zella_remove_mfa_factor` check no permission and write no audit. The edge function decides who may call them and writes `admin.mfa_removed` (access.ts:308), while adding a factor is audited by a DB trigger (zella_admin_sessions.sql:165). One concern is audited on two layers. [hidden link]
- sql/zella_admin_sessions.sql:129: "keep at least one active owner" is a DB trigger for `platform_admins`. For `business_members` the same rule is copied per function instead: zella_business_member_admin.sql:80-82, zella_staff_ops.sql:103, zella_review_sql_fixes.sql:2488. [hidden link]

### C. The admin_sessions / support_replies / incident_updates link

- sql/zella_admin_sessions.sql:28-80, sql/zella_support_replies.sql:20-110, sql/zella_incident_updates.sql:22-90: each file has its own preflight (md5 of `pg_get_functiondef`, install-owner check, `aclexplode` EXECUTE check, table-shape and replay-index-shape check). Commits 51fd4f7f, 125e871d, 2030dc01, 0dc896df, bda810ab and 6e88c510 changed these copies together in all three files: the hidden link is copied guard code, not shared behaviour. [hidden link]
- sql/zella_support_replies.sql:49-55 and sql/zella_incident_updates.sql:47-53: the replay-index shape check is the same block word for word apart from the table name, edited in lockstep in bda810ab. [hidden link]
- sql/ (81 files raise VERSION_MISMATCH; 123 use `pg_get_functiondef`): `zella_patch_function` (zella_voice_reliability.sql) exists, but only 7 files use it. Everyone else hand-rolls an archive + md5 + `replace()` loop. [surplus]
- sql/zella_support_replies.sql:115: `zella_admin_ticket_reply` trusts `p_author` from the edge function and checks no `support.manage` permission. The edge function also updates `support_tickets` status, priority and assignee with direct service-role table writes (owner-provision-business/index.ts:2738). The admin ticket rules sit in the adapter (ARC-2, ARC-3). [hidden link]
- sql/zella_support_replies.sql:127-129 and sql/zella_incident_updates.sql:134-138: two hand-made "notice in the app only" conventions. One inserts `staff_notifications` with `delivery_status='skipped'`. The other calls `zella_notify_owners` and then updates rows `where created_at = now() and delivery_status = 'pending'`, matching on transaction time. `zella_notify_owners` has no "app only" option. [special case]
- sql/zella_support_replies.sql:147-150 and sql/zella_incident_updates.sql:131-134: the same `client_ref` replay (look up by ref, return `already_saved`) is written twice with slightly different answers. No shared idempotency helper exists. [hidden link]
- sql/zella_incident_updates.sql:100: `zella_open_incident_checked` wraps `zella_monitoring.sql:138` `zella_open_incident`, which stays granted to `authenticated`. web/src/PlatformMonitoring.jsx:274 falls back to it, so the duplicate check can be skipped. [surplus]
- sql/zella_incident_updates.sql:148,166: incident edits and updates write audit rows inline, while open, resolve and publish are audited by the trigger at zella_admin_permissions.sql:101. One entity is audited two ways. [hidden link]

### D. Audit: no single writer (DB-13, ARC-7)

- sql/zella_admin_ops.sql:24 `zella_admin_audit`, zella_number_orders.sql:101 `zella_actor_audit`, zella_relationships.sql:146 `zella_people_audit`, zella_owner_onboarding.sql:219 `zella_onboarding_audit`, zella_scheduling.sql:300 `zella_schedule_audit`: five near-identical `insert into audit_logs` wrappers, some taking the actor as a parameter and some using `auth.uid()`. [surplus]
- sql/ (144 direct `insert into audit_logs` in about 50 files, for example zella_incident_updates.sql:148, zella_account_deletion.sql:93,111, zella_settings_system.sql:132,321,428,473,632,659,709,777): most audit rows bypass every helper, so masking of sensitive fields (DB-13) can't be enforced in one place. [hidden link]
- sql/zella_workflows.sql:2102 + sql/zella_review_sql_fixes.sql:2703 + owner-provision-business/index.ts:1408: one change to `platform_admins` writes `platform_admin_*` (trigger), `privileged_update` (`zella_audit_privileged` trigger) and `admin.updated` (edge function). That is three audit rows from three layers. [hidden link]
- sql/zella_business_member_admin.sql:88: writes `member.suspended` with `user_id = p_actor`, while the `zella_audit_privileged` trigger on `business_members` (zella_audit_permissions.sql:41) writes another row with `auth.uid()`, which is null under the service role. That is two rows, one without an actor. [hidden link]
- sql/zella_business_member_admin.sql:73-76: `audit_logs` rows serve as the optimistic-concurrency version (`STALE` when a newer `member.suspended` entry exists). A business rule depends on the audit log's contents and action names. [needless link]
- web/supabase/functions/owner-provision-business/detail.ts:288: `member_set_status: () => null // writes ... itself`. The edge function has to know, per action, which SQL functions audit themselves. [hidden link]
- sql/zella_account_deletion.sql:116-132 vs :190: one feature mixes `zella_admin_require` + `zella_admin_audit` (on `auth.uid()`) for confirming with `zella_actor_audit(r.confirmed_by, ...)` for the purge, so the actor comes from two sources. [needless link]
- sql/ (53 functions take `p_actor`/`p_user`/`p_author uuid`, for example zella_data_retention.sql:185-276, zella_retention_purge.sql:88-277, zella_business_purge.sql:51-159, zella_onboarding_audit): there are two styles of identity, derived (`auth.uid()`) and supplied by the edge function. The edge function's authentication is the only proof of the second (TEN-4). [needless link]

### E. Account deletion / privacy retention / purge

- sql/zella_account_deletion.sql:226-245: adds the daily job by finding the text `'zella_retention_auto_run'` that zella_privacy_retention.sql:297-301 inserted into `zella_run_scheduled_job` and `zella_run_schedule_group`. This is the hidden link between the two files: the scheduler's job list is a string spliced by each feature, not a table. [hidden link]
- sql/zella_account_deletion.sql:168-179: the purge refusals (`LEGAL_REVIEW_PENDING`, `LEGAL_HOLD`, `AUDIT_HISTORY_AT_RISK`, `BILLING_RECORDS_KEPT`, `OFFER_HISTORY_KEPT`, `NUMBERS_STILL_ASSIGNED`) are copied from zella_business_purge.sql:86-107 with the same table list. [hidden link]
- sql/zella_account_deletion.sql:187-191: the storage path list (business-documents, record-files, brand-assets) is a word-for-word copy of zella_business_purge.sql:109-113. A new bucket must be added in both. [hidden link]
- sql/zella_account_deletion.sql:186-203: re-implements the purge itself (run row, `business.purged` audit, delete released holds, delete business) instead of calling `zella_business_purge_execute` (zella_business_purge.sql:78). [hidden link]
- sql/zella_account_deletion.sql:174 and sql/zella_business_purge.sql:98: at run time they search `pg_get_functiondef('zella_audit_privileged()')` for the text `deleted_business_id` as a feature flag. [special case]
- sql/zella_account_deletion.sql:161, zella_business_purge.sql:86,172, zella_privacy_retention.sql:116, zella_retention_purge.sql:150,250, zella_data_retention.sql:209,243: `retention_purge_enabled` is read inline 8 times, although `zella_setting(key, default)` exists (zella_workflows.sql:1480). Across the repo there are 36 inline `platform_settings where key =` reads in 19 files. [hidden link]
- sql/zella_data_retention.sql:149, zella_privacy_retention.sql:133,153, zella_retention_purge.sql:172: the magic string `'Removed under the retention policy.'` is the "transcript already purged" marker, compared by text in 4 places. [hidden link]
- sql/zella_workflows.sql:1956: `zella_retention_due` ("cancelled and `retention_until < now()`") and `zella_retention_candidates('cancelled_business', …)` (zella_data_retention.sql:141) are two definitions of "a business past retention". web/src/businessLifecycle.js:18 computes a third in the browser (`t < now`). [hidden link]
- sql/zella_data_rights.sql:9 (`data_rights_requests`: export, correct, stop_use, erase) and sql/zella_customer_requests.sql:11 (`customer_requests`: data_access, data_deletion, correction): two separate data-subject-request systems with their own deadlines and role checks (PRV-5). [hidden link]
- sql/zella_privacy_retention.sql:7-9: sets call recordings to 90 days, while the rulebook PRV-4 default is 30 days. The file cites an owner decision, but the rulebook and `docs/ARCHITECTURE.md` must agree (AGT-4): this needs the owner to confirm, not a code change. [special case]

### F. Industry configuration (BIZ-10, ARC-6, ARC-7)

- sql/zella_industry_rule_list.sql:10: `zella_industry_key_for` exists, but the same name-squash + `industry_crm_presets.match` lookup is inlined at zella_industry_rule_list.sql:81 (same file), zella_industry_engine.sql:157-160, zella_automation_completion.sql:13-15, zella_review_sql_fixes.sql:1838 (the live `zella_apply_industry_automations`) and zella_industry_data.sql:159-161. [hidden link]
- sql/zella_industry_data.sql:74 / :120-136 / :138-155: one industry has three identifiers. These are the slug (`financial-services`, `pet-care-veterinary`), the squashed name (`landscapinglawncare`, `petcareveterinary`) and the preset key (`financial_services`, `landscaping`, `pet_care`). The industry key is derived from the display name at run time, so renaming an industry changes its behaviour. [hidden link]
- sql/zella_review_sql_fixes.sql:1842: the live `zella_apply_industry_automations` hard-codes the regulated list `('healthcare','dental','legal','financial_services','childcare')`. That list leaves out insurance (BIZ-8, COM-5) and ignores the `industries.sensitive` column (zella_industry_data.sql:42,74). [special case]
- sql/zella_call_content_privacy.sql:17-21: the older `zella_sensitive_industry` with a hard-coded slug list. zella_industry_data.sql:166 now reads `i.sensitive`; re-running the older file returns to the list and drops the cross-tenant guard added at zella_review_sql_fixes.sql:1239. [hidden link]
- sql/zella_industry_data.sql:137-158: the per-industry receptionist safety rules are 20 hand-written `when k.key = '...'` branches inside a migration UPDATE, not a generated, versioned seed (BIZ-10 "generated seed + tests"). [special case]
- sql/zella_tables.sql:643-646: the `tables` capability is switched on with `i.slug = 'restaurant'` / `'hospitality'` conditions in a hand-written migration, and also spliced into `zella_seed_capability_defaults` by text (zella_tables.sql:492-498). [special case]
- sql/zella_capabilities.sql:37-49, :53-90: the capability catalogue and the per-industry defaults are literals inside function bodies. zella_tables.sql:482-488 adds `tables` by text replacement. Configuration is stored as code (ARC-6). [hidden link]
- sql/zella_capabilities.sql:105,147: the fallback default `{"on": ["scheduling","checkins","waitlist","money"]}` is written out twice, once in `zella_capabilities` and once in `zella_capability_on`. [hidden link]
- web/src/settings/CapabilitiesPanel.jsx:18-25 and web/src/navigation/navConfig.js:18-19: the capability keys are repeated in the browser instead of read from `zella_capability_catalog()`. [hidden link]
- sql/zella_capabilities.sql:143 (`business_capabilities` + `features.capabilities`) and sql/zella_navigation.sql:33 (`business_modules` + `industry_modules`): two separate per-business feature-toggle systems, both answering "is this part of the product on?". [needless link]
- sql/zella_industry_rule_list.sql:31-35,84-87: the `general` / `other` industry keys are special values with their own branches (`v_key <> 'other' and p.industry_key <> 'general'`, `or v_key = 'other'`), copied in zella_review_sql_fixes.sql:597,1844. [special case]

### G. Relationships, people and consent (zella_relationships.sql <-> web/src/peopleLogic.js)

- web/src/peopleLogic.js:4-29: the KINDS, PERMISSIONS, METHODS and CONSENT_KINDS lists copy the check constraints at sql/zella_relationships.sql:44-48 and :76-77. A new kind needs a migration and a browser change, with nothing tying them together. [hidden link]
- sql/zella_relationships.sql:136,211: the permission and method lists are written a third time inside `zella_is_authorized` and `zella_relationship_verify`, next to the constraints in the same file. [hidden link]
- web/src/peopleLogic.js:55-65: `consentGivers` re-implements `zella_is_authorized` (sql/zella_relationships.sql:131-143): the person themselves, the primary contact, or an active link with `approve`. The rule exists in the browser too. [hidden link]
- web/src/peopleLogic.js:75-77: the error messages are chosen by matching Postgres constraint names (`customer_relationships_kind`, `customer_consents_kind`, `customer_relationships_permissions`, `one_active`), so renaming a constraint silently changes what the user is told. [hidden link]
- web/src/peopleLogic.js:41-46: `KEY_GROUPS` maps record-type key words (child, pet, unit, policy, matter) to suggested kinds. This is per-industry knowledge in browser code rather than in the record type's configuration (BIZ-10). [special case]
- sql/zella_relationships.sql:275-276 and :291-292: the relationship state rule (revoked, expired, unverified, active) is written twice in `zella_people_panel`, and `zella_relationship_in_force` (:125) is a third form of it. [hidden link]

### H. Invitations, onboarding, provisioning, business state

- sql/zella_staff_invites_approvals.sql:55 and sql/zella_staff_invite_binding.sql:21: older bodies of `zella_accept_staff_invitations`, both marked "safe to re-run". Re-running either removes the email-proof check of zella_invitation_hardening.sql:138 (SEC-19). Because the files share one import commit, nothing but header comments says which file wins. [hidden link]
- sql/zella_invitation_hardening.sql:50,162-163: inline inviter role check `v_actor_role in ('owner','admin')` and owner-invitation branches, separate from `zella_has_role` used by `zella_invite_staff` (zella_staff_invites_approvals.sql:13). [hidden link]
- sql/zella_provisioning_retry.sql:53,99 + owner-provision-business/lifecycle.ts:41 + web/src/businessLifecycle.js:42: the retryable-step list `modules, receptionist, automations` is written in 4 places. [hidden link]
- sql/zella_draft_delete.sql:117 + owner-provision-business/lifecycle.ts:48 + web/src/businessLifecycle.js:5: `DRAFT_DELETE_ROLES = zella_owner, super_admin` is in 3 places and keyed on role names, not a permission in `platform_role_permissions`. [hidden link]
- sql/ (107 occurrences in 60 files; for example zella_relationships.sql:107, zella_owner_onboarding.sql:213,706, zella_scheduling.sql `zella_schedule_can_manage`): "the business is writable" (`suspended_at is null and cancelled_at is null`) is inlined everywhere. No `zella_business_writable(id)` exists. [hidden link]
- sql/zella_admin_ops.sql:57,116, zella_connection_state.sql:54, zella_review_sql_fixes.sql:457: the business state label (cancelled, suspended, active, setup) is derived from the timestamps by a CASE copied 4 times (BRD-4: one label per state). [hidden link]
- sql/zella_owner_onboarding.sql:403: the admin view of onboarding picks "the owner" with `order by m.created_at limit 1`, an implicit tie-break other functions don't share. [special case]
- sql/zella_business_member_admin.sql:58: `zella_admin_member_set_status` takes `p_actor` and checks no permission. owner-provision-business checks `businesses.manage`, so the rule lives only in the adapter (ARC-3). [hidden link]

### I. File structure and which definition wins

- sql/ (no manifest): the apply order lives in tests/lib/build_full.sh:13-17, tests/deploy/run_all.sh:12-20, docs/DEPLOYMENT_MANIFEST_2026-11-05.md and "Needs:" headers. About 140 files share one import commit, so "which file last defines function X" can't be read from `sql/`. [hidden link]
- sql/zella_run_all.sql: 257 KB old bundle that repeats zella_workflows.sql (9 lines differ), zella_industries_seed.sql and zella_industry_crm.sql. That is 96 stale functions, for example `zella_is_member`, `zella_platform_alert`, `zella_crm_write_record` and `zella_platform_admin_trigger`. Its first line says "Safe to run again", but docs/SCHEMA_STATUS.md:78 says never re-run it. [surplus]
- sql/zella_review_sql_fixes.sql: a 202 KB cross-cutting bundle generated from sql/generators/review_sql_fixes/spec.py. It is the last definer of 52 functions from about 30 feature files (for example `zella_set_industry_rules`, `zella_session_proved_email`, `zella_offboard_member`, `zella_update_customer_request`, `zella_record_consent`, `zella_save_business_hours`). Each feature's live body sits away from its feature file, and the two have to be changed together. [needless link]
- sql/zella_role_check_hardening.sql:17, zella_viewer_read_only.sql:1-12, zella_platform_roles_fix.sql:1-10: their "Rollback: re-run the definition from <older file>" instructions treat old, "safe to re-run" files as rollback scripts. That is why those stale copies can't be deleted. [hidden link]

## Fix ideas

- **Make one authorization function own business access, and drop the helpers and inline queries** (new migration). It should be something like `zella_authorize(business_id, action)` that reads a `business_role_permissions` table seeded from §27. The server caller is a separate, explicit `zella_is_server()` (role claim = service_role), never "no user".
  - sql/baseline/05_functions_1.sql:871, sql/zella_workflows.sql:15, :1680, sql/zella_viewer_read_only.sql:15, sql/zella_role_check_hardening.sql:28 (five helpers with different server semantics)
  - the 104 `auth.uid() is null` bypasses (zella_capabilities.sql:104, zella_staff_ops.sql:29…, zella_readiness.sql:20, zella_industry_data.sql:174)
  - the about 55 inline role queries (zella_support_replies.sql:144, zella_account_deletion.sql:84, zella_owner_onboarding.sql:209…, zella_staff_ops.sql:82,98, zella_customer_requests.sql:83, zella_invitation_hardening.sql:50)
  - the 145 role arrays and the §27 drift (zella_business_settings.sql:57,129). `can_edit_*` flags come from the same table (zella_business_settings.sql:56-57)
  - zella_relationships.sql:134 (third membership style)

- **Make one platform-permission evaluator own admin access and take the identity, so the actor copies and the TypeScript copies can go** (new migration plus an edge function change). Keep `zella_admin_can(permission)`. Edge functions call admin RPCs with the user's JWT (or a signed envelope the DB verifies), not `p_actor`.
  - zella_number_orders.sql:92 (`zella_actor_can`), zella_cartesia_voices.sql:117, index.ts:3496, detail.ts:310
  - the about 40 `is_platform_admin()` guards, `zella_is_zella_owner` (zella_offers.sql:212), `actor_role = 'zella_owner'` checks
  - the 53 `p_actor uuid` functions, plus zella_support_replies.sql:115, zella_business_member_admin.sql:58 and zella_admin_sessions.sql:81,112 (permission only in the adapter)
  - DRAFT_DELETE_ROLES (zella_draft_delete.sql:117, lifecycle.ts:48, businessLifecycle.js:5) becomes a permission
  - the MFA copies: mfa_gate.ts:14, zella_owner_onboarding.sql:212-213 (with the JWT passed through, `zella_mfa_satisfied` covers edge calls too)
  - the platform role lists (zella_settings_system.sql:43-47, zella_platform_roles_fix.sql:15): the trigger can go, because the check constraint already covers it

- **Make one audit writer own `audit_logs` (`zella_audit(action, entity, id, business, old, new)` with field masking), and make triggers the only path for table-level changes** (new migration plus an edge function change).
  - the five wrappers (zella_admin_ops.sql:24, zella_number_orders.sql:101, zella_relationships.sql:146, zella_owner_onboarding.sql:219, zella_scheduling.sql:300) and the 144 direct inserts
  - the triple audit on `platform_admins` (zella_workflows.sql:2102, zella_review_sql_fixes.sql:2703, index.ts:1408) and the double audit on `business_members` (zella_business_member_admin.sql:88)
  - the edge function's per-action audit map (detail.ts:288, access.ts:308), and the split audit of sessions and MFA (zella_admin_sessions.sql:81,112,165)
  - zella_incident_updates.sql:148,166 vs the trigger at zella_admin_permissions.sql:101
  - give members a real `version`/`updated_at` column so zella_business_member_admin.sql:73-76 stops reading the audit log

- **Make one shared migration-guard library own preflight checks** (new migration that adds `zella_guard_function(sig, md5s, owner, grantees)`, `zella_guard_index(name, table, keys, pred)` and `zella_patch_function`, used by every new file). Then the three-file lockstep edits stop.
  - zella_admin_sessions.sql:28-80, zella_support_replies.sql:20-110, zella_incident_updates.sql:22-90 (the hidden link behind the 5-6 joint changes)
  - zella_support_replies.sql:49-55 / zella_incident_updates.sql:47-53 (index shape)
  - the 116 hand-rolled `pg_get_functiondef` + `replace()` loops that don't use `zella_patch_function`

- **Make the scheduler's job list a table (`schedule_jobs(group, job, position, enabled)`) instead of string literals inside `zella_run_schedule_group` / `zella_run_scheduled_job`** (new migration).
  - zella_account_deletion.sql:226-245 ↔ zella_privacy_retention.sql:297-301 (the hidden link between the two files)
  - the same pattern in zella_business_moments.sql:107, zella_cancellations_scheduled.sql:106

- **Make `zella_business_purge_execute` own every business purge (split into "can purge?" returning a reason, and "purge"), so account deletion calls it** (new migration).
  - zella_account_deletion.sql:168-179, :186-203, :187-191 (copied refusals, purge steps and bucket list)
  - zella_account_deletion.sql:174 / zella_business_purge.sql:98 (searching function text as a flag): replace with a real migration marker in a settings or version table
  - one retention helper set: `zella_setting('retention_purge_enabled')` (8 inline reads), a `calls.transcript_purged_at` column instead of the `'Removed under the retention policy.'` text (4 places), and one "past retention" predicate (zella_workflows.sql:1956, zella_data_retention.sql:141, businessLifecycle.js:18)
  - merge `data_rights_requests` and `customer_requests` into one data-subject-request flow (zella_data_rights.sql:9, zella_customer_requests.sql:11)
  - raise the PRV-4 (30 vs 90 days) conflict with the owner (zella_privacy_retention.sql:7-9)

- **Store the industry key on the industry row (`industries.config_key`), make `zella_industry_key_for` the only lookup, and drive every industry decision from configuration columns** (new migration, generated seed).
  - zella_industry_rule_list.sql:81, zella_industry_engine.sql:157-160, zella_automation_completion.sql:13-15, zella_review_sql_fixes.sql:1838, zella_industry_data.sql:159-161 (inlined lookup)
  - zella_industry_data.sql:74,120-155 (three identifiers; safety-rule CASE branches move to the generated seed)
  - zella_review_sql_fixes.sql:1842 (regulated list → `industries.sensitive` or a `regulated` flag, which also restores insurance)
  - zella_tables.sql:643-646, :482-498 and zella_capabilities.sql:37-90, :105,147 (the capability catalogue and defaults become a table that the web panel and navConfig read: CapabilitiesPanel.jsx:18-25, navConfig.js:18)
  - the `general`/`other` branches (zella_industry_rule_list.sql:31-87): make `general` a normal preset scope in the table
  - decide whether capabilities and modules should be one toggle system (zella_capabilities.sql:143, zella_navigation.sql:33)

- **Make the database the source of the people and consent vocabularies (lookup tables or a `zella_people_vocabulary()` RPC with stable error codes), so the browser only shows labels** (new migration plus a web change).
  - peopleLogic.js:4-29 vs zella_relationships.sql:44-48,76-77,136,211 (four copies of each list)
  - peopleLogic.js:55-65 (consent givers: have `zella_people_panel` return the eligible givers that `zella_is_authorized` computes)
  - peopleLogic.js:75-77 (map stable codes like `BAD_KIND` from the functions, not constraint names)
  - peopleLogic.js:41-46 (suggested kinds become part of the record type's configuration)
  - zella_relationships.sql:275-276,291-292 (one `zella_relationship_state(r)` function)

- **Put small shared predicates and conventions into single functions** (new migration).
  - `zella_business_writable(id)`: the 107 inline `suspended_at/cancelled_at` checks
  - `zella_business_state(b)`: zella_admin_ops.sql:57,116, zella_connection_state.sql:54, zella_review_sql_fixes.sql:457
  - a "keep an active owner" trigger on `business_members`, like zella_admin_sessions.sql:129: removes zella_business_member_admin.sql:80-82, zella_staff_ops.sql:103, zella_review_sql_fixes.sql:2488
  - an "app only" option on `zella_notify` / `zella_notify_owners`: removes zella_support_replies.sql:127-129, zella_incident_updates.sql:134-138
  - a shared `client_ref` replay helper or a uniform unique-key upsert: zella_support_replies.sql:147-150, zella_incident_updates.sql:131-134
  - the provisioning step list as data (a `provisioning_step_kinds` table): zella_provisioning_retry.sql:53,99, lifecycle.ts:41, businessLifecycle.js:42
  - revoke the direct grant on `zella_open_incident` (zella_monitoring.sql:153) and drop the browser fallback (PlatformMonitoring.jsx:274)

- **Add an apply manifest (`sql/MANIFEST`) and retire or neutralise stale "safe to re-run" files, so the newest file is clearly the live definition** (repo change; to retire an applied file, mark it "superseded, do not run" or move it to an archive folder, and keep its text).
  - zella_run_all.sql (96 stale functions), zella_ops_extras.sql:4, zella_workflows.sql:1512, :2094, zella_staff_invites_approvals.sql:55, zella_staff_invite_binding.sql:21, zella_call_content_privacy.sql:17
  - rollback instructions that point at those files (zella_role_check_hardening.sql:17, zella_viewer_read_only.sql, zella_platform_roles_fix.sql) move into sql/rollback/ files
  - text-patched functions (zella_admin_permissions.sql:58-69 for 22 functions, zella_viewer_read_only.sql:23-40 for 35): the manifest records which file holds each live body, or each patch writes the full new body
  - fold the remaining zella_review_sql_fixes.sql definitions back into their feature files' successor migrations as features change

## Function map: area functions defined in more than one file

Order used: zella_run_all, then pre-baseline import files (alphabetical, since one commit has no order), then `sql/baseline` (live snapshot of 4 Nov), then LIVE, APPLIED, PENDING, LATER (test scripts), then later files by Git date. "last" is the last textual definition in that order. When it reads `baseline/...`, the live body matches the snapshot and the files listed are earlier copies. Text-patched bodies (section I) aren't shown as definitions. The full map for all 1,202 functions, with a column listing the patch files that mention each signature, is at docs/untangle/reviews/fnmap2.tsv.

- `zella_accept_my_invitations`: last `zella_invitation_hardening.sql:149`; earlier `zella_business_app.sql:13`
- `zella_accept_staff_invitations`: last `zella_invitation_hardening.sql:138`; earlier `zella_staff_invite_binding.sql:21, zella_staff_invites_approvals.sql:55`
- `zella_activation_report`: last `zella_owner_onboarding.sql:905`; earlier `zella_run_all.sql:1785, zella_workflows.sql:1783`
- `zella_add_record_note`: last `baseline/05_functions_1.sql:1228`; earlier `zella_run_all.sql:2565, zella_industry_crm.sql:280`
- `zella_admin_automation_set_status`: last `zella_admin_pause_sticky.sql:98`; earlier `zella_admin_ops.sql:678`
- `zella_admin_automations`: last `zella_review_sql_fixes.sql:499`; earlier `zella_admin_ops.sql:620`
- `zella_admin_business_automations_pause`: last `zella_admin_pause_sticky.sql:77`; earlier `zella_admin_ops.sql:697, zella_automations_resume_all.sql:46`
- `zella_admin_calls`: last `zella_review_sql_fixes.sql:467`; earlier `zella_admin_ops.sql:145`
- `zella_admin_message_detail`: last `zella_review_sql_fixes.sql:387`; earlier `zella_admin_ops.sql:425`
- `zella_admin_messages`: last `zella_review_sql_fixes.sql:2056`; earlier `zella_admin_ops.sql:341`
- `zella_admin_numbers`: last `zella_review_sql_fixes.sql:435`; earlier `zella_admin_ops.sql:97`
- `zella_admin_routing_save`: last `zella_review_sql_fixes.sql:351`; earlier `zella_admin_ops.sql:232`
- `zella_admin_runs`: last `zella_review_sql_fixes.sql:529`; earlier `zella_admin_ops.sql:710`
- `zella_admin_scheduler_health`: last `zella_job_intent.sql:79`; earlier `zella_admin_ops.sql:844`
- `zella_admin_template_save`: last `zella_admin_templates_manage.sql:40`; earlier `zella_admin_ops.sql:510`
- `zella_admin_template_variables`: last `zella_review_sql_fixes.sql:422`; earlier `zella_admin_ops.sql:477`
- `zella_admin_templates`: last `zella_review_sql_fixes.sql:558`; earlier `zella_admin_ops.sql:485`
- `zella_admin_voice_alerts`: last `zella_voice_admin.sql:141`; earlier `zella_admin_ops.sql:264`
- `zella_admin_voice_overview`: last `zella_voice_admin.sql:81`; earlier `zella_admin_ops.sql:66`
- `zella_ai_save_record`: last `baseline/05_functions_1.sql:2536`; earlier `zella_run_all.sql:2646, zella_industry_crm.sql:361`
- `zella_apply_crm_preset`: last `zella_presets_v2.sql:79`; earlier `zella_run_all.sql:2393, zella_industry_crm.sql:108`
- `zella_apply_industry_automations`: last `zella_review_sql_fixes.sql:1827`; earlier `zella_automation_completion.sql:8, zella_industry_engine.sql:153`
- `zella_archive_record`: last `baseline/05_functions_1.sql:3337`; earlier `zella_run_all.sql:2577, zella_industry_crm.sql:292`
- `zella_audit_privileged`: last `zella_draft_delete.sql:66`; earlier `zella_audit_permissions.sql:6`
- `zella_can_contact`: last `baseline/05_functions_1.sql:5035`; earlier `zella_automation_foundation.sql:366, zella_automation_foundation_fix1.sql:7`
- `zella_can_manage`: last `baseline/05_functions_1.sql:5059`; earlier `zella_run_all.sql:1682, zella_workflows.sql:1680`
- `zella_check_invitations`: last `baseline/05_functions_2.sql:1`; earlier `zella_run_all.sql:1966, zella_workflows.sql:1964`
- `zella_claim_admin_alert_email`: last `zella_alert_rules_email.sql:45`; earlier `zella_admin_alerts.sql:8, zella_review_sql_fixes.sql:312, zella_workflow_alert_email.sql:10`
- `zella_claim_owner_emails`: last `zella_email_delivery.sql:111`; earlier `zella_owner_emails.sql:63`
- `zella_claim_platform_alerts`: last `baseline/05_functions_2.sql:931`; earlier `zella_run_all.sql:1540, zella_workflows.sql:1538`
- `zella_claim_platform_emails`: last `zella_email_delivery.sql:132`; earlier `zella_platform_emails.sql:92`
- `zella_crm_clean_data`: last `zella_record_links_secrets.sql:49`; earlier `zella_run_all.sql:2458, zella_industry_crm.sql:173`
- `zella_crm_on_industry`: last `baseline/05_functions_2.sql:1578`; earlier `zella_run_all.sql:2439, zella_industry_crm.sql:154`
- `zella_crm_write_record`: last `zella_record_links_secrets.sql:90`; earlier `zella_run_all.sql:2495, zella_industry_crm.sql:210`
- `zella_ensure_crm_types`: last `baseline/05_functions_2.sql:2213`; earlier `zella_run_all.sql:2427, zella_industry_crm.sql:142`
- `zella_flag_unrecorded_appointments`: last `zella_review_sql_fixes.sql:934`; earlier `zella_appointment_flow.sql:55`
- `zella_has_role`: last `baseline/05_functions_2.sql:2763`; earlier `zella_ops_extras.sql:4, zella_role_check_hardening.sql:28`
- `zella_industry_act`: last `baseline/05_functions_2.sql:2938`; earlier `zella_automation_completion.sql:173, zella_industry_engine.sql:36`
- `zella_industry_status_trg`: last `baseline/05_functions_2.sql:3049`; earlier `zella_industry_engine.sql:62, zella_notify_via.sql:26`
- `zella_invite_staff`: last `zella_invitation_limits.sql:33`; earlier `zella_staff_invites_approvals.sql:9`
- `zella_is_member`: last `baseline/05_functions_2.sql:3140`; earlier `zella_run_all.sql:17, zella_workflows.sql:15`
- `zella_log_customer_request`: last `zella_review_sql_fixes.sql:1325`; earlier `zella_customer_requests.sql:35`
- `zella_mark_invitation_reminded`: last `baseline/05_functions_2.sql:3598`; earlier `zella_run_all.sql:1986, zella_workflows.sql:1984`
- `zella_mfa_satisfied`: last `zella_admin_mfa.sql:30`; earlier `zella_mfa_enforcement.sql:19`
- `zella_notify_owners`: last `baseline/05_functions_3.sql:252`; earlier `zella_run_all.sql:1575, zella_workflows.sql:1573`
- `zella_offboard_member`: last `zella_review_sql_fixes.sql:2467`; earlier `zella_staff_ops.sql:94`
- `zella_onboarding_payment`: last `zella_stripe_checkout.sql:120`; earlier `zella_owner_onboarding.sql:329`
- `zella_onboarding_payment_confirmed_at`: last `zella_stripe_checkout.sql:109`; earlier `zella_owner_onboarding.sql:320`
- `zella_onboarding_rules`: last `zella_stripe_checkout.sql:95`; earlier `zella_owner_onboarding.sql:177`
- `zella_permission_check`: last `zella_review_sql_fixes.sql:1804`; earlier `zella_audit_permissions.sql:46`
- `zella_platform_admin_audit`: last `baseline/05_functions_3.sql:1690`; earlier `zella_run_all.sql:2104, zella_workflows.sql:2102`
- `zella_platform_admin_email_check`: last `zella_review_sql_fixes.sql:2241`; earlier `zella_invitation_hardening.sql:184`
- `zella_platform_admin_trigger`: last `zella_platform_roles_fix.sql:11`; earlier `zella_run_all.sql:2096, zella_workflows.sql:2094`
- `zella_platform_alert`: last `zella_alert_rules.sql:67`; earlier `zella_run_all.sql:1519, zella_workflows.sql:1517`
- `zella_queue_lead_reactivation`: last `baseline/05_functions_3.sql:2420`; earlier `zella_run_all.sql:897, zella_workflows.sql:895`
- `zella_record_activation_test`: last `baseline/05_functions_3.sql:2954`; earlier `zella_run_all.sql:1781, zella_workflows.sql:1779`
- `zella_record_callback_attempt`: last `baseline/05_functions_3.sql:3035`; earlier `zella_run_all.sql:322, zella_workflows.sql:320`
- `zella_record_consent`: last `zella_review_sql_fixes.sql:1943`; earlier `zella_automation_foundation.sql:306`
- `zella_record_email_event`: last `zella_review_sql_fixes.sql:2584`; earlier `zella_email_events.sql:28`
- `zella_record_email_event_signed`: last `zella_n8n_webhook_auth.sql:54`; earlier `zella_resend_signature.sql:34`
- `zella_record_file_cleanup`: last `zella_record_files_purge_retry.sql:16`; earlier `zella_record_files.sql:172`
- `zella_record_payment_result`: last `baseline/05_functions_3.sql:3304`; earlier `zella_run_all.sql:2039, zella_workflows.sql:2037`
- `zella_record_status_touches_trg`: last `zella_review_sql_fixes.sql:1388`; earlier `zella_customer_touches.sql:119`
- `zella_request_activation`: last `zella_owner_onboarding.sql:936`; earlier `zella_run_all.sql:1808, zella_workflows.sql:1806`
- `zella_resend_invitation`: last `zella_invitation_limits.sql:58`; earlier `zella_staff_invites_approvals.sql:41`
- `zella_resolve_platform_alerts`: last `baseline/05_functions_3.sql:4157`; earlier `zella_run_all.sql:1531, zella_workflows.sql:1529`
- `zella_retention_due`: last `baseline/05_functions_3.sql:4210`; earlier `zella_run_all.sql:1959, zella_workflows.sql:1957`
- `zella_save_record`: last `baseline/05_functions_4.sql:856`; earlier `zella_run_all.sql:2541, zella_industry_crm.sql:256`
- `zella_save_record_type`: last `baseline/05_functions_4.sql:867`; earlier `zella_run_all.sql:2589, zella_industry_crm.sql:304`
- `zella_sensitive_industry`: last `zella_industry_data.sql:166`; earlier `zella_call_content_privacy.sql:17, zella_review_sql_fixes.sql:1239`
- `zella_session_proved_email`: last `zella_review_sql_fixes.sql:2264`; earlier `zella_invitation_hardening.sql:28`
- `zella_set_alert_status`: last `baseline/05_functions_4.sql:1070`; earlier `zella_run_all.sql:1554, zella_workflows.sql:1552`
- `zella_set_industry_rules`: last `zella_review_sql_fixes.sql:585`; earlier `zella_industry_rule_list.sql:43`
- `zella_set_record_status`: last `baseline/05_functions_4.sql:1571`; earlier `zella_run_all.sql:2549, zella_industry_crm.sql:264`
- `zella_setting`: last `baseline/05_functions_4.sql:1609`; earlier `zella_run_all.sql:1482, zella_workflows.sql:1480`
- `zella_track_provisioning`: last `baseline/05_functions_4.sql:3083`; earlier `zella_run_all.sql:1894, zella_workflows.sql:1892`
- `zella_update_customer_request`: last `zella_review_sql_fixes.sql:1369`; earlier `zella_customer_requests.sql:75`
- `zella_verify_provisioning`: last `baseline/05_functions_4.sql:3527`; earlier `zella_run_all.sql:1906, zella_workflows.sql:1904`
