# Zella Voice: authentication and tenant isolation audit, entry points outside the database

Date: 5 Dec 2026. Read only. Source of truth: `origin/main` at `c46518f1` (extracted with `git archive` to
`scratchpad/main/`; line numbers below are from that copy). No code changed, nothing deployed, no production,
Supabase tool, live provider or n8n instance touched.

Scope: 22 edge functions in `web/supabase/functions/*`, `web/supabase/config.toml`, the 31 generated n8n workflows
(`n8n/workflows/*.json`, built from `n8n/src`), the web app (`web/src`), and (scope addition from the owner) every
scheduled job and background path: pg_cron jobs, `zella_jobs_*` groups, the n8n dispatcher, queue claims and
completions, outbox dispatchers and timer-driven edge functions.

Severity scale: Critical = another business's data read or changed, or an unauthenticated action. High = the same
outcome given one further condition (a shared secret, a live switch, a provider state). Medium = a rule broken with a
plausible but narrower path. Low = defence in depth or hygiene.

## Counts

| Severity | Count |
|---|---|
| Critical | 0 |
| High | 4 (EDGE-ISO-1, 2, 3, 4) |
| Medium | 6 (EDGE-ISO-5 to 10) |
| Low | 8 (EDGE-ISO-11 to 18) |

No finding lets an anonymous caller read or change another business's data today. Every High finding needs one of:
the platform-wide Vapi bearer token, the platform-wide n8n secret, a domain still present in Zella Voice's Resend
account, or `calls_live` turned on.

Local proofs (no network, no live service): `scratchpad/proofs/iso_proof_test.ts`, run with
`deno test --no-check --allow-read iso_proof_test.ts`: **3 passed, 0 failed**. Each proof is named in its finding.

---

## High

### EDGE-ISO-1 (High): the live Vapi check is a static bearer token with no timestamp or replay protection

- **Location:** `sql/zella_vapi_auth.sql:48-55` (used by `voice-rules/index.ts:76` and the 5 Vapi n8n webhooks).
- **Evidence:**
  ```sql
  if v_mode = 'bearer' then
    select decrypted_secret into v_secret from vault.decrypted_secrets where name = 'zella_vapi_bearer_token' limit 1;
    ...
    return case when digest(convert_to(substr(v_sig, 8), 'utf8'), 'sha256') = digest(convert_to(v_secret, 'utf8'), 'sha256') then 'ok' else 'bad_signature' end;
  ```
  Production runs this mode: `docs/MEMORY.md:237` "`vapi_auth_mode` is `bearer`"; `docs/PROJECT_STATE.md:47`;
  `docs/VOICE_RELIABILITY.md:132` "No expiry and no replay protection". The token is one value for the whole
  platform, and it is also copied into the assistant's server headers at Vapi (`PROJECT_STATE.md:49-50`). Whoever
  holds it can send a well formed `tool-calls` message with any `phoneNumber.number` or `phoneNumberId`, and
  `voice-rules` binds the business from those fields (`voice-rules/logic.ts:81-82`, `zella_business_for_number`).
  That reaches any business's caller lookup, appointments, bookings and messages.
- **Rules:** SEC-11, TEN-4, TEN-11, NN-1.
- **Fix:** move Vapi back to HMAC (timestamp + receipt store, already built); until then, rotate the bearer token and
  keep it out of assistant configuration.

### EDGE-ISO-2 (High): the n8n Event Gateway takes the business from the request body, behind one shared secret

- **Location:** `n8n/src/gateway-validate.js:14,35`; workflow `zella-event-gateway.json` (`POST /webhook/zella/events`,
  `headerAuth`); `sql/zella_automation_foundation.sql` `zella_ingest_event`; consumer `n8n/src/router-route.js:15-33`.
