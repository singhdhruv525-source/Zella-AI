# Group B gaps: Industries, AI and phone, Messaging (owner controls review, 2 Dec 2026)

**Who is writing:** the owner-controls reviewer, acting as the Zella Voice owner who runs 1,000+ businesses from the
platform admin. Read only: I changed no repo and touched no production.

**What I checked**
- Code:
  - `/home/user/wtvd` at `3f7edc2b` (base);
  - `/home/user/wt-ind` at `3462e202` (Industries: `web/src/IndustryConfiguration.jsx`, `web/src/admin/IndustryVersions.jsx`,
    `web/src/admin/industries.js`, `docs/admin/INDUSTRIES_BACKEND.md`);
  - `/home/user/wt-tz` at `ad89cf44` (`docs/admin/TIMEZONE_AUDIT.md`, `RULE_PROPOSALS.md`).
- Rules and decisions: the rulebook (Parts 11 and 12), `docs/ARCHITECTURE.md`, `docs/admin/OWNER_DECISIONS.md` and `TEAM.md`.
- Earlier audits: **OFC** = `agents/owner-feature-control.md` and **IOC** = `agents/industries-owner-controls.md`.
  I build on them and don't repeat them.
- Browser [B]: I started the local stand-in (`stack/up.sh /home/user/wt-ind stack/app-ind`, isolated `zella_ui`,
  fake data). The script `agents/gapsB/look.cjs` opened 13 pages and every Industries and AI receptionists tab. It
  clicked only tabs and rows, never Save. Its output is `agents/gapsB/look.txt` (2,952 lines, 0 page errors), with
  screenshots in `agents/gapsB/*.png`.
- Note on the stand-in: its database doesn't have the new industry functions, so the Industries page ran in the older
  mode ("Launch state: Not tracked yet"). I checked the versions UI from code only [C].

**Short paths:** `VN` = `web/src/admin/VoiceNumbersPage.jsx`, `PO` = `web/src/admin/ProviderOrders.jsx`, `MP` =
`web/src/admin/MessagingPage.jsx`, `IC` = `wt-ind/web/src/IndustryConfiguration.jsx`, `IV` =
`wt-ind/web/src/admin/IndustryVersions.jsx`, `IB` = `wt-ind/docs/admin/INDUSTRIES_BACKEND.md`, `AP` =
`web/src/settings/AdminPanels.jsx`.

**Tags:** Pri = Must / Should / Later. Size = S / M / L. **Owner?** = whether it needs the owner's approval: production,
money, legal, a live switch or the real world (`NN-3`, `NN-4`). **Where** = BE (database or edge), FE (screens) or Both.

---

## 1. Industries (`/industries`)

### 1.1 What works (done since IOC, marked against IOC's M-numbers)

- **List at scale** [C][B]:
  - paged server list `industry_page` with launch-state chips, search (80 characters) and page sizes 25, 50 and 100;
  - each row shows businesses, live businesses, businesses on each version, updates waiting, and who last changed it
    and when.
- **Versions** (IOC M1, done in part) [C]:
  - one draft per industry, saved with a revision number; a save on top of someone else's change is refused as
    `STALE`;
  - a "What changes" diff per section, with the number of businesses that would lose a module;
  - Publish needs a note and a recorded passing evaluation (`EVAL_REQUIRED` / `EVAL_FAILED`); publishing changes no
    business;
  - accept, undo (30 days), apply to all (safety lines only) and the 90-day update job are built in the backend
    (`IB`, I1 to I4). The job is created switched off.
- **Stable industry key** (IOC M2): the `key` field is in the `industry_page` answer [C].
- **Launch state and regulated flag** (M3 and M4, done in part): owner only, with a reason and the values the editor
  expected (`IV:41-95`). Pilot shows grey (I5).
- **Safety lines editor** (M5): owner only; saves into the draft; a regulated industry needs `legalReviewConfirmed`;
  the page shows "in force", "what the receptionist reads today" and "in the draft" side by side (`IV:258-298`).
- **"Ready to sell" checklist** [B] shows the eval and journey items as "Not built yet" rather than as passed. That is
  honest (`UX-1`).
