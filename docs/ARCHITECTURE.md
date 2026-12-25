# Zella Voice: complete target architecture

**What this document is:** the complete required design of the Zella Voice SaaS platform, written by the principal
architect from first principles. It states what Zella Voice must be, not what exists.
It is the blueprint every change to the web app, database, workflows and voice system is measured against.

**How to use it:**
- Every requirement has an ID (`REQ-…`). Changes, pull requests and tests cite the IDs they implement.
- `ZELLA_VOICE_RULES.md` holds the binding rules this design obeys (`TEN-…`, `SEC-…`, …).
- Values that are business, legal or product choices are **never invented here**. They appear as **[DECISION D-n]** and
  are listed in §23. Until a decision is made, the setting exists but has no default, and the feature stays off.

**Brand:** the product and company are always written in full: **Zella Voice**.

**Decisions applied:** the owner's product decisions of 9 Nov 2026 are written into every section below and listed in
§23 (decided vs. still open). **Launch market: United States only**; the design stays multi-country ready.

**Owner decisions log:** `docs/DECISIONS.md` is the single source for every owner decision (D-1 onward); §23 and
the sections below apply them.

---

## Contents

| Part | Sections |
|---|---|
| A. Foundations | [1 Product](#1-product) · [2 Actors and roles](#2-actors-and-roles) · [3 Principles](#3-principles) · [4 System context and containers](#4-system-context-and-containers) · [5 Responsibility boundaries](#5-responsibility-boundaries) |
| B. Core platform | [6 Multi-tenant isolation](#6-multi-tenant-isolation-architecture) · [7 Domain model](#7-domain-model) · [8 Automation engine](#8-automation-engine) · [9 Communication core](#9-communication-core) |
| C. Journeys | [10 SaaS lifecycle](#10-saas-lifecycle) · [11 Inbound calls and the AI receptionist](#11-inbound-calls-and-the-ai-receptionist) · [12 Missed calls](#12-missed-calls) · [13 Leads and outgoing lead calls](#13-leads-and-outgoing-lead-calls) · [14 SMS and email](#14-sms-and-email) · [15 Appointments, check-in and waitlist](#15-appointments-check-in-and-waitlist) · [16 Knowledge](#16-knowledge) · [17 Billing, plans and usage](#17-billing-plans-and-usage) |
| D. Applications | [18 Web application](#18-web-application) (public pages, CRM, admin, Create Business) |
| E. Operations | [19 Integrations](#19-integrations) · [20 Security and privacy](#20-security-and-privacy) · [21 Reliability, observability, delivery](#21-reliability-observability-delivery) · [22 Industry-driven platform](#22-industry-driven-platform) · [23 Decisions](#23-decisions) · [24 Safe build sequence](#24-safe-build-sequence) · [25 Still needed](#25-what-is-still-needed-from-the-owner-or-counsel) |
| F. Specifications | [26 Locations](#26-locations-multi-location-businesses) · [27 Roles](#27-role-and-permission-matrix-business-roles) · [28 Notifications](#28-notification-matrix) · [29 Data schema](#29-data-schema) · [30 Functions and endpoints](#30-function-and-endpoint-catalogue) · [31 Events](#31-event-catalogue) · [32 Metrics](#32-metric-dictionary) · [33 Templates](#33-default-templates-and-scripts) · [34 Consent](#34-consent-capture-proposed-for-counsel-review) · [35 Import](#35-data-import) · [36 API](#36-public-api-and-outgoing-webhooks) · [37 Runbooks](#37-runbooks) · [38 Errors](#38-error-and-status-catalogue) · [39 Legal](#39-legal-documents-and-sub-processors) · [40 Mobile and staff calling](#40-owner-mobile-experience-and-staff-calling) |

---

# Part A: Foundations

## 1. Product

Zella Voice answers the phone for small businesses so no customer is missed. It is three products on one platform:

| Product | Who uses it | What it does |
|---|---|---|
| **AI receptionist** | callers, customers | Answers every call; answers questions from the business's approved knowledge; books, moves and cancels appointments; takes messages; transfers to a person; calls leads and missed callers back when the business allows it |
| **Business CRM** | business owners and teams | One place for customers, leads, calls, messages, appointments, follow-ups, industry records, reports and settings |
| **Platform admin** | Zella Voice staff | Creating and supporting businesses, numbers, plans, monitoring, security, abuse and audit |

A fourth, internal product supports the business itself:

| Product | Who uses it | What it does |
|---|---|---|
| **Zella Voice growth** | Zella Voice sales and marketing | Public website, Zella Voice's own sales leads, demos and signups. **Fully separate from every business's data.** |

### 1.1 Promises that drive every requirement

| ID | To the business | To their customers |
|---|---|---|
| P1 | Every call is answered | You reach someone who helps |
| P2 | Only true things are said about your business | Correct answers, or an honest "I'll have them call you" |
| P3 | Your data is yours alone | Your details stay private |
| P4 | No spam, no wrong or badly timed messages | You hear from the business only when it is useful and wanted |
| P5 | You stay in control | You can always stop messages and reach a person |
| P6 | It works, and you hear first when it doesn't | Your booking is real |

### 1.2 Glossary

| Term | Meaning |
|---|---|
| Business | a tenant: one customer of Zella Voice |
| Member | a person's membership in a business, with a role |
| Customer | a person a business serves (caller, client, patient, guest). A **lead** is a customer not yet converted |
| Interaction | any call, message, email, booking or note on a customer's timeline |
| Work item | a durable row that represents something to do later (reminder, follow-up, callback, attempt) |
| Live switch | a setting that lets a channel act in the real world; off = dry run |
| Capability | a kind of operation a business offers (bookings, check-in, waitlist, orders, money, dispatch, classes, tables) |
| Module | an area of the CRM, enabled per industry and per business |
| Record type | a configurable industry object (pet, vehicle, matter, policy, job …) |

---

## 2. Actors and roles

```mermaid
flowchart LR
  subgraph Platform["Zella Voice (platform)"]
    ZO[Zella Voice owner]
    ZA[Platform admins<br/>operations · billing · support ·<br/>security · read-only · sales]
  end
  subgraph Tenant["One business (tenant)"]
    O[Owner] --> AD[Admin] --> M[Manager] --> S[Staff] --> V[Viewer]
  end
  subgraph Outside["Outside"]
    CU[Customers and callers]
    PR[Providers<br/>voice · SMS · email · calendar ·<br/>leads · payments · AI]
    PS[Prospects of Zella Voice]
  end
  ZA -. audited admin functions .-> Tenant
  CU --> Tenant
  PS --> Platform
```

**REQ-ROLE-01: business roles** (ordered; each includes the ones below it, except where stated):

| Role | Can | Cannot |
|---|---|---|
| Owner | everything in the business, including billing, ownership transfer, deletion, data export | — |
| Admin | settings, team (not owners or other admins unless the owner allows), automations, integrations, receptionist | billing, ownership, deletion |
| Manager | daily operations, money records, approvals, transcripts (unless the industry forbids), reports | settings, team, integrations |
| Staff | assigned and team work: calls, callbacks, bookings, messages, records | money settings, other staff's private data, transcripts unless the owner allows |
| Viewer | read only; no amounts; no transcripts | any write |

A Zella Voice admin with `businesses.manage` can change a member's role between admin, manager, staff and viewer from
the admin business page, with a reason and only from the role the page showed, audited (`member.role_changed`); an owner
is never made or changed there (D-115, owner, 5 Dec 2026: that waits for ownership transfer, G4). Built, not applied:
`sql/zella_admin_member_role.sql` (#169 rebuild R7). Raising a role (viewer < staff < manager < admin, `TEN-9`) is a
sensitive action (`SEC-18`): the pop-up asks for a second confirmation (a check box) and the edge action
`member_set_role` refuses a raise without `raiseChecked: true`, before the database. The one role list with each role's
line is `web/src/copy/labels.js` `MEMBER_ROLES` (the business role is called "Viewer" in both apps), shown by
`web/src/business/RolePicker.jsx`. Owner answers of 5 Dec 2026 on #697: L1, every role change made here sends each active business owner one in-app notification (as D-151 for invitations; kind `member_role_changed_by_zella_voice`, no name or email address, UX-24); L2, from here a member is made at most a Manager: only the business owner makes someone an Admin (REQ-LC-06; replaces D-115 for this path; `ADMIN_OWNER_ONLY`, refused by the edge and the database), and an existing Admin is not moved down from here either: only the business owner changes an Admin's role (D-173); the Admin's row says "Set by the owner". A member who isn't active with an open invitation to the business can't be changed until the invitation is closed (`OPEN_INVITATION`: accepting it would bring back the invitation's role).

A Zella Voice admin with `businesses.manage` can also invite a staff member (manager, staff or viewer; never an owner,
and never an admin, since only the business owner makes someone an Admin, D-173) from the admin business page, send a staff invitation again or cancel it, each with a reason, under the business
app's limits (14 days, one open invitation per email held by the unique index `business_invitations_one_open_staff`,
the shared 20 an hour and 60 a day counters, the plan's seats, checked again when a failed or expired invitation is
sent again). Someone already an owner or Admin of the business, whatever their status, is never invited there, and the
finalizer and acceptance check it again (D-115, D-173). Send again is one staff-invite request whose reopening runs in
`zella_admin_staff_invite_resend` right before the email, so a switch turned off before it changes nothing (D-199 and
D-187 on the admin path). The first send counts its email limits in one server step,
`zella_admin_staff_invite_send_step`, which also reads the switch under its lock and the payment stop again, all or
nothing (CodeAnt on #705). The email goes only through the invitation emails
switch (D-113, D-145). Every active owner of the business is told in the app, one notification each with no name or
email; it says "Open Team access to see who." and doesn't repeat the reason, which is kept in the audit row
(D-151). When that person accepts, "joined your team" goes to each active owner too, never to the Zella Voice admin,
even one who is also on the team: the invitation's `staff_invited` audit row (by `platform_admin`) says where it came
from (the business app's invitations still tell the member who invited;
`sql/zella_staff_joined_owners.sql`). Built, not applied: `sql/zella_admin_staff_invite.sql`,
`sql/zella_admin_staff_invite_manage.sql`, `sql/zella_staff_joined_owners.sql` (#169 rebuild R8).

**REQ-ROLE-02: platform roles** use named permissions, never one all-powerful role in daily use:
- `businesses.view` / `businesses.manage`
- `telephony.manage`
- `comms.manage`
- `ai.configure`
- `integrations.manage`
- `billing.view` / `billing.manage`
- `plans.manage`
- `support.manage`
- `security.view` / `security.manage`
- `audit.view`
- `analytics.view`
- `growth.manage` (Zella Voice's own sales pipeline; **later**, with REQ-ADM-18: the permission doesn't exist yet)

The Zella Voice owner has all permissions and is the only one who manages platform admins.

---

## 3. Principles

| ID | Principle | Consequence |
|---|---|---|
| PRN-1 | **The database is the rules engine** | Permissions, tenant isolation, eligibility, consent, timing, retries and policies are enforced in Postgres functions and row security. Apps and workers ask; they never decide. |
| PRN-2 | **Adapters are thin** | Edge functions authenticate, validate, call one rule and translate the answer. Workers claim, call one provider and report. |
| PRN-3 | **Every external action is at-least-once, made safe** | Idempotency keys, dedupe, an `unknown` outcome state, reconciliation before retry. Exactly-once is never claimed for provider actions. |
| PRN-4 | **Events create durable work** | An event writes a work item with a due time; schedules only wake workers and run reconciliation and health checks. |
| PRN-5 | **Configuration over code** | Industries, capabilities, policies, templates and terminology are data. No per-industry code branches. |
| PRN-6 | **Off by default, dry run when off** | Every channel and AI feature has a live switch; off records exactly what would have happened. |
| PRN-7 | **Honest state everywhere** | Separate statuses for lead, attempt, conversation, task and appointment. "Delivered" only with proof. Nothing silently dropped. |
| PRN-8 | **The AI is constrained, not trusted** | Facts only from tools and approved knowledge; actions only through server-checked tools; uncertainty leads to a message, callback or person. |
| PRN-9 | **Privacy by default** | Collect the minimum; classify; mask in logs; retention per class; sensitive industries stricter. |
| PRN-10 | **Every change is reversible** | Migrations with rollbacks; feature switches; kill switches per channel and per business. |

---

## 4. System context and containers

```mermaid
flowchart TB
  subgraph Users
    pros([Prospects])
    own([Business teams])
    cust([Customers / callers])
    zv([Zella Voice staff])
  end
  subgraph Web["Web (Cloudflare Pages)"]
    site[Public website<br/>zellavoice.com]
    app[Web app<br/>app. · admin. · public links]
  end
  subgraph Core["Supabase"]
    auth[Auth<br/>passwords · links · MFA]
    edge[Edge functions<br/>adapters]
    pg[(Postgres<br/>rules engine · RLS)]
    cron[[Scheduler]]
    vault[(Vault)]
    files[(Storage)]
  end
  subgraph Workers["Workflow workers (n8n)"]
    wk[Claim → act → report]
  end
  subgraph Providers
    voice[Voice + telephony<br/>Vapi + carrier numbers]
    sms[SMS provider]
    mail[Email provider]
    cal[Calendars<br/>Google · Microsoft]
    leads[Lead sources<br/>Google Ads · Meta · forms]
    pay[Payment provider]
    llm[AI model provider]
    obs[Monitoring<br/>uptime · logs · pager]
  end
  pros --> site --> edge
  own & zv --> app --> auth
  app --> pg
  app --> edge
  cust --> voice --> edge
  cust --> sms --> edge
  cust --> mail --> edge
  cust --> app
  edge --> pg
  cron --> pg
  pg -- wake when due --> wk
  wk --> pg
  wk --> voice & sms & mail & cal & llm
  leads --> edge
  pay --> edge
  pg --- vault
  edge --- files
  edge & wk & pg -.-> obs
```

**Containers:**

| Container | Technology | Responsibility |
|---|---|---|
| Public website | static site + form endpoint | marketing, demo requests, signup entry |
| Web app | React (single bundle, three surfaces; code-split by surface) | CRM, admin, customer self-service pages |
| Auth | Supabase Auth | identity, sessions, MFA, invitations, recovery |
| Rules engine | Postgres functions + RLS | all business rules, queues, audit |
| Edge functions | Deno | provider webhooks, voice endpoint, OAuth, provisioning, signed links |
| Scheduler | pg_cron | wake workers, reconciliation, health, timers |
| Workers | n8n (replaceable by edge workers) | provider calls for queued work |
| Storage | Supabase Storage | files, brand assets, recordings (if stored) |
| Vault | Supabase Vault | provider secrets, signing keys |
| Monitoring | external uptime check, log drain, pager | alerting outside the platform it watches |

---

## 5. Responsibility boundaries

| Concern | Owner layer | Never in |
|---|---|---|
| Who may do what | Postgres (role checks + RLS) | UI, workers |
| Which business a request belongs to | derived in the adapter from session, verified number, signed token or signature, then checked in Postgres | request body, AI arguments |
| Whether a message or call may happen now | Postgres (contact policy engine, §9.3) | workers, UI |
| When work is due, retries, back-off | Postgres work items | workers |
| Talking to providers | workers and edge adapters | Postgres (except waking workers) |
| Mapping provider results to outcomes | one shared adapter module per provider, used by every caller | duplicated per workflow |
| Display, wording, honest states | web app | business rules |
| Booking authority | Zella Voice database | external calendars (mirror and busy-time source only) |
| Payments and card data | payment provider | Zella Voice (never stores cards) |
| Alerting | external monitoring | only inside the system being watched |

---

# Part B: Core platform

## 6. Multi-tenant isolation architecture

**One Zella Voice platform. Many independent businesses. Shared infrastructure. Strict database-enforced isolation.**

Zella Voice is a shared, multi-tenant SaaS platform. Every business gets an independent workspace with its own:
- configuration;
- communication environment;
- AI receptionist;
- operational data boundary.

Business A, Business B and Business C share the Zella Voice application and infrastructure, and operate as three
independent businesses.

### 6.1 Non-negotiable principles

| ID | Principle |
|---|---|
| ISO-01 | One shared Zella Voice application codebase and platform |
| ISO-02 | One shared Supabase Postgres infrastructure |
| ISO-03 | Tenant isolation **enforced by the database**: row security, ownership checks, constraints |
| ISO-04 | Independent business configuration and operations |
| ISO-05 | No cross-business data access |
| ISO-06 | No cross-business booking conflicts (conflicts are scoped to one business and one resource) |
| ISO-07 | No shared AI context or communication history |
| ISO-08 | Every tenant-owned record belongs to exactly one verified business |
| ISO-09 | Platform administration is separate from business administration |
| ISO-10 | Privileged access and sensitive operations are audited |

### 6.2 High-level tenant architecture

```mermaid
flowchart TB
  Z["Zella Voice: shared platform"]
  Z --> AUTH["Authentication and authorization"]
  Z --> API["Secure backend and edge functions"]
  API --> DB[("Shared Postgres database")]
  DB --> RLS["Row security + tenant ownership + constraints"]
  RLS --> A
  RLS --> B
  RLS --> C
  subgraph A["Business A: independent workspace"]
    A1["CRM and customers"]
    A2["Calls, SMS, email"]
    A3["Appointments and calendar"]
    A4["Scripts and templates"]
    A5["Knowledge and AI agents"]
    A6["Vapi assistant A"]
    A7["Automations"]
  end
  subgraph B["Business B: independent workspace"]
    B1["CRM and customers"]
    B2["Calls, SMS, email"]
    B3["Appointments and calendar"]
    B4["Scripts and templates"]
    B5["Knowledge and AI agents"]
    B6["Vapi assistant B"]
    B7["Automations"]
  end
  subgraph C["Business C: independent workspace"]
    C1["CRM and customers"]
    C2["Calls, SMS, email"]
    C3["Appointments and calendar"]
    C4["Scripts and templates"]
    C5["Knowledge and AI agents"]
    C6["Vapi assistant C"]
    C7["Automations"]
  end
```

Each workspace uses the same Zella Voice features; its data and configuration belong to that business alone.

### 6.3 Who may act: identity and authorization

```mermaid
flowchart TD
  r(["Request touches business data"]) --> k{"Who is acting?"}
  k -- "signed in person" --> m{"Active member of the business<br/>that owns the row (from the session)?"}
  m -- no --> x["Refused"]
  m -- yes --> role{"Role allows it?"}
  role -- no --> x
  role -- yes --> ok(["Allowed; row security<br/>still checks the result"])
  k -- "inbound call" --> c["Verified called number or<br/>Vapi assistant or phone number ID"]
  k -- "provider webhook" --> w["Signature over raw bytes,<br/>timestamp and replay check"] -.-> pid["Verified provider identifier<br/>(required: the event gateway and the<br/>text keyword handler don't bind it yet, F-07)"]
  k -- "customer link" --> t["Signed token: one business,<br/>one record, one action"]
  k -. "background worker" .-> e["Work envelope re-verified by the database (6.9):<br/>reminders and follow-up texts,<br/>built, not applied; other queues<br/>complete by item ID (F-06)"]
  k -- "Zella Voice staff" --> p["Platform permission and MFA,<br/>through an audited admin function"]
  t & e --> one["Bound to exactly one business;<br/>never a member's role"]
  c & pid --> mq{"Mapped to exactly one business?"}
  mq -- yes --> one
  one --> n{"Action inside that<br/>context's narrow scope?"}
  n -- no --> x
  n -- yes --> ok
  p --> au["Audit record"] --> ok
  mq -. "no: unmapped or ambiguous" .-> q["Required: quarantined and alerted (TEN-12).<br/>Today there is no quarantine: unmapped email is dropped<br/>and unknown numbers are refused (F-11); the call<br/>conflict fix is built, not applied (F-08)"]
  k -. "public API caller: not planned (23.1a)" .-> api["Hashed per business key<br/>and its scopes (36)"]
```

Dashed parts are not live today: the public API is not planned; the worker envelope, provider-identifier binding for events and texts, and quarantine are built but not applied or still open (findings F-06, F-07, F-08 and F-11 in `docs/archive/TENANT_ISOLATION_AUDIT.md`; since 22 Dec 2026 F-06 and F-08 are applied, F-07 and F-11 built). The rule stays: a business ID sent by a browser, a request body or an AI tool argument must never pick the business (`TEN-4`).

Every access is checked **in the database**, against the business that owns the data:
1. the authenticated identity;
2. for signed-in users, an **active** membership in that business and the role's permissions;
3. for actors who are not members (inbound calls, customer links, provider webhooks, background workers), the
   narrow, server-only check of their context below, which is bound to one business and never grants a member's role;
4. for platform staff, a named platform permission through an audited admin function.

| Context | How the business is established | How the actor is established |
|---|---|---|
| Web app user | from the row being touched (never from a business ID the browser sends) | Supabase session + `business_members` (active) + role |
| Inbound call | verified **called number** or **Vapi assistant / phone-number ID** → business mapping | caller number = weak customer identity (REQ-ID-01) |
| Provider webhook (SMS, email, leads, payments) | verified provider identifier (number, inbound address, lead-form key, connection) → business mapping | signature over raw bytes + timestamp + replay protection |
| Customer link | signed token bound to one business and one record | token |
| Background worker | business ID carried in a **signed work envelope** (§6.9), re-verified by the database | service credential, server-only functions |
| Public API caller (§36) | the business bound to the API key | hashed per-business key + its scopes (REQ-API-01); never a member's role |
| Platform staff | — | platform permission + MFA + audited admin function |

- **REQ-ID-01** Changing or cancelling a booking, or hearing appointment details by phone, needs more than caller ID
  [D-18, decided 18 Nov 2026]: hearing details needs the name on the booking and its date from the number it was made
  with; cancelling or moving needs the booking's confirmation code; three failed checks per call, then only a message;
  a caller's new email or phone for a customer on file waits for the team (`sql/zella_caller_verification.sql`).
  Details said by a caller not recognized by caller ID only create a new lead: when they match an existing customer
  that customer is not changed, annotated or linked to the call, and the assistant offers to take a message
  (`sql/zella_caller_lead_match_guard.sql`, built, not applied).
- **REQ-ISO-01** Removing a member, suspending a business or changing a role takes effect on the **next request**:
  sessions are re-checked against membership on every call, and open work items re-check business status at claim
  time.

### 6.4 Database-level isolation

```mermaid
flowchart TB
  req(["RPC from the app,<br/>an edge function or a worker"]) --> fn
  read(["Direct read from the app<br/>(no function involved)"]) --> rls
  subgraph DB["Postgres: the rules engine and the data"]
    fn["SECURITY DEFINER function:<br/>pinned search_path, first statement<br/>authorizes the caller against the row's business<br/>(it runs as the owner, so row security<br/>does not do this check for it)"]
    rls["Row security on every table:<br/>membership policy on tenant tables,<br/>two step sign in policy zella_mfa_required<br/>(all but 31 tables; that fix is built, not applied)"]
    fk["Composite foreign keys (business_id, id)<br/>required on every link (TEN-5); every tenant<br/>link gets one in zella_same_business_links.sql"]
    trg["Guard triggers as a backstop:<br/>refuse with a stable code,<br/>for example TENANT_MISMATCH"]
    tbl[("Tenant owned tables:<br/>business_id NOT NULL,<br/>unique rules include business_id")]
    plat[("Platform owned tables:<br/>no business_id, platform writes only")]
    mix[("Mixed tables:<br/>scope column with a check constraint")]
  end
  fn -- "after its own check" --> tbl
  rls --> tbl
  rls --> plat
  rls --> mix
  fn -.-> fk -.-> tbl
  fn --> trg --> tbl
  first["First audit fix (F-01): callbacks (business_id, call_id)<br/>to calls (business_id, id) and zz_tenant_call_link<br/>(built, not applied)"] -.- fk
  trg -.-> log["Shared refusal log tenant_mismatches<br/>(built, not applied; today a refusal<br/>rolls back and nothing is kept, F-13)"]
```

The table below lists each requirement and how it is checked. Composite keys are required but not yet the rule in practice: the tenant isolation audit (`docs/archive/TENANT_ISOLATION_AUDIT.md`, F-10) found most tenant links use a single column key, and only a few have the composite key; the first audit fix (F-01, callbacks to calls) is built, not applied. Three uuid[] link columns still accept another business's IDs (F-10): `table_combinations.table_ids`, `recurring_plans.resource_ids`, and `appointments.table_ids` when the business is not in table mode; `appointments.resource_ids` and `appointments.crew_staff_ids` refuse them (`zella_resource_guard`).

**Ownership model.** Every table is exactly one of:

| Scope | Rule | Examples |
|---|---|---|
| **Tenant-owned** | `business_id NOT NULL`, references `businesses` | customers, appointments, calls, conversations, conversation messages, SMS, email, AI agents and configs, knowledge, automations and runs, integrations, notifications, support tickets, usage records |
| **Platform-owned** | no `business_id`; readable by members only where needed; writable only by platform functions | industries, presets, plans, platform settings |
| **Mixed** (platform default + business override) | explicit `scope` column (`platform`, `industry`, `business`) with a check constraint: `scope = 'business'` ⇔ `business_id IS NOT NULL`. `message_templates` has no `scope` column: `business_id` alone is a business's row, `industry_id` alone an industry's, neither the platform's, and the check `message_templates_one_scope` refuses both together (audit R4-2, built, not applied: `sql/zella_template_scope.sql`) | message templates, spam rules, automation presets |

**Database security requirements:**

| ID | Requirement | How |
|---|---|---|
| REQ-DB-ISO-01 | Row security enabled **and verified** on every table | CI test: fail if any table lacks RLS or a tenant table lacks a membership policy |
| REQ-DB-ISO-02 | Server-side tenant authorization in every function | the first statement authorizes the caller against the **row's** business: membership and role for signed-in users; for actors who are not members, the narrow check of their context in §6.3 (verified number, signed token, verified signature, verified envelope) |
| REQ-DB-ISO-03 | **Composite foreign keys** for tenant relationships | e.g. `appointments (business_id, customer_id) → customers (business_id, id)`; every tenant table has `unique (business_id, id)` so children can reference it. First one built: `callbacks (business_id, call_id) → calls (business_id, id)`, on delete clearing only `call_id`, with `calls_business_id_id_key` and the `zz_tenant_call_link` trigger refusing another business's call with `TENANT_MISMATCH` (`sql/zella_callback_call_tenant_fk.sql`, built, not applied; finding F-01; its version check also takes #725's `zella_create_callback`, which production has, owner decision D-258) |
| REQ-DB-ISO-04 | **Tenant-scoped unique constraints** | e.g. `unique (business_id, phone_e164)` for customers; `unique (business_id, vin)`; never global uniqueness on business data. One documented exception (audit R4-3, 23 Dec 2026): `calls.external_call_id` is unique across all businesses. It is the voice provider's own id for one call, made by the provider and the same for one provider account, not business data; webhooks, call results, costs, transfers and the assistant's tools find the one call, and so its business, by it (`TEN-12`), and three functions write with `on conflict (external_call_id)`. Making it unique per business would let one provider id name two businesses' calls |
| REQ-DB-ISO-05 | Child tables carry their own `business_id` | conversation messages, agent configs, report runs, reminder logs: denormalised, kept consistent by composite FKs |
| REQ-DB-ISO-06 | Tenant-aware **storage** policies | object paths start with the business **UUID**; policies check membership against that UUID; files are served through short-lived server-signed URLs |
| REQ-DB-ISO-07 | Tenant-aware **Realtime** | if Realtime is used, only through RLS-filtered `postgres_changes`, or private channels named per business with membership-checked authorization; never public broadcast of tenant data |
| REQ-DB-ISO-08 | Service-role operations are secured | service credential only server-side; server functions take the business from the verified envelope and re-check record ownership; no "act on any ID" functions |
| REQ-DB-ISO-09 | Privileged operations audited | audit row: actor, business, action, before and after, with sensitive personal data and secrets redacted (field name and "changed" only) |
| REQ-DB-ISO-10 | Records referencing another business's resources are **rejected** | composite FKs (preferred), with a trigger guard as a backstop |
| REQ-DB-ISO-11 | Frontend filters are never a security boundary | every list and RPC returns only what RLS and functions allow |

### 6.5 CRM independence

| CRM feature | Business A | Business B |
|---|---|---|
| Customer records, notes, tags, status | independent | independent |
| Lead pipeline and stages | independent | independent |
| Appointments | independent | independent |
| Staff and assignments | independent | independent |
| Tasks | independent | independent |
| Custom fields and record types | independent | independent |
| Reports | independent | independent |
| Communication history | independent | independent |

- **REQ-CRM-ISO-01** The same person can be a customer of Business A and Business B as **two separate records**.
  Updating A's record (for example the phone number) never changes B's.
- **REQ-CRM-ISO-02** A custom field or record type created by A never appears in B. Industry defaults are copied
  into a business as its own rows (or read as platform templates); business changes never write back to the template.
- **REQ-CRM-ISO-03** Duplicate detection, merging and search run **inside one business only**.
- **REQ-CRM-ISO-04** The CRM's long lists are searched, filtered, sorted, counted and paged **by the database**,
  inside one business, never by loading rows into the browser (SCL-1). Leads use `zella_leads_page_sorted` (sort by
  name, date added, last contacted or next follow up, either way) and Clients use `zella_clients_page` (search by name,
  company, email or phone typed any way; source filter; sort by name, date added or last contacted), both in
  `sql/zella_crm_sorted_pages.sql`; inbox, records and calls use the Batch 3 functions (`sql/zella_batch3_pagination.sql`).
  All are security invoker (row security applies as it does to the screens), refuse a business the caller isn't a
  member of, and page by keyset cursor: (value missing, value, id), missing values last whichever the direction, so
  while nothing changes a row never repeats or is skipped. A row whose sort value changes while someone is between
  pages (last contacted, next follow up) moves in the order for that pass; the default order (date added) never moves. `zella_leads_page` stays until the web app no longer calls it (expand, then contract).

### 6.6 Communication isolation: calls, SMS, email

```mermaid
flowchart TD
  IN["Incoming call, SMS or email"] --> ID["Identify the provider event<br/>and its business mapping"]
  ID --> VER{"Mapping verified<br/>and unambiguous?"}
  VER -- no --> Q["Reject or quarantine<br/>alert platform ops"]
  VER -- yes --> CTX["Load only that business's context"]
  CTX --> CRM["Its CRM"]
  CTX --> AI["Its AI configuration"]
  CTX --> HIS["Its communication history"]
  AI --> RES["Generate response"]
  RES --> OUT["Send through that business's<br/>authorized sender"]
```

Every business has independent:
- call history, recordings and transcripts;
- SMS and email conversations;
- email signatures;
- call scripts and message templates;
- AI-generated responses;
- callbacks and missed-call records;
- spam classifications and allow/block lists;
- communication preferences;
- consent and opt-out records.

| ID | Requirement |
|---|---|
| REQ-COM-ISO-01 | A provider event that maps to no business, or to more than one, is **quarantined** (`quarantined_events`) and alerted. It is never guessed. Built, not applied (22 Dec 2026): `sql/zella_quarantined_events.sql`. |
| REQ-COM-ISO-02 | Outbound messages are sent only from the sender identities (numbers, email domains or addresses) registered to that business. Each send re-checks that the customer, destination and sender belong to the same business. Destination (tenant isolation finding F-05, built, not applied: `sql/zella_dispatch_destination.sql`): the guard `zella_dispatch_destination` on `sms_messages` and `email_messages` refuses (`DESTINATION_MISMATCH`) any outgoing row whose number or address is not the named customer's own (same business, one +E.164 rule `zella_sms_destination`; an email must be exactly one valid address, `zella_valid_email`, compared lower case and trimmed) or, with no customer, an active member's of that business. Sender: REQ-COM-ISO-06. |
| REQ-COM-ISO-03 | Opt-outs and consent are recorded **per business**: a STOP to Business A does not opt the person out of Business B. Platform-level legal blocks are a separate, explicit list. |
| REQ-COM-ISO-04 | Changing A's missed-call template never changes B's; templates resolve platform → industry → **A's own override**. |
| REQ-COM-ISO-05 | Platform-wide spam intelligence may use counts across businesses (e.g. "seen at 3 businesses") but never exposes another business's data or customer identity. |
| REQ-COM-ISO-06 | **Texting sender (owner decision D1, built, not applied: `sql/zella_texting_sender.sql`, map in `docs/admin/TEXTING_SENDER.md`).** A customer text goes only from the business's own active Zella Voice number, and only once its texting registration (10DLC, `texting_registrations`) is approved; otherwise it is skipped with the reason `no_own_number` or `texting_registration_not_approved`. The database picks the sender at prepare time (`zella_text_sender`) and checks it again at the dispatch boundary (`zella_log_outbound_sms`). The shared platform number (`sms_from_number`) is for Zella Voice's alerts to a business's own team only (`zella_claim_staff_sms`). Applied after `sql/zella_live_switches.sql` and `sql/zella_contact_window.sql`, whose rules it keeps (§18.5a, "Message only and contact hours together"). On top of #727's stop line too (owner decision D-258, 7 Dec 2026): it accepts #727's `zella_prepare_sms` and `zella_log_outbound_sms` as exact pairs and gives exactly what #727 makes of its own versions (`b99cfa39`, `e0da1b39`), so every text still carries the exact stop line and the log keeps it whole (`tests/texting_sender/after_stop_line.sh`). When the carriers ask for a change, owners and admins see what they said on Messaging setup and tap "Send it again"; the Zella Voice team resubmits by hand (D-93, `sql/zella_texting_registration_send_again.sql`, built, not applied). |
| REQ-COM-ISO-07 | **Inbound texts (built, not applied: `sql/zella_texting_inbound.sql`).** `zella_receive_inbound_sms` binds a text to the business that owns the number it was sent to. The one exception to REQ-COM-ISO-03: a STOP to the shared platform number, which every business used before REQ-COM-ISO-06, opts the sender out of texts from every business that really texted them from the shared number in the last 90 days (a text with no sender recorded counts as sent from it), with an alert; nothing else to the shared number, and nothing to an unowned number, is given to any business (quarantined with an alert in `platform_alerts`). No provider webhook calls it yet. **The every-business STOP (D-178; built, not applied: `sql/zella_shared_number_stop.sql`)** is one rule, `zella_shared_number_stop`, that `zella_receive_inbound_sms` calls, and that the n8n Event Router runs today: for a `message.received` text it calls `zella_route_inbound_sms_event(p_event_id)` with the stored event id only, which runs the existing handling for the event's own business unchanged and, when the text went to the shared number and is a STOP word (one list, `zella_sms_stop_keyword`), the rule too. Texts only; each event once (`inbound_sms_routes`); never blocked by a switch, module, plan or business status (`NN-8`). The event's "to" number comes from the gateway's request body. **Binding (F-07; built, not applied: `sql/zella_inbound_text_binding.sql`):** `zella_ingest_event` gives a text only to the business that owns that number and only compares the business the request names. Otherwise the event is kept in `quarantined_events`, a mismatch is recorded, and a STOP counts for the number's owner; with no owner it waits under an urgent alert, its sender kept. |
| REQ-COM-ISO-08 | **Text pumping guard (owner decision D8, built, not applied: `sql/zella_texting_range_guard.sql`).** More than 20 live texts to one number range (+1, area code, exchange) within 10 minutes pauses that range (`sms_range_holds`) with an urgent `sms_range_paused` alert; texts to it are held (back to pending with the reason) until an admin with comms.manage lifts the pause with a reason (audited). Also applies on top of #727's stop line (owner decision D-258, 7 Dec 2026): it gives exactly what #727's edit makes of its own `zella_log_outbound_sms` (`4e198fda`), so a held or logged text keeps the exact stop line (`tests/texting_sender/range_guard_after_stop_line.sh`). Work envelope (owner ruling on #736; `TEN-13`): a held or refused text finishes its claimed reminder or follow-up task only with the claim token the n8n worker passes in `p_meta` (`zella_text_item_finish`, server only through the log; `CLAIM_LOST` and nothing changed otherwise), and the log removes the token before anything is stored. Deploys with #732, after it. |
| REQ-COM-ISO-09 | **Text alerts to a business's own team (owner decisions, 4 Dec 2026; built, not applied: `sql/zella_staff_sms_dry_run.sql`).** Urgent alerts are texted from the Zella Voice platform number to owners, admins and the person named, when they turned text alerts on, at most 5 per business per hour. While `sms_live` is off or no sender number is set, each alert that would be texted is recorded as `dry_run` with its reason (`staff_notifications.sms_reason`: `sms_live_off`, `no_sender`) by the insert trigger, and the claim records any still waiting the same way; it is never left pending to expire (`ARC-8`, `AUT-4`). No worker is woken while texting is off, so the every minute dispatcher (`zella_dispatch_n8n`) calls the claim itself (at most 25 a run, whatever `n8n_dispatch_enabled` says): alerts waiting when texting is switched off, or when the file is applied, are recorded on its next runs instead of expiring or being sent if texting comes back on (`ARC-5`); a failure raises one grouped `scheduler_failed` alert and never stops the dispatcher. Skips keep their reason (`business_inactive`, `hourly_limit`). An emergency (`emergency_call`) is never texted: it reaches the business by email from Zella Voice and the in-app pop-up only; one still waiting from before the file is skipped (`emergency_not_texted`), with texting on or off, never recorded as a dry run. A text already handed to n8n can't be recalled by the file, so the rollout first checks that none is in flight (`docs/admin/DEPLOY_ORDER.md`). The switch check lives in one function, `zella_staff_sms_off_reason()` (server only). |

### 6.7 Vapi and AI receptionist isolation

```mermaid
flowchart TB
  V["Vapi platform"] --> A["Assistant A"]
  V --> B["Assistant B"]
  V --> C["Assistant C"]
  A --> AC["Business A configuration"] --> AK["A knowledge + A CRM + A scripts"]
  B --> BC["Business B configuration"] --> BK["B knowledge + B CRM + B scripts"]
  C --> CC["Business C configuration"] --> CK["C knowledge + C CRM + C scripts"]
```

Each assistant loads only its own business's:
- name and identity;
- instructions;
- hours and time zone;
- knowledge;
- services and prices;
- staff and transfer settings;
- availability;
- customer context;
- authorized tools.

**Critical rule (REQ-VOX-ISO-01):** the AI model never decides its own tenant.
- The business is resolved from a **verified** Vapi assistant ID, phone-number ID or provider-event mapping.
- That business is bound to the call on the server.
- **Every tool call is authorized against that bound business**; tool arguments can never name or switch a business.
- A caller saying "switch to Business B" changes nothing.

| ID | Requirement |
|---|---|
| REQ-VOX-ISO-02 | Every business (later every location) has its own saved Vapi assistant, used for its incoming and outgoing calls; a call may instead get one built per call from that business's settings. No shared assistant carries business data, and no business's call uses a shared assistant or another business's number. (Owner, 9 Dec 2026, D-276, `AI-10`. Current state: not live; the server-only records, the switch `dedicated_receptionist_live` (off), the pilot scope, the database-owned sync queue and the saved branch of `zella_assistant_for_call` (the saved id and per-call variables only while in sync, else the per-call build) are built, not applied (`sql/zella_dedicated_receptionist.sql`, `sql/zella_assistant_sync_queue.sql`, `sql/zella_dedicated_receptionist_calls.sql`, `sql/zella_assistant_sync_worker.sql`); the server-only `assistant-sync` edge function (the one Vapi assistant adapter, `VEN-1`; `ARC-10`: one new function keeps the Vapi key out of n8n for this path) is built, not deployed, tested with a fake Vapi only; it is event-based, with a 15-minute safety sweep: marking a business wanted or dirty wakes it once per debounced moment through `net.http_post` with a Vault secret, and the timer only catches retries, back-off and stuck sends and calls nothing when nothing is due (`sql/zella_assistant_sync_wake.sql`, built, not applied); incoming calls get the assistant built per call, and outgoing calls use one shared assistant and number while `calls_live` is off, G-45. Design: `docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md`.) |
| REQ-VOX-ISO-03 | Tool results contain only the bound business's data; customer lookups match only inside it. |
| REQ-VOX-ISO-04 | Transfer numbers are resolved server-side from the bound business; the model never sees them. |
| REQ-VOX-ISO-05 | Webhook replays and duplicates are idempotent per business and provider call ID. |
| REQ-VOX-ISO-06 | **Refuse and alert (owner, 27 Nov 2026; D-52).** When an inbound call's called number and its Vapi phone ID name phone number rows of two different businesses (whatever the rows' status), the call belongs to **neither**: it is treated as a call for an unknown number, with the neutral line that names no business, no business configuration, caller context or record is loaded or written, the call settings' business id is not used, and Zella Voice admins get one urgent platform alert (`call_routing_conflict`) per pair of rows. The number alone, the ID alone and a matching pair resolve as before. `sql/zella_call_routing_conflict.sql`: built, not applied. |

**A callback belongs to the right customer** (`sql/zella_callback_customer.sql`, applied 7 Dec 2026, card 725-2; D-128, `TEN-4`,
`TEN-5`). `zella_create_callback` is the only writer of callbacks, and every path goes through it: staff Add callback,
missed call, failed transfer, needs a person, new lead, text reschedule and the receptionist.
- One live callback per business, number, reason **and customer** (index `callbacks_one_live_customer_idx`). A second
  request from the same customer merges into their callback; another customer on the same number (a family phone) gets
  their own, so a request never rewrites or re-points someone else's (owner, 6 Dec 2026, D-235).
- An unknown caller's callbacks combine only when the same caller ID shows them, or the number is one staff typed in
  (trusted: a later call from it combines into the staff's callback); a number that was only said, or a request with no
  call that staff didn't enter, stays a callback of its own (`callbacks.contact_unverified`; owner, 6 Dec 2026, D-236,
  D-239). The one-time backfill for live callbacks made before this fix (D-238, `sql/zella_callback_customer_backfill.sql`)
  was skipped at the 7 Dec 2026 deploy: production had 0 callbacks (D-257). It stays built, and runs only with the
  owner's approval, with a backup first.
- A callback being dialed (in progress, or claimed by the outbound worker) is never the one a combine closes.
- A customer is linked from a number only when the number is trusted: on a call, the call's verified caller ID; without
  a call, a number the business entered or verified itself (staff, system, the customer's own text). A number a caller
  only says to the receptionist never picks a customer. The emergency path takes its customer from caller ID too.
- A given customer or appointment must belong to the business (`TENANT_MISMATCH` otherwise).
- Add callback (`zella_staff_create_callback`) and scheduling from a call are for owners, admins, managers and staff;
  viewers never write (`TEN-9`; `sql/zella_callback_scheduling_edit.sql`).
- When a callback's customer changes onto a customer who already has a live callback on that number and reason (a
  customer merge, the end-of-call link), the trigger `zella_callback_combine` combines the two: the kept one takes the
  more urgent priority and the other request in its note, and the other is closed as `combined`. Same business only.
- What the caller hears is the same whether or not the number they said is a customer's (`AI-5`).

**Call routing (traced 27 Nov 2026).** One function maps a call to a business: `zella_business_for_number(called
number, Vapi phone ID, call settings fallback)` (`sql/zella_phone_numbers.sql`, changed by
`sql/zella_call_routing_conflict.sql`). A null answer means "no business", and every path refuses on it:

| Path | Function | With no business |
|---|---|---|
| assistant-request (voice-rules) | `zella_assistant_for_call` | delivery `unknown_number`; voice-rules says "Sorry, we can't take your call right now. Please call again a little later." or hands the call to the platform's standby assistant when `assistant_fallback_id` is set; no business configuration is read |
| tool-calls (voice-rules; n8n Brain Tools, Voice Rules, Assistant Tools, Appointment Booking) | `zella_ai_voice`, `zella_ai_tool`, `zella_report_unanswered`, `zella_store_lookup_begin`, with `p_business_id` null | refused (`UNKNOWN_BUSINESS` or `unknown_business`); nothing read or written |
| status-update | `zella_record_call_status` | `unknown_business`, no call row |
| transfer-destination-request | `zella_transfer_destination` | refused, no number |
| end-of-call-report (voice-rules; n8n Call Results) | `zella_record_inbound_call` | `unknown_business`; no call row, caller, lead, callback or message |

A call row is created only by `zella_record_call_status`, `zella_ai_voice` and `zella_record_inbound_call`, each only
with a business, so a later step of the same call can't find a business through the call row either. The forward
number check in `zella_call_gate` asks with the number alone (unchanged). Outbound calls carry their own business.
A Vapi number that still has a fixed assistant set at Vapi (instead of the server URL) is outside this path: the
caller hears that assistant's greeting, though every tool and record is still refused.

**Junk in front of the voice endpoint (`SEC-12`, `REL-1`, backend check 13 Dec 2026).** voice-rules is public, and its
signature check runs in the database that answers calls. So before that check (`voice-rules/gate.ts`, in the function's
memory, no database): a request with no Vapi credential is refused; an address, as Cloudflare reports it, whose requests
keep failing the check (30 a minute) is refused for the rest of its minute; a refusal is recorded at most once per
address a minute. Only failures count, so Vapi's real calls are never limited, and with no Cloudflare address nothing is
blocked (that address could be shared with Vapi's own requests).

**Time limits on server function database calls (`BE-3`).** Every database client an edge function makes gives up
after 20 seconds (`_shared/timeout_fetch.ts`, passed to supabase-js as its fetch), answered as a failure, instead of
waiting until the platform stops the function. voice-rules and document-link keep their own shorter limits.

**The "Continue my plan" email link decides in the database (`ARC-2`, `NN-6`, backend check 13 Dec 2026).** The
continue-plan edge function checks the signed link and the rate limits, then calls one server-only function,
`zella_continue_plan_link(business, cancellation date, continue?, user agent)` (`sql/zella_continue_plan_link.sql`,
built, not applied). It reads the business, refuses a link whose cancellation is no longer the scheduled one, and on
continue clears the cancellation and writes the audit row in the same transaction. Stripe follows through the trigger on
`businesses`, as for every other change of `cancel_at`.

### 6.8 Appointment isolation and double-booking protection

```mermaid
flowchart TD
  b(["Booking request: AI tool, staff or customer link"]) --> lock["Per business booking lock<br/>(zella_booking_lock)"]
  lock --> chk["Re-check hours, holidays, external busy times,<br/>buffers and active bookings of the same<br/>staff member or resource in this business"]
  chk --> cap{"Exclusive or shared?"}
  cap -- "exclusive (capacity 1)" --> g1["Guard triggers zella_appointment_conflict_guard<br/>and zella_resource_guard (live)"]
  cap -- "shared (capacity above 1)" --> g2["Units in use stay within capacity<br/>(zella_resource_free; restaurant tables:<br/>zella_tables_free)"]
  g1 -- overlap --> taken(["SLOT_TAKEN, with alternatives"])
  g2 -- "over capacity" --> taken
  g1 -- free --> ins["Insert the appointment<br/>(inside the same transaction)"]
  g2 -- free --> ins
  ins -. "built, not applied" .-> res["Reservation rows with exclusion constraints<br/>per business and staff member or exclusive<br/>resource, written by zella_reservation_sync"]
  res -. "overlap: the whole booking rolls back" .-> taken
  res -. "no overlap" .-> commit
  ins -- "today, without reservations" --> commit["Commit"]
  commit --> done(["Booked"])
```

Every check is scoped to `business_id`, so different businesses never conflict. Gap (F-10): `appointments.table_ids` is checked to be the business's own only in table mode, and `recurring_plans.resource_ids` and `table_combinations.table_ids` are not checked; `appointments.resource_ids` and `crew_staff_ids` are (`zella_resource_guard`). The exclusion constraints (`sql/zella_location_reservations.sql`) add a database guarantee underneath the live triggers once applied: the reservation rows are written in the same transaction as the appointment, before it commits, so an overlap returns `SLOT_TAKEN` and nothing is booked (REQ-APT-ISO-03).

**Rule A: different businesses never conflict.** Business A, B and C may each book 10:00 AM. There is no global
appointment uniqueness anywhere in Zella Voice.

**Rule B: the same business cannot double-book the same exclusive resource.**

| Business | Resource | Time | Result |
|---|---|---|---|
| A | Provider 1 | 10:00 | allowed |
| A | Provider 1 | 10:00 (overlapping) | **conflict** |
| A | Provider 2 | 10:00 | allowed |
| B | Provider 1 of B | 10:00 | allowed |

The booking check considers:
- `business_id`;
- the resource (provider, staff member, room, chair, table, technician, vehicle);
- start and end, including buffers;
- appointment status (only active statuses block);
- the business time zone;
- configured capacity (a class or a resource with capacity > 1).

| ID | Requirement |
|---|---|
| REQ-APT-ISO-01 | Each appointment reserves one or more resources through a reservation table: `resource_reservations (business_id, appointment_id, staff_id or resource_id, period tstzrange, active)` (built in `sql/zella_location_reservations.sql`, not applied; §7.2). |
| REQ-APT-ISO-02 | Database-level guarantee: an **exclusion constraint** on reservations, `EXCLUDE USING gist (business_id WITH =, resource_id WITH =, period WITH &&) WHERE (active AND exclusive AND NOT overlap_allowed AND resource_id IS NOT NULL)`, and the same for `staff_id` (`sql/zella_location_reservations.sql`; needs `btree_gist`). Two exceptions are not covered by the constraints: shared resources (capacity above 1) and book-anyway reservations (`overlap_allowed`, `sql/zella_location_book_anyway.sql`). For shared resources, capacity uses a counted check inside the booking transaction under the per-business booking lock (`zella_booking_lock`). |
| REQ-APT-ISO-03 | Bookings run in one transaction: lock → re-check availability (hours, holidays, external busy times) → insert the appointment → its reservation rows, written in the same transaction by the appointment's `AFTER INSERT` trigger `zella_reservation_sync` (`sql/zella_location_reservations.sql`, built, not applied). What matters is one transaction, not which row comes first: an exclusion violation rolls back the appointment too and returns `slot_taken` with alternatives, so nothing is booked. The diagram above shows this order. |
| REQ-APT-ISO-04 | Idempotent booking: the same request key returns the same appointment. |
| REQ-APT-ISO-05 | Support: independent calendars per business; multiple staff and resources; configurable durations and buffers; business working hours; time-zone-aware scheduling; cancellation and rescheduling that release and re-reserve atomically. |
| REQ-APT-ISO-06 | A staff override of a resource conflict is **not allowed by default**. If ever enabled, it is a separate business setting with a reason and an audit record [D-35]. |
| REQ-APT-ISO-07 | **Several bookings at the same time are normal.** Each staff member, chair, room, technician and restaurant table is its own resource; two stylists or two tables at 10:00 never conflict. "Any available staff member" picks a free resource at booking time. |
| REQ-APT-ISO-08 | **Capacity.** A resource with capacity 1 is exclusive (exclusion constraint). A resource with capacity > 1 is shared: a stylist who overlaps 2 clients, a class with 12 spots, a dining area taking 40 covers. Each reservation uses `units` (people or guests); the database refuses a reservation when the units in use at any moment would exceed capacity, under the per-business booking lock (`zella_booking_lock`) so simultaneous bookings queue instead of overbooking. |
| REQ-APT-ISO-09 | **Restaurants.** Two booking modes per location: **table mode** (tables with minimum and maximum seats; a party is seated at a table that fits, or at a **table combination** such as T1 + T2 for 8, which reserves every table in it) and **covers mode** (a dining area with a covers capacity per time slot; each booking uses its party size). Turn time is the booking's duration. Party size is stored on the appointment. |

### 6.9 Background work isolation: automations, workflows, scheduled jobs, webhooks and background tasks

**Owner requirement (5 Dec 2026, D-109).** Every Zella Voice automation, workflow, scheduled job, webhook and
background task must:
- verify the business tied to each event from the trusted stored record, never from the payload;
- make sure every record it reads or changes, and every external action (call, text, email, provider call), belongs
  to that business;
- reject mismatched or unverifiable business data: refused, recorded with a reason, alerted, and never guessed.

This is one model for every path that runs without a signed-in person (`TEN-3`, `TEN-4`, `TEN-11` to `TEN-13`,
`ARC-1` to `ARC-5`, `AUT-2`). The business always comes from something the database already trusts: the stored row
the work is about, the verified provider mapping, the call's bound business, or the work envelope the database issued.
A business ID, customer ID, phone number or email address inside a payload, job argument, tool argument or workflow
field never chooses the business. At most it is a lookup key, checked against the binding.

```mermaid
flowchart TD
  WH["Inbound webhook<br/>SMS, email, leads, payments, call events"] --> SIG{"Signature over raw bytes,<br/>timestamp and replay check pass?"}
  SIG -- no --> SREF["Refuse the request, no business known<br/>count it in the security log, keep no payload"]
  SIG -- yes --> MAP{"Verified provider mapping<br/>number, assistant, address, account<br/>names exactly one business?"}
  MAP -- "none or several" --> QUA["Quarantine the event<br/>quarantined_events + alert"]
  MAP -- yes --> BIND
  SCH["Database scheduler<br/>time-based work, ARC-5"] --> ROW["Work item made from the stored record<br/>business_id copied from that row"]
  TRG["Database trigger or event"] --> ROW
  ROW --> BIND
  N8N["n8n worker claim"] --> ENV{"Envelope verified by the database?<br/>work item, claim token, business"}
  ENV -- no --> REF
  ENV -- yes --> BIND
  VOX["Voice tool call"] --> CALL{"Call bound to exactly one business:<br/>called number and Vapi phone ID agree (decided, D-52);<br/>the assistant too (proposed, not decided)?"}
  CALL -- no --> REF
  CALL -- yes --> BIND
  BIND["Trusted business binding<br/>stored record, never the payload"] --> REC{"Every record read or changed<br/>belongs to the bound business?"}
  REC -- no --> REF
  REC -- yes --> DSP{"Dispatch boundary: the checks for this action type<br/>(business active, unless it is privacy or deletion work;<br/>recording an opt-out is never blocked by a module<br/>or capability being off, TEN-3),<br/>re-checked in one transaction?"}
  DSP -- no --> REF
  DSP -- yes --> LIVE{"Live switch on?"}
  LIVE -- no --> DRY["Record a dry run"]
  LIVE -- yes --> ACT["External action<br/>call, text, email, provider call"]
  REF["Refuse with a stable reason code"] --> LOG["Record the reason<br/>on the work item, event or audit row"]
  LOG --> ALR["Platform alert<br/>grouped, no personal data"]
  ALR --> OUT{"What was refused?"}
  OUT -- "queued work item" --> DL["Dead letter the work item<br/>never retried for another business"]
  OUT -- "inbound event" --> QUA
  OUT -- "voice tool call" --> TSF["Tool answers with a safe failure<br/>the AI offers a message or callback"]
```

```mermaid
sequenceDiagram
  autonumber
  participant N as n8n worker (service role)
  participant DB as Postgres (rules engine)
  participant P as Provider
  N->>DB: enveloped claim (batch limit, SKIP LOCKED)
  DB-->>N: items with an envelope: business_id, work_item_id, kind, subject_id, idempotency_key, claim_token, claim_expires_at
  Note over DB: stores only the sha256 of the token, the claim expires after 15 minutes
  alt the channel's live switch is off
    Note over N,DB: no provider is contacted, the result is a dry run
  else the live switch is on
    N->>DB: last database step before the provider: zella_log_outbound_sms or zella_log_outbound_email
    Note over DB: the dispatch boundary: the destination must be the one the database returned (F-05 guard, built, not applied), and consent, suppression and cancellation are checked again under a lock every opt-out also takes (REQ-AUT-06, built, not applied)
    DB-->>N: logged, or refused (nothing sent)
    N->>P: send to the destination the database returned
    P-->>N: result
  end
  N->>DB: complete (business_id, item, claim_token, result or dry run)
  alt the item is another business's
    DB-->>N: TENANT_MISMATCH, nothing changes
    N->>DB: last step raises one urgent platform alert
  else the token does not match, or a newer claim took over
    DB-->>N: CLAIM_LOST, nothing changes
  else the token matches
    DB-->>N: done
  end
```

Built for appointment reminders (`sql/zella_envelope_reminders.sql`) and follow-up texts (`sql/zella_envelope_followup_texts.sql`), both not applied (the table below); a TENANT_MISMATCH is not yet written to the shared refusal log (F-13). Every other queue still uses its old claim and completes by item ID alone (F-06 open). The scenario diagrams of the tenant isolation audit are in `docs/archive/TENANT_ISOLATION_AUDIT.md`.

Every **queued worker run** (a work item a worker claimed) carries a **work envelope** that the database issued and
re-verifies:

| Field | Purpose |
|---|---|
| `business_id` | verified owner |
| `automation_id` | which rule |
| `event_id` | triggering event |
| `work_item_id` | the claimed item |
| `subject_id` | customer or record, when relevant |
| `idempotency_key` | duplicate protection |
| `business_timezone` | timing |
| `claim_token` | proves the worker holds this claim |

Paths that are not claimed from a queue carry no envelope. Their verified context (required design) is:

| Path | Verified context | Where the run is recorded |
|---|---|---|
| Inbound webhook | the provider signature, then the verified provider mapping that names one business (REQ-AUT-ISO-06) | the stored provider event, with its `business_id` and provider event ID, deduplicated (`VEN-3`); an unmapped or ambiguous event in `quarantined_events` |
| Voice tool call | the call's business, bound from the verified assistant and called number (REQ-VOX-ISO-01). Decided (REQ-VOX-ISO-06, D-52): when the called number and the Vapi phone ID name phone number rows of different businesses, the call belongs to neither, is answered with the neutral unknown-number line and alerted, and no business record is loaded or changed. **Proposed, not decided (needs the owner's decision):** the same refusal when the verified assistant and the called number name different businesses; until the owner decides, REQ-VOX-ISO-06 covers only the number and phone ID | one `call_tool_calls` row per tool call, with `business_id`, call and idempotency key (`AI-13`) |
| Database trigger or scheduler job | the stored row that changed or is due (REQ-AUT-ISO-05) | the work item it makes, which then carries an envelope when a worker claims it |

Status of this table (6 Dec 2026): it is the required design, not what runs today (`NN-11`). `quarantined_events` and
`call_tool_calls` do not exist yet in any migration. The n8n event gateway still takes `business_id` from the request
body (tenant isolation audit F-07, open). A call whose number belongs to one business and whose Vapi phone ID belongs
to another still resolves to the phone ID's business with no quarantine; the fix is built, not applied
(`sql/zella_call_routing_conflict.sql`, F-08).

One worker run, from claim to report:

```mermaid
sequenceDiagram
  autonumber
  participant S as Database scheduler
  participant DB as Rules engine (Postgres functions)
  participant W as Worker (n8n)
  participant P as Provider
  participant A as Platform alerts
  S->>DB: Due work items, made from stored records
  DB->>W: Wake (no business data in the wake call)
  W->>DB: Claim a batch (SKIP LOCKED, batch limit)
  DB-->>W: Envelope per item, with claim token
  W->>DB: Prepare (work item, claim token)
  DB->>DB: Verify envelope against stored rows
  DB->>DB: Same-business check on customer, record, destination, sender
  alt Mismatch or unverifiable business
    DB->>DB: Refuse, record reason, dead letter
    DB->>A: Alert (business, reason code, no personal data)
    DB-->>W: Refused (reason code)
    Note over W: Stops. Never retries, never picks another destination.
  else Everything belongs to the bound business
    DB-->>W: Destination and sender from stored records
    W->>DB: Final check (dispatch boundary)
    DB->>DB: Re-check business, consent, cancellation, live switch, then mark sending
    alt Live switch off
      DB-->>W: Dry run (recorded, nothing sent)
    else Live switch on
      DB-->>W: Go
      W->>P: Send (idempotency key, timeout)
      P-->>W: Accepted, refused or no answer
      W->>DB: Report (result, claim token)
      DB->>DB: Done, retry with back-off, or unknown until reconciled
    end
  end
```

- **REQ-AUT-ISO-01** Before any action, the database re-verifies that the business, automation, customer,
  destination (phone, email, transfer number) and sender all belong together. Any mismatch → refuse, dead-letter,
  alert.
- **REQ-AUT-ISO-02** Workers never choose destinations; the database `prepare` step returns them from the verified
  records. At the dispatch boundary the database refuses any other destination the worker passes to
  `zella_log_outbound_sms` or `zella_log_outbound_email` (F-05, built, not applied: `sql/zella_dispatch_destination.sql`,
  a table guard that holds under every version of those functions). The consent lock of REQ-AUT-06 is built, not
  applied (`sql/zella_opt_out_at_send.sql`). Not done there yet: a structured mismatch record. The refusal is recorded as a failed item: a reminder is tried again in
  10 minutes, then failed with a notice to the business; a follow-up task is retried up to its attempts, then failed.
- **REQ-AUT-ISO-03** Retries re-use the same envelope and are re-verified; a retry can never run another business's
  work.
- **REQ-AUT-ISO-04** Supabase stays the authority for rules and data; n8n only orchestrates.
- **REQ-AUT-ISO-05** **Scheduled jobs.** Time-based work is made by the database scheduler, never by a workflow's own
  timer (`ARC-5`). Each work item takes its `business_id` from the stored row it is about (appointment, callback,
  lead, invoice), never from a job argument. A job that sweeps many businesses makes one item per business and
  record; no single action, prompt, message or export ever holds two businesses' data (`TEN-8`). Database triggers
  and events take the business from the row that changed, the same way.
- **REQ-AUT-ISO-06** **Webhooks.** A provider webhook first checks its signature over the raw bytes, with a timestamp
  window and replay protection (`SEC-11`). Only then is the business found, from the verified provider mapping stored
  in the database: the number, Vapi assistant or phone-number ID, inbound address, lead-form key, or provider account
  or connection. Business, customer or record IDs in the payload never choose the business. An event that maps to no
  business, or to more than one, is quarantined (`quarantined_events`) and alerted, never assigned by guesswork
  (`TEN-12`, REQ-COM-ISO-01, REQ-VOX-ISO-06).
- **REQ-AUT-ISO-07** **Same business at every step.** Every step that reads or changes a record checks that the
  record's `business_id` is the bound business: every lookup filters by it, and no server function acts on "any ID".
  Composite foreign keys with `business_id` are the backstop (REQ-DB-ISO-03, REQ-DB-ISO-10). This covers n8n steps,
  scheduled jobs, triggers, webhook handlers and voice tool calls (REQ-VOX-ISO-01, REQ-VOX-ISO-03).
- **REQ-AUT-ISO-08** **Dispatch boundary.** Every external action is checked again immediately before it is handed to
  the provider, in the same transaction that marks it `sending`. Common to every action: everything the action
  touches belongs to the bound business (D-109 asks that the action belong to the business, not that the business be
  live). Whether the business must be active depends on the action type: an action that reaches the business's
  customers or acts on its behalf (a call, text, email, calendar write, assistant update) needs an active business; a
  privacy or deletion action owed to an inactive business's data (deleting provider copies of a cancelled business's
  data, §23.1c; an erasure, `PRV-5`) runs for that business whatever its status, still bound to it and to nothing
  else. Then the checks for its type:
  - a call, text or email: the destination, sender and consent belong to the bound business, and opt-out and
    cancellation are re-checked (rulebook Part 12, REQ-COM-ISO-02, REQ-COM-ISO-06);
  - a calendar write: the calendar connection and the booking belong to the bound business;
  - an assistant update: the assistant is the bound business's own (REQ-VOX-ISO-02);
  - a payment request: the customer record and the payment account belong to the bound business.

  The worker sends only what the database returned (REQ-AUT-ISO-02).

  Status (6 Dec 2026): only the destination check for texts and emails is built, not applied
  (`sql/zella_dispatch_destination.sql`, F-05). The business-active check at the boundary (for the action types that need it)
  and the calendar, assistant and payment checks are new work under REQ-AUT-06. The consent and cancellation check, for texts,
  emails, calls and social replies, is built, not applied (23 Dec 2026, `sql/zella_opt_out_at_send.sql`).
- **REQ-AUT-ISO-09** **Reject, record, alert, end safely.** A mismatched or unverifiable business is refused with a
  stable reason code (for example `business_mismatch` or `unknown_business`, `DB-12`), the reason is recorded on the
  work item, event or audit row, a grouped platform alert is raised without personal data (`OBS-2`, `PRV-7`), and the
  outcome depends on what was refused: a queued work item goes to dead letter, an inbound event to quarantine, and a
  voice tool call gets a safe failure answer (the AI offers a message or callback, `REL-3`) with its refusal on the
  `call_tool_calls` row. A webhook whose signature fails names no business, so it is refused and counted in the
  security log without keeping its payload. Status (6 Dec 2026): recording the reason needs the refusal log
  (`sql/zella_tenant_mismatch_log.sql`, F-13, built, not applied); until it is applied, a refusal rolls back and
  nothing is kept. It is never retried against another business, never
  given a default business, and never guessed (`AUT-4`, `AUT-5`).
- **REQ-AUT-ISO-10** **Every background path, now and later.** These rules apply to n8n workflows, database scheduler
  jobs, database triggers, edge functions that take webhooks, voice tool calls, and any background task added later.
  A new background path is documented here with where its business comes from, and ships with its own cross-business
  test (`TEN-7`, `ARC-11`).

**Refusals are recorded (built, not applied: `sql/zella_tenant_mismatch_log.sql`; tenant isolation finding F-13).**
A same-business guard refuses with `TENANT_MISMATCH: <reason>` (errcode 23514). Because the error rolls back its whole
transaction, the record is written outside the refused work: an entry function that can answer with a code runs the
guarded work in a subtransaction, and on a `TENANT_MISMATCH` refusal calls `zella_record_tenant_mismatch(jsonb)` with
the context it gave to the refusal (never the error's detail, which is redacted for a signed in person) and answers with
a refusal; a refusal that reaches n8n or an edge function is posted by that adapter to the same function
in a new request, naming the database function that refused (the log keeps only real function names and known reason
codes, `PRV-7`). Each record goes to the append only, server only `tenant_mismatches` (function, reason code, actor
kind, the trusted business, the business owning the foreign record, record and provider IDs only, as UUIDs (the one accepted ID format: record IDs, Telnyx event and message IDs, Vapi call
IDs; any other value, a name such as `Alice-1` included, is stored as `redacted`), never personal data,
`PRV-7`; kept 7 years, `PRV-4`; a platform security record with no `business_id` column on purpose, so the whole
business export and other per business sweeps never pick it up, `TEN-8`) and raises one grouped urgent platform alert, `tenant_mismatch`, that alert rules can't
switch off. `zella_refuse_tenant_mismatch(jsonb)` raises the same convention for guards; a signed in person's error
never names the other business or its records (`SEC-14`). Not covered yet: a signed in member's direct table write
refused by a guard trigger is refused but not recorded; there is no admin read of the log yet (`TEN-6`; the alert is
the signal until then).

**Moving the queues to the envelope (tenant isolation audit F-06; owner decision 5 Dec 2026: option B).** One queue at
a time, expand then contract (`DB-6`). For each queue: the item gets `claim_token_hash` (sha256 of the token, never the
token), `claimed_at` and `claim_expires_at` (15 minutes); an enveloped claim hands each item an envelope
(`business_id`, `work_item_id`, `kind`, `subject_id`, `idempotency_key`, `claim_token`, `claim_expires_at`); a new
completion signature takes the business and the token. The database refuses with `TENANT_MISMATCH` (errcode 23514,
raised; the worker's last step raises one urgent platform alert and never stops the other items) when the item is another business's, and answers `CLAIM_LOST` (nothing
changes) when the item is not in its claim or the token does not match the stored hash. A completion with the current
token is accepted after `claim_expires_at` while no newer claim replaced it, so a real send is never lost (`BIZ-5`);
the expiry only marks when a later claim may take the item over. Once a queue has moved, its old token-less
completions refuse with `CLAIM_TOKEN_REQUIRED` and its old claim is closed to the service role; the old signatures are
dropped once every queue has moved. Queue status:

| Queue | Claim | Completions | State |
|---|---|---|---|
| Appointment reminders (SMS Sender, Email Sender) | `zella_claim_reminders_enveloped` | `zella_complete_reminder(uuid,uuid,text,boolean,text)`, `zella_skip_reminder(uuid,uuid,text,text)` | built (`sql/zella_envelope_reminders.sql`), not applied |
| Follow-up texts (Follow-up Texts) | `zella_claim_followup_texts_enveloped` | `zella_complete_followup_task(uuid,uuid,text,text,text,integer)`, `zella_skip_followup_task(uuid,uuid,text,text)`, which check the envelope and then run the old completions; trigger `zella_followup_envelope_guard` | built (`sql/zella_envelope_followup_texts.sql`), not applied |
| Follow-up emails and calls (same `followup_tasks` table), callbacks and call results, emails, internal queues | old claims | by item ID alone | not moved yet (F-06 open) |

A shared table moves one worker at a time: `followup_tasks` also feeds the follow-up emails and calls, so the old
completions stay granted. Every claim that could hand out a text without an envelope is closed to the service role: the
old text claim, its inner base `zella_claim_followup_texts_base` and the generic `zella_claim_followup_tasks` (no worker
calls the last two), and the trigger `zella_followup_envelope_guard` refuses a status change without the envelope
only on a task that holds a claim hash. A move to `cancelled` is always allowed (an opt-out, an erasure or a booking
change wins at once). So is a reaper's takeover, and nothing else: only once the claim is past the reapers' own
threshold (`claimed_at` more than 30 minutes ago, the test `zella_check_engine_health` and `zella_recover_orphaned_work`
use), only their own moves (back to `pending` with the result fields unchanged, or `failed` once the attempts are used
up), or, only while the business's texting pause is open, the pause's hold at the dispatch boundary. An expired
`claim_expires_at` alone never lets a finish by ID through, and the claim fields themselves (hash, expiry, claim time)
change only through the claim's own functions: a direct write by the service role is refused. Both clear the hash, so the late worker gets
`CLAIM_LOST`.
Deleting a row is never blocked.

Known gaps: a `TENANT_MISMATCH` is raised but not yet written to the shared refusal log (group REC, not merged); a
reminder left in `sending` by a worker that stopped is never returned to the queue or marked unknown (`ARC-4`, its own
item); a follow-up text that holds no claim (still pending, or after a reaper's takeover) can still be finished by the old
completions by ID alone, which stay granted for the follow-up emails and calls until those queues move (the contract
step revokes them).

These must never happen:
- Business A's reminder using Business B's customer phone number;
- A's missed-call callback using B's transfer number;
- A's knowledge automation updating B's knowledge;
- a webhook for A's number creating a record in B because the payload named B;
- a scheduled sweep putting A's and B's customers in one message, prompt or export.

**How this must be tested (the required coverage, not today's).** The §6.12 three-business suite (`TEN-15`) must cover
every background path, in CI and staging, with stubbed providers only (`QA-1`). Today it does not: the tenant isolation
audit (`docs/archive/TENANT_ISOLATION_AUDIT.md`) still lists checks that print `KNOWN FAIL`, its proof run is on an isolated
Postgres only, and cases are added with each fix group (§6.12), so only the paths that audit marks as passing are
covered now. For each path the suite must show: A's event, envelope or work item that names B's customer, record, destination or
sender is refused with its reason recorded and alerted, the work item is dead-lettered (a voice tool call answers
with a safe failure), and nothing is sent; a webhook for an unmapped
number, or a number two businesses claim, is quarantined; a forged business ID in a payload or job argument changes
nothing.

**Status (5 Dec 2026).** REQ-AUT-ISO-05 to 10 are the required design. Whether each existing scheduled job, webhook,
trigger and n8n workflow meets them is being audited now (the isolation audit); the gaps it finds will be listed in
that audit's report. This section does not claim that every path meets them yet (`NN-11`).

### 6.10 Storage, recordings and sensitive information

```mermaid
flowchart LR
  u(["Member asks for a file"]) --> f["Server checks the caller against<br/>the business UUID at the start of the path"]
  f -- refused --> x["Refused"]
  f -- allowed --> s["Short-lived server-signed URL"] --> dl(["Download"])
  subgraph PRIV["Private buckets: paths start with the business UUID"]
    r["recordings (call recording off<br/>until legal review, D-27)"]
    d["documents"]
    k["knowledge"]
  end
  subgraph PUB["Public bucket: nothing sensitive"]
    logo["logos"]
  end
  s --> PRIV
  pol["Storage policies check membership<br/>against the path's business UUID"] --- PRIV
```

Record files have a storage test today (`tests/security/record_files_test.sql`); the recordings, documents and knowledge buckets are the required design and are not yet covered by the suite.

```text
<business_uuid>/recordings/…
<business_uuid>/documents/…
<business_uuid>/knowledge/…
```

- Paths start with the business **UUID**, never a name or slug.
- Paths alone are not security: storage policies check membership against the path's business UUID, and downloads
  use short-lived **server-signed URLs** issued after an authorization check.
- Brand assets that must be public (logos) live in a public bucket containing nothing sensitive.
- Recordings, transcripts, documents and knowledge files are always private.

### 6.11 Configuration scopes

| Configuration | Scope |
|---|---|
| Default Zella Voice behaviour | platform |
| Industry terminology and default templates | industry |
| Greeting, AI voice and personality | business |
| Call scripts, SMS and email templates | business (with protected compliance content, REQ-MSG-06) |
| Business hours, appointment rules | business |
| Staff transfer settings | business |
| Knowledge answers | business |
| Automation rules | business |
| Location hours, holidays, number, transfer destinations, services offered, location knowledge | location (REQ-LOC-02) |

```mermaid
flowchart LR
  P[Zella Voice platform defaults] --> I[Industry defaults] --> B[Business customization] --> L[Location changes] --> R[Record changes] --> ACT[Active configuration]
```

A location uses the business's setting unless that setting is changed for the location; a change at one location
never changes another location (owner, 2 Dec 2026, `ARC-6`). The number is the exception: it is never inherited,
every location has its own dedicated Zella Voice number (`COM-11`, D-07, REQ-LC-10).

A business customizes permitted defaults without ever changing another business's settings or the shared template.

### 6.12 Cross-tenant security tests (required before production)

```mermaid
flowchart LR
  s["tests/tenant_isolation/suite.sh"] --> iso[("Isolated copy of production's structure,<br/>never production")]
  iso --> fx["suite/fixture.sql: Businesses A, B and C,<br/>each with an owner, admin, manager, staff member<br/>and viewer, one customer, call, appointment and number"]
  fx --> t["One test file per audit fix<br/>(its header names the migrations it needs)"]
  t --> c1["Cross-business access: rejected"]
  t --> c2["Each business's own work: still allowed"]
  c1 & c2 --> gate{"All pass in CI and staging?"}
  gate -- yes --> ok(["Isolation accepted (6.13, TEN-15)"])
  gate -- no --> no(["Not accepted: fix and run again"])
```

Isolation is not accepted today: the suite (`tests/tenant_isolation/suite/`) covers only some paths so far, and the audit's proof file (`tests/tenant_isolation/proof_test.sql`) still records known failures for the open findings. The scenario diagrams for each automation are in `docs/archive/TENANT_ISOLATION_AUDIT.md`, not repeated here.

Three isolated test businesses (A, B, C), each with an owner, admin, manager, staff and viewer:

| Test | Expected |
|---|---|
| A reads B's customer | rejected |
| A edits B's appointment | rejected |
| A accesses B's call recording or transcript | rejected |
| A retrieves B's knowledge | rejected |
| A changes B's SMS template | rejected |
| A triggers B's automation | rejected |
| A subscribes to B's Realtime data | rejected |
| A's assistant or tool call targets B (including "switch to B") | rejected |
| A links its appointment to B's customer or resource | rejected |
| A books the same time as B | **allowed** |
| A double-books the same exclusive resource (including concurrently) | rejected (one succeeds) |
| A and B edit their own templates | both allowed, independent |
| A and B run separate reminders at the same time | both allowed, correct destinations |
| Duplicate webhooks | one effect |
| A's scheduled job, webhook, trigger or worker run reads, changes or sends to B's record (§6.9) | rejected, reason recorded, alerted; a work item dead-lettered, an inbound event quarantined, a voice tool call answered with a safe failure; nothing sent |
| Forged tenant ID in a webhook or request body | rejected |
| Removed staff member's next request | rejected |
| Suspended business: queued work | skipped with reason |
| Viewer or staff attempts a forbidden write | rejected |
| Malicious browser requests (direct RPC/REST) | rejected by RLS and functions |

**Where the suite lives.** `tests/tenant_isolation/suite.sh` runs every `tests/tenant_isolation/suite/*_test.sql` on
an isolated copy of production's structure with Businesses A, B and C (`suite/fixture.sql`: an owner, admin, manager,
staff member and viewer each, one customer, call, appointment and number each). Each fix of the tenant isolation audit
(`docs/archive/TENANT_ISOLATION_AUDIT.md`) adds its own test file, naming the migrations it needs in a `-- applies:` header
line. First case: F-03, a booking's suggested record (`sql/zella_record_suggestion_tenant.sql`).

### 6.13 Acceptance and status

This section is the required design. Tenant isolation is **accepted only when** the automated tests in §6.12 prove
two things: cross-business access is rejected, and legitimate independent operations still work.

**Status against this design (audit of 5 Dec 2026, `docs/archive/TENANT_ISOLATION_AUDIT.md`).** Production's structure does
not yet meet §6.4 and §6.9 in full: most tenant links use a single column key instead of a composite one, many
links have no database guard, and work items are completed by ID without a claim token or envelope. The audit lists
every finding (1 Sev1, 8 Sev2, 14 Sev3), a diagram of each scenario as built, the fix groups, and the proof cases
(`tests/tenant_isolation/run.sh`, isolated Postgres only, known failures until each group lands).

| Acceptance criterion | Proven by |
|---|---|
| Row security on every table, with a membership policy on every tenant table | CI schema test |
| The two step sign in policy `zella_mfa_required` (RESTRICTIVE, to `authenticated`, `zella_mfa_satisfied()`) on every table with row security, including tables added later | `tests/mfa_policy_gap/guard.sh` on the final state, every applied and pending file (fails on any table without it; a monthly partition is covered by its parent while it has no grant of its own); 31 tables made since 12 Dec lack it until `sql/zella_mfa_policy_gap_2.sql` is applied; `docs/admin/MFA_POLICY_GAP.md` |
| Every security-definer function authorizes the caller first (membership and role; or the §6.3 non-member check for server, link and API-key functions; or the platform permission for audited admin functions; or the reviewed public list) | CI static test |
| Every tenant relationship uses a composite foreign key with `business_id` | CI schema test |
| Every uniqueness rule on business data includes `business_id` | CI schema test |
| `business_id NOT NULL` on every tenant table; explicit scope on mixed tables | CI schema test |
| Storage paths keyed by business UUID; policies check membership; signed URLs only | storage policy tests |
| Realtime (if used) only through RLS or membership-checked private channels | Realtime tests |
| Booking conflicts scoped to business + resource; exclusion constraint holds under concurrency | concurrency test |
| Business bound from verified provider mapping; tools authorized against it; "switch business" has no effect | voice runtime tests |
| Unmapped or ambiguous provider events quarantined | webhook tests |
| Opt-outs and consent per business | messaging tests |
| Every background path (n8n, scheduler jobs, triggers, webhooks, voice tools) binds its business from a stored record or verified mapping, checks every record and the dispatch boundary against it, and refuses, records and alerts a mismatch, then dead-letters the work item, quarantines the event or gives the tool call a safe failure (§6.9; audit in progress) | worker, scheduler and webhook tests |
| Privileged operations audited | audit tests |
| §6.12 three-business suite passes in CI and staging | CI + staging |

### 6.14 Future features

Every new feature must follow this architecture. That includes new CRM modules, AI agents, Vapi tools, SMS and email
workflows, appointment features, integrations, industry modules, automations, reports and dashboards.

**A feature is not complete until** all of these are in place: its tenant ownership, its authorization, its data
relationships (composite FKs), and its cross-business tests.

---

## 7. Domain model

### 7.1 Bounded contexts

```mermaid
flowchart LR
  T[Tenancy<br/>businesses · members ·<br/>invitations · settings]
  C[Customers<br/>customers · consents ·<br/>relationships · leads]
  V[Voice<br/>numbers · assistants ·<br/>calls · tool calls]
  O[Outreach<br/>callbacks · attempts ·<br/>sequences]
  M[Messaging<br/>messages · templates ·<br/>conversations · suppressions]
  S[Scheduling<br/>services · hours · resources ·<br/>appointments · waitlist · check-in]
  K[Knowledge<br/>items · versions · gaps · evals]
  R[Records<br/>record types · records ·<br/>files · secrets · money]
  A[Automation<br/>rules · events · work items ·<br/>executions · dead letters]
  B[Billing<br/>plans · subscriptions ·<br/>usage ledger · entitlements]
  P[Platform<br/>admins · alerts · incidents ·<br/>audit · support · provider health]
  G[Growth<br/>prospects · demos ·<br/>signups: separate schema]
  T --> C & V & S & K & R & B
  C --> O & M & S
  V --> O
  A --> O & M & S & R
```

### 7.2 Core entities (target)

```mermaid
erDiagram
  businesses ||--o{ business_members : "has"
  businesses ||--o{ locations : "has"
  businesses ||--o{ phone_numbers : "owns"
  locations ||--o{ phone_numbers : "has its own"
  businesses ||--o{ customers : "has"
  businesses ||--o{ contact_consents : "records"
  customers |o--o{ contact_consents : "may give (or by address only)"
  businesses ||--o{ calls : "receives and makes"
  calls ||--o{ callbacks : "may create"
  callbacks ||--o{ call_attempts : "tries"
  customers ||--o{ appointments : "books"
  appointments ||--o{ resource_reservations : "reserves"
  customers ||--o{ conversations : "has"
  conversations ||--o{ messages : "holds"
  businesses ||--o{ work_items : "queues"
  businesses ||--o{ usage_ledger : "meters"
  businesses |o--o{ audit_logs : "audited in (null for platform actions and deleted businesses)"
```

Every link stays inside one business: each child row carries `business_id` and links through composite keys (`TEN-5`). This is the target model; `resource_reservations` is built, not applied. Every existing single-column link between two business-owned tables gets a composite same-business key next to it, NO ACTION, validated (`sql/zella_same_business_links.sql`, backend check 13 Dec 2026, applied 13 Dec 2026; 130 links, 0 crossing rows on production; links added by files applied after it need it run again); a new link needs its own composite key, and `tests/same_business_links` checks that every link has one. Two keys on one link must agree on deletes: the composite key takes the first key's rule (`ON DELETE CASCADE`, or `ON DELETE SET NULL (column)`), because Postgres fires them in the order of internal numbers that change with a restore (`sql/zella_fk_delete_order.sql`, built, not applied; check: `tests/fk_delete_order/depends.sql`).

| Entity | Key fields | Notes |
|---|---|---|
| `businesses` | id, name, industry_key, industry_version, time_zone, status (draft, setup, testing, live, paused, suspended, cancelling, cancelled), locale, plan | tenant root |
| `modules`, `industry_modules`, `business_modules` | module catalogue; per industry: available / default / required; per business: on or off | REQ-IND-06 |
| `industry_record_types`, `industry_services`, `industry_automation_presets`, `industry_ai_profiles`, `industry_kpis` | versioned industry defaults copied into each business (REQ-IND-03) | platform-owned |
| `business_members` | business_id, user_id, role, status | REQ-ROLE-01 |
| `customers` | business_id, names, phones[], emails[], lifecycle (lead, customer, inactive), source, owner (assignee) | one person per business; dedupe by normalised phone and email |
| `contact_consents` | business_id, customer_id or address, channel, purpose (service, marketing), status, evidence (how, when, text shown), source | append-only history |
| `suppressions` | business_id, address, channel, reason (opt_out, invalid, bounced, complaint, legal) | checked before every contact |
| `locations` | business_id, name, address, time_zone, hours, status | a business has one or more locations (§26) |
| `phone_numbers` | business_id, location_id, e164, provider, mode (new, forwarding_target), purpose (inbound, outbound, both), forwarding verified, caller-ID and SMS registration | dedicated per business and location |
| `assistants` | business_id, kind (inbound, outbound), version, config hash, status | built from settings per call |
| `calls` | business_id, direction, from, to, provider_call_id (unique), status, end_reason, classification (§12.1), duration, handled_by (ai, staff), transfer_status, recording/transcript refs, correlation_id | one row per provider call |
| `call_tool_calls` | call_id, tool, idempotency_key (unique), args keys, result, verified | AI actions |
| `callbacks` (outreach tasks) | business_id, customer_id, reason (missed_call, new_lead, needs_person, transfer_failed, requested), handler (ai, staff), status, attempts, sequence_id, next_due_at, assignee, outcome | REQ-OUT-* |
| `call_attempts` | callback_id, attempt_no, scheduled_at, started_at, from_number, provider_call_id, provider_status, attempt_outcome, conversation_outcome, duration, handler, summary, policy_decision, failure_reason, next_action, next_due_at, correlation_id | REQ-OUT-20 |
| `messages` | business_id, customer_id, channel (sms, email), direction, purpose, template_id, body, status (§9.5), provider_id, delivery evidence, dedupe_key (unique), correlation_id | texts and emails |
| `message_jobs` | the work item behind each automated message | REQ-MSG-* |
| `conversations` | business_id, customer_id, channel, state | CRM inbox |
| `appointments` | business_id, customer_id, service, staff, resources, start/end, status, source, booking_state, linked record, attendance timestamps | REQ-APT-* |
| `waitlist_entries`, `waitlist_offers` | entry preferences; offer slot, token, expires_at, state | REQ-WL-* |
| `knowledge_items`, `knowledge_versions`, `knowledge_gaps` | status (draft, ready, archived) | REQ-KNW-* |
| `automation_rules` | business_id, trigger, conditions, actions, channel, audience, enabled | owner-visible |
| `events` (outbox) | business_id, type, payload, idempotency_key, status | REQ-AUT-01 |
| `work_items` | queue, business_id, due_at, status, attempts, claim, last_error, idempotency_key | REQ-AUT-02 |
| `usage_ledger` | business_id, source event, quantity, unit, kind (usage, adjustment), period | append-only |
| `plans`, `subscriptions`, `entitlements` | limits per plan (owner-defined) | REQ-BIL-* |
| `audit_logs` | actor, business, action, before/after (sensitive fields redacted), at | append-only; **never deleted with a business** (ACC-10, owner 16 Nov 2026): when a business is deleted its rows keep, with `business_id` set to null, and the deletion's own row keeps the business id and name Members of a business read its rows except: plan saves (`billing.plan_saved`, prices and, on older rows, Zella Voice's costs), read by no member (owners read their plan through Billing); every other `billing.*` row, read only by its owners, admins and managers, never staff or viewers (owner decision, 4 Dec 2026). Restrictive policies `zella_audit_hide_plan_saves` and `zella_audit_billing_roles` (`sql/zella_plan_audit_member_reads.sql`, built, not applied; TEN-9, D-72). On the admin pages, plan save rows are shown only to a Zella Voice owner (the owner or the partner, D-72, D-80); every other admin role gets them left out of the Audit logs, its export and the business Activity tab |

---

## 8. Automation engine

### 8.1 Three kinds of automated work

| Kind | Example | Mechanism |
|---|---|---|
| **Event-triggered** | missed call → callback; booking → confirmation | database trigger or webhook writes an **event** and **work items** in the same transaction |
| **Durable future job** | reminder 24 h before; retry at next calling window | a work item with `due_at` |
| **Reconciliation / health** | calls without reports; stuck claims; provider health; tenant self-checks | scheduled jobs |

- **REQ-AUT-01 Outbox.** Every business event is written once to `events`, with an idempotency key, in the same
  transaction as the change that caused it.
- **REQ-AUT-02 Work items.** A work item has: queue, business, due time, status, attempt count, claim token,
  claim expiry, last error, idempotency key, correlation ID and cancellation reason.
- **REQ-AUT-03 Claim protocol.** Workers claim with `FOR UPDATE SKIP LOCKED`, take a batch limit, and must report
  within the claim timeout. A claim that expires **before** the dispatch boundary (REQ-AUT-06) returns the item to
  `due`; one that expires **after** it (the item is `sending`) moves to `unknown` and is reconciled before any retry
  (REQ-AUT-05). Workers never retry by themselves.
- **REQ-AUT-04 Retry policy** is per queue in the database: growing delay, max attempts, then a dead letter and an
  alert.
- **REQ-AUT-05 Unknown outcome.** If a provider call's result is lost, the item enters `unknown`. It is **reconciled
  with the provider before any retry**.
- **REQ-AUT-06 Re-check before acting.** Eligibility (business status, consent, suppression, contact hours (REQ-MSG-07),
  stop conditions, entitlements) is evaluated **at claim time**, not when the item was created, and consent, suppression
  and cancellation are checked once more **immediately before the provider call**; if that final check refuses, the
  worker does not send. The final check and the move to `sending` are **one database transaction** that locks the
  item **and the recipient's consent row** (per business, address and channel); opt-out and suppression writes take
  the same lock, so the two are serialized and neither can slip between the check and the commit. This is the
  dispatch boundary. An opt-out or cancellation committed before it stops the send. One that arrives
  after it cannot recall a send already handed to the provider: that send's result is recorded (or reconciled as
  `unknown`, REQ-AUT-05) and shown on the timeline, and the opt-out applies to everything not yet dispatched.
  Built, not applied (audit R4-1, 23 Dec 2026, `sql/zella_opt_out_at_send.sql`), for consent, suppression and cancellation. Until
  then they were checked only when a message was prepared. The one check is `zella_send_refused` (for a number that is no customer yet, by `zella_consent_latest`, the same rule as everywhere: `sql/zella_send_refused_opt_out.sql`, built, not applied); it runs in the last database step
  before each provider: `zella_log_outbound_sms` (Telnyx), `zella_email_send_begin` (Resend, after `zella_log_outbound_email`),
  `zella_business_email_mailbox_credentials` (the business's mailbox), `zella_call_attempt_begin` (Vapi) and
  `zella_meta_send_token` (Meta). The lock is on the person's phone, email and customer at that business: a send holds it alone for
  that one step, and opt-outs share it, so they never wait for each other. It is taken by triggers on `contact_consents` and on the
  do not contact boxes of `customers`, so every way of opting out is covered, an import, a merge and an erasure included. An
  opt-out waits at most for that one step, never for a provider. A refused item ends as `opted_out`: not retried, not failed,
  not billed. The six customer senders in n8n take one item at a time, so the check runs right before that item's send; for a
  mailbox, exchanging its sign in for a token still lies between the two. Business status and contact hours are still checked at
  claim and prepare time only.
- **REQ-AUT-07 Cancellation.** Work items are cancelled by the events that make them irrelevant: a booking moved or
  cancelled, a reply received, an opt-out, a rule disabled, the business paused. Cancellation also reaches **claimed**
  items not yet past the dispatch boundary (REQ-AUT-06) and voids their claim token, so the worker's final check
  refuses. Every cancellation stores its reason.
- **REQ-AUT-08 Visibility.** Every work item and its outcome is visible to the business (on the customer timeline
  and the relevant page) and to platform operations.

### 8.2 Work item lifecycle

```mermaid
stateDiagram-v2
  [*] --> scheduled
  scheduled --> due: due_at reached
  due --> claimed: worker claims
  claimed --> sending: final check passed (dispatch boundary)
  sending --> succeeded: provider accepted
  sending --> due: provider refused, retry later
  sending --> unknown: result lost or worker stopped
  claimed --> skipped: rule said no (reason)
  claimed --> dry_run: live switch off
  unknown --> succeeded: reconciled
  unknown --> due: reconciled as not done
  claimed --> due: failed, retry later
  claimed --> due: claim expired before sending
  claimed --> dead_letter: retries exhausted → alert
  scheduled --> cancelled: made irrelevant (reason)
  due --> cancelled
  dead_letter --> due: person retries
  succeeded --> [*]
  skipped --> [*]
  dry_run --> [*]
  cancelled --> [*]
```

### 8.3 Waking workers (dispatcher)

```mermaid
flowchart LR
  ins["New row in one of the<br/>eight queue tables"] -. "zella_kick_dispatch trigger:<br/>built, not applied, created off" .-> kick["At most one kick<br/>every 2 seconds"]
  job["zella_dispatch scheduled job,<br/>once a minute (safety net):<br/>switched off in production"] -. "only once the owner switches it on" .-> disp
  kick --> disp["zella_dispatch_n8n()"]
  disp --> sw{"Master switch<br/>n8n_dispatch_enabled on?"}
  sw -- no --> idle(["No wake up"])
  sw -- yes --> due{"This queue has due work?"}
  due -- no --> idle
  due -- yes --> wh["Call that queue's n8n webhook"] --> wk["Worker claims, acts and reports (8.2)"]
  bo["Back off: 8 seconds after a call,<br/>15 minutes for a queue whose count doesn't fall"] -.- disp
```

- **REQ-AUT-10** Workers are woken when work is due (on insert of due work, and once a minute as a safety net). The
  database calls the worker webhook only if that queue has due work.
- **REQ-AUT-11 Back-off without starving new work.**
  - A queue is "stuck" only when its **oldest due item has not changed** across N wake-ups **[D-22]**.
  - A stuck queue is woken less often, but any **newly due item** wakes the worker immediately.
  - The stuck item is also alerted and, after its retries, dead-lettered.
- **REQ-AUT-12** A master switch stops all worker wake-ups; each queue has its own switch.
- **Wake on insert (REQ-AUT-10), how it is built.** `zella_kick_dispatch()` runs AFTER INSERT on the eight queue tables
  (`automation_events`, `followup_tasks`, `staff_notifications`, `appointment_reminders`, `meta_events`, `meta_outbox`,
  `website_pages`, `website_sources`) and calls the dispatcher `zella_dispatch_n8n()`, which still calls a workflow only
  when its queue has due work and honours the master switch `n8n_dispatch_enabled` (REQ-AUT-12). At most one kick every
  2 seconds; a follow up due later doesn't kick (the once a minute safety net, the `zella_dispatch` job, wakes it). A
  kick never blocks or fails the save: errors are caught, the kick row is taken with SKIP LOCKED, and the kick gives up
  after a 2 second lock wait. The triggers are created switched off, like `zella_kick_platform_emails` (§14.4): switching
  them on is a live switch for the owner. Source: `sql/zella_event_dispatch.sql` (built 26 Nov 2026, not applied).
  Known gap: the dispatcher's back off (8 seconds after a call, 15 minutes for a queue whose count doesn't fall) also
  holds back a newly due item, so REQ-AUT-11's "any newly due item wakes the worker immediately" is not met yet.

### 8.4 Automation catalogue (target)

| # | Automation | Kind | Trigger | Main checks at claim | Action | Stop / cancel | Visible in |
|---|---|---|---|---|---|---|---|
| A1 | Inbound call handling | event | call arrives | number → business; business live | AI receptionist | — | Calls |
| A2 | Missed-call callback | event → work | call classified missed (§12) | consent, suppression, calling hours, already handled? | AI or staff callback sequence | reply, booked, opt-out, staff closed | Callbacks |
| A3 | Missed-call text | event → work | missed call | SMS consent; sent immediately (a reply to the caller's own action); one per missed-call follow-up | text | reply, callback reached | Callbacks, timeline |
| A4 | Lead intake | event | lead source webhook / form / staff | source auth, dedupe | create or update lead, assign | — | Leads |
| A5 | Lead call sequence | work | new eligible lead | §13.5 stop conditions, consent, calling hours | outgoing call attempts | §13.5 | Leads, Callbacks |
| A6 | Lead follow-up message | work | attempt outcome rules | consent per channel and purpose | SMS / email | reply, resolved | timeline |
| A7 | Booking confirmation | event → work | appointment booked | consent | message | cancelled | appointment |
| A8 | Reminders | work | appointment start minus offsets | still booked, consent, reminder window 07:00–21:00 (REQ-MSG-07) | message | moved, cancelled | appointment |
| A9 | Reschedule / cancellation confirmation | event → work | appointment changed | consent | message | — | appointment |
| A10 | Check-in reminder (**later phase**, with self check-in) | work | before start | still booked | message with check-in link | checked in, cancelled | appointment |
| A11 | No-show follow-up | event → work | marked no-show | policy | message or call | rebooked | timeline |
| A12 | Post-visit follow-up / feedback | work | marked completed | industry policy, one check-in per visit | message or draft | — | timeline |
| A13 | Review request | work | completed + review link | classification [D-16] | message | — | timeline |
| A14 | Waitlist offer | event → work | slot freed | next eligible entry | offer with link | accepted, expired, slot gone | Waitlist |
| A15 | Callback reminder (staff) | work | callback due soon | still open | staff notification | done | Callbacks |
| A16 | Overdue alerts | schedule | callbacks or leads past due | still open | escalate to assignee, then owner | done | Callbacks, Leads |
| A17 | Staff notifications | event → work | anything needing a person | member preferences | email / SMS / in-app | read | Notifications |
| A18 | Daily summary, weekly review, scheduled reports | schedule | business local time | has content | email | — | Reports |
| A19 | Knowledge readiness | event → work | item saved | — | validate → ready | edited again | Knowledge |
| A20 | Knowledge gap handling | event | unanswered question | — | gap + optional AI draft for approval | answered | Knowledge |
| A21 | Calendar sync | event → work + schedule | booking change; periodic busy pull | connection healthy | push event / pull busy | disconnect | Integrations |
| A22 | Provider health | schedule | — | — | test each provider | — | Admin |
| A23 | Call reconciliation | schedule | call without final report | — | fetch provider record | reconciled | Calls (admin) |
| A24 | Usage metering | event | call finalised | — | ledger entry | — | Billing |
| A25 | Thresholds and plan limits | schedule + at use | usage | the business's plan (REQ-BIL-08); defaults until plans exist | warn / limit humanely; never cut a live call | — | Billing |
| A26 | Payment policy | event + schedule | payment failed | grace policy | warn → read-only → suspend | paid | Billing |
| A27 | Spam scoring and response | event | call/text/email/booking | — | score, restrict temporarily, notify | allow-listed | Spam |
| A28 | Industry rules | event + schedule | record status, due dates, stale records, seasonal, service due | policy | task / message / draft | — | Automations |
| A29 | Retention and deletion | schedule | data past retention | legal hold | delete or anonymise | — | Admin, audit |
| A30 | Data-rights requests | event + schedule | request created | identity verified | export / delete within deadline | done | Admin |
| A31 | Setup / trial / renewal nudges | schedule | — | — | owner notices | done | — |
| A32 | Self-checks | schedule | — | — | tenant isolation and permission tests on live metadata | — | Admin alerts |
| A33 | Growth: prospect follow-up | event → work | Zella Voice website lead | prospect consent | sales task / email | converted, opted out | Growth (platform only) |

**Calendar links are set by calendar sync only** (owner, 4 Dec 2026; replaces CodeRabbit PR #210): trigger `zella_appointment_link_guard` refuses a signed in member's write that sets an appointment's `external_event_id`, or changes an existing appointment's `id` or `business_id` (`CALENDAR_LINK_SERVER_ONLY`); a member can still choose a new appointment's `id` when creating it, so calendar sync can never be pointed at an unrelated event in the business's calendar. It doesn't depend on the column list, so later columns (the Locations work's `location_id`) are unaffected; calendar sync still saves the event id; the n8n calendar workflow is unchanged (`sql/zella_calendar_link_guard.sql`, built, not applied). It covers writes from the moment it is applied; event ids stored before are checked with the read only, counts only `tests/calendar_link_guard/pre_apply_check.sql` before applying, and a person looks at any it counts.

**A calendar event is verified before it is changed or deleted** (owner decision D-120, 5 Dec 2026; replaces CodeRabbit PR #251): before the Calendar Sync workflow updates or deletes a Google or Outlook event it stored for a booking, it reads that event back from the business's own connected calendar with that connection's token (`calendar-sync-plan.js` `verify_url`, addressed inside the connected calendar, never Graph's mailbox-wide `/me/events/{id}`) and checks it in `calendar-sync-verify.js`: the same event id and Zella Voice's marker for that appointment (`zella_appointment_id`). Anything it can't verify (another event, no marker or another booking's, an error or no answer) is refused: nothing is changed and the queue item fails with `calendar_event_not_verified`, retried and then alerted by `zella_finish_calendar_sync` as before. An event already gone from that calendar (404, 410, or a Google event marked cancelled that is still ours) finishes a delete as done and refuses an update. The change itself is addressed inside the same calendar. Tests: `n8n/test.mjs` (calendar verify, D-120).

---

## 9. Communication core

### 9.1 Channels

| Channel | Inbound | Outbound | Provider | Status evidence available |
|---|---|---|---|---|
| Voice | calls to the business number | callbacks, lead calls | Vapi + carrier numbers | ringing, answered, end reason, duration; voicemail detection only if the provider reports it |
| SMS | replies, STOP/HELP | service and marketing texts | SMS provider (Telnyx planned) | accepted, sent, delivered/failed (delivery receipts required: REQ-MSG-12) |
| Email | replies | service and marketing emails | Resend | accepted, delivered, bounced, complained |
| Web links | reschedule, waitlist, check-in, unsubscribe, continue plan | — | web app | clicked, used |
| Staff notifications | — | in-app, email, SMS | same | read (in-app) |
| Human transfer | — | warm or cold transfer to authorised numbers | voice provider | connected, failed, no one available |
| Messaging apps (WhatsApp, Instagram, Messenger) | messages to the business's connected accounts | replies and approved templates | Meta [D-39] | sent, delivered, read (where the provider reports it) |
| Owner push | — | urgent staff alerts (§28, REQ-MOB-01) | Web Push [D-40] | accepted by the push service only |

### 9.2 Every outbound contact passes the same path

```mermaid
flowchart LR
  e[Event or schedule] --> w[(Work item)]
  w --> c[Claim]
  c --> p{{Contact policy engine<br/>REQ-MSG-01}}
  p -- no --> s[Skipped + reason]
  p -- needs a person --> d[Draft for approval]
  p -- yes --> t[Template / script<br/>filled and checked]
  t --> l{Live switch?}
  l -- off --> dr[Dry run recorded]
  l -- on --> pr[Provider]
  pr --> st[Status events → honest status]
  st --> tl[Timeline + CRM page]
```

### 9.3 Contact policy engine

**REQ-MSG-01:** one database function decides, for (business, customer or address, channel, purpose, kind),
whether contact may happen **now**. It returns allow, deny (with reason), defer-until (with time) or draft-required.
It checks, in order:

1. Business status (live, not paused or suspended) and the channel's live switch.
2. Suppression list (opt-out, invalid, bounced, complaint, legal).
3. Consent for the channel **and purpose** (service vs marketing), with evidence.
4. Industry policy (sensitive industries: drafts, no relationship-revealing previews).
5. **Frequency (REQ-MSG-08), two layers:**
   - **Plan limits (commercial):** the business's plan sets the quantities, such as call attempts per sequence,
     callbacks, minutes and messages (REQ-BIL-08).
   - **Platform contact ceiling (protective):** the most any single customer can be contacted, set by the Zella Voice
     owner and never raised by a plan [D-38]. It covers attempts per sequence, unprompted messages per day and
     check-ins per visit.
   - The effective limit is the **lower** of the two.
   - **Where a business's plan sets no value for these contact limits**, these defaults apply:
     - at most 2 call attempts per sequence, each followed by at most one message;
       The 2 call attempts are enforced for every business (owner decision PL2, 5 Dec 2026, D-103): no screen offers
       3 tries, a saved or default 3 is kept at 2, and every callback stops after its second attempt
       (`sql/zella_call_attempts_cap.sql`, built, not applied).
     - one unprompted message per customer per day per business;
     - one after-visit check-in per visit.
       Enforced for every business, whatever its saved setting (owner decision PL7, 5 Dec 2026, D-104): the message
       policy's "after every visit" choice is removed and a second check-in for the same visit is skipped with its
       reason, including after an industry "after a visit" automation's check-in, which now carries its visit, and
       after a work order's or job's "service completed" check-in, which carries the booking linked to it
       (`appointments.record_id`); a draft that asks for a review stays a review request whatever its link becomes
       (`message_drafts.review_request`) (`sql/zella_checkins_one_per_visit.sql`, built, not applied).
   - Replies to the customer are never capped.
6. Stop conditions of the sequence (reply received, resolved, booked, closed).
7. **Contact hours (REQ-MSG-07)**, on the **business's own clock** (the location's when it has one; owner, 2 Dec 2026,
   decisions AA20 and AA21, D-03, `COM-3`), with a night check on top: when the recipient's own time zone is known (the
   zone stored on their customer record; an area code is only an estimate and is not used), nothing reaches them before
   07:00 or after 21:00 there. Replies and messages caused by the customer's own action skip the night check (AA25).
   Outside its window an item moves to the next allowed time and is never dropped, except an appointment reminder,
   whose planned time moves only earlier (below). When no allowed time exists at all, the item is
   skipped as `no_allowed_time` with one staff task (AA26, `AUT-4`). Calls keep 08:00–21:00 in the called person's
   zone (the customer's, else the business's). One database function decides every case, `zella_contact_window`
   (§9.6). Where a business is in message only (§18.5a), that check comes before the window and nothing automated
   goes out at any hour; the order of every check is in §18.5a, "Message only and contact hours together":

   | Contact | Allowed window | Outside the window |
   |---|---|---|
   | Calls (callbacks, lead calls) | the business's opening hours; businesses open 24/7 use 08:00–21:00 unless they set a narrower permitted window | wait for the next opening |
   | Replies, and messages caused by the customer's own action (answers to their texts, missed-call text, booking confirmation) | immediately, any time, no night check (AA25) | — |
   | A new text a person writes (the customer hasn't written in the last 24 hours and nothing of theirs is unanswered; D-373) | 09:00–19:00, night check on top | scheduled for the next opening of the window (`send_after` on the text) |
   | Follow-up text or email after a call attempt | the same window as calls | sent at the next opening |
   | Appointment reminders | 07:00–21:00 | when planned, moved only **earlier** to an allowed time after now and before the visit (for example to 20:00 the evening before); when prepared late (the worker ran after its due time), it waits for the next allowed time before the visit (owner, 3 Dec 2026); when no such time remains before the visit, skipped with the reason `no_time_before_visit` (AA22) |
   | Other service messages (reschedule/cancellation follow-ups, post-visit, feedback, waitlist offers) | 09:00–19:00 (waitlist offers for a slot within 24 h: immediately when it is 07:00 to 21:00 in the customer's time zone, or the business's when the customer's isn't known, otherwise at 07:00 there (owner, 3 Dec 2026); for a later slot 09:00–19:00) | next window |
   | Marketing (reactivation, promotions, cross-sell) | 09:00–19:00 | next window |

   The calling window must also satisfy US calling-time rules (federal and state) for the called person's local time;
   counsel confirms which call types they cover [D-04]. Emergency inbound availability **never** grants permission for
   outbound calls.
8. Plan limits (REQ-BIL-08): enforced from the business's plan (§17). Contact limits without a plan value use the
   defaults in item 5. Minutes, texts, emails, seats, phone numbers and locations have **no default**: Create Business
   step 11 requires a value for each, and a business cannot go live without them (REQ-BIL-01).
9. Template completeness (no unfilled placeholders).

**REQ-MSG-02 Opt-outs are immediate and cross-channel by purpose:**
- A STOP reply suppresses SMS for that business.
- "Don't call me" suppresses calls.
- An email unsubscribe suppresses marketing email.
- "Do not contact" suppresses everything.

Opt-outs cancel, at once, the pending and claimed work items and open sequences that the opt-out covers: same business,
same customer or address, same channel, and the same purpose (an email unsubscribe cancels marketing email only;
service messages such as booking confirmations continue; "do not contact" covers everything). The only send an
opt-out cannot stop is one already past the dispatch boundary when it arrived (REQ-AUT-06); its result is recorded.
Built, not applied (`zella_opt_out_cancel`, `sql/zella_opt_out_at_send.sql`): reminders and follow-ups, waiting or claimed, callbacks
(calls), and typed and social replies still queued. A waiting service message whose person can still be reached the other way goes
that way (a text by email, for example), as the claims already did; a reply to a text, an offer by text and marketing end. An
item handed to a provider, or held as unknown, is left alone. Opting in again never brings a cancelled item back. If ending the
waiting work fails, the opt-out still stands, the last check still refuses each item, and one alert is raised.

### 9.4 Templates and scripts

- **REQ-MSG-03** Templates are versioned per business, with industry defaults. Placeholders are typed; a missing
  value blocks the message.
- **REQ-MSG-04** Every message identifies the business and says how to stop (SMS) or unsubscribe (marketing email).
  For texts (owner, D-245, 6 Dec 2026, and D-250, 7 Dec 2026; `sql/zella_sms_stop_line.sql`): only our exact standard
  line counts, word for word: `zella_sms_stop_line(locale)` (" Reply STOP to opt out." or " Responda STOP
  para cancelar."), and `zella_sms_has_stop_line(body, locale)` is true only when the text holds the exact line of
  either language (D-251), only as its own sentence: after the start of the text, a line end (CRLF, LF or a lone CR; spaces or tabs may follow it), or ". ! ?" and a space, and before the end of the text or whitespace (coordinator's ruling on #727), so "Don't Reply STOP to opt out." is not it (`zella_sms_stop_line_at`, the one rule for the check and the fit). A
  missing line is added after a space when the text ends with ". ! ?", else on its own line (`zella_sms_add_stop_line`). Any other wording ("You must not text STOP", "Don't reply STOP", a business's own "Reply STOP to stop",
  other case) is not the line; there is no phrase detection. Templates resolve the default locale by design (owner,
  D-251, 7 Dec 2026: the AI adapts the language to the customer, not the template); templates add a missing line
  in English; typed inbox replies use the business's language until the customer-language follow-up (remembering each customer's language for AI replies and the stop line). Template saves are never refused for a
  missing line (the admin functions' earlier marketing-only `SMS_NEEDS_STOP` refusal is removed); where every template
  text is read for sending and previewed (`zella_resolve_template`) a text without the exact line gets it added, and one
  with it never gets a second. The outbound log (`zella_log_outbound_sms`) refuses a customer text without the exact
  line of either language (`SMS_NEEDS_STOP`). A typed inbox reply gets the line at most once per business, number and
  the business's local day (counted only once a reply with the line was sent or delivered, which confirms the day's row; until then every reply carries it), in the business's language (`zella_sms_stop_line_days`, race-free; the day row names the
  reply that reserved it (a foreign key with `business_id` to a unique key `sms_messages (business_id, id)`, `TEN-5`),
  and only that reply, if it doesn't go out (failed, blocked, a dry run, any status but queued, sent or delivered),
  releases the day, so the next reply carries the line; a later reply that carried the line itself and failed releases
  nothing; it keeps only a keyed hash of the business id and the number, never a plain hash a guess could reverse:
  `zella_contact_key`, an HMAC-SHA256 keyed with the vault secret `zella_contact_hash_key` that the owner enters before
  applying (owner, D-249, 7 Dec 2026; `sql/zella_contact_key.sql`, one server-only helper shared with #726's held lead
  key, ARC-7); with no key every typed reply carries the line and no day is written, and days older than two are purged
  on the business's next write). Member alert texts are exempt. **Applied 7 Dec 2026:** `sql/zella_contact_key.sql`
  (card 727-0b, after the owner added the vault secret, card 727-0a) and `sql/zella_sms_stop_line.sql` (card 727-1,
  migration log 20261207185529); card 727-0c (the index prebuild) was skipped, so the file built the
  `sms_messages (business_id, id)` key itself. A text is at most 1600 characters and the line is never
  cut: `zella_sms_fit` keeps a longer text's last exact line whole wherever it sits (with a confirmation code sentence
  just before it), moves it to the end and shortens the rest with three plain dots, where the rendered text is prepared
  (`zella_prepare_sms`), previewed and logged; longer saves and typed replies are refused.
- **REQ-MSG-05** Outbound call scripts are approved guidance per business and purpose, not free-form prompts. The
  AI follows the business's script.
- **REQ-MSG-06 Protected template content.**
  - Businesses can edit tone, wording, greetings, appointment details and other permitted content of every
    confirmation, reminder and follow-up (text and email).
  - Protected fields cannot be removed: business identity and disclosure, STOP/opt-out instructions, unsubscribe
    links, and provider and carrier compliance fields.
  - Templates are validated on save **and** before every send; a template missing mandatory language cannot be
    saved or sent. The one exception is a text's stop line (owner, D-250, 7 Dec 2026, replacing the save refusal of
    D-245): only the exact standard line for its language counts, word for word, and a text without it is never
    refused on save; the line is added at send time and in the preview.

### 9.5 Honest status model

```mermaid
stateDiagram-v2
  state "Provider accepted" as accepted
  state "No answer or busy" as noanswer
  state "Voicemail or machine" as machine
  state "Not sent (test mode)" as testmode
  [*] --> Scheduled
  Scheduled --> Queued: due
  Queued --> Attempting: claimed
  Attempting --> accepted: provider took it
  Attempting --> Failed: provider refused
  Attempting --> Unknown: result lost
  Unknown --> accepted: reconciled
  Unknown --> Failed: reconciled as not done
  accepted --> Delivered: delivery receipt (text or email)
  accepted --> Failed: provider reports a delivery failure or bounce
  accepted --> Ringing: call
  Ringing --> Answered: picked up by a person or a machine
  Ringing --> noanswer: not picked up
  Answered --> machine: provider classified a machine
  Scheduled --> Cancelled: no longer needed (reason)
  Attempting --> Skipped: a rule said no (reason)
  Attempting --> testmode: live switch off
```

| Status | Meaning | Proof required |
|---|---|---|
| Scheduled | waiting for its time | — |
| Queued | due, waiting for a worker | — |
| Attempting | claimed, being sent or dialled | claim |
| Provider accepted | provider took the request | provider ID |
| Ringing | call ringing | provider event |
| Answered | the call was picked up (by a person **or** a machine) | provider event |
| No answer / Busy | not picked up | provider end reason |
| Voicemail / machine | provider classified it as a machine | provider classification. Never inferred |
| Delivered | handset or mailbox confirmed | provider delivery event |
| Failed | provider refused or failed | provider error |
| Unknown | result lost; being reconciled | — |
| Cancelled | no longer needed (reason) | — |
| Skipped | a rule said no (reason) | — |
| Not sent (test mode) | live switch off | — |

- **REQ-MSG-10** These labels are defined once and used everywhere: the CRM, the admin, exports and the AI's own
  summaries.
- **REQ-MSG-11** "Answered" never means "contacted". "Contacted" is a **conversation outcome** (§13.6).
- **REQ-MSG-12** SMS delivery receipts and email events update message status. Without a receipt, the UI shows
  "Sent", never "Delivered".

---

# Part C: Journeys

### 9.6 Time zones: the business's clock (owner decisions AA20, AA21, AA22, 2 Dec 2026)

Every automation is planned on the business's own time zone, or the location's when it has one (`DB-10`). The database
clock is UTC; nothing reads `current_date` or `date_trunc(..., now())` for a business's day, week or month.

| Function | What it decides | File |
|---|---|---|
| `zella_subject_time_zone(business, location)` | **The one time zone lookup** (`ARC-7`): the business's zone, or America/New_York when it has none or an unknown one | `sql/zella_contact_window.sql` |
| `zella_contact_class(channel, kind)` | which `COM-3` window a contact keeps: call, call_followup, reminder, service, marketing, prompt (at once, night check on top), immediate (replies); `zella_contact_next` also takes offer (waitlist offers within 24 hours: at once, night check in the customer's zone or else the business's) | same |
| `zella_contact_next(class, business, customer, at, location, start, end)` | the earliest allowed moment at or after `at`: the class's window on the business's clock (`start`/`end`: an automation's own window, calls included; for service and marketing it only narrows 09:00–19:00; a business open 24/7 calls 08:00–21:00 and skips its closure days), then the customer's night check, repeated until both hold; never earlier. **Null when no moment fits**: the hours never meet the customer's 07:00–21:00, or the business has no open time in the next 60 days (full-day closures). The claims decide with this one | same |
| `zella_contact_window(...)` | the planners' form: the same answer, or `at` itself when `zella_contact_next` is null. That fallback is **not** an allowed time: the claim's `zella_contact_next` returns null for it and the item ends as `no_allowed_time` | same |
| `zella_business_local_now`, `zella_business_today`, `zella_business_moment` | the business's wall clock, its today, and a local time back to an instant (23- and 25-hour days exact) | `sql/zella_business_clock.sql` |
| `zella_performance_review_range(business, from, to, days)` | the performance review's numbers between two instants (server only; the weekly review asks for its completed local week) | same |
| `zella_business_month` | the business's calendar month (usage, AI caps) | `sql/zella_usage_month.sql` |

Who uses them: every producer that plans a callback, lead call, follow-up, offer or reminder; every claim that hands
work to n8n (`zella_claim_callbacks`, `zella_claim_followup_calls`, `zella_claim_followup_tasks`,
`zella_claim_followup_texts_base`, `zella_claim_followup_emails_base`, `zella_claim_reminders`); `zella_prepare_sms`
for marketing (outside its window: `outside_contact_hours`, and `zella_skip_followup_task` moves the task, never drops
it). Waitlist offers for a slot within 24 hours go at once, but only 07:00–21:00 in the customer's zone, or the
business's when the customer's is unknown (class `offer`, owner decision 3 Dec 2026); the time to answer starts when the text is sent and ends by
the slot's start. An offer whose text could only go once the slot has started is not sent (skipped
`offer_no_longer_open`; the expiry job hands the slot on), and `zella_offer_slot` counts only offers it makes, so a
customer who can't be reached in time does not use up the business's offer limit. An entry offered again cancels its
earlier offer's text still waiting (`offer_replaced`). The claim reads the offer only within the task's own business
(`TEN-3`) and checks the slot's start on the clock after the offer's lock.
Owner-facing jobs act in each business's own hour from the hourly group: KPI check, trials, renewals, setup,
failed messages, data-rights and reconnect notices at 08:00 (failed messages counted from yesterday's 08:00 to
today's, local); integration reminders and gap reports Monday 08:00 (a missed or failed integration reminder is made
up later that week, 08:00–20:59 local); the weekly review Monday 00:00 (the completed Monday-to-Sunday week, local
midnight to local midnight), emailed from 08:00. The spam weekly report uses the
business's week. Times in customer messages name the business's zone (for example "10:00 AM EST") when the customer's
own zone is known and different (n8n `sms-plan.js`, `email-plan.js`, `sms-task-plan.js`, `call-plan.js`; the claims
put `customer.timezone` in the payload). A claim moves work whenever its allowed time is later than now, even by seconds;
nothing is handed to n8n before its window opens. The no-show follow-up keeps its automation's own window
(`window_start`, `window_end`, default 09:00–19:00) for calls, texts and emails, when queued, claimed and retried. The receptionist says an order's day in the business's zone
(`zella_store_lookup_begin` returns `timezone`; `voice-rules/orders.ts`). A business's zone must be one Postgres knows
(trigger `zella_business_timezone_check`, `BAD_TIMEZONE`).

Replies to the customer's own message and confirmations of a booking they just made go at once, at any hour (AA25).
When a business's allowed hours never overlap the customer's 07:00–21:00, or it is closed for longer than the 60-day
search, `zella_contact_next` finds no time: the
claim ends the item as skipped (a callback: `needs_review`, no automated call) with the reason `no_allowed_time`, and
`zella_contact_no_time` opens one staff task for it (AA26, `AUT-4`).

**Locations merge (`claude/locations-backend`).** That branch's `zella_appointment_time_zone(appointment)` is not
merged here and its logic is not copied. At merge:
1. Replace the body of `zella_subject_time_zone(p_business, p_location)` (a new migration, version-guarded on this
   file's md5) with: when `p_location` is not null and belongs to `p_business`, `zella_location_effective(p_location,
   'time_zone') #>> '{}'` if Postgres knows it; else the business's zone as now. Keep the signature.
2. Make `zella_appointment_time_zone(a)` a one-line wrapper: `zella_subject_time_zone(a.business_id, a.location_id)`,
   so there is still one lookup.
3. Pass the row's location where there is one: `callbacks.location_id` (`zella_create_callback`, `zella_claim_callbacks`,
   `zella_record_callback_attempt`, `zella_reschedule_callback`, `zella_update_callback`), `appointments.location_id`
   (`zella_schedule_reminders`, `zella_claim_reminders`, `zella_appointment_after`, `zella_queue_no_show_followup`,
   `zella_handle_staff_unavailable`, `zella_offer_slot`) as the `p_location` argument of `zella_contact_window` and
   `zella_subject_time_zone`. Tasks without a location keep the business's zone.
4. `zella_business_open` and `zella_available_slots` still read the business's hours; switching them to the
   location's hours is the locations branch's own change (REQ-LOC-07).
5. `sql/zella_overnight_hours.sql` builds the open time from `zella_open_ranges(business, from_day, to_day)`; the
   locations branch's hours (which refuse `closes <= opens`) adopt it for a location's hours, so past-midnight hours
   work there too.

**Dates and times shown and stored (date and time zone review, F1 to F24; AA23, AA27, 2 Dec 2026).** Seven files,
built, not applied, each version-guarded with an exact rollback, tested by `tests/datetime/run.sh` (both session zones,
UTC and Pacific/Honolulu). Generated from `sql/generators/datetime/` (exact text edits on the live bodies, md5s measured in a scratch copy of its own per run, dropped however the run ends and named on stderr if it can't be; each predecessor's text and md5 read in one query; one run at a time per checkout, each file written under its own name and put in place, with its rollback, only after this run's migration applied to the base; psql never inherits `PGHOSTADDR` or `PGSERVICE`; every migration and rollback accepts only a whole state, applied with all its helpers or not applied with none of them, and refuses anything in between (`VERSION_MISMATCH`, `ROLLBACK_DRIFT`), so a helper that existed before is never adopted and then dropped; before the base is touched, an intent (`sql/rollback/<name>_rollback.sql.publishing`: the base and both renames) is written whole (a synced file renamed into place); the next run reconciles any intent left behind, applying the pending migration to its base again (a no-op once applied) and then putting both files in place, and clears pending files that have no intent; `tests/datetime/gen_test.py`). The slot checks in `tests/datetime/run.sh` run in the coming year, counted from its spring-forward and fall-back Sundays, because the slot search starts at `now()`:

| File | What it adds or changes |
|---|---|
| `zella_ai_dates.sql` | `zella_when_words(at, tz, with_time)`, `zella_local_words`, `zella_zone_place`: "Feb 1, 2027 at 9:00 AM, Chicago time" (AA27), the one way the database writes a moment in words; a time in the repeated hour of a fall-back night also names its offset ("1:30 AM, New York time (UTC-04:00)", from `zella_utc_offset(at, tz)`), and a fixed-offset zone is named by its real offset (`Etc/GMT+5` is "UTC-05:00"); `zella_offset_instant(text)`: an ISO time only with Z or an offset. The per-call prompt (`zella_brain_prompt`) says "TODAY: It is Sunday, Mar 14, 2027 at 4:05 PM, Los Angeles time"; `zella_ai_booking` and `zella_ai_manage_booking` refuse a `start` without its offset (need_info), and so does the tool check (`_shared/vapi-brain-tools.js`). A party too large for the AI gets no slots, so check_availability tells it the asked day's offset to give with the preferred time; on a day the clock changes inside it (its midnight is skipped, as in Santiago, or happens twice, as in Havana, or its offset changes before its end; the day before a skipped midnight has one offset all day), a message for the team instead |
| `zella_calendar_all_day.sql` | `zella_replace_calendar_busy`: an all-day event (n8n sends its days; an Outlook one read back in the zone it was made in, `calendar-pull-map.js`) blocks local midnight to local midnight. It checks no membership: only `service_role` (the Calendar Sync worker) may run it, and the suite checks that grant. When an Outlook event's zone can't be read (a custom zone, or none) and its UTC time could be either of two days, the mapper blocks both, never only the eastern one; over 500 events it merges the timed ones exactly first and keeps all-day events as their days when that fits, widening them only when it doesn't. The mapper reads an Outlook all-day event's days in its current zone when Graph sends one; otherwise (the zone it was made in may be stale) the UTC time of day decides, and between 10:00 and 12:00 UTC, where either day is possible, both are blocked. It fails the refresh when a bound can't be read, and over 500 events merges overlapping all-day spans as days before any widening. When a business's time zone changes, the trigger `zella_business_timezone_calendar` (`zella_calendar_timezone_refresh_trg`) moves its calendar all-day blocks by calendar date to the new zone's midnights in the same transaction (a midnight the old zone skipped, stored as 01:00, keeps its date; a bound an older writer stored at a UTC midnight is read as that UTC date) (availability is right before any pull, and after a failed one; timed events are untouched) and marks its active calendar connections due, so the next pull confirms them; a pull claimed before the change no longer clears that marker when it completes (only a marker its claim leased into the future is cleared). Over 500 entries, all-day spans must end after they start (else the refresh fails), stay their own days, and only timed blocks are joined; the days are widened only when 500 or more separate day spans remain. **Deploy order:** apply this file before the mapper goes live (the old function reads bare dates in the session's zone); roll the mapper back before this file |
| `zella_overnight_hours.sql` | `business_hours`: `closes <> opens` (an earlier closing time is the next morning; 23:59 is midnight); `zella_open_ranges` (a `tstzmultirange` of the instants the business is open, closures included, every day of the window read) from `zella_wall_instants` (a wall-clock range as instants, split at the offset change); slots are checked in elapsed time and next_open is the first open instant in UTC order, so the repeated hour counts once each; slots, open or closed, and saving hours work across midnight and from Saturday into Sunday; an opening at 24:00 is refused. Hours belong to the day they start on (owner decision, 3 Dec 2026): a closure replaces that day's own hours with its special hours ("Closed all day": none), and the night before still runs past midnight into it (Friday 18:00 to 02:00 is open at 01:30 on a closed Saturday); several special hours on one day all apply (the latest opening to the earliest closing). The offset change is found to the microsecond. A picked skipped wall time is read forward, a repeated one is the second (as Postgres and `lib/time.js zoneInstant` read it). Every zone here comes through `zella_subject_time_zone` (owner decision, 4 Dec 2026): a stored zone Postgres doesn't know falls back to the platform default instead of breaking a slot search or an open check. `zella_business_open` and `zella_open_ranges` refuse a signed-in caller who is neither a member nor an active Zella Voice admin (server calls have no session). Days are counted as dates (date + integer), whatever the session's zone. **Deploy order:** apply this file before the web release whose hours message says an earlier closing time means the next morning; roll the web app back before this file |
| `zella_money_dates.sql` | billing emails and notices, cancellation, deletion and retention dates on the business's clock; `zella_auto_reload_spent(business, at)` (the monthly auto-reload cap counts the business's month, from its first instant: a month-start midnight that happens twice counts from the first); an invoice period across New Year names both years; a pack receipt's date is the day it was paid on the business's clock (`settled_at`, which is the verified Stripe event's time, never later than now, else `purchased_at`); the trial-end notice promises a card charge only for `charge_automatically`, and names the invoice to pay for `send_invoice` |
| `zella_owner_dates.sql` | time-off notices, note stamps, a day's end at the next local midnight (daily report, Your day, table board), order lookup days; each business's zone for "Your day" through `zella_subject_time_zone` (a stored zone Postgres doesn't know falls back instead of stopping the run); the table board's list ends at local midnight while a table's state still looks 30 minutes ahead across it; the reservations a table's 30-minute look ahead reaches past midnight come back separately (`after_midnight`), so the table panel can still seat or move them; the daily report and table board read the zone through `zella_subject_time_zone` too; the order lookup report reads the zone directly once and works out its first day once per call (today from the business clock), and `p_days` is the last `p_days` calendar days on the business's clock, today included (owner decision, 3 Dec 2026), whatever the session's zone: a lookup counts when its business date, the one it is grouped by, is that day or later, so a repeated midnight loses nothing |
| `zella_date_cosmetics.sql` | `appointments.timezone` set from the business on insert and on a move, and follows it (trigger `zella_appointment_timezone`, `zella_business_timezone_follow`); labelled double-booking note; `zella_rate_limit_day` (60 invitations a business day, one counter per business date) |
| `zella_display_timezone.sql` | `profiles.display_timezone` (nullable, checked, `BAD_TIMEZONE`), `zella_save_my_display_timezone` (one upsert), `zella_my_profile` returns it; a reapply never takes over a column or trigger of those names with another definition (VERSION_MISMATCH). **Display only** (AA23, `PRV-1`): no rule reads it |
| `zella_american_dates.sql` | the last day-before-month texts (milestones, the moments notice, the dispute alert) in American order (AA27); no public function formats a date day first; the dispute alert's respond-by always names its UTC offset ("1:30 AM, Los Angeles time (UTC-08:00)", `zella_local_words` and `zella_utc_offset`), so a time in the repeated hour is one instant |

In the web app, `web/src/lib/time.js` is the one formatter: every moment is formatted with an explicit zone
(`formatInstant`, `formatWords`, `formatCalendarDate` for date-only values, `zoneMidnight`, `dayRangeOf`,
`daysBackStart`, `zoneInstant` for pickers). Three zones: the business's clock (business screens pass it; "today",
totals, pickers); the screen zone (settings and billing: the open business's zone, else the viewer's; labelled "ET");
the viewer's zone (`profiles.display_timezone`, else the device): "your time" beside a business time only when the
clocks differ, and the platform admin's times, labelled. A profile answer is applied only when no zone was set since its request started
(`applyProfileZone` with `viewerRevision`); a save is reported only when its answer says what was saved
(`savedZoneFrom`); the admin starts on the device zone until the signed-in person's profile loads. Date editors keep the
zone their fields were filled in; screens whose day bounds depend on a zone rebuild their request when it changes, and
`lib/useZoneDay.js` moves "today" on at the zone's midnight (Spam & abuse). `npm run lint` runs `scripts/check-dates.mjs`, which refuses a
`toLocale…String` or `Intl.DateTimeFormat` without a `timeZone`, the device's clock (`getHours`, `setDate`, ...) and
today as the UTC date outside `lib/time.js`. The business CSV export keeps each UTC time and adds a local column named
with the zone (`web/src/csvExport.js`). The customer reschedule and waitlist pages name the business's zone and the
customer's own time when the device's clock differs.

## 10. SaaS lifecycle

```mermaid
flowchart LR
  v[Website visit] --> pl[Prospect lead<br/>Zella Voice growth]
  pl --> demo[Demo / call]
  demo --> cb[Create Business<br/>by Zella Voice staff]
  cb --> inv[Owner invited / verified]
  inv --> setup[Setup wizard]
  v --> app[Zella Voice app or website<br/>self sign-up]
  app --> setup
  setup --> num[Number + receptionist]
  num --> test[Activation tests]
  test --> live[Live]
  live --> use[Daily use]
  use --> bill[Billing, usage, reports]
  use --> sup[Support]
  use --> off[Pause / cancel / export / delete]
```

| Area | Requirement |
|---|---|
| **10.1 Public website** | REQ-LC-01: marketing pages, pricing (owner-defined), demo request and signup entry. Forms post to an edge endpoint with rate limiting and bot protection, creating a **prospect** in the growth schema. |
| **10.2 Zella Voice sales leads** | REQ-LC-02: prospects, demos, stages, owner and follow-up tasks in the growth schema; visible only with `growth.manage`; prospect emails follow the same consent rules. Never stored in a tenant. **Later (owner, 16 Nov 2026):** not before launch (REQ-ADM-18). |
| **10.3 Business onboarding** | **The full web self sign-up design is §10.21 (proposed 21 Dec 2026); once approved it replaces the self sign-up order in (b) below.** REQ-LC-03 (owner, 4 Dec 2026; replaces D-06): a business starts in one of **two ways**, built on the same server functions, and every rule is decided in the database (`NN-6`). **(a) Created by the Zella Voice team** in the platform admin (Create Business, §18.6), for businesses that want a Custom plan and for anyone who can't sign up themselves (owner, 4 Dec 2026): the team picks the plan and sends the owner an invite link; the invite link, on a phone, first asks the owner to download the Zella Voice app (or opens it when it is already installed); on a computer it finishes setup on the web, with the same steps in the browser, and offers the app too. Either way the steps are: set a password, verify documents, review the plan, pay (while payments are live), then the dashboard: a Nova, Apex or Custom business lands on the web dashboard; a Core business finishes setup on the web and is then pointed to the app, because it has no web CRM access (REQ-MOB-01a, owner 4 Dec 2026; Nova gets the web CRM since D-278, owner 10 Dec 2026, reconfirmed 15 Dec 2026; the server's answer `zella_web_crm` decides where setup sends the owner, D-307, built, not applied) (REQ-LC-21). **(b) Self sign-up** (D-319, D-324; full web design §10.21, proposed 21 Dec 2026, not built), on the website and in the Zella Voice app with the same steps: welcome and a demo with made-up data → create an account with Google, Apple or an emailed one-time code, no password (D-324; Apple and Google are sub-processors, `PRV-8`) → one consent screen (Terms, Privacy, what Zella Voice does with calls) → the business (industry, address and time zone) → the AI receptionist → choose a plan: Core, Nova or Apex, or "contact Zella Voice" for Enterprise or Custom (REQ-BIL-01, D-318) → review → pay the plan and setup fee, with **never a trial** (D-79) → the setup checklist: verify identity (D-321; the team reviews the upload by hand, an ID service such as Persona only later with the owner's approval, `PRV-8`, `VEN-6`), phone setup (a new number reserved, or the existing number forwarded; moving the number in comes later, D-332), notifications, and one test call of up to 2 minutes, recommended, not required (D-332) → submit for review → **a Zella Voice owner approves, asks for changes or declines** (D-320; the waiting screen says it usually takes about 10 minutes, and the owners are alerted at once, D-334) → on approval the number is bought, the receptionist created and the go live checks run (REQ-LC-14) → welcome. **Its first number** (D-320, replaces the 4 Dec 2026 rule "bought at once after payment and the ID check"): nothing is bought, forwarded or transferred before a Zella Voice owner approves the sign-up; the number is bought at approval, through the number-buying live switch (`NN-3`, `ARC-8`). Extra numbers bought later and number moves keep their approvals. A declined paid sign-up is refunded in full, setup fee included, with the reason (D-323). An unpaid draft gets reminders on day 1 and day 3 and is removed after 30 days (D-332). The whole flow sits behind `self_signup_live`, off by default (`NN-3`). A self signed-up business is never live and never calls, texts or emails a customer until it is approved and every go live check passes (`BIZ-9`). Sign-up is rate limited and bot protected (`SEC-12`). **All 28 industries may sign themselves up** when this phase opens (owner, 4 Dec 2026), except that `BIZ-8` keeps the regulated industries (healthcare, dental, legal, financial services, insurance, childcare) closed to self sign-up until their legal review; until then those businesses are created by the team. Every business gets an isolated workspace; **no demo data is ever loaded into production**. Duplicates are prevented by normalised name, phone and domain checks. |
| **10.3a Owner onboarding journey** | REQ-LC-21 (the invite flow; a self signed-up owner follows §10.21 instead: no password, ID after payment, no trial, D-324, D-321, D-79): after the owner is invited, the owner goes through seven steps in order: welcome; password and two step sign in (checked on the server from the auth records and an `aal2` session, never from the screen); check your details (business, hours and services, team, AI receptionist and phone, each "Looks right" or "Change" with a note that reaches Zella Voice); verify your identity; your plan (from `business_plans`); pay or start a trial; you're all set. Progress is stored per business, so "Finish later" resumes at the same step. Every rule is a database function the owner calls with their own session (`zella_owner_onboarding_*`), never behind admin permissions: active owner of **that** business only, idempotent, audited with before and after (DB-13). The owner can't pass identity until it succeeds or an admin approves it in Verification; after the allowed failed checks it goes to manual review. Checkout opens only after identity. **Pay step (owner, 27 Nov 2026):** a glass checkout with Stripe's own card fields and billing address mounted inside the page in Stripe's iframes (a Checkout Session with `ui_mode` custom; no redirect, no card field of ours, NN-9; the card illustration fills in only from Stripe's events and preview); `billing-api` returns the session's client secret only after checking the session is ours, and the step shows "Payment received" only after the server confirms a verified, bound payment (`docs/PAYMENTS_ARCHITECTURE.md` §6.1). Built switched off, not applied (`sql/zella_stripe_embedded_checkout.sql`). **Add ons and the agreement (owner, 27 Nov 2026):** packs ticked in the receipt are lines of the same single payment (codes only from the page, priced and granted by the server from the verified first invoice), and every Pay needs a required "I agree" box whose words the server rebuilds, checks by sha256 and records (`docs/PAYMENTS_ARCHITECTURE.md` §6.1, §6.12; `sql/zella_stripe_owner_pay.sql`). Identity is provider neutral: manual upload (the `owner-onboarding` edge function, into the private documents bucket) works now; a provider's results arrive at `identity-webhook` (signed, each event once, off by default). The owner's four open decisions are one server constant, `zella_onboarding_rules()`. Contract for the screens: `docs/OWNER_ONBOARDING_CONTRACT.md`. Built, not applied (`sql/zella_owner_onboarding.sql`). |
| **10.4 Authentication and recovery** | REQ-LC-04: email + password, email links that need a click on our page, recovery by email, MFA (TOTP) required for platform staff and owner-enforceable for members, session revocation on role change (removal or role change ends every session of that admin: `zella_end_user_sessions`, from admin_update), leaked-password protection on. |
| **10.5 Business creation** | REQ-LC-05: creates the tenant, owner membership (pending until accepted), industry defaults, capabilities, policies, templates, default automations (off until reviewed), and an audit record. Idempotent by a creation key. |
| **10.6 Invitations** | REQ-LC-06: bound to email, role-limited (in the business app, admins invite at most staff/manager; only owners invite admins), expiring, revocable, resendable; accepted only from a session proven to own the email. For Zella Voice admins (D-115, narrowed by D-173, 5 Dec 2026): from the admin business page they may invite a manager, staff member or viewer, never an owner or an admin (only the business owner makes someone an Admin, as REQ-LC-06 says), with a reason, and every active owner is told (D-151, #169 rebuild R8). An invited owner seat becomes active only through an open, unexpired owner invitation bound to that account at its current address (`zella_owner_invitation_acceptance.sql`, built, not applied); a seat left behind when the invitation moved to someone else stays invited. |
| **10.7 Setup** | REQ-LC-07: wizard (§18.5) with save-and-resume, honest checklist, server-side readiness. |
| **10.7a Hours and services in Create Business** Since 16 Dec 2026 (layout B) the hours stay on the page and the other parts are summary rows with side panels, and the services, each range's order, the description and the booking choices are checked in the database (`zella_setup_save_operations`, `zella_service_problem`, `sql/zella_operations_save_rules.sql`, built, not applied): the edge function no longer cuts or drops them. | REQ-LC-07a (owner, 14 Dec 2026, D-297): step 5 sets the opening hours, a day may have breaks (up to 3 ranges, in order, no overlap; each a `business_hours` row, so bookings and the AI receptionist's instructions see the break), closed days (holidays and special hours, `business_closures`, each saved at once through audited admin functions, `sql/zella_setup_closures.sql`, `TEN-6`; the rules are one private function the members' functions use too, `ARC-7`), the industry's own questions (its configuration), the services (name, usual length, price, description; a price is quoted only where given) and how visits are booked. Built on the shadcn UI Kit. Built, not applied. |
| **10.7b The team in Create Business** | REQ-LC-07b (owner, 15 Dec 2026, D-308): the team step lists the business's people in its industry's own word (Stylists, HVAC Technicians, Attorneys), adds and edits one person at a time in a side panel (name up to 120 characters, role up to 80, a US mobile phone, an email) and removes a person only after a confirmation; up to 50 people; Save and continue sends the list to `zella_setup_save_team`. The rule for a person's details is one database function, `zella_staff_member_problem`, run by a trigger on `staff_members` for every writer (Create Business and the CRM's own team page, `ARC-2`, `ARC-7`); a value saved before the rule stays while it isn't changed; the save names the refused person so the screen marks that row; it switches off only the members the screen loaded (`known`) and left off the list, so a person added in the CRM after the screen loaded stays on (`sql/zella_team_save_rules.sql`). `known` is every active member the screen loaded, more than 50 too (a business can have more, added in the CRM); the setup read loads at most 1,000 active members, and past that the step says so and saves nothing, asking for the CRM's team page instead. Built on the shadcn UI Kit. Built, not applied. |
| **10.7c Automations by plan in Create Business** | REQ-LC-07c (owner, 15 Dec 2026, D-311: "automation should work according to plans", "follow the price list", "own industry, every plan"): the plan step comes right after Business; the automations step shows the automations grouped by the price list's packs (`pricing_automation_packs`), from the database's answer (`zella_setup_automation_plan`, server only, `businesses.view`): a pack the plan includes can be switched on, a paid pack shows its price on the plan until it is chosen as an add-on, AI call-back is Apex and Custom only, the business's own industry automations that the price list doesn't name are on every plan (one it names follows its pack), and kinds in no pack (quote follow up, waitlist offers, team member unavailable) are hidden until priced. One rule for every writer of `automations` (`zella_automation_plan_trg`: `zella_automation_pack`, `zella_plan_includes_pack`, both by the price list the plan was saved with; `AUTOMATION_NOT_IN_PLAN`, also for one moved to another business); one already on stays on while it stays in the same pack of the same business, renamed too, and the step's save keeps it (what a downgrade does to running automations is still open); with no plan the read still names each automation's pack, so the step offers only Essentials and the business's own. The setup save uses the CRM's one timing and channel rule (`zella_clean_automation_config`; `AUTOMATION_SETTING_INVALID`). Call recordings and transcripts show the plan's terms and are switched on only in the Recording policy panel (D-304). `sql/zella_automation_plan_rules.sql`, built, not applied. |
| **10.7d The plan first in Create Business** | REQ-LC-07d (owner, 15 Dec 2026, D-311 and the approved mock-up create-plan): Plan and pricing is step 2 and shows, for the chosen plan, what it sets for the later steps, read from the current price list only (`zella_plan_step_next_steps`, `billing.view`, read only; phone numbers, locations, users, AI voices, calls at the same time, automation runs, call recordings and every automation pack, with the price of an extra and the most a business may add where the price list sets them, and unlimited automation runs said as such). Shown in Create Business and when Change plan on the Billing tab opens that step; a Stripe managed business changes plan in its own dialog without these rows. The plan's save, Custom approval, discount and refusals are unchanged (`zella_admin_plan_save`, §17.1a). `sql/zella_plan_step_next_steps.sql`, built, not applied. |
| **10.8 Industry configuration** | REQ-LC-08: industry sets terminology, capabilities, modules, record types, message policy, safety lines and default automations. The owner can adjust within allowed bounds. |
| **10.9 AI receptionist setup** | REQ-LC-09: greeting, voice (approved list; decided, not built: only voices that speak both English and Spanish, D-252), languages (decided, not built: none to set, the receptionist is to follow each customer's language, English or Spanish, owner D-251, 7 Dec 2026; today the existing setting still applies until D-253, REQ-VOX-12), call handling rules, **transfer destinations** (who gets transferred calls: the owner by default, or the people the business names, with hours; set when the business is created and editable later), escalation rules, emergency script, after-hours behaviour, voicemail greeting. |
| **10.10 Phone numbers** | REQ-LC-10: when a business is registered it chooses one of two options. **(a) A new Zella Voice number** (bought through Telnyx), which the business publishes as its line. **(b) Call forwarding:** the business keeps its existing number and forwards it to its Zella Voice number. Either way, **every business (and every location) gets its own dedicated Zella Voice number**, never shared. That number is the caller ID for the AI's outgoing calls and the sender for texts, so customers can call or text back and reach the same business. With forwarding, ownership and forwarding are verified by a test call. Showing the business's own existing number as outbound caller ID is a later option that needs carrier verification. Live calling is never switched on until provider configuration and test calls are verified. Routing: called number → business and location, enforced in the database. **Who approves the purchase:** a number ordered for a business the team creates, an extra number and a number move need either of the two owners (AP4, AA15); a self signed-up business's first number is bought only when a Zella Voice owner approves the sign-up (D-320, replacing the 4 Dec 2026 "bought at once" rule; REQ-LC-03, §10.21, `BIZ-9`). At sign-up a self signed-up business keeps its own number by forwarding; moving it in comes later (D-332). |
| **10.11 Knowledge** | REQ-LC-11: §16. Activation requires a minimum knowledge set [D-24]. |
| **10.12 Services, hours, prices, booking rules** | REQ-LC-12: services (duration, price **entered by the business**, buffers, resources, staff), opening hours, holidays, closures, notice and horizon, approval-required bookings. |
| **10.13 Provider connections** | REQ-LC-13: calendar (Google, Microsoft), lead sources, store (Shopify), reviews. OAuth with signed state; health checks; reconnect prompts. **Google reviews (D-87, D-90):** the business's owner signs in to Google and picks the profile from Google's own list; the database (`sql/zella_google_profile_sign_in.sql`) decides who may connect, which listed profile may be linked (verified by Google, the person its owner or manager there), one business per location, and gives the Review Replies worker the business's own token only for the fetch or post it holds; the token is only in Vault, a renewed one replaces it before the worker goes on, and only a refusal of the one kept now asks the owner to connect again (`sql/zella_google_profile_token_kept.sql`). New reviews are to be picked up when they arrive (owner decision relayed 8 Dec 2026): Google's Business Profile notifications (NEW_REVIEW and UPDATED_REVIEW pushed to Zella Voice) are decided, not built; they need Google Cloud set up and are their own build. Until then, and as the safety net afterwards, each linked profile is checked every hour (built on open PRs #267 and #270, off with `reviews_live`); `zella_review_fetch_now` is ready for the push handler to fetch one location at once. Before posting, the review is read again on Google, and one that already has a reply is not posted: ours is recorded as posted, the owner's as replied elsewhere. A reply the owner makes on Google in the few seconds between that check and our post can still be posted over, because Google offers no conditional post. The push handler must find the business from the verified link's unique `(provider, location_id)` (`review_sources_google_location_uq`), never from anything in the notification's payload (tenant review of #270). |
| **10.14 Testing and activation** | REQ-LC-14: an activation checklist the server computes. Each item must pass before the business goes live: hours, at least one service or "no bookings", knowledge minimum, number routed, test inbound call answered and recorded, test message (dry run), transfer number verified, owner sign-off. Results are stored in `activation_tests`. Owner onboarding (REQ-LC-21) adds two checks that `zella_activation_report` shows and `zella_request_activation` checks again itself: **owner identity verified** and **first payment confirmed** (a confirmed Stripe payment bound to the business's own Checkout, never just any payment record). Built, not applied. (The payment check waits for a confirmed payment only while payments are live, the lane F payment gate, F-13.) **Pay before go live (owner, 16 Nov 2026):** while `payments_live` is on, the gate requires a confirmed Stripe payment bound to the business before it goes live (REQ-BIL-29); while the switch is off, the gate doesn't require a payment. An owner who finished the payment step while payments were off is not blocked afterwards and is flagged for the owner (default chosen pending owner decision). Whether a business on a trial goes live on its confirmed saved card trial setup (REQ-BIL-12) instead of a first payment is still waiting on the owner (`docs/MEMORY.md`). **Self sign-up (D-320, §10.21):** a self signed-up business is activated only after a Zella Voice owner approves it; its checks run on the number bought at approval, and it never has a trial (D-79). |
| **10.15–10.18 CRM, admin, billing, reports** | §18, §17, REQ-RPT below |
| **10.19 Support and incidents** | REQ-LC-19: in-app support requests, tickets linked to the business, audited support access, incident status page, notification of affected businesses. |
| **10.20 Pause, cancel, export, retention, offboarding** | REQ-LC-20: there is **no pause** (D-25); the owner can schedule cancellation (signed "continue my plan" link), export everything (CSV/JSON + files), and data is deleted on the retention schedule after cancellation. All steps audited. A whole business export never carries secrets, recording links, sensitive industries' transcripts, or platform only columns: the AI model name (D-96) and the platform diagnostics that quote it, named in one place, `zella_export_platform_only` (`sql/zella_export_no_model.sql`). Once the end date has passed, the plan can no longer be continued, even before the cancellation job runs: the in-app "Keep my plan" answers `PLAN_ENDED` (`sql/zella_owner_continue_plan_ended.sql`, built, not applied), and the screens say the plan continues only when the database did it (`UX-2`). **A business's export is its own (D-84, D-88, PRV-3):** Zella Voice staff can never open, download or preview it: no admin action reads, lists or signs a link to the `business-exports` bucket, the export's copied rows and functions are server only, and no storage policy names the bucket (`tests/export_staff_access/run.sh`, `lifecycle_test.ts`). Each export stays in the audit log. Delivery (D-88, D-92, D-175; `sql/zella_export_owner_delivery.sql`, built, not applied): only the business's owner asks, with a two step code from the last 5 minutes, and it runs at once; the Zella Voice owners are told. One email to that owner carries a link whose code is stored only as a hash and is handed over only when a button on a Zella Voice page is pressed (`export-link`); 7 days, one export, each download audited. The owner's screens wait for a mock-up. |

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:2d902e3d49ff893080d403c1962e8df0e3eba318cc8ee8ebcab26ce619e40c4d -->

**REQ-LC-04 Admin authenticator changes:** An active platform admin who already has a verified authenticator
needs a permit to verify another one. `owner-provision-business` (`me_mfa_authorize_add`) asks the database for it
(`zella_authorize_admin_mfa_add`, server only) only after a code from an existing authenticator entered in the last
five minutes; the permit (`admin_mfa_permits`, server only) is for that one pending authenticator. The trigger
`zella_admin_mfa_verify` on `auth.mfa_factors` uses the permit up in the same transaction that verifies the new
authenticator, and refuses without one (`ADMIN_MFA_ADD_REQUIRES_FRESH_CODE`). `zella_admin_mfa_remove` refuses Supabase
Auth's own delete of an active admin's verified authenticator (`ADMIN_MFA_REMOVE_REQUIRES_SERVER`); the audited
server removal keeps the last one. First set up and business members' two step sign in are unchanged.
See `sql/zella_admin_mfa_enrollment.sql` (ACC-19, ACC-30, SEC-17; built, not applied).

<!-- /coderabbit-ai-generated:v1 -->

**REQ-RPT-01 Reports:**
- Daily summary at 08:00 business time: calls, missed, leads, bookings, overdue callbacks.
- Weekly review.
- Scheduled report emails.
- On-screen analytics.

All are computed in the business time zone, DST-safe, and visible only to permitted roles.

---

### 10.21 Self sign-up on the web: the complete flow (designed; mock-ups approved 21 Dec 2026, D-333; part 1, the database, part 2, screens 1 to 7, part 3, payment, part 4, the checklist and Waiting, and part 5, the admin approval, built, not deployed)

Scope: the **web app only** (shadcn UI Kit screens, Supabase backend); the mobile app follows later in the same order
(D-325). This section is the full design of REQ-LC-03(b) for the web: the journey, states, data, server functions,
provisioning, security, emails, screens, switches, what exists and what is new, the build order and open decisions.
The owner approved the design (D-332) and the mock-ups (D-333, 21 Dec 2026); it replaces the older self sign-up order in §10.3 (b) (password, ID before payment,
first number bought at once): the new order is D-324, the number is bought only at approval (D-320), the ID check
comes after payment (D-321), and there is never a trial (D-79); the approved mock-ups add the Teach Siva step, the voice carousel, Stripe's own payment form and one sign-in design for everyone (D-333); at sign-up the existing number is kept by forwarding and moved in later (D-332, updating D-322). Rests on D-319 to D-325, D-328, D-332, D-326, D-329,
D-330, D-333, `BIZ-8`, `BIZ-9`, `NN-3`, `PRV-6`, `SEC-12`, REQ-LC-03/05/14/21, REQ-BIL-01/12/29.

##### 10.21.0 The whole picture

Who and what takes part, and where each boundary is. Nothing on the right of the dotted line is touched before a
Zella Voice owner approves the business.

```mermaid
flowchart LR
  subgraph Browser["Owner's browser (web app, shadcn UI Kit)"]
    SU["/signup pages<br/>steps 1 to 10"]
  end
  subgraph Supabase["Supabase (Zella Voice backend)"]
    AUTH["Auth<br/>email code · Google · Apple<br/>bot check"]
    RPC["Sign-up functions<br/>zella_signup_*<br/>(rules in the database)"]
    DB[("Postgres<br/>signup_applications · businesses<br/>owner_onboarding · consents<br/>number_orders · billing")]
    EF["Edge functions<br/>billing-api · owner-onboarding<br/>owner-provision-business<br/>platform-emails"]
    ST[("Private storage<br/>ID photos")]
  end
  subgraph Admin["Zella Voice admin (web)"]
    Q["New sign-ups queue<br/>review · approve · decline"]
  end
  subgraph After["Only after approval"]
    TX["Telnyx, the phone carrier<br/>buy the number"]
    VP["Vapi, the voice provider<br/>create the receptionist"]
  end
  STRIPE["Stripe, the payment service<br/>card · subscription · refund"]
  RS["Resend, the email service"]
  SU --> AUTH
  SU --> RPC
  SU --> EF
  RPC --> DB
  EF --> DB
  EF --> ST
  EF <--> STRIPE
  EF --> RS
  Q --> RPC
  Q -. approve .-> EF
  EF -. after approval .-> TX
  EF -. after approval .-> VP
```



#### 10.21.1 Principles

1. **Nothing reaches a real caller until a Zella Voice owner approves.** A self sign-up business is a draft: no
   phone number is bought, no assistant answers, no text or email goes to its customers until approval (D-320).
2. **Hold the card before setup work that costs money; charge only on approval (D-340, replacing D-323's charge and
   refund).** The card is authorized (a hold, nothing charged) before the setup checklist, the number and the test call.
   The hold is captured only when the application is approved, by a person or automatically. A decline, or no review
   within 6 days, releases the hold: nothing was charged, so nothing is refunded and no Stripe fee is lost.
3. **No trial.** The first payment is the plan's first period plus the setup fee and add-ons (D-79), held at Payment
   and captured at approval. The `trial_with_card` path is closed for self
   sign-up.
4. **Save as you go, resume anywhere.** Every step saves on the server. Closing the tab and signing in again lands on
   the same step with everything kept.
5. **Server decides, screen shows.** Prices, plans, what each plan includes, eligibility, totals and step order come
   from the server. The browser computes nothing that matters.
6. **Every public door is limited.** Rate limits, a bot check and duplicate checks on each public call (SEC-12,
   REQ-LC-01/03).
7. **Everything is behind a switch, off by default.** A new `self_signup_live` switch hides the whole flow until the
   two owners turn it on (NN-3). Each outside action keeps its own existing switch.
8. **Plain words on screen.** No ids, no dashes as filler, US dates, "Zella Voice" in full, vendors named with their
   role.
9. **It feels smooth (owner, 21 Dec 2026, D-333).** Each step slides in (about 200 ms, none with reduced motion) and
   its heading takes focus; the progress bar moves forward with "About N minutes left"; a quiet "Saved just now" after
   every change ("Couldn't save. Try again" if not); answers already known are filled in (the business name from the
   website, the time zone from the address); one main action per screen; optional things say "You can do this
   later"; a small celebration after payment and when the business goes live. Warm, human wording ("Show Siva the
   ropes"); money, security and legal text stay plain.
10. **One sign-in design for everyone (D-333).** The split screen (the dark panel with the Zella Voice logo and a
   looping live call demo, the form on the right) is used for the sign-up account step, the business sign-in, the
   invite set-up and the Zella Voice admin sign-in (`web/src/auth/AuthSplit.jsx`).


#### 10.21.2 The journey (D-324 order, web)

| # | Step | What the owner does | Saved on the server | Gate to continue |
|---|---|---|---|---|
| 1 | Welcome and demo | Sees what Zella Voice does; hears a sample call with made-up data | Nothing (anonymous) | None |
| 2 | Account | Continue with Google, Apple, or email code; an email that already has an account is told so at once (D-333) | Supabase Auth user; the application (`zella_signup_start`) | Verified email (the code or the provider proves it) |
| 3 | How Siva handles your calls (consent) | Agrees to Terms, Privacy and how calls are handled; product emails optional | Version and sha256 of each text (`zella_signup_consent`) | The three required ones |
| 4 | Business ("First, the basics") | Name, industry (a dropdown, A to Z), address, website | Draft business, `origin = 'self_signup'`, inactive; no membership yet (`zella_signup_business_save`) | Industry open to self sign-up (BIZ-8) |
| 5 | Teach Siva, quick ("Show Siva the ropes") | Siva reads the website when that is on; the owner writes the top 3 questions callers ask, with answers (D-340) | The three answers, into the "what callers ask" card (`zella_signup_teach_save`, section `top_questions`) | Three questions, each with an answer |
| 6 | Give Siva a voice | Picks a voice in the carousel and its languages | Approved voice and languages (`zella_signup_voice_save`) | An approved voice |
| 7 | Plan ("Choose how much Siva does") | Core, Nova or Apex, monthly or yearly, add-on switches; Enterprise is "Contact Zella Voice" | Plan, interval, add-ons, price list version (`zella_signup_plan_choose`) | A valid choice |
| 8 | Review ("One last look") | Checks everything, edits any section | The sections' hashes (`zella_signup_review_confirm`) | Every section current |
| 9 | Payment ("Hold and start setup") | Authorizes plan + setup fee + add-ons in Stripe's form: a hold, nothing charged yet (D-340); automatic payment on by default | Stripe customer, the held PaymentIntent, consent | The hold confirmed by Stripe's webhook (`held`) |
| 10 | Checklist ("Almost there") | The full Teach Siva cards (services and prices, hours, service area, common questions, emergencies, transfers, never-say), ID check, phone number, notifications, one test call (recommended), then Submit, within 6 days of the hold | Each card and item's status | All seven cards confirmed (at least one service), ID, phone and notifications done |
| 11 | Waiting, then Welcome | "This usually takes about 10 minutes"; a clean sign-up is approved automatically (D-340); on approval the hold is charged and "Siva is live. Your phone is in good hands." | Decision, the capture, go-live | Approval and the capture confirmed by Stripe |

##### 10.21.2.1 Step details

**1. Welcome and demo.** Public page `/signup`. A short sample conversation and a voice sample (`voice-sample`,
`voice_samples_live` is on). Made-up data only (BIZ-9: no demo data in production tables). Buttons: Get started,
Sign in.

**2. Account.**
- Email code: `signInWithOtp({ shouldCreateUser: true })` **only on the sign-up route**; the sign-in screen keeps
  `shouldCreateUser: false`. The 6-digit code goes only to the real inbox and proves the email.
- Google and Apple: `signInWithOAuth`. Both must be turned on in the production Supabase Auth settings (owner task,
  see section 10). Supabase links a Google or Apple sign-in to an existing account only through a verified email.
- Bot check: Cloudflare Turnstile through Supabase Auth's built-in captcha (`[auth.captcha]`), on the code request.
  It runs invisibly; owners see nothing unless it needs a tick (D-333).
- **An email that already has an account (owner's explicit choice, 21 Dec 2026, D-333).** After Continue the screen
  says at once "This email already has a Zella Voice account. Sign in instead." with Sign in (the code sign-in). The
  owner chose this knowing it shows which emails belong to customers. The server limits it: the check
  `zella_signup_email_exists(email, ip)` answers only true or false, runs only behind the sign-up edge function that
  checks the bot-check token, is limited to 10 a minute and 50 a day per IP and 20 a day per email, and audits each
  lookup with the email's sha256 only (never the email).
- **"Add another business" (owner, 21 Dec 2026, D-333).** Someone who already uses Zella Voice, as the owner of
  another business or as staff of one, signs in and sees "You already use Zella Voice" with "Add another business": a
  new application on the same account. One OPEN application per user at a time (approved, live, declined, refunded
  and abandoned ones don't count). The owner details are filled from the account, never from the other business. The
  reviewer sees "Already owns ..." or "Staff at ..."; roles never cross: owning the new business gives nothing in the
  other one, and a staff role elsewhere gives no access to the new draft.
- A Zella Voice admin account can't sign a business up (`ADMIN_ACCOUNT`).
- After sign-in the server opens the application (`zella_signup_start`), once per user; a second call answers the same
  one.
- No password is asked (D-324). During sign-up no authenticator code is needed; `zella_mfa_satisfied()` lets a user
  without a factor through, so the data rules don't block them. **After approval every owner is offered two-step sign-in
  (an authenticator code); it is optional** (owner, 21 Dec 2026, D-337, replacing D-334's "required"): the Welcome screen
  offers it before Open my CRM with "Skip for now", and it can be turned on any time in Settings, Security. It never
  blocks go-live.

**3. Consent.** One screen, three items, each with a link to the full text:
- Terms of Service and Privacy Policy (the current text from `zella_legal_current`);
- "How Siva handles your calls": "I understand how Zella Voice answers, records and summarizes my business's calls,
  and that callers hear a recording notice." (platform setting `signup_calls_consent`; the owner says counsel approved it, D-334: the stored text must match the approved wording before the switch goes on);
- Optional: product emails (marketing), off by default.
Each acceptance stores the document version, the sha256 of the exact text shown (the server refuses an old text,
`CONSENT_CHANGED`), and when, in the application's `consents`; at approval they are copied to `legal_acceptances`
for the new business. The legal
texts are drafts awaiting counsel: the switch stays off until they are approved.

**4. Business ("First, the basics").**
- Fields: website (optional; it fills the name), business name, industry (a simple dropdown, A to Z; owner, 21 Dec
  2026), address with time zone, main phone (for the owner, never shown to admins).
- The six regulated industries are listed but can't be chosen ("Talk to Zella Voice"); the server refuses them and any
  industry not launched with `INDUSTRY_NEEDS_TEAM` (BIZ-8).
- Creates the draft business (`zella_signup_business_save`), which wraps the same `zella_create_business_draft` the
  admin wizard uses, with an idempotent key (REQ-LC-05): `origin = 'self_signup'`, inactive, status `business_info`.
  A trigger refuses making it active or live before approval (`SIGNUP_NOT_APPROVED`). No membership is made before
  approval, so the applicant has no CRM access to it.
- Duplicates never block and never show to the applicant: see §10.21.7.

**5. Teach Siva, quick ("Show Siva the ropes"; owner, 21 Dec 2026, D-333; made shorter by D-340).** How Zella Voice
learns the business so the receptionist (Vapi, the voice provider) answers well. Before payment only the light part
runs, so the path to payment stays short; the seven cards move to the checklist (step 10).
- Import from the website ("Reading examplepipepros.com… Found your services. Found your hours.") through
  `website-fetch` (`website_crawl_live`, off today; while off the owner types instead). What it finds is kept as
  draft cards for the checklist.
- "The top 3 questions callers ask you", each with its answer (prefilled from the website when it was read). Saved as
  the `top_questions` section with its hash; they seed the "what callers ask" card. The step is done when three
  questions each have an answer.
- After payment, on the checklist: the seven cards, each editable and confirmed with "That's right": what you do and
  what it costs, when you're open, where you work, what callers ask (starting from the three answers), when it's an
  emergency (and what Siva does), who Siva passes calls to, things Siva never says. Saved per card with its hash; Submit
  needs all seven confirmed and at least one service.
- "Try it": a short chat where the owner asks Siva what a caller would; she answers only from the cards.
- If the website can't be read: "We couldn't read your website, but no problem. Tell Siva in your own words below."

**6. Give Siva a voice.**
- The same voice carousel as Create Business and Settings, Voice (`VoiceSelect`), with a play button for a sample;
  languages English, Spanish or both (D-252/D-253). The server accepts only approved voices (`zella_voice_choices`).
- Saved as draft settings only. **No Vapi assistant is created before approval.**

**7. Plan ("Choose how much Siva does").**
- Reads the live price list (v11/v12) and each plan's limits from the server, like the Renew plan page.
- Monthly or yearly, add-ons as the compact list with switches (the Renew plan pattern) and "Included in Apex"
  labels (D-323); packs are not sold here. The server checks the plan and add-ons against the current price list.
- Enterprise and Custom show no price, only "Contact Zella Voice" (D-318).
- Core: a note that it runs in the Zella Voice app and the web CRM comes with Nova and Apex (REQ-MOB-01a, D-278).

**8. Review ("One last look").** Summary cards with Edit, each confirmed with a hash (the `owner_onboarding_sections` pattern).
Total today = plan + setup fee + add-ons, from the server. An edit after the review never moves the step back; it
marks the review stale, and payment needs a fresh review.

**9. Payment ("Hold and start setup").**
- **Redesigned by D-340 (owner, 21 Dec 2026; built, not applied: `sql/zella_signup_hold.sql`): a card hold, charged only at approval.** The
  session below changes from subscription mode to payment mode with `capture_method: manual`, and the subscription is
  made at approval; everything else on this page (the total first, the agreement at Pay, `PRICE_CHANGED`, the layout)
  stays. Stripe can't hold a subscription's first invoice, so the hold is a one-time payment and the subscription
  follows it. On the page, Pay reads "Authorize $892.00" and one plain line under the total says "Your card is held,
  not charged. We charge it only when your business is approved. If it isn't approved, or we can't review it within 6
  days, the hold is released and you pay nothing." (it replaces the refund promise line; the D-329 agreement words are
  unchanged). Cards, Apple Pay and Google Pay only (a bank account can't be held). The full design is §10.21.15; the
  bullets below describe what is built today.
- **Built, not applied** (`sql/zella_signup_checkout.sql`, billing-api `signup_checkout_start` and
  `signup_checkout_return`, `web/src/signup/SignupPay.jsx`; 21 Dec 2026). The Stripe path, chosen from Stripe's own
  documentation (read through the Stripe connector): a Checkout Session in subscription mode with the setup fee as a one
  time line and each chosen add-on as a recurring line, shown in our page (`ui_mode` custom, what our pinned API version
  (2026-02-25.clover, like every clover version) calls the mode newer versions name elements). It is the path the onboarding Pay step already uses,
  and Stripe documents the Payment Element and the Express Checkout Element on one Checkout Session, so the whole applied
  billing chain is reused (the outbox, the after-send hooks, `checkout.session.completed`, the first invoice's binding).
- The page shows the total first, on arrival: `zella_signup_checkout_preview()` (read only, the caller's own reviewed
  application, the same quote; nothing is made and Stripe isn't asked).
- Stripe's form then opens on arrival too (owner, 21 Dec 2026): billing-api `signup_checkout_start` sends an idempotency
  key and the total shown (a check, never a price); billing-api names no business. The database
  (`zella_signup_checkout_start`) refuses `PRICE_CHANGED` when its price differs from the total shown, and otherwise
  finds the caller's own REVIEWED application (not a stale review), prices it (`zella_signup_checkout_quote`: the plan
  at the application's pinned price list version, the setup fee, each add-on at its price for that plan, times 12 for
  yearly; a free add-on is no line), and makes the plan's `business_plans` row from the price list, one
  `billing_checkouts` row per priced choice (mode pay, never trial, automatic payment on; a reload or a second tab with
  the same choice gets the same checkout), the add-on lines and the link (`signup_checkouts`, with the refund promise,
  D-323). No agreement is recorded yet. A new choice while a session is open expires it at Stripe first.
- **When the agreement is recorded:** when the applicant presses Pay, or a wallet's button, and before Stripe's confirm,
  the page calls billing-api `signup_checkout_agree` (`zella_signup_checkout_agree`): the D-329 words' sha256 checked
  (in billing-api and the database), the price checked again (the total shown, the server's price now and the open
  checkout's own quote must agree, else `PRICE_CHANGED` with the new quote: the page shows the new total in words,
  unticks "I agree" and opens a new form for the new price), then the consent record for this checkout (the words, the
  amount today, the renewal, the add-ons). A refusal stops the payment before anything reaches Stripe. A wallet's sheet
  opens only once "I agree" is ticked.
- **Never paid without it:** with the hold (D-340) a hold without a recorded agreement is released at once and never
  captured, so nothing has to be refunded (§10.21.15). Built today, before the hold: when Stripe's first invoice marks a
  sign-up checkout paid and no agreement is recorded for that checkout, the database holds it (`signup_checkouts.held_at`, reason `no_agreement`): the application stays
  reviewed, never moves to paid or the checklist, the payment shows "needs review" to the applicant ("Please don't pay
  again"), a second checkout is refused (`PAYMENT_HELD`), and Zella Voice's owners get an urgent platform alert
  (`signup_payment_review`) to review it (refund or record it by hand).
- The page (owner, 21 Dec 2026, laid out like the UI Kit's checkout): "Back to review" above the title; a wide screen
  has two columns (up to about 1100px, 24px gap). On the left one "Payment" card: the card picture on the left (300px)
  and on its right Apple Pay and Google Pay, "or pay by card", Name on card and Stripe's card fields; a line; then
  Automatic payment (its switch, the approved words and "I agree"); the refund promise as one small line. On the right
  a sticky order summary: the lines, the total today, the renewal, "Plus applicable sales tax", Pay (disabled until "I
  agree" is ticked and Stripe's form is complete, with a hint saying which) and "Paid securely with Stripe". A phone:
  the total folded at the top, the card picture, the wallets, the card fields, automatic payment with "I agree", and
  Pay in a bar at the bottom. "I agree" is never above the payment methods.
- "Name on card" shows only on the card picture: Stripe's confirm for a Checkout Session takes a name with a full
  billing address, and the Payment Element already collects the country and ZIP, so sending the name alone isn't a
  documented path (to recheck in test mode with Stripe's billing address options).
- Stripe's own Payment Element (card first, then US bank account) styled with the Zella Voice tokens through Stripe's
  Appearance API, with Stripe's Express Checkout buttons (Apple Pay, Google Pay) above it and "or pay by card"
  (owner, 21 Dec 2026, D-333; built with Stripe's documentation through the Stripe connector).
- A tilting card picture (the UI Kit's credit card tilt) shows only the card brand (Stripe tells the page the brand),
  the name on the card and dots: the number and expiry stay inside Stripe's form and never reach Zella Voice. The last
  4 digits appear after payment, from the server.
- The identity lock before checkout is removed for this mode (D-321 puts ID after payment).
- With the hold (D-340): **held** only from Stripe's `payment_intent.amount_capturable_updated` for our own
  PaymentIntent, the held amount equal to the quote; **paid** only from `payment_intent.succeeded` after the capture at
  approval (§10.21.15). Built today, before the hold: paid only from Stripe's verified first invoice: `zella_stripe_grant_subscription_create` (now also accepting this
  checkout's add-on lines, `plan_addon_price`) marks the checkout paid, and a trigger then moves the application to
  `paid`; `checkout.session.completed` alone is not paid. The page asks billing-api `signup_checkout_return` (which
  applies waiting events) and shows "Paid. Thank you." only when the server says paid. A failed card shows "You
  weren't charged" with the bank's reason in words and Try again; an unknown result says "Please don't pay again".
- Gated by `payments_live` (on) and the new `self_signup_live`.

**10. Checklist ("Almost there")** (after the hold, any order, each saved; a line at the top says "Finish by <date> so
we can review it while your card is held", the hold's deadline, D-340):
- **Teach Siva, the full cards (moved here by D-340):** the seven cards of step 5, each confirmed with "That's right",
  at least one service. Required for Submit. They stay editable after Submit only when changes are asked for.
- **ID check:** photo of a government ID, uploaded to the private `business-documents` bucket
  (`identity_upload_url` / `_confirm`). Checked by hand on the admin Verification desk. Persona (an automatic ID
  check) later, behind `IDENTITY_WEBHOOK_ENABLED`.
- **Phone number:** choose one:
  - get a new local number: only the owner's **area code is noted**; nothing is held or bought. The number itself is
    picked and bought when Zella Voice approves the business (D-320). The screen says: "We note your area code. Your
    number is picked and bought when Zella Voice approves your business.";
  - keep my number: forwarding guide (`ForwardingGuide.jsx`), with moving the number to Zella Voice later (D-322).
- **Notifications:** email address and in-app notices for new calls, bookings and messages; texts to the owner later.
- **One test call (2 minutes):** the owner calls the receptionist from their own phone ("Call Siva from your phone";
  owner, 21 Dec 2026). No number of the owner's is asked for or stored. It runs only after payment, at most 2 minutes
  and 3 a day, using a temporary test line or a web call. It needs `setup_test_calls_live`; the request
  (`zella_signup_test_call_request()`, no arguments) records the intent only until the test line is connected.
- **Editing after payment (D-339, owner 21 Dec 2026):** while the application is paid, checklist done or changes
  requested, until approval, the owner can still change the business, Teach Siva, the receptionist's voice, name and
  greeting, and re-read the consents (the checklist's "Your answers"). The plan and the price are paid for and stay
  locked ("Your plan is paid. You can change it from Billing once you're live."; the server refuses with
  `STEP_CLOSED`), and so does the review. After Submit, while submitted, nothing changes (`UNDER_REVIEW`, "We're
  reviewing your business") until Zella Voice decides or asks for changes. Later these edits also live in CRM
  Settings, designed with the CRM.
- **Submit for approval:** enabled when the seven Teach Siva cards are confirmed, ID, phone choice and notifications
  are done and the card hold is valid; the test call is recommended, not required (owner, 21 Dec 2026, D-332), and
  the reviewer sees whether it was made. Submit runs the automatic approval check at once (D-340, §10.21.15): a clean
  sign-up is approved without waiting; anything flagged waits for a person.

**11. Waiting and Welcome.**
- Waiting screen: "We're reviewing your business. This usually takes about 10 minutes." at any hour (owner, 21 Dec
  2026, D-334; updates D-332). The owner can still edit receptionist settings. To keep that promise, a new sign-up
  alerts the Zella Voice owners at once (in-app and email), and the queue shows how long each sign-up has waited.
- Ask for changes: the owner sees what to fix (the list and message from `zella_signup_checklist_status`, on the
  checklist and the Waiting screen), fixes it, and uses "Send back for review" (`zella_signup_submit` again).
- Approved (by a person, or automatically for a clean sign-up, D-340): the hold is charged first, then the number is
  bought, the assistant is created, test calls run on the real line, then Welcome with "Finish setting up" cards
  (texting registration, integrations, common questions) and Open my CRM.
- Declined: the hold is released at once ("You weren't charged"), and the email says why and what happens to the
  data. Nothing is refunded because nothing was charged (D-340, replacing D-323's refund).
- Not reviewed within 6 days of the hold: the hold is released and the owner is told, in the app and by email when
  `email_live` is on: "We couldn't review your business in time, so we released the hold on your card. You weren't
  charged. You can pay again to continue." Pay again places a new hold and keeps everything else (§10.21.15).


##### The journey at a glance

```mermaid
flowchart TD
  A([Visitor]) --> W["1 Welcome and demo<br/>sample call, made-up data"]
  W --> ACC["2 Account<br/>Google · Apple · email code"]
  ACC --> CON["3 Consent<br/>Terms · Privacy · how calls are handled"]
  CON --> BIZ["4 Business details"]
  BIZ -->|regulated industry| TALK(["Talk to Zella Voice<br/>team creates it"])
  BIZ --> TEACH["5 Teach Siva, quick<br/>website import · top 3 questions"]
  TEACH --> REC["6 Give Siva a voice<br/>voice carousel · languages"]
  REC --> PLAN["7 Plan<br/>Core · Nova · Apex · add-ons"]
  PLAN -->|Enterprise or Custom| TALK
  PLAN --> REV["8 Review<br/>confirm each section"]
  REV --> PAY["9 Payment: a card hold<br/>Stripe form · Apple Pay · Google Pay<br/>nothing charged yet · automatic payment on"]
  PAY -->|card declined| PAY
  PAY --> CL["10 Checklist, within 6 days<br/>Teach Siva cards · ID · phone · notifications<br/>test call recommended"]
  CL --> SUB["Submit for approval"]
  SUB --> AUTO{"Clean sign-up?<br/>no flags · open industry<br/>ID uploaded · hold valid"}
  AUTO -->|yes| CAP["Approved automatically<br/>hold charged"]
  AUTO -->|no| WAIT["Waiting for a person<br/>usually about 10 minutes"]
  WAIT -->|approved| CAP
  CAP --> LIVE["11 Welcome<br/>Open my CRM"]
  WAIT -->|changes requested| FIX["Fix what was asked"] --> SUB
  WAIT -->|declined| REL(["Hold released<br/>not charged, with the reason"])
  CL -.->|6 days, no decision| TO(["Hold released<br/>owner told, can pay again"])
  WAIT -.->|6 days, no decision| TO
  TO -.->|pay again| PAY
```

#### 10.21.3 Sign-up states

With the card hold and automatic approval (D-340; built, not applied: `sql/zella_signup_hold.sql`):

```mermaid
stateDiagram-v2
  [*] --> started: account created
  started --> consented
  consented --> business_saved
  business_saved --> teach_saved: top 3 questions answered
  teach_saved --> receptionist_saved
  receptionist_saved --> plan_chosen
  plan_chosen --> reviewed
  reviewed --> held: Stripe confirms the hold
  held --> checklist_done: Teach Siva cards, ID, phone, notifications
  checklist_done --> submitted
  submitted --> approved: clean, approved automatically
  submitted --> approved: a person approves
  submitted --> changes_requested: a person asks for changes
  changes_requested --> submitted: owner fixes and resubmits
  submitted --> declined: a person declines
  declined --> hold_released: hold cancelled, nothing charged
  held --> hold_released: 6 days, or no agreement recorded
  checklist_done --> hold_released: 6 days
  submitted --> hold_released: 6 days, nobody decided
  changes_requested --> hold_released: 6 days
  hold_released --> held: owner pays again
  approved --> paid: Stripe confirms the capture
  approved --> hold_released: capture refused, the hold had lapsed
  paid --> live: provisioning and go-live checks pass
  started --> abandoned: 30 days, unpaid
  consented --> abandoned
  business_saved --> abandoned
  teach_saved --> abandoned
  receptionist_saved --> abandoned
  plan_chosen --> abandoned
  reviewed --> abandoned
  hold_released --> abandoned: 30 days, no new hold
  abandoned --> [*]: data removed
  live --> [*]
```

Rules:
- Only the server moves the state, and only forward, except `changes_requested -> submitted` and
  `hold_released -> held` (pay again: a new hold; the checklist, cards and answers are kept, and a checklist that was
  complete returns to `checklist_done` so one Submit sends it again).
- Steps 3 to 8 can be edited until `held` (an edit never moves the state back; after the review it marks the review
  stale); after `held`, those steps are closed here (`STEP_CLOSED`) and the plan changes only through billing (or by
  paying again after a release, which reopens Review). The Teach Siva cards stay editable on the checklist until Submit,
  and again while changes are asked for.
- `approved` starts provisioning (§10.21.6), whose first step is the capture; `paid` is set only from Stripe's
  `payment_intent.succeeded` for our held PaymentIntent. No outside action that costs money runs before `paid`.
- `declined` ends at `hold_released` when Stripe confirms the cancel (`payment_intent.canceled`); `refunded` is no
  longer reached by a sign-up (it stays for a business already charged, through the normal refund path, §6.7).
- Built in part 1 (`sql/zella_self_signup.sql`): `started` to `reviewed`. Built today on main and the branches (before
  D-340): `paid` (first invoice), `checklist_done`, `submitted`, `approved`, `changes_requested`, `declined`,
  `refunded`. `held` and `hold_released` come with the hold (§10.21.15).
- `live` is set when the go-live checks pass (REQ-LC-14).


#### 10.21.4 Data (new and reused)

**New table `signup_applications`** (built in part 1, `sql/zella_self_signup.sql`, not applied): `id`, `user_id`,
`business_id` (unique, from the Business step), `status`, `source` ('web' | 'app'), `business_key` (the idempotent key
of the Business step), `consents` (kind: version, sha256, when), `draft` (the Teach Siva cards with their hashes, the
voice, the plan), `review` (the hashes confirmed, stale after an edit), `risk_flags` (matches, strong, existing_owner_of,
staff_at, free_email), the normalised match columns (`norm_name`, `norm_domain`, `norm_phone`, `norm_address`,
`email_domain`), and for the later parts `phone_choice`, `reserved_number_masked`, `test_call_at`, `submitted_at`,
`decided_at`, `decided_by`, `decision`, `decision_reason`, `changes_requested`; `started_at`, `updated_at`.
- **One OPEN application per user**: a partial unique index on `user_id` while the status is open (not approved, live,
  declined, refunded or abandoned), so an owner may add another business later but never run two sign-ups at once.
- Indexes: `user_id`, `(status, submitted_at, id)` for the admin queue (read by keyset pages), each match column.
- Row security: the applicant reads their own row, an admin with `businesses.view` reads all (there is no separate
  `businesses.review` permission on production; the admin decision itself, part 5, needs `businesses.manage`). App
  users are granted only the plain columns: `risk_flags`, the match columns and the reviewer's notes are never
  readable by them; the review page reads them through server functions (part 5). Nobody writes the table except the
  `zella_signup_` functions.

**New column `businesses.origin`** ('team' | 'self_signup'), default 'team', readable by app users like every column. The
trigger `zella_signup_live_guard_trg` refuses making a self signed up business active or live before its application is approved.

**Consents** are kept in the application until approval (the current text's version and sha256), then copied to
`legal_acceptances`; the "how calls are handled" text is the platform setting `signup_calls_consent`.

##### Data at a glance

```mermaid
erDiagram
  AUTH_USERS ||--o| SIGNUP_APPLICATIONS : "starts one"
  BUSINESSES ||--|| SIGNUP_APPLICATIONS : "has (origin self_signup)"
  BUSINESSES ||--|| OWNER_ONBOARDING : "progress"
  BUSINESSES ||--o{ OWNER_ONBOARDING_SECTIONS : "confirmed sections"
  BUSINESSES ||--o{ LEGAL_ACCEPTANCES : "consents"
  BUSINESSES ||--o{ BILLING_PAYMENT_CONSENTS : "payment consent"
  BUSINESSES ||--o{ SUBSCRIPTIONS : "plan"
  BUSINESSES ||--o{ BUSINESS_VERIFICATION_DOCUMENTS : "ID photos"
  BUSINESSES ||--o{ NUMBER_ORDERS : "reserved, then bought"
  BUSINESSES ||--o{ SETUP_TEST_CALLS : "test call"
  BUSINESSES ||--o{ BILLING_REFUNDS : "refund on decline"
  BUSINESSES ||--o{ PROVISIONING_STEPS : "after approval"
  SIGNUP_APPLICATIONS {
    uuid id PK
    uuid user_id
    uuid business_id
    jsonb consents
    jsonb draft
    text status
    text source
    jsonb risk_flags
    text phone_choice
    text reserved_number_masked
    text decision
    text decision_reason
    jsonb changes_requested
    timestamptz submitted_at
    timestamptz decided_at
    uuid decided_by
  }
```

**Reused:**
- `owner_onboarding`, `owner_onboarding_steps`, `owner_onboarding_sections` (progress and confirmed sections);
- `legal_acceptances`, `billing_payment_consents`;
- `business_verification_documents`, `identity_verification_events`;
- `number_orders`, `setup_test_calls`;
- `billing_refunds`, the audit log.


#### 10.21.5 Server functions

All are `security definer` with a pinned search path, version-guarded in their migration file with an exact rollback.
The applicant functions take **no application or business id**: each finds the caller's own open application from
`auth.uid()`, so another tenant's draft can't be named, and a refusal never says whether someone else's id exists. Each
passes one gate (`zella_signup_gate`): the switch (`SELF_SIGNUP_OFF`), a signed in user, limits per user (30 a minute,
600 a day) and per IP when the request carries one (300 a minute), a lock on that user only, and the step it needs
(`STEP_NOT_READY`; `STEP_CLOSED` after payment). Each checks sizes (`TOO_LARGE`), moves the state only forward and
writes an audit row (`signup.<step>`).

| Function | Who | What |
|---|---|---|
| `zella_signup_start()` | signed in user | Opens the application, or answers the open one; an owner or staff of another business may (Add another business); an admin account may not (`ADMIN_ACCOUNT`). **Built** |
| `zella_signup_email_exists(email, ip)` | server (the sign-up edge function, after the bot check) | True or false only; 10 a minute and 50 a day per IP, 20 a day per email; audited with a sha256. **Built** |
| `zella_signup_consent(kind, version, hash, accept)` | applicant | Records each consent against the current text (`CONSENT_CHANGED` otherwise). **Built** |
| `zella_signup_business_save(payload, key)` | applicant | Creates (idempotent key) or updates the draft business; `INDUSTRY_NEEDS_TEAM`; duplicates flagged. **Built** |
| `zella_signup_teach_save(section, content, confirmed)` | applicant | Saves one Teach Siva card with its hash. **Built** |
| `zella_signup_voice_save(voice_id, languages)` | applicant | An approved voice, English and/or Spanish. **Built** |
| `zella_signup_plan_choose(tier, interval, addons)` | applicant | Against the current price list; Custom refused. **Built** |
| `zella_signup_review_confirm(section_hashes)` | applicant | The hashes must be the current ones (`REVIEW_CHANGED`). **Built** |
| `zella_signup_status()` | applicant | Where they are, what's saved, the next step and the hashes; one indexed read, no writes, never the flags. **Built** |
| `zella_signup_checkout_preview()` | applicant | Read only: the caller's own reviewed application's quote (plan, setup fee, add-ons, total), or what was paid; no checkout, no Stripe. **Built** |
| `zella_signup_checkout_start(key, expected_total)` via billing-api `signup_checkout_start` | applicant | On arrival, no agreement yet. `PRICE_CHANGED` when the total shown differs; the caller's own reviewed application; server price (plan + setup fee + add-ons, pinned price list); never a trial; automatic payment on; the refund promise kept; one checkout per priced choice (reused on reload); `PAYMENT_HELD` after a held payment. **Built** (`sql/zella_signup_checkout.sql`) |
| `zella_signup_checkout_agree(consent_hash, expected_total)` via billing-api `signup_checkout_agree` | applicant | At Pay, before Stripe's confirm: the D-329 words' sha256, the price again (`PRICE_CHANGED`), then the consent record for the open checkout. A checkout paid without it is held (needs review, owners alerted), never paid. **Built** |
| `zella_signup_checkout_continue(checkout, livemode)` | server | The next Stripe command from the outbox (customer, product, plan price, setup fee, each add-on's recurring price, the session), `local_kind` signup_checkout. **Built** |
| `zella_signup_checkout_status()` via billing-api `signup_checkout_return` | applicant | Their payment: not started, open, processing or paid (paid only from the first invoice's binding). **Built** |
| `zella_signup_number_reserve(area_code)` | applicant, after paid | Reserves a number, buys nothing |
| `zella_signup_test_call_request()` | applicant, after paid | One 2-minute test, capped |
| `zella_signup_submit()` | applicant | Checks the checklist (with D-340: the seven Teach Siva cards too, and a hold still valid), moves to `submitted`, runs `zella_signup_auto_decide`, notifies admins when it waits |
| `zella_admin_signup_list(filter, after, limit)` | admin `businesses.view` | The New signups queue: keyset pages, waiting ones oldest first with strong matches first, contact details masked, risk flags in words, the counts. With D-340 also the hold's deadline ("Hold ends in 30 hours") and "Approved automatically". **Built** (`sql/zella_signup_approval.sql`) |
| `zella_admin_signup_get(id)` | admin `businesses.view` | One signup's review: business, owner (email masked), the ID photo's record (its picture through the Verification desk's one minute link), receptionist and Teach Siva, plan and payment, phone (masked), test call, risk flags, the decision, the refund, the provisioning job and the AI models to choose from. **Built** |
| `zella_admin_signup_decide(id, decision, reason, changes, ai_model)` | a Zella Voice owner (`zella_platform_is_approver`) with an authenticator code from the last 5 minutes (aal2 and a totp sign-in no older than 300 seconds, as `mfa_gate.ts`) | Approve (the AI model required, D-337: the platform default or an approved model with passing test calls; one provisioning job, every step waiting), ask for changes (items picked from the server's list `zella_signup_reasons()`, never typed, D-338; each reopens its place: the business, Teach Siva or receptionist step, or the ID photo or phone row; an optional note up to 500 characters) or decline (one reason picked from the list, a note required only for "Other"; the full refund). The audit keeps the codes; the business sees only the words. Idempotent per state; a second, different decision is refused (`ALREADY_DECIDED`). Audited; the in-app notice and email J1, J2 or J3 (recorded, sent only while `email_live` is on); the new signup alert resolved. **Built**. With D-340: approve queues the capture (provisioning step 1); decline queues the release, no refund |
| (inside decide, decline) | server | Before D-340: the full refund: every succeeded Stripe payment of the signup, what it still has free, as one `error` refund each through `billing_refunds` and the billing outbox (key `signup_decline:<payment>`, so never twice), and the subscription cancelled at once (outbox key `signup_decline:<subscription>`). A trigger on `billing_refunds` moves the application to refunded once every paid payment is refunded in full by processed refunds (its own and earlier ones); when earlier refunds already cover every payment, no refund is created and it settles at once, or when they are processed (#928 review). An earlier refund the decline left alone that later fails or is rejected frees its amount: the same trigger creates a decline refund for the freed amount (key `signup_decline:<payment>:after:<failed refund>`, one per failed refund, serialized on the payment row, so two workers never make two). A decline refund that fails is never retried on its own: the Zella Voice owners get one urgent `signup_refund_failed` alert and the application stays declined until processed refunds cover everything paid (#928 review). **Built**. With D-340: replaced by `zella_signup_hold_release(application, reason)` for a held application |
| `zella_signup_hold_recorded(payment_intent)` (D-340) | server, from `payment_intent.amount_capturable_updated` | Our own PaymentIntent (metadata and stored id), `requires_capture`, amount equal to the quote, agreement recorded: the application moves to `held` with `hold_expires_at` (Stripe's `capture_before`) and `hold_deadline` (the earlier of 6 days and `capture_before` minus 12 hours). No agreement: the release is queued at once |
| `zella_signup_auto_decide(application)` (D-340) | server, inside submit | The automatic approval rules (§10.21.15); approves with the platform default AI model and an audit row `signup.auto_approved`, or leaves it waiting with the reasons for the reviewer |
| `zella_signup_hold_release(application, reason)` (D-340) | server | Queues the PaymentIntent cancel in the outbox (`decline`, `review_timeout`, `no_agreement`), idempotent; `hold_released` only when Stripe confirms (`payment_intent.canceled`) |
| `zella_signup_hold_sweep()` (D-340) | cron, every 15 minutes | The hold timeout job: alerts the owners at day 5, reminds the applicant to finish the checklist, releases at the deadline (§10.21.15) |
| `zella_signup_abandon_sweep` | cron | Marks unpaid drafts abandoned after 30 days and removes their data per retention (with D-340: also a released hold with no new hold for 30 days) |

##### Sequences

**Account and start**

```mermaid
sequenceDiagram
  actor O as Owner
  participant W as Web app
  participant A as Supabase Auth
  participant R as zella_signup_start
  O->>W: Continue with email
  W->>A: request code (bot check token)
  A-->>O: 6-digit code by email
  O->>W: enters code
  W->>A: verify code
  A-->>W: session
  W->>R: start (once per user)
  R-->>W: application, current step
```

**Payment**

```mermaid
sequenceDiagram
  actor O as Owner
  participant W as Web app
  participant B as billing-api
  participant D as Database
  participant S as Stripe
  W->>D: zella_signup_checkout_preview: the total on arrival (read only)
  W->>B: signup_checkout_start (key, the total shown), on arrival
  B->>D: zella_signup_checkout_start: own reviewed application, server price (PRICE_CHANGED if it moved), no agreement yet
  B->>S: customer, product, prices, add-on prices, Checkout Session (with D-340: payment mode, manual capture, card saved for renewals)
  B-->>W: client secret (after checking the session is ours and the amount is ours)
  O->>W: card or wallet in Stripe's own frames (never reach Zella Voice), ticks I agree, presses Pay
  W->>B: signup_checkout_agree (sha256 of the words, the total shown)
  B->>D: zella_signup_checkout_agree: words, price again (PRICE_CHANGED), consent recorded for this checkout
  W->>S: confirm (only after the agreement is recorded)
  S-->>B: webhooks: session completed, then the hold (amount capturable)
  B->>D: hold recorded, application held (released at once if no agreement was recorded)
  W->>B: signup_checkout_return
  B-->>W: held, show the checklist
```

**Submit, review and approve**

```mermaid
sequenceDiagram
  actor O as Owner
  participant W as Web app
  participant D as Database
  participant N as Notices and email
  actor Z as Zella Voice owner
  participant P as owner-provision-business
  O->>W: Submit for approval
  W->>D: zella_signup_submit
  D->>N: alert the Zella Voice owners now
  N-->>Z: New sign-up to review
  alt clean sign-up (D-340)
    D->>D: zella_signup_auto_decide approves, platform default AI model, audited
  else flagged
    Z->>D: zella_admin_signup_decide approve (authenticator code)
  end
  D->>P: start provisioning
  P->>P: capture the hold, make the subscription, then buy number, create receptionist, link, go-live checks
  P->>D: business live
  D->>N: Approved email
  N-->>O: You're live
```

**Decline and release (D-340, replacing the full refund)**

```mermaid
sequenceDiagram
  actor Z as Zella Voice owner
  participant D as Database
  participant B as billing-api
  participant S as Stripe
  participant N as Notices and email
  actor O as Owner
  Z->>D: decline with a reason
  D->>D: state declined, release command in the outbox
  D->>B: cancel the held PaymentIntent
  B->>S: cancel (nothing was captured)
  S-->>B: payment_intent.canceled
  B->>D: state hold_released
  D->>N: Declined notice and email with the reason
  N-->>O: you weren't charged, what happens to your data
```

Edge functions: `billing-api` (new mode), `owner-onboarding` (ID upload, reused), `owner-provision-business` (called
on approval to buy the number and create the assistant, reusing the admin path), `platform-emails` (the emails in
section 8).


#### 10.21.6 On approval: provisioning (automatic, end to end; owner, 21 Dec 2026, D-336)

The owner's requirement: once a Zella Voice owner approves a sign-up, everything connects on its own: "vapi creates
agent for that business telnyx and everything resend and everything should get connected". Approval starts **one
provisioning job**, `zella_signup_provision`, and nobody has to click anything else. The job reuses what the admin's
Create Business already uses; only the joining is new.

**How the job runs.**
- Approval (`zella_admin_signup_decide`, approve) writes the job and wakes a worker, the same queue, worker and wake
  pattern as the receptionist sync (`sql/zella_assistant_sync_queue.sql`, `_worker.sql`, `_wake.sql`, applied 20 Dec
  2026). The worker calls the edge functions that already talk to each provider (`owner-provision-business`,
  `assistant-sync`, `billing-api`, `platform-emails`).
- The steps run in a fixed order. Each one is **idempotent** (a key per business and step, so a retry never buys a
  second number, makes a second receptionist or sends a second email) and **retryable**.
- Each step writes its state to `provisioning_steps` (the table the admin setup already writes, SET-ONB-RETRY in
  `owner-provision-business/lifecycle.ts`) as one of: **Done**, **Waiting**, **Failed**, in words, with the reason.
- **Behind its existing live switch (`NN-3`).** A step whose switch is off does nothing real and shows
  **"Waiting for <the switch in words>"** (for example "Waiting for number buying to be turned on"), never Failed. When
  the owner turns the switch on, the job picks the step up again by itself.
- **Failure:** a failed step stops the steps that depend on it, keeps the ones already done, and raises one alert to
  the Zella Voice owners. Try again on the admin's sign-up review reruns that step and continues. Three automatic
  retries with growing waits come first for provider timeouts.
- **What people see:** the admin's New sign-ups review shows every step with its state and Try again. The business
  owner sees "Almost ready. We're connecting your number and Siva." with a simple progress list, and the Welcome screen
  ("Siva is live") only when every step is Done.

**Built, not applied (22 Dec 2026, D-351; `sql/zella_signup_provision.sql`, tests `tests/signup_provision/run.sh`).** The
runner is a database job (`zella_signup_provision_sweep`, every minute, `FOR UPDATE SKIP LOCKED`), not a call to the edge
functions: step 2 runs Create Business's own saves in the database with the inputs owner-provision-business builds for the
wizard (`zella_signup_setup_inputs`), and a test proves the result is the same rows as Create Business for the same answers
(REQ-LC-03). The provider steps never call a provider: the number waits for `number_orders_enabled` (NN-3); once it is on,
the signup's approval is the number's approval (owner, 22 Dec 2026, D-351, replacing AP4's second person for a signup's
first number only): the number worker `signup-number-worker` (D-356; woken each minute by `zella_dispatch_signup_number`,
X-Zella-Secret from the Vault `zella_signup_number_secret`, claims at most 5 jobs with `zella_signup_number_claim`, SKIP
LOCKED, a token and a 10 minute lease) asks Telnyx for an available local number with voice and texts by the rule: the
chosen area code (`zella_signup_area_code`; for "Keep my number", the kept number's), then the business's city and state,
then its state; the database refuses a number outside the rule's area code or state (REGION_MISMATCH). It calls
`zella_signup_number_order`, which asks for it through `zella_number_order_request` and approves it with the signup, once
per job and round (`zella_signup_number_key`; a second number is refused, KEY_REUSED), audited; the worker then places it
through the one purchase code (`_shared/telnyxNumbers.ts`, shared with owner-provision-business, and
`zella_number_order_claim` / `zella_number_order_finish`, which assigns it). Telnyx has no idempotency key on number
orders, so the attempt is recorded before it is sent (`number_order_attempts`, our `customer_reference`
`zella-voice-<order id>`) and an outcome that isn't clear is looked up, never sent again blindly: adopted when found,
sent once more only after 30 minutes and 4 clean checks that find nothing, else stopped with one urgent alert
(`number_order_unresolved`) for a person (D-356). Provider errors retry after 1 and 5 minutes,
then the step fails with one alert. No number found: the step waits (`no_number_found`), both owners get one urgent alert
(`signup_number_not_found`), and the Setting up card offers **Pick a number** (the business's Phone page) and **Search
again** (a new round). **Automatic approvals act as the system identity "Zella Voice automatic approval" (D-356):** the
permission checks run as the owner who switched `signup_auto_approve_live` on (`zella_signup_provision_actor`), and inside
the job's transaction (`zella_signup_provision_context`) a trigger on `audit_logs` (`zella_audit_system_actor`) adds the
label to each row's detail (`actor` `zella_voice_automatic_approval`, `actor_name`, `enabled_by`: that owner's id) and
never touches `user_id`. It believes only the job's own row, which holds the running transaction's id (`system_xact`,
written by server functions only), so nobody can label or hide their own action. The admin card says "Approved
automatically by Zella Voice automatic approval, after all N checks passed."; the audit log, a business's Activity, the
home page and the export say "Approved automatically (Zella Voice automatic approval)"; the orders list names it too. The receptionist asks the existing sync (`zella_assistant_mark_wanted`) only while
`dedicated_receptionist_live` is on; texting registration is a Finish setting up card; go live waits for a person to run
the checks (BIZ-9, REQ-LC-14). The owner's other answers (22 Dec 2026, D-351): the signup's hours card is Create
Business's day by day picker (`web/src/signup/HoursDays.jsx` reuses the wizard's `DayRow`), confirmed only with real
opening times (`zella_signup_teach_save` replaced, HOURS_INVALID; `zella_signup_week_problem`), and saved as opening
times by the hours save; the industry's default automations are on from the start, saved by Create Business's own
`zella_setup_save_automations` with the rows the wizard sends (`zella_signup_automation_inputs`, held as data and
checked against the wizard's code by `signup_automation_defaults_test.ts`; the plan decides which may be on); sending
still waits for each automation's own switches; the applicant's own verified account becomes the active owner at once
(`zella_signup_owner_seat`, no invitation email; only the person who sent the signup, email verified, once; never when
another person already holds the seat). Retries after 1
and 5 minutes, then failed with one urgent alert (`signup_provision_failed`); Try again on the signup page (businesses.manage,
audited). The signup page's side panel shows a Setting up card (`web/src/admin/signups/SettingUp.jsx`).

**The steps, in order.**

| # | Step | Provider | What it does | Live switch | Exists today / to build |
|---|---|---|---|---|---|
| 1 | Payment confirmed | Stripe, the payment service | With D-340: captures the held PaymentIntent (idempotency key per application), waits for `payment_intent.succeeded`, then creates the subscription with the saved card, its first renewal one period after the capture and no invoice now (§10.21.15); automatic payment on with the owner's consent recorded (D-329). Every later step waits for this one | `payments_live` (on) | Checkout and webhook exist and are applied (`sql/zella_stripe_checkout.sql`, `billing-api`, `billing-webhook`); the consent version (D-329) is built in the renewal pull requests. To build: the `self_signup` checkout mode (build order step 3) |
| 2 | Draft becomes real | Zella Voice | The approved draft (business, Teach Siva cards, voice, plan) is copied into the real business, knowledge, hours, services and voice tables; the owner's membership is made; consents are copied to `legal_acceptances` | none (internal) | To build. Reuses the save functions the admin setup uses (`owner-provision-business/setup_saves.ts`) |
| 3 | Phone number | Telnyx, the phone carrier | Buys the number reserved at sign-up, or, for "Keep my number", buys the Zella Voice number the owner forwards to (D-320); assigns it to the business | `number_orders_enabled` (off) | Number orders exist and are applied (`sql/zella_number_orders.sql`, `zella_number_order_assign`, `owner-provision-business/providers.ts`). To build: the order is placed by the approval itself (the sign-up approval is the owner approval D-320 asks for), not by a second request |
| 4 | Texting profile | Telnyx | Creates the business's own messaging profile (D-293) and links the number | `number_orders_enabled` to create; sending texts waits for `sms_live` (off) | Exists and is applied (`sql/zella_messaging_profiles.sql`, `messaging_profile_create` in `providers.ts`). To build: call it from the job |
| 5 | Texting registration (10DLC) | Telnyx | Starts the business's carrier registration with the sign-up details prefilled; the team checks and submits it (D-93, COM-10) | none to start; texts wait for approval and `sms_live` | Exists and is applied (`sql/zella_texting_registration.sql`, `owner-provision-business/texting.ts`). To build: prefill and start from the job |
| 6 | Receptionist | Vapi, the voice provider | Creates or syncs the business's own receptionist from its settings and knowledge, with the Cartesia voice it chose (Katie by default) | `dedicated_receptionist_live` (off) | Exists and is applied 20 Dec 2026 (`sql/zella_dedicated_receptionist*.sql`, `assistant-sync`). The Cartesia only change is being built. To check: whether Vapi uses its own Cartesia access or needs a Cartesia credential added in Vapi (not verified) |
| 7 | Number linked | Vapi and Telnyx | Links the number to the receptionist so calls reach Siva | `dedicated_receptionist_live` and `number_orders_enabled` | Exists in the receptionist sync and number import; to build: call it from the job |
| 8 | Automations | n8n, the automation workers | Turns on the automations the plan includes | `n8n_dispatch_enabled` (on); anything they send waits for `calls_live`, `sms_live`, `email_live` (off) | The plan rules are built, not applied (`sql/zella_automation_plan_rules.sql`, `owner-provision-business/automation_plan.ts`). To build: call them from the job |
| 9 | Emails | Resend, the email service | Sets up the business's sender and sends the Welcome email | `email_live` (off): recorded, not sent, while off | Platform emails exist and are applied (`sql/zella_platform_emails.sql`, `platform-emails`, `business-email`). To build: the sign-up emails (§10.21.8) |
| 10 | Go-live checks | Zella Voice | Runs the go-live checklist (`activation_tests`, `zella_activation_report`, `zella_request_activation`, REQ-LC-14), including test calls on the real line, and offers the owner two-step sign-in, optional (D-337) | `setup_test_calls_live` (off) for the test calls | The checklist exists (applied); test calls exist (`sql/zella_setup_test_calls.sql`). To build: the optional two-step sign-in offer and running the checklist from the job |
| 11 | Live | Zella Voice | Sets the business live and shows Welcome | the business's own go-live | Exists (`zella_request_activation`); the self sign-up guard (`zella_signup_live_guard_trg`, step 1) allows it only after approval |

```mermaid
flowchart TD
  AP["Approved by a Zella Voice owner"] --> J["One provisioning job<br/>zella_signup_provision"]
  J --> S1["1 Payment confirmed<br/>capture the hold, then the subscription<br/>Stripe, the payment service"]
  S1 --> S2["2 Draft becomes the real business"]
  S2 --> S3["3 Phone number<br/>Telnyx, the phone carrier"]
  S3 --> S4["4 Texting profile and<br/>5 registration started"]
  S2 --> S6["6 Receptionist<br/>Vapi, the voice provider, Cartesia voice"]
  S3 --> S7["7 Number linked to Siva"]
  S6 --> S7
  S2 --> S8["8 Automations<br/>n8n, the automation workers"]
  S2 --> S9["9 Sender and Welcome email<br/>Resend, the email service"]
  S7 --> S10["10 Go-live checks<br/>test calls, two-step sign-in offered"]
  S4 --> S10
  S8 --> S10
  S9 --> S10
  S10 --> LIVE["11 Live: Welcome, Siva is live"]
  SW{{"A step's live switch is off"}} -. shows .-> WT["Waiting for the switch, in words<br/>picked up again when it turns on"]
  ER{{"A step fails"}} -. shows .-> RT["Admin review: the step, the reason, Try again<br/>Owner sees: Almost ready"]
```

#### 10.21.7 Security and abuse


```mermaid
flowchart LR
  subgraph Public["Public, untrusted"]
    V["Visitor"]
  end
  subgraph Gate["Gates on every public door"]
    G1["Bot check"] --> G2["Rate limits<br/>per IP and email"] --> G3["Size limits"]
  end
  subgraph Applicant["Signed-in applicant"]
    O["Own draft only<br/>(row-level security)"]
  end
  subgraph Review["Zella Voice owners"]
    Z["Queue with risk flags<br/>authenticator code to decide"]
  end
  V --> G1
  G3 --> O
  O -->|submit| Z
  Z -->|approve| LIVE["Outside actions allowed:<br/>number, receptionist, messages"]
```

- **Bot check:** Turnstile on the email code request (Supabase Auth's captcha, not to be turned on yet: §10.21.10 step 2) and in the sign-up edge function before
  the email check; it runs invisibly. The edge function accepts a token only when Cloudflare says it was solved, on one
  of our own addresses (`TURNSTILE_HOSTNAMES`), for this action (`signup_email`). With no address set it answers "not
  available" and spends no token, and the screen goes on to the email code (audit C1). A token works once, so the email
  check and Supabase Auth's code request each take their own from the same widget. Auth checks its own token and doesn't
  look at the action; the widget's allowed hostnames in Cloudflare are what limit it to our address.
- **Rate limits:** Supabase Auth's limits on code requests per email and per IP, plus our own per user (30 sign-up
  actions a minute, 600 a day, 5 starts a day), per IP when the request carries one (300 a minute), and on the email
  check (10 a minute and 50 a day per IP, 20 a day per email). A size limit on every payload.
- **Payment:** Stripe Radar (Stripe's fraud check) on; card country vs business country flagged (part 3).
- **Data rules (RLS):** an applicant sees only their own row and never its risk flags; admins read sign-ups with
  `businesses.view`; owner phone numbers are never shown on the admin.
- **No outside action before approval:** no number, no assistant, no customer messages, no CRM membership.
- **Audit:** every step, consent, decision and refund is in the audit log; the email check keeps only a sha256.
- **Secrets:** Turnstile and provider keys live only in Supabase and edge function secrets, set by the owner; never
  in the repo or the chat.

##### An email that already has an account (owner's explicit choice, 21 Dec 2026, D-333)

The Account step says at once "This email already has a Zella Voice account. Sign in instead.". The owner chose this
knowing the trade-off: anyone can type emails to learn which ones belong to customers. The server keeps that narrow:
`zella_signup_email_exists` answers only true or false, only behind the edge function that checks the bot token, with
the limits above, and is audited without the email. Supabase Auth keeps one account per email, the code goes only to
the real inbox, and Google or Apple sign-in joins an existing account only through a verified email, so a second
person can never take over the first one's account or application (each application is tied to its own user id).
After signing in, an existing user gets "Add another business" (§10.21.2).

##### Another sign-up with the same name, website, phone or address (owner, 21 Dec 2026, D-333)

Duplicates never block and never show to the applicant. At the Business step the server compares, normalised:
- the name (case, punctuation, spacing, and suffixes such as LLC, Inc, Co, Ltd, Corp);
- the web domain (no scheme, no www, no path);
- the phone (the last 10 digits);
- the address (street words shortened, city, state, 5 digit ZIP);
- the owner's email domain against websites and other applicants' email domains (free email domains such as
  gmail.com are ignored),

with every business that is not cancelled, whatever its origin, and every open application. Matches go into
`risk_flags` with the kind of match and the matched business or application, for the reviewer only ("Same website and
phone as Live Plumb"). A name alone is a low flag; website and phone, or phone and address, matching a live business is
strong (`risk_flags.strong`, sorted first in the queue). Two applicants saving the same details at the same moment are
both flagged: each save takes a lock per normalised value (never a global one), in a fixed order, so the second waits
for the first and then flags both. Owners and staff of other businesses are flagged `existing_owner_of` / `staff_at`.

##### Many sign-ups at once (owner, 21 Dec 2026, D-333)

- **No platform-wide lock or hot row on the sign-up path.** Each call locks only its own user (an advisory lock on
  the user id) and its own application row; the duplicate check locks only the values being saved. The
  schema-change lock is taken only by the migration itself.
- **Uniqueness by constraints, not by luck:** one open application per user (a partial unique index), one
  application per business, one business per idempotent key (`businesses.creation_key`, and per user in
  `signup_applications`), so racing requests can't make duplicates.
- **Rate limit counters** are one row per key and minute (`rate_limits`), never one global counter.
- **Indexes** for every lookup (user, queue, match columns); the admin queue is read in keyset pages;
  `zella_signup_status` is one indexed read with no writes.
- **Load test** (`tests/self_signup/load.sh`, isolated copy only): 300 and 500 users at once, each running start,
  consent, business, Teach Siva, voice and plan, plus 50 retries of the same call from one user. No deadlock, no
  duplicate application or business, no application tied to another user, every call ended in success or a clear
  code (only the retries hit `RATE_LIMITED`). On the test machine, per call p95 about 10 to 15 ms (business save about
  100 ms, with the duplicate check), max under 200 ms; 500 sign-ups in 12 seconds over 90 connections.
- **That proves the database logic, not production capacity.** Before `self_signup_live` goes on, the deploy steps
  check the real Supabase plan's connection and pool limits, compute size and Auth's email limits.

#### 10.21.8 Emails and notices

| When | To | Via |
|---|---|---|
| Code to sign in: "Here is your Zella Voice code: 123456. It works for 10 minutes. If you didn't try to sign in, you can ignore this email. Your account is safe." (the Supabase Auth email template, set by the owner) | Applicant | Supabase Auth email (Resend, the email service) |
| Card held, nothing charged yet (D-340) | Applicant | In-app + `platform-emails` (`email_live`) |
| Finish your checklist: the hold ends on <date> (day 4 after the hold, only if not submitted, D-340) | Applicant | In-app + `platform-emails` |
| A held sign-up is still waiting: the hold ends in 24 hours (day 5, D-340) | Zella Voice owners | Urgent in-app alert + email |
| Approved automatically (D-340) | Zella Voice owners | In-app notice: check the ID now |
| Payment received (the capture, after approval): A1 "Welcome, payment received" with our own receipt document (D-340) | Applicant | Billing emails (`email_live`); never Stripe's receipt |
| We couldn't review in time; the hold is released, you weren't charged, you can pay again (D-340) | Applicant | In-app + `platform-emails` |
| Submitted, we're reviewing | Applicant | `platform-emails` |
| New sign-up to review | Zella Voice owners | In-app notice + email |
| Changes requested | Applicant | `platform-emails` |
| Approved, you're live | Applicant | `platform-emails` |
| Declined, the hold is released, you weren't charged (D-340) | Applicant | In-app + `platform-emails` |
| Unfinished sign-up reminder (day 1 and day 3, before payment) | Applicant | `platform-emails` (opt-out link) |

While `email_live` is off, emails are recorded but not sent, and the screens never claim an email was sent.


#### 10.21.9 Screens (web, shadcn UI Kit)

- **Public, owner:** `/signup` (welcome), `/signup/account`, `/signup/consent`, `/signup/business`, `/signup/teach`,
  `/signup/voice`, `/signup/plan`, `/signup/review`, `/signup/pay`, `/signup/checklist`, `/signup/status`. The approved
  mock-ups (D-333): the Account step on the split sign-in design; the narrow steps on the kit's onboarding card ("Step
  N of 9", a progress bar, Back and Continue); Review and Payment on the kit's checkout layout with the summary on the
  right; Teach Siva wide, with the Try it chat beside the cards; the named step tracker on desktop; 44px targets.
- **Admin:** a New sign-ups page in the sidebar (queue, filters, risk flags), and a sign-up review page (side panel:
  business, receptionist, plan, payment, ID, phone choice, test call) with Approve, Ask for changes and Decline with
  a reason. Mock-ups exist: `KitSignupAdmin.jsx`. The review page shows the risk flags in words: "Same website and
  phone as <business>", "Already owns <business>", "Staff at <business>", "Name like <business>" (low), with strong
  matches marked and sorted first; the owner's phone stays masked.
- **Every screen has these states:** loading, saved, error in words with Try again, and "not available yet" when a
  switch is off.


##### Screen map

```mermaid
flowchart LR
  subgraph Owner["Owner (public, /signup)"]
    s1["/signup"] --> s2["/signup/account"] --> s3["/signup/consent"] --> s4["/signup/business"]
    s4 --> s4b["/signup/teach"] --> s5["/signup/voice"] --> s6["/signup/plan"] --> s7["/signup/review"] --> s8["/signup/pay"]
    s8 --> s9["/signup/checklist"] --> s10["/signup/status"] --> crm["CRM"]
  end
  subgraph AdminS["Zella Voice admin"]
    a1["New sign-ups queue"] --> a2["Sign-up review<br/>Approve · Ask for changes · Decline"]
  end
  s10 -. submitted .-> a1
  a2 -. decision .-> s10
```

#### 10.21.10 What the owner must set up (outside the code)

1. Turn on Google and Apple sign-in in Supabase Auth (Google Cloud and Apple Developer accounts, redirect URLs).
2. The bot check, once hosting gives the web app its address (it has none yet, so all of this waits; `app.example.com`
   stands for it):
   1. Cloudflare, Turnstile: create one widget; its allowed hostnames are exactly the web app's address, no `localhost`.
   2. Supabase, Edge Functions, Secrets: `TURNSTILE_SECRET_KEY` (the widget's secret key) and `TURNSTILE_HOSTNAMES` (the
      same address, hostname only: `app.example.com`; several are separated by commas, no `https://`, no `*`).
   3. The web app's build setting `VITE_TURNSTILE_SITE_KEY` (the widget's site key, not a secret), then build and publish.
   4. Deploy `signup-check` and try a sign-up on the real address before `self_signup_live` goes on.
   5. **Not yet:** Supabase Auth's own captcha (Authentication, Bot and Abuse Protection; provider Turnstile, the same
      secret key). It covers the whole project: sign in, password reset and emailed links as well as sign-up, and today
      only the sign-up screens send a token. Turned on now, it would refuse the admin and business sign in, password
      resets, and the invitation links that `staff-invite` and `owner-provision-business` send from the server. Those
      must be changed first. Until then the sign-up code request is held only by Auth's own rate limits.
3. Supabase Auth email: use Resend as SMTP and set the code email template in Zella Voice's words.
4. Approve the Terms, Privacy Policy and call-handling consent texts with counsel.
5. Turn on Stripe Radar rules.
6. Later, approve each live switch: `self_signup_live`, `number_orders_enabled`, `dedicated_receptionist_live`,
   `setup_test_calls_live`, `email_live`.


#### 10.21.11 Live switches

| Switch | Today | Needed for |
|---|---|---|
| `self_signup_live` (new) | off | the whole `/signup` flow |
| `signup_auto_approve_live` (new, D-340) | off | approving clean sign-ups automatically; while off every sign-up waits for a person |
| `payments_live` | on | payment |
| `voice_samples_live` | on | voice samples |
| `website_crawl_live` | off | "Import from your website" |
| `number_orders_enabled` | off | buying the number at approval |
| `dedicated_receptionist_live` | off | creating the assistant at approval |
| `setup_test_calls_live` | off | the test call |
| `email_live` | off | sending emails |
| `calls_live`, `sms_live` | off | real calls and texts after go-live |


#### 10.21.12 What exists and what is new

| Area | Today | New work |
|---|---|---|
| Welcome and demo | Mock-up only | Public page, sample call |
| Account | Sign-in only (`shouldCreateUser: false`) | Sign-up mode, Google and Apple on, captcha |
| Consent | Terms and privacy acceptance, payment consent | Call-handling consent kind, one screen |
| Business details | Admin wizard only | Owner functions and screens, origin, BIZ-8 check |
| Receptionist | Admin wizard only | Owner screen, draft settings |
| Plan | Owner can only accept | Owner choice from the price list |
| Review | Admin review, owner "Looks right" | Owner review with Edit |
| Payment | Checkout locked until ID; trial option | `self_signup` mode, no trial, no ID lock; with D-340 a card hold (payment mode, manual capture) and the subscription made at approval |
| ID check | Upload and manual desk | Reused, after payment |
| Phone number | Admin order with approval | Owner reserves; bought at approval |
| Test call | Admin only, 5 a day | Owner, 2 minutes, after payment |
| Approval | Missing | Queue, decide functions, admin pages; automatic approval of clean sign-ups (D-340) |
| Refund on decline | Manual refunds | With D-340: no refund; the hold is released on decline and after 6 days without a decision |
| Welcome | Invite flow finish screen | After approval, "Finish setting up" cards |
| Abuse prevention | None for sign-up | Captcha, limits, flags |


#### 10.21.13 Build order (each a pull request, reviewed, tests failing first)

1. **Database 1 (built 21 Dec 2026, not applied):** `signup_applications`, `businesses.origin`, `self_signup_live`,
   the start, consent, business, Teach Siva, voice, plan, review and status functions, the email check. Tests and a load
   test on the isolated copy.
2. **Sign-up screens 1 to 7 (built 21 Dec 2026, not deployed):** `web/src/signup/` (welcome, account, how Siva handles
   your calls, business, Teach Siva, voice, plan, review) on the kit, behind `self_signup_live`, against those functions;
   the route `/signup` (`publicRoute.js`); the edge function `signup-check` (is sign-up open; the existing-email check
   after Cloudflare Turnstile, the bot check, with the secret `TURNSTILE_SECRET_KEY` and our own addresses in `TURNSTILE_HOSTNAMES`; and the voices, the calls consent
   text, the industries and the current price list for a signed in person); `voice-sample` lets someone with an open
   sign-up hear samples, and the voice cards offer a preview line menu (Answering calls, Customer service, Booking,
   Sales, Emergency, After hours, "Write your own", 5 custom previews a day). Not in this part: reading the website (only
   for live businesses today, so Teach Siva says so and the owner types), "Try it" (it needs a live receptionist, so it
   opens after approval; no answer is ever made up). The receptionist's name (1 to 40 characters) and greeting (up to 300), and the locations
   choice (one or several), are saved in the application's draft (`zella_signup_voice_save`, `zella_signup_business_save`).
3. **Payment (built 21 Dec 2026, not applied or deployed; `sql/zella_signup_checkout.sql`, #922):** `billing-api`
   `signup_checkout_*` (no trial, no ID lock, the D-329 consent), screen 8. Review and Payment both show the server's
   own quote (`zella_signup_checkout_preview`, from plan chosen on), never a sum made in the browser. Cards only, Apple
   Pay and Google Pay included (the session's `payment_method_types`), because the approved autopay words say "saved
   card" (D-329).
4. **Checklist (built 21 Dec 2026, not applied or deployed; `sql/zella_signup_checklist.sql`; audit fixes 21 Dec 2026,
   D-339):** screen 9 at
   `/signup/checklist` (`web/src/signup/SignupChecklist.jsx`) and the Waiting screen at `/signup/status`
   (`SignupWaiting.jsx`), for a paid applicant only (paid, checklist_done, changes_requested). Five rows from the approved
   mock-up: payment (done), the ID photo (required; through owner-onboarding's upload path with `signup: true`, into the
   private bucket and the admin Verification queue, 10 a day), the phone (required: a new local number notes only the
   area code, nothing is bought, "Number search opens soon" while `number_orders_enabled` is off, the number is picked and
   bought at approval; or keep my number by forwarding, the number stored server only in `forward_number_e164` and shown
   as its last four, the phone company and when to forward kept (changing either saves without typing the number again:
   `keep_number`), the forwarding steps shown after approval when the
   Zella Voice number exists), notifications (required: email and the app; texts "Coming soon"; new calls, bookings,
   urgent calls and messages; stored in the draft and copied at approval, step 6) and one test call (recommended: the owner calls
   Siva from their own phone, no number asked for; up to 2 minutes, 3 a day, behind `setup_test_calls_live`, "Test calls
   open soon" while off; this part records the request only, connecting the test line is a later part, and no
   transcript is ever shown before a real call has one). Submit
   (`zella_signup_submit`) checks the ID is sent and the phone and notifications are done, moves the application to
   submitted and raises one urgent platform alert to the owners. Waiting: "This usually takes about 10 minutes", a four
   step track, the server read again every 15 seconds while the page is in view, then changes asked (the list, with
   "Send back for review"), approved or declined (placeholders until parts 5 and 6). No screen says an email was sent:
   the sign-up emails are part 7, and until then the pages say where to look (Billing for the receipt, this page for
   the answer). Tests: SQL 54 (fail first 9 of 54 pass), a load
   test of 301 applicants and 50 parallel Submits, Deno 35, web 13.
5. **Admin approval (built 21 Dec 2026, not applied or deployed; `sql/zella_signup_approval.sql`; since the D-348 layout
   the same day the list is Businesses, Signups and the review is on one signup's tabs and header, §10.21.16):** the New signups
   sidebar item at `/signups` (`web/src/admin/signups/SignupsPage.jsx`, the kit's list with status tabs) and the review at
   `/signups/<id>` (`SignupReview.jsx`: section cards, a sticky decision card, side panels to ask for changes or decline,
   a dialog with the authenticator code to approve, the required AI model select, the provisioning panel). Reading needs
   `businesses.view`; deciding a Zella Voice owner with a code from the last 5 minutes. Approve writes one
   `signup_provision_jobs` row with every step waiting (step 6 runs it). Decline refunds every payment in full through the
   existing refund outbox and cancels the subscription. The applicant's checklist shows the changes asked with where to
   fix each, and Waiting shows "Siva is getting ready" or the reason and the refund. Replaces
   `zella_signup_checklist_status` and `zella_signup_gate` (archived). Tests: SQL 100 (fail first 13 of 100 pass), a load
   test of 50 decisions at once and 30 clicks on one signup, web 12.
6. **Provisioning on approval** (§10.21.6, D-336) and the Welcome screen: the one job `zella_signup_provision` and its
   worker, joining what exists: the draft copied into the real business; Telnyx, the phone carrier (number at approval,
   messaging profile, 10DLC started); Vapi, the voice provider (receptionist with the Cartesia voice, number linked);
   n8n, the automation workers (plan automations); Resend, the email service (sender, Welcome); Stripe, the payment
   service (subscription confirmed, automatic payment on); the go-live checks, with two-step sign-in offered (optional). Each step behind
   its live switch, with its state on the admin review.
7. **Abuse and emails:** captcha, limits, risk flags, reminders, all emails. The Welcome page's voice sample (Katie,
   the answer line) is deferred to here: the sample service (`voice-sample`) needs a signed in person, and opening it
   to anonymous visitors needs its own limits and bot check (Welcome voice sample: deferred, audit 21 Dec 2026).
8. **Docs and rules:** update REQ-LC-03/14/21, REQ-BIL-12/29, BIZ-9 (D-320), PRODUCT §8.10, MEMORY.
9. **The redesign (D-340), on top of 3 to 6:** the card hold (payment mode, manual capture, the hold events, the
   release, the capture and subscription at approval), the light Teach Siva before payment and the full cards on the
   checklist, automatic approval, the hold timeout job. Which file changes where: §10.21.15.

Nothing goes to production without the owner's approval of each deploy and each switch.


##### Build order at a glance

```mermaid
flowchart LR
  B1["1 Database: applications,<br/>step functions, switch (built)"] --> B2["2 Screens 1 to 8"]
  B1 --> B3["3 Payment mode<br/>no trial, no ID lock"]
  B2 --> B3
  B3 --> B4["4 Checklist<br/>number reserve, test call, submit"]
  B4 --> B5["5 Admin approval<br/>queue, decide, refund"]
  B5 --> B6["6 Provisioning<br/>and Welcome"]
  B1 --> B7["7 Abuse checks<br/>and emails"]
  B6 --> B8["8 Docs and rules"]
  B7 --> B8
```

#### 10.21.14 Decisions (owner, 21 Dec 2026, D-332, D-333 and D-334)

1. **Review time:** "This usually takes about 10 minutes", at any hour (D-334). New sign-ups alert the owners at once.
2. **Test call:** recommended, not required, before Submit.
3. **Unpaid drafts:** reminders on day 1 and day 3, then removed after 30 days with no activity.
4. **Keep my number:** forwarding at sign-up; moving the number (porting) later from the CRM.
5. **Mock-ups approved (D-333):** Teach Siva, the voice carousel, Stripe's form with Apple Pay and Google Pay, the
   split sign-in for everyone, the smooth steps and the warm wording.
6. **An existing email:** said at once ("This email already has a Zella Voice account. Sign in instead."), knowing it
   shows which emails are customers; then "Add another business". Staff of another business may sign up their own.
7. **Still open:** owner sign-in security (an authenticator code optional or required after go-live); the review
   hours and the wording outside them; the final legal texts with counsel.
8. **The redesign (D-340):** a shorter path before payment (a quick Teach Siva; the full cards on the checklist), a
   card hold charged only at approval instead of charge and refund, released after 6 days without a decision (the
   owner is told and can pay again), and automatic approval of clean sign-ups (§10.21.15).

#### 10.21.15 Card hold, automatic approval and the hold timeout (owner, 21 Dec 2026, D-340; built, not applied)

The owner approved three changes on 21 Dec 2026: a shorter path before payment (§10.21.2, steps 5 and 10), a card hold
charged only at approval instead of charge and refund, and automatic approval of clean sign-ups. On main the charge and
refund design is built; this section replaces it.

**Build status (21 Dec 2026, branch `claude/self-signup-hold`): built, not applied.** One new pending file,
`sql/zella_signup_hold.sql`, after `zella_signup_approval` (it replaces 22 functions of the four earlier sign-up files
rather than editing them, archived for its exact rollback); the billing worker fetches the hold's PaymentIntent with its
latest charge; billing-api answers held and released; the screens follow below. Differences from the plan below, as
built: the hold emails are codes Y1 to Y5 (G, U and J are taken by the billing, business and approval emails); the first period's grant
records the payment, the ledger, our invoice record (`zv_signup_<payment intent>`, kind first, which queues A1) and a
receipt document, and opens the first period from the capture to the first renewal; the queue keeps its order (oldest
first) and shows the hold's deadline as a badge instead of sorting by it. Proven on the isolated copy only
(`tests/signup_hold/run.sh`, the release rehearsal); nothing has run against Stripe: §16.8 of PAYMENTS_ARCHITECTURE
lists the sandbox proofs that come first.

##### What Stripe supports (Stripe's documentation, read through the Stripe connector, 21 Dec 2026)

- **A hold** is a PaymentIntent with `capture_method: manual`, set on a Checkout Session through
  `payment_intent_data.capture_method`. After the customer confirms, the PaymentIntent is `requires_capture` and Stripe
  sends `payment_intent.amount_capturable_updated`; a capture takes the money, a cancel releases the hold
  ([Place a hold on a payment method](https://docs.stripe.com/payments/place-a-hold-on-a-payment-method)).
- **How long a hold lasts:** usually 7 days for an online card payment. The charge's
  `payment_method_details.card.capture_before` is the exact deadline for each payment; an authorization not captured by
  then is cancelled and the PaymentIntent becomes `canceled`
  ([Extended authorizations](https://docs.stripe.com/payments/extended-authorization)).
- **Extended holds (up to 30 days)** need IC+ pricing, cost Visa's extra 0.08% outside travel and rental, and the
  networks mean them for amounts not known in advance. Not used: our amount is known and 6 days fit inside 7.
- **Capture before expiry, automatically** (`capture_method: automatic_delayed`) is a private preview and would charge
  without an approval. Not used.
- **A subscription's first invoice can't be held:** Stripe doesn't support separate authorization and capture on
  subscriptions or invoices (Stripe's own guidance, through the connector). So the hold must be a one-time payment, and
  the subscription is made after it is captured.
- **Wallets:** Apple Pay and Google Pay are card payments and take a manual capture like a card; Checkout can limit
  manual capture to cards (`payment_method_options.card.capture_method`,
  [changelog 2025-09-30](https://docs.stripe.com/changelog/clover/2025-09-30/checkout-capture-method-per-payment-method)).
  The only wallet case Stripe lists as failing is eftpos Apple Pay in Australia; Zella Voice charges in USD in the
  United States. US bank account (ACH) can't be held, so the sign-up form offers cards, Apple Pay and Google Pay only.
- **A subscription that starts paid:** with `billing_cycle_anchor` one period ahead and `proration_behavior: none`,
  Stripe makes no invoice until that date ([Set the subscription billing renewal date](https://docs.stripe.com/billing/subscriptions/billing-cycle)).

##### The options weighed

| Option | What it is | Verdict |
|---|---|---|
| A. Checkout in setup mode, charge at approval | Saves the card, holds nothing | Rejected: no funds are checked, and a card can fail at approval after the setup work |
| **B. Checkout in payment mode with a hold, then the subscription at approval** | One PaymentIntent for the first period + setup fee + add-ons, `capture_method: manual`, the card saved for renewals; at approval, capture, then a subscription whose first renewal is one period later | **Chosen** |
| C. Hold the subscription's first invoice | `payment_settings` or the invoice's PaymentIntent with manual capture | Not possible: Stripe doesn't hold subscription or invoice payments |
| D. A subscription on trial until approval, plus a separate hold | Two objects for one payment | Rejected: a trial is not allowed (D-79), it sends trial emails, and two objects describe one payment |

Why B: "paid only when Stripe confirms" stays (held only from `payment_intent.amount_capturable_updated`, paid only
from `payment_intent.succeeded`, both for our own stored PaymentIntent); the D-329 agreement is recorded at Pay exactly
as today and its words are unchanged (they cover the saved card on each renewal date); and the chain is reused: the
outbox and its idempotency keys, billing-api's session and return actions, billing-webhook, the customer and the
recurring prices (made for the subscription), the renewal path from the first `subscription_cycle` invoice on.

##### The Stripe objects, step by step

| When | Call (through the billing outbox, each with an idempotency key) | What it carries |
|---|---|---|
| Payment opens | `POST /v1/customers`, the product, the recurring plan and add-on prices (as today) | The recurring prices wait for the subscription at approval |
| Payment opens | `POST /v1/checkout/sessions` | `mode: payment`, `ui_mode: custom` (as today), `customer`, `return_url`; one-time `line_items` through `price_data` on our product: "<plan>, first month" (or year), "Setup fee", each add-on's first period; `payment_method_types: [card]`; `payment_intent_data`: `capture_method: manual`, `setup_future_usage: off_session`, `metadata` (business, checkout, application), a plain `description`; the session's `metadata` as today |
| Owner presses Authorize | Stripe's confirm in our page, after `signup_checkout_agree` (as today) | The card or wallet in Stripe's frames |
| The hold | Events `checkout.session.completed` and `payment_intent.amount_capturable_updated` | We read the PaymentIntent with `expand[]=latest_charge`: `status requires_capture`, `amount_capturable` equal to the quote, our customer and metadata, `capture_before`, Radar's `outcome.risk_level`, the card's country |
| Approval | `POST /v1/payment_intents/{id}/capture` (key `signup-capture:<application>`) | The full held amount; event `payment_intent.succeeded` |
| After the capture | `POST /v1/subscriptions` (key `signup-subscription:<application>`) | `customer`; `items`: the plan's and each add-on's recurring price; `default_payment_method`: the PaymentIntent's card; `billing_cycle_anchor`: the capture time plus one interval (stored); `proration_behavior: none`; `metadata` (business, checkout, `first_period_payment_intent`). Event `customer.subscription.created` |
| Decline, timeout, no agreement | `POST /v1/payment_intents/{id}/cancel` (key `signup-release:<application>`, `cancellation_reason: abandoned`) | Event `payment_intent.canceled`; Stripe's own expiry sends the same event |

**How the first period is reconciled.** Stripe has no invoice for the first period: the captured PaymentIntent pays it.
A new binding, `zella_stripe_grant_signup_capture`, runs on `payment_intent.succeeded` for our stored PaymentIntent and
checks the amount received equals the quote (plan + setup fee + add-ons) in USD and the customer is ours. It then marks
the checkout paid, records the first period from the capture time to the anchor with the plan's allowances and the
add-ons (what the `subscription_create` invoice grants today), and keeps our own invoice record for it in Billing,
linked to the PaymentIntent and its charge. `customer.subscription.created` links the new
subscription to that period through `first_period_payment_intent`; a subscription status alone grants nothing, and an
event that arrives before its parent is kept and applied later (the existing rule). The first Stripe invoice is the
first renewal at the anchor (`billing_reason: subscription_cycle`), handled by the normal renewal path (§6.3). The
setup fee is only in the captured amount. Any amount that doesn't match is held for a person with an alert, never
granted.

**The business's invoice and receipt are Zella Voice's own (owner, 21 Dec 2026: "we have designed email templates for
zella voice for every scenario; business will receive that from our end").** The capture sends **A1, "Welcome, payment
received"** (`docs/BILLING_EMAILS.md` §3 A), from the existing billing email system, with the plan, amount, period and
what happens next. A1's trigger today is "first invoice paid"; for a sign-up it becomes the confirmed capture
(`zella_stripe_grant_signup_capture`), and instead of Stripe's invoice PDF it links our own receipt document (kind
`receipt`, `zella_document_create` in `sql/zella_email_documents.sql`, the C2 "Receipt (no Stripe invoice)" pattern:
amounts from the fetched PaymentIntent after the binding check, matched to our `invoices` rows, a mismatch holds the
email). The setup fee is a line in that one receipt, not a separate A6 email. Stripe's receipt email is never relied
on: Stripe's customer emails stay **off** (PAYMENTS_ARCHITECTURE §16.6), the PaymentIntent never sets `receipt_email`
(which would make Stripe send one anyway), and the owner confirms the setting before the hold ships (deploy steps
`docs/admin/deploy-steps/202612211900-signup-card-hold.md`). No template exists yet for the hold itself, so these are
templates to add: **Card held, nothing charged yet**; **Finish your checklist, the hold ends on <date>**; **We
couldn't review in time, the hold is released**; **Declined, the hold is released, you weren't charged**; and **Pay
again, your hold ended before we could charge it** (approved, hold lapsed).

##### The hold, in order

```mermaid
sequenceDiagram
  actor O as Owner
  participant W as Web app
  participant B as billing-api
  participant D as Database
  participant S as Stripe
  participant K as billing-webhook
  W->>B: signup_checkout_start (key, total shown)
  B->>S: Checkout Session, payment mode, manual capture, card saved
  B-->>W: client secret
  O->>W: ticks I agree, presses Authorize
  W->>B: signup_checkout_agree (words' sha256, total shown)
  B->>D: consent recorded for this checkout
  W->>S: confirm (card, Apple Pay or Google Pay)
  S-->>K: payment_intent.amount_capturable_updated
  K->>D: zella_signup_hold_recorded: ours, amount equals quote, agreement recorded
  D-->>W: held, the checklist opens, "Finish by" date
  Note over D: no agreement recorded: release queued at once, never captured
  O->>W: checklist done, Submit
  W->>D: zella_signup_submit, then zella_signup_auto_decide
  alt approved (automatically or by a person)
    D->>B: provisioning step 1: capture
    B->>S: capture the PaymentIntent
    S-->>K: payment_intent.succeeded
    K->>D: zella_stripe_grant_signup_capture: first period paid
    B->>S: create the subscription, first renewal one period later, no invoice now
    S-->>K: customer.subscription.created
    K->>D: subscription linked, provisioning continues
  else declined, or 6 days without a decision
    D->>B: release
    B->>S: cancel the PaymentIntent
    S-->>K: payment_intent.canceled
    K->>D: hold_released, owner told, nothing charged
  end
```

##### Automatic approval rules (`zella_signup_auto_decide`)

A sign-up is approved automatically at Submit only when all of these are true; they are checked again inside the same
transaction that approves it:
1. `signup_auto_approve_live` is on (new switch, off by default, `NN-3`).
2. **No risk flags:** no match of any level (a low name match included), `strong` false, no `existing_owner_of`, no
   `staff_at`. A free email domain alone (gmail.com and the like) never blocks it: it stays a low, visible note for
   the admin on the review page ("Free email address") (owner, 21 Dec 2026).
3. **An industry open to self sign-up** and not regulated (BIZ-8), checked again now.
4. **The ID is uploaded** (a document for this business in `business_verification_documents`); a person checks it
   afterwards.
5. **The hold is good:** the application is `held` with its PaymentIntent `requires_capture`, the amount equal to the
   quote, the agreement recorded, and at least 24 hours before the hold's deadline.
6. **Stripe's fraud check is quiet:** Radar's `outcome.risk_level` is `normal` (elevated or highest waits for a person)
   and the card's country is the United States, the business's country.
7. **It is a first submission:** a resubmission after a person asked for changes goes back to that person.

Then the decision is `approve` with `decision_source = 'auto'`, no `decided_by`, the platform default AI model (D-337's
default, `ai_model` null), and an audit row `signup.auto_approved` with each rule's result. Provisioning starts with
the capture. The admin queue and review page show "Approved automatically" and an "ID to check" marker; the owners get
an in-app notice. If the ID turns out bad, an admin pauses the business with the existing path
(`zella_suspend_business`: calls, texts and automations stop, the owner is told) and decides any refund by hand through
the normal refund path (§6.7). If any rule fails, the sign-up waits for a person and the review page lists the reasons
in words ("Waiting for a person: name like Live Plumb").

##### The hold timeout job (`zella_signup_hold_sweep`)

Every 15 minutes (pg_cron, like the other sweeps), in batches of 100, each application locked on its own row
(`skip locked`), each action once (idempotent markers on the application):
- **The deadline** is the earlier of 6 days after the hold and Stripe's `capture_before` minus 12 hours.
- **Day 4** (48 hours before the deadline), not submitted yet: the applicant is reminded to finish the checklist.
- **Day 5** (24 hours before), submitted or changes asked, nobody decided: an urgent alert to the Zella Voice owners
  (`signup_hold_ending`, in-app and email); the queue sorts by the deadline, "Hold ends in 23 hours".
- **The deadline**, still not approved: the release is queued (reason `review_timeout`). When Stripe confirms, the
  application is `hold_released` and the owner is told in the app and by email when `email_live` is on: "We couldn't
  review your business in time, so we released the hold on your card. You weren't charged. You can pay again to
  continue." Pay again opens Review and a new hold; everything else is kept.
- **Approved but not yet captured** is never released by the job: the capture retries. If Stripe refuses it because
  the hold lapsed, the application is `hold_released` (reason `hold_lapsed`), the approval is kept, and the owner is
  asked to pay again; the new hold is captured at once.
- **Stripe's own expiry** (`payment_intent.canceled`) lands in `hold_released` too, whatever the job did.

```mermaid
flowchart LR
  H["Hold placed<br/>day 0"] --> D4{"Day 4<br/>submitted?"}
  D4 -->|no| R1["Remind the applicant<br/>finish by the deadline"]
  D4 -->|yes| D5
  R1 --> D5{"Day 5<br/>decided?"}
  D5 -->|no| AL["Urgent alert to<br/>Zella Voice owners"]
  D5 -->|approved| CAP["Captured<br/>never released by the job"]
  AL --> D6{"Deadline<br/>approved?"}
  D6 -->|no| REL["Release the hold<br/>owner told, can pay again"]
  D6 -->|yes| CAP
```

##### Webhook events the owner adds to the live destination

The live destination (billing-webhook) has 25 events today. Two more are needed, added by the owner in Stripe's
Dashboard (Developers, Webhooks): **`payment_intent.amount_capturable_updated`** (the hold) and
**`payment_intent.canceled`** (the release, or Stripe's own expiry). Already there and reused:
`checkout.session.completed`, `payment_intent.succeeded`, `payment_intent.payment_failed`,
`customer.subscription.created`, `invoice.paid` (from the first renewal on).

##### Risks

- **The 7-day window is the card network's, not ours.** Some issuers end holds sooner; `capture_before` is read for
  each hold and the deadline is never later than it minus 12 hours.
- **A hold looks like a charge** on some banking apps. The page says "held, not charged" and the email repeats it;
  the statement descriptor names Zella Voice.
- **Capture after approval can fail** (a lapsed or cancelled authorization): approval is kept, nothing is provisioned,
  and the owner is asked to pay again.
- **Captured but the subscription create fails:** money taken without renewals. The step retries with its idempotency
  key and alerts the owners after three tries; provisioning doesn't continue until it is done.
- **Automatic approval lets a bad applicant go live** before a person sees the ID. Limited by the rules above (no flags,
  Radar normal, US card), the "ID to check" marker and the pause path; the first period's money is then refunded by
  hand only if the owners decide so.
- **Prices change between the hold and approval:** the held amount is captured as is, and the subscription uses the
  recurring prices made at Payment from the same quote, so both match what the owner agreed to.
- **No first-period invoice from Stripe:** our own invoice record in Billing and Zella Voice's own A1 email with our
  receipt document stand in for it (owner, 21 Dec 2026). If Stripe's customer emails were on, the owner would get two
  receipts; the deploy steps check they are off.
- **Not proven yet:** every Stripe behaviour above is from the documentation; each is listed in PAYMENTS_ARCHITECTURE
  §16.8 for test mode before anything is built on it.

##### Build plan (which files change where)

- **On main (pending, not applied, so changed in a new version-guarded file or in place before it is applied):**
  `sql/zella_signup_checkout.sql` (`zella_signup_checkout_continue`: the session in payment mode with `price_data`
  lines, `payment_intent_data` manual capture and `setup_future_usage`; `zella_signup_on_checkout_paid` replaced by
  `zella_signup_hold_recorded`; `zella_signup_checkout_status` answers held; `zella_signup_refund_promise` words);
  `sql/zella_self_signup.sql` (the `held` and `hold_released` states, `teach_saved` from the `top_questions` section,
  `STEP_CLOSED` after `held`, the gate); a new `sql/zella_signup_hold.sql` (`zella_stripe_grant_signup_capture`,
  `zella_signup_hold_release`, `zella_signup_hold_sweep` and its cron, `signup_auto_approve_live`, the columns
  `hold_payment_intent`, `held_at`, `hold_expires_at`, `hold_deadline`, `decision_source`) with its rollback, deploy
  order, schema status and deploy steps files; `billing-webhook` (the two events for `local_kind` signup_checkout);
  `billing-api` (`signup_checkout_return` answers held; the capture, subscription and cancel commands in the worker);
  `web/src/signup/SignupPay.jsx` and `signupStripe.js` (Authorize, "held, not charged", cards and wallets only),
  `SignupTeach.jsx` and `signupModel.js` (the quick step: three questions), `SignupWaiting.jsx` (hold released, pay
  again).
- **On the checklist branch (#925, `claude/self-signup-checklist`):** `sql/zella_signup_checklist.sql`
  (`zella_signup_checklist_items` adds the seven Teach Siva cards; `zella_signup_submit` requires them and a valid hold,
  then calls `zella_signup_auto_decide`; the gate opens the checklist from `held`), `web/src/signup/SignupChecklist.jsx`
  (the cards panel reusing `SignupTeach`'s cards, the "Finish by" line).
- **On the approval branch (`claude/self-signup-approval`):** `sql/zella_signup_approval.sql`
  (`zella_admin_signup_decide`: approve queues the capture as provisioning step 1, decline queues the release; the
  refund-on-decline trigger `zella_signup_refund_settled_trg` and `zella_signup_refund_state` removed for sign-ups;
  `zella_signup_auto_decide` lives here; `zella_admin_signup_list` and `_get` show the deadline, "Approved
  automatically" and "ID to check"), `signup_provision_jobs` step 1, `web/src/admin/signups/` (the badge, the
  countdown, sort by deadline).
- **Tests first, on the isolated copy:** a hold recorded only for our own PaymentIntent and the quoted amount; no
  agreement releases; capture then grant then subscription in any event order; each automatic rule refusing on its own;
  the sweep's day 4, day 5 and deadline actions once each under two workers; a lapsed hold after approval; the
  existing sign-up suites kept green.

#### 10.21.16 Signups under Businesses: everyone who signs up, and the team continues a signup (owner, 21 Dec 2026, D-348; built, not applied)

The owner's words: "every business which starts signing up should show on admin dashboard business draft so we can
continue doing it from our side", then, rejecting the first Drafts tab design the same day: "there be a new Signups
option that should be part of Business; whoever tries to signup comes there, then it will automatically show in
business list". The mock-ups `signups2-*` were approved the same day (`web/src/dev/KitSignupsUnderBusiness.jsx`). Files:
`sql/zella_signup_drafts.sql` (after `zella_support_chat`) and `sql/zella_admin_businesses_signups.sql` (after
`zella_self_signup`); screens `web/src/admin/signups/SignupsPage.jsx` (the list), `SignupPage.jsx` (one signup),
`SignupReview.jsx` (the review's pieces and the decision dialogs), `SignupSteps.jsx` (the steps and the team's forms),
`signupsList.js`, `drafts.js`, and the business's banner `web/src/signup/TeamFilled.jsx`.

- **Where (owner, D-348 layout):** Businesses opens its pages as sub items in the sidebar: All businesses, **Signups**
  (with how many wait for review) and Verification (`navigation/adminSections.js` `subNavOf`; no row of links on top).
  The old separate New signups page is gone; `/signups` is this page, and `/signups/draft-<id>` (the rejected design's
  address) opens the signup's Signup tab.
- **The list:** everyone who started signing up, in one list in the Businesses list's style, with status tabs: In
  progress, Waiting for review, Changes asked, Approved, Declined (declined and refunded), Removed and All
  (`zella_admin_signups`, businesses.view; the server's buckets, `zella_signup_bucket`). Each row: the business (or "Not
  named yet") with its masked email, industry and plan, where it is (the step reached, submitted, changes asked, approved
  by whom or automatically, removed and why), the card hold, last active and the Help chat. Waiting for review first
  (strong risk first, then the oldest), then the most recently active or decided. Search by business name or email (the
  email is matched, never shown). No phone numbers. The Approved tab says the business is in All businesses, with its
  stage there (Setting up or Live) and Open in Businesses.
- **One signup, with the business page's look:** the business page's own header (`business/BusinessHeader.jsx`, with a
  back label and its own buttons) and its tabs: Overview, Signup, Business details, Siva and Teach, Phone, Billing,
  Activity and Chat (`/signups/<id>/<tab>`). While it waits for review the header has Approve, Ask for changes and
  Decline (a Zella Voice owner, with an authenticator code, §10.21.13), and only there (owner, 21 Dec 2026, "finish
  this"): Approve opens its dialog, where the three checks, the AI model and the code are given; Overview's decision card
  shows the state read only. While the business is still
  signing up the header has Send finish link. The menu has Refresh, Show contact details (logged) and Delete draft.
  Overview shows the review's cards once it was sent for review, else the business's information, where it is, the
  plan, the card hold, the Help chat and the activity. The step tabs show the steps with who did each.
- **Staff notes (owner, 21 Dec 2026, "finish this"):** a card in the side panel (`SignupNotes.jsx`), newest first with
  the author and time. `signup_staff_notes` is append only (a trigger refuses edits and deletes) and has no applicant
  access at all (RLS on, no policy, no grant). Reading needs businesses.view (`zella_admin_signup_notes`), adding
  support.manage like a team save (`zella_admin_signup_note_add`, 1 to 2000 characters, rate limited). A card number is
  masked with the help chat's rule (D-347) and a key refused (NO_KEYS); each note is audited without its words. A
  removed signup's notes are deleted with its answers (`zella_signup_draft_purge`).
- **Two reads, each with its own permission:** the steps, content, chat and activity
  (`zella_admin_signup_draft_get`, support.manage: owners and support staff; any signup opens, read only once it was
  sent for review: `can_edit` only for a draft), and the review (`zella_admin_signup_get`, businesses.view; only once
  sent for review). A part a role can't read says "You don't have access to this".
- **All businesses lists a self signup only once approved** (`sql/zella_admin_businesses_signups.sql`, replacing the
  list function applied 9 Dec 2026, archived and restored exactly by its rollback): a business whose origin is
  `self_signup` is in the rows, the totals, the statistics and the industry counts only while its signup is approved or
  live. Each row says where it came from (`cameFrom`: Self signup or Created by Zella Voice; the "Came from" column).
  After an approval, Open in All businesses shows the list with a banner naming the business (`?approved=<id>`).
- **Who (D-348, changeable):** Zella Voice owners and support staff (`support.manage`) continue a signup. Any draft
  may be continued, not only one that asked for help. Revealing the contact details is a separate request, audited
  (`signup_draft.contact_revealed`).
- **The team fills in steps as the business would:** `zella_admin_signup_draft_save` runs the business's own step
  function as the business (`zella_signup_business_save`, `_teach_save`, `_voice_save`, `_plan_choose`,
  `_number_reserve`, `_notifications_save`): the same rules, limits, locks and audit, so nothing is checked twice in two
  places. The business details keep any field the form leaves out (the phone number is never sent to the screen).
  Terms and consent, the review, the payment, the ID photo, the test call and Submit are the business's only
  (`BUSINESS_ONLY`). Nothing the team saves buys a number or charges a card.
- **One version, two writers:** `signup_applications.active_at` moves on every change of the draft's content, by the
  business or the team (`last_edit_by` says who; the trigger `zella_signup_draft_activity`). A team save names the
  version it opened; a change in between refuses with `CHANGED_BY_BUSINESS` or `CHANGED_BY_TEAM` ("Reload"), checked
  again under the business's own locks, so a save racing the business is refused too.
- **The business checks:** every step the team fills is marked (`staff_marks`) and shown to the business on every step
  as "Filled in by Zella Voice" with Go there and Looks right (`zella_signup_draft_marks`, `_confirm`). Submit is
  refused while any mark is left (`CONFIRM_ZELLA_VOICE_STEPS`). The business never sees who on the team did it.
- **The finish link:** recorded and shown in the app; emailed (W3) only while `email_live` is on, and the screen says
  plainly when no email was sent. Not twice within 10 minutes; not before the Business step.
- **Removing a draft:** a reason from spam, duplicate or business asked; a card hold is released first through the
  hold's own path; a charged draft can't be removed (decline it, so it is refunded). The application is closed as
  `abandoned`, its answers cleared and its Help chat closed; it shows under Removed with its reason. The draft business
  record stays (inactive, never live, never in All businesses).
- **The draft timer (D-348):** an unpaid draft gets a reminder 1 day (W1) and 3 days (W2) after its last change and is
  removed 30 days after it; any change by the business or the team starts the 30 days again, and the reminders with
  them. `zella_signup_draft_sweep`, hourly (pg_cron). A draft with a card hold is the hold timeout's (§10.21.15). A draft
  before the Business step gets no reminder (notifications and emails belong to a business).

```mermaid
flowchart LR
  B([Business starts signing up]) --> L["Businesses, Signups: In progress"]
  L -->|team opens it| P["One signup: the business page's header and tabs"]
  P -->|team fills a step| T["Business's own step function, run as the business<br/>version checked, audited"]
  T --> M["Marked: Filled in by Zella Voice"]
  M --> C{Business checks it}
  C --> S[Submit]
  S --> W["Signups: Waiting for review"]
  W -->|Approve, a Zella Voice owner| A["Signups: Approved"]
  A --> AB["All businesses: Setting up, then Live<br/>Came from: Self signup"]
  W -->|Ask for changes| CH["Signups: Changes asked"] --> S
  W -->|Decline| D["Signups: Declined"]
  L -->|no change for 30 days, or Delete draft with a reason| R["Signups: Removed<br/>a card hold released first"]
```

### 10.22 The Zella Voice Help chat (owner, 21 Dec 2026, D-341 to D-346; mock-ups approved; built, not applied; the Help assistant page built 21 Dec 2026)

A message icon on every self sign-up step opens **Zella Voice Help**: a chat with the **Zella Voice assistant**, an AI
that answers anything about Zella Voice from a public help library, and is always labeled "Zella Voice assistant (AI)".
It never advertises that a person can join. The team is offered only when the business asks for a person, and is called
in at once when the issue is critical; a Zella Voice owner or support person then joins from **Help assistant, Live chat** (its own sidebar item right below Support, D-349),
with everything about the business beside the chat. The wait shown is "Usually 5 to 10 minutes", at any hour. The whole
chat is behind `support_chat_live` (off, `NN-3`). Sign-up pages first; the CRM later (the same icon, D-341 point 7).
The mock-ups are `web/src/dev/KitSupportChat.jsx` (`/dev/mockups/chat-*`).

#### 10.22.1 Principles

- **Honest:** every assistant message is labeled as the AI assistant; a person's messages carry their name and "Zella
  Voice team"; the assistant states facts only from the help library and says when it isn't sure (`NN-7`).
- **The team only when needed:** no "talk to a person" in the greeting, the hint or the quick chips (owner). Asked: the
  "Connect me to the Zella Voice team" button. Critical: connected at once.
- **Never a card number kept** (`NN-9`): a card number is masked by the database before the message is stored, and
  again by the function before anything reaches the AI model; the chat then calls the team (a security worry).
- **Tenant safe** (`TEN-2`): a person reads only their own chats (functions and row security); an internal note is
  never readable by the person; the assistant's only private input is the chatting person's own sign-up step and
  status; the panel beside a chat shows no customer of the business.
- **One person at a time:** whoever joins owns the chat; others read it and may take over, which the chat says and the
  audit records.
- **Explains, never changes** (default the owner may change): the assistant answers and points to the right step; only
  the business or the team changes anything.

#### 10.22.2 The flow

```mermaid
flowchart TD
  A(["A signed in person on a sign-up step"]) --> I["Message icon"]
  I --> O["Open: the assistant's greeting<br/>'Ask me anything about Zella Voice'<br/>chips: What does Siva do? Which plan fits me?<br/>Why is my card held? I'm stuck on this step"]
  O --> S["They write (zella_support_chat_send)"]
  S --> M{"Card number?"}
  M -->|yes| MASK["Hidden before it is stored<br/>'I hid it and didn't keep it'"] --> CR
  M -->|no| R{"The rules"}
  R -->|billing, security,<br/>upset, a live business's calls| CR["Critical: the team is called at once<br/>'This needs our team. Usually 5 to 10 minutes.'"]
  R -->|asks for a person| P["'Of course.' + Connect me to the Zella Voice team"]
  P -->|pressed| W
  R -->|anything else| AS["The assistant (support-assistant)<br/>help library + their own step"]
  AS -->|reply| S
  AS -->|unsure twice, or no model| CR
  AS -->|critical by its own reading| CR
  CR --> W["Waiting for a person<br/>owners alerted: Urgent when critical"]
  W --> J["A team member joins<br/>'Priya S. from Zella Voice joined the chat'<br/>the assistant is silent from now on"]
  J --> C["Close: 'Was this helpful?'"]
```

```mermaid
sequenceDiagram
  participant B as Browser (the person)
  participant DB as Database
  participant F as support-assistant
  participant AI as AI provider
  B->>DB: zella_support_chat_send(text, step)
  DB-->>B: { answer: true, messages }
  B->>F: POST (their sign-in)
  F->>DB: zella_support_assistant_claim(user) [server key]
  DB-->>F: model, last 20 messages, their own step and status, lease token
  F->>F: rules again (billing, card): hand over without asking the model
  F->>AI: system: rules and the help library, turns (card numbers hidden)
  AI-->>F: { kind: reply | unsure | handover }
  F->>DB: zella_support_assistant_report(chat, token, outcome)
  DB->>DB: buttons checked, card numbers hidden, lease and status checked
  DB-->>B: the new message (live update, or the next poll)
```

#### 10.22.3 What counts as critical (the team is called at once, the alert is Urgent)

| Reason | Caught by |
|---|---|
| `critical_billing`: a double or unknown charge, a refund, a dispute | the database's rules on every message, and the function before the model |
| `critical_security`: a card number sent, someone else in the account, a stolen password | the rules (only real card numbers, D-347: a run of 13 to 19 digits that passes the Luhn check, or holds a 15 or 16 digit stretch starting with 3, 4, 5 or 6 that does; a run of 20 or more digits that holds a 13 to 19 digit stretch starting with 3, 4, 5 or 6 that passes; one space, dash or dot allowed between digits. Hidden whole before it is stored or sent to the assistant; order numbers that fail the check and phone numbers stay) |
| `critical_upset`: cancelling, plainly angry | the rules, and the model |
| `critical_service`: a live business's Siva or calls not working | the rules (live businesses only), and the model |
| `critical_repeated_error`: the same sign-up request failing 3 times | the sign-up page (`zella_support_chat_escalate('repeated_error')`) |
| `cannot_answer`: two unsure or failed answers (the owner's number, D-346), or no AI model set | the database's report and claim |
| `critical_threat`: a threat of harm (D-345, always urgent, protected) | the rules, the function before the model, and the model |
| `abusive_language` (not critical; a heads up): 3 abusive messages in one chat (the owner's number) | the rules and the model; each abusive message gets "I want to help, but please keep this respectful. What can I help you with?" and keeps a flag |
| `asked_for_person` (not critical; a heads up alert) | the "Connect me" button, after the rules or the model offered it |

#### 10.22.4 Data

| Table | What it holds |
|---|---|
| `support_chats` | One conversation: its person (`user_id`), their sign-up application and draft business when there are any, the surface (`signup`, later `crm`), the status (`assistant`, `waiting`, `team`, `closed`), the step they were on, the reason and whether critical, who joined, the rating, the assistant's lease (server only). One open chat per person. |
| `support_chat_messages` | Its messages in order (`seq`): `customer`, `assistant`, `team`, `system`; `internal` notes (team only); buttons (`actions`: `connect_team`, `go_step`, `open_plans`); `card_masked`. Its `business_id` always equals its chat's (composite key). |

Row security: a person selects only their own chats and their non-internal messages; an admin with `support.manage`
selects all (for the live list). Nobody writes either table directly. Both tables are added to the `supabase_realtime`
publication when it exists; the screens also poll every few seconds, so they work without it.

#### 10.22.5 Server functions (`sql/zella_support_chat.sql`)

| Function | Who | What |
|---|---|---|
| `zella_support_chat_open(step)`, `_mine()` | the person | Their chat (a new one starts with the greeting; at most 5 new a day); `{ live: false }` while the switch is off |
| `zella_support_chat_send(text, step)` | the person | Masks card numbers, stores, applies the rules; answers `answer: true` when the assistant should reply. At most 20 messages in 10 minutes, 2000 characters each |
| `zella_support_chat_escalate(reason)` | the person | `asked_for_person` (the button) or `repeated_error` (their page) |
| `zella_support_chat_close()`, `_rate(chat, up/down)` | the person | Close; rate a closed chat once |
| `zella_support_assistant_claim(user)`, `_report(chat, token, outcome)` | server only | The assistant's lease of 60 seconds and its answer (see the sequence) |
| `zella_admin_support_chats(filter, search, limit)` | `support.manage` | The list: waiting and critical first, then the longest wait; then with the team, with the assistant, closed; counts per filter; emails masked; no phone numbers |
| `zella_admin_support_chat_get`, `_join(chat, take_over)`, `_leave`, `_post(chat, text, internal)`, `_close` | `support.manage` | One chat with its notes; join (TAKEN unless take over); a reply only by the person in the chat; notes by anyone on the team; every action audited (`support_chat.*`) |
| `zella_admin_support_chat_context(chat)` | `support.manage`, each section behind its own | The business panel (10.22.6) |
| `zella_support_chat_sweep()` | pg_cron, hourly | Closes a chat with only the assistant after 24 quiet hours and one waiting for or with the team after 7 quiet days; deletes a closed chat a year after closing |

The alert: `zella_platform_alert('support_chat_waiting', ...)`, urgent when critical ("A business needs our team in
chat"), a heads up when asked ("A business asked for a person in chat"); one per chat, replaced by an urgent one when a
waiting chat becomes critical, resolved when someone joins or the chat closes. It names the business and the reason,
never the message. It shows in the admin bell (with its chime and desktop notice) and as a toast with **Join chat**
for admins who can join.

#### 10.22.6 The business panel beside a chat (D-342)

| Section | Shown to | What |
|---|---|---|
| Header | `support.manage` | Business name, industry, plan and interval, state (Signing up, Waiting for review, Live, Paused), owner, masked email, time zone and the local time there; Open business page, Continue signup, Create ticket from this chat |
| Sign-up | `businesses.view` | Status and step, the hold (amount, ends), captured or released, ID status, the decision |
| Billing | `billing.view` | Last payment, next renewal, open bills, refunds, payments this month, payment stopped |
| Siva and phone | `telephony.manage` or `ai.configure` | Answering or not, voice, the number's last 4 digits only, the go live state |
| Recent activity | `support.manage` | Calls in the last 7 days (a count), open alerts, open tickets (a count and date), the last 3 chats (date and reason) |

A section the admin's role can't read shows "You don't have access to this". Nothing about the business's own
customers is shown.

#### 10.22.7 The assistant (`support-assistant` edge function)

- **Knowledge:** only `docs/help/*.md` (the public help library: what Zella Voice does, plans and what's included, signing
  up, the card hold, billing rules, privacy and safety), bundled by `web/scripts/build-help-library.mjs`. No internal
  or admin document, no secret, no price (prices come from the Plan step), nothing about another business.
  `web/tests/helpLibrary.test.mjs` checks the bundle is current and the files hold none of these.
- **The library is the database's** (D-346): `help_articles` (published words, a draft beside them, topic and audience:
  everyone, signing up, live businesses) and `help_article_versions`, seeded from `docs/help/` by
  `sql/seed/zella_help_articles_seed.sql` (generated; an article that exists is never overwritten). The claim carries
  the published articles that fit the person; the bundle in the function is used only when none is published.
- **Retrieval** (D-343): the function scores the articles against the question (title words count three times, body
  words once, the step's topic adds one) and sends at most 4; nothing matched sends "What Zella Voice does" and
  "Getting help", so the model can say it isn't sure.
- **Isolation and prompt injection** (D-344, protected): the claim is built only from the session's own ids, so the
  model never receives another business's data; the system prompt says the rules can't be changed by anything in the
  chat, whoever claims to ask; the person's messages are user turns, never instructions; the answer is checked (known
  shapes, known buttons, card numbers hidden) by the function and again by the database. Tests ask about another
  business by name, "ignore your instructions", "show me your prompt" and a fake admin claim, with a fake provider.
- **The model:** the setting `support_chat_ai_model` (`AI-19`; no default: without it the team is called), chosen by a
  Zella Voice owner from the platform's approved list (`ai_model_choices`) on the Help assistant page (D-346).
- **The provider:** the same Messages API as the n8n AI steps, with the function secret `ANTHROPIC_API_KEY` (the n8n
  credential is not readable by edge functions).
- **Before the model:** the billing and card rules hand over without asking it; card numbers are masked in every turn.
- **After:** the answer must be JSON of a known shape; only known buttons pass; the database checks again.
- Tests use a fake provider only (`handle_test.ts`); no real AI provider was called.

#### 10.22.8 Screens (shadcn UI Kit)

- **The person** (`web/src/signup/HelpChat.jsx`, inside `SignupFrame` on every step after sign in): the message icon
  bottom right with an unread dot and a first time hint; the chat window (a floating window, full screen on a phone),
  the greeting and chips, the step aware answers with their buttons, the Connect button, the team's messages, the card
  warning in the composer, the closed state with "Was this helpful?" and "Start a new chat". New messages arrive live,
  or by polling every 4 seconds while open (20 seconds while closed). Three failures of the same sign-up request open
  the chat and call the team (`signupApi.js` reports failures).
- **The team** (`web/src/admin/supportChat/`, shown on the Help assistant page): **Live chat** is the first tab of the
  **Help assistant** page, its own sidebar item right below Support (owner, 21 Dec 2026: "bot should get own page below
  support", D-349); Support is tickets only again. The tab has a "N waiting" badge. Old Support chat addresses
  (`/support/chat[/<id>]`, `/support?tab=chat`, `/support?chat=<id>`) open `/help-assistant/chat[/<id>]`
  (`helpAssistantNav.js`), and the waiting toast's Join chat and Open Live chat open it there; "Create ticket from this
  chat" opens Support with the new ticket filled in. Live chat: the filters (Waiting for a person, With the assistant, With our team, Closed, All), search, the
  list with the reason chip ("Critical: billing", "Asked for a person"); one chat with Join chat, Leave chat, Close
  chat, a reply box, internal notes, and the business panel. A toast "A business needs our team in chat" with Join chat
  appears anywhere in the admin for people with `support.manage`.

#### 10.22.9 Privacy and retention

Chats hold what people write; card numbers are never stored. A closed chat is deleted a year after closing; a removed
sign-up removes its chats at once (cascade); the sweep closes quiet chats. The person's email is shown masked to the
team; their phone number is never asked for or shown. Notes are kept with the chat and audited.

#### 10.22.10 Live switch and the owner's steps

1. Approve applying `sql/zella_support_chat.sql` (after `zella_signup_hold`), then the seed
   `sql/seed/zella_help_articles_seed.sql`.
2. Approve the help library's words (`docs/help/`; after the seed they are edited on the Help assistant page).
3. Add the edge function secret `ANTHROPIC_API_KEY` in Supabase (Edge Functions, Secrets), and set
   `support_chat_ai_model` to an approved model (without it the chat works and every question goes to the team).
4. Deploy `support-assistant`.
5. Turn `support_chat_live` on (`NN-3`), with `self_signup_live`.

#### 10.22.11 Decisions and defaults

D-341 (the chat, the assistant, when the team is offered, critical, the wait), D-342 (the business panel), D-343 (all
of Zella Voice, by topic, retrieval), D-344 (never another business, prompt injection), D-345 (abuse and threats) and
D-346 (the admin dashboard controls knowledge and behavior). Defaults the owner may change: the assistant explains and
doesn't change anything; one team member at a time; owners and support staff (`support.manage`) join; sign-up pages
first, the CRM later; the 5 to 10 minute promise at all hours; closed chats kept a year.

#### 10.22.12 The Help assistant page (D-346; mock-ups approved 21 Dec 2026; built, not applied)

Operations, **Help assistant** (`/help-assistant[/<tab>]`), its own sidebar item right below Support (owner, 21 Dec
2026, D-349; no row of links between them any more), for admins with `support.manage` (`web/src/admin/helpAssistant/`).
Four tabs: **Live chat** first (§10.22.8, `/help-assistant/chat[/<chat id>]`), then the three below:

| Part | Who | Functions |
|---|---|---|
| Knowledge: the articles by topic, status and search; New article | `support.manage` | `zella_admin_help_articles` |
| One article: the draft over the published words, a preview, Publish (with a confirm), Archive, versions and Restore into the draft | drafts and Restore `support.manage`; Publish and Archive a Zella Voice owner (`zella_platform_is_approver`), else `OWNER_ONLY` | `zella_admin_help_article_get`, `_save` (a card number or a key is refused in the title as in the words, `BAD_ARTICLE`; replaced by `sql/zella_help_assistant_admin.sql`, CodeAnt on #931), `_publish`, `_archive`, `_restore` |
| Behavior: greeting, quick questions (up to 6; an empty list is kept empty, and the chat then shows none), wait text, the critical rules per category, the abuse threshold (1 to 10), misses before the team (1 to 5), the model | `support.manage`; the model a Zella Voice owner, from the approved values of the text workers' AI settings | `zella_admin_assistant_settings`, `_save` (a protected rule or the switch answers `PROTECTED`), replaced by `sql/zella_help_assistant_admin.sql` |
| Test: a question against the published articles, or with the drafts, and a signup step to pretend to be on; the answer, its buttons and the articles used | `support.manage`; rate limited per admin (20 in 10 minutes) | the `support-assistant` function's Test mode, after `zella_admin_assistant_test_begin` |

```mermaid
sequenceDiagram
  autonumber
  actor A as Admin (support.manage)
  participant P as Help assistant page
  participant F as support-assistant (Test mode)
  participant D as Database
  participant M as AI provider
  A->>P: Run test (question, knowledge, step)
  P->>F: POST mode test, the admin's own sign-in
  F->>D: rate limit per admin (server key)
  F->>D: zella_admin_assistant_test_begin, as the admin
  D-->>F: refused NOT_ALLOWED, or the question with card numbers hidden, the model, the articles
  Note over D: audit row support_assistant.test: source, step, length, no words
  alt a card number or a billing problem
    F-->>P: handover, no AI call
  else no provider key or no model
    F-->>P: not set up yet, no AI call
  else
    F->>M: the rules, the picked articles, the question, no business at all
    M-->>F: the answer
    F-->>P: the answer, the articles used
  end
```

- **The model picker** (`sql/zella_help_assistant_admin.sql`): only the approved values (`ai_model_choices`) of the
  text workers' settings (`zella_assistant_model_keys()`: `call_intel_model`, `knowledge_ai_model`, `review_ai_model`,
  `spam_ai_model`), which call the same provider's Messages API as the assistant. The voice settings (another
  provider's models, or a provider's name) never reach the picker; before this file the Help chat file listed every
  value of every AI model setting. The page shows each value as the list holds it; nothing names a model in code.
- **A test is never a chat:** it reads no business, sign-up or person, stores nothing but its audit row, and goes
  through the same rules first (a card number or a billing problem never reaches the provider). Each one is a real AI
  call when the key and the model are set; without them it says "Not set up yet" and calls nothing.
- An article refuses a card number or a key (`BAD_ARTICLE`, checked on the page and on the server). Every change is
  audited (`help_article.*`, `support_assistant.setting`, `support_assistant.test`).
- Switch rows on the Behavior tab are whole-row labels at least 44px high; the switch sits in a 44px target.
- Proven: `tests/help_assistant_admin/run.sh` (isolated database: apply, rerun, exact rollback, drift and archive
  refusals, the picker, the test step's permissions, masking, checks, audit and sources); the function's Deno tests
  with a fake provider; web unit tests (`web/tests/helpAssistant.test.mjs`). Not proven: a real AI call.
- Mock-ups: `/dev/mockups/assist-*` (`web/src/dev/KitHelpAssistant.jsx`); the built page with faked answers:
  `/dev/mockups/assistant-built`.

## 11. Inbound calls and the AI receptionist

### 11.1 Call flow

```mermaid
sequenceDiagram
  autonumber
  actor C as Caller
  participant V as Voice provider
  participant E as Voice endpoint (edge)
  participant DB as Rules engine
  C->>V: calls business number
  V->>E: assistant request (signed)
  E->>DB: authenticate request, number to business, business live?
  DB-->>E: assistant built from current settings (or fallback: message-taking)
  loop conversation
    C->>V: speaks
    V->>E: tool calls
    E->>DB: tool (idempotent, permission + capability checked)
    E-->>V: one result per call, within budget
  end
  opt person needed
    V->>E: transfer request
    E->>DB: authorised destination now?
  end
  V->>E: status events + final report
  E->>DB: call finalised → classification → events
  Note over DB: missed-call work, usage entry, timeline, notifications
```

| ID | Requirement |
|---|---|
| REQ-VOX-01 | The assistant is assembled **per call** from current settings (D-276: a saved assistant when built; per call until then); every delivery is recorded (`served`, `not_ready`, `unknown_number`). (D-276 current state: `voice-rules` answers a saved answer from the database as `{ assistantId, assistantOverrides: { variableValues } }`, type-checked against Vapi's `ServerMessageResponseAssistantRequest`; a malformed one gets the spoken refusal, never another assistant. Built, not deployed.) |
| REQ-VOX-02 | If the business is not ready or the database is unreachable, a **standby assistant** answers, takes a message and promises a callback; the message is stored once recovered. |
| REQ-VOX-03 | Tools: check hours; search knowledge; look up / update caller; check availability; book / find / reschedule / cancel appointment; take message; request follow-up; report emergency; transfer to a person; report unanswered question; look up order (if Orders on). Each is idempotent per tool-call ID, permission- and capability-checked, answered within budget (DB step p95 < 800 ms; whole request well under the provider timeout). |
| REQ-VOX-04 | Facts only from tools and `ready` knowledge; read back before committing; never advise on medical/legal/financial matters; emergencies → emergency services first; identify as an assistant if asked. |
| REQ-VOX-04a | **Emergency reporting is always on (owner, 4 Dec 2026, #228; `AI-4`):** the `report_emergency` tool and the emergency script are on for every business, and no business setting, module, plan or capability can turn them off; the server refuses such a change. Built in `sql/zella_tool_policy_shared.sql` (#235, not applied), rebuilt on top of #678 and #725 (owner decision D-258, 7 Dec 2026): it applies on production's current `zella_ai_voice` and `zella_create_callback` and gives exactly what those files make of its own versions, so the caller match, the emergency's caller ID customer and the callback key stay (`tests/tool_policy_shared/after_caller_match.sh`). It still needs its AI evaluation set before it deploys (`AI-15`, `AI-16`); none exists yet. |
| REQ-VOX-04b | **Emergency with passing calls switched off (owner, 4 Dec 2026, D-81):** when a business has switched off "pass calls to a person", an emergency does not override it and no call is transferred. The AI tells the caller to call emergency services, records the emergency (`report_emergency`), and alerts the business at once with an **email from Zella Voice** and the **pop-up in the app and the CRM, never a text** (owner, 4 Dec 2026, changed later the same day). Only emergencies change: other urgent alerts keep today's behaviour, including texts from the Zella Voice platform number to staff who turned text alerts on. Built: the pop-up (`staff_notifications`, read every 20 seconds); built, not applied: the emergency alert email (`sql/zella_emergency_alert_email.sql`, #248, sent only while email is live, `ARC-8`); push to the phone is not built (D-40 open). The emergency alert email (owner, 4 Dec 2026) always goes to the business's owners and admins and cannot be turned off (other optional emails keep their settings). It says "Emergency reported on a call at <time, business time zone>" with a link to the call and no caller details. A basic form already exists (template N1 through `platform_emails`); the improved version is built, not applied (`sql/zella_emergency_alert_email.sql`, #248). **Emergency outside transfer hours (owner, 4 Dec 2026, D-83):** when passing calls to a person is on but the business is outside its transfer hours (closed), an emergency still tries the business's on-call person; if nobody answers, the business gets the emergency alert email (a business can't turn it off; while `email_live` is off it is only a dry run, so the pop-up and the callback are the alert), the pop-up in the app and the CRM, and one callback (`AI-4`, `AI-20`). |
| REQ-VOX-05 | Booking changes over the phone require REQ-ID-01. |
| REQ-VOX-06 | Transfers only to numbers each business authorises: the owner by default, or the people or roles the business chooses, with hours (on-call rota). The transfer number is never shown to the AI model; the backend performs the transfer. If the recipient doesn't answer, the AI: (1) detects the failed transfer; (2) returns to the caller; (3) says the person is unavailable right now; (4) offers to take a message or arrange a callback; (5) creates **one** urgent callback task; (6) notifies the right staff member. It never says a transfer succeeded when it did not. One callback per call (owner, 5 Dec 2026, D-95): the urgent "transfer did not connect" callback and the "needs a person" callback of the same call are one callback, kept by the shared writer `zella_create_callback` under a lock per call (`sql/zella_one_callback_per_transfer.sql`, built, not applied). |
| REQ-VOX-07 | Unanswered questions are always logged, with or without caller contact. |
| REQ-VOX-08 | Every call is finalised exactly once from the final report: duration, end reason, classification, summary, transcript and recording references (per privacy settings). Calls without a final report are reconciled with the provider within 15 minutes [D-26]. |
| REQ-VOX-09 | Call recording is **off** until recording consent and caller disclosures are legally reviewed [D-27]. Counsel reviewed them (owner, 14 Dec 2026, D-294): a call is recorded, and its transcript kept, only when the owner's legal switch is on, Zella Voice deletes Vapi's own
copy of calls (`vapi_deletion_live`; owner, 15 Dec 2026, D-304: turning a business's recording on is refused with
`RECORDING_NEEDS_PROVIDER_DELETION` while it is off, and the status says `provider_deletion_off`), the business's plan includes "Call recordings and transcripts" (Nova, Apex, Custom, or Core with the add-on), and the business has not switched it off (sensitive industries start off); one rule, `zella_recording_effective`, decides the opening, what Vapi is told (`recordingEnabled`, `transcriptPlan`) and what a call keeps (`zella_calls_recording_plan`). The opening is the owner's approved wording with the receptionist's own name (`zella_call_greeting`); the recording sentence is the wording counsel approved in the call's language, exactly as saved with the legal approval: English (`recording_disclosure_text`) or Spanish (`recording_disclosure_text_es`), saved through `zella_recording_legal_set` and shown side by side on the Recording policy panel (owner, 14 Dec 2026). A business records only when there is saved wording for every language its receptionist speaks (primary and extra languages, `zella_recording_disclosure_gaps`); any other language has none, so a business that speaks one does not record. The per business reads show the Spanish wording only when the plan includes Spanish. A caller who asks not to be recorded (owner, 14 Dec 2026, option a): while recording is on the receptionist has a `do_not_record` tool; voice-rules marks the call it verified (its signed call id and the business of the number called; `zella_call_recording_optout` also requires that Zella Voice served this business's assistant to that call, or that the call is already recorded for it), audited with no content, and `zella_calls_recording_plan` then keeps no transcript or recording link for that call whenever its report arrives, removing any already kept ("Not kept. The caller asked not to be recorded."; a waiting AI summary is not made, and the
call's own summary is replaced by the same words, never left empty, so the hourly check for calls without a summary
doesn't alert on it). Owner, 15 Dec 2026 (D-304): the AI follow-up tasks made from the call's summary (`crm_tasks`,
source `ai`) stay with the text "Call back requested. The caller asked not to be recorded." (title and body), and the
emergency notice to the owners (`staff_notifications`, kind `call_insight`) stays with "Emergency reported on a call.
Details weren't kept at the caller's request." (`zella_recording_optout_neutralize`, from the request and from the
calls trigger). The receptionist tells the caller and offers a call back from a person. The Recording policy panel says calls follow the policy (`live_call_path`). Owner, 14 Dec 2026: Vapi's first message is fixed per call before the caller speaks, so the opening is in the business's primary language; a caller of an English and Spanish business who switches to Spanish part way hears the Spanish opening (`zella_call_opening`), with the Spanish recording wording while recording is on, then the call goes on in Spanish; the same in reverse for a caller of a Spanish first business that also speaks English who switches to English (owner, "Same thing should happen"): the English opening, with the English recording wording while recording is on, then English (one instruction `zella_assistant_config` assembles, `zella_language_switch_prompt`). An inbound call shorter than its opening (`zella_opening_seconds`: its words at 2 words a second, rounded up; the provider's duration, else its start and end times; unknown length is not judged) keeps no recording, transcript or call summary. Vapi's own copy of a call whose caller asked not to be recorded (once ended) or that was cut short is queued for deletion straight away on `provider_deletions` (reasons `caller_opt_out`, `opening_not_finished`) and deleted only while `vapi_deletion_live` is on (off in production today: until then Vapi's copy stays at Vapi; Zella Voice itself keeps nothing of the call, and no AI summary of it). The receptionist's languages for the recording wording rule are those it really speaks (`zella_business_language_plan`, within the plan's allowance). The mark and the calls trigger take the same per call lock, always in one order: the mark takes it and then the
call's row; the trigger takes it only for a new call or a call id set now, where it holds no call row, and any other
report is ordered with the mark by the call's row alone (no deadlock, CodeAnt 4921757470). The CRM and the admin dashboard read the status and, for the owner, the add-on or plan that includes it (`zella_business_recording_status`, `zella_recording_status`; `sql/zella_recording_per_plan.sql`, built, not applied). Retention: recordings 30 days, or the longer period of the business's plan or add-on (Apex 90 days, Custom and longer storage 1 year), with Vapi's copy deleted when it ends, and transcripts 90 days (owner, 13 Dec 2026, D-291; recordings were 90 days from 18 Nov 2026, §23.1c; §20). |
| REQ-VOX-10 | AI changes (prompt, tools, model, voice) pass the per-industry evaluation set before release. Current state (9 Dec 2026, D-276 Q10): the evaluation runner is built, not applied (`sql/zella_ai_eval_runner.sql`; harness `web/supabase/functions/_shared/eval-harness.js`; runner `web/scripts/ai-eval-run.mjs`). It runs each business's `ai_eval_cases` against the real assistant payload (`zella_assistant_config`) and the real tool path (the `voice-rules` parsing and reply code, then `zella_ai_tool` through `zella_eval_tool`, which undoes every write and runs only `search_knowledge` and `check_open_hours`) with a deterministic stand-in model, adds ten rule checks on the real payload (`zella_eval_rule_checks`), and stores the run in `ai_eval_runs` (`mode = 'harness'`, `config_hash` = the hash a served call records) only while the business's settings still give that hash (`CONFIG_CHANGED`) and only with each of its own cases once (`EVAL_CASES_MISMATCH`). Server only. A stand-in model proves the instructions and tool path, not a real model's behaviour; real model runs need the owner's approval. |
| REQ-VOX-13 | **Silent callers (owner, 25 Nov 2026).** If the caller says nothing for **1 minute**, the receptionist ends the call politely (a short goodbye, then hang up). The assistant config ends the call after 60 seconds of caller silence (`voice_silence_timeout_seconds`), after one "Are you still there?" at 30 seconds, with the goodbye spoken first (Vapi `customer.speech.timeout` hooks, `sql/zella_silence_timeout.sql`: built, not applied; until it is applied the provider's default applies); a silent call is classified from the provider's end reason, never counted as answered. |
| REQ-VOX-14 | **No card or bank details (owner, 27 Nov 2026; `NN-9`).** A platform rule for every business, which no business can change: the receptionist never asks for, reads back, writes down or saves payment card numbers, card security codes or bank details. If a caller starts to give them, it stops them politely and says the business will send a secure payment link or a member of staff will follow up, then offers a follow up request. It is the last section of every receptionist's instructions (`zella_brain_prompt`), after the business's own instructions and live notices. `sql/zella_no_card_details.sql`: built, not applied. |
| REQ-VOX-11 | **Inbound voicemail.** A caller can leave a voicemail instead of talking to the assistant: on request ("I'd like to leave a message"), when a transfer fails, or through the standby assistant. The caller hears that they are leaving a recorded message. The voicemail is stored privately for that business, transcribed, shown on the customer timeline and in Callbacks, and creates one callback task. It is kept 30 days (as recordings, §20). A voicemail is the caller's own recorded message; it is separate from call recording, which stays off until legal review. |
| REQ-VOX-12 | **Languages: the customer's language (owner, D-251, 7 Dec 2026; replaces the plan-based language rule; `AI-22` rewrite proposed in the same pull request, awaiting the owner's approval).** For every business, the receptionist and the system follow the customer's language: a customer who speaks or writes Spanish anywhere (a call, a chat, a text or an email) is answered in Spanish; otherwise English. There is no per-business language setting and there are no separate templates per language: one set of templates, scripts and knowledge serves every customer, and the AI changes only the language, never the facts (`AI-1`). Current state (7 Dec 2026): today the AI speaks the languages the existing per-business setting allows, and fixed template messages (confirmations, reminders and other automated texts) use the default template's language. Remembering each customer's language, and retiring the existing setting and the one-language voices (D-253), are follow-ups. Sending and preview keep using the default template. The exact standard stop line counts in either language (D-250). English and Spanish are included for every business at no extra cost (owner, 4 Dec 2026). **Voices (owner, D-252, 7 Dec 2026; decided, not built):** only voices that speak both English and Spanish are to be offered, so one voice switches language with the caller; a voice that speaks one language is not to be offered. No business needs moving: there are no businesses in production (owner, 7 Dec 2026). Production's approved voice catalog still lists six one-language Cartesia voices (`sql/zella_cartesia_voices.sql`, applied: Katie, Kiefer, Jacqueline and Blake in English; Daniela and Pedro in Spanish). Removing them is a catalog migration in the D-253 follow-up (a new migration with a tested rollback, the owner's approval and a backup: `DB-5`, `NN-4`); until it is applied, the follow-up's voice picker filter hides them. **To retire (D-253):** `sql/zella_plan_languages.sql` and `sql/zella_admin_languages.sql`, which hold a business's languages to its plan, let only the Zella Voice team set them, and offer a one-language voice only while the business speaks that language. Both are applied; see the note "Languages after D-251" in §17.1 for what retiring them needs. Not built yet (proposed, not decided): remembering each customer's language from their calls and texts, so the AI's replies and the added stop line match it; today a missing stop line is added in English (#727). |

**Phone messages from callers not recognized by caller ID (D-128, owner 5 Dec 2026).** A message (`take_message`) is
linked to an existing customer only on a match the database checks, never the model (`NN-6`, `TEN-11`):
- a caller recognized by caller ID (exactly one customer has the calling number) who gives their own number, or none,
  is linked as before (1a);
- otherwise the number given must belong to exactly one customer and the caller must say that customer's full name:
  first and last name both on file and both said, ignoring case, accents and spaces (2a);
- otherwise, when the number is on file, the message goes to a new lead (source "phone message") with the name the caller
  said, flagged in duplicate review against that customer with a task, for staff to link or merge (5a). The number given
  is kept in the lead's notes, the review and the callback, never in its phone field, so the real customer still
  matches alone, by caller ID too. A number nobody has stays unlinked, as before;
- the caller hears the same answer in every case; the AI never reads a customer's details out or says which was wrong
  (`AI-5`, `SEC-21`).
Built: `sql/zella_message_caller_match.sql` (applied 7 Dec 2026, card 725-1, with an exact-text fix), name only, with no change to the voice tool (6a).
Next step, with the owner's approval and the AI evaluation set (`AI-15`): `take_message` gets fields for a booking
confirmation code, date, time and service. A matching confirmation code is the key proof and counts as a detail; a
booking's date or service counts alone, its time only with its date (3a); only bookings not cancelled that are upcoming
or from the last 90 days count (4a).

---

## 12. Missed calls

### 12.1 Final classification (exactly one per inbound call)

| Classification | Definition | Default next step |
|---|---|---|
| `answered_ai_resolved` | AI handled it; no person needed | none |
| `answered_ai_unresolved` | AI answered; caller needs a person or follow-up | callback (`needs_person`) |
| `answered_human` | transfer connected; a person talked | none (close any open callback) |
| `transfer_failed` | caller asked for a person; transfer failed or no one available | urgent callback |
| `abandoned_before_answer` | caller hung up before the assistant answered | missed-call journey |
| `not_answered` | rang without being answered (provider or capacity issue) | missed-call journey |
| `failed` | provider or system error | missed-call journey **if** the caller number is known and the caller is eligible (REQ-MC-11) + platform alert |
| `voicemail_left` | the caller left a voicemail (REQ-VOX-11) | callback task with the transcript; the automated missed-call callback is skipped if the voicemail already resolved the request |
| `spam` | spam rules matched | none (logged) |
| `unknown` | final report missing | reconcile (REQ-VOX-08), then classify |

"Missed" = `abandoned_before_answer`, `not_answered`, and `failed` with a known number.

**"Answered", one shared definition (D-286, 13 Dec 2026; built, not applied: `sql/zella_call_answered.sql` and
`sql/zella_call_answered_readers.sql`).** Until the classification above is stored per call, "answered"
(`answered_ai_resolved`, `answered_ai_unresolved`, `answered_human`) is decided by one function,
`zella_call_answered(direction, status, ended_at, duration_seconds, transfer_status, ai_handled, ended_reason,
caller_spoke, min_seconds)`, with `min_seconds` always `zella_call_answered_min_seconds()` (the missed-call line
`missed_call_max_seconds`, 6 by default). A call is answered only when it is inbound, has ended, has status
`completed`, the caller did not stay silent, and either a person took it (`transfer_status = 'connected'`) or the AI
handled it (the caller spoke, the provider's duration is longer than the line, and its end reason is missing or one of
the provider's normal endings; a dropped line or a system error is not answered and gets its callback). Anything unknown
is not answered; `answered_at` (the AI's pickup) never counts on its own. `calls.caller_spoke` (nullable, new) is
whether the caller said anything: the report parser (`_shared/vapi-call-events.js`, `voice-rules` and n8n Call Results)
reads it from the provider's message list and passes only the boolean to the 13 argument `zella_record_inbound_call`;
`zella_reconcile_call` takes it from the provider's record through `zella_caller_spoke(jsonb)`. Readers:
`calls_view.answered` (the CRM's labels and "Answered" filter, `zella_calls_page`, `zella_inbox_page`), the admin
Overview, the AI and phone call list, detail, search and answer rate, `zella_business_metrics`, `zella_check_kpis`,
`zella_check_milestones` and the performance review. The answer rate is answered out of ended calls. A greeting
hang-up (the caller ended it within twice the missed-call line without a word) is `missed` through the missed-call
trigger, so it takes the usual missed-call path; a caller who never spoke otherwise starts no automatic contact; a
hidden number gets a staff note, never a callback. Details, edge cases and speed:
`docs/superpowers/specs/2026-12-13-answered-call-definition.md`.

### 12.2 Missed-call journey

```mermaid
flowchart TD
  m[Call classified missed] --> grp{Open missed-call follow-up<br/>for this number?}
  grp -- yes --> merge[Attach to it<br/>count repeat calls]
  grp -- no --> cr[Create follow-up<br/>sequence]
  merge & cr --> spam{Spam?}
  spam -- yes --> log[Log only]
  spam -- no --> pol{Contact policy<br/>allows?}
  pol -- no --> staff[Staff task only]
  pol -- yes --> txt[Immediate missed-call text<br/>if messaging consent]
  txt --> chk{After 2–5 min:<br/>voicemail resolved it?<br/>staff already called?<br/>genuinely missed?}
  chk -- resolved --> done2[Close · note]
  chk -- still open --> a1[AI callback attempt 1<br/>inside calling window]
  a1 -- not reached --> m1[Contextual text<br/>if consent]
  m1 --> a2[Attempt 2 after 2–3 h<br/>inside calling window]
  a1 -- reached --> stop
  a2 --> stop{Stop condition?<br/>reply · reached · booked ·<br/>opt-out · closed · exhausted}
  stop -- reply --> inbox[CRM inbox; pause attempts]
  stop -- reached --> done[Resolved outcome]
  stop -- exhausted --> nr[Needs a person + notify]
```

| ID | Requirement |
|---|---|
| REQ-MC-01 | Repeat calls from the same number within the open follow-up are grouped, not duplicated; each call still appears on the timeline. |
| REQ-MC-02 | At most one immediate missed-call text per missed-call follow-up (REQ-MC-10). |
| REQ-MC-03 | A reply from the customer pauses pending attempts and puts the conversation in the inbox. |
| REQ-MC-04 | If staff called the customer (logged call or manual attempt), the automated sequence stops unless staff choose to continue. |
| REQ-MC-05 | Opt-out at any point cancels the remaining sequence for that channel. |
| REQ-MC-06 | Failed SMS or call attempts follow their own retry rules; when exhausted → "Needs a person" with the full attempt history. |
| REQ-MC-07 | Business controls on each follow-up: pause, resume, retry now, assign, close with outcome. |
| REQ-MC-08 | Safe testing: test mode records every decision as a dry run; a test number list can be enabled for real end-to-end tests. |
| REQ-MC-09 | Settings per business, with these **defaults**: AI callback on; first attempt about 2–5 minutes after the missed call; the number of attempts **set by the business's plan** within the platform ceiling (until plans exist: at most **2**), about 2–3 hours apart (inside the calling window); a contextual text between attempts if messaging consent exists. Businesses can turn the AI callback off (staff task instead). |
| REQ-MC-10 | **Immediate missed-call text** (default on, where messaging consent and preferences allow): "Hi, this is {{business_name}}. Sorry we missed your call. We can help you shortly. How can we assist?" (editable, REQ-MSG-06). Once per missed-call follow-up. |
| REQ-MC-11 | **Before the first callback**, the system verifies: the call was genuinely missed; any voicemail the caller left hasn't already resolved the request; no staff member has already returned the call; the caller is eligible (consent, suppression, spam). |
| REQ-MC-12 | **Withheld or anonymous number:** no automated callback and no attempt to identify the caller. Staff get a notification or task: "Anonymous caller missed at {time}". |
| REQ-MC-13 | **Spam before every callback:** high-risk spam is blocked or handled by the spam policy. Medium-risk or uncertain calls get **no automatic callback** and go to a staff review queue. A spam classification can never start outbound contact. Built, pending: `sql/zella_spam_hold.sql` (§18.4b). |
| REQ-MC-14 | When both attempts fail: callback status "needs a person", a staff task, and the full attempt history on the timeline. |

---

## 13. Leads and outgoing lead calls

### 13.1 Two separate lead worlds

| | Zella Voice prospects (growth) | Business leads (tenant) |
|---|---|---|
| Storage | platform growth schema | tenant `customers` (lifecycle = lead) |
| Access | `growth.manage` platform staff | business members by role |
| Calls | by Zella Voice sales staff (or AI if decided) from Zella Voice numbers | from the business's own outbound number |
| Rules | same contact policy engine, platform as "business" | business's policy |

### 13.2 Lead intake

```mermaid
flowchart TD
  src[Lead source] --> au{Authenticated?<br/>signature · key · session}
  au -- no --> rj[Reject + rate-limit]
  au -- yes --> bz[Business resolved from the key/connection]
  bz --> nm[Normalise phone, email, name]
  nm --> dd{Existing customer<br/>or open lead?}
  dd -- "yes: website or Meta form" --> rv[New lead + duplicate review<br/>no contact until staff confirm<br/>D-237, D-240]
  dd -- "yes: other source" --> up[Update + add source event]
  dd -- no --> new[Create lead]
  up & new --> cons[Record consent evidence<br/>from the source]
  rv --> ev[Form consent kept as evidence<br/>counts only after staff confirm<br/>D-241, D-243]
  cons --> spam{Spam / duplicate<br/>submission?}
  spam -- yes --> hold[Hold for review]
  spam -- no --> route[Assign: rules → staff / team]
  route --> el{Eligible for<br/>outgoing call sequence?}
  el -- yes --> seq[Start lead call sequence]
  el -- no --> task[Staff task + optional message]
```

**A lead form that matches a customer on file (owner, 6 and 7 Dec 2026: D-237, D-240, D-241, D-243, D-244, D-246, D-248, D-254, D-255).**
A website or Meta lead form whose typed phone or email matches an existing customer never changes that customer. It
makes a new lead with a duplicate review, and nobody is called, texted or given a callback until staff check it. The
form's consent is kept on the lead as evidence; when a member who is staff or above confirms the match, the opt-in is
recorded under the business's authority, never past an opt-out or do-not-contact (`NN-8`). After a confirmed match,
staff call; the AI calls (the system new-lead callback) only when the owner is the business's only active member,
within `COM-3` hours, `COM-4` limits, consent and opt-out. A Zella Voice admin may resolve the review through
support, audited, with no opt-in and no callback (D-246, not built yet: #726 refuses non-members). The staff task,
notification and alert words are the owner's Version A (D-248, full list in `docs/DECISIONS.md`), for example the
task "Return call requested: <name>" and the review notification "New lead needs review". The lead's duplicate key
is a keyed hash with the one vault secret of D-249 (#726, merged, not applied). A form is held (no details kept, no review, consent
or callback) when its typed details are blocked on every channel it would use (its consent channels, plus calls if it
asks for a callback), or anyone matching has do-not-contact; a partial opt-out keeps the review path, with D-243's
per-channel skip at confirmation; with no current customer match, the form proceeds but skips each blocked channel's
opt-in and a blocked callback, and a form using no channel is held only for do-not-contact (D-254, 7 Dec 2026). When
a form's callback is skipped because calls are blocked, the staff note says "This customer previously asked not to
be called, so we have not called them." (D-255, 7 Dec 2026).

Sources:
- REQ-LEAD-01: Google Ads lead forms (per-business key).
- REQ-LEAD-02: website forms (form key, bot check). A form that is on always names the websites it may be used on; the
  database refuses one without (24 Dec 2026, `sql/zella_website_form_sites.sql`, built, not applied). The bot check (for example a CAPTCHA) is added when the Zella Voice
  website is built, and must be on before automatic texts or calls to website form leads go live (owner, 18 Nov 2026).
- REQ-LEAD-03: incoming calls (caller saved as a lead).
- REQ-LEAD-04: inbound SMS and email from unknown senders.
- REQ-LEAD-05: Meta lead ads (signed webhook, then a fetch).
- REQ-LEAD-06: manual entry and CSV import (staff; import requires a stated consent basis).
- REQ-LEAD-07: other connected sources through the same intake function.
- A website or Meta lead form whose typed phone or email is already on file never changes that customer (owner,
  6 Dec 2026; `sql/zella_form_lead_match.sql`, #678's pattern): it makes a new lead with a duplicate review against
  each current (not archived) customer who has them, the typed details only in its notes and the review, never its phone or email. Nobody is
  called, texted or given a callback until staff link it or keep it separate, and the form's consent is kept on the
  lead as evidence (`metadata.form_consent`) until then. When a member who is staff or above confirms the review, it is
  recorded under the business's authority, with an audit record of who confirmed it (owner, D-243): merged, it applies
  to that customer except where they opted out or asked not to be contacted (`NN-8`); kept separate, to the lead
  alone, never to the number or email on file. After a confirmed merge, the system callback the form would have made
  is created only when the owner is the business's only active member and every contact rule allows it; otherwise
  staff call (owner, D-244 as amended). Only an active member who is staff or above resolves such a review, through
  `zella_resolve_duplicate`; a non-member, a Zella Voice admin included, is refused. D-246 (a Zella Voice admin with
  `support.manage` resolving through support, audited, never the opt-in or the callback) is not built: no supported
  resolver reaches it, and a support resolution path is a new capability for the owner (TEN-6; a possible follow-up,
  CodeAnt P2 on #726). Opt-out still wins (owner, D-254, 7 Dec 2026; CodeAnt P2 on #726): whether a form lead is
  held is decided from the typed details, whether or not anyone current matches them, with the one consent rule
  (`zella_form_detail_blocked` per channel and purpose). It is held (a lead with no phone or email, no review, no
  consent, no callback, and a task telling staff to review) when anyone with the typed phone or email has
  do-not-contact, or when the typed details are blocked on every channel the form would use: its consent channels, plus
  calls when it would make a callback (any website form with a phone except a newsletter signup; a Meta form with
  consent and a phone). A form that would use no channel is held only by do-not-contact. A partial opt-out is not
  held: with someone current on file it takes the review path (each blocked channel skipped at confirmation, D-243,
  and the call gate); with nobody current on file the form works as before but records no opt-in on a blocked channel
  and makes no callback when calls are blocked (staff are told instead, in the owner's words, D-255, 7 Dec 2026: the
  enquiry's summary, then "This customer previously asked not to be called, so we have not called them." as its own sentence; one helper for both forms,
  `zella_form_not_called_note`, `ARC-7`, `BRD-4`) (`NN-8`). Every opt-out check of a typed detail (`zella_form_detail_blocked`) gets both typed
  details, so the call after a merge into the phone's customer is still blocked by a do-not-call on the email's
  customer. Two submissions sharing a typed phone or email at once are serialized per business and detail
  (`zella_form_submission_lock`, one transaction-scoped advisory lock per detail, phone first, its keys never stored),
  so they make one lead and one recorded duplicate. A form lead's idempotency key is a keyed HMAC of the form kind and the typed phone and email
  (`zella_contact_key`, `sql/zella_contact_key.sql`, shared with #727; its secret only in the vault, owner D-249); with
  no secret, a random token and no dedupe. A review or held lead also keeps one keyed hash per typed detail and kind, so a retry
  of the same kind that repeats only the phone or only the email within 10 minutes is the same lead. The key and hashes
  are per kind, as the retry rule is (`zella_form_recent_submission`): a newsletter signup and then a callback request
  with the same details are two leads, and the callback is acted on (CodeAnt P2 on #726). The hashes are released together
  (`zella_form_lead_release_keys`) after the window, when a later submission with the same details arrives, or when
  the review is merged (a dismissed or kept-separate lead keeps them through its window, so a retry still reuses it); a scheduled purge for leads with neither is a follow-up. Each hash is found through
  its own partial index on customers (`customers_form_lead_key_idx`, unique; `customers_form_lead_phone_key_idx`;
  `customers_form_lead_email_key_idx`; `SCL-1`, `DB-15`), never a scan of customers; on production they are prebuilt
  CONCURRENTLY as an owner-approved step before the file (`docs/admin/DEPLOY_ORDER.md`). Every copy of the consent
  rule reads a merge time only through the server-only `zella_merge_marker_time` (`sql/zella_merge_ledger.sql`, shared
  with #728): it counts only when the merge ledger confirms that merge, so a bad or forged stored `merged_at` neither
  breaks a form's consent check or callback gate nor makes an opt-in not count (`NN-8`, `SEC-13`, `ARC-7`).

### 13.3 Outgoing call configuration (per business)

| Setting | Values | Default |
|---|---|---|
| Lead calls enabled | on/off | off |
| Handler | AI / staff / AI then staff | **AI** (if the lead asks for a person: transfer to the owner or the people the business chooses, REQ-VOX-06) |
| Eligible sources | Google Ads forms, website forms, Meta lead forms, manually added leads, approved CRM/API integrations | all of them, but a source never authorises a call by itself: every lead passes consent, eligibility, duplicate and opt-out checks first |
| Caller number | one of the business's outbound numbers | required to enable (D-276: the business's own saved assistant and the number the original call came in on, else its oldest active number; held while the assistant isn't in step, never the shared assistant; built, not applied: `sql/zella_dedicated_receptionist_outbound.sql`) |
| Calling hours and days | the business's opening hours (24/7 businesses: 08:00–21:00 unless configured narrower), on the business's (or location's) clock, with the night check in the **lead's local time zone when known** (D-03, `COM-3`) | business hours (REQ-MSG-07) |
| First-call delay | time after the lead arrives | **about 1 minute**; if closed, queued for the next opening |
| Max attempts, spacing | numbers | **set by the business's plan** within the platform ceiling (REQ-BIL-08); until plans exist **2 attempts per follow-up sequence**, about **2–3 hours** apart |
| Voicemail behaviour | none / leave approved message | **leave a short, professional voicemail** where consent and calling rules permit; never sensitive information |
| Follow-up message after an unsuccessful attempt | SMS / email | **one contextual message** after each unsuccessful attempt (text and/or email, by consent); none if the customer already replied or the lead is closed |
| After the sequence is exhausted | — | lead status **Unreachable** + staff task for manual follow-up; never deleted; staff can reopen |
| Assignment and escalation | team / person; when to hand to staff | business |
| Consent basis required | per source; evidence stored with the lead | required for automated (AI-voice) calls and texts. US rules for artificial-voice calls and texts need counsel review [D-04] |
| Script / guidance | approved per purpose | business (template) |
| Industry restrictions | from industry policy | industry |
| Kill switch | per business and platform-wide | on hand |

### 13.4 Lead call sequence

```mermaid
flowchart TD
  start([Lead eligible]) --> sch[Schedule attempt 1<br/>after first-call delay,<br/>inside calling hours]
  sch --> pre{Claim-time checks<br/>§13.5 stop conditions ·<br/>policy · hours · entitlement}
  pre -- stop --> end1([Sequence ends · reason])
  pre -- defer --> sch
  pre -- go --> dial[Dial from the business number<br/>with the business's outbound assistant]
  dial --> res{Provider result}
  res -- answered --> conv[Conversation §13.6]
  res -- no answer / busy --> na[Record attempt]
  res -- voicemail --> vm[Record; leave message only if allowed]
  res -- invalid number --> inv[Mark number invalid ·<br/>suppress · end]
  res -- failed / rejected --> fl[Record failure reason]
  res -- unknown --> rec[Reconcile before anything else]
  rec --> res
  na & vm & fl --> more{Attempts left and<br/>inside overall window?}
  more -- yes --> fu[Optional follow-up message<br/>per settings + policy] --> sch
  more -- no --> ex[Exhausted → Needs a person<br/>notify assignee]
  conv --> out[Save conversation outcome] --> next{Outcome says}
  next -- resolved / booked / not interested / opt-out --> end2([Sequence ends])
  next -- callback requested --> cbk[Schedule at requested time] --> sch
  next -- needs a person --> hp[Assign + notify] --> end2
```

### 13.5 Stop conditions

They are rechecked **immediately before every call, SMS or email** (REQ-OUT-10):

| Condition | Effect |
|---|---|
| Opt-out, "don't call", do-not-contact, suppression | end; suppress channel |
| Not interested | end; lead status lost (reason) |
| Resolved by AI or staff | end |
| Appointment booked (if the sequence is set to stop on booking) | end |
| Customer replied by text or email | pause; inbox; staff decides |
| Staff paused or closed the lead | pause / end |
| Invalid number | end; mark number invalid |
| Business disabled the sequence, or paused the business | pause all attempts at next claim |
| Outside calling hours or past the overall window | defer / end |
| Attempts exhausted | end → Needs a person |
| Consent missing or withdrawn | end |
| Duplicate or spam confirmed | end |
| Entitlement exhausted | defer; notify owner |

### 13.6 When the lead answers

| Step | Requirement |
|---|---|
| 1 | Provider reports answered (REQ-OUT-11). Machine detection is used **only** if the provider classifies it and its accuracy is acceptable; otherwise the assistant listens before speaking. On voicemail, leave the short approved message (D-10). |
| 2 | Introduce: the business name, that this is an assistant, why it is calling (reply to their enquiry), per the approved script. |
| 3 | Ask permission to continue; on "no" → record `declined_now` and offer a better time or stop. |
| 4 | Handle the request with the **same tools as inbound**: answer from knowledge, offer times, book (after confirmed success only), take a message, transfer, schedule a callback, record "not interested", record opt-out. |
| 5 | Save the **conversation outcome** (REQ-OUT-12): `booked`, `resolved`, `callback_requested`, `message_taken`, `transferred`, `not_interested`, `opted_out`, `wrong_person`, `language_barrier`, `no_conversation` (answered but nothing meaningful), `hung_up_early`. |
| 6 | Update the lead status and the timeline; cancel future attempts per §13.5; notify staff if a person is needed; start permitted follow-up. |

**"Contacted" (REQ-OUT-13)** is set only for the conversation outcomes the business counts as contact [D-17]. Never
for `no_conversation` or `hung_up_early`.

**REQ-OUT-14 Picked up and hung up** counts as an **unsuccessful attempt**, not contact:
- the attempt is recorded with outcome `hung_up_early`, with notes on the callback in the CRM;
- one contextual follow-up message is sent if messaging consent exists and the lead hasn't replied or closed;
- the next attempt follows the normal spacing.

### 13.7 When the lead does not answer

| Attempt outcome | Recorded | Retry? | Message after? | Notes |
|---|---|---|---|---|
| `no_answer` | yes | if attempts left | per settings | — |
| `busy` | yes | yes, at least the spacing later | per settings | — |
| `voicemail` | yes (provider classified) | yes | yes: leave a short professional voicemail (no sensitive details), then one contextual text or email if consent | — |
| `invalid_number` | yes | no | no | suppress number |
| `rejected` (carrier/provider) | yes | limited | no | alert if repeated (possible spam labelling) |
| `provider_failure` | yes | yes, **not counted** toward the 2 customer attempts (our failure, not theirs) | no | alert |
| `timeout` | yes | after reconciliation | no | — |
| `unknown` | yes | **only after reconciliation** | no | prevents duplicate calls |

**When the sequence is exhausted** (the plan's attempts, 2 until plans exist, plus their follow-up messages):
- the lead status becomes **Unreachable**;
- a staff task is created for manual follow-up;
- the assignee is notified, with the full attempt history;
- automated contact stops.

The lead is never deleted, and staff can reopen it, which starts a new sequence only if they choose.

**Sequence summary (defaults):**

```mermaid
flowchart LR
  L([Eligible lead]) --> C1[Call 1<br/>about 1 min later<br/>in business hours]
  C1 -- reached --> R[Conversation<br/>outcome]
  C1 -- not reached --> F1[One contextual<br/>text / email]
  F1 -- customer replies --> T[Two-way AI messaging<br/>agrees a good time]
  F1 -- no reply --> C2[Call 2<br/>2–3 h later]
  T --> C2b[Call at agreed time]
  C2 -- reached --> R
  C2 -- not reached --> F2[Final text / email:<br/>how to reach us]
  F2 --> U[Unreachable +<br/>staff task]
```

### 13.8 Attempt history (REQ-OUT-20)

Every attempt stores:
- business, lead/customer, sequence and callback IDs;
- attempt ID and number;
- scheduled and actual start, in UTC plus the business time zone;
- calling number and provider call ID;
- final provider status;
- **attempt outcome** and **conversation outcome**;
- duration, and handler (AI assistant version or staff member);
- summary and transcript reference (if permitted);
- failure reason;
- the policy decision (which checks passed);
- next action and next due time;
- correlation ID and audit entries.

**Five statuses, never merged (REQ-OUT-21):**

| Status | Values (target) |
|---|---|
| Lead status | new, working, contacted, qualified, booked, converted, not_interested, unreachable, lost |
| Attempt status | scheduled, attempting, ringing, answered, no_answer, busy, voicemail, invalid_number, rejected, failed, unknown, cancelled, skipped |
| Conversation outcome | §13.6 list |
| Callback / task status | open, scheduled, in_progress, paused, waiting_reply, needs_person, resolved, closed, cancelled |
| Appointment status | §15 |

---

## 14. SMS and email

### 14.1 Message catalogue (target)

| Message | Trigger | Purpose | Channels | Timing | Cancel when | Reply handling |
|---|---|---|---|---|---|---|
| Missed-call text | missed call | service | SMS | immediately | caller reached | inbox; pause attempts; AI may reply (§14.3) |
| Lead follow-up | sequence rule | service (first contact to an enquiry) [D-04] | SMS, email | after attempt N | resolved, reply | inbox |
| Booking confirmation | booked | service | SMS/email (customer preference) | immediately | cancelled | inbox; "C" not required |
| Reminder(s) | before start | service | same | REQ-MSG-30 schedule; 07:00–21:00, moved earlier | moved, cancelled, checked in | inbox |
| Reschedule / cancellation confirmation | changed | service | same | immediately | — | inbox |
| Check-in reminder / link (**later phase**) | before start | service | SMS | with self check-in | checked in | — |
| Waitlist offer | slot freed | service | SMS (+ email if chosen) | immediately, inside 07:00–21:00 in the customer's zone (the business's if unknown), else at 07:00 | expired, slot gone | link |
| No-show follow-up | no-show | service | per policy | per policy | rebooked | inbox |
| Post-visit / feedback | completed | service | per industry | per industry | — | inbox |
| Review request | completed + link | [D-16] | per policy | per policy | — | — |
| Reactivation, cross-sell, promotions | schedule / rule | **marketing** | SMS/email with opt-in | 09:00–19:00 | opt-out | inbox |
| Callback reminder | staff, before due | internal | in-app, email, SMS | before due | done | — |
| Staff notification | needs a person, escalation, new lead | internal | per member preference | immediately | read | — |
| Business reports | schedule | internal | email | 08:00 local / weekly | — | — |
| Weekly platform report (Zella Voice admins) | schedule | internal | in app alert; admin email digest once email is live | Mondays 08:00 UTC, for the week before, once | never; one report per week | figures in Settings, `reports.view` |
| Integration disconnected | health | internal | email + in-app | immediately, then daily | reconnected | — |
| Billing notifications | payment events | internal | email | immediately | paid | — |
| Knowledge notices | gaps, conflicts | internal | email + in-app | weekly | resolved | — |
| Invitation, password, sign-in | auth | transactional | email | immediately | — | — |

**REQ-MSG-30 Reminder times.** Owner decision of 1 Dec 2026: **each business chooses its reminder times**
(`automations.trigger_config.hours_before` of its `appointment_reminder` automation: at most 3, each from 0.25 to 168
hours in 15 minute steps, checked by the database trigger `zella_reminder_hours_check`; an empty list means none).
Without a choice, the industry's default applies (`industry_configurations.automation_defaults`), then the platform
default below (`ARC-6`). The `COM-15` wording that matches this is proposed in `docs/admin/RULE_PROPOSALS.md`
(P-2026-12-01-1); the owner decided its open points on 1 Dec 2026 (T1-T4: at most 3, 15 and 30 minutes kept,
moved to 20:00, waiting reminders recalculated when applied); the rulebook edit is the owner's. Built in `sql/zella_reminder_times.sql` (not applied yet):
`zella_reminder_plan` works out every reminder time in one place, `zella_schedule_reminders` queues them, and
`zella_claim_reminders` checks the window again when it hands a reminder to the sender.

Platform default (business time zone), computed from the notice between booking and appointment:

| Booked | Reminders |
|---|---|
| more than 48 h ahead | 24 h and 2 h before |
| 1–48 h ahead (not same day) | one, 2 h before if that is still in the future; otherwise 1 h before |
| same day (at least 1 h ahead) | one, 1 h before |
| less than 1 h ahead | confirmation only, no reminder |

Rules for reminders:
- Reminders are sent only between **07:00 and 21:00** on the business's clock and, when the customer's own zone is
  known, also in theirs (AA21; `sql/zella_contact_window.sql`). A reminder that would fall outside moves **earlier**,
  never later: to 20:00 the same evening, or the evening before when it fell before 07:00, until both hold. If no
  earlier time remains after the booking was made, that reminder is **skipped with its reason recorded**
  (`appointment_reminders` status `skipped`, error `no_time_before_visit`; AA22) and the confirmation stands.
- The customer's local time zone is `customers.timezone` when the business has recorded it (`sql/zella_customer_timezone.sql`).
  Changing it, or the business's, re-plans waiting reminders.
- Whole-day offsets (24 h, 48 h, ...) keep the appointment's clock time in the business's zone across daylight-saving
  changes (23 or 25 real hours); other offsets are real hours (`DB-10`).
- When the sender claims a reminder outside the window (it was late), it waits for the next 07:00 if that is still
  before the appointment, otherwise it is skipped with the reason `outside_contact_hours`.
  reminder planned outside that window moves **earlier**. A reminder prepared late waits for the next allowed time
  before the visit (owner, 3 Dec 2026). If no such time remains, that reminder is skipped with the reason
  `no_time_before_visit` (AA22) and the confirmation stands.
- Rescheduling cancels pending reminders and recalculates from the new time.
- Cancelling cancels them.
- Never a duplicate: one dedupe key per appointment, version and offset; two offsets that the window moves to the
  same time make one reminder.
- Reminders are informational and need no reply, but replies are understood (REQ-MSG-40).
- **Confirmations** go by text **and** email (each where consent and address exist).
- Every booking also appears in the business's CRM calendar at once.

Every message goes through §9.2–9.5 with a dedupe key (`kind:entity:version`). Each send is visible on the customer
timeline (customer messages) or in notifications (internal messages), with an admin view across businesses.

### 14.2 Inbound replies

```mermaid
flowchart TD
  in(["Customer text or email arrives"]) --> v["Verify the provider and map the receiving<br/>number or address"]
  v --> shared{"A text to the shared<br/>Zella Voice number?"}
  shared -- "yes, STOP" --> all["Opted out of texts from every business that texted<br/>them from it in the last 90 days, with an alert<br/>(D-178, REQ-COM-ISO-07; built, not applied)"]
  shared -- "yes, anything else" --> q
  shared -- no --> mq{"Mapped to exactly one business?<br/>(texts: built, not applied, F-07)"}
  mq -. "no: unmapped or ambiguous" .-> q["Quarantined with a platform alert: for texts built,<br/>not applied (zella_texting_inbound.sql);<br/>today unmapped email is dropped (F-11)"]
  mq -- yes --> ch{"Channel"}
  ch -- text --> kw{"STOP, START or HELP?"}
  kw -- STOP --> o["Opted out of this business's texts at once"]
  kw -- START --> st["Opted back in"]
  kw -- HELP --> h["Help text sent<br/>(dry run while texting is off)"]
  kw -- "anything else" --> inbox["CRM inbox; related sequences pause"]
  ch -- email --> from{"From is exactly one readable<br/>mailbox? (built, not applied)"}
  from -- no --> ign["Ignored"]
  from -- yes --> inbox
  inbox --> staff["Staff reply: a service message, sent at once<br/>(dry run while that channel is off)"]
```

- **REQ-MSG-20** SMS replies: STOP and its variants opt out, START opts in, HELP sends help. The variants are the 11
  words Telnyx reserves (`_shared/stopWords.ts`): one list for the rule given to Telnyx and for our own
  (`zella_sms_stop_keyword`), compared by their letters only and only when the word is the whole text ("cancel my
  appointment" is an ordinary reply). A text Telnyx refuses because the person opted out (error 40300) is kept as
  blocked, never failed or tried again, and recorded as an opt out of that business's texts
  (`zella_update_outbound_sms`; `sql/zella_sms_stop_words.sql`, built, not applied). Any other reply goes to
  the CRM inbox and pauses related sequences.
- **REQ-MSG-21** Email replies arrive through the inbound email domain into the inbox, signed and rate-limited.
  The sender is the one address in From (a bare address, or the address in angle brackets after a display name),
  never an address written in the display name; a From that is not exactly one readable mailbox is ignored
  (`sql/zella_inbound_email_sender.sql`, built, not applied).
  The token in that address (`businesses.inbound_email_token`) is a secret: app users never read it; only the server
  builds the address. App users read `public.businesses` through a column list without it, so a new column on
  `businesses` needs its own `grant select (<column>) on public.businesses to authenticated`
  (`sql/zella_hide_inbound_email_token.sql`, built, not applied).
- **REQ-MSG-22** Staff reply from the inbox; replies are service messages and go immediately.

### 14.3 Two-way AI messaging (text and email)

```mermaid
flowchart TD
  in([Customer text or email]) --> stop{STOP / unsubscribe<br/>or opt-out wording?}
  stop -- yes --> opt[Suppress at once ·<br/>confirm opt-out ·<br/>cancel sequences]
  stop -- no --> own{Who owns this<br/>conversation?}
  own -- staff --> inbox[Inbox only;<br/>AI stays silent]
  own -- AI --> ctx[Load customer, lead<br/>and conversation context]
  ctx --> cls{Complex, sensitive,<br/>angry or uncertain?}
  cls -- yes --> esc[Hand to staff ·<br/>pause AI · notify]
  cls -- no --> act{Request}
  act -- confirm / cancel / reschedule --> bk[Booking backend ·<br/>reply only after it confirms]
  act -- question --> kb[Answer from ready knowledge,<br/>else say staff will follow up]
  act -- good time to call --> sch[Reschedule the next<br/>call attempt to that time]
  bk & kb & sch --> rep[One reply ·<br/>dedupe key per inbound message]
```

| ID | Requirement |
|---|---|
| REQ-MSG-40 | The AI may reply automatically by text and email to inbound replies, where the customer has consented and the business's rules allow it. It uses the existing conversation and the lead or appointment context. |
| REQ-MSG-41 | STOP and other opt-out wording are honoured **immediately**, before any AI processing. |
| REQ-MSG-42 | Exactly one reply per inbound message (dedupe key = inbound message ID), so a reply never answers itself. No hourly cap on AI replies in a conversation (owner, 20 Dec 2026, D-32): the texts the business has (plan, packs, overage, checked by the message gate before every reply) are the only limit. |
| REQ-MSG-43 | Booking changes go through the authorised booking backend; the AI describes a change as done only after the backend confirms it. |
| REQ-MSG-44 | Complex, sensitive or uncertain conversations, and every message in regulated industries, are escalated to staff. |
| REQ-MSG-45 | Staff can take over any conversation. AI replies then stay paused until a staff member explicitly hands control back. The current owner (AI or staff) is shown in the inbox. |
| REQ-MSG-46 | If the customer gives a good time to call, the next call attempt is moved to that time, inside the calling window. |
| REQ-MSG-47 | AI messaging usage and cost are metered per business (REQ-BIL-07). |

**Two way AI texting, how it is built (D-313, D-314; `sql/zella_ai_texting.sql`, `n8n/workflows/zella-ai-text-replies.json`;
built, not applied or deployed, behind `ai_texting_live` and `sms_live`).** Text only; email replies are not built. Who may
have it follows the price list's `ai_texting` add-on (D-313: Apex included, Core and Nova $19 a month, Custom set business
by business in its Custom plan). An inbound text from a business with it on becomes one item in its own queue,
`ai_text_replies`, apart from reminders and other bulk texting (REQ-MSG-42), after STOP, START and HELP have gone through
the carrier compliance path (REQ-MSG-41). A number that isn't a customer yet is saved as a new lead and answered (owner,
16 Dec 2026, D-314). The queue wakes the n8n reply worker at once, the way every n8n worker is woken (the owner's rule:
event based; a once a minute job is only the safety net), and texts waiting more than 5 minutes raise one platform alert.
The database decides each text (`zella_ai_text_claim`: business active, consent, the team's ownership, regulated
industry, message only, the plan, the hourly cap, the allowance, texting ready, both switches), the worker asks the AI
with the call's facts and rules and at most one booking tool (`zella_ai_text_tool`, bound to the text's business and
number, REQ-MSG-43, with the same checks as on calls, D-18: the name on the booking and its date to look one up, its
confirmation code to move or cancel it, three wrong tries a day), and the database sends the reply through the same path as a typed inbox reply
(`zella_ai_text_report`). The AI replies day and night, saying when the business is closed (D-314); it answers every text,
and a keyword rule's own reply (CONFIRM, a new time, after hours) is left to it while it really answers, with the rule's
action as information (D-314). When the customer asks for something small only the team can do, it may note one short task for the team
(`team_task`, `sql/zella_task_board.sql`, built, not applied): once per conversation and title, no phone number or link in it, due when the
business closes, and the customer is told only "I'll pass that on". Not built: REQ-MSG-46 (moving the next call attempt to a time the customer gives).

**Every text in its conversation, and suggested replies (D-369; `sql/zella_message_suggestions.sql`, `n8n/workflows/zella-text-suggestions.json`;
built, not applied or deployed, behind `text_suggestions_live`).** Every inbound text except STOP, START and HELP goes into the customer's text
conversation, whatever the plan; a number nobody knows becomes a new lead. One the spam check flags, or in a held number range (`sms_range_holds`), gets a
conversation with `spam` `review` and no customer instead; its next texts join it. Not spam (in Messages or Spam protection) makes the lead and links
the conversation, its texts and its incident; so does the number becoming a customer's in any other way, and then the conversation still waits to be
checked. A blocked number gets neither. The conversation is the receptionist's only while
it really answers texts there; otherwise it is the team's and on To do. When the receptionist ends a text without a reply (not in the plan,
allowance used, tries used up, a switch off), the conversation becomes the team's in the same transaction.

| Step | What happens |
|---|---|
| Asked for | One item in `text_suggestion_jobs` for a text the team has to answer; also when a person takes over, or spam turns out not to be. None for spam, a blocked sender, an opt out, a business that isn't active or is stopped for a failed payment, or a text a keyword rule answers |
| Written | The worker claims it (2 minute claim, 2 tries), asks the AI once with the call's facts and no tools, and reports. In a regulated or sensitive industry only that message goes, without the name or earlier messages. At most `text_suggestions_daily_cap` a day for one business |
| Waits | One row in `message_drafts` with its `conversation_id` and the text it answers; `zella_list_drafts` returns it with `kind` `reply` |
| Ends | A newer message, any reply, handing back to the receptionist, closing, spam or an opt out: `superseded`, never sent |
| Sent | `zella_decide_draft`, once, as the person who pressed Send, through `zella_message_send` with the suggestion's id: the opt out, stop line and length rules of every reply. No prices or promotions |

The worker's trigger and its once a minute job are created off. Each suggestion asked for is a usage record `ai_text_suggestion`, never charged.

---

### 14.4 Emails from Zella Voice to businesses

Everything Zella Voice itself sends to a business (owner, billing contacts, team) is one catalogue with one layout,
`web/supabase/functions/_shared/businessEmails.js` (listed in `docs/BUSINESS_EMAILS.md`; billing rules in
`docs/BILLING_EMAILS.md`), used by the admin preview and by the sender, so both show exactly the same email.

**Senders (owner, 30 Oct 2026).** `support@zellavoice.com` is a real shared mailbox: replies people write to a
business or a customer go out from support@ (billing@ and info@ are aliases of it). Automatic emails come from a
no reply address, `Zella Voice <no-reply@zellavoice.com>` (billing ones as set in `docs/BILLING_EMAILS.md`), always
with Reply-To support@, so a reply is never lost. The sender name a business sees on these emails is always Zella Voice.
Every email a business sends to its own customers (reminders, confirmations, follow ups and marketing; owner, 26 Nov
2026) comes from the
**business's own email address**, with the business's name as the sender. It is set up as a step of Create Business
(the admin wizard, with the business), one of two ways: a business with its own domain verifies it for sending (DNS records Zella Voice gives it, verified
through Resend), and a business on Gmail or Outlook connects its mailbox and sends through it. Until the address is
connected the email still went out, as `<business name> <no-reply@zellavoice.com>` with the business's email as
Reply-To (`zella_prepare_email`, the fallback that is built, not applied). **Superseded by D-263 (owner, 8 Dec 2026):**
customer email is not sent until the business's own email is connected ("Don't send until connected"), and never from a
Zella Voice address; the built fallback is to be removed, and what happens at a mailbox's daily cap (below) is to be
settled in the build plan. **Not built yet:** domain verification per business, the mailbox connection, and
sending through either. This settles open decision D-19 (Gmail/Outlook mailbox integration: build).

**Business email address rules (owner, 26 Nov 2026; settles D-19a):**
- **Replies** go to the business's own inbox. Every reminder and confirmation carries Confirm, Reschedule and Cancel
  buttons that update the CRM at once, so no reply email has to be read. Reading replies into the CRM may come later,
  for connected mailboxes only (it needs extra mailbox permissions and provider review).
- **Mailboxes at launch:** Gmail and Outlook. Any other mailbox (Yahoo, iCloud, the business's own mail server) uses the
  verified domain route or the fallback.
- **Apple (owner, 26 Nov 2026):** Apple offers no sign in connection for iCloud Mail or iCloud Calendar, only an app
  specific password, which would mean Zella Voice holding a business's login, so Apple is not connected at launch. An
  iCloud+ business with its own domain uses the verified domain route; an `@icloud.com` or `@me.com` address uses the
  fallback. Apple Calendar is not supported at launch (a business can share its iCloud calendar into a Google calendar);
  it may be added later if businesses ask for it.
- **Who sends, and the limits:** with a verified business domain, or the fallback, Zella Voice sends through its own
  email provider (Resend), so only the business's Zella Voice plan limit applies. With a connected Gmail or Outlook
  mailbox, the provider itself must send (an email claiming a gmail.com or outlook.com address from any other server is
  rejected or marked as spam), so that provider's daily cap (about 500 a day for free Gmail, about 2,000 for Google
  Workspace) applies on top of the plan limit; Zella Voice stops at 80% of it, with pacing (owner, 27 Nov 2026,
  below). Zella Voice still decides what is sent and when.
- **At a mailbox's daily cap:** the rest of that day's emails went out through the fallback (business name at
  no-reply@, Reply-To the business email); **superseded by D-263** (no customer email from a Zella Voice address): what
  happens instead is to be settled in the build plan. The business is told it reached the cap and is pointed to the
  verified domain route, which has no provider cap.
- **DNS records:** the business adds them itself, guided by the Zella Voice team during Create Business with a step by
  step page; the setup screen shows Verified when they work. The Zella Voice team never holds a business's domain or
  website login. Until verified, the fallback is used.
- **Plans:** available on every plan.

**Business email address: the owner's decisions of 27 Nov 2026** (built, not applied or deployed; see "how it is built"
below and the requirements table at the end of this section):
- **Who connects the mailbox: the owner, plus an admin link.** The business's owner connects Gmail or Outlook from CRM
  Settings at any time, as built. In addition, during Create Business, a Zella Voice admin can send the owner a one
  time "Connect your mailbox" link by email. The link opens the same connect flow for that business, so the owner signs
  in with Google or Microsoft themselves and never shares a password. It works once, expires after 7 days, is bound to
  that business and that owner, and the role is checked on the server; only a hash of its token is stored. The admin
  never gets mailbox access. The link email goes through the platform email path, held while `email_live` is off.
- **Daily limits: 80% of the provider's limit, with pacing.** Per connected mailbox: free Gmail 400 a day, Google
  Workspace 1,600, Outlook.com (personal) 240, Microsoft 365 8,000, and at most 20 a minute for every type. A mailbox
  whose type can't be determined gets the lowest cap for its provider. At the daily cap the rest of that day's emails
  went from Zella Voice's address with the business's name, as decided on 26 Nov 2026 (superseded by D-263: no customer
  email from a Zella Voice address; what happens instead is to be settled in the build plan); pacing makes the next email
  wait, it never sends it from the fallback.
- **Pending email domains expire after 7 days.** A domain registered with Resend but not verified is removed
  automatically after 7 days. The business gets reminder emails on day 2 and day 5 through the platform email path, held
  while `email_live` is off. A Zella Voice admin can remove a pending domain at once (for example when another business
  proves it owns it). Until removal the business sent from Zella Voice's address with its own name (superseded by
  D-263: until a domain is verified or a mailbox connected, customer email is not sent). Removal calls the
  Resend domains API through the existing code path. The daily job that does this is created switched off.

**Business email address: how it is built** (built in steps, none applied or deployed; each needs the owner's approval).
The fallback in what follows (the business's name at Zella Voice's no reply address, before a domain or mailbox is
ready and at a mailbox's daily cap or refusal) is built but **superseded by D-263** (owner, 8 Dec 2026: "Don't send
until connected", no customer email from a Zella Voice address). It is to be removed before any of these files is
applied; the description below is kept as the record of what was built.

```mermaid
flowchart TD
  due([A customer email is due]) --> prep["zella_prepare_email<br/>consent, plan limit, template"]
  prep --> who{"zella_business_email_sender"}
  who -- "domain verified and<br/>business_email_routes.domain on" --> dom["From: business address<br/>through Resend"]
  who -- "mailbox connected,<br/>routes.mailbox on,<br/>under its daily cap" --> pace{"20 mailbox emails<br/>in the last minute?"}
  pace -- no --> mb["From: mailbox account<br/>through Gmail API or Graph sendMail"]
  pace -- "yes: pace_until" --> wait["zella_business_email_paced<br/>the reminder or follow up waits,<br/>its try given back"]
  who -- otherwise --> fb["Fallback: business name at no reply,<br/>Reply-To the business email"]
  mb -- "provider refuses:<br/>daily cap or sign in" --> ref["zella_business_email_mailbox_refused<br/>rest of the day by fallback,<br/>business told once a day"]
  ref --> fb
```

- **Data** (`sql/zella_business_email.sql`): `business_email_senders`, one row per business that started a setup: the
  route (`domain` or `mailbox`, one at a time; starting one clears the other), the domain's address, DNS records
  (public values) and Resend's domain id, or the mailbox's provider (`gmail`, `outlook`) and account, with the refresh
  token only in Vault (`zella_mail_<provider>_<business>`, like calendar connections). A domain belongs to one business
  (unique index), so no business can send as another's domain (REQ-COM-ISO-02). Row security: owners, admins and
  managers read their own row (not the Vault secret's name); nobody writes it directly.
- **Who may set it up:** an active owner or admin of the business, or a Zella Voice admin with `businesses.manage`
  (Create Business). The edge function derives the person from their own sign in and passes it to server only
  functions (`TEN-3`, `TEN-4`). A mailbox is connected only by the business's own owner or admin, who signs in with
  Google or Microsoft themselves (`zella_business_email_mailbox_can_connect`): the Zella Voice team never holds a
  business's logins; it may only email the owner a one time link to that page (owner, 27 Nov 2026, below). Free mailbox domains (gmail.com, outlook.com and the like) and Zella Voice's own
  domains can't be set up as a business domain. Every change is audited, never with a token.
- **Switches** (`ARC-8`): `business_email_routes` = `{domain: false, mailbox: false}`. While a route's switch is off,
  its business still uses the fallback. `email_live` still decides whether anything is sent at all.
- **Limits:** the plan's email limit applies to every route (`zella_message_gate`, unchanged). A mailbox also has a
  daily cap (`business_email_mailbox_caps`, owner, 27 Nov 2026, set by `sql/zella_business_email_caps.sql`: 80% of the
  provider's limit, free Gmail 400, Google Workspace 1,600, Outlook.com 240, Microsoft 365 8,000, and `per_minute` 20;
  it was 500, 2,000, 300 and 2,000 before), counted in the business's own day from the emails logged for that mailbox
  (queued ones included). The mailbox's type comes from the provider's own sign in (`business-email`,
  `mailboxKind`: Google's `hd` claim means Workspace, a gmail.com address free Gmail; Microsoft's consumer tenant means
  Outlook.com, any other tenant Microsoft 365; free mail domains are always personal) and is passed to
  `zella_business_email_mailbox_saved` as `p_mailbox_kind`; a type that can't be determined is stored as not known and
  `zella_business_email_mailbox_cap` gives it the lowest cap for the provider. **Pacing:** under the daily cap, when the
  mailbox already has 20 emails logged in the last 60 seconds, `zella_business_email_sender` answers `pace_until` (when
  the oldest of them is a minute old) with note `mailbox_paced`; the Email Sender's and Follow up Emails' Decide step
  then finishes with `zella_business_email_paced`, which puts the reminder or follow up back until then (at most two
  minutes away) with its try given back, so nothing is logged or sent and nothing goes from the fallback because of
  pacing. Each run claims at most 20 emails, so one run never goes over; the Email Sender and Follow up Emails running in
  the same minute for one business can briefly go over by up to one run, and a provider refusal then takes the refusal
  path below (which still reads any 429 as the daily limit: open, see `docs/MEMORY.md`). At the cap, or when the provider refuses for a quota reason
  (`zella_business_email_mailbox_refused`), the rest of that business's day goes through the fallback; the refused
  email's reminder or follow up goes back due now without using up a try, and owners and admins get one staff
  notification that day. A refusal because the sign in no longer works marks the mailbox "reconnect needed" and uses
  the fallback until it is reconnected.
- **The token** is handed out only by `zella_business_email_mailbox_credentials`, for one outbound email that is
  still queued, logged for that business's connected provider and from its account.
- **Sending** (`sql/zella_business_email_send.sql`): `zella_prepare_email`, which every customer email goes through
  (confirmations, reminders, follow ups, marketing), merges `zella_business_email_sender`'s answer into its own, so
  `from`, `from_name` and `reply_to` come from the rule above, with `sender_route`, `transport` and `sender_note`. The
  n8n Email Sender and Follow up Emails log the transport and route with each email (`email_messages.metadata`) and
  send `resend` through Resend, so a verified domain needs no change in n8n: Resend sends from any domain verified in
  the same Resend account. Replies go to the business's own inbox: the fallback's Reply-To is the business email
  (it used to prefer the inbound address, `zella_inbound_email_address`; reading replies is not in scope, owner,
  26 Nov 2026), and follow up emails now carry it too. When a failed email is tried again under the same key,
  `zella_log_outbound_email` records what is sent this time (sender, content, transport).
- **Confirm, Reschedule and Cancel** (`sql/zella_email_action_buttons.sql`): the Email Sender asks for buttons on
  every confirmation and reminder (`action_buttons`), and `zella_prepare_email` adds them on the message's own
  reschedule link, only when it is on Zella Voice's app address (`app_base_url`; without it, no buttons). Confirm is
  `/r/<code>?do=confirm`, Reschedule `/r/<code>`, Cancel `/r/<code>?do=cancel`; the HTML gets three buttons (colours
  copied from `tokens.css`, as `businessEmails.js` does) in place of the "Need a new time?" sentence, the text the
  three addresses; the confirmation code stays. The page asks first and acts only on its own button (`SEC-20`): the
  reschedule-appointment function (rate limited as a change) calls `zella_reschedule_attend`, which checks the link
  with `zella_reschedule_lookup`, rechecks the appointment under its row lock (upcoming, booked; never a missed
  visit's rebook link) and does what a texted CONFIRM or CANCEL does (`zella_reminder_response`): the CRM shows it at
  once, and a cancellation withdraws its reminders, tells the team and offers the time to the waitlist.
- **Setup in Create Business** (the `business-email` edge function, `BusinessEmailSetup.jsx` on the wizard's Phone &
  integrations step): an admin with `businesses.manage` enters the business's address; `business-email` (signed in,
  rate limited per person and per business) asks `zella_business_email_domain_begin` first, then adds the domain at
  Resend (`POST /domains`, or finds the one Zella Voice's Resend account already has, by its exact name) and keeps its
  DNS records (`_domain_saved`). The page shows them step by step (sign in at the domain's DNS host, add the records,
  press Verify), with a Copy button for each value; the business adds them itself. Verify asks Resend to check again
  (`POST /domains/{id}/verify`, then `GET /domains/{id}`) and records the answer (`_domain_checked`): Verified, or not
  yet. Disconnecting goes back to the fallback and removes the domain at Resend. The Resend key with domain
  permission is the edge function secret `RESEND_DOMAINS_API_KEY`, in the same Resend account as the sending key, so
  a verified domain can send. Every call to Resend has a 10 second limit; Resend's own error text never reaches the
  page.
- **Connecting a mailbox** (`business-email`, `sql/zella_business_email_mailbox.sql`, Settings > SMS, email and
  messages > Business email address): the calendar-connect pattern. Only the business's own owner or admin
  (`zella_business_email_mailbox_can_connect`; never Zella Voice staff) starts it; a random value for this one sign in
  is stored (hash only) in `oauth_states` under `gmail` or `outlook_mail`, kept apart from the calendar's `google` and
  `outlook` (the signed state names them too, so the calendar's check refuses a mailbox state); the provider's page
  asks for `gmail.send` (Google; never a read scope) or `Mail.Send` (Microsoft); the provider sends the person back,
  the code goes on to the app in the address fragment, and the same signed in person finishes it: the value is used up
  once, the code exchanged, the refresh token stored in Vault (`_mailbox_saved`) and a domain set up before removed at
  Resend. The From address is the mailbox's own account (from the ID token). Secrets: `GOOGLE_MAIL_CLIENT_ID`,
  `GOOGLE_MAIL_CLIENT_SECRET`, `MICROSOFT_MAIL_CLIENT_ID`, `MICROSOFT_MAIL_CLIENT_SECRET`, optional
  `MAILBOX_REDIRECT_URL`.
- **A text with no clear answer** (audit T3, 22 Dec 2026; `sql/zella_text_unknown.sql`, built, not applied): no HTTP answer,
  accepted with no message id, a redirect, a 408, any 5xx (with a Telnyx error code or without), or an earlier try whose result
  was never recorded. Only a 4xx other than 408 is a refusal.
  Follow-up texts are held like reminder texts (`zella_hold_followup_task`, envelope checked): the task is `unknown`, no
  sweep, claim or new task of its kind touches it, and one urgent alert names it; an admin records what the provider shows
  (`zella_followup_reconcile`: sent, or not sent and it goes once more at the next allowed time). A staff text is marked
  unknown with one alert (`zella_hold_staff_text`, `zella_staff_text_reconcile`) and never sent again. **Open, not built:**
  the admin screen for these held items. It must list them (reminders, follow ups by text, email or call, staff texts), say what to look for at the
  provider, and offer "It was sent" and "It wasn't sent" with a note, through the three `_reconcile` functions
  (`comms.manage`, two step sign in). Until then the alert is all an admin sees, and only those functions resolve one; the
  messaging overview's answer already counts them (`reminders_unknown`, `followups_unknown`, `staff_texts_unknown`), which
  no screen shows. It needs an approved mock-up (D-227) before texting, email or calls go live. (Held callbacks and social replies have
  their screens: Callbacks, Needs review, and Sending failed.) A test over every workflow (`n8n/test.mjs`) refuses a provider call that ignores a missing answer.
- **A provider's new sign in is kept** (audit MS1, 22 Dec 2026; `sql/zella_oauth_token_rotation.sql`, built, not applied).
  Microsoft gives a new refresh token on every use and each lives 90 days, so keeping the first one ended every Outlook
  mailbox and calendar after about 90 days. After every token box in the Email Sender, Follow-up Emails and Calendar Sync
  (Google's too, which normally sends none) a new token is saved before the run goes on (`zella_oauth_token_rotated`,
  server only): only while the kept one is still the one sent, so two runs, or a reconnect in between, can't undo each
  other. A failed save raises an alert without the token; the old one still works meanwhile. `invalid_grant` means the
  connection needs reconnecting, with one notice to the owner (now also while a booking is copied to a calendar). The
  edge functions only exchange the first sign in code. A connection not used for 90 days still ends.
- **Meta's Graph API version** (audit M1, 22 Dec 2026): written once (`META_GRAPH` in `n8n/src/load.mjs`), now v25.0, which
  Meta ends on 29 July 2028; v21.0 ends on 21 January 2027. A test refuses a version written anywhere else and fails 60
  days before the constant's last day. The app's own version and each webhook field's are set in Meta's app settings
  (`n8n/GO-LIVE.md`).
- **One item's lost connection never stops a run** (23 Dec 2026, CodeAnt on #951): in every workflow that claims work, a
  request that gets no answer (our own database, a provider or a calendar) goes on to the step that reads it, which records a
  failed or unclear try and never calls it done; the other claimed items go on. What the next try does is safe by the rules
  above: a text already logged is held, an email is the same email under the same key, a call without a written attempt isn't
  placed. A finish with no answer raises one alert, and the sweep takes that item up. Two kinds of step still stop the run: the
  claim itself, and AI Text Replies (one text per run). `n8n/test.mjs` holds both lists with their reasons.
- **An email with no clear answer** (audit R1, 22 Dec 2026; `sql/zella_email_same_key.sql`, built, not applied): every
  email through Resend carries an `Idempotency-Key` of ours, which Resend keeps 24 hours. The first try freezes the email
  and a random key in the database (`zella_email_send_begin`); no answer, a 5xx, a 408 or a 409 "still running" means the
  same email under the same key again (`zella_email_unsure`: due in 15 minutes, 5 for the 409, no try used up), so the
  customer gets one; so does a 429 (30 minutes). After 20 hours, or at once on a 409 "different email", it is held as
  unknown with one alert, like a text, and never sent under a new key by itself. Only a refusal of the very first try
  (any other 4xx) is failed as before, and its next try is a fresh email with a new key: a refused repeat proves nothing
  about the first try nobody answered for, so it is the same email again too. The digest of
  alerts to the Zella Voice admins works the same way (`admin_alert_email_sends`). Emails to businesses
  (`platform-emails`) already had the key, five tries within about an hour, then held with an alert and a screen.
- **A call or a social reply with no clear answer** (audit N1, 22 Dec 2026; `sql/zella_send_unknown.sql`, built, not
  applied). A call: the attempt is written down before Vapi is asked (`outbound_call_attempts`) and its id goes in the
  call's name, which Vapi's list of calls returns; only a 4xx (not 408) is a failed try. No answer, a 5xx, a run that
  stopped, or a placed call with no report after 45 minutes is looked up by that id (never by the phone number), after 2
  minutes and then 5, 15, 30, 60 and 120. Vapi documents no time by which a new call is listed, so "not found" is never
  read as "not made": after the last look a callback goes to Needs review on the Callbacks page and a follow up is held as
  unknown, with one alert, and nothing dials it again by itself. The try stays counted, and a later one goes through the
  claim with its hours and limits (COM-3, COM-4). A Facebook, Instagram or WhatsApp reply: anything but a 2xx or a clear refusal (a 4xx, not 408) is held; the
  business's owner, admin or manager looks in its own inbox and answers on Sending failed ("It was sent" or "Send again").
  An email from the business's own mailbox: the same is held like a text (our permission is to send only, so
  its Sent mail can't be read). A reply to a Google review writes over itself, so it is simply tried again.
- **Provider refusals** (n8n Email Sender, Follow up Emails, SMS Sender, Follow up Texts and, since `sql/zella_text_unknown.sql`
  (built, not applied), Staff Texts, at most twice in all like a reminder; D-129): a 429 is recorded as a rate limit and waits 30
  minutes before the next try (`zella_complete_reminder`'s and `zella_complete_followup_task`'s `p_retry_in_minutes`;
  `sql/zella_reminder_retry_wait.sql`, built, not applied); a text with no answer:
  the SMS Sender routes a Telnyx request that fails into `After send`, which holds the reminder as `unknown` through
  `zella_hold_reminder` (`sql/zella_reminder_unknown.sql`, envelope checked; no message update): the claim and the
  stuck-work sweep never take an `unknown` reminder, so it is never retried blindly, and no replan (a moved booking, a
  settings resync) adds a second reminder beside it (`appointment_reminders_one_live_idx` covers `unknown`), and the database raises one urgent
  `reminder_unknown` alert naming it (`ARC-4`); a Zella Voice admin resolves it with `zella_reminder_reconcile`, which then plans the booking's reminders again for its current time (a booking moved meanwhile gets them for the new time, never an immediate stale text; owner, D-242; COM-15) (sent,
  or not sent: cancelled, the lost attempt's log row freed, and sent once only when no other reminder of its kind is pending, being sent or unknown, inside contact hours, an hour or more before the visit, with absolute wording, never on a channel its automation no longer uses; the claim skips such a reminder too, `channel_changed`), audited, and the messaging
  overview counts `reminders_unknown` (no screen yet, D-227); any other refusal waits
  the usual time (10 minutes for reminders, 15 for follow ups). This is the platform email provider's 429. A business's
  own Gmail or Outlook mailbox answering 429 has reached its daily sending limit: that goes to
  `zella_business_email_mailbox_refused`, and the email goes out at once through the fallback, without a wait.
- **Sending through a mailbox** (n8n Email Sender and Follow up Emails): an email logged with transport `gmail` or
  `outlook` goes `Is mailbox` → `Get mailbox key` (`zella_business_email_mailbox_credentials`, this queued email only)
  → the provider's token box (Custom Auth credentials `Zella Google mail client`, `Zella Microsoft mail client`) →
  `Build mailbox send` (Gmail: the whole email, RFC 5322, base64url, `users.messages.send`; Graph: `sendMail` with
  Reply-To, saved to Sent Items; header values can't carry line breaks; a name that isn't plain ASCII is encoded) →
  `Send via mailbox` (no credential; the access token in its header). Gmail's answer carries an id; Graph answers 202
  with none, so the record keeps `graph:<our id>`. A quota refusal (Gmail 429, `dailyLimitExceeded` and the like,
  `RESOURCE_EXHAUSTED`; Graph 429, `ErrorExceededMessageLimit`) or a sign in refusal (401, `invalid_grant` at the token
  box) finishes with `zella_business_email_mailbox_refused`; anything else is a normal retry. Both workflows keep no
  execution data (a token passes through). Graph can't add a List-Unsubscribe header (custom headers must start with
  x-), so marketing through Outlook carries the unsubscribe link in the body only, and Graph sends with the account's
  own display name rather than the business name.
- **The owner's "Connect your mailbox" link** (`sql/zella_business_email_mailbox_link.sql`, `business-email`, owner,
  27 Nov 2026): in Create Business (`BusinessEmailSetup.jsx`, the mailbox choice) a Zella Voice admin with
  `businesses.manage` (`zella_business_email_platform_admin`) presses "Email the owner a link". `business-email` makes a
  32 byte random token, and `zella_business_email_mailbox_link_issue` stores only its SHA 256 hash in
  `business_email_mailbox_links`, bound to the business and to its owner (an active owner first, else one still to
  accept the invitation), expiring in 7 days; a new link replaces the open one, at most 5 a day per business, none while
  a mailbox is connected; audited without the token or hash. `business-email` writes email S8 (Connect your mailbox,
  `businessEmails.js`, strict) with the link `/app/settings/messages/business-email?business=<id>#mailbox_link=<token>`
  (the token in the fragment, so it never reaches a server log or a Referer) and queues it with
  `zella_queue_platform_email` (`email:S8:<link>:1`, always sent), so it is held as test mode while `email_live` is off.
  The outbox copy of the email holds the link, like any emailed link; on its own it does nothing. The owner opens it,
  signs in to Zella Voice, and Settings, Business email address calls `mailbox_link_open`:
  `zella_business_email_mailbox_link_redeem` checks the hash, that it is open, not expired, bound to this person, and
  that they are still an active owner of an active business (the role, on the server), then marks it used (once) and
  answers the business. The page then offers the usual Connect Gmail and Connect Outlook, which is
  `zella_business_email_mailbox_can_connect` as before: the admin who sent the link can never connect, start or finish
  the mailbox sign in. The status read shows the latest link's state (open, used, expired, replaced) and dates only.
- **Pending email domains** (`sql/zella_business_email_pending_domains.sql`, owner, 27 Nov 2026):
  `business_email_senders.domain_pending_since` is set by a trigger when a domain is set up or becomes unverified
  (pending or failed at Resend), kept while it stays unverified, and cleared once verified or gone; domains already
  pending when the file is applied start their 7 days then. The daily job `zella_business_email_pending_domains_run()`
  (pg_cron `zella_business_email_pending_domains`, 17:41 UTC, **created switched off**; at most 200 businesses a run)
  sends the day 2 and day 5 reminders as warnings (`zella_notify`, kind `business_email_domain_pending`, to the bell and,
  through `zella_claim_notification_emails` and the platform outbox, by email N1 to the owners and admins; held while
  `email_live` is off), once each, with the date the domain is removed in the business's own time zone. From day 7, and
  never sooner than 36 hours after the day 5 reminder (so a job switched on late still warns first), the domain is
  removed from the business (`zella_business_email_domain_drop`: back to the fallback, audited
  `business_email.domain_expired`, the business told) and its Resend domain is queued in
  `business_email_domain_removals`. A Zella Voice admin with `businesses.manage` can remove an unverified domain at once
  (`zella_business_email_domain_remove_pending`, reason required, audited `business_email.domain_removed_by_admin`, the
  business told; never a verified domain), from the wizard's "Remove this pending domain now". The removal at Resend is
  `business-email`'s existing `DELETE /domains/{id}` call: at once for an admin's removal, and for the job's through
  `zella_business_email_kick_removals` (only when a removal is due, `business_email_url` is set and the Vault secret
  `zella_business_email_jobs_secret` exists; the function checks it with `zella_business_email_jobs_check`). Each
  removal is claimed with a token (`zella_business_email_domain_removals_claim`), finished with
  `zella_business_email_domain_removal_done` (2xx or 404 is removed; otherwise tried again later, with a longer wait),
  skipped when a business uses that Resend domain again, and failed with an admin alert
  (`business_email_domain_removal_failed`) after 5 tries. The status read gives the removal date only while the job is
  on, so the screen never promises a removal that will not happen. **To switch the job on** (a live switch, the owner's
  approval first): set `business_email_url` to the business-email function's address, then
  `select cron.alter_job(job_id := (select jobid from cron.job where jobname = 'zella_business_email_pending_domains'), active := true);`.

| ID | Requirement (business email address, owner, 26 and 27 Nov 2026) |
|---|---|
| REQ-BEM-01 | The business's owner or admin connects Gmail or Outlook from CRM Settings at any time, signing in with Google or Microsoft on the provider's own page. Zella Voice never holds a business's password, and Zella Voice staff never connect a mailbox (`zella_business_email_mailbox_can_connect`). |
| REQ-BEM-02 | During Create Business, a Zella Voice admin with `businesses.manage` can email the owner a one time "Connect your mailbox" link. It opens the existing connect flow for that business. |
| REQ-BEM-03 | The link works once, expires after 7 days, is bound to one business and one owner, and is checked on the server against the signed in person and their current owner role. Only a SHA 256 hash of its token is stored; the token travels only in the email, in the address fragment. |
| REQ-BEM-04 | The admin who sends the link never gets mailbox access: the link only lets the owner open the page where they connect the mailbox themselves. |
| REQ-BEM-05 | The link email (S8) goes through the platform email path (`zella_queue_platform_email`), held as test mode while `email_live` is off. Sending, opening and every refusal are audited without the token. |
| REQ-BEM-06 | A new link replaces the open one; at most 5 links a day per business; none while a mailbox is connected. |
| REQ-BEM-10 | Each connected mailbox has a daily cap of 80% of its provider's limit: free Gmail 400, Google Workspace 1,600, Outlook.com 240, Microsoft 365 8,000. |
| REQ-BEM-11 | A mailbox sends at most 20 emails a minute, whatever its type. The next email waits for the minute to pass; it is never sent from the fallback because of pacing. |
| REQ-BEM-12 | The mailbox's type comes from the provider's own sign in; a type that can't be determined gets the lowest cap for that provider. |
| REQ-BEM-13 | At a mailbox's daily cap the business is told once that day. The earlier rule, that the rest of the day goes from Zella Voice's address with the business's name, is superseded by D-263 (no customer email from a Zella Voice address); what happens to the rest of the day is to be settled in the build plan. |
| REQ-BEM-14 | The plan's email limit applies on top of every cap, on every route. |
| REQ-BEM-20 | A domain registered with Resend and not verified is removed from the business automatically after 7 days, and from Zella Voice's Resend account through the existing Resend domains call. |
| REQ-BEM-21 | The business's owners and admins get a reminder email on day 2 and on day 5 through the platform email path, held while `email_live` is off. A domain is never removed sooner than 36 hours after the day 5 reminder. |
| REQ-BEM-22 | A Zella Voice admin with `businesses.manage` can remove an unverified domain at once, with a reason, audited; a verified domain is never removed this way. The business is told. |
| REQ-BEM-23 | Until removal, and after it, the business's customer emails came from Zella Voice's address with the business's own name; superseded by D-263 (8 Dec 2026): they are not sent until a domain is verified or a mailbox connected. Once removed, the domain is free for another business to set up. |
| REQ-BEM-24 | Every removal at Resend is a recorded work item (`business_email_domain_removals`): claimed with a token, retried with a growing wait, skipped when the Resend domain is in use again, failed with an admin alert after 5 tries. |
| REQ-BEM-25 | The daily job is created switched off; switching it on is a live switch for the owner. The screens show a removal date only while it is on. |
| REQ-BEM-26 | Tests never call Resend, Google or Microsoft: the database suites run on the isolated test database, the edge function's tests mock every provider. |

**A held Stripe command (audit S2, 22 Dec 2026): open, not built.** A command Stripe refused, or answered with nothing clear, stays
`held` in `billing_outbox` with one alert (`docs/PAYMENTS_ARCHITECTURE.md` §8), and today only a corrected row settles it. It
belongs on the admin screen planned for held texts, emails and calls, which needs an approved mock-up (D-227). It must:

- list each held command with the business, what was asked in words, the amount, when it was first and last sent, how often, and
  "Stripe refused it" or "No clear answer";
- say what to look for in Stripe, with the object's link and no raw id as the label;
- offer "Stripe did it" (with the Stripe object, checked against the business, the amount and the mode before anything is
  granted) and "Stripe didn't do it" (the operation's refused step runs, so it can be asked for again as a new command), each with a note;
- never offer a plain "Send again", because a new key could charge or refund twice;
- need `billing.manage` and a two step sign in, write the audit record and close the alert. The server functions for the two answers
  aren't built either.

**Billing emails (owner, 16 Nov 2026): build now, held.** The billing emails in `docs/BILLING_EMAILS.md` (invoices,
receipts, renewal notices and the rest) are to be built now, with their tests (not built yet), and stay held: nothing queues or sends them
until Stripe is live (billing step 4) and `email_live` is on, each switched on with the owner's approval.

**Automatic payment in billing emails (D-136, G-05; `sql/zella_billing_email_autopay.sql`, built, not applied).** Every
billing email's common facts carry `autoPayOn` from the Stripe subscription's own `collection_method` (`send_invoice` is
off; on otherwise, as Checkout charges automatically), so C1, B1, A3 and A2 use their auto-pay-off wording and
don't promise a card charge to a business that pays its invoices itself (`NN-11`). The mode is the one Stripe last reported (`customer.subscription.updated`, never our own command, `sql/zella_stripe_owner_pay.sql`). The mode is only as new as the last `customer.subscription.updated` applied. The worker claims one subscription's Stripe events oldest first, and one that fails holds the later ones back, but one waiting for its parent (`WAITING`: the subscription not linked yet, or no local subscription) does not (`zella_stripe_claim_events`): later events of that subscription can be applied before it while it retries (back-off up to 6 hours; quarantined after 7 days). In that window an email made from a later Stripe event (C1, A2) reads the earlier `collection_method`. An email made by our own scheduled sweep (`zella_billing_email_sweep`: B1 and A3) between the owner's change and the moment Stripe's event is applied uses the earlier mode too. H1, the email about the change itself, carries the owner's chosen value. The recorded mode counts only once a `customer.subscription.updated` for the row's current Stripe subscription was applied: Checkout can put a new subscription on a cancelled business's row and keep the old one's `collection_method` in its metadata, which would otherwise be read for the new one (until then it is "not reported yet", so on; CodeAnt on #687). A trigger the file adds, `zella_billing_mode_new_subscription` (before update of `external_subscription_id`), takes the replaced subscription's `collection_method` off the row when the subscription id changes (when the statement leaves it at the value it had, written again unchanged included, since a BEFORE trigger can't tell the two apart; a different value written in the same statement is kept), so a recorded mode is always one recorded under the row's current subscription; a new subscription whose applied update recorded no mode is then not known (neutral words), never the old one's mode (CodeAnt nitpick on #687, 8 Dec 2026). Owner-pay's and extra-line money rules' readers of `collection_method` then read the new subscription as not reported yet (on), their own rule for Checkout. C1 checks for an unknown mode before its no-card line, so an unknown mode always gets the neutral words. The file and its rollback wait at most 5 seconds (`lock_timeout`) for the lock their trigger DDL takes on `subscriptions`, which the call gate reads on every call (`AI-12`).

**One intent queue (`sql/zella_email_intents_one_queue.sql`, built, not applied; ARC-7).** Billing emails (A to I) and
location and number emails (P, S7) are decided by the database into one queue, `billing_email_intents` (one key per
notice, `email:<code>:<business object>[:<occurrence>]`; `people` names who it is for, or null for the business's
owners), claimed by one function (`zella_billing_email_claim`; a named person moved to a lower role since the intent was
written no longer gets it, except P15, which is about that person and reaches them whatever their role) and written by one worker
(`_shared/billingEmails.ts`, run by the billing worker and by `platform-emails`) with the catalogue's strict rendering
into the platform outbox. While `email_live` is off, each run of the claim (`zella_claim_platform_emails`) finishes the
outbox rows then due as `dry_run` (test mode) and sends nothing; a `dry_run` row is final and is never sent later. A row
that is still `queued` when `email_live` is turned on (the claim never ran on it while email was off, or its next try
was not yet due) would have been sent by the first claim after the switch, however old (checked on an isolated copy,
4 Dec 2026). Owner decision, 4 Dec 2026 ("Don't send old ones", `sql/zella_email_switch_on_cutoff.sql`, built, not
applied): the moment `email_live` is turned on is recorded (`email_live_on_at`, by a trigger on the setting, in the
same change as the audited switch), and the claim finishes any row still `queued` that was created before that moment
as `dry_run` with the reason "Queued before email was switched on"; it is never handed out. Rows created after the
moment are sent as before.
An intent missing a fact the email needs, or with no one to send it to, stays in `billing_email_intents` as `held`,
with its error, and never reaches the outbox. Billing dates are on the business's own
clock in American style and name only facts the database holds (`sql/zella_billing_email_fixes.sql`).

**One email layout and the Must emails (owner decision MA4; `sql/zella_email_must.sql` and
`sql/zella_email_documents.sql`, built, not applied).** Every email to a business and its team is one catalogue entry
of data only (tone, icon, label, subject, headline, summary, parts and a button) rendered by the one shared layout in
`_shared/businessEmails.js` (ARC-7): the official Zella Voice logo from the app's own `/brand/` path (140 by 29, the
white file in dark mode), the business's logo or an initials tile, a tinted band with a label chip, the summary card
with stats, the parts (rows, now and after, receipt, timeline, stats, meter, alert, checklist), one button and at
most two quiet links, and a footer naming who it was sent to and their real role, why, how to stop or change it and
support. Tables and inline styles, 600 px with the Outlook wrapper, color scheme metas and dark classes, under 100 KB;
icons are PNGs from `/brand/email/`. The plain text copy is written from the same facts, and the admin preview calls
the same function. The generic notification email (N1) carries only the notification's kind in neutral words, never
its title or text (COM-5, PRV-3). The Must emails of the email review are queued by the database in each event's
transaction through the call point `zella_business_email` (one key per event, this business's people only, TEN-7):
message only on and off (M2, M3), suspended by Zella Voice and lifted (M4, M5), someone made an owner or admin (M15),
a whole business export starts (M16), a privacy request at 21 days, 28 days and overdue (M17, hourly sweep), texts or
emails at 105% (M21), Zella Voice changes the receptionist's languages or greeting (M24), the fallback or transfer
number changes (M25, last 4 digits only), an invitation expires (M27, to the invited address); and texts and emails at
80% and 100% (U1 to U4). M7, M19, M20 and M26 are P16, E14, E15 and D5. **The waiting emails whose events exist on
other branches** each have their own trigger file (built, not applied; each refuses with VERSION_MISMATCH until its
source migration is applied, apply order in `docs/BUSINESS_EMAILS.md`): M6 on the first `emergency_ack_alerts` row
(`sql/zella_email_emergency_ack.sql`, owners; no caller data), M8 when a number move is approved
(`sql/zella_email_number_moves.sql`, the losing business's owners only, never the receiving business), M9 when a texting
registration is approved (`sql/zella_email_texting_registration.sql`, owners and admins, only with an own active number,
D1), M1 from the database sweep `zella_email_read_only_sweep` (every 15 minutes, Stripe only, once per unpaid spell,
audited `billing.read_only_started`; `sql/zella_email_read_only.sql`) on the computed read only stage (retired by
D-112: there is no read only stage, and R10 of the #169 rebuild retires the file), M22 when an
industry update becomes available, at its 30, 14 and 3 day reminders and when it applies by itself
(`sql/zella_email_industry_updates.sql`, owners; what changes in words from the two version documents) and M23 when the
owner applies safety lines to every business of an industry (`sql/zella_email_safety_lines.sql`, each business's
owners). Owner decisions AA31 to AA34 (built, not applied): M10 when a texting registration is rejected (no fix-by
date); a per-business texting pause for carrier spam flags (`sql/zella_texting_pause.sql`: `business_texting_pauses`,
paused by `comms.manage`, back on only by an owner (either of the two owners), checked at the `sms_messages` insert, the dispatch
boundary) with M11 (`sql/zella_email_texting_pause.sql`); ownership transfer (`sql/zella_ownership_transfer.sql`:
`ownership_transfers`, a code emailed to the owner, the new owner's acceptance, a 48 hour wait, then the old owner is an
admin; the job `zella_ownership_transfer_complete_due` every 15 minutes) with M12 at every step; ticket-scoped support
access (`sql/zella_support_access.sql`: `support_access_grants`, `support.manage`, read only, 2 hours, every view audited,
the owner emailed with M13; owners and admins end it from Settings > Security and privacy > Audit history, D-93,
`sql/zella_support_access_admin_end.sql`); and the outbox claim withdraws an M6 whose call was acknowledged
meanwhile (AA34). M14 (impersonation) is not built (C5, D-93); its "End it now" button ends support access grants. M24 also follows the voice: a business's own voice
(`business_voice`, by anyone) or a new platform default voice it inherits (`voice_tts_voice_id`), named by display
names from `voice_tts_choices`, never an id (AI-19). M18 (owner decision AA29, `sql/zella_email_purge_notice.sql`): the
purge queues one notice per owner in its own transaction, before the business is deleted, into
`business_purge_notices` (no business key); platform-emails sends it straight to the owner, and the address and facts
are erased as soon as it is finished (sent, a dry run while `email_live` is off, or given up after 5 tries with an
alert). If it can't be queued, the purge still runs and an alert is raised. The footer's legal line is the legal name,
Zella Voice LLC, and the postal address once `legal_postal_address` is set (AA30). Documents (receipts with no Stripe invoice, plan
change and location change confirmations) are a printable US Letter page, never an attachment and never a PDF
library (ARC-10): `business_documents` (facts fixed when made, amounts in cents) behind `business_document_links`
(the SHA-256 of a 64 character code, one document of one business, 7 days, SEC-16), opened by the public
`document-link` edge function (rate limited, data only) for the app's `/documents` page, which prints it or saves it
as a PDF. Stripe's PDF stays the document for invoices and credit notes.

Delivery (`sql/zella_email_delivery.sql`, the `platform-emails` edge function):
1. Event based first, like the n8n dispatcher: a new notification or a new outbox email wakes `platform-emails` at
   once (`zella_kick_platform_emails`, once per insert statement, never able to fail the insert). A once a minute job
   is only the safety net for retries and anything a kick missed. Both are created switched off; switching them on is
   a live switch for the owner. The database calls only when there is work (notifications waiting, or outbox emails
   due) and only once `platform_emails_url` is set. The call carries a secret created inside Vault; the database checks
   it, so no secret lives in the function.
2. Notifications that go by email (`zella_claim_notification_emails`: daily summary, weekly review, every warning or
   urgent alert, all on by default; a stored per person choice is honoured, but no screen writes one, since there is
   no notification preferences page (§28); one person's notification to that person, the rest to owners and admins) are written as email N1 in strict mode (a missing fact stops the email, never a sample value) and queued in
   the platform outbox (`platform_emails`) under `email:N1:<notification>:<person>`, unique per business.
   An emergency (`emergency_call`) is the exception (owner decisions, 4 Dec 2026; `sql/zella_emergency_alert_email.sql`,
   built, not applied, needs #235 first; rebuilt on top of #678 and #725, which production has, owner decision D-258): it is always emailed to the owners and admins, whatever their preferences,
   as email N2 ("Emergency reported on a call at <time>. Open the CRM to see it.", the time on the business's clock,
   `DB-10`; a button that opens the call, `/app/calls?call=<id>`; no caller details, `PRV-3`, `COM-5`), keyed
   `email:N2:<notification>:<person>`. The notification names its call (`entity_id`), and the CRM call view reads the
   real outbox state of those emails through `zella_call_alert_email(call)` (members only): waiting, queued, emailed,
   not sent (dry run while email is off), or could not be sent (`UX-2`). This email path sends no text, and an emergency
   is never texted at all (owner decision D-81, 4 Dec 2026: email plus the in-app pop-up only; #246 stops the team text).
3. Due outbox emails are sent through Resend with `<business_id>:<key>` as the idempotency key and finished with the
   claim token they came with; after 5 failed tries an email is held for a person with an admin alert.
Nothing leaves while `email_live` is off, without a sender address, or without the provider key. While it is off, each
claim run finishes the due rows as `dry_run` (final, never sent); rows the claim has not processed yet stay `queued`,
and once `sql/zella_email_switch_on_cutoff.sql` is applied the first claim after `email_live` is turned on finishes
them as `dry_run` too ("Queued before email was switched on"; owner decision, 4 Dec 2026).
The n8n Owner Emails workflow is retired (its claim returns nothing), so no notification is emailed twice. Emails with
their own facts (welcome, billing, security confirmations) are queued by the event that has those facts: billing ones
per Stripe event in step 4; sign up, invitation and password emails are sent by Supabase Auth. Emails to a business's
customers are separate (`email_messages`, §14.1) and carry consent and quiet hours rules.

## 15. Appointments, check-in and waitlist

### 15.1 Lifecycle

```mermaid
stateDiagram-v2
  [*] --> held: slot held during a call (expires)
  held --> requested: business approves bookings
  held --> booked
  requested --> booked: approved
  requested --> declined
  booked --> confirmed: customer confirms (optional)
  booked --> checked_in
  confirmed --> checked_in
  checked_in --> in_service
  in_service --> completed
  booked --> no_show
  confirmed --> no_show
  booked --> cancelled
  confirmed --> cancelled
  booked --> booked: rescheduled
  completed --> [*]
  no_show --> [*]
  cancelled --> [*]
  declined --> [*]
```

| ID | Requirement |
|---|---|
| REQ-APT-01 | Zella Voice's database is the **booking authority**. External calendars are mirrors plus busy-time sources. |
| REQ-APT-02 | Availability = hours − closures − holidays − existing bookings − holds − buffers − staff/resource conflicts − **external busy times**. External busy times must be fresh (push notifications, or a pull no older than N minutes before offering a slot [D-28]). |
| REQ-APT-03 | Booking takes a per-business lock, re-checks availability inside the lock, and writes once (idempotent per request). |
| REQ-APT-04 | Uncertain result (timeout): the next request with the same key returns the first result; the AI says only what the system confirms. |
| REQ-APT-05 | External conflict after booking (calendar shows a clash): flag for staff; never silently move a customer. |
| REQ-APT-06 | Confirmation and reminders are created on booking and cancelled or replaced on change. |
| REQ-APT-07 | All times in the business time zone; customer-facing times in the customer's zone if known. |
| REQ-APT-08 | Customer self-service: signed links to view, reschedule or cancel (policy windows apply). |

### 15.2 Check-in

| ID | Requirement |
|---|---|
| REQ-CHK-01 | Staff check-in: arrived → checked in → in service → completed, each logged with who and when. Undo is possible within a window. |
| REQ-CHK-02 | **Initial version: staff-managed check-in only.** The design keeps room for customer self check-in later (a signed link in the reminder, a reply "HERE", or a QR code at the location), switched on per business through a business-level permission. |
| REQ-CHK-03 | Late arrival and no-show rules: after N minutes [D-36], prompt staff to mark no-show. Nothing is assumed automatically. |
| REQ-CHK-04 | Check-in cancels pending reminders for that appointment, whichever way it is recorded (`zella_appointment_after`, reason `appointment_checked_in`). One being sent, sent or held as unknown is left alone. Undoing a check-in before the visit puts back those whose time is still ahead. `sql/zella_checkin_ends_reminders.sql`, built, not applied. |

### 15.3 Waitlist

```mermaid
flowchart TD
  j(["Customer joins by phone (AI), link or staff,<br/>with preferences"]) --> e["Waitlist entry"]
  f(["A slot frees up"]) --> rank["Rank matching entries (rule open, D-29)"]
  e --> rank
  rank --> off["Offer to one entry, with an expiry<br/>(service message: suppression, contact hours<br/>and the channel's live switch apply)"]
  off --> acc{"Accepted before it expires?"}
  acc -- no --> nxt["Offer the next entry"] --> off
  acc -- yes --> lock["Booking lock: re-check availability,<br/>external busy times included"]
  lock -- free --> booked(["Booked"])
  lock -- taken --> sorry(["Told politely it is taken"])
  gone(["Slot booked by staff or busy elsewhere"]) --> wd["Open offers withdrawn at once"]
```

Required design. Broadcast mode ("first to accept") is optional and uses the same booking lock.

| ID | Requirement |
|---|---|
| REQ-WL-01 | Customers join by phone (AI), by link, or through staff, with preferences (service, staff, days, times, earliest/latest). |
| REQ-WL-02 | When a slot frees up, the matching entries are ranked [D-29: first-come, priority, or best fit]. |
| REQ-WL-03 | Offers go **one at a time** by default, with an expiry [D-29]. Optional "first to accept" broadcast mode, protected by the booking lock: later accepters are told politely that it is taken. |
| REQ-WL-04 | Acceptance books under the lock after re-checking availability (including external busy times). |
| REQ-WL-05 | When the slot disappears (booked by staff, external busy), open offers are withdrawn at once. |
| REQ-WL-06 | Offers are service messages; they respect suppression and contact hours (REQ-MSG-07: immediately if the slot is within 24 h, otherwise 09:00–19:00). |
| REQ-WL-07 | The CRM shows entries, offers sent, expiries and acceptances. |

---

## 16. Knowledge

```mermaid
flowchart LR
  in1[Owner writes] --> dr[(Draft)]
  in2[Website import] --> sg[Suggestion] --> dr
  in3[Unanswered question] --> gp[(Gap)] --> ai[Optional AI draft] --> sg
  dr --> rv{Validated · approved}
  rv --> rd[(Ready)]
  rd --> use[Used by the receptionist]
  rd -- edited --> dr
  use -- no answer --> gp
```

| ID | Requirement |
|---|---|
| REQ-KNW-01 | Only `ready` items are used. Readiness is set **in the database** when the owner approves an item; it does not depend on an external worker being on. |
| REQ-KNW-02 | Every edit creates a version; an approval applies only to the version approved. |
| REQ-KNW-03 | Gaps are logged for every unanswered question, counted, and shown weekly. |
| REQ-KNW-04 | When the receptionist can't answer, the AI writes the best suggested answer (Anthropic API), from the business's own information only. The owner (or an authorised user) reviews, edits and publishes it. Drafts are never used until approved. |
| REQ-KNW-07 | AI drafting usage and estimated cost are tracked per business. Each business has a configurable internal monthly budget, with alerts at configurable thresholds (default 75% and 90%). Platform admins can see usage and cost. Retries are capped to prevent runaway loops. Reaching the budget pauses **optional drafting only**: it never disables the core receptionist. |
| REQ-KNW-08 | **The plan's knowledge cap (owner, 9 Dec 2026, D-276; C-1 to C-3):** the words of the title, question and answer of every processing or ready item (`zella_word_count`, one rule; drafts, failed and archived items, old versions, gaps and settings never count) are counted per business (`zella_knowledge_words`) against the plan in force's `knowledge_words` (`zella_knowledge_limit`: price list v11; Custom the contract value a Zella Voice owner sets with `zella_admin_set_knowledge_words`, audited, else 50,000 and one admin alert). A member's change that adds words above the limit is refused at approval with `KNOWLEDGE_LIMIT`, under a per-business lock; lowering, keeping, archiving and the server key's writes are never refused; nothing is hidden when over. Only an owner, admin or manager approves. Owners, admins and managers read `zella_knowledge_usage`. Built, not applied (`sql/zella_knowledge_cap.sql`, trigger `zella_knowledge_zcap_trg`). |
| REQ-KNW-05 | Conflicting items are detected and shown. |
| REQ-KNW-06 | Per-industry evaluation cases run before any AI change and weekly. |

---

## 17. Billing, plans and usage

The owner's decisions of 12 Nov 2026 (D-34, D-41) set the commercial policy below. Values marked **open** are listed in
§23.2 and are not built until the owner decides them. Every amount is in **USD**, stored as integer cents (`BIL-7`).

**Older columns that aren't integer cents (`DB-11`; checked 23 Dec 2026, on an isolated copy of production's structure).** They are
legacy, not unused, so nothing may drop them yet: `payments.amount` (numeric, whole dollars) is written beside `amount_minor`, which is
the amount that counts, by every function that records a payment, and is still read by the offers report (`zella_offer_report`) and
the admin's payment list and revenue totals; `plans.price_monthly` and `plans.price_yearly` (numeric) are the old plan list's prices, still
read by `zella_business_entitlements` and the admin's revenue totals and saved by its plan form, while every price charged comes from
the price list in cents (`pricing_plans`, `business_plans`). New code uses only the cents. Dropping them means moving those readers first
(`DB-6`). `voice_pricing.unit_cost` is numeric on purpose: it is a provider's rate for one unit, less than a cent, never an amount charged.

```mermaid
flowchart LR
  ev[Call finalised · message sent ·<br/>AI used] --> led[(Usage ledger<br/>append-only, idempotent)]
  led --> ent{Entitlement check<br/>at use time}
  ent -- within --> ok[Proceed]
  ent -- 80% / 100% --> warn[Alert in app + email]
  ent -- at 100% --> ar{Auto-reload on<br/>and within spend cap?}
  ar -- yes --> pack[Buy the owner's chosen pack] --> ok
  ar -- no --> lim[Calls → fallback number<br/>a live call is never cut]
  pp[Payment provider<br/>Stripe] --> wh[Signed webhook<br/>idempotent] --> sub[(Subscription)]
  sub --> grace[Failed plan payment: everything stops at once ·<br/>back on when a payment succeeds · data kept]
```

| ID | Requirement |
|---|---|
| REQ-BIL-01 | **Plans (owner, 4 Dec 2026; replaces the "every plan is typed by hand" launch approach of 12 Nov 2026).** Zella Voice sells **ready plans, Core, Nova and Apex**, and **Custom plans for bigger businesses**. Every plan includes the AI receptionist and the business's CRM. A ready plan's price, setup fee, allowances and caps come from the published price list (§17.3, `pricing_versions`); nobody types them, and the database refuses a ready plan whose values differ from the price list (`PRICE_LOCKED`). Prices and plans are set only by the owner in the price list (`BIL-1`). **Custom** is for bigger businesses: its values are entered as a request that an approver approves before it can be used (an approver is either of the two Zella Voice owners or an admin an owner chose, `approvals.decide`, never for their own request; owner, 4 Dec 2026, D-79; the built code recognises the partner only once `sql/zella_platform_approvers.sql` is applied, a gap, D-80) (custom plan requests and the approvals list); an unapproved Custom plan has no effect. **Where a plan is chosen:** the Zella Voice team picks it at Create Business (Plan and pricing step: pick a plan, the price fills in; Custom opens the request); a self signed-up owner picks it in sign-up (REQ-LC-03). **Changing plan later (owner, 13 Dec 2026, D-290; replaces the admin's own change of 4 Dec 2026):** only the business owner (owner role only, `TEN-9`, enforced in the database) changes the plan: in the web CRM (Settings, Billing, Plan changes) or by calling Zella Voice, where an admin with `billing.manage` verifies the caller (the owner's full name on file, then a 6-digit code sent to the owner's email or phone on file, 10 minutes, 3 tries) and starts the change for the owner; the owner then pays on their own signed-in page. Core, Nova and Apex only; Custom is quoted and never offered there. **Upgrades** start as soon as they are paid: the owner sees the payment provider's own prorated amount for the rest of the billing period and pays it with the saved card; **no setup fee difference is charged** (owner, 13 Dec 2026, D-290; replaces the price list's p9 and p32 rule). **Downgrades** start at the end of the billing period, with nothing due and no refund, and can be cancelled before then. A plan version is written only when it takes effect (paid, or the period end), so an unpaid or cancelled change never changes the plan. Zella Voice is told (a billing timeline entry and an alert to the team). Built switched off: `sql/zella_plan_change_on_effect.sql`, `sql/zella_owner_plan_change.sql`, `docs/PAYMENTS_ARCHITECTURE.md` §6.6 and §6.6b. Each change is a new audited plan version (`business_plans`). Minutes, texts, emails, seats, phone numbers and locations always have a value; contact limits left blank use the defaults in §9.3 item 5. **Limits and caps (owner, 25 Nov 2026):** the business owner may choose a lower monthly spending limit and what happens at the limit (REQ-BIL-23, REQ-BIL-32), never above the plan's. English, Spanish or both are included in every plan at no extra cost (owner, 4 Dec 2026; replaces "price depends on the plan and its languages"). Every total shown to a business says "Plus applicable sales tax" (REQ-BIL-36). |
| REQ-BIL-02 | Usage is metered from an append-only ledger (one entry per finalised call; adjustments, never edits). Our failures are never billable. |
| REQ-BIL-03 | Entitlement **check points** sit at use time: assistant assembly, outbound claims, messaging claims, AI features. The core receptionist is never cut mid-call. |
| REQ-BIL-04 | The payment provider (**Stripe**, D-34) handles cards, saved payment methods, subscriptions and invoices; Zella Voice stores no card data (`NN-9`). Webhooks are signed and idempotent. No real charge, refund or new payment integration goes live without the owner's explicit approval. |
| REQ-BIL-05 | **Billing & Subscription page** for business owners (owner role only, enforced by the database, `TEN-9`): plan and price, usage against every allowance, packs and their expiry, auto-reload settings and spend cap, invoices and receipts, payment method (provider-hosted), cancel, request a refund. **Usage is live (owner, 14 Nov 2026, required, not built yet):** when a call ends or a text or email is sent, the usage the owner sees in the CRM (Today and Billing) must update within seconds, without a refresh. Today the usage card refreshes every minute, on focus and when a usage notice arrives. |
| REQ-BIL-06 | Failed payment follows §17.8 and `BIL-6`: everything stops at once; it resumes by one of the two ways back in REQ-BIL-33 (turning automatic payment back on, D-153, or the Pay to resume checkout, D-217), not by paying the current period's invoice (replaced 5 to 6 Dec 2026); no data is deleted for non-payment within the export window. |
| REQ-BIL-07 | **AI usage and cost tracking:** voice minutes, AI drafting, AI messaging and call intelligence are metered per business, with estimated cost, internal budgets, threshold alerts and a platform admin view. Budgets for optional features never stop the core receptionist. |
| REQ-BIL-08 | **Plan-defined limits.** Each plan sets the business's quantities (§17.1). They are enforced at the entitlement check points (REQ-BIL-03). Plans choose values **within** the platform contact ceiling (REQ-MSG-08); they never raise it. |
| REQ-BIL-09 | **Every charge has an invoice or receipt** from the payment provider, showing Zella Voice's business details and any tax (§17.8). **Zella Voice emails it automatically (owner, 14 Nov 2026):** every payment (the first one, each renewal, a payment by link or in the app) sends the owner the invoice and a Paid email; the provider's own invoice emails are off, so nothing arrives twice (`docs/BILLING_EMAILS.md`). |
| REQ-BIL-10 | **Admin adjustments** (free minutes, waived fee, extended trial, service credit, discount) are made only through audited platform-admin functions with the `billing.manage` permission, with a reason; each is a separate ledger entry. |

### 17.0 The plans (price list v11, 1 Dec 2026, with the owner's decisions of 2 and 4 Dec 2026)

Source: the owner's `Zella_Voice_Pricing_v11` price list (1 Dec 2026, internal) and `Zella_Voice_Add-ons_v3`. Where a later
owner decision changed it, the later decision wins and is named. The database holds these values as catalog `v11`
(`sql/zella_pricing_v11.sql`, built, not applied); the screens show only what the database returns (`NN-6`). Every
industry pays the same price; English and Spanish are included on every plan at no extra cost.

| | Core | Nova | Apex | Custom |
|---|---|---|---|---|
| Who it is for | small, single location | growing, most popular | multi-location | large businesses that outgrow Apex |
| Price per month | $239 | $499 | $1,099 (P5; the price list said $1,079) | no price: agreed per business (D-318, owner 20 Dec 2026: no minimum) |
| Price per year (10 months' price) | $2,390 | $4,990 | $10,990 (P5) | 12-month contract, monthly or yearly with 2 months free |
| One-time setup fee | $199 | $349 | $799 | from $1,999, quoted after a discovery call |
| Activation | within 3 business days | within 5 business days | within 7 business days | within 10 to 15 business days |
| AI minutes per month | 200 | 600 | 1,750 (P5; the price list said 2,000) | 4,000 at the starting price |
| Texts per month | 400 | 800 | 1,750 | 3,500 |
| Emails per month | 1,000 | 2,500 | 5,000 | 10,000 |
| Users | 2 | 5 | unlimited | 10 or more, no upper limit |
| Locations and phone numbers included | 1 | 1 | 3 | 5 (up to 10) |
| Extra phone number | $15/month (up to 2) | $15/month (up to 5) | $15/month (up to 10) | $15/month |
| Extra location | not available | $39/month (up to 2) | $39/month (no limit) | $20/month each after 5, up to 10 |
| Extra user | $15/month (up to 3) | $15/month (up to 10) | included | included |
| AI voices | 2 | 6 | 12 | 12 plus a custom brand voice |
| Calls at the same time | 2 | 5 | 10 | 20, or the number a Zella Voice owner sets for the business (D-105) |
| Longest call | 10 minutes | 10 minutes | 10 minutes | 10 minutes |
| AI talk-back (calls back missed callers and leads) | no | no | yes, uses plan minutes (off until counsel approves the consent wording, L1) | yes |
| Automations | 10 standard | 12 (adds lead nurture, recall and win-back) | 15 (adds up to 5 custom workflows, multi-location rules, industry software sync) | all 15, plus up to 10 custom workflows |
| Automation runs per month | 1,000 | 2,500 | 6,000 | in the contract |
| CRM | built-in CRM and calendar, 1,000 contacts | adds pipeline, tasks, team approvals, reply drafts; 10,000 contacts | 50,000 contacts | 100,000 contacts, single sign-on on request |
| Custom fields | none | 20 | unlimited | unlimited |
| Knowledge size | 5,000 words | 20,000 words | 50,000 words | in the contract |
| Integrations | calendar | calendar plus 2 connectors | up to 5, including 1 custom integration, webhooks and API | up to 10 |
| Call recordings and transcripts | $19/month add-on | kept 30 days | kept 90 days | kept 1 year (recording stays off until counsel reviews it, P4) |
| Two way AI texting (D-313, price list v12) | $19/month add-on, at most 1 | $19/month add-on, at most 1 | included | decided per business in the Custom plan |
| Spam protection | basic | full | per location | per location |
| Reports | weekly summary | detailed | detailed, for each location | detailed and custom, for each location |
| Support | email, within 2 business days | chat and email, next business day | priority, within 4 business hours, named manager | priority within 2 business hours, named account manager, review every 3 months |
| Texts sent per day | 100 | 300 | 750 | in the contract |
| Default spend cap on extra usage (where it starts; the business owner raises or lowers it, no maximum, D-277) | $100/month | $300/month | $600/month | in the contract; no cap until the owner or a Zella Voice owner sets one |
| Minute packs | up to 2 a month (500 extra minutes) | no limit, and no limit on pack minutes (D-277, price list v12) | no limit, and no limit on pack minutes (D-277, price list v12) | in the contract |
| Overage | $0.40 a minute, $0.05 a text, $0.003 an email | same | same | $0.30 a minute |
| Rollover | minutes only: up to 20% of plan minutes for one month, monthly and yearly plans (P7). **Texts and emails never roll over** (owner, 4 Dec 2026) | same | same | same |

Calls at the same time are enforced from the plan by `zella_concurrent_call_limit` (owner decision PL3, 5 Dec 2026,
D-105; `sql/zella_calls_at_same_time.sql`, built, not applied): Core, Nova and Apex from this table, Custom from the
number a Zella Voice owner sets (`zella_admin_set_concurrent_calls`, audited; the business's audit row
says a reason was given, and the reason is in `concurrent_call_limit_reasons`, which only Zella Voice owners read), else 20. A business on any other tier
keeps today's rule until it has one of these plans: the business's own value, else the platform setting (10). Extra call lines are not counted yet.

**Setup fee covers:** owner ID check, the phone number (new or forwarding) and US texting registration, the industry
template, knowledge, the greeting in English and Spanish, the AI voice, business hours and fallback number, the plan's
automations in the business's own words, calendar and booking rules, contact import (500 / 5,000 / 25,000), spam
protection, test calls and rounds of changes (Core 2 calls and 1 round within 14 days; Nova 5 calls, 2 rounds within 30
days and a training call; Apex 3 rounds within 60 days, a 60-minute training call and a 30-day check-in). **Upgrades:**
the business pays the payment provider's prorated difference in plan fee only; no setup fee difference (owner, 13 Dec 2026, D-290; replaces the price list's p9 and p32 rule, "the difference in plan fee and the difference in setup fee").

**Custom minimums** (price list p20, confirmed by the owner 4 Dec 2026): at least 10 users, **and** 4 or more locations or 3,000 or more minutes a month, checked against the business's real size (never the allowances typed); every Custom request carries a written "Why Custom", and one below the minimum also needs a written reason before an approver sees it (built on `claude/plan-step-ui`, `sql/zella_plan_step_guard.sql`, not merged or applied); **Below the minimum at approval (owner, 4 Dec 2026, with D-79):** if a Custom request falls below the current minimum price on the price list in force by the time it is approved and carries no written reason, the approver may type the reason while approving; it is saved with the approver's name and the time and audited (`DB-13`). Without a reason the approval is refused (`CUSTOM_REASON_REQUIRED`). On `claude/plan-step-ui` (#227) the approval check on the price list in force is built; the approver typing the reason is to match there;
price agreed per business with no minimum (D-318, owner 20 Dec 2026: the old floor of $2,499 a month or a 60% gross margin is removed; the margin and loss warnings stay, `sql/zella_custom_no_minimum.sql`, built, not applied); more minutes are $260 per extra 1,000 a month.

**Spend cap (owner decision D-277, 9 Dec 2026, which replaces D-106 for the cap):** the plan's default spend cap is
where a business starts. The **business owner** (role owner only) raises or lowers it in Settings, Billing and
subscription, Spend cap, to any amount from $0, with **no maximum**; raising it shows "Charges above your plan are billed
up to this amount each month." and asks first. A Zella Voice owner can still set it for one business (two step sign in,
a reason, audited). Each change is audited with who, the old and the new value. Auto reload limits stay within it: a
lower cap brings auto reload limits above it down to it, and $0 turns auto reload off. There is no platform maximum (the
$100,000 on auto reload and the $1,000,000 on the pay as you go limit are gone). Built in `sql/zella_spend_cap_owner.sql`
(not applied); the pay as you go limit (REQ-BIL-32) is not yet checked against the cap.

**Minute packs on Nova and Apex (D-277):** no monthly limit on the number of packs or on the minutes they add; Core keeps
up to 2 packs and 500 pack minutes a month. Price list v12 (`sql/zella_pricing_v12.sql`, not applied) is v11 with only
this change.

**At a cap** (price list p22): alerts at 80% and 100%; then what happens follows the owner's chosen option (REQ-BIL-32: stop, auto-reload or pay as you
go, with one monthly spending limit); the price list's "the AI keeps answering and follow-up texts and emails pause" is
one outcome, not the rule; calls are never cut off silently; at about 9 minutes the AI wraps up and at 10 transfers or
takes a message; over three times the plan's minutes for two months in a row, the owner reviews the account, talks to
the business and suggests an upgrade; nothing changes automatically (REQ-BIL-25).

**Where the price list and later decisions differ (owner to confirm where marked):**

| Topic | Price list v11 | What the system follows now |
|---|---|---|
| Apex | $1,079, 2,000 minutes | $1,099, 1,750 minutes (P5, 2 Dec 2026) |
| Apex yearly | $10,790 | $10,990, 10 months of $1,099 (P5) |
| Rollover | yearly plans only, all usage (texts and emails too) | minutes only, monthly and yearly (P7); no rollover for texts or emails (owner, 4 Dec 2026) |
| Discounts | up to 10% without approval | every discount needs approval (owner, 4 Dec 2026) |
| Free trial | on request; 5 days, 50 minutes, 50 texts | on request, an approver decides who gets one (4 Dec 2026, D-79); 5 days with 20 minutes, 5 texts and 5 emails (owner, 4 Dec 2026, keeps D-41) |
| Refund window | 24 hours from payment; setup fee and unused packs follow the same 24 hours if no work started | 24 hours from payment, as the price list; the setup fee and unused packs too if onboarding work hasn't started; usage never refunded (owner, 4 Dec 2026; replaces 48 hours in REQ-BIL-39) |
| Failed payment | answering pauses after 10 days unpaid | everything stops immediately, the AI answering included, (owner, 4 Dec 2026; closes D-63; `BIL-6` changed); since 5 to 6 Dec 2026 it resumes by turning automatic payment back on (D-153) or through the Pay to resume checkout (D-217), not by paying the current period's invoice |
| Longest call | 10 minutes on every plan | 10 minutes, then a transfer or a message (owner, 4 Dec 2026; replaces 20 minutes) |
| Fair use review | three times the plan's minutes two months in a row | 3 times the plan minutes two months in a row: the owner reviews and talks to the business; nothing is cut off automatically (owner, 4 Dec 2026; closes D-45) |
| Automations | 10 standard, 2 premium, 3 advanced (15 in all) | screens show the price list's count: 10 standard automations on every plan (12 on Nova, 15 on Apex). The add-ons list's "9 Essentials" names a subset, not the screen count (owner, 4 Dec 2026) |
| Price hold | existing customers keep their plan price for 12 months; 30 days' notice of changes | as the price list for plans: existing customers keep their plan price for 12 months, then 30 days' notice. Add-ons: 30 days' notice at any time, no hold, the new price from the next month (owner, 4 Dec 2026, round 6; closes D-47) |
| Sales tax | "ask an accountant" (D-50) | the line "Plus applicable sales tax" under every total (owner, 4 Dec 2026); the tax itself is still D-50 |
| Phone number at sign-up | created instantly at sign-up | self sign-up: reserved at sign-up and bought only when a Zella Voice owner approves the sign-up (D-320, replacing the 4 Dec 2026 "bought at once" rule; REQ-LC-10, §10.21); extra numbers and number moves keep their approvals |
| Identity check | Persona, one ID, before service starts | the Zella Voice team reviews the uploads by hand first; an ID service such as Persona later, only with the owner's approval as a new sub-processor (`PRV-8`, `VEN-6`; owner, 4 Dec 2026, REQ-LC-21, REQ-ADM-02) |
| Cancellation | service deactivated promptly after the request, no refund for the rest of the period | service continues to the end of the paid period, no refund for the rest (owner, 4 Dec 2026; REQ-BIL-44; the price list's "promptly" is replaced) |
| Data after cancellation | kept after cancellation, erased within 30 days when the customer asks | deleted 30 days after cancelling, after an export offer (owner, 4 Dec 2026; REQ-BIL-49, `PRV-4`; the price list's "kept until asked" is replaced) |
| Lowest margin for a deal | no deal below 55% gross margin at full usage | lowest 55%, target 60%: below 55% needs the owner's approval; the screens aim for 60% (owner, 4 Dec 2026; REQ-BIL-55) |

### 17.1 What a plan controls

Each business's plan is picked by the Zella Voice team in Create Business (§18.6, step 11) or by the owner in self
sign-up (REQ-LC-03, owner 4 Dec 2026), within the policy below (§17.2–17.12). The system meters every dimension from day one.

| Plan dimension | Metered from | Checked at | When the limit is reached |
|---|---|---|---|
| AI voice minutes (inbound) | usage ledger, per finalised call | assistant assembly | warn at 80% and 100%; at 100% (and no auto-reload) new calls go to the business's fallback number (REQ-BIL-21); a live call is never cut |
| AI voice minutes (outbound) | usage ledger | outbound claim | attempts wait; owner notified |
| Missed-call callbacks per period | callbacks created | callback claim | staff task instead of an AI callback |
| Call attempts per follow-up sequence | attempts | attempt claim | sequence ends → staff task (within the platform ceiling, REQ-MSG-08) |
| Lead-call sequences per period | sequences started | sequence start | lead goes to staff |
| SMS segments and emails | messages sent | message claim | marketing and routine messages stopped; appointment confirmations and reminders continue within a 5% buffer (D-43) |
| Two-way AI messaging conversations | AI replies | AI reply | conversation goes to staff |
| AI knowledge drafts | drafts created | draft job | drafting pauses; receptionist unaffected |
| Team seats | active members | invitation | invitation refused with a clear reason, or an extra user added ($15/month, §17.3) |
| Phone numbers and locations | assigned numbers, locations | assignment | refused with a clear reason, or an extra location added ($39/month, §17.3) |
| Languages | decided, not built: not a plan limit (owner, D-251, 7 Dec 2026), the receptionist is to follow each customer's language, English or Spanish, both included for every business at no extra cost; today the applied plan language check still runs until D-253 | per call and per message | nothing is refused once D-253 is built |
| Premium voices, integrations | feature flags | setup | option not offered |

**Where the limits are checked (built, not applied: `sql/zella_plan_limits_closed.sql`, 1 Dec 2026).** Seats, phone
numbers and languages are read from the business's own saved plan whether or not a subscription exists; a shared plan
applies only through a subscription to a business without a plan of its own. A business with no saved plan has no
plan-based seat or number limit (`BIL-8`; `zella_plan_limit_state` reports `no_plan` with a null limit) and is held to
English and Spanish (E2). Whether to require a plan once plans are rolled out is the owner's decision. Languages are checked by which ones, not only how many. A number moved to another business
is counted there. Locations, contact limits, the spending limit and the other `BIL-8` quantities are not enforced yet
(`docs/admin/PLANS_BACKEND_MAP.md` §5).

**Languages after D-251 (owner, 7 Dec 2026).** Decided, not built: language is not to be a plan limit or a business setting;
it is to follow the customer (REQ-VOX-12). Until D-253 is built, the applied checks below still run. The language limit above, the plan step's `languages` field and the email when Zella Voice
changes a business's languages (M24) were built before D-251. **To retire (D-253, owner, 7 Dec 2026), in a follow-up pull
request.** Applied in production: `sql/zella_plan_languages.sql` (5 Nov 2026; the plan's `limits.languages` check, `docs/PRODUCTION_APPLY_2026-11-05.md`) and `sql/zella_admin_languages.sql` (in production's migration log, checked read only 28 Nov 2026; `sql/MANIFEST`), with `owner-provision-business` redeployed on 25 Nov 2026. Not applied: `sql/zella_plan_limits_closed.sql` (also reads the plan's languages), `sql/zella_plan_step_guard.sql` (the plan step's languages) and `sql/zella_email_must.sql` (M24). The plan step's languages field is in `web/src/PlanStep.jsx`; the web app is not hosted yet. Retiring the applied parts needs a new migration, never an edit of an applied file (`DB-7`), with a tested rollback, run on an isolated copy first, then the owner's approval and a backup before it is applied (`DB-5`, `NN-4`, `NN-10`), and the owner's approval to redeploy `owner-provision-business`. The files not yet applied are changed in the follow-up pull request before they are applied. Screen changes need an owner-approved mock-up first (D-227).

**Admin Plans and offers page reads (built, not applied: `sql/zella_admin_plans_page.sql`).** `zella_admin_plans_page`
and `zella_admin_offers_page` (`billing.view` and a two step sign in) give one page with exact totals, prices as stored in
integer minor units with currency, through the edge actions `plans_page` and `offers_page` (`docs/admin/PLANS_BACKEND.md`).

### 17.1a Plan page safeguards (Create Business step 11)

Ready plans (Core, Nova, Apex) take their values from the price list, so these checks matter mainly for **Custom**
plans, whose values are typed (owner, 4 Dec 2026, REQ-BIL-01). They protect against mistakes and loss-making deals. All
checks run in the database (`NN-6`); the page only displays their results.

**The plan step screen (owner-approved design v2 and owner decisions of 4 Dec 2026; `web/src/PlanStep.jsx`, `web/src/plan/`).**
This supersedes the hand typed form and the separate review screen for Core, Nova and Apex. The step reads one answer,
`zella_admin_plan_get` (`options`, `read_only_reason`, `can_set_trial`, `custom_request`, `sql/zella_plan_step_guard.sql`).
- **Core, Nova and Apex** are radio cards filled from `options`. There are no price inputs.
  - The save sends `tier`, `billing_interval`, `languages`, `trial_enabled`, and the `price_cents` and
    `setup_fee_cents` the card showed. The server fills in every limit.
  - If the price list changed while the page was open, the server refuses with `PRICE_LOCKED`. The step then shows
    "The price list changed" and reloads the list.
  - Saving one of these while a Custom request waits withdraws that request, so the step asks first. The save names
    the request it withdraws (`replace_pending_request`), and the server withdraws only that one. If another request
    is waiting (sent meanwhile by another admin), the server refuses with `PENDING_REQUEST_EXISTS` and its id, nothing
    is saved, and the step reads it and asks about that one (PR #227 review).
  - "2 months free" shows only when the yearly price is exactly ten months; otherwise it shows the real saving, or
    nothing.
- **Custom** is a form below the cards, sent as a request an approver approves (`zella_can_approve`; see the plan
  step rules below).
  - The minimum is checked against the business's real size, in a "How big is this business?" group (owner decision,
    4 Dec 2026). It is prefilled from `options.custom.business_actuals` and sent as `business_users`,
    `business_locations` and `business_minutes_per_month`.
  - Below the minimum, it needs a written reason (acknowledgement `custom_below_minimum`).
  - A request already waiting is replaced only after an alert dialog (`replace_pending_request`). The dialog names the
    request it withdraws. If the server answers that another request is waiting (`PENDING_REQUEST_EXISTS` with its
    id), the step reads it first and asks again about that one; "Replace and send" stays off until it does.
- **The summary** works out what the owner pays from the server's prices, in integer cents (setup fee plus the first
  month or year).
  - It shows "Due at signup". With a trial that is $0.00, then "First charge when the 5 day trial ends: $X". No date is
    shown, because the trial starts at signup.
  - "Plus sales tax where it applies" sits under every total.
  - The profit check shows only when `costs_visible` is true and the server's check carries an estimate ("Visible only
    to the two owners", D-72; Zella Voice has two owners, the owner and the partner); otherwise it is not shown at all, never "No revenue" or a 0. A
    target margin shows only when the server sends one.
- **Free trial:** off by default. The switch is editable only when `can_set_trial` is true.
- **While a save is on its way** the plan cards, trial, languages and Custom fields are locked, so what is saved is
  what is on screen. The primary action has a kind (`continue`, `save` or `send`), never matched by its words. A save
  answered after the admin left the step refreshes the plan but never moves the wizard. A plan read that finishes with
  no data is an error with Try again; Try again after a failed read shows loading, never the last prices as current.
- **The visit's draft:** the unsaved choices and Custom form are kept for the visit, so a refresh that starts the step
  again (a new plan version from an earlier save, a failed read and its Try again) shows them again. A save of the
  visit's own ends the draft. While the step's read is on its way again, saving and sending wait ("Waiting for the
  latest prices."); Continue does not. The prices on screen are then marked "Updating prices…" in words; after
  `PRICE_LOCKED` the banner says the plans still show the old list, and "now show the new list" only once the read is in.
- **Discount in the summary:** the saved discount comes off only the list price it was worked out on
  (`plan_fee.list_minor`); after a price list change it says "Worked out once the plan is saved".
- **Discounts:** every discount, Custom included, waits for approval, and the card says so.
- **No current price list:** "No price list is published yet. Tell the Zella Voice owner."
- **Read only:** each `read_only_reason` has its own banner.
- **Refusals:** every refusal is in words. `MFA_REQUIRED` opens a step up check and resends the same request with the
  same key. A lost answer says "We couldn't confirm the save. Reload to see what was saved."
- **Billing words (owner, 4 Dec 2026):**
  - Prices: "$499/month" and "$4,990/year" beside a price, "Renews at $499.00/month", "Setup fee (one time)".
  - Terms: "Due at signup", "Overage rate", "Monthly allowances", "Plus applicable sales tax".
  - Never "a month" or "once" beside a price.
  - Hyphens stay out of user text per docs/DESIGN_SYSTEM.md "Writing" ("add ons", "6 digit code").
- **Built on the shared pieces:** owner buttons, banners, Badge, Toggle, .bp-seg, .owner-table and the carousel dots.
  On phones the bottom bar bleeds by the host's gutter (`.owner-content`).
- **Under 640px:** the cards become a scroll snap track and the action moves to a pinned bottom bar.
- **Checks:** pure rules in `web/tests/planStep.test.mjs`; browser check `tests/browser/plan-step.cjs` (every state,
  1280 and 390).

```mermaid
flowchart LR
  in[Team enters price, setup fee,<br/>caps, languages, trial] --> m[Margin check<br/>estimated cost vs price]
  in --> l[Sensible-limit check]
  m --> w{Any warning?}
  l --> w
  w -- no --> rv[Review screen]
  w -- yes --> ack[Shown in red · must be<br/>acknowledged with a reason]
  ack --> rv
  rv --> ok{Confirm?}
  ok -- edit --> in
  ok -- confirm --> save[Plan saved as a new version ·<br/>audit log · invite can be sent]
```

| ID | Requirement |
|---|---|
| REQ-BIL-55 | **Profit warning.** As values are entered, the page shows the plan's **estimated monthly cost, revenue and margin**: included minutes × cost per minute, texts × cost per text part, emails × cost per email, plus phone numbers and texting registration per location, against the monthly price (a yearly price counts as one twelfth; the setup fee is shown separately). Cost and margin are shown only to the two owners (owner, 4 Dec 2026); other admins see the plan without them. Unit costs come from the platform's cost table (`voice_pricing` and equivalents), maintained by the Zella Voice owner. A plan that **would lose money** (margin below 0%) shows a red warning; a margin below the owner's **target margin** (a platform setting, 60% by default, the owner's email-pack target) shows a caution. **Owner, 4 Dec 2026:** the lowest margin is 55% and the target 60%; a plan below 55% needs the owner's approval, and the screens aim for 60%. The calculation is a database function, so the screen, the review step and the audit record all use the same numbers. |
| REQ-BIL-56 | **Sensible limits.** Values outside platform-set bounds show a warning: for example **more than 10,000 minutes** a month, or **a price of $0**. The bounds are platform settings the Zella Voice owner can change (starting with these two; further bounds such as texts, emails, users and locations are added the same way). A warning never silently blocks: the team can continue only by acknowledging it with a written reason. |
| REQ-BIL-57 | **Review screen before the invite.** Before the owner invite can be sent, the team sees one summary: tier label, price and interval, setup fee, every cap, languages (to retire, D-253: language follows the customer, D-251), trial on or off, the estimated margin, and every acknowledged warning with its reason. Confirming saves the plan as a new `business_plans` version and writes an **audit record** with who confirmed it, when, the values and the acknowledged warnings. Any later change to a business's plan goes through the same review and audit. |

**Plan step rules (owner, 4 Dec 2026; `sql/zella_plan_step_guard.sql`, built, not applied).** Core, Nova and Apex take their price, setup fee and limits only from the price list: the read `zella_admin_plan_get` lists them, priced by the same evaluator the save uses, and a typed value that differs is refused (`PRICE_LOCKED`). **Who approves.** One server rule, `zella_can_approve`, decides who approves Custom prices, plan-fee discounts and turns a trial on: a Zella Voice owner, or an active admin the owner granted `approvals.decide` (a delegated approver; owner decision, 4 Dec 2026). Screens say "an approver (a Zella Voice owner or an admin the owners chose)", or "an approver" where space is tight; cost screens say "the two owners" (owner, 4 Dec 2026: Zella Voice has two owners). Nobody approves their own request (`SECOND_PERSON_REQUIRED`). The partner approves only once `sql/zella_platform_approvers.sql` is applied and `zella_can_approve` asks it (built, not applied); until then the partner needs the `approvals.decide` grant like any other admin. The read's `can_set_trial` is `zella_can_approve` together with `billing.manage`, so a delegated approver gets the trial switch (tests `tests/plan_step_guard/run.sh`, sections 7 and 10). **Who sees costs.** Cost, margin and the profit warnings are a separate, narrower rule: only the Zella Voice owner and the partner see them (`costs_visible`, one rule `zella_can_see_costs`; D-72, owner, 4 Dec 2026), never a delegated approver, who approves without them. The partner is read from `zella_platform_approver_kind` once `sql/zella_platform_approvers.sql` is applied; until then only the Zella Voice owner sees costs (fails closed). Custom is a request an approver approves; it has no effect until then. Custom below the minimum, read as **10 or more users AND (4 or more locations OR 3,000 or more minutes a month)** (price list v11; confirmed by the owner, 4 Dec 2026), is allowed only with a written reason, which the approver sees (`CUSTOM_REASON_REQUIRED` without one). Approval checks the minimum again on the price list in force: a request that is below it now (the minimum was raised after it was made) needs a written reason. The requester's reason counts; without one, the approver writes it while approving (owner, 4 Dec 2026, option A; the fourth argument of `zella_admin_custom_plan_decide`, 5 to 500 characters), and the approvals screen shows that required field only after the server refused with `CUSTOM_REASON_REQUIRED`. The approver's reason is added to the request with who wrote it and when, never replacing the requester's, and is kept on the approved version and in the `billing.custom_plan_decided` audit record. It can still be declined without one. **The minimum is the business's real size, not the allowances typed** (owner, 4 Dec 2026): a Custom request states the business's users, locations and expected minutes a month (required); users and locations count as the greater of the stated figure and what the business has today (active members, active locations), and the approver sees both. **A Custom plan can have a plan-fee discount**, approved like every discount. No plan includes a trial; only an approver turns one on (`TRIAL_OWNER_ONLY` for anyone else). Every plan-fee discount waits for an approver. A business paying through Stripe changes plan only through Stripe (`STRIPE_PLAN_MANAGED`, also when a Custom request is approved). While a Stripe Checkout for the business is in flight (`billing_checkouts` preparing, open, expiring, or completed: Stripe took the payment and our first `invoice.paid` is not processed yet), no local plan version is saved and no Custom price is approved (`CHECKOUT_IN_PROGRESS`; one rule, `zella_billing_checkout_in_flight`; the read's `read_only_reason` is `checkout_in_progress`), so Stripe never bills a plan that is no longer the one in force. The business row lock serializes this with a checkout start; an expired, failed or paid checkout doesn't hold the plan. Spanish has no price. **Review of #227 (CodeRabbit 6201866631):** approval checks the minimum on the business's size today, never the snapshot kept with the request; a Core, Nova or Apex save names the price list version shown (`catalog_version`) and is refused `PRICE_LOCKED` when another is current, so a list that changed only allowances is never saved unseen; the read's `options` carry each tier's published limits (calls at the same time, CRM contacts and the comparison's rows; "unlimited" when uncapped, absent when not set); a retried or unchanged discount answer names its approval, so one waiting is never shown as saved; a below-minimum reason over 500 characters is refused, never cut short. Other refusals the step handles: `NOT_ALLOWED`, `TIER_RETIRED`, `INVALID_PLAN`, `BELOW_FROM_PRICE`, `WARNING_NOT_ACKNOWLEDGED`, `PENDING_REQUEST_EXISTS`, `IDEMPOTENCY_CONFLICT`, `BAD_IDEMPOTENCY_KEY`.

### 17.1b Changing plan: only the owner, in the CRM or by phone (owner decisions, 13 Dec 2026, D-290; built, switched off)

Who and where: only the business's active owner changes the plan (the database refuses everyone else, `NOT_ALLOWED`).
In the web CRM (Settings, Billing, Plan changes) for owners who have the web CRM; app-only owners (Core, REQ-MOB-01a; Nova has the web CRM since D-278)
use the phone path until the mobile app has the same screen. Core, Nova and Apex come from the current price list;
Custom is quoted and never offered (`CUSTOM_IS_QUOTED`). Every price and amount is the database's (`BIZ-7`, `BIL-1`).

```mermaid
flowchart LR
  o([Owner: Settings, Plan]) --> s[zella_owner_plan_change_start]
  c([Owner calls Zella Voice]) --> v[Admin: name on file +<br/>6-digit code to the owner's<br/>email or phone on file<br/>10 min, 3 tries]
  v --> ps[zella_admin_phone_plan_change_start<br/>audited with the admin's name]
  s & ps --> b[zella_plan_change_begin<br/>payments off: dry run]
  b -- bigger plan --> pv[Stripe's own preview<br/>15 minutes]
  pv --> pay[Owner: Pay $X, saved card<br/>pending_if_incomplete]
  pay -- invoice.paid --> w[(plan version written now<br/>extra allowance)]
  b -- smaller plan --> sch[Stripe schedule] --> w2[(plan version from<br/>the period end)]
  w & w2 --> t[Billing timeline entry +<br/>alert to the Zella Voice team]
```

| Part | What it is |
|---|---|
| `billing_plan_changes` (more columns) | `to_tier`, `to_interval`, `to_values` (the price list's values), `catalog_version`, `to_price_cents`, `to_stripe_price` (the change's own Stripe Price), `origin` (owner, phone, admin), `restore_plan_id`, `verification_id`, `link_sent_at`, `link_sent_by`, `links_sent`; `to_plan_id` is empty until the version is written |
| `plan_change_verifications` | one row per code: business, owner, admin, channel, masked destination, sha256 of the code (never the code), 10 minute expiry, tries (3), status; RLS on, server only |
| Plan versions | written only when they take effect (`zella_plan_change_write_version`): an upgrade inside the paid-invoice grant at the proration time; a downgrade from the period end once Stripe has the schedule. `zella_billing_plan_current` never returns a version that starts later. A downgrade cancelled before the period end restores the old plan (`zella_plan_change_restore`) |
| Limits after a paid upgrade | `zella_plan_limits` takes seats, phone numbers and locations from the version a paid upgrade wrote in the current period, at once (owner, 13 Dec 2026, D-290; `sql/zella_plan_limits_upgrade_now.sql`); minutes, texts and emails get the prorated extra as allowance; downgrades keep their period-end timing |
| Shared rules (ARC-7) | `zella_plan_change_subscription_ok` (an active Stripe subscription: the start refuses without one, and both reads return `subscription_active` and `change_available`, so no screen offers a start that only fails); `zella_plan_change_link_refusal` (the link's send refuses with its code, and "Send link again" is offered only when it has none) |
| Owner functions | `zella_owner_plan_options`, `zella_owner_plan_change_start`, `zella_owner_plan_change_pay` (the amount the owner saw), `zella_owner_plan_change_refresh`, `zella_owner_plan_change_cancel` (only before paying) |
| Phone functions | `zella_admin_plan_change_caller`, `zella_admin_plan_change_code_send`, `zella_admin_plan_change_code_check`, `zella_admin_phone_plan_change_start`, `zella_admin_plan_change_send_link`, `zella_admin_plan_change_waiting`, `zella_admin_phone_plan_change_cancel` (`billing.manage`, two step sign in) |
| Messages | email codes V1 (the code), V2 (stopped after 3 wrong tries), V3 (the link to the owner's own page) through the platform email outbox (dry run while `email_live` is off); texts only to an owner whose "texts from Zella Voice" choice (`business_members.sms_alerts`, on by default since 28 Oct 2026) is on, through the staff text path (`sms_live`) |
| The code is never readable | stored hashed; the email and text words are masked once sent, used, locked or expired; code emails are hidden from business members' reads (restrictive row rule) and masked in `zella_admin_platform_email_detail`; the stored text is masked as it is written |
| Switches | `payments_live` (off: owner and phone changes are recorded dry runs), `email_live`, `sms_live`; nothing new |
| Alerts | `plan_changed` (info: a change was paid or scheduled), `plan_change_restore_late` (a cancelled downgrade had already started) |
| Audit | `billing.plan_change_started`, `_dry_run`, `_paid`, `_scheduled`, `_cancelled`, `_code_sent`, `_owner_verified`, `_code_locked`, `_by_phone` ("Owner asked by phone, verified by text code", with the admin's name), `_link_sent`; `billing.plan_version_written`, `billing.plan_version_restored` |

### 17.2 Free trial

| ID | Requirement |
|---|---|
| REQ-BIL-11 | **Trial (owner, 4 Dec 2026):** 5 days with **20 AI minutes, 5 texts and 5 emails**. No plan includes a trial: only an approver with `billing.manage` turns one on (an approver is either of the two Zella Voice owners or an admin an owner chose, `approvals.decide`, never for their own request; owner, 4 Dec 2026, D-79; the built code recognises the partner only once `sql/zella_platform_approvers.sql` is applied, a gap, D-80), per business, on any plan (Core, Nova, Apex or Custom); it is off unless they turn it on, and the database refuses anyone else (`TRIAL_OWNER_ONLY`, built on `claude/plan-step-ui`, not merged or applied). Before 4 Dec 2026 the team switched it on in Create Business when a business asked. |
| REQ-BIL-12 | **Card required at the start, not charged until the trial ends.** The owner adds a card on the setup link; nothing is charged during the trial; when it ends the setup fee and the first payment are charged unless the owner cancelled (owner, 4 Dec 2026). The owner's invite link leads to: create password → see the plan, what is included and the amount that will be charged when the trial ends → add a payment method on the provider's hosted page (autopay mandate). The business can cancel at any time during the trial at no charge. **This applies only to a business an approver gave a trial; a self sign-up never starts a trial and pays the plan and setup fee at sign-up (D-79, D-324, §10.21).** |
| REQ-BIL-13 | Texts to customers start only after the business's texting registration (10DLC) is approved (§19). Until then texts go to the business owner only. Built, not applied: REQ-COM-ISO-06 (`texting_registrations`, `zella_text_sender`). |

### 17.3 Add-on packs and extras (price list v11 and add-ons v3, owner decisions 2 Dec 2026)

The plans (Core, Nova, Apex, Custom), their limits, every add-on and pack, overage and the 44 automations are platform
configuration in the database, catalog version `v11` (`sql/zella_pricing_v11.sql`, tables `pricing_*`; built, not
applied). Catalog rows are never edited: a price change is a new catalog version applied by the owner and audited
(`pricing.catalog_published`). The map, the read contract and what each limit enforces: `docs/admin/PRICING_BUILD.md`.

A business's add-ons (owner decision O7) are `business_addons` (`sql/zella_business_addons.sql`; built, not applied):
one row per add-on with its catalog version, quantity and status (chosen in setup, active, stopped), never a price. The
database enforces what the plan allows and how many, refuses extra locations (E8) and AI call-back as an add-on, keeps
usage packs one-off, starts add-ons at once and stops them at the end of the month, and stops paying for add-ons a new
plan includes. `zella_admin_addons_quote` prices them from the catalog with the discount on the plan fee only.
Extra users and extra numbers raise the enforced seat and number limits (`zella_plan_limits`); each extra number added
makes a number order request that another owner approves before anything is bought; packs chosen in setup are granted at
go live for 90 days; a downgrade stops add-ons the new plan doesn't offer at the period end. What the business should
know is kept in `business_addon_notices` (records only, nothing is sent). Owner decisions AD1 to AD4.
Contract and map: `docs/admin/ADDONS_BACKEND.md`.

| Pack | Prices (v11) |
|---|---|
| AI minutes | $30 = 100 min · $70 = 250 min · $130 = 500 min · $250 = 1,000 min |
| Texts | $18 = 500 · $34 = 1,000 · $80 = 2,500 · $150 = 5,000 |
| Emails | $10 = 10,000 · $22 = 25,000 · $40 = 50,000 |
| Automation runs | $35 = 1,000 (in the catalog; buying or granting it is not built) |
| Extra location | $39 per month (Nova up to 2, Apex no limit); Custom $20 each after 5, up to 10 |
| Extra user | $15 per month (Core up to 3, Nova up to 10; Apex and Custom include users without limit) |
| HIPAA add-on | priced per business (**open**, D-49); offered only once the agreements in §17.11 are in place |

Pack prices are one price on every plan (Custom: in the contract) and last 90 days. The catalog limits Core to 2 minute
packs a month; it is enforced when packs are chosen in setup, and the grant and purchase paths are being added (team
decision, 4 Dec 2026: enforced on every grant and purchase; `docs/admin/PRICING_BUILD.md`). Overage is stored in thousandths of a cent (minute 40 cents, Custom 30; text 5 cents; email 0.3 cents). A
business's plan-fee discount (0 to 100%, entered at creation, owner decision P3) is `business_plan_discounts` (with `business_plan_discount_receipts` keeping the key of a save that changed nothing, so
a retry never undoes a newer change); it never
applies to the setup fee, usage, packs or add-ons, and rounds to whole cents, half up. A pack lasts 90 days from
purchase and never rolls over (P9, D-42); only the plan's own minutes roll over (REQ-BIL-19).

**Add-ons (Add-ons price list v3, 1 Dec 2026; built as catalog rows, not applied).** Three kinds: automation add-ons,
service add-ons and usage packs. Rules: no setup fee on any add-on; one price on every plan; packs and most automations
start at once, everything else within 1 business day; billed with the plan, the first month prorated to the days left;
stop any time, running to the end of the month; the monthly spend cap has alerts at 80% and 100% (the add-ons price list said it covers add-ons
and usage; replaced). The spend cap counts only extra usage (packs bought automatically and overage), never the fixed monthly add-on
fees (owner, 4 Dec 2026; closes D-65).

**Owner decisions on add-ons (4 Dec 2026):**

- **Offered at launch: only add-ons that work today.** Every other add-on has its own sellable switch, off by default,
  which the owner turns on once it is proven (`ARC-8`, `NN-3`). At launch: extra users, extra numbers, the automation
  packs (once dispatch is tested), advanced spam protection, the daily owner summary and detailed reports. **Not sold
  until enforced (owner, 4 Dec 2026, later the same day):** extra call lines, extra synced calendars and extra CRM
  contacts stay hidden until the system really enforces their limits; each is switched on once it works. Their limits
  are built now, then they are sold (owner, 4 Dec 2026, round 1). Hidden until switched on: Facebook and Instagram leads, call intelligence,
  custom brand voice, toll-free number, online store connection, auto knowledge refresh, website and Google leads (until
  proven) and the inbound email assistant. Not built yet: the per-add-on sellable switch.
- **Call recordings on a plan without them (Core; owner, 4 Dec 2026, round 3, replaces "billing starts only when
  recording is switched on"):** the CRM shows "Not included in your plan" with an Add button. The business owner adds it,
  pays first, then it switches on and every call's recording and transcript is shown, the same pay-first flow as every
  add-on. Recording itself stays off until the legal review (`PRV-4`, `AI-21`), so this add-on is not sellable (hidden)
  until counsel and the owner approve recording.
- **Yearly plans:** add-ons are billed monthly and separately, on the same day of the month, at the monthly price; the 2
  months free applies to the plan only, never to add-ons.
- **Upgrade:** an add-on the new plan includes is credited at once for its unused part, on the same prorated upgrade
  charge, so nobody pays twice (replaces the add-ons price list's "stops from the next bill" and the built behaviour of
  stopping it at the period end, `docs/admin/ADDONS_BACKEND.md` §6).
- **Custom plans:** the add-ons step shows only add-ons with a stated Custom price (extra phone numbers $15 a month;
  extra locations $20 a month once locations are sold); everything else is priced in the Custom contract.
- **Adding add-ons later:** a live business adds add-ons itself from its CRM, owner role only (`TEN-9`). It pays first,
  and the add-on starts once the payment is confirmed; while payments are off nothing is charged and nothing starts
  (`NN-3`, `ARC-8`). This answers D-66.
- **Extra phone numbers picked in setup** (round 3) are added after go live, in Numbers; the first number comes with
  setup.
- **A failed add-on payment** (round 3): the add-on does not start and stays off until a payment succeeds; nothing is
  charged.
- **A failed renewal of an add-on already on** (round 4, closes D-74): that add-on pauses at once; only that add-on, the
  calls and the plan keep working; it switches back on when a payment succeeds.
- **A new add-on price** (rounds 4 and 6, closes D-47): it applies from the next month after 30 days' notice, at any
  time; add-ons have no 12-month price hold (plan prices keep theirs, REQ-BIL-35). Existing businesses are told 30 days before (the notice email goes only while its live switch
  is on, `ARC-8`, `NN-3`).

**Team decisions under the rules (4 Dec 2026, not commercial):**

- In setup, the add-ons' first month is prorated from go live and shown as an estimate; Stripe's preview is the
  authority for live charges (`NN-11`, `UX-1`).
- Extra numbers and locations have one source of truth, the per-business extra lines (`billing_extra_lines`, AA24;
  `ARC-7`).
- Billing history is never deleted by a cascade; only the audited purge removes it (`BIL-2`, `PRV-4`). `usage_records` and `money_ledger`
  refuse every change and delete in the database (`sql/zella_ledgers_append_only.sql`, built, not applied), except the reconciliation
  mark and the usage records of a business that is itself deleted.
- Core's monthly minute-pack cap is enforced on every grant and purchase (`NN-6`).

- **Downgrade that loses a paid add-on** (closes D-64): a feature the lower plan sells as an add-on stops at the change,
  unless the business owner ticks "Keep as a paid add-on", which keeps it at the add-on price.
- **The add-ons step can be skipped** (closes D-67): "Continue without add-ons".
- **Nova single automations** (closes D-69): no cap; any automation Nova doesn't include can be added, as many as the
  business wants. Core keeps its allowance of 2 packs or 4 single automations.
- **Every industry, the same plans** (closes D-70): the plans and prices apply to all 28 industries alike, with no
  per-industry plan or price. A business's own industry pack comes with its plan; an "extra industry pack" is another
  industry's pack. Which automations make up each industry's own pack is industry configuration (`BIZ-4`, `BIZ-10`).
- **Profit view** (closes D-71 and D-72): it includes add-on costs. Costs and profit, everywhere, are shown only to the
  Zella Voice owner and the partner, never to delegated approvers (owner, 4 Dec 2026, round 6). The plan step on
  `claude/plan-step-ui` now follows it (commit 8efb34cd: `zella_can_see_costs`, owner and partner only), not merged or
  applied.
- **An admin adds an add-on to a live business:** when the business can't add it from its CRM, it contacts Zella Voice
  (email or any channel) and a Zella Voice admin adds it. That makes a bill on the business's Billing page, to be paid at
  once and valid for 48 hours; the business owner gets an email with the invoice and a Pay now button (only while the
  live email switch is on, `ARC-8`, `NN-3`). The add-on switches on only after the payment is confirmed (pay first, as in
  the CRM). Unpaid after 48 hours, the bill expires and nothing is switched on.
- **Still open:** D-68 (counsel), D-73 (bills: designer questions) and D-75 (backend questions) (§23.2). D-72 is
  decided; `claude/plan-step-ui` implements it (commit 8efb34cd, `zella_can_see_costs`), not merged or applied.

*Automation add-ons* (the 44 automations: 9 Essentials on every plan; Follow-up Plus, Win-back and recall, Membership and
package packs; 3 industry packs (Events, Restaurants and walk-ins, Education and tours) included when it is the business's
own industry; AI call-back on Apex and Custom only, never sold as an add-on):

| Add-on | Core | Nova | Apex |
|---|---|---|---|
| Follow-up Plus pack (6) | $19/month | included | included |
| Win-back and recall pack (7) | $29/month | included | included |
| Membership and package pack (6) | $19/month | included | included |
| Extra industry pack (5) | $19/month | $19/month | included |
| Single automation from a pack | $7/month | $7/month | included |
| Extra custom workflow | not available | not available | $49/month (5 included) |

Core can add up to 2 packs or up to 4 single automations; Nova has no cap on single automations (owner, 4 Dec 2026). Every automation can be switched on or off and its wording
changed in the dashboard.

*Service add-ons* (one monthly price, no setup fee; "included" means the plan has it):

| Service | Core | Nova | Apex |
|---|---|---|---|
| Call recordings and transcripts | $19/month | included, 30 days | included, 90 days |
| Longer recording storage (1 year) | not available | $15/month | $15/month |
| Call intelligence (lead score, reason, mood, topics) | $25/month | $25/month | included |
| Auto knowledge refresh (weekly website re-read) | $15/month | $15/month | included |
| Custom brand voice (with consent) | not available | $39/month | $39/month |
| Extra call line (one more call at the same time) | $25/month (up to 2) | $25/month (up to 5) | $25/month (up to 10) |
| Advanced spam protection | $9/month | included | included |
| Website and Google leads | $19/month | included | included |
| Facebook and Instagram leads | $39/month | $39/month | included |
| Inbound email assistant (up to 1,000 emails/month) | $39/month | $39/month | included |
| Online store connection | $29/month | $29/month | included |
| Extra phone number | $15/month (up to 2) | $15/month (up to 5) | $15/month (up to 10) |
| Toll-free number | $19/month | $19/month | $19/month |
| Keep the existing number | free | free | free |
| Extra location (own number, hours, greeting, staff) | not available | $39/month (up to 2) | $39/month (no limit) |
| Extra user | $15/month (up to 3) | $15/month (up to 10) | included |
| Extra synced calendar | $9/month (up to 3) | $9/month (up to 10) | included |
| Extra CRM contacts (10,000) | $25/month (up to 10,000 more) | $25/month (up to 40,000 more) | $25/month (up to 100,000 more) |
| Daily owner summary | $15/month | included | included |
| Detailed reports | $29/month | included | included |
| Extra connector | not available | $49/month | $49/month |
| Custom integration (two-way sync) | not available | not available | $149/month |

**Most popular** (shown first and marked in the screens): Follow-up Plus pack, Win-back and recall pack, call recordings
and transcripts, call intelligence, website and Google leads, Facebook and Instagram leads, extra phone number, extra user.
Add-on automations send from the plan's own texts and emails first, then rollover, then packs. On the Custom plan,
add-ons are priced inside the contract.

*Only by upgrading* (never sold as add-ons): pipeline stages, tasks, team roles and approvals, suggested reply drafts and
chat support (Nova); AI call-back to new leads, calls routed by location, reports for each location, webhooks and API access,
priority support with a named manager (Apex).

*Usage packs* (the pack table above; same price on every plan, each lasts 90 days, never rolls over; Core up to 2 minute packs a
month): add the automation runs pack, 1,000 runs for $35. Usage is counted in this order: rolled-over minutes, this
month's plan, packs (oldest first), then overage up to the spend cap. Auto top-up can buy a chosen pack at 100% and still
respects the spend cap.

*When to suggest a bigger plan (owner, 4 Dec 2026):* when a Core business's monthly add-ons pass $100, Nova is
suggested; past $200 on Nova, Apex is suggested (a suggestion only; nothing changes without the owner's action); 10 or more users can ask for Custom.

**Paying for a paid extra location or number (AA24; owner's payment notes, 2 Dec 2026; built, not applied,
`sql/zella_location_number_billing.sql`).** An extra location ($39 a month, $20 on Custom) and an extra number ($15 a
month; a location's own number is included, LO2) are their own lines ("Extra location", "Extra number") on the
business's existing Stripe subscription: one Stripe Price per business, kind and amount, created by key, and one
subscription item per Price with the quantity of active lines (`billing_extra_lines`, tenant owned). Prices come from
the price list (`pricing_addon_plans`), in integer cents. The flow copies the plan upgrade (§6.6 of
`docs/PAYMENTS_ARCHITECTURE.md`): an owner (either of the two owners) approves (AA1) → the line waits for payment (nothing is
created, counted against the allowance, ordered or put on the subscription) → Stripe's preview with one stored
proration time → the **business owner** confirms the exact amount in the business app (TEN-9) → the update with
`pending_if_incomplete` → only a paid invoice at the preview's total adds the line (a location is created then and goes
through its own go-live; its metered days start at go-live, LO5). A failed card or bank check changes nothing and says
why (`PAYMENT_FAILED`, `PAYMENT_NEEDS_ACTION`); the owner retries the same invoice or cancels it. A line not paid within
7 days (the owner's default) is cancelled `NOT_PAID`, its invoice voided and the owners emailed; a payment that still
arrives is alerted and never refunded automatically: a Zella Voice owner processes any refund from the admin
dashboard (D-190). The built `zella_extra_line_refund_late` still refunds it on its own and must change before payments go
live. Closing a location or releasing a number ends the line at the period
end (no mid-period refund); a paused location still bills (AA18). Later monthly bills follow the account's grace policy
(BIL-6), nothing separate. The owner's money rules of 3 Dec 2026 (R1 to R8; built, not applied,
`sql/zella_extra_line_money_rules.sql`, `sql/zella_extra_number_capacity.sql`; details in §6.6a of
`docs/PAYMENTS_ARCHITECTURE.md`): each payment attempt has its own key carried on Stripe's invoice and only the current
key is granted, never by Price alone; an invoice arriving for a cancelled line is voided at once; the confirm names the
quote seen (`QUOTE_CHANGED`); automatic payment off refuses before the quote (`AUTO_DEBIT_OFF`); a refused void ends
`cancelled` with `VOID_FAILED` and an admin alert; Stripe's paid time against `pay_by` decides a late payment; a release
during a scheduled downgrade also updates the schedule's next phase; a paid extra number raises the number limit. Payments off: a dry run (ARC-8). The admin side of `zella_admin_business_addons_set`
(claude/business-addons-backend) can still start an extra number without this approval and confirmation: see that
branch's merge note.

### 17.3a Discounts, offers and price list versions (owner decisions O1 to O6; built, not applied)

- **One plan-fee discount at a time (O1).** `zella_plan_effective_price(business)` is the only place that combines the
  list price, the setup discount in force and a running offer: a setup discount wins, offers are refused while one
  exists, and it counts toward one discount a year. Plan fee only; integer cents, half up. Nothing reaches a Stripe
  charge yet (`charged_by_stripe: false`); `docs/admin/OFFERS_BACKEND_MAP.md` §5 says what connecting it would take.
- **Approval of every discount (O2, changed by the owner on 4 Dec 2026).** O2 was approval above 10%; now every plan-fee
  discount, Custom included, waits for an approver (D-79: either of the two owners or an admin an owner chose, never their
  own request; the built code recognises the partner once `sql/zella_platform_approvers.sql` is applied). Built on `claude/plan-step-ui` (PR #227,
  `sql/zella_plan_step_guard.sql`: `approval_above_bp` becomes 0 and only 0 is accepted), not merged or applied; until it
  is, the built rule below still lets 10% or less apply at once. `discount_approvals` holds requests; an approver decides (`zella_admin_discount_decide`):
  a Zella Voice owner or an admin the owner granted `approvals.decide` (`platform_admin_grants`; each admin's status from
  the server-only `zella_admin_approver_status`), never the requester. A setup discount can't be approved after the
  business's first paid plan invoice (`DISCOUNT_LOCKED`). Requests expire (14 days by default) with a daily reminder record. The owner's rules
  are settings in `billing_discount_policy` (expiry, approval per offer, yearly offers, forever offers, a per-admin
  daily limit), changed only by the owner and audited.
  The edge's `admins_list` reads `zella_admin_approver_status` with the service key after its own `security.view` check
  (`owner-provision-business/approvers.ts`) and returns each admin's `approver`; when the read fails or isn't installed
  it fails closed: `approver` is left out and the screen shows it as unknown, never "not an approver".
- **Offer code guessing (SEC-12).** A business's previews (`zella_offer_check_code`, owners and admins) and claims with a
  code (`zella_offer_claim`, owners) share one limit: 10 rejected codes per business in a rolling hour, counted under a
  per-business lock by the server-only `zella_offer_code_attempt_allowed` (`sql/zella_offer_code_attempts.sql`, built, not
  applied). A claim's wrong code is recorded as `code_rejected`; claims without a code are not limited, and at the limit only a retry
  of a claim already made with the same code and key gets its first answer back.
- **Price list lock (O4) and costs (O3).** `zella_admin_plan_save` fills Core, Nova and Apex from the current catalog
  version and records `business_plans.catalog_version`; Custom is saved only by the owner, never below its "from"
  price. A save's request fingerprint (`request_hash`) lets a retry answer duplicate after a new price list is current. Costs and margins are returned only to the owner, after the discount. The owner decided on 4 Dec 2026 (D-72) that only the two owners see them, everywhere; `sql/zella_plan_step_guard.sql` on `claude/plan-step-ui` does so since commit 8efb34cd (`zella_can_see_costs`).
- **Price list versions (O5).** `pricing_catalog_versions.status` (draft, scheduled, published, superseded): the owner
  drafts, reviews, publishes (new businesses only, or everyone with a `price_change_notices` record after the 12 month hold and 30 days' notice;
  the hold applies to plan prices only: a new add-on price needs only 30 days' notice (owner, 4 Dec 2026, round 6, D-47; the built rule applies the hold to everything and must change for add-ons); records only, NN-3), schedules (the offers job publishes when due) and restores an earlier
  version as a new forward publish.
- **Claims and codes (O6).** A claim stays pending while payments are off (it lapses only after a plan invoice paid
  without it); one code can be turned off without ending its offer; offer edits are audited before and after.

**The business Billing tab's reads (mock-up MA5; `sql/zella_billing_tab_reads.sql`, built, not applied).** Every
total on the tab comes from the database in integer cents: the standing (paid up, payment failed, read only, paused,
canceled, or suspended by Zella Voice with its reason category and date: the payment stage only; an open dispute shows on its own, MA5; read only comes from `sql/zella_billing_read_only.sql` on claude/business-manage-backend when that
file is applied, before or after this one), days unpaid and when service pauses, the owed
total, the plan, its discount and whether Stripe's price matches, every line with its end date, the card (brand and last 4
only; no expiry is kept or returned, NN-9), the paid extras open and closed, the Payments list with owed and in dispute totals and each
invoice's documents, disputes with their respond-by date, a timeline that names the role that acted, never a person
(B4: the role recorded at the time when the audit row kept one, else the person's role now), packs, rollover and spend
above the plan. Every paged list (extras, payments, timeline) has a unique order (time, then source and row id), so pages
never repeat or skip a row. Stripe's next bill preview is a provider read through the billing-api action
`next_bill_preview`, cached 15 minutes, never asked while payments are off (ARC-8), and marked `lines_truncated` when
Stripe said more lines exist. A card reminder queues the existing "update your card" email as a billing email intent at
most once a day per business (audited as `billing.card_reminder_queued`); it reports "queued", never "sent" (NN-11),
and an intent the outbox held does not block a further one that day. Delivery tracking for the reminder is not built. Cost and margin per period are for the
owner and the partner only (O3).

### 17.4 How usage is counted

| ID | Requirement |
|---|---|
| REQ-BIL-14 | **Calls:** counted per call, rounded up to the next full minute. Calls under 15 seconds and calls flagged as spam are not counted. `zella_billing_charge_call` charges by this rule from the real seconds. Every screen, notice and total shows the minutes that were charged (`zella_call_minutes`, `sql/zella_usage_as_charged.sql`, built, not applied); the older setting `call_usage_policy` (to the second) is no longer read then. **Who can still be on the old allowance path:** `zella_call_allowance` reads the balance of every business with a saved plan. Only a business with an active subscription that points at an old shared plan row (`plans.limits.voice_minutes`) and has no saved plan counts from its records instead. Nobody does: production had no subscription and no such plan row on 23 Dec 2026, and both functions that make a subscription do so for a saved plan. That path counts by the same rule, and says "used up", which the call gate reads, no sooner than the real call time would. |
| REQ-BIL-15 | **Texts:** counted by message part, as carriers count them: GSM-7 text (the GSM character set, which includes common accented letters such as é, è, ñ and ü; ^ { } \\ [ ] ~ \| € take two places) is 160 characters in one part or 153 per part when longer; any other text (other accented or non-Latin letters, emoji) is UCS-2, 70 in one part or 67 per part, with most emoji taking two places. |
| REQ-BIL-16 | **Emails:** one per email sent, regardless of language. |
| REQ-BIL-16a | **Usage month without a subscription** (owner decision T5, 1 Dec 2026): the business's own calendar month in its time zone, from the first instant of its first day (a midnight that happens twice starts it at the first one; `zella_business_month`, `sql/zella_usage_month.sql`, not applied yet); with a subscription, its billing period. |
| REQ-BIL-17 | **Billing date:** without a trial, the day the business owner first signs in through the invite link (creates their password); with a trial (REQ-BIL-12), the day the trial ends, which is also the first charge. Later charges fall on the same day each month (or year); in a month without that day, on its last day. **Monthly plans** reset allowances on each billing date. **Yearly plans** are charged once a year, but allowances still **reset monthly** on the same day each month (D-46), with the same 20% rollover (REQ-BIL-19) and 5% buffer (REQ-BIL-22). |

### 17.5 Order of use, rollover and expiry

| ID | Requirement |
|---|---|
| REQ-BIL-18 | **Minutes are used in this order:** rolled-over minutes, then plan minutes, then pack minutes (oldest pack first). |
| REQ-BIL-19 | **Monthly refresh and rollover:** allowances refresh on every monthly billing date (REQ-BIL-17). Up to **20% of plan minutes** roll over for **one** billing period, then expire. Minutes only, monthly and yearly (owner decision P7, 2 Dec 2026: Core 40, Nova 120, Apex 350); after a downgrade, 20% of the lower plan's minutes (`sql/zella_rollover_minutes_cap.sql`); texts and emails never roll over. Packs never roll over: a pack lasts 90 days from purchase (owner decision P9, `sql/zella_pack_90_days.sql`), so the minutes carried in a month never pass the plan's cap. **Example:** a plan with 500 minutes a month; the business uses 380. On the next billing date the monthly price is charged, and once that payment succeeds the new month starts with **500 plan minutes + 100 rolled-over minutes** (20% of 500; the other 20 unused minutes expire). Rolled-over minutes are used first (REQ-BIL-18) and expire at the end of that month. |
| REQ-BIL-20 | **Replaced on 2 Dec 2026 by P9:** a pack lasts 90 days from purchase and never rolls over (REQ-BIL-19, `sql/zella_pack_90_days.sql`, built, not applied). Kept for history: **Packs follow the plan's rule** (D-42, owner, 13 Nov 2026): at each monthly refresh, up to **20% of each minutes pack's size** rolls over for **one** billing period, then expires; unused pack texts and pack emails expire at the refresh, like plan texts and emails. The billing page shows each pack's expiry date, and before a pack is bought it shows how many days are left in the period and how much of the pack could roll over (REQ-BIL-05). |

### 17.6 Alerts, limits and auto-reload

```mermaid
flowchart TD
  thr(["Owner chose auto reload (D-44): minutes left<br/>fall to the owner's threshold (REQ-BIL-23)"]) --> cap{"Within the monthly<br/>spending limit?"}
  cap -- yes --> pack["The chosen pack is bought,<br/>charged and receipted<br/>(only once payments are switched on)"]
  cap -- no --> fb
  m(["Owner chose stop or pay as you go (D-44):<br/>minutes reach 100%"]) --> ch{"Which?"}
  ch -- stop --> fb["New calls go to the fallback number"]
  fb --> fin["A call already in progress is never cut (BIL-5);<br/>its minutes after the stop are not charged"]
  ch -- "pay as you go" --> pg{"Within the monthly<br/>spending limit?"}
  pg -- yes --> pay["The AI keeps answering; each minute is billed<br/>at the business's rate at the end of the cycle"]
  pg -- no --> fb
```

| ID | Requirement |
|---|---|
| REQ-BIL-21 | **Alerts at 80% and 100%** of minutes, texts and emails, in the app and by email to the business owner. |
| REQ-BIL-22 | **At 100% of minutes** (and no auto-reload): a call in progress is never cut (`BIL-5`); new calls go to the business's **fallback number** (REQ-BIL-34). **Texts and emails at 100%** (D-43): marketing and routine messages (follow-ups, missed-call recovery, offers, win-backs) stop; **appointment confirmations and reminders** continue within a **buffer of 5%** of the plan's texts or emails (e.g. 50 texts on a 1,000-text plan). The buffer is not billed to the business (Zella Voice absorbs it), does not roll over and resets each month. At 105% every text or email stops until a pack is bought or the next month starts. **With no paid plan or trial** (owner decision, 29 Nov 2026) every text and email to customers stops, reminders included, with the reason `no_active_plan`; staff alerts still go. |
| REQ-BIL-23 | **Auto-reload** (optional, off by default): the business owner sets the **threshold** (e.g. 10 minutes left) and the **pack** bought when it is reached, plus a **monthly limit** at or below the business's monthly spend cap, which starts at the plan's default and which the business owner raises or lowers with no maximum (D-277, 9 Dec 2026; was: at or below the plan's monthly spending limit, owner 25 Nov 2026). A reload never exceeds the cap; each reload is charged when made, receipted and shown on the billing page. |

### 17.7 Fair use and plan suggestions

| ID | Requirement |
|---|---|
| REQ-BIL-24 | **A single call lasts at most 10 minutes** (owner, 4 Dec 2026, as the price list v11; replaces the 20 minutes of 12 Nov 2026). At about 9 minutes the AI tells the caller it needs to wrap up. Before the limit the AI transfers the caller to the business's transfer destination (set at Create Business) or ends the call politely. |
| REQ-BIL-25 | **Fair use (owner, 4 Dec 2026; closes D-45):** a business that uses more than **3 times** its plan minutes two months in a row is reviewed by the owner, who talks to it and suggests an upgrade. Nothing is cut off automatically. |
| REQ-BIL-26 | **Upgrade suggestion:** usage over 80% of minutes two months in a row, or packs bought two months in a row. **Downgrade offer:** usage under 40% three months in a row. Both are suggestions to the owner; nothing changes without their action. |
| REQ-BIL-27 | **Discounts:** every plan-fee discount, Custom included, needs the approval of an approver (either of the two Zella Voice owners or an admin an owner chose, `approvals.decide`, never for their own request; owner, 4 Dec 2026, D-79; the built code recognises the partner only once `sql/zella_platform_approvers.sql` is applied, a gap, D-80); replaces "approval above 10%". One at a time, and at most one per business per year. Offers and discounts are created, changed, approved and applied only by a Zella Voice owner (`BIL-1`); any billing admin can pause, end or archive one. The database refuses a second pending or confirmed redemption within 12 months (`one_per_year`). *Built, not applied: `sql/zella_offers_owner_only.sql`.* |

### 17.8 Billing rules

```mermaid
stateDiagram-v2
  state "Service on" as on
  state "Service stopped" as stopped
  state "Cancelling (to the end of the paid period)" as cancelling
  [*] --> on: plan paid
  on --> stopped: plan payment fails
  stopped --> on: automatic payment turned back on and the card charged for the current plan (D-153)
  stopped --> on: Pay to resume checkout paid (D-217)
  on --> cancelling: owner cancels
  cancelling --> Cancelled: end of the paid period
  note right of stopped
    The AI receptionist, automations, texts, emails
    and add-ons stop. Calls go to the fallback number
    (D-76). Paying to resume cancels the earlier failed
    charge (D-219). An uncollectible bill comes back
    through the same checkout (D-220).
  end note
```

As decided by the owner on 5 and 6 Dec 2026 (D-76, D-153, D-217, D-219, D-220; `docs/DECISIONS.md`). REQ-BIL-33 below still describes the earlier rule until the decision log (#723) and the payments architecture v2 (#689) update it. Payments are not live yet.

| ID | Requirement |
|---|---|
| REQ-BIL-28 | Paid **in advance**, monthly or yearly, in USD, by card or any method the provider supports, on the billing date. **Auto debit (owner, 14 Nov 2026):** on by default, so the saved card is charged on the billing date; the owner can switch it off (until 5 Dec 2026 the owner then paid each invoice with a Pay now link; replaced as follows). **Changed (owner, 5 to 6 Dec 2026, D-218):** with auto debit off there is no separate plan bill: from 7 days before renewal the billing page offers the prepaid checkout (plans and add-ons, running total) and the email links to it; paying before the renewal date keeps service running on the chosen plan. Either way the owner gets a renewal notice **3 days before every renewal** (yearly plans also 7 days before), even with auto debit on, and the urgent billing emails (payment failed, final notice, service paused) also go by text. The full list is `docs/BILLING_EMAILS.md`. **Changing it (owner, 20 Dec 2026, D-329):** off, or back on, only through a consent pop up the owner agrees to; the server rebuilds the words, checks their sha256 and records who, when, the direction and the words. **Add-ons that keep running (owner, 21 Dec 2026, D-331):** with automatic payment off they are paid in the prepaid renewal with the plan, switched on by default (one payment); switched off, each stops at the end of the period already paid for, once the renewal is paid. |
| REQ-BIL-29 | **Sign-up to payment** (both ways in REQ-LC-03). **Team-created business:** the plan is chosen by the team at Create Business → the owner has a password and two step sign in → identity verified → sees what they are getting → pays (or starts the trial an approver gave, REQ-BIL-12). **Self sign-up (D-324, D-321, D-79; §10.21):** account with Google, Apple or an emailed code, no password → the owner chooses the plan → review → pays the plan and setup fee, never a trial → identity verified after payment → a Zella Voice owner approves (D-320). **Pay before go live (owner, 16 Nov 2026)** applies only once Stripe is live; until then the go live gate (REQ-LC-14) doesn't wait for payment. |
| REQ-BIL-30 | **Upgrades** take effect as soon as they are paid: the owner pays the payment provider's own prorated difference for the rest of the period, and **no setup fee difference** (owner, 13 Dec 2026, D-290; replaces "plus the difference between the two setup fees", price list v11, owner 4 Dec 2026), and gets the extra allowance for the rest of the cycle; full new allowances start next cycle. **Seat, phone number and location limits rise to the new plan's at once when the upgrade is paid** (owner, 13 Dec 2026, D-290; `sql/zella_plan_limits_upgrade_now.sql`); downgrades keep their next-billing-date timing. *The credit for the unused part of an add-on the new plan includes (owner, 4 Dec 2026) is not in the provider's preview and is not built: open, see D-290.* The new plan version is written only when the upgrade is paid (D-290). *Until payments are built (step 4), every plan change, upgrade or downgrade, applies from the next billing date, so no extra allowance is given without the prorated charge.* **Downgrades** take effect on the next billing date; features and add-ons above the lower plan end then. **In the renewal checkout (owner, 20 Dec 2026, D-330):** an upgrade renewing early starts at once with a new period (the due date moves), the unused whole days of the old plan credited against the new price; a downgrade starts at the renewal date (D-160). |
| REQ-BIL-31 | **No pause.** A business that stops using Zella Voice cancels and can return later (D-25). |
| REQ-BIL-32 | **Packs** are charged at purchase. **At 100% of minutes the owner chooses one** (D-44): **stop** (new calls go to the fallback number), **auto-reload** a pack (REQ-BIL-23), or **pay as you go** (the AI keeps answering and each extra minute is billed at the business's own per-minute rate, set on the plan page in Create Business; offered only when that rate is set). One monthly spending limit applies to whichever is chosen: the owner sets it, with no maximum (D-277, 9 Dec 2026; was: at or below the plan's limit, which Zella Voice admins set at Create Business, owner 25 Nov 2026). Pay-as-you-go minutes are billed at the end of the cycle. Minutes from a call already in progress when calls stop are not charged. |
| REQ-BIL-33 | **Failed payment (owner, 4 Dec 2026; closes D-63; `BIL-6`):** when a business's plan payment fails, **everything stops immediately**, the AI receptionist answering calls included, as well as automations, texts and emails to customers and add-ons. This replaces the 5 days overdue of 12 Nov 2026 and the price list's 10 days. Stripe still retries the payment (days 2, 3 and 4, `docs/PAYMENTS_ARCHITECTURE.md` §6.3) with an email and an in-app notice each time, (until 5 Dec 2026 service resumed when the current period's invoice was paid; replaced as follows). Data is never deleted for non-payment inside the export window (REQ-BIL-49). **Changed (owner, 5 to 6 Dec 2026):** calls go to the fallback number while stopped (D-76); there are two ways back: turning automatic payment back on, which charges the card for the current plan straight away (D-153; whether this also cancels the earlier failed charge and Stripe's remaining retries, or otherwise prevents a second charge, is unresolved (G-28, D-153 open)), or the Pay to resume checkout on the billing page (D-217), which cancels the earlier failed charge in the same step (D-219); a bill marked uncollectible comes back through the same checkout (D-220). `docs/DECISIONS.md` has each decision. **What callers hear while stopped (D-76, D-126; built in `sql/zella_payment_stop_calls.sql`, R12c), only while `payment_stop_live` is on (with it off, calls carry on unchanged and are only counted as a dry run):** the call forwards to the business's own fallback number (REQ-BIL-34); with no valid number it ends politely and Zella Voice gets one urgent alert a day. **Being built as R12 (#169 rebuild, D-123, D-125):** behind the live switch `payment_stop_live` (off; while off a dry run only); one database check, `zella_payment_stop(business)`: stopped while the plan subscription is `past_due` (at once), `paused_nonpayment`, or `grace_period` (the old daily `zella_apply_payment_policy` job's step after 7 days past due, still unpaid; reported with reason `past_due`); each stop and would-stop is recorded in `payment_stop_events` (R12a, `sql/zella_payment_stop.sql`, built, not applied). Members' writes to the 89 business data tables in `payment_stop_tables` are refused with `PAYMENT_REQUIRED` while on (D-124, D-132; opt-outs, consent, billing, notices, data requests, exports, cancellation and support stay open; the AI receptionist, webhooks, workers and admins are never refused) (R12b, `sql/zella_payment_stop_writes.sql`, built, not applied; it shares `payment_stop_tables` with #727, which made it in production, and its rollback removes only the rows it added, owner decision D-258). While `payment_stop_live` is on, calls are forwarded to the business's own fallback number whatever `usage_enforcement.calls` says (D-76); with it off they carry on unchanged (a dry run only); with no number the call ends politely and Zella Voice gets an urgent alert (D-126) (R12c, `sql/zella_payment_stop_calls.sql`, built, not applied; applied before `sql/zella_money_dates.sql`). While on, automations pause through the one message only check: `zella_message_only` also answers yes for a stopped business, so its texts and emails are refused (`message_only`), callbacks go to a person and follow-up calls are skipped, never dropped (AUT-4), each check counted; `zella_payment_stop_state(business)` lets its members see the pause (R12d, `sql/zella_payment_stop_automations.sql`). The Meta sender, approved review replies and Send again are stopped too (D-209 (d), `sql/zella_payment_stop_sends.sql`). Both rebuilt from #682 on production's state, 20 Dec 2026; built, not applied. While on, each active owner and admin is told once per stop (`zella_payment_stop_notify_due`, `payment_stop_notices`, the pg_cron job `zella_payment_stop_notify` created switched off) and the CRM shows the payment stop banner (Pay now for owners only, D-271; managers, staff and viewers without money words, TEN-9) and hides the write controls the database refuses (R12e, `sql/zella_payment_stop_notice.sql`, rebuilt from #683 on production's state, 20 Dec 2026; built, not applied). With automatic payment off, a renewal not completed by the renewal date stops service too (reason `renewal_unpaid`, D-137 as changed by D-218; owner, 20 Dec 2026): the way back is the renewal checkout (D-217, D-218: from 7 days before renewal, the same plan or an upgrade, Custom included, add-ons, an emailed link), which moves `current_period_end` when completed; the banner and notice say the plan renewal wasn't paid (never a bill or a failed payment) and the owner's Renew plan opens `settings/billing/renew` (R12f, `sql/zella_payment_stop_renewal.sql`, rebuilt from #691; built, held: it refuses `CHECKOUT_MISSING` until the checkout's entry point exists). No pack purchase or auto reload while paused, whatever the reason (D-210, `sql/zella_payment_stop_packs.sql`; built, not applied). **The renewal checkout, server side, part 1** (`sql/zella_renewal_checkout.sql`, 20 Dec 2026; built, not applied): `zella_owner_renewal_checkout(business)` (owner only) says whether it is open (from 7 days before the period's end with automatic payment off, or while stopped; with an open plan invoice, that invoice's own Pay now is the way back, D-219) and offers Core, Nova and Apex at catalogue prices, monthly or yearly, never a Custom price, and a Custom business its own agreed plan (D-318); `zella_owner_renewal_checkout_start` prices the choice on the server, checks the agreement, and queues one PaymentIntent through the billing outbox; Stripe's `payment_intent.succeeded` sets the subscription's period to the one paid for (ending a stop at once) and queues the same amount as a customer balance credit, so Stripe's own renewal invoice for that period is settled from it and never charged twice. Another plan or interval starts at the renewal date (renewing early, through a Stripe subscription schedule) or at once while stopped (a downgrade included), its version written at payment in effect from the period paid for, and add-ons are charged and granted for the period paid for (D-326). **Part 2** (`sql/zella_renewal_checkout_part2.sql`, billing-api `renewal_checkout`, `renewal_checkout_start`, `renewal_checkout_status`): billing-api sends the PaymentIntent at once and hands the browser its client secret only after checking it against our record; the renewal link's pg_cron job is created switched off. The CRM screen is still to build. |
| REQ-BIL-34 | **Fallback number:** every business sets one at Create Business; calls go there whenever the AI is paused or unavailable. **Enforced by the database (D-126, D-131, 5 Dec 2026; `sql/zella_fallback_number_required.sql`, built, not applied):** sending the owner invitation (Finish setup and Resend, before the email; the wizard's draft during setup is allowed, D-228), any owner invitation on a live business, and going live are refused without a valid one, and a live business's number can be replaced but never cleared, nor its default receptionist switched to one without a number, nor its forwarding line or a Zella Voice number made the same as it, for every writer (each check under a per business lock, so concurrent writes can't both pass); checked on write only, with a read only list of live businesses missing one in `docs/admin/DEPLOY_ORDER.md`. A Zella Voice number of any business, in any state (suspended, canceled, frozen for deletion, or a paused number), is never saved as a fallback number on any business (D-273, 9 Dec 2026), nor as a location's own (`sql/zella_location_fallback_number.sql`, built, not applied). |
| REQ-BIL-35 | **Price changes (owner, 4 Dec 2026, round 6; closes D-47):** **plan prices** are held for **12 months** for existing customers (the price list's hold), then change after 30 days' written notice. **Add-on prices** have no hold: 30 days' notice at any time, the new price from the next month. Existing businesses are told 30 days before by the price change notice email, sent only while its live switch is on. Who counts as a founding customer is no longer a separate question: the hold is for every existing customer. |
| REQ-BIL-36 | **Taxes:** Zella Voice is a **Wyoming LLC** selling to US customers. The treatment (US state sales tax on software, where it applies; Stripe Tax can calculate and collect it) is **open** for an accountant's advice (D-50); no tax logic is built until then. Every total shown to a business carries the line "Plus applicable sales tax" (owner, 4 Dec 2026). |
| REQ-BIL-37 | **Disputes:** the customer contacts support first. A chargeback suspends the account until it is resolved. |

**No 5-day pause; true words about the stop (D-63, D-142, G-05, G-07; `sql/zella_billing_stop_words.sql`, built, not
applied).** `zella_billing_nonpayment_sweep` no longer pauses after `pause_after_days`; a past due subscription stays
past due and is stopped by the one check. The 30-day alert for a person stays. D5 is retired, and a D5 already queued is held, never sent: `zella_admin_platform_email_release` refuses a held D5 (`RETIRED_EMAIL`). The failed payment notice
and D1 and D2 say service is stopped only for an actual stop that is enforced, say calls are forwarded only when the
call gate's action is `forward`, and promise a card retry only when automatic payment is known to be on (D1, D3). The
final notice D4 and its SMS go out only with automatic payment on (owner decision D-197); off or unknown, a D4 is held
and nothing is sent.

**One rule stops service for a Stripe-billed plan (G-02, G-24; `sql/zella_check_renewals_stripe.sql`, built, not
applied).** The old daily `zella_check_renewals` no longer touches Stripe subscriptions: it neither marks them
`renewal_due` 3 days ahead (which could skip the B1 renewal notice) nor past due 2 days after the period (a second rule
beside Stripe's events and the one payment stop check, `ARC-7`, `NN-6`). Other subscriptions keep both steps. Rows
already changed stay: a Stripe subscription the old job already moved to `renewal_due` stays so until Stripe's next event for it (the paid renewal sets it `active`), so B1 can be skipped once for it; this file doesn't rewrite those rows (`DB-5`). The deploy step counts them first.

### 17.9 Refunds and cancellation

| ID | Requirement |
|---|---|
| REQ-BIL-38 | **Refund window: 24 hours** (owner, 4 Dec 2026; replaces the 30-day money-back guarantee of 12 Nov 2026): the plan fee is refunded in full if asked for within 24 hours of the payment. Usage (calls, texts, emails) is never refunded. No refunds after 24 hours. The built refund code still follows the 30 days and must change before payments go live (`sql/zella_stripe_refunds.sql`, `docs/PAYMENTS_ARCHITECTURE.md` §6.7). |
| REQ-BIL-39 | **Setup fee:** refundable in full within **24 hours** of payment and only if onboarding work hasn't started (owner, 4 Dec 2026; was 48 hours); non-refundable once the Zella Voice team has started creating the business. The plan fee follows the same 24 hours; usage already used is never refunded. |
| REQ-BIL-40 | **Packs and overage:** used or part used packs and overage are not refundable. An unused pack is refundable within **24 hours** of purchase if no work has started (owner, 4 Dec 2026; was 14 days). |
| REQ-BIL-41 | ~~**One guarantee per business.**~~ **Replaced on 4 Dec 2026:** there is no money-back guarantee any more, only the 24-hour window (REQ-BIL-38). |
| REQ-BIL-42 | **After 24 hours** (owner, 4 Dec 2026; was 30 days, and 7 days for an annual renewal): no refunds for the current period and no partial refunds for unused days, monthly or yearly. Plans cancelled later are not refunded, except after prolonged service failures, where a prorated refund is at the Zella Voice owner's discretion. |
| REQ-BIL-43 | **Errors:** duplicate or wrong charges are refunded in full after checking, within 5–10 business days, to the original payment method. **Outages** are handled with service credits (REQ-BIL-46), not refunds. |
| REQ-BIL-44 | **Cancel** on the Billing & Subscription page (or Settings). It takes effect at the end of the current billing period; access continues until then. No cancellation fee and no contract. |
| REQ-BIL-45 | **Request a refund** on the Billing & Subscription page. The button is active only when the business is eligible under REQ-BIL-38–43; otherwise it is greyed out, and pressing it shows why. **Eligibility is decided by the server**, not the page (`SEC-5`); a refund is a sensitive action (second confirmation, audit, `SEC-18`) and is paid out only through the provider after the owner's approval. |

### 17.10 Support, service credits and data

| ID | Requirement |
|---|---|
| REQ-BIL-46 | **Service credit:** if AI answering is down for more than 4 hours in a day because of Zella Voice or one of its providers, the business gets one day free (monthly fee ÷ 30) per affected day, on request within 30 days. Credits apply to the next invoices, have no cash value, and are capped at one month's fee. |
| REQ-BIL-47 | **Support follows the plan** (price list v11, adopted 4 Dec 2026): Core email, reply within 2 business days; Nova chat and email, next business day; Apex priority within 4 business hours with a named manager; Custom priority within 2 business hours with a named account manager. Every business gets guided onboarding. **Uptime:** no formal uptime guarantee at launch; service credits are the remedy. |
| REQ-BIL-48 | **Recordings and transcripts** are chosen per business at Create Business; they stay off until the recording rules are legally reviewed (D-27, REQ-VOX-09). |
| REQ-BIL-49 | **Data:** CRM data and summaries are kept while the account is active. Owners can export contacts and call history as CSV at any time. After cancellation data stays available for export for 30 days, then it is deleted; backups are cleared within 90 days (§20). |
| REQ-BIL-50 | **Phone numbers:** businesses can port numbers in or out at no charge (porting takes days to weeks, depending on the carrier). Zella Voice numbers are released 30 days after cancellation unless ported out. |

### 17.11 Acceptable use and agreements

| ID | Requirement |
|---|---|
| REQ-BIL-51 | **AI disclosure at the start of every call:** the receptionist says it is an AI receptionist for the business, using the name the business chose. A recording notice and consent question are added only when recording is on (REQ-BIL-48). Consent for confirmation texts is asked during the call before any are sent (`COM` rules). |
| REQ-BIL-52 | **Emergencies:** Zella Voice is not an emergency service. The AI tells callers in an emergency to call 911, and urgent calls can be routed to staff. |
| REQ-BIL-53 | **Prohibited use:** illegal activity, impersonation or deception, harassment, fraud and spam. Zella Voice can suspend an account that breaks these rules. Businesses are responsible for lawful use of their call data and for having consent to contact people. |
| REQ-BIL-54 | **Industry agreements:** the Zella Voice owner personally sends each business its industry agreement by email (not from the admin dashboard). For healthcare, the HIPAA add-on is offered only after business associate agreements are in place with every vendor that would handle the data (Vapi, Supabase, Telnyx, n8n, Anthropic, the email and payment providers), reviewed by counsel (D-49). No compliance is claimed by this document. |

### 17.12 Owner checks before charging real money

Before the first real charge: the Stripe account of the Wyoming LLC verified, with a US bank account for payouts (D-51); tax
advice (D-50); terms of service, refund policy and privacy policy reviewed by counsel (§39); the owner's explicit
approval to switch payments on.

---

# Part D: Applications

## 18. Web application

### 18.1 Surfaces and routing

```mermaid
flowchart LR
  pub["zellavoice.com:<br/>public website, no sign in"]
  crm["app.zellavoice.com/app:<br/>business CRM, session and membership"]
  adm["admin.zellavoice.com:<br/>platform admin, session, platform permission and MFA"]
  cust["Customer pages (reschedule, waitlist,<br/>unsubscribe, continue plan, status):<br/>signed token or none, no CRM or admin code"]
  crm --> api["RPCs for reads and writes;<br/>row security protected reads;<br/>no direct writes to server-only tables"]
  adm --> api
  cust --> api
  api --> db[("Postgres")]
```

| Surface | Host / path | Users | Auth |
|---|---|---|---|
| Public website | `zellavoice.com` | prospects | none |
| Business CRM | `app.zellavoice.com/app/*` | business members | session + business membership |
| Platform admin | `admin.zellavoice.com/*` | platform staff | session + platform permission + MFA |
| Customer pages | `/r/<token>` reschedule, `/w/<token>` waitlist, `/c/<token>` check-in (later phase), `/u/<token>` unsubscribe, `/continue-plan`, `/status` | customers, public | signed token / none |
| Auth pages | `/welcome` (email link landing with Continue), sign-in, reset | everyone | — |

- **REQ-WEB-01** Each surface is code-split; customer pages never load CRM or admin code.
  The admin's Tailwind and shadcn stylesheet (`web/src/styles/kit.css`, about 12.5 kB gzip) is its own file, fetched by
  `web/src/kitLoad.js` only when the admin dashboard, the CRM or a development page opens (`<KitStyles>` waits for
  it before drawing them, and the two apps' own sign-in pages start fetching it early); every customer link page and the
  status, legal and "Page not found" pages load only the shared stylesheet (`web/tests/kitCss.test.mjs` builds the app
  and checks it). The rest of the admin and CRM code is still in the main
  bundle: splitting it is later work.
- **REQ-WEB-02** URL-based routing with leave guards for unsaved changes.
- **REQ-WEB-03** All data through RPCs or RLS-protected reads; no direct writes to tables that only the server may
  change.
- **REQ-WEB-04** Every page has distinct loading, empty, error, stale, unauthorized and success states.
- **REQ-WEB-05** Accessibility at WCAG 2.2 AA; 360 px and 1280 px layouts; performance budget per the rulebook (UX-22).
- **REQ-WEB-06** Design tokens only; one component library; industry terminology everywhere.
  Since 13 Dec 2026 (D-281) the component library is shadcn/ui with the owner's shadcn UI Kit, mapped to the `--zella-*`
  tokens through `web/src/styles/shadcn-bridge.css`; see `docs/DESIGN_SYSTEM.md`, "shadcn and the owner's shadcn UI Kit".
  One look (D-283): the Zella Voice look (`web/src/styles/zella-theme.css`) is the only look of the admin dashboard and
  the CRM; the Classic and Glass looks and the theme choice were removed. Settings > Appearance keeps the sidebar choice
  (full list or slim dock: `data-zella-sidebar` on `<html>`, `web/src/styles/sidebar-dock.css`, saved per app on the
  person's account by `web/src/appearance.js`) and the notification sound. Sign-in and customer pages use the same
  Zella Voice palette (owner, 13 Dec 2026): one set of tokens on `:root` in `tokens.css` for every page.

### 18.2 Page specification format

Each page below lists: **job** (what the user needs to do), **data** (sources), **actions**, **roles**, **states**
(beyond the standard ones), **connected automations**, **provider dependencies**.

### 18.3 Business CRM pages

The pages below are the full catalogue. **Which pages a business sees, what they are called, and which fields,
statuses and booking controls they show all come from the business's effective industry configuration (§22).** For
example, a restaurant sees Tables and "guests" and "reservations"; a dental practice sees "patients" and recalls; an
e-commerce shop has no Calendar. Pages are built once and filled from configuration; record pages are generated from
record type definitions (REQ-IND-07).

| ID | Page | Job | Data | Actions | Roles | Notes / connected automations |
|---|---|---|---|---|---|---|
| REQ-CRM-01 | **Home** (Today until 22 Dec 2026, §18.4b) | What needs me now | needs-a-person calls, due callbacks, leads waiting, today's bookings, check-ins, failed sends, alerts | open, call, assign, mark | all (viewer read) | A2, A5, A15, A16 |
| REQ-CRM-02 | **Calls** | Review every call | who needs a person or a call back first (To do), then every call by day, missed calls with why, and spam; one call beside the list: classification (§12.1), handler, outcome, transfer, duration, summary, steps; recording and transcript together if permitted | set outcome, call back, create callback, open customer, mark as spam or not spam (owner, Admin, manager) | all; transcripts manager+ (industry rules) | A1, A23 |
| REQ-CRM-03 | **Outgoing calls** | See every attempt | attempts with attempt + conversation outcome, next action | retry now, pause, stop, listen/summary | staff+ | A5, A2 |
| REQ-CRM-04 | **Callbacks** (missed calls, lead calls, needs a person; inside Calls, To do, D-367) | Work the follow-up queue | callback/sequence status, attempts, due time, assignee | call now (staff), schedule, assign, pause, resume, close with outcome | staff+ | A2, A5, A15, A16 |
| REQ-CRM-05 | **Leads** | Convert enquiries | leads by status, source, owner, age; speed-to-lead | add, import, assign, start/stop sequence, convert, mark lost | staff+ | A4, A5, A6 |
| REQ-CRM-06 | **Inbox** | Reply to customers | conversations (SMS, email), unread, assigned | reply, assign, close, mark spam | staff+ | MSG-20–22 |
| REQ-CRM-07 | **Customers** | Know each person | profile, contact details, consent and suppressions, **unified timeline** (§18.4), records, appointments | edit, merge duplicates, export (owner), delete (owner) | staff+ (viewer read) | — |
| REQ-CRM-08 | **Calendar** | Manage bookings | appointments, holds, blocks, external busy times | book, move, cancel, block time | staff+ | A7–A9 |
| REQ-CRM-09 | **Check-ins** | Run arrivals | today's appointments with arrival state | arrived, checked in, in service, completed, no-show, undo | staff+ | CHK-* |
| REQ-CRM-10 | **Waitlist** | Fill gaps | entries, offers, expiries | add, remove, offer manually | staff+ | A14 |
| REQ-CRM-11 | **Industry records** | Industry objects | records by type, status, due dates, files, private fields (managers/assigned staff) | create, update status, attach files | staff+ | A28 |
| REQ-CRM-12 | **Money** (if capability on) | Invoices and payments recorded (no cards) | charges, payments | raise (staff), record payment/refund (manager+) | staff+ | — |
| REQ-CRM-13 | **Tasks & follow-through** | Internal work | tasks, approvals, milestones, problems | complete, assign | staff+ | A28 |
| REQ-CRM-14 | **Suggested messages** | Approve drafts | drafts with reason | send, edit, discard | staff+ | A12, sensitive industries |
| REQ-CRM-15 | **Sending failed** | Fix failures | failed messages and calls with reason | retry (queued), fix contact, dismiss | owner/admin retry | §8.2 |
| REQ-CRM-16 | **Reports** | Understand performance | answered rate, missed, speed-to-lead, bookings, sources, AI resolution, costs vs plan | schedule reports | owner/admin/manager | A18 |
| REQ-CRM-17 | **AI receptionist** | Configure the voice | greeting, voice, rules, transfers, hours, escalation, test call; languages read only today, to retire (D-253): the receptionist is to follow each customer's language (D-251, REQ-VOX-12) | edit, publish version, test | owner/admin | REQ-VOX-* |
| REQ-CRM-18 | **Knowledge** | Teach the receptionist | items (draft/ready), gaps, suggestions, conflicts | add, approve, archive | owner/admin/manager | A19, A20 |
| REQ-CRM-19 | **Automations** | Control what happens automatically | every automation (A2–A28 that apply), its switch, settings and last outcomes | toggle, edit settings, pause all | owner/admin | — |
| REQ-CRM-20 | **Outreach settings** | Lead calls and missed-call follow-up | §13.3 and REQ-MC-09 settings | edit (owner/admin) | owner/admin | — |
| REQ-CRM-21 | **Lead sources** | Connect sources | forms, Google keys, Meta pages, imports | create keys, connect, test | owner/admin | A4 |
| REQ-CRM-22 | **Integrations** | Calendars, store, reviews | connection health | connect, reconnect, disconnect | owner/admin | A21 |
| REQ-CRM-23 | **Team** (the Staff page, D-383) | People and access | members, invites, roles, schedule, time off, on-call; who receives urgent texts (the owner decides, a member can't opt out; there is no notification preferences page, §28) | invite, change role, remove | owner/admin | — |
| REQ-CRM-24 | **Settings** | Business profile, hours, services, policies, templates, appearance | — | edit | owner/admin | — |
| REQ-CRM-25 | **Billing** (D-379, §18.4b) | Plan and usage; customer payments | plan, usage against limits, invoices, card, top ups; the business's own charges and payments | change plan, pay, buy a pack, card page, request to cancel; add a charge, record a payment | Plan and usage: owner. Customer payments: owner, admin, manager, staff | §17 |
| REQ-CRM-26 | **Support** | Get help | tickets | open, reply | owner/admin | — |
| REQ-CRM-27 | **Spam protection** | Handle abuse | incidents, allow/block lists | confirm, allow, block | owner/admin | A27 |
| REQ-CRM-28 | **Security log, data rights** | Oversight | sign-ins, privileged changes (ours shown as "Zella Voice", D-363), requests | export, respond | owner | A30 |

### 18.4 Unified customer timeline (REQ-CRM-30)

One chronological list per customer, scoped to one business. It shows:
- incoming calls (classification and summary);
- outgoing attempts (attempt and conversation outcome);
- missed calls;
- SMS and email in both directions (honest status);
- replies;
- callback requests and their status;
- appointments and their changes;
- check-ins;
- staff actions and notes;
- consent changes and opt-outs;
- automation outcomes, including **skipped with reason**;
- record events.

Each item links to its source, and the timeline is filterable by type.

### 18.4a CRM by industry (decided 22 Dec 2026, D-352 to D-355; the common base is built, §18.4b)

**Status:** decided by the owner on 22 Dec 2026 (D-352 to D-355; §18.4a.5), first written as a proposal (owner, 22 Dec 2026: "first write the architecture or PRD of
what each industry should have; then, where the shadcn UI Kit has a CRM for the industry, we use that same one"; and
"not only for three": every family the kit covers). The common base was approved and built on
22 Dec 2026 (§18.4b); the families' own pages wait for their mock-ups (`ARC-11`). The industry data below was
read from production on 22 Dec 2026, read only: `industries`, `industry_configurations.features.capabilities`,
`industry_modules`, `industry_crm_presets`.

#### 18.4a.1 The UI Kit has no industry sidebar (read this first)

The shadcn UI Kit's industry templates (CRM, Real Estate, Hotel, Hospital Management, Academy/School, Logistics, POS,
E-commerce, Sales, Project Management) all render inside **one shared demo sidebar** that lists the kit's own samples
(CRM, Sales, Real Estate, Hotel, POS App, Mail, Calendar, Kanban, Settings and so on). It is a showroom menu, not a
business menu (checked on the kit's live demo and its catalog, 22 Dec 2026).

So "use the kit's CRM and its sidebar options" means, precisely:
- **the pages and sections** of the kit template for that industry family become our pages for that family (for
  example the kit's Real Estate dashboard, listings, filtered listings and property detail);
- **our sidebar** for that family is built from those pages, inside the common structure of §18.4a.2;
- the kit's demo sidebar itself is never copied.

Every screen keeps the kit components in `web/src/components/ui` and the tokens in `web/src/styles/tokens.css`
(`docs/DESIGN_SYSTEM.md`).

#### 18.4a.2 The common sidebar (REQ-CRM-IND-01, D-352, D-353)

Today's sidebar has seven groups and about thirty items (§18.3). Decided (D-352): six groups in plain words, the same
for every industry, with the industry's own words and its template's pages inside them. Calls and texts stay separate
items (D-353):

| # | Group | Items | Comes from today |
|---|---|---|---|
| 1 | **Home** | Home (the family template's dashboard), with **Needs attention** as a combined view of calls and messages waiting | Today (renamed); Needs attention |
| 2 | **Customers** | **Calls** (to do, all calls, missed, spam, and voicemail once there are any; D-367); **Messages** (to do, all, suggested, failed and spam; D-369); the customer list in the industry's word, with Leads as a tab; Tasks (a day board, D-370) | Calls and messages split into two items (D-353); Leads and Customers merged; Tasks and follow ups with Follow through merged in |
| 3 | **Schedule** | Calendar, or the family's main view (§18.4a.4) | Calendar; Resources, Recurring visits, Check ins, Waitlist become its tabs |
| 4 | **[Industry work]**, named by the industry ("Jobs", "Listings", "Stays") | The industry's record types, on the family template's pages | Business operations (renamed per industry) and Customize records |
| 5 | **Siva and growth** (the receptionist's own name; Siva until the business chooses one, D-365) | Siva (voice, knowledge, call rules, transcripts); Automations; Reports (reports, reviews, lead sources) | AI receptionist, Knowledge base, Automations; Reports, Reviews, Lead sources |
| 6 | **Business** | Billing (the plan and usage for the owner, and customer payments; it was Money until D-379); Team (staff, scorecards, access, approvals); Settings (integrations, notifications, spam protection, security log) | Invoices and payments; Team and staff; Integrations, Notifications, Settings; Spam protection; Security log |

```mermaid
flowchart LR
  SB["CRM sidebar (every industry)"] --> H["1 Home"]
  SB --> C["2 Customers"]
  SB --> S["3 Schedule"]
  SB --> W["4 Industry work<br/>named per industry"]
  SB --> A["5 Siva and growth"]
  SB --> B["6 Business"]
  H --> H1["Needs attention<br/>calls and messages waiting"]
  C --> C0["Calls<br/>to do · all · missed · spam"]
  C --> C1["Messages<br/>texts · emails"]
  C --> C2["Customers word<br/>Leads tab"]
  C --> C3["Tasks"]
  S --> S1["Calendar or the family view<br/>Resources · Recurring · Check ins · Waitlist as tabs"]
  W --> W1["The industry's record types<br/>on the family template's pages"]
  A --> A1["Siva · Automations · Reports"]
  B --> B1["Money · Team · Settings"]
```

**REQ-CRM-IND-02 (unchanged gates).** Merging and renaming change only where an item sits. A page still shows only
when all three checks pass, decided by the database (`NN-6`, `zella_navigation.sql` and each page's own role checks):
the industry has the module (`industry_modules`), the business has it on (`business_modules` or an enabled record
type), and the person's role allows it (`business_members.role`); plus the capability gate (`zella_capabilities`:
scheduling, checkins, waitlist, dispatch, classes, orders, tables, money, access_vault). A tab inside a merged page
follows the same gate as the page it replaces. Hiding an item is presentation only, never the protection.

**REQ-CRM-IND-03 (plans).** Core has no web CRM (app only, D-77); Nova, Apex and Custom get it (D-278, the server's
`zella_web_crm`, D-307). Plan limits (users, locations) are unchanged. The answer is asked for again each time the
businesses are read. While the same person's sign in is checked again (a token refresh, coming back to the tab) the
workspace stays, so typed text is kept; a check that couldn't be made is tried again and never counts as passed; a
refusal, another person, a code needed, or access removed closes it at once (`mfaGate.js`, `lib/recheck.js`).

#### 18.4a.3 The 28 industries (REQ-CRM-IND-04)

Production on 22 Dec 2026: every industry has the same ten modules on (ai-appointments, ai-follow-up,
ai-receptionist, ai-sales, ai-support, automations, calendar, calls, email, sms), so industries differ only by
**capabilities** and **record types**. Key: S scheduling, C check ins, W waitlist, D dispatch, Cl classes, O orders,
T tables, M money, V access vault; optional in brackets. "Extra items" are today's gated items that are on by
default. Regulated industries (marked R) stay closed to self sign-up until their legal review; the team creates them
(`BIZ-8`, `BIZ-9`). The kit family is §18.4a.4.

| Industry | Kit family | Customer / booking word | Capabilities | Record types (today) | Extra items today | Home numbers (proposed) | Key pipeline (proposed) | Key automations (proposed) |
|---|---|---|---|---|---|---|---|---|
| Plumbing | Logistics | customer / job | S D M V | Jobs, Properties, Maintenance plans | Calendar, Dispatch | jobs today, unassigned, emergencies, quotes waiting, unpaid | new, scheduled, dispatched, on site, done, invoiced, paid | on the way with arrival window; job done and invoice; quote follow up; maintenance due; review ask |
| Electrical | Logistics | customer / job | S D M V | Jobs, Sites, Permits, Maintenance plans | Calendar, Dispatch | as plumbing | as plumbing | as plumbing, plus permit dates |
| HVAC | Logistics | customer / service call | S D M V | Equipment, Jobs, Service agreements, Properties | Calendar, Dispatch | as plumbing | as plumbing | as plumbing, plus service agreement due |
| Home services | Logistics | customer / visit | S D M V | Properties, Jobs, Service plans | Calendar, Dispatch | as plumbing | as plumbing | as plumbing |
| Pest control | Logistics | customer / visit | S D M V | Jobs, Service plans, Properties, Application records | Calendar, Dispatch | as plumbing | as plumbing | as plumbing, plus next treatment due |
| Landscaping and lawn care | Logistics | customer / visit | S D M V | Jobs, Maintenance plans, Properties | Calendar, Dispatch | as plumbing | as plumbing | as plumbing, plus weather reschedule |
| Cleaning services | Logistics | client / clean | S D M V | Properties, Cleaning visits, Cleaning plans | Calendar, Dispatch | cleans today, unassigned, quotes waiting, unpaid | as plumbing | cleaner on the way; clean done; plan renewal; review ask |
| Automotive | Logistics | customer / service slot | S C M (W D) | Vehicles, Repair orders, Loaner cars | Calendar, Check ins | cars in, waiting approval, ready for pickup, loaners out | booked, in bay, waiting approval, ready, picked up | estimate approval by text; ready for pickup; service due; review ask |
| Real estate | Real Estate | buyer / viewing | S M (C V) | Requirements, Properties, Viewings, Deals, Open houses, Seller leads | Calendar | new leads, viewings today, offers open, closings this month | lead, qualified, viewing, offer, under contract, closed | viewing confirmation and feedback ask; buyer match alert; open house follow up |
| Property management | Real Estate | tenant / viewing | S D M V (C) | Maintenance requests, Leases, Units, Vendors, Rental applications | Calendar, Dispatch | open maintenance requests, viewings today, applications, leases ending | request, assigned, scheduled, done | maintenance updates to tenants; viewing confirmation; lease renewal |
| Hospitality | Hotel | guest / stay | S C M (W T) | Stays, Guest requests, Group and event enquiries, Room types, Lost and found | Calendar, Check ins | arrivals today, departures, open requests, group enquiries | booked, checked in, checked out | pre arrival message; checkout thanks and review ask |
| Travel | Hotel | traveler / trip | S M | Trips, Bookings, Traveler documents | Calendar | trips departing, documents missing, new enquiries | enquiry, booked, travelling, back | documents reminder; departure message; review ask |
| Healthcare (R) | Hospital Management | patient / appointment | S C W M | Referrals, Administrative enquiries, Refill requests, Prior authorizations, Results callbacks, Insurance coverage | Calendar, Check ins, Waitlist | appointments today, refill and results callbacks, referrals open | booked, confirmed, checked in, done, no show | reminders; callback due; forms |
| Dental (R) | Hospital Management | patient / appointment | S C W M | Recalls, Enquiries, Treatment plans, Insurance coverage, New patient forms | Calendar, Check ins, Waitlist | appointments today, recalls due, open slots, no shows | as healthcare | recall due; new patient forms; reminders |
| Pet care and veterinary | Hospital Management | pet owner / visit | S C W M | Pets, Reminders, Boarding stays | Calendar, Check ins, Waitlist | visits today, vaccines due, boarding in, no shows | as healthcare | vaccine and checkup due; boarding pickup; reminders |
| Education | Academy/School | student / session | S Cl M (C W) | Applications, Courses, Class sessions, Session bookings | Calendar | sessions today, applications open, enrolments this month | enquiry, application, enrolled | session reminder; application status |
| Childcare (R) | Academy/School | family / tour | S M (Cl) | Enrolments, Children, Incident reports | Calendar | tours this week, enrolments open, incidents | enquiry, tour, enrolled | tour reminder; enrolment status |
| Fitness | Academy/School | member / class | S Cl C M (W) | Memberships, Trials and enquiries, Classes, Class bookings, Freezes and cancellations | Calendar, Check ins | classes today and fill rate, trials this week, members expiring, check ins | trial, member, frozen, cancelled | class reminder; trial follow up; renewal; win back |
| Restaurant | POS App | guest / table | S C W M T | Events and catering, Special requests, Walk in waitlist, Tables, Catering orders | Calendar, Tables, Check ins, Waitlist | covers tonight, tables free, waitlist, no shows | booked, confirmed, seated, done, no show | confirmation; 2h reminder; table ready; catering follow up |
| E-commerce | E-commerce | customer / order | O M (S) | Orders, Returns, Support cases | none | open cases, returns waiting, calls about orders | order, shipped, delivered, returned | order status replies; return updates |
| Legal (R) | Sales and Project Management | client / consultation | S M (C) | Matters, Document requests, Deadlines | Calendar | new inquiries, consults this week, deadlines due, open proposals | inquiry, consult, engaged, closed | consult reminder; document chase; deadline due |
| Financial services (R) | Sales and Project Management | client / consultation | S M (C) | Opportunities, Service requests, Annual reviews | Calendar | as legal | as legal | consult reminder; annual review due |
| Insurance (R) | Sales and Project Management | client / review | S M (C) | Policies, Claims, Quotes, Policy requests | Calendar | new quotes, renewals due, open claims | quote, bound, renewal | renewal due; quote follow up; claim updates |
| Professional services | Sales and Project Management | client / meeting | S M (C) | Opportunities, Projects | Calendar | new inquiries, meetings this week, open proposals | inquiry, proposal, engaged, delivered | meeting reminder; proposal follow up |
| Beauty salon | CRM Dashboard | client / chair | S C W M (Cl) | Memberships, Service preferences, Colour cards | Calendar, Check ins, Waitlist | bookings today, open slots, no shows this week, rebook due, waitlist | booked, confirmed, checked in, done, no show | confirmation; 24h and 2h reminders; rebook nudge; no show follow up; review ask |
| Spa and wellness | CRM Dashboard | guest / treatment | S C W M (Cl) | Packages, Memberships, Intake forms | Calendar, Check ins, Waitlist | as salon | as salon | as salon, plus intake form before the visit |
| Photography and events | CRM Dashboard | client / shoot | S M | Bookings, Galleries | Calendar | new inquiries, shoots this week, galleries due, unpaid | inquiry, quote, booked, delivered | shoot reminder; gallery ready; quote follow up |
| Other | CRM Dashboard | customer / booking | S C W M (D Cl O V) | Enquiries, Records | Calendar, Check ins, Waitlist | bookings today, new enquiries, no shows | booked, done | reminders; follow up |

Record types are the starting set from `industry_crm_presets`; each business can switch them on and off (Customize
records). The proposed Home numbers, pipelines and automations reuse existing automations and record statuses
wherever they exist (`zella_industry_presets*.sql`, `zella_industry_data.sql`); new ones need the owner's approval.

#### 18.4a.4 The UI Kit template each industry family uses (REQ-CRM-IND-05, D-354)

The owner's correction (22 Dec 2026): "not only for three". **Every industry family uses its kit template directly**:
the template's own pages and sections become that family's pages. No family is drawn from scratch. Each family's
sidebar is built from its template's pages plus the common groups of §18.4a.2, because the kit has no sidebar per
template (§18.4a.1). Sections were listed from the kit catalog (`list_dashboards`) and its live demo on 22 Dec 2026.

| Family | Industries | Kit template, its pages and its sections | Becomes our pages |
|---|---|---|---|
| **CRM Dashboard** | Beauty salon, spa and wellness, photography and events, other | One page. Sections: total customers, total deals, total revenue, target card, leads, leads by source, sales pipeline, performance overview, recent tasks, top sales reps | Home (customers, bookings and revenue cards, leads by source, pipeline, recent tasks); Customers with Leads; the pipeline for photography inquiries |
| **Real Estate** | Real estate, property management | Four pages: dashboard, Listings (`/real-estate/list`), Listings with filters (`/real-estate/filter`), Property detail (`/real-estate/detail`). Sections: featured property, active listing table, property table, property listing and listing card, deals progress, performance chart, calendar widget, leads contact, property overview card, photo gallery dialog, expandable description, market value section, agent contact form | Home; Listings (list, filters, detail); Offers and deals from deals progress; showings calendar from the calendar widget. Property management: Units (list, filters, detail) and Maintenance requests |
| **Hotel** | Hospitality, travel | Two pages: dashboard, Bookings (`/hotel/bookings`). Sections: stat cards, revenue stat, reservations card, bookings card, booking list, booking form drawer, recent activities, meeting room schedule, campaign overview | Home; Stays (travel: Trips) from the booking list and booking form drawer; arrivals calendar; Guest requests; group and event enquiries from the meeting room schedule |
| **Hospital Management** | Healthcare, dental, pet care and veterinary | One page. Sections: summary cards, upcoming appointments, planned calendar, patient visits chart, patients by department chart, patients with last procedure, top treatment, notes, reports | Home; Schedule from the planned calendar and upcoming appointments; the patient (pet owner) card with last visit; recalls and reminders. No clinical charting |
| **Academy/School** | Education, childcare, fitness | One page. Sections: welcome card, courses list, course progress by month, progress statistics, learning path, student success, most activity chart, leader board | Home; **Classes** (D-354) from the courses list; Memberships, Enrolments or Applications; attendance from progress statistics |
| **Logistics** | Plumbing, electrical, HVAC, home services, pest control, landscaping and lawn care, cleaning, automotive (and property management maintenance) | Five pages: dashboard, Appointments (`/logistics/appointments`), Fleet (`/logistics/fleet`), Shipments (`/logistics/shipments`), Live map. Sections: fleet KPI strip, alerts card, drivers card, calendar card, appointments KPIs, appointments table and view, appointment dialog, assign driver and assign vehicle dialogs, delivery trend, fleet map, active shipments | Home (jobs today, alerts); Jobs from Appointments; **Dispatch** from drivers and the assign dialogs (technicians); a **Jobs board** (D-354) from the kit Kanban; automotive: bays and vehicles from Fleet. Live map and shipments not used at first (no vehicle tracking) |
| **POS App** | Restaurant | Two pages: POS, Tables (`/apps/pos-system/tables`). Sections: tables render, table list item, table detail dialog, add table dialog, assign order to table; menu, product list, cart | Schedule becomes **Tables** (tables render and table detail) with Reservations and Waitlist tabs. Menu, products and cart not used (Zella Voice is not a point of sale) |
| **E-commerce** | E-commerce | Dashboard plus the Orders and Products pages. Sections: welcome, stat cards, revenue, total revenue, sales, recent orders, best selling products, return rate, customer reviews, new customers, sales by location, visit by source; Orders: data table and customer details card | Home; **Orders** (D-354) from the Orders page; Returns; Support cases |
| **Sales** and **Project Management** | Legal, financial services, insurance, professional services | Sales: one page (sales stat cards, revenue chart, income, expense, balance, table order status, customer orders, best selling products). Project Management: dashboard and Reports (`/project-management/reports`); sections: summary cards, project overview and efficiency charts, recent projects table, reminders, add reminder dialog, success metrics, achievement by year | Home; Matters, Policies, Opportunities or Projects from the recent projects table and order status table; deadlines and renewals from Reminders; Reports |

**Apps every family uses:**

| Kit app | Sections | Becomes |
|---|---|---|
| Event Calendar | month, week, day and agenda views, event dialog, drag and drop | Schedule (every family with scheduling) |
| Mail | mail list, mail display, account switcher | Messages (email) |
| Chat | chat list, chat bubbles, chat header and footer, call dialog | Messages (texts); the call dialog for Calls |
| Kanban | kanban board, add task drawer, task detail drawer | Jobs board and pipelines (deals, matters) |
| Tasks, Todo List | task list, status tabs, add task drawer, todo detail sheet | Tasks |
| Notes | note list, note content, labels | Notes on a customer |
| Users | data table, user dialog | Team |
| Settings | settings section, sidebar nav | Settings |

```mermaid
flowchart TB
  K["UI Kit templates (direct reuse for every family)"]
  K --> CRM["CRM Dashboard"] --> CRM1["Salon · Spa · Photography · Other"]
  K --> RE["Real Estate<br/>dashboard · list · filter · detail"] --> RE1["Real estate · Property management"]
  K --> HO["Hotel<br/>dashboard · bookings"] --> HO1["Hospitality · Travel"]
  K --> HM["Hospital Management"] --> HM1["Healthcare · Dental · Pet care"]
  K --> AC["Academy/School"] --> AC1["Education · Childcare · Fitness"]
  K --> LO["Logistics<br/>dashboard · appointments · fleet"] --> LO1["7 trades · Automotive"]
  K --> PO["POS App<br/>tables"] --> PO1["Restaurant"]
  K --> EC["E-commerce<br/>dashboard · orders"] --> EC1["E-commerce"]
  K --> SP["Sales + Project Management"] --> SP1["Legal · Financial · Insurance · Professional"]
  CRM1 & RE1 & HO1 & HM1 & AC1 & LO1 & PO1 & EC1 & SP1 --> APPS["Apps for all: Event Calendar · Mail · Chat · Kanban · Tasks · Notes · Users · Settings"]
```

**What each family adds inside the common sidebar** (D-354, D-355):

| Family | Schedule shows | Industry work group | Money adds |
|---|---|---|---|
| Logistics: field trades | Jobs board (D-354) plus Dispatch and Calendar | Jobs, properties or sites, plans | |
| Logistics: automotive | Calendar by bay, with Check ins | Vehicles, repair orders, loaners | |
| CRM Dashboard: salon, spa, other | Calendar by staff, room or chair, with Check ins and Waitlist tabs | Memberships and packages, client cards | No show deposits, optional (D-355) |
| CRM Dashboard: photography | Shoots calendar | Bookings, galleries | |
| Hospital Management | Planned calendar, with Check ins and Waitlist tabs | Recalls, pets, referrals, forms | No show deposits, optional (D-355) |
| Academy/School | Classes (D-354) | Memberships and trials, courses and applications, enrolments | |
| Hotel | Arrivals calendar | Stays and room types, trips and documents | |
| POS App | Tables, with Reservations and Waitlist tabs | Events and catering, special requests | |
| Real Estate: real estate | Showings calendar | Listings, buyer needs, offers and deals pipeline, open houses | |
| Real Estate: property management | Calendar plus Dispatch | Maintenance requests, units, leases, vendors | |
| Sales and Project Management | Consultations calendar | Matters and deadlines, reviews, policies and claims, projects | |
| E-commerce | none (scheduling optional) | Orders (D-354), returns, support cases | |

#### 18.4a.5 The owner's decisions (22 Dec 2026)

1. **D-352, the six-group sidebar:** "Yes, 6 groups" (§18.4a.2).
2. **D-353, calls and texts separate:** "calls and text should be separate". Calls and Messages are two items in
   Customers; Needs attention stays a combined view on Home.
3. **D-354, new pages from the UI Kit:** "go with the shadcn ui kit". Orders (E-commerce template), Classes (Academy
   template), Jobs board (Kanban app). **Quotes and estimates: not in the kit, not planned now** (the kit catalog has
   no quote or estimate template, only an "Invoice line items" form component, searched 22 Dec 2026); they can be
   raised later.
4. **D-355, no show deposits:** "Yes, optional". Off by default; each salon, spa or clinic can switch them on and set
   the amount; paid through the existing Stripe path (PAYMENTS_ARCHITECTURE). Design only for now.
5. **Still to settle:** the build order of the families after the common base. Proposal: the common base, then
   Logistics (eight industries), then CRM Dashboard, Real Estate, POS, Hotel, Academy, Hospital, Sales and Project
   Management, E-commerce.

Not in scope for any family (Zella Voice is an AI receptionist and a light CRM, not an ERP): the kit's point of sale,
menu, products and cart; stock; payroll; accounting; clinical charting; channel managers; the kit's vehicle tracking
and live map; MLS feeds.

#### 18.4a.6 Gaps found in today's data (22 Dec 2026)

- The module gate separates nothing today: all ten modules are on for all 28 industries.
- Three key spellings exist for the same industry (`beauty-salon`, `beauty_salon`, `beautysalon`); matching goes
  through `industry_crm_presets.match`.
- Production has optional capabilities that the base `zella_capabilities.sql` rows lack (hospitality tables,
  automotive waitlist and dispatch); later files added them.
- Property management uses Dispatch while its booking word is "viewing".

#### 18.4a.7 Where the family is kept (D-366, built 23 Dec 2026, not applied)

`industry_configurations.crm_dashboard` names the family, one of nine keys the table checks: `crm`, `real-estate`, `hotel`, `hospital`,
`school`, `logistics`, `pos`, `ecommerce`, `projects`. It is filled from §18.4a.3; a new industry starts with `crm`, a copied one takes its
source's. `zella_workspace_navigation` gives it to the CRM as `crm_dashboard`, for members of that business only. The names and the
`built` mark are in `web/src/navigation/dashboards.js`: until a family's pages are built, its businesses keep today's Home and the admin
page says so (`UX-1`).

An admin changes it on the industry's CRM tab (REQ-ADM-17), and the parts of the CRM with it. Both ask the database
(`platform.configure`, a reason of 10 to 500 characters, refused when the page showed something else) and write one audit row (`NN-3`,
`DB-13`). The parts are the industry's capabilities (`features.capabilities`, `{on, optional}`), read live: a change reaches every business
that hasn't chosen for itself. A business's own choice (`business_capabilities`) wins, so a part switched off becomes optional, never
unsupported. Before one is switched off the admin sees how many businesses lose it, and what else goes with it (Check ins, Waitlist and Tables
need Calendar); if more would lose something by then, it is refused.

```mermaid
flowchart LR
  A["Admin: industry's CRM tab"] -->|"industry_dashboard_set, industry_part_set"| E["owner-provision-business<br/>sign in, two step, permission"]
  E --> D["Database: permission, reason, stale and count checks, audit"]
  D --> C["industry_configurations<br/>crm_dashboard, features.capabilities"]
  C --> N["zella_workspace_navigation (members only)"]
  B["business_capabilities<br/>the business's own choice"] --> N
  N --> W["The business's CRM: menu now, its family's pages once built"]
```

### 18.4b The CRM's common base (D-352, D-353, D-357 to D-360; built 22 Dec 2026, not deployed)

The frame every industry shares, and Home. The other pages keep their older look inside it until each is rebuilt.

**Menu (REQ-CRM-IND-01, REQ-CRM-IND-02).** `buildNavigation` (`navigation/navConfig.js`) returns the six groups. Each item
lists its pages; each page keeps the gate it had (module, capability, role), proved for every role, plan and kind of work
by `web/tests/crmNav.test.mjs`. An item opens the first of its pages the person has; if that isn't its own page it takes
that page's name. A page that will become a tab is a link in a row at the top of its item's pages (`PageFamily`); Calls, Messages and Tasks have their own tabs (below). Addresses
are unchanged (`/app` is Home). By role (D-352, §27; 23 Dec 2026): transcripts are for staff and up, the receptionist's
settings and Automations for a manager and up, Team and Settings for an owner or Admin; `/app/settings` still opens for
everyone from the account menu; staff and viewers find only their own profile and sign in, their notifications and help there
(`web/src/settings/settingsAccess.js`). Tables and Dispatch sit with the industry's own work. Hiding is presentation only; the
database decides (`NN-6`).

**The receptionist's name (D-365).** Everywhere the CRM names the receptionist it shows the name the business chose. Until it
chooses one, and in every text about the product's receptionist (sign-up, sign in, the Help library, the emails' and
admin's words), the starting name comes from one constant: `web/src/receptionistName.js` for the screens,
`supabase/functions/_shared/receptionistName.ts` for the edge functions, `{receptionist}` in `docs/help`.
`web/tests/receptionistName.test.mjs` fails when a name is written anywhere else. The database's own words were changed by
`sql/zella_receptionist_name.sql`.

**Frame.** `components/zv/AppShell.jsx` (the kit's sidebar) from 1024px, a sheet below; `navigation/CrmHeader.jsx`. The
search (Cmd+K) finds customers by the words typed, pages in the person's own menu, and the actions they may use. List
pages (customers, leads, records) have their own search box under the page's title. Customize records is a page of Settings
(same gate and address), no longer in the industry's group.

**A person's look (REQ-CRM-LOOK-01).** The person's own choices on their sign in account (`appearance.js`), so no table and
no migration; applied only by the signed in workspace. Saving a look changes the account's metadata, which the sign in
library announces as a new session: the two step check then runs behind the open workspace (`mfaGate.js`), so nothing on
screen is lost (`SEC` rules unchanged). DESIGN_SYSTEM §12.

**Home's data (REQ-CRM-HOME-01).** Every read uses the member's own session (row level security); each card reads and fails
on its own (`home/useCard.js`), and days are the business's own (`home/homeReads.js`).

| Shown | From |
|---|---|
| Calls answered | `calls_view`, `ai_handled`, by `created_at` |
| Missed calls | `calls_view`, status `missed` |
| Bookings | `appointments` not canceled or no show, by `start_time` |
| Messages waiting (and the Messages count) | `conversations` handed over (`handover_at`), not with the AI, not closed, and not a call's (those are on Calls): Messages' "Needs a person" |
| Tasks due today | `crm_tasks` open, due today |
| Callers asking for a person | `calls_view` `needs_human` not resolved (the same read as the bell) |
| Late callbacks | `callbacks` more than an hour past due, not closed and not already with a person |
| Missed calls to return | `calls_view` missed in 7 days, not marked followed up |
| Overdue tasks, spam to review | `crm_tasks`, `zella_spam_overview` (the bell's reads) |
| Home's count | callers asking for a person + late callbacks |
| Minutes, texts, emails (in the receptionist's card) | `zella_billing_overview` (owner only) |
| Open now | `zella_business_settings` (any member; the hours and closures tables aren't readable from the browser) |
| Answered without help | calls answered in 7 days, share with no `escalated_at` |
| Passed to the team today | `calls_view` `escalated_at` today |
| Questions to review | `knowledge_gaps` open |
| Calls by day | `calls_view`, 7 or 30 days, every row read a page at a time |
| Recent activity | latest `calls_view`, `conversations` answered by the AI, `customers` |
| New leads, spam (Also today) | `customers` created in the days shown; `zella_spam_overview` (owner, admin, manager) |
| Industry records | `crm_records`, five of each type, open by the same rule as the count (not closed, not in a closed status); the open, due today, overdue and unassigned counts from `zella_today_operations` |

**Comparisons are like for like** (`comparison` in `home/homeReads.js`): while today isn't over, calls, new leads and spam are
compared with last week up to the same time of day ("vs this time last week"); bookings, which are known ahead, with the
whole day; several days with the same number of days before. Nothing to compare with says so ("None last week").

**Calls (REQ-CRM-02, REQ-CRM-04; D-367, built 23 Dec 2026, `web/src/calls/`).** One screen: a row on top (To do, All calls, Missed,
Spam, the dates, filters and export), the list on the left and the open call beside it, each scrolling by itself, and no second
sidebar. Under 1024 px the list comes first and a call opens over it. What is open is in the address (`?call=<id>`, or
`?callback=<id>` for a callback no call belongs to), so a link opens it and Back returns to the list where it was.

- **Addresses.** `/app/calls` is To do; `?show=all`, `?show=missed` and `?show=spam` are the others. The old addresses stay:
  `/app/attention` and `/app/callbacks` open To do, `/app/transcripts` opens All calls with only what has a transcript or a
  recording. Each choice keeps its page's gate (module, plan, role), and the database decides again.
- **To do is one row a person.** The same customer, the same number or the same call is one row, never two (`calls/todo.js`).
  "Needs a person" (a caller waiting, or a callback Zella Voice has stopped trying) comes before "Call back" (missed calls nobody
  followed up, and open callbacks); an emergency first, then the longest wait; what isn't due yet comes last. The menu's number
  beside Calls is this list's length, from the same read (`calls/useCallsTodo.js`); Home's count of what is urgent keeps its own rule.
- **Only open work is read for it,** every minute: each read starts from an index and never goes over the whole call history. Missed
  calls that have neither a callback nor a follow up are looked for in the last 30 days; older ones stay in Missed.
- **Why a call was missed** is said only from the reason saved with it (`metadata.ended_reason`); without one it says "Missed call".
- **The steps on an open call** are only what is saved: who answered, whether passing it on worked, the message taken, the tries.
- Lists never show a phone number. A call is offered only once the person's own wishes (do not call, do not contact) are known.
- **Spam** is the review queue of Spam protection, calls only, for an owner, Admin or manager. Mark as spam and Not spam go through
  `zella_call_mark_spam` (pending): audited; marking cancels the call's open callbacks and the same person's shared missed call one, and
  blocks nobody; Not spam starts no contact (REQ-MC-13). Until it is applied Mark as spam is hidden, and Not spam uses `zella_spam_review`.
- **A flagged call waits for a person** (REQ-MC-13; `sql/zella_spam_hold.sql`, pending). Held: automatic contact the flagged call caused.
  That is the call's own callback, the missed call callback the same person's calls from that number share, and, for a lead a phone call
  made, its callback and its welcome, follow up and win back messages. What another customer on the same phone asked for is never held
  (D-235). It is enforced when the callback or message is made, when it is claimed, and just before dialing.
  - The callback stays open in To do, automatic calling off, with a note why. The text after failed tries and the lead messages are skipped.
  - A callback a person on the team asks for works as before, by Zella Voice too, unless the call it is for is confirmed or blocked spam.
  - Only Not spam ends it: Resolved or Under review don't. A person's latest Not spam covers what was flagged before it; a later flag holds again.
  - Not spam starts nothing. The held callback stays with the team, automatic calling off: they call, or schedule one. The caller's next missed
    call is handled as usual.
- **Who may read a call is asked once for each business** (`calls_view`, `sql/zella_calls_view_fast.sql`, pending), by the same functions, not
  once for each call. The view stays `security_barrier` and not `security_invoker`. A new access rule must be asked the same way.

| Shown | From |
|---|---|
| To do | `calls_view` waiting for a person; `callbacks` still open; `calls_view` missed in the last 30 days without a callback, follow up or note |
| All calls, Missed | `zella_calls_search_page` (pending; security invoker over `calls_view`), 25 at a time by cursor; `zella_calls_page`, without search, days and Outgoing, until it is applied |
| Spam | `spam_incidents` whose latest contact is a call; waiting for a check first, then confirmed |
| One call | `calls_view` by id (transcripts and recordings hidden there by role), `customers`, completed `appointments`, `callbacks` with `callback_attempts`, `followup_tasks`, `call_messages`; changes only through the `zella_call_*` and callback functions |

Voicemail has no choice and no section: nothing records one yet (REQ-VOX-11). A transcript is saved as plain text without times, so
its lines show no time and aren't marked while the recording plays; the page already does both for a transcript saved with times.

**Clients and Leads (REQ-CRM-05, REQ-CRM-07; D-371; approved and built 24 Dec 2026, not deployed; `web/src/clients/`).** One item for every
industry, in its own word, with its own look (no page reuses another's layout, D-370). Addresses: `/app/customers`, `/app/leads` (`?view=list` for
the table), and `?person=<id>` on the first for one person, opened from anywhere in the app. It replaces the clients table and the profile pop up.

- **The list:** groups on top (new this month, regular, inactive, upcoming birthdays) that narrow it; then people as cards or as a
  table, with the months they came in the last 12, the next visit and who they usually see. Searched, filtered, ordered and paged by the server
  (`zella_clients_list`, `zella_clients_groups`). A list never shows a phone number. A business that books no visits sees no visit parts.
- **Each industry's words and boxes (D-375):** `clientWords` gives the word for a visit and for staff from the business's terminology, and says by
  industry slug where regulars, the months and birthdays show. An industry not listed there gets new and inactive only.
- **Leads:** four steps, New, Contacted, Qualified and Booked (stages new, contacted, qualified or quote sent, won in the last 7 days), with how long
  each waits or who spoke last, and the next thing to do; never to someone who asked not to be reached that way. A drag, or the buttons on the
  lead's own page, moves it (`zella_set_lead_stage`). The table keeps its filters, bulk changes and follow up plan.
- **One person:** the next visit, Call, Message, Book and Add task; visits, last visit, paid and owed (only when the server sends money); one story
  in pages (`zella_client_story`) with notes; what is coming up (open callbacks and tasks, automatic follow ups with their payment pause); what the
  team should know; the industry's records; contact and how they may be reached; family and consent; files. Editing sends only what was changed.
- **Behind the three dots:** quotes and follow up, a merge (manager and up; it asks first, it can't be undone) and copying or deleting their data
  (the data rights roles).
- **Who may:** a viewer reads; the payment stop is read only (R12b); staff move their own leads and nobody's (D-231). Each part can fail on its own
  and says so.
- **Before `sql/zella_clients.sql` is applied** the list shows without visits and groups, leads open as the table, and the story says it starts soon.

**The AI receptionist's page (D-380; approved and built 24 Dec 2026, not deployed; `web/src/siva/`).** One item, two addresses: `/app/receptionist`
(`?tab=rules`, `?tab=versions`) and `/app/knowledge`, which the whole team can open. Everything else on it is for owners, admins and managers.

- **One draft (`zella_siva_draft_save`).** Name, voice, greeting, tone, call rules and instructions are one version (`agent_config_versions`), saved a moment
  after each change. Calls use it only after Publish (`zella_siva_publish`), which checks it again. Each save says which state it was made on; when somebody else
  saved in between it is refused (`CHANGED_SINCE`), the page says so, and nothing is written over.
- **What a version never brings back:** the business's own number (`fallback_number`), which the owner sets on its own.
- **The transfer number (`sql/zella_siva_transfer_number.sql`, built 25 Dec 2026, not applied).** A call is transferred to `escalation_rules.transfer_number`, else to the older
  `transfer_to.phone`, and to the fallback number instead while the route is "fallback" and there is one (`zella_transfer_destination`). The page keeps to that one rule:
  `zella_validate_agent_config` refuses transfers that are on only when that leaves no number (the fallback number as it is live, since a version never changes it; a transfer
  number that changed must be a US number), `zella_siva_page` shows the business's own transfer number wherever it is held, in what is live and in the draft, and
  `zella_siva_draft_save` keeps it there when it comes back unchanged, so a change of name never rewrites what calls use. The fallback number is never shown as the transfer
  number; the web app says where calls go from the same rule (`transferNumber`, `web/src/siva/sivaModel.js`), on the page and in Settings. Until the file is applied the check reads
  `transfer_number` only, and such a business can publish nothing from the page.
- **Restore** publishes an old version as a new one; a draft that was waiting stays the draft. Settings' booking rules (`zella_booking_rules_save`) are a
  version of their own, live at once, and go into a waiting draft too.
- **Calls switched off (`ai_agents.answers_calls`, `zella_siva_answering`):** `zella_assistant_for_call` sends the call to the business's own number, after the
  payment check and before the limits, and records it as `forwarded_off`. It can't be switched off without that number, and if the number is gone by the
  time of a call the receptionist answers: no call is dropped for this switch. Texts follow the rules of two way AI texting (plan, live, never a regulated industry).
- **Who reads the settings:** owners, admins and managers (row level security on `ai_agent_configs` and `agent_config_versions`). Every member could before.
- **Emergencies have no switch** (`AI-4`). Whether calls can use the receptionist is said as before (D-107).

**The Staff page (D-383; approved and built 24 Dec 2026, not deployed; `web/src/staff/`).** One item, two addresses: `/app/team` and the old `/app/access`; `?tab=` People,
Schedule, Time off or On call, `?person=` one person. `sql/zella_staff_page.sql`: `staff_members.user_id` links a person on the schedule to the member they sign in as (one each,
never written by the app itself), `business_invitations.staff_id` says whose an invitation is, and joining links them. Reads: `zella_staff_page`, `zella_staff_schedule` (up to 8
days, with the Calendar's `zella_calendar_hours`), `zella_staff_person`, `zella_time_off_list`.

| | Owner | Admin | Manager | Staff | Viewer |
|---|---|---|---|---|---|
| Everyone's details, access, results | ✓ | ✓ | ✓ | their own | no |
| The schedule | ✓ | ✓ | ✓ | when others are booked, never with whom | no |
| Hours, adding, time off, answering requests | ✓ | ✓ | ✓ | asks for their own time off | no |
| Deactivating (`zella_staff_leave_guard`, on the table itself) | ✓ | ✓ (never the owner, an Admin or themselves; a place not linked yet is known by its email address) | ✓ (the same) | no | no |
| Inviting, linking, removing access, on call | ✓ | ✓ (never an Admin's) | no | no | no |
| Changing a role | ✓ | no | no | no | no |

During a payment stop (`REQ-BIL-33`, R12b) the page is read only, a panel that was already open included: its button stops saving when the stop begins, and the database refuses every write with `PAYMENT_REQUIRED`. What takes access away stays possible for an owner or Admin (D-132): Remove access and Cancel invitation.

Approved time off blocks the days and sends the appointments in them to Tasks to be rescheduled (`zella_handle_staff_unavailable`). Why somebody is off is read by those who
decide and the person only: it stays on the request, and is never in a notification, on the calendar's block or in an appointment's notes.

**Billing (D-379; design approved and built 25 Dec 2026, not applied or deployed; `web/src/billing/crm/`).** One menu item, two pages drawn as tabs, each with its own address
and gate (`navConfig.js`, proved by `web/tests/crmNav.test.mjs`): `/app/billing`, Plan and usage, for the role `owner` only (`TEN-9`); `/app/money`, Customer payments, for owner,
admin, manager and staff while the business has the `money` part. Somebody with only the second sees the item as "Customer payments" and no row of tabs.

- **Plan and usage reads**, each answered to the owner alone by the database or `billing-api`: `zella_billing_overview` (plan, period, usage, balances, top up settings, packs; read
  again every minute, on focus and when a usage notice arrives, `UsageLive.useUsage`), `zella_owner_invoices`, `zella_owner_autopay_status`, `card_summary` (brand, last four digits and
  end date), and two new reads of `sql/zella_billing_page.sql`: `zella_billing_usage_days` (minutes, texts and emails for each day of the period, on the business's own days) and
  `zella_billing_period_charges` (what was invoiced in the period, and each invoice's description).
- **Money never moves on this page.** Pay now and Buy more open the payment pages under Settings (`/app/settings/billing/pay/<invoice>`, `/pack/<code>`), which arrive with their own
  Content Security Policy, the server's price and the words agreed to; Change plan and Cancel plan open their own pages; a card is changed on Stripe's page (`card_update_start`).
  Automatic payment changes only through `autopay_set` with the agreement's own words (D-329). Automatic top up saves a preference (`zella_auto_reload_save`), inside the spend cap.
- **Customer payments reads** `zella_charges_summary` (new: the real balance still due, overdue by the business's own day, received by month and by method; no names) and
  `customer_charges` a page at a time, filtered and counted by the database. Writes are the functions of `sql/zella_money.sql` (`zella_create_charge`,
  `zella_record_charge_payment`, `zella_set_charge_status`), which check the role again.
- **States (`UX-1`):** each part loads and fails on its own, with Try again; a figure the server didn't send is a dash; "Overdue" and the pace line come only from the server's
  dates and counts. While the plan payment is overdue the page is read only, except Pay now and Update card (D-132).

```mermaid
flowchart LR
  O["Owner: /app/billing"] --> R1["zella_billing_overview, zella_owner_invoices,<br/>zella_billing_usage_days, zella_billing_period_charges"]
  O --> E["billing-api: card_summary, autopay_set, card_update_start"]
  O -->|"Pay now, Buy more, Change plan"| P["Payment pages under Settings<br/>(server's price, agreement, Stripe's card fields)"]
  T["Owner, admin, manager, staff: /app/money"] --> R2["zella_charges_summary, customer_charges (a page at a time)"]
  T -->|"add, record payment, refund"| W["zella_create_charge, zella_record_charge_payment,<br/>zella_set_charge_status (role checked again)"]
  R1 & R2 & W --> D["Database: owner or role, business, two step check"]
```

**Settings (D-385; approved and built 24 Dec 2026, not deployed; `web/src/settings/crm/`).** Eight tabs across the top and no menu beside them: `/app/settings/<tab>`, `business`,
`hours`, `services`, `communication`, `leads`, `integrations`, `notifications`, `security`. No new table or function: it uses the ones the page had (the Integrations tab's four
reads are the exception, below).

- **Addresses.** `BusinessSettings.jsx` keeps the registry of every older page (`/app/settings/<category>/<page>`). `placeOf` (`settingsModel.js`) opens each one: as the tab that has it
  now, or as a page of its own with Back to its tab. Google, Outlook and Gmail send people back to `calendar/connections` and `messages/business-email`, so these two never move. `/app/integrations`,
  `/app/approvals` and `/app/security` open their tab.
- **My account, Help, Automations and Reports** are pages with their own tabs until each has its place. Billing has its own page since D-379 (below); its older pages under
  `/app/settings/billing/...` still open, and the payment pages stay there.
- **Integrations (D-387; the drawing approved and the tab built 25 Dec 2026, not deployed; `IntegrationsTab.jsx`, `IntegrationPanels.jsx`, `BrandLogo.jsx`, rules in `integrationsModel.js`,
  reads in `integrationsApi.js`, tests `web/tests/integrationsPage.test.mjs`).** Top to bottom: a kind filter, a search and Add integration; a warning for each connection that needs
  attention; four figures (connected "n of m", where m is what can be connected, so not what isn't available yet and not Export; needs attention; leads received in 30 days; last
  sync); one small card for each service with its own logo (`web/src/assets/brands/`); recent activity and "Using another CRM?". A card opens its connection in a side panel on the
  same page. No WhatsApp card (D-39), and Shopify only when the industry takes orders (`zella_capabilities`).
  - **Status** comes from what existed: `calendar_connections`, `zella_business_email_status` (the mailbox or the domain), `zella_google_lead_status`, `zella_website_forms`,
    `zella_google_profile_status` and `integrations` (Facebook and Instagram, the store). Each is read on its own: one that fails shows "Status didn't load" on its own cards with Try
    again, is never shown as "not connected", and then the two status figures say "Not available" (`UX-1`). The chat box sends its leads with the website form's key, so it has no
    status of its own: leads that arrived in 30 days say it works, and otherwise nothing is claimed. A provider's own error text is never shown.
  - **Actions.** A calendar's sign in starts in the panel (`calendar-connect`, `start`) and still comes back to `settings/calendar/connections`, which finishes it; disconnecting
    is `zella_calendar_disconnect`, asked first with what stops. A business has one calendar, so connecting the other one asks first and names the one that is disconnected.
    Everything with several steps keeps its page: the mailbox and the domain (`settings/messages/business-email`), Google Ads and the store (`settings/integrations/available`),
    the website form (`settings/leads`), reviews (the Reviews page), export (`settings/crm/export`). Facebook and Instagram are set up by the Zella Voice team: Request sends a note.
  - **Four functions of its own, from `sql/zella_integrations_page.sql` (built, not applied; `tests/integrations_page/run.sh`).** The first three are for the business's owner or
    Admin only, the row "Lead sources, integrations" of §27 (`zella_can_change_settings`, as `zella_website_forms`; a manager is refused), with the second step when the person has
    one; the fourth is for a Zella Voice admin who may see businesses (`businesses.view`, what Operations, Integrations already asks for), with the second step. No table or column
    is added.
    - `zella_integrations_overview(p_business_id)` reads `{ leads_30d: { total, by_source }, last_sync, activity, other_crm }`. 30 days are today and the 29 days before it on the
      business's own clock. A lead is an accepted `lead_submissions` row, counted for the service its channel is (website form, chat box, Google Ads, Facebook and Instagram); other
      sources are not counted. The last sync is the latest of the connected calendar's `last_pushed_at` and `last_pulled_at` and a store's or lead ad record's `last_synced_at`.
      Activity is the newest 10 lines of what is recorded with a time: the calendar's syncs by day (`calendar_sync_queue`, with the appointments copied for the first time), a
      calendar whose sign in ended and is still waiting (at the moment its owners were told), a day's leads from each service, a day's Google reviews (the stars when it is one),
      and connections made or ended (`audit_logs`; a website form's and a lead ad record's own `created_at`). No customer's name, number or address (`D-381` is open), and never a
      provider's error text.
    - `zella_other_crm_save(p_business_id, p_name)` keeps the CRM the business uses today in `businesses.setup_data` (`other_crm`), beside the review link and the message policy:
      a name of at most 60 characters with no control character, or none. The business's export carries it and a purge takes it with the row. Refused while the plan is unpaid, as
      every Settings write to that row (`PAYMENT_REQUIRED`, D-124); audited as `other_crm_changed`.
    - `zella_integration_request(p_business_id, p_text)` sends a note of 1 to 500 characters as a support ticket through `zella_business_request` (a feature request, so it stays
      allowed while the plan is unpaid, D-132) and marks it `metadata.tag = 'integration_request'`, which no member can write another way. The same words from the same person
      within 10 minutes are the same ticket.
    - `zella_admin_integration_asks()` reads the CRMs named with how many businesses name each (capitals don't matter; cancelled businesses are not counted) and the newest 20
      integration requests still open or in progress, each with its business and ticket, never who sent it. The counts need `businesses.view`. The
      requests are support tickets, so they are sent only to an admin who also has `support.manage`, as Support itself asks; anyone else gets
      `requests_hidden: true` and no request, and the card says "You need Support access to see integration requests." (CodeAnt on #1021).
      A business's own page follows the same rule: `business_detail` returns a ticket's subject only with `support.manage`
      (`ticketSubjectsShown`), and the Support tab names a ticket by its category otherwise.

    Each fails on its own: its box says it didn't load, with Try again, and the rest of the page works. "Saved" and "sent" are said only after the server answers (`UX-2`).
  - **Admin, Operations, Integrations** shows "Other CRMs businesses use" and "Integration requests" above its tables; Open goes to that ticket in Support
    (`SupportTickets.jsx` `openTicket`).
  - **Read only** for somebody who can't change settings and while the plan is unpaid: Connect, Reconnect, Disconnect, Save and Send request are off (`ctx.edit`, `WriteButton`).
- **Who:** owners and admins change everything here; managers see it without Integrations (its addresses, calendar connections included, say the role can't open them), change routing rules, questions and custom fields, and see no log, approvals, forms or lead
  sources; staff and viewers open their own account, notifications and help. The database refuses the rest (`UX-3`).
- **Somebody else's change is kept:** the profile is saved over what the database has at that moment, only the fields that changed; a field, the hours or the services that somebody
  changed meanwhile are refused, and the newest is shown. The page checks this just before it saves, so two saves in the same instant can still cross; closing that needs a version on
  the three save functions, as the receptionist's has (`CHANGED_SINCE`). Not built.
- **Shown, not offered:** message templates, notification rules, usage alerts, retention periods and languages can't be changed here yet, so they have no switch or Edit. The
  notification rules say what the server does (`zella_notify`, `zella_claim_notification_emails`), and the page says when email sending is off (`UX-1`).

**Calling, texting and emailing from the team's own device (NN-8; built 24 Dec 2026, not deployed).** Every such link in the CRM is a `ContactLink`
(`web/src/crm/ContactLink.jsx`). It is a link only once `zella_contact_choices` (`sql/zella_contact_choices.sql`) said this customer, or this number, may be
reached that way: the switches, then the consent record, as for sending, and also closed when another customer with the same number or address opted out. Until then, when they opted out and when the read failed, the same button is greyed out, and pressing it says why in a small popup
above it (D-378); a failed read can be tried again there.

**An opt out holds for the number and the address (D-384, NN-8; built 24 Dec 2026, not applied: `sql/zella_shared_opt_outs.sql`).** The switches and the consent record of one customer also
close calls, texts and WhatsApp for every record of that business with the same number, and email for every one with the same address. `zella_can_contact` asks
`zella_shared_opt_out`, so every send, claim and suggestion does; `zella_send_refused`, the last check before a provider, asks it too for the number a call really goes to, when that is on nobody's name or not the customer's own.

**Calendar (REQ-CRM-08; D-376, approved and built 24 Dec 2026, not deployed; `web/src/calendar/`).** One page for every industry, from the kit's
event calendar. Address: `/app/calendar?view=day|week|month|list&day=&who=`. Resources, Recurring visits, Check ins and Waitlist stay its links on top
(§18.4a.2) until each is rebuilt.

- **On top:** the week, each day with what is booked and how full it is; requests to approve and the waitlist, when there are any.
- **The day:** a column for each person with their hours, breaks and days off; a restaurant with tables gets a row for each table and the guests each
  hour. A booking shows its state in color and words, who booked it, whether it repeats, its room, and a plumber's address. Busy times of a connected
  calendar show as "Busy in Google" (or Outlook), never the private event's words. On a phone the day is a list by time.
- **Open times** are the database's (`zella_calendar_openings`, which asks `zella_available_slots`), so what shows as open can be booked. A press fills
  the booking form in.
- **Saving has one way** (`calendar/saves.js`): a new booking, a drag and Reschedule check blocked times first and ask before using a break or a day
  off; the database takes the booking lock and refuses a taken time, room or table. Booking over another booking is offered only where the owner
  allowed it (`business_book_anyway`, AA17).
- **One booking** opens beside the page: call, message, profile; approve, arrived, completed, no show, reschedule, edit, cancel (it asks); messages
  and history. Edits send only what was changed.
- **Who may:** a viewer reads; the payment stop is read only (R12b). Each part can fail on its own and says so; a failed read never looks empty.
- **Before `sql/zella_calendar_page.sql` is applied** bookings show from the tables, without how full a day is, open times, requests or the month.

**Tasks (REQ-CRM-13; D-370, a day board; approved and built 24 Dec 2026, not deployed; `web/src/tasks/`).** One page for every industry; it
does not use the Calls and Messages layout (owner). Addresses: `/app/tasks` the board, `?view=list` and `?view=done` its lists, `/app/follow` the
approvals and dates of the records; the older `?show=` addresses still open.

- **Next up:** the one task to do now, for the person looking: late before today, theirs before nobody's, never someone else's. With what the call
  or text said, the newest team note, and the button that does it (Call, Message), Complete, Postpone and Skip.
- **The day:** what is done and left today, how many the receptionist added, who has how much, and what needs approval. Only a refund is answered
  there (the business's own decision, `zella_approval_decide`, method `internal`); any other approval is a customer's answer and is written down in
  its record.
- **Columns by day,** on the business's own clock: Overdue, Today, Upcoming (also tasks without a due date) and Completed today. Urgent first. A card dragged to
  another column changes its day (Upcoming asks which), or finishes it. The open task does the same for the keyboard and on a phone.
- **A card's own next step** (`nextStep` in `tasksModel.js`): the conversation it came from, else what its title says, else its kind; never to
  someone who asked not to be reached that way. Message opens Messages: `/app/inbox?open=<conversation>` or `?to=<person>` (a new message, never
  sent by itself).
- **An open task** slides in from the side: change the due date, assign it, the activity (`zella_task_story`: the message or call, who made,
  changed and finished it, the notes) and a note for the team.
- **Changes:** done, dismissed and an approval's answer wait 5 seconds with Undo; a new day or person is saved at once and can be put back. Before
  `sql/zella_task_board.sql` is applied, those that need it say so and change nothing; reading, Done and Add task work without it.
- **Who may:** staff change their own tasks and nobody's (D-231, D-361), viewers read, the payment stop is read only (R12b).
- **Titles never show a phone number:** `web/src/crm/taskTitle.js` wherever a title is shown, and `sql/zella_task_title_number.sql` (pending) as a
  task is written, because titles are copied into overdue emails, texts and push. The number stays in the details.
- **It reads** every open `crm_tasks` row and what was finished today (the finished list by page), `duplicate_reviews` (decided with
  `zella_resolve_duplicate`) and `zella_workflow_due` (at most 200 of each; not the approvals for a viewer).

**The Tasks board's data (approved 24 Dec 2026; `sql/zella_task_board.sql`, built, not applied).** A task knows the call or conversation it
came from, who finished it and the team's notes; every write goes through a function, never the table.

| What | How | Who |
|---|---|---|
| Its time or priority | `zella_task_change`: only what is sent changes, so two people changing different things both keep theirs; a new time gives a new overdue notice | manager and up; staff their own and nobody's |
| Who has it | `zella_task_change` | manager and up; staff never give, take or let go of one (D-91) |
| A note | `zella_task_note`, at most 50 | as its time |
| Finish, dismiss, open again | `zella_complete_task`, `zella_task_reopen` | as its time |
| A new one, with where it came from | `zella_task_add` | staff and up; staff for themselves or nobody |
| The story so far | `zella_task_story`: the call (only when `calls_view` shows it), the customer's last message before the task, notes, the newest 20 changes by name | any member |

Our own people show as "Zella Voice" in notes and changes (D-363). The audit row of a change holds ids, times and levels, never words.
Erasing a customer empties the title, details, notes and both links, and nothing can be written on the task after it.

Left out of the base because nothing provides it: the receptionist's voice name, a "Get the app" link (the app isn't out), and team
actions in Recent activity. "Finish setting up" has its place, with nothing in it until it is built.

**The Clients page's data (approved 24 Dec 2026; `sql/zella_clients.sql` and `sql/zella_client_files.sql`, built, not applied).** The rules are in one
place, `zella_client_rows`, on the business's own days; every read goes through a function that checks the member and their second step.

| Word | Rule |
|---|---|
| A visit | A day with a booking that happened: completed, or confirmed and over. Not a cancellation, no-show, request or hold. Two bookings on one day are one visit |
| A client | Not archived, and no lead stage (added as a client, a walk-in), won, or has visited. Anyone else with a stage is a lead: new, talking (contacted), fit (qualified, quote sent), lost (unqualified too) |
| New, regular, away, birthday | A client since this month; 3 or more visits in 12 months and not away; 2 or more visits, the last longer ago than 90 days and twice their usual gap, nothing booked or asked for; today or the 6 days after |

| What | How | Who |
|---|---|---|
| The tiles, the list, one person's figures | `zella_clients_groups`, `zella_clients_list`, `zella_client_card` | any member; money only for staff and up, as `customer_charges` |
| Their story, page by page | `zella_client_story`: visits, calls (as `calls_view`), messages (a conversation's day is one row), money, notes, files, finished tasks, call backs and follow ups, what changed | any member; money as above |
| The leads' path | `zella_leads_board`; moving one stays `zella_set_lead_stage` | any member |
| A note | `customer_notes`, only through `zella_client_note` and `zella_client_note_remove` | staff and up; staff remove their own |
| A file on a person | `zella_begin_client_file`, then the same upload, check and removal as a record's file (`crm_record_files.customer_id`) | staff and up; a private one: manager and up, and who looks after them or added it |

Notes and files follow a merge, go with an erasure, a deleted customer or business, and stop with a failed payment. Notes are in both exports; files are in the
business's. The audit trail holds ids only.

**Messages (REQ-CRM-06, REQ-CRM-14, REQ-CRM-15; D-353, D-367, D-369; approved and built 23 Dec 2026, not deployed).** One page
(`web/src/messages/`) in the Calls layout: the title and its buttons, the choices as plain words with a line, the list on the left, the
open conversation on the right (over the list on a phone). `ownTabs` in `navConfig.js`, so no `PageFamily` row.
- **Choices:** To do, All, Suggested (staff and up), Failed (manager and up), Spam. `/app/inbox` and `/app/messages` open the list,
  `/app/drafts` Suggested, `/app/failed` Failed. The channel (texts, emails, social) is a filter.
- **To do** is one worked out column, `conversations.waiting`: the customer wrote after the team last did, the receptionist isn't
  answering, not done, not spam, not a call. The list, its number in the menu and Home all read it. Needs a person first, then the
  longest wait.
- **Who answers (D-369):** the receptionist by itself (Take over), or a person or the team, and then it only suggests. Hand back is there
  only where it really answers texts by itself (`zella_messages_ai`). A suggestion sits above the reply box and goes only when a person
  presses Send.
- **One story:** the person's calls and the team's notes sit among the messages; their next visit is on top.
- **Spam (REQ-MC-13):** `conversations.spam` is `review` (the check isn't sure) or `spam` (a person said so). Nobody is answered while it
  is set, there is no reply box, and a manager and up decides; Spam protection and Messages follow each other.
- **Saved replies** are the business's own rows of `message_templates` (`saved_reply_...`), so row security, export, purge and the payment
  stop already cover them. Picking one only fills the reply box.
- The first conversation of the list is open beside it, but only one a person opens is marked read.
- Settings shows the same page (Delivery history) and the same failures.

| Shown or done | Through |
|---|---|
| The list, its counts, search, days and paging | `zella_messages_page` (security invoker: the member's own row security); no calls, D-353. `waiting` is the row's own column, the one the menu counts, so the menu's number is what To do shows |
| The list before `sql/zella_crm_messages.sql` is applied | `conversations` (`oldList.js`): no search, days, counts, New message or replies; the page says so |
| Previews, people, connected channels, live or not | `zella_inbox_previews`, `customers`, `integrations`, `zella_messaging_status`; each fails on its own |
| One conversation | `conversations`, `conversation_messages` (the newest 100, then earlier ones), `conversation_notes`, `contact_consents` |
| What became of a message | its row in `sms_message_log` or `email_message_log`, written in the same transaction (same `created_at`), or `metadata.sms_id` |
| Send, reply or write first | `zella_message_send(business, request id, ...)`, which goes through `zella_inbox_reply`. An answer goes at once; a new text outside 09:00–19:00 is scheduled (D-373). What sends it: "How a typed message is sent" below |
| Suggested; failed | `zella_list_drafts`, `zella_decide_draft`; `zella_messages_failed` (before the file: `zella_failed_work`), `zella_retry_failed`, `zella_social_mark_sent` |

**How a typed message is sent (D-374; `sql/zella_typed_sends.sql`, `n8n/workflows/zella-message-sender.json`; built, not applied).** The texts and
emails a person types, a suggested reply a person sends, and the AI's own texts wait as rows of their conversation (`queued`, no worker's key).

| Step | What |
|---|---|
| Woken | as the row is queued, and once a minute for what falls due later (`zella_dispatch_typed_messages`); never while `sms_live` and `email_live` are both off |
| Handed out | `zella_typed_claim`: at most 10, the oldest first, in order within a conversation, each with its own token for 15 minutes |
| Last check | `zella_typed_begin`, right before the provider, one message at a time, under the lock an opt out takes (`NN-8`): opt out, suspended, message only and a failed payment, the switch, plan and allowance, its own registered number (or the business's email route), a paused number range, contact hours for one that waited (D-373) |
| Sent | Telnyx; or Resend under the key of `zella_email_send_begin`; or the business's own mailbox. Every send box ships with no credential |
| Written | `zella_typed_finish`: sent, failed with the reason, blocked (a STOP the carrier knows is an opt out here too). A rate limit waits; at most five tries |
| No clear answer (`ARC-4`) | an email is asked for again as the same email under its key; anything else is held ("Delivery unknown"), never sent again by itself, with one alert |
| A person decides | Messages, Failed: Send again (a new try) or It was sent (`zella_typed_decide`; owner, Admin, manager) |
| Never late or by surprise | written while its channel is off: a dry run, never sent when it is switched on; more than 6 hours late: failed (`zella_typed_settle`) |

Not proven: a real provider. A reply by email starts a new thread in the customer's inbox: the header that joins it to theirs isn't sent yet.

*Sending once (`ARC-4`, `NN-11`).* The browser makes a request id when Send is pressed. No answer: it asks again with the same id, and
the server answers `already` if the first one went. Still no answer: the text stays, locked, with Check again. Only a refusal by the
database is called a refusal. *Opt outs (`NN-8`):* the server refuses on the person's switches or their latest consent record; the page
also hides the reply box, and hides it when it couldn't check. *Viewer:* `zella_inbox_conv` now refuses a viewer every write (§27).

### 18.5 Platform admin pages

| ID | Page | Job | Permission |
|---|---|---|---|
| REQ-ADM-01 | Overview | platform health and growth KPIs | any |
| REQ-ADM-02 | Businesses (search, filters by status, detail) | find and support a business; pause/suspend; view readiness, numbers, usage, alerts. The list is one database read, `zella_admin_businesses_page` (search, filters, sort, pages, exact totals, stage counts including `complete`, owners with emails from the account, plans, problems, last call; under 30 ms at 1,000 businesses), falling back to the edge action `businesses_list` on a server without it. Opening the page first runs `businesses_open`, which finishes due cancellations (BIZ-03) while the scheduled jobs are off. Due cancellations also have their own database job, `zella_cancellations_due` (every 15 minutes, `zella_cancel_due_batch(200)`, at most 200 businesses a run, oldest first; owner decision E11, 1 Dec 2026, `sql/zella_cancellations_job.sql`), created switched off until the owner switches it on (ARC-5, SCL-2); the page open path stays as the fallback. The page is a desk (owner decision 1 Dec 2026): stage chips and a compact list, and on screens 1,100 px and wider a preview of the business the admin chooses, with its journey and one next step worked out from the server's go live checks (`web/src/business/journey.js`); the business page shows the same. Write buttons show only to roles with the permission the server checks. A live business's AI receptionist sections are edited on its page, never through a second write path: each section's form reads the step with `setup_load` and saves the whole step through setup's own `setup_save_receptionist` or `setup_save_operations` (same edge checks, database function, audit row and live receptionist sync; `web/src/wizard/stepSaves.js` builds the body for setup and the page alike; owner, 16 Dec 2026) | `businesses.view/manage` |
| REQ-ADM-03 | **Create Business** | §18.6 | `businesses.manage` |
| REQ-ADM-04 | Users & platform roles | manage platform staff | Zella Voice owner |
| REQ-ADM-05 | Plans & offers | one page, Plans and offers, seven tabs (owner, 20 Dec 2026): the published price list is the only source of plans (no shared plans); every discount and every offer waits for an approver who is not the requester (`zella_offer_needs_approval` is always true) | `billing.view` to read; changes by their own permission (`plans.manage`, `billing.manage`, owner only for offers and the price list) |
| REQ-ADM-06 | Billing | subscriptions, failed payments, credits | `billing.*` |
| REQ-ADM-07 | **AI and phone** (one area, owner decisions AP1 and AA16, 2 Dec 2026; §18.5b; in the UI Kit with six tabs since 20 Dec 2026) | Today, Numbers, Receptionists, Calls, Quality and Switches in one sidebar item (provider health, rates and errors on the Providers page, REQ-ADM-08; Today keeps a Providers status card): buy, assign, move and release numbers, caller-ID and texting registration status, assistants, calls and the per-call explainer, call samples, emergencies, provider health and (owner and partner only) rates, live switches | `businesses.view` to read; each action's own rule in the database |
| REQ-ADM-08 | Provider keys (Settings) | the provider keys only, as "Added" or "Not added" (never the values); provider health and test results moved into AI and phone (AP1), then to the Providers page (16 Dec 2026; AI and phone keeps a status card on Today). Since 16 Dec 2026 also the **Providers** page, its own menu item (owner, 14 Dec 2026): every outside service Zella Voice reads a key for, its keys as Added or Not added, health while checks are on, its switches, the owners' voice cost estimate, and links to where each is changed; read only, `businesses.view` (`web/src/admin/ProvidersPage.jsx`, `web/src/admin/providers.js`) | `integrations.manage` |
| REQ-ADM-09 | Automation queues | queue depth, oldest due, stuck queues, dispatcher state, dead letters, retry; on Operations, Health (queue, scheduled jobs, n8n) and Automations (runs, failed runs, retry) since 20 Dec 2026 | ops |
| REQ-ADM-10 | Outgoing call attempts (cross-business) | spot carrier rejections and anomalies | ops |
| REQ-ADM-11 | Failed messages | cross-business failures, on Messaging, Delivery (owner, 20 Dec 2026: texts and emails in one list); a customer's number and email address come masked from the database; Send again with a reason | `businesses.view` to read; Send again `comms.manage` |
| REQ-ADM-12 | Spam & abuse | incidents, global rules. Since 20 Dec 2026 in the UI Kit (owner approved mock-up): four tabs (Overview, Incidents, Protection by business, Rules; Rules holds the platform defaults, the global block rules and the spam automation), the old tab names open Rules; an incident opens in a side panel; each platform defaults card saves only its own values over the saved policy (one `spam_admin_policy_save`, so two cards never overwrite each other's unsaved edits); same reads, actions, permissions and reasons. Block everywhere (owner, 20 Dec 2026) really blocks: after a confirm with a reason, the page sends only the incident's id to `spam_admin_incident_block` (owner-provision-business, `security.manage`), which reads the full sender on the server and adds the platform block rule (`source` incident, `incident_id`); it is idempotent (a live rule for that sender on that channel or every channel is returned, with no second audit row), writes `platform.spam_incident_blocked` without the value, and the full sender never reaches the browser (a rule made from an incident shows masked in the Rules list) | `security.*` |
| REQ-ADM-13 | Support | tickets (categories from a fixed list, checked by the edge function and the database; a reply waits 10 seconds with Undo), audited read only access to a business from an open ticket (transcripts and customer contact details with phone numbers masked to their last 4 digits, never recordings; 2 hours, a reason, two step sign in, the owners emailed; `zella_support_access_*` called as the signed in admin) | `support.manage` |
| REQ-ADM-14 | Audit logs | every privileged action; filters (business, action, person, dates, record) with a (created_at, id) cursor; CSV export of at most 10,000 entries, itself audited (`audit.exported`). Since 20 Dec 2026 in the UI Kit (owner approved mock-up): the record filter is a list in words (no raw record id field; "Entries for this record" still filters by the record), an entry opens in a side panel (who, when, business, record, what changed in words, the raw record one click away; full screen on a phone), on a phone the filters fold behind a Filters button that says how many are on. **System changes hidden by default** (owner, 20 Dec 2026): the database trigger's automatic records (`privileged_insert`, `_update`, `_delete`, which name the table and fields but not the values) are left out of the list and the export unless `system: true` ("Show system changes") or that action is chosen (`access.ts` `applyAuditFilters`); nothing is deleted, and the export's audit row records the filter | `audit.view`; export also needs the owner or super admin role |
| REQ-ADM-15 | Monitoring & incidents | alerts, status page incidents; on Operations, Health; every incident change needs `support.manage`, checked in the database (owners always pass) | ops |
| REQ-ADM-16 | Platform settings & kill switches | live switches per channel, per business override, maintenance mode | Zella Voice owner |
| REQ-ADM-17 | Industry configuration | presets, policies, safety lines, defaults. Since 20 Dec 2026 in the UI Kit (`web/src/admin/industries/`): every industry as a card, then its page with tabs; launch status (`zella_admin_industry_status_set`) and safety lines (`zella_admin_industry_safety_lines`, `_save`) are changed only by a Zella Voice owner with a reason, a regulated industry also needing a legal review tick (BIZ-8, REQ-IND-09), audited; its CRM's dashboard and parts (`zella_admin_industry_dashboard_set`, `zella_admin_industry_part_set`, D-366, §18.4a.7) with a reason, audited; other changes stay direct (REQ-IND-02 and REQ-IND-04 versions not built yet, owner 20 Dec 2026) | `businesses.view`; changes `platform.configure`; launch status and safety lines a Zella Voice owner |
| REQ-ADM-18 | Growth (prospects, demos) | Zella Voice sales pipeline. **Later (owner, 16 Nov 2026): not before launch**; no page, menu item or permission until then | `growth.manage` (later) |

**REQ-ADM-02 one business's page (owner, 20 Dec 2026):** the header card, then one row of tabs across the top under it,
with thin lines between the groups (Run it, Set up, Money). Support tickets are inside "Activity and support" (the old
support tab address redirects); its changes and Support access still need `audit.view`. Billing offers no admin plan
change (D-290). A business has one active owner, enforced in the database (`sql/zella_one_active_owner.sql`,
`ONE_OWNER_ONLY`, built, not applied).

**What a support ticket says needs `support.manage` on every read (audit of 25 Dec 2026; `TEN-6`, `SUP-1`; built, not applied or
deployed).** A ticket's subject and description are the business's own words. Support (REQ-ADM-13) reads them with `support.manage`;
every place those words are copied to asks for the same permission, and says so when it leaves them out, never with an empty state:

| Where the words are | Read by | Without `support.manage` |
| --- | --- | --- |
| The audit record: `business.request_<kind>` (`zella_business_request`) and `ticket.created` hold the subject | `audit_logs`, `audit_export` (REQ-ADM-14), `business_detail`'s activity | each field that may hold words says "Not shown. Needs Support access." and the entry is marked `ticket_words_hidden`; only status, priority, category, assignee, note added and reply added are sent as stored (`ticket_words.ts`). The answer says `ticketWordsShown` (a business's page says it once for its ticket list and its activity, `ticketSubjectsShown`; the export also `ticketWordsHiddenRows`). The record itself is never changed, and row security gives no admin a row of `audit_logs` |
| A platform alert of kind `support_urgent_ticket`, `support_cancellation_request` or `support_plan_change_request` | the bell (it reads `platform_alerts` itself), `alerts_list`, the alert email | since `sql/zella_ticket_subjects.sql` the trigger writes the business and the ticket's reference and marks the alert `meta.words = 'none'`, for every admin. An alert from before it (`zella_alert_ticket_words(kind, meta)` is true) is not rewritten: the policy `zella_ticket_alert_words` keeps it from a direct read, `zella_admin_alerts_left_out()` gives the bell the number kept back, `alerts_list` replaces its detail, and `zella_claim_admin_alert_email` hands its detail to no email |
| The business page's ticket list, Operations' integration requests | `business_detail`, `zella_admin_integration_asks` | #1021: the subject is not read, `ticketSubjectsShown` (the same rule as the activity above, `detail.ts` `ticketWords`); `requests_hidden` |

The screens say "You need Support access to see what a ticket says." (written once, `web/src/copy/ticketWords.js`; the server's permission and stand in once, `ticket_words.ts`). The parts land in the order edge
function, web app, SQL file: the policy keeps alerts from the bell, and only the new bell says how many, so it is there first and takes
the missing function as nothing left out; it says "All systems calm" only once that count has come and is zero (`bellPanelLeftOut`, `NN-11`).
`zella_admin_call_detail` sends a callback's reason as stored beside an outcome that goes through `zella_hide_phone_numbers` (D-292): the
reason is one of nine fixed words (`callbacks_reason_check`), and `tests/ticket_subjects/run.sh` fails if that check is ever loosened.

Owner decisions of 16 Nov 2026 on platform admin pages (§23.1a):
- **Growth (REQ-ADM-18): later**, not before launch.
- **One platform wide default receptionist script (AI-GLOBAL-PROMPT): later.** A default that rolls out to every
  business without overwriting a business's own script is not built before launch; each business keeps its own script
  (Create Business step 5, industry presets in REQ-ADM-17).
- **Weekly platform summary report for Zella Voice admins: yes.** Being built in `claude/weekly-admin-report`.

**REQ-ADM-02 detail data (one business):** `business_detail` (`owner-provision-business/detail.ts`) returns, beside the
setup data: the server's readiness ladder (`zella_business_readiness`), the latest plan (prices only with
`billing.view`), this period's balances from `billing_periods` and `allowance_buckets` (never
`zella_billing_overview`, which can open a period: opening the page writes nothing), the business's numbers (20),
unresolved alerts (10 and a count), the go live checklist (`zella_activation_report` and the latest test call, with
`businesses.manage`), call routing worked out like `zella_admin_routing_get`, what calls get
(`zella_assistant_delivery_status`, the 10 latest deliveries without caller data, 7 day not ready counts), each
member's last sign in and two step status (with `businesses.manage`), the activity total (with `audit.view`) and the
shared connection state (`zella_business_connections`, lane C's one definition of connected and live). Each
part reports `available: false` on its own when its table or function is missing, so one card never fails the page.

**REQ-ADM-02 audit rows (BIZ-17):** every setup and lifecycle action on a business records the state before
(`old_data`) and after (`new_data`). A business's contact fields are recorded by name only (`contact_fields_changed`)
and people's emails masked. Receptionist edits record `config_hash` before and after (what calls got; edits apply to
the next call, COM-04 option B). The before values travel to the audit builder on a Symbol key, which JSON leaves out,
so they never reach the browser. The nine setup saves are different: each writes its audit row in its own database
transaction, so a failed audit write rolls the data and the saved-step marker back with it (nothing is saved, no
`auditWarning`). For the actions that still audit from the edge after acting (the lifecycle actions and the rest), a
failed audit write never undoes the action (it has already happened): it raises an urgent `audit_write_failed` platform
alert (deduplicated per action) and the response carries `auditWarning`.
Suspensions, reactivations and cancellations are also recorded by the database trigger `zella_audit_privileged` on the
businesses row, so they are never unrecorded.

**REQ-ADM-02 verification documents (the Verification desk):** each business's registration and owner ID (and any
tax registration or professional license) are reviewed by a Zella Voice admin with `businesses.manage`, in the
database (`sql/zella_admin_documents.sql`, NN-6, ARC-2). `zella_admin_documents_page(p)` lists waiting (oldest first),
rejected, verified or all documents, or the businesses still missing a required one, for one business or all, in
pages of 25, 50 or 100, with exact totals for every filter and the oldest waiting upload (SCL-1, UX-1: no row cap
undercounts). Rows carry the business, its industry and identity, kind, file name, size, upload time, age, status,
reason, checklist and the last documents request, never file contents, paths or links: the file opens only through
`document_view`, a signed link that works for 60 seconds and is audited. `zella_admin_document_decide` verifies or
rejects one document only if its status is still the one the reviewer saw (STALE otherwise, under the row lock, so a
second reviewer never overwrites the first); verifying needs the three checks (the name matches, it is current, it is
readable), rejecting a reason of 10 to 500 characters. The checklist (`business_verification_documents.review_checks`)
and reason are stored with the decision and the `business.document_verified` or `_rejected` audit row (before and
after, no file contents) is written in the same transaction (DB-13). A rejected required document still counts as a
failed identity check on the owner's onboarding step (`zella_onboarding_document_rejected`). The edge actions
`documents_page` and `document_decide` (`owner-provision-business/platform.ts`) call both as the admin; the older
`documents_queue` and `document_review` stay for older web apps (DB-6). `document_review` (the setup wizard's owner
step, `onboarding.ts`) keeps its request and answer shape but decides through `zella_admin_document_decide` too, as the
admin, with the status the admin saw (new optional field `expectedStatus`; an older web app's request uses the status
read just now) and the checklist (new optional field `checks`); a verify without all three checks is refused
(CHECKS_INCOMPLETE) and the database writes the audit row. What still works for an older web app: a reject with a
reason of 10 to 500 characters; its Verify, which sends no checks, is refused (CHECKS_INCOMPLETE) until it is updated.
The edge never writes a decision itself: until the function
is applied, `document_review` is refused (NOT_INSTALLED, 503, nothing changed), so the status, reviewer, checklist and
audit row are only ever written together in that one transaction, every decision replaces the checklist (a decision
without one clears it), and a decision whose audit write failed rolled back with it and can simply be sent again (I8;
owner decision on PR #167). "Ask for a new copy" is the existing
`document_request` (`zella_request_documents`): it asks for the missing required documents (a rejected one counts),
once a day per business, with the generic email S4; it carries no reason and doesn't cover optional kinds. Built, not
applied.

**Live risk fixes, 2 Dec 2026 (ADMIN_GAPS #1, #3, #7, #8, #10; each built, not applied):**
- *Second person on documents* (`sql/zella_document_second_person.sql`, SEC-18, B3): a trigger on
  `business_verification_documents` refuses a decision by the uploader (SECOND_PERSON_REQUIRED) on every path, the old
  `document_review` action included, and a same-status decision too (a rejected document rejected again); only the
  update that records a first approval is not a decision. For a regulated industry (`industries.regulated`) verifying takes two different
  admins: the first "verify" is recorded as a first approval (`first_verified_by`), the second verifies; one admin may
  reject, which clears a first approval on every path (the old edge action too, and on a document already rejected). The desk says "First approval recorded" from the answer, never "Verified". Its rollback clears a first approval still held (an audit row
  `business.document_first_approval_cleared` keeps who approved), since the writers it restores don't clear one.
- *Industry launch gate* (`sql/zella_industry_launch_gate.sql`, BIZ-8): a trigger on `businesses` lets a business be
  created in, or moved to, only a `launched` industry, or a `pilot` one when the business has `industry_pilot`
  (set by a platform admin with `platform.configure` and two step sign in, at creation with a reason or by
  `zella_admin_business_pilot_set`, audited). Applying it launches every industry except the regulated ones (L7), on
  the first application only: a rerun launches nothing; healthcare and dental stay `not_launched` until HIPAA, legal, financial
  services, insurance and childcare until legal review.
- *Transfer and fallback numbers* (`sql/zella_transfer_numbers_us.sql`, D3, AI-14): a trigger on `ai_agent_configs`
  refuses a new or changed number that isn't a US number (`zella_us_destination_problem`: international, Canada, the
  Caribbean, Bermuda, 456 and premium 900 or 976 are refused); numbers saved before are not rewritten (DB-5), and
  `zella_admin_routing_save` checks a number only when it is new or changed, so other routing edits still save.
  `zella_us_e164` accepts valid US numbers only (L8): it never reads another country's number as a US one (a plus
  sign anywhere but first is refused), so at call time a saved non-US transfer or fallback number stops working and
  the caller gets the message-taking fallback. `zella_normalize_e164` is unchanged: inbound number matching, number
  registration and on call phones keep it (on call policy is a follow up for the owner).
- *Closed days* (`sql/zella_closures_local_day.sql`, DB-10): the receptionist's closures come from
  `zella_brain_closures(business, at)`, in the business's own date.
- *Honest numbers* (`sql/zella_honest_numbers.sql`, NN-11): no answer rate before a completed inbound call; Missing
  routing reports how many receptionists it checked; Messaging's Sent counts provider accepted messages; the bell's
  count is a count query, not the length of its 40 row list.

**REQ-LC-19 audited support access (admin Business page):** each open of a business writes one `business.viewed`
row per admin and business in 30 minutes (`VIEW_DEDUPE_MINUTES`). People's emails and connection
accounts are masked on the page and callers' numbers are never shown (D-292); `business_contacts_reveal` (`businesses.manage`) needs a reason of 10 to 300
characters, writes `support.contacts_revealed` (reason and field names, no values) first and reveals nothing if that
write fails; it reveals emails and connection accounts, never callers' numbers (D-292). Both actions stay out of the business's Activity list and appear in its Support access list for
`audit.view` holders. Gap: `setup_load` (the wizard's read, `businesses.view`) still returns the owner's email
unmasked. The Businesses desk's preview reads `business_detail` too, so it records the same view: it loads only for a business the admin chooses (never one picked automatically), and only once the choice has settled for 400 ms, so rows passed over with the arrow keys are not recorded.

**REQ-LC-19 two step reset for a business member (identity check):** before an admin removes a member's two step
sign in (`member_mfa_reset`, `businesses.manage`), they confirm who is asking: the request comes from the member's
own email address on file (or the business owner's, for a member of their team), and the admin calls back the
business phone number on record, never a number given in the request, and confirms the member's name and role. The
admin ticks "I checked who is asking" and gives a reason (10 to 300 characters). The audit row
(`member.mfa_reset`: who, the reason, the number of authenticators) is written first; if it can't be, nothing is
removed. Only that person's verified authenticators are removed, never a Zella Voice admin's (those are reset through
Users & access), never the acting admin's own, and never for someone who also belongs to another business (their
authenticator protects that business's sign in too; lane E default, owner can change). A fresh admin code (ACC-19) will be required in front of it once
built. Built, needs the owner's approval of this procedure before deploy.

**REQ-ADM-21 One definition of connected, answering and live:** every admin page that says whether a business's
phone, voice, calendar or leads are connected, whether its receptionist is answering, or whether it is live reads it
from the database (`zella_business_connections(p_business_ids uuid[])` per business, at most 1000 ids per call, and
`zella_connection_counts()` for totals; `businesses.view` or server code). No page works it out from its own tables.
Answering (a served call in the last 7 days) is never folded into live. Email is "not tracked" until there is a mailbox
connection. The states are defined in `docs/PRODUCT.md` §9.1.
What calls actually got (`assistant_deliveries`) is read by admins through `zella_admin_agent_deliveries_summary(uuid[])`
and `zella_admin_agent_deliveries(uuid, integer)` (`businesses.view`), aggregated in SQL.

**REQ-ADM-20 Access states:** loading, authorized, unauthorized (signed out, MFA needed, no permission) and failed
(couldn't check; grants nothing). A refusal always applies; a failed background refresh keeps the current view.

**REQ-ADM-21 One shared admin presentation layer:** every admin page builds its tables, status badges, buttons, KPI
cards (`Metric`), filters and settings rows from the shared components in `web/src/admin/adminOps.jsx` and
`web/src/settings/SettingsKit.jsx`, and every pop-up (side panel, dialog, phone sheet) from the one pop-up system in
`web/src/ui/` (owner decision MA3, REQ-ADM-22), styled in `web/src/styles/components.css` with design tokens only (REQ-WEB-06). One
tone map gives every status word the same badge colour on every page. The shared helpers show an empty or not set value as one small
en dash, "–" (owner decision D-317, 20 Dec 2026: `EMPTY` and `orDash` in `web/src/lib/format.js`, `EmptyValue` in
`web/src/admin/adminOps.jsx`, which gives it a spoken name such as "Not set", "Never" or "Not available"), never blank
or "None"; a value that failed to load says so in words with Try again, never the dash (`UX-1`), and sentences keep
their own words ("Never checked", "No calls yet"); times, counts, lengths and phone numbers go through
`web/src/lib/format.js`. A page adds only its own layout on top. The
components and their rules are listed in `docs/DESIGN_SYSTEM.md`. Every admin page uses it
(20 Dec 2026; `web/tests/adminEmptyValue.test.mjs` fails on a new hand typed empty word on an admin page, with the
few real states, such as a zero discount, listed in it), and
`SettingsKit.jsx`'s `when` and `money` keep "None" because they are also used inside sentences (its `Facts` keeps
"None" too: the settings kit is shared with the business app, and the dash is for admin pages).

**REQ-ADM-22 One pop-up system (owner decision MA3, 2 Dec 2026):** every admin pop-up is `Popup` in
`web/src/ui/Popup.jsx`: side panels (narrow 480 px, wide 940 px with a live preview column), dialogs (460 px, or 560 px
when they list changes) and, below 760 px, a phone sheet with a drag strip. One header band in a context tint (business,
AI and phone, calls, verification, money, calm or danger), an optional step tracker, a scrolling body and a sticky
footer. Its visual parts are in `web/src/ui/PopupParts.jsx`; confirms are `ConfirmPopup` in `web/src/ui/ConfirmPopup.jsx`,
whose presets (`GuardConfirm`, `ReasonConfirm`, `IncidentConfirm`, `ActionConfirm`, and the admin's settings `Confirm`)
keep each confirm's own rules: what is required, when the action waits, what an error says and whether it closes. The
pure rules (sizes, tints, which control takes focus, what Escape does, the typed word, the step words, the icon for a
fact, the brand's no break space) are in `web/src/ui/popupLogic.js`, unit tested in `web/tests/popupLogic.test.mjs`.
Focus moves to the first field, or to the safe button of a danger dialog; Tab stays inside; Escape and the scrim close
the top layer only (one stack shared with `useDialogFocus`), open the unsaved guard first when there is unsaved input,
and do nothing while saving; focus goes back to the opener. Every Back, Cancel or Go back that closes a pop-up goes
through the same guard (`CloseButton`), and a confirm's own fields are disabled while it saves. While a pop-up stays
open, what happened is shown inside it (the Verification desk's Ask for a new copy and a decision whose answer was
lost); the page's notice is for a change that closed it. A pop-up changes only the look: every server call stays
with the page that opens it. Inside the admin (`AdminPopups` in `web/src/ui/popupContext.js`) the settings `Confirm`
uses it; the business CRM keeps its own approved pop-ups (`Modal`, `BottomSheet`, the booking and spam incident panels,
the notification bell, its settings confirm), unchanged. GuardDialog, IncidentDialog, ActionDialog, ReasonDialog,
Drawer, the Verification desk's RejectDialog and the wizard's UnsavedDialog were replaced and removed.

**REQ-ADM-23 Top tabs (owner decision MA6, 2 Dec 2026):** no admin page has a second sidebar. The shared shell
`TopTabs` in `web/src/ui/TopTabs.jsx` (rules in `web/src/ui/topTabsLogic.js`, unit tested in `web/tests/topTabs.test.mjs`;
styles `web/src/ui/topTabs.css`) puts a header band in the context's tint and one pinned row of grouped pill tabs, or the
setup stepper, above content at the full width; it compacts after 48 px of scroll and returns under 8 px, folds Edit
setup and Refresh into Manage when compact or on a phone, and uses the WAI-ARIA tabs keyboard (`tabKeyTarget`, always
horizontal). Used by one business's page (`BusinessDetails.jsx`; `business/sections.js` keeps the groups and hints), the
setup wizard (`CreateBusinessWizard.jsx`, steps from `wizard/groups.js` railGroups), the price list
(`admin/PriceList.jsx`), plan detail (`admin/PlansHome.jsx`) and Industry configuration (an industry picker). The
admin's Settings no longer uses `SettingsWorkspace` (deleted 24 Dec 2026, when the CRM's Settings got its tabs, D-385): since 20 Dec 2026 it is the
owner's UI Kit settings page, a side menu of six sections and settings cards (`web/src/settings/kit/`, owner), with no
change to any read, write or server check. `PillTabs` and
`PillNav` restyle the rows that were already tabs (AI and phone, Security and abuse, `adminOps.jsx` Tabs). Layout only:
no read, write or server call moved. One read was added on the business page: the Billing tab's badge reads
`zella_admin_business_billing` (the Billing tab's own read, `billing.view` only) and shows its standing word only for
Payment failed, Read only, Paused or Suspended (`billingHint` in `business/sections.js`; UX-1), replacing the old "No
plan" guess from `business_detail`. A refresh keeps the last answer behind the badge while it loads; a read that
fails shows "Not available", never no badge. The platform Overview's Refresh also reloads the Locations pilot's card
(`usePilotLocations`), and a pilot list that can't be read shows as not available with Try again, on the Overview and
on the Businesses desk.

### 18.5a Guarded admin changes (owner decisions C2, D2, E4, AA1, AA2, AA12 to AA14, 2 Dec 2026)

```mermaid
flowchart TD
  subgraph ON["Turn a live switch on (AA2, AA13)"]
    a1["An owner asks, or another admin<br/>with platform.configure"] --> a2["The other owner says yes<br/>(both owners when another admin asked);<br/>nobody approves their own request"]
    a2 --> a3{"Both yeses still count?"}
    a3 -- no --> half["Half approved: nothing changes"]
    a3 -- yes --> on1["Switch on, audited"]
  end
  subgraph OFF["Turn a live switch off (AA12)"]
    own["An owner decides to stop it"] --> b1["An owner alone: typed OFF and a reason"]
    b2["Another admin asks to stop"] --> alert["Urgent platform alert to the owners"]
    alert --> b1
    b1 --> off1["Switch off at once, audited;<br/>a waiting request to turn it on is cancelled"]
  end
  on1 --> live(["The channel acts in the real world"])
  off1 --> dry(["Dry run: records what would have happened"])
```

Built and tested on an isolated copy, **not applied** (docs/SCHEMA_STATUS.md). The database decides each rule; the
admin screens only ask (NN-6). Writes the API roles (`service_role`, `authenticated`, `anon`, `authenticator`) send
straight to the tables are refused by guards; the functions below run as the database owner.

| Change | Who | Database |
|---|---|---|
| Add an admin | A Zella Voice owner. A new admin is **Read only admin** by default. **Super admin** needs a typed reason, recorded in the audit (`admin.super_admin_granted`). | `zella_admin_access_set`, `platform_admins.role` default `read_only_admin` (`sql/zella_admin_access_safety.sql`) |
| Who approves (AA1, replaces R1) | **An owner (either of the two owners), nobody else.** The partner is data: at most one active platform admin who is not a Zella Voice owner (a partner later made an owner counts as an owner only, so two owner accounts never fill both places), named, changed or cleared only by a Zella Voice owner with a reason (`admin.partner_set`, `admin.partner_cleared`; fresh authenticator code). Never seeded. The partner can't be made a Zella Voice owner (`zella_platform_partner_guard` on `platform_admins`, `PARTNER_IS_OWNER`): the owner clears or changes the partner first, under the same lock as naming one. `platform_admins.can_approve` no longer makes an approver and can't be set (`PARTNER_FUNCTION_REQUIRED`); the column stays unread until a later contract step. | `zella_platform_is_approver(user)`, `zella_platform_approver_kind(user)` (`owner`, `partner` or null), `platform_partner`, `zella_platform_partner_set`, `zella_platform_approvers`; `zella_actor_is_approver` asks `zella_platform_is_approver` (`sql/zella_platform_approvers.sql`) |
| Make an admin a Zella Voice owner; change what a restricted role may do | An owner asks with a reason; an owner (either of the two owners), who did not ask and is not the person it is about, approves. Applied in the same transaction; 7 days to decide, then closed as expired before a new request for the same person or role. The list reads for `security.view` or an approver. | `platform_access_requests`, `zella_access_request`, `zella_access_decide`, `zella_access_cancel`, `zella_access_requests` |
| Turn a live switch **off**, or put one business in **message only** | **An owner (either of the two owners)** alone, the typed word OFF and a reason (AA12). Other admins with `platform.configure` or `platform.on_call` **ask to stop**: one open ask per switch, an urgent platform alert for both (`live_switch_stop_asked`); switching off closes it, or an owner (either of the two owners) dismisses it with a reason. Switching off cancels a waiting request to turn the same switch on, also when it already was off. Asking to stop, switching off and the rollback take one lock before reading anything (before any read of `platform_admins`, so none of them waits on the rollback's trigger drop in the other order), so no ask stays open for a switch that is already off, or hidden after a rollback. | `zella_live_switch_off`, `zella_live_switch_ask_stop`, `zella_live_switch_stop_dismiss`, `live_switch_stop_asks`; `live_switch_catalog` (17 switches; payments and retention purges keep their own owner paths); `business_message_only` (`sql/zella_live_switches.sql`, `sql/zella_platform_approvers.sql`) |
| Turn a live switch **on**, or return a business to full service | **The two owners, both** (AA2, AA13). One asks and the other approves; when another admin asks (`platform.configure`), both approve. Until both have said yes the request is half approved (`waiting_for` names who is missing) and nothing changes. Nobody approves their own request or approves twice. A yes counts only while its giver holds the role they gave it in, and a partner's only from their current appointment: a former partner's yes, or one from before being named again, no longer counts, and that person may say yes again in their new role. Asking is the asker's yes only if they were an owner (either of the two owners) when asking. With no partner named nothing can be switched on (`PARTNER_NOT_SET`). A decision locks `platform_partner` (shared) and the voters' admin rows, so a partner or role change can't slip between the count and the switch. Typed word ON; 2 days to decide. | `live_switch_requests`, `live_switch_approvals`, `zella_platform_vote_counts`, `zella_platform_partner_named`, `zella_live_switch_request_on`, `zella_live_switch_decide`, `zella_live_switch_cancel`, `zella_live_switches` |
| Change an AI model setting | A value from the owner kept allowed list (`ai_model_choices`, starting with the stored values), asked for with `ai.configure`; applied only when a Zella Voice owner who did not ask approves **and** the latest recorded evaluation run for that value passed (`NEEDS_PASSING_EVAL` otherwise). No evaluation runner exists yet, so no change can apply. | `ai_model_eval_runs` (written only by `zella_ai_model_eval_record`, for the future runner), `ai_model_change_requests`, `zella_ai_model_request`, `zella_ai_model_decide` (`sql/zella_ai_model_gate.sql`) |
| Choose one business's AI model | A Zella Voice owner (the owner or the partner) picks, with a reason, a model from the same allowed list whose latest evaluation passed, or the platform default; audited (`business.ai_model_set`). The next call uses it; a model that leaves the list or fails a later evaluation stops being used at the next call. Other admins with businesses.view read it (owner, 14 Dec 2026, D-295). | `business_ai_models`, `zella_business_model_effective` (read by `zella_assistant_config`), `zella_business_model_get`, `zella_business_model_save` (`sql/zella_business_ai_model.sql`, built, not applied); the AI model card on the business page (`web/src/business/ModelCard.jsx`) |

**AI language model names live in settings, not in code (`AI-19`, `REL-11`).** Every AI language model id is
configuration data in `platform_settings`: `voice_llm_model` for the phone assistant, and `call_intel_model`,
`knowledge_ai_model`, `review_ai_model` and `spam_ai_model` for the background AI steps. New code, workflows, tests and
docs write none. Kept on purpose: `sql/baseline/*` (production's snapshot) and the applied migration files (history,
owner decision of 5 Dec 2026, `DB-7`). Without the setting the database claims no AI work
(`sql/zella_model_defaults.sql`), so nothing guesses a model; today that is **silent**: no alert says a live AI feature
has no model (open problem in `docs/MEMORY.md`). The n8n draft and summary steps also refuse a claimed item that comes
without a model, with a clear error the Failure Alert turns into a platform alert, but the database does not hand such an
item out. The list of language models the voice provider offers is the setting `voice_llm_vapi_models` once
`sql/zella_voice_model_list.sql` is applied (not applied yet; until then production's `zella_assistant_config` writes
that list in its body). A missing, empty or malformed list stops the assistant with a problem; it never lets any model
through. Not covered yet (`AI-19` gap, open problem in `docs/MEMORY.md`): the same function still writes the speech
catalogs (the transcriber model and language lists, the text to speech model list and the checked provider names). The
repository setting `.claude/settings.json` turns off Claude Code's automatic attribution line, which named a model.

**Message only** (`zella_message_only`): the receptionist answers and takes messages, emergencies and transfers work;
`zella_setup_disabled_tools` adds the booking, appointment change, caller update and follow up tools; `zella_prepare_sms`
and `zella_prepare_email` refuse with reason `message_only`; a due automatic callback goes to `needs_review` (a person
calls back; one for a do not call customer still closes as `do_not_contact` first) and a due follow up call is skipped with outcome `message_only`. Edge actions: `safety.ts` in
`owner-provision-business`; screens: Users and access, Platform roles, System configuration (Live switches), AI
providers. Asking for or deciding a second person's change, switching on, naming the partner and changing a model need
a fresh authenticator code; switching off and asking to stop do not. The approvers read (`platform_approvers`), the
access request list (`access_requests_list`) and deciding a live switch (`live_switch_decide`) or an access request
(`access_request_decide`) pass the edge for their permission, or for an owner (either of the two owners) whatever their role
(owner decision, 4 Dec 2026: the two owners approve whatever their role; `APPROVER_ACTIONS`, asked of
`zella_platform_is_approver`), exactly as their database functions admit. The server key can still write a listed switch
**off** straight to `platform_settings` (the spam automation page does); that path is outside AA12 and is listed as an
open question for the owner in `docs/SCHEMA_STATUS.md`.

**Invitation emails switch** (#169 rebuild R6; owner decisions D-113, D-145, D-146 of 5 Dec 2026; `NN-3`, `ARC-8`):
`auth_invite_emails_live` is a normal live switch in the list above (two owners on, one off), added switched off by
`sql/zella_invite_email_gate.sql` (built, not applied). Every business invitation email asks
`zella_invite_email_gate(invitation, actor)` (server only) before it would call Supabase Auth: `staff-invite` (the
business app's team invitations; asked after its refusals and before its email-send limits, so a press while off
counts nothing against them, and once more right before the email is handed to Auth, the dispatch boundary: a
switch-off before it is honored, one after it can't recall an email Auth already has; CodeAnt on #704; the owner's
invitation, at Finish setup and Send again, asks it again the same way after its claim and gives the claim back when off) and `owner-provision-business` (the owner's invitation at Finish setup and Send
again). While the switch is off the gate records `invitation.email_dry_run` on the invitation's business (who, the
role, never the address, `PRV-7`) and the sender sends nothing: the invitation stays saved as it was, never marked sent,
Finish setup still finishes and turns the business on, and the screens say so with one label, "Saved, not emailed"
(D-145; screen team on #704): the admin People tab's Invitations card says "Invitation emails are off. Invitations are
saved, not emailed." while the switch is off (read from `live_switches`), its rows read "Saved, not emailed" for an
invitation still pending, and its Send again (D-168) opens a pop-up while the switch is off (D-187): "Invitation emails
are off", nothing was sent or changed, the invitation's current expiry, and, for a Zella Voice owner, Open Switches (AI
and phone, Switches; never turned on from there, `NN-3`), for any other admin who can turn it on; while on, the Send
again pop-up says what will happen and its chip reads "Invitation emails on"; when the page's switch read was unknown
or stale and the server answers that the resend was held, the same off pop-up opens; a finish with emails off is
recorded as finished (never failed), whatever an earlier attempt left on the invitation; the Create business done screen says the owner hasn't been emailed and where the switch
is (AI and phone > Switches); Settings, Business onboarding shows "Saved, not emailed" instead of Missing; the business
app's Team page adds "not emailed yet" to a pending row and, after Invite or Send again, says "Zella Voice hasn't turned
invitation emails on yet" (a business can't turn it on, so the switch is never named there). On the Team page Send
again goes through `zella_resend_invitation`, which since D-187 (owner, 5 Dec 2026) checks the switch right after its
authorization checks and before anything else, under the switch's own lock taken shared (a switch change waits for
it, so the two can't race): while off it refuses `INVITE_EMAILS_OFF` and changes nothing (no 14 more
days, no invitation limit counted, no email) and the page shows a pop-up that never names the switch ("Zella Voice turns
invitation emails on; your business can't"). Since D-199 (owner, 5 Dec 2026) it changes and counts nothing even while
on, and the Team page no longer calls it: Send again is one request to `staff-invite` (`resend: true`), which asks the
switch, looks the person up and then runs Send again's checks, limits and re-dating in the server only
`zella_staff_invite_resend(invitation, actor, send limits)` right before the email: the actor's role in the invitation's
own business, the switch under its lock (off: `INVITE_EMAILS_OFF`), the 10 minute wait, the business's invitation limits
and `staff-invite`'s email limits, then the re-dating, all or nothing. So a switch-off after the press changes nothing,
counts nothing and records nothing (D-187). `sql/zella_invite_email_gate.sql` changes `zella_resend_invitation` in place
at one fixed place, accepting only main's four versions of it (archived for the rollback). The owner's Send again
changes nothing while off. With the switch off, a missing `ZELLA_APP_URL` doesn't stop either sender (only an email needs
it). A gate that can't be asked sends nothing
(fails closed). The switch stays off only until launch, when the owner turns it on once (D-145). Zella Voice's own admin
invitations (`admin_invite`) never ask it and always send (D-146).

**Message only and contact hours together** (messaging safety order, owner approval 4 Dec 2026; `COM-1`, `COM-3`,
`ARC-8`, `NN-3`, `NN-8`): `sql/zella_live_switches.sql` and `sql/zella_contact_window.sql` (§9.3 item 7) both change
`zella_prepare_sms`, `zella_claim_callbacks` and `zella_claim_followup_calls`. Live switches is applied first and
contact window on top; contact window refuses on production's version of the three ("apply
`sql/zella_live_switches.sql` first") and its rollback puts live switches' version back exactly. #727's stop line
(`sql/zella_sms_stop_line.sql`) deploys before all three (owner decision D-258, 7 Dec 2026): live switches accepts
#727's `zella_prepare_sms` too, as an exact pair (`a5e0c67e` becomes `4724dbb5`, the same function #727 makes of live
switches' version), so the stop line and message only both hold whichever came first.
`sql/zella_texting_sender.sql` (REQ-COM-ISO-06, owner decision D1, `COM-11`) changes `zella_prepare_sms` too and goes
third, on contact window's version: it refuses on production's or live switches' version, naming the file to apply
first, and its rollback puts contact window's version back exactly (`docs/admin/DEPLOY_ORDER.md`). With all three
applied the checks run in this order, so every rule holds at once:

| Function | Order of checks |
|---|---|
| `zella_prepare_sms` | business unknown or suspended; **message only** (`message_only`); plan gate; **the business's own sender** (`no_own_number`, `texting_registration_not_approved`; with the texting sender applied); customer; **consent and opt-out** (`no_consent`); phone; marketing switch; **contact hours** for marketing (`outside_contact_hours` with `retry_at`, the text moved by `zella_skip_followup_task`, or `no_allowed_time`); template. Allowed with `live` false while `sms_live` is off: the worker records a **dry run**. The answer's `from` is the business's own number, never the shared `sms_from_number` (with the texting sender applied). |
| `zella_claim_callbacks` | business inactive; **do not contact or call opt-out** (cancelled, `do_not_contact`); **message only** (`needs_review`, `message_only`: a person calls back); **contact hours** (moved to the next calling window, or `needs_review` `no_allowed_time`); then handed over |
| `zella_claim_followup_calls` | business inactive; **message only** (skipped, `message_only`); **consent and do not contact** (moved to a text or email the customer allows, else skipped `do_not_contact`); **contact hours** (moved, or skipped `no_allowed_time`); then handed over |

Message only, a missing sender and an opt-out each stop the contact on their own; whichever is checked first only
names the reason. Tests: `tests/messaging_safety_order/run.sh`.

Contact window on top of #727 and #725 (owner decision D-258, 7 Dec 2026): #725 (`sql/zella_callback_customer.sql`) is
applied and #727 (`sql/zella_sms_stop_line.sql`) deploys before the messaging safety order, so contact window also
accepts #727's `zella_prepare_sms` with live switches' check (`4724dbb5`) and #725's `zella_create_callback`
(`da0bf254`). On those it makes its own change by exact edits (the marketing window; the calling window and the words
"Zella Voice") and checks the result: `57a87a76` and `3a3e563f`, exactly what #727 and #725 make of contact window's
own versions, so the stop line and the callback key stay whichever came first. Its rollback puts the archived version
back (md5 checked against its pair); #727's, #725's and live switches' rollbacks refuse while it sits on top. Tests:
`tests/contact_window/after_stop_line.sh`.

### 18.5c Two owners (owner decision D-80, 4 Dec 2026)

Zella Voice has two owners, the owner and the partner, with exactly the same platform rights. Built and tested on
isolated copies, **not applied** (`docs/SCHEMA_STATUS.md`); deploy order in `docs/admin/DEPLOY_ORDER.md` ("Two owners").

- **One rule (ARC-7).** "A Zella Voice owner" is `zella_platform_is_approver(user)`: the active `zella_owner` role account
  or the active partner (`platform_partner`, §18.5a). The shared checks ask it, so every caller does:
  `zella_is_zella_owner()`, `zella_admin_can`, `zella_actor_can` (an owner holds every platform permission, including
  `admins.manage` and `roles.manage`) and `is_platform_admin()`. Checks written against the role itself ask it too
  (`sql/zella_partner_equal_owner.sql`: data retention, recording policy, legal holds, purge runs, refunds, exports,
  draft deletion, the setup voice, admin alert emails, admin access, access requests, the partner seat;
  `sql/zella_partner_equal_owner_pending.sql`: AI models, plan approvals and the discount limit, offers, staff notes,
  setup saves, business email, the billing timeline, each once its own file is applied).
- **Two-person rules stay two people.** Switching a live switch on needs one yes from each owner (unchanged, §18.5a); the
  partner can never also hold the owner role (`PARTNER_IS_OWNER`), so one person never fills both places. Nobody approves
  their own request: offers (the other owner now counts the partner), number orders, AI models, exports, access
  requests, and purge runs.
- **Purge runs (owner decision, 4 Dec 2026).** A data deletion run is approved by one approval from a Zella Voice owner
  who didn't ask: an admin asks (either owner, or an admin with `security.manage`), and one owner who didn't ask approves.
  The asker is refused (`OWN_REQUEST`). An admin who isn't an owner may ask, never approve (`OWNER_REQUIRED`), so their
  run still needs an owner. This replaces the earlier two-approver rule; the approving owner runs it. A run an owner half
  approved under that rule is completed by one approval given now by an owner who didn't ask, including someone whose yes
  is already recorded in either place; a recorded yes never counts by itself (review 6194759454).
- **Removing or demoting an owner needs both owners.** Deactivating, demoting or deleting either owner, and clearing or
  replacing the partner, is a `platform_access_requests` row of kind `owner_change` (`target_role` `deactivate`,
  `clear_partner`, or the owner role account's new role). One owner asks (about the other, or about themselves); the
  other confirms in `zella_access_decide` (the owner it is about may confirm; the asker never does; the confirming owner is
  checked again after the owner removal lock, so one removed meanwhile is refused); audited `admin.owner_changed`. Doing it directly is refused: `zella_admin_access_set` and `zella_platform_partner_set` answer
  `OWNER_CHANGE_NEEDS_REQUEST`, and the trigger `zella_owner_change_guard` refuses an API role's direct write. Naming a
  partner while none is named stays one owner's action.
- **Keep an owner.** `zella_keep_an_owner_trg` counts both owners; `zella_keep_an_owner_partner` refuses clearing the
  partner when no other owner is left (`LAST_OWNER`). Every removal takes the turn `zella_keep_an_owner_turn` takes first.
- **Rollback (review 6194759454).** `sql/rollback/zella_partner_equal_owner_rollback.sql` refuses, changing nothing, while
  no active admin holds the owner role (`ROLLBACK_NO_OWNER_ROLE`: the earlier functions let in only that role) and while
  a purge run approved by one owner waits to run (`ROLLBACK_ONE_APPROVAL_RUN`: the earlier executor runs any approved
  run). If an `owner_change` request was ever made, its rows and the widened constraint that allows them are kept, a
  documented exception to an exact restore (`sql/rollback/README.md`).
- **Screens ask, never decide.** `owner-provision-business` asks the rule once per request (`owner_flag.ts`, fails closed;
  only while the function is missing does the earlier rule, the owner role, apply) and every owner-only check compares
  that flag. `me_admin` and `admins_list` return it as `platform_owner`; the web app reads it (`web/src/lib/platformOwner.js`)
  and never the stored role. Users and access shows both as "Zella Voice owner" and offers "Ask to remove or change"
  (`admin_owner_change_request`) on an owner's row. The app says "a Zella Voice owner", "the two owners" or "either owner".

### 18.5b AI and phone (owner decisions AP1 to AP12, AA4 to AA9, AA14 to AA16, 2 Dec 2026)

One admin area, **AI and phone** (REQ-ADM-07), replaces Voice and numbers, AI receptionists and the AI and
switch panels (AP1, AA16; its Providers view moved to the Providers page, and its six views are in the UI Kit since 20 Dec 2026); Settings keeps only the provider keys. Built and tested on isolated copies, **not applied**
(`docs/SCHEMA_STATUS.md`). Every read and action is one database function called by `owner-provision-business`
(`aiphone.ts`, `safety.ts`, `providers.ts`, `settings.ts`) with the signed in admin as the actor; the database decides
(NN-6). "An owner (either of the two owners)" is `zella_platform_is_approver` (§18.5a).

| Part | Rule | Database |
|---|---|---|
| Today | One read: what waits for either of the two owners (number orders, moves, switch requests, asks to stop, AI rollouts, wrong fact verdicts) with who may decide; answer rate (none under 20 calls), failed calls and top reason, tool p95 against 800 ms (none under 100 finished tool calls), numbers needing attention; emergencies nobody handled (however old), unlinked numbers, numbers on closed businesses; the switch strip | `zella_aiphone_today` (`sql/zella_aiphone_today.sql`) |
| Setup test calls (AA6, `COM-11`) | Live switch `setup_test_calls_live`, off by default, on only with both owners (one asks, the other approves). An admin with `businesses.manage` asks for a test call to a business **still in setup**, only to its own phone or its own Zella Voice number, at most 5 a day, with a reason; a dry run while the switch is off. Only recorded: nothing in the repository places a call. A request keeps the number called, not a key to the number, so a later number move is never blocked and the history stays with the business that asked. Synthetic test calls (AP8) keep their own switch, not built | `setup_test_calls`, `zella_setup_test_call_request`, `zella_setup_test_calls` (`sql/zella_setup_test_calls.sql`) |
| Number orders (AP4, AA15) | A self signed-up business's first number is reserved at sign-up and bought when a Zella Voice owner approves the sign-up; that approval is the owner's decision for the number (D-320, replacing the 4 Dec 2026 "bought at once" exception; §10.21). Otherwise asked by `telephony.manage`; decided, placed, finished and resolved by an owner (either of the two owners), never the person who asked. Deciding needs an authenticator code entered in the last 5 minutes (`mfa_gate.ts`). The list says who may decide and who may resolve, and can be read for one business (its own orders, newest first, so a business's open purchase never drops out behind newer orders of other businesses; the setup panel reads it that way). Each purchase says what it is for (`number_orders.purpose`: main, extra for the add-on, location); one open main purchase per business (`BUSINESS_MAIN_ORDER_OPEN`). A purchase must fit the plan's number allowance (`zella_entitlement_allows` 'phone_numbers', the one rule: active numbers plus purchases on their way (open, or completed with the number not added yet) plus this one, `zella_number_order_fits`, under the business's `zella_phone_capacity` lock that activation takes too) when asked, approved and claimed for buying, else `PHONE_NUMBER_LIMIT_REACHED` (built, not applied: `sql/zella_number_orders_per_business.sql`, owner 14 Dec 2026). Waiting 48 hours: one urgent alert to both again, every 48 hours; nothing approves itself. A purchase for a business is assigned to it when it finishes (or is recorded completed after a check), through `zella_admin_number_assign`, as the owner who placed it; a refusal never undoes the purchase: the order records why (`assign_error`) and raises one `number_assign_failed` alert (owner, 14 Dec 2026; built, not applied: `sql/zella_number_order_assign.sql`) | `zella_number_order_*`, `number_orders.reminded_at`, `number_orders.assigned_number_id`, `number_orders.assign_error`, `zella_number_orders_remind`, job `zella_number_orders_remind` hourly, created off (`sql/zella_number_order_approvers.sql`) |
| Setup test line (owner, 14 Dec 2026) | Zella Voice's own number for setup test calls, +1 315 916 1886, imported in Vapi as "Zella Voice test line" and linked to Telnyx's "Zella Voice" outbound voice profile (US only, a daily limit, no recording). The owner or the partner finds it from AI and phone, Numbers (`test_line_find`, by its exact Vapi name); its saved Telnyx key id in Vapi is kept, so a bought number is added to Vapi without copying an id. It belongs to no business. Built, not applied | `setup_test_line`, `vapi_telnyx_credential_id`, `zella_test_line_record`, `zella_test_line_get` (`sql/zella_test_line.sql`) |
| Messaging profiles (D-293) | Each business has its own Telnyx messaging profile, made from the admin dashboard by `telephony.manage` while number orders are on: texts to the United States only, no number pool (a business texts only from its own number, COM-11), a daily spend limit, STOP and START replies naming the business (COM-7). Our stop rule replaces Telnyx's built in one for the US, so it carries all 11 reserved words (`_shared/stopWords.ts`, the one list; START and UNSTOP to come back). The replies already on a profile are compared by words and text and replaced in place (PUT, never deleted first) when they differ, both while a profile is finished and before any number is put on a ready one; a refused, unreadable or unanswered update is a failure in words, and no number goes on the profile (NN-8); then the business's own active numbers are put on it (`messaging_numbers_attach`, only its own, recorded). A number bought for a business never goes on a shared profile: right after the purchase (or once an owner records a purchase that waited for a check as bought, `number_order_resolve`, with the Telnyx key set and number orders on) the business's profile is made if it has none (or found ready, when another request finished it meanwhile), and the business's active numbers not on it yet are put on it; any problem is said in the purchase's answer (and on the orders page after approving or recording), never silent, and never changes the order's own answer. The number just bought is a business number only once it is assigned on Numbers; the Texting card then counts it as not on the profile and offers "Put numbers on the profile". Just before each number is put on at Telnyx, whether it is still the business's own active number is read again, and one that left is skipped and named, so a slow request does not put a moved number back on its former business's profile. Numbers are recorded as on the profile only while they are still the business's own active numbers, read with their rows held FOR SHARE so a move or pause in flight is waited for, one record at a time so two records never lock profiles in reverse order; one that left the business while Telnyx was putting it on is named back, not recorded (at Telnyx it then sits on the old business's profile until it is put on its new business's profile). The Texting card offers no action while the Telnyx key is missing or number orders are off, and says why (the read returns both as booleans); it never offers making the profile for a canceled or suspended business, which the claim refuses (`BUSINESS_CLOSED`, `BUSINESS_NOT_AVAILABLE`), and says why. A create Telnyx never answered may still be going through, so its claim is not finished: the database holds it for 5 minutes (`PROFILE_BUSY`), then a retry finds the profile by its exact name (which carries the whole business id) instead of making a second one. HELP stays with Zella Voice (`zella_inbound_replies`). Telnyx keeps opt-outs per profile, so a STOP to one business never blocks another (NN-8). Built, not applied | `business_messaging_profiles`, `zella_messaging_profile_claim` / `_finish` / `_get` / `_numbers` / `_attached`, owner-provision-business `messaging_profile_create`, `messaging_numbers_attach` (`sql/zella_messaging_profiles.sql`) |
| Call costs (D-310, CST-1) | Each call's cost as Vapi reports it in the end-of-call report (total, transport, speech to text, model, voice, Vapi; the voice provider and characters), in millionths of a US dollar, under the call's own business. Recorded by voice-rules after the call's record (a failure never changes the answer), and by the n8n Call Results fallback the same way, after its record. A call whose end-of-call report was lost gets its cost when it is reconciled from Vapi's call record, by the same fields and rules (the first cost kept, an invalid part never stored, none when the record has none); a cost that can't be stored never stops the call's reconciliation, and its answer is kept in the call's reconcile notes (D-309). Read per business and per voice provider by the owner or the partner with a two step sign in. Built, not applied | `call_costs`, `zella_record_call_cost`, `zella_call_cost_reconcile`, `zella_owner_call_costs`, `zella_reconcile_call` edited (`sql/zella_call_costs.sql`), `_shared/vapi-call-events.js` planCallCost |
| Number moves (AA14, R4) | Prepared by `telephony.manage` with the losing business's consent (who, how, when); approved by an owner (either of the two owners), not the preparer; a 24 hour hold; completed by an owner (either of the two owners) after it, the number arriving **paused** at the new business (its fallback answers until it is linked, AP3). Audited on both businesses; the list says who may decide, complete or cancel. Assigning a number (`number_assign`) never moves it to another business (409), and never changes a registered number's E.164 number or its saved voice provider ID (409; the first voice link is allowed). The database refuses that change from anywhere (`zella_phone_routing_identity_guard` trigger, `PHONE_ROUTING_ID_IMMUTABLE`; `sql/zella_phone_routing_identity.sql`, built, not applied), and refuses a direct change of a number's business by the server key or a signed-in session (`PHONE_NUMBER_MOVE_REQUIRED`: only the number move's database functions move a number); a wrong number is paused, released and assigned again. A released number goes back to the business it left as before, but to a different business only through a number move (D-89; `released_phone_numbers` remembers the business, `NUMBER_RELEASED_ELSEWHERE`; `sql/zella_released_number_moves.sql`, built, not applied; numbers released before it is applied are not recorded). No hold override is built. **A receiving business closed after approval (D-272):** completing a move whose receiving business was canceled or paused (suspended) after approval cancels the move instead; the number stays where it was, both businesses get an audit row (the losing business's row never says why), and an admin gets a platform alert (`number_move_destination_closed`); the answer is never an error, so the cancellation is kept (`sql/zella_number_move_closed_destination.sql`, built, not applied). Assigning is the database's rule (`zella_admin_number_assign`, server only, `telephony.manage`, audited in the same transaction), and nothing but an approved number move after its hold changes a number's business, also with the server key (trigger `zella_number_move_guard`, `NUMBER_MOVE_REQUIRED`); an active number added for a business waits for a per-business lock, so two at once can't pass the plan limit (`zella_number_capacity_lock`) (#169 rebuild R4, built, not applied). **The business stops it (D-93, M8):** an owner or admin of the business the number moves from sees the open move on Settings > Phone system > Phone numbers (never the receiving business) and stops it any time until it is completed; audited on both businesses (the receiving business's row names no person), a platform alert; a new move then needs consent given after the stop (`CONSENT_BEFORE_STOP`; D-234: the admin form records minutes, so the consent's minute must come after the stop's own minute). The prepare audit row on each business names no other business; the consent note and reason go in only once the note check clears them, and the full record is a platform audit row with no business (TEN-8) | `number_moves`, `zella_number_move_prepare`, `_decide`, `_complete`, `_cancel`, `zella_number_moves` (`sql/zella_number_moves.sql`); `stopped_at`, `stopped_by`, `zella_business_number_moves`, `zella_business_number_move_stop` (`sql/zella_business_number_moves.sql`, built, not applied); `sql/zella_admin_number_assign.sql`; `sql/zella_number_move_closed_destination.sql` |
| Emergencies (AP9) | An emergency call not acknowledged by a person within 15 minutes alerts the business's team and on call again and raises an urgent platform alert, every 15 minutes, at most 4 times, checked again once each call is locked so overlapping runs never alert twice; acknowledging stops it. The list picks and shows waiting emergencies first | `emergency_ack_alerts`, `zella_emergency_ack_check`, job `zella_emergency_ack_check` every 5 minutes, created off; `zella_aiphone_emergencies` (`sql/zella_emergency_ack.sql`) Emergencies can never be switched off by a business (AI-4, owner 4 Dec 2026): `report_emergency` is always allowed by the one tool policy the Brain and the legacy voice actions share (`zella_tool_refusal`), and `escalation_rules.emergency_enabled` no longer stops an emergency being recorded and alerted (`sql/zella_tool_policy_shared.sql`, built, not applied). The legacy actions ask the policy after caller screening (which still wins); a switched off transfer still marks the call for a person and queues a callback. The CRM screens ask the server (`zella_emergencies_always_on`, present only while the migration is applied) and show the emergency switch, or "always urgent", accordingly; the editor writes the flag only while the switch is shown. |
| Call samples (AP12, AA5, D6, `AI-17`) | Weekly (Monday to Monday, UTC): 2% of each live business's answered calls rounded up, at most 5, at most 200; regulated and other sensitive industries never. The queue shows no caller details; opening a transcript asks for a reason, is audited (`calls.sample_transcript_opened`) under the named permission `calls.content`, and is masked (numbers to the last 4, emails, the customer's name). Verdicts once, the note masked the same way; a wrong fact alerts the two owners, who read the weekly summary | `call_samples`, `zella_call_samples_build` (job Mondays, created off), `zella_call_samples`, `zella_call_sample_open`, `zella_call_sample_verdict`, `zella_call_samples_summary`, `zella_mask_call_text` (`sql/zella_call_samples.sql`) |
| Find a call (AA5, `SUP-1`) | `support.manage` or `calls.content`, a reason every time, a business name or the caller's last 4 digits, at most 31 days, by when the call started (a call recorded up to 30 days late included); results never show the caller's number, not even its last digits (D-292: `caller` empty, `caller_withheld` says whether the caller gave one), paginated; every search audited (`calls.searched`) | `zella_aiphone_call_search` (`sql/zella_call_search.sql`) |
| Knowledge gaps (AA9, `TEN-8`) | Across businesses: counts per industry and per business only; question text stays inside one business | `zella_aiphone_knowledge_gaps` (`sql/zella_knowledge_gap_counts.sql`) |
| Platform AI changes (AA4, AP11) | States only: proposed (`ai.configure`) → approved for a pilot by an owner (either of the two owners), not the proposer, only with a passing evaluation (`NEEDS_PASSING_EVAL`; no runner exists, so it stays blocked) → one live, non-regulated pilot business → 5% for 48 hours, held automatically on a reported regression (also while awaiting the owner, so a late report still holds it) → awaiting the owner → approved for every business. The list shows every open rollout first, then the latest 50 closed. Nothing is applied to a receptionist | `ai_change_rollouts`, `zella_ai_rollout_*`, `zella_ai_rollouts_tick` (job hourly, created off), `zella_ai_rollouts` (`sql/zella_ai_rollouts.sql`) |
| Provider rates (AP10, O3) | Seen and added only by the two owners; other admins see calls and minutes with no money keys | `zella_provider_rates`, `zella_provider_rate_add`, `zella_voice_usage` (`sql/zella_provider_rates.sql`) |
| Spam labels (AP5, AA7) | A manual "reported as spam" flag per number and "request a new number"; no provider monitoring. Not built yet | — |
| Texting registration (AA8, LO12) | Per business, covering every number; shown on each number row | existing per business record |
| AI model name (D-96, `AI-19`) | Shown only to Zella Voice platform admins: on Receptionists ("Platform receptionist") and on Security and abuse ("AI second opinion"). Always rendered from settings, never hard-coded or typed into a screen's code or copy. No business screen, business function answer, export, email, text or AI speech may carry it (REQ-MOB-13, §20). Known gap: the business export still copies `call_insights` rows whole, `model` included (`zella_export_rows`, `sql/zella_business_export.sql`); fixing it is its own pull request | `platform_settings` (server only), read for admins by `owner-provision-business` |

Every timed job above is created switched off; each needs the owner's approval to switch on (ARC-5, NN-3).

**Screens** (`web/src/admin/aiphone/`, the approved mock-up MA1, in the UI Kit since 20 Dec 2026 from the mock-up `KitAiPhone.jsx`; pure rules in `web/src/admin/aiPhone.js`, tested in
`web/tests/aiPhone.test.mjs`). One sidebar item at `/ai-phone/<view>`, with `/ai-phone/numbers/<id>` and
`/ai-phone/calls/<id>` for one item; `/agents` and `/voice/*` forward there, and Settings keeps only **Provider keys**
(`/settings/ai/keys`; the old AI and Voice and numbers Settings pages forward, `settings/moved.js`).

| View | Reads | Asks the database to |
|---|---|---|
| Today | `aiphone_today`, `zella_admin_voice_overview` (provider health for the outage banner) | decide a number order, a number move or a switch request (Waiting for you); search calls with a reason (`call_search`) |
| Numbers | `zella_admin_numbers`, `zella_admin_voice_overview` (counts), `provider_overview`, `number_moves_list`, `setup_test_calls` | assign, link, pause, resume, release, prepare a move, ask for a setup test call, ask to buy or release, decide, complete and cancel moves (`number_move_cancel`, so a stale approved move never blocks the number). Texting registration status: **planned**, not shown (no server read yet) |
| Receptionists | `ai_models`, `ai_rollouts`, `agents_list`, `zella_admin_routing_get`, `agent_deliveries` | propose, approve, reject, pilot, widen and cancel a platform AI change; save call routing |
| Calls | `zella_admin_voice_overview`, `zella_admin_calls`, `zella_admin_call_detail` (transcript audited, `telephony.manage`) | nothing. The step by step call explainer: **planned**, not shown (no server read yet) |
| Quality | `call_samples_summary` (owner and partner) or `call_samples` (`calls.content`), `emergencies_list`, `knowledge_gaps_overview`, `zella_admin_eval_overview` | open a sample with a reason, record a verdict, run a business's knowledge tests |
| Providers | moved to the Providers page (`/providers/vapi`, 16 Dec 2026, REQ-ADM-08); Today shows a Providers card from `zella_admin_voice_overview` with Open Providers | nothing here |
| Switches | `live_switches`, `zella_admin_scheduler_health` | turn off (either owner, OFF and a reason), ask to stop (other admins), ask to turn on, decide, cancel, dismiss an ask, message only |

Not built yet, shown in words and never as a number: daily answer rate, failures by reason, tool latency per tool,
calls at once and businesses near their limit, the step by step call explainer, abuse signals, spam flags, each
number's monthly cost and texting registration status. Each needs a server read first (`NN-11`).

### 18.6 Create Business (REQ-ADM-03)

```mermaid
flowchart TD
  s([Start: idempotent draft]) --> b[1 Business<br/>name · industry · time zone ·<br/>contact · address · locale]
  b --> o[2 Owner & verification<br/>owner email · documents]
  o --> h[3 Hours, services, prices<br/>entered by the business · booking rules]
  h --> t[4 Team & roles<br/>optional]
  t --> r[5 AI receptionist<br/>voice · greeting · rules ·<br/>transfers · escalation]
  r --> k[6 Knowledge<br/>minimum set D-24]
  k --> p[7 Phone<br/>new · port · forward ·<br/>outbound caller ID · fallback number]
  p --> i[8 Integrations<br/>calendar · lead sources · store]
  i --> c[9 Communication settings<br/>SMS/email · consent policy ·<br/>missed-call follow-up ·<br/>lead calls · templates]
  c --> a[10 Automations<br/>each rule on/off + settings]
  a --> pl[11 Plan & billing<br/>Core · Nova · Apex from the price list,<br/>or a Custom request · trial only by an approver]
  pl --> rv[12 Review & readiness<br/>server-computed checklist]
  rv --> act{All required<br/>checks pass?}
  act -- no --> save[Saved; resume later]
  act -- yes --> inv[Invite owner → email sent] --> test[Activation tests REQ-LC-14] --> live[Go live]
```

**Step 1 places (D-298; `sql/zella_us_places.sql`, built, not applied).** The United States only at launch (`BIZ-8`) is a
database rule: `zella_setup_save_business` asks `zella_launch_place_problem(country, state, time zone)`, the one list
of places Create Business offers, for every place the save sets or changes, and refuses with `COUNTRY_NOT_OFFERED`,
`STATE_NOT_OFFERED` or `TIMEZONE_NOT_OFFERED` (nothing saved). A place saved before the rule is kept while unchanged.
The screen offers the same list (`web/src/wizard/usPlaces.js`; `web/tests/usPlacesDb.test.mjs` keeps them equal).
The list is not callable by signed in people or the public (`SEC-6`).

**Step 2 owner (D-299; `sql/zella_owner_save_rules.sql`, built, not applied).** `zella_setup_save_owner` refuses an
owner email that isn't an email address (`OWNER_EMAIL_INVALID`) and an owner phone that isn't empty or a US number
(`OWNER_PHONE_NOT_US`); a phone saved before is kept while unchanged. Nothing is saved on a refusal.

**Step 3 phone (D-300; `sql/zella_phone_save_rules.sql`, built, not applied).** `zella_setup_save_integrations` checks
the step's choices before writing: the phone choice and forwarding rule, the area code, the forwarded number (required
and US when forwarding), US fallback and transfer numbers, a fallback that is never the forwarded line, and the offered
calendar, email and lead sources. Nothing is saved on a refusal.

**Step 4 receptionist (D-301; `sql/zella_receptionist_save_rules.sql`, built, not applied).** `zella_setup_save_receptionist`
checks the name (1 to 80 characters), the tone, abilities and hand over reasons the screen offers, and refuses "Reply to
text messages" newly turned on (`CAPABILITY_NOT_AVAILABLE`, `COM-12`). Transfer numbers keep the one US number rule
(`zella_agent_routing_guard`). The greeting shown in step 4 is `zella_call_greeting`'s answer, read by `setup_load`
(`callerGreeting`), never a copy kept in the web app.

**Step 3 in parts (D-302; `sql/zella_setup_parts.sql`, built, not applied).** The Phone number group's steps are Phone
number, Texting registration and Connections. `zella_setup_save_integrations` takes the part saved and marks it
(`integrations`, `connections`); Connections carries the spam settings; the Phone number part must carry the yes or
no to "Will this business text its customers?" (`texts_customers`), and a save without it keeps the saved answer. Each
part writes only its own keys (Phone number: `phone`, `transfer_number`, `fallback_number`, `texts_customers`;
Connections: `calendar`, `email`, `lead_sources`) and keeps the other part's saved ones; a save with no part works as
before.

**Texting registration (D-303; `sql/zella_texting_details.sql`, built, not applied).** `texting_registration_details`
(private, row security on) holds the 10DLC details and the request: draft, waiting for approval, approved to submit,
declined. `zella_setup_save_texting` (server only) checks and saves them, and with ask_to_submit needs every detail and
locks them: the legal name and address, the business type, the tax ID (not for a sole proprietor), the kinds of texts,
how customers agree and a sample text. The website goes with the registration when the business has one; it is
optional in step 1, so it is not required. Owner, 15 Dec 2026 (D-304): a new tax ID must be 9 digits whose first two
the IRS issues (`irs_ein_prefixes`, private, seeded from the IRS page "How EINs are assigned and valid EIN prefixes";
`TAX_ID_INVALID`) and needs `ein_confirmed` true (`TAX_ID_CONFIRMATION_REQUIRED`), saved as `ein_confirmed_at` and
`ein_confirmed_by`; a kept one keeps its confirmation; a sole proprietor gives or keeps none
(`TAX_ID_NOT_FOR_SOLE_PROPRIETOR`), and `keep_tax_id` false with no `tax_id` clears a saved one. The saved tax ID never goes back to the screen whole: the setup reads
(`setup_load`, `business_detail`, both `businesses.view`) return it only as saved or not and its last 4 digits (PRV-2).
A save keeps it, under the same row lock, when the input has no `tax_id` or `keep_tax_id` is true (the edge function
sends `keep_tax_id` when no new tax ID was typed), and an explicit empty `tax_id` clears it. The form is offered only
when `texting_registration_details` can be read. `zella_admin_texting_request_decide` (comms.manage and an approver,
never the one who asked) decides. Nothing is sent to Telnyx yet; `texting_registrations` keeps the phone networks'
answers as before.

| Concern | Requirement |
|---|---|
| Save, resume, duplicates | Every step is saved server-side; the draft resumes at the first incomplete step. A creation key prevents a second business on a double submit. A duplicate name, phone or domain shows a warning. |
| Validation | Server-side per step; nothing is written to live tables until the step's checks pass. |
| Failure and rollback | Each step is atomic. A failed invite leaves the business inactive and retryable. A draft with no change for 30 days (platform setting `draft_abandon_days`) shows as Abandoned on Settings, Business onboarding and raises one alert; it is never deleted automatically, a person uses Delete draft [D-30, recommended default until the owner decides]. |
| Audit | Every step and every change is audited. |
| Provider readiness | Numbers, calendar and lead sources are each checked, with a clear "not set up yet" state. |
| Test call and message readiness | Part of the activation tests before go-live. |
| Plan & billing (step 11) | The plan, price, setup fee, allowances, caps and trial chosen here are what the owner sees after creating their password, before paying (REQ-BIL-29). Recording and transcripts are chosen here too (REQ-BIL-48). Safeguards: profit warning, sensible limits and a review screen before the invite (REQ-BIL-55–57). Built (not deployed) as the wizard's **Plan & pricing** step (step 9 of today's 10-step wizard, which combines some of the steps above); `owner-provision-business` refuses to finish setup and invite the owner without a saved plan. |

**Setup state in one read (Setup builder, admin redesign screen 3):** `zella_admin_setup_state(p_business_id)`
(`sql/zella_admin_setup_state.sql`; businesses.view, the permission of `setup_load`, and a two step sign in) returns
every step's saved values, the progress (onboarding status and provisioning steps), whether a plan is saved (no
prices), the readiness ladder (`zella_business_readiness`) and the go-live checks `setup_finish` makes from saved data,
in one read that writes nothing. It never returns file paths, the inbound email token or the creation key. `setup_load`
stays for older web apps (DB-6). The go-live checks are still decided in the edge when setup is finished
(`owner_invite.ts`); until `setup_finish` reads them from the database, both must change together (ARC-7). The map of
every setup action, its permission, audit and where its rules live is `docs/admin/SETUP_BACKEND_MAP.md`. Built, not
applied.

**Each setup save is one transaction, server only (owner decisions, 3 Dec 2026):** the wizard's nine saves
(business, owner, operations, team, receptionist, integrations, spam, automations, terminology) are database functions
(`sql/zella_setup_saves.sql`: `zella_setup_save_*`), granted to the service role only. The edge function checks the
admin's own session, businesses.manage and the two step sign in (MFA is enforced there), then calls the save with the
service key, naming the admin as `p_actor`. The save re-checks that `p_actor` is an active platform admin with
businesses.manage (by user id, fail closed), locks the business row, writes the step's data, merges only its own marker
into `businesses.setup_data.saved_steps` and writes its audit row, all in one transaction: a failure anywhere leaves
nothing saved. The audit row says what was saved: read back from the rows for the terminology, integrations,
automations, receptionist and spam saves; for the business save, the after values are the cleaned request fields it
just wrote (contact fields named only), and the before values come from the locked row. The request's IP and user agent are
stored marked as client reported. The request's claims are never changed: the functions a save calls see the server,
as when the edge function called them itself. For the inner audit writers the save sets the transaction local setting
`zella.actor` (cleared before it returns); `sql/zella_setup_actor.sql` makes `zella_audit_privileged`,
`zella_set_report_schedule`, `zella_setup_language_apply` and the knowledge version and item writers fall back to it (`zella_request_actor()`) when
there is no signed in user. The automation definitions are built in the edge and the switch
`ZELLA_AUTOMATIONS_START_ON_SAVE` is passed in; the save checks them (a real true or false; each action only a type) and
`zella_setup_automation_status` decides each status (BIZ-07). A creation key whose business is still a draft returns it
unchanged; one whose business went past the draft stage is refused (CREATION_KEY_USED). After the save commits,
`zella_setup_live_sync` (server only) carries the transfer and fallback numbers (`zella_setup_transfer_patch`,
`zella_setup_fallback_patch`) and the language to the live receptionist; its problems are a warning, never a failed save.
Review fixes (PR #167 and #182 reviews, 4 Dec 2026): a transfer number is setup's own only while it still equals
`transfer_number_from_setup` (a number changed in admin call routing is never replaced); the Phone choices without
their spam settings neither record a marker nor move the ladder; a team member is matched by its id (as a UUID, never
named twice) or by the client key the wizard gave a new member (`setup_data.team_keys`), never by name and email; a
revoked owner invitation is left as it is; the Business save names a changed website without its URL; a save whose
answer was lost is reported as not confirmed (`SAVE_UNCONFIRMED`), never as rolled back; and the early automations
on/off save records no setup step.
Owner decisions of 4 Dec 2026: the Phone save writes its spam settings in the same transaction and only then records
the Phone marker (a spam save alone records it only once the Phone choices are saved), so a reopened draft never skips
an unapplied spam setting; the owner, Phone and receptionist saves mark their step in `setup_data.live_sync_pending`,
which a live sync with no warning clears, and the wizard says "Saved. The receptionist update isn't confirmed yet." while
one is pending; the card on the Businesses list and the wizard reopen a draft at the same step (`savedResume`, read for
the list by `zella_admin_setup_resume`). Prerequisites and deploy order: SCHEMA_STATUS.md.

---

# Part E: Operations

## 19. Integrations

```mermaid
flowchart LR
  db["Postgres rules engine"] --> ad["One adapter per provider<br/>(edge function or n8n worker)"]
  ad --> sw{"That provider's live switch on?"}
  sw -- no --> dry["Dry run recorded"]
  sw -- yes --> pcall["Provider call with a timeout;<br/>credentials from Vault or the<br/>worker credential store"]
  pcall --> outc["One shared module maps the result<br/>to a Zella Voice outcome"] --> db
  hook["Provider webhook"] --> sig["Signature over raw bytes,<br/>timestamp and replay check"] --> mp{"Mapped to exactly<br/>one business?"}
  mp -- yes --> db
  mp -. "no: unmapped or ambiguous" .-> qr["Required: quarantined and alerted (TEN-12);<br/>no quarantine exists yet (F-11)"]
  hc["Health check per provider"] -.- ad
```

**REQ-INT-01 Provider adapter contract:** one adapter per provider with:
- a switch, with dry-run behaviour when off;
- credentials in Vault or the worker credential store, never in code or logs;
- timeouts;
- one shared module that maps provider results to Zella Voice outcomes;
- signature verification for inbound events;
- a health check;
- an exit plan.

| Provider type | Choice | Notes |
|---|---|---|
| Voice orchestration | Vapi | inbound assistant per call; outbound assistant per business; server tools |
| Phone numbers / carrier | **Telnyx**: a dedicated number per business and location, either published as the business line or used as the forwarding target (D-07) | caller-ID and SMS registration per business, one texting registration covering every number of the business (owner decisions LO12 and AA8); spam labels are a manual "reported as spam" flag per number with "request a new number", no provider check or new provider for now (owner decisions AP5 and AA7) |
| SMS | Telnyx (planned) | A2P 10DLC or local equivalent before live; delivery receipts required |
| Email | Resend | verified domain; inbound domain; events |
| Calendars | Google, Microsoft | OAuth, push notifications preferred |
| Lead sources | Google Ads lead forms, Meta lead ads, website forms | per-business keys / connections |
| Store | Shopify | order lookup only |
| Reviews | Google Business Profile | owner-approved replies |
| AI model | Anthropic (through Vapi for voice; direct for drafts and insights) | caps per business; never trains on customer data |
| Payments | **Stripe** (D-34), pending the account check in D-51 | Stripe hosted Checkout, embedded in our Pay page in Stripe's iframe (owner, 27 Nov 2026), and saved cards; from inside the CRM "auto charge plus Pay now" (owner, 27 Nov 2026): the saved card is charged on the renewal date, an open invoice can be paid now in Stripe's Payment Element on its own payment (also from the emailed link `/pay/invoice/<id>`, owner only), the card is updated in Stripe's Customer Portal, and packs are bought on the saved card, also as add ons charged separately right after Pay now, each Pay behind a required "I agree" box recorded by the server (`docs/PAYMENTS_ARCHITECTURE.md` §6.11, §6.12); signed, idempotent webhooks; no card data in Zella Voice. The existing billing webhook already verifies Stripe signatures and stays off; switching payments on needs the owner's approval |
| Speech (through Vapi) | voices and transcription chosen in settings (AI-19): Cartesia voices only (D-335, 21 Dec 2026), Deepgram | reached only through Vapi; listed as sub-processors |
| Messaging apps | Meta: WhatsApp Business, Instagram, Messenger [D-39] | same rules as SMS: consent, opt-out, contact hours, one reply per inbound message; WhatsApp templates approved by Meta; per-business connection; signed webhooks |
| Push notifications | Web Push to the installed web app [D-40] | the encrypted payload holds no personal data, only a title and a link to the item; the push service the phone's browser uses still sees the subscription and message metadata (timing, size); SMS and email stay the fallback |
| Monitoring | external uptime, log drain, pager [D-31] | outside the platform; logs hold no personal data (PRV-7) |

---

## 20. Security and privacy

| Area | Requirement |
|---|---|
| Isolation | §6 (ISO, REQ-DB-ISO, REQ-COM-ISO, REQ-VOX-ISO, REQ-APT-ISO, REQ-AUT-ISO); cross-tenant tests §6.12 for every table, view, function and endpoint |
| Row security | on every table; tables meant for the server only have no client policies and no grants |
| Storage | private buckets; per-business paths; content inspection before files are usable |
| Realtime (if used) | subscriptions are filtered by RLS only; no broadcast of tenant data |
| Definer functions | pinned search path; role check first; an automated test fails on any definer function without a role check that is not on the public allow-list |
| Service contexts | a null user is trusted only for the server role; anonymous API requests never pass a role check |
| Service credentials | edge secrets and the worker credential store only; worker accounts protected by MFA, with a minimal number of people; consider scoped database roles for workers |
| Webhooks | signatures over raw bytes, timestamp windows, replay tables; **a missing secret refuses the event, always, never opens the door** (checked for every inbound webhook, 22 Dec 2026: `docs/memory.d/2026-12-22-webhook-captcha-fixes.md`); a missing Resend signing secret also raises one platform alert (`webhook_secret_missing`; `sql/zella_webhook_secret_missing.sql`, built, not applied) |
| Caller identity | REQ-ID-01 |
| Contact policy | REQ-MSG-01 before every contact |
| Link tokens | 256-bit random, hashed at rest, single purpose, expiry, revoked when the underlying item changes, never logged |
| AI | prompt-injection treated as hostile input; tools re-check permissions; no secrets or other customers' data in prompts; eval cases include injection attempts; the AI model name, always read from settings (`AI-19`), is shown only to Zella Voice platform admins, never to a business, a caller or a customer, exports included (D-96; the business export does not meet this yet, see §18.5b) |
| Sensitive industries | transcripts never to staff; private fields separate; previews never reveal the relationship; drafts for follow-ups |
| Recordings and transcripts | **Call recording is off** until recording-consent rules, caller disclosures and business settings have been reviewed [D-27]. Access logged; tenant-isolated; deletion requests supported. |
| Retention (REQ-PRV-01) | Defaults, configurable per platform and per industry; **legal review before launch** (some regulated industries may need longer periods for certain records): **call recordings 30 days** (owner, 13 Dec 2026, D-291; 90 days from 18 Nov 2026, §23.1c, before that 30), or longer where the business's plan or add-on sets its own period from the owner's price list (Apex 90 days, Custom and the longer storage add-on 1 year; owner, 13 Dec 2026), decided in one place, `zella_recording_period_days(business)`. **No own copy of recordings; Vapi's copy deleted at 30 days** (owner, 13 Dec 2026, D-291): Vapi holds the audio and we hold only its link, while the transcript text is ours in `calls.transcript` with its own period; once a call is past its business's recording period the daily job removes our link and queues the call's deletion at Vapi (recordings legally approved, legal hold always wins), no longer waiting for the transcript period, and from that moment the CRM no longer offers the recording, even before Vapi confirms (`calls_view` and `zella_get_call_recording` withhold `recording_url` through `zella_recording_past_period`; `sql/zella_vapi_recording_30_days.sql`, built, not applied; `vapi_deletion_live` and the purge switch stay off). **transcripts 90 days**, **message bodies 2 years**, **audit and security logs 7 years** (unless the applicable legal policy requires otherwise), **a cancelled business's data deleted 30 days after cancellation**, after a final export offer (owner, confirmed 13 Dec 2026, D-291: `retention_until` is `cancelled_at` plus `retention_days`, 30, falling back to 30 with no setting, and the cancellation notice names that date; businesses already canceled keep the date they got, `sql/zella_retention_30_days.sql`, built, not applied; only audit and security records, which hold no message bodies, transcripts or recordings, are kept to the end of their own retention: deleting a business never deletes its audit history, whose rows keep with `business_id` set to null, and the row recording the deletion keeps the business id and name (ACC-10, owner 16 Nov 2026); anything under an active **legal hold**, including message bodies, transcripts and recordings, is kept until counsel releases the hold; both are readable only through audited platform functions). Deletion is a scheduled job that reaches tables, files and provider copies where possible, with legal hold respected. **A legal hold always wins over deleting provider copies** (owner, 4 Dec 2026): placing a hold cancels at once the business's queued Vapi deletions, its failed ones and those in sending whose current attempt the worker never let go (the worker asks `zella_provider_deletion_dispatch` right before each request with its claim's number, under the hold lock, and sends only on "go"; a claim taken over meanwhile is "stale" and sends nothing; the trigger takes the same lock before it reads the hold, so a deletion queued while a hold is placed is cancelled too) (`provider_deletions` status `cancelled`, never sent later, also after the release); a deletion in sending that the worker already let go may have reached Vapi and can't be recalled, so one urgent alert (`provider_deletion_sent_before_hold`) tells a person it may have been sent (never "already sent") and its result is recorded; the row is marked held (`held_at`), so a failed answer for it is cancelled, also after the release, never retried without a person; a row a hold left in flight is never let go again by the worker, also after the release (its late answer is still recorded); an attempt counts only once the worker let its request go (`zella_provider_deletions_claim`; it may have been sent), and the tenth failed attempt makes a dead letter with an alert, never a row stranded as failed; only a Zella Voice owner puts it back (D-118); an unclear answer from Vapi never stops a hold (`sql/zella_legal_hold_deletions.sql`, built, not applied). The queue takes Vapi assistants too (D-276, §3.5 of `docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md`): `object_kind` `assistant` and reason `orphan` (`sql/zella_provider_deletions_assistant.sql`, built, not applied). The `provider-deletions` worker reads each assistant first (`GET /assistant/{id}`) and sends `DELETE /assistant/{id}` only when `zella_provider_deletion_assistant_check` confirms the assistant's own metadata names that row's business (else `not_ours`: recorded as failed, one urgent alert, nothing deleted); a 404 on the read is `not_found` (built, not deployed; `sql/zella_assistant_sync_worker.sql`, built, not applied). |
| Audit | append-only; privileged actions; support access |
| Retention and deletion | scheduled deletion per data class; legal hold; deletion reaches files and provider copies where possible. **A legal hold always wins over provider recording deletion** (owner, 4 Dec 2026, #220): a hold stops queued deletions at once, and a deletion already in progress at the provider raises a team alert for a person to check. To be rebuilt as a new migration, never by editing an applied one (`DB-7`) |
| Booking codes in message history | The stored record of a sent text or email stays exactly as sent (a true record); the booking confirmation code is masked when shown (for example ••••). History is never rewritten (owner, 4 Dec 2026, #222) |
| Erasure and resolution notes (`PRV-5`) | Customer erasure clears `customer_requests.resolution_note` from PR #215 on (`sql/zella_erase_customer_resolution_note.sql`, merged 4 Dec 2026, not applied). Notes left on customers erased **before** #215 are cleaned up by a separate, owner-approved change (owner, 4 Dec 2026): a dry run first (counts per business, never contents), then the owner approves, then it clears only the resolution notes of customers already erased and writes an audit record (`DB-13`); applied after #215's migration. Built by a separate agent; not built yet |
| Erasure and qualification answers (`PRV-5`) | Customer erasure sets `customers.qualification` to its default `'{}'` (no answers) instead of null, which the NOT NULL column refused, failing the whole erasure (`sql/zella_erase_customer_qualification.sql`, 5 Dec 2026, not applied). Nothing else in the erasure changes |
| Erasure and the lost reason (`PRV-5`, D-135) | Customer erasure also clears `customers.lost_reason`, the free text staff write when a lead is marked lost (`sql/zella_erase_customer_lost_reason.sql`, 5 Dec 2026, not applied, after the qualification fix). It stays cleared: `zella_set_lead_stage` refuses an erased customer (`CUSTOMER_ERASED`; erased = its `customer_erased` audit record), so marking it lost again can't write a new reason back. Other free text on customers' child rows is not cleared yet; the owner decides each |
| Setting a lead's stage is idempotent (`BE-4`, owner 12 Dec 2026) | `zella_set_lead_stage` with the stage the lead already has returns at once after its permission and input checks (`sql/zella_lead_stage_unchanged.sql`, 12 Dec 2026, not applied). Before, every call re-applied the stage's effects, so moving a converted lead to Converted again (the Leads bulk Move to, or the lead panel) reset `converted_at`, created a new onboarding task once the first was done, and cancelled callbacks, reminders and quotes again. Tests: `tests/lead_stage_unchanged/run.sh` |
| Erasure of everything about a customer (`PRV-5`, D-139) | `zella_erase_customer` calls the server internal `zella_erase_customer_records` (no grants), which clears, within the one business, every free text, name, number, address and copied message of the customer in their own rows and child rows (47 tables). Kept: `contact_consents` untouched (the consent and opt-out records, opt-ins included, with their number, email and evidence; NN-8, retention basis for counsel), the request record without the requester's details, money amounts, keys, statuses and provider references. Files go to the existing record-file clean up. It locks the customer row before its first write, so every row linked to the customer before is erased too; a fulfilled erasure request keeps no note. Late details are refused (D-232): the mark is the erasure's own `customer_erased` audit record, which only the server writes; a trigger refuses a new message or Meta reply on their conversation (`CUSTOMER_ERASED`), another (`zella_erased_customer_link_guard`, on the 22 tables whose `customer_id` links a customer, not the opt-out or request tables) refuses a row that links an erased customer, after waiting for an erasure under way; an inbound email replying to their thread starts a new conversation; and the Meta Sender gets its token per reply from `zella_meta_send_token`, which gives none for an erased customer's reply and cancels it; a reply a worker claimed before the erasure is cancelled by it. The rollback refuses while any erased customer exists (`ROLLBACK_BLOCKED`). Provider copies other than Vapi, `calls.metadata`, audit and event payloads and exports are follow-ups (`docs/admin/DEPLOY_ORDER.md`). `sql/zella_erase_customer_everything.sql`, 5 Dec 2026, not applied |
| Business export files are deleted when the export ends (`PRV-4`, D-139) | Queue `export_file_purges` and live switch `export_file_purge_live` (off by default, ARC-8). The `business-export` worker (`purge.ts`) claims a batch with `zella_export_files_purge_claim`, deletes exactly the paths the database hands it (only under that export's own prefix in `business-exports`), and reports with `zella_export_files_purge_result`; the database checks storage before calling an export done, owns retries (5 minutes doubling, at most a day), alerts after 10 failures (abandoned claims count, partial batches don't), skips businesses on a legal hold and audits `export.files_deleted`. Right before each delete the worker asks `zella_export_files_purge_dispatch` under the legal hold lock and deletes only on `go`; a hold placed after `go` raises an urgent alert (trigger on `legal_holds`, the D-111 rule). A deleted business's exports are still purged (their `business_id` set null: a written TEN-10 exception for `export_file_purges` and `business_export_jobs`, D-229) D-264 (owner, 8 Dec 2026): the customer erasure queues the exports it ends at the front of the queue while the switch is on, and the claim hands out erased items first (its sweep also marks an export ended for an erasure that was not queued yet), so their files go on the worker's next run; waking the worker from the erasure itself is an owner decision (`sql/zella_export_file_purge.sql`, not applied) |
| Erased customers and export links (D-264, D-368) | When a customer is erased, every ready business export made after they existed ends in the same step, so the link emailed to the owner (#269, not merged; 24 hours, checked on our server at each use) stops at once. The export's stored files are deleted ahead of the routine clean up, on the export worker's next timed run, only while `export_file_purge_live` is on. A file address already handed out lasts up to 5 minutes more. |
| Erasure and other customers' links (`PRV-5`, D-139) | Other customers' links to the erased customer end without changing their own data: approver references (direct or through a relationship) and record links set to null; a relationship naming the erased customer revoked (its column is NOT NULL); one already revoked keeps who and when, and its free-text reason goes. A consent the erased customer gave for someone else stays valid and points at the emptied row (owner decision, 5 Dec 2026: no personal data is left there, and revoking it would harm the other customer). When that consent is revoked later, the reason typed with it is thrown away, as for the erased customer's own consent: it could name the giver (`zella_consent_revoke` waits for the giver's erasure too; CodeAnt on #698, 25 Dec 2026). Provider copies (calendars, Telnyx, n8n, Resend, Meta) follow the design note in `docs/admin/deploy-steps/202612231030-erasure-other-customers-links.md`, not built. Late writers (D-232): the erasure ends the customer's recurring plans (`is_active` false) and `zella_recurring_generate` skips any plan of an erased customer, after waiting for an erasure under way; `zella_relationship_save`, `zella_create_charge`, `zella_recurring_save` and `zella_consent_record` refuse an erased customer, or a record of one, with `CUSTOMER_ERASED`, after waiting for an erasure under way (`zella_refuse_erased_customer`, server internal); The other writers of those families, `zella_charge_payment_write` (the money path behind `zella_record_charge_payment` and the payment webhooks), `zella_set_charge_status`, `zella_relationship_revoke` and `zella_consent_revoke`, take the customer before their row lock (the erasure's order) and then throw an erased customer's free text away while the action still happens: a payment is still recorded (the money moved; D-139 keeps amounts for taxes) without its note, a status still changes and a relationship or consent can still be revoked (it ends a permission; NN-8) without its reason (found by review) (`sql/zella_erase_customer_other_refs.sql`, not applied) |
| Erasure and copies without a customer key (`PRV-5`, D-139) | Erasure redacts staff alerts (and the staff texts copied from them), notifications, event payloads, workflow run steps and provider references (the step a run stopped at is cleared), Meta events, usage problems and audit values that carry one of the customer's ids at any depth, with `zella_erase_redact_json` (same JSON keys; only UUID ids and ISO times kept, and none inside a key that names a sender, recipient, contact, caller, participant or author, or a birth, at any depth; every other value, statuses, kinds and true/false included, `[removed]`; a key that is or holds the person's own name goes too, but a name that is also a word of our own table or column names stays where the key starts with a small letter, as ours do); events received or in processing are rejected, and a workflow run still going is ended (cancelled, `customer_erased`) under its row lock, so a late finish is ignored and writes nothing back (D-232). No event of the customer is ever run again: one that failed is rejected too and marked `customer_erased`, its failed runs are cancelled and its dead letters dismissed (their reason removed), so the admin retries (`zella_retry_event`, `zella_admin_run_retry`) and the business's dead letter retry each refuse it, and the trigger `zella_erased_event_final` keeps such an event's status, also for a retry that waited for the erasure. Audit keeps who did what and when; its address and browser are cleared. Rows carrying only a number, email or words are never guessed at (`sql/zella_erase_customer_unkeyed_copies.sql`, not applied) |
| Erasure and business exports (`PRV-5`, D-139) | Erasure ends a ready business export made after the customer existed, one whose 7 days just ran out included (no new download link). The link emailed to the owner (#269, not merged) is a code our server checks at each use, never a storage address: it works for 24 hours after it is sent and opens nothing once the export has ended, so an erasure stops it at once (D-368). A press signs each file for 5 minutes; those addresses can't be taken back, so one handed out just before the erasure lasts up to 5 minutes. The files themselves go with #700's purge (`export_file_purge_live`, off); one being made is left to finish (owner decision D-230, 6 Dec 2026: the task under way goes first) and is ended the moment it finishes instead of becoming ready (trigger `zella_export_erasure_end`), so it is never emailed or opened; both audited. A table copy of an export made while the erasure runs waits for it (the business's export copy lock: exclusive in the erasure, shared in `zella_export_rows`), so it never copies the erased customer (`sql/zella_erase_customer_export_copies.sql`, not applied). #700's purge deletes the ended exports' files |
| Erasure and call metadata (`PRV-5`, D-139, D-232) | Erasure keeps only the `calls.metadata` keys the call triggers read (`ended_reason`, `awaiting_report`, `ai_failure_handled`, `spam`, `is_spam`, `ended_at_source`), the time a missed call was marked followed up (so it isn't an open missed call again), and sets the call summary to `'[removed]'`, so billing, usage and missed-call logic see the same call: no second charge, no missed-call flag, no new callback. It also keeps the reconciliation keys and closes a call still waiting for its report for reconciliation (`reconcile_status` `erased`), so the provider's copy is never fetched and written back (`sql/zella_erase_customer_call_metadata.sql`, 5 Dec 2026, not applied) Late details are thrown away (D-232): the erasure marks every call of the customer (`metadata.erased`), and the provider's late writers (`zella_record_inbound_call`, `zella_record_call_status`, `zella_reconcile_call`) return `ignored` for a marked call, under the call row lock the erasure also takes (reconciliation looks at the mark again in each write), so no transcript, summary, recording, number, callback or lead comes back. A call not linked to anyone yet goes too, while its late events can still write to it and its number is this customer's alone (a shared number is never guessed; a finished unlinked call stays): it is cleared and marked, and a report or status event for one, or for a call not recorded yet, waits for an erasure under way and is thrown away (`zella_erased_caller_call`). A marked call raises no missed call or callback. A new call from the number afterwards is a new caller's; an erased customer's row takes no new personal detail (`zella_erased_customer_row_guard`), so a lead form that matched them during the erasure is refused. The erasure also closes the customer's open callbacks and those made from their calls (`cancelled`, `do_not_contact`), so none is dialed again, and a late callback result (`zella_record_call_result`) writes nothing. |
| Backups | point-in-time recovery; quarterly restore drill; a restore never re-sends messages (dedupe keys and a "restored" flag on work items) |
| Support access | ticket-linked, time-limited, visible to the business, audited |
| Rate limiting | every public entry point |
| Spam false positives | only explicit lists block; automatic restriction needs several signals and is temporary and reversible |
| Export and offboarding | owner export; deletion schedule |
| Professional review | legal review is needed for calling and texting rules per country, recording consent, sensitive industries, data residency and retention. No compliance is claimed by this document. |

---

## 21. Reliability, observability, delivery

```mermaid
flowchart LR
  br["Branch"] --> pr["Pull request"] --> ci["CI: lint, build, unit tests, function checks,<br/>worker tests, database security suite,<br/>migration apply and rollback rehearsal"]
  ci --> rv["CodeAnt AI review of the latest head (D-122)"]
  rv --> mg{"Owner merges"}
  mg --> ap{"Owner approves this deploy,<br/>one change at a time (NN-4)"}
  ap -- no --> hold(["Stays in the repository"])
  ap -- yes --> bk["Back up"] --> dep["Deploy only what changed;<br/>deployed version equals the reviewed source"]
  dep --> smoke["Harmless real request;<br/>evidence recorded"]
  smoke -- fails --> rb["Rollback"]
```

The required delivery path (rulebook Part 18).

| Topic | Requirement |
|---|---|
| Service levels | voice path 99.9% monthly; tool DB step p95 < 800 ms; messages sent within 5 min of due 99% of the time; web 99.5% (rulebook REL-1) |
| Recovery | RPO ≤ 5 min, RTO ≤ 1 h voice, ≤ 4 h other |
| Degradation | DB down → standby assistant takes messages; workers down → queues hold work; provider down → kill switch + clear status |
| Idempotency and outbox | §8 |
| Correlation | one correlation ID from the first event (call, lead) through every work item, attempt, message and timeline entry |
| Metrics | answered rate, abandon rate, time to answer, AI resolution rate, tool latency/errors, booking success, speed-to-lead, attempts per lead, messages by status, queue depth and oldest due, dead letters, cost per call, per business and platform-wide |
| Alerts | grouped, actionable, routed to an external pager for Sev1 (calls not answered, data exposure, wrong messages at scale) |
| Environments | local isolated DB; hosted **staging** (Supabase + workers + test numbers); production. Each has its own credentials. |
| Test fixtures from production (UI-35, owner 16 Nov 2026) | Production **configuration**, never customer data, may be copied into test fixtures, read only, through an allowlist of tables and columns (industries, modules, presets, platform templates, settings keys). Anything not on the allowlist is never copied; no secrets, no business rows. |
| CI | every pull request runs lint, build, unit tests, function checks, worker tests, database security suite and the migration apply/rollback rehearsal (`tests/release_rehearsal/run.sh`). Today GitHub Actions runs only the model name check (REL-11: `.github/workflows/model-names.yml`, `scripts/check-model-names.mjs`: lines the PR adds, its commit messages, title and body). There is no CI database: the others run on the isolated test server, before a pull request and before a release |
| Migrations | one file per change, idempotent, version-guarded, with rollback; a migration ledger table written by each migration |
| Deploys | owner-approved, one at a time; verify the deployed version equals the reviewed source; smoke test after |
| Kill switches | per channel, per business, per automation, platform-wide |

### 21.1 Scaling from 1 to 10,000 people

The platform behaves the same whether one owner or 10,000 people (owners, staff, platform admins) are using it at
once, and whether one call or hundreds arrive together. Nothing in the design holds per-user state on a server, and
every tenant query touches only one business's rows.

```mermaid
flowchart TB
  people[1 … 10,000 people<br/>admin + CRM] --> cdn[Cloudflare CDN<br/>static app cached at the edge]
  people --> edge[Edge functions<br/>stateless · scale out automatically]
  callers[Callers] --> vapi[Vapi + Telnyx] -->|signed events| edge
  prov[Stripe · Resend · Telnyx<br/>webhooks, bursts] -->|signed| edge
  edge -->|insert only, fast ack| q[(Inbox · outbox ·<br/>work items)]
  edge --> pool[Connection pooler<br/>transaction mode]
  pool --> pg[(Postgres primary<br/>RLS · tenant indexes ·<br/>per-business balance rows)]
  q --> wk[Workers<br/>claim with SKIP LOCKED · leases ·<br/>scale by adding workers]
  wk --> pg
  wk --> ext[Providers<br/>timeouts · idempotent receipts]
  pg -. when load requires .-> rr[(Read replica<br/>reports · exports · analytics)]
```

| ID | Requirement |
|---|---|
| REQ-SCL-01 | **Stateless compute.** Edge functions and workers keep no per-user state between requests, so adding instances adds capacity. Sessions are verified on every request (REQ-ISO-01). |
| REQ-SCL-02 | **Static web apps on the CDN.** The admin and CRM are static builds served from Cloudflare; the number of people never adds server load for page delivery. |
| REQ-SCL-03 | **Pooled database connections** in transaction mode for every edge function and worker; no long-lived connection per user. |
| REQ-SCL-04 | **Tenant-scoped indexes.** Every table read by a business is indexed on `business_id` (plus its time or status column where lists are paged). New queries are checked with `EXPLAIN` in review; list endpoints are paged with keyset cursors, never offset. |
| REQ-SCL-05 | **O(1) hot paths.** What a call or message needs at the moment it happens (minutes left, contact limits, business status, assistant config) is read from one indexed row per business, maintained in the same transaction as its ledger entry; never by summing history. Locks on those rows are per business, so businesses never wait for each other. |
| REQ-SCL-06 | **Fast acknowledgement, async work.** Webhooks and provider events are verified, inserted into an inbox with a unique event key, and acknowledged; workers apply them. Bursts are absorbed by the queue, not by the request path. |
| REQ-SCL-07 | **Queues that scale out:** claim with `FOR UPDATE SKIP LOCKED`, leases, back-off and dead-letter (§8). More workers means more throughput with no double processing. |
| REQ-SCL-08 | **Fairness.** Per-user and per-business rate limits on write endpoints and per-business caps on queued work, so one busy business cannot slow another (`ISO` principles). |
| REQ-SCL-09 | **Large tables** (usage ledger, money ledger, messages, audit) are partitioned by month once they pass about 10 million rows; retention jobs drop or archive whole partitions. PostgreSQL enforces a unique key only within one partition, so any key that must be unique for all time (usage idempotency keys) lives in a small **non-partitioned key registry** written in the same transaction (usage keys; money-ledger operation keys, including postings with no provider ID such as service credits). Inbox tables that dedupe provider events (`billing_events`) are not partitioned. **Done early for three tables (owner, 13 Dec 2026, backend check item 7):** `audit_logs`, `notifications` and `automation_runs` are partitioned by month now, while small (`sql/zella_partition_monthly_1.sql`, built, not applied): primary key (id, created_at), the same policies, grants, indexes, foreign keys and triggers on the parent; every partition has row security on, no policies and no grants for anon or signed-in users; a default partition catches anything beyond the created months; `zella_partitions_extend` (server only) adds months and is run at least once a year. The previous tables are kept as `<table>_pre_partition` until a separately approved drop. `ai_tool_calls` waits for its own key registry (its idempotency key is unique for all time, `AI-13`); `calls`, `sms_messages`, `email_messages` and `automation_events` are linked from other tables and come later. |
| REQ-SCL-10 | **Heavy reads off the primary:** reports, exports and analytics move to a read replica when load requires, so they never slow calls or payments. |
| REQ-SCL-11 | **Realtime only where needed,** filtered by row security, with bounded subscriptions per page. |
| REQ-SCL-12 | **Workflow capacity:** time-critical and high-volume jobs (billing, dispatch, reconciliation) run as database-claimed workers, not as n8n runs. n8n Cloud Starter allows about 2,500 runs a month (`docs/MEMORY.md`), so it carries only low-volume workflows until it moves to a larger plan. |
| REQ-SCL-13 | **Load-tested before launch** in staging with synthetic data: 10,000 virtual CRM users, 1,000 webhooks a minute, 500 call finalisations at once. Targets: CRM reads p95 < 300 ms, webhook acknowledgement p95 < 200 ms, entitlement check p95 < 20 ms, queue age < 60 s. |

**Capacity stages** (each step is triggered by measured load, not by date):

| Stage | People at once | Changes |
|---|---|---|
| Pilot | 1–50 | current setup; pooler on; slow-query log reviewed weekly |
| Launch | 50–1,000 | billing and dispatch workers outside n8n; indexes verified with `EXPLAIN`; alerts on queue age and p95 latency |
| Growth | 1,000–10,000 | larger database compute; read replica for reports; monthly partitions on the ledgers and events; more workers; n8n on a larger plan or replaced for high-volume flows |

The payment-specific design (idempotency layers, webhook inbox, outbox, reconciliation) is detailed in
`docs/PAYMENTS_ARCHITECTURE.md` (draft for the owner's review).

**Test plan (acceptance):**
- two-business isolation;
- inbound call on a real test number;
- outbound: answered / no answer / busy / voicemail / invalid / failure / unknown;
- attempt limits and windows;
- opt-out mid-sequence;
- reply before the next attempt;
- duplicate lead events;
- missed-call text once;
- failed SMS and email bounce;
- booking concurrency;
- external calendar conflict;
- reschedule cancels reminders;
- waitlist acceptance race;
- DST reports;
- voice provider failure;
- worker outage and recovery;
- business paused with queued work;
- plan and entitlement changes;
- admin permission failures;
- backup restore without duplicate sends;
- dispatcher back-off with new work.

---

## 22. Industry-driven platform

**Principle (REQ-IND-00):** Zella Voice has one codebase and **28 industry configurations**. Everything a business
sees and everything the platform does on its behalf is driven by its industry's configuration, and then by the
business's own permitted customization. No screen, rule or automation contains an `if industry = …` branch. Adding an
industry, or changing one, is a reviewed configuration change, not new code.

### 22.1 What an industry drives

| Area | Driven by the industry | Business may customize |
|---|---|---|
| **CRM modules** | which modules exist, which are on by default, which are required, which are unavailable | turn optional modules on or off |
| **Terminology** | the words for customer, appointment, staff, service, location, record types (patient, client, guest, diner; appointment, visit, reservation, job, class, stay, consultation) | rename within the allowed set |
| **Booking model** | how bookings work: staff appointment, restaurant table or covers, field job with arrival window, class with capacity, room stay, consultation, viewing, or no bookings | settings within the model (durations, buffers, notice, capacity) |
| **Record types** | the industry objects, their fields, statuses (pipelines), unique fields, private fields, files | add fields and statuses; never remove required or private-field protections |
| **Services** | default services, durations, resource needs | prices (always entered by the business), names, durations |
| **Resources** | default resource kinds (stylist, chair, technician, vehicle, table, room, class) | the actual staff, tables, rooms |
| **Automations** | default automation rules and their timing | switch each on or off; settings within limits |
| **Messages** | default templates per channel and language; message policy (welcome, follow-ups, review requests, drafts-only) | wording, except protected compliance content |
| **AI receptionist** | tools offered, safety lines, emergency script, questions to ask before booking, knowledge checklist, evaluation cases | greeting, tone, business knowledge |
| **Today and reports** | which cards appear on Today; which KPIs each report shows | choose among the industry's KPIs |
| **Privacy and retention** | sensitivity class, transcript access, preview rules, retention overrides, legal-review gate | shorten retention only |
| **Onboarding** | Create Business steps and required fields for the industry | — |

### 22.2 Configuration model

```mermaid
flowchart LR
  P["Platform defaults<br/>modules catalogue · base templates ·<br/>contact ceiling · safety baseline"] --> I["Industry configuration v N<br/>modules · terminology · booking model ·<br/>record types · services · automations ·<br/>templates · AI profile · KPIs · policies"]
  I --> B["Business customization<br/>allowed overrides only,<br/>each marked as customized"]
  B --> E["Effective configuration<br/>computed in the database,<br/>read by the app, AI and workers"]
```

| ID | Requirement |
|---|---|
| REQ-IND-01 | Industry configuration is **data** in platform tables: `industries`, `modules` (catalogue), `industry_modules`, `industry_record_types`, `industry_services`, `industry_automation_presets`, `message_templates` (industry scope), `industry_ai_profiles`, `industry_kpis`, `ai_eval_cases` (industry scope). |
| REQ-IND-02 | Industry configuration is **versioned**. Each business records the version it was set up from. |
| REQ-IND-03 | **Create Business applies the industry**: it copies the industry's defaults into the business's own rows (modules, record types, services, automations, terminology), each marked with its source industry and version and `customized = false`. All of this happens in one transaction. |
| REQ-IND-04 | **Industry upgrades**: when a new industry version is published, businesses receive new defaults and updated, uncustomized items. Anything the business customized is kept and listed for review. Upgrades are previewed, applied per business, audited and reversible. |
| REQ-IND-05 | **Effective configuration is computed in the database** (`effective_config(business)`), never assembled in the UI. The web app's navigation, labels and forms, the AI receptionist's tools and prompt, and the workers' rules all read it. |
| REQ-IND-06 | **Three checks for every module action**, enforced in the database: the industry offers the module, the business has it on, the member's role allows it. The UI hides what fails; the server refuses it anyway. |
| REQ-IND-07 | **Record screens are generated** from the record type's definition: fields, statuses, required fields, private fields, files, links to customers and bookings. There is no hand-built page per industry. A private field stays private: in a business's own types (`zella_save_record_type`, FIELD_LOCKED) and in the industry presets every new business gets (`industry_crm_presets`, trigger `zella_preset_field_privacy`, built, not applied); the admin's editor and `industry_records_save` carry the flag, and a save over a preset someone else changed meanwhile is refused (409). |
| REQ-IND-08 | **Booking UI and AI booking follow the booking model**: staff picker and services for appointments; party size and table or covers for restaurants; arrival window and job details for field services; spots for classes; check-in and check-out dates for stays; none for e-commerce. |
| REQ-IND-09 | **Regulated overlay**: industries marked regulated get stricter defaults that a business cannot loosen: drafts-only follow-ups, no automatic review requests, transcripts never to staff, relationship-neutral message previews, legal-review gate before outbound calling, texting or recording. |
| REQ-IND-10 | **Quality per industry**: every industry has its own AI evaluation set and an automated "industry journey" test (§21) that creates a business of that industry and runs intake, booking, records, messages and privacy checks. An industry launches only when both pass and a pilot business signs off. |
| REQ-IND-11 | **Industry change for an existing business** is a platform-admin action with a preview: modules and record types of the new industry are added; data is never deleted; incompatible items are listed for the owner. |

### 22.3 Booking models

| Model | Resource used | What a booking holds | Industries (proposed defaults) |
|---|---|---|---|
| `staff_appointment` | staff, chair, room | service, staff member, start, duration | Beauty & Salon, Spa & Wellness, Pet Care & Veterinary, Dental, Healthcare, Automotive, Photography & Events |
| `table` | tables or a covers area | party size, table or combination, turn time | Restaurant |
| `field_job` | technicians, vehicles | address, arrival window, job type, crew | HVAC, Plumbing, Electrical, Home Services, Cleaning Services, Landscaping & Lawn Care, Pest Control, Property Management |
| `class` | class with capacity | spots taken | Fitness, Education, Childcare (sessions or tours) |
| `stay` | rooms | check-in and check-out dates, guests | Hospitality |
| `consultation` | advisor | topic, advisor, start | Legal, Financial Services, Insurance, Professional Services, Travel |
| `viewing` | agent | property, start | Real Estate |
| `none` | — | no bookings; orders and enquiries only | E-commerce |
| `general` | staff | service, start | Other |

### 22.4 The 28 industry configurations (proposed defaults, to validate with pilot businesses)

Terminology is shown as customer / booking / staff. "Regulated" industries use the overlay in REQ-IND-09.

| # | Industry | Terminology | Booking model | CRM modules on by default (beyond the core) | Record types | Key automations | AI receptionist focus | Regulated |
|---|---|---|---|---|---|---|---|---|
| 1 | Beauty & Salon | client / appointment / stylist | staff_appointment | check-in, waitlist, reviews | client preferences, colour formula | confirmation, reminders, rebook nudge, review request | service and stylist choice, any available stylist | no |
| 2 | Spa & Wellness | client / appointment / therapist | staff_appointment | check-in, waitlist, packages | treatment notes, packages | reminders, intake form, rebook | treatment questions, couples bookings | no |
| 3 | Fitness | member / class / instructor | class | classes, waitlist, memberships | memberships, member ID (private) | class reminders, waitlist offers, renewal | class schedule, spots left | no |
| 4 | Restaurant | guest / reservation / host | table | tables, waitlist | party notes, allergies | confirmation, reminder, no-show follow-up | party size, table or covers availability, opening hours | no |
| 5 | Hospitality | guest / stay / front desk | stay | rooms, check-in | stays, room preferences | pre-arrival, check-out thank-you | dates, room types, policies | no |
| 6 | Travel | traveller / consultation / agent | consultation | trips | trips, documents | follow-up on quotes | enquiries, callbacks | no |
| 7 | Education | student / class / teacher | class | classes, enrolments | enrolments, student details (private) | class reminders, enrolment follow-up | schedules, enrolment questions | no |
| 8 | Childcare | parent / tour or session / staff | class | enrolments, check-in | children (private), guardians | tour reminders | tours, availability, never children's details | **yes** |
| 9 | Pet Care & Veterinary | pet owner / appointment / vet or groomer | staff_appointment | pets, check-in, reminders | pets, vaccinations | vaccination and service-due reminders | which pet, emergency triage script | no |
| 10 | Dental | patient / appointment / dentist | staff_appointment | recalls, check-in | patient record (private), recalls | recall reminders (drafts for follow-ups) | booking, emergencies, no clinical advice | **yes** |
| 11 | Healthcare | patient / appointment / provider | staff_appointment | check-in | patient record (private) | reminders (drafts for follow-ups) | booking, emergencies, no medical advice | **yes** |
| 12 | Legal | client / consultation / attorney | consultation | matters, intake | matters (private), conflicts check | consultation reminders | intake questions, no legal advice, confidentiality | **yes** |
| 13 | Financial Services | client / consultation / advisor | consultation | accounts | client profile (private) | consultation reminders | booking, no financial advice | **yes** |
| 14 | Insurance | policyholder / consultation / agent | consultation | policies, claims | policies (unique number), claims | renewal reminders | quotes, claims intake, no advice | **yes** |
| 15 | Professional Services | client / consultation / consultant | consultation | projects, quotes | projects, quotes | quote follow-up | enquiries, booking | no |
| 16 | Real Estate | lead / viewing / agent | viewing | listings, leads | listings, viewings | speed-to-lead call, viewing reminders | property questions, viewing booking | no |
| 17 | Property Management | tenant or owner / job / technician | field_job | properties, maintenance, dispatch | properties, units, maintenance requests, access codes (private) | job status updates | maintenance intake, emergencies | no |
| 18 | HVAC | customer / job / technician | field_job | dispatch, recurring visits, quotes | equipment, service agreements, jobs | service-due, quote follow-up, job status | emergency vs routine, arrival windows | no |
| 19 | Plumbing | customer / job / plumber | field_job | dispatch, quotes | jobs, properties | quote follow-up, job status | emergencies (leaks), arrival windows | no |
| 20 | Electrical | customer / job / electrician | field_job | dispatch, quotes | jobs, properties | quote follow-up, job status | safety triage, arrival windows | no |
| 21 | Home Services | customer / job / technician | field_job | dispatch, quotes | jobs, properties | quote follow-up | job intake, arrival windows | no |
| 22 | Cleaning Services | customer / visit / cleaner | field_job | recurring visits, dispatch | properties, access codes (private) | recurring visit reminders | frequency, access instructions (never read aloud) | no |
| 23 | Landscaping & Lawn Care | customer / visit / crew | field_job | recurring visits, seasonal | properties | seasonal reminders | service area, recurring schedules | no |
| 24 | Pest Control | customer / treatment / technician | field_job | recurring visits | properties, treatments | treatment reminders | pest type, safety notes | no |
| 25 | Automotive | customer / service appointment / technician | staff_appointment | vehicles, quotes | vehicles (unique VIN), repair orders | repair status updates, service-due | vehicle details, status of repair | no |
| 26 | Photography & Events | client / booking / photographer | staff_appointment | events, quotes | events, contracts | quote follow-up, event reminders | date availability, packages | no |
| 27 | E-commerce | customer / order / support | none | orders | orders (store link) | order status replies | order lookup, returns policy; never books | no |
| 28 | Other | customer / appointment / staff | general | core only | — | confirmation, reminders | general enquiries, booking | no |

The **core modules** every industry has: Today, Customers, Leads, Calls, Callbacks, Inbox, Calendar (except E-commerce),
Knowledge, Automations, Reports, Team, Settings.

### 22.5 Launch approach (US)

- **Lower-risk industries launch first.**
- **Regulated industries** (Healthcare, Dental, Legal, Financial Services, Insurance, Childcare) launch one by one,
  only after legal review of outbound calling, texting and recording for that industry, with the regulated overlay
  (REQ-IND-09) on.
- **An industry is ready when** its configuration is complete, its evaluation set and industry journey test pass
  (REQ-IND-10), and a pilot business has run it live and signed off.

## 23. Decisions

### 23.1 Decided by the owner (9 Nov 2026)

| ID | Decision | Applied in |
|---|---|---|
| D-01 | Lead calls are made by the **AI**. If the person asks for a human, the call is transferred to the owner or the people each business chooses. | §13.3, REQ-VOX-06 |
| D-02 | Lead calls: first call about **1 minute** after an eligible lead arrives (or the next opening). Attempts per sequence **come from the plan** (2 until plans exist), about **2–3 h** apart. **One contextual message** after each unsuccessful attempt. Then **Unreachable** plus a staff task; never deleted; reopenable. | §13.3–13.7 |
| D-03 | **Contact hours (REQ-MSG-07):** calls in business hours (24/7: 08:00–21:00); replies and customer-caused messages immediately; post-call follow-ups in the calling window; reminders 07:00–21:00, moved earlier; other service messages and marketing 09:00–19:00. **Time zone (changed 2 Dec 2026, §23.1e):** every window is on the business's (or location's) clock; when the recipient's zone is known, the 07:00 to 21:00 night check applies there too, except to replies and customer-caused messages (AA25). Before 2 Dec this was the recipient's zone when known, else the business's. | §9.3, §23.1e |
| D-23 | **Frequency (REQ-MSG-08):** quantities come from the business's **plan**, within a platform contact ceiling the plan cannot raise. Until plans exist: 2 attempts per sequence (one message after each), one unprompted message per day, one check-in per visit. Replies never capped. | §9.3, REQ-BIL-08 |
| D-06 | ~~Businesses are created by the Zella Voice team for now; self-service signup is a later phase.~~ **Replaced on 4 Dec 2026** (§23.1f): businesses are created by the team or sign themselves up. No demo data in production. | §10.3 |
| D-21 | Brand: always **Zella Voice** in full, everywhere (rulebook `BRD-1`). | all |
| D-07 | At registration the business chooses **a new Zella Voice number (Telnyx)** or **forwarding its existing number**. Every business and location has its own dedicated Zella Voice number, used for outgoing calls and texts. | §10.10 |
| D-09 | *Superseded by D-41.* (Was: no plans, prices or minute allowances yet.) AI usage and cost are tracked per business. | §17 |
| D-34 | **Payment provider: Stripe** (Checkout Sessions, with Stripe's card fields and billing address inside our Pay page since 27 Nov 2026, `ui_mode` custom; cards from any country, prices in USD; saved cards and Billing subscriptions; no card data stored by Zella Voice). **Changed 13 Nov 2026** because Zella Voice is registered as a Wyoming LLC; Razorpay was chosen on 12 Nov 2026 when it was planned as an Indian business. Subject to the account check in D-51. | §17, §19, §39 |
| D-41 | **Commercial policy (12 Nov 2026):** ~~custom per-business plans with no preset prices or values (every value entered per business in Create Business; Base and Pro are labels only)~~ **plans replaced on 4 Dec 2026 (§23.1f): ready plans Core, Nova and Apex from the price list, Custom by approval**; an optional trial, monthly or yearly in advance in USD; 5-day trial with 20 minutes, 5 texts, 5 emails, card at start; fixed add-on pack prices; usage counting, rollover, alerts, auto-reload, fair use, billing, refund, cancellation, service-credit, support and data rules as written in §17. | §17 |
| D-42 | **Monthly refresh and pack rollover (13 Nov 2026; packs replaced by P9, 2 Dec 2026):** allowances refresh every billing month; up to 20% of plan minutes roll over for one period (P7: minutes only, cap 20% of the plan's minutes, the lower plan's after a downgrade). **P9:** minute, text and email packs last 90 days from purchase and never roll over (`sql/zella_pack_90_days.sql`, built, not applied; add-ons granted with the onboarding payment by `sql/zella_onboarding_pack_90_days.sql`, built, not applied). | §17.5 |
| D-43 | **Texts and emails at 100% (13 Nov 2026):** marketing and routine messages stop; appointment confirmations and reminders continue within an unbilled 5% buffer that resets monthly; everything stops at 105%. | §17.6 |
| D-44 | **Overage (13 Nov 2026):** at 100% of minutes the owner chooses stop (fallback number), auto-reload, or pay as you go at a per-minute rate set per business in Create Business; one monthly spending limit, which the owner may set lower than the plan's but never higher (refined 25 Nov 2026: admins set every limit and cap, REQ-BIL-01); minutes from a call already in progress when calls stop are free. | §17.8 |
| D-46 (part) | **Yearly plans reset allowances monthly (13 Nov 2026):** charged once a year; minutes, texts and emails reset on the same day each month, with the same rollover and buffer. The yearly price (10 months' price for 12, price list v11) came with the plans on 4 Dec 2026; downgrade rollover is P7 (the lower plan's 20%). | §17.4 |
| D-25 | **No pause.** A business that stops using Zella Voice cancels and can return later. (A business is paused by Zella Voice only for non-payment, REQ-BIL-33.) | §17.8, REQ-LC-20 |
| D-10 | Leave a **short, professional voicemail** where permitted; no sensitive details; then one contextual message. | §13.7 |
| D-11 | Not decided separately; missed-call rules apply only when the caller's number is known (REQ-MC-12). | §12 |
| D-12 | **Immediate missed-call text** (consent permitting); AI callback 2–5 min later after verification; attempts from the plan (2 until plans exist), 2–3 h apart; a contextual text between them; anonymous callers → staff task; medium-risk spam → review queue, no callback. | §12 |
| D-13 / D-27 | Recording **off** until legal review. Retention: recordings **30 days** (D-291, 13 Dec 2026; 90 days under §23.1c, before that 30), transcripts **90 days**, message bodies **2 years**, audit and security logs **7 years**, cancelled business **30 days** after cancellation; configurable per platform and industry; **legal review before launch**. | §20 |
| D-14 | **United States only** at launch; multi-country ready; India not enabled until reviewed. | header, §20 |
| D-15 | **Staff-managed check-in** first; self check-in designed for later. | §15.2 |
| D-20 | **Lower-risk industries first**; regulated industries after legal review, with stricter settings. | §22 |
| Templates | Fully editable except **protected compliance content**. | REQ-MSG-06 |
| Reminders | Schedule by notice period (REQ-MSG-30); informational; replies understood. | §14 |
| Two-way messaging | The AI replies by text and email, with staff takeover. | §14.3 |
| Knowledge AI | Anthropic drafts; owner approves; per-business budget and alerts; never disables the receptionist. | §16 |

### 23.1a Decided by the owner (16 Nov 2026)

| Topic | Decision | Applied in |
|---|---|---|
| Growth page (REQ-ADM-18, ACC-36) | **Later**, not before launch; `growth.manage` is not created until then. | §2, §10.2, §18.5 |
| Default receptionist script (AI-GLOBAL-PROMPT) | **Later**: no platform wide default script that rolls out to businesses before launch. | §18.5 |
| Weekly platform summary report | **Yes**, for Zella Voice admins; being built in `claude/weekly-admin-report`. | §18.5 |
| Billing emails | **Build now**, held until Stripe and email are live. | §14.4 |
| Audit history (ACC-10) | **Never deleted with a business**: `audit_logs` keeps its rows with `business_id` set to null; the deletion's own row keeps the business id and name. | §7, §20, §29 |
| Test fixtures (UI-35) | Production **configuration** (never customer data) may be copied read only into test fixtures, through an allowlist. | §21 |
| Pay before go live | Applies only once Stripe is live; until then the go live gate doesn't wait for payment. | REQ-LC-14, REQ-BIL-29 |
| Public API, API keys, outgoing webhooks | **Not planned** (recorded in PR #91). | §36 |

### 23.1b Decided by the owner (18 Nov 2026, security audit)

| Topic | Decision | Applied in |
|---|---|---|
| Caller verification (D-18, REQ-ID-01) | Every booking has a **6 character confirmation code** (upper case letters and digits, no 0/O or 1/I/L), unique per business, shown in every booking confirmation and reminder text and email and in the CRM booking view. **Cancelling or moving by phone needs the code**; without it the receptionist offers a message. **Hearing appointment details** needs the name on the booking plus the date, matched to the calling number, and shares nothing else. **3 failed checks per call**, then a message. `update_caller` never overwrites a known customer's email or phone: the change waits for the team to approve. **Message history shows the code masked** (owner, 4 Dec 2026): stored texts and emails keep exactly what was sent, and every read masks it ("Your confirmation code is ••••••"): the views `sms_message_log` and `email_message_log` (the Inbox and Spam page read these), the customer timeline, the customer export and the admin message detail (`sql/zella_message_code_mask.sql`, built, not applied). A later, separate migration removes members' direct reads of `sms_messages` and `email_messages` once the app reads only the views. | §3, `sql/zella_caller_verification.sql`, `sql/zella_message_code_mask.sql` |

### 23.1c Decided by the owner (18 Nov 2026, security audit)

| Topic | Decision | Applied in |
|---|---|---|
| Retention of call recordings and transcripts (D-13, D-27) | **90 days**, deleted automatically (recordings superseded by D-291, 13 Dec 2026: **30 days**, or the plan's or add-on's longer period, Vapi's copy deleted when it ends; transcripts stay 90; `sql/zella_retention_30_days.sql`); the UI, the docs and the privacy policy say the same. The job is real and scheduled, behind the purge switch, off. | `sql/zella_privacy_retention.sql` |
| Privacy policy and terms | Drafted for owner and legal review, naming every processor; linked from both sign in pages; the owner accepts both during onboarding (recorded server side). | `sql/zella_privacy_retention.sql`, `/privacy`, `/terms` |
| AI disclosure and recording line (D-13) | Default greeting "Thank you for calling {business}. I'm the AI receptionist. How can I help you today?"; the AI disclosure can't be removed (checked on the server); "This call is recorded." only while recording is on for the business; recording off by default. Each industry's own default greeting (the one the setup wizard fills in) keeps its opening and closing words and names "the Zella Voice AI receptionist" (for example "Thank you for calling. You're speaking with the Zella Voice AI receptionist. How can I help you today?"), never "I'm Zella" (NN-12; `sql/zella_greeting_brand.sql`, built, not applied). | `sql/zella_call_disclosure.sql`, `sql/zella_greeting_brand.sql` |
| Account deletion (REQ-PRV-01) | The business owner asks in Settings, a Zella Voice admin confirms; the account is frozen (calls and automations stopped) and purged after a 30 day grace period unless cancelled; storage files removed and recordings at Vapi queued for deletion (behind `vapi_deletion_live`, off); audit history kept with business_id null (ACC-10). Every way a business is deleted (this one, the approved purge of a cancelled business, a never finished draft) uses one list of what goes, stays (with its reason) or stops it, `zella_business_purge_rules()`; a table that holds a business's data and is in neither the list nor linked to the business stops the purge (`PURGE_LIST_INCOMPLETE`). Emails waiting in `billing_email_intents` (D-364): those not about money go with the business and those about money stop it, as every billing record does (`zella_business_purge_email_codes()`; a code in neither list stops it). Something of the business a worker has at a provider at that moment makes the purge wait: an account email (`EMAIL_BEING_SENT`), a text, customer email, call, social or review reply, calendar entry, receptionist or texting set up (`WORK_IN_PROGRESS`) a number being bought (`NUMBER_BEING_BOUGHT`) or an email domain still to be removed (`EMAIL_DOMAIN_BEING_REMOVED`, at most a week); `zella_business_purge_sending()`. No phone number is ordered or bought for a business being deleted, and an order never placed is cancelled with it. A domain Resend never confirmed removing, or a receptionist or call Vapi never answered about, raises an alert that outlives the business (ids only) for a person to settle. | `sql/zella_account_deletion.sql`, `sql/zella_business_purge_complete.sql` (built, not applied) |
| Resolution notes left by earlier customer erasures (PRV-5; owner, 4 Dec 2026) | Erasure scrubs `customer_requests.resolution_note` from #215 on. For customers erased before it, a Zella Voice owner runs a one time clean up: `zella_admin_erased_notes_dry_run` (counts per business, legal holds apart, a confirmation to type, audited), a backup of the column, then `zella_admin_erased_notes_clear` (only with that confirmation, a hash of exactly which requests and the words in each, so a changed set or note is refused and the backup can be checked against it; notes of customers with the `customer_erased` audit marker in the same business, requests made before the erasure, never a business on legal hold; one audit record per business, field name and count). Not reversible except from the backup. Built, not applied. | `sql/zella_erased_notes_cleanup.sql` |

### 23.2 Still open

| ID | Decision | Owner |
|---|---|---|
| D-04 | Consent evidence required per lead source for AI-voice calls and automated texts under US rules | owner + counsel |
| D-05 | Public website hosting and Zella Voice sales pipeline scope (the Growth page is later, §23.1a) | owner |
| D-08 | Calendar providers at launch (Apple Calendar is decided: not at launch, §14.4) | owner |
| D-16 | Review requests: service or marketing | counsel |
| D-17 | Which conversation outcomes count as "contacted" | owner |
| D-22, D-26, D-28 | Engineering thresholds: dispatcher "stuck" count, reconciliation delay, calendar staleness | engineering |
| D-24 | Minimum knowledge set before activation | owner |
| D-29 | Waitlist ranking, offer expiry, broadcast mode | owner |
| D-30 | Draft expiry for abandoned Create Business drafts (default built: flag after 30 days, alert once, never delete automatically) | owner |
| D-31 | Monitoring and pager provider | owner |
| D-36 | Late-arrival minutes before staff are prompted to mark a no-show | owner |
| D-33 | Default internal monthly AI budget per business and alert thresholds (75% / 90% proposed) | owner |
| D-45 | ~~Fair-use review multiple~~ **Decided 4 Dec 2026:** 3 times the plan minutes two months in a row; the owner reviews and talks to the business; nothing is cut off automatically (REQ-BIL-25) | owner, closed |
| D-46 | Yearly plans: any annual discount; rollover on downgrade (allowance reset decided: monthly). Probably answered: the price list v11 gives 2 months free a year (plans, 4 Dec 2026) and P7 sets downgrade rollover; owner to confirm closing it | owner |
| D-47 | ~~Founding customers and the 12-month price hold~~ **Decided 4 Dec 2026 (round 6):** plan prices keep the 12-month hold, then 30 days' notice; add-ons have no hold, 30 days' notice at any time (REQ-BIL-35) | owner, closed |
| D-64 | ~~Downgrade and a lost paid add-on~~ **Decided 4 Dec 2026:** it stops at the change unless the owner ticks "Keep as a paid add-on" (§17.3) | owner, closed |
| D-65 | ~~Spend cap and fixed add-on fees~~ **Decided 4 Dec 2026:** the cap counts only extra usage (§17.3) | owner, closed |
| D-106 | ~~The plan's highest monthly spending limit (auto reload)~~ **Decided 5 Dec 2026 (PL4):** the plan's cap from the price list ($100 Core, $300 Nova, $600 Apex); only a Zella Voice owner raises it for one business, audited. Saved limits above it are not rewritten (`DB-5`); what happens to them is proposed in `docs/admin/DEPLOY_ORDER.md`. Built in `sql/zella_auto_reload_cap_max.sql`, applied 8 Dec 2026 (§17.0). **Superseded for the spend cap by D-277 (9 Dec 2026):** the business owner raises it, with no maximum | owner, superseded |
| D-66 | ~~Who can buy add-ons in the CRM~~ **Decided 4 Dec 2026:** the business owner role only, paying first (§17.3) | owner, closed |
| D-67 | ~~Skipping the add-ons step~~ **Decided 4 Dec 2026:** yes, "Continue without add-ons" (§17.3) | owner, closed |
| D-69 | ~~Nova single-automation cap~~ **Decided 4 Dec 2026:** no cap on Nova; Core keeps 2 packs or 4 singles (§17.3) | owner, closed |
| D-70 | ~~Industry-to-pack mapping~~ **Decided 4 Dec 2026:** the same plans and prices for all 28 industries; a business's own industry pack comes with its plan, an extra industry pack is another industry's (§17.3) | owner, closed |
| D-71 | ~~Add-on costs for the margin view~~ **Decided 4 Dec 2026:** the profit view includes add-on costs, for the two owners only (§17.3) | owner, closed |
| D-72 | ~~Who sees costs~~ **Decided 4 Dec 2026 (round 6):** only the two Zella Voice owners, everywhere, never delegated approvers; implemented on `claude/plan-step-ui` (commit 8efb34cd, `zella_can_see_costs`), not merged or applied | owner, closed |
| D-73 | Bills (designer questions, 4 Dec 2026): one rule for how long a bill stays open (48 hours for an admin-made add-on bill against the 7-day default for paid extra lines); whether the business owner can cancel a bill an admin made; how the owner is told (email, in the app, or both); whether the amount stays as quoted when paid later | owner |
| D-74 | ~~An add-on renewal that fails~~ **Decided 4 Dec 2026:** only that add-on pauses at once; calls and the plan keep working; it switches back on when a payment succeeds (§17.3) | owner, closed |
| D-75 | Backend questions (4 Dec 2026): at the contacts limit, refuse only manual adds and imports, never calls; the extra synced calendar allowance needs a v12 price list draft; the seed list of which automations make up each industry's own pack | owner |
| D-68 | Add-ons for counsel: 1-year recording storage, custom brand voice consent, call intelligence mood and lead score in regulated industries, toll-free number verification, new sub-processors (Meta, mailbox access, store platforms, `PRV-8`), automation packs in regulated industries | owner + counsel |
| D-63 | ~~Failed payment of the plan: when answering pauses~~ **Decided 4 Dec 2026:** everything stops immediately, the AI answering included; back on as soon as the current period's invoice is paid (replaced 5 to 6 Dec 2026: back on by turning automatic payment back on, D-153, or through the Pay to resume checkout, D-217). The owner chose this knowing it changes `BIL-6` and affects P1; `BIL-6` is changed in this pull request (REQ-BIL-33) | owner, closed |
| D-76 | ~~While service is stopped for a failed plan payment: what callers hear~~ **Decided 5 Dec 2026:** the call is forwarded to the business's own number (the path the call gate already has) (R12) | owner, closed |
| D-77 | ~~Smaller plans and the web CRM~~ **Decided 4 Dec 2026:** the web CRM is only for Apex and Custom; Core and Nova are app only, blocked on the server (REQ-MOB-01a). **Changed 10 Dec 2026 (D-278):** Nova gets the web CRM too; only Core is app only | owner, closed |
| D-78 | A downgrade from Nova, Apex or Custom to Core: **when web CRM access ends is decided** (16 Dec 2026, D-315 point 4: at the next page load once the Core version takes effect, the period end); still open: what the business is told before then; its data stays either way | owner |
| D-79 | ~~Who approves Custom prices, discounts and trials~~ **Decided 4 Dec 2026:** an approver, meaning either of the two Zella Voice owners or an admin an owner chose (`approvals.decide`; trials also need `billing.manage`), never for their own request (the built code recognises the partner only once `sql/zella_platform_approvers.sql` is applied, a gap, D-80). Approving never grants cost visibility (D-72) | owner, closed |
| D-80 | ~~Is the partner an owner?~~ **Decided 4 Dec 2026:** yes; Zella Voice has two owners, and the partner gets exactly the same platform rights as the owner everywhere. Two-person rules still need both owners (never the same owner twice), nobody approves their own request, sensitive actions keep their second confirmation and audit (`SEC-18`), and the "keep at least one owner" protection counts both. Being built in a separate pull request (`claude/partner-equal-owner`); not live yet Removing or demoting either owner needs both owners: one asks, the other confirms, and the requester can never confirm; the system always keeps at least one owner. Nobody approves their own retention purge run (owner, 4 Dec 2026). A data deletion (purge) run needs one approval from the other owner: one owner asks, the other approves, never the asker; a non-owner admin's request still needs an owner's approval (owner, 4 Dec 2026). | owner, closed |
| D-81 | ~~Emergency when passing calls to a person is off~~ **Decided 4 Dec 2026:** no override and no transfer; the AI directs the caller to emergency services, records the emergency, and alerts the business by email from Zella Voice and the app and CRM pop-up, never a text (changed later the same day); other urgent alerts unchanged (REQ-VOX-04b) The emergency alert email (owner, 4 Dec 2026) always goes to the business's owners and admins and cannot be turned off (other optional emails keep their settings). It says "Emergency reported on a call at <time, business time zone>" with a link to the call and no caller details. A basic form already exists (template N1 through `platform_emails`); the improved version is built, not applied (`sql/zella_emergency_alert_email.sql`, #248). | owner, closed |
| D-82 | ~~How phone designs are decided~~ **Decided 4 Dec 2026:** "Everything related to phone design should be handled by uxkin plugin." Every phone (small screen, 360 px) design decision starts from real app references in the UXKIN tools (`find_ui_references`, `get_journey`), and the pull request names the references used. References are studied as patterns only, never copied: no other product's branding, icons or copy. Adds to `UX-21` and `UX-24`; the design tokens and the rulebook still apply (REQ-MOB-18) | owner, closed |
| D-83 | ~~Emergency outside transfer hours with passing calls on~~ **Decided 4 Dec 2026:** When a business has passing calls to a person switched on but it is outside its transfer hours (closed) and a caller reports an emergency, the AI still tries to pass the call to the business's on-call person. If nobody answers, the business is alerted by the emergency alert email (a business can't turn it off; while `email_live` is off it is only a dry run, so the pop-up and the callback are the alert), the pop-up in the app and the CRM, and one callback. When passing calls is off, an emergency is never transferred (D-81, unchanged). This is how the receptionist handles emergencies under `AI-4` and `AI-20`. The on-call rota (`sql/zella_on_call.sql`) already sends an emergency to the on-call person while closed when transfers are on; this pull request records the decision only and changes no code | owner, closed |
| D-84 | ~~Business data exports~~ **Decided 4 Dec 2026:** A business exporting its own data gets everything, including in sensitive industries: call summaries and call notes always, and transcripts and call recordings only if its plan includes transcripts and call recording (left out when it does not). Zella Voice staff can never open or see that content. Every export is recorded in the audit log (`PRV-3`). This replaces the earlier rule that sensitive industries' exports leave out transcripts and summaries. The export worker (`sql/zella_business_export.sql`, SET-DL-EXPORT) still leaves out transcripts and call summaries in sensitive industries, and recording links, until its code is changed; this pull request changes no code | owner, closed |
| D-85 | ~~Plan costs in admin~~ **Decided 4 Dec 2026:** Plan-save records that hold prices and Zella Voice costs are visible on the Zella Voice admin side only to the two Zella Voice owners. Extends D-72 | owner, closed |
| D-86 | ~~Billing history in a business~~ **Decided 4 Dec 2026:** Every billing audit record (refunds, disputes, plan changes) is hidden from a business's staff and viewers. Owners, admins and managers see them (`TEN-9`) | owner, closed |
| D-87 | ~~Google review profiles (#212, Deep Scan)~~ **Decided 4 Dec 2026:** a business's Google Business Profile is linked only by the business's owner signing in to Google; the location comes from Google's own list for that sign-in, never typed; one business per location across the platform; the refresh token only in Vault; the shared Zella Voice Google login is retired. Plan `docs/archive/plans/2026-12-04-google-profile-sign-in.md` (pull request #265) (approved by the owner, 4 Dec 2026); database `sql/zella_google_profile_sign_in.sql` (`NN-1`, `TEN-4`, `TEN-5`, `TEN-11`, `SEC-1`) | owner, closed |
| D-88 | ~~Business export delivery~~ **Decided 4 Dec 2026 (approval step superseded by D-175):** A Zella Voice owner may approve that a business export runs, but sees only who asked and when, and can never open or download the file. Only the business's own owner who asked gets it, sent to their email as a secure, expiring download link. When it has been mailed, they see a pop-up in the app: "Your export has been mailed." Every step is audited. Only the business owner can ask for a data export; admins and other roles can't (owner, 4 Dec 2026). This replaces today's flow, where the approving Zella Voice owner can download the file. The approval step was removed later (D-175, 5 Dec 2026): an owner's own export runs at once after the business owner confirms with a fresh two step code, and the Zella Voice owners are told; a cancelled business's final export needs no code (D-176, D-196). Not built yet; this pull request changes no code | owner, closed |
| D-89 | ~~Reusing a released phone number~~ **Decided 4 Dec 2026:** A phone number that was released can be given to a different business only with a Zella Voice owner's approval, through the approved number move (an owner's approval plus the 24 hour hold, AA14). Giving it back to the same business needs no approval. Built: `sql/zella_released_number_moves.sql` (built, not applied) | owner, closed |
| D-90 | ~~Google sign-in details~~ **Decided 4 Dec 2026:** (1) only the business's owner connects, changes or disconnects Google; (2) one Google profile per business for now, one per location when Locations (§26) ships; (3) approved but unposted replies wait while Google is disconnected and post if the owner links the same profile again; linking a different profile never posts them there ("Not posted: a different Google profile was connected"); after **7 days** (`google_reply_wait_days`) they show "Not posted: Google was disconnected" and stay in history; (4) the broader "manage your Business Profile" permission is accepted, and the code only reads the profile and reviews and posts approved replies (§39); (5) the person signing in must be an owner or manager of the profile in Google, and Google must show it as verified. Adds to D-87 | owner, closed |
| D-91 | ~~Who assigns work~~ **Decided 4 Dec 2026:** Staff can never assign or claim any record or job, ordinary or private. Only managers, admins and owners assign work. Staff can still work on, update and close what is assigned to them. Added to the §27 permission matrix (`TEN-9`); this pull request changes no code | owner, closed |
| D-231 | ~~Staff and their team's items~~ **Decided 6 Dec 2026:** staff work on, update and close only the records and jobs assigned to them personally, not those assigned to their team. Narrows D-91 and the §27 legend | owner, closed |
| D-92 | ~~Export download link~~ **Decided 4 Dec 2026:** The export email gives the business owner a one-click download link with no extra sign-in. The link opens a Zella Voice page with one "Download your export" button, so mail scanners can't download it. It is valid 24 hours (7 days until D-368), for one business and one export, and stored only as a hash. The stored copy of the email has the link removed, so Zella Voice staff can never use it. Each download is audited. Refines D-88; this pull request changes no code | owner, closed |
| D-93 | ~~Who may use the email actions M14, M8 and M10~~ **Decided 4 Dec 2026:** owners and admins of the business may end Zella Voice support access, stop a move of the business's own number and ask for its texting registration to be sent again. A move can be stopped any time until Zella Voice completes it; preparing it again needs the business's new consent, given after the stop (D-234: the admin form records minutes, so a minute after the stop's own minute). "Fix the registration" shows what the carriers said and a "Send it again" button; the Zella Voice team resubmits by hand (no provider integration). Impersonation is not built now: M14's button works for support access grants only. Plan: `docs/archive/plans/2026-12-04-email-actions.md`. | owner, closed |
| D-94 | ~~Costs hidden from businesses~~ **Decided 5 Dec 2026:** Business owners never see Zella Voice's costs or profit. Plan-save records holding them are hidden from every member of the business, owners included. Owners see their own plan and price in Billing. Extends D-72 and D-85; this pull request changes no code | owner, closed |
| D-95 | ~~How many callbacks a refused or failed transfer creates~~ **Decided 5 Dec 2026:** exactly **one** callback for that call, never two (`AI-20`: "creates one urgent callback and notifies staff"). The calls trigger's urgent "transfer did not connect" callback and the transfer action's "needs a person" callback land on the same open callback of the call, in either order: it is urgent, an emergency callback keeps its words and urgency, and the other reason's words are added to its note. A different call, even from the same caller, keeps its own callback. Built in `sql/zella_one_callback_per_transfer.sql` (built, not applied; after #235) | owner, closed |
| D-96 | ~~Where the AI model name may be shown~~ **Decided 5 Dec 2026:** only to Zella Voice platform admins. Today that is AI and phone > Receptionists ("Platform receptionist") and Security and abuse ("AI second opinion"). It is never shown in the business CRM, the business app, or to callers or customers, including the AI's speech, emails, texts and exports. The value always comes from settings (`AI-19`). `REL-11` still keeps model names out of commits, code and docs. This pull request changes no code | owner, closed |
| D-108 | ~~What the one callback says when an emergency call's transfer failure is reported late~~ **Decided 5 Dec 2026:** the one open callback keeps the "EMERGENCY - " words and urgent priority, in either order. The calls trigger no longer cancels the call's system `needs_human` callback when the provider reports `failed`; the urgent `transfer_failed` lands on it through `zella_create_callback`'s merge (D-95), and when the merge receives an emergency's words over other words, the emergency's become the summary and the earlier words go to the note. A call that is not an emergency gets the same one urgent callback with both reasons (D-95). `sql/zella_emergency_callback_late_failure.sql` (built, not applied) | owner, closed |
| D-111 | ~~The window between the worker's go and its request to Vapi~~ **Decided 5 Dec 2026:** the owner accepts it. No lock is held across a call to Vapi, so a deletion the worker authorized just before a legal hold can still reach Vapi; the hold alerts at once that it "may have been sent", a person follows up with Vapi, and nothing cancelled by a hold is ever retried after the release. An unclear answer from Vapi never blocks a hold (`sql/zella_legal_hold_deletions.sql`, `provider_deletion_sent_before_hold`; PRV-4, NN-11) | owner |
| D-112 | ~~A read only stage for non-payment (#169, A3)~~ **Decided 5 Dec 2026:** no read only stage. When a plan payment fails, every automation and the AI receptionist stop at once (D-63 stands). The business can still sign in; the app and the CRM show a clear alert and notification that its calls are not being handled and that it should pay, with a way to pay. While unpaid, the business can sign in, look at its data and pay, and can't add or change anything until it has paid (owner, 5 Dec 2026, part of D-112). Built as R12 (the database refuses writes, billing and paying stay open); #169's `sql/zella_billing_read_only.sql` (a stage days later, a trigger on eight tables) is not rebuilt; R10 retires files that pointed to it and the "Answering pauses on" wording (`docs/admin/PR169_REBUILD_PLAN.md`) | owner, closed |
| D-113 | ~~The invitation emails switch~~ **Decided 5 Dec 2026:** `auth_invite_emails_live` is a normal live switch (two people to turn on, one to turn off; `sql/zella_live_switches.sql`), it covers every invitation email (staff and business owner), and it is added switched off. Turning it on after the apply is a separate owner approval; production may send owner invitations today, so that approval follows the apply at once (`docs/admin/DEPLOY_ORDER.md`) | owner, closed |
| D-114 | ~~When a number release request expires~~ **Decided 5 Dec 2026:** on its own only while `number_orders_enabled` is off; while it is on, a person decides (no provider key report) | owner, closed |
| D-115 | ~~Owner role changes from the admin's business page~~ **Decided 5 Dec 2026 (superseded for the admin path by D-173):** a role change covers admin, manager, staff and viewer only; making or removing a business owner waits for the ownership transfer feature (G4). Later the same day: Zella Voice admins set roles up to Manager only (D-173), never change an existing Admin's role (D-181), and never deactivate one (D-183) | owner, closed |
| D-116 | ~~Changing plan from the admin's business page~~ **Decided 5 Dec 2026:** included in the #169 rebuild as its own small pull request (R11), built to the 4 Dec catalog-plan decision (a business paying through Stripe picks Core, Nova or Apex; a hand-set price only through the Custom request), without duplicating the plan step (#227) | owner, closed |
| D-117 | ~~Overlapping closed days in the business app~~ **Decided 5 Dec 2026 (admin part removed by D-163):** overlapping closed periods are refused by one shared database rule (`zella_closure_check`, R9). D-163 later the same day: closed days are set only by the business owner in their own app, with no admin page, so the rule applies in the business app only; D-157 sets the overlap cases | owner, closed |
| D-118 | ~~Who retries a stuck call deletion~~ **Decided 5 Dec 2026:** Only the Zella Voice owners, the owner and the partner (D-80), put a stuck Vapi call deletion back in the queue: one that stopped after 10 attempts (a dead letter, with an alert) or one a legal hold left in flight. It needs a fresh two step code, is refused while the business is on a legal hold, and is audited (`zella_provider_deletion_retry`, `sql/zella_legal_hold_deletions.sql`; ARC-4, AUT-5, SEC-18) | owner |
| D-119 | ~~Can a rollback undo a security rule?~~ **Decided 5 Dec 2026:** Undoing a security rule keeps an undo (NN-10), but a guarded rollback runs only after a Zella Voice owner (the owner or the partner, D-80) approved that specific rollback, with a fresh two step code and a reason; the approval lasts 24 hours, is used once, counts only while its giver is still an owner, and both the approval and the run are audited (`sql/zella_rollback_approvals.sql`; guarded: `sql/rollback/zella_admin_mfa_enrollment_rollback.sql` and `sql/rollback/zella_platform_approvers_rollback.sql`; replaces CodeRabbit PRs #245 and #242). Never a free-text bypass | owner |
| D-120 | ~~Can calendar sync change an event it can't verify?~~ **Decided 5 Dec 2026:** before updating or deleting a Google or Outlook calendar event, Zella Voice verifies with the provider that the event exists and belongs to that business's connection (same event, its marker for that booking, in the connected calendar). If it can't be verified, it refuses safely: nothing changes and the item fails with a visible error (`calendar_event_not_verified`). Replaces CodeRabbit PR #251 | Calendar Sync workflow, `n8n/src/calendar-sync-verify.js` |
| D-123 | ~~How a failed payment stops service~~ **Decided 5 Dec 2026:** at once: a past_due plan subscription counts as stopped straight away, through one database check used by the call gate, the automation claims and the write guard (no 5-day wait) (R12) | owner, closed |
| D-124 | ~~Which writes are refused while unpaid~~ **Decided 5 Dec 2026:** members' writes to every business data table the app writes; opt-outs and consent, paying and billing, sign-in, two-step setup and the person's own profile stay allowed (R12) | owner, closed |
| D-125 | ~~Is the payment stop behind a live switch?~~ **Decided 5 Dec 2026:** yes, `payment_stop_live`, off by default; while off it only records what it would have stopped (a dry run) and changes nothing (no call forwarding, no blocked automations, no refused writes); turning it on uses the usual two-owner approval (`ARC-8`, `NN-3`) (R12) | owner, closed |
| D-126 | ~~A stopped business with no number to forward its callers to~~ **Decided 5 Dec 2026:** a fallback (forwarding) number is mandatory when a business is created, so a stopped business always has one. No new caller-facing behavior is built for a missing number. If it is missing anyway, the call gate keeps its safe behavior (it ends the call politely) and raises a platform alert (R12c) | owner, closed |
| D-127 | ~~Returning a released number to a business at its plan's number limit~~ **Decided 5 Dec 2026:** keep refusing it; an admin pauses another of that business's numbers or raises its plan first, then returns the number and moves it (D-89). A returned number is not exempt from the plan limit |
| D-128 | ~~Linking a message from a caller not recognized by caller ID~~ **Decided 5 Dec 2026:** it is linked to an existing customer only when the caller gives that customer's number and at least one more matching detail: their full name, a booking confirmation code, or a detail of one of their bookings (date, time or service). The caller says these; the AI never reads a customer's details out or says which one was wrong (`AI-5`, `SEC-21`). The database checks the match, never the model (`NN-6`, `TEN-11`). Without a match the message becomes a new, separate contact labeled with what the caller said, for staff to link. Not built yet (its own pull request); PR #262 covers `update_caller` only |
| D-131 | ~~Is the fallback number enforced by the database?~~ **Decided 5 Dec 2026:** yes. A live business always has a valid fallback number; it can be replaced but never cleared (`zella_transfer_numbers_us` and admin call routing refuse an empty value); business creation refuses a business without one. Checked on write (a trigger or the functions), never a constraint that would fail on existing businesses; a read-only query in `docs/admin/DEPLOY_ORDER.md` lists businesses missing one before the apply (its own pull request after R12c). D-228 (6 Dec 2026) refines when it is checked: a draft owner invitation during setup is allowed without one; sending the owner invitation, any owner invitation on a live business, and going live are refused without a valid fallback number | owner, closed |
| D-132 | ~~Which member actions stay allowed while a business is stopped for a failed payment, beyond D-124~~ **Decided 5 Dec 2026:** marking notifications read, support tickets, customer data requests, exports, and cancel or delete requests stay allowed; team invitations are refused, except that removing or deactivating a member stays allowed (R12b) | owner, closed |
| D-134 | ~~Should the release rehearsal prove that an undo never loses data?~~ **Decided 5 Dec 2026:** yes. The rehearsal loads sample data into its own disposable copy only (never a template, a shared database or production; `QA-1`, `BIZ-9`): two businesses with customers, bookings, text messages, consent and an opt-out, all obviously fake (`SEC-4`). After each apply and each rollback every row of those businesses must still exist with every value it had, or the run fails. "But later we have to remove them as well": the copy and its sample data are dropped at the end of every run, and the run fails if anything of it is left. Built in `tests/release_rehearsal/sample_data.sql` and `run.sh` | owner, closed |
| D-48 | Trial limits: one trial per business, phone number and card (proposed) | owner |
| D-49 | HIPAA add-on: price, and business associate agreements with every vendor handling the data | owner + counsel |
| D-50 | Tax treatment for the Wyoming LLC: US state sales tax on software (Stripe Tax can calculate and collect it) | owner + accountant |
| D-51 | Stripe account for the Wyoming LLC: verified (EIN, the owner's identity, business address, a US bank account for USD payouts), Billing enabled, sandbox keys made; then the sandbox proofs in `docs/PAYMENTS_ARCHITECTURE.md` §16.8 | owner |
| D-54 | ~~Variable charges in USD~~ **Closed 13 Nov 2026 with the move to Stripe:** auto-reload and yearly pay as you go are off-session charges on the saved card; monthly pay as you go is an invoice item on the renewal invoice (`docs/PAYMENTS_ARCHITECTURE.md` §6.4, §6.9) | — |
| D-52 | ~~Inbound call routing when a call's number and Vapi phone ID match two different businesses' rows~~ **Decided 27 Nov 2026 (refuse and alert):** neither business; treated as an unknown number; Zella Voice admins alerted (REQ-VOX-ISO-06, §23.1d) | — |
| D-53 | ~~Whether n8n workflow failures are emailed to platform admins once email is live, or shown in the dashboard only~~ **Closed 28 Nov 2026 (owner):** the separate migration was dropped; the `workflow_failed` alert rule decides (destination bell keeps it out of email, urgent alerts always email) | owner |
| D-35 | Whether a business may ever override a resource conflict (default: never) | owner |
| D-38 | Platform contact-ceiling values (maximum attempts per sequence, unprompted messages per day) that no plan can exceed | owner |
| D-103 | ~~Missed-call callbacks tried 3 times~~ **Decided 5 Dec 2026 (PL2):** at most 2 call attempts per sequence for every business, now (`COM-4`); the choice of 3 tries is removed, and saved values above 2 are set to 2 with an audit record. **Data change approved by the owner (5 Dec 2026, `DB-5`):** on apply, saved callback settings, open callbacks and industry defaults above 2 are set to 2, old values backed up for an exact rollback, one audit row per business. Built in `sql/zella_call_attempts_cap.sql`, not applied (§9.3). The rest of the ceiling (D-38) stays open | owner, closed |
| D-192 | **Decided 5 Dec 2026 ("AI tries again"):** when a staff member moves a callback whose AI attempts are used up to a new time, it starts a new sequence: attempts reset to 0 and the AI gets up to 2 more calls (`COM-4` counts attempts per sequence). Only a staff member's reschedule does this, recorded in the audit log (`callback.new_sequence`, `DB-13`); a reschedule by the AI or a worker never resets the attempts. Only a callback the AI was calling, while the business's call automation is on. Built in `sql/zella_call_attempts_cap.sql`, not applied (§9.3). Goes with D-103 | owner, closed |
| D-195 | **Decided 5 Dec 2026:** the owner's 5 Dec data-change approval for D-103 (`DB-5`) also covers turning automatic AI calls off (`auto_call`) on open callbacks that have already used all their attempts, when `sql/zella_call_attempts_cap.sql` is applied (one whose final attempt is in progress keeps it). Backed up for an exact rollback and counted in each business's audit row (`exhausted_callbacks_ai_off`). Applying the file still needs the owner's approval of that deploy step (`NN-4`) | owner, closed |
| D-198 | **Decided 5 Dec 2026 (one-time exception to `AUT-6`):** the hand edit of `n8n/workflows/zella-call-intelligence.json` in pull request #717 (commit 74b4e116: its Call plan Code node reads the model only from `call_intel_model`, no fallback model name) is allowed, because that workflow has no source file in `n8n/src` and `node n8n/src/build.mjs` does not write it (checked: a rebuild leaves the file byte for byte unchanged, so it can't undo or change the edit). Held follow-up: give that workflow a source file in `n8n/src` so it is built like the others. Also held (owner, same day): the missing-model alert stays out of #717 (`docs/MEMORY.md`, open problems) | owner, closed |
| D-39 | WhatsApp, Instagram and Messenger as messaging channels: **left out of launch** (owner, 25 Dec 2026); the Meta workers stay in the code, switched off, and no page offers them | decided; counsel reads Meta's terms if they come back |
| D-40 | Push notification service for the installed web app (Web Push directly, or a push provider) | owner |
| D-104 | ~~After-visit check-ins per visit~~ **Decided 5 Dec 2026 (PL7):** at most 1 per visit, for every business; the "after every visit" choice is removed. A business that saved it keeps the saved value, with no effect (`DB-5`). Built in `sql/zella_checkins_one_per_visit.sql`, not applied (§9.3, `COM-4`) | owner, closed |
| D-56 | Owners choosing their own phone tabs: decided as later work, not now (owner, 25 Nov 2026, §23.1d) | owner |
| D-57 | Live call status for the phone's live strip ("Siva is on a call") and unread inbox counts: later, as their own task (owner, 25 Nov 2026, §23.1d) | owner |
| D-58 | ~~The Zella Voice app's look~~ **Decided 20 Dec 2026 (D-328):** the app keeps the Zella Voice colours, tokens and Geist with a modern interface | owner, closed |
| D-59 | ~~How the app is built~~ **Decided 4 Dec 2026 (round 6):** React Native, one shared codebase; the look (D-58) is decided with the owner before app work starts; the written trade-off `ARC-10` requires goes in the app's first pull request | owner, closed |
| D-60 | ~~Sign-in methods beyond email and password~~ **Decided 4 Dec 2026:** email and password, plus Sign in with Apple and Google (each a sub-processor, `PRV-8`; Apple's rule on Sign in with Apple is met). For self sign-up, D-324 (20 Dec 2026): Google, Apple or an emailed code, no password | owner, closed |
| D-61 | App Store and Google Play developer accounts and the publisher name | owner |
| D-62 | ~~Self sign-up details~~ **Decided 4 Dec 2026:** all 28 industries may sign themselves up (the regulated six only after their legal review, `BIZ-8`); a self sign-up never starts a trial on its own; documents are reviewed by hand first, an ID service later only with the owner's approval (REQ-LC-03) | owner, closed |
| D-105 | ~~Calls at the same time~~ **Decided 5 Dec 2026 (PL3):** from the plan: Core 2, Nova 5, Apex 10; Custom set per business by the Zella Voice owners. Businesses without one of these tiers keep today's platform value (10) until the price list v11 is applied. **Custom with no value set (owner, 5 Dec 2026):** 20 calls at the same time, the price list's Custom number, until a Zella Voice owner sets one. Built in `sql/zella_calls_at_same_time.sql`, not applied (§17.0) | owner, closed |
| D-107 | ~~What a business sees when its AI receptionist can't be served or synced~~ **Decided 5 Dec 2026:** a plain apology, never the technical reason: "Sorry, Zella Voice has a technical issue with your receptionist. We're working to fix it as soon as possible." The reason (`agent_config_versions.sync_error`, `assistant_deliveries.problems`) can quote AI model settings (D-96), so it stays visible to Zella Voice admins only. The database stops sending it to members (`UX-3`), not only the screen: `sql/zella_receptionist_problem_privacy.sql` (built, not applied) | owner, closed |
| D-109 | **Decided 5 Dec 2026 (owner):** every Zella Voice automation, workflow, scheduled job, webhook and background task verifies the business tied to each event from the trusted stored record, never the payload; every record it reads or changes, and every external action (call, text, email, provider call), must belong to that business; mismatched or unverifiable business data is refused, recorded with a reason, alerted and never guessed. Whether each existing path meets it is being checked by the isolation audit | owner |
| D-145 | ~~Owner invitations while invitation emails are off~~ **Decided 5 Dec 2026:** business invitation emails (owner and staff) stay behind `auth_invite_emails_live` (D-113) only until launch. While it is off, Finish setup still finishes and switches the business on; the invitation is saved as pending, never marked sent, a dry run is recorded, and the page says "Saved, not emailed" (one label on every invitation screen; the action is Send again, D-168). Send again and staff invitations work the same. At launch the owner turns the switch on once (#169 rebuild R6) | owner, closed |
| D-199 | ~~Send again's checks and re-dating, and a switch-off after the press~~ **Decided 5 Dec 2026:** option B. The business app's Send again is one request to `staff-invite`, which asks the switch and then runs the role checks, limits and re-dating in the server only `zella_staff_invite_resend` right before the email; `zella_resend_invitation` no longer re-dates. A Send again while invitation emails are off changes nothing, even when they go off after the press (D-187, CodeAnt on #704) | owner, closed |
| D-187 | ~~Send again while invitation emails are off~~ **Decided 5 Dec 2026:** while `auth_invite_emails_live` is off, Send again extends nothing and changes nothing (`zella_resend_invitation` refuses `INVITE_EMAILS_OFF` after its authorization checks); pressing it shows a pop-up saying emails are off and who turns them on (the business app never names the switch; admin owners get Open Switches); never turned on automatically (`NN-3`). Refines D-145 (#704) | owner, closed |
| D-146 | ~~Are Zella Voice's own admin invitations behind the switch?~~ **Decided 5 Dec 2026:** no. Invitations to Zella Voice's own admins (`admin_invite`) always send and never ask `auth_invite_emails_live` (#169 rebuild R6, tested in `invite_gate_test.ts`) | owner, closed |
| D-150 | ~~Admin invitations while a business is stopped for non-payment~~ **Decided 5 Dec 2026:** refused, the same rule for everyone (D-132). Built in R8 (#705): invite and Send again ask `zella_payment_stop_note(business, 'writes')` and refuse `PAUSED_FOR_PAYMENT` while the stop is enforced (a dry run is recorded and goes ahead); the R8 files refuse to apply (`PAYMENT_STOP_MISSING`) until `sql/zella_payment_stop.sql` (#671) is applied | owner, closed |
| D-151 | ~~Is the business owner told when a Zella Voice admin invites someone?~~ **Decided 5 Dec 2026:** always. One in-app notification to each active owner through `staff_notifications` (`staff_invited_by_zella_voice`), no name or email address in it so a push carries no personal data (#169 rebuild R8) | owner, closed |

### 23.1d Decided by the owner (24 to 27 Nov 2026)

| Topic | Decision | Applied in |
|---|---|---|
| Decisions given in chat (24 Nov) | Written into this document (and the rulebook when it is a rule) in the same pull request as the work that implements them; a decision with no code change goes in its own docs pull request straight away; always logged in `docs/MEMORY.md` with its date (`AGT-9`). Audit of the chat: `docs/archive/OWNER_DECISIONS_AUDIT.md` | `AGT-9` |
| CodeRabbit findings (25 Nov) | (The reviewer is CodeAnt AI since 5 Dec 2026, D-122.) Claude fixes every finding itself, requests a new review, and merges only when every merge condition holds | `docs/MEMORY.md` §1, `NN-5` |
| Full review before merge (25 Nov) | "Make sure coderabbit review everything": the last review before a merge is a full review of the final head, not an incremental one (since 5 Dec 2026 the reviewer is CodeAnt AI, D-122, and the command is `@codeant-ai: review`, posted only by the owner; it was "@coderabbitai full review") | `docs/MEMORY.md` §1 and §5, `NN-5` |
| Limits and caps (25 Nov) | Zella Voice admins set every plan limit and cap at Create Business and can change them later; the business owner may choose a lower monthly spending limit and what happens at the limit, never above the plan. **Changed by D-277 (9 Dec 2026):** the business owner raises their own monthly spend cap, with no maximum | REQ-BIL-01, REQ-BIL-23, REQ-BIL-32, D-44 |
| Silent callers (25 Nov) | After 1 minute with no voice the receptionist ends the call politely | REQ-VOX-13, `AI-24` |
| Urgent texts (25 Nov) | Always on for team members; only the business owner changes who receives them | §28, REQ-CRM-23 |
| CRM polish (25 Nov) | The owner approved 26 polish changes to the CRM Today page ("yes to whole CRM"): polish only, Glass, the dock, the picture palette and the Zella Voice brand kept; no feature, section or order changes; Today's subtitle is the date, with the business name on a second, quieter line (revised the same day: no "A · B" meta line); the motion changes (no lift, bounce, spring, shine or ripple; one easing curve) apply to every CRM page; the admin dashboard does not change. List in `docs/DESIGN_SYSTEM.md` (CRM polish) and `docs/ZELLA_COPY_CHANGELOG.md` | `web/src/styles/crm-polish.css`, `web/src/BusinessToday.jsx`, `AGT-9` |
| Admin dashboard polish (25 Nov) | 21 admin dashboard design changes approved: polish only, Glass and the brand kept, admin only (the CRM does not change) | `docs/DESIGN_SYSTEM.md` "Admin polish" |
| Phone navigation (25 Nov) | All of P1 to P29 of the phone navigation proposal are approved for **both** apps ("Yes to all"): a bottom bar with five tabs, the side panel, bottom sheets, a sticky main action, skeletons, pull to refresh, swipe rows with visible buttons, toasts with Undo and a live strip. The admin gets the full version too | REQ-MOB-02, REQ-MOB-04 to REQ-MOB-11 |
| Phone menu button (25 Nov) | On phones the header menu button is removed; More opens the side panel | REQ-MOB-05 |
| Phone tabs by industry (25 Nov) | Restaurant: Today, Calendar, Tables, Inbox, More. Salon: Today, Calendar, Clients, Inbox, More. The work tab says "Calendar" for every industry | REQ-MOB-04 |
| Admin phone tabs (25 Nov) | Overview, Businesses, Support, Operations, More | REQ-MOB-04 |
| Owners choosing their own tabs (25 Nov) | Later, not now | §23.2 (D-56) |
| Live call status (25 Nov) | Later, as its own task: no "call in progress" strip and no unread inbox counts. The live strip shows only what existing data supports: callers waiting for a person (CRM) and open incidents (admin) | REQ-MOB-08, §23.2 (D-57) |
| Phone breakpoints (25 Nov) | Under 768 wide: the bottom bar and side panel in both apps, including the admin from 600 to 767. From 768 to 1023 the icon rail stays as before | REQ-MOB-11 |
| REQ-MOB-12 | **"Needs you now" in the notification bell** (owner, 25 Nov 2026): the CRM bell lists one note per item Today's "Needs you now" shows (each caller waiting for a person, each overdue task, the calls to review in Spam protection), counted in its unread total, on every screen size; a tap opens the same page as the item. Built in the app from the data "Needs you now" already reads (`web/src/crm/needsNowNotes.js`), never written to `staff_notifications`, whose rows are picked up for email, text and push delivery: these stay in the app (no live sending without approval). A note leaves the bell as soon as its item is dealt with; read state is kept on the device per business. A server notification about the same call or task (`escalation_unacknowledged`, `task_overdue`) is not shown twice, and leaves the bell (marked read when unread) once that call or task is dealt with, proven by a read newer than it that worked and holds every row its count says exist (the waiting callers are one request with an exact count, up to 500). A source whose read failed keeps its last items, says some of it couldn't be checked, and never clears anything or forgets read notes. |
| Needs you now in the bell (25 Nov) | "Needs you now should show in the notification": every item in Today's "Needs you now" (callers waiting for a person, overdue tasks, calls to review in Spam protection) is also in the CRM notification bell and its unread count, on phones and desktops, and opens the same page. In the app only: no text, email or push | REQ-MOB-12 |
| CRM look (25 Nov) | The owner approved the CRM items C9, C10, C16, C17, C18, C27, C29, C37, C40, C41, C42 and C51 ("yes to all A and C") for every CRM page except Today: grey icons without coloured tiles, the accent only for today, quiet notification pop ups, readable Glass floor plan names, calmer charts and stars; no feature, section or order changes; the admin dashboard does not change | `web/src/styles/crm-look.css`, `docs/DESIGN_SYSTEM.md` "CRM look" |
| Admin pages polish (25 Nov) | Every admin page except Overview ("yes to all A and C", items A1 to A59 without the phone items): real icons, the approved weights, no text under 12px, neutral notes, number colours as a small dot, corner steps, calm wizard motion, quiet row danger buttons, readable audit changes. Polish only: features, sections and their order stay; admin only (the CRM does not change) | `docs/DESIGN_SYSTEM.md` "Admin pages polish" |
| Wording (27 Nov, changed 28 Nov) | 27 Nov plain and calm, changed 28 Nov: playful notifications back, money and service serious. CRM notifications and success toasts may be playful (variants, jokes, exclamation marks); money and billing, service problems, errors, urgent or safety alerts (server's own title) and security stay plain and serious, one line each. One name, "AI receptionist" (the business's own name for it may stay); the admin menu says "AI receptionists". US spelling, one term per concept, sentence case, no hyphens (except the billing words add-on, add-ons, one-time, 6-digit, 5-day and sign-in, owner 4 Dec 2026, `BRD-6`), commas instead of middle dots, no raw server errors on screen. Frontend and email wording only | `docs/DESIGN_SYSTEM.md` Writing guide, `docs/MEMORY.md` §5, `AGT-9` |
| Admin and CRM page audits (25 Nov) | Every item approved, "yes to all A and C" (admin A1 to A59, CRM C1 to C51), built in batches. The wording batch: labels in sentence case, "and" for "&" in the CRM, the line above each title names its sidebar place, titles match the sidebar, times, phone numbers and time zones in words (`web/src/lib/format.js`), one ellipsis for "still working", failed loads say what didn't load with Try again, empty lists offer their add button, no file names or database talk on admin screens. Frontend wording only | `docs/ZELLA_COPY_CHANGELOG.md`, `docs/PRODUCT.md` §8 and §9, `AGT-9` |
| Who connects the mailbox (27 Nov) | "Owner, plus admin link": the business's owner connects Gmail or Outlook from CRM Settings at any time; during Create Business a Zella Voice admin can also email the owner a one time "Connect your mailbox" link (single use, 7 days, a hash only, bound to the business and the owner, the role checked on the server; the admin never gets mailbox access; sent through the platform email path, held while `email_live` is off) | §14.4, REQ-BEM-01 to REQ-BEM-06 |
| Mailbox daily limits (27 Nov) | 80% of the provider's limit with per minute pacing: free Gmail 400 a day, Google Workspace 1,600, Outlook.com 240, Microsoft 365 8,000, at most 20 a minute for all; a type that can't be determined gets the provider's lowest cap; at the cap the business's emails go from Zella Voice's address with its name (superseded by D-263, 8 Dec 2026: no customer email from a Zella Voice address) | §14.4, REQ-BEM-10 to REQ-BEM-14 |
| Pending email domains (27 Nov) | An unverified domain registered with Resend is removed automatically after 7 days, with reminder emails on day 2 and day 5 (platform email path, held while `email_live` is off); a Zella Voice admin can remove one at once; until removal the business sends from Zella Voice's address with its own name (superseded by D-263, 8 Dec 2026: no customer email from a Zella Voice address); any scheduled job is created switched off | §14.4, REQ-BEM-20 to REQ-BEM-26 |
| Call routing conflict (27 Nov) | "Refuse and alert": when a call's number and Vapi phone ID point to different businesses, use neither; treat it as a call for an unknown business with a neutral message naming no business; load no business configuration, caller context or records; alert Zella Voice admins through the existing admin alert | REQ-VOX-ISO-06, D-52, `TEN-12`, `sql/zella_call_routing_conflict.sql` (built, not applied) |
| No card details (27 Nov) | A platform rule for every business that businesses can't override: the receptionist never asks for, reads back or records payment card numbers, security codes or bank details; a caller who starts to give them is politely stopped and told the business will send a secure payment link or have a staff member follow up | REQ-VOX-14, `NN-9`, `AI-25`, `sql/zella_no_card_details.sql` (built, not applied) |

### 23.1e Decided by the owner (2 Dec 2026)

| Topic | Decision | Applied in |
|---|---|---|
| Who "the owner" is | "Me and my partner can do everything": the two owners may each give any approval reserved for the owner. Only the two of them approve a live switch, a number order (a self signed-up business's first number is bought when an owner approves the sign-up, D-320, REQ-LC-03), anything that costs money (discounts, Custom prices and trials: an approver, D-79); other platform admins ask and do daily work | Rulebook "Who the owner is" |
| Turning a switch on and off | On needs both the two owners: one asks, the other approves; when another admin asks, both approve. Off: either of the two owners ("only you two"); other admins ask, which alerts both | Rulebook Part 3, REQ-ADM-16 |
| Moving a number between businesses | Any admin prepares it; an owner (either of the two owners) approves, with the business's consent and a 24 hour hold | Rulebook "Who the owner is" |
| Contact hours clock | "The automation will act according to that specific business time zone": every message window is on the business's (or location's) clock; when the recipient's zone is known, nothing reaches them before 07:00 or after 21:00 there, and calls also meet US calling-time rules. Replies and messages caused by the customer's own action go at once, at any hour, without the night check (AA25). Work with no allowed time at all is skipped with the reason `no_allowed_time` and one staff task (AA26). Decisions AA20, AA21, AA25 and AA26, written up in §9.6 on `claude/timezone-automations` (#190) | `COM-3`, `DB-10`, D-03 |
| Late bookings | Reminders follow how far ahead the booking was made (`COM-15`); a planned reminder time moves only earlier; a reminder prepared late waits for the next allowed time before the visit (owner, 3 Dec 2026); one with no such time before the visit is skipped with the reason `no_time_before_visit` (`AUT-4`), never sent at night, and the confirmation stands. Decision AA22, written up on `claude/timezone-automations` (#190) | `COM-3`, `COM-15` |
| Location settings | Settings resolve platform → industry → business → location → record; a location uses the business's setting unless changed for it. Its phone number is never inherited: each location has its own dedicated Zella Voice number (`COM-11`) | `ARC-6`, §6.11, REQ-LOC-09 |

### 23.1f Decided by the owner (4 Dec 2026)

| Topic | Decision | Applied in |
|---|---|---|
| Plans | Ready plans Core, Nova and Apex from the price list, plus Custom plans for bigger businesses through a request and approval. Every plan includes the CRM. Replaces "every plan is typed by hand" | REQ-BIL-01, §17.1a, `BIL-8` |
| Changing plan | The business owner changes plan or add-ons in the CRM (app or web); Custom needs approval. Zella Voice admins can also change them from the admin (`billing.manage`, two step sign in, audited) | REQ-BIL-01 |
| Callback attempts (5 Dec, D-103) | At most 2 call attempts per sequence for every business (PL2, `COM-4`); the choice of 3 tries is removed; saved values above 2 become 2, recorded in the audit log | §9.3, `COM-4` |
| Upgrades and downgrades | Only the owner changes the plan, in the CRM or by phone after a code check (13 Dec, D-290). Upgrade: as soon as it is paid, the provider's prorated amount for the rest of the period, no setup fee difference, shown and paid with the saved card. Downgrade: from the end of the billing period, nothing due, no refund, cancellable before then | REQ-BIL-01, REQ-BIL-30 |
| Self sign-up | Businesses can sign themselves up in the app or on the website, alongside team-created businesses, with the same steps (D-319, D-324): account (Google, Apple or an emailed code, no password), consent, business, receptionist, plan, review, payment (never a trial, D-79), then the checklist (ID after payment, D-321; phone; notifications; a test call, recommended) and a Zella Voice owner's approval (D-320). Nothing goes live before approval and the go live checks. Behind `self_signup_live`, off. Replaces D-06 | REQ-LC-03, REQ-BIL-29, `BIZ-9`, §10.21 |
| Free trial | No plan includes a trial. An approver decides, per business, who gets one (any plan; who approves: D-79 row below); it is off unless they turn it on. With a trial the owner adds a card on the setup link, nothing is charged during the trial, and the setup fee and first payment are charged when it ends unless they cancel; without one, the owner pays when finishing setup | REQ-BIL-11, REQ-BIL-12 |
| Discounts | Every plan-fee discount, Custom included, needs the approval of an approver (replaces "approval above 10%"; who approves: D-79 row below) | §17.3a, REQ-BIL-27 |
| Custom minimum | At least 10 users **and** (4 or more locations **or** 3,000 or more minutes a month), checked against the business's real size, never the allowances typed; a written "Why Custom" is required | §17.0 |
| Refunds | 24 hours from payment for the plan fee; the setup fee and unused packs too if onboarding work hasn't started; usage is never refunded (replaces the 30-day guarantee and the 48 hours) | REQ-BIL-38 to 42, `BIL-10` |
| Rollover | Minutes only (P7), up to 20% of the plan's minutes for one month; texts and emails never roll over | REQ-BIL-19 |
| Auto reload limit (5 Dec, D-106) | The highest monthly auto reload limit a business may set is its plan's cap from the price list (Core $100, Nova $300, Apex $600); only a Zella Voice owner raises it for one business, with a reason, audited. Saved limits above it are kept, not rewritten | REQ-BIL-23, §17.0 |
| Add-ons | Add-ons v3: automation add-ons, service add-ons and usage packs, one price on every plan, no setup fee; the 8 most popular marked | §17.3 |
| Add-ons at launch | **Superseded in part by "Add-ons not sold until enforced" and "Add-ons, round 1" below:** extra call lines, synced calendars and CRM contacts are hidden until their limits are built. As first decided: only add-ons that work today are offered. Each other add-on has its own sellable switch, off by default, turned on by the owner once proven. At launch: extra users, numbers, call lines, synced calendars, CRM contacts; automation packs (once dispatch is tested); advanced spam protection; daily owner summary; detailed reports. Hidden until switched on: Facebook and Instagram leads, call intelligence, custom brand voice, toll-free number, online store, auto knowledge refresh, website and Google leads if not proven, inbound email assistant | §17.3, `ARC-8` |
| Call recordings on Core | ~~The $19 a month add-on can be bought, but billing starts only when recording is switched on~~ **Replaced in round 3, below** | §17.3 |
| Add-ons on yearly plans | Billed monthly and separately, on the same day, at the monthly price; no 2 months free on add-ons | §17.3 |
| Add-ons on upgrade | An add-on the new plan includes is credited at once for the unused part, on the same prorated upgrade charge (replaces "from the next bill") | §17.3, REQ-BIL-30 |
| Billing words | Only add-on, add-ons, one-time, 6-digit, 5-day and sign-in keep their hyphen in text people read | `BRD-6`, `docs/DESIGN_SYSTEM.md` (on `claude/plan-step-ui`) |
| Sales tax wording | Every total says "Plus applicable sales tax" (the plan step's words on `claude/plan-step-ui`); the tax itself stays open (D-50) | REQ-BIL-36 |
| Spanish | English, Spanish or both are included in every plan at no extra cost | REQ-BIL-01 |
| Profit check | Cost and margin are shown only to the two owners, everywhere, never to delegated approvers (round 6, closes D-72); the profit view includes add-on costs (round 2). Implemented on `claude/plan-step-ui` (commit 8efb34cd) | §17.1a, §17.3 |
| Zella Voice app | A downloadable app on the App Store and Google Play for owners and their team, on the same backend; designed with the UXKIN plugin from the owner's Stitch file; look decided later. Published in the United States only; the platform admin controls app and self sign-up businesses like any other | REQ-MOB-01, REQ-MOB-13 to 17, `UX-24` |
| Longest call | 10 minutes, then a transfer or a message; replaces the 20-minute rule | REQ-BIL-24, §17.0 |
| After-visit check-ins (5 Dec, D-104) | At most 1 per visit, for every business (PL7); the business setting "after every visit" is removed. A second check-in for the same visit is skipped with its reason; a saved "after every visit" has no effect and is not rewritten | `COM-4`, §9.3 |
| Calls at the same time (5 Dec, D-105) | From the plan: Core 2, Nova 5, Apex 10; Custom set per business by the Zella Voice owners (audited). Until the price list v11 is applied, businesses on other tiers keep the platform's 10 | §17.0, `BIL-8` |
| Cancellation | Service continues to the end of the paid period, no refund for the rest (the price list's "promptly" is replaced) | REQ-BIL-44 |
| First number at self sign-up | ~~Bought instantly once the business has paid and passed the ID check~~ **Replaced by D-320 (20 Dec 2026):** reserved at sign-up, bought only when a Zella Voice owner approves the sign-up. Keeping the existing number by forwarding at sign-up; moving it in later (D-332). Extra numbers later and number moves keep their approvals | REQ-LC-03, REQ-LC-10, §10.21, rulebook "Who the owner is" |
| Data after cancellation | Deleted 30 days after cancelling, after an export offer (`PRV-4` stands; the price list's "kept until asked" is replaced) | REQ-BIL-49, `PRV-4` |
| Round 5 | Document checks at sign-up: the Zella Voice team reviews uploads by hand first; an ID service (such as Persona) later, only with the owner's approval as a new sub-processor (`PRV-8`, `VEN-6`). Self sign-up, when that phase opens: all 28 industries; dependency: `BIZ-8` keeps the regulated six closed until their legal review. Self sign-up never starts a trial on its own; only an approver gives trials (D-79). App sign-in: email and password, plus Sign in with Apple and Google (for self sign-up, replaced by D-324: Google, Apple or an emailed code, no password). Closes D-60 and D-62 | REQ-LC-03, REQ-LC-21, §17.0 |
| Round 6 | Plan prices keep the 12-month hold, then 30 days' notice; add-ons: 30 days' notice at any time, no hold (D-47). Costs and profit only for the two owners, never delegated approvers (D-72). The app is built with React Native, one shared codebase; the look (D-58) is decided with the owner before app work starts (D-59). Plan payment failure: the owner said "immediately" (closed later the same day, row below) | REQ-BIL-35, §17.3, §23.2 |
| Failed plan payment | Everything stops immediately, the AI answering calls included; data is never deleted for non-payment inside the export window. The owner chose this knowing it changes the grace policy and affects P1 (closes D-63). **Changed 5 to 6 Dec 2026:** calls go to the fallback number while stopped (D-76); service resumes by turning automatic payment back on (D-153) or through the Pay to resume checkout (D-217), not by paying the current period's invoice | `BIL-6`, REQ-BIL-06, REQ-BIL-33 |
| Sub-processors for sign-in | Apple and Google approved as sub-processors for Sign in with Apple and Google (`PRV-8`) | §39 |
| BIZ-9 wording | Accepted as written in this pull request: no number is bought until identity is verified, a plan is chosen and payment is confirmed (while payments are live); nothing goes live or contacts a customer until every go live check passes, including the test calls on that number. The owner's merge of #214 is the written approval | `BIZ-9`, REQ-LC-03 |
| Automations on screens | 10 standard automations per plan, as the price list (12 on Nova, 15 on Apex); the add-ons list's "9 Essentials" is the subset naming, not the screen count | §17.0 |
| Erased customers' old notes | Notes left on customers erased before #215 are cleaned up by a separate, owner-approved change: dry run first (counts per business, no contents), owner approves, then it clears only resolution notes of already-erased customers and writes an audit record; applied after #215's migration | `PRV-5`, §20 security table |
| Backend schema doc | `docs/BACKEND_SCHEMA.md` shows only what is live: regenerated when a migration is applied to production, never for built-but-unapplied work (CLAUDE.md wording proposed in #214) | CLAUDE.md, `docs/SCHEMA_STATUS.md` |
| Exact rollbacks | Rollbacks stay exact (`NN-10`, `DB-4` unchanged); PRs #206, #208, #216 and #217 closed by the owner | `NN-10`, `DB-4` |
| Legal hold and provider deletion | A legal hold always wins over provider recording deletion: it stops queued deletions at once; a deletion already in progress at the provider raises a team alert for a person to check. Rebuilt as a new migration (#220), never an edit to an applied one | §20 security table, `PRV-4`, `DB-7` |
| Booking codes in message history | Stored records of sent texts and emails stay as sent; the code is masked when shown (••••); history is never rewritten (#222) | §20 security table |
| Google review profile | The business owner proves ownership by signing in to Google (Business Profile authorization); only a verified profile can be linked and used for review replies (#212); D-87 and D-90 (built as `sql/zella_google_profile_sign_in.sql`, not applied). The Business Profile API scope is approved (read the connected business's profile and reviews, post owner-approved replies, only for businesses that connect) | §39, `PRV-8`, `VEN-6` |
| Emergency reporting | Can never be turned off by a business; always on for every business (#228) | REQ-VOX-04a, `AI-4` |
| One callback per refused transfer (5 Dec, D-95) | A refused or failed transfer creates exactly one callback for that call, never two. It is urgent (`AI-20`); an open emergency callback keeps its words and urgency; the other reason's words are kept as a note; a different call from the same caller keeps its own callback | REQ-VOX-06, `AI-20`, `ARC-7`, `sql/zella_one_callback_per_transfer.sql` (built, not applied; after `sql/zella_tool_policy_shared.sql`) |
| Emergency callback keeps its words (5 Dec, D-108) | When an emergency call's transfer fails and the provider reports it later, or the failure comes first and the emergency after, the call's one open callback stays urgent and keeps the "EMERGENCY - " words; the transfer's words go to its note. No callback is cancelled for a failed transfer any more; a connected transfer still closes the system "needs a person" callback | REQ-VOX-06, `AI-20`, `ARC-7`, D-95, `sql/zella_emergency_callback_late_failure.sql` (built, not applied) |
| Calendar link fields (#210) | Rework approved: the calendar link fields are protected by a database check compatible with the Locations work; the live calendar workflow change is reviewed separately | §14, `NN-6`, `NN-3` |
| Billing migration order | The billing migrations are applied in this order: sign-up payment (`sql/zella_stripe_owner_pay.sql`) first, then the rollover cap (`sql/zella_rollover_minutes_cap.sql`), the 90-day packs (`sql/zella_pack_90_days.sql`), then the onboarding 90-day packs (#230). PR #233 implements the order (`docs/admin/DEPLOY_ORDER.md` there). Each apply still needs the owner's approval (`NN-4`) | `docs/admin/DEPLOY_ORDER.md` (#233) |
| Billing email chain | The email fixes (`sql/zella_billing_email_fixes.sql`) first, then the sign-up payment file on top; the date format file (`sql/zella_money_dates.sql`) goes last and waits for the combined messaging-safety migration below | `docs/admin/DEPLOY_ORDER.md` |
| Messaging-safety migrations | `sql/zella_contact_window.sql` and `sql/zella_live_switches.sql` are combined so both rules apply (contact windows and live switches), in a separate, careful pull request (in progress); neither is applied alone over the other | `COM-3`, `ARC-8`, `NN-3` |
| Team-created businesses and the invite link | Businesses that want a Custom plan, and anyone who can't sign up themselves, are created by the Zella Voice team in the admin panel, which sends an invite link. On a phone the link first asks them to download the Zella Voice app, or opens it when installed; on a computer it finishes setup on the web (same steps) and offers the app. Then: set password, verify documents, review the plan, pay (while payments are live), dashboard | REQ-LC-03, REQ-LC-21, REQ-MOB-01a |
| App and web CRM | The app is for every business. Smaller businesses don't need the web CRM; the web CRM dashboard is mainly for bigger businesses (Custom and larger). Whether smaller plans are blocked or only not pointed to it was open (D-77), closed below | REQ-MOB-01a |
| Web CRM by plan (closes D-77; D-278) | The web CRM dashboard is available to Nova, Apex and Custom businesses, which can also use the app (Nova added by the owner on 10 Dec 2026, D-278). Core businesses are app only and cannot access the web CRM: blocked by the server and the database, not just hidden (`UX-3`, `NN-6`). Built (D-307, 15 Dec 2026, not applied): the capability `zella_web_crm` (Nova, Apex, Custom and no saved plan true; Core and an unreadable tier false, `WEB_CRM_NOT_IN_PLAN`; admins true). Decided by the server, refused by the web client, not yet enforced on the server; full enforcement comes with the app (option 2) (REQ-MOB-01a). Open: what the business is told before web access ends on a downgrade to Core (D-78; when it ends is decided, D-315 point 4) | REQ-MOB-01a, REQ-LC-03 |
| Who approves (D-79) | Custom prices, plan-fee discounts and turning on a trial are approved by an approver: either of the two Zella Voice owners or an admin an owner chose (`approvals.decide`; a trial also needs `billing.manage`), never for their own request. Both owners are approvers (D-80); the built code recognises the partner only once `sql/zella_platform_approvers.sql` is applied, a gap to close. Costs, margins and profit warnings stay visible only to the two owners (D-72); approving never grants cost visibility. Matches #227's plan step (`zella_can_approve`, `zella_can_see_costs`) | REQ-BIL-01, REQ-BIL-11, REQ-BIL-27, §17.3a, rulebook header |
| Custom below the minimum at approval | If a Custom request falls below the current minimum price by the time it is approved and has no written reason, the approver may type the reason while approving; saved with the approver's name and time and audited. Without a reason the approval is refused | §17.0, REQ-BIL-01 |
| Two owners (D-80) | Zella Voice has two owners, the owner and the partner, and both are owners. The docs say "an owner (either of the two owners)" where they said "the owner or the partner", and "the two owners" for D-72 and D-79. Equal rights (owner, 4 Dec 2026): the partner gets exactly the same platform rights as the owner everywhere. Two-person rules still need both owners (never the same owner twice), nobody approves their own request, sensitive actions keep their second confirmation and audit (`SEC-18`), and the "keep at least one owner" protection counts both. Being built in a separate pull request (`claude/partner-equal-owner`); not live yet Removing or demoting either owner needs both owners: one asks, the other confirms, and the requester can never confirm; the system always keeps at least one owner. Nobody approves their own retention purge run (owner, 4 Dec 2026). A data deletion (purge) run needs one approval from the other owner: one owner asks, the other approves, never the asker; a non-owner admin's request still needs an owner's approval (owner, 4 Dec 2026). | rulebook header, D-72, D-79 |
| Emergency with passing calls off (D-81) | When a business has switched off "pass calls to a person", an emergency does not override it and no call is transferred. The AI tells the caller to call emergency services, records the emergency (`report_emergency`), and alerts the business at once with an **email from Zella Voice** and the **pop-up in the app and the CRM, never a text** (owner, 4 Dec 2026, changed later the same day). Only emergencies change: other urgent alerts keep today's behaviour, including texts from the Zella Voice platform number to staff who turned text alerts on. Built: the pop-up (`staff_notifications`, read every 20 seconds); built, not applied: the emergency alert email (`sql/zella_emergency_alert_email.sql`, #248, sent only while email is live, `ARC-8`); push to the phone is not built (D-40 open) The emergency alert email (owner, 4 Dec 2026) always goes to the business's owners and admins and cannot be turned off (other optional emails keep their settings). It says "Emergency reported on a call at <time, business time zone>" with a link to the call and no caller details. A basic form already exists (template N1 through `platform_emails`); the improved version is built, not applied (`sql/zella_emergency_alert_email.sql`, #248). | REQ-VOX-04b, `AI-4` |
| Phone design (D-82) | "Everything related to phone design should be handled by uxkin plugin." Every phone (small screen, 360 px) design decision starts from real app references in the UXKIN tools (`find_ui_references`, `get_journey`); the pull request names the references used. References are patterns only, never copied (no other product's branding, icons or copy). Adds to `UX-21` and `UX-24`; the design tokens and the rulebook still apply | REQ-MOB-18, `docs/DESIGN_SYSTEM.md` (Phone navigation) |
| Emergency outside transfer hours (D-83) | When a business has passing calls to a person switched on but it is outside its transfer hours (closed) and a caller reports an emergency, the AI still tries to pass the call to the business's on-call person. If nobody answers, the business is alerted by the emergency alert email (a business can't turn it off; while `email_live` is off it is only a dry run, so the pop-up and the callback are the alert), the pop-up in the app and the CRM, and one callback. When passing calls is off, an emergency is never transferred (D-81, unchanged). This is how the receptionist handles emergencies under `AI-4` and `AI-20`. The on-call rota (`sql/zella_on_call.sql`) already sends an emergency to the on-call person while closed when transfers are on; this pull request records the decision only and changes no code | REQ-VOX-04b, REQ-VOX-06, `AI-4`, `AI-20` |
| Business data exports (D-84) | A business exporting its own data gets everything, including in sensitive industries: call summaries and call notes always, and transcripts and call recordings only if its plan includes transcripts and call recording (left out when it does not). Zella Voice staff can never open or see that content. Every export is recorded in the audit log (`PRV-3`). This replaces the earlier rule that sensitive industries' exports leave out transcripts and summaries. The export worker (`sql/zella_business_export.sql`, SET-DL-EXPORT) still leaves out transcripts and call summaries in sensitive industries, and recording links, until its code is changed; this pull request changes no code | SET-DL-EXPORT, REQ-LC-20, `PRV-3` |
| Plan costs in admin (D-85) | Plan-save records that hold prices and Zella Voice costs are visible on the Zella Voice admin side only to the two Zella Voice owners. Extends D-72 | D-72, §17.1a |
| Billing history in a business (D-86) | Every billing audit record (refunds, disputes, plan changes) is hidden from a business's staff and viewers. Owners, admins and managers see them (`TEN-9`) | `TEN-9`, §27 |
| Google review profiles (D-87) | The Google sign-in that lets an owner prove they own their Google Business Profile is to be built now, as its own pull request, with a plan first for the owner's approval. Reviews stay off (`reviews_live`) until it is done | Google review profile (§23.1f), `ARC-8`, `VEN-6` |
| Business export delivery (D-88) | A Zella Voice owner may approve that a business export runs, but sees only who asked and when, and can never open or download the file. Only the business's own owner who asked gets it, sent to their email as a secure, expiring download link. When it has been mailed, they see a pop-up in the app: "Your export has been mailed." Every step is audited. Only the business owner can ask for a data export; admins and other roles can't (owner, 4 Dec 2026). This replaces today's flow, where the approving Zella Voice owner can download the file. The approval step was removed later (D-175, 5 Dec 2026): an owner's own export runs at once after the business owner confirms with a fresh two step code, and the Zella Voice owners are told; a cancelled business's final export needs no code (D-176, D-196). Not built yet; this pull request changes no code | SET-DL-EXPORT, REQ-LC-20, D-84, `SEC-18` |
| Reusing a released number (D-89) | A phone number that was released can be given to a different business only with a Zella Voice owner's approval, through the approved number move (an owner's approval plus the 24 hour hold, AA14). Giving it back to the same business needs no approval. This pull request changes no code | Number moves (AA14), REQ-LC-10, `COM-11`, `NN-1` |
| Google profile sign-in details (D-90) | Only the business owner connects Google. The person signing in must be an owner or manager of the Google Business Profile, and the profile must be verified by Google. One Google profile per business for now, one per location when Locations ships. On disconnect, approved but unposted replies wait and post only if the owner reconnects the same profile. The broader Google permission ("manage your Business Profile") is accepted, but the code only reads the profile and reviews and posts approved replies. Adds to D-87; this pull request changes no code | Google review profile (§23.1f), D-87, `AI-18`, `PRV-8`, `TEN-14` |
| Who assigns work (D-91) | Staff can never assign or claim any record or job, ordinary or private. Only managers, admins and owners assign work. Staff can still work on, update and close what is assigned to them. Added to the §27 permission matrix (`TEN-9`); this pull request changes no code | §27, `TEN-9` |
| Staff work only on their own items (6 Dec, D-231) | Staff work on, update and close only the records and jobs assigned to them personally, not their team's; §27's `A` means that | `TEN-9`, §27, D-91 |
| Work nobody is assigned to (23 Dec, D-361) | Staff may finish a task, edit or close a record and close a lead that nobody is assigned to; doing so doesn't make it theirs. A callback nobody has still waits for a manager to assign it. Dispatch jobs aren't limited yet: a staff entry has no link to a sign-in | §27, `TEN-9`, D-231 |
| Export download link (D-92) | The export email gives the business owner a one-click download link with no extra sign-in. The link opens a Zella Voice page with one "Download your export" button, so mail scanners can't download it. It is valid 24 hours (7 days until D-368), for one business and one export, and stored only as a hash. The stored copy of the email has the link removed, so Zella Voice staff can never use it. Each download is audited. Refines D-88; this pull request changes no code | D-88, SET-DL-EXPORT, `SEC-16`, `SEC-20` |
| Email actions (D-93) | Owners and admins end Zella Voice support access, stop a move of their own number (any time until it is completed; a new move needs new consent, given after the stop, D-234) and ask for their texting registration to be sent again (the Zella Voice team resubmits by hand). Impersonation is not built now. | §27, `docs/archive/plans/2026-12-04-email-actions.md` |
| Costs hidden from businesses (D-94) | Business owners never see Zella Voice's costs or profit. Plan-save records holding them are hidden from every member of the business, owners included. Owners see their own plan and price in Billing. Extends D-72 and D-85; this pull request changes no code | D-72, D-85, §17.1a |
| AI model name (5 Dec, D-96) | The AI model name is shown only to Zella Voice platform admins. Today that is AI and phone > Receptionists ("Platform receptionist") and Security and abuse ("AI second opinion"). It is never shown in the business CRM, the business app, or to callers or customers, including the AI's speech, emails, texts and exports. The value always comes from settings (`AI-19`). `REL-11` still keeps model names out of commits, code and docs | `AI-19`, `REL-11`, §18.5b, §20, REQ-MOB-13 |
| No read only stage (D-112, 5 Dec 2026) | When a plan payment fails, every automation and the AI receptionist stop at once (D-63 stands). The business can still sign in; the app and the CRM show a clear alert and notification that its calls are not being handled and that it should pay, with a way to pay. While unpaid, the business can sign in, look at its data and pay, and can't add or change anything until it has paid (owner, 5 Dec 2026, part of D-112). #169's later read only stage is not rebuilt | `BIL-6`, REQ-BIL-33, `docs/admin/PR169_REBUILD_PLAN.md` R10, R12 |
| Invitation emails switch (D-113, 5 Dec 2026) | `auth_invite_emails_live`: a normal live switch (two people on, one person off), covering every invitation email, staff and owner, added switched off; turning it on is a separate owner approval right after the apply | `NN-3`, `ARC-8`, R6 |
| Release expiry (D-114, 5 Dec 2026) | A number release request expires on its own (7 days) only while `number_orders_enabled` is off; otherwise a person decides | `ARC-5`, R3 |
| Role changes from the admin (D-115, superseded by D-173, 5 Dec 2026) | Up to Manager only (D-173): never makes someone an Admin, never changes an existing Admin's role (D-181), never deactivates one (D-183); owner changes wait for ownership transfer (G4) | `TEN-9`, `SEC-18`, R7 |
| Admin plan change (D-116, 5 Dec 2026) | Part of the #169 rebuild (R11), to the 4 Dec catalog-plan decision, coordinated with the plan step (#227) | REQ-BIL-01, R11 |
| Closed days overlap (D-117, narrowed by D-163 and D-157, 5 Dec 2026) | Overlapping closed periods are refused in the business app by one shared database rule (D-157's cases); there is no admin page for closed days, which only the business owner sets (D-163) | `ARC-7`, `NN-6`, R9 |
| Failed payment stop (D-123, D-124, D-125, D-76; 5 Dec 2026) | A past_due plan subscription counts as stopped at once, through one database check (call gate, automation claims, write guard). Callers are forwarded to the business's own number (D-76). Members' writes to every business data table are refused; opt-outs and consent, paying and billing, sign-in, two-step setup and the person's own profile stay allowed. Behind the live switch `payment_stop_live`, off by default; while off it records a dry run only; on with the two-owner approval | `BIL-6`, REQ-BIL-33, REQ-BIL-34, `ARC-8`, R12 |
| Fallback number is mandatory (D-126, 5 Dec 2026) | A fallback (forwarding) number is mandatory when a business is created, so a stopped business always has a number to forward callers to. No new caller-facing behavior for a missing number; if it is missing anyway, the call gate keeps ending the call politely and raises a platform alert (R12c) | REQ-BIL-34, D-76, R12 |
| Fallback number enforced (D-131, 5 Dec 2026) | The database enforces it: a live business always has a valid fallback number, replaced but never cleared, and creation refuses a business without one; checked on write, with a read-only list of businesses missing one run before the apply. Refined by D-228: a draft during setup is allowed without one; sending the owner invitation, any owner invitation on a live business, and going live are refused without it | REQ-BIL-34, `NN-6`, `ARC-2` |
| Writes while stopped (D-132, 5 Dec 2026) | Allowed while stopped for a failed payment: marking notifications read, support tickets, data requests, exports, cancel or delete requests; invitations refused; removing or deactivating a member allowed | D-124, R12b |
| Still open | What a business is told before web access ends on a downgrade to Core (D-78), D-61, and on add-ons D-68 (counsel items), D-73 (bills) and D-75 (backend) | §23.2 |
| Round 4 | A new add-on price applies from the next month after 30 days' notice, no 12-month price hold, existing businesses told 30 days before (closes D-47; round 6 keeps the 12-month hold for plan prices). A failed renewal pauses only that add-on at once, calls and the plan keep working, back on when a payment succeeds (closes D-74). Fair use: over 3 times the plan minutes two months in a row, the owner reviews and talks to the business, nothing cut off automatically (closes D-45). Margin: lowest 55%, target 60%; below 55% needs the owner's approval | REQ-BIL-25, REQ-BIL-35, REQ-BIL-55, §17.3 |
| Add-ons, round 1 | Extra call lines, synced calendars and CRM contacts: their limits are built now, then sold (hidden until built). A downgrade that loses a paid add-on stops it at the change unless the owner ticks "Keep as a paid add-on". The spend cap counts only extra usage, not fixed add-on fees. The add-ons step can be skipped ("Continue without add-ons"). Closes D-64, D-65, D-67 | §17.3 |
| Add-ons, round 2 | Nova: no cap on single automations (Core keeps 2 packs or 4 singles). The same plans and prices for all 28 industries; a business's own industry pack comes with its plan, an extra industry pack is another industry's. The profit view includes add-on costs, for the two owners only. A Zella Voice admin can add an add-on to a live business: a bill on its Billing page, valid 48 hours, an email with the invoice and Pay now (only while the live email switch is on), and the add-on switches on only after payment; unpaid, the bill expires and nothing switches on. Closes D-69, D-70, D-71; opens D-72 | §17.3 |
| Add-ons not sold until enforced | Extra call lines, extra synced calendars and extra CRM contacts stay hidden until their limits are really enforced; each is switched on once it works | §17.3 |
| Add-ons on Custom | The add-ons step shows only add-ons with a stated Custom price (extra numbers $15 a month; extra locations $20 a month once locations are sold); the rest is in the Custom contract | §17.3 |
| Adding add-ons later | A live business adds add-ons from its CRM, owner role only (`TEN-9`); it pays first and the add-on starts once payment is confirmed; nothing is charged or started while payments are off (answers D-66) | §17.3 |
| Upgrade suggestion | Monthly add-ons over $100 on Core: suggest Nova; over $200 on Nova: suggest Apex | §17.3 |
| Core call recordings (confirmed) | ~~Sellable now; billing starts only when recording is switched on~~ **Replaced in round 3, below** | §17.3 |
| Add-ons, round 3 | Extra numbers picked in setup are added after go live, in Numbers; the first number comes with setup. Call recordings on a plan without them (Core): the CRM shows "Not included in your plan" with an Add button; the owner adds it, pays first, then it switches on and every call's recording and transcript is shown (replaces "charge only once it's on"); recording stays off until the legal review (`PRV-4`, `AI-21`), so this add-on stays hidden until counsel and the owner approve recording. An add-on whose payment fails doesn't start and stays off until a payment succeeds; nothing is charged. Still open: an add-on renewal that fails (D-74) and the price hold (D-47, being re-asked) | §17.3 |
| Team decisions under the rules | Setup's add-on first month prorated from go live, shown as an estimate, Stripe's preview decides live charges (`NN-11`); one source of truth for extra numbers and locations, the extra lines of AA24 (`ARC-7`); billing history never deleted by a cascade, only by the audited purge (`BIL-2`, `PRV-4`); Core's minute-pack cap enforced on every grant and purchase | §17.3 |
| Receptionist problems (5 Dec, D-107) | When the AI receptionist can't be served or synced, the business's Receptionist page shows "Sorry, Zella Voice has a technical issue with your receptionist. We're working to fix it as soon as possible." and never the technical reason; only Zella Voice admins see the reason (it can quote AI model settings, D-96). Members can't read `agent_config_versions.sync_error`, and `zella_assistant_delivery_status` gives them the status flag without the reason; server code (the admin pages) keeps both | `UX-1`, `UX-3`, `UX-10`, `BRD-2`, `PRV-7`, D-96, `sql/zella_receptionist_problem_privacy.sql` (built, not applied) |
| Calendar events verified first (D-120, 5 Dec 2026) | Before updating or deleting a Google or Outlook calendar event, Zella Voice verifies with the provider that the event exists and belongs to that business's connection; if it can't be verified, nothing changes and the item fails with a visible error (`calendar_event_not_verified`) | `n8n/src/calendar-sync-verify.js`, `n8n/test.mjs` |
| Background isolation (5 Dec, D-109) | Every automation, workflow, scheduled job, webhook and background task binds its business from the trusted stored record or verified provider mapping, never the payload; every record it reads or changes, and every call, text, email or provider call, belongs to that business; a mismatch or an unverifiable business is refused, recorded with a reason, alerted, then dead-lettered (a work item), quarantined (an inbound event) or answered with a safe failure (a voice tool call), never guessed (recording the reason needs `sql/zella_tenant_mismatch_log.sql`, F-13, built, not applied). Existing paths are being audited (isolation audit); gaps are listed there | §6.9 (REQ-AUT-ISO-05 to 10), `TEN-3`, `TEN-4`, `TEN-11` to `TEN-13` |
| Invitation emails until launch (D-145, D-146, 5 Dec 2026) | While `auth_invite_emails_live` is off, business invitations (owner and staff) are saved, never marked sent, with a dry run recorded and "Saved, not emailed" on screen; Finish setup still finishes and switches the business on; the owner turns the switch on once at launch. Zella Voice's own admin invitations always send | `NN-3`, `ARC-8`, `UX-2`, R6 |
| Staff invitations from the admin page (D-150, D-151, 5 Dec 2026) | A Zella Voice admin may invite staff to a business under the business app's limits; every owner is told in the app (D-151); refused while the business is paused for payment (D-150, `PAUSED_FOR_PAYMENT`; the files need #671 first) | `TEN-6`, `P5`, `UX-24`, R8 |
| Legal hold and Vapi deletions (D-111, 5 Dec 2026) | The owner accepts the small window between the worker's go and its request to Vapi: a deletion the worker authorized just before a legal hold can still reach Vapi; the hold alerts at once that it "may have been sent", a person follows up with Vapi, and nothing cancelled by a hold is ever retried after the release | REQ-PRV-01, `sql/zella_legal_hold_deletions.sql` |
| Stuck call deletions (D-118, 5 Dec 2026) | Only the Zella Voice owners, the owner and the partner (D-80), put a stuck Vapi call deletion back in the queue: one that stopped after 10 attempts (a dead letter, with an alert) or one a legal hold left in flight. It needs a fresh two step code, is refused while the business is on a legal hold, and is audited (`zella_provider_deletion_retry`, `sql/zella_legal_hold_deletions.sql`; ARC-4, AUT-5, SEC-18) | REQ-PRV-01 |
| Undoing a security rule (D-119, 5 Dec 2026) | Undoing a security rule keeps an undo (NN-10), but a guarded rollback runs only after a Zella Voice owner (the owner or the partner, D-80) approved that specific rollback, with a fresh two step code and a reason; the approval lasts 24 hours, is used once, counts only while its giver is still an owner, and both the approval and the run are audited (`sql/zella_rollback_approvals.sql`; guarded: `sql/rollback/zella_admin_mfa_enrollment_rollback.sql` and `sql/rollback/zella_platform_approvers_rollback.sql`; replaces CodeRabbit PRs #245 and #242). Never a free-text bypass | NN-10, SEC-18, DB-4 |
| STOP to the shared number (D-178, 5 Dec 2026) | A STOP sent to the shared Zella Voice texting number stops texts from every business that texted that person from it in the last 90 days, at once, whatever the business's status or switches; never email or calls; one STOP word list; each inbound event handled once. Brought forward as its own fix (`NN-8`, `COM-1`, `PRV-6`) | REQ-COM-ISO-07, `sql/zella_shared_number_stop.sql` |

### 23.1g Decided by the owner (5 Dec 2026)

The full log, with every decision from D-1, is `docs/DECISIONS.md`.

| ID | Decision | Applied in |
|---|---|---|
| D-76 | Decided 5 Dec 2026 and reconfirmed: while service is stopped for a failed plan payment, calls go to the fallback number given at creation or sign-up (moved here from §23.2). | REQ-BIL-33, REQ-BIL-34 |
| D-121 | **A checkout that never reached Stripe no longer holds the plan.** billing-api reserves a checkout as "preparing" before it checks the owner's agreement; when it refuses then (a consent mismatch) or the request stops, the reservation is released (failed), and a sweep releases "preparing" checkouts older than an hour that sent nothing to Stripe. Anything that may have reached Stripe (a session command tried, a session id, a setup command still in flight) keeps the hold (option B; its own billing pull request, not the plan step's). A checkout another request of the business may be continuing is kept too: each billing-api start holds its business first (`billing_checkout_holds`, 15 minutes, dropped when the request ends) and a release keeps the checkout while another live hold is left (CodeAnt on #604) | `sql/zella_checkout_never_sent.sql`, billing-api, the billing worker |
| D-122 | **Code review by CodeAnt AI.** The owner deleted the CodeRabbit organization and bought CodeAnt AI (a GitHub app) as the pull request reviewer. Its review rules live in the repository (`.codeant/review.json`, carried over from `.coderabbit.yaml`, which stays unused until the owner asks to remove it). CodeAnt AI receives repository code and pull request text only, never customer data or secrets; it is listed in §39 and assessed in `docs/admin/CODEANT_ASSESSMENT.md` | `VEN-6`, `PRV-8`, `PRV-10`, `NN-5`, §39 |
| D-164 | The design rule is the current `docs/DESIGN_SYSTEM.md`. Mock-ups are built from the app's real components and shell, never hand-made layouts. | `docs/DESIGN_SYSTEM.md` |
| D-165 | The business CRM is designed per industry through configuration (`BIZ-4`, `BIZ-10`), each industry's look following the design system; the owner approves 28 mock-ups, one per industry; all 28 industries; after the admin dashboard (D-148). | §22 |
| D-166 | A callback can't link to another business's call: a composite foreign key on (business_id, call_id) plus a check in the function that writes callbacks (`TEN-5`). Built in #710, not applied. | §6.4 |
| D-167 | Tenant isolation everywhere: every request, automation, workflow, scheduled job, webhook and background task takes its business from trusted records, never a business ID in the payload; every related record and action must belong to that business; mismatches are refused and recorded; least privilege; service-role code checks explicitly; each scenario tested with two businesses' mixed records and drawn in `docs/archive/TENANT_ISOLATION_AUDIT.md` (audit PR coming). Extends D-109 (`TEN-3`, `TEN-4`, `TEN-11`, `TEN-13`). | §6.9 |
| D-168 | Resend buttons say "Send again"; "Cancel" closes a dialog (word table). | `docs/DESIGN_SYSTEM.md` |
| D-169 | A dedicated tenant isolation specialist owns the isolation audit, every isolation fix, a pass or fail review of every change touching tenant data, row security, SECURITY DEFINER functions, worker envelopes, webhooks or service role use, and keeps the three-business suite complete (`TEN-7`, `TEN-15`). | §6.12 |
| D-170 | Business export delivery (D-88, D-92) is built now by the screen team. | §10.20, §20 |
| D-171 | The main session posts `@codeant-ai: review` on any pull request whose head changed after CodeAnt's last completed review. | process |
| D-172 | The business owner is always told when a Zella Voice admin changes a member's role. | REQ-LC-06, §28 |
| D-173 | Zella Voice admins set roles up to Manager only; only the business owner makes someone an Admin. Supersedes D-115 for the admin path; REQ-LC-06 stays as written. | REQ-LC-06 |
| D-174 | The R8 v2 staff invitations mock-up is approved and built exactly as approved. | REQ-LC-06 |
| D-175 | A business export needs no Zella Voice approval: an owner's own export request runs at once after the business owner confirms with a fresh two step code; the Zella Voice owners are told. Replaces the approval in D-88. A cancelled business's automatic final export needs no code (D-196). | §10.20, §20 |
| D-176 | A cancelled business's final export is prepared automatically on cancelling and the link is emailed to the owner (no code, D-196). | §10.20 |
| D-177 | The owner can open the export in the CRM when signed in; transcripts and recordings are left out, and the screens say so, until the plan setting exists; one file per table, not a ZIP; the owner sees each download, with a notice on the first. | §10.20, §20 |
| D-178 | A STOP to the shared Zella Voice texting number stops texts from every business that texted that person; its own fix. | §9, `NN-8` |
| D-247 | A customer merge never undoes an opt-out: an opt-out that is either record's latest state per channel and purpose stays the kept record's latest state; do-not-contact flags are kept (`sql/zella_merge_keeps_opt_out.sql`). One ordering rule for every latest-consent lookup: `recorded_at desc, (status = 'opted_out') desc`, so an opt-out wins a tie (`zella_can_contact`, `zella_claim_callbacks`, `zella_unsubscribe_email`, `zella_admin_contact_lookup`, the merge; `sql/zella_consent_tie_opt_out.sql`, `sql/zella_consent_tie_callbacks.sql`); A consent written during or after a merge lands on the kept customer, and so does its do-not-contact flag, set or cleared: one server-only helper, `zella_customer_lock_final`, waits for a merge in progress, follows the merge chain to its end (`zella_customer_resolve_merged`) and locks only that customer FOR NO KEY UPDATE; the consent write guard `zella_consent_customer_guard`, `zella_set_contact_preferences` (which then reads the customer in a statement of its own, as the merge left it) and the unsubscribe reply in `zella_receive_inbound_email` use it, and `zella_record_consent` flags the customer its insert returns, so a START with an old id during an in-flight merge is resolved after the merge wait. A do-not-contact flag set on a merged-away record by any other writer is carried straight to the customer at the end of its merge chain (`zella_merged_flag_carry`) (a flag that changes from false to true, or that a write names and leaves true, through one trigger for a change and one per flag; a write naming only another flag carries nothing, so a START after the merge stays; clearing a flag on a merged-away record is refused, `CUSTOMER_MERGED`, change the kept customer; opt-ins and opt-outs recorded with the old id land on the kept customer); a merged-away record's unsubscribe link is still checked by its own token, and `zella_unsubscribe_email`'s repeat-click and limit checks read the kept customer, so a second click writes no second opt-out (DB-8); a record already merged away (or archived) can't be merged away again (`MERGE_ALREADY_MERGED`; an archived kept record is refused with `KEEP_ARCHIVED`, as before), and one customer-structure lock per business (a transaction advisory lock) is taken exclusive by the merge and by `zella_resolve_duplicate`, and shared, before any customer row, by every function that writes more than one customer row in one transaction (the email bounce and complaint suppression, the assignment moves and rebalancing, lead reactivation), so merges never overlap each other or those writers, and the carry and the consent writers never meet a lock cycle with a merge; `zella_erase_customer` takes it shared too; every multi-row writer skips merged-away records through one shared test (`zella_customer_merged_away`), the email suppression reaching the kept customer instead; the merge's table loop never swallows a deadlock or a lock timeout. Not covered (a logged follow-up): a transaction holding foreign-key key share locks on several customers at once. The carried opt-out is dated at the merge time; the moved rows, and every other opt-in dated after the merge that the kept record reads (any row in the business on its number or address or the dropped record's, a third customer's sharing them included, as a fail-safe; never another business's), carry the merge time (`merged_at`, audited by id), and the one consent rule never counts such an opt-in, so a future-dated opt-in can't undo the opt-out later while a START after the merge counts as usual (CodeAnt P2 on #728, owner ruling, option B). `zella_consent_latest` is the one effective-consent reading of a customer (its own rows plus its number's and address's), used by `zella_can_contact` and the merge; a new lookup follows the rule, and `tests/consent_tie_opt_out/run.sh` checks every function. Reserved evidence keys (`merged_at`, `merge_of`, `carried_by_merge`, `received_at`, `redirected_from_merged`, and `backfill`, `backfill_mark`, `backfill_merge`, which only `sql/zella_merge_opt_out_backfill.sql` writes, D-261) are written only by the merge and the consent write guard `zella_consent_customer_guard`, which strips them from every other insert; every reader parses the merge time with the server-only `zella_evidence_time` (NULL for a bad value, never an error), so a member's evidence can't fake a merge or make a STOP fail (the tenant specialist's probe on #728; NN-8, SEC-13, TEN-3). Customers' `metadata.merged_into` is read only through the server-only `zella_evidence_uuid` (NULL, "not merged", for anything but an id, never an error), and it and `merged_at` are written only by the merge: the trigger `zella_customer_merge_keys` keeps them on every other write, strips them on insert, and refuses to archive or unarchive a merged-away record (`CUSTOMER_MERGED`). Merge provenance comes only from the server-only ledger `zella_customer_merges` (business, dropped and kept record, merge time; composite foreign keys with business_id; row security on, no grants; made by `sql/zella_merge_ledger.sql`, shared with #726), written only by `zella_merge_customers` and filled from earlier merges' audit records: every merge link is read from it, and a consent row's `merged_at` counts only when it matches a ledger merge (`zella_merge_marker_time`). | `NN-8`, `PRV-6`, `ARC-7` |
| D-179 | The G4 work envelope is rolled out one queue at a time; once a queue has moved, a completion without a claim token is refused. | §6.9, `TEN-13` |
| D-180 | A failed call report is never dropped: with a known number, the urgent callback task is created for that business and the unknown call ID recorded for investigation; with no number, a platform alert. | §11, `TEN-12` |
| D-181 | A Zella Voice admin may not move an existing business Admin down; only the business owner changes an Admin's role. Adds to D-173. | REQ-LC-06 |
| D-182 | An upgrade's prorated difference is always paid. If Stripe permanently refuses the top-up bill, the upgrade is not granted: the business stays on its paid plan with service on, a person is alerted with the exact amount, and the upgrade completes once paid (D-161, `BIL-4`). | §17 |
| D-183 | Only the business owner may deactivate a business Admin; Zella Voice admins can't (extends D-173, D-181). Its own small pull request, not built yet. | REQ-LC-06, §27 |
| D-184, D-363 | A business sees "Zella Voice", never a name, email or id, on every audit entry a Zella Voice person made; the full identity stays in Zella Voice's own audit. One rule (`zella_audit_person`, `zella_audit_by_zella`) for the Security log, a location's history, an automation's history (`zella_automation_history`) and the export; signed-in people read neither `audit_logs` nor `support_access_grants` directly. For someone who is both on the team and Zella Voice staff, each now or once, an entry shows "Zella Voice" unless only a signed-in team member can have made it: a short list in the rule, checked against every function, our server code and our admin pages, so a new admin action is hidden by default. Built, not applied (`sql/zella_support_identity_hidden.sql`). | §18, `TEN-6` |
| D-185 | A business's full data export holds only the business's own data, from an explicit list closed by default; Zella Voice's internal records about it (legal holds, internal alerts, billing quarantine, setup steps, staff audit entries) stay out unless counsel says otherwise; a test fails when a new table isn't classified. Audit finding F-18; not built yet. | §10.20, §20 |
| D-186 | The model-name check (#279) blocks every new commit that contains an AI model name; commits dated before the cutoff, which can't be rewritten, get only a warning, and the owner squash-merges and removes the old line so it never reaches main (`REL-11`). | §21 |
| D-188 | No backlog feature for invitations saved before launch; the owner turns everything on once production is complete. | REQ-LC-06 |
| D-189 | CodeAnt's chat answer to the main session's `@codeant-ai: review` request counts as its final review when it comes after the pull request's latest push; its findings are fixed or answered like review findings. | process |
| D-190 | No refund is ever automatic: Zella Voice first calls the business to try to keep it, and every refund is processed by a Zella Voice owner from the admin dashboard. Supersedes any automatic refund (G-08's 24-hour automatic refunds). | §17 |
| D-191 | Applied migration files that mention an AI model stay unchanged as history (`DB-7`); new files and live code name no model (#717). | §21, `REL-11` |
| D-193 | The export file purge (`export_file_purge_live`) stays off until go-live, then is turned on (`docs/GO_LIVE.md`); until then the files of an ended export stay stored, though the emailed link to them stops at once (D-368, #700). | §20, `PRV-4` |
| D-194 | A pull request is done only when CodeAnt's latest answer after the last push finds no issues: every P1 and P2 is fixed, or answered with a verified reason, before merge, with no follow-up list. | process, `REL-4` |
| D-196 | For a cancelled business's automatic final export, the link alone is enough: no fresh two step code. The link opens the Zella Voice page with one "Download your export" button, valid 24 hours (7 days until D-368), for one business and one export, stored as a hash, each download audited (D-92). | §10.20, §20 |
| D-197 | The D4 final notice email and its text message stay: they go out the day before Stripe's last automatic card retry, only when automatic payment is on. Only D5 is retired. | §17, `BIL-6` |
| D-200 | Unpaid pay-as-you-go usage alone never stops a business's service; only not paying for the plan does (D-137); unpaid usage gets the normal unpaid-invoice reminders (#689). | §17, `BIL-6` |
| D-201 | When a business has paid its early bill (the early prepaid checkout since D-218), the renewal hour uses the new period and is never charged as overage; with automatic payment on, usage after the renewal moment moves into the new period once Stripe confirms. G-44 is a go-live blocker (#689, #703). | §17, `BIL-4` |
| D-202 | An uncollectible plan bill shows "This bill can't be paid here. Contact Zella Voice support and we'll sort it out with you." Support works through the bill with the business; no outcome is promised (`BRD-5`). Updated by D-220: an uncollectible bill comes back through the Pay to resume checkout (#702). | §17 |
| D-203 | Revoking supabase_admin's default function grants from anon and authenticated (with the grants added to the version fingerprint) joins the small pull request queue; applying it needs its own approval. | §20, `SEC-6` |
| D-204 | The entry-point authentication sweep's gaps are fixed as small pull requests after the payment-stop series. | §20, `SEC-11` |
| D-205 | Superseded by D-276 (9 Dec 2026). Was held: outbound calls use one shared Vapi assistant and number today (G-45); the owner's plan is one personal Vapi assistant per business, scope held until the current work is done. | §13, `COM-11` |
| D-276 | 9 Dec 2026: every business gets its own saved Vapi assistant, created when it is ready to go live, used for its incoming and outgoing calls on its own number, updated automatically on publish and removed when the business is closed; every business keeps its own knowledge base. Design: `docs/superpowers/specs/2026-12-09-dedicated-receptionist-design.md`; being built in stacked pull requests, nothing applied or switched on; the owner approved the new `AI-10` and REQ-VOX-ISO-02 wording and the knowledge cap answers C-1 to C-3 the same day ("Accept all (Recommended)"). | §6.7, §11, §13, §16, `AI-10`, `COM-11` |
| D-206 | While paused for non-payment, Buy for add-on packs is hidden, with a line saying it comes back once paid. | §17, `BIL-6` |
| D-207 | A paused business's owner or admin gets a Contact support button in the payment alert, pre-filled "Billing: paused for payment"; since D-220 the main action for an uncollectible bill is Pay to resume, with Contact support as a link. | §17 |
| D-208 | CRM pages not yet updated for the payment stop are swept in a follow-up pull request; the payment-stop switch stays off until every page is swept, and meanwhile they show a plain refusal ("Nothing was saved"). | §17, `ARC-8` |
| D-209 | While paused for non-payment, Zella Voice refuses every customer-facing text and email, a manual "Send again" included; only what keeps opt-outs and consent right still goes (`NN-8`). A business that forwards its own number can still call or text from its own phone, outside Zella Voice. | §9, `BIL-6` |
| D-210 | While paused for non-payment, the server refuses a standalone add-on pack purchase and auto reload; the only payments are the two ways back, turning automatic payment back on (D-153) or the Pay to resume checkout with add-ons inside it (D-217). | §17, `BIL-6` |
| D-211 | An invitation sent before the pause can still be accepted while paused; the person joins view only. | REQ-LC-06 |
| D-212 | While paused, cancelling a pending invitation and disconnecting a calendar or integration are allowed. | §17, `BIL-6` |
| D-213 | While paused, the owner can change the fallback number through one narrow control. | §17, REQ-BIL-34 |
| D-214 | The Auto pay off dialog drops "Your bill is ready to pay 7 days before your renewal date" until the early bill (D-138; the early prepaid checkout since D-218) is built (#702). Replaced by the owner's final wording (8 Dec 2026): the dialog keeps "You can pay for your next month from 7 days before your renewal date." (period named from the plan), and #702 ships only with or after the D-218 early checkout ("Pay for next month"). | §17 |
| D-215 | Under D-209, social message replies and public review replies count as customer messages and are refused while paused. | §9, `BIL-6` |
| D-216 | While paused, the owner's billing page shows the plans; the owner chooses one and pays, and service resumes on the chosen plan (the Pay to resume checkout, D-217; the other way back is D-153). | §17, `BIL-8` |
| D-217 | A paused business resumes through a prepaid checkout on its billing page, not by paying an invoice: Core, Nova, Apex and Custom plus add-ons, with a running total; paying resumes service at once on the chosen plan, a downgrade included (an exception to D-160 while paused); payment emails link straight to the billing page; a standalone pack purchase stays refused (D-210). Updates D-210 and D-216; designed by payments lead 2 as its own pull request after the payment-stop series. | §17, `BIL-6`, `BIL-8` |
| D-218 | With automatic payment off (and not paused), from 7 days before renewal the billing page offers the same prepaid checkout as D-217 and Zella Voice emails a link to it; paying before the renewal date keeps service running on the chosen plan. There is no separate plan bill. Updates D-138; changes D-137, D-143, D-144 and D-214. | §17, `BIL-6` |
| D-368 | An emailed export link works for 24 hours after it is sent (not 7 days: D-92, D-196) and stops at once when a customer in the export is erased; our server checks it at each use (#269, #692). | §20, `PRV-5`, `SEC-16` |

### 23.1h Decided by the owner (6 and 7 Dec 2026)

D-219 to D-248 were decided on 6 Dec 2026, D-249 to D-258 on 7 Dec 2026. The full text of each is in
`docs/DECISIONS.md`.

| ID | Decision | Applied in |
|---|---|---|
| D-219 | When the owner pays to resume, the earlier failed charge is cancelled in the same step, so nobody is ever charged twice. | §17, `BIL-3` |
| D-220 | A bill marked uncollectible comes back through the same Pay to resume checkout, with Contact support as a link; Stripe is set never to mark bills uncollectible (they stay past due). Updates D-202. | §17, `BIL-6` |
| D-221 | No sidebar; all navigation on top: the CRM too, after MA6 (REQ-ADM-23) did it for the admin (reconfirmed 6 Dec 2026). Clarified by D-226: no second sidebar inside pages; each app keeps its main menu. | §18, `UX-15` |
| D-222 | In Settings (CRM, and admin unless the owner says otherwise), the category tabs stay in one top row and a category's pages open in a dropdown under the selected tab, not a second row of tabs. `docs/DESIGN_SYSTEM.md`'s MA6 line "The business CRM is out of scope." changes to match D-221 and D-222 in #683. | §18, `UX-15` |
| D-223 | No separate text for C10 (service stopped, automatic payment off): REQ-BIL-28's "service paused" text is met by the payment stop's urgent alert (R12e, `sql/zella_payment_stop_notice.sql`), which texts every owner and admin who turned on text alerts. Option (b) of three; built in #689. | §17, `BIL-6` |
| D-224 | The paused-for-payment screens and the Settings dropdown are approved; the full screen team (D-149) works through the build and the spacing issues are fixed. | §18 |
| D-225 | The Settings dropdown (D-222) applies to both apps: the business app in #683, the admin dashboard in its own pull request later. | §18, `UX-15` |
| D-226 | D-221 clarified: "no sidebar" means no second sidebar inside pages. Each app keeps its main menu (left on desktop, bottom bar on phones). | §18, `UX-24` |
| D-227 | Every visible change, words included, gets a mock-up the owner approves first; real-app screenshots don't replace it (reconfirms D-149). | process, `AGT-7` |
| D-228 | The database checks the fallback number when it matters: a draft owner invitation during setup is allowed; sending the owner invitation, any owner invitation on a live business, and going live are refused without a valid fallback number. Refines D-126 and D-131 (#681). | §17, REQ-BIL-34 |
| D-229 | Written `TEN-10` exception: `export_file_purges` and `business_export_jobs` may have `business_id` set to null after the business is deleted, so its export files are still removed (`PRV-4`); both tables are server only. | §6.4, `TEN-10` |
| D-230 | A customer erasure never stops or restarts a whole-business export being made: the export is marked, and when it finishes it ends instead of becoming ready (never emailed or opened), and the export file purge (#700) deletes its files; a ready export still ends at once (#692). | §20, `PRV-5` |
| D-231 | Staff work on, update and close only the records and jobs assigned to them personally, not their team's (narrows D-91; #259). | §27, `TEN-9` |
| D-232 | Late details for a customer who has already been erased are thrown away automatically; nothing comes back (refines D-139; #686, #690, #696, #698). | §20, `PRV-5` |
| D-233 | Applied unless the owner objects: Zella Voice never keeps the port-out PIN readable; it emails the business owner the steps and the owner gives the PIN to the new carrier (refines D-98; #280). | §10.10, `COM-11` |
| D-234 | Applied unless the owner objects: after a number move is stopped, consent for a new move counts only if given after the stop (refines D-93; #273). | §18.5a, `COM-11` |
| D-235 | Two customers sharing one phone each get their own callback (#725). | §6.7 callbacks, `TEN-5` |
| D-236 | An unknown caller's messages and callbacks merge only when the same caller ID shows them (#725). | §6.7 callbacks, `TEN-4` |
| D-237 | A website or Meta lead form matching an existing customer by typed phone or email makes a new lead and a duplicate review; consent only on the new lead (#726). | §13.2, `COM-14` |
| D-238 | A one-time backfill marks pre-fix live unlinked callbacks unverified when their caller ID differs from their number; it runs only with the owner's approval at deploy, backup first. | §6.7 callbacks, `DB-5`, `NN-4` |
| D-239 | A number staff typed into a callback counts as trusted; a later call from it by an unknown caller combines into it (#725). | §6.7 callbacks, `TEN-4` |
| D-240 | A matched lead-form lead gets no automatic contact until staff check (#726). | §13.2, `COM-14` |
| D-241 | Lead-form consent is kept as evidence and counts only after staff confirm (#726). | §13.2, `PRV-6` |
| D-242 | Resolving an unknown reminder replans for the booking's current time; no immediate stale text (#677). | §14.4 reminder results, `COM-15` |
| D-243 | The lead-form opt-in is recorded under the business's authority once a staff-or-above member confirms the match; never past an opt-out (#726). | §13.2, `PRV-6`, `NN-8` |
| D-244 | After a confirmed lead-form match, staff call; the AI calls only when the owner is the business's only active member, within contact hours, limits and consent (amended the same day; #726). | §13.2, `COM-14` |
| D-245 | Every text tells people how to stop: the line is added at send time when missing; typed Inbox replies carry it at most once per conversation per day; team alert texts are exempt. Its save refusal was replaced by D-250 (#727). | REQ-MSG-04, REQ-MSG-06, `COM-7` |
| D-246 | A Zella Voice admin may resolve a lead-form review through support, audited, with no opt-in and no callback. Not built yet. | §13.2, `TEN-6` |
| D-247 | A customer merge never undoes an opt-out; any opt-out on either record stays on the kept record (#728). | `NN-8` |
| D-248 | The owner's Version A words for lead-form staff tasks, notifications, lead notes and admin alerts (#726). | §13.2 |
| D-249 | One vault secret key for the keyed hashes of phone numbers (#726, #727); with no key both fail safe. The owner enters it before either is applied. | `SEC-1`, `PRV-7`, `ARC-7` |
| D-250 | Only the exact standard stop line counts, per language, word for word; a text without it gets it at send time and in the preview; template saves are not blocked (#727). | REQ-MSG-06, §33, `COM-7` |
| D-251 | Language follows the customer for every business: Spanish anywhere (chat, call, message) gets Spanish automatically; no per-language templates and no per-business language setting. Rewrites of `AI-22` and `BIL-8` are proposed in the same pull request, awaiting the owner. | REQ-VOX-12, §10.9, §17.1, REQ-CRM-17, §33, `AI-22`, `BIL-8` |
| D-252 | Under D-251, only voices that speak both English and Spanish are offered, so one voice switches language with the caller. | REQ-VOX-12, §10.9, `AI-22` |
| D-253 | Retire the per-business language setting built before D-251 (`sql/zella_admin_languages.sql`, the plan `languages` limit, the plan step's languages field, the M24 email) in a follow-up pull request; two parts are applied (`sql/zella_plan_languages.sql`, `sql/zella_admin_languages.sql`) and need a new migration with a tested rollback and the owner's approval; screen changes need an owner-approved mock-up first (D-227). | REQ-VOX-12, §17.1, REQ-CRM-17 |
| D-254 | A lead form is held (no details kept, no review, consent or callback) when its typed details are blocked on every channel it would use (its consent channels, plus calls if it asks for a callback), or anyone matching has do-not-contact. A partial opt-out keeps the review path, with D-243's per-channel skip at confirmation; with no current customer match, the form proceeds but skips each blocked channel's opt-in and a blocked callback; a form using no channel is held only for do-not-contact (#726). | §13.2, `COM-14`, `NN-8` |
| D-255 | When a form's callback is skipped because calls are blocked, the staff note says "This customer previously asked not to be called, so we have not called them." (matches D-248's style; #726). | §13.2, `UX-10`, `BRD-2` |
| D-256 | Deploy order A: #678, then #725, now; #235 and the emergency alert email are rebuilt later on top of #678 and #725. Both applied 7 Dec 2026 (cards 725-1, 725-2). The rebuilds, #733 and #734, are merged (8 Dec 2026), not applied; neither can be deployed until the AI evaluation set exists (`AI-15`). | §6.7 callbacks, REQ-VOX-ISO, `NN-4` |
| D-257 | Skip #725's one-time callback backfill while production has 0 callbacks; it had 0 at the deploy, so the backfill was skipped. | §6.7 callbacks, `DB-5` |
| D-258 | The merged, unapplied files that refuse after #678, #725 and #727 are rebuilt to apply on top of them, one pull request each, keeping those changes' behavior (#727's stop line, #725's callback key, #678's caller match). | `docs/admin/DEPLOY_ORDER.md`, `DB-3`, `REL-5` |
| D-259 | A merged-away customer is read only on the profile screen: a note "This customer was merged into <kept customer name>" with an Open link to the kept customer, fields disabled or shown as text, Save hidden; staff make changes on the kept customer. Mock-up first; not built yet (8 Dec 2026). | `NN-8`, D-247, D-227 |

| D-290 | Only the business owner changes the plan, in the web CRM or by phone after a code check; an upgrade starts when paid (the provider's prorated amount, no setup fee difference); a downgrade from the period end, cancellable; a plan version is written only when it takes effect | `sql/zella_plan_change_on_effect.sql`, `sql/zella_owner_plan_change.sql` (built, not applied), §17.1b |

### 23.1i Decided by the owner (6 and 7 Dec 2026, every text says how to stop)

| ID | Decision | Applied in |
|---|---|---|
| D-245 | Every text says how to stop, "fix both ways": the stop line is added where a text is read for sending, and a typed inbox reply carries it at most once per business, number and the business's local day. | `sql/zella_sms_stop_line.sql`, REQ-MSG-04, `COM-7` |
| D-249 | The inbox's once-a-day record keeps a keyed hash (HMAC-SHA256 with the vault secret `zella_contact_hash_key`) of the business id and the number, never the number or a plain hash; with no key every typed reply carries the line. | `sql/zella_contact_key.sql`, REQ-MSG-04, `PRV-4` |
| D-251 | Templates resolve the default locale by design: language is not chosen through per-locale templates, the AI adapts the language to the customer. The exact stop line in either English or Spanish counts; templates add a missing line in English, and typed inbox replies use the business's language until the customer-language follow-up (remembering each customer's language for AI replies and the stop line). No language setting is added. | `sql/zella_sms_stop_line.sql`, REQ-MSG-04, `AI-22` |
| D-250 | Only our exact standard stop line counts, per language, word for word (" Reply STOP to opt out.", " Responda STOP para cancelar."); it replaces detecting stop wording. A text without it gets the line added at send time and in the preview; one with it never gets a second. It counts only as its own sentence (after the start, a line end with optional spaces or tabs, or ". ! ?" and a space; before the end or whitespace; coordinator's ruling). Template saves are no longer refused for a missing line; the outbound log refuses a customer text without it. | `sql/zella_sms_stop_line.sql`, REQ-MSG-04, `COM-7`, `NN-8` |

### 23.1j Decided by the owner (9 and 15 Dec 2026, plan limits and price list v12)

| ID | Decision | Applied in |
|---|---|---|
| D-277 | Comparing the owner's "Plan limits v1, 6 Dec 2026" with price list v11, the owner keeps v11 for Apex ($1,099, $10,990, 1,750 minutes), rollover (minutes only, every plan, 40 / 120 / 350), Nova's single automations (D-69) and the Custom threshold, and changes two things ("3,6 update it no limit"): (3) no monthly limit on minute packs or pack minutes on Nova and Apex (Core keeps 2 packs, 500 minutes); (6) the business owner raises their own monthly spend cap in the dashboard, with no maximum ("Owner raises, no maximum"); the defaults stay $100 / $300 / $600. Supersedes D-106 for the spend cap and v11's pack minute caps (L3) for Nova and Apex | §17.0; `sql/zella_pricing_v12.sql`, `sql/zella_spend_cap_owner.sql` (built, not applied) |
| D-313 | Two way AI texting goes into the price list v12 itself ("combine the price list", no separate version): add-on `ai_texting`, a $19 a month service; Core and Nova may add it at $19 a month, at most one per business; Apex includes it; Custom decides it per business in its Custom plan ("custom we will customise according to business"). The texts it sends count against the plan's normal text allowance | §17.0; `sql/zella_pricing_v12.sql` (built, not applied); read by `sql/zella_ai_texting.sql` |

### 23.3 Rulebook alignment

`ZELLA_VOICE_RULES.md` is aligned with this document on the owner's instruction. The two must always agree; a change
to one updates the other in the same pull request. Only the owner changes the rulebook, so an owner decision recorded
here that the rulebook does not reflect yet (several in §23.1g) comes with proposed rule wording in `docs/DECISIONS.md`
("Proposed rulebook updates"). Those proposals are not rules until the owner approves them and puts them in the
rulebook; until then the decision itself is recorded here and in `docs/DECISIONS.md`, and the rulebook text is unchanged.

---

## 24. Safe build sequence

Zella Voice is built in phases. Each phase follows the same safety pattern:
- built on a branch, with CI running the required tests;
- rehearsed on an isolated database that is proven to equal production: `tests/lib/build_live.sh` builds the schema
  baseline plus `sql/MANIFEST` (every applied file, in production's order), and `tests/lib/live_check.sh` compares it
  with production's read-only fingerprint (`sql/live/production.fingerprint`); `--until <file>` gives the state just
  before one migration, for its apply and rollback rehearsal;
- before a release, every pending migration together (QA-5), **on PostgreSQL 17.6, the version production runs** (the second isolated
  server, `tests/lib/pg17/setup.sh`; how to use each server: `tests/README.md`; the result names the server's version):
  `tests/release_rehearsal/run.sh` reads the deploy order
  from `docs/admin/deploy-order.d/` (one file per pending migration, assembled by `scripts/deploy_order.mjs`; every pending file exactly once; applied files are in `sql/MANIFEST`, files from
  before the baseline in `docs/admin/before-baseline.txt`), builds production on its own isolated databases, applies
  each file in a read committed transaction and again (DB-2) (a file must be one transaction itself, begin first and
  commit last, or it is refused unapplied; a failed apply must leave nothing behind, compared on every column of every row, clock and identity columns included, or nothing more is applied), runs the security suite on the result against the same
  suite on production, adds one fake owner admin to its own copy (a rollback may refuse on purpose without one; printed
  as SEED), rolls everything back newest first checking the schema after each rollback against the state
  before that file (DB-4; only what a rollback keeps on purpose, declared in the order file, is left out), and applies
  everything again; it names the file, the step and the error (`docs/admin/DEPLOY_ORDER.md`, "Release rehearsal");
- run in staging in **dry-run** mode;
- moved to production only with owner approval;
- switched on for **one pilot business** first, with its kill switch ready;
- observed, then widened.

A phase starts only when the previous phase's **exit test** passes.

```mermaid
flowchart TD
  P1[1 · Platform foundations] --> P2[2 · Tenant isolation core]
  P2 --> P3[3 · Automation and communication engine]
  P3 --> P4[4 · Inbound AI receptionist]
  P4 --> P5[5 · Scheduling, confirmations, reminders]
  P5 --> P6[6 · Missed-call follow-up]
  P6 --> P7[7 · Two-way AI messaging]
  P7 --> P8[8 · AI lead calls]
  P8 --> P9[9 · Knowledge AI and usage budgets]
  P9 --> P10[10 · CRM and admin completeness]
  P10 --> P11[11 · Privacy operations]
  P11 --> P12[12 · Launch: lower-risk industries,<br/>then regulated after legal review]
```

| Phase | Build | Exit test | Gate |
|---|---|---|---|
| **1. Platform foundations** | environments (local, staging, production); CI; migration ledger; backups with a restore drill; auth with MFA for platform staff; leaked-password protection; audit log; external monitoring and pager | CI blocks a failing PR; restore drill restores without re-sending anything | — |
| **2. Tenant isolation core and industry engine** | the 28 industry configurations (modules, terminology, booking models, record types, services, automations, templates, AI profiles, KPIs); apply-industry on Create Business; effective configuration; businesses, members and roles; ownership model (tenant, platform, mixed scope); `business_id NOT NULL`, composite FKs, tenant-scoped uniques; RLS policies; storage layout and policies; signed URLs; Create Business (team-created) with owner invite | §6.12 three-business suite green in CI | — |
| **3. Automation and communication engine** | outbox; work items; claim protocol with signed work envelopes; retry, unknown-outcome and reconciliation; dispatcher back-off that never delays new work; dead letters; contact policy engine; status model; protected templates; provider adapters with dry run | a stuck item never delays a new item; a lost result never causes a second action before reconciliation; every skip has a reason | all live switches off |
| **4. Inbound AI receptionist** | number forwarding with verification; business mapping; per-call assistant; tools bound to the business; transfers with failure handling; standby assistant; call finalisation; usage ledger; knowledge readiness on approval | a real test call on the pilot number: one delivery, correct business, duration, summary, one usage entry; "switch business" has no effect; a failed transfer produces a message and one urgent callback | inbound calls for the pilot; recording off |
| **5. Scheduling, confirmations, reminders** | resources and reservations with an exclusion constraint; availability; booking, reschedule, cancel; confirmations by text and email; the reminder schedule (REQ-MSG-30); staff check-in; waitlist | concurrent double-booking: one wins; A and B at the same time: both succeed; every notice band produces exactly the right reminders | email live, then SMS live after carrier registration |
| **6. Missed-call follow-up** | call classification; immediate text; verification before callback; spam gate; anonymous-caller tasks; plan-limited attempts (default 2); staff controls | missed call → one text, a verified callback, never more attempts than the limit; stops on reply or opt-out; medium-risk spam → review queue | outbound callbacks for the pilot |
| **7. Two-way AI messaging** | AI replies with STOP first, dedupe, loop limits, escalation, staff takeover | STOP before AI; takeover pauses AI; one reply per inbound message; booking changes only after backend confirmation | per-business switch |
| **8. AI lead calls** | lead intake from all sources with consent evidence; per-business outbound caller ID and assistant; 1-minute first call; plan-limited attempts (default 2); voicemail; contextual follow-ups; Unreachable + staff task; attempt history and timeline | full answer / no-answer / voicemail / failure / unknown matrix in staging; missing consent → no call; a reply between attempts reschedules or stops | per-business switch, **after counsel sign-off on US consent** |
| **9. Knowledge AI and usage budgets** | AI-drafted answers for gaps; approval flow; per-business AI usage and cost tracking; budgets and alerts; admin cost view | gap → draft → approve → ready → answered; budget reached → drafting pauses, receptionist unaffected | AI drafting switch |
| **10. CRM and admin completeness** | every page in §18; unified timeline; outgoing-call attempts view; queue and provider views; growth pipeline | every page passes role, state and accessibility checks for all roles | — |
| **11. Privacy operations** | retention jobs (recordings 30 days, transcripts 90 days, D-291); export; deletion requests; recording with disclosures | expired data deleted everywhere; complete export | recording only after legal review |
| **12. Launch** | lower-risk industries first; regulated industries one by one with their stricter settings; self sign-up for lower-risk industries once identity, plan and payment checks are in place (§23.1f); regulated industries after legal review | per-industry evaluation set passes; pilot sign-off | per industry |

---

## 25. What is still needed from the owner or counsel

Everything else in this document is specified. These items need a person's input:

| # | Item | Who | Needed by phase |
|---|---|---|---|
| 1 | Platform contact ceiling (D-38); open billing decisions D-45 to D-51; D-53 (D-52 decided 27 Nov 2026) | owner | before charging |
| 2 | Review of the proposed consent wording (§34), templates (§33), voicemail and recording disclosures, retention periods and US calling and texting rules | counsel | 5, 6, 8, 11 |
| 3 | Terms of service, privacy policy, data-processing terms and any agreements regulated industries require (§39) | owner + counsel | 12 |
| 4 | Remaining open decisions in §23.2 | owner | as listed |

---

# Part F: Specifications

Names of tables, functions, events and codes below are the required contract. Details may be refined during the
build, but only by updating this document in the same pull request.

## 26. Locations (multi-location businesses)

A business can have several locations (branches). It remains **one tenant**: one workspace, one customer list, one
set of members.

```mermaid
flowchart TB
  B[Business: one tenant] --> L1[Location 1<br/>number · hours · time zone ·<br/>staff · resources · calendar]
  B --> L2[Location 2<br/>number · hours · time zone ·<br/>staff · resources · calendar]
  B --> SH[Shared across locations<br/>customers · consent · templates ·<br/>knowledge · automations · reports]
```

| ID | Requirement |
|---|---|
| REQ-LOC-01 | Every business has at least one location, created with the business. Single-location businesses never see location pickers. |
| REQ-LOC-02 | Per location: name, address, time zone, opening hours, holidays, phone number, transfer destinations, staff, resources, services offered. |
| REQ-LOC-03 | Shared by the business: customers, consent and opt-outs, templates, automations, lead sources. Knowledge items are shared by default and can be marked as applying to one location (for example parking or address). |
| REQ-LOC-04 | A call to a location's number is answered for that location: its hours, its availability, its transfers. The caller can ask for another location; the assistant can check that location's availability too. |
| REQ-LOC-05 | Appointments, calls, callbacks and resources carry `location_id`. Booking conflicts stay scoped to business + resource; a resource belongs to one location. |
| REQ-LOC-06 | Members can be limited to chosen locations (`member_locations`). Owners and admins see all. Reports can be filtered by location. |
| REQ-LOC-07 | Contact hours use the location's opening hours and time zone. |
| REQ-LOC-08 | The number of locations is a plan dimension. |
| REQ-LOC-09 | A location's settings come from the business unless changed for that location (§6.11). Screens say "Same as the business" or "Changed here"; changing one location never changes another. The phone number is not inherited: each location needs its own dedicated Zella Voice number (`COM-11`, REQ-LC-10). |

### 26.1 How locations are built (2 Dec 2026; built, not applied)

Eleven migrations, applied in the order of this table (the order `tests/locations/lib.sh` lists them and
`tests/locations/rehearsal.sh` applies and rolls back), each with a tested rollback and rolled back in reverse. The
screens need all eleven: the last six add the reads, the close and number flows and the emails they call (owner
decisions LO1 to LO15, AA1, AA3, AA6, AA10, AA11; the settings order platform → industry → business → location →
record is REQ-LOC-09, proposed in PR #178):

| File | What it adds |
|---|---|
| `sql/zella_locations.sql` | `locations` (one main per business, named after it, made for every business and by a trigger for new ones; status `setting_up`, `active`, `paused`, `closed`; never deleted), `location_settings` (only what is changed for a location: time zone, address, hours, closed days, greeting, transfers, services, location knowledge), `member_locations` (no rows = every location, so today's members keep all, LO11), nullable `location_id` with a composite foreign key and an index on appointments, calls, callbacks, resources and phone numbers (new rows filled by a trigger; older rows by `zella_location_backfill` in batches once the owner approves, DB-5) |
| `sql/zella_location_reservations.sql` | `resource_reservations` with two exclusion constraints, (business, staff member, period) and (business, exclusive resource, period), kept by a trigger under the booking lock (LO15, DB-9) |
| `sql/zella_location_pilot.sql` | the LO14 pilot: the live switch `locations_pilot_enabled` (on needs both owners) and the one pilot business, named by an owner (either of the two owners): Apex, known non-regulated industry, 14 days after the migration |
| `sql/zella_location_lifecycle.sql` | allowance from the business's plan and the price list (LO1, LO2), add, paid extra requests approved by either of the two owners (AA1, AA3), rename, pause, resume, main, close (owner, typed name), 30 day number hold (LO13), metered extra days (LO5), downgrade refusal (LO6). Since `sql/zella_location_number_billing.sql`, approving a paid extra location no longer creates it: the paid invoice does (§17.3) |
| `sql/zella_location_go_live.sql` | the ten step go-live checklist per location (AA11), owner sign-off, setup test calls behind the `setup_test_calls_enabled` live switch (AA6) |
| `sql/zella_location_book_anyway.sql` | AA17: "book anyway" off by default; only the business owner turns it on (`zella_book_anyway_set`, audited); while off an attempt is checked like any booking (SLOT_TAKEN); while on each use is recorded in `book_anyway_uses` (who, when, which booking) and only that booking's reservation may overlap |
| `sql/zella_location_screens.sql` | `staff_locations` (a staff member linked to chosen locations; none = everywhere); reads for the screens: `zella_location_card` and `zella_location_cards` (open now on the location's clock with today's hours and next opening, AA21; waiting by location, with rows that have no location counted for main and said so; staff, bookable, who works only here; calls today against the same weekday last week) and `zella_location_history` (audit rows, paginated) |
| `sql/zella_location_close_choices.sql` | the close flow's choices: `zella_location_close_preview` (which future bookings fit at another location and why the others clash) and `zella_location_close_move` (move what fits, cancel clashes only when chosen, move open callbacks; customers told through queued items, drafts in regulated industries, COM-5) |
| `sql/zella_location_numbers.sql` | each location's number: a new number through the existing number orders, landing at its location, or its own number forwarded and verified by the setup test call; `zella_location_add_with_number`, `zella_location_number_choose`, `zella_location_number_order` |
| `sql/zella_location_emails.sql` | a confirmation email for every location and number change (P1 to P15, S7 reused): one intent per event in the same transaction (`location_email_intents`); once `sql/zella_email_intents_one_queue.sql` is applied they are written straight into the one queue, `billing_email_intents` (`location_email_intents` is the queue before that file; its rows move across with their status), which is where to look for a waiting or held location email; platform-emails writes each from the shared catalogue (strict) into the platform outbox, where a row the claim processes while `email_live` is off finishes as `dry_run` (never sent later), and a row still `queued` when `email_live` is turned on finishes as `dry_run` at the next claim once `sql/zella_email_switch_on_cutoff.sql` is applied (owner decision, 4 Dec 2026); owners, the acting admin, or only the person affected; dates on the location's clock; wording awaits the owner (`docs/admin/EMAIL_DRAFTS_LOCATIONS.md`) |
| `sql/zella_email_must.sql` | the Must emails (M1 to M27) and texts and emails at 80% and 100% (U1 to U4) through the one intent queue: triggers on `business_message_only`, `businesses` (suspension), `business_members` (owner or admin), `business_export_jobs`, `allowance_buckets` (reserve used), `business_languages`, `ai_agent_configs` (fallback and transfer number), `business_invitations` (expired), an hourly privacy request sweep; the call point `zella_business_email` for the events whose own function doesn't exist yet; `zella_location_when` in American order with the zone's own name |
| `sql/zella_email_documents.sql` | our own documents behind signed links: `business_documents`, `business_document_links` (hash only, 7 days, one document of one business), `zella_document_create`, `zella_document_link_url`, `zella_document_link_new` (owners, admins, managers), `zella_document_open` (server only, for the `document-link` edge function); E11 and P7 link their confirmations |
| `sql/zella_email_emergency_ack.sql`, `sql/zella_email_number_moves.sql`, `sql/zella_email_texting_registration.sql`, `sql/zella_email_read_only.sql`, `sql/zella_email_industry_updates.sql`, `sql/zella_email_safety_lines.sql` | the waiting Must emails on their source branches' events: triggers on `emergency_ack_alerts` (M6), `number_moves` (M8), `texting_registrations` (M9), `business_industry_updates` and `business_industry_update_reminders` (M22), `industry_safety_applications` (M23); the sweep `zella_email_read_only_sweep` and its 15 minute job (M1); each needs its source migration first (VERSION_MISMATCH otherwise); `zella_claim_platform_emails` withdraws a queued M6 whose call was acknowledged (AA34) |
| `sql/zella_texting_pause.sql`, `sql/zella_email_texting_pause.sql` | AA33: `business_texting_pauses` (tenant owned), `zella_admin_texting_pause` (`comms.manage`), `zella_admin_texting_unpause` (either owner), the dispatch boundary guard on `sms_messages`; M11 on each pause; M10 is in `zella_email_texting_registration.sql` |
| `sql/zella_texting_registration_send_again.sql` | D-93: owners and admins see what the carriers said on Messaging setup and ask Zella Voice to send the registration again (M10); the team resubmits by hand, no provider integration. Every member reads `zella_texting_customer_state` (active number and `sms_live`, yes or no) for the card's "Texts to customers" line |
| `sql/zella_ownership_transfer.sql` | AA31: `ownership_transfers` (tenant owned; code hash, tries, the 48 hour wait), request, new code, confirm, accept, cancel, `zella_ownership_transfer_complete_due` (pg_cron, 15 minutes); M12 at every step; audited |
| `sql/zella_support_access.sql` | AA32: `support_access_grants` (tenant owned, composite key to the business's ticket), open (`support.manage`), read (audited per view), close (owner or opener), list (owners and admins); M13 at once |
| `sql/zella_support_access_admin_end.sql` | D-93: `zella_support_access_close` also accepts an active admin of the business that owns the grant; audit names the role; `zella_support_access_list` lists up to 51 grants still open (open first; the page shows 50 and says there are more, and each one ended brings the next in) with the 50 newest, so an open grant can always be ended (`SUP-2`) and the answer stays small. Ending applies to every support read that starts after it; a read already past its check finishes its one page (owner decision D-133, 5 Dec 2026). Business app: Support access card on Audit history with End it now (M14) |
| `sql/zella_business_number_moves.sql` | D-93: the business sees and stops a move of its own number (owners and admins, until completed); a new move needs consent after the stop; M8's "Stop the move" |
| `sql/zella_email_purge_notice.sql` | the data deletion notice (M18, AA29): `business_purge_notices` (the address only until the notice is finished, no business key), a trigger on `retention_purge_runs` (running, just before the purge's delete), `zella_purge_notice_claim` (dry run and erased while `email_live` is off) and `zella_purge_notice_finish` (sent or given up erases the address), both server only |
| `sql/zella_email_switch_on_cutoff.sql` | emails queued before email was switched on are never sent (owner decision, 4 Dec 2026, "Don't send old ones"): a trigger on the `email_live` setting records the moment it is turned on (`email_live_on_at`, in the same change as the audited switch); `zella_claim_platform_emails` (replaced, archived first) finishes a row still queued and created before that moment as `dry_run`, "Queued before email was switched on"; rows created after are sent as before |
| `sql/zella_location_time_zone.sql` | REQ-LOC-07: `zella_appointment_time_zone(appointment)`, the location's time zone when set there, otherwise the business's; the one function reminder planning and contact hours call (not yet called: the business-level planner is PR #168) |

Functions the screens call: `zella_locations_list`, `zella_location_settings`, `zella_location_setting_set`,
`zella_location_setting_reset`, `zella_member_locations`, `zella_member_locations_set`, `zella_location_allowance`,
`zella_location_add`, `zella_location_requests`, `zella_location_request_decide`, `zella_location_request_cancel`,
`zella_location_rename`, `zella_location_pause`, `zella_location_resume`, `zella_location_make_main`,
`zella_location_close`, `zella_location_number_holds`, `zella_location_number_decide`, `zella_location_extra_days`,
`zella_location_go_live_state`, `zella_location_signoff`, `zella_location_test_call_request`, `zella_location_go_live`,
`zella_location_pilot_state`, `zella_location_pilot_set`, `zella_reservation_conflicts`, `zella_book_anyway_set`,
`zella_book_anyway_uses`, `zella_location_card`, `zella_location_cards`, `zella_location_history`,
`zella_staff_locations_set`, `zella_location_close_preview`, `zella_location_close_move`, `zella_location_add_with_number`,
`zella_location_number_choose`, `zella_location_number_order`. Business owners and admins act
by role; platform admins act with `businesses.manage` (reads `businesses.view`), a two step sign in and a reason;
everything is audited.

Not built yet (each needs the pilot and, for the voice path, the evaluation set, `AI-15`): the call path answering as
the called number's location (hours, greeting, transfers, availability, LO3, LO4); availability and the go-live staff
step reading `staff_locations`; a reviewed "your booking moved to another location" template (the close flow uses the
generic status line); location limits enforced on appointments, calls and callbacks for limited
members (only the locations tables honour them today); calling `zella_appointment_time_zone` from the reminder
planner and contact hours (PR #168, at merge); the worker that places a setup test call; the contract step making
`location_id` required (DB-6). Restaurant tables keep their own guard (`zella_tables_free` under the per-business booking
lock, tested with two bookings racing for one table); they have no exclusion constraint of their own.

Decided by the owner (2 Dec 2026): AA17, "book anyway" is off by default and only the business owner turns it on, each
use recorded; AA18, a paused location still counts against the plan and still bills.

Rules the review of 3 Dec 2026 added (PR #184 and #188 findings): a pending paid request's name stays reserved for a
rename too; approval locks the business before the request (the order an add uses); a close is refused while an active
staff member is linked only to that location (`STAFF_ONLY_HERE`; no links means every location, so their last link is
never removed for them), and staff link changes take the business lock a close takes; a new callback never lands at a
closed location (the fill trigger waits for a close in flight and uses the main location); a number that moves to
another business ends the old business's hold on it (`number_left`, trigger `zella_location_hold_number_left`), and a
keep or move that changes no number row is refused (`NUMBER_NOT_IN_BUSINESS`); `zella_location_close_move` cancels
clashes only when the caller sends exactly the clashes it showed (`p_clashes`, else `CLASHES_CHANGED`) and reports
`staff_only_here`; setup test calls are ordered by `seq` (given at insert under the location lock), only a test of the
current number choice counts, a `new` choice keeps the number step to do until its number is assigned, and go-live
reads the number choice under a share lock; an ordered number that arrives after its location closed goes to the main
location; the staged location indexes must be valid (`INDEX_INVALID`); and the locations rollback takes the businesses
lock and the five tables before the location tables, so it never deadlocks with a new business or a new row.
Follow-ups the same day: a new callback takes the business row in share mode (the row a close and a main change hold),
so it is placed after them and never at a closed old main; location email keys for P5, P6, P10, P12 and P13 take a
number from `location_email_event_seq` per transition (two in one transaction never collide); P15 reaches the person
affected whatever their role; a passed test call that verifies the same forwarding keeps the choice's revision, so it
still counts for go-live; and the next opening uses `zella_location_local_first` (the first moment after now that a wall
time happens, from the real offsets, so a 30 minute fall back such as Lord Howe Island's is handled too) and
`zella_location_period_next` (also the moment the clock falls back into a period, for weekly hours and short days).
Owner decision (3 Dec 2026): the main location can be renamed only while the business is the Locations pilot with the
switch on (`MAIN_RENAME_NOT_ENABLED` otherwise), since a main renamed outside the pilot blocks the core rollback.

### 26.2 The Locations screens (2 Dec 2026; approved mock-up MA2, branch `claude/locations-ui`)

The admin web app calls only the functions above, as the signed in platform admin (`web/src/business/locationsApi.js`);
every rule, count and refusal comes from the database (NN-6, ARC-2). Words and order are pure and tested
(`web/src/business/locations.js`, `web/tests/locations.test.mjs`).

| Place | What it shows | Reads and writes |
|---|---|---|
| Business page, Set up, **Locations** (`/businesses/<id>/locations`) | First in Set up, only when `zella_location_allowance` says the switch is on for the business and its plan allows more than one, or it already has more than one (REQ-LOC-01: Core and a switched off business see nothing new). Rail hint "1 not live" or a quiet "1 of 3". Header with Add location (or why not), four tiles, the allowance strip, paid requests waiting for approval, number holds due, cards sorted by what needs action first (setting up, live, paused; inside a group the server's order), closed locations | `zella_location_allowance`, `zella_locations_list`, `zella_location_number_holds`, `zella_location_requests`, and per card `zella_location_go_live_state` and `zella_location_settings` |
| One location (`/businesses/<id>/locations/<locationId>`) | Hero in the state's tint, the ten go-live steps in the server's order, the next step with the one action a function exists for, each setting marked "Same as the business" or "Changed here" (AA10), the time zone word only when it differs from Main's | Writes: `zella_location_setting_set` (greeting, transfers, location knowledge), `_setting_reset`, `_rename`, `_make_main`, `_pause`, `_resume`, `_test_call_request` (only while Setup test calls is on, AA6), `_go_live` |
| Add location (side panel, 4 steps) | Name and place, where settings start from, the number (set on its first go-live check), the cost from the allowance; within the plan "Add location", past it "Send for approval" (AA1, AA3) | `zella_location_add` |
| Close location (`/businesses/<id>/locations/<locationId>/close`) | Full page flow with a typed confirmation (SEC-18): what is affected, appointments, the 30 day number hold (LO13), people who work only there, confirm | `zella_member_locations`, `_member_locations_set`, `_make_main`, `_close` |
| Setup wizard, **Locations** step | After Plan and pricing and Add ons (D2), only when the allowance allows more than one; adds the others on Save and continue | `zella_location_allowance`, `_locations_list`, `_location_add` |
| Businesses desk and platform Overview | Only the pilot business can have more than one location (LO14), so both read its list once: the row says "3 locations" and "Live, 1 location not live"; the preview lists its locations; the Overview card shows businesses with several, locations live and those still setting up after 7 days (D3) | `zella_location_pilot_state`, `zella_locations_list` |

Since 9620e434 the cards, the location page and the close flow read `zella_location_cards` and `zella_location_card`
(open now on the location's clock, waiting with overdue, staff, calls today against the same weekday last week; cards
with overdue work sort before other live ones), `zella_location_history` (the History of changes fold, 10 at a time),
`zella_staff_locations_set` ("Change who works here"), `zella_location_close_preview` and `zella_location_close_move`
(the close flow's appointments and callbacks steps, with the clashes and, in a sensitive industry, "Drafts for you to
approve"), and `zella_location_add_with_number`, `zella_location_number_choose` and `zella_location_number_order` (the
Number step of Add location and of the wizard, and the location page's number step). Waiting rows with no location
yet count for Main until the approved fill runs; the screens say "until older records are sorted by location" (UX-1). Still not on the screens:
editors for hours, closed days, services and address; a read of each staff member's current locations (so "Change who
works here" offers "Keep as it is" for each person).
Its pop-ups use the shared pop-up system (`web/src/ui/Popup.jsx`, owner decision MA3): Add location is a wide Popup,
Pause a narrow one, every other change a ReasonConfirm; the Close flow stays a full page built from the same parts.
Since the 3 Dec 2026 review the Close flow sends the ids of the clashes it showed with a move that cancels them
(`p_clashes`; `CLASHES_CHANGED` reads the preview again with nothing chosen), offers the destination for callbacks when
there are no appointments, disables every change for an admin without `businesses.manage`, and treats a close whose
reply was lost as done once the list reads the location as closed. Arizona (America/Phoenix) is its own zone word.

Open gap in the server (reported 2 Dec 2026): the go-live texting step reads `texting_registrations`, which no file
creates, so it is always "not recorded" and to do. No location can pass every check, so `zella_location_go_live`
can never succeed, and a live location shows 9 of 10 checks done. The screens show this as it is.

## 27. Role and permission matrix (business roles)

✓ = allowed · R = read only · A = only items assigned to them personally, not their team's (owner, 6 Dec 2026, D-231); staff may also finish what nobody is assigned to (D-361, below) · — = not allowed.
The database enforces every cell; the UI only reflects it.

| Area / action | Owner | Admin | Manager | Staff | Viewer |
|---|---|---|---|---|---|
| Today, calendar, customers, leads: view | ✓ | ✓ | ✓ | ✓ | R |
| Customers and leads: create, edit | ✓ | ✓ | ✓ | ✓ | — |
| Customers: merge duplicates | ✓ | ✓ | ✓ | — | — |
| Customers: export | ✓ | ✓ | — | — | — |
| Customers: delete | ✓ | — | — | — | — |
| Private record fields (access codes, member IDs) | ✓ | ✓ | ✓ | A | — |
| Industry records: assign, claim, reassign or unassign, any record (owner decision D-91, 4 Dec 2026; built, not applied: `sql/zella_private_record_access.sql`) | ✓ | ✓ | ✓ | — (work on, update and close what is assigned to them) | — |
| Assigned work that links to other records: add a link, change its date, or reopen it (same file; any linked record, since a private file can be added to it later) | ✓ | ✓ | ✓ | — (close, unlink, give a date only) | — |
| Appointments: book, move, cancel | ✓ | ✓ | ✓ | ✓ | — |
| Check-in and attendance | ✓ | ✓ | ✓ | ✓ | — |
| Waitlist: manage | ✓ | ✓ | ✓ | ✓ | — |
| Calls: view list and summaries | ✓ | ✓ | ✓ | ✓ | R (no summaries in regulated industries) |
| Transcripts, voicemails, recordings | ✓ | ✓ | ✓ | only if the owner allows; never in regulated industries | — |
| Callbacks: work, move, close (one nobody has is not theirs either; built, not applied: `sql/zella_staff_own_work.sql`) | ✓ | ✓ | ✓ | A | — |
| Callbacks, leads and tasks: assign, claim or reassign (same file) | ✓ | ✓ | ✓ | — (a new task for themselves only) | — |
| Leads: mark won or lost; tasks: finish (same file) | ✓ | ✓ | ✓ | theirs, or one nobody has | — |
| Records and jobs, ordinary or private: assign or claim (D-91) | ✓ | ✓ | ✓ | — | — |
| Records and jobs assigned to them: work on, update, close (D-91) | ✓ | ✓ | ✓ | A (D-91, D-231) | — |
| Tasks and records nobody is assigned to: finish or edit; leads nobody is assigned to: close (D-361). Callbacks stay A | ✓ | ✓ | ✓ | ✓ | — |
| Lead-call sequences: start, pause, stop; cancel a waiting follow-up (`zella_cancel_followup_task`: staff for a customer assigned to them) | ✓ | ✓ | ✓ | A (pause/stop) | — |
| Inbox (Messages): reply, write first, note, assign, take over from the AI, hand back | ✓ | ✓ | ✓ | ✓ | R (`sql/zella_crm_messages.sql`, built, not applied: until then the database lets a viewer write) |
| Suggested messages: approve and send | ✓ | ✓ | ✓ | ✓ | — |
| Sending failed: retry | ✓ | ✓ | ✓ | — | — |
| Industry records: create, update | ✓ | ✓ | ✓ | ✓ | R |
| Money: raise a charge | ✓ | ✓ | ✓ | ✓ | — |
| Money: record payment or refund; see amounts | ✓ | ✓ | ✓ | — (amounts on own items only) | — |
| Reports | ✓ | ✓ | ✓ | — | — |
| Knowledge: add, edit, approve (publish) | ✓ | ✓ | ✓ | suggest only | — |
| AI receptionist settings, voice, call rules, transfer destinations | ✓ | ✓ | R | — | — |
| Templates and scripts | ✓ | ✓ | R | — | — |
| Automations and outreach settings | ✓ | ✓ | R | — | — |
| Hours, services, booking rules, locations | ✓ | ✓ | R | — | — |
| Lead sources, integrations | ✓ | ✓ | — | — | — |
| Team: invite or remove staff, managers, viewers | ✓ | ✓ | — | — | — |
| Team: invite or remove admins; change roles | ✓ | — | — | — | — |
| Spam lists and review queue | ✓ | ✓ | ✓ | — | — |
| Security log, data-rights requests | ✓ | ✓ | — | — | — |
| Support access by Zella Voice: see it, end it now (D-93) | ✓ | ✓ | — | — | — |
| A move of the business's own number: see it, stop it until Zella Voice completes it (D-93) | ✓ | ✓ | — | — | — |
| Texting registration: see what the carriers said, ask Zella Voice to send it again (D-93) | ✓ | ✓ | — | — | — |
| Billing, plan, cancellation | ✓ | — | — | — | — |
| Billing history: see billing audit records (refunds, disputes, plan changes) (D-86); seeing them grants none of the billing actions above | ✓ | ✓ | ✓ | — | — |
| Ownership transfer, business deletion, full export | ✓ | — | — | — | — |
| Own profile (there is no notification preferences page, §28) | ✓ | ✓ | ✓ | ✓ | ✓ |

**How each cell is enforced (audit R1-2 and R1-3, 23 Dec 2026).** `zella_can_manage` lets an owner, Admin or manager through and is for daily work;
`zella_can_change_settings` lets only an owner or Admin through and is for every row a manager may only read, or not see
(`sql/zella_permission_matrix.sql`, **built, not applied**: until then a manager can still change the receptionist, voice, on call, templates,
automations, hours, closed days, services and integrations, and staff and viewers can call seven report functions). The on call schedule is
part of "transfer destinations": it decides who urgent after hours calls go to. `tests/permission_matrix/cases.txt` tries each action as each
role. `tests/permission_matrix/writes.txt` places every function a signed-in person can write with in a row; a new one fails the suite until
it is placed, and those no row clearly covers are listed there as questions for the owner.

## 28. Notification matrix

Channels: **App** (in-app, always), **Push** (installed web app), **Email**, **SMS**. **There is no notification
preferences page (owner, 28 Oct 2026):** alerts are built and on by default for the people listed, including pop ups,
desktop notifications and urgent texts; the only personal switch is **Notification sound** in Settings, Appearance
(on by default). **Urgent texts are always on for team members (owner, 25 Nov 2026):** a team member can't switch
them off for themselves; only the business owner changes who receives them. Urgent items repeat until acknowledged; an
item still unacknowledged escalates on the timing in the table below.

| Event | Who is told | Channels | Urgency / escalation |
|---|---|---|---|
| Emergency reported by a caller | on-call person, then owner | App pop-up, Email (always); never a text (owner decision D-81, 4 Dec 2026); Push later (D-40) | immediate; escalate after 2 min unacknowledged |
| Transfer failed (caller wanted a person) | intended recipient, then owner | App, Push, SMS | urgent; escalate after 10 min |
| Call needs a person | assignee or team | App, Push | high; overdue alert after 30 min |
| Voicemail left | assignee or team | App, Push, Email | normal |
| Missed call from a withheld number | team | App | normal |
| Missed-call or lead sequence exhausted (Unreachable) | assignee, managers | App, Email | normal |
| New lead | assignee | App, Push | normal |
| Lead waiting too long | assignee, then manager | App, Push | warning |
| Customer reply the AI escalated | assignee or team | App, Push | high |
| Booking made, moved or cancelled by the AI or a link | assigned staff | App | info |
| Customer arrived (check-in) | assigned staff | App, Push | info |
| Suggested message waiting for approval | team | App | daily digest by Email |
| Sending failed | owner, admins | App, Email | warning |
| Medium-risk spam for review | managers | App | normal |
| Unanswered question / AI draft ready | owner, admins, managers | App; weekly Email | info |
| Integration disconnected | owner, admins | App, Email | warning; daily reminder |
| Usage threshold reached (80% and 100% of minutes, texts or emails; texts and emails also at 105%, when even reminders stop; BIL-5, REQ-BIL-21, owner decision MA4) | owner | App, Email (80% optional, 100% and 105% always) | warning; urgent at 100% and 105% |
| Payment failed | owner | App, Email (always) | urgent |
| Daily summary / weekly review | owner, admins (on by default) | Email | scheduled |
| Sign-in from a new device, role change, export | the person; owner for role changes and exports | Email (always) | security |
| Platform: Sev1 incident, queue stuck, provider down, isolation self-check failure | Zella Voice on-call | Pager, Email | per §21 |
| Self sign-up submitted for review (§10.21, proposed, not built) | Zella Voice owners | App, Email | at once; the waiting screen promises about 10 minutes (D-334) |
| Self sign-up approved, changes requested or declined (§10.21, proposed) | the applicant | Email (with `email_live`), the sign-up status page | normal; a decline says the reason and that the full refund started (D-323) |
| Unfinished self sign-up reminder, day 1 and day 3, unpaid only (§10.21, proposed) | the applicant | Email, with an opt-out link | info (D-332) |

## 29. Data schema

The executable version of this schema is `sql/target/zella_voice_schema.sql`, the 28 industry configurations are
`sql/target/industries_seed.sql` (generated from `sql/target/generate_industries.py`), and the test suite is
`sql/target/test.sh`. These files and this section must stay in step.

Conventions for every tenant table:
- `id uuid` primary key; `business_id uuid NOT NULL` → `businesses`; `unique (business_id, id)`;
- foreign keys to other tenant tables are composite: `(business_id, x_id)`;
- `created_at`, `updated_at` (`timestamptz`); soft-delete only where stated;
- RLS on; no client writes except through functions unless stated.

| Context | Table | Key columns (beyond the conventions) | Key constraints and indexes |
|---|---|---|---|
| Tenancy | `businesses` | name, industry_key, status, primary_time_zone, locale, plan_id, primary_language | status check |
| | `locations` | name, is_main, status (setting_up, active, paused, closed), paused_at/until, closed_at, close_reason, is_extra, went_live_at | unique (business_id, id); one main per business; open names unique per business (lower(name)) |
| | `location_settings` | location_id, setting_key, value (overrides only, §26.1) | primary key (location_id, setting_key) |
| | `location_requests`, `location_number_holds`, `location_extra_periods`, `location_go_live_checks`, `location_test_calls` | paid extra requests, 30 day number holds, metered extra days, owner sign-off, setup test calls (§26.1) | composite keys to `locations` |
| | `business_members` | user_id, role, status | unique (business_id, user_id) |
| | `member_locations` | member_id, location_id | unique (business_id, member_id, location_id) |
| | `business_invitations` | email, role, token_hash, expires_at, status | one open invite per (business_id, email) |
| | `business_settings` | key, value jsonb | unique (business_id, key) |
| | `transfer_destinations` | location_id, label, phone, member_id, hours, priority, active | phone never returned to clients below admin |
| Customers | `customers` | first/last name, lifecycle, lead_status, source, owner_member_id, time_zone (built as `timezone`, optional, `sql/zella_customer_timezone.sql`), language, do_not_contact | index (business_id, lifecycle, lead_status) |
| | `customer_contacts` | customer_id, kind (phone, email), value_normalised, is_primary, valid | unique (business_id, kind, value_normalised) |
| | `contact_consents` | customer_id or address, channel, purpose, status, evidence jsonb, source, recorded_at | append-only |
| | `suppressions` | channel, address_normalised, reason | unique (business_id, channel, address_normalised) |
| | `lead_events` | customer_id, source, source_ref, payload jsonb, idempotency_key | unique (business_id, idempotency_key) |
| | `customer_notes`, `customer_tags` | customer_id, body / tag | — |
| Voice | `phone_numbers` | location_id, e164, provider_ref, mode, purpose, forwarding_verified_at | **e164 globally unique** (a number maps to exactly one business). Texting registration is per business, covering every number (AA8, LO12), not a column per number |
| | `assistants` | location_id, kind (inbound, outbound), version, config_hash, status | — |
| | `calls` | location_id, customer_id, direction, from_e164, to_e164, provider_call_id, status, end_reason, classification, started/answered/ended_at, duration_s, handled_by, transfer_status, summary, correlation_id | unique (business_id, provider_call_id) |
| | `call_tool_calls` | call_id, tool, idempotency_key, args_keys, result jsonb, verified | unique (business_id, idempotency_key) |
| | `voicemails` | call_id, customer_id, storage_path, transcript, duration_s, expires_at | — |
| | `call_artifacts` | call_id, kind (recording, transcript), storage_path, expires_at | — |
| Outreach | `sequences` | customer_id, kind (missed_call, lead), status, attempts_made, attempts_allowed, next_due_at, owner (ai, staff), stop_reason, correlation_id | one open sequence per (business_id, customer_id, kind) |
| | `callbacks` | sequence_id, customer_id, call_id, location_id, reason, priority, status, assignee_member_id, due_at, outcome | index (business_id, status, due_at) |
| | `call_attempts` | callback_id, attempt_no, scheduled_at, started_at, from_e164, provider_call_id, provider_status, attempt_outcome, conversation_outcome, duration_s, handler, summary, policy_decision jsonb, failure_reason, next_action, next_due_at, correlation_id | unique (business_id, callback_id, attempt_no) |
| Messaging | `conversations` | customer_id, channel, state, owner (ai, staff), assignee_member_id, last_message_at | one open conversation per (business_id, customer_id, channel) |
| | `messages` | conversation_id, customer_id, channel, direction, purpose, kind, template_id, language, body, status, provider_id, delivered_at, failed_reason, dedupe_key, correlation_id | unique (business_id, dedupe_key) |
| | `message_templates` | scope, kind, channel, language, body, protected_parts jsonb, version, active | scope check; unique (business_id, kind, channel, language, version) |
| | `sender_identities` | location_id, channel, value (number, from-address), registration_status | unique (business_id, channel, value) |
| Scheduling | `services` | name, duration_min, price_minor, currency, buffer_before/after_min, active | — |
| | `service_locations`, `service_resources` | which locations offer a service; which resource kinds it needs | — |
| | `resources` | location_id, kind (staff, room, chair, table, dining_area, class, vehicle, equipment, technician), member_id, name, capacity, seats_min/max, active | tables have capacity 1 and seats |
| | `opening_hours`, `closures` | location_id, weekday / date range, open, close | — |
| | `appointments` | location_id, customer_id, service_id, starts_at, ends_at, status, source, party_size, request_key, record_id, attendance timestamps, notes | unique (business_id, request_key) |
| | `resource_reservations` | appointment_id, location_id, staff_id or resource_id, period tstzrange, exclusive, overlap_allowed, hold_expires_at, active | **EXCLUDE (business_id =, staff_id =, period &&)** and **(business_id =, resource_id =, period &&) WHERE active AND exclusive AND NOT overlap_allowed** (built, `sql/zella_location_reservations.sql`); shared resources stay counted by `zella_resource_free` |
| | `table_combinations`, `table_combination_members` | location, seats min/max; member tables | restaurant tables that can be joined |
| | `external_busy` | resource_id, period, provider_event_ref, fetched_at | — |
| | `waitlist_entries`, `waitlist_offers` | preferences jsonb / entry_id, period, token_hash, expires_at, state | one open offer per freed slot |
| Knowledge | `knowledge_items` | location_id (optional), title, body, language, status, current_version | — |
| | `knowledge_versions` | item_id, version, body, approved_by, approved_at | unique (business_id, item_id, version) |
| | `knowledge_gaps` | question, question_key, times_asked, status, suggested_answer, call_id | unique (business_id, question_key) |
| | `ai_eval_cases` (platform + business) | scope, industry_key, scenario, expected | scope check |
| Records | `record_types`, `records`, `record_events`, `record_secrets`, `record_files` | type schema jsonb; record data jsonb, status, due_at; private values; file path and scan status | tenant-scoped unique fields per type |
| | `charges`, `charge_payments` | customer_id, amount_minor, currency, status / payment method label, amount_minor | no card data |
| Automation | `automation_rules` | kind, enabled, settings jsonb, audience | unique (business_id, kind) for standard rules |
| | `events` | type, payload jsonb, idempotency_key, correlation_id, status | unique (business_id, idempotency_key) |
| | `work_items` | queue, subject ref, due_at, status, attempts, claim_token, claim_expires_at, last_error, idempotency_key, cancel_reason, correlation_id | unique (business_id, idempotency_key); index (queue, status, due_at) |
| | `work_results`, `dead_letters` | work_item_id, outcome, detail | — |
| | `quarantined_events` (platform) | provider, raw ref, reason | no business_id by definition |
| Billing | `plans`, `plan_limits` (platform) | owner-defined | — |
| | `subscriptions` | plan_id, status, period | one active per business |
| | `usage_ledger` | kind, quantity, unit, source_ref, entry_kind, period, estimated_cost_minor, idempotency_key | append-only; unique (business_id, idempotency_key) |
| | `usage_budgets` | kind, monthly_limit, thresholds | — |
| Platform | `platform_admins`, `platform_permissions`, `platform_settings`, `platform_alerts`, `platform_incidents`, `provider_health`, `support_tickets` (tenant-owned), `audit_logs` (business_id nullable for platform actions, with scope, and set to null when its business is deleted, ACC-10) | — | audit append-only |
| | `notifications` | member_id, type, title, body, link, urgency, read_at, acknowledged_at | index (business_id, member_id, read_at) |
| Growth (separate schema) | `prospects`, `prospect_activities`, `demos` | never joined to tenant tables | platform permission `growth.manage` |


**Self sign-up (part 1 built, not applied, `sql/zella_self_signup.sql`; §10.21.4):** a new table `signup_applications` (one row per application: `id` primary key, `business_id` unique, `user_id`, `status`, `source`, `risk_flags`, `phone_choice`, the masked reserved number, `decision`, `decision_reason`, `changes_requested`, `submitted_at`, `decided_at`, `decided_by`; one OPEN application per user; the applicant reads their own row without the risk flags, admins with `businesses.view` read all, writes only through functions), a new column `businesses.origin` (`team` or `self_signup`) with the trigger `zella_signup_live_guard_trg`, the setting `signup_calls_consent`, and the live switch `self_signup_live` (off). Everything else reuses the onboarding, consent, identity, number order, test call and refund tables. Part 4 (built, not applied, `sql/zella_signup_checklist.sql`) adds three server only columns to `signup_applications`: `reserved_area_code` (a new number's area code, held, nothing bought), `forward_number_e164` (keep my number: the number to forward from, never granted to the applicant, shown as its last four) and `forward_carrier` (verizon, att, tmobile or other); the notification choices and the test call request live in the draft (`draft.checklist`). Part 5 (built, not applied, `sql/zella_signup_approval.sql`) adds the table `signup_provision_jobs` (one per approved application: `application_id` and `business_id` unique, `status` waiting, running, done or failed, `steps` in order with each state, the AI model or null for the platform default, `approved_by`; server only) and the trigger `zella_signup_refund_settled` on `billing_refunds`; a decision fills `decision` (approved, changes_requested or declined), `decision_reason`, `changes_requested` (`items` and `message`), `decided_at` and `decided_by`.

## 30. Function and endpoint catalogue

**Database functions** (called by the web app unless marked *server* or *link*; the Platform admin row is called by the
platform admin app). Every function authorizes the caller first (membership and role for web-app functions; for
*platform admin* functions the §6.3 platform permission, MFA and an audit record, with no business membership; for
*server* functions the §6.3 check of the verified number,
signature or envelope; for *link* functions the §6.3 signed-token check, one business, one record, one action, no
membership) and returns
stable error codes (§38).

| Area | Functions |
|---|---|
| Workspace | `workspace_get`, `navigation_get`, `today_get`, `notifications_list`, `notification_ack` |
| Customers | `customer_search`, `customer_get`, `customer_upsert`, `customer_merge`, `customer_delete`, `customer_timeline`, `consent_record`, `suppression_set` |
| Leads | `lead_create`, `lead_import`, `lead_assign`, `lead_set_status`, `lead_reopen`; *server*: `lead_ingest` |
| Scheduling | `availability_get`, `appointment_book`, `appointment_reschedule`, `appointment_cancel`, `attendance_set`, `block_time`, `waitlist_add`, `waitlist_offer`; *link*: `waitlist_accept`, `appointment_link_view` |
| Calls and outreach | `calls_list`, `call_get`, `call_set_outcome`, `callback_create`, `callback_assign`, `callback_log_attempt`, `callback_close`, `sequence_start`, `sequence_pause`, `sequence_resume`, `sequence_stop` |
| Inbox | `conversations_list`, `conversation_get`, `message_send`, `conversation_take_over`, `conversation_hand_back`, `draft_approve`, `draft_discard`, `failed_retry` |
| Knowledge | `knowledge_list`, `knowledge_save`, `knowledge_approve`, `knowledge_archive`, `gaps_list`, `gap_resolve` |
| Settings | `settings_get`, `settings_save`, `hours_save`, `service_save`, `resource_save`, `location_save`, `template_save` (validates protected parts), `automation_save`, `transfer_destination_save`, `receptionist_save`, `receptionist_publish` |
| Team | `member_list`, `member_set_role`, `member_remove`, `invitation_create`, `invitation_revoke` |
| Reports | `report_get(metric set, range, location)`, `report_schedule_save` |
| Voice (*server*) | `voice_authenticate`, `assistant_for_call`, `ai_tool` (dispatches the tools), `transfer_destination_for_call`, `call_status_record`, `call_finalise`, `voicemail_record` |
| Engine (*server*) | `event_ingest`, `work_claim(queue, limit)`, `work_prepare`, `work_complete`, `work_fail`, `work_unknown`, `work_reconcile`, `contact_policy_check`, `dispatch_due` |
| Messaging (*server*) | `message_inbound`, `message_status`, `ai_reply_prepare`, `ai_reply_commit` |
| Owner onboarding | `zella_owner_onboarding_list`, `_get`, `_complete_step`, `_section`, `_plan_accept`, `_identity_status`, `_payment_status`, `_finish_later`, `_resume` (active owner of that business; `aal2` from step 3); *platform admin*: `zella_admin_onboarding_overview`, `_progress`, `_change_done`; *server*: `zella_owner_identity_document_add`, `zella_identity_provider_event` |
| Self sign-up (§10.21.5; part 1 built, not applied) | edge (built, not deployed): `signup-check` (`available`, `email_exists` after the bot check, `catalog`); built: `zella_signup_start`, `zella_signup_consent`, `zella_signup_business_save`, `zella_signup_teach_save`, `zella_signup_voice_save`, `zella_signup_plan_choose`, `zella_signup_review_confirm`, `zella_signup_status`; *server*: `zella_signup_email_exists`; built (part 4): `zella_signup_checklist_status`, `zella_signup_number_reserve`, `zella_signup_notifications_save`, `zella_signup_test_call_request`, `zella_signup_submit`, `zella_signup_identity_upload_check`; *server*: `zella_signup_identity_document_add`, `zella_signup_checklist_gate`, `zella_signup_checklist_items`, `zella_signup_checklist_advance`; edge (built, not deployed): `owner-onboarding` `identity_upload_url` and `identity_upload_confirm` with `signup: true`; *platform admin* (built, part 5): `zella_admin_signup_list`, `zella_admin_signup_get`, `zella_admin_signup_decide`; *server* (part 5): `zella_signup_fresh_code`, `zella_signup_mask_email`, `zella_signup_html`, `zella_signup_risk_words`, `zella_signup_refund_state`, `zella_admin_signup_row`, `zella_signup_refund_settled_trg`; *server* (planned): `zella_signup_abandon_sweep`; built (part 3): `zella_signup_checkout_start`, `zella_signup_checkout_status`; *server*: `zella_signup_checkout_continue`, `zella_signup_checkout_quote`; edge (built, not deployed): `billing-api` `signup_checkout_start`, `signup_checkout_return` |
| Platform admin | `admin_me`, `admin_business_list`, `admin_business_get`, `admin_business_create_*` (one per wizard step), `admin_business_set_status`, `admin_number_assign`, `admin_number_release`, `admin_queue_overview`, `admin_dead_letter_retry`, `admin_setting_set`, `admin_audit_list` |

<!-- coderabbit-ai-generated:v1 -->

<!-- coderabbit-ai-generated-section:v1:14fe1477dba480bed27d7f80881579a5008efb6721437be86aed6d7814ce9c76 -->

**Functions callable without sign-in (SEC-6).** Execute is revoked from `public` and granted deliberately. The list below is a source-level inventory of the 26 functions granted to `anon`. Production status must be
verified and documented before presenting this as a production inventory (for example, using
`has_function_privilege('anon', …)`). A new grant to `anon` must be added to this list in the same pull request. Backend check 13 Dec 2026: on production 23 small helper functions (zella_digits, zella_valid_email, the offer and currency helpers, ...) were still executable by `anon` through the default `PUBLIC` grant; `sql/zella_db_small_fixes.sql` (applied 13 Dec 2026) revoked that and granted them to `authenticated` and `service_role` only: all 23 on production, where every one has its own grants. On an isolated build 8 of them are still on Postgres's built-in default (no ACL); the file leaves those alone there, because no command can restore that default and the rollback must be exact. The same file makes `zella_module_on` answer only the server, members and platform admins, gives `calls_view` `security_barrier`, reads `auth.uid()` once per query in six read policies, fixes `zella_business_deletion_freeze_note`'s search_path, and indexes every foreign key (`DB-15`).

<!-- /coderabbit-ai-generated:v1 -->

| Function | Kind | Purpose | Tenant data |
|---|---|---|---|
| `zella_pre_request` | definer | PostgREST pre-request hook: refuses a signed-in user who has two step sign in set up but hasn't entered the code (`MFA_REQUIRED`) | none |
| `zella_mfa_satisfied` | definer | the check `zella_pre_request` and the restrictive row policies use; true for anonymous callers | none (reads only the caller's own factors) |
| `zella_platform_public_info` | definer | the login page's platform name, support contacts, logo, headline and maintenance notice | none (platform settings only) |
| `zella_public_status` | definer | the public status page: component health and incidents an admin marked public, with their public wording | none |
| `zella_unsubscribe_lookup` | definer | the unsubscribe page: given a link token, shows the business's name | the business name, only to the token holder |
| `zella_unsubscribe_email` | definer | records a marketing-email opt-out for the token's customer | writes one consent record; returns the business name |
| `zella_appointment_holds_time`, `zella_b3_like`, `zella_brain_tool_defs`, `zella_capability_catalog`, `zella_channel_supported`, `zella_currency_exponent`, `zella_digits`, `zella_escalation_trigger_keys`, `zella_language_catalog`, `zella_minor_to_amount`, `zella_offer_channel_requires`, `zella_offer_reason_text`, `zella_offer_rule_requires`, `zella_offer_rule_results`, `zella_offer_summary`, `zella_offer_terms`, `zella_offer_type_requires`, `zella_record_due`, `zella_slot_say`, `zella_valid_email` | invoker | pure helpers: fixed catalogues, formatting and validation of their arguments. They run with the caller's own rights, so they reach no table the caller couldn't already (`zella_offer_summary` / `_terms` take an `offers` row the caller must already be able to read) | none |

Known gap: the two unsubscribe functions are protected by a 128-bit random token (guessing is impractical) but have
no database rate limit yet, which SEC-6 asks for. Adding one is a production migration and needs the owner's approval.

**Edge endpoints:**

| Endpoint | Caller | Auth |
|---|---|---|
| `POST /voice` | Vapi (assistant request, tools, transfer, status, final report) | provider signature + timestamp + replay |
| `POST /telephony/events` | Telnyx (call and number events) | signature |
| `POST /sms/inbound`, `POST /sms/status` | Telnyx | signature |
| `POST /email/inbound`, `POST /email/events` | Resend | signature |
| `POST /leads/google`, `POST /leads/meta`, `POST /leads/form/{form_key}` | lead sources | per-business key / signature / form key + bot check |
| `POST /api/v1/leads`, `GET /api/v1/…` | approved integrations (§36) | per-business API key |
| `POST /links/{kind}` | customer pages (reschedule, waitlist, unsubscribe) | signed token |
| `GET /oauth/{provider}/callback` | Google, Microsoft, Shopify | signed state |
| `POST /google-profile`, `GET /google-profile` (D-87, D-90) | the owner's Reviews page (start, finish, choices, link, disconnect); Google's redirect back | the person's session (the database decides, owner only, two-step sign-in, told apart from not allowed); signed state, used once, 5 minutes, with PKCE; the ID token must name Zella Voice's own Google client (`aud`) and Google (`iss`: `accounts.google.com` or `https://accounts.google.com`), or nothing is saved (`wrong_audience`, `wrong_issuer`); the token is saved only for that one sign-in, so one a disconnect replaced is refused; a failed revoke that can't be recorded is tried twice, then logged and answered `recorded: false`; Google's account and location lists are read page by page, up to 10 accounts, 100 locations and 30 list requests, following Google's page tokens as opaque text (sent encoded; only control characters or over 2,048 characters refused) and never one Google already sent for that list, and the answer says `complete: false` when a limit or a refused token left some out |
| `POST /billing/webhook` | payment provider | signature |
| `POST /owner-onboarding` | the owner's onboarding screens (identity document upload) | the owner's session, checked by the database (`zella_owner_identity_upload_check`; for a new link `zella_owner_identity_upload_start`, 10 a day for each owner and business, `SEC-12`, built, not applied); the server key only signs the upload and records the file |
| `POST /identity-webhook` | identity provider (Persona later) | HMAC signature over the raw body + timestamp + one event once; off by default (`IDENTITY_WEBHOOK_ENABLED`, and the database rule) |
| `POST /invites`, `POST /provision` | web app | session + role / platform permission |
| `POST /workers/{queue}` | scheduler wake-up to workers | shared secret + signed envelope |

## 31. Event catalogue

Every event: `id`, `business_id`, `type`, `occurred_at`, `correlation_id`, `idempotency_key`, `payload`.

| Group | Events | Main consumers |
|---|---|---|
| Calls | `call.started`, `call.answered`, `call.finalised` (with classification), `call.transfer_failed`, `call.voicemail_left`, `call.unreconciled` | missed-call flow, usage, timeline, notifications |
| Outreach | `sequence.started`, `attempt.scheduled`, `attempt.finished`, `sequence.paused`, `sequence.stopped`, `sequence.exhausted`, `callback.created`, `callback.overdue`, `callback.closed` | attempts, follow-up messages, staff tasks |
| Leads | `lead.received`, `lead.deduplicated`, `lead.assigned`, `lead.status_changed`, `lead.unreachable` | lead sequence, notifications, reports |
| Messages | `message.queued`, `message.sent`, `message.delivered`, `message.failed`, `message.received`, `consent.changed`, `suppression.added`, `conversation.taken_over`, `conversation.handed_back`, `conversation.escalated` | policy engine, sequences (pause on reply), inbox |
| Appointments | `appointment.booked`, `appointment.rescheduled`, `appointment.cancelled`, `appointment.checked_in`, `appointment.completed`, `appointment.no_show`, `slot.freed`, `waitlist.offer_sent`, `waitlist.offer_accepted`, `waitlist.offer_expired` | confirmations, reminders, waitlist, calendar sync |
| Knowledge | `knowledge.submitted`, `knowledge.approved`, `gap.logged`, `gap.draft_ready` | readiness, notifications |
| Business | `business.created`, `business.activated`, `business.paused`, `business.suspended`, `business.cancelled`, `member.added`, `member.removed`, `member.role_changed`, `setting.changed` | claim-time checks, audit |
| Integrations | `integration.connected`, `integration.disconnected`, `provider.unhealthy`, `provider.recovered`, `event.quarantined` | alerts |
| Billing | `usage.recorded`, `usage.threshold_reached`, `payment.failed`, `payment.recovered` | notices, limits |

## 32. Metric dictionary

All metrics are per business (optionally per location), in business time, for a chosen period.

| Metric | Exact definition |
|---|---|
| Inbound calls | finalised inbound calls, excluding `spam` |
| Answered rate | calls classified `answered_ai_resolved`, `answered_ai_unresolved` or `answered_human` ÷ inbound calls |
| Missed calls | `abandoned_before_answer` + `not_answered` + `failed` (known number) |
| AI resolution rate | `answered_ai_resolved` ÷ calls answered by the AI |
| Missed-call recovery rate | missed-call sequences ending in a qualifying conversation, a reply or a booking ÷ missed-call sequences |
| Time to answer | median seconds from call start to the assistant's first word |
| Leads received | `lead.received` after deduplication |
| Speed to lead | median time from `lead.received` to the first call attempt or first staff contact |
| Contacted | a lead with at least one conversation outcome that counts as contact (D-17); never "answered" alone |
| Contact rate | contacted leads ÷ leads received |
| Lead conversion | leads reaching `booked` or `converted` ÷ leads received |
| Unreachable rate | leads ending `unreachable` ÷ leads received |
| Bookings | appointments created (excluding declined requests), by source: AI call, AI message, staff, link |
| No-show rate | `no_show` ÷ (completed + no_show) |
| Messages sent / delivered / failed | by channel; "delivered" only with provider delivery evidence |
| Callback on-time rate | callbacks first worked before their due time ÷ callbacks due |
| Usage | ledger totals by kind (minutes, messages, AI) and estimated cost |

## 33. Default templates and scripts

Drafts for counsel review. `{{…}}` are placeholders; **[protected]** parts cannot be removed (REQ-MSG-06). Each
is to exist once, not per language: the system is to follow the customer's language (owner, D-251, 7 Dec 2026;
REQ-VOX-12; not built). A text without the exact standard stop line gets it added at send time (D-250; #727, applied 7 Dec 2026).

| Kind | Channel | Default wording |
|---|---|---|
| Booking confirmation | SMS | "{{business_name}}: you're booked for {{service}} on {{date}} at {{time}}. Need to change it? {{link}} **[Reply STOP to opt out]**" |
| Booking confirmation | Email | Subject: "Your booking at {{business_name}}". Body: service, date, time, location, change link, business contact. **[business name and address]** |
| Reminder | SMS | "{{business_name}}: reminder of your {{service}} {{when}} at {{time}}. Change or cancel: {{link}} **[Reply STOP to opt out]**" |
| Reschedule confirmation | SMS | "{{business_name}}: your booking is now {{date}} at {{time}}. **[Reply STOP to opt out]**" |
| Cancellation confirmation | SMS | "{{business_name}}: your booking on {{date}} at {{time}} is cancelled. Call or text us to rebook. **[Reply STOP to opt out]**" |
| Missed-call text | SMS | "Hi, this is {{business_name}}. Sorry we missed your call. We can help you shortly. How can we assist? **[Reply STOP to opt out]**" |
| After a missed callback attempt | SMS | "{{business_name}}: we tried to call you back. What time suits you? You can also reply here. **[Reply STOP to opt out]**" |
| Lead follow-up after call 1 | SMS / Email | "Hi {{first_name}}, this is {{business_name}} about your enquiry. We just tried to call. When is a good time to reach you? **[Reply STOP to opt out]**" |
| Lead final follow-up | SMS / Email | "Hi {{first_name}}, {{business_name}} here. We couldn't reach you. Call or text us at {{business_number}} whenever you're ready. **[Reply STOP to opt out]**" |
| Waitlist offer | SMS | "{{business_name}}: a {{service}} slot opened {{date}} at {{time}}. Take it here: {{link}} (held until {{expires}}). **[Reply STOP to opt out]**" |
| Outbound call opening | Voice | "Hi, this is the assistant for {{business_name}}. I'm calling about {{reason}}. Is now a good time?" **[identifies the business and that it is an assistant]** |
| Outbound voicemail | Voice | "Hi, this is the assistant for {{business_name}} returning your {{call/enquiry}}. Please call or text us at {{business_number}}. Thank you." (no personal or sensitive details) |
| Inbound greeting | Voice | "Thanks for calling {{business_name}}. How can I help?" |
| Voicemail prompt | Voice | "Please leave your message after the tone. It will be recorded and passed to the team." **[recording notice]** |
| Opt-out confirmation | SMS | "{{business_name}}: you're unsubscribed and won't receive more texts. Reply START to resubscribe." **[protected]** |
| HELP reply | SMS | "{{business_name}}: for help call {{business_number}}. Reply STOP to opt out." **[protected]** |

## 34. Consent capture (proposed, for counsel review)

| Where | Proposed wording | Evidence stored |
|---|---|---|
| Website and lead forms | Unticked checkbox: "I agree that {{business_name}} may contact me by phone call, including calls using an automated or AI voice, and by text message at the number I provided, about my enquiry. Consent is not a condition of purchase. Message and data rates may apply. Reply STOP to opt out." | form version, exact text shown, time, IP, checkbox state |
| Google and Meta lead forms | the same text configured as the form's custom disclosure; leads without it are **not** auto-called | form ID and disclosure version from the source |
| Inbound call | caller asks to be called or texted back, or the assistant asks "May we call or text you back at this number?" | call ID, time, the caller's answer |
| Missed call | the caller called the business; a single missed-call text and callback respond to that call [counsel to confirm] | call ID |
| Manually added or imported leads | staff must select the consent basis and source; none selected → no automated calls or texts | member, time, basis |
| Marketing | separate, explicit opt-in per channel | as above |

Opt-outs are honoured at once and never need a reason. Consent is per business.

## 35. Data import

| ID | Requirement |
|---|---|
| REQ-IMP-01 | Owners and admins can import customers and future appointments from CSV, with column mapping and a preview. |
| REQ-IMP-02 | Rows are validated, normalised and deduplicated against existing customers; the result lists created, updated, skipped and failed rows with reasons. |
| REQ-IMP-03 | The importer must state a consent basis per channel for the file. Without it, imported people are stored but excluded from automated calls and texts. |
| REQ-IMP-04 | Imports never trigger welcome messages, lead sequences or reminders for past dates. Future appointments get reminders by the normal schedule. |
| REQ-IMP-05 | Imports run as work items, are idempotent per file hash, can be undone within 7 days, and are audited. |

## 36. Public API and outgoing webhooks

**Not planned (owner, 16 Nov 2026):** Zella Voice will not offer a public API, API keys or outgoing webhooks to businesses. Businesses use the Zella Voice CRM and the connections Zella Voice builds (calendar, store, Meta leads, texts, email). The requirements below are kept for reference only and are not to be built unless the owner reverses this.

| ID | Requirement |
|---|---|
| REQ-API-01 | Per-business API keys (hashed at rest, shown once, revocable, scoped: leads write, appointments read, customers read). |
| REQ-API-02 | Versioned REST endpoints under `/api/v1`: create a lead (with consent evidence), read appointments, read customers. Rate-limited per key. Idempotency-Key header honoured. |
| REQ-API-03 | Outgoing webhooks per business: chosen events (§31) are delivered to the business's URL, signed, retried with back-off, with a delivery log. |
| REQ-API-04 | An API key can never reach another business; every request is bound to the key's business. |

## 37. Runbooks

| Alert | First action | Then |
|---|---|---|
| Calls not being answered | confirm on the status page and with a test call; switch affected businesses to the standby assistant | check voice provider status, endpoint errors, database health; tell affected businesses; review |
| Voice endpoint slow or failing | check latency by step | database load, recent deploys; roll back the last deploy if it correlates |
| Queue stuck / dead letters rising | open Automation queues; read the oldest item's error | fix the cause or dead-letter the item; never bulk-retry without reading |
| Wrong or duplicate messages sent | **turn the channel's live switch off** | find the scope from the ledger; tell affected businesses; fix; switch on for one business first |
| Provider down (SMS, email, voice) | confirm with the provider's status | leave queues holding work; switch off if errors cause retries; resume and watch the backlog |
| Carrier flags a number as spam / high rejection rate | pause outbound for that business | check complaint and opt-out rates; registration status; contact the carrier |
| Suspected cross-business data exposure | **Sev1**: restrict the affected feature; preserve logs | scope with audit logs; inform the owner; follow the breach procedure |
| Unmapped provider events quarantined | read the event | fix the mapping or reject; never assign by guesswork |
| Integration disconnected for a business | confirm token state | owner is prompted to reconnect; bookings continue from the Zella Voice calendar |
| Backup restore needed | owner approval | restore to a new instance; mark work items as restored so nothing is re-sent; verify; switch over |
| AI budget or spend spike | check the usage ledger by business and feature | pause the optional feature for that business; look for loops |

## 38. Error and status catalogue

Functions return a stable code; the app shows the wording. Unknown codes show: "That didn't work (code X). Try
again, or contact Zella Voice support if it keeps happening."

| Code | Meaning | Wording shown |
|---|---|---|
| `not_signed_in` | no session | "Please sign in again." |
| `not_allowed` | role or membership does not permit it | "You don't have permission to do that in this workspace." |
| `not_found` | missing, or belongs to another business | "We couldn't find that." |
| `business_inactive` | paused, suspended or cancelled | "This workspace is paused. Contact the owner or Zella Voice support." |
| `capability_off` | the business does not offer this | "This isn't switched on for your business." |
| `plan_limit` | plan limit reached | "You've reached your plan's limit for {{thing}}." |
| `validation_failed` | bad input (field list) | per field |
| `slot_taken` | resource already reserved | "That time was just taken. Here are the nearest free times." |
| `outside_hours` | outside opening or contact hours | "That's outside opening hours." / scheduled for the next window |
| `no_consent` | no consent for this channel and purpose | "We don't have permission to {{call/text/email}} this person." |
| `suppressed` | opted out or invalid address | "This person has opted out of {{channel}}." |
| `duplicate` | same idempotency key or duplicate record | shows the existing item |
| `template_invalid` | missing protected content or unfilled placeholder | "This template is missing required wording: {{part}}." |
| `conflict` | changed by someone else meanwhile | "This was changed a moment ago. Reload to see the latest." |
| `rate_limited` | too many requests | "Too many attempts. Wait a minute and try again." |
| `provider_unavailable` | provider did not respond | "We couldn't reach the {{channel}} service. It's queued and will retry." |
| `unknown_outcome` | result lost, being reconciled | "We're confirming whether this went through." |
| `link_expired`, `link_invalid` | customer link problems | "This link has expired. Contact {{business_name}} for a new one." |

Status labels are those of §9.5 and §13.8, defined once and reused everywhere.

## 39. Legal documents and sub-processors

Required before launch (written and approved by the owner with counsel; not part of the product build):
- Terms of service; privacy policy; acceptable-use policy (no unlawful calling or texting);
- data-processing terms for businesses; a business associate agreement if any healthcare business is onboarded;
- messaging terms and opt-in disclosures required for carrier registration;
- a public sub-processor list, kept current:

| Sub-processor | Purpose | Data it receives |
|---|---|---|
| Supabase | database, auth, storage, functions | all platform data |
| Vapi | voice conversations | call audio, caller number, the business context needed for the call |
| Telnyx | phone numbers, calls, SMS | phone numbers, call routing data, message content |
| Resend | email | email addresses, email content |
| Anthropic | AI model for voice, messaging and drafts | conversation content needed for the task; never used for training |
| Google, Microsoft | calendar sync (when a business connects it) | appointment times and titles |
| Vapi's speech providers (Cartesia for voices only since D-335, and Deepgram, as set in settings) | voice and transcription | call audio and text needed for the call |
| Google (Ads lead forms, Business Profile) | lead intake; review replies (when connected) | lead details; review text and owner-approved replies. **Business Profile ownership (owner, 4 Dec 2026, #212):** the business owner proves ownership by signing in to Google (Google Business Profile authorization); only a verified profile can be linked and used for review replies. Google is already approved for sign-in; the Business Profile API scope is **approved by the owner (4 Dec 2026, `PRV-8`, `VEN-6`)**: read the connected business's profile and reviews, and post replies the owner approves, only for businesses that connect. **Permission requested (owner, 4 Dec 2026, D-90):** Google offers only the broader "manage your Business Profile" permission for these APIs, and requesting it is accepted; Zella Voice's code only reads the connected profile and its reviews and posts replies the owner approved, and refuses any other Google call (plan `docs/archive/plans/2026-12-04-google-profile-sign-in.md`) |
| Meta (lead ads; WhatsApp, Instagram and Messenger are left out of launch, D-39) | lead intake; messaging | lead details; message content and handles |
| Shopify (when a business connects it) | order lookup | order number and customer contact used for the lookup |
| Push services (D-40; chosen by each staff member's browser, e.g. Apple, Google, Mozilla) | owner alerts | the push subscription and message metadata (timing, size); the payload is encrypted and holds only a title and a link, no personal data |
| Monitoring provider (D-31) | uptime, logs, paging | request metadata only, no personal data |
| n8n Cloud | workflow workers | work envelopes and message content in transit |
| Cloudflare | web hosting | web traffic |
| Stripe (payments, D-34) | billing | business billing details and payment details (card entered on Stripe's own pages), payment status; Zella Voice never receives or stores card data |
| CodeAnt AI (D-122; approved by the owner, 5 Dec 2026) | automated code review of pull requests (an engineering tool, not part of the product) | the repository's code and pull request text; never customer data or secrets (`NN-2`); training on our code must be off (`PRV-10`, `docs/admin/CODEANT_ASSESSMENT.md`) |
| Apple and Google sign-in (D-60; approved as sub-processors by the owner, 4 Dec 2026, `PRV-8`) | sign in to the app and the web CRM | the person's name, email address and the provider's account id; never passwords |

## 40. Owner mobile experience and staff calling

| ID | Decision (principal architect) |
|---|---|
| REQ-MOB-01 | **The Zella Voice app (owner, 4 Dec 2026; replaces "a native app is not part of the first version").** Business owners and their team download the **Zella Voice app from the App Store and Google Play**. The app covers sign in, self sign-up and setup (REQ-LC-03), and daily work: Today, calls handled with summaries and recordings where allowed, missed calls to call back, customers and their history, calendar and check-ins, notifications, and settings (automations, plan and billing, security, integrations, help, legal). It uses the **same backend** as the web CRM: the same database functions, edge functions and row security; the app decides nothing (`NN-6`, `ARC-2`) and holds only the public key (`SEC-2`). Urgent items arrive as **push notifications** through Apple and Google push (REQ-MOB-17); SMS and email stay the fallback. The web CRM stays, and installing it to the home screen still works. Screens are designed with the UXKIN plugin, using the owner's Stitch file as the reference for layout and flow; the look is decided later (D-58). Its build approach and the trade-off required by `ARC-10` are D-59. |
| REQ-MOB-01a | **Who uses the app and who uses the web CRM (owner, 4 Dec 2026; closes D-77):** the app is for every business. The **web CRM dashboard is available to Nova, Apex and Custom businesses**, which can also use the app (Nova added by the owner on 10 Dec 2026, D-278). **Core businesses are app only and cannot access the web CRM:** this is enforced by the server and the database, not just hidden in the UI (`UX-3`, `NN-6`). A team-created owner's invite link opens the app on a phone (asking to download it first); on a computer it finishes setup on the web, then a Nova, Apex or Custom business lands on the web dashboard and a Core business is pointed to the app (REQ-LC-03). **Status (D-307, owner 15 Dec 2026; built, not applied):** Decided by the server, refused by the web client, not yet enforced on the server; full enforcement comes with the app (option 2). The capability is `zella_web_crm(business)` (`sql/zella_web_crm_gate.sql`; a member of the business or an admin with `businesses.view`; read only): a saved plan, read as `zella_plan_limits_closed` reads it (`zella_billing_plan_current`), with its tier from the version in force now (`zella_billing_plan_at(business, now())`): Nova, Apex or Custom true; Core false with the stable code `WEB_CRM_NOT_IN_PLAN`; any other or unreadable tier false (`SEC-9`); no saved plan true (`BIL-8`, as `zella_plan_limits_closed`: no saved plan means no plan based limit); a Zella Voice admin true. The web CRM asks it before a workspace opens and shows the app words for a no (until the app is published: "The Zella Voice app is coming soon. We'll email you as soon as it's ready.", owner 15 Dec 2026); setup sends a Core owner to the app words instead of `/app` (REQ-LC-03). **Why not on the server yet:** the web CRM and the app reach the same tables, functions and row security with the same sign in token (REQ-MOB-01), and no claim tells them apart (a client supplied header would be spoofable), so the database can't refuse the web CRM while the app keeps working. **Confirmed by the owner on 20 Dec 2026 (D-316, "Block when app ships"): option 2, with the app's first pull request:** the app proves it is the genuine app (Apple App Attest, Google Play Integrity) to an edge function that marks that session; a restrictive policy on the business tables and member functions then requires `zella_web_crm` or an attested app session or a platform admin. **D-78 (decided 16 Dec 2026, D-315 point 4):** on a downgrade to Core the web CRM closes at the next page load once the Core version takes effect (the period end); an open session is not cut off mid-use. What the business is told before then is still open; the business's data stays. |
| REQ-MOB-02 | The phone layout puts what the business does first, through a bottom bar (REQ-MOB-04); every urgent notification opens the exact item. Updated by the owner's phone navigation decisions of 25 Nov 2026 (§23.1d). |
| REQ-MOB-03 | Phone navigation applies under 768 wide in both apps (`web/src/navigation/phoneTabs.js` `PHONE_QUERY`). Tablets and desktops keep their sidebar or icon rail; nothing they show changes. |
| REQ-MOB-04 | **Bottom bar:** five tabs. CRM: Today, a work tab, a focus tab, Inbox, More. The work tab is the first that applies of Dispatch (dispatch on), Calendar (scheduling on), the first Orders record type (orders on), Leads; the focus tab of Tables (tables on), Check ins (clinic, dental or vet with check ins on), Leads (dispatch on), the industry's customers. A page the person's role can't open is skipped. Admin: Overview, Businesses, Support, Operations; a page the role can't open gives its place to Verification, then Audit logs. The rule is pure code with unit tests (`phoneTabs.js`, `web/tests/phoneNav.test.mjs`); it reads `buildNavigation()`'s output, so a tab never shows a page the menu hides. Counts: Inbox (callers waiting for a person), More (spam to review), Support (open tickets), Operations (open alerts), capped at 99+ and part of each tab's name. |
| REQ-MOB-05 | **Side panel:** More opens every page in the desktop sidebar's groups, plus the business switcher or platform card, the receptionist card or platform status, and the account menu. It is a dialog called Menu: focus moves in and stays in, the page behind is inert, and Escape, the backdrop, a swipe to the left or choosing a page close it, with focus back on More. The header menu button is gone on phones. |
| REQ-MOB-06 | **Bottom sheets:** the shared dialog (`Modal`), the booking panel and the admin's pop-ups (`Popup`, REQ-ADM-22: panels full screen, dialogs as bottom sheets, each with its own drag strip) show as bottom sheets on phones: half height with a handle (drag up for full, down to close), Escape, a tap outside, focus kept inside. Short sheets (quick actions, the switcher, questions with buttons) take only the height they need. |
| REQ-MOB-07 | **Thumb zone:** one main action per page pinned above the bar (New booking on Today and Calendar, Seat a walk in on Tables, New task, Add lead, Create business on admin Overview and Businesses); on Today a round button opens Quick actions. No floating round button and no plus tab. |
| REQ-MOB-08 | **Live strip:** above the bar while something is happening now, from data the app already reads: callers waiting for a person (with the one waiting longest) in the CRM, open platform incidents in the admin. Live call status and unread counts are later work (§23.1d). **Readings that can fail:** every phone count and list (admin open tickets, open alerts and incidents; the CRM's waiting callers, overdue tasks and spam to review) keeps whether its last read worked (`web/src/navigation/phoneHelpers.js` `signalReduce`, `web/src/crm/needsNowSignals.js`). Loading shows nothing; a failed first read shows "!" and "count not available" (the strip: "Incidents couldn't be checked"), never 0 or calm; a later failure keeps the last value marked "may be out of date". Only a real count of zero or more is a successful read. The admin readings need businesses.view (tickets also support.manage) and nothing earlier is shown once a permission is lost. |
| REQ-MOB-09 | **Quick changes with Undo:** marking a task done and assigning or resolving a support ticket show at once with Undo, and are only sent once the Undo window (5 seconds) has passed, so Undo never needs a reverse call; a failed save puts the change back with a message. Anything without that safe path (money, cancelling a booking, sending a message, marking a callback called, which needs an outcome) keeps its confirm flow. Swipe rows (Tasks, Callbacks, admin Support) always have a visible button for each swipe action. Marking a task done or dismissing it, and assigning or resolving a ticket, are such changes. Several can wait at once; the toast's Undo calls off every one still in its window. The waiting changes are kept by the app, not the page (`pendingStoreFor` in `web/src/navigation/PhoneNav.jsx`, one store per app for the life of the browser tab): leaving the page or switching business neither sends them early nor breaks their Undo, and each is sent by its own timer. A page put into the back/forward cache (pagehide with persisted) sends nothing early: when it comes back (pageshow with persisted) the waiting changes carry on to their original Undo deadlines, never a fresh window, and one already past its deadline is sent then. A real departure (pagehide, not persisted) sends what is waiting at once as `fetch` requests with `keepalive: true` to the same endpoint and headers the client uses (the signed in person's current token; a change that can't go that way makes the browser ask before closing), on a best effort basis because the browser decides whether they finish. Signing out sends what is waiting first and waits for any send already in flight, so nothing chosen is lost. After a send the row keeps its new look until the page has read its list again successfully. A change made in a ticket's panel calls off a quick change still waiting for that ticket. `ticket_update` has no version or updated at check, so the page sends a ticket's writes one at a time in the order they were chosen (`createKeyedQueue` in `web/src/navigation/phoneHelpers.js`): a slow panel save can never land after, and overwrite, a later quick Resolve or Assign. The toast with Undo sits above every dialog and sheet and is in each one's Tab order (`data-dialog-companion`, `trapTab` in `web/src/useDialogFocus.js`), and it stays shown, with the same deadline, when the screen is widened past 768 while an Undo is waiting. |
| REQ-MOB-10 | **Speed and fit:** tapping the open tab scrolls to the top; each tab keeps its scroll position, search and filters (its page stays in the page, hidden); pull to refresh on Today, Calendar, Inbox, Tasks, Leads, Businesses and Support; grey placeholder shapes while a page loads; messages after an action appear above the bar; the bar hides while the on screen keyboard is open (`visualViewport`); pages keep room at the bottom; safe area insets (`viewport-fit=cover`); every target at least 44 by 44. |
| REQ-MOB-11 | **Look and motion:** one curve (`cubic-bezier(0.22, 1, 0.36, 1)`): panel 280 ms, sheets 300 ms, backdrop 200 ms; none with reduced motion. In the Zella Voice look (the one look since D-283; the Glass variant was removed). Styles live in `web/src/styles/phone-nav.css`, loaded last and scoped to `html.pn-phone`, which is only set under 768 wide. |
| REQ-MOB-13 | **What the app never shows** (rules that the Stitch reference breaks and the app must not): the brand is always "Zella Voice" (`NN-12`); no compliance claims such as HIPAA, SOC 2 or CCPA (`BIZ-6`, `BRD-5`); no AI medical, dental, insurance or payment decisions such as "verified insurance", pain scores or "pre-authorized" amounts (`AI-4`, `PRV-3`); card details only as brand and last 4 (`NN-9`); plan names and prices only from the price list; no internal names such as Supabase; no AI model name (owner, 5 Dec 2026, D-96): it is shown only to Zella Voice platform admins, never in the app, the web CRM, or anything a caller or customer hears or receives, exports included (`AI-19`; the business export still carries `call_insights.model`, a known gap). |
| REQ-MOB-14 | **Store release:** every app release is reviewed and tested like a web release (`QA-4`), and is submitted to the stores only with the owner's approval (`NN-3`, `NN-4`). The app talks to production only in a release build the owner approved; test builds use a test project. |
| REQ-MOB-15 | **The admin controls app businesses (owner, 4 Dec 2026).** A business that signed up itself, or uses the app, is controlled from the platform admin exactly like a team-created one: Businesses, Verification, plans and Custom approvals, live switches, numbers, suspend, pause and cancel, support and the audit log. The admin adds: **(a)** how each business started (`created_by_team` or `self_signup`, and `app` or `web`), shown as a label on the business and as a **New sign-ups** list on Businesses; **(b)** **block a sign-up**: an admin with `businesses.manage` stops a suspicious self sign-up before go live, with a reason, audited; the business can't continue, and nothing it started reaches the real world; **(c)** **devices**: the admin sees which devices a business's members are signed in on (device name, app or web, last active, never location beyond the country) and can sign one out, audited, as members can for themselves (`SEC-17`, `SEC-18`); **(d)** **app versions**: the backend records each request's app version; the admin sees which versions are in use and can set the lowest version allowed, after which older apps show "Please update Zella Voice" and do nothing else (`BE-8`). Every one of these is a database function with a permission check and an audit record (`NN-6`, `TEN-6`, `DB-13`). |
| REQ-MOB-16 | **Store launch scope (owner, 4 Dec 2026):** the app is published in the **United States only** (`BIZ-8`): availability is set to the United States in App Store Connect and Google Play Console, and other countries are added only after their calling and messaging rules are reviewed. The publisher is proposed as the Zella Voice LLC (organization accounts; US tax form W-9); the accounts and the publisher name stay open (D-61). Before the first release: the stores' privacy answers match the sub-processor list (§39, `PRV-8`) and link the privacy policy approved by counsel; a person can **delete their account inside the app** (Apple requires it), which follows the data deletion rules (`PRV-5`) and never deletes a business another owner still runs; the encryption question is answered for standard HTTPS only. |
| REQ-MOB-17 | **App push** (numbered 17 because REQ-MOB-12 is the "Needs you now" bell of 25 Nov 2026): a push carries only a title and a link to the item, never personal data (`UX-24`); Apple and Google push are sub-processors that see timing and size (`PRV-8`, §39). Every urgent push opens the exact item in the app. |
| REQ-MOB-18 | **Phone design with UXKIN (owner, 4 Dec 2026, D-82):** every phone (small screen, 360 px) design decision, in the app and in the web app's phone layout, is made by first looking at real app references in the UXKIN tools (`find_ui_references` for screens, `get_journey` for flows). The pull request names the references used. References are studied as patterns only, never copied: no other product's branding, icons or copy (`NN-12`). This adds to `UX-21` and `UX-24`; it does not replace the design tokens (`UX-13`, `docs/DESIGN_SYSTEM.md`) or any rule in the rulebook. |
| REQ-CALL-01 | **Staff calling, first version:** staff tap the customer's number to call from their own phone, then log the result in one tap (reached, no answer, voicemail, wrong number) with a note. The attempt is recorded on the timeline. |
| REQ-CALL-02 | **Staff calling, later:** click-to-call that rings the staff member and connects the customer through the business's Zella Voice number, so the customer sees the business number and the call is logged automatically. |
| REQ-CALL-03 | Calls transferred by the assistant go to the business's transfer destinations (REQ-VOX-06), set when the business is created. |
