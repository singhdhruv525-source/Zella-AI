# Zella Voice admin: control map (step 0)

**Question:** can the Zella Voice owner run the whole business from the admin dashboard, today and when they want to
change something later?

**Method:**
- **Code checked:** `main` at `73529550` (30 Nov 2026).
- **What the admin can do today:** the menu (`web/src/navigation/adminSections.js`), the 139 actions of the admin
  endpoint grouped by permission, and about 90 database functions the admin pages call directly.
- **What it must be able to do:** the owner's decision rights (rulebook Part 3) and every rule that names an owner
  control.
- **Not done yet:** no screen has been opened. The per-screen reviews come next, on the test copy, with screens
  rendered.

## The ten menu sections today

| Section | Pages |
|---|---|
| Overview | Overview |
| Businesses | Businesses, Verification |
| Industries | Industry configuration, Modules & features |
| Plans & offers | Plans & subscriptions, Offers & promotions |
| AI & phone | AI receptionists, Voice & numbers |
| Messaging | Messaging |
| Operations | Platform operations, Automations, Integrations |
| Support | Support |
| Security | Security & abuse, Users & access, Audit logs |
| Settings | Settings |

## Control map

✅ means the owner can do it from the dashboard. ⚠️ means it's partly there. ❌ means it's missing: today it takes SQL
or a code change.

### 1. Businesses
- ✅ Create a business (setup wizard), verify documents, see the go-live checklist, save setup steps.
- ✅ Suspend, cancel, undo a cancellation, reactivate, delete a draft.
- ✅ Purge, export (approve and download), reveal contacts, request documents, set business size and records.
- ✅ Staff notes. Built in #156; its database part is **not applied in production yet**.
- ❌ **Transfer ownership** of a business (`SEC-18`).
- ❌ **Act as a business user** for support (`SUP-2`: off by default, time-limited, visible to the business,
  audited). Build only if the owner wants it.

### 2. Industries and modules
- ✅ Create and edit industries, turn them on and off, mark them sensitive, set records and automation defaults.
- ✅ Module overview and usage.

### 3. Plans, offers and billing
- ✅ Plans and entitlements, offers (rules, audiences, claims, reports), grant packs, decide refunds, voice pricing.
- ✅ Lists of subscriptions and payments.
- ⚠️ Grace days after a failed payment are editable. Suspension days are a setting too.
- ❌ **Payments live switch.** A database function exists (`zella_payments_switch`), but no screen.
- ⚠️ **Usage enforcement** (messages on, calls off) is shown, but can't be changed.

### 4. AI receptionist and phone
- ✅ AI receptionists, voice settings, evaluation runs, routing, job intent.
- ✅ Number search, order, assign, release and status.
- ❌ **AI model and voice provider defaults** (`AI-19`, Part 3 "Providers, AI models, voices"). They exist in the
  database (`zella_model_defaults`), with no screen.
- ❌ **AI cost caps** per business and platform-wide, with an 80% alert (`CST-2`).

### 5. Messaging
- ✅ Overview, templates (create, edit, retire), compliance, message detail and retry, alerts.
- ❌ **Live switches** for texts, email and calls: shown as Live or Off, but no screen can change them (`ARC-8`,
  `NN-3`).
- ❌ **Platform contact ceiling** (`COM-4`). It doesn't exist yet: there's a marketing-only limit in Offers.
- ❌ **Contact-hours windows** (`COM-3`). They're hard-coded in SQL, and two copies disagree.

### 6. Operations
- ✅ Platform health, scheduler health, automations (pause and resume, runs, retry), dead letters, n8n status,
  dispatch responses, integrations.