- **Guards:**
  - unsaved-change guards on switching industry, reloading and pressing Back (`UX-5`);
  - Deactivate asks for a reason;
  - turning Sensitive off is owner only and needs the typed word TURN OFF;
  - switching a module off says "N businesses lose X".
- **Audit:** every new action writes its audit row in the same transaction, with before and after (`IB`, audit rows).

### 1.2 What to build or add

| # | Item | Why (rule, evidence) | Pri | Size | Owner? | Where |
|---|---|---|---|---|---|---|
| I-1 | **Move the whole form onto the draft.** Identity, Modules and terms, Records, Automations and AI receptionist still save through `industry_save`, which changes every business at once. Only safety lines use the draft today. | E3. `IC:382` calls `industry_save`. The page itself says "reach every business in this industry at once" [B] | Must | M | No to build; applying it is production | FE (backend actions exist; record types need to join the version document) |
| I-2 | **Screens for accepting updates:** accept or undo for one business (admin, with a reason), "apply safety lines to all now" (owner, typed APPLY TO ALL), and an update list per industry (waiting, accepted, due date, reminders sent). | I1 to I3. The backend is built (`IB`) but nothing calls `industry_update_accept`, `_undo` or `industry_safety_apply_all` (grep of `web/src`) | Must | M | Apply to all: yes (owner, at use) | FE |
| I-3 | **Enforce the launch gate.** Offer only `launched` industries when a business is created, `pilot` only to named pilot businesses, and refuse the rest in the database. | `BIZ-8`, `BIZ-10`, L6. `IB` says "Nothing is gated on the launch state yet". Create still filters on `is_active` only (`owner-provision-business/index.ts:457,726`), so a healthcare business can be created today | Must | M | Yes (launch policy, production) | BE + FE |
| I-4 | **Make the regulated overlay real.** When `regulated` is on, the database forces: follow-ups as drafts only, review requests off, neutral previews, and transcripts never shown to staff. A business can't loosen any of these. | `COM-5`, `PRV-3`, I4. The flag is stored but nothing reads it (`IB` next tasks #4) | Must | M | Yes (legal, production) | BE |
| I-5 | **A real industry evaluation set and runner** that records the result with `zella_industry_draft_eval_record` for the exact draft revision (the eight `AI-16` kinds). Until it exists, no draft can ever be published. | `AI-15`, `AI-16`. `IB`: "not wired to a real evaluation run yet" | Must | L | No (runs on an isolated test business with stubbed providers) | Both |
| I-6 | **Readers use the effective configuration** (prompt, navigation, setup), so the version a business accepted is the version it runs. | E3. `IB` next tasks #2. Until this is done, accepting a version changes nothing the caller hears | Must | L | Production | BE |
| I-7 | **Separation of duties on publish.** A second admin reviews; the author can't publish their own draft. Owner-only publish for changes to safety lines, booking model or regulated industries. | `SEC-18`, IOC §3.2. Today anyone with `platform.configure` publishes their own draft (`IB`) | Should | S | No | BE + FE |
| I-8 | **Version history:** a list of past versions with who published each, their notes, a diff between any two, and "copy version N into a new draft" (the way to undo a bad publish). | `NN-10`. Nothing shows past versions | Should | M | No | Both |
| I-9 | **Notices to businesses when an update is published:** an owner email and an in-app notice, and the reminders already stored at 30, 14 and 3 days. This page only shows "records". | I3, `UX-2`. The reminder records exist, but no screen or sender uses them | Should | M | Yes (sends real email) | Both |
| I-10 | **Message policy, automation presets (timings, wording) and Today cards / KPIs inside the version document.** | IOC M7, M9, M11. `BIZ-10` defect: `todayConfig.js` and `onboardingConfig.js` hold per-industry code | Should | L | Legal for regulated policy | Both |
| I-11 | **Scheduled publish** ("make available on date X"), and a freeze so that a new version can't be published while a large share of businesses (owner-set) is still on the previous update window | Admin hygiene | Later | S | No | Both |
| I-12 | **Export an industry's configuration** (one version, or a diff) as JSON or CSV for counsel and pilot sign-off; legal sign-off stored as a record with a document | E5, `BIZ-8` | Should | S | No | Both |
| I-13 | **Default services, languages (EN/ES only, E2), retention and contact limits per industry** | IOC M13 to M16 | Later | M each | Retention and contact limits: legal | Both |
| I-14 | **"Businesses on this industry" drill-down:** the list behind each version count, with "customized" flags, opening the business | IOC M6 (counts are done; the list behind them isn't) | Should | S | No | FE |

### 1.3 What an experienced admin would expect that nobody asked for (Industries)

1. **Two writers on one page:** the old live form (`industry_save`) and the new draft can both change the same
   industry. A terminology edit can go live through the old path while a draft holding a different value waits to be
   published. Decide which path wins, then remove `industry_save` (the contract step in `IB`).
2. **Copying an industry:** `industry_create` with `copyFromId` still copies by name. IOC §1 fault 2 (a copied Dental
   gets the general message policy) is unconfirmed now that `key` exists. It needs a test before launch.
3. **Undoing a publish:** a published version can't be withdrawn. If version 4 is wrong, the only fix is version 5.
   That is fine, but the page must say so, and "updates waiting" must move from 4 to 5 automatically. The backend
   does this with `updates_superseded`, but the page doesn't explain it.
4. **The approver is away:** publishing safety lines is owner only. If the owner is unreachable during a safety
   incident, nobody can apply a fix. Name a written deputy, or keep "the kill switch is the stopgap" (see AI-3).
5. **Stale states:** the Ready to sell checklist computes "Done" in the browser (`readiness()`), not from database
   records. Gate items must be stored facts (IOC §3.6), or the checklist can show Done when the database disagrees.

---

## 2. AI and phone (`/agents`, `/voice`, Settings, AI)

### 2.1 What works

- **AI receptionists list** [B]:
  - Live, Answering, Not live, Missing knowledge and Ready to connect filters, with the count behind each one;
  - a footer explains what "Live" and "Answering" mean;
  - each row opens the business or its setup.
- **AI testing** [B]: runs each business's own test questions against its knowledge, stores the run, and lists the
  failed questions. It says honestly that this "checks what the AI receptionist can look up, not live calls".
- **Voice & numbers, Overview:**
  - clickable tiles open the call list behind each number;
  - "Needs attention" alerts;
  - provider health that says "Checks off" and "unknown rather than healthy" when the checks are off [B];
  - a read-only switches panel listing outbound calls, plan limits, Vapi sign-in and the three call jobs, each
    "Not created" [B].
- **Numbers:**
  - search, status and business filters, paged;
  - drawer actions Reassign, Pause / Activate (each with a reason) and Release (typed word RELEASE);
  - the release dialog warns that the number keeps costing money at the carrier.
- **Calls:**
  - seven filters plus "Problems only";
  - the drawer shows a timeline, tool calls, messages taken and callbacks;
  - the transcript and recording open only on request, the opening is audited, and the right is checked per role
    (`PRV-3`).
- **Call routing:**
  - a "Missing routing" worklist;
  - a Now / After diff before saving;
  - the save needs a reason and is audited with masked numbers (`sql/zella_admin_ops.sql:236-262`).
- **Number orders** (`PO`):
  - the person who asks can't approve; the approver must be an owner who didn't ask;
  - each request has an idempotency key; the approver types the number to confirm;
  - "needs check" orders are resolved by recording what the provider's dashboard shows (`ARC-4` unknown →
    reconciled);
  - the page shows "off until both keys are set and the switch is on" honestly.