- **Evidence:**
  ```js
  if (typeof b.business_id !== 'string' || !UUID.test(b.business_id)) errors.push('business_id must be a valid UUID.');
  ...
  p_business_id: b.business_id,
  ```
  `zella_ingest_event` checks only that the business exists and is not cancelled. The Event Router then runs
  `zella_handle_inbound_sms_keyword(p_business_id, p_from, p_body)` and `zella_record_consent(...)` for that business.
  The only gate is the n8n header credential, the same secret the dispatcher sends to every `/run/*` hook
  (`sql/zella_dispatcher.sql` "X-Zella-Secret"). `docs/GO_LIVE.md:21` plans to "Point the messaging-profile webhook
  at the Event Gateway with the `X-Zella-Secret` header": Telnyx events would then carry no Telnyx signature check
  and no number-to-business mapping. With the secret, anyone can file a `message.received` "START" or a
  `customer.opted_out` for any business and any number. A forged START undoes a real opt-out (NN-8).
  Proof: `iso_proof_test.ts` "event gateway: any business id in the body is accepted" passes.
- **Rules:** TEN-4, TEN-11, TEN-12, SEC-11, NN-8, ARC-3.
- **Fix:** never take `business_id` from the gateway body; give each provider its own verified receiver (Telnyx
  ed25519 signature, number-to-business mapping, quarantine when unmapped) and drop the GO_LIVE step.

### EDGE-ISO-3 (High): business-email adopts any domain already in Zella Voice's Resend account, with its verified status

- **Location:** `web/supabase/functions/business-email/index.ts:345-360`; `business-email/logic.ts:39-53`;
  `sql/zella_business_email.sql:230-231, 242-258, 340-358`.
- **Evidence:**
  ```ts
  const made = await resend(key, "POST", "/domains", { name: domainName });
  ...
  else if (alreadyAdded(made.status, made.body)) {
    const list = await resend(key, "GET", "/domains");
    const id = list.status === 200 ? findDomain(list.body, domainName) : null;
  ```
  The id found by name is then saved for the caller's business with Resend's status
  (`zella_business_email_domain_saved`: `v_status := case p_provider_status when 'verified' then 'verified' ...`).
  The only guard is `DOMAIN_TAKEN`, which looks at `business_email_senders` rows, not at Resend. A business that
  disconnects or switches to a mailbox has its row cleared at once (`zella_business_email_disconnect` sets
  `domain = null`), while the Resend delete is best effort (`cleanup = "not_removed"`) or queued
  (`zella_business_email_domain_removals_claim`). In that window, or for any domain Zella Voice's Resend account
  holds for another reason, a second business's owner who types an address at that domain gets a **verified**
  sender at once, without proving DNS control, and can send email as the first business's domain.
  Proof: `iso_proof_test.ts` "a domain Resend already holds is adopted by name" passes.
- **Rules:** REQ-COM-ISO-02, TEN-11, NN-1, P3/P4.
- **Fix:** refuse `already exists` unless the domain id is recorded for this same business (or in its own pending
  removal); otherwise answer DOMAIN_TAKEN and raise a platform alert.

### EDGE-ISO-4 (High, live-switch gated): every business's outbound AI calls use one platform Vapi assistant and number

- **Location:** `sql/zella_outbound_calls.sql:15-31` (production body identical: `sql/baseline/05_functions_1.sql:4552`);
  `n8n/src/call-plan.js:36-48`.
- **Evidence:**
  ```sql
  'assistant_id', nullif(trim(public.zella_setting('vapi_assistant_id', '""'::jsonb) #>> '{}'), ''),
  'phone_number_id', nullif(trim(public.zella_setting('vapi_phone_number_id', '""'::jsonb) #>> '{}'), ''));
  ```
  `zella_claim_callback_calls` and `zella_claim_followup_calls` attach this platform config to every business's
  call, and `call-plan.js` dials with `phoneNumberId: c.phone_number_id`. Tool calls during that call are bound by
  `zella_business_for_number(called number, Vapi phone id, fallback)`, where a registered Vapi phone id always wins
  over the worker's `metadata.business_id` (`sql/zella_call_routing_conflict.sql:105-111`). If the platform number
  is registered to any business, Business B's outbound call runs Business A's tools and records; a customer who
  calls the number back reaches whichever business owns it. Today `calls_live` is false, so nothing is dialled.
- **Rules:** COM-11, REQ-VOX-ISO-02, TEN-11, NN-1.
- **Fix:** take the assistant and caller ID from the business's own `business_phone_numbers` row at claim time, and
  refuse the claim (with an alert) when the business has none.

