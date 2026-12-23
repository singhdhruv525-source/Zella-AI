## Card 01: zella_rollback_approvals (applied 8 Dec 2026, migration version 20261208180927)
- Owner approved card 01 only (AskUserQuestion, "Apply card 01").
- Pre-check (read only): last migration 20261207185529; the three functions and the table were absent; archive rows 0. File md5 de733801, rollback md5 576b8229 on main c76b7c55.
- Applied via apply_migration with the exact file text.
- Post-check (read only): zella_rollback_owner 1f8da0f7 {postgres=X}; zella_rollback_approve 4772fd23 {postgres=X,service_role=X}; zella_rollback_approval_use b28d1dba {postgres=X}; rows 0; RLS on; table ACL postgres only; 0 policies; 2 indexes and 5 constraints as expected. All match.
## Card 02a: zella_shared_number_stop (applied 8 Dec 2026, migration version 20261208181205)
- Owner approved card 02a only. Pre-check: last migration was 20261208180927 (card 01); the 5 functions and the table were absent; archive 0. File md5 bcb6cac0, rollback 7c4ca5ce.
- Post-check: all 5 md5s match (cc0ecaaf, 8ae0ce00, 32b4edd2, fef9a91b, 0276cafa), each {postgres=X,service_role=X}; 2 indexes, 3 constraints and the zella_mfa_required policy; RLS on; ACL postgres plus service_role=r; 0 rows. The non-ASCII … is proven by zella_shared_number_stop's md5 matching.
- 02b (n8n Event Router) not done; it needs its own approval.
## Card 02b: held (8 Dec). The production Event Router yBVspRA9h5Xc5hj0 is inactive, last updated 2026-11-26; its update waits for the owner.
## Card 03: zella_callback_call_tenant_fk (applied 8 Dec 2026, migration version 20261208181946)
- Owner approved. Pre-check: last migration 20261208181205; guard absent; archive 0; calls all answered (5), 0 callbacks, 0 long transactions, 0 mismatches. md5s 55a9a918 / 471a8af3.
- Post-check: guard 0b6f431f {postgres=X}; FK validated with the exact definition; both indexes present; trigger exact and enabled O; counts unchanged (5/0).
## Card 04 (8 Dec 2026): 04a, 04b and 04d applied; 04c held (production's zella_accept_my_invitations is 13e7b4a7, so its guard needs a reviewed PR)
- Owner approved 04a, 04b and 04d. The pre-check matched every expected md5, md5(prosrc) and the archive (0).
- Backup: 04b and 04d archived the replaced definitions in zella_function_archive (verified: 1f3faa7e, f0d8cf10, a41d5ac3). 04a is a replace() edit whose rollback reverses it by exact text; production's prosrc md5s before were 0d312980 / 3f9b6249.
- 04a 20261208182039: call_schedule_callback 6297b2b4 (src 576590b4), staff_create_callback 81554793 (src fcd4d5c0); grants unchanged.
- 04b 20261208182105: receive_inbound_email 6a50df02; grants unchanged.
- 04d 20261208182137: check_code d3cffaba, claim 194a80a2 (grants unchanged), attempt_allowed 5a6ad3f6 {postgres=X}.
## Card 05 (8 Dec 2026)
- 05a: provider-deletions edge v6 → v7 (main's index.ts and deno.json; verify_jwt false as before). The old v6 code is saved in backup/05/prod_index_v6.ts (= repo f55534e7).
- Waited 10 minutes.
- 05b, first try: timed out on the Supabase confirmation prompt; verified not applied. Owner resent and confirmed: migration 20261208184950.
- Post-check: hold_place c9e35888; dispatch acf22a8d; hold_trg 2f6c7de3; result(4) f7d5757a; result(3) 677951d7; retry 556be9cb; claim 0442e14b. Grants as expected; check constraint has cancelled and dead_letter; trigger enabled; 4 columns; archive holds 36b79849/aa01a2b3/e4051e6c; 0 held queued rows; vapi_deletion_live false.
## Card 06: zella_admin_member_role (applied 8 Dec 2026, migration version 20261208185125). Pre-check: function absent, archive 0, md5s 8b561a72/cd7c59e9. Post-check: 0d66fadd {postgres=X,service_role=X}.
## Card 07: zella_tenant_mismatch_log (applied 8 Dec 2026, migration version 20261208190956, after two prompt timeouts). Post-check: the 5 md5s and grants match; table fingerprint b597dc27; 0 rows.
## Card 08: zella_dispatch_destination (applied 8 Dec 2026, migration version 20261208191217)
- Pre-check: history 0|0; 0 queued; calls all answered; 0 long transactions; md5s bd9e5360/c8f0f925.
- Post-check: md5s match (0b8f40ab, 7cbefabb, 4f212ddb); triggers on sms_messages and email_messages, enabled O.
- DIFFERENCE: grants are {postgres=X,service_role=X}; the card expected postgres only. Cause: production's default privileges grant EXECUTE to service_role on new public functions, and the file revokes only from public, anon and authenticated (the isolated copy has no such default). Effect: the server role can call the read-only check, the formatter, and the trigger function (which errors when called directly). No tenant exposure, because service_role is already the server's full-access role. Fix: a small version-guarded follow-up file that revokes from service_role. No rollback needed.
## Card 09: zella_auto_reload_cap_max (applied 8 Dec 2026, migration version 20261208191503)
- Post-check: save aa86e2cf, cap_max_for 3ef46658, cap_max 6a258828, admin_set 0838d760; function grants as expected; archive a040212d; RLS on; 4 constraints.
- DIFFERENCE (same cause as card 08): the auto_reload_cap_overrides table ACL gives service_role arwdDxtm (production default privileges) instead of select only. Follow-up: revoke insert/update/delete/truncate/references/trigger from service_role.
## Card 10: zella_calls_at_same_time (applied 8 Dec 2026, migration version 20261208191640). Post-check: assistant_for_call c53f11fc, call_limit 570a103e, admin_set 6aa174e6, reasons 8e80ca89; grants as expected; table ACL postgres only; RLS on and not forced; restrictive mfa policy only; archive 03ee44c3. All match.
## Card 11: zella_preset_field_privacy (applied 8 Dec 2026, migration version 20261208191859). Post-check: trg 6edeece1 {postgres=X}, copy c2a71db3 {postgres=X,service_role=X}, trigger exact and enabled. All match.
## Card 12: zella_checkout_never_sent (applied 8 Dec 2026, migration version 20261208192223). Post-check: 5 md5s and grants match; 3 indexes, 4 constraints, restrictive policy; table ACL postgres only; RLS on. All match.
## Card 13: zella_merge_ledger (applied 8 Dec 2026, migration version 20261208192357; 13a skipped because customers has 2 rows, 160 kB)
- Post-check: evidence_time 4be8b3fa and marker_time f4a0da98, both {postgres=X}; customers_business_id_id_key UNIQUE (business_id, id), valid; 4 constraints; ACL postgres only; RLS on; 4 archive "created" rows.
## Summary 8 Dec 2026: 15 migrations applied today (cards 01, 02a, 03, 04a/b/d, 05b, 06 to 13) plus the provider-deletions edge v7 (05a). Held: 02b (router inactive) and 04c (production md5 13e7b4a7 needs a reviewed PR). Grant follow-ups: card 08 functions and the card 09 table (service_role default privileges).

## 9 Dec 2026: zella_industry_identity (owner: "Apply step 1 now")
- File: sql/zella_industry_identity.sql from origin/main (md5 of file 8cc3de6f9f3efe648e7025392f1749e9), applied as migration
  zella_industry_identity, version 20261209051404, with `set lock_timeout = '2s'` before begin (no change to the file).
- Before: industries 28, identity column absent, none of the 4 functions present, no long transactions; prerequisites
  zella_admin_require and zella_admin_audit present. Isolated test first: tests/industry_identity/run.sh 0 failed.
- After: 28 industries, 28 seeded identities, 0 with ink under 4.5:1 on tint, industries_identity_shape check present,
  functions zella_admin_industry_identity_save=401eec69, zella_contrast_ratio=f54b3c77, zella_industry_identity_seed=e6c5aaae,
  zella_industry_identity_valid=68c3b977 (all match the file's pins). Rollback: sql/rollback/zella_industry_identity_rollback.sql.

## 9 Dec 2026 pm — Batch 1 (owner approved "Yes, preflight + Batch 1")
- Card 0 preflight (read only): PG 170006; last migration 20261209051404 zella_industry_identity; fingerprint 256 groups / 5071 items / agg 3e610c3c03baeb94a15594ebc2cea69b (= #750's 9 Dec capture); section E md5s and ACLs as expected; arco ACL as expected; absent objects absent; audit_logs policies as expected; archive 0, migration_values 0; every *_live false; busy 0. Default ACL (public, postgres): functions {postgres,service_role}, tables {postgres,service_role} — A3 restores grants exactly, so no effect.
- A1 zella_service_role_default_grants (file md5 2b6f318e…, origin/main): applied as migration 20261209103311. Post-check: 3 functions md5 unchanged, each {postgres=X/postgres}; table {postgres=arwdDxtm/postgres,service_role=r/postgres}; zella_migration_values 'revoked' records 3 functions + DELETE,INSERT,REFERENCES,TRIGGER,TRUNCATE,UPDATE,MAINTAIN, grantor postgres, nothing grantable. PASS.
- A2 zella_plan_audit_member_reads (file md5 889e82ce…): pre-check policies/rls/archive/busy as expected. Applied as migration 20261209103428. Post-check: 4 policies, zella_audit_hide_plan_saves f 11e1e112…, zella_audit_billing_roles f b1b5e9c5…, two old unchanged; zella_security_log md5 ac7e2be9…, grants unchanged; archive one row (security_log, 7a694e75…). PASS.
- A3 zella_delivery_summary_outcomes (file md5 8a42ed62…): pre-check md5 39670a0a…, acl {postgres=X,service_role=X,authenticated=X}, archive/mv 0. Applied as migration 20261209103654. Post-check: md5 ad61819d…; acl {postgres=X/postgres,authenticated=X/postgres,service_role=X/postgres} (same set); archive one row 39670a0a…; migration_values key acl. PASS.
- After Batch 1, production fingerprint (read only): 256 groups, 5073 items, agg 4490c7663f37c08f27feffa5cd5f6814. Record PR (MANIFEST + fingerprint + SCHEMA_STATUS + MEMORY) still to do, on top of #750.

## 9 Dec pm, max deploy B1 (owner approved "Yes, all 5 batches (Recommended)"): STOPPED after file 1
- Pre-check (read only): last migration 20261209103654 zella_delivery_summary_outcomes; busy 0; fingerprint 256 / 5073 / 4490c7663f37c08f27feffa5cd5f6814 (scratchpad/fpq.sql). All as expected.
- Files from git b53172dc8:sql/<name>.sql. The plan lists no per-file md5s; each apply is checked by md5 of the text stored in supabase_migrations.schema_migrations.statements against the file (trailing newline trimmed, plus the lock_timeout prefix where added).
- 1 zella_event_dispatch (file md5 e4685630…; own lock_timeout, no prefix): applied as migration 20261209122354. Stored text md5 e4fbfde7… = file. zella_kick_dispatch() a1ac376f… (= file's pin); 8 zella_kick_dispatch triggers, all D (off). PASS.
- 2 zella_business_email (file md5 92623321…, with `set lock_timeout = '5s';` prefix, expected stored md5 f0a48664…): apply_migration TIMED OUT after 230 s on the Supabase confirmation prompt (no answer). Verified read only: NOT applied (no migration after 20261209122354, business_email_senders absent, 0 zella_business_email* functions, 0 new settings).
- Files 3 to 13 not applied. No post-batch fingerprint taken (batch incomplete; expected to differ from both 5073 and 5189). No rollback done.
- Next: owner resends/confirms zella_business_email, then files 3 to 13 continue in order.

## 9 Dec pm, max deploy B1 (files 2 to 13, owner chose "One prompt per batch"): PASS
- Pre-check (read only): last migration 20261209122354 zella_event_dispatch; busy 0; business_email_senders absent; 0 zella_business_email* functions; every *_live false. As expected.
- Built by script (scratchpad/build_b1.py) from git b53172dc8:sql/<name>.sql: `set lock_timeout = '5s';` once at the top of each part, then per file `-- ==== file N: <name> (b53172dc8) ====` and the file exactly. Split at file boundaries at <= 150 KB. Each file keeps its own begin/commit.
- Part 1 = scratchpad/deploy-plan/b1_part1.sql, files 2 to 10 (zella_business_email, zella_business_email_mailbox, zella_call_routing_conflict, zella_no_card_details, zella_business_email_caps, zella_business_email_mailbox_link, zella_business_email_pending_domains, zella_business_staff_notes, zella_go_live_payment_wording); 148256 bytes, file md5 4457c861461898f912f16b149912d243. Applied as migration 20261209123929 zella_max_b1_part1; stored statement md5 4457c861461898f912f16b149912d243 = file.
- Part 2 = scratchpad/deploy-plan/b1_part2.sql, files 11 to 13 (zella_admin_industry_reads, zella_admin_businesses_page, zella_admin_setup_state); 49999 bytes, file md5 051d9346c7e3ecd6cc1b80780cec3a42. Applied as migration 20261209124427 zella_max_b1_part2; stored statement md5 051d9346c7e3ecd6cc1b80780cec3a42 = file.
- Post-check (read only): fingerprint (scratchpad/fpq.sql) 256 / 5189 / 49b3826cc554315750fef9857d2a8442 = expected. postcheck-b1.txt: 41 of 41 signatures found, 41 of 41 md5s match (incl. zella_business_for_number(text,text,uuid) 5f066cb575f536698873724a6e4b65ef, zella_kick_dispatch() a1ac376f...). Every *_live still false (15 keys); cron zella_business_email_pending_domains created inactive; busy 0.
- No switches, no sends, no rollback. B1 complete; B2 not started.

## 9 Dec pm, max deploy B2 (files 14 to 29, owner chose "One prompt per batch"): STOPPED after part 1 of 4 (operator context limit, no error)
- Pre-check (read only): last migration 20261209124427 zella_max_b1_part2; busy 0; every *_live false (15 keys); fingerprint (scratchpad/fpq.sql) 256 / 5189 / 49b3826cc554315750fef9857d2a8442. All as expected. Counts before: greeting audit rows 0, pricing.catalog_published 0, pricing_catalog_versions and billing_discount_policy absent.
- Built by script (scratchpad/build_b2.py, build_b1.py with the range set to files 14 to 29) from git b53172dc8:sql/<name>.sql, the same format as B1. Split at file boundaries at <= 150 KB:
  - part 1 = b2_part1.sql, files 14 to 20 (zella_customer_timezone, zella_reminder_times, zella_greeting_brand, zella_usage_month, zella_cancellations_job, zella_admin_documents, zella_admin_plans_page); 102149 bytes, md5 aa5de9daade9dd7bb3f4571a74fdee80.
  - part 2 = b2_part2.sql, files 21 to 24 (zella_pricing_v11, zella_offers_owner_only, zella_offer_payment_confirm, zella_plan_discount_rule); 135342 bytes, md5 3fb7d929ad74da777cff5d620688e5d1.
  - part 3 = b2_part3.sql, files 25 to 28 (zella_plan_catalog_lock, zella_plans_offers_reads, zella_discount_controls, zella_pricing_versions); 141131 bytes, md5 d57fbfea619f5f1e2a0aeb3e3daf57a0.
  - part 4 = b2_part4.sql, file 29 (zella_plan_step_guard); 49439 bytes, md5 e76f7dcc2162eeba895b98e8ddb182d7.
- Part 1 applied as migration 20261209125535 zella_max_b2_part1; stored statement md5 aa5de9daade9dd7bb3f4571a74fdee80 = file (102149 chars).
- Parts 2 to 4 NOT applied: the operator agent could not read part 2 (about 56k tokens) and pass it unchanged in the context it had left, so it stopped rather than pass partial or retyped text. Nothing failed.
- State after part 1 (read only): no migration after 20261209125535; pricing_catalog_versions absent (file 21 not started); the 7 part 1 functions are present; zella_claim_reminders(integer,text) cbe05693c4237422400b37b7abe4dff2 and zella_entitlement_allows(uuid,text,numeric) 07da4511fcc637e856e9ba3ac1835937 (= plan key md5s); cron zella_cancellations_due created inactive; every *_live still false (15 keys); busy 0.
- Data counts (counts only): greetings in "Zella Voice" in full: 28 industry defaults (industry.greeting_rebranded) and 1 draft business (receptionist.greeting_rebranded). The price list v11 and the discount threshold 0 are not applied yet (files 21 and 29).
- No post-batch fingerprint check (the batch is incomplete). No rollback. Next: a fresh operator applies b2_part2, b2_part3 and b2_part4 in order (the files are already built; check their md5s first), then runs the full B2 post-check (256 / 5473 / bf9da7a3008f1683aed2360f24f06a64, postcheck-b2.txt).

## 9 Dec pm, max deploy B2 part 2 (files 21 to 24): PASS
- File check: b2_part2.sql md5 3fb7d929ad74da777cff5d620688e5d1, 135342 bytes, as built. Read in full and passed unchanged.
- Pre-check (read only): last migration 20261209125535 zella_max_b2_part1; busy 0; every *_live false (15 keys); pricing_catalog_versions absent. As expected. (The Supabase endpoint returned Bad Gateway on 3 of the read-only pre-check calls; each was simply re-run and answered.)
- Applied as migration 20261209130435 zella_max_b2_part2 (files 21 to 24: zella_pricing_v11, zella_offers_owner_only, zella_offer_payment_confirm, zella_plan_discount_rule); apply_migration returned success. Stored statement md5 3fb7d929ad74da777cff5d620688e5d1 = file (1 statement, 135342 chars).
- Post-check (read only, counts only): pricing_catalog_versions, billing_discount_policy and discount_approvals exist; catalog versions 1, plans 4, add-ons and packs 40, automations 44, policy rows 1, pricing.catalog_published audit rows 1. Every *_live still false (15 keys); busy 0.
- The in-file postflight md5 guards (each file raises VERSION_MISMATCH otherwise) passed, since the migration committed.
- No switches, no sends, no rollback. Next: b2_part3 (md5 d57fbfea619f5f1e2a0aeb3e3daf57a0), then b2_part4, then the full B2 post-check.

## 9 Dec pm, max deploy B2 part 3 (files 25 to 28): PASS
- File check: b2_part3.sql md5 d57fbfea619f5f1e2a0aeb3e3daf57a0, 141131 bytes, 1771 lines, as built (plain ASCII, no tabs, CRs or trailing spaces). Read in full and passed unchanged.
- Pre-check (read only): last migration 20261209130435 zella_max_b2_part2; busy 0; every *_live false (15 keys). As expected.
- Applied as migration 20261209131409 zella_max_b2_part3 (files 25 to 28: zella_plan_catalog_lock, zella_plans_offers_reads, zella_discount_controls, zella_pricing_versions); apply_migration returned success (no Bad Gateway). Stored statement md5 d57fbfea619f5f1e2a0aeb3e3daf57a0 = file (1 statement, 141131 chars).
- The in-file postflight md5 guards (VERSION_MISMATCH otherwise) passed, since the migration committed.
- Post-check (read only, counts only): no migration after 20261209131409; custom_plan_requests and price_change_notices exist (0 rows each); zella_function_archive rows for the four files 12; pricing catalog versions 1. Every *_live still false (15 keys); busy 0.
- No switches, no sends, no rollback. Next: b2_part4 (md5 e76f7dcc2162eeba895b98e8ddb182d7), then the full B2 post-check (256 / 5473 / bf9da7a3008f1683aed2360f24f06a64, postcheck-b2.txt).

## 9 Dec pm, B2 part 4 and B2 post-check: PASS
- File check: b2_part4.sql md5 e76f7dcc2162eeba895b98e8ddb182d7, 49439 bytes, 564 lines, as built (ASCII except two section signs in a comment). Read in full and passed unchanged.
- Pre-check (read only): last migration 20261209131409 zella_max_b2_part3; busy 0; every *_live false (15 keys). As expected. Before the apply, 1 discount policy row had a threshold other than 0 (counts only).
- Applied as migration 20261209132112 zella_max_b2_part4 (file 29: zella_plan_step_guard). apply_migration returned success with no Bad Gateway. The stored statement md5 e76f7dcc2162eeba895b98e8ddb182d7 matches the file (1 statement, 49437 chars).
- The in-file PATCH_FAILED guards passed (every function is this file's version, threshold 0), since the migration committed.
- Full B2 post-check (read only):
  - fingerprint (scratchpad/fpq.sql): 256 / 5473 / bf9da7a3008f1683aed2360f24f06a64, matching the expected value;
  - postcheck-b2.txt: all 98 of 98 signature|md5 pairs match, checked in one query, with no mismatches or missing functions;
  - every *_live is still false (15 keys); busy 0; no migration after 20261209132112.
- Discount approval threshold (counts only): 1 row changed to 0. 1 policy row is now at 0 and 0 are not at 0. The previous value is archived (1 data row; 10 zella_plan_step_guard archive rows in total).
- No switches, no sends, no rollback. Batch B2 is complete.

## 9 Dec pm, max deploy B3 part 1 (files 30 to 36): STOP (apply returned Bad Gateway, nothing applied)
- File check: b3_part1.sql md5 e4acf6072c986e0fd561d0a1575b7481 = parts.md5, 139573 bytes, 1777 lines. Read in full and passed unchanged.
- Pre-check (read only): last migration 20261209132112 zella_max_b2_part4; busy 0; every *_live false (15 keys). As expected.
- apply_migration zella_max_b3_part1 returned "Bad Gateway" (outcome unknown). Not retried (OPERATOR step 4).
- Post-check (read only): no migration after 20261209132112 in schema_migrations (so no stored md5); none of the part's objects exist (texting_registrations, platform_access_requests, live_switch_catalog, zella_brain_closures, zella_us_e164, platform_partner all absent); 0 zella_function_archive rows for the part's migrations; 0 non-idle sessions; busy 0; every *_live still false (15 keys). Conclusion: the migration did not run; the database is unchanged.
- No switches, no sends, no rollback. Next: the owner or main decides whether to re-send b3_part1 unchanged.

## 9 Dec pm, max deploy B3 part 1 (files 30 to 36), second send: STOP (confirmation prompt not answered, nothing applied)
- File check: b3_part1.sql md5 e4acf6072c986e0fd561d0a1575b7481 = parts.md5, 139573 bytes, 1777 lines (no tabs, CRs or trailing spaces; one non-ASCII sign in a comment). Read in full and passed unchanged.
- Pre-check (read only): last migration 20261209132112 zella_max_b2_part4; busy 0; every *_live false (15 keys); texting_registrations, live_switch_catalog and platform_access_requests absent. As expected.
- Told main "ready, confirm prompt coming", then sent apply_migration zella_max_b3_part1. It timed out after 230 s because the server's confirmation question got no answer. Not retried (OPERATOR step 4).
- Post-check (read only): no migration after 20261209132112; 0 schema_migrations rows named zella_max_b3_part1 (so no stored md5); none of the part's objects exist (texting_registrations, platform_access_requests, live_switch_catalog, zella_brain_closures, zella_us_e164, platform_partner); 0 zella_function_archive rows for the part's migrations; busy 0; every *_live still false (15 keys). Conclusion: the migration did not run; the database is unchanged.
- No switches, no sends, no rollback. Next: re-send b3_part1 unchanged when the owner is ready to answer the confirmation prompt.

## 9 Dec pm, max deploy B3 part 1 (files 30 to 36), third send: STOP (confirmation prompt not answered again, nothing applied)
- File check: b3_part1.sql md5 e4acf6072c986e0fd561d0a1575b7481 = parts.md5, 139573 bytes, 1777 lines. Read in full and passed unchanged.
- Pre-check (read only): last migration 20261209132112 zella_max_b2_part4, none after; busy 0; every *_live false (15 keys); texting_registrations, live_switch_catalog and platform_access_requests absent. As expected.
- Told main "ready, confirm prompt coming", then sent apply_migration zella_max_b3_part1. It timed out after 230 s: the server's confirmation question got no answer. Not retried (OPERATOR step 4).
- Post-check (read only): no migration after 20261209132112; 0 schema_migrations rows named zella_max_b3_part1 (so no stored md5); none of the part's objects exist (texting_registrations, platform_access_requests, live_switch_catalog, platform_partner, zella_brain_closures, zella_us_e164); 0 zella_function_archive rows for the part's migrations; busy 0; every *_live still false (15 keys). Conclusion: the migration did not run; the database is unchanged.
- No switches, no sends, no rollback. Next: the confirmation prompt is not reaching the owner (or not being answered in time); main and the owner need to fix that before a fourth send.

## 9 Dec pm, max deploy B3 part 1 (files 30 to 36), fourth send: STOP (confirmation prompt not answered again, nothing applied)
- File check: b3_part1.sql md5 e4acf6072c986e0fd561d0a1575b7481 = parts.md5, 139573 bytes, 1777 lines. Read in full and passed unchanged.
- Pre-check (read only): last migration 20261209132112 zella_max_b2_part4; busy 0; every *_live false (15 keys); texting_registrations, live_switch_catalog and platform_access_requests absent. As expected.
- Told main "b3_part1 ready (files 30-36), confirm prompt coming", then immediately sent apply_migration zella_max_b3_part1. It timed out after 230 s: the server's confirmation question got no answer. Not retried (OPERATOR step 4).
- Post-check (read only): last migration still 20261209132112; 0 schema_migrations rows named zella_max_b3_part1 (so no stored md5); none of the part's objects exist (texting_registrations, live_switch_catalog, platform_access_requests, platform_partner, zella_brain_closures, zella_us_e164); 0 zella_function_archive rows for the part's migrations; busy 0; every *_live still false (15 keys). Conclusion: the migration did not run; the database is unchanged.
- No switches, no sends, no rollback. Next: four sends have now timed out on the unanswered confirmation prompt; the prompt is not reaching the owner from this subagent. Consider having the main session (where the owner is watching) make the apply_migration call itself.
- 9 Dec pm, b3_part1 (files 30-36): applied by the owner in the Supabase SQL editor (no schema_migrations row). Coordinator read-only check: all 34 functions of the part present with the rehearsal md5s; texting_registrations, platform_access_requests, live_switch_catalog, platform_partner present; busy 0; all *_live false. PASS.
- 9 Dec pm, b3_part2 (files 37-44): applied by the owner in the SQL editor. Check: 42 functions present, 41 at the batch-final md5; zella_reservation_sync differs as expected (b3_part3 edits it again). busy 0, *_live all false. PASS.
- 9 Dec pm, b3_part3, b3_part4 and b4_part1 (files 45-59): applied by the owner in the SQL editor (no schema_migrations rows). The owner reported b4_part1's result as "pg advisory", which is the output of its last statement; its objects exist, and the file ends with commit after its own md5 checks.
  - Production fingerprint (scratchpad/fpq.sql): 256 / 6086 / a0331f6ac3296aaa4c2c289ff8fca68f. This differs from the B3 value (6041 / dd12a014) only because b4_part1 is also in.
  - Fresh isolated rehearsal (dp9/b4p1/fp.sh 57 59): after file 57, 6041 / dd12a014e3ead7bbecbbd0906d0c14e5 (= the plan's B3); after file 59, 256 / 6086 / a0331f6ac3296aaa4c2c289ff8fca68f (= production, exactly). Function count is 1544 in both.
  - Markers: b4_part2 to b5_part2 objects are absent. busy 0; every *_live false (16 keys; live_switch_catalog added one).
  - B3 PASS, b4_part1 PASS. Next: b4_part2.
- 9 Dec pm, b4_part2 (files 60-62) and b4_part3 (files 63-71): applied by the owner in the SQL editor ("pg advisory" = last statement's output).
  - Production fingerprint: 256 / 6284 / d2ac1a4b6d083173a0883f7f2565c53f.
  - Fresh isolated rehearsal (dp9/b4p3/fp.sh 62 71): after file 62, 6161 / 928d3b8b; after file 71, 256 / 6284 / d2ac1a4b6d083173a0883f7f2565c53f, which equals production exactly.
  - Markers: b4_part2 and b4_part3 objects present; b4_part4, b4_part5, b5_part1 and b5_part2 objects absent. busy 0; every *_live false.
  - PASS. Next: b4_part4.
- 9 Dec pm, b4_part4 (files 72+), b4_part5, b5_part1 and b5_part2: applied by the owner in the SQL editor. b4_part5 showed "Success. No rows returned" because its last statements are grants; it still ends with commit.
  - Production fingerprint: 256 / 6530 / 5020a1bbbcf2adee03aa55f46eac0e0d, which equals the plan's B5 (final) value exactly. This is the same as the rehearsal's final state for all 98 files.
  - Markers for b4_part4 to b5_part2 are all present. busy 0; every *_live false.
  - DEPLOY COMPLETE: all 98 files (B1 to B5) are in production. Next: the deploy-record PR (MANIFEST, fingerprint, SCHEMA_STATUS, MEMORY; note that #742 drops its edits to the applied files).
- 10 Dec early, group 1 part A: the owner deployed 5 edge functions from main 40d8e97ce with the CLI (--no-verify-jwt --use-api).
  - The 5 functions, all verify_jwt false and deployed at the same moment:
    - business-email v1 (new);
    - document-link v1 (new);
    - owner-provision-business v28;
    - platform-emails v9;
    - staff-invite v13.
  - Spot check: document-link's deployed index.ts and logic.ts match main (sizes, distinctive lines). Main has not moved since the checks.
  - Before the deploy: Deno tests 509/509 on main, every RPC and table exists in production, every *_live false.
  - Part B, the n8n Follow-up Emails import, is still pending: the workflow still has 15 nodes, last updated 26 Nov.
