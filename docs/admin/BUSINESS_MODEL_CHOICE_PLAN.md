# Plan: choose the AI model for one business

Owner request, 5 Dec 2026: in the Zella Voice admin, under **AI and phone**, the two Zella Voice owners can choose the
AI model one business uses.

**Status: plan only.** Nothing here is built or applied. No product code, no migration, no live switch, no
production change. Each build step below is its own pull request, and each production step needs the owner's
approval (NN-3, NN-4, DEC-1).

Rules that shape this plan: AI-15, AI-16, AI-19, BIZ-4, BIZ-10, BIL-1, BIL-8, CST-1 to CST-3, PRV-8, PRV-10, ARC-6,
ARC-7, ARC-8, TEN-1 to TEN-10, SEC-5 to SEC-9, DB-3, DB-4, DB-13, SCL-1, SCL-3, UX-1 to UX-23, NN-6, NN-11.

---

## 1. What the owners decided (5 Dec 2026)

| # | Question | Answer |
|---|---|---|
| 1 | Who makes the change | Only the two Zella Voice owners: the owner and the partner (`zella_platform_is_approver`). One of them acts alone. No request and approve step. |
| 2 | Which AI jobs | All six model settings: `voice_llm_provider` and `voice_llm_model` (phone calls), `call_intel_model` (call summaries), `knowledge_ai_model` (knowledge drafts), `review_ai_model` (review reply drafts), `spam_ai_model` (spam opinion). Only for businesses on **Nova and above**. |
| 3 | Where | AI and phone, a list of businesses with a model dropdown in front of each business name. |
| 4 | Price | No price rule. Nothing changes a business's price by itself (BIL-1). **Price effect: owner to decide** (decision D4). The cost of each choice is still metered per business and per model (CST-1, CST-3). |
| 5 | "Recommended" | Each dropdown shows "Recommended" next to the model best suited to the business's industry, regulated industries included. How a recommendation is set is decision D2. |

### What "Nova and above" includes

From `sql/zella_pricing_v11.sql` (`pricing_plans`, `sort_order`) and `docs/admin/PRICING_BUILD.md` §2, the plans in
order are **Core, Nova, Apex, Custom**. "Nova and above" means:

| Plan tier (`business_plans.tier`) | Can have its own model |
|---|---|
| `core` | No |
| `nova` | **Yes** |
| `apex` | **Yes** |
| `custom` | **Yes** |
| `base`, `pro` (old tiers, test data only, being retired by the contract step in PRICING_BUILD §2) | No (decision D6) |
| No saved plan, or only a shared subscription plan | No (fails closed, SEC-9; decision D6) |

The threshold is stored as data (platform setting `business_model_choice_min_tier`, value `nova`) and compared by the
catalog's `sort_order`, so no screen or function has a plan name written into a branch (ARC-6).

---

## 2. How each AI job finds its model today

Traced on `origin/main` (e4430847). Every job reads one platform-wide setting through `zella_setting(...)`. Nothing
reads a per-business value. `sql/zella_ai_rollouts.sql` says the same: "Nothing applies a model per business yet."

| Job | Setting | Where it is read | How the worker gets it |
|---|---|---|---|
| Phone calls (inbound) | `voice_llm_provider`, `voice_llm_model` | `zella_assistant_config(business)` (`sql/zella_voice_assistant.sql`, baseline `05_functions_1.sql`), called per call by `zella_assistant_for_call` from the `voice-rules` edge function | The assistant is built fresh for every inbound call (`sql/zella_assistant_delivery.sql`), so a per-business value would reach the **next** call with nothing to sync. The function also checks the value against the provider's model list it holds and refuses any provider it has not checked. |
| Phone calls (outbound) | none | `n8n/src/call-plan.js` sends a stored provider assistant id (`assistantId: c.assistant_id`) | The outbound assistant is stored at the provider, not built per call. **A per-business model would not reach outbound calls** until outbound calls are built per call too (see §15, surprise 5). AI talk-back is off until counsel approves the consent wording (L1). |
| Call summaries | `call_intel_model` | `zella_claim_call_insights` (`sql/zella_business_clock.sql`, after `sql/zella_model_defaults.sql`) | Put on each claimed item (`'model', v_model`) and saved on `call_insights.model`. |
| Knowledge drafts | `knowledge_ai_model` | `zella_claim_gap_drafts` | Put on each claimed item. |
| Review reply drafts | `review_ai_model` | `zella_review_claim_ai` | Put on each claimed item. |
| Spam opinion | `spam_ai_model` | `zella_spam_claim_work` | Put on each item's `ai` request. |

Good news for the design: every claim already puts the model **on each item**, and each item already knows its
business. So a per-business model is a change inside the claim functions only. The n8n workers keep reading
`item.model` and decide nothing (ARC-3, AUT-2).

Two existing guards stay as they are:

- `sql/zella_ai_model_gate.sql`: the allowed list `ai_model_choices`, `ai_model_eval_runs`, change requests, and a
  trigger that refuses API writes to the six platform settings.
- `sql/zella_model_defaults.sql` (applied): no model name as a fallback inside database functions. A missing setting
  means no work is claimed for call summaries, knowledge drafts and review drafts (for calls, a "not ready" problem);
  for spam, only the AI opinion step is skipped, and `zella_spam_claim_work` still claims incidents and weekly reports.
  Never a guessed model.

---

## 3. Precedence (ARC-6)

```mermaid
flowchart LR
  P["Platform setting<br/>(today's value for everyone)"] --> I["Industry recommendation<br/>shown in the dropdown only,<br/>never applied by itself"]
  I --> B["Business choice<br/>(only if every check passes now)"]
  B --> E["Model the job uses"]
```

1. **Platform setting** (`platform_settings`): the value every business uses unless a valid business choice exists.
2. **Industry recommendation**: a label in the admin dropdown. It never changes what a business uses. Turning a
   recommendation into a business's model is always an owner's pick.
