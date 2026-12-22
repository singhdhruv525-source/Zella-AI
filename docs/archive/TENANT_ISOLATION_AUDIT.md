# Tenant isolation audit (5 Dec 2026)

**What this is.** A read only audit of how Zella Voice keeps each business's data and actions inside that business,
against the owner's direction of 5 Dec 2026 (every request, automation, workflow, scheduled job, webhook and
background task must establish its business from trusted records, never from a business ID in the payload; verify that
every related record and action belongs to that business; refuse and record mismatches; least privilege; tested with
mixed records). Rules: `TEN-1` to `TEN-15`, `SEC-5` to `SEC-16`, `AUT-2`, `NN-1`, `NN-6`; design: ARCHITECTURE §6.

**What was examined.** Production's database structure, rebuilt on the isolated Postgres from `sql/baseline` plus
every file of `sql/MANIFEST` (the build `tests/lib/live_check.sh` proves equal to production), read through the
catalog; the 21 edge functions in `web/supabase/functions`; the n8n sources in `n8n/src` and the generated
workflows (read only). Production itself was not read or changed. Files that are built but not applied (249 files in
`sql/` that are not in `sql/MANIFEST`) are not production; where one of them fixes a finding, the finding says so.

**Proof.** `tests/tenant_isolation/proof_test.sql` (run with `tests/tenant_isolation/run.sh`, isolated Postgres only; each run uses its own database, and runs given the same `ZTI_DB` take turns, proved by `tests/tenant_isolation/run_lock_test.sh`)
holds a case for every finding that can be shown on the isolated copy: F-01 to F-11, F-15, F-16, F-18 to F-20 and F-23.
F-12 has none (it needs two businesses sharing one provider call ID, which the schema forbids today), F-13 and F-14 are
shown by the design and the catalog counts, F-17's case is in PR #710, and F-21 and F-22 are in files that are built
but not applied (F-21 was shown on the isolated copy with those files applied; see its row). Each case asserts the **target** behavior:
Business A's actor or event with Business B's record is refused. A case passes only on a real tenant refusal (a
composite business foreign key, a check that names the mismatch with a stable code such as `TENANT_MISMATCH`, or a
revoked column only where the fix is a revoke and a control write in the same case shows the table grant is intact);
a lost grant, an unrelated check or any other error fails it. Today 18 checks print
`KNOWN FAIL` on today's production (F-02 passes since #725 was applied, 7 Dec 2026): that is the evidence. The file is not part of green CI; each fix
group turns its cases into `PASS` and moves them into its own test and the three business suite (`TEN-15`).

**Severity.** Sev1: a signed in member (or the public) can read or change another business's data. Sev2: only server
code (a service credential, a worker, a webhook holder) could do it. Sev3: defence in depth.

## 1. The model every path must follow (target)

```mermaid
flowchart TD
  E([Event: call, text, email, booking,<br/>webhook, schedule, user action]) --> V{Source verified?<br/>session, signature over raw bytes,<br/>signed link, worker claim}
  V -- no --> R1[Refuse]
  V -- yes --> B[Derive the business from trusted records:<br/>the row touched, the called number,<br/>the token, the provider mapping, the claim]
  B --> AMB{Exactly one business?}
  AMB -- no --> Q[Quarantine and alert<br/>TEN-12]
  AMB -- yes --> AU{Actor allowed in that business?<br/>role, capability, narrow context}
  AU -- no --> R1
  AU -- yes --> L{Every linked record, destination,<br/>sender and template in the<br/>same business? TEN-5, TEN-13}
  L -- no --> REC[Refuse, record the mismatch<br/>for investigation, alert]
  L -- yes --> ACT[Act] --> OUT[Record the outcome<br/>under the same business]
```

A business ID in a request body, webhook payload, AI tool argument or worker message is a **clue to check**, never
proof. Row security protects reads by signed in users; every security definer function and every service credential
path bypasses it, so those paths must check ownership themselves, and the schema (composite foreign keys with
`business_id`) must make a mixed row impossible.

## 2. Inventory

