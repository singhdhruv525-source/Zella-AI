# Zella Voice dedicated receptionist: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task by task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build, in small stacked pull requests, everything D-276 needs before the owner's step 2 of the spec's §7.3:
the AI evaluation runner first (Q10), then the database layer, the `assistant-sync` worker against a fake Vapi, and the
CRM and admin screens. Nothing is applied, deployed or switched on.

**Architecture:** The database stays the only judge (`NN-6`). A server-only evaluation harness runs each business's
test questions through the real assistant payload (`zella_assistant_config`) and the real tool path
(`vapi-brain-tools.js` parsing and replies, `zella_ai_tool` in a rolled-back subtransaction) with a deterministic fake
model, and records the run in `ai_eval_runs`. The dedicated receptionist is a database-owned work queue
(`business_assistants`, `ARC-4`) drained by one server-only edge function that holds the Vapi key; every test uses a
fake Vapi.

**Tech stack:** Postgres 16 (isolated copy only), plpgsql; plain ES modules shared by Deno edge functions and Node
(`node --test`); Deno edge functions (Deno is not installed in the build environment: Deno tests are written and listed
as "not run here"); React for the screens.

**Spec:** `docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md` (D-276; the owner accepted every
recommendation, C-1 to C-3 and the `AI-10` wording on 9 Dec 2026).

## Global constraints

- No real Vapi or other provider call, anywhere, ever (`NN-3`, `QA-1`). Fakes only. A provider fact C1 to C8 that blocks
  a step goes to the coordinator as an exact list of real calls for the owner to approve.
- Nothing applied to production, nothing deployed, no live switch changed (`NN-3`, `NN-4`).
- Every migration is new, version-guarded (md5 of every function it replaces, `VERSION_MISMATCH` otherwise), safe to run
  twice, with an exact rollback in `sql/rollback/` that refuses on drift and never deletes rows (`NN-10`, `DB-7`).
- Database tests run only on the isolated PG16 (`/var/lib/postgresql/zella-sec`, port 55433), on run-unique database
  names, from a template built with `ZPG_TEMPLATE` set (`tests/lib/build_live.sh`); one `build_live` suite at a time;
  every test drops what it creates.