3. **Business choice**: used only when **all** of these hold at the moment the job asks:
   - the kill switch `business_model_choice_live` is on (decision D8);
   - the value is on the allowed list (`ai_model_choices`; the foreign key in §4.1 keeps a value in use from being
     removed, so this always holds for a stored choice);
   - the latest evaluation run for that value **for this business's industry** passed (decision D1); for phone
     calls, that run was also made with the provider of the business's voice pair;
   - the business's plan in force now is Nova or above;
   - the choice is not paused.

If any check fails, the job uses the platform setting and the reason is recorded. A call is never refused because a
business choice stopped being valid (REL-3, BIL-5).

Future rollouts (`sql/zella_ai_rollouts.sql`) fit between 1 and 3: when the rollout applier is built, it uses the
same one resolver (ARC-7). A business with its own choice for a setting is **pinned**: a platform rollout of that
setting skips it (decision D11), and it cannot be picked as that rollout's pilot.

**One resolver, one place (ARC-7):** `zella_ai_model_for(p_business uuid, p_key text)` returns
`{ value, provider, source: 'business' | 'platform', reason }`. Server only (`service_role`); never granted to
`authenticated` or `anon`. Every job calls it; nothing else decides. Its callers pass the bound business (the call's
verified mapping or the claimed item's envelope, TEN-11), never a value from a payload, and no cache of its answers
is keyed without `business_id` (TEN-8).

---

## 4. Data

All new tables: row security on, no policies, `revoke all` from `public`, `anon`, `authenticated`; `service_role` gets
`select` only. Every write goes through a `security definer` function with a pinned `search_path` that authorizes
first (SEC-5, SEC-6, SEC-8). Business members get nothing new.

### 4.1 `business_ai_models` (tenant-owned, TEN-10)

One row per business and setting that has its own choice.

| Column | Rule |
|---|---|
| `business_id uuid not null` | references `businesses (id)` on delete cascade (TEN-1) |
| `setting_key text not null` | one of `zella_ai_model_keys()` |
| `value text not null` | with `setting_key`, references `ai_model_choices (setting_key, value)` **on delete restrict**, so a value can't leave the allowed list while a business uses it |
| `eval_run_id uuid not null` | references `ai_model_eval_runs (id)`: the passing run the choice was made on |
| `state text not null` | `active` or `paused` (check) |
| `paused_reason text` | `plan_below_min`, `eval_not_passing`, or null; check: set exactly when paused. There is no "not on the list" pause: the foreign key above refuses removing a value a business uses, so an owner clears or changes those choices first |
| `reason text not null` | 3 to 300 characters, typed by the owner |
| `chosen_by uuid not null`, `chosen_at timestamptz not null` | who and when |
| primary key | `(business_id, setting_key)`: uniqueness includes `business_id` (TEN-10) |
| index | `(setting_key, value)` for "which businesses use this value" (DB-15) |

**Phone calls are one choice.** `voice_llm_provider` and `voice_llm_model` are written together, in one transaction,
as two rows, or not at all (check function `zella_business_voice_pair_ok`). The resolver never mixes a business
provider with a platform model. The pair also changes state together: clearing either key clears both rows in one
transaction ("Platform default" for phone calls), a pause of either row (plan or evaluation) pauses both with the
same reason, and resume re-checks and resumes both or neither.

### 4.2 `business_ai_model_history` (tenant-owned, append-only)

Every set, clear, pause and resume: `business_id`, `setting_key`, `old_value`, `new_value`, `action`, `actor` (null
for an automatic pause), `reason`, `eval_run_id`, `at`. No updates or deletes (trigger refuses). This is the before
and after record DB-13 asks for, and the source for undo.

### 4.3 `industry_ai_model_recommendations` (platform-owned, TEN-10)

`industry_id`, `setting_key`, `value`, `eval_run_id not null` (a passing run for that industry), `set_by`, `reason`,
`set_at`; primary key `(industry_id, setting_key)`; plus an append-only history table like 4.2. Only the two owners
write it (decision D2, option A).

### 4.4 Changes to existing tables (expand only, DB-6)

| Table | Change | Why |
|---|---|---|
| `ai_model_eval_runs` | add `industry_id uuid null` (references `industries`), add `provider text null` (required when the key is `voice_llm_model`), index `(setting_key, value, industry_id, seq desc)` | today a run has no industry, so "passed for this business's industry" can't be answered (AI-16, BIZ-10) |
| `zella_ai_model_eval_record` | new overload with `p_industry` and `p_provider`; the old one keeps working and records a run with no industry | the future runner records one run per industry |
| `assistant_deliveries` | add `llm_provider`, `llm_model`, `model_source` (`business` or `platform`) | which model each call was served with, for cost by model |
| `knowledge_gaps`, `reviews`, `spam_incidents`, `call_insights` | **no new column.** The model used for each item is kept only in the server-only `ai_job_attempts` table below. `knowledge_gaps` and `spam_incidents` already allow tenant SELECT (`knowledge_gaps_member_select` for every active member; `spam_incidents_read` for owners, admins and managers, with table grants to `authenticated`), so a model column there would show each business its model, against §8. `call_insights.model` already exists; `call_insights` has no SELECT grant to `authenticated` (`sql/baseline/10_table_grants.sql`), so it stays server only, and the test below keeps it so | §8 (owner only) |
| new: `ai_job_attempts` (tenant-owned, **server only**: row security on, no policy, no grant to `anon` or `authenticated`; `service_role` writes only through the envelope functions) | one row per claim attempt: `business_id`, `job`, `source_table`, `source_id`, `claim_token_hash` (sha256, never the token), `provider`, `model`, `source` (`business` or `platform`; all three null when the claim carries no AI request: a spam claim with no spam model, see below), `claimed_at`, `claim_expires_at`, `completed_at`, `outcome` (`done`, `claim_lost`, `failed`, null while open). Primary key `(business_id, source_table, source_id, claim_token_hash)` (TEN-10); index `(source_table, source_id, claimed_at desc)` for "the item's current claim" (DB-15). **Every claim writes its row**, with or without a model: the spam queue's completion checks its token through this table, so a spam incident or weekly report claimed with no spam model (the AI opinion skipped) gets a row with a null model and completes as usual; a usage report on an attempt with no model is refused (`NO_MODEL`) and writes nothing, since no AI call was made. When that attempt is also stale, the answer is `CLAIM_LOST` (the token check comes first), and still no result and no usage is written | where the work envelope, and the model each attempt was claimed with, live, unseen by the business. Chosen over column grants on the item tables: those need table SELECT revoked and every other column granted again, and any column added later is a new chance to leak |
| The four AI job queues (call summaries, knowledge drafts, review reply drafts, spam opinion) | each claim gets the work envelope of `docs/ARCHITECTURE.md` §6.9 (D-179, `TEN-13`) as one `ai_job_attempts` row: `claim_token_hash` (sha256, never the token), `claimed_at`, `claim_expires_at`, and the `provider`, `model` and `source` the resolver gave at that claim. Nothing of it is stamped on the item, which a member may read. Each completion takes the business, the item and the claim token, and the database checks them before it records the result or any usage: another business's item answers `TENANT_MISMATCH`, a stale token (an earlier attempt of the same item and business: a claim that timed out and was claimed again) answers `CLAIM_LOST` and records no result, but it does record that attempt's usage (§4.5): the provider was paid for it. A stale attempt claimed with no model (a spam claim with no spam model, so no AI call was made) answers `CLAIM_LOST`, records no result and writes no usage: the null-model rule wins, as there is no paid call to record. A token that matches no attempt of that item records nothing (`CLAIM_LOST`). Usage is written with the model of that attempt's row, never one stored later; an attempt whose row has no model writes none. A queue already moved to the envelope by the G4 rollout (D-179) is reused as it is. The old paths are closed in the same step (the #716 lesson). For the call summary, knowledge draft and review draft queues, the old claim and completion functions that take only an item id are revoked from `service_role` (they answer `CLAIM_TOKEN_REQUIRED`). The spam queue is different: its completion, `zella_spam_finish_work(p_incident_id, p_claim, p_result)`, already takes a claim token and checks it against the stored claim (`spam_incidents.workflow_claim`, kept raw); it is adapted, not revoked: it also takes the business (`TENANT_MISMATCH`), checks the token's hash in `ai_job_attempts` instead of the raw token (`spam_incidents.workflow_claim`, which owners, admins and managers of the business can read today, is no longer written and is cleared on the items still holding one), and records usage with the model stamped at the claim (none when the claim had no model: `NO_MODEL`, or `CLAIM_LOST` for a stale token); its tests cover the existing token check as well as the new business check. For every queue, and a guard trigger lets a claimed item's status and claim columns change only through its envelope functions, so a direct `service_role` update can't bypass the token check | a late result from an old claim can never be recorded, or counted against a newer model |

### 4.5 Usage and cost by model (CST-1, CST-3, BIL-9)

- **`ai_model_usage`** (tenant-owned, append-only, ready for monthly partitions, SCL-3): `business_id`, `job`,
  `provider`, `model`, `source` (`business` or `platform`), `seconds` (calls) or `input_tokens` and
  `output_tokens` (jobs), `source_table`, `source_id`, `occurred_at`. No message text, transcript or phone number
  (PRV-7).
  - **Counted once per attempt (BE-4, BIL-3, TEN-10).** The key is `(business_id, source_table, source_id, job,
    attempt)`, with `business_id` in it. `attempt` is the claim's `claim_token_hash` for a job (one per
    `ai_job_attempts` row) and the delivery id for a call (a call has one end-of-call report). Each attempt is a
    separate provider bill: when a claimed attempt uses tokens and its completion is lost, the item is claimed again
    under a new token, and both attempts' costs are stored, each under its own key. Only a repeat of the same
    attempt's report is a retry. A unique key on a table partitioned by month must include the partition key, so the
    key is kept in a small unpartitioned table, `ai_model_usage_keys` (the same five columns, primary key on all
    five, server only, row security on, no grants). The usage row and its key are written in one transaction, and a
    key that already exists means the report is a retry: nothing is written. `ai_model_usage` gets an `attempt`
    column too.
  - **Where the business comes from (TEN-4, TEN-13).** A usage row's `business_id` is always the source row's own
    `business_id` (the call or `assistant_deliveries` row, or the claimed work item), never a value the worker
    reports.
  - Calls: written when the end-of-call report is recorded, with the model from `assistant_deliveries`.
    `assistant_deliveries.business_id` can be null on `main`: a delivery with no business writes no usage row; it is
    quarantined and alerted (TEN-12), never assigned to a business by guesswork.
  - Jobs: the worker reports the provider's token counts in the completion call it already makes. The database first
    checks the envelope (the claimed item, its business and the claim token) against the item and its
    `ai_job_attempts` rows, then writes the row with the item's business and that attempt's model; another business
    is refused with `TENANT_MISMATCH` and writes nothing. A stale attempt's report (`CLAIM_LOST`) still writes its
    usage under its own attempt key, and nothing else, when that attempt was claimed with a model. A stale attempt
    claimed with no model answers `CLAIM_LOST` and writes no usage (no AI call was made; the `NO_MODEL` rule); a
    current one with no model answers `NO_MODEL`. The worker decides nothing.