| Area | Count | What was found |
|---|---|---|
| Tables in `public` | 217 | Row security **on for all 217**. 175 carry `business_id`; 22 of those allow a null `business_id` (platform or mixed rows). |
| Tables a signed in user may write directly | 9 | `appointments`, `blocked_times`, `customers`, `knowledge_items`, `lead_questions`, `lead_rules`, `notification_preferences`, `staff_members`, `profiles` (policies check membership of the row's own `business_id`). |
| Foreign keys between two tenant tables | 123 | **4 composite** with `business_id`; **119 single column** (they prove the row exists, not that it is the same business). |
| Link columns with no foreign key | 59 | For example `callbacks.call_id`, `callbacks.appointment_id`, `customer_requests.call_id`, `followup_tasks.call_id`, `knowledge_gaps.call_id`, `knowledge_gaps.customer_id`, `waitlist_entries.offered_staff_id`. |
| Same business guard triggers | 28 tables + 4 | `zella_tenant_link_guard` (`sql/zella_tenant_links.sql`) checks links to customers, staff members and team members; `zella_resource_guard` and `zella_resource_block_guard` (`sql/zella_scheduling.sql:284`, `:297`) check resources and crews; `zella_appointment_record_trg` (`sql/zella_appointment_records.sql:89`) checks `appointments.record_id`. Of 178 link columns, **135 have no database guard** at all. |
| Functions in `public` | 1,204 | 1,115 security definer, **every one pins `search_path`** (`SEC-5`). 30 callable without sign in: pure helpers plus the unsubscribe token pair. 464 callable by signed in users; 1,108 by the service credential. |
| Queue claims | 25 | 19 use `SKIP LOCKED`; **1** returns a claim token. Of 25 completion functions, **1** takes a claim token; the rest act on an item ID alone (§6.9 envelope not built). |
| Edge functions | 21 | Every public one authenticates first: Stripe and identity webhooks check signatures over raw bytes; voice-rules checks Vapi's HMAC in the database; staff, billing, store, calendar, email and voice sample functions check the user's session, then let the database check the role for the business named; customer links use signed tokens; database woken jobs use a secret header checked by the database. No edge function trusts a business ID without a database role check. |
| n8n workflows | 30 | Provider webhooks (Vapi results, Resend inbound and events, Meta) are checked in the database (`zella_vapi_authenticate`, `zella_receive_inbound_email_signed`, `zella_meta_receive`). The **event gateway** (`n8n/src/gateway-validate.js:14`, `:37`) takes `business_id` from the request body behind one shared header secret (F-07). |
| Storage | 5 buckets, 2 with policies for signed in users | `brand-assets` (public read by link): paths `business/<uuid>/…` checked by `zella_can_write_brand_asset` (owner or admin of that UUID). `record-files`: every read, upload and delete needs a `crm_record_files` row with that exact path that the person may see or edit (`zella_record_file_storage_ok`); the server names the path `<business>/<record>/<file>` (`zella_begin_record_file`). `business-documents`, `business-exports` and `voice-samples` have no policies for signed in users: only server code reaches them. The export worker reads only files under the job's business folder (`zella_export_files`); export links are signed only for the person who asked or a Zella Voice owner. A restrictive two step sign in policy covers every bucket. No gap found. |
| Views | 1 | `calls_view` runs with its owner's rights (`security_invoker` off) but filters on membership, the calls module and two step sign in inside the view (`SEC-10`): present. |
| Realtime | none | No publication in the rebuild and no channel use in `web/src`. Production's `supabase_realtime` publication can only be confirmed by a read only production check (owner approval). |
| Scheduled jobs | 23 `cron.schedule` names in `sql/` | They call database functions that loop over businesses; none takes a business from outside. |

## 3. Scenarios: what the code does today

Each diagram shows the path as built in production's structure. "present" names the check and where it lives;
"missing" is a finding.

### 3.1 Incoming call

```mermaid
flowchart LR
  A[Vapi request] --> S["Signature over raw bytes<br/>present: zella_vapi_authenticate<br/>05_functions_4.sql:3451"]
  S --> M["Business from called number or Vapi phone ID<br/>present: zella_business_for_number<br/>05_functions_1.sql:4037"]
  M --> C{"Number and phone ID name<br/>two businesses?"}
  C -- yes --> X["missing: picks the phone ID's business,<br/>no refusal, no alert (F-08)"]
  C -- no --> T["Tools authorized against the bound business<br/>present: zella_ai_tool, zella_ai_voice"]
```

### 3.2 Missed call follow up and callback

```mermaid
flowchart LR
  E[End of call report] --> R["Business from the call row<br/>present: zella_record_inbound_call<br/>05_functions_3.sql:3229"]
  R --> CB["zella_create_callback<br/>05_functions_2.sql:1439"]
  CB --> K1["customer in same business<br/>present: link guard trigger"]
  CB --> K2["call in same business<br/>missing (F-01)"]
  CB --> K3["appointment in same business<br/>missing (F-02)"]
```

### 3.3 Booking (AI or staff)

```mermaid
flowchart LR
  B[Book request] --> H["zella_hold_slot / zella_ai_manage_booking<br/>business from the bound call or the session"]
  H --> G1["customer and staff: present (link guard)"]
  H --> G2["resources and crew: present<br/>zella_resource_guard, zella_scheduling.sql:284"]
  H --> G3["record_id: present<br/>zella_appointment_record_trg, zella_appointment_records.sql:89"]
  H --> G4["record_suggested_id: missing;<br/>members may write it directly (F-03, Sev1)"]
```

### 3.4 Reschedule or cancel

```mermaid
flowchart LR
  L[Customer link] --> T["Signed token: one business, one appointment<br/>present: zella_reschedule_lookup / confirm<br/>05_functions_3.sql:3944"]
  S[Staff] --> RLS["Row security on appointments<br/>present"]
  T --> W["Pending reminders withdrawn<br/>present: zella_replace_reminders"]
```

### 3.5 Booking confirmation, 3.6 reminder, 3.7 check in

```mermaid
flowchart LR
  Q["Claim due item<br/>zella_claim_reminders<br/>zella_caller_verification.sql:769"] --> P["Prepare: business active, customer in business,<br/>consent, template of that business<br/>present: zella_prepare_sms<br/>zella_caller_verification.sql:820"]
  P --> D["Dispatch boundary: zella_log_outbound_sms<br/>customer in business: present<br/>destination number: missing, taken from the worker (F-05)"]
  D --> F["Complete: zella_complete_reminder<br/>missing: no claim token or envelope (F-06)"]
```

Check in messages use the same prepare and log functions (`zella_queue_customer_message`, 05_functions_3.sql:2340).

### 3.8 Waitlist

```mermaid
flowchart LR
  O[Slot frees] --> OS["zella_offer_slot (server only, internal callers)<br/>entry and customer: present (link guard)<br/>offered_staff_id: missing guard and FK (F-10 group)"]
  OS --> LK["Offer link: signed token<br/>present: reschedule-appointment edge function"]
```

### 3.9 Lead callback

```mermaid
flowchart LR
  G[Google or website lead] --> K["Hashed per business key or allowed website<br/>present: google-lead, website-lead edge functions"]
  K --> C["zella_create_callback (same writer as 3.2)<br/>call and appointment links: missing (F-01, F-02)"]
```

### 3.10 Outbound call result and 3.11 retries

```mermaid
flowchart LR
  V[Vapi result] --> S["Signature: present (zella_vapi_authenticate)"]
  S --> R["zella_record_call_result(p_source, p_id)<br/>05_functions_3.sql:2963<br/>work item found by its ID from call metadata"]
  R --> X["missing: no claim token, no check that the provider<br/>call ID is the call placed for this item (F-06)"]
  R --> RT["Retries and back off owned by the database: present"]
```

### 3.12 Incoming SMS or email

```mermaid
flowchart LR
  SMS[Text event] --> GW["n8n event gateway: shared header secret<br/>business_id taken from the body<br/>missing: mapping from the receiving number (F-07)"]
  GW --> KW["zella_handle_inbound_sms_keyword(p_business_id, p_from, p_body)<br/>05_functions_2.sql:2646: no receiving number"]
  EM[Email] --> ES["Resend signature: present<br/>business from the inbound address: present<br/>zella_receive_inbound_email, zella_rollback_security.sql:18"]
  ES --> NB["No business: returns no_business<br/>missing: quarantine and alert (F-11)"]
```

### 3.13 Outgoing SMS or email

Same as 3.5: prepare checks business, customer, consent and template (present); the destination and the sender are
passed in by the worker at the dispatch boundary (F-05). A text from the business's own number is built but not
applied (`sql/zella_texting_sender.sql`, REQ-COM-ISO-06).

### 3.14 Knowledge update

```mermaid
flowchart LR
  U[Member edits] --> RLS["Row security + zella_knowledge_guard<br/>zella_review_sql_fixes.sql:641<br/>business cannot change, status by role: present"]
  AI[Unanswered question] --> G["zella_report_unanswered then zella_log_knowledge_gap<br/>05_functions_2.sql:3487<br/>call and customer links: missing (F-04)<br/>business from the call row, not compared with the mapping (F-12)"]
```

### 3.15 Reports

Scheduled reports run inside the database per business (`zella_run_daily_reports`); report runs link to their
schedule by a single column key (F-10 group). Recipients come from that business's members (not changed by this
audit; a recipient check is part of F-10's tests).

### 3.16 File or document processing

```mermaid
flowchart LR
  UP[Upload] --> EF["record-files edge function<br/>finish runs as the member: zella_finish_record_file<br/>zella_record_files.sql:132: present"]
  EF --> ST["Storage: only server code reaches record files;<br/>brand-assets policy checks the path's business UUID: present"]
```

### 3.17 Human handoff

Transfer numbers come from the bound business on the server (`zella_transfer_destination`, 05_functions_4.sql:3099):
present. Handoffs in the inbox load the conversation through `zella_inbox_conv` (05_functions_2.sql:2824), which
checks the member's role in that conversation's business: present.

### 3.18 Spam handling

Spam triggers record incidents under the row's own business (`zella_spam_call_trg`, 05_functions_4.sql:1939):
present. A manager adding to the block list may name another business's incident (F-09).

### 3.19 External integrations and webhooks

| Provider | Source check | Business from | Unmapped |
|---|---|---|---|
| Vapi | HMAC in the database | number or phone ID | refused (`unknown_business`), no quarantine row |
| Resend inbound and events | signature in the database | inbound address | `no_business`, no quarantine row (F-11) |
| Meta | signature in the database | connected page | ignored |
| Stripe | signature over raw bytes (billing-webhook) | Stripe link table | `billing_quarantine` table: present |
| Google leads | hashed per business key | the key | refused |
| n8n event gateway | one shared header secret | **request body** (F-07) | none |

### 3.20 Business settings change

Settings are written through role checked functions or row security on the business's own rows: present. Workers
read the current settings when they prepare (not when they were queued): present for messages (`zella_prepare_sms`).

### 3.21 Billing (Stripe)

Signed events are stored once and applied by the database; unmapped events go to `billing_quarantine`: present.

### 3.22 Erasure and business deletion

Deletion and export run as audited platform functions with a named permission (`TEN-6`); not changed by this audit.

## 4. Findings

| ID | Sev | Rule | Where | Proof | Proposed fix |
|---|---|---|---|---|---|
| F-01 | Sev2 | TEN-5, TEN-13 | `zella_create_callback` writes `callbacks.call_id` with no check; no FK (05_functions_2.sql:1439). Also reached through `zella_report_call_failure`. | proof F-01 | Composite FK `(business_id, call_id)` and a guard trigger. Being built: branch `claude/callback-call-tenant-fk`. |
| F-02 | Sev2 | TEN-5 | Same writer, `callbacks.appointment_id`, no FK, no check. | proof F-02 | Same pattern as F-01 for the appointment link. |
| F-03 | **Sev1** | TEN-5, TEN-3, NN-1 | Signed in members may write `appointments.record_suggested_id` directly; `zella_appointment_record_trg` checks only `record_id`; `zella_appointments_needing_record` (zella_appointment_records.sql:143) reads the record by ID alone. A manager of A read B's record title. | proof F-03 | Revoke the column from signed in users, business check in the trigger, filter by business in the read. Owner ordered (D-169). |
| F-04 | Sev2 | TEN-5, TEN-11 | `zella_log_knowledge_gap` (05_functions_2.sql:3487) saves a gap with another business's call and customer. | proof F-04 | Composite FKs or guard on `knowledge_gaps.call_id`, `customer_id`. |
| F-05 | Sev2 | TEN-13, REQ-AUT-ISO-02 | `zella_log_outbound_sms` (05_functions_2.sql:3545) records the destination the worker passes; it is not compared with the customer's number. Email is the same shape. | proof F-05 | The dispatch boundary takes the destination (and sender) from the verified customer and business, never from the worker. |
| F-06 | Sev2 | TEN-13, ARC-4 | Completions act on an item ID alone (`zella_complete_reminder` 05_functions_2.sql:1265 and 23 others; `zella_record_call_result` 05_functions_3.sql:2963). No envelope or claim token. | proof F-06 | Claim returns a token; every completion requires it and the business; the call result must match the provider call ID placed. |
| F-07 | Sev2 | TEN-4, TEN-11, TEN-12 | n8n event gateway takes `business_id` from the body (`n8n/src/gateway-validate.js:14`); `zella_ingest_event` (05_functions_2.sql:3076) accepts it; the inbound text keyword handler has no receiving number. | proof F-07 (2 checks) | Bind provider events to a business from the receiving number or provider mapping in the database; the payload business is only compared. |
| F-08 | Sev2 | TEN-12, REQ-VOX-ISO-06 | `zella_business_for_number` resolves a number of A plus a phone ID of B to B, with no alert. | proof F-08 | Apply the built fix `sql/zella_call_routing_conflict.sql` (D-52) after owner approval. |
| F-09 | Sev3 | TEN-5 | `zella_spam_list_add` (05_functions_4.sql:2242) links A's entry and timeline row to B's incident ID. Row security keeps B's data unread. | proof F-09 | Check the incident is the same business; composite FK. |
| F-10 | Sev3 | TEN-5, REQ-DB-ISO-03 | 119 single column FKs and 59 link columns without FK; 135 links with no database guard. Three uuid[] link columns accept another business's IDs, shown by behavior (proof F-10 probes): `table_combinations.table_ids` and `recurring_plans.resource_ids` have no same-business guard at all, and `appointments.table_ids` is checked only for a business in table mode (an appointment of A outside table mode saves B's table ID). `appointments.resource_ids` and `crew_staff_ids` refuse another business's IDs (`zella_resource_guard`, TENANT_MISMATCH). The architecture says composite FKs are required. | proof F-10 (schema check) | Expand and contract program: `unique (business_id, id)` on parents, composite FKs per domain, then a CI schema test. |
| F-11 | Sev3 | TEN-12, REQ-COM-ISO-01 | No `quarantined_events`; unmapped inbound email returns `no_business` and is dropped; unknown call numbers are refused without a quarantine row. | proof F-11 | A quarantine table plus one grouped alert, used by every provider entry. |
| F-12 | Sev3 | TEN-11 | `zella_report_unanswered` (05_functions_3.sql:3804) uses the business of the call row found by provider call ID, without comparing it with the verified mapping. | not written (needs two businesses sharing a provider call ID) | Compare and refuse on a difference. |
| F-13 | Sev3 | owner brief | Mismatches are refused by raising an error, which rolls back any record of it: nothing is kept for investigation. | by design of every guard | One shared mismatch log and alert, written outside the refused transaction (group REC). |
| F-14 | Sev3 | ARC-11, NN-11 | ARCHITECTURE §6.4 and §6.9 describe composite FKs and a signed work envelope as built; neither exists in production. | catalog counts above | Mark them "required, not built" until the groups below land. |
| F-15 | Sev3 | TEN-5 | Members may write `blocked_times.connection_id` (no FK) naming another business's calendar connection; that business's calendar refresh or disconnect then deletes the row. | proof F-15 | Composite FK to `calendar_connections`; revoke the column from signed in users (only sync writes it). |
| F-17 | Sev3 | AUT-4 | `zella_report_call_failure` writes no callback when the call ID is wrong or missing, even with a phone given (found by the F-01 engineer; no n8n workflow calls it today). Not a cross business gap. | test in PR #710 pins today's behavior | Decide what a failure report without a known call should do; never drop it silently. |
| F-16 | Sev3 | TEN-5 | Members may insert `knowledge_items.gap_id` (no FK) naming another business's question. | proof F-16 | Reset on insert in `zella_knowledge_guard` (only the answer function sets it); composite FK. |
| F-18 | Sev3 | TEN-8, PRV-2 | The whole business export (`zella_export_tables`, `sql/zella_business_export.sql`) takes **every** table with a `business_id` column (fail open). Today no exported table holds another business's identifiers (the new `tenant_mismatches` was kept out by PR #712), but platform only records go into the business's export: `billing_quarantine`, `legal_holds`, `platform_alerts`, `platform_emails`, `provisioning_steps`, staff entries in `audit_logs`, `owner_onboarding_sections.admin_note`. Any future table that names a second business joins the export unless someone remembers to exclude it. | proof F-18 (2 checks: the table list, and a real export job of A that carries a staff audit entry and the onboarding admin note) | An explicit list of exported tables and columns (fail closed), with a CI test that every new `business_id` table is classified. Owner chose this (option A, 5 Dec 2026). |
| F-19 | Sev3 | TEN-6, SUP-1, PRV-7 | `zella_admin_messages` returns an inbound customer's full email address (`'from', g.from_email`) and subject to any staff member with `businesses.view`; it, `zella_admin_calls` and 10 other admin list reads that take a business write no audit record of staff reading that business's data. | proof F-19 (a Zella Voice admin reads A's email and calls: the sender comes back unmasked, no audit record) | Mask the sender like every other address (`zella_admin_mask`); audit staff reads that name one business or search by a person's number or email. |
| F-20 | Sev3 | TEN-3, TEN-13 | `zella_store_lookup_log` (2 overloads, service role) updates `integrations` by ID with no business check: a lookup logged for A can set B's store connection to `error`. Its only caller, `zella_store_lookup_finish`, checks the business first, but the direct grant leaves the path open. | proof F-20 | Check the integration's business inside the log function, or revoke it from the service role (only the finish function calls it). |
| F-21 | Sev3 | TEN-8, SEC-14 | Number moves (`sql/zella_number_moves.sql`, built, not applied; and the new `zella_number_move_prepare` in PR #275) write audit rows on each business that name the other one: the losing business's `telephony.number_move_prepared` row holds `to_business` (the receiving business's ID) and the full consent note, the receiving business's row holds `from_business`, and `telephony.number_move_completed` holds both IDs on both rows. Every member of a business, viewers too, reads its `audit_logs` rows (policy "business members can view audit logs"). So the receiving business, which M8 and PR #275 keep out of the losing business's view, reaches it through the audit log. | shown on the isolated copy with both files applied (5 Dec 2026): a viewer of the losing business read "Pat agreed to move it to Birchwood Diner" and the receiving business's ID | Business rows name no other business: no IDs, and the consent note only when `zella_number_move_note_names_receiver` clears it; full detail in a platform audit row (no `business_id`). The prepare row is fixed in PR #275; the completed rows, and the free text reasons that decide and cancel copy to both businesses, in the NUM follow-up. |
| F-22 | Sev3 | TEN-8, ARC-7 | The M8 email trigger (`zella_email_number_move_trg`, `sql/zella_email_number_moves.sql`, built, not applied) keeps its own, narrower check for a consent note that names the receiving business. PR #275's `zella_number_move_note_names_receiver` reads "&" as "and" and ignores case, spacing and punctuation; the trigger does not, so a note such as "A and B agreed" for a business named "A&B" is emailed to the losing business. | by definition (the two rules differ; PR #275's test shows the wider cases) | The trigger calls `zella_number_move_note_names_receiver` (one rule, ARC-7), in the NUM follow-up after PR #275. |
| F-23 | Sev2 | TEN-9, D-115, D-173, SEC-18 | Accepting a business-app invitation gives a member who isn't active the invited role (`zella_accept_staff_invitations_v2`, `sql/zella_invitation_hardening.sql:113`: `on conflict ... do update set status = 'active', role = excluded.role where status <> 'active'`). `zella_invite_staff` refuses only an **active** member's email, so a business admin can invite a suspended (or not yet active) owner or Admin as a viewer, and their acceptance replaces the owner or Admin role with no ownership transfer and no owner decision. Found by the #705 engineer; PR #705 closes the Zella Voice admin path only. | proof F-23 (an admin of A invites a suspended second owner of A as a viewer; after the owner accepts by email link, the owner's row is viewer; first shown 5 Dec 2026 with the business left with 0 owners) | Never change an existing owner's or Admin's role through an invitation: refuse their email at invite (any status), and on acceptance keep or skip an existing owner or Admin membership (report it); only ownership transfer and the owner change those roles. Test: suspended owner and suspended Admin, each invited lower, keep their roles. |

**Counts:** 1 Sev1, 8 Sev2 (F-01, F-02, F-04 to F-08, F-23), 14 Sev3 (F-09 to F-22).

## 4a. Status of each finding (kept current)

| ID | Status | Group | Pull request |
|---|---|---|---|
| F-01 | fix merged, not applied: #737 (merged 8 Dec 2026) rebuilt the fix (`sql/zella_callback_call_tenant_fk.sql`, first built in #710) on top of #725; it is not applied on production yet, so the proof still reports F-01 as a known failure | G1 | #737 (`claude/rebuild-callback-call-tenant-fk-725`); first built in #710 |
| F-02 | writer check applied 7 Dec 2026; the composite foreign key `callbacks (business_id, appointment_id)` is still to build under G3/G7: `sql/zella_callback_customer.sql` (#725, applied) makes `zella_create_callback` refuse another business's appointment (`TENANT_MISMATCH`); proof F-02 passes on the full sql/MANIFEST and is no longer a known failure | G3 (moved from G1: same parent key) | #725 (merged, applied) |
| F-03 | fix in review | G2 | #711 (`claude/tenant-record-suggestion`) |
| F-04, F-09, F-15, F-16 | fix being built | G3 | |
| F-05 | fix being built | G5 | |
| F-06 | open: queue 1, appointment reminders, merged (#713); queue 2, follow-up texts, in review (#716; until the contract step a text that holds no claim can still be finished by ID alone, because the old completions serve emails and calls); other queues follow (owner option B, one queue at a time) | G4 | #713 (`claude/tenant-g4-reminders`), #716 (`claude/tenant-g4-followup-texts`) |
| F-07 | (see 22 Dec below) fix being built; the shared platform number keeps today's handling (owner, option a) and stays open until `sql/zella_texting_inbound.sql` is applied | G6 | |
| F-08 | built fix ready for the owner's apply decision (`sql/zella_call_routing_conflict.sql`; its test passed again on 5 Dec 2026, 33 checks) | none | |
| F-10 | waits for G1 and G3 to settle the pattern | G7 | |
| F-13 | fix in review | G6 (REC) | #712 (`claude/tenant-g6-rec`) |
| F-11, F-12 | fix being built after REC | G6 | |
| F-14 | each fix updates ARCHITECTURE | DOC | |
| F-17 | decided 5 Dec 2026 (main, within AUT-4 and P1; owner informed): never drop it; callback when a phone is known, mismatch recorded, platform alert when there is no phone; fix being built | G3 | |
| F-18 | decided (owner, 5 Dec 2026, option A): the export holds only the business's own data, from an explicit list closed by default; Zella Voice internal records stay out unless counsel says otherwise; a CI test fails on any unclassified table. Built together with the `business_staff_notes` patch, after the current security batch | EXP | |
| F-19 | open | ADM | |
| F-20 | open | G3 (PR B) | |
| F-21 | open: the prepare row must be fixed in PR #275 (it replaces that function); complete, decide and cancel after the current security batch | NUM | #275 (prepare row) |
| F-22 | open: after the current security batch | NUM | |
| F-23 | open: on hold until the open pull requests close (owner's hold on new work); the Zella Voice admin path is closed in #705 | ROLE | #705 (admin path only) |

### Status on 22 Dec 2026 (replaces the rows above where they differ)

Checked against production's own state (isolated rebuild; the changed functions' md5 read on production and equal).

| ID | Verdict on production | Now |
|---|---|---|
| F-01, F-02, F-03, F-05, F-06, F-08 | closed and applied | the proof passes |
| F-04, F-09, F-15, F-16 | real. F-09 can no longer mix rows (a key added 13 Dec refuses the timeline row, and the whole call with it), but its refusal was a bare key error | built: `sql/zella_tenant_writer_links.sql` (from `claude/tenant-g3-writer-links`, never merged, rebuilt) |
| F-07 | real, not used yet: no provider webhook sends texts to the gateway, and production has 0 such events | built: `sql/zella_inbound_text_binding.sql` |
| F-10 | mostly closed: `sql/zella_same_business_links.sql` (applied) gave 132 links a key with the business in it. Open to a mixed row: 3 lists of ids, 9 newer links, links with no key | the lists, those 9 and 6 of the links with no key are built: `sql/zella_tenant_link_arrays.sql`. **Stays open**, see below |
| F-11 | real | built: `sql/zella_quarantined_events.sql` |
| F-18 | real, and wider: each monthly partition was exported next to its table. Production has made no export yet | built: `sql/zella_export_list.sql` |
| F-19 | half closed: the sender's address is masked on production. The missing audit record was real | built: `sql/zella_admin_reads_audited.sql` |
| F-20 | real for the server's key only; its one caller checks first | built: `sql/zella_store_lookup_log_business.sql` |
| F-23 | real; production has no such invitation waiting | built: `sql/zella_invitation_keeps_role.sql` |

**What F-10 still needs.** (1) The contract step (`DB-6`): drop the 141 single keys that now have a second key beside them,
moving their delete rule to it. No row can mix through them; it is a heavy change to live tables and earns its own pull
request. (2) Links with no key and no guard, written only by the server: `automation_dead_letters.source_id`,
`billing_events.subscription_id`, `billing_payment_consents.payment_id`, `book_anyway_uses.staff_id`,
`business_assistants.in_flight_version_id`, `business_deletion_requests.run_id`, `concurrent_call_limit_reasons.audit_log_id`,
`email_events.email_message_id`, `google_lead_events.submission_id`, `industry_automation_runs` (2), `lead_submissions` (3),
`number_orders.assigned_number_id`, `on_call_reminders_sent.shift_id`, `price_change_notices.plan_id`,
`provisioning_steps.attempt_id`, `renewal_change_invoices.period_id`, `store_lookup_guards.reservation_id`,
`time_off_requests.blocked_time_id`, `usage_threshold_events.notification_id`. (3) The proof also counts columns that
point at many kinds of row (`entity_id`, `source_id`, `local_id`) and every monthly partition, which can never have such a key:
the case can't pass until the target names them as exceptions, which is the owner's or the auditor's call, not this fix's.

The three business suite (`TEN-15`) is `tests/tenant_isolation/suite.sh` (from #711); each group adds its own
`suite/<group>_test.sql`.

## 5. Fix groups

| Group | Findings | Can run in parallel with | Note |
|---|---|---|---|
| G1 Callback links | F-01 | all | PR #710, rebuilt in PR #737 (merged 8 Dec 2026, not applied). F-02 moved to G3. |
| G2 Record suggestion | F-03 | all | Sev1, first. PR #711. |
| G3 Server writer link checks | F-02, F-04, F-09, F-15, F-16 and the other unguarded writers of section 2 | G1, G2, G5, G6 | Same pattern as G1 per table. |
| G4 Work envelope | F-06 | G1, G2, G3 | Needs a design note first (changes every worker's complete call). |
| G5 Dispatch boundary destination | F-05 | G1 to G3, G6 | Together with the built texting sender files. |
| G6 Provider binding and quarantine | F-07, F-08, F-11, F-12 | G1 to G3, G5 | F-08 is an apply of a built file (owner approval). |
| G7 Composite FK program | F-10 | after G1 and G3 settle the pattern | Expand, move, contract (`DB-6`). |
| REC Mismatch record | F-13 | first piece shared by G1, G3, G6 | |
| DOC | F-14 | with each group | |
| EXP Export list | F-18 | all | After the owner's answer; one change to `zella_export_tables` (the pending `sql/zella_business_staff_notes.sql` patches the same function). |
| ADM Admin reads | F-19 | all | |
| NUM Number moves | F-21, F-22 | all | Built by the engineer who owns PR #275, after the current security batch; one consent note rule for the list, the M8 email and the audit rows. |
| ROLE Role changes by invitation | F-23 | all | One rule for every invitation path (business app and admin page): an invitation never changes an existing owner's or Admin's role; after the hold on new work lifts. |

## 6. Checked in the second pass (5 Dec 2026) and not checked

Checked: views (section 2), every storage bucket and policy (section 2), Realtime (section 2), the whole business export
(F-18), the 78 `zella_admin_*` functions (all 67 that signed in people may run check a platform permission first
through `zella_admin_require`, `zella_admin_can` or `zella_onboarding_admin_check`; F-19), AI tool and voice functions
(every read of a business's table is filtered by the bound business or follows a row already loaded for it; F-20), and
the signed in security definer functions screened again by script (215 statements that act on an ID without naming the
business; the ones linking a second ID, such as a staff member, a related customer or an assignee, check it against
the row's own business; no new gap).

Cross business counts in spam handling ("seen at 3 other businesses") are allowed by REQ-COM-ISO-05: a count only, no
other business's data.

Not checked, or only partly:
- Production itself (not read; the rebuild is proven equal by `tests/lib/live_check.sh` as of 30 Nov 2026).
- The 249 built but not applied files were screened by script, not audited one by one: no table without row security,
  no open write policy, no security definer function without a pinned `search_path`; 66 new single column links
  between tenant tables (F-10 grows unless G7's schema test runs before each apply). Each file still needs this
  review when it is proposed for apply.
- The script screen of signed in functions finds direct shapes only; F-10's schema work closes the class in the
  database regardless of the writer.

## Appendix B. Columns a signed in user may write that point at another row

| Table | Column | Database guard today |
|---|---|---|
| `appointments` | `customer_id`, `staff_id`, `assigned_to` | link guard: present |
| `appointments` | `record_id` | `zella_appointment_record_trg`: present |
| `appointments` | `record_suggested_id` | **missing (F-03, Sev1)** |
| `appointments` | `resource_ids`, `crew_staff_ids` | `zella_resource_guard`: present |
| `blocked_times` | `staff_id`, `resource_id` | link guard and `zella_resource_block_guard`: present |
| `blocked_times` | `connection_id` | **missing, no FK (F-15)**: A's row can name B's calendar connection; B's calendar refresh then deletes A's row |
| `customers` | `assigned_to` | link guard: present |
| `knowledge_items` | `source_page_id` | reset on insert and update by `zella_knowledge_source_guard`: present |
| `knowledge_items` | `gap_id` | kept on update by `zella_knowledge_guard`, **not checked on insert, no FK (F-16)** |
| `notification_preferences` | `user_id` | policy requires `user_id = auth.uid()`: present |

## Appendix A. Links between tenant rows with no database guard (135 of 178)

Generated from the catalog of the isolated rebuild (section 2). "single FK" means a foreign key on the ID alone; "no FK" means none. Each row is closed by group G7 (or G1, G3 where named) with a composite foreign key `(business_id, column)` or, for polymorphic columns (`entity_id`, `source_id`), a guard. Trace columns (`correlation_id`, `causation_id`) are listed for completeness; they are not links to a business's record.

| Table | Column | Points at |
|---|---|---|
| `agent_config_versions` | `agent_id` | single FK to `ai_agents` |
| `ai_answer_reports` | `call_id` | single FK to `calls` |
| `ai_answer_reports` | `knowledge_item_id` | single FK to `knowledge_items` |
| `ai_response_samples` | `call_id` | single FK to `calls` |
| `allowance_buckets` | `pack_purchase_id` | single FK to `pack_purchases` |
| `allowance_buckets` | `period_id` | single FK to `billing_periods` |
| `appointment_confirmation_codes` | `appointment_id` | single FK to `appointments` |
| `appointment_reminders` | `appointment_id` | single FK to `appointments` |
| `appointment_reschedule_links` | `appointment_id` | single FK to `appointments` |
| `assistant_deliveries` | `version_id` | single FK to `agent_config_versions` |
| `audit_logs` | `entity_id` | no FK |
| `automation_channel_reviews` | `automation_id` | single FK to `automations` |
| `automation_dead_letters` | `event_id` | single FK to `automation_events` |
| `automation_dead_letters` | `source_id` | no FK |
| `automation_events` | `causation_id` | no FK |
| `automation_events` | `correlation_id` | no FK |
| `automation_runs` | `automation_id` | single FK to `automations` |
| `billing_checkouts` | `business_plan_id` | single FK to `business_plans` |
| `billing_disputes` | `payment_id` | single FK to `payments` |
| `billing_events` | `subscription_id` | no FK |
| `billing_outbox` | `local_id` | no FK |
| `billing_periods` | `business_plan_id` | single FK to `business_plans` |
| `billing_periods` | `subscription_id` | single FK to `subscriptions` |
| `billing_plan_changes` | `from_plan_id` | single FK to `business_plans` |
| `billing_plan_changes` | `subscription_id` | single FK to `subscriptions` |
| `billing_plan_changes` | `to_plan_id` | single FK to `business_plans` |
| `billing_quarantine` | `event_id` | single FK to `billing_events` |
| `billing_refunds` | `payment_id` | single FK to `payments` |
| `billing_stripe_links` | `local_id` | no FK |
| `blocked_times` | `connection_id` | no FK |
| `business_deletion_requests` | `run_id` | no FK |
| `business_report_runs` | `schedule_id` | single FK to `business_report_schedules` |
| `calendar_sync_queue` | `appointment_id` | single FK to `appointments` |
| `call_insights` | `call_id` | single FK to `calls` |
| `call_messages` | `call_id` | single FK to `calls` |
| `callback_attempts` | `callback_id` | single FK to `callbacks` |
| `callbacks` | `appointment_id` | no FK |
| `callbacks` | `call_id` | no FK |
| `calls` | `conversation_id` | single FK to `conversations` |
| `conversation_messages` | `conversation_id` | single FK to `conversations` |
| `conversation_notes` | `author_id` | no FK |
| `conversation_notes` | `conversation_id` | single FK to `conversations` |
| `crm_record_events` | `record_id` | single FK to `crm_records` |
| `crm_record_files` | `record_id` | single FK to `crm_records` |
| `crm_record_secrets` | `record_id` | single FK to `crm_records` |
| `crm_tasks` | `entity_id` | no FK |
| `customer_charge_payments` | `charge_id` | single FK to `customer_charges` |
| `customer_charges` | `appointment_id` | single FK to `appointments` |
| `customer_charges` | `customer_id` | single FK to `customers` |
| `customer_charges` | `record_id` | single FK to `crm_records` |
| `customer_consents` | `customer_id` | single FK to `customers` |
| `customer_consents` | `given_by_customer_id` | single FK to `customers` |
| `customer_consents` | `record_id` | single FK to `crm_records` |
| `customer_pending_changes` | `customer_id` | single FK to `customers` |
| `customer_relationships` | `customer_id` | single FK to `customers` |
| `customer_relationships` | `record_id` | single FK to `crm_records` |
| `customer_relationships` | `related_customer_id` | single FK to `customers` |
| `customer_requests` | `call_id` | no FK |
| `email_events` | `email_message_id` | no FK |
| `email_messages` | `conversation_id` | single FK to `conversations` |
| `followup_tasks` | `appointment_id` | single FK to `appointments` |
| `followup_tasks` | `call_id` | no FK |
| `google_lead_events` | `submission_id` | no FK |
| `industry_automation_runs` | `automation_id` | no FK |
| `industry_automation_runs` | `record_id` | no FK |
| `integration_secrets` | `integration_id` | single FK to `integrations` |
| `job_dispatch` | `appointment_id` | single FK to `appointments` |
| `job_dispatch` | `return_of` | single FK to `appointments` |
| `knowledge_gaps` | `call_id` | no FK |
| `knowledge_gaps` | `customer_id` | no FK |
| `knowledge_gaps` | `knowledge_item_id` | no FK |
| `knowledge_items` | `source_page_id` | single FK to `website_pages` |
| `knowledge_versions` | `item_id` | single FK to `knowledge_items` |
| `lead_submissions` | `callback_id` | no FK |
| `lead_submissions` | `form_id` | no FK |
| `legal_acceptances` | `user_id` | no FK |
| `message_drafts` | `entity_id` | no FK |
| `meta_contacts` | `conversation_id` | single FK to `conversations` |
| `meta_outbox` | `conversation_id` | single FK to `conversations` |
| `money_ledger` | `operation_key` | single FK to `ledger_operation_keys` |
| `offer_redemptions` | `payment_id` | single FK to `payments` |
| `on_call_reminders_sent` | `shift_id` | no FK |
| `pack_purchases` | `period_id` | single FK to `billing_periods` |
| `platform_emails` | `user_id` | no FK |
| `provisioning_steps` | `attempt_id` | no FK |
| `record_approvals` | `approver_customer_id` | single FK to `customers` |
| `record_approvals` | `approver_relationship_id` | single FK to `customer_relationships` |
| `record_approvals` | `charge_id` | single FK to `customer_charges` |
| `record_approvals` | `file_id` | single FK to `crm_record_files` |
| `record_approvals` | `record_id` | single FK to `crm_records` |
| `record_credits` | `appointment_id` | single FK to `appointments` |
| `record_credits` | `record_id` | single FK to `crm_records` |
| `record_exceptions` | `inspection_id` | single FK to `record_inspections` |
| `record_exceptions` | `record_id` | single FK to `crm_records` |
| `record_inspections` | `appointment_id` | single FK to `appointments` |
| `record_inspections` | `record_id` | single FK to `crm_records` |
| `record_inspections` | `staff_id` | single FK to `staff_members` |
| `record_milestones` | `next_of` | single FK to `record_milestones` |
| `record_milestones` | `record_id` | single FK to `crm_records` |
| `record_milestones` | `staff_id` | single FK to `staff_members` |
| `recurring_plans` | `customer_id` | single FK to `customers` |
| `recurring_plans` | `record_id` | single FK to `crm_records` |
| `recurring_plans` | `staff_id` | single FK to `staff_members` |
| `recurring_visits` | `appointment_id` | single FK to `appointments` |
| `recurring_visits` | `plan_id` | single FK to `recurring_plans` |
| `sensitive_approvals` | `entity_id` | no FK |
| `sms_messages` | `conversation_id` | single FK to `conversations` |
| `social_flows` | `conversation_id` | single FK to `conversations` |
| `spam_incident_events` | `incident_id` | single FK to `spam_incidents` |
| `spam_incident_events` | `source_id` | no FK |
| `spam_incidents` | `last_source_id` | no FK |
| `spam_list_entries` | `incident_id` | no FK |
| `staff_notifications` | `entity_id` | no FK |
| `store_lookup_guards` | `reservation_id` | no FK |
| `support_ticket_messages` | `author_id` | no FK |
| `support_ticket_messages` | `ticket_id` | single FK to `support_tickets` |
| `table_blocks` | `table_id` | single FK to `restaurant_tables` |
| `table_events` | `appointment_id` | no FK |
| `table_events` | `table_id` | no FK |
| `table_states` | `appointment_id` | no FK |
| `table_states` | `table_id` | single FK to `restaurant_tables` |
| `time_off_requests` | `blocked_time_id` | no FK |
| `usage_charges` | `period_id` | single FK to `billing_periods` |
| `usage_charges` | `source_id` | no FK |
| `usage_processing_issues` | `call_id` | single FK to `calls` |
| `usage_records` | `adjusts_record_id` | single FK to `usage_records` |
| `usage_records` | `source_id` | no FK |
| `usage_records` | `subscription_id` | single FK to `subscriptions` |
| `usage_threshold_events` | `notification_id` | no FK |
| `waitlist_entries` | `appointment_id` | no FK |
| `waitlist_entries` | `offered_staff_id` | no FK |
| `waitlist_offer_links` | `entry_id` | single FK to `waitlist_entries` |
| `website_pages` | `source_id` | single FK to `website_sources` |
| `workflow_executions` | `correlation_id` | no FK |
| `workflow_executions` | `event_id` | single FK to `automation_events` |
