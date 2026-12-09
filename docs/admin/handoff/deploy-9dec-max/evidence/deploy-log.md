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