- **`ai_model_rates`** (platform-owned): `provider`, `model`, `unit` (`per_minute`, `per_1k_input_tokens`,
  `per_1k_output_tokens`), `rate_micro_usd bigint` (millionths of a dollar, an integer, DB-11), `effective_from`,
  `created_by`. Seen and added only by the two owners, like provider rates today (AP10, O3). Earlier usage keeps
  the rate in force when it happened.
- **Estimated cost** = usage times the rate in force, computed when read. It is always labelled "estimated". With no
  rate entered it says "No rate entered", never $0 (UX-1, NN-11).
- **What it does not do:** it never changes a price, an allowance or an invoice (BIL-1). It is information for the
  owners' price decision (D4).

### 4.6 Kill switch (ARC-8, INC-1)

New live switch `business_model_choice_live` in `live_switch_catalog`, **off** by default. Off: the resolver ignores
every business choice and every job uses the platform setting, at once, without deleting any choice. Turning it on
follows the existing rule: both owners (one asks, the other approves). Either owner can turn it off alone (AA12).

---

## 5. Database functions

| Function | Who | What it does |
|---|---|---|
| `zella_ai_model_for(business, key)` | server only | the resolver in §3 |
| `zella_business_model_choices(actor, search, plan, state, limit, offset)` | the two owners (`zella_platform_is_approver`), else `APPROVER_REQUIRED` | one page (at most 50, server paginated, SCL-1) of businesses on Nova and above, **plus any business below Nova that still has a saved choice** (shown as paused, `plan_below_min`, with Clear available and nothing else), each with: industry, plan, each setting's current value and source, state and reason, the options with their evaluation state **for this industry**, the recommendation, the estimated cost this month (added in PR 3 with the usage ledger and rates it needs: until then the read returns no estimate, `estimated_cost: null`, and the screen says "Not counted yet", never $0, UX-1), and a pending plan change that drops below Nova (with its date). Exact totals. |
| `zella_business_model_set(actor, business, key, value, provider, reason)` | the two owners, a fresh authenticator code (edge `mfa_gate.ts`) | refuses with a stable code (DB-12): `ONE_BUSINESS_FIRST` (while `business_model_choice_live` has never been on, a choice may be saved for one pilot business only; a second business is refused, so the first switch-on activates exactly one business), `APPROVER_REQUIRED`, `UNKNOWN_SETTING`, `NOT_IN_ALLOWED_LIST`, `PLAN_BELOW_MIN`, `NEEDS_PASSING_EVAL` (none or latest failed for this industry; for `voice_llm_model`, the latest run must also have the same `provider` as the pair being set), `PROVIDER_NOT_CHECKED`, `PAIR_REQUIRED`, `BUSINESS_NOT_ACTIVE`, `UNCHANGED`. Locks the business's row first, writes the choice and history, the audit record (§8) and one platform alert for the other owner. Idempotent: the same value again answers `UNCHANGED` and changes nothing. |
| `zella_business_model_clear(actor, business, key, reason)` | the two owners, fresh code | back to the platform setting; history and audit. For `voice_llm_provider` or `voice_llm_model` it clears both rows of the pair in one transaction |
| `zella_business_model_resume(actor, business, key, reason)` | the two owners, fresh code | re-checks every rule, then makes a paused choice active again (decision D3) |
| `zella_industry_model_recommend_set(actor, industry, key, value, reason)` / `_clear` | the two owners, fresh code | needs a passing run for that industry (`NEEDS_PASSING_EVAL`) |
| `zella_business_models_check()` | server only, timed job `zella_business_models_check`, hourly, **created off** | pauses choices that stopped being valid (plan, evaluation), one alert per business, setting and reason; never deletes |
| `zella_ai_model_rate_add(actor, ...)`, `zella_ai_model_costs(actor, from, to, business)` | the two owners | rates and estimated cost by business, job and model |