---

## Medium

### EDGE-ISO-5 (Medium): with no registered number, the voice tools trust a business id in call or assistant metadata

- **Location:** `_shared/vapi-brain-tools.js:31-32`; `sql/zella_call_routing_conflict.sql:111`.
- **Evidence:** `const bid = [meta.business_id, asst.business_id].find(...)` (call metadata first), passed as
  `p_fallback`; `zella_business_for_number` returns it whenever neither the number nor the Vapi id is registered
  (web calls, a Vapi number with no row). Whoever can start a Vapi call with metadata (Vapi dashboard, Vapi API key,
  or a Vapi public key if one is ever exposed) chooses the business. Proof: `iso_proof_test.ts` "the business id in
  call/assistant metadata becomes p_business_id" passes. Not tested against Vapi's current API (no live calls).
- **Rules:** TEN-11, REQ-VOX-ISO-01.
- **Fix:** drop `call.metadata` as a source; accept only a server-built assistant whose id maps to the business in the
  database.

### EDGE-ISO-6 (Medium): Meta webhook drops unmapped events silently and picks an arbitrary business when ids repeat

- **Location:** `sql/zella_meta.sql:15-18, 340-345`.
- **Evidence:** `select * into v_conn from public.meta_connections where status <> 'disconnected' and (page_id = en ->> 'id' or instagram_id = en ->> 'id') limit 1;`
  then `if v_conn.id is null then continue; end if;`. Only `page_id` is unique; `instagram_id`, `whatsapp_phone_id`
  and `waba_id` are not. No quarantine row and no alert. (The signature check over raw bytes is correct, line 329.)
- **Rules:** TEN-12, REQ-COM-ISO-01.
- **Fix:** unique indexes on the three ids; count matches; quarantine and alert on 0 or more than 1.

### EDGE-ISO-7 (Medium): inbound email drops unmapped mail and picks one business when "to" names two

- **Location:** `sql/zella_email_inbound.sql:77-82`.
- **Evidence:** `join public.businesses b on b.inbound_email_token = ... where ... limit 1; if v_biz is null then return jsonb_build_object('result', 'no_business');`
  No ordering, no ambiguity check, no quarantine or alert. The `quarantined_events` table that REQ-COM-ISO-01 names
  does not exist in any file under `sql/`.
- **Rules:** TEN-12, REQ-COM-ISO-01.
- **Fix:** refuse and quarantine (with an alert) when the tokens in "to" map to 0 or several businesses.

### EDGE-ISO-8 (Medium): the text and email dispatch boundary accepts the worker's destination and sender

- **Location:** production `zella_log_outbound_sms` (`sql/baseline/05_functions_2.sql`) and `zella_log_outbound_email`
  (`sql/zella_email_sender.sql`); workers `n8n/src/sms-decide.js:23-27`, `email-decide.js`.
- **Evidence:**
  ```sql
  if p_customer_id is not null and not exists (select 1 from public.customers where id = p_customer_id and business_id = p_business_id) then
    raise exception 'TENANT_MISMATCH';
  end if;
  insert into public.sms_messages (..., from_number, to_number, ...) values (..., nullif(p_from, ''), p_to, ...)
  ```
  `p_to` is never compared with the customer's phone or email, and `p_from` is never compared with the business's
  own sender in production. The built but unapplied `sql/zella_texting_sender.sql:205-213` adds the sender check
  only; `p_to` stays unchecked there too, and a refusal is not alerted. The provider call then uses `b.to` / `b.from`
  from the worker item.
- **Rules:** TEN-13, REQ-AUT-ISO-01, REQ-AUT-ISO-02, REQ-COM-ISO-06.
- **Fix:** at the boundary, read the destination and sender from the customer and the business, ignore the worker's,
  and refuse with an alert on any difference.

### EDGE-ISO-9 (Medium): platform admin authorization is decided in the edge function with direct service-key table access

- **Location:** `owner-provision-business/index.ts:3075-3138` and every `adminClient.from(...)` action (for example
  `3146-3180` reads every business, invitation and subscription).
