# Zella Voice: a dedicated receptionist for every business (design spec)

| | |
|---|---|
| Date | 9 Dec 2026 |
| Status | **Design only.** Nothing here is built, applied, deployed or switched on. Each step in §7 waits for the owner's approval of that specific step (`NN-3`, `NN-4`). |
| Owner decision | D-276 (9 Dec 2026), un-holds and widens D-205: "every business will get there personal receptionist which will be dedicated for that business". Option chosen: **Own saved assistant**. Added the same day: "also every business will have their own knowledge base" (§5.5) and "plus there is a capping of knowledge base according to different plans" (§5.6). |
| Owner's answers | 9 Dec 2026: **"Accept all recommended"** for Q1 to Q12 (§11). Each recommendation in this spec is now the owner's decision; the knowledge cap's questions (C-1 to C-3, §5.6) and the `AI-10` / REQ-VOX-ISO-02 rule wording (§10) were answered later the same day: "Accept all (Recommended)". |
| Branch | `claude/dedicated-receptionist-design` (docs only) |
| Rules that shape it | `NN-1`, `NN-3`, `NN-6`, `NN-10`, `NN-11`, `TEN-1` to `TEN-15`, `AI-10`, `AI-15`, `ARC-4`, `ARC-5`, `ARC-7`, `ARC-8`, `ARC-9`, `ARC-10`, `SEC-1`, `SEC-2`, `SEC-14`, `SEC-23`, `VEN-1` to `VEN-5`, `COM-11`, `PRV-4`, `PRV-8`, `DB-1` to `DB-8`, `REL-3`, `SCL-2` |

---

## 1. Today versus the target, in plain words

### Today (on `main`, read 9 Dec 2026)

**Incoming calls.** No business has an assistant stored at Vapi. When a call arrives, Vapi sends an
`assistant-request` to the `voice-rules` edge function (`web/supabase/functions/voice-rules/index.ts`, the
`p.kind === "assistant"` branch). It asks the database `zella_assistant_for_call(called number, Vapi phone id,
provider call id)`, which:

1. finds the business from the number (`zella_business_for_number`; a number and id naming two businesses go to
   neither, REQ-VOX-ISO-06, `sql/zella_call_routing_conflict.sql`, built, not applied);
2. holds the per-business lock and checks calls at the same time (`sql/zella_call_limits.sql`,
   `sql/zella_calls_at_same_time.sql`, applied 8 Dec 2026);
3. asks the call gate (`zella_call_gate`: minutes used up, inactive business, and once `sql/zella_payment_stop_calls.sql`
   is applied, the payment stop) and may answer "forward to the fallback number" or "closed";
4. builds a **transient** assistant from the business's current settings (`zella_assistant_config` ->
   `zella_brain_prompt`, tools, voice, transcriber) and returns it whole; records one `assistant_deliveries` row
   (`served` with `config_hash`, `not_ready`, `unknown_number`, `forwarded_usage`, `closed_usage`, `over_call_limit`).

`assistantReply` in `voice-rules/logic.ts` turns that into `{ assistant }`, `{ destination }`, `{ assistantId }` (the
platform standby assistant `assistant_fallback_id`, only for an unknown number or a business whose settings can't be
sent) or `{ error }`. Rule `AI-10` ("assembled per call from live settings; no manual sync") describes exactly this.

**Publishing.** `zella_publish_agent_config` (`sql/zella_workflows.sql`) marks a version `published` with
`sync_status = 'pending'`. Nothing at Vapi is updated: the next call simply builds from the new settings, and
`zella_assistant_for_call` flips the version to `live`. `zella_claim_agent_syncs` exists with no consumer. Hours,
prices, greetings, voice and languages are saved outside versions (`sql/zella_delivery_evidence.sql`, E2), so the
`config_hash` is the real evidence of what a call got.

**Outgoing calls (G-45).** The n8n workflow `n8n/workflows/zella-outbound-calls.json` (Plan node) places callbacks and
follow-up calls with **one shared platform assistant and one shared number**: `zella_call_config()`
(`sql/zella_outbound_calls.sql`) returns the platform settings `vapi_assistant_id` and `vapi_phone_number_id`, and the
business is passed only as `variableValues.business_name`. Nothing is dialled while `calls_live` is off. This breaks
`COM-11` (each business calls from its own number) and is the gap D-205 held.

**Deletion at Vapi.** Only calls are deleted: `provider_deletions` rows (`object_kind = 'call'`), sent by the
`provider-deletions` edge function behind `vapi_deletion_live` (off), with the legal-hold dispatch gate
(`zella_provider_deletion_dispatch`, `sql/zella_legal_hold_deletions.sql`, built, not applied). Deleting Vapi
assistants "isn't built" (`docs/MEMORY.md`, business purge).

**What is live.** Production has no real businesses (owner, 7 Dec 2026, D-252); `voice-rules` v8 is deployed; whether
each Vapi number already points at `voice-rules` (no assistant on the number) is a provider step still waiting for
approval (`sql/zella_assistant_delivery.sql` header), so "Answering" can honestly be 0 (`docs/PRODUCT.md` §9.1).

### Target (D-276)

Every business has **its own permanent Vapi assistant**:

- created once the business is ready to take calls (§3.1), and kept in step with its settings automatically;
- used for **incoming** calls on the business's own number and for **outgoing** callbacks and follow-ups, which are
  placed from the business's own number (`COM-11`), never from a shared assistant or number;
- updated by the system whenever the business publishes receptionist settings or changes a setting the assistant is
  built from; nobody edits it by hand at Vapi, and a hand edit is found and undone;
- removed when the business is closed, through the existing Vapi deletion queue and its legal-hold rules.

The database stays the source of truth and the only judge of what a call gets (`NN-6`). The Vapi copy is a
**projection** of the database, with its own sync state, never the other way round (`VEN-5`).

---

## 2. The recommended design in one paragraph

Keep `assistant-request` (numbers keep no assistant at Vapi). For a business whose saved assistant is **in sync** with
its current settings, `zella_assistant_for_call` answers `{ assistantId: <its own id>, assistantOverrides: { variableValues } }`
instead of the whole assistant; the few parts that change per call (today's date and time on the business's clock,
live notices) travel as variables. If the saved copy is missing, out of date or under repair, the call gets today's
transient assistant, built from the same settings, so no caller ever gets an old or broken receptionist and `AI-10`'s
promise still holds. Every gate stays where it is (unknown number, routing conflict, calls at the same time, minutes,
payment stop), so suspend, pause, resume and number moves need no change at Vapi. A database-owned work queue
(`ARC-4`) creates, updates, verifies and deletes the saved assistants through one server-only edge function holding the
Vapi key; deletions go through the existing `provider_deletions` queue. Outgoing calls use the business's saved
assistant and its own number, and are held (not dialled) when the saved copy isn't in sync. Each business's own knowledge base stays in Zella Voice's database and its assistant reads it live
through the tenant-checked `search_knowledge` tool (§5.5). Everything sits behind one new live switch,
`dedicated_receptionist_live`, off by default, with a pilot scope for the first business.

---

## 3. Lifecycle

### 3.1 States

One row per business in `business_assistants` (§4). Two independent state fields:

| `lifecycle` | Means |
|---|---|
| `wanted` | In scope and eligible; no Vapi assistant yet |
| `active` | A Vapi assistant exists and belongs to this business |
| `retired` | The business is closed or frozen for deletion; nothing is synced; calls never use it |
| `deletion_queued` | Its Vapi id is in `provider_deletions` |
| `deleted` | Vapi confirmed the delete (or answered 404) |

| `sync` | Means |
|---|---|
| `in_sync` | `synced_hash` equals `desired_hash` and the last verify matched |
| `pending` | A newer desired version is waiting (debounced, §3.3) |
| `claimed`, `sending` | A worker holds it (`ARC-4`); `sending` means the request may have reached Vapi |
| `unknown` | The answer was lost; reconcile with Vapi before anything else (§3.6) |
| `failed` | Retrying with back-off |
| `dead_letter` | 10 failed attempts; platform alert; only a person puts it back |
| `drifted` | Vapi's copy differs from what was sent (§3.7) |
| `dry_run` | The switch is off: the payload was prepared and recorded, nothing was sent |

Only `lifecycle = active` and `sync = in_sync` lets a call use the saved id. Every other combination serves the
transient assistant (incoming) or holds the call (outgoing), so a sync problem never silences a business (`REL-3`).

### 3.2 Create (at go-live, or at first publish)

**Eligible** when all are true: the business is in scope (§7.2); `dedicated_receptionist_live` is on; the business is
not suspended, cancelled or frozen for deletion; it has at least one active number with a Vapi phone id; and
`zella_assistant_config(business).ready_to_send` is true.

