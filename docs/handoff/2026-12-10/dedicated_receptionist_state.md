# Dedicated receptionist build (D-276): state at handoff (9 Dec 2026)

Worktree: scratchpad/wtdr (currently on claude/dr-knowledge-cap). Main clone untouched (claude/event-dispatch).
DB template for tests: zdr_tpl (ZPG_TEMPLATE=zdr_tpl; built by tests/lib/build_live.sh; still current). Pass it to
every run: `ZPG_TEMPLATE=zdr_tpl tests/<x>/run.sh`. Suite: `ZPG_TEMPLATE=zdr_tpl ZTI_SUITE_DB=zdr_suite_<n> tests/tenant_isolation/suite.sh`.
Deno: scratchpad/denotool/node_modules/@deno/linux-x64-glibc/deno. oxlint: /home/user/zella-ai/web/node_modules/.bin/oxlint -c web/.oxlintrc.json
Plan: docs/superpowers/plans/2026-12-09-dedicated-receptionist.md. Spec: docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md.

| Step | Branch | PR | Head | State |
|---|---|---|---|---|
| A eval runner (AI-15) | claude/dedicated-receptionist-build | #759 (base claude/dedicated-receptionist-design) | 39a86485 | open; reviewer P2 1, P2 2, name_claim fixed; 38 + 15 tests green |
| B1 provider_deletions widen | claude/dr-provider-deletions-assistant | #760 (base #759's branch) | f1e1ecbe | open; 22 checks green |
| B2 knowledge cap | claude/dr-knowledge-cap | #761 (base #760 branch) | 80d2c634 (catalog label added) (v11 wording fixed: v11 IS in production since 9 Dec; cap takes effect once cap file applied) | open; 47 checks + 5 web tests green; owner decision "Owner/admin/manager only" recorded (D-276 note, PRODUCT, MEMORY); page gated by web/src/knowledgeRoles.js |
| B3a (2c part 1) tables + switch + scope | claude/dr-business-assistants | #762 | 1fce7b76 | open; 59/59 on zdrp_tpl and zdr_tpl (catalog check covers both) |
| B3b (2c part 2) queue | claude/dr-assistant-queue | #763 | 4d0d774d | open; 81/81 on zdrp_tpl. Re-pin: scratchpad/zdrq_fill.sh |
| B3c (2c part 3) routing | claude/dr-receptionist-calls | #764 | 6191c727 | open; RE-PINNED on prod for_call c53f11fc -> 957aceb4; 44/44 on zdrp_tpl. Re-pin: scratchpad/zdrc_fill.sh (uses zdrp_tpl) |
| C1 (step 3.1) voice-rules saved branch | claude/dr-voice-rules-saved | #765 (base #764) | 46b0fcce | open; 49 deno tests |
| C2 (step 3.2) SQL worker support + assistant-sync fn | claude/dr-assistant-sync | #766 (base #765) | ee7cd9de | open; 16 deno + run.sh 44 (incl 14 e2e) + suite file. Re-pin: scratchpad/zw_fill.sh; e2e debug: scratchpad/zw_e2e_debug.sh |
| C3 provider-deletions assistant | claude/dr-provider-deletions-assistants | #767 (base #766) | b9b86b39 | open; 16 deno + tests/provider_deletions_assistant_worker/run.sh (e2e) |
| C4 outbound own assistant + number (SQL + n8n call-plan) | claude/dr-outbound-own-assistant | #768 (base #767) | 35d31f4f | open; run.sh 30 + suite file + n8n 559. Re-pin: scratchpad/zo_fill.sh |
| D screens (mock-up first, D-227) | - | - | - | not started |

## Rules for every later file (reviewer, 9 Dec)
- Each SQL file AND rollback: read committed check (ISOLATION_REQUIRED) + pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0)) + lock_timeout.
- Tests: tests/lib/name_claim.sh (zclaim_init "$DB" "$ZPG_TEMPLATE"; zclaim_build; end with ZCLAIM_STATUS=$?; exit). Run-unique DB and template defaults, never zlive.
  Never a bare `wait` (it waits for the claim session too): `wait "$PID"`.
- string_agg ... order by the value, never `order by 1`.
- md5 guards: write with __MD5_X__ placeholders, apply on a scratch copy of zdr_tpl, fill from pg_get_functiondef.
- Rollback column checks after a first rollback: use dynamic SQL (column may be gone).
- #753 not merged: docs go to docs/admin/DEPLOY_ORDER.md section "Dedicated receptionist (owner decision D-276...)" (steps 1-3 there now),
  docs/MEMORY.md §5 entries, SCHEMA_STATUS rows after zella_ai_model_gate.sql's row.