- **Evidence:** `let allowed = action === "me_admin" || ... || role === "zella_owner" || (role === "super_admin" && ...)`
  then `adminClient.from("platform_role_permissions")...`. The permission decision and most reads happen in
  TypeScript with the service key, not in audited `zella_*` admin functions. The JWT is verified (`auth.getUser()`,
  line 3061), so this is not an authentication gap.
- **Rules:** TEN-6, ARC-2, NN-6, SEC-17.
- **Fix:** move each action behind an audited database admin function that checks the platform permission itself.

### EDGE-ISO-10 (Medium): n8n workers carry no verified envelope (no claim token) and finish items by bare id

- **Location:** every n8n claim/finish pair except the platform email, export, purge notice and domain removal
  queues (claim tokens appear only in `zella_platform_emails.sql`, `zella_business_export.sql`,
  `zella_email_purge_notice.sql`, `zella_business_email_pending_domains.sql` and a few email files).
- **Evidence:** `n8n/src/sms-plan.js:4` `finish: { rpc: 'zella_skip_reminder', body: { p_reminder_id: r.reminder_id, ... } }`;
  `call-plan.js:18-21` `zella_record_callback_attempt { p_callback_id: id }`, `zella_release_call { p_id: id }`;
  `zella_prepare_sms` gets business and customer but not the reminder, so the database can't check they are the
  reminder's own. The business does come from the stored claim row (good), but nothing proves the worker still holds
  the claim.
- **Rules:** TEN-13, REQ-AUT-ISO-01, REQ-AUT-ISO-03, ARC-4.
- **Fix:** return `claim_token` from each claim and require it (plus the item id) in prepare, log and finish calls.

---

## Low

| ID | Location | Evidence | Rule | Fix |
|---|---|---|---|---|
| EDGE-ISO-11 | `owner-provision-business`, `record-files`, `owner-onboarding`, `billing-webhook`, `identity-webhook`, `platform-emails`, `provider-deletions`, `website-fetch` | none import `checkLimits` or call `zella_rate_limit` (grep per `index.ts`); `website-lead` and `google-lead` rate-limit only inside the database | SEC-12 | add the shared per-user or per-IP limit after authentication |
| EDGE-ISO-12 | `continue-plan/index.ts:41-66` | token is `{b, c}` HMAC with no expiry and no purpose claim; `ZELLA_LINK_SECRET` also signs calendar and mailbox OAuth states (no confusion today, their fields differ); the cancellation is undone by a direct table update in the edge function (lines 143-154) | SEC-16, ARC-2 | add `exp` and a purpose field, use a separate key, move the change into a database function |
| EDGE-ISO-13 | `website-lead/index.ts:8-13, 55` | `Access-Control-Allow-Origin: origin ?? "*"`, and `p_origin` is checked by the database as an allow list; Origin is caller-written outside browsers | SEC-15 | treat origin as an anti-spam hint only; document that the form key is public |
| EDGE-ISO-14 | `business-export/index.ts:14`, `record-files/index.ts:74,87` | `req.headers.get("authorization") !== \`Bearer ${server}\`` (not constant time; `provider-deletions` uses `same()`) | SEC-11 | use a constant-time compare |
| EDGE-ISO-15 | `billing-api/index.ts:93,176-178,242` | rate-limit key from the unverified decoded `sub`; `zella_billing_checkout_session` is called with the server key and the caller's `business_id` before the owner check (result discarded) | SEC-12, TEN-3 | key the limit after `asOwner`; run the owner check first |
| EDGE-ISO-16 | `reschedule-appointment/index.ts:44-52`; `config.toml` | body `null` makes `body.token` throw outside the try (500); `billing-api` and `platform-emails` have no `config.toml` entry (gateway default differs from the documented `--no-verify-jwt`) | SEC-13, BE-6 | check the body is an object; list both functions in `config.toml` |
| EDGE-ISO-17 | `website-fetch` (server key) | fetches any public `url` the crawler sends; does not check the URL belongs to that business's `website_sources` row | TEN-13 | pass the page id and let the database return the URL |
| EDGE-ISO-18 | `sql/zella_n8n_webhook_auth.sql:33-46` | Resend signature and 5 minute window are checked, but the `svix-id` is not stored, so a capture can be replayed inside 5 minutes (event dedupe limits the effect) | SEC-11 | store `svix-id` receipts like `vapi_request_receipts` |