- ✅ Incidents and the public status page (open, update, resolve, publish), alert rules, on-call, the live notice.
- ❌ **Scheduled jobs on and off.** Every `zella_jobs_*` group and the dispatcher are off in production, with no screen.
- ❌ **Kill switch per feature, and "one business first"** (`INC-1`, Part 3 "one switch at a time, one business
  first").

### 7. Support
- ✅ Tickets (create, update, reply), alerts.

### 8. Security and access
- ✅ Admins (invite, update, end sessions), roles and permissions, MFA status, audit log and export, refusals, spam
  rules.
- ❌ **Quarterly access review** of Zella Voice staff accounts (`SEC-17`).

### 9. Privacy and retention
- ✅ Retention policy and switches, retention runs (preview, approve, run), legal holds, recording policy, business
  purge.
- ❌ **Sub-processor register:** what each provider receives (`PRV-8`, §39).

### 10. Platform settings
- ✅ Platform profile, maintenance mode, legal documents (edit and publish).
- ⚠️ Only 8 operational settings are editable:
  - `email_from_address`
  - `sms_from_number`
  - `response_time_minutes`
  - `task_overdue_grace_minutes`
  - `task_escalate_hours`
  - `team_summary_hour`
  - `missed_call_max_seconds`
  - `knowledge_repeat_threshold`

## Gaps that need the owner's decision before anything is built

| # | Control | Rules | Why it matters |
|---|---|---|---|
| G1 | **Go-live control center:** every live switch (texts, email, calls, payments, AI features, scheduled jobs), owner only, one business first, second confirmation, audit, and what each switch would do (dry-run counts) | `NN-3`, `ARC-8`, `INC-1`, Part 3 | Today the owner can only turn the business on or off with SQL. This is the most important control. |
| G2 | **Contact policy:** platform contact ceiling and contact-hours windows | `COM-3`, `COM-4`, `P4` | Protects customers from being over-contacted. It needs database work first: untangle Fix 3. |
| G3 | **AI models, voices and cost caps** | `AI-19`, `CST-2`, `CST-3` | Choose providers and cap spending without a code change. |
| G4 | **Ownership transfer** | `SEC-18` | A business owner leaves or sells. |
| G5 | **Quarterly access review** of admin accounts | `SEC-17` | Required for staff accounts. |
| G6 | **Sub-processor register** | `PRV-8` | Needed for privacy answers and legal review. |
| G7 | **Act as a business user** (support) | `SUP-2` | Optional, and off by default. |

**Owner decision, 30 Nov 2026:** build G1 to G7, and add:

| # | Control | Rules | Notes |
|---|---|---|---|
| G8 | **Extra phone numbers for a business, charged extra.** The admin orders and assigns an additional number. The owner sets its monthly price as an add-on. It is billed through the payment provider once payments are live. | `BIL-1`, `BIL-8`, `COM-11` | Number ordering exists today (search, order, assign). Missing: the add-on price and billing it. Prices are set only by the owner. |
| G9 | **Data protection, visible and enforced:** sensitive data masked by default and revealed only with a reason, with an audit record; extra field-level encryption (keys in the database vault) for the most sensitive fields; a privacy summary per business (who can see what, which providers receive what) | `NN-1`, `PRV-2`, `PRV-3`, `TEN-6`, `SEC-1` | **Not end-to-end encryption.** The AI receptionist and the servers must read calls, messages and bookings to do their job, so "end-to-end encrypted" would be a false claim (`BIZ-5`, `BRD-5`). Already true: TLS in transit, encryption at rest, isolation between businesses enforced by the database. |

## How the owner runs Zella Voice from the dashboard (operating model)

The dashboard is built so these routines need no SQL and no code:

- **Every day:**
  - **Overview:** what needs the owner now (calls not answered, failed messages, dead letters, open incidents,
    verifications waiting, refunds to decide).
  - **Support:** tickets due today.
- **Every week:**
  - **Businesses:** new and at-risk businesses, usage against plan.
  - **Messaging and AI:** delivery and answer quality, knowledge gaps.
  - **Operations:** scheduler and provider health.
  - **Plans:** offers performance.
- **Every month:**
  - **Billing:** revenue, refunds, failed payments.
  - **Cost:** cost per answered call against price (`CST-3`).
  - **Plans:** plan and price changes (owner only).
- **Every quarter:**
  - **Security:** access review (G5).
  - **Privacy:** sub-processor register (G6), retention runs.
- **When something changes:**
  - **Go-live control center (G1):** a new switch on for one business first, then everyone, or the kill switch in an
    incident.
  - **Businesses:** ownership transfer (G4), extra number (G8), suspension or cancellation.

## How each screen will be updated

For each step:
1. Render it on the test copy (desktop, tablet and phone, every state).
2. Review it with Dashboard Design.
3. The owner picks the fixes.
4. Build in the existing Zella Voice theme and tokens (`UX-13`, `UX-15`). Any rule moves into the database
   (`NN-6`).
5. Run tests and browser checks.
6. Open one pull request per screen.

Nothing goes live without the owner's approval.

Suggested order:
1. Overview
2. Businesses
3. G1 (go-live control center)
4. Messaging
5. AI & phone
6. Plans & offers
7. Operations
8. Security
9. Support
10. Industries
11. Settings