## B3 design notes (from the plan and spec §3, §4)
- live_switch_catalog does NOT exist in production (sql/zella_live_switches.sql not applied): insert the catalog row only `if to_regclass('public.live_switch_catalog') is not null`; always insert platform_settings dedicated_receptionist_live=false, dedicated_receptionist_scope={"mode":"pilot","business_ids":[]}, assistant_sync_per_minute=30 (record them so the rollback removes only them).
- payment_stop_tables exists in production (table_name, guarded, why): add business_assistants and business_assistant_events as guarded=false, "server record".
- business_assistants / business_assistant_events exactly per spec §4.1/§4.2; RLS on, no member policy, zella_mfa_required restrictive policy (copy from another table's pg_policies), revoke from anon/authenticated.
- Functions: zella_assistant_in_scope, _mark_wanted, _mark_dirty (debounce 60 s / 10 s publish), _sync_claim (<=20, SKIP LOCKED, claim_token, in_flight_generation), _sync_dispatch (go / dry_run when switch off / stale), _sync_result (§3.6 table: 2xx, 400/422, 401/403, 404, 429, 5xx before/after go, unknown; back-off 1m,5m,15m,1h,6h; dead_letter at 10; sending > 10 min -> unknown), admin reads + requeue + scope setter (audited).
- The stable payload: PR C introduces zella_assistant_parts; for B3 desired_hash can be md5 of zella_assistant_config(b)->'assistant' (same as the eval runner) and swapped in PR C.
- Tests: spec §8.1 rows that need only the database; §8.2 hash/pinning/idempotency.

## Open provider facts (spec §12, C1-C8)
None blocked A, B1 or B2. B3 needs none (switch off = dry run). PR C's fake-Vapi tests need none; C6 (fields Vapi fills
with defaults) and C4 (PATCH during a call) are only confirmed at the owner's §7.3 steps 5-8, each a real call the owner approves.