---

## Entry points

| Entry point | Who calls | Auth method (first action) | verify_jwt | Size limit | Rate limit | Business from | Pass |
|---|---|---|---|---|---|---|---|
| owner-provision-business | platform admins | session `auth.getUser()` + platform role + MFA gate | off | 1 MB | no | body, platform staff only | Partial (EDGE-ISO-9, 11) |
| billing-api | owners | session JWT passed to `zella_owner_*` (database verifies) | not listed (default on) | 4 KB | yes (unverified sub) | body, checked by owner functions; invoice actions from the invoice | Pass with Low (EDGE-ISO-15) |
| billing-webhook | Stripe | Stripe signature over raw bytes, 5 min window, event id dedupe, livemode match | off | 500 KB | no | stored only; bound later by the binding check, quarantine when unbound | Pass (EDGE-ISO-11) |
| billing-worker | pg_cron | `X-Zella-Secret` checked by `zella_billing_worker_check` | off | n/a | no | stored rows | Pass |
| business-email | owners, admins, platform admins, pg_cron | `/auth/v1/user` then database role check; jobs: Vault secret | off | 8 KB | yes | body, checked by `zella_business_email_*` with `p_actor` | **Fail** (EDGE-ISO-3) |
| business-export | pg_cron | server key | off | n/a | no | claimed job with claim token | Pass (EDGE-ISO-14) |
| calendar-connect | owners, admins; Google/Microsoft redirect | `/auth/v1/user` + `zella_calendar_can_manage`; signed 5 min state, nonce used once, same user | off | 16 KB | yes | body, checked; state binds business and user | Pass |
| continue-plan | owner from email | HMAC token | off | 8 KB | yes | token | Pass with Low (EDGE-ISO-12) |
| document-link | email link | 64 hex code, hash checked in database, expiry | off | 2 KB | yes | code | Pass |
| google-lead | Google Ads | per-business key inside payload, hash checked in database | off | 50 KB | in database | key | Pass |
| identity-webhook | Persona (off) | HMAC over raw bytes, 5 min window | off | 256 KB | no | provider reference | Pass |
| owner-onboarding | owners | session JWT to `zella_owner_identity_upload_check` | off | 16 KB | no | body, checked by database | Pass (EDGE-ISO-11) |
| platform-emails | database | `X-Zella-Secret` via `zella_platform_emails_check` | not listed | n/a | no | claimed rows with claim token | Pass (EDGE-ISO-16) |
| provider-deletions | pg_cron | server key, constant time | off | n/a | no | claimed rows | Pass |
| record-files | members; pg_cron | check: user JWT to `zella_finish_record_file`; cleanup: server key | off | 16 KB | no | file row | Pass (EDGE-ISO-11, 14) |
| reschedule-appointment | customer link | 64 hex token checked in database | off | 8 KB | yes (fails closed) | token | Pass (EDGE-ISO-16) |
| staff-invite | owners, admins | session `auth.getUser()` + MFA + role on the invitation's own business | off | 8 KB | yes | invitation row | Pass |
| store-connect | owners, admins | `/auth/v1/user` + `zella_store_can_manage`; database re-checks `p_actor` | off | 16 KB | yes | body, checked twice | Pass |
| voice-rules | Vapi | `zella_vapi_authenticate` (HMAC built; **bearer live**) | off | 256 KB | tool calls only | called number / Vapi id, metadata fallback | **Fail** (EDGE-ISO-1, 5) |
| voice-sample | members, admins | `/auth/v1/user` + admin role or a workspace | off | 4 KB | yes | none (no tenant data) | Pass |
| website-fetch | n8n crawler | server key, constant time | off | 16 KB | no | none | Pass with Low (EDGE-ISO-17) |
| website-lead | public forms | public form key + origin, checked in database | off | 12 KB | in database | form key | Pass with Low (EDGE-ISO-13) |
| n8n `/zella/vapi*` (5 hooks) | Vapi | header secret, then `zella_vapi_authenticate` | n/a | n8n | no | as voice-rules | **Fail** (EDGE-ISO-1) |
| n8n `/zella/events` | database, planned Telnyx | shared header secret only | n/a | 60 KB payload | no | **request body** | **Fail** (EDGE-ISO-2) |
| n8n `/zella/resend`, `/zella/inbound-email` | Resend | URL key + svix signature, 5 min window | n/a | n8n | in database (inbound) | inbound: "to" token | Partial (EDGE-ISO-7, 18) |
| n8n `/zella/meta` GET/POST | Meta | verify token; HMAC over raw bytes in database | n/a | 500 KB | no | page / Instagram / WhatsApp id | Partial (EDGE-ISO-6) |
| n8n `/zella/run/*` (20 hooks) | dispatcher | shared header secret; body `{}` ignored | n/a | n/a | dispatcher back-off | claimed rows | Pass |
| Web app (`web/src`) | browser | publishable key only (`VITE_SUPABASE_PUBLISHABLE_KEY`); no service key; sign-in links need a click (`BusinessAuth.jsx:334` `verifyOtp` on button) | n/a | n/a | n/a | RPC with RLS; business ids sent are checked server side | Pass |

