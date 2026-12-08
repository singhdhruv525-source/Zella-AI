# Plan limits audit: are limits set according to the price list?

Status: **audit, read only.** Written 5 Dec 2026 from `origin/main` (`e4430847`) and the open pull requests read
through the GitHub REST API. Nothing was built, applied or switched. Production was **not** read: "applied" below means
the file is listed in `sql/MANIFEST` (production's migration order, proved by fingerprint on 30 Nov 2026) or is in the
`sql/baseline` capture; "switched on" comes from `docs/MEMORY.md` §3 (switches read 15 Nov 2026, messages switch
turned on 29 Nov 2026). Where a fact needs a production read to be sure, the row says so.

Rules: `BIL-5`, `BIL-8`, `BIL-9`, `COM-4`, `CST-2`, `BIZ-7`, `NN-6`, `NN-11`, `AGT-5`.

**Update, 8 Dec 2026.** The owner decided four of the questions in section 7 on 5 Dec 2026, and two of them are now in
production. Each item below keeps the agreed target apart from what production does today. Source for the 8 Dec
applies (cards 09 and 10, their versions and post-checks): the deploy record, pull request #745
(`docs/admin/handoff/deploy-8dec/` and `sql/MANIFEST` there), until it merges (NN-11):

| Item | Owner decision (agreed target) | Built | In production |
|---|---|---|---|
| Calls at the same time from the plan (PL3, section 4 row 1) | D-105: Core 2, Nova 5, Apex 10; Custom set per business, 20 until a Zella Voice owner sets it; other tiers keep 10 until the price list v11 is applied | Yes: `sql/zella_calls_at_same_time.sql`, #287 (merged 6 Dec) | **Applied 8 Dec 2026** (deploy card 10, version 20261208191640; #745). Production's plans are still `base` or `pro`, so every business still gets 10 until `zella_pricing_v11.sql` is applied |
| Auto-reload cap from the plan (PL4, section 4 row 4) | D-106: $100 Core, $300 Nova, $600 Apex; only a Zella Voice owner raises it for one business, audited; saved higher limits are not rewritten | Yes: `sql/zella_auto_reload_cap_max.sql`, #289 (merged 6 Dec) | **Applied 8 Dec 2026** (deploy card 09, version 20261208191503; #745). Until v11 is applied, `base` and `pro` keep the platform's $100,000 maximum. Follow-up: production's default privileges gave `service_role` write rights on `auto_reload_cap_overrides`; a small revoke file is listed in the deploy log |
| At most 2 call attempts per sequence (PL2, section 4 row 2) | D-103: for every business, now; saved values above 2 become 2, backed up, audited (data change approved) | Yes: `sql/zella_call_attempts_cap.sql`, #286 (merged) | **No.** The deploy plan holds it for the owner's go-ahead on the apply, because it changes saved data. Until then callbacks still default to 3 |
| At most 1 check-in per visit (PL7, section 4 row 3) | D-104: the "after every visit" choice is removed; a saved value stays but has no effect | In #285 (open) | No |
| Plan limits with or without a subscription (section 4 row 6) | already the design (`BIL-8`) | `sql/zella_plan_limits_closed.sql`, `sql/zella_extra_number_capacity.sql` on main; #288 (open) makes them apply in deploy order | No |
| Contact ceiling (PL1) | D-38 is partly decided: D-103 and D-104 set two values; unprompted messages per day is still open | the two values above | see above |

PL5 (AI cost caps) and PL6 (limits the price list doesn't state) are still open. Sections 2 to 7 below are the 5 Dec
audit, corrected where these changes made them wrong; the corrections say "8 Dec".

Price list source: the owner's Pricing v11 and Add-ons v3 are kept outside the repository. Their in-repository copy is
`docs/ARCHITECTURE.md` §17.0 and §17.3 (with the owner's later decisions), and the catalog rows in
`sql/zella_pricing_v11.sql` (`pricing_plan_limits`, `pricing_addon_plans`). The catalog matches §17.0 value for value
(checked row by row). `web/supabase/functions/_shared/catalog.json` holds audit and alert labels, not prices.

---

## 1. Summary for the owner

- **The price list is in the database design, but not in production.** `zella_pricing_v11.sql` is built, not applied.
  Production's `business_plans.tier` still accepts only `base` and `pro`, so **a Core, Nova, Apex or Custom plan can't
  even be saved in production today.**
- **Only three limits act in production today:** texts and emails at 100% (messages switch on since 29 Nov 2026),
  calls at the same time, and languages. Calls at the same time is read from the plan since 8 Dec 2026 (D-105), but
  production's plans are all `base` or `pro`, so it is still 10 for everyone until v11 is applied. Seats and numbers are
  checked only for a business with a subscription, and no subscription exists while payments are off.
- **Most plan limits are not built anywhere:** texts per day, automation runs, CRM contacts, custom fields, knowledge
  words, AI voices, callbacks, lead-call sequences, AI messaging, AI drafts, and the platform contact ceiling.
- **Four places disagree with the price list or the rulebook** (section 4). The most important: Core businesses can take
  10 calls at the same time instead of 2, and a missed-call callback is tried **3 times** by default, where `COM-4`
  says at most 2. **8 Dec:** all four now have an owner decision (D-103 to D-106). Two are fixed in production code
  (D-105, D-106), and they take effect for real plans once v11 is applied. The callback cap is built, not applied. The
  check-in cap is in an open pull request.
- **The 80% and 100% warnings are built and applied** (in the app). The email copy waits for the email outbox, which is
  not applied, and `email_live`, which is off.

---

## 2. Each limit

Legend: **Yes** / **No** / **Part**. "Built" means code exists in `sql/` on main or in an open PR. "Applied" means in
production. "On" means its switch is on (or it needs no switch). "Tested" names the isolated-database suite.

| Limit (BIL-8) | Price list v11 (Core / Nova / Apex / Custom) | Built | Applied | On | Tested | Gap and kind |
|---|---|---|---|---|---|---|
| AI minutes | 200 / 600 / 1,750 / 4,000 | Yes: metered per call into balances; at 100% new calls go to the fallback number, a live call never cut (`zella_billing_allowances.sql`, `zella_usage_enforcement.sql`, `zella_call_limits.sql`) | Yes (all three in MANIFEST) | **No**: `usage_enforcement.calls` is off | `tests/billing`, `tests/usage_enforcement`, `tests/security_fixes/call_limits.sh` | **Switch.** Also an **apply**: plan values only become Core/Nova/Apex numbers once `zella_pricing_v11.sql` and #227's guard are applied. Outbound minutes ("attempts wait", §17.1) are not gated: **build** |
| Calls | not a separate limit in v11 (minutes cover it) | n/a | n/a | n/a | n/a | none; BIL-8's "calls" is covered by minutes |
| Callbacks per period | not in the price list | No | No | No | No | **Build**, after the owner sets values (`BIZ-7`). Without a value, the contact ceiling applies (row below) |
| Call attempts per sequence | not in the price list; `COM-4` default at most 2; D-103: at most 2 for every business | Part: `max_attempts` per automation, 1 to 3 (`zella_crm_controls` logic, in the baseline); callbacks default **3** (`zella_create_callback`, `callbacks.max_attempts default 3`). **8 Dec:** the cap at 2 is built (`zella_call_attempts_cap.sql`, #286, merged) | The old rule yes; the cap **no** | Yes | `tests/contact_window` covers timing; #286 has its own suite | **Apply** `zella_call_attempts_cap.sql` (held for the owner's go-ahead: it changes saved data). **Disagrees with `COM-4`** until then (section 4) |
| Lead-call sequences | not in the price list (AI call-back on Apex and Custom only, off until counsel, L1) | No plan count | No | No | No | **Build** after the owner sets values; AI call-back stays off (L1) |
| Texts a month | 400 / 800 / 1,750 / 3,500 | Yes: balances, 5% reserve for reminders, stop at 105% (`zella_message_gate`) | Yes | **Yes** (messages switch on 29 Nov 2026) | `tests/usage_enforcement`, `tests/message_gate_no_plan` | **Apply** v11 for the Core/Nova/Apex values. Text overage ($0.05) is in the catalog; nothing charges it: **build** (needs payments) |
| Texts a day | 100 / 300 / 750 / contract | No ("Not built yet", `PRICING_BUILD.md` §5) | No | No | No | **Build** in `zella_message_gate`, counting the business's day in its time zone |
| Emails a month | 1,000 / 2,500 / 5,000 / 10,000 | Yes, same gate as texts | Yes | **Yes** | same as texts | **Apply** v11. Email overage ($0.003): **build** |
| AI messaging (two-way, §14.3) | not in the price list | No (the feature itself is not built) | No | No | No | **Build** with the feature; owner sets values |
| AI drafts (knowledge, review replies) | not in the price list | No per-business count | No | `knowledge_ai_live`, `review_ai_live` off | No | **Build** (see CST-2, section 3.4) |
| Team seats | 2 / 5 / unlimited / 10+ ; extra user $15 (Core up to 3, Nova up to 10) | Yes: invitation trigger (`zella_team_capacity_trg`); closed by `zella_plan_limits_closed.sql`; extra users raise it (`zella_business_addons.sql`) | Part: the trigger is live but checks **only with a subscription**; the closing file and add-ons are not applied | Yes (no switch) | `tests/plan_limits_closed`, `tests/business_addons` | **Apply** `zella_plan_limits_closed.sql`, then add-ons. Unlimited is saved as 1,000 (column maximum) |
| Phone numbers | 1 / 1 / 3 / 5 ; extra $15 (up to 2 / 5 / 10) | Yes: number trigger; closed file counts moved numbers; paid extra raises it (`zella_extra_number_capacity.sql`) | Part: live trigger checks only with a subscription | Yes | `tests/plan_limits_closed`, `tests/location_number_billing`, `tests/extra_line_money_rules` | **Apply** the closing, billing and capacity files |
| Locations | 1 / 1 / 3 / 5 (up to 10); extra $39 (Nova up to 2, Apex no limit), Custom $20 | Yes: `zella_location_allowance`, `LOCATION_LIMIT_REACHED`, downgrade refused below count (`zella_location_lifecycle.sql`) | **No** (locations files not applied; the plan column `business_plans.locations` exists and nothing reads it) | No (locations pilot switch) | `tests/location_lifecycle`, `tests/locations` | **Apply** the locations chain, then the pilot **switch** |
| Languages | English, Spanish or both on every plan, no charge | Yes: which languages, from the plan (`zella_plan_languages.sql`; closed by `zella_plan_limits_closed.sql`) | Yes (closing file not applied) | Yes | `tests/admin_languages`, `tests/plan_limits_closed` | **Apply** the closing file (without it, no plan and no subscription allows any count) |
| AI voices (premium) | 2 / 6 / 12 / 12 + brand voice | No (catalog value only) | No | No | No | **Build** in the voice choice save |
| Calls at the same time | 2 / 5 / 10 / 20; extra call line $25 (not sold until enforced) | Yes (8 Dec): counted per business under a lock; the limit comes from the plan's `concurrent_calls` for Core, Nova and Apex, a Zella Voice owner's value for Custom (else 20), and for any other tier the old rule: `businesses.voice_max_concurrent_calls`, else platform setting 10 (`zella_calls_at_same_time.sql`, #287, D-105). Extra call lines are not counted | **Yes, 8 Dec 2026** (card 10) | Yes (applies whatever the switch) | `tests/security_fixes/call_limits.sh`, #287's suite | **Apply** v11 so real plans exist; until then every production business is `base` or `pro` and still gets 10 |
| Longest call | 10 minutes every plan | Part: platform setting `voice_max_call_seconds`, default 600 | Yes | Yes | `tests/vapi` (config) | Per plan not needed while every plan is 10. **Production value not read here**; `zella_billing_allowances.sql`'s header still calls it the "20-minute call cap" (stale comment). Confirm the live value |
| Automation runs a month | 1,000 / 2,500 / 6,000 / contract | No | No | No | No | **Build** at automation dispatch prepare (skip with a reason, `AUT-4`) |
| Automations included | 10 / 12 / 15 / all; packs and singles (Core 2 packs or 4 singles) | Part: catalog and add-on rules (`zella_business_addons.sql`); not linked to automation presets | No | No | `tests/business_addons` | **Apply**, then **build** the preset link (`PRICING_BUILD.md` §6 item 4) |
| CRM contacts | 1,000 / 10,000 / 50,000 / 100,000 | No | No | No | No | **Build** (trigger on customer insert); extra contacts add-on stays hidden until then |
| Custom fields | 0 / 20 / unlimited / unlimited | No | No | No | No | **Build** in the record-type field save |
| Knowledge size | 5,000 / 20,000 / 50,000 words / contract | No | No | No | No | **Build** in knowledge publish |
| Minute packs a month | Core up to 2 (500 min); Nova 1,500; Apex 3,000 | Part: enforced when chosen in setup (`zella_business_addons.sql`); `zella_admin_pack_grant` has no monthly limit | No | No | `tests/business_addons`, `tests/pack_grant` | **Apply**, then **build** the grant and purchase checks (team decision 4 Dec 2026) |
| Rollover | minutes only, 20%: 40 / 120 / 350 | Yes (`zella_billing_allowances.sql`); downgrade cap fix `zella_rollover_minutes_cap.sql`; packs 90 days `zella_pack_90_days.sql`; onboarding packs #230 | Part: base rollover yes; the two fixes not applied | Yes | `tests/rollover_minutes`, `tests/pack_90_days` | **Apply** the two fixes and merge #230 |
| Default spend cap on extra usage | $100 / $300 / $600 / contract | Yes (8 Dec): `zella_auto_reload_save` refuses a cap above the plan's (`CAP_ABOVE_PLAN`): Core, Nova and Apex from the price list, a Zella Voice owner's value for one business, else the platform's $100,000 (`zella_auto_reload_cap_max.sql`, #289, D-106) | **Yes, 8 Dec 2026** (card 09) | No (reloads need payments) | `tests/billing`, #289's suite | **Apply** v11 so real plans exist; until then `base` and `pro` keep the $100,000 maximum. A grant follow-up for `auto_reload_cap_overrides` is listed in the deploy log |
| Overage rates | $0.40 a minute (Custom $0.30), $0.05 a text, $0.003 an email | Part: minutes pay as you go per business (`overage_cents_per_minute`); text and email rates in the catalog only | Part | No (payments off) | `tests/pricing_v11` | **Build** text and email overage; **switch** with payments |
| Trial | 5 days, 20 minutes, 5 texts, 5 emails | Yes (`billing_rules` defaults); approver-only on #227 | Part | n/a | `tests/billing`, #227 `tests/plan_step_guard` | **Merge and apply** #227 |
| Premium features (integrations, reports, spam level, recordings) | per plan (§17.0) | Part: catalog availability only | No | No | `tests/pricing_v11` | **Build** the feature flags read from the plan; per-add-on sellable switch not built |

---

## 3. The four cross-cutting checks

### 3.1 Warnings at 80% and 100% (`BIL-5`, REQ-BIL-21)

- **Built and applied:** `zella_billing_allowances.sql` (14 Nov 2026) sets the thresholds to 80 and 100 for minutes,
  texts and emails, once per business, resource, level and period. It also replaced the older 70, 90, 100 default from
  `zella_settings_system.sql`, so production now matches `BIL-5`.
- **In the app:** yes (owner notifications; the `zella_usage_thresholds` job was active on 15 Nov 2026).
- **By email:** the intent is recorded (`zella_stripe_usage_emails.sql`, applied), but the outbox
  (`zella_platform_emails.sql`) is **not applied** and `email_live` is **off**. So no email is sent: **apply plus
  switch.**
- **105% (M21, all texts or emails stopped):** built in the email catalogue; same email gap.
- **Owner's own thresholds:** the owner can't choose other thresholds (always 80 and 100). That matches `BIL-5`.

### 3.2 What happens at the limit

| Resource | Owner's choice (REQ-BIL-32) | Built | Live today |
|---|---|---|---|
| Minutes | stop (fallback number), auto-reload, or pay as you go, within one monthly spending limit | Yes, all three in `zella_call_gate` | **No:** `usage_enforcement.calls` off, so calls keep being answered past 100%. Auto-reload and pay as you go also need payments (off). With no fallback number the caller hears "we can't take your call right now" and the call ends (`zella_call_limits.sql`), which the owner should know before switching on (`P1`) |
| Texts, emails | routine messages stop at 100%; reminders and confirmations continue to 105%; all stop after | Yes | **Yes** since 29 Nov 2026 |
| No paid plan or trial | every text and email to customers stops (`no_active_plan`) | Yes | **Yes** (29 Nov 2026) |
| Seats, numbers | refused with a reason, or a paid extra | Yes | Part (only with a subscription) |
| The plan's highest monthly spending limit (REQ-BIL-01) | set by Zella Voice per plan; the owner may go lower | **No** (no column; `PLANS_BACKEND_MAP.md` §5) | No |
| Failed plan payment | everything stops at once (REQ-BIL-33) | built on payment branches | No (payments off) |

### 3.3 Platform contact ceiling (`COM-4`, D-38)

| Part of the ceiling | Default (`COM-4`) | Built | Applied | Note |
|---|---|---|---|---|
| The ceiling itself (owner-set, no plan can raise it) | owner sets values (D-38, partly decided: D-103, D-104) | **No** | No | No setting, table or function holds it (`PLANS_BACKEND_MAP.md` §5: "missing"). `business_plans.contact_limits` exists as free JSON; `zella_plan_limits` reads it and returns its keys with the plan's limits, but **no claim, gate or send path enforces it** |
| Call attempts per sequence | at most 2 (D-103) | Part, and **too high**: callbacks default to 3; automations allow 1 to 3. **8 Dec:** the cap is built (#286), not applied | The old rule yes; the cap no | **Breaks `COM-4`** until the cap is applied |
| One message after each attempt | at most 1 | Part (one follow-up text per attempt in the callback flow) | Yes | Not enforced as a cap |
| Unprompted messages per customer per day per business | 1 | **No** | No | Nothing counts unprompted messages per customer per day |
| After-visit check-ins per visit | 1 (D-104) | Part: `after_visit` = `one` or `all` per business (`zella_message_courtesy.sql`). **8 Dec:** removing `all` is in #285 (open) | Yes | **A business can choose `all`, which goes above the ceiling,** until #285 is merged and applied |
| Replies never capped | never capped | Yes (replies skip caps) | Yes | OK |

Kind: **build** (one platform setting, read by the claims and `zella_message_gate`; effective limit = the lower of
plan and ceiling), after the owner decides the values (D-38).

### 3.4 Per-business AI caps (`CST-2`)

`CST-2` asks for a monthly cap **per business** for every AI feature, a **platform-wide** cap, and **alerts at 80%**.

| AI feature | Per-business monthly cap | Platform-wide cap | 80% alert | Applied | On |
|---|---|---|---|---|---|
| Voice receptionist | the plan's minutes (above) | No | Yes (minutes) | Yes | metering yes, enforcement off |
| Call intelligence | Yes, a count: `call_intel_monthly_limit` 300 | No | No | Yes (baseline) | `call_intel_live` off |
| Spam AI review | Yes, a count: `spam_ai_monthly_limit` 200 | No | No | Yes (baseline) | `spam_ai_live` off |
| Knowledge drafts (`AI-23`) | No (only a batch size per claim) | No | No | n/a | `knowledge_ai_live` off |
| Review reply drafts | No | No | No | n/a | `review_ai_live` off |
| Two-way AI messaging | feature not built | No | No | No | No |

The two existing caps count uses, not cost, and are one platform number for every business, not set by plan. Kind:
**build** (cost metered per business per feature, `CST-1`; a platform cap; 80% alerts), before any AI switch is turned
on. Every AI switch is off today, so nothing is spending without a cap right now.

---

## 4. Where the code and the price list (or the rules) disagree

| # | Topic | Price list or rule | Code | Effect | Fix kind |
|---|---|---|---|---|---|
| 1 | Calls at the same time | Core 2, Nova 5, Apex 10, Custom 20 | **8 Dec:** read from the plan (D-105, #287, applied 8 Dec); other tiers keep the old 10 | none once v11 is applied; today every production plan is `base` or `pro`, so still 10. Extra call lines are not counted yet | **Apply** v11 |
| 2 | Call attempts per sequence | `COM-4`: at most 2 | callbacks default 3; automations allow 3. **8 Dec:** the cap at 2 is built (D-103, #286, merged), not applied | a customer can get 3 call attempts, above the ceiling, until the cap is applied | **Apply** (held for the owner's go-ahead on its data change) |
| 3 | After-visit check-ins | `COM-4`: 1 per visit | a business can set `all`. **8 Dec:** D-104 removes the choice; built in #285 (open) | above the ceiling until #285 is merged and applied | **Merge and apply** #285 |
| 4 | Spend cap | default $100 / $300 / $600; the owner's cap at or below the plan's | **8 Dec:** the save refuses a cap above the plan's (D-106, #289, applied 8 Dec); other tiers keep $100,000 | none once v11 is applied | **Apply** v11 |
| 5 | Plan tiers in production | Core, Nova, Apex, Custom | production accepts only `base`, `pro` | no real plan can be saved | **Apply** v11, then #227 |
| 6 | Seats and numbers without a subscription | the plan's numbers apply (`BIL-8` once plans exist) | production checks only with a subscription | no limit in practice today | **Apply** `zella_plan_limits_closed.sql` |
| 7 | Longest call comment | 10 minutes | a header comment says "20-minute call cap" | doc drift only; confirm the live setting | **Doc fix** and a read-only check |

Already resolved, no action: alerts were 70/90/100 in an older file and are 80/100 in production; Apex $1,099 and
1,750 minutes (P5) and minutes-only rollover (P7) are in the catalog as the owner decided.

---

## 5. Open pull requests that touch limits

Listed 5 Dec 2026 with `gh api repos/.../pulls?state=open` (REST); #230 and #237 were merged later that day.

| PR | State | What it does for limits |
|---|---|---|
| #227 `claude/plan-step-ui` | open | Core, Nova, Apex prices only from the price list (`PRICE_LOCKED`); Custom by approval; trial only by an approver; every discount approved. `tests/plan_step_guard`: 94 passed (its own report) |
| #230 `claude/onboarding-pack-90-days` | merged 5 Dec 2026 (built, not applied) | onboarding packs last 90 days (P9) |
| #237 `claude/messaging-safety-order` | merged 5 Dec 2026 (built, not applied) | the order of the message gate: plan gate, own sender, consent, contact window |
| #254 `claude/contact-window-test-clock` | draft | test only |
| #169 `claude/business-manage-ui` | open | shows "N of M numbers" and "N of M seats"; reads the limits |

**8 Dec 2026, built since:**

| PR | State | What it does for limits |
|---|---|---|
| #286 | merged; not applied | at most 2 call attempts per sequence (D-103) |
| #285 | open | at most 1 check-in per visit (D-104) |
| #287 | merged; applied 8 Dec 2026 (card 10; record in #745) | calls at the same time from the plan (D-105) |
| #289 | merged; applied 8 Dec 2026 (card 09; record in #745) | auto-reload cap from the plan (D-106) |
| #288 | open | makes `zella_plan_limits_closed.sql`, `zella_extra_number_capacity.sql` and `zella_stripe_plan_guard.sql` apply in deploy order |

No open PR builds texts per day, automation runs, CRM contacts, custom fields, knowledge size, AI voices, the
unprompted-messages part of the contact ceiling or the AI cost caps.

---

## 6. What to do, in order

1. **Apply** (each with its own approval, `NN-4`): `zella_pricing_v11.sql`, #227's `zella_plan_step_guard.sql`,
   `zella_plan_limits_closed.sql`, `zella_business_addons.sql`, `zella_extra_number_capacity.sql`, the locations chain,
   `zella_rollover_minutes_cap.sql`, `zella_pack_90_days.sql`, the email outbox. `docs/admin/DEPLOY_ORDER.md` sets the
   order.
2. **Build, small PRs:** (a) calls at the same time from the plan (**done 8 Dec**: #287, applied); (b) the contact
   ceiling with its defaults, capping attempts at 2 (**built**: #286, not applied) and check-ins at 1 (**#285, open**),
   and unprompted messages per day once D-38 is settled; (c) texts per day; (d) the auto-reload cap under the plan's
   (**done 8 Dec**: #289, applied; the plan's highest overall spending limit, REQ-BIL-01, is still not built);
   (e) AI cost caps per business and platform-wide with 80% alerts; (f) automation runs, CRM contacts, custom fields,
   knowledge words, AI voices.
3. **Switch** (owner, one at a time): `usage_enforcement.calls` (after a fallback number is set for every live
   business and a staging call), then email, then payments.

## 7. Decisions for the owner

**8 Dec 2026:** PL2, PL3, PL4 and PL7 are decided (D-103, D-105, D-106 and D-104, all 5 Dec 2026, each as recommended
below). PL1 is partly decided: D-103 and D-104 set two of its values; unprompted messages per day is still open (D-38).
PL5 and PL6 are still open. The options are kept below as they were asked.

**PL1. Contact ceiling values (D-38). Partly decided (D-103, D-104); unprompted messages per day still open.**
- A: keep `COM-4`'s defaults as the ceiling: 2 attempts, 1 message after each, 1 unprompted message a day, 1 check-in
  a visit.
- B: set other numbers.
- **Recommended: A.** They are already the written rule; we only need to enforce them.

**PL2. Missed-call callbacks tried 3 times today. Decided: A (D-103).**
- A: cap at 2 now, for every business.
- B: wait until the ceiling is built.
- **Recommended: A,** as part of the ceiling build (it is the rule already).

**PL3. Calls at the same time. Decided: A (D-105); Custom 20 until a Zella Voice owner sets it.**
- A: take it from the plan (Core 2, Nova 5, Apex 10, Custom 20).
- B: keep 10 for everyone until extra call lines are sold.
- **Recommended: A.** Customers get what they pay for, and the extra call line can be sold.

**PL4. Highest spending limit per plan. Decided: A (D-106); only a Zella Voice owner raises it for one business.**
- A: the price list's default spend cap is also the highest (Core $100, Nova $300, Apex $600).
- B: a separate, higher maximum per plan.
- **Recommended: A** until a business asks for more; Custom by contract.

**PL5. AI caps (`CST-2`).**
- A: one monthly cost cap per business per AI feature, by plan, plus a platform cap, with 80% alerts.
- B: keep today's two count caps and add the rest later.
- **Recommended: A** before any AI switch is turned on.

**PL6. Limits the price list doesn't state** (callbacks per period, lead-call sequences, AI messaging, AI drafts).
- A: no plan limit; only the contact ceiling and the AI cost caps apply.
- B: add them to the next price list version.
- **Recommended: A** for now; the ceiling and cost caps already protect customers and margin.

**PL7. Business setting "check-ins after every visit" (`all`). Decided: A (D-104).**
- A: remove the choice.
- B: keep it but cap it at the ceiling.
- **Recommended: A.** Simpler, and it matches `COM-4`.