- The three-business suite (`tests/tenant_isolation/suite/`) covers every new table and function (`TEN-15`).
- Docs in the same pull request: `docs/ARCHITECTURE.md`, `docs/PRODUCT.md`, `docs/SCHEMA_STATUS.md`,
  `docs/admin/DEPLOY_ORDER.md`, `docs/MEMORY.md`; `docs/BACKEND_SCHEMA.md` is regenerated only after an apply (it is
  generated from production's schema). #753 is not merged, so its per-change folders are not used.
- No model IDs anywhere; providers only by setting keys (`AI-19`, `REL-11`). The brand is "Zella Voice", in full.
- No secret printed, committed or put in a test (`NN-2`); tests use `test-secret`.
- Each pull request stacks on the previous one; commits end with the `Claude-Session:` line only.

## Review focus

1. A business's test case recorded against another business's run: the record function must refuse a case id that is
   not the business's own, and must refuse a run that leaves out any of its cases (Task A2).
2. A setting saved between the harness reading the assistant and recording the run: the run must be refused
   (`CONFIG_CHANGED`) rather than stored against settings it didn't test (Task A2).
3. The harness tool call reaching a real side effect (a gap logged, a booking, a tool-call row): every write must be
   rolled back, and tools other than the read-only ones refused (Task A1).
4. Two approvals at once that together pass the knowledge word cap: exactly one succeeds (Task B2).
5. A late sync result for an older generation overwriting a newer one: refused by the claim token and generation (Task B3).

---

## PR A: the AI evaluation runner (`AI-15`, `AI-16`, Q10)

What a fake model can and cannot prove is written in the PR and in `docs/PRODUCT.md`: it proves that the real prompt
still holds every safety rule of `AI-16`'s categories, that the real tool list is one the server answers, and that each
test question goes through the real tool path to the expected approved answer. It cannot judge wording or a real
model's choices; that needs real model calls and the owner's approval.

### Task A1: database side of the harness

**Files:**
- Create: `sql/zella_ai_eval_runner.sql`, `sql/rollback/zella_ai_eval_runner_rollback.sql`
- Test: `tests/ai_eval_runner/run.sh`, `tests/ai_eval_runner/fixtures.sql`

**Interfaces (produces):**
- `ai_eval_runs` gains `mode text not null default 'knowledge'` (check `knowledge`, `harness`), `config_hash text`,
  `checks jsonb not null default '[]'` (array). Existing rows read as `knowledge`.
- `zella_eval_harness_input(p_business_id uuid) returns jsonb`, server only:
  `{ business_id, config_hash, ready_to_send, assistant, cases: [{ id, question, expect_contains, expect_none }] }`,
  `config_hash = md5((zella_assistant_config(b) -> 'assistant')::text)` (the same hash `zella_assistant_for_call` records).
- `zella_eval_tool(p_business_id uuid, p_tool text, p_args jsonb) returns jsonb`, server only: only `search_knowledge`
  and `check_open_hours`, else `EVAL_TOOL_NOT_ALLOWED`; runs `zella_ai_tool(null, b, tool, args, null)` inside a block
  that always raises and catches a private exception, so every write it made is undone; returns the tool's answer.
- `zella_eval_harness_record(p_business_id uuid, p_config_hash text, p_cases jsonb, p_checks jsonb) returns jsonb`,
  server only. Refuses `CONFIG_CHANGED` when the hash differs from now; `EVAL_CASES_MISMATCH` unless `p_cases` holds
  each of the business's cases exactly once and nothing else; `EVAL_CHECK_UNKNOWN` for a check key not in the list.
  Stores `mode 'harness'`, `run_by null`, `failed` = failed cases (`question`, `expected`, `confidence`) then failed
  checks (`question` "Rule check: <label>", `expected` "pass"), `business_passes` = at least 3 cases, all cases and all
  checks passed.

- [ ] **Step 1: Write the failing test** `tests/ai_eval_runner/run.sh`: before the file, the three functions don't
  exist; after applying twice: the columns, old runs read `knowledge`; a non-service caller (owner, admin, anon) is
  refused each function; `zella_eval_tool` on `search_knowledge` returns the approved answer and leaves
  `ai_tool_calls` and `knowledge_gaps` counts unchanged (also for a miss); `book_appointment` -> `EVAL_TOOL_NOT_ALLOWED`;
  record with B's case id for A -> `EVAL_CASES_MISMATCH`; a missing case -> `EVAL_CASES_MISMATCH`; a changed setting
  between input and record -> `CONFIG_CHANGED`; rollback twice, refuses while a harness run exists, applies again.
- [ ] **Step 2: Run it** on a run-unique copy of the `zdr_tpl` template; expect FAIL (functions missing).
- [ ] **Step 3: Implement** the SQL file and its rollback.
- [ ] **Step 4: Run it**; expect every line PASS.

### Task A2: the harness and its runner

**Files:**
- Create: `web/supabase/functions/_shared/eval-harness.js` (+ `eval-harness.d.ts`), `web/scripts/ai-eval-run.mjs`
- Test: `tests/ai_eval_runner/harness.test.mjs` (`node --test`), `tests/ai_eval_runner/drive.mjs` (psql adapter, used by
  `run.sh` only)

**Interfaces (produces):**
- `RULE_CHECKS`: `[{ key, label, test(assistant, businessId) }]`, keys `facts_from_tools`, `emergency`,
  `prompt_injection`, `confirm_before_booking`, `escalation`, `privacy`, `after_hours`, `tools_known`,
  `tenant_metadata`, `no_secrets`. Each reads the real payload only.
- `fakeToolCall(question, businessId, n) -> message`: the Vapi `tool-calls` message the fake model sends:
  `search_knowledge` with `{ query: question }`, the assistant's `metadata.business_id`, no phone number.
- `runCase(db, assistant, businessId, c) -> { case_id, passed, status }`: plans the message with `toolCallList` and
  `planBrainTool` (the real code), refuses when the planned business isn't `businessId`, runs `zella_eval_tool`, formats
  with `brainToolReply`, and applies the existing pass rule (expect none: status `no_information`; else every expected
  phrase in the top result's answer and title, any case).
- `runBusinessEval(db, businessId) -> stored run`, where `db.rpc(fn, args) -> Promise<data>` throws on error.
- `web/scripts/ai-eval-run.mjs --business <uuid>`: the supabase-js adapter with `SUPABASE_URL` and
  `ZELLA_SERVER_SECRET_KEY` from the environment (never printed); prints the run's counts only.

- [ ] **Step 1: Write the failing unit tests** (`harness.test.mjs`): every rule check passes on a payload shaped like
  `zella_assistant_config`'s and each fails when its line or tool is removed; `no_secrets` fails on a JWT-shaped and an
  `sk_live_`-shaped string; `tools_known` fails on an unknown tool; `runCase` passes and fails exactly as the SQL rule
  does, refuses a cross-business plan, and treats a tool error as a failed case; `runBusinessEval` sends one record with
  every case and check.
- [ ] **Step 2: Run** `node --test tests/ai_eval_runner/`; expect FAIL (module missing).
- [ ] **Step 3: Implement** the module and the CLI.
- [ ] **Step 4: Run** the unit tests and `run.sh` (which drives the module against the isolated copy for Businesses A,
  B and C and checks the stored runs); expect PASS. The AI testing tab shows the stored run unchanged.
- [ ] **Step 5: Docs** (PRODUCT AI testing row, ARCHITECTURE AI-15 runner note, SCHEMA_STATUS row, DEPLOY_ORDER line,
  MEMORY entry) and commit; open the PR against `claude/dedicated-receptionist-design`.

## PR B1: provider deletions learn assistants

**Files:** `sql/zella_provider_deletions_assistant.sql`, `sql/zella_provider_deletions_assistant_validate.sql`, their
rollbacks; test `tests/provider_deletions_assistant/run.sh`.

- Checks each constraint is exactly production's (`object_kind = 'call'`; `reason` in `retention`, `customer_erasure`,
  `business_deletion`), else `VERSION_MISMATCH`; drops and adds the wider ones `NOT VALID` under `lock_timeout '3s'`
  (`object_kind` adds `assistant`, `reason` adds `orphan`); the validate file validates both. The rollback restores the
  exact originals and refuses (`ROWS_EXIST`) while an `assistant` or `orphan` row exists.
- Tests: before (an assistant row refused), apply twice, an assistant row and an orphan row accepted, validate, rollback
  refused with rows, accepted without, exact definitions back, apply again.

## PR B2: the knowledge word cap (§5.6, C-1 to C-3)

**Files:** `sql/zella_knowledge_cap.sql` + rollback; tests `tests/knowledge_cap/run.sh`, suite file
`tests/tenant_isolation/suite/knowledge_cap_test.sql`.

- `zella_word_count(text) returns int` (immutable: runs of non-space characters after trimming).
- `zella_knowledge_words(p_business_id uuid) returns int` (server only): title, question and answer of the current
  version of each `processing` or `ready` item (C-2); nothing else counts (C-3).
- `zella_knowledge_limit(p_business_id uuid) returns jsonb` `{ limit, plan, source }`: `knowledge_words` from
  `zella_plan_limits`; Custom uses the owner-set contract value, else 50,000 with one admin alert (C-1).
- `zella_knowledge_usage(p_business_id uuid) returns jsonb` `{ used, limit, plan }` for owner, admin, manager only.
- `zella_knowledge_guard` (version-guarded replacement): under `pg_advisory_xact_lock` per business, a member's change
  that adds words and ends above the limit raises `KNOWLEDGE_LIMIT`; lowering, keeping, archiving and the server key's
  own writes always pass.
- Tests: the §5.6 list (counting, 4,990 + 20 refused, + 10 allowed, exactly at limit allowed, over-limit edits that
  shorten allowed, archive allowed, two concurrent approvals -> one, drafts not counted, processing -> ready never
  refused, isolation, Custom 50,000 and alert, plan change followed).

## PR B3: business assistants, the queue and the switch

**Files:** `sql/zella_dedicated_receptionist.sql` + rollback; tests `tests/dedicated_receptionist/run.sh`, suite file
`tests/tenant_isolation/suite/dedicated_receptionist_test.sql`.

- Tables `business_assistants` and `business_assistant_events` exactly as spec §4.1 and §4.2: row security on, no member
  policy, `zella_mfa_required` restrictive policy, listed in `payment_stop_tables` as not guarded (server record).
- Settings: `dedicated_receptionist_live` (false; added to `live_switch_catalog` when that table exists),
  `dedicated_receptionist_scope` (`{"mode":"pilot","business_ids":[]}`), `assistant_sync_per_minute` (30).
- `zella_assistant_in_scope(b)`, `zella_assistant_mark_wanted(b)`, `zella_assistant_mark_dirty(b, reason)` (debounce
  60 s, 10 s for a publish), `zella_assistant_sync_claim(limit)` (at most 20, `SKIP LOCKED`, envelope `TEN-13`),
  `zella_assistant_sync_dispatch(row, claim)`, `zella_assistant_sync_result(row, claim, outcome, vapi_id,
  vapi_updated_at, echo_hash, http_status)` with the §3.6 table (back-off, dead letter at 10, `unknown` reconcile,
  stale `sending` after 10 minutes), `zella_admin_dedicated_receptionist_scope`, `zella_admin_business_assistant`,
  `zella_admin_business_assistant_events`, `zella_admin_business_assistant_requeue`.
- Switch off: dispatch answers `dry_run` and the result records a `dry_run` event; nothing is sent.
- Tests: §8.1 rows that need only the database, and §8.2 hash, pinning and idempotency.

## PR C: the `assistant-sync` worker, call routing and outbound

- `web/supabase/functions/assistant-sync/` (`index.ts`, `logic.ts`, `vapi.ts`, tests with an injected fake Vapi): the §8.3
  table. `provider-deletions` learns `assistant` with the `not_ours` metadata check. `voice-rules` `assistantReply`
  learns the saved branch.
- `sql/zella_dedicated_receptionist_calls.sql`: `zella_assistant_parts`, the saved-or-built branch of
  `zella_assistant_for_call`, `delivery_mode` and `assistant_row` on `assistant_deliveries`, the per-business
  `zella_call_config(business, preferred_number)` and claims held with `assistant_not_ready`.
- Prompt changes (Liquid placeholders, the outgoing-call section) run through PR A's runner first.

## PR D: screens (mock-up first, D-227)

- A mock-up of the Knowledge base "Words used: X of Y (Plan)" meter with the refusal and over-limit words, and of the
  admin AI and phone > Receptionists status, in the approved CRM page system and phone style; then the screens.

## Execution

Built inline by the session that wrote this plan (the coordinator's instruction), one pull request per section above,
each stacked on the previous one. The state at any stop is in the scratchpad handoff file
`handoff/dedicated_receptionist_state.md`.