Telnyx: no inbound Telnyx webhook exists yet (`docs/ARCHITECTURE.md` REQ-COM-ISO-07 "No provider webhook calls it
yet"); the only plan routes it through the Event Gateway (EDGE-ISO-2). Google Calendar and Outlook have no webhook
(polling through `zella-calendar-sync`).

---

## Background paths (scope addition)

(1) business from a trusted stored record, never the payload; (2) every record, destination and sender re-checked
against that business; (3) mismatch rejected and alerted.

| ID | Path | Trigger | (1) | (2) | (3) | Notes |
|---|---|---|---|---|---|---|
| JOB-ISO-1 | `zella_dispatch_n8n` | pg_cron every minute + on save | Pass | n/a | n/a | wakes `/run/<name>` with body `{}`; no business sent |
| JOB-ISO-2 | `zella_jobs_every5/15/hourly/daily/weekly` → `zella_run_scheduled_job` (57 functions) | pg_cron | Pass | Not verified | Partial | allow-listed names, no arguments; set-based over stored rows. The 57 bodies were not audited one by one. Failures raise `scheduler_failed` |
| JOB-ISO-3 | other pg_cron jobs (`zella_billing_reconcile`, `zella_cancellations_due`, `zella_usage_thresholds`, `zella_spam_hourly`, `zella_location_*`, `zella_ownership_transfer_complete_due`, `zella_emergency_ack_check`, `zella_email_*_sweep`, `zella_provisioning_retry`, `zella_ai_rollouts_tick`, `zella_call_samples_build`, `zella_extra_line_expire_due`, `zella_number_orders_remind`, `zella_platform_emails`, `zella_business_email_pending_domains`) | pg_cron | Pass | Not verified | Not verified | no payload; bodies not audited individually |
| JOB-ISO-4 | n8n SMS Sender, Follow-up Texts | claim reminders / follow-ups | Pass | **Fail** | **Fail** | `to`/`from` taken from the worker item at the boundary; no claim token (EDGE-ISO-8, 10) |
| JOB-ISO-5 | n8n Email Sender, Follow-up Emails | claim | Pass | **Fail** | **Fail** | same as JOB-ISO-4; mailbox key is looked up from the stored message (`zella_business_email_mailbox_credentials(p_message_id)`), which passes |
| JOB-ISO-6 | n8n Owner Emails | `zella_claim_owner_emails` | Pass | Partial | Partial | recipient from claim; logged via `zella_log_outbound_email` with worker values |
| JOB-ISO-7 | n8n Staff Texts | `zella_claim_staff_sms` | Pass | Pass | Partial | destination and platform sender chosen by the claim; finish by bare id |
| JOB-ISO-8 | n8n Outbound Calls | `zella_claim_callback_calls`, `zella_claim_followup_calls` | Pass | **Fail** | **Fail** | platform-wide assistant and caller ID for every business (EDGE-ISO-4); no dispatch boundary after the claim; finish by bare id |
| JOB-ISO-9 | n8n Event Router | `zella_claim_events` | **Fail** | Partial | Partial | event rows hold a body-supplied business from the gateway (EDGE-ISO-2); unhandled events dead-lettered |
| JOB-ISO-10 | n8n Event Gateway | webhook | **Fail** | **Fail** | **Fail** | EDGE-ISO-2 |
| JOB-ISO-11 | n8n Meta Leads, Meta Sender, Meta Health | claims | Pass | Partial | Partial | page and token from stored connection; no claim token |
| JOB-ISO-12 | n8n Calendar Sync | `zella_claim_calendar_sync`, `zella_claim_calendar_pulls` | Pass | Partial | Partial | connection from claim; no claim token |
| JOB-ISO-13 | n8n Knowledge, Call Intelligence, Spam Response, Review Replies | claims | Pass | Partial | Partial | stored rows; no claim token |
| JOB-ISO-14 | n8n Call Reconciliation | `zella_calls_to_reconcile` | Pass | Partial | Partial | call id from stored row; Vapi answer applied by provider call id |
| JOB-ISO-15 | n8n Website Crawler + `website-fetch` | `zella_website_claim` | Pass | Partial | Partial | URL passed by the worker to `website-fetch` is not tied to the source (EDGE-ISO-17) |
| JOB-ISO-16 | n8n Connection Tests, Admin Alerts, Failure Alert | claims / error trigger | Pass | n/a | Pass | platform scope, no business data sent out |
| JOB-ISO-17 | n8n Call Results, Voice Rules, Brain/Assistant Tools, Appointment Booking | Vapi webhooks | Pass (mapping) | Pass | Partial | business from number mapping in the database; conflict → null + `call_routing_conflict` alert; metadata fallback (EDGE-ISO-5); auth EDGE-ISO-1 |
| JOB-ISO-18 | n8n Email Events, Inbound Email | Resend webhooks | Pass | Partial | **Fail** | unmapped or ambiguous mail dropped without alert (EDGE-ISO-7) |
| JOB-ISO-19 | billing-worker (edge, every minute) | pg_cron + Vault secret | Pass | Pass | Pass | outbox and events from stored rows; unbound Stripe events go to `billing_quarantine` |
| JOB-ISO-20 | platform-emails (edge) | database wake + secret | Pass | Pass | Partial | claim token on finish |
| JOB-ISO-21 | business-export (edge) | pg_cron + server key | Pass | Pass | Partial | claim token on every step |
| JOB-ISO-22 | provider-deletions (edge) | pg_cron + server key | Pass | Pass | Partial | Vapi call id from stored row; no claim token |
| JOB-ISO-23 | business-email `domain_removals` (edge) | pg_cron + Vault secret | Pass | Pass | Partial | claim token on each removal |
| JOB-ISO-24 | record-files `cleanup`, `documents_cleanup` (edge) | pg_cron + server key | Pass | Pass | Partial | paths from database; documents filtered to `<uuid>/<kind>/<file>` |
| JOB-ISO-25 | Triggers that create work (reminders, follow-ups, events, notifications) | row triggers | Pass | Not verified | Not verified | business from the NEW row by construction; trigger bodies not audited one by one |

"Not verified" means the path was not read to that depth in this audit; it is not a pass.

---

## Open pull requests

Checked all open PRs with `gh api repos/.../pulls` and each PR's files. **No open PR fixes any finding above.**
Related only: #256 and #209 (inbound email sender parsing, not the business mapping in EDGE-ISO-7); #263 (phone
routing identifiers never change in place, adjacent to EDGE-ISO-4 and 5).

## Not done

- No live request to any provider, n8n or Supabase; Vapi behaviour for call metadata (EDGE-ISO-5) is from code only.
- The database functions behind the 57 scheduled jobs and the work-creating triggers were not audited one by one.
- No isolated Postgres run for the SQL findings; they are proven by quoting the function bodies.
