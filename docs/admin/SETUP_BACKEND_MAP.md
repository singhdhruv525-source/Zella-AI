# Setup builder: backend map

Admin redesign, screen 3 (the Setup builder, today `web/src/CreateBusinessWizard.jsx` and `web/src/wizard/*`). Read
only survey of 1 Dec 2026, branch `claude/setup-builder-backend`. Line numbers are for this branch.

Columns:

- **Permission**: the platform permission `index.ts` checks before the action runs (`permissionFor`,
  `index.ts:1249`; tables in `settings.ts:26`, `onboarding.ts:27`, `lifecycle.ts:21`, `platform.ts:20`). Every action
  also passes the two step sign in gate (`index.ts:3478`, `mfa_gate.ts`).
- **Idempotent**: whether sending the same request twice leaves the same state and no second side effect.
- **Audited**: who writes the audit row. "Edge" means `writeAudit` after the action (`index.ts:3671-3699`): a failed
  write keeps the change and returns `auditWarning` (BIZ-17), so the change and its audit row are not one transaction.
  "Database" means the row is written in the same transaction as the change (DB-13).
- **Rule in DB**: whether the action's rules are decided in the database (`ARC-2`, `NN-6`). "Edge" means at least one
  rule lives only in the edge function; section 4 lists them.

## 1. How a wizard request flows

```mermaid
flowchart LR
  ui[Wizard step] -->|callOwnerFunction| gate[index.ts gate<br/>sign in · platform role ·<br/>two step · permission]
  gate --> track[trackSetup<br/>lifecycle.ts:237<br/>provisioning step]
  track --> h[Action handler<br/>index.ts · onboarding.ts · lifecycle.ts]
  h -->|server key| db[(Tables and zella_* functions)]
  h --> audit[writeAudit<br/>index.ts:1260]
  ui -->|supabase.rpc as the admin| fn[zella_admin_plan_* ·<br/>zella_setup_plan_saved ·<br/>zella_business_readiness ·<br/>zella_business_voice_get]
```

Every setup save is called with the **server key** (`adminClient`, the service client), never the admin's own token.
Since PR #167 (owner decision, 3 Dec 2026) the nine saves are database functions that also receive the acting admin as
`p_actor`: the edge checks the admin's session, businesses.manage and the two step sign in first, and the function
re-checks `p_actor` by user id and writes the audit row in the save's own transaction. Before that, only the edge knew
the admin (historical finding F1). The plan step and the readiness reads call the database directly as the admin.

## 2. Edge actions the wizard calls