**When:** recommended at the first moment the business is eligible, which in practice is during setup, after the AI
receptionist and phone number steps and **before** the activation test call (REQ-LC-14), so the go-live test call
already runs on the saved assistant. The owner's words say "when it goes live"; creating at go-live instead is a
one-line change of the eligibility check (open question Q1). A business that publishes before it is eligible just
updates its desired version; the create picks up whatever is current.

**How:** `zella_assistant_mark_wanted(business)` (server only, idempotent) inserts the row with `lifecycle = wanted`,
`sync = pending`. It is called from `zella_publish_agent_config`, from the go-live/eligibility checks, and by the
reconciler sweep (§3.6), never from the browser. The worker sends `POST /assistant` with:

- the **stable assistant**: today's `zella_assistant_config(...).assistant` minus the per-call parts, which become
  Liquid placeholders (§5.2);
- `name`: the business name plus " receptionist", 40 characters at most (as today);
- `metadata`: `{ zella_business_id, zella_row_id, zella_create_key, zella_env }`. `zella_create_key` is a random uuid
  stored on the row before the request, so a lost answer can be matched later (§3.6). `zella_env` keeps staging and
  production apart if they ever share a Vapi organisation (`VEN-2` says they shouldn't).

Vapi's `id`, `updatedAt` and the **echo hash** (§3.7) of its answer are recorded with the result.

### 3.3 Update on publish (idempotent, version-pinned)

- **Desired version.** `desired_hash` = md5 of the stable assistant's canonical `jsonb` text (Postgres `jsonb` orders
  keys, so equal settings give equal hashes). `desired_generation` is a counter raised every time `desired_hash`
  changes; `desired_version_id` is the published `agent_config_versions` row at that moment.
- **What marks it dirty.** (1) `zella_publish_agent_config` and `zella_rollback_agent_config` (a rollback is a publish of
  an older config); (2) the settings functions that save outside versions (hours, services and prices, greeting, voice,
  languages, transfer settings); (3) platform settings the assistant is built from (model, voice provider, server URL,
  credential id, silence timeout). A platform change marks every business, and is released in waves by the existing AI
  change rollout (`ai_change_rollouts`, AA4: pilot, 5%, all), never all at once; (4) a knowledge item becoming `ready`,
  edited or archived, because the prompt lists the business's knowledge topic titles (§5.5; as built in #763: the
  titles are still in the saved prompt, so this path stays until K2's per-call titles are built); (5) a slow safety sweep
  (hourly, batched, `SCL-2`) that recomputes the hash for in-scope businesses and catches any path (1) to (4) missed.
- **Debounce.** A dirty mark sets `next_attempt_at = now() + 60 s` unless one is already pending sooner, so ten quick
  saves send one update. A publish uses 10 s.
- **Idempotent.** The worker sends `PATCH /assistant/{id}` with the **whole** stable payload (never a partial merge).
  Sending the same body twice gives the same assistant. If `desired_hash = synced_hash` and the last verify matched,
  nothing is sent at all.
- **Version pinning.** One send in flight per business (a partial unique index on the row's `claim_token` while
  `sync in ('claimed', 'sending')`). The claim records `in_flight_generation`. The result is accepted only for that
  generation and only if it is newer than `synced_generation`; if the desired version moved on meanwhile, the row goes
  straight back to `pending`. A late answer from an older request can never overwrite a newer one, and a call never
  gets the saved id while `desired_hash <> synced_hash`.
- **What a call records.** `assistant_deliveries` gains `delivery_mode` (`saved` or `built`) and `assistant_row`
  (the `business_assistants.id`). For `saved`, `config_hash` is the `synced_hash` (exactly what Vapi holds) and
  `version_id` the `synced_version_id`. The outcome stays `served`, so the calls-at-the-same-time count, the admin
  delivery summaries and `zella_assistant_delivery_status` keep working unchanged.
- **The version's `sync_status`.** `agent_config_versions.sync_status` keeps its meaning ("has a call used it"). The
  Vapi copy's state is separate (`business_assistants.sync`), so the CRM can say both truthfully.

### 3.4 Suspend, pause and resume

There is no voluntary pause (D-25). The states that stop calls are an admin suspension (`businesses.suspended_at`),
the payment stop (`zella_payment_stop`, R12a to R12e) and the deletion freeze.

| Event | Incoming calls | The saved assistant | Outgoing calls |
|---|---|---|---|
| Suspended, or paused for payment | Unchanged path: the gate in `zella_assistant_for_call` forwards to the fallback number or closes, **before** any assistant is chosen | Kept at Vapi, untouched. Syncs are deferred (`next_attempt_at` pushed, reason `business_stopped`); dirty marks are kept | Already skipped by the claims (`business_inactive`); unchanged |
| Resumed (reactivated, or paid) | The gate lets calls through again; the first call uses the saved id if it is still `in_sync`, else the transient build | Deferred syncs run at once, so it catches up within a minute | Resume as today |
| Number paused, released or moved (D-89, D-272) | `zella_business_for_number` decides, as today | No change: no number points at an assistant | Uses whichever active number the business has (§5.4) |

Because numbers never point at the assistant, none of these needs a Vapi request, and resuming is instant.

### 3.5 Delete on close or erasure