- **Recording:** stays off until legal review, with the owner's word RECORD (OFC 1.2).

### 2.2 What to build or add

| # | Item | Why (rule, evidence) | Pri | Size | Owner? | Where |
|---|---|---|---|---|---|---|
| AI-1 | **AI model, provider and voice changes behind the evaluation gate.** Choose from a list stored in the database. Run the evaluation set of every launched industry first; owner only; second confirmation; record before and after; keep the previous value one click away. | E4, `AI-15`, `AI-19`. Today it is a free-text input that saves straight to `platform_setting_save`, live for every business at once (`AP:565-590`) | Must | M | Yes | Both |
| AI-2 | **A real evaluation set per industry** (the eight `AI-16` kinds: booking, rescheduling, unknown question, emergency, angry caller, prompt injection, sensitive privacy, after hours), with stored runs, a regression comparison, and "blocks release". The per-business knowledge test stays as a separate check. | `AI-15`, `AI-16`. AI testing checks knowledge lookup only and "never stops a business going live" [B] | Must | L | No | Both (shared with I-5) |
| AI-3 | **Kill switches the owner can use, per channel and per business.** Owner only, with a reason and a typed word: (a) stop all outbound calls now; (b) take one business's receptionist to "message only" (answers, takes a message, books nothing); (c) a per-business dry run, so one business can go live first (`DEC` table: "one switch at a time, one business first"). | `INC-1`, `ARC-8`, G1. The switches panel is read only and says they are switched "at go live, not from this page" [B]. There is no per-business switch | Must | M | Yes (live switches) | Both |
| AI-4 | **Toll-fraud guard on transfer and fallback numbers.** US NANP numbers only at launch. Refuse 900, 976 and other premium or toll-free-to-premium ranges, international numbers, and Zella Voice's own numbers (no loops). Have a person confirm a new destination (a call or text code, later). | `BIZ-8`, `AI-14`. `zella_admin_routing_save` accepts any E.164 number from 8 to 15 digits (`zella_normalize_e164`, `sql/zella_phone_numbers.sql:25-32`), so +44, +882 and so on pass | Must | S | No | BE |
| AI-5 | **A list of transfer destinations with hours**, failure behavior (`AI-20`: one urgent callback plus a staff notice), and a business-page view | `AI-20`. One transfer number and one fallback number (`VN:361-376`); OFC row "Transfer destinations" | Should | M | No | Both |
| AI-6 | **Weekly call-sample review queue:** pick N calls per business or industry (owner sets N); a privacy-masked transcript; reviewer marks the result (correct / wrong fact / should have escalated / injection attempt); turn the finding into a knowledge gap or an eval case; track who reviewed what | `AI-17`. Nothing samples calls; the call drawer only shows one call at a time | Must | M | No (no sending; transcript access is audited) | Both |
| AI-7 | **Carrier-level failover when Vapi is down:** a Telnyx forward-on-failure to the business's fallback number, shown per number as "Protected / Not protected" | `REL-3`, `ARC-9`, P1. The fallback number is only used by the AI's own transfer; if Vapi is down, nobody answers | Should | M | Yes (provider configuration, production) | Both |
| AI-8 | **Forwarding test call** for businesses that keep their own number: a "Test call passed" record before go-live | `COM-11`, `SUP-4`. RA §2 #2 (still not possible) | Must | M | Yes (real call) | Both |
| AI-9 | **Number lifecycle at the carrier:** after "Release from Zella Voice", show "still billed at Telnyx" until a release order completes; one action creates the release order; for every number, show what it costs and whether it is unassigned | `CST-1`. Releasing from Zella Voice leaves a cost running unless someone remembers (`VN:194`) | Should | S | Money (release order: yes) | Both |
| AI-10 | **Number order limits:** the plan's number allowance is checked at the request; a daily spend cap on number purchases; requests expire after N days | `BIL-8`, fraud. `number_order_request` has no plan or cost check on the page | Should | S | Money | BE |
| AI-11 | **The approver is away, for number orders:** today only "an owner who didn't ask" can approve. With one owner, the owner's own request can never be approved, and if the owner is away every request waits forever. Allow a named deputy owner, show how old each request is, and escalate after 48 h | `DEC-1`, TEAM | Should | S | Yes (policy) | Both |
| AI-12 | **Languages capped at English and Spanish** unless the plan adds more | E2, `AI-22`. The Languages card offers 22 (OFC §3 #4) | Should | S | No | BE + FE |
| AI-13 | **Voicemail** (`AI-21`): leave a voicemail, a 30-day retention job, one callback task per voicemail | Not built (OFC) | Later | L | Yes (recording consent, legal) | Both |
| AI-14 | **Platform default voice and silence timeout on a screen,** from a database list, behind AI-1's gate | G3, OFC rows | Should | S | Yes | Both |
| AI-15 | **Honest numbers on Voice Overview:** [B] shows "Inbound calls 28, Answer rate 100%" next to "Completed 0", "Minutes 0" and "Active numbers 0". Either the seed data is odd or "answered" counts calls that never completed. Define answer rate as answered ÷ inbound with a footnote, and show "No completed calls" instead of a rate when nothing completed | `NN-11`, `UX-1` | Must | S | No | Both |
| AI-16 | **Missing routing empty state:** [B] says "Every business with an AI receptionist has a transfer and a fallback number" while AI receptionists lists 0 receptionists. It should say "No business has an AI receptionist yet" | `UX-1`, `UX-11` | Should | S | No | FE |
| AI-17 | **Exports:** calls (masked, without transcripts), numbers with cost and assignment, routing per business, eval runs. Each export is audited | `SUP-3`, `SEC-18` | Should | M | No | Both |
| AI-18 | **Prompt-injection and abuse signals:** per business and per day, count calls flagged as injection attempts (`AI` flowchart: "flag as spam signal"), calls that hit a safety line, emergencies (`report_emergency`), and transfers that failed; alert on a spike | `SEC-21`, `OBS-4` | Should | M | No | Both |

### 2.3 What an experienced admin would expect that nobody asked for (AI and phone)

1. **A "what will the caller hear" preview per business:** the assembled prompt with secrets and internal IDs
   removed (`SEC-23`), its industry version, and its safety version. This is the support team's first question on
   every complaint, and it is impossible to answer today.
2. **Reassigning a number is a high-risk action** (RA risk #1): moving a live number to another business sends the
   first business's callers to the second business's AI. It needs a typed word, a notice to both owners, and a
   cooling period during which calls to the number get a neutral greeting.
3. **Outbound velocity limits** per business (calls per hour) and per destination (no more than X calls to one
   number in a day across all businesses). These protect against a broken automation and against complaints.
   `COM-4` covers one customer of one business, not the platform.
4. **The Vapi assistant drifting from settings:** `AI-10` says the assistant is built per call, so nothing should be
   edited in the Vapi dashboard by hand. Show "last assembled from settings at …" and alert on any assistant changed
   outside Zella Voice.
5. **Provider-down drill:** a runbook line per alert (`OBS-2`), and a status page entry per provider. The provider
   panels say "Checks off" and nothing more.
6. **Cost per answered call** per business and per industry (`CST-3`). The usage panel says "No pricing inputs yet";
   once there are inputs, the owner wants a monthly trend, not a single figure.

---

## 3. Messaging (`/messaging`)

### 3.1 What works

- **Overview** [B]:
  - "Sending is in test mode" says which channel is off, in words;
  - tiles for texts, emails and "Waiting to send", with failed reminders and follow-ups over 7 days.
- **Texts and Emails lists:** filters for period, business, status, direction and type; paged.
- **Message drawer:**
  - a timeline;
  - the message body opens only on request, and the opening is audited;
  - Retry needs a reason and puts the item back in the queue, where it is checked again for consent and quiet hours.
- **Templates:**
  - platform, industry and language versions; saving with a reason makes a new version;
  - variables are checked in the browser and again in the database;
  - a preview with sample values, a segment count for texts, and Retire for overrides;
  - each template shows how many businesses have their own copy.
- **Consent & opt outs:**
  - counts;
  - a masked "Why does one contact get no messages?" lookup for one business, which needs a reason and is audited
    (`ContactLookup.jsx`).
- **Senders & providers:**
  - the live switches are shown read only, with the honest line "can't be changed from the app on purpose";
  - a link to the go-live checklist.
- **Emails to businesses:** all 93 owner-facing emails, browsable with sample values [B].
- **Reminder times (wt-tz, built, not applied):**
  - at most 3;
  - 07:00 to 21:00 in the recipient's zone, with 20:00 used when a reminder is moved out of the night;
  - daylight-saving-safe days;
  - waiting reminders are recalculated;
  - the claim-time check ends the 3 a.m. backlog (`TIMEZONE_AUDIT.md` §1 and §5).

### 3.2 What to build or add

| # | Item | Why (rule, evidence) | Pri | Size | Owner? | Where |
|---|---|---|---|---|---|---|
| M-1 | **Each business texts from its own number.** Today every text is sent from one platform setting, `sms_from_number` (`sql/zella_caller_verification.sql:830`, `sql/zella_sms_sender.sql:37`, `sql/zella_staff_sms.sql:44`). A STOP sent to a shared number can't be tied to one business, yet `zella_handle_inbound_sms_keyword` needs `p_business_id` (`sql/zella_inbound_replies.sql:24`). Use the business's assigned number as the sender. Without one, the business gets no texts (or texts to the owner only, REQ-BIL-13). Show "Sender" per business and per message. | `COM-11`, D-07, `NN-8`, `TEN-11`, `TEN-12`. Not traced through the n8n send node; the database returns `from` from the platform setting | Must | L | Yes (production, carrier) | Both |
| M-2 | **Carrier registration (10DLC) per business:** brand and campaign state (not started, submitted, approved, rejected with reason), and a database rule that business texts stay off until it is approved. Show it on Senders & providers and on the business page. | `COM-10`, REQ-BIL-13, ARCHITECTURE line 1893. Nothing stores registration state (grep: no table) | Must | M | Yes (vendor, legal, live) | Both |
| M-3 | **Record an opt-out or do-not-contact for one business's customer from support**, with a reason, audited, effective at once, and cancelling pending and claimed items. Never offer the opposite (opting someone back in) from the admin. | `NN-8`, OC-M3. The lookup only reads; nothing writes | Must | M | No (it only stops contact) | Both |
| M-4 | **Platform legal block list screen:** add a number or address for every business (court order, harassment, a regulator's list), owner only, with a reason, audited; the list is searchable and exportable | `NN-8`, §6.6. `platform_wide` is read in the lookup, but no screen writes it | Must | S | Yes (legal) | Both |
| M-5 | **Contact hours and contact ceiling as owner settings** (platform; industry and business may only be stricter, E1). Fix the call window: calls use opening hours (24/7 businesses 08:00 to 21:00), not 09:00 to 19:00; waitlist offers within 24 h go now; missed-call texts go now; claims use the recipient's time zone | `COM-3`, `COM-4`, G2. `TIMEZONE_AUDIT.md` §3: `zella_next_call_time` hard-codes 09:00 to 19:00 for every kind | Must | M | Yes (customer contact, legal) | Both |
| M-6 | **Compliance wording that can't be removed from templates:** every text carries the business name and "Reply STOP to opt out" (`COM-7`); marketing emails carry an unsubscribe link (`COM-2`). The database refuses a template version without them | `COM-7`, `COM-9`. Saving checks variables only (`MP:258-268`) | Must | S | No | BE |
| M-7 | **Honest tiles:** "Sent 2" [B] next to "Failed 2" and "Delivered 0" means "Sent" counts every outbound row, failures included. Rename it to "Outbound" or "Recorded", or count only the ones accepted by the provider. Do the same for emails ("Sent 0, Accepted by provider 0") | `UX-2`, `NN-11` | Must | S | No | Both |
| M-8 | **Template history and rollback:** the list of past versions, a diff, "restore version N" (which becomes a new version), and who saved each. Today the drawer shows only the current version, and a mistake reaches every business at once | `NN-10`, `ARC-6` | Should | S | No | Both |
| M-9 | **Second approval for platform and marketing templates:** an author saves a draft and a second admin publishes it. For regulated industries, legal must review first | `SEC-18`, `BIZ-6` | Should | M | Legal for regulated | Both |
| M-10 | **A queue (outbox) view**, not only sent messages: pending, claimed, sending, unknown and dead letter per kind, with the oldest item's age, and "reconcile with the provider" for items in `unknown` | `ARC-4`, `AUT-4`, `AUT-5`. Only "Reminders due now" and "Follow ups due now" counts exist | Must | M | Retry or reconcile: no (it goes through the normal checks) | Both |
| M-11 | **A Messaging section per business on the business page:** its sender, 10DLC state, consent counts, opt-outs, and its last 20 messages | OC-M1, `SUP-1` | Should | M | No | FE |
| M-12 | **Bulk retry with filters** (for example after a provider outage), with a preview count and a cap, never past a message's contact window, and never for a recipient who opted out after the failure | `AUT-5`, `VEN-4` | Should | M | No | Both |
| M-13 | **Fraud guards:** SMS pumping (missed-call texts set off by bursts of calls from the same prefix or from international numbers; cap texts per destination prefix per hour; texts to US numbers only, `BIZ-8`), email bounce and complaint thresholds that pause a business's email automatically, with an alert | `COM-13`, `VEN-4`, `CST-1` | Must | M | No to build; auto-pause: owner sets the thresholds | BE |
| M-14 | **Exports:** opt-outs and consents per business (masked, audited, for carrier or regulator audits); a messages CSV without bodies | `PRV-6`, `SEC-18` | Should | S | No | Both |
| M-15 | **Owner emails editable as reviewed copy:** wording lives in `web/src/emails/businessEmails.js` (the page shows the file path to admins [B]). Move it to versioned templates, or at least drop the code path from the screen | `ARC-6`, `UX-10` | Later | M | No | Both |
| M-16 | **Two-way AI messaging controls** (when built): per-business on/off, a reply-loop cap, "staff took over" state, and every regulated industry sent to staff | `COM-12` | Later | L | Yes | Both |
| M-17 | **Name the time zone in reminder texts** when the customer's zone differs from the business's ("2:00 PM PST") | `TIMEZONE_AUDIT.md` §3 | Should | S | No | BE + n8n |
| M-18 | **Spanish template versions only take effect once a sender picks a language** ("kept but not used", `TemplateVersions.jsx`). Show per template which languages are actually used | `AI-22`, `UX-1` | Should | S | No | Both |

### 3.3 What an experienced admin would expect that nobody asked for (Messaging)

1. **One place that answers "why didn't my customer get the reminder?"** The lookup answers consent questions; it
   should also show that customer's scheduled, skipped (with the reason), moved, sent and failed items over 30 days.
   The skip reasons already exist (`AUT-4`).
2. **Quiet-hours preview:** before saving a contact-hours change, show "N messages would move, the earliest to …".
3. **Delivery-rate alert per business:** a sudden drop in a business's delivery rate usually means a carrier filter
   (10DLC) or a bad number list. Alert on it before the owner hears about it from customers (`INC-3`).
4. **Separate test and live:** a dry-run send to an internal test phone number exists nowhere, so the first real text
   is the first test. Allow a send to an allow-listed internal number only (Zella Voice staff phones), owner switch,
   recorded (`NN-3`: needs the owner's approval to build and use).
5. **Who changed what:** each template version and each consent change shows its author on screen, not only in
   Audit logs.
6. **Stale states:** the Overview tiles have no "as of" time; after a failed refresh they keep the old numbers with
   no warning (`UX-1` "stale").

---

## 4. Cross-cutting, for all three screens

| # | Item | Pri | Size | Owner? | Where |
|---|---|---|---|---|---|
| X-1 | **Separate permissions:** viewing call or message content, changing routing, ordering numbers, editing templates, changing consent and publishing industries are separate permissions, so a support role gets read-and-lookup only. Today transcripts ride on `telephony.manage` (OFC, OC-X6) | Should | M | No | BE |
| X-2 | **Reasons are required everywhere they change behavior** (most dialogs have them; the industry module switch-off and Save don't have a reason field in the draft flow) | Should | S | No | FE |
| X-3 | **"As of" time and stale banner** on every overview (`UX-1`) | Should | S | No | FE |
| X-4 | **Runbook link on each alert** (`OBS-2`) | Should | S | No | FE |
| X-5 | **Phone width:** the drawers have wide tables (diffs, orders); check them at 375 px (`UX-21`). Not checked here | Should | S | No | FE |

---

## 5. Top Must items, in the order I'd build them

1. M-1: each business texts from its own number, and STOP is tied to that business.
2. I-1 and I-2: the whole Industries form saves to a draft, and the screens for accepting, undoing and applying to
   all exist.
3. I-3 and I-4: the launch gate and the regulated overlay are enforced in the database.
4. AI-1: AI model, provider and voice changes are chosen from a list behind the evaluation gate, owner only.
5. AI-2 and I-5: a real evaluation set per industry (the eight `AI-16` kinds), with a runner.
6. AI-3: owner kill switches per channel and per business, and a dry run for one business.
7. AI-4: transfer and fallback numbers limited to the US, with premium numbers and loops refused.
8. M-3 and M-4: support records an opt-out or do-not-contact; the owner keeps the legal block list.
9. M-5: contact hours and the contact ceiling become settings, and the call window follows opening hours and the
   recipient's time zone.
10. M-2: carrier registration (10DLC) state per business, with texts gated until it is approved.

Also Must, and smaller: AI-15 and M-7 (honest numbers), M-6 (compliance wording can't be removed), M-10 (queue view),
M-13 (SMS pumping and bounce guards), AI-6 (call sampling), AI-8 (forwarding test call), I-6 (readers use the
effective configuration).

---

## 6. Owner questions, each with a recommendation

1. **Texting sender:** may any business text before it has its own number and approved 10DLC registration?
   *Recommendation:* no. Until then, texts go to the owner only (REQ-BIL-13), and the shared `sms_from_number` is
   kept for Zella Voice's own staff alerts only.
2. **Kill switches from the app:** today live switches can only be changed on the server, on purpose. May an owner
   switch them **off** from the app?
   *Recommendation:* yes for **off** (owner only, typed word, reason, `INC-1` says contain first). Keep **on**
   server-side or owner-with-second-owner, one business first.
3. **Transfer destinations:** US numbers only at launch, no premium or international numbers?
   *Recommendation:* yes (`BIZ-8`). Destinations outside the US come only with a country review.
4. **Approver away:** may a named deputy approve number orders, safety-line fixes and apply-to-all when the owner is
   unreachable?
   *Recommendation:* one named deputy owner, every use audited and reported to you the same day. Requests expire
   after 7 days.
5. **Industry publish:** must a second admin review every publish, and must you publish anything touching safety
   lines, booking model or regulated industries?
   *Recommendation:* yes to both.
6. **Old `industry_save`:** may the new page stop writing live and the old action be removed after the draft path
   covers every section?
   *Recommendation:* yes. Until then the page must warn which tabs still go live at once (it does, I-1).
7. **Call samples:** how many calls per business per week, and who reviews?
   *Recommendation:* 5 per live business or 2%, whichever is smaller, capped at 200 a week across the platform.
   Reviewed by an admin with a "content" permission; transcripts masked by default.
8. **Template changes:** may a platform template go live without a second approver?
   *Recommendation:* no for marketing and regulated industries; yes for platform transactional templates, with
   restore-previous on screen.
9. **SMS pumping:** may the platform automatically pause missed-call texts to a number prefix after a burst
   (for example 20 in 10 minutes)?
   *Recommendation:* yes. The pause is automatic, alerts you, and lifts only by a person.
10. **AI testing as a go-live gate:** a business's own test questions are "a warning only" today. Should failing
    them block go-live?
    *Recommendation:* block only when fewer than 3 questions pass for a business in a regulated industry. Otherwise
    keep it as a warning shown on go-live readiness.

## What I verified, and what I did not

- **Verified:**
  - every file and line cited above, by reading or grep in the three trees;
  - 13 pages and 10 tabs rendered in the local stand-in with 0 page errors (`agents/gapsB/look.txt`);
  - the "Answer rate 100%", "Sent 2 / Failed 2" and "Missing routing (0)" texts as shown [B].
- **Not verified:**
  - whether n8n overrides the text sender, since I didn't trace the send node;
  - whether the seed data causes the 100% answer rate;
  - deploy state of every `sql/` file named;
  - the Industries versions UI in a browser, because the stand-in database lacks those functions;
  - phone-width rendering.
- **Left running:** the local stand-in I started (`stack/up.sh`, background task) for the next reviewer. It uses only
  the isolated `zella_ui` database.
