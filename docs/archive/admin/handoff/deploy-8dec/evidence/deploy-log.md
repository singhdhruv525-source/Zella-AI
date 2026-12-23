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