## 2c split (this session)
- 2c-a #762: business_assistants has extra work columns: in_flight_operation/hash/version_id/payload, sent_at, reconcile_reads, verify_due_at. Events kinds add wanted, lost, deferred.
- catalog.json drift check fails on base (10 pre-existing, incl. #761's knowledge_limit_contract_missing); label new audit actions/alert kinds in each PR.
- platform_role_permissions empty in tpl; roles are a fixed check list (support_admin, platform_operations, read_only_admin...). tests/dedicated_receptionist/fixtures.sql grants businesses.view / ai.configure.
- 2c-b: queue test fixture tests/assistant_sync_queue/fixtures.sql makes A/B/C ready_to_send (model read from zella_assistant_config's list at run time; no model id). Tests must release unused envelopes (cl1 helper).
- 2c-c plan: sql/zella_dedicated_receptionist_calls.sql: zella_assistant_parts (stable + variables zella_today/zella_notices, Liquid raw escaping), zella_assistant_config keeps exact answer, desired hash -> md5(parts.stable) (replace zella_assistant_desired, md5-guarded), for_call saved branch (prod md5 03ee44c3; also ebf1f0cc if payment_stop_calls applied), assistant_deliveries delivery_mode + assistant_row, delivery_status copy code.
- 2c-c facts: production for_call 03ee44c3 -> mine 57008718; desired part2 85bf30f4 -> mine 23980fb8. Production prompt = b1's zella_no_card_details (brain_prompt 291dd344, PAYMENT block last) + b3's closures_local_day (brain_context dc1b2a02); repo files identical. zdr_tpl is OLDER than prod (b1_part2, b2*, b3_part2-4 don't apply on it).
- Step 3 must: voice-rules assistantReply branch {assistant_id uuid + string variables} -> {assistantId, assistantOverrides:{variableValues}} (logic_test vs SDK ServerMessageResponseAssistantRequest); assistant-sync fn uses claim/dispatch/result; echo hash = md5 of Vapi answer projected onto sent key paths; orphan sweep needs a DB fn to queue orphan deletion (reason 'orphan'); outbound zella_call_config(business, number) + claims held assistant_not_ready.
- Provider facts open: C5, C9 (raw tags honoured in saved prompt; Liquid in firstMessage), C6, C4.

## Note from a second builder (9 Dec, about 19:25 UTC): two builders collided
A second builder was started on the same Task 1 while another one was still active in scratchpad/wtdr. The second one
edited NO repository file and made no commit or push. It did rebuild template zdrp_tpl once (wtdr's build_live plus
19 record-manifest files plus the 98 of final.txt, script scratchpad/dr2/build_prod_tpl.sh) at about 19:23, at the
same time as the other builder's zdrp_build.sh. Result checked: 256 groups / 6530 items / 5020a1bb, for_call c53f11fc,
but its comment stamp is now wtdr's inputs (6a66de73de79), not the record worktree's. Rebuild it if your runs need your stamp.
Findings: #759 to #763's SQL all apply on that base and change no function production has; only #764 needs the re-pin.
The second builder stopped to avoid two writers on one branch.

## Re-pin of #764 (this builder, 9 Dec evening)
- TEST TEMPLATE: use ZPG_TEMPLATE=zdrp_tpl (production-equal: record worktree scratchpad/wt-record-9dec-pm build_live + 98 files of dp9/max/final.txt; fingerprint 256/6530/5020a1bb via wt-record-9dec-pm/sql/live/fingerprint.sql; for_call c53f11fc; brain_prompt 291dd344; brain_context dc1b2a02). Stamped with wtdr inputs 6a66de73de79 so wtdr's build_live reuses it. Rebuild script: scratchpad/zdrp_build.sh (its first build step flaked once; running build_live alone then applying the 98 worked). zdr_tpl is STALE (built from wtdr's MANIFEST: for_call 03ee44c3 = zella_call_limits version).
- Suite on zdrp_tpl: all 11 test files pass; 2 'FAIL apply' lines come from #761's knowledge_cap suite header re-applying zella_admin_plans_page/pricing_v11 (already in prod). Reported to coordinator; not changed.
- Tomorrow simulation in tests/dedicated_receptionist_calls/run.sh: srv "<sql>" tomorrow renames zella_brain_closures and wraps it with +1 day inside a rolled-back transaction.
- PR bodies updated: #764 has the owner's §7.3 checklist (C5, C9a, C9b, C4, C6) and the production-equal template note.
- NEXT: step 3 (fake Vapi only), not started. See the 'Step 3 must' notes above.
- #761 body now notes the 2 expected suite apply-step FAILs (coordinator: leave #761's header; they clear when the deploy-record PR updates main's MANIFEST).
- #764 accepted by the coordinator at 6191c727 (9 Dec evening).
- STOPPED CLEANLY before step 3 (context). Step 3 = new branch from claude/dr-receptionist-calls: web/supabase/functions/assistant-sync (index.ts, logic.ts, vapi.ts, Deno tests with an injected fake Vapi and VAPI_API_BASE local fake server; spec §8.3 table), provider-deletions learns object_kind 'assistant' (GET metadata zella_business_id check -> not_ours), voice-rules assistantReply saved branch, a DB fn to queue orphan deletions (reason 'orphan'), outbound zella_call_config(business, number) + claims held 'assistant_not_ready'. Deno binary: scratchpad/denotool/node_modules/@deno/linux-x64-glibc/deno. Tests on ZPG_TEMPLATE=zdrp_tpl.

## Third builder (step 3), 9 Dec night
- Scratch exploration DB zdr3x_7750 dropped.
- C2 plan: sql/zella_assistant_sync_worker.sql = claim patch (verify envelope carries synced_payload so the worker can
  project the echo hash), zella_assistant_queue_orphans(jsonb) (reason orphan; keeps in-flight creates by row+create key,
  ids any row holds, < 1 h old; switch off -> nothing), zella_provider_deletion_assistant_check(uuid,bigint,text)
  (not_ours unless metadata business = row business, or the row's business is gone; never an id an active row holds;
  urgent alert). provider-deletions records not_ours as failed 'not_ours' (prod result fn unchanged).
- C4 plan: zella_call_config(uuid,text) + claims release held items in SQL (zella_release_call 'assistant_not_ready', 15 min).
- STEP 3 DONE (9 Dec night): #765 voice-rules, #766 assistant-sync + SQL, #767 provider-deletions, #768 outbound.
  Whole stack on #768: suite 13/13 test files pass (+ the 2 known #761 apply FAILs); queue 81, calls 44, dr 59, pd 22.
- Open for the owner: outgoing-call prompt section (AI-15) before calls_live + switch together; metadata.zella_env not in
  payload (VEN-2: separate Vapi orgs); schedules for assistant-sync (every minute, daily orphans) are a separate approval;
  provider facts C4, C5, C6, C9 still need the §7.3 real-call steps.
- NEXT: D screens (mock-up first, D-227).
- C5 (owner direction: event-based, 15-min safety sweep): claude/dr-assistant-sync-events, PR on top of #768, head 3768adc7.
  sql/zella_assistant_sync_wake.sql (mark_wanted/mark_dirty kick net.http_post once per debounced moment, Vault secret,
  wake log dedupe; safety net counts through indexes, no call when nothing due; 2 cron jobs created off). Edge: X-Zella-Secret
  + not_before -> 202 + waitUntil. Tests: assistant_sync_wake/run.sh 33, wake_test.ts 3. Re-pin: scratchpad/zk_fill.sh.
  Open: confirm waitUntil keeps a task alive 70 s. STOPPED after C5 (screens not started, need mock-up + owner approval).