| Event | What happens |
|---|---|
| Cancellation takes effect (`cancelled_at` set) | `lifecycle = retired` at once (calls are already refused by the gate). The Vapi id is queued in `provider_deletions` (`object_kind = 'assistant'`, reason `business_deletion`, the existing reason; no new reason for closing); `lifecycle = deletion_queued`. At once, as the owner said "removed if the business is closed" (Q4, decided). A business that comes back later (D-25) gets a fresh assistant through §3.2 |
| Account deletion requested (frozen, 30 day grace) | `retired`; nothing deleted, because "Keep my account" must work. "Keep my account" sets it back to `active` and marks it dirty. The deletion is queued when the purge runs |
| Business purge (BIZ-13d) | Queues the deletion if not queued yet, before the business row goes; `provider_deletions.business_id` becomes null with the business, as it does for calls, so the deletion still runs. The purge refuses while a `business_assistants` row of the business is `active` (the order is: retire, queue, purge) |
| A customer's erasure | No effect. The saved assistant holds no customer data (§6.3; a test proves it). Calls at Vapi are deleted by the existing call path |
| Legal hold on the business | Placing a hold cancels queued assistant deletions exactly as it does for calls (`zella_legal_hold_place` cancels the business's queued rows; the dispatch gate answers `held`). The retired assistant stays at Vapi, unreachable (no number routes to it, and `assistant-request` never returns a retired id). After the hold is released, re-queuing is a person's decision (D-111, D-118), never automatic |
| `vapi_deletion_live` off | Rows wait in the queue; nothing is sent. Unused assistants stay at Vapi until it is on. Harmless: unreachable and holding no personal data |

The `provider-deletions` worker learns one more kind: `object_kind = 'assistant'` -> `DELETE /assistant/{id}`, with the
same id format check, dispatch gate (`zella_provider_deletion_dispatch`), 404-as-done, 10 attempts, dead letter and
owner-only retry (D-118). `business_assistants.lifecycle` moves to `deleted` from `zella_provider_deletion_result`.
Before the request, the worker reads the assistant (`GET`) and refuses (`not_ours`) if its `metadata.zella_business_id`
isn't the row's business, so a wrong id never deletes another business's or the platform's assistant.

### 3.6 Retries and reconciliation

The queue is the database's (`ARC-4`, `AUT-2`): claim -> ask the database to let it go -> send -> report.

- `zella_assistant_sync_claim(limit)` (server only, `SKIP LOCKED`, at most 20, `SCL-2`) hands out an envelope
  (`TEN-13`): row id, business id, operation (`create`, `update`, `verify`), generation, payload, Vapi id, claim token.
  The payload is built at claim time from the database, never taken from a request.
- `zella_assistant_sync_dispatch(row, claim)` answers `go` right before the request, after re-checking: switch on,
  business in scope and not stopped, row not retired, generation still the latest. Anything else sends nothing.
  `go` moves the row to `sending`.
- `zella_assistant_sync_result(row, claim, outcome, vapi_id, vapi_updated_at, echo_hash, http_status)` records the
  answer for that claim only.

| Answer | Then |
|---|---|
| 2xx | `in_sync` (create also sets `vapi_assistant_id`, `lifecycle = active`); event row |
| 400, 422 (Vapi refused the payload) | `failed` with the status only (never the body, `SEC-14`); urgent platform alert `assistant_sync_refused`: a payload problem is ours to fix. Calls keep the transient build |
| 401, 403 | `failed`, one platform alert `vapi_key_problem`, the whole queue backs off |
| 404 on update or verify | The assistant was deleted at Vapi. `lifecycle = wanted`, `vapi_assistant_id` cleared into the event log; recreated through §3.2; alert `assistant_missing` |
| 429 | No attempt used; honour `Retry-After` (else 60 s); the platform-wide rate (`assistant_sync_per_minute`, default 30) halves for 10 minutes |
| 5xx, timeout, network | Before `go`: back to `pending`, no attempt used. After `go`: `unknown` |
| `unknown` | Reconcile before any retry. Create: list assistants created since the claim (`GET /assistant?createdAtGt=...&limit=100`, paged) and look for `metadata.zella_create_key`; found -> adopt it as the result; not found on two reads 5 minutes apart -> safe to create again. Update or verify: `GET /assistant/{id}`, compare the echo hash; equal -> `in_sync`; different -> `pending` (the PATCH is idempotent, so resending is safe) |

Back-off 1 min, 5 min, 15 min, 1 h, 6 h, then every 6 h; after 10 attempts `dead_letter` with one alert
(`AUT-5`); a Zella Voice admin with `ai.configure` puts it back (audited, a reason). An item stuck in `sending` for 10
minutes becomes `unknown`, never retried blind.

**Orphan sweep (daily).** Lists every assistant at Vapi (paged) and compares with `business_assistants`. An assistant
with Zella Voice metadata that no active row points to (a duplicate from a lost create, a row deleted by hand) is
queued for deletion with reason `orphan` (a reason the widened check adds, §4.3) and an alert. An assistant without Zella Voice metadata (the standby
assistant, today's shared outbound assistant, anything made by hand) is never touched; it is only counted.

### 3.7 Drift detection (someone edits it in the Vapi dashboard)

- **Echo hash.** Vapi fills defaults into what it stores, so comparing our payload with Vapi's answer directly would
  report drift that isn't there. After every successful create or update, the worker projects Vapi's answer onto the
  key paths we sent (only those leaves), canonicalises it, and stores its md5 as `echo_hash`, with Vapi's `updatedAt`.
- **Check.** A `verify` operation per active business: daily, plus 15 minutes after each update. It reads
  `GET /assistant/{id}`; drift is `updatedAt` later than the stored one, or a different projected hash.
- **On drift.** `sync = drifted`, an event row (the paths that differ, never their values), one platform alert
  `assistant_drift` per business per day. From that moment calls get the transient build. Then it is **repaired
  automatically** by re-sending the stored payload, because a hand edit bypasses review and the evaluation set
  (`AI-15`) and the database is the source of truth (`NN-6`). Q3 asks whether the owner prefers "alert only".
- **The window.** A hand edit reaches callers only between the edit and the next verify (at most a day). Shrinking it:
  limit Vapi dashboard access to the two owners (an operational control, open question Q8) and verify hourly for
  businesses with calls in the last hour.

---

## 4. Data model

All new objects follow `TEN-1`, `TEN-2`, `TEN-10`, `DB-1` to `DB-8`, `DB-13` and `DB-15`. Server only unless said
otherwise. Names are proposals.

### 4.1 `business_assistants` (tenant owned)

| Column | Type | Notes |
|---|---|---|
| `id` | uuid pk | |
| `business_id` | uuid not null | references `businesses(id)` on delete cascade (the purge queues the deletion first, §3.5); index |
| `provider` | text not null default `'vapi'` | check in (`'vapi'`) |
| `vapi_assistant_id` | text, unique | null until created; format check `^[A-Za-z0-9_-]{1,200}$` |
| `create_key` | uuid not null | for reconciling a lost create |
| `lifecycle` | text not null | check, §3.1 |
| `sync` | text not null | check, §3.1 |
| `desired_hash`, `desired_generation`, `desired_version_id` | text, bigint, uuid | `desired_version_id` references `agent_config_versions(id)` on delete set null |
| `synced_hash`, `synced_generation`, `synced_version_id`, `synced_at`, `synced_payload` | | `synced_payload` is exactly what Vapi holds (jsonb, business configuration only), kept for repair and evidence; never returned to the browser |
| `echo_hash`, `vapi_updated_at`, `verified_at` | | §3.7 |
| `in_flight_generation`, `claim_token`, `claimed_at`, `attempts`, `next_attempt_at`, `last_error_code` | | the work item (`ARC-4`); `last_error_code` is a code like `vapi_422`, never a provider body |
| `created_at`, `updated_at` | timestamptz | |

- One row per business for now: unique (`business_id`). **Per location later:** when locations (§26,
  `sql/zella_location_lifecycle.sql`, built, not applied) are applied, a later migration adds `location_id` with a
  composite foreign key (`location_id`, `business_id`) (`TEN-5`) and replaces the unique key with one on
  (`business_id`, `coalesce(location_id, '00000000-0000-0000-0000-000000000000')`). `assistant-request` then picks the
  location's row from the called number's location, else the business's row (expand, then contract, `DB-6`). Nothing
  about locations is built in the first version (`PRV-1`).
- Row security on (`TEN-2`). One select policy for members: **none**. Members never read the row: the Vapi id is an
  internal provider id (`SEC-14`, `SEC-23`) and the payload is server data. They read words through
  `zella_assistant_delivery_status` (§4.4). The `zella_mfa_required` restrictive policy is added like every table.
- Indexes: (`sync`, `next_attempt_at`) where `lifecycle in ('wanted', 'active')` for the claim; (`lifecycle`) for the
  sweeps.
- Added to `payment_stop_tables` as "not guarded: server record" (its writers are the server key only), so the R12b
  check that every table with `business_id` is listed keeps passing.

### 4.2 `business_assistant_events` (append only, tenant owned)

`id` bigint identity, `business_id` not null, `assistant_row` uuid, `kind` (`created`, `updated`, `skipped_same`,
`verified`, `drift_found`, `drift_repaired`, `retired`, `reactivated`, `deletion_queued`, `deleted`, `refused`,
`reconciled`, `dead_letter`, `requeued`, `dry_run`), `generation`, `hash`, `http_status`, `actor` (null for the system,
the admin's id for a manual requeue), `detail` jsonb (paths that differed, codes; never configuration text or values),
`created_at`. Same row security as above. Read by admins through an audited function; monthly partitioning ready
(`SCL-3`). The privileged changes (a manual requeue, a scope change) also write `audit_logs` (`DB-13`).

### 4.3 Changes to existing tables and functions

| Object | Change |
|---|---|
| `assistant_deliveries` | add `delivery_mode text` (check `saved`/`built`, null for old rows) and `assistant_row uuid`; expand only |
| `provider_deletions` | Production has `check (object_kind in ('call'))` and `check (reason in ('retention', 'customer_erasure', 'business_deletion'))` (`sql/zella_privacy_retention.sql`). Widen both, expand only: `object_kind` adds `'assistant'`, `reason` adds `'orphan'` (closing and the purge use the existing `business_deletion`). In a version-guarded migration that first checks each constraint is exactly that definition (else `VERSION_MISMATCH`), drops it and adds the wider one `NOT VALID` under a short `lock_timeout`, then validates in a separate transaction, as `sql/zella_payment_stop_calls.sql` and `sql/zella_payment_stop_calls_validate.sql` do. The rollback puts back the exact original definitions, and refuses while any `assistant` or `orphan` row exists |
| `zella_assistant_for_call` | version-guarded patch on whatever production has when it is built (today `c53f11fc…` from `sql/zella_calls_at_same_time.sql`, or `sql/zella_payment_stop_calls.sql`'s version if applied first): after the gates, choose saved or built (§5.1). Everything before the `served` branch is untouched |
| `zella_assistant_config` | split, not replaced: a new `zella_assistant_parts(business)` returns `{ stable, variables, problems, ready_to_send }`; `zella_assistant_config` keeps its exact answer for the transient path by filling the variables into the stable prompt (one implementation, `ARC-7`) |
| `zella_brain_prompt` | the per-call sections (live notices, the TODAY section of `sql/zella_ai_dates.sql`) become variables; business-written text inside the stable prompt is escaped for Liquid (§5.2) |
| `zella_publish_agent_config`, `zella_rollback_agent_config`, settings save functions | call `zella_assistant_mark_dirty(business)` (one line each, version guarded) |
| `zella_call_config`, `zella_claim_callback_calls`, `zella_claim_followup_calls` | per-business assistant and number (§5.4); the platform `vapi_assistant_id` and `vapi_phone_number_id` are read only while the switch is off, and retired in a later contract step |
| `live_switch_catalog` | add `dedicated_receptionist_live` (off; two owners to turn on, one to turn off, like `payment_stop_live`) |
| `platform_settings` | add `dedicated_receptionist_scope` (`{"mode":"pilot","business_ids":[]}` or `{"mode":"all"}`) and `assistant_sync_per_minute` (30); recorded in `zella_migration_settings` so the rollback removes only them |

### 4.4 What people can read

| Who | Reads | Through |
|---|---|---|
| Business owner, admin, manager | Words only: "Your receptionist is up to date", "Updating your receptionist" (pending or in flight), "Your receptionist is being checked by Zella Voice" (failed, drifted, dead letter; the plain apology of D-107) | `zella_assistant_delivery_status` gains a `copy` field with a code (`up_to_date`, `updating`, `checking`, `not_set_up`); the screen maps codes to words. Changing the screen needs a mock-up first (D-227) |
| Staff, viewer | Nothing new | |
| Zella Voice admin, `businesses.view` | State, last synced, last verified, attempts, last error code, events (paged), last 6 characters of the Vapi id | `zella_admin_business_assistant(business)` and `zella_admin_business_assistant_events(business, before_id)`, audited, in AI and phone > Receptionists |
| Zella Voice admin, `ai.configure` | "Sync now" (marks dirty), "Put back in the queue" for a dead letter (a reason, audited) | `zella_admin_business_assistant_requeue(business, reason)`. Nothing in the browser talks to Vapi |

Every function checks the caller first (`TEN-3`, `SEC-5`), and gets a cross-business test (`TEN-7`).

---

## 5. Call routing

### 5.1 Incoming: the two options

| | A. The Vapi number points at the business's assistant | B. Keep `assistant-request`, answer with the business's saved id (**recommended**) |
|---|---|---|
| Latency to the first word | Saves one round trip (Vapi -> `voice-rules` -> database -> back). Staging measured requests of this kind at p50 80 to 150 ms (`docs/VOICE_RELIABILITY.md`, Latency); production isn't measured yet (no real call) | Same round trip as today, but a much smaller answer (an id and a few variables instead of the whole prompt and tool list), and Vapi starts from an assistant it already holds |
| Gates: unknown number, routing conflict (REQ-VOX-ISO-06), calls at the same time, minutes, payment stop, suspended, closed | **Lost.** Vapi never asks us before answering; each gate would have to be rebuilt as a tool or a status hook, after the caller already hears the greeting | **Kept**, unchanged, before any assistant is chosen |
| Suspend, pause, resume, close | Each needs a Vapi `PATCH /phone-number` (unlink, relink) that can fail or be lost | No Vapi request at all |
| Number moves, release, pause (D-89, D-272, AP3) | Each needs the number re-pointed at Vapi | No Vapi request; the number lookup decides |
| Per-call parts (today's date, live notices) | Can't be sent: they would have to be rewritten into the assistant every day and on every notice | Sent as `assistantOverrides.variableValues` |
| Assistant missing, out of date, drifted | The caller gets whatever Vapi holds, or an error | The caller gets the transient build from current settings |
| Database or `voice-rules` down | The call still reaches the assistant, but every tool call needs the database anyway, so the receptionist can only take a message it can't save | Vapi's `fallbackDestination` on the number transfers the call (Vapi's type: used when "`assistant-request` message to the `serverUrl` fails"; `@vapi-ai/server-sdk` 3.0.0, `TelnyxPhoneNumber`) |
| Cost | No difference at Vapi that we know of (calls are billed per minute) | One edge function call per incoming call, as today |

**Recommendation: B.** It keeps every safety gate the database owns (`NN-6`, `TEN-11`, `BIL-6`), needs no Vapi change
for any business state, serves exactly current settings on every call, and still uses the business's own saved
assistant whenever it is in sync, which is the normal case. Option A's one saved round trip doesn't pay for the gates
it loses.

**The flow in `zella_assistant_for_call` (after the existing gates, in the `ready_to_send` branch):**

```text
parts := zella_assistant_parts(business)                   -- the same work today's call already does
row   := business_assistants for the business
if switch on and business in scope and row.lifecycle = 'active' and row.sync = 'in_sync'
   and row.synced_hash = md5(parts.stable)                 -- current settings are what Vapi holds
then  record served, delivery_mode 'saved', config_hash row.synced_hash, version row.synced_version_id
      answer { ok, outcome 'served', assistant_id row.vapi_assistant_id, variables parts.variables }
else  if in scope and the hashes differ: zella_assistant_mark_dirty(business)   -- catch-up without waiting for the sweep
      record served, delivery_mode 'built' (as today)
      answer { ok, outcome 'served', assistant <built from parts> }               -- today's answer, unchanged
```

`assistantReply` (`voice-rules/logic.ts`) gains one branch: `ok` with a uuid-shaped `assistant_id` and an object of
string `variables` -> `{ assistantId, assistantOverrides: { variableValues } }`. It keeps the standby branch apart (that
one answers `ok: false` with `fallback_assistant_id`), so a saved business id and the platform standby can never be
confused. The answer is checked against `ServerMessageResponseAssistantRequest` from the SDK in `logic_test.ts`, as the
transient assistant already is against `CreateAssistantDto`.

**Standby fallback.** Unchanged: `assistant_fallback_id` (a platform assistant holding no business data) answers only
an unknown number or a business whose settings can't be sent (`not_ready`). It is never used to cover a saved
assistant's sync problem, because the transient build covers that with the business's own settings.

**Failover when we can't answer at all.** New, optional, needs its own approval: set each Vapi number's
`fallbackDestination` to the business's fallback number (`escalation_rules.fallback_number`, never a Zella Voice
number, D-273), synced by the same worker as an `update_number` operation. Until then a failed `assistant-request`
hangs up with Vapi's error message, as it does today (Q6).

### 5.2 The stable prompt and its variables

- The stable prompt carries placeholders where today's prompt has per-call text: `{{ zella_today }}` and
  `{{ zella_notices }}`, filled from `variableValues` on each call. Vapi documents `variableValues` as LiquidJS
  (`AssistantOverrides.variableValues`, SDK 3.0.0).
- **Escaping is a security rule, not a nicety.** Vapi renders Liquid in the prompt, so business-written text in the
  stable prompt (instructions, greeting, service names) that contains `{{` or `{%` could pull in Vapi's reserved
  variables such as `customer` (the caller's number) or break the prompt. `zella_assistant_parts` wraps every
  business-written block in Liquid `raw` tags and removes any `{% endraw %}` inside it; the variables' values are
  plain text the database builds. Test: a business instruction containing `{{ customer.number }}` reaches Vapi
  literally (`SEC-21`). The same check should be made for today's transient path, which may already be rendered by
  Vapi (open check C5).
- Outgoing calls add their own variables (today's `business_name`, `first_name`, `call_reason`, `appointment_title`,
  `appointment_time`) and `zella_direction = outbound`. The stable prompt gains an "If this is an outgoing call" section
  (introduce the business and that this is an assistant, why it is calling, ask permission to continue, §13.6), which
  is a prompt change and must pass the evaluation set first (`AI-15`).

### 5.3 What happens when the assistant is missing

| Situation | Incoming call gets | Outgoing call |
|---|---|---|
| Not created yet, create failed, dead letter | Transient build (as today) | Held (§5.4) |
| Out of date (publish not synced yet) | Transient build | Held until in sync |
| Drifted, deleted at Vapi | Transient build; repair or recreate queued | Held |
| Settings can't be sent (`not_ready`) | Standby assistant or the "can't take your call" line, as today | Held, with the business's `assistant_not_ready` notice |
| Unknown number | Standby or the line, as today | n/a |

### 5.4 Outgoing: the business's own assistant and number

`zella_call_config()` becomes `zella_call_config(business, preferred_number)` (server only), used by both claims:

- `live` = `calls_live` on **and** `dedicated_receptionist_live` on **and** the business in scope **and** its row
  `active` + `in_sync` **and** an outgoing number found.
- `assistant_id` = the business's `vapi_assistant_id`; `variables` = `zella_assistant_parts(business).variables`.
- `phone_number_id` = the Vapi id of one of the business's own **active** numbers (`COM-11`): the number the callback's
  original call came in on (`calls.to_number` through `business_phone_numbers`), else the business's oldest active
  number with a Vapi id. A paused or released number is never used. With locations, the location's number (later).
- Not live because only the assistant isn't ready: the item is released with `p_reason = 'assistant_not_ready'` and
  no attempt used (`zella_release_call`, as the dry run is), deferred 15 minutes. The existing overdue-callback alerts
  fire as today (`sql/zella_callback_alerts.sql`: a warning after 60 minutes for a callback Zella Voice was meant to
  place, an urgent alert to the owners after 3 hours), so a person calls instead. Never the shared assistant,
  never another business's number (`REQ-VOX-ISO-02`, `TEN-8`).
- While `dedicated_receptionist_live` is off, today's behaviour stays exactly (dry run while `calls_live` is off).

The n8n Plan node (generated from `n8n/src/call-plan.js`, `AUT-6`) sends
`{ assistantId, phoneNumberId, customer, assistantOverrides: { variableValues: { ...variables, business_name, first_name, call_reason, appointment_title, appointment_time, zella_direction: 'outbound' } }, metadata }`.
The call metadata keeps `business_id`, but the end-of-call report is still bound by the stored callback or task, never
by the metadata (`TEN-13`). The Vapi key for "Start Vapi call" stays an n8n credential added by hand (unchanged).

**After the switch has been on for every business:** a contract step (`DB-6`) stops reading the platform
`vapi_assistant_id` and `vapi_phone_number_id`, and the shared outbound assistant at Vapi is deleted, each with the
owner's approval.

### 5.5 Each business's own knowledge base (owner, 9 Dec 2026: "also every business will have their own knowledge base")

**Today.** Every business already has its own knowledge base, kept in Zella Voice's database: `knowledge_items`
(approved answers), `knowledge_versions` (every edit is a version; an approval applies only to the version approved,
REQ-KNW-02) and `knowledge_gaps` (questions the receptionist couldn't answer), managed on the business's Knowledge page
(§16). Only `ready` items are used, and readiness is set in the database (REQ-KNW-01). On a call the receptionist
reaches it through the `search_knowledge` tool: Vapi calls `voice-rules`, which calls `zella_ai_tool`; the business
comes from the verified call, never from the tool's arguments (`TEN-11`); `zella_brain_search(business, query, 3)`
returns at most three results with a confidence (`confirmed`, partial, `none`); on `none` the question is logged as a
gap at once (`zella_report_unanswered`) and the receptionist is told not to guess (`NN-7`, `AI-1`). The prompt itself
carries only the titles of up to 40 topics ("The business can answer questions about: ..."), not the answers.

**The two ways to connect it to the dedicated assistant:**

| | (a) Keep the server-side `search_knowledge` tool (**recommended**) | (b) A Vapi knowledge base (files) per assistant, synced on publish |
|---|---|---|
| Isolation | The database decides on every search: the call is bound to its business, the search runs inside it, and the three-business suite already covers it ("A retrieves B's knowledge: rejected", §6.12). The saved assistant holds no answers, only the tool definition, the same for every business | Isolation moves to Vapi and its retrieval provider: each assistant must point at only its own business's files, and a wrong file id or knowledge base id on one assistant serves another business's answers with nothing in our database able to refuse it (`TEN-8`, `NN-1`). Our tests could check only what we sent, not what Vapi retrieves |
| Freshness after publish | Immediate: an item approved, edited or archived is used (or no longer used) on the very next search, including on a call already in progress. Only the topic titles in the prompt follow the assistant's sync (§3.3), and until it is in sync the call gets the transient build, which has the current titles | Only after a sync: each approval means uploading a file, attaching it, and removing the old one; until that finishes, a withdrawn answer can still be given (a wrong price, an old policy). Sync failures (§3.6) now delay facts, not just wording |
| "Only approved" and gaps | Kept: `ready` only, a confidence, a gap logged on every miss, and the "do not guess" instruction in the tool's answer | Lost unless rebuilt: Vapi retrieval has no idea of `ready`, versions or confidence, and a miss isn't reported to us, so `knowledge_gaps` (REQ-KNW-03) would starve |
| Cost | Nothing new: one database query per search (already paid) | Vapi or its retrieval provider charges for storage and retrieval (not confirmed which, C8); a sync request per approval; possibly a new sub-processor (`PRV-8`, `VEN-6`: written assessment and owner approval) |
| Latency | One tool round trip: staging measured a Brain tool at p50 112 ms, p95 122 ms (`docs/VOICE_RELIABILITY.md`, Latency); production not measured | Retrieval also happens at call time, on Vapi's side; not measured, and not in our control or our dashboards (`OBS-4`) |
| Erasure and deletion | Inside our database, so the existing rules apply: a customer's erasure, retention, legal holds and the business purge reach it with everything else (`PRV-4`, `PRV-5`); nothing is copied out | Every file is a provider copy: each item withdrawn, each erasure that touches knowledge text, and the business's closure needs a file deletion at Vapi through the deletion queue, with legal holds, and a reconciliation that the copy is really gone (`PRV-5`: "reach every copy") |
| Failure | If the database is down, tools fail safe, as every other tool does (`REL-3`) | If the knowledge copy is missing or stale, the receptionist may answer from what is there, with nothing to say it is wrong |

**Recommendation: (a).** The business's knowledge base stays in Zella Voice's database as its only home, and its
dedicated assistant reaches it through the tenant-checked `search_knowledge` tool. The dedicated assistant is "its own"
in what matters to callers (its name, voice, instructions, topics and tools), while the answers themselves are read
live, so they are always the approved, current version and never leave the platform's control. Concretely:

1. The saved assistant's tool list includes `search_knowledge` for every business that hasn't switched it off (as
   `zella_assistant_config` already does); its server is `voice-rules`, with the HMAC credential.
2. While the knowledge topic titles stay in the stable prompt (K2), approving, editing or archiving an item marks the
   assistant dirty (§3.3, path 4); the 60 second debounce makes a burst of approvals one update, and calls get the
   transient build with the current titles until it is in sync. If K2 moves them to a per-call variable, path 4 goes.
3. No knowledge text is ever written into the saved assistant: a test checks the payload holds titles only, never an
   item's answer body (`PRV-1`).
4. Nothing new is uploaded to Vapi, so no new deletion kind, sub-processor or retention rule is needed for knowledge.

**For the owner to decide:**

- K1: Confirm (a), the knowledge stays in Zella Voice and the assistant reads it live through the tool, or choose (b).
- K2: Should the topic titles stay in the saved assistant's prompt (they help the receptionist know when to search, and
  cost one assistant update per approval), or move to a per-call variable (no update on approval, a slightly larger
  answer per call)? Recommended: a per-call variable, which keeps approvals off the Vapi sync entirely; it is a prompt
  change, so it passes the evaluation set first (`AI-15`).
- K3: If (b) is ever wanted for long documents (menus, price lists as files), it needs a written provider assessment
  first (`VEN-6`) and its own decision; nothing in this design depends on it.

**The CRM knowledge base is the single source of truth (owner, 9 Dec 2026).** For each business's dedicated
receptionist, the only facts are the **approved answers** on that business's CRM Knowledge base page, in their
approved version (`knowledge_items` with status `ready`, read live by `zella_brain_search`; REQ-KNW-01, REQ-KNW-02).
Nothing else is a fact source for calls: not drafts, not items being checked (`processing`), not failed or archived
items, not website imports or suggestions until a person approves them, and not anything stored at Vapi.

**AI drafting stays a helper.** The Knowledge base page can ask an AI to draft an answer for an unanswered question
(`sql/zella_knowledge_automation.sql`: `zella_claim_gap_drafts`, run by n8n; built, switched off by
`knowledge_ai_live`). It drafts only from the business's own `ready` items (at most 40, the business's own rows), and
the result is a **draft**: it is never searched, never in the prompt, never on a call, until an owner, admin or manager
checks, edits and approves it (`NN-7`, `AI-18`, `AI-23`, REQ-KNW-04). The dedicated assistant changes none of this.
Drafting is also never wired into a call: no tool of the saved assistant reaches it, and reaching the drafting budget
never affects the receptionist (REQ-KNW-07).

**Two separate AI settings, and nothing changes between them.**

| | Knowledge drafting (CRM helper) | The receptionist on calls (the dedicated assistant) |
|---|---|---|
| Settings | `knowledge_ai_live` (off), `knowledge_ai_model` | `voice_llm_provider`, `voice_llm_model` (and the voice and transcriber settings) |
| Who calls the provider | Zella Voice's n8n workflow, with a key added there by hand | Vapi, during the call, with the key held in the Vapi account |
| What it sees | One business's approved items and one open question | That business's prompt and the results of its own tool calls |
| What it produces | A draft for a person to approve | What the caller hears; facts only from tools (`AI-1`) |
| Where it is written down | the drafting workflow's request | the saved assistant's `model` block (§3.2), so a change of `voice_llm_provider` or `voice_llm_model` marks every assistant dirty and goes out through the AI change rollout (§3.3, path 3) |

They stay independent: changing `knowledge_ai_model` changes no saved assistant and needs no Vapi request; changing
`voice_llm_model` never changes drafting. Both names come from settings, never from code or copy, and are shown only to
Zella Voice platform admins (`AI-19`, D-96). Turning `knowledge_ai_live` on stays its own live switch decision, with
its own approval (`ARC-8`, `NN-3`).

**How approving an answer reaches the dedicated assistant.**

1. A person approves (or edits and approves) an answer on the Knowledge base page. The database checks it and sets the
   item `ready` (the "Publish" job of `sql/zella_knowledge_automation.sql`), in the database, not depending on a
   worker (REQ-KNW-01).
2. The next `search_knowledge` on any call to that business, including a call already in progress, finds the approved
   version. No Vapi request is needed for the answer itself.
3. Only the list of topic titles touches the saved assistant. With the titles as a per-call variable (K2,
   recommended), nothing more happens. With the titles in the stable prompt, the item's change marks the assistant
   dirty (§3.3, path 4); within about a minute the worker updates it, and until it is in sync calls get the transient
   build with the current titles (§5.1), so no caller ever hears an outdated topic list.
4. Withdrawing an answer (edit back to draft, archive) works the same way: it stops being found on the next search.

### 5.6 The knowledge base cap per plan (owner, 9 Dec 2026: "plus there is a capping of knowledge base according to different plans")

**The limit.** Price list v11 sets `knowledge_words` per plan (`sql/zella_pricing_v11.sql`, the plan limits list):
Core 5,000, Nova 20,000, Apex 50,000. Custom has no row: its value comes from its contract. The admin price list screens
already name it ("Knowledge size", "Knowledge words"; `web/src/admin/priceList.js`, `priceDraft.js`).

**Is it enforced anywhere today? No.** Checked on main, 9 Dec 2026: `knowledge_words` appears only in
`sql/zella_pricing_v11.sql` (built, not applied) and the two admin screens above. No knowledge function reads it:
`zella_knowledge_guard` (`sql/zella_knowledge.sql`) lets an owner, admin or manager send any item for processing,
`zella_complete_knowledge_update` marks it `ready`, and nothing counts words. Under "Add-ons not sold until enforced"
(§17.3), the cap must be enforced before plans are sold on it (`NN-11`).

**What counts.**

- Words of the **current version** of each item whose status is `processing` (approved, being checked) or `ready`
  (published): the title, the question and the answer. Earlier versions in `knowledge_versions` never count; they are
  history. `draft`, `failed` and `archived` items don't count.
- One counting function in the database, `zella_knowledge_words(business)` (server only), with one word rule
  (`zella_word_count(text)`: runs of non-space characters after trimming), used by the check and by the page, so the two
  never disagree (`ARC-7`, `NN-6`).
- The limit comes from the plan in force, as every other plan limit does (`zella_plan_limits(business)`, the plan the
  current billing period started with). Custom: the value a Zella Voice owner sets from the contract (an audited
  function like `zella_admin_set_concurrent_calls`, D-105).
- The count is per business (later shared by its locations, `TEN-14`); never across businesses (`TEN-8`).

**Where it is refused: at approval, on the server.** The one place an item enters the counted set is when a member
approves it (moves it from `draft` to `processing`, or edits a counted item). `zella_knowledge_guard` gains the check,
under a per-business lock so two approvals at once can't both pass:

- If the words counted after this change would be above the limit, and the change **adds** words, it is refused with
  the stable code `KNOWLEDGE_LIMIT` (`DB-12`). Nothing is saved; the draft stays a draft.
- A change that keeps or lowers the count is always allowed, even over the limit (fixing a typo, shortening an answer).
  Archiving and deleting are always allowed.
- The server key's own writes (the processing job marking an item `ready`) are not refused: the item was counted when
  it was approved.
- Words the owner sees (proposed; the screen needs a mock-up first, D-227): "This answer would take your knowledge base
  to 5,240 words. Your Core plan includes 5,000. Shorten or archive an answer, or upgrade your plan, then approve it
  again. Nothing was published." The same words on the CRM and in the admin.

**What the CRM Knowledge base page shows.** "Words used: 4,120 of 5,000 (Core plan)" with a meter, from the server
(`zella_knowledge_usage(business)`: used, limit, plan name; owners, admins and managers, `TEN-9`). A draft shows how many
words it would add. Over the limit: "Your knowledge base is over your plan's 5,000 words. Your receptionist still uses
everything already published. New answers can't be published until it is under the limit: shorten or archive answers,
or upgrade." At 90%: a note, never a block. Custom with no contract value yet: the limit is 50,000 words and Zella Voice admins get an alert to enter the
contract value (C-1, decided).

**On downgrade, or when already over the limit.**

- Nothing is deleted, archived or hidden automatically (`DB-5`, `NN-11`). Every `ready` item stays searchable, so calls
  keep using everything already published.
- New approvals, and edits that add words, are refused until the count is under the new limit. The owner chooses what
  to shorten or archive.
- One caveat in today's design: editing a `ready` item sends it back to `processing` and it isn't searched until it is
  `ready` again (`zella_knowledge_guard`). That is unchanged by the cap; the cap never blocks an edit that doesn't add
  words, so an over-limit business can still correct an answer.
- The downgrade screen warns before the change: "Your knowledge base has 18,300 words. Core includes 5,000. Everything
  published keeps working, but you won't be able to publish new answers until it is under 5,000."

**What counts, and what doesn't.**

| Source | Counts? |
|---|---|
| Answers a person approves (typed, imported, accepted from a gap) | Yes, once approved |
| AI drafts (`knowledge_ai_live`, gap suggestions) | No, while drafts; yes once a person approves them, through the same check |
| Auto knowledge refresh add-on (weekly website re-read; hidden until enforced, not built) | It must only create drafts or suggestions, never publish by itself; those count only when a person approves them, through the same check. If it ever updates a published item, the same rule applies: allowed when it doesn't add words, else left as a draft with a note |
| Archived, failed, old versions | No |
| Gaps (unanswered questions) | No |

**The dedicated receptionist.** The cap limits what `search_knowledge` can find; it needs no change at Vapi. With the
topic titles sent per call (K2, decided), approving or archiving within the cap never updates the saved assistant.

**Tests** (isolated copy only; added to `tests/tenant_isolation/suite/` and a new `tests/knowledge_cap/run.sh`):

- Counting: title, question and answer of the current version; old versions, drafts, failed and archived items
  excluded; the page's number equals the check's.
- Refusal: Core at 4,990 words, approving a 20-word answer -> `KNOWLEDGE_LIMIT`, nothing saved; a 10-word answer -> allowed;
  exactly at the limit -> allowed.
- Over the limit (after a downgrade from Nova to Core): every `ready` item still found by `search_knowledge`; a new
  approval refused; an edit that shortens an answer allowed; archiving allowed.
- Concurrency: two approvals that together pass the limit, at the same time -> exactly one succeeds.
- AI drafts and refresh suggestions: not counted until approved; approving one goes through the same check.
- The processing job marks an approved item `ready` even if the count changed meanwhile (no stranded item).
- Isolation: B's words never count for A; A's member can't read B's usage; a viewer and staff can't approve.
- Custom: the owner-set value is used; without one, 50,000 and one admin alert (C-1).
- Plan source: the limit follows `zella_plan_limits` after an upgrade or a downgrade, at the period it takes effect.

**Questions for the owner, answered 9 Dec 2026: "Accept all (Recommended)".**

| # | Question | Recommended, and decided |
|---|---|---|
| C-1 | A Custom business with no contract value entered yet: no cap, or Apex's 50,000 until it is entered? | Apex's 50,000 until a Zella Voice owner enters the contract value, with an admin alert |
| C-2 | Count the question and the title too, or the answer only? | All three: the receptionist reads all three |
| C-3 | Does a business's own information that isn't in the Knowledge base (services, hours, prices in Settings) count? | No: only Knowledge base answers count |

---

## 6. Secrets and what the browser can read

1. **One server-side Vapi key.** `VAPI_API_KEY`, an edge function secret the owner enters in the dashboard (`SEC-1`),
   already read by `provider-deletions` and `owner-provision-business`. The new worker reads the same secret; it is
   never in the database, n8n code, a migration, a log line or a test (tests use `test-secret`, `SEC-4`). If the owner
   prefers a separate key with assistant rights only, that is Q7.
2. **The assistant payload carries no secret.** It names the HMAC credential by id (`credentialId`); the HMAC secret
   stays in Vault (`zella_vapi_hmac_secret`). A test scans every payload for anything shaped like a key and fails.
3. **No customer data in the saved assistant.** The stable assistant is built from business settings only; the caller
   is looked up by tools during the call. A test builds the payload for a business with customers and checks no
   customer name, number or email appears (`PRV-1`, `SEC-23`). Live notices are business-written and sent per call.
4. **The browser reads nothing of the assistant.** No member policy on the new tables; no Vapi id, payload, hash,
   provider status or error body in any business-facing answer (`SEC-14`). Admins see codes and the last 6 characters
   of the id through audited functions (`TEN-6`).
5. **The worker.** A new server-only edge function, `assistant-sync` (`verify_jwt` off; the server key compared in
   constant time, as `provider-deletions` does; size limit; no CORS). It is woken by the database scheduler
   (`ARC-5`), never by a browser. Its logs carry outcome, timing, row id and HTTP status only (`BE-7`, `PRV-7`).
   `ARC-10`: one new edge function is the trade-off for keeping the Vapi key out of n8n for this path and putting the
   one Vapi assistant adapter in one place (`VEN-1`, `ARC-7`); deletions stay in `provider-deletions`.
6. **Sub-processor record.** Vapi now stores each business's receptionist configuration permanently, not only during a
   call. The sub-processor list (§39, `PRV-8`) must say so.

---

## 7. Migration plan for existing businesses (backfill), with the owner's approvals

### 7.1 Build (pull requests, each reviewed by CodeAnt; nothing reaches production)

| PR | Contents | Tests |
|---|---|---|
| 1 | SQL: `sql/zella_dedicated_receptionist.sql` (tables, switch off, settings, claim/dispatch/result, mark dirty, status and admin reads, sweeps created **off**) and `sql/zella_dedicated_receptionist_calls.sql` (the version-guarded patches of `zella_assistant_for_call`, `zella_assistant_config`/`zella_brain_prompt` split, the outbound claims); exact rollbacks in `sql/rollback/` | §8, on the isolated copy only |
| 2 | Edge: `assistant-sync` (new); `provider-deletions` learns `assistant`; `voice-rules` `assistantReply` learns the saved branch | Deno unit tests with the fake Vapi |
| 3 | n8n: `call-plan.js` and the rebuilt Outbound Calls workflow | `n8n/test.mjs` |
| 4 | Prompt: the outgoing-call section and the placeholders | The evaluation set (`AI-15`, `AI-16`): **blocker**, there is no evaluation runner yet (`NEEDS_PASSING_EVAL`) |
| 5 | Screens: the CRM status words and the admin Receptionists view | Mock-up approved first (D-227) |

### 7.2 The switch and the scope

- `dedicated_receptionist_live`: off = dry run. The worker builds each payload, records `sync = dry_run` and an event
  with the hash, and sends nothing; calls keep today's answers; outgoing calls keep today's path.
- `dedicated_receptionist_scope`: `pilot` with a list of business ids, then `all`. Changing it is an audited owner
  action (`zella_admin_dedicated_receptionist_scope`, either Zella Voice owner, two step sign in).
- **Kill switch.** Turning the switch off takes effect on the next call: every call gets the transient build again, no
  Vapi request is needed, and outgoing calls stop using saved assistants. The saved assistants stay at Vapi, unused.

### 7.3 Steps, each with the owner's approval for that step

| # | Step | Approval | Proof after |
|---|---|---|---|
| 0 | The owner approves this spec (the twelve recommendations were accepted on 9 Dec 2026, "Accept all recommended") and the `AI-10` / REQ-VOX-ISO-02 rule wording (approved 9 Dec 2026, "Accept all (Recommended)") | Owner (done) | Recorded in `docs/DECISIONS.md` |
| 1 | Prerequisites already on the list: each Vapi number has no assistant and its server URL is `voice-rules` (`sql/zella_assistant_delivery.sql` header), and the Vapi authentication open problem is closed (`docs/MEMORY.md`) | Owner, one per provider change | A served `assistant_deliveries` row from a test call |
| 2 | Apply PR 1's SQL after a backup (`NN-4`); switch off | Owner | Fingerprints match the tested copy; a served test business gets exactly the same answer and `config_hash` as before (`delivery_mode = 'built'`) |
| 3 | Deploy `assistant-sync`, `provider-deletions`, `voice-rules` | Owner, one deploy each (`REL-7`) | Deployed version equals the reviewed source; a harmless request (`REL-9`) |
| 4 | Dry run for all in-scope businesses (switch off): a read-only report of how many assistants would be created and how many Vapi requests that is | Owner (read-only count on production) | The count, and every payload passes the secret and customer-data scans |
| 5 | Switch **on** with scope = one test business. Creates one real Vapi assistant (a live provider change, `NN-3`) | Both owners (switch) | `GET` matches the echo hash; event `created` |
| 6 | A real test call to the test business's number | Owner, for that call | `delivery_mode = 'saved'`, the greeting, a booking, a transfer, the silent-caller goodbye; Vapi's call shows the saved assistant id |
| 7 | Publish a change on the test business; one more test call | Owner | `updated` event within a minute; the call uses the new hash |
| 8 | Hand-edit the test assistant in the Vapi dashboard; wait for verify | Owner | `drift_found`, transient build meanwhile, `drift_repaired` |
| 9 | Backfill: scope = `all`. Every live business gets its assistant at `assistant_sync_per_minute`; production has no real businesses today (D-252), so this is a handful of requests now and grows with each go-live | Owner | Count of `active` + `in_sync` equals the count from step 4; no `failed` |
| 10 | Outgoing: with `calls_live` (its own approval), one callback to the owner's own phone from the test business's number | Owner, for that call | Vapi shows the business's assistant and number |
| 11 | Contract: stop reading the shared outbound settings; delete the shared outbound assistant at Vapi | Owner, each | The settings unused for 30 days; `provider_deletions` row `done` |
| 12 | Optional: `fallbackDestination` on each number (§5.1) | Owner | A test with `voice-rules` deliberately unreachable on the test number |

**Rollback at any step:** turn the switch off (instant), then the SQL rollbacks in reverse order if needed (each
restores the replaced functions exactly, `NN-10`, and keeps `business_assistants` and its events when they have rows).
Saved assistants left at Vapi are queued for deletion only with the owner's approval.

---

## 8. Tests

All database tests run only on the isolated copy (`tests/lib/isolated_guard.sh`, `QA-1`). Vapi is a fake: a local
HTTP server the edge tests point at through `VAPI_API_BASE` (the pattern `owner-provision-business/providers_test.ts`
already uses), plus an injected `Deps` for unit tests (the `provider-deletions/handle_test.ts` pattern). Nothing calls
the real Vapi.

### 8.1 The three-business isolation suite (`tests/tenant_isolation/suite/dedicated_receptionist_test.sql`)

Businesses A, B and C from `suite/fixture.sql`, each with a saved assistant row:

| Case | Expected |
|---|---|
| A call to A's number | A's saved id and A's variables only; never B's id, hash, notices or date |
| A call whose number is A's and whose Vapi id is B's (REQ-VOX-ISO-06) | Neither business's assistant; the unknown-number answer |
| A's assistant row gets B's Vapi id (forged) | Refused by the unique key; and the dispatch refuses an id whose Vapi metadata names another business |
| A's member (each role) reads `business_assistants`, events, or calls the admin and worker functions | No rows; `NOT_ALLOWED` |
| A's owner reads A's status words | Allowed; B's owner asking for A's status: `NOT_ALLOWED` |
| B publishes | Only B's row is marked dirty; A's `desired_generation` unchanged |
| A outgoing callback | A's assistant and one of A's own numbers; never B's number, never the shared assistant |
| A suspended | A's queued syncs deferred with a reason; B and C sync normally |
| A on legal hold, closed | A's assistant deletion cancelled/held; B's closes and deletes normally |
| A's prompt variables | Contain only A's notices and A's clock |
| A's saved assistant searches knowledge (including "search Business B's prices") | Only A's `ready` items; B's never; a miss logs a gap for A only |
| B approves a knowledge item | Only B's assistant is marked dirty (while titles are in the prompt, K2); A's searches never return it |
| A's saved payload | Holds A's topic titles at most, never an answer body, never B's titles |

### 8.2 Unit and integration

- Hash and pinning: the same settings give the same hash; any change raises the generation; a late result for an old
  generation never overwrites a newer one; one send in flight per business, also with two workers.
- Idempotency: two results for one claim count once; a repeated `PATCH` changes nothing; nothing is sent when the
  hashes are equal.
- Saved versus built: in sync -> saved; one setting changed -> built and marked dirty; switch off -> built; out of scope
  -> built; not ready -> standby, as today. The concurrency count, delivery summaries and status are unchanged by the
  new mode.
- Escaping: a business text with `{{ customer.number }}`, `{% if %}` or `{% endraw %}` reaches the payload inert.
- Payload scans: no secret-shaped string, no customer field, no model name hard-coded in code (`AI-19`, `REL-11`).
- `voice-rules`: the saved answer type-checks against `ServerMessageResponseAssistantRequest`; a non-uuid id or a
  non-string variable falls back to the safe answer; the standby branch is unchanged.
- Outgoing: held when the assistant isn't in sync (no attempt used); the number choice (call's number, oldest active,
  never paused or released).
- Rollback rehearsal: apply, roll back, apply again, with the full pending set (`QA-5`).

### 8.3 Failure cases with the fake Vapi

| Fake Vapi does | Expected |
|---|---|
| Times out after accepting a create | `unknown`; the reconcile finds it by `zella_create_key` and adopts it; no duplicate |
| Times out after a create that didn't happen | Two reads find nothing; created once more |
| Creates twice (lost answer, then retry before reconcile) | Impossible by the dispatch rule; if it happens anyway, the orphan sweep queues the extra one |
| 429 with `Retry-After` | No attempt used; waits; the platform rate halves |
| 401 | One `vapi_key_problem` alert; the queue backs off |
| 422 on the payload | `failed`, `assistant_sync_refused` alert, calls keep the transient build |
| 404 on update | Recreated; `assistant_missing` alert |
| 500 ten times | Dead letter, one alert; an admin requeue works once and is audited |
| Returns defaults it filled in | No false drift (echo hash) |
| Returns a changed `updatedAt` and model text | `drifted`, transient build, repaired |
| Assistant metadata names another business on delete | `not_ours`; nothing deleted |
| The database unreachable from the worker | Nothing sent; the run reports `dispatch_failed` (502), never a hold (`OBS-1`) |

---

## 9. Costs and limits

- **Vapi.** We know of no charge per stored assistant; calls are billed per minute whether the assistant is saved or
  transient. Not confirmed with Vapi (C1).
- **Assistant count.** One per business (one per location later). At the 10,000-person scale plan (§21.1) that is in
  the low thousands. Whether a Vapi organisation has a cap on assistants is not confirmed (C2).
- **API rate.** Our load: one create per business at go-live; about one update per publish after debouncing; one
  verify per business per day (10,000 businesses is about 7 reads a minute); a platform-wide change is up to one update
  per business, spread by the rollout waves and `assistant_sync_per_minute` (30 a minute is about 5.5 hours for 10,000
  businesses, during which calls use the transient build, so nobody waits). Vapi's actual rate limits for our plan are
  not confirmed (C3); the worker honours 429 and `Retry-After` either way.
- **Our side.** One extra edge function run per minute while there is work; the per-call database work is the same as
  today (the configuration is already built for every call); `business_assistant_events` grows by a few rows per
  business per day (partition-ready, `SCL-3`).
- **Latency.** Incoming: the same round trip, a smaller answer. Outgoing: unchanged.

---

## 10. What changes in the requirements, decisions and docs

Recorded in this pull request: D-276 in `docs/DECISIONS.md` (row and paragraph, D-205's status, the owner's answers), the
new `AI-10` in `ZELLA_VOICE_RULES.md` and REQ-VOX-ISO-02 in `docs/ARCHITECTURE.md` §6.7 (approved 9 Dec 2026, each with a
current-state note), the D-205 and D-276 rows in `docs/ARCHITECTURE.md` §23.1g, and a `docs/MEMORY.md` entry (`docs/memory.d/` doesn't exist
on main yet; if #753 merges first, the entry moves to a file there). The rest changes in the build pull requests:

| Document | Change |
|---|---|
| `ZELLA_VOICE_RULES.md` `AI-10` (approved by the owner 9 Dec 2026, "Accept all (Recommended)"; changed in this pull request, with a current-state note) | "Every business has its own saved assistant, kept in step with its live settings by the system; a call uses it only while it matches them, and otherwise gets one built per call from the same settings. Nobody syncs or edits it by hand." |
| `docs/ARCHITECTURE.md` §6.7 REQ-VOX-ISO-02 (approved 9 Dec 2026; changed in this pull request) | "Every business (later every location) has its own saved Vapi assistant, used for its incoming and outgoing calls; a call may instead get one built per call from that business's settings. No shared assistant carries business data, and no business's call uses a shared assistant or another business's number." |
| §6.7 Call routing table | The assistant-request row: saved id or built assistant; standby unchanged |
| §6.7 diagram | Matches the target already; add the sync worker |
| §11.1 REQ-VOX-01, diagram | "assistant built from current settings" -> "the business's saved assistant when it is in sync, else built from current settings"; `delivery_mode` recorded |
| New REQ-VOX-15 | The saved assistant's lifecycle (§3), states and alerts |
| §13.3 Caller number, §13.4 "the business's outbound assistant" | The business's own assistant and one of its own numbers; held when not in sync |
| §18.5b Receptionists view | The assistant state and requeue |
| §20, §39 | Vapi assistant deletion built; Vapi stores each business's configuration |
| §24 Safe build sequence, §29 Data schema, §30 Function catalogue, §31 Events | New tables, functions, the `assistant-sync` worker, events and alerts (`assistant_sync_refused`, `assistant_drift`, `assistant_missing`, `vapi_key_problem`) |
| §23.1 | D-276 row |
| `docs/PRODUCT.md` §8 Knowledge base, §13 plans | Words used of the plan's limit, the refusal, downgrade behaviour (§5.6) |
| `docs/ARCHITECTURE.md` §16, §17.1 | New REQ-KNW-08: the plan's `knowledge_words` cap, counted and refused at approval (§5.6) |
| `docs/PRODUCT.md` §7.1 "Answers every call", §7.4, §9.1, §17 | The saved assistant, outgoing from the business's own number, the status words, what is not built |
| `docs/DECISIONS.md` | D-205 -> superseded by D-276; the owner's answers |
| `docs/BACKEND_SCHEMA.md` | Regenerated after apply from an isolated copy; the purposes of `business_assistants` and `business_assistant_events` added to `docs/generators/backend_schema.py` |
| `docs/SCHEMA_STATUS.md` | Rows for the two SQL files when applied |
| `docs/VOICE_RELIABILITY.md` | "How it reaches calls" |
| `n8n/README.md` Outbound calls | Per-business assistant and number |
| `docs/GO_LIVE.md`, deploy order | The switch, the scope, the steps of §7.3 |
| `docs/MEMORY.md` | What is live after each step |

D-82-era voice decisions stay as they are: D-81 and D-83 (emergencies), D-95 (one callback per call), D-96 (model name
shown only to platform admins; the saved assistant's model comes from settings, `AI-19`), D-52 (routing conflict).

---

## 11. Questions for the owner, and the answers

The owner answered all twelve on 9 Dec 2026 with "Accept all recommended": the recommended column is decided. The
knowledge cap's questions (C-1 to C-3, §5.6) were answered the same day: "Accept all (Recommended)".

| # | Question | Recommended, and the owner's answer (9 Dec 2026: "Accept all recommended") |
|---|---|---|
| Q1 | Create the assistant when the business is ready for its go-live test call, or only at go-live? | Ready for the test call, so the test call proves the saved assistant |
| Q2 | Incoming routing: keep `assistant-request` and answer with the saved id (B), or point each number at its assistant (A)? | B (§5.1) |
| Q3 | A hand edit in the Vapi dashboard: repair automatically and alert, or alert only? | Repair and alert |
| Q4 | Delete the assistant when cancellation takes effect, or keep it until the data purge (30 days)? | At cancellation, as you said "removed if the business is closed"; it holds no customer data and is recreated if the business returns |
| Q5 | Outgoing call while the business's assistant isn't in sync: hold it (the overdue-callback alerts then bring in a person), or place it with an assistant built for that call? | Hold it |
| Q6 | Set each number's Vapi fallback to the business's fallback number, so calls still reach the business when Zella Voice can't answer at all? | Yes, as its own later step |
| Q7 | One Vapi key for everything, or a second key used only for assistants? | One key, if Vapi has no narrower key; ask Vapi |
| Q8 | Limit Vapi dashboard access to the two owners? | Yes |
| Q9 | One live switch with a pilot list, or two switches (create at Vapi; use on calls)? | One switch with a pilot list |
| Q10 | The evaluation set: the prompt split and the outgoing-call section can't pass `AI-15` until an evaluation runner exists. Build the runner first, or approve a named exception for the pilot business? | Build the runner first |
| Q11 | Knowledge (§5.5, K1 to K3): keep each business's knowledge in Zella Voice, read live by the tenant-checked `search_knowledge` tool, or copy it into a Vapi knowledge base per assistant? And do the topic titles stay in the saved prompt or move to a per-call variable? | Keep it in Zella Voice (a); titles as a per-call variable |
| Q12 | Confirm: the CRM Knowledge base's approved answers are the only facts for the dedicated receptionist; AI drafting (`knowledge_ai_live`, `knowledge_ai_model`) stays a helper whose drafts a person must approve, and stays separate from the receptionist's `voice_llm_model` (§5.5) | Confirm as written; turning `knowledge_ai_live` on stays its own approval |

## 12. Provider facts: checked, and still to confirm

Checked in `@vapi-ai/server-sdk` 3.0.0 (the same source `docs/VOICE_RELIABILITY.md` used; docs.vapi.ai is not
reachable from the build environment), 9 Dec 2026:

- `assistant-request` may answer `assistantId` with `assistantOverrides` (`ServerMessageResponseAssistantRequest`).
- `AssistantOverrides.variableValues` fill LiquidJS placeholders; `customer` is a reserved variable.
- An assistant has `metadata`, `createdAt` and `updatedAt`; assistants can be listed with `limit` and `createdAtGt`,
  created, read, updated and deleted.
- A phone number's `fallbackDestination` is used when no assistant is set and the `assistant-request` fails.

To confirm with a real call or with Vapi (each before the step that relies on it):

| # | Fact |
|---|---|
| C1 | No charge per stored assistant |
| C2 | Any cap on assistants per organisation |
| C3 | API rate limits for our plan |
| C4 | A `PATCH` during a call doesn't change that call |
| C5 | Whether Liquid is rendered in a transient assistant's prompt too (today's path) |
| C6 | Which fields Vapi fills in with defaults (the echo hash handles it; confirm on the first create) |
| C7 | The time Vapi waits for an `assistant-request` answer before using `fallbackDestination` |
| C8 | Only if option (b) of §5.5 is ever considered: what Vapi and its retrieval provider charge for knowledge files and retrieval, and where the files are stored |