Every function: `security definer`, `set search_path = ''` or `public`, authorization as the first statement,
execute revoked from everyone and granted to `service_role` only (SEC-5 to SEC-7). The business named in a call is
checked against the row it touches, never trusted (TEN-3, TEN-4).

---

## 6. How each job uses it

| Job | Change | Effect |
|---|---|---|
| Phone calls (inbound) | `zella_assistant_config` asks `zella_ai_model_for` for the voice pair, then runs its existing provider check on the result. If the business value fails that check, it uses the platform value and records why (never "not ready" because of a business choice). `zella_assistant_for_call` writes the model and source on `assistant_deliveries`. | the next inbound call after a change |
| Phone calls (outbound) | not covered by this plan: the outbound assistant is stored at the provider. Covering it needs outbound calls to be built per call; a separate plan, owner to decide (§14, D12) | none |
| Call summaries, knowledge drafts, review drafts, spam opinion | each claim function asks the resolver **per item** instead of reading the setting once | the next claimed item; an item already claimed keeps the model it was claimed with |
| n8n workers | no model-selection logic change: the model-name fallbacks are already gone on `main` (#717); `knowledge-draft-plan.js`, `review-draft-plan.js` and the call summary workflow take the model only from the item and send nothing when it is missing (AI-19), and the item's model now comes from the resolver through the claim functions. The workers **do** change in two ways: (PR 2) each carries the claim envelope it was given (business, item, claim token) into the new completion function, since the item-id-only completions are closed (§4.4) and would answer `CLAIM_TOKEN_REQUIRED`; (PR 3) each passes the provider's token counts, which it discards today, in that completion (§4.5). Workflow tests check, for each of the four workflows, that the envelope and the usage counts are forwarded unchanged, and that a completion without them is refused | each workflow is deployed with its PR, after that PR's SQL (a worker without the envelope stops completing once the old paths close, so PR 2's SQL and workflows go out together, NN-4) |
| Rollouts | `zella_ai_rollout_pilot` refuses a business with its own choice for that setting (`BUSINESS_HAS_OWN_MODEL`); the 5% group skips such businesses | pinned businesses stay as chosen |

Each replaced function is version-guarded by md5 (DB-3), its old definition is kept in `zella_function_archive`, and
the rollback restores it exactly (DB-4), the pattern `sql/zella_model_defaults.sql` uses.

---

## 7. The plan gate and what happens on a downgrade

- **Checked every time a job asks**, against the plan **in force now** (`zella_billing_period_bounds` and
  `zella_billing_plan_at`, as `zella_language_plan_info` does), not the plan saved for later.
- **Upgrade to Nova or above:** the business appears in the list at once.
- **Downgrade below Nova:** downgrades start at the next billing period (REQ-BIL-01). Until then the choice works and
  the row says "Plan changes to Core on Jan 1. The model goes back to the platform default then." From that date the
  resolver uses the platform setting, and the hourly check marks the choice **paused** (`plan_below_min`) with one
  alert to the two owners. Nothing is deleted.
- **Back to Nova or above later:** the choice stays paused until an owner resumes it (decision D3, recommended A).
- **Where the downgrade is chosen:** the admin plan change shows the same line as a warning before saving. The
  business owner's own plan change in the CRM shows nothing about models (§8).
- **Failed payment, suspension, cancellation:** everything stops (`docs/ARCHITECTURE.md` §17.8). One job doesn't stop today:
  `zella_review_claim_ai` (`sql/zella_reviews.sql`) claims review reply drafts without checking the business. The
  new version of that claim (md5 guarded, it is replaced anyway to ask the resolver per item) also skips a business that
  is suspended, cancelled or inactive (`b.suspended_at is null and b.cancelled_at is null and coalesce(b.is_active,
  true)`, the check `zella_brain.sql` already uses). Its drafts stay `pending` and are claimed again if the business
  comes back. A test covers each of the three states.

---

## 8. Privacy: model names are for Zella Voice admins only

- No business-facing function, view, export, report, email, text or app screen returns a business's model, its
  source, its cost or its recommendation. The tables have no grant to `authenticated`.
- **Work items the business can read carry no model.** `knowledge_gaps` and `spam_incidents` are readable by the
  business, so the model of each claimed item is kept in the server-only `ai_job_attempts` (§4.4), never on the item.
- `zella_assistant_config` and `zella_brain_context` are already `service_role` only; keep it that way. The assistant
  sent to the voice provider carries the model, as today; it never reaches the business.
- **Audit records need care.** `audit_logs` is readable by business members for rows that carry their `business_id`
  (`09_policies.sql`, "business members can view audit logs", plus a `select` grant to `authenticated`). An audit
  row with the business id and a model name would leak it. Recommended (decision D7, option B): the audit row
  (`platform.business_model_set`, `_cleared`, `_paused`, `_resumed`) keeps its `business_id` (TEN-1: "No exceptions,
  including logs"), and a restrictive SELECT policy on `audit_logs` for `authenticated` hides every `platform.business_model_*`
  row from every member of the business, owners included, so only platform admins (server side) read it. This is the
  pattern #257 uses for billing rows (`zella_audit_billing_roles`, `zella_audit_hide_plan_saves`: restrictive, so no
  permissive policy can widen it). The tenant-owned `business_ai_model_history` (4.2) carries `business_id` too and
  is server only. Tests: an owner, admin, manager, staff and viewer of the business each read none of these rows, and
  the rows keep their `business_id`.
- The AI receptionist never says which model it runs on. Its prompt never contains the model name (SEC-23).
- Tests check all of this (§11).

---

## 9. The admin screen

**Place:** AI and phone, new view **Models** at `/ai-phone/models`, in the same sidebar item. Reads and writes go
through new actions in `owner-provision-business/aiphone.ts` (`business_models`, `business_model_set`,
`business_model_clear`, `business_model_resume`, `industry_model_recommend`, `ai_model_costs`); the set, clear,
resume and recommend actions join the fresh-code list in `mfa_gate.ts`. The view is shown only when the server says
the viewer is one of the two owners (decision D5); every other admin gets the server's refusal, and the menu item is
hidden as well (UX-3).

**One primary action per screen (UX-7):** "Save model" in the confirm sheet.

### 9.1 Desktop (1280 px and wider)

A table that scrolls inside itself (UX-21), 25 rows a page, server paginated, with search by business name and chips:
All, Own model, Paused, Differs from recommended.

| Phone calls model (dropdown) | Business | Industry | Plan | Other AI jobs | Estimated AI cost, this month | State |
|---|---|---|---|---|---|---|

- The phone calls dropdown sits **in front of the business name**, as asked. The other four (call summaries, knowledge drafts, review reply drafts, spam opinion) open from "Other AI
  jobs (2 chosen)" into a row panel with one dropdown each (decision D9).
- Each dropdown lists: "Platform default (value)", then every allowed value, each with its evaluation state for this
  industry ("Passed for Dental on Dec 3", "Failed", "Not tested for Dental"), a **Recommended** tag where an owner set
  one for this industry, and the estimated monthly cost at this business's own last 30 days of use. A value without a
  passing evaluation for this industry is shown **disabled with its reason**, never hidden and never pickable.
- Picking a value opens the confirm sheet: business, job, from and to, the evaluation result, the cost change
  (estimated), "Used from the next call" (or "from the next item"), a reason field, the authenticator code, and
  "Save model". Undo is the same sheet with "Platform default".
- State column always has a word (UX-14): Platform default, Own model, Paused (plan below Nova), Paused (evaluation
  no longer passes), Plan changes on (date).

### 9.2 Phone (360 px)

One card per business: name, industry, plan tag, and a full-width "Phone calls model" button showing the current
value and state. Tapping it opens a bottom sheet of option cards (radio), the Recommended tag at the right of its
card, the cost line under each, and a sticky "Save model" button at the bottom. A refusal shows in plain words under
the chosen card. "Other AI jobs" is a second button on the card that opens the same sheet per job. All targets at
least 44 px (UX-19).

**UXKIN references (D-82),** looked up 5 Dec 2026:

- Binge, "Choose a subscription plan" (journey `j_vwQ9hUUMuGt0`): one selected option card with a check, a tag on the
  right of the card, "Show more options" below. Used for the option cards and the Recommended tag.
- Uber, "Explore booking options" (journey `j_DJXmgUF9dACH`): the confirm panel at the bottom of the screen with one
  primary button. Used for the sticky "Save model" sheet.
- Uber Eats promotions screen (from the same search): the refusal reason in plain words directly under the field.
  Used for refused states.

These guide layout only; colors, type and spacing come from the existing design tokens (UX-13).

### 9.3 Every state (UX-1, UX-2)

| State | What the owner sees |
|---|---|
| Loading | skeleton rows with "Loading businesses" |
| Empty | "No business is on Nova or above yet. Businesses appear here when their plan is Nova, Apex or Custom." |
| Not built yet | while no evaluation runner exists: "No evaluation has been recorded, so no model can be chosen yet." The dropdowns show the options disabled with that reason (NN-11). |
| Error | "The list couldn't be read. Nothing was changed." and Try again; never a 0 count |
| Stale | the last list with "Not refreshed since 10:42. Try again." |
| Saving | the button disabled, "Saving" |
| Refused | the reason in words, for example "This model hasn't passed the Dental evaluation, so it can't be used for this business. Nothing changed." |
| Failed | "We couldn't confirm the save. Reloading to check what is saved." then the re-read result |
| Saved | "Model saved. It is used from the next call." (past tense, after the server confirmed) |
| Kill switch off | a banner: "Business models are switched off. Every business uses the platform default." The list still shows each choice. |

Checks before merge (QA-4): unit tests for the pure rules in `web/src/admin/aiPhone.js`, lint, build, screenshots at
360 and 1280 at device scale factor 2, keyboard and screen reader names, accessibility check.

---

## 10. Emails and notices

- **To businesses: none.** The business is not told (decision D10, recommended A).
- **To the two owners:** platform alerts in the existing channel, shown on AI and phone Today:
  - when one owner sets, clears or resumes a model, the other owner gets a "for your information" alert (no
    approval, as the owners decided);
  - when a choice is paused (plan or evaluation), one alert per business, setting and reason;
  - a weekly cost line per business with its own model is a later option, not in this plan.
- No new email template.

---

## 11. Tests

Run on the isolated Postgres only (`sql/baseline/restore.sh`, QA-1), with the three-business suite (`docs/ARCHITECTURE.md` §6.12) extended.
Every case is written first and seen failing (QA-3).

| Area | Cases |
|---|---|
| Cross-business | a usage report naming B's item under A's envelope is refused (`TENANT_MISMATCH`) and writes no usage row or key; the same source counted for A and for B never collides, and a retried report counts once; owner sets a model for A: B's jobs still use the platform value; B's members can't read A's choice; a claim batch with items of A and B gives each its own model; a request body naming another business id is checked against the row and refused |
| Members can't see it | every role of A (owner to viewer) through `authenticated`: no select on the new tables; no execute on the new functions; no model name in `audit_logs` rows they can read (the `platform.business_model_*` rows keep their `business_id` and the restrictive policy hides them from every role, D7); `zella_call_insights_list` and other member reads return no model |
| Wrong role | read-only admin, admin with `ai.configure`, super admin who is not an owner, no actor, unknown actor: `APPROVER_REQUIRED`; the owner and the partner pass; a former partner is refused; set without a fresh code is refused at the edge |
| Wrong plan | Core, `base`, `pro`, no plan, shared subscription only: `PLAN_BELOW_MIN`; Nova, Apex, Custom: allowed; a downgrade saved for next period: still used until then, paused after; upgrade again: stays paused until resumed; a business below Nova with a saved choice still appears in the list as paused, and Clear works for it |
| Usage per attempt | a knowledge draft claimed (attempt 1, model X) whose completion is lost, claimed again after the timeout (attempt 2, model Y): attempt 1's late report answers `CLAIM_LOST`, records no result, and stores one usage row with model X under attempt 1's key; attempt 2's report stores its result and one row with model Y; both costs appear in the estimate; repeating either report adds nothing; a token that matches no attempt stores nothing; the same for a call summary, a review draft and a spam opinion; and for a spam claim with no spam model (null model): its current report with usage answers `NO_MODEL` and stores nothing, and its stale report answers `CLAIM_LOST`, records no result and stores no usage |
| Model stays server only | for each of `knowledge_gaps`, `reviews`, `spam_incidents` and `call_insights`, the list of columns is the same before and after PR 2 (no model, provider or source column is added); every role of A (owner to viewer) through `authenticated` has no privilege on `ai_job_attempts` (`has_table_privilege`) and none on `call_insights.model` (`has_column_privilege`); A's owner reading `knowledge_gaps` and `spam_incidents` after a claim with a business model sees no model name in any column (`row_to_json` of each row searched for the model value); `spam_incidents.workflow_claim` is null after a claim |
| AI job claims | a call summary claimed, timed out and claimed again under another model: the first claim's late completion answers `CLAIM_LOST` and records no result (only its own usage, as in the row above); the second records its result with the model of its own attempt row; another business's item answers `TENANT_MISMATCH`; with a claim held, the old item-id-only completion and a direct `service_role` update of the claim columns are both refused |
| Not on the list | `NOT_IN_ALLOWED_LIST`; removing a value in use is refused by the foreign key, and `paused_reason` accepts no `not_on_list` value |
| No passing evaluation | no run: `NEEDS_PASSING_EVAL`; latest run failed after an earlier pass: refused; a pass for another industry only: refused; a pass with no industry: refused (decision D1 A); evaluation fails later: the hourly check pauses it and jobs fall back |
| Phone calls pair | clearing either key clears both rows; a model whose evaluation stops passing pauses both rows with the same reason, and the job falls back to the platform pair; resume restores both or neither; provider without model, or model without provider: `PAIR_REQUIRED`; a model whose passing run was made with another provider: `NEEDS_PASSING_EVAL` on set and on resume, and the hourly check pauses it (`eval_not_passing`); a provider the assistant check doesn't know: `PROVIDER_NOT_CHECKED`; the resolver never mixes sources |
| Resolver | kill switch off: platform for everyone; every pause reason: platform plus reason; no platform value and no business value: call summaries, knowledge drafts and review drafts claim no work, as today; spam (`zella_spam_claim_work`) still claims its incidents and weekly reports, with no `ai` request on the items, as today; each such claim still writes its `ai_job_attempts` row with a null provider, model and source, and its completion (`zella_spam_finish_work` with the claim token) records the result, never `CLAIM_LOST`; a usage report on that attempt is refused (`NO_MODEL`) and writes no usage row or key; a stale or unknown token still answers `CLAIM_LOST` (CodeAnt on #282) |
| Pilot first | while the switch has never been on: a choice for business A saves, a choice for business B is refused (`ONE_BUSINESS_FIRST`) and changes nothing; after the first switch-on, B saves; switching off and on again keeps every saved choice |
| Idempotency and races | same value twice: `UNCHANGED`, one history row; two owners saving the same row at once: one wins, the other gets the new state; a retried usage report: one ledger row |
| Rollouts | a pinned business can't be a pilot; the 5% group skips it |
| Cost | no rate: "No rate entered", never 0; rate change mid-month: each use priced at its own rate; other admins get no cost keys |
| Rollback | each file's rollback restores every replaced function to its archived md5, leaves no new object, and refuses while any business choice exists (the owners clear them first, which returns every business to the platform default) |
| n8n | `node n8n/test.mjs`: a missing model is never replaced by a name |
| Edge | `deno test` for the new `aiphone.ts` actions: right RPC, right actor, fresh code required |
| Web | `aiPhone.js` rules: state words, disabled options with reasons, cost wording |

---

## 12. Rollback

- **Fastest:** turn off `business_model_choice_live` (either owner, alone). Every job uses the platform setting
  from the next call; nothing is deleted.
- **One business:** choose "Platform default" for it.
- **Code:** each SQL file ships with an exact rollback in `sql/rollback/` that restores the archived function
  definitions (md5 checked) and refuses while choices exist (DB-4, DB-5). It removes only functions, triggers,
  switches and empty structure it created. **It never drops or empties an append-only record:**
  `business_ai_model_history`, the recommendations history, `ai_model_usage` with `ai_model_usage_keys`,
  `ai_job_attempts` (the attempts the usage keys name), and
  `ai_model_rates` stay with every row, their row security and their grants (no one but the server and the two owners
  reads them, as before the rollback). Each is declared in `docs/admin/deploy-order.txt` as `keeps:` for that file, and
  the release rehearsal (`tests/release_rehearsal/run.sh`) reports a kept table whose columns, row security or grants
  the rollback changed; of their data it compares only row counts, and only between the rollback's first and second
  run (QA-5). That the rows themselves are kept is each file's own test suite's check, not the rehearsal's. Removing
  them needs the owner's approval under a retention procedure, as its own change (DB-5, PRV-4), never a rollback. A later re-apply reuses the kept
  tables when they match (or refuses with `VERSION_MISMATCH`). The edge and web changes roll back by deploying the
  previous reviewed version.

---

## 13. Small pull requests

Each one: one purpose, its own tests, its own rollback, docs kept true in the same PR (`docs/ARCHITECTURE.md`
§6.11, §17.1, §18.5a, §18.5b; `docs/SCHEMA_STATUS.md`; `docs/admin/DEPLOY_ORDER.md`; `docs/PRODUCT.md`).

| PR | What | Changes behavior? |
|---|---|---|
| 1 | Data and rules: eval runs by industry, `business_ai_models`, history, recommendations, the resolver, set, clear, resume, recommend, the list read (without the cost estimate, which PR 3 adds), the kill switch (off), the hourly check (off) | No: no job reads the resolver yet |
| 2 | Jobs use the resolver: `zella_assistant_config`, the server-only `ai_job_attempts`, the four claim functions with the work envelope and token-checked completions (§4.4), `assistant_deliveries` columns, rollout pinning; the four n8n workflows carry the envelope into the new completions (with tests) | Only when the kill switch is on and a choice exists |
| 3 | Usage and cost: `ai_model_usage` and its key table `ai_model_usage_keys`, `ai_model_rates`, the four workflows pass the provider's token counts in their completions (with tests), the estimated cost in the list read | No change to any price or limit |
| 4 | Edge actions in `aiphone.ts` and `mfa_gate.ts` | No |
| 5 | The Models screen, desktop and phone | No |

**Deploy order** (each step its own approval, NN-4): `sql/zella_platform_approvers.sql`, then
`sql/zella_partner_equal_owner.sql` (the two-owners step of `docs/admin/DEPLOY_ORDER.md`), `sql/zella_ai_model_gate.sql`,
then `sql/zella_partner_equal_owner_pending.sql` again, so `zella_ai_model_choice_add` and `zella_ai_model_decide`
accept the partner too (D-80; until it runs, only the owner role can add a value to the allowed list), then
`sql/zella_admin_plans_page.sql` (which `zella_pricing_v11.sql` requires, `docs/admin/PRICING_BUILD.md`), then
`sql/zella_pricing_v11.sql` and `sql/zella_ai_rollouts.sql`; then PR 1, PR 2, PR 3, PR 4, PR 5 (PR 3's call usage reads the model columns PR 2 adds to
`assistant_deliveries`, so PR 2 comes first; PR 2 changes nothing while the kill switch is off);
then the owners enter rates, the evaluation runner records results, owners set recommendations, and both owners turn
on the switch for **one business first** (rulebook Part 3). This is enforced, not only a procedure: until the switch
has been on once, `zella_business_model_set` saves choices for one pilot business only (`ONE_BUSINESS_FIRST`), so the
first switch-on activates that business alone. After the pilot, further businesses get choices one at a time while
the switch is on. Turning the switch off and on again later restores the choices that were already live.

**Blocker to say plainly:** no evaluation runner exists and no per-industry evaluation set exists
(`ai_eval_cases` holds per-business knowledge questions only). Until both exist, the screen can be built and tested,
but no model can be chosen for any business. Building the runner is its own plan.

---

## 14. Owner decisions

Plain words, options, and my recommendation. Nothing in this list is decided until the owner says so.

| # | Question | Options | Recommendation |
|---|---|---|---|
| D1 | Must the model's passing test be for **this business's industry**? | A. Yes, always. B. Only for regulated industries; a general pass is enough for others. C. A general pass is enough. | **A.** Each industry has its own test set (AI-16, BIZ-10), and a model that passes for salons may fail a dental caller's privacy case. |
| D2 | How is "Recommended" set? | A. An owner marks one model per industry and job, allowed only when that model passed that industry's test. B. Automatic: the best test score wins. C. No recommendation until tests exist. | **A**, and show nothing until a test exists (C happens by itself). B ignores cost and can flip week to week. |
| D3 | A business drops below Nova, then comes back up. | A. Its choice stays paused until an owner resumes it. B. It comes back by itself. C. The choice is deleted at the downgrade. | **A.** Nothing important changes without an owner (P5); one click to resume. |
| D4 | **Price effect** of a chosen model. | Open. Possible shapes: no charge; a monthly add-on per job; passing on the cost above the platform default. | **Owner to decide** (BIL-1, BIZ-7). Suggest deciding after 30 days of the cost numbers in §4.5. |
| D5 | Who can **see** the Models list? | A. Only the two owners. B. All admins see the models; only owners see cost. | **A** for now. Fewer eyes on cost and on which business runs what. |
| D6 | Old tiers (`base`, `pro`), businesses with no plan, a free trial. | A. Not eligible; a trial counts as the plan it is on. B. Treat `pro` like Nova. | **A.** Fails closed (SEC-9); old tiers are test data. |
| D7 | Audit record without leaking the model name to the business. | A. Audit row without the business id column (id inside its data), plus a private history table with the business id. B. Keep the business id on the audit row and hide `platform.business_model_*` rows from every member with a restrictive SELECT policy on `audit_logs` (the pattern #257 uses, `zella_audit_billing_roles`), plus the private history table. | **B.** A would be an exception to TEN-1 ("No exceptions, including logs"); B needs none, and reuses a reviewed pattern. |
| D8 | A kill switch for business models. | A. Yes: a live switch, off at first, both owners to turn it on, either owner to turn it off. B. No switch. | **A** (ARC-8, INC-1). |
| D9 | Screen shape for the six settings, which are five controls (phone calls is one provider and model pair). | A. Phone calls dropdown in front of the name; the other four open per row. B. Five dropdown columns. C. One page per business. | **A.** Matches your ask and fits a phone. |
| D10 | Does the business learn anything? | A. Nothing. B. A neutral line, "Your receptionist uses a setup chosen by Zella Voice," with no name. | **A.** Your privacy rule; nothing to explain. |
| D11 | When the platform default changes, what happens to businesses with their own model? | A. They keep their choice (pinned). B. They follow the platform. | **A**, and the list flags "differs from platform default" so you can review. |
| D12 | Outbound calls use a model stored at the provider, so a choice won't reach them. | A. Inbound only for now; plan outbound later. B. Hold the feature until outbound is built per call. | **A.** AI talk-back is off until counsel approves anyway (L1). |

Also confirm one thing the owners already said: **one owner acts alone** here, while a platform-wide model change
still needs the other owner's approval. The plan follows that and sends the other owner an alert each time.

---

## 15. Surprises found while tracing (not fixed here, AGT-4)

1. `ai_model_eval_runs` has no industry, no evaluation runner exists, and there are no per-industry evaluation sets.
   No model can be picked until these exist.
2. `zella_ai_model_decide` and `zella_ai_model_choice_add` check only the `zella_owner` role, not
   `zella_platform_is_approver`, so the partner can't approve platform model changes, unlike the other approvals
   in `docs/ARCHITECTURE.md` §18.5a. Main now has the fix, `sql/zella_partner_equal_owner_pending.sql`, which the
   deploy order in §13 runs after `zella_ai_model_gate.sql`.
3. `n8n/src/knowledge-draft-plan.js`, `n8n/src/review-draft-plan.js` and `n8n/workflows/zella-call-intelligence.json`
   fell back to a written model name when the item had none (AI-19). Fixed on `main` by #717: each now sends nothing
   when the model is missing. The call summary workflow is still not produced by `n8n/src/build.mjs` (AUT-6).
4. `audit_logs` rows with a `business_id` are readable by that business's members, so any admin audit row that holds
   private platform detail with a business id is visible to the business, unless a restrictive SELECT policy hides it
   (as #257 does for billing rows; D7 recommends the same for model changes).
5. Outbound calls use a stored provider assistant, not one built per call.
6. `voice_pricing` stores rates as `numeric` with one rate for all AI models, not integer minor units per model
   (DB-11); the new rates table does not copy that.
7. `agents_list` loads every receptionist and pages in the browser (SCL-1). The new list pages on the server.
8. `knowledge_gaps` and `spam_incidents` are readable by the business (every active member, and owners, admins and
   managers), so anything written on those rows reaches the business. The spam queue's raw claim token
   (`spam_incidents.workflow_claim`) is one such value today; PR 2 stops writing it (§4.4).