| Action (caller in `web/src`) | Handler | Permission | What it writes | Idempotent | Audited | Rule in DB |
|---|---|---|---|---|---|---|
| `dashboard_data` (`OwnerDashboard.jsx:145`, the wizard's industry list) | `index.ts:3505` | businesses.view | Due cancellations (`zella_process_cancellations`, `index.ts:2961`) | Yes | No (read) | Partly: reads every business, invitation and subscription to return the industry list (F3) |
| `setup_check_duplicates` (`CreateBusinessWizard.jsx:227`) | `lifecycle.ts:284` | businesses.manage | Nothing | Yes (read) | No | Yes: `zella_business_duplicates` (`sql/zella_business_creation_key.sql:64`) |
| `setup_save_business` (`:236`) | `index.ts` `saveBusiness` → `zella_setup_save_business` (`sql/zella_setup_saves.sql`) | businesses.manage (edge), `p_actor` re-checked in the database | New draft (`zella_create_business_draft`), business fields, industry (`zella_change_business_industry`), the `business` marker | Yes: creation key, advisory lock (BIZ-14) | Database, same transaction | Database: industry lock (INDUSTRY_LOCKED); field validation in the edge |
| `setup_save_owner` (`:244`) | `index.ts` `saveOwner` → `zella_setup_save_owner` | businesses.manage (edge), `p_actor` re-checked in the database | `business_invitations` insert or update, `setup_data.owner`, onboarding status, the `owner` marker; then the live sync | Mostly: a second save updates the same invitation | Database, same transaction | Database: the email lock and one open invitation per email (INVITE_EMAIL_LOCKED, INVITE_ELSEWHERE), checked on the locked rows |
| `setup_save_operations` (`:258`) | `onboarding.ts` `saveOperations` → `zella_setup_save_operations` | businesses.manage (edge), `p_actor` re-checked in the database | Hours (`zella_replace_business_hours`), `businesses.description`, `setup_data.operations`, receptionist knowledge and booking rules, the `operations` marker | Yes (replaces) | Database, same transaction | Edge: hour, booking-rule and details validation; database: no receptionist refuses first |
| `setup_save_team` (`:266`) | `onboarding.ts` `saveTeam` → `zella_setup_save_team` | businesses.manage (edge), `p_actor` re-checked in the database | `staff_members` (one transaction), removed members switched off, the `team` marker | Yes: by member id, else by name and email (F6 fixed) | Database, same transaction | Database: an id of another business's member is a new member (TEN-5) |
| `setup_save_modules` (`:272`) | `index.ts:713` | businesses.manage | `business_modules` (`zella_set_business_modules`, `sql/baseline/05_functions_4.sql:1200`) | Yes (replaces) | Edge (`index.ts:1326`) | Split: "module is the industry's" in DB; dependencies only in edge (`module_deps.ts:21`) |
| `setup_save_terminology` (`:276`) | `index.ts` `saveTerminology` → `zella_setup_save_terminology` | businesses.manage (edge), `p_actor` re-checked in the database | `businesses.terminology_overrides`, the `crm` marker | Yes | Database, same transaction | Edge: allowed keys and lengths |
| `setup_save_receptionist` (`:287`) | `index.ts` `saveReceptionist` → `zella_setup_save_receptionist` | businesses.manage (edge), `p_actor` re-checked in the database | `ai_agents`, `ai_agent_configs`, languages (`zella_setup_language_apply`), voice (`zella_setup_voice_apply`), the `receptionist` marker; then the live sync | Yes (replaces); a refused voice rolls the languages back with the whole save | Database, same transaction (the voice change writes its own row there too) | Split: voice and language in DB; capabilities, triggers, personality allow-lists in edge |
| `setup_save_integrations` (`:300`) | `index.ts` `saveIntegrations` → `zella_setup_save_integrations` | businesses.manage (edge), `p_actor` re-checked in the database | `setup_data.integrations`, the `integrations` marker; then the live sync (transfer and fallback numbers) | Yes | Database, same transaction | Edge: fallback must be E.164 and not the forwarded line; the live rule in `zella_setup_fallback_patch` |
| `setup_save_spam` (`:301`) | `onboarding.ts` `saveSpam` → `zella_setup_save_spam` | businesses.manage (edge), `p_actor` re-checked in the database | `spam_settings` upsert, the `integrations` marker | Yes | Database, same transaction | Edge: value clamps (the table also has checks) |
| `setup_save_automations` (`:307`) | `index.ts` `saveAutomations` → `zella_setup_save_automations` | businesses.manage (edge), `p_actor` re-checked in the database | `automations` per type and per industry rule, daily report (`zella_set_report_schedule`), the `automations` marker | Yes | Database, same transaction | Database: each status (`zella_setup_automation_status`, BIZ-07) with the switch passed in; the definitions are built in the edge |
| `setup_document_upload_url` (`OwnerStep.jsx:67`) | `onboarding.ts:227` | businesses.manage | A signed upload link (storage) | No: a new path each time; unconfirmed uploads are cleaned up | No | Edge: kinds, types, 10 MB |
| `setup_document_confirm` (`OwnerStep.jsx:70`) | `onboarding.ts:241` | businesses.manage | New `business_verification_documents` row, older ones marked replaced | No key; a retry of the same path adds a second row and replaces the first | Edge (`onboarding.ts:405`) | Edge: path belongs to the business, metadata matches; DB: `FILE_REMOVED` trigger |
| `document_view` (`OwnerStep.jsx:82`) | `onboarding.ts:282` | businesses.manage | Nothing (60 second signed link) | Yes | Edge (`onboarding.ts:407`) | n/a |
| `document_review` (`OwnerStep.jsx:93`) | `onboarding.ts:302` | businesses.manage | Through `zella_admin_document_decide` (`sql/zella_admin_documents.sql:189`) as the admin; before that function is applied, refused (NOT_INSTALLED, nothing written; PR #167) | Yes: STALE / NO_CHANGE on a repeat | **Database** (same transaction), never the edge | **Yes, since I8** (section 6) |
| `setup_load` (`CreateBusinessWizard.jsx:116`) | `index.ts:442` | businesses.view | Nothing | Yes (read) | No | n/a: 15 queries over 10 round trips (F2) |
| `setup_finish` (`CreateBusinessWizard.jsx:350`) | `index.ts:1157` → `owner_invite.ts:86` | businesses.manage | Invitation claim, the owner email, `business_members`, `businesses.is_active`, onboarding status | Yes: the invitation is claimed (open → sent) before the email | Edge (`index.ts:1479`) | **Edge**: every go-live check (`owner_invite.ts:47`, F4) |

Every setup save also records its step through `trackSetup` (`lifecycle.ts:237`): `zella_provisioning_begin` and
`zella_provisioning_end` (`sql/zella_provisioning_retry.sql:118`, `:137`), falling back to `zella_track_provisioning`.

## 3. Database functions the wizard reaches directly

| Function | File | Who | Writes | Audited |
|---|---|---|---|---|
| `zella_setup_plan_saved(uuid)` (`CreateBusinessWizard.jsx:74`) | `sql/zella_billing_allowances.sql:977` | businesses.manage or billing.view | Nothing | No |
| `zella_admin_plan_get(uuid)` (`PlanStep.jsx:52`) | `sql/zella_billing_allowances.sql:987` | billing.view | Nothing | No |
| `zella_plan_evaluate(jsonb)` (`PlanStep.jsx:82`) | `sql/zella_billing_allowances.sql:231` | billing.view or billing.manage | Nothing | No |
| `zella_admin_plan_save(...)` (`PlanStep.jsx:131`) | `sql/zella_billing_allowances.sql:316` | billing.manage | New `business_plans` version, idempotency key, advisory lock | Database (`:348`) |
| `zella_business_readiness(uuid)` (`ReviewStep.jsx:16`) | `sql/zella_readiness.sql:14` | Members and any platform admin | Nothing | No |
| `zella_business_voice_get(uuid)` (`settings/voiceApi.js:6`) | `sql/zella_business_voice.sql:34` | Members or businesses.view | Nothing | No |
| `zella_admin_setup_state(uuid)` (new, for the builder) | `sql/zella_admin_setup_state.sql` | businesses.view and two step sign in | Nothing | No (read) |

None of these check the two step sign in in the database except `zella_admin_setup_state` and the documents
functions; the edge gate covers the edge actions only.

## 4. Setup rules: where each lives now (database, edge or UI) and what is still proposed

| # | Rule | Where now | Proposed fix |
|---|---|---|---|
| R1 | Go-live checks: name, industry, open days, required documents, plan, fallback number, not cancelled or suspended, invitation state | `owner_invite.ts:47`, `:86`; `index.ts:1157` | `zella_admin_setup_finish_check(uuid)` returning `goLive` exactly as `zella_admin_setup_state` computes it today; `setup_finish` calls it and refuses on any failed check, so the read and the finish can't drift (ARC-7). The app address check stays in the edge (it is a server setting). |
| R2 | The industry can't change once setup is finished (testing, ready, active) | Implemented (PR #167): `zella_setup_save_business` refuses with `INDUSTRY_LOCKED` | Done; `zella_change_business_industry` itself is unchanged |
| R3 | One open owner invitation per email across businesses; the owner email can't change after sending | Implemented (PR #167): `zella_setup_save_owner` takes a per-email lock and refuses with `INVITE_ELSEWHERE` / `INVITE_EMAIL_LOCKED`; a revoked invitation is left as it is | Still proposed: a partial unique index on `business_invitations (lower(email)) where role = 'owner' and status in ('pending','sent')` (DB-8) as a second guard |
| R4 | Module dependencies | `module_deps.ts:5`, `:21` (the UI keeps a copy too) | A `industry_modules.requires` column or a dependency table, checked inside `zella_set_business_modules` |
| R5 | Fallback number E.164 and not the forwarded line | `index.ts:1042-1043`, `setup_sync.ts:31`, `:55`; a SQL copy now in `zella_admin_setup_state` | One SQL helper `zella_e164(text)` used by both the save and the checks; a check constraint where it is stored |
| R6 | Opening hours: valid times, close after open | `onboarding.ts:59` | A check constraint `closes > opens` on `business_hours` and the time checks in `zella_replace_business_hours` |
| R7 | Booking rules ranges (default minutes, buffer, notice, days ahead, arrival windows) | `onboarding.ts:108-120` | Validate in a `zella_admin_setup_save_operations` function, or a jsonb shape check on `appointment_rules` |
| R8 | Team list: at most 50, valid email, removed members switched off not deleted | Mostly implemented (PR #167): `zella_setup_save_team` checks the 50 limit, saves in one transaction by member id (compared as UUIDs, never repeated) or the new member's client key, and switches removed members off. The email check is still edge only (`onboarding.ts`, the team handler) | Still proposed: the email format check in the database save |
| R9 | Receptionist allow-lists (personality, capabilities, escalation triggers, transfer types) and the language undo when a voice is refused (the language part is to retire, D-253) | The language undo is implemented (PR #167): `zella_setup_save_receptionist` applies the languages, then the voice, in one transaction, so a refused voice (VOICE_REFUSED) rolls the languages back. The allow-lists are still edge only (`index.ts`) | Still proposed: the allow-lists in the database save |
| R10 | Automations start-on-save status | Implemented (PR #167): `zella_setup_automation_status`, used by `zella_setup_save_automations` | Done |
| R11 | Spam setting ranges | `onboarding.ts:359-388` (the table has checks too) | Keep the table checks as the rule; the edge only clamps |
| R12 | Historical (built in PR #167): setup saves ran with the server key, so the database never saw which admin acted or checked their permission | every `setup_save_*` | Each step becomes a `zella_admin_setup_save_*` function called as the admin (starts with `zella_admin_require('businesses.manage')` and `zella_mfa_satisfied()`), writing its audit row in the same transaction (DB-13), as `document_decide` does |
| R13 | The step order and which step to resume at | `web/src/wizardProgress.js` (`RESUME_STEP`) | Read `progress` and `goLive` from `zella_admin_setup_state` instead |

## 5. Speed at 1,000+ businesses (SCL-1)

| # | Read | Problem | Proposal |
|---|---|---|---|
| S1 | `dashboard_data` for the wizard's industry list (`OwnerDashboard.jsx:145`, `index.ts:3505`) | Reads every business, owner invitation and subscription, and runs due cancellations, to show the industries. Unbounded; PostgREST stops at 1,000 rows, so its counts are wrong past that | The builder reads the active industries only (`industries` with `is_active`, about 28 rows), through a small read; `dashboard_data` stays for older web apps (DB-6) |
| S2 | `setup_load` (`index.ts:442`) | 15 queries over 10 sequential round trips (business; 5 at once; daily report; receptionist; its settings; industry key; 2 at once; documents and team; spam; hours), plus separate reads for the plan and readiness | **Built:** `zella_admin_setup_state(uuid)`, one read (section 7). Slowest of 20 calls among 1,000 businesses: 18 to 24 ms |
| S3 | Each `setup_save_*` | Historical (before PR #167): about 8 to 14 sequential queries (business read, receptionist read, the write, `mergeSetupData` reads the business again, `advance`, provisioning begin and end, the audit row) | Built: the save itself is one transaction and one round trip (`zella_setup_save_*`). The request still records provisioning progress around it (`trackSetup`), and the owner, integrations and receptionist saves run the live sync after it commits |
| S4 | `setup_save_team` | Up to 50 sequential writes | R8 |
| S5 | `setup_save_automations` industry rules | A select and a write per rule, in sequence | Part of R10's function |
| S6 | `industryRuleList` for the "Other" industry (`index.ts:370`) | Reads every preset of every industry (bounded by the catalog, not by businesses) | Fine at 1,000 businesses; no change |

## 6. I8: `document_review` (fixed on this branch)

`document_review` updated a document with no expected status and no checklist. It now decides through
`zella_admin_document_decide` as the admin (`onboarding.ts:302`, wired in `index.ts` with the caller's client).

Request the owner step must send (all fields; `expectedStatus` and `checks` are new, the rest unchanged):

```json
{
  "action": "document_review",
  "documentId": "<the document's id>",
  "status": "verified",
  "expectedStatus": "pending_review",
  "checks": { "name_matches": true, "current": true, "readable": true },
  "note": ""
}
```

- `status`: `verified` or `rejected` (unchanged).
- `expectedStatus`: the document's `status` as the screen shows it (`pending_review`, `verified` or `rejected`). An
  older web app that leaves it out gets the status read just now, so its request still works but has no STALE check.
- `checks`: for a verify, all three must be `true` or the database refuses with `CHECKS_INCOMPLETE` (400). For a
  reject they are optional (any of the three keys, true or false) and are stored with the decision.
- `note`: for a reject, the reason, 10 to 500 characters once trimmed (`REASON_REQUIRED`, 400). For a verify, leave
  it empty.

Answer, unchanged plus two fields: `{ businessId, before, document: { id, kind, file_name, mime_type, size_bytes,
status, review_note, review_checks, created_at, reviewed_at }, guarded: true }`. Refusals come back as
`{ error, code }` with the database's code: `STALE` (409, reload the document), `REPLACED` (409), `NO_CHANGE` (409),
`CHECKS_INCOMPLETE` (400), `REASON_REQUIRED` (400), `MFA_REQUIRED` (403), `NOT_ALLOWED` (403), `NOT_FOUND` (404).

The audit row (`business.document_verified` or `_rejected`, with the checklist) is written by the database in the
same transaction; the edge writes none. Before `sql/zella_admin_documents.sql` is applied, the edge refuses every
decision with `NOT_INSTALLED` (503) and writes nothing: that migration is required before a decision can succeed.

**Behavior change (historical, for older web apps only):** a web app from before this pull request sends no checklist,
so its Mark verified is refused with `CHECKS_INCOMPLETE`. Today's web app sends the three checks from both places: the
wizard's owner step (`reviewRequest` in `web/src/wizard/documentReview.js` sends `checks` with every decision and only
offers Verify once all three are ticked) and the Verification page (`web/src/VerificationQueue.jsx` sends the `checks`
its dialog collected). Reject needs a reason of 10 or more characters. Deploy the web app with or before this edge
function.

Tests: `web/supabase/functions/owner-provision-business/document_review_test.ts` (10 tests).

## 7. The setup-state read (built, not applied)

`zella_admin_setup_state(p_business_id uuid)` in `sql/zella_admin_setup_state.sql`. A security definer function with
`search_path = public` that starts with `zella_admin_require('businesses.view')` (the permission of `setup_load`) and
checks the session is verified with a code itself (aal2; not through `zella_mfa_satisfied`, so a rollback of that
helper can't weaken it). Stable: it writes nothing. Rollback `sql/rollback/zella_admin_setup_state_rollback.sql`.
Tests `tests/admin_setup_state/run.sh`. Intended wiring (not built yet): the web app calls it as the admin,
`supabase.rpc("zella_admin_setup_state", { p_business_id })`, with no edge action. Today the builder still loads setup
through the edge action `setup_load`; that is the endpoint to look at for current loads.

```json
{
  "businessId": "uuid",
  "generatedAt": "timestamptz",
  "business": { "id": "uuid", "name": "text", "legal_name": "text|null", "industry_id": "uuid", "industry_name": "text",
    "industry_slug": "text", "email": "text|null", "phone": "text|null", "website": "text|null",
    "address_line_1": "text|null", "address_line_2": "text|null", "city": "text|null", "state": "text|null",
    "postal_code": "text|null", "country": "text", "timezone": "text", "description": "text|null",
    "onboarding_status": "text", "is_active": "bool", "suspended_at": "timestamptz|null", "cancel_at": "timestamptz|null",
    "cancelled_at": "timestamptz|null", "created_at": "timestamptz", "updated_at": "timestamptz" },
  "progress": { "status": "onboarding_status", "locked": "bool (testing, ready or active)",
    "steps": [{ "step": "text", "status": "pending|done|failed", "error": "text|null", "updated_at": "timestamptz" }] },
  "owner": { "invitation": { "id": "uuid", "email": "text", "owner_name": "text|null", "status": "text",
      "invited_at": "timestamptz|null", "accepted_at": "timestamptz|null", "expires_at": "timestamptz|null",
      "last_error": "text|null" } , "phone": "text|null" },
  "documents": { "rows": [{ "id": "uuid", "kind": "text", "file_name": "text", "mime_type": "text", "size_bytes": 0,
      "status": "pending_review|verified|rejected", "review_note": "text|null", "review_checks": "object|null",
      "created_at": "timestamptz", "reviewed_at": "timestamptz|null" }],
    "missing": ["business_registration", "owner_identity"] },
  "hours": [{ "weekday": 0, "opens": "09:00:00", "closes": "17:00:00" }],
  "operations": "setup_data.operations or null",
  "team": { "total": 0, "rows": [{ "id": "uuid", "name": "text", "title": "text|null", "phone": "text|null", "email": "text|null" }] },
  "terminology": { "industry": {}, "overrides": {} },
  "modules": [{ "id": "uuid", "name": "text", "slug": "text", "description": "text|null", "enabled": "bool" }],
  "receptionist": { "agentId": "uuid|null", "name": "text", "status": "active|paused|disabled|missing",
    "personality": "text", "tone": "text", "capabilities": [], "knowledgeBase": {}, "escalationRules": {},
    "appointmentRules": {}, "voiceConfig": {} },
  "integrations": "setup_data.integrations or null",
  "spam": "spam_settings row without business_id and updated_by, or null",
  "automations": [{ "id": "uuid", "trigger_type": "text", "name": "text", "description": "text|null", "status": "text", "trigger_config": {} }],
  "dailyReport": { "enabled": "bool", "local_hour": 0, "recipient_roles": [], "period": "text" },
  "plan": { "saved": "bool", "version": "int|null" },
  "readiness": { "state": "saved|setup_complete|integrations_verified|ready|live", "checks": [] },
  "goLive": { "ready": "bool", "invitation": "missing|expired|accepted|sent|send",
    "checks": [{ "key": "not_cancelled|not_suspended|owner_invitation|name|industry|hours|documents|plan|fallback_number",
      "ok": "bool", "detail": "text", "missing": ["documents check only"] }] }
}
```

Bounds: documents 50, hours 100, team 200 (with `total`), modules 100, automations 200. Never returned: file paths
or links, prices or allowances, `inbound_email_token`, `creation_key`, `setup_data` as a whole, editor ids. Not
included, still read from `setup_load` or their own call: `industryRules` (needs `zella_industry_key_for`, which is
not in `sql/MANIFEST`), module `requires` (edge only, R4), voices (`zella_business_voice_get`).

The go-live checks repeat the edge's rules in SQL (R1). Until `setup_finish` reads them from the database, a change
to `owner_invite.ts` `setupProblems` must change this function too.

## 8. Findings

- **F1** Historical, fixed in PR #167: setup saves ran with the server key, so the database couldn't check the acting
  admin or write the audit row in the same transaction. Now each save re-checks `p_actor` and writes its audit row in
  its transaction; the service client still makes the call. R12.
- **F2** `setup_load` is 15 queries over 10 round trips and returns `select *` of `businesses`, which includes the
  inbound email routing token, the creation key and the whole `setup_data` (PRV-1). The new read leaves them out.
- **F3** The wizard's industry list comes from `dashboard_data`, which reads every business, invitation and
  subscription and runs due cancellations; unbounded and capped at 1,000 rows by PostgREST (SCL-1). S1.
- **F4** Every go-live check is edge code (`owner_invite.ts`). The new read computes the same checks in SQL; R1 makes
  `setup_finish` use them so there is one implementation.
- **F5** I8 fixed: `document_review` now decides in the database. Today's wizard and Verification page send the
  checklist; only an older web app's Verify is refused (section 6).
- **F6** Fixed (PR #167): `setup_save_team` is one transaction. A new member carries the client key the wizard gave it
  (`setup_data.team_keys`), so a retry adds no one twice; a member is never matched by name and email, so a different
  person with the same name is a new member.
- **F7** `setup_document_confirm` has no idempotency key: a retried confirm of the same path inserts a second row
  (the first becomes replaced). A unique index on `file_path` (or `business_id, file_path`) would make it safe (DB-8).
- **F8** The plan and readiness functions the wizard calls directly don't require the two step sign in in the
  database (`zella_admin_can` only); the edge gate doesn't cover direct RPCs.

## 9. Proposals (not built)

1. R1: `setup_finish` reads `goLive` from the database (one implementation of the go-live checks).
2. R12: built (PR #167) as `zella_setup_save_*` in `sql/zella_setup_saves.sql`, with R8, R9 and R10.
3. S1: a light industries read for the builder (active industries only).
4. F7: a unique index on `business_verification_documents (business_id, file_path)`.
5. F8: `zella_mfa_satisfied()` in `zella_setup_plan_saved`, `zella_admin_plan_get`, `zella_admin_plan_save`.

## 7. Saved steps: the wizard follows the journey order (owner decision, 1 Dec 2026)

The wizard's order is now business, owner, integrations, receptionist, operations, team, automations, crm, plan, review.
`onboarding_status` stays the one way ladder in the older order (`advance()` unchanged; other screens and the go live
rules read it), so a status no longer says which steps were saved.

- **Database (owner decisions, 3 Dec 2026):** each of the nine setup saves is one function in
  `sql/zella_setup_saves.sql`, server only: the edge checks the admin, then calls it with the service key naming the
  admin as `p_actor` (re-checked by the function), and it writes the step's data, merges `{ <stepKey>: <ISO time> }` into
  `businesses.setup_data.saved_steps` and writes the audit row in one transaction; a failure anywhere rolls all three
  back, so a step is never saved without its marker or its audit row. Spam maps to `integrations`, terminology to
  `crm`; modules records none. The ladder before the save is read on the locked business row: a draft's first marker
  keeps it once as `setup_data.saved_steps_from`; a draft the save made gets none. The edge's own marker writer
  (`saved_steps.ts`, `step_not_recorded`, `setup_read_failed`) is gone. Tests: `tests/setup_saves/run.sh`.
- **Live sync:** after a save commits, `zella_setup_live_sync` (server only) carries the transfer and fallback numbers
  (`zella_setup_transfer_patch`, `zella_setup_fallback_patch`, the only copy of that rule, moved from `setup_sync.ts`)
  and the language (to retire, D-253: language follows the customer, D-251) to the live receptionist. A problem is only the warning admins already see.
- **App:** `setup_load` returns `setup_data`, so `fromServer` reads `savedSteps`. `stepProgress` counts a step saved
  when it was saved in this session or is in `saved_steps`; a draft with no `saved_steps` (older, old order) still uses
  the ladder, and an older draft whose first marker was just added keeps what `saved_steps_from` (the ladder before it)
  says was saved, so its completed steps don't reopen. An early Phone save of a new draft still completes nothing else. A draft reopens at `resumeKey` (the first step not done, else Review) once the saved-plan check has answered (`planSettled`; until then the loading state stays), so a fully saved draft opens at Review, not Plan; an Edit button's step wins. Only the newest `setup_load` may change the screen.
- **Where a draft reopens, card and wizard alike (owner decision, 4 Dec 2026):** both use `savedResume`
  (`web/src/wizardProgress.js`) on what the server saved: the markers in `saved_steps`, the ladder kept as
  `saved_steps_from` (or the status, for an older draft with no markers), whether a plan is saved, and
  `live_sync_pending` (a step whose live receptionist update isn't confirmed reopens). The Businesses list reads these
  for its page of drafts in one call, `zella_admin_setup_resume(p_ids)` (`sql/zella_admin_setup_state.sql`), and each row
  shows "Next: <step>"; until that read answers, the status ladder's guess (`RESUME_AT`) stays. The rail and Review still
  show each step's own data checks. The draft of the earlier disagreement (Business, Owner, Phone, AI receptionist saved,
  status `communications_setup`) now reads "Next: Hours and services" on the card and opens there.
- `zella_admin_setup_state` returns `operations` and `integrations`, not the whole `setup_data`, so it doesn't carry
  `saved_steps` yet. Left unchanged.
