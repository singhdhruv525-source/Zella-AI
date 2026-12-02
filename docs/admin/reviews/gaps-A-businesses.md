# Zella Voice admin, group A: what is still missing for the owner to run 1,000+ businesses (read only review, 2 Dec 2026)

**Reviewer role:** owner controls (senior admin, 30 years of SaaS back offices), acting as the Zella Voice owner.

**What I read (code only, no edits, nothing saved, no production):**

| Screen | Worktree and commit |
|---|---|
| Overview, Businesses desk, business page, Verification | `/home/user/wtvd` at `3f7edc2b` |
| Manage cards and their backend | `/home/user/wt-mgui` at `01e7d887`, plus `docs/admin/MANAGE_BACKEND.md` |
| Setup builder | `/home/user/wtsb` at `2b5269d0` |
| Time zones | `/home/user/wt-tz` at `ad89cf44`, plus `docs/admin/TIMEZONE_AUDIT.md` |

I also cross-checked the pricing and offers branches (`wt-pobe`, `wt-poui`, `wt-price`) and the industries branches
(`wt-ind`, `wt-indbe`). The point was to see where group A screens must line up with work built elsewhere.

**What I didn't do:**
- I didn't render the screens. The earlier audits already recorded headings and buttons in the browser.
- I didn't confirm deploy state. Almost everything below is "built, not applied", as `MANAGE_BACKEND.md` says.

**Earlier reports, cited and not repeated:** **OC** = `agents/owner-controls-review.md` (rows like OC-H2), **RA** =
`agents/run-business-audit.md`, **FC** = `agents/owner-feature-control.md`. **G1 to G9** = CONTROL_MAP gaps.
**Decisions** A1 to A4, E1 to E11, I1 to I5, P1 to P9 and O1 to O6 are in `docs/admin/OWNER_DECISIONS.md`.

**Legend.**
- **Pri:** Must (needed to run 1,000+ businesses safely), Should, Later.
- **Size:** S (a day or two), M (about a week), L (more).
- **Appr.:** Yes means it needs the owner's approval: production, money, live switches, real calls or texts, legal
  wording, or providers.
- **Layer:** BE (database or edge), FE (screen), or Both.

---

## 0. What has been built since the earlier audits (mark as done)

| Earlier item | State now | Evidence |
|---|---|---|
| OC-V1 Verification paging and exact totals | **Done** (built, not applied) | `wtvd/sql/zella_admin_documents.sql` `zella_admin_documents_page`, 25/50/100 a page, exact totals, tested at 1,000 businesses and 20,000 documents |
| OC-V2 Checklist stored with the decision | **Done** | `zella_admin_document_decide`: three checks required to verify, audit row in the same transaction |
| RA risk #9, document review race | **Done** | `p_expected_status` under row lock, `STALE` (`zella_admin_documents.sql:221-225`) |
| OC-V3 Age shown | **Done**, partly | `ageWords` and `ageTone` (`admin/verification.js`), "Oldest waiting since". No target and no alert (V-3 below) |
| OC-V6 "Ask for a new copy" sends `document_request` | **Done** | `VerificationDesk.jsx:233` |
| OC-P1 and W3, add a number through the order flow, with the plan limit | **Done on the business page** (still open in the builder) | `wt-mgui business/NumbersManage.jsx`: `business_limits`, "2 of 3 numbers", REQUEST (A1), a request while ordering is off (A4) |
| RA risk #1, silent number reassignment | **Done, partly** | `zella_admin_number_assign`: a transfer reason is required and both businesses get audit rows. One admin can still do it alone (B-2 below) |
| RA §2 #13, member role change and staff invite | **Done** | `PeopleManage.jsx`, `member_role_set` (expected role, `LAST_OWNER`, owner role for Zella Voice owners only), `member_invite` (bound to the email, 14 days, seats) |
| OC-B1, subscription state, grace end, what happens next | **Done** | `BillingState.jsx`, `billing_state`: read only at 3 days, paused at 5 (A3, P2) |
| RA §2 #14, Stripe plan change screen | **Done, as a dry run** | `plan_change_start`; "Recorded as a test" while payments are off |
| OC-R1, closed days in the admin | **Done** | `ClosedDaysCard.jsx`, `closures_list`, `closure_add` and `closure_remove`, in the business's time zone, overlaps refused (A2) |
| E11, cancellations from a database job | **Done**, partly | Commit `34ab4eb3`. The desk still calls `businesses_open` on every open (`BusinessesPage.jsx:56`) as a fallback |
| OC-W1, honest call preview in the builder | **Done** | `wizard/preview.js`, labelled "A sample, only from what you entered." |
| FC Q5, reminder times | **Done** | T1 to T4 in `wt-tz/sql/zella_reminder_times.sql` |
| FC Q5, business-local usage month | **Done** | T5 in `wt-tz/sql/zella_usage_month.sql` |
| Industry launch state (pilot, launched) and regulated flag | **Built**, but not used by business creation | `wt-indbe/sql/zella_admin_industries.sql:135`. Nothing in setup reads it (S-1 below) |

**Still open from earlier reports, confirmed in the newest code:**
- **OC-H4:** the suspend and cancel reason still says "optional". See `BusinessDetails.jsx` dialog, `Reason (optional, …)`.
- **OC-H2:** the Manage menu still holds only suspend, reactivate, cancel and undo.
- **OC-C1:** the Calls tab still sends `p_failed_only: false` and drops the failure reason (`CallsTab.jsx:19-37`).
- **RA risk #3:** the cancellation email is still a direct n8n POST (`wt-mgui …/index.ts:3021,3114`).
- **Still missing:** OC-M1 to M3 (Messages section, opt-out on the customer's behalf), OC-L1 (quiet line), OC-X4
  (incident scope) and OC-X6 (staff scopes).

---

## 1. Overview (`OwnerOverview.jsx`, `admin/spaces/*`)

### What works
- Every read has its own state: loading, failed, stale with "Showing what loaded at …", and "Not available" instead of a
  made-up 0 (`readState`, `staleNote`, `metric`). That is `UX-1` done right.
- "Needs you" comes from one database rule (`zella_admin_attention`, 15 kinds, each counted only for admins with that
  page's permission). Unknown kinds still show, in words. That is `NN-6` and `SEC-9` done right.
- The industry spaces count calls today in each business's own day (`DB-10`).
- Document events show only to admins who can open the Verification desk (E9).

### What to build or add

| # | What | Pri | Size | Appr. | Layer | Rules, evidence |
|---|---|---|---|---|---|---|
| OV-1 | **Count owner approvals in "Needs you":** discounts above 10% waiting (O2), plan upgrades waiting for the Stripe amount, Custom plan prices, price list drafts, and number orders where the asker can't approve their own. Approval rows (`discount_approvals`, `wt-pobe/sql/zella_plan_discount_rule.sql`) exist, but `zella_admin_attention` has no kind for them (same 15 kinds in `wt-pobe`). An approval nobody sees stalls a sale. | Must | S | No | Both | `DEC-1`, `UX-8`, O2 |
| OV-2 | **Payment trouble count:** past due, read only and paused for nonpayment, with the oldest first. `billing_state` works this out for one business; the Overview has nothing. | Must | S | No | Both | `BIL-6`, A3 |
| OV-3 | **Quiet lines** (OC-L1) as a "Needs you" kind. | Must | M | Yes (threshold, paging) | BE | P1, `OBS-2` |
| OV-4 | **Data subject requests due within 7 days or overdue** (RA §2 #4). | Should | S | No | Both | `PRV-5` |
| OV-5 | **Platform switches strip:** texting, email, calls, payments, number ordering and scheduled jobs, each on or off, with when it changed and who changed it. Today you must visit three pages to know whether anything can reach the real world. | Should | S | No (read only) | FE | `NN-3`, `ARC-8` |
| OV-6 | **"Blocked from going live" is unbounded** and comes from `overview_data`. Cap it, show "N more" and link to the desk's stalled filter (B-4). | Should | S | No | Both | `SCL-1` |
| OV-7 | **Trend lines:** calls, live businesses, and new businesses against the previous 30 days. Use plain "up 12% on the previous 30 days", never a colour alone. | Later | S | No | Both | `OBS-4`, `UX-14` |
| OV-8 | **Owner-only money line:** monthly recurring revenue after discounts, failed payments and refunds this month. Owner only (O3). | Later | M | No | Both | O3, `CST-3` |

### What an experienced admin would expect that nobody asked for
- **"Since you last looked":** a count of what changed since my last visit (went live, cancelled, failed payments). At
  1,000 businesses I read changes, not totals.
- **The "Needs you" age in words** (oldest 3 days) on every chip, not only a count. `oldest_at` is already returned
  and not shown.
- **A clear owner of each chip** (which role handles it). When the approver is away, someone else must see it.

---

## 2. Businesses desk (`BusinessesPage.jsx`, `admin/spaces/BusinessPreview.jsx`)

### What works
- One database read does the searching, filtering, sorting and paging, with exact totals
  (`zella_admin_businesses_page`, 25/50/100 a page).
- Stage chips have counts.
- The stale state keeps the last list with a warning.
- The legacy fallback says what it can't do.
- Nothing is chosen automatically (each preview read is an audited view, BIZ-22).
- Phone search matches digits however they are written.

### What to build or add

| # | What | Pri | Size | Appr. | Layer | Rules, evidence |
|---|---|---|---|---|---|---|
| B-1 | **The plan filter still offers Base and Pro.** The plans are Core, Nova, Apex and Custom. The edge and SQL also accept only `'base','pro','none'`. Use the tiers from `lib/tiers.js` (in `wt-poui`) in both places. Today, filtering by plan finds nothing for every v11 business. | Must | S | No | Both | `businessList.js:21`, `zella_admin_businesses_page.sql:50`, P5, O4, `NN-11` |
| B-2 | **Payment filter and saved views** (OC-L2, X1): past due, read only, paused for nonpayment, discount pending, cancelling this month, setup stalled more than 7 days, regulated industries. | Must (payment), Should (views) | S | No | Both | `BIL-6`, `UX-8` |
| B-3 | **Search by the business's Zella Voice number and by business ID.** Search matches `businesses.phone`, owner name and email, but not `phone_numbers.e164`. The most common support call is "my number X doesn't answer". | Must | S | No | BE | `zella_admin_businesses_page.sql:162-166`, `SUP-3` |
| B-4 | **Stalled setup filter and "waiting longest" sort** (OC-L3). | Should | S | No | Both | `SUP-4` |
| B-5 | **Filters and page kept in the address**, so a link to "Payment trouble, page 2" can be shared in a ticket. Today they live in component state. | Should | S | No | FE | `useBusinessList` |
| B-6 | **Export the list** (current filter, at most 10,000 rows, no contact details, audited, permission `businesses.export`). The owner and the accountant will ask on day one. | Should | M | No | Both | `PRV-3`, `DB-13` |
| B-7 | **Remove `businesses_open` from page open** once the E11 job is applied. A list read must not change businesses. | Should | S | Yes (deploy order) | FE | `BusinessesPage.jsx:56`, E11, `ARC-5` |
| B-8 | **Bulk actions** (OC-X2), limited to safe ones. | Later | M | Yes | Both | `DEC-1` |
| B-9 | **Preview: payment and last-answered-call tiles** (OC-L4). The vitals still show "Calls, all time". | Should | S | No | Both | `vitals.js:36-41` |

### What an experienced admin would expect that nobody asked for
- **A "duplicate or related businesses" hint:** same owner email, same phone, or same address across businesses. It
  catches both honest duplicates and someone collecting trials or numbers. The wizard checks duplicates at creation;
  the desk never shows it afterwards.
- **A column chooser and density setting** for people who live in the list all day. Keep the defaults.
- **"Assigned to me"** (OC-L5, X8) once staff own accounts.

---

## 3. Business page (`BusinessDetails.jsx`, `business/*`, including the after-setup Manage cards)

### What works
- Side rail with server-derived hints ("No owner", "No number", "No plan").
- The journey and next step are the same as the desk's preview (`ARC-7`).
- Every Manage card follows one honest contract:
  - "not available yet" versus error versus stale;
  - refusals say nothing changed;
  - a lost answer says "it isn't known whether this saved";
  - one key per dialog for retries (`BE-4`);
  - a reason of 5 to 300 characters, audited in the same transaction (`DB-13`).
- **Numbers:** a request, never a purchase (A1, A4); plan limit shown as used of limit; "not enforced until the
  subscription starts" said plainly.
- **People:** role change with expected role (`STALE`), last owner protected, owner role only for Zella Voice owners,
  and the second confirmation is a checkbox (`SEC-18`). The invite outcome never says "Invited" when the email failed
  (`BIZ-5`).
- **Billing:** state, grace end, what happens next and whether it happens automatically. The plan change is a dry run
  while payments are off (`ARC-8`). No card data (`NN-9`).
- **Closed days:** business time zone, overlaps refused, a lost-answer retry handled.

### What to build or add

**Header, Manage menu and lifecycle**

| # | What | Pri | Size | Appr. | Layer | Rules, evidence |
|---|---|---|---|---|---|---|
| P-1 | **Suspend and cancel need a reason** (OC-H4), in the database too: `zella_suspend_business` keeps `nullif(p_reason,'')`. | Must | S | Yes (apply) | Both | `SEC-18`, `DB-13` |
| P-2 | **Say what callers get before suspending.** The dialog says the AI receptionist stops. It must say whether calls go to the fallback number or are unanswered, and show that number. A suspension that silently drops calls breaks P1. | Must | S | No | Both | P1, `REL-3`, `UX-6` |
| P-3 | **Cancellation email through the outbox and `email_live`** (RA risk #3). Still a direct n8n POST. | Must | S | Yes | BE | `NN-3`, `ARC-4` |
| P-4 | **Cancellation date for yearly and prepaid plans.** The edge computes "end of their current month" for every business, which is wrong for a yearly plan paid in advance. Let the database decide from the billing period. Show "Cancels on … (end of the paid year)" and say whether a refund is owed. | Must | M | Yes (money, policy) | BE | `BIL-6`, P5, `NN-6`, Q3 |
| P-5 | **Complete the Manage menu** (OC-H2): export data, purge after cancellation, delete draft and, later, transfer ownership (G4). Keep destructive items apart. | Must (move), G4 Should | S each | G4 Yes | FE | `SUP-5`, `SEC-18` |
| P-6 | **Record on the business's side of every admin change**, in its app's activity, never as an email or text (`NN-3`). Covers closed day added, role changed, staff invited, number moved, plan change requested and pack granted. Today only Zella Voice's audit log has it, so the owner can't see "Zella Voice changed Maria to manager at your request on 2 Dec". | Should | M | No (record only); Yes for any email | Both | P5, `SUP-2`, `TEN-6` |

**Numbers**

| # | What | Pri | Size | Appr. | Layer | Rules, evidence |
|---|---|---|---|---|---|---|
| N-1 | **Moving a number between businesses needs a second Zella Voice person**, like number purchases (A1). Today one admin with `telephony.manage` moves it at once with a typed reason (`NumbersManage.jsx:86`). That is the classic number hijack: calls for one business go to another, with no recorded consent from the losing business. **Build:** a move request; approval by a second admin who didn't ask; the losing business's written consent recorded (ticket or document); a 24 hour hold unless the owner overrides. | Must | M | Yes (production, telephony) | Both | `NN-1`, `TEN-11`, `SEC-18`, `DEC-1` |
| N-2 | **Release a number from this business** (OC-P2) through the order flow's RELEASE, with "calls to this number stop being answered" said before confirming. | Should | S | Yes | FE | `NN-3`, `NN-10` |
| N-3 | **Show the add-on price** of an extra number (G8) beside "2 of 3 numbers", once the owner sets it. | Should | S | Yes (price) | FE | `BIL-1`, `BIL-8` |
| N-4 | **Show the business's verification state in the number order decision.** An unverified business asking for a second number is a spam signal. | Should | S | No | Both | `COM-10`, `SEC-21` |

**People**

| # | What | Pri | Size | Appr. | Layer | Rules, evidence |
|---|---|---|---|---|---|---|
| U-1 | **Ownership transfer** (G4). Today a Zella Voice owner can make anyone owner with one checkbox; that is a transfer in all but name. Build it as its own flow: proof from the current owner (or a documented exception), a 48 hour wait, a record to both people, and removal of the old owner only after. | Must | M | Yes | Both | `SEC-18`, `TEN-9`, `BIZ-9` |
| U-2 | **Offboard a member from the business page:** suspend exists; add "sign them out everywhere now" for a fired employee. | Should | S | No | Both | `SEC-9` |
| U-3 | **Invitation list with resend and cancel for staff invitations** (today only the owner invitation has them). | Should | S | No | Both | `SEC-19` |

**Billing**

| # | What | Pri | Size | Appr. | Layer | Rules, evidence |
|---|---|---|---|---|---|---|
| M-1 | **Free packs need a limit and an approver.** "Grant a pack … It isn't charged" lets any `billing.manage` admin give unlimited free minutes and texts, with a 5-character reason. A free pack is a 100% discount, so O2's 10% rule should cover it. **Build:** a monthly value cap per admin; above it, the owner approves; every grant counted in the money report. | Must | M | Yes (money) | Both | `OverviewCards.jsx:186-189`, O2, `BIL-1`, `BIZ-7` |
| M-2 | **Pack wording against P9.** The dialog says "added to this period's balances"; P9 says packs last 90 days from purchase. Use the database's expiry date in the words. | Must | S | No | FE | P9, `NN-11` |
| M-3 | **Plan change picks a price-list plan, not a saved version.** `PlanChangeDialog` lists this business's saved `business_plans` versions and still shows the `base` tier (`MANAGE_BACKEND.md` §3 example). Under O4, Core, Nova and Apex are locked to the price list. The choice should be: plan, monthly or yearly, then the discount in force (O1). Custom goes to the owner. | Must | M | Yes (money) | Both | O4, O1, `BIL-1` |
| M-4 | **Show the effective price:** list price, discount in force (who entered it, approved or pending) and the price after it. `zella_admin_effective_plan_price` exists in `wt-pobe`. Costs and margins are for the owner only (O3). | Must | S | No | FE | P3, O1 to O3, `DB-11` |
| M-5 | **Payments, refunds and disputes for this business** (OC-B2), and raise a refund (OC-B3). | Should | S, S | B3 Yes | FE | `BIL-2`, `BIL-10` |
| M-6 | **Limit warnings and rollover:** 80% and 100% reached, minutes carried over (P7, used first, one month) and packs with their expiry. Support's first billing question is "where did my minutes go?". | Should | M | No | Both | `BIL-5`, P7, P9 |
| M-7 | **Proration preview** before a mid-period upgrade (the amount Stripe will charge today). The upgrade already waits for the owner to confirm it; show it to the admin who asked too. | Should | S | No | FE | `UX-2`, `BIL-3` |

**AI receptionist and closed days**

| # | What | Pri | Size | Appr. | Layer | Rules, evidence |
|---|---|---|---|---|---|---|
| R-1 | **The receptionist reads closed days by the UTC date.** `zella_brain_context` drops a closure that ends today from 19:00 Eastern, so the AI says "we're open" on a closed evening. The admin card is right; the voice path is not. Compare with the business's local date. | Must | S | Yes (apply) | BE | P2, `NN-7`, `DB-10`, `wt-tz/docs/admin/TIMEZONE_AUDIT.md` §3 |
| R-2 | **Warn about bookings and reminders on the closed days** before adding them ("4 bookings fall on these days; their reminders still go"). Offer nothing automatic; the business decides. | Should | S | No | Both | P4, `COM-6` |
| R-3 | **Live notice** (OC-R2), knowledge items and status (RA §2 #5), knowledge gaps (OC-R4). | Must (knowledge), Should (notice) | M | No | Both | `AI-1`, `AI-23` |
| R-4 | **Changing the time zone of a live business:** warn and show what moves (opening hours, reminders, usage month). Recalculate waiting reminders as T4 does. | Should | S | No | Both | `DB-10`, T4, T5 |

**Calls, messages, automations, activity, support**

| # | What | Pri | Size | Appr. | Layer | Rules, evidence |
|---|---|---|---|---|---|---|
| C-1 | **Calls: failure reason, transfer result, "needs a person", a "Failed only" toggle and a call drawer** (OC-C1, C2). | Must | S | No | FE | `UX-1`, `AI-20` |
| C-2 | **"Is this line answering?" card** (OC-C3). | Must | M | No | Both | P1 |
| C-3 | **Fix "null in all":** the Calls description prints `data.callCount` even when the count wasn't read. | Should | S | No | FE | `CallsTab.jsx:24`, `UX-1` |
| C-4 | **Messages section with "stop it" actions and pause all** (OC-M1, M2, A1). | Must | M | No | Both | `AUT-4`, `INC-1` |
| C-5 | **Record an opt-out for a business's customer** (OC-M3, Q1). Still not built in any branch. | Must | M | Yes | Both | `NN-8` |
| C-6 | **Activity: filters, a date range and "open in Audit log"** (OC-AC1); show the reason on each row. | Should | S | No | FE | `DB-13` |
| C-7 | **Support: "New ticket for this business", already filled in** (OC-S1); a ticket as the reason for sensitive actions (OC-S2). | Should | S, M | No | Both | `SUP-1` |

### What an experienced admin would expect that nobody asked for
- **A "support summary" card at the top**, written for the person on the phone with the business:
  - live or not, and why;
  - last answered call;
  - number and forwarding state;
  - plan, minutes used and payment state;
  - open tickets;
  - the last 3 admin changes.

  Each line comes from reads the page already makes. It saves visits to six sections per call.
- **"Recently changed by Zella Voice"** with one-step undo where it is safe: re-add a removed closed day, reverse a
  role change while it is still `STALE`-safe, cancel an open plan change. Today every Manage action is forward only.
  The undo is a second audited action, never an edit of history.
- **A concurrency banner** when someone else changes the same business while you are on its page. The cards refuse
  stale writes (`STALE`); the page should also say "Ana changed People 2 minutes ago, refresh".
- **Reasons as a short pick list plus free text** ("Owner asked by phone", "Owner asked by email", "Ticket #…"). It
  makes 1,000 businesses' audit logs searchable, and Activity filters can then group them.

---

## 4. Verification desk (`admin/VerificationDesk.jsx`)

### What works
- Exact totals and paging; oldest first; age in words.
- An image preview by a 60 second recorded link; other files open alone; no download button.
- The checklist is required to verify, and a 10 to 500 character reason to reject.
- `STALE` and `REPLACED` refusals explain themselves. A lost answer claims neither outcome (`NN-11`).
- "Ask for a new copy" sends the request.
- A verified document can later be rejected with a reason, which is the undo path.

### What to build or add

| # | What | Pri | Size | Appr. | Layer | Rules, evidence |
|---|---|---|---|---|---|---|
| V-1 | **The uploader can't verify their own upload.** Admins upload documents in setup (`wizard/OwnerStep.jsx:67-76`, `uploaded_by` stored at `zella_owner_onboarding.sql:726`). `zella_admin_document_decide` never compares `reviewed_by` with `uploaded_by`. One person can create a business, upload a fake ID and verify it. Refuse with `SAME_PERSON`. | Must | S | Yes (apply) | BE | `SEC-18`, separation of duties |
| V-2 | **Second reviewer for regulated industries** (OC-V5), using `industries.regulated` from `wt-indbe`. | Should | M | Yes (policy, Q5) | Both | `BIZ-8`, I4 |
| V-3 | **Review target and alert:** a target (1 business day recommended), a "Past target" chip and an alert kind. Age is shown but nothing escalates. | Should | S | Yes (target) | Both | `OBS-2`, `SUP-4` |
| V-4 | **Claim a document** ("Reviewing: Ana", released after 15 minutes). `STALE` stops the overwrite, but two people still do the same work. | Should | S | No | Both | `DB-8` |
| V-5 | **Search and filter by business, industry and kind.** The read takes `businessId` only; at 1,000 businesses you look one up by name. | Should | S | No | Both | `SCL-1` |
| V-6 | **What revocation does to a live business.** Rejecting an owner ID that was verified after go-live leaves the business live. Raise an alert and put "identity no longer verified" on the business page; a person decides. | Should | S | No | BE | `SUP-4`, P6 |
| V-7 | **Expiry dates for licenses** (professional licence, tax registration): record the date at verification and remind 30 days before it lapses. "Current" is checked once and never again. | Later | M | Yes (policy) | Both | `BIZ-8` |

### What an experienced admin would expect that nobody asked for
- **Reviewer statistics:** per reviewer, decisions, average time and reject rate. They are for quality, not a
  league table. A reviewer who verifies everything in 5 seconds is a risk.
- **A short reject-reason list** ("Name doesn't match", "Expired", "Unreadable", "Wrong document"), so the owner's
  email is consistent and reports can group reasons.

---

## 5. Setup builder (`CreateBusinessWizard.jsx`, `wizard/*`)

### What works
- Rail grouped by journey, with step state from saved data only. Unsaved changes are guarded.
- A failed save says what saved.
- A creation key stops a retry making a second business. A duplicate check runs before the draft.
- The call preview is honest and labelled.
- Finish is blocked with reasons in fix order.
- The industry is locked after setup.

### What to build or add

| # | What | Pri | Size | Appr. | Layer | Rules, evidence |
|---|---|---|---|---|---|---|
| S-1 | **Launch gate on the industry picker and in the database:** a not-launched industry can't be chosen (refused in `zella_create_business_draft`). A pilot industry needs a recorded pilot reason. Regulated industries are refused until their legal review is recorded. `launch_state` and `regulated` exist (`wt-indbe`), but the picker lists every industry (`BusinessStep.jsx:34`). | Must | S | Yes (launch policy) | Both | `BIZ-8`, `BIZ-10`, I4, I5, L6 |
| S-2 | **Knowledge as real `knowledge_items` with a status** (FC S1), so the go-live check can pass from setup. | Must | M | No | Both | `AI-1`, `SUP-4` |
| S-3 | **The phone step creates a number request** (OC-W3, FC S2) with the plan limit, reusing `NumbersManage`'s dialog. Today it records only a choice and an area code. | Must | S | Yes | FE | `NN-3`, A1, A4 |
| S-4 | **Forwarding check and test call** (RA §2 #2). Still impossible anywhere, so the "test call passed" check can't pass. | Must | M | Yes (real calls) | Both | `COM-11`, `SUP-4` |
| S-5 | **Plan step from the price list with the discount** (O4, P3, O1, O2): merge `wt-poui`/`wt-pobe` `PlanStep`. A pending discount is shown as "waiting for the owner's approval", never as applied. | Must (merge) | S | Yes (money) | FE | O2, O4 |
| S-6 | **Confirm the owner's email before Finish sends the invitation.** Show it large with its domain and ask to type it again, or show a "check this address" step. A typo invites a stranger into the business's workspace. | Must | S | No | FE | `NN-1`, `SEC-19` |
| S-7 | **One go-live count.** The builder counts its own review rows ("x of 10 checks done", `CreateBusinessWizard.jsx:726`); the business page counts the server's report ("x of 14"). Two numbers for one fact break `UX-1` and `ARC-7`. Use `zella_business_readiness` in both. | Should | S | No | FE | OC-W4 |
| S-8 | **Closed days in Hours** (OC-W2), reusing `ClosedDaysCard`'s rules. | Should | S | No | FE | P2 |
| S-9 | **Abandoned drafts:** a draft untouched for 30 days shows on the Overview, and a person deletes or resumes it. Never auto-delete. | Should | S | No | Both | `SUP-4`, `PRV-1` |
| S-10 | **Who owns this onboarding and a target go-live date** (OC-W5). | Later | S | Yes | Both | `SUP-4` |

### What an experienced admin would expect that nobody asked for
- **Templates per industry for the setup itself:** a "copy from a similar business" option for hours, services and
  FAQs, never customer data, same industry only (`TEN-8`). At 1,000 businesses, setup speed is the cost driver.
- **A setup checklist the owner can see** in their own app ("Zella Voice is setting up your receptionist: 6 of 9
  done"). It is a record, not an email (`NN-3`), and it cuts "where are we?" tickets.

---

## 6. Lifecycle checklist across group A (the gaps that span screens)

| Lifecycle point | State | Gap and item |
|---|---|---|
| Create | Good | Launch gate S-1; email confirm S-6 |
| Find at 1,000+ | Good paging | Number search B-3; payment filter B-2; address-kept filters B-5; desk search V-5 |
| Change later, versions, scheduling | Partial | Plan versions are per business, not the price list (M-3). Industry versions are accepted per business (I1 to I3; not on the business page yet: show "Industry update waiting, accept by …") |
| Pause or retire | Partial | No pause by design (D-25); suspend says nothing of callers (P-2); yearly cancel date (P-4) |
| Undo a mistake | Weak | Manage actions are forward only. Add the safe undos (section 3 "expect") |
| Who it affects, and notices | Weak | No record on the business's side (P-6); no incident scope (OC-X4) |
| Approvals and the approver away | **Gap** | Number orders need "a Zella Voice owner who didn't ask" (A1). With one owner account, the owner's own requests can never be approved, and every approval stops when the owner is away. Discounts above 10% (O2) and Custom prices wait for the owner with no expiry, no reminder and no deputy. See Q1 |
| Permissions and separation of duties | Partial | Uploader verifies own document (V-1); one-person number move (N-1); free packs (M-1); staff scopes (OC-X6) |
| Audit before and after | Good for the new actions | Suspend and cancel still allow an empty reason (P-1); the cancel email is outside the audit (P-3) |
| Exports and honest reports | Weak | No list export (B-6); free packs not in money reports (M-1) |
| Fraud and abuse | Gaps | V-1, N-1, M-1; related businesses (section 2 "expect"); number requests from unverified businesses (N-4) |
| Time zones, currency, mid-period | Partial | Closed days UTC in the voice path (R-1); time zone change (R-4); proration preview (M-7); currency is USD only at launch (`BIZ-8`), shown with code |
| Refunds, failed payments | Partial | State is shown (B1 done); refunds and disputes per business (M-5); payment filter (B-2) |
| Empty, error, stale | Good | "null in all" (C-3) |
| What support needs | Weak | Support summary card; number search; Messages section; calls failure reason |

---

## 7. Top 10 Must items, in build order

1. **V-1:** the uploader can't verify their own document (S, BE).
2. **N-1:** moving a number needs a second person and the losing business's recorded consent (M, Both, Yes).
3. **M-1 and M-2:** free packs capped, owner approval above the cap, wording per P9 (M, Both, Yes).
4. **S-1:** industry launch gate in the picker and the database (S, Both, Yes).
5. **R-1:** the receptionist reads closed days in the business's own date (S, BE, Yes).
6. **B-1 and M-3 and M-4:** Core, Nova, Apex and Custom everywhere (desk filter, plan change, effective price) (M, Both).
7. **OV-1 and OV-2:** owner approvals and payment trouble in "Needs you" (S, Both).
8. **P-1, P-2 and P-3:** required reasons; say what callers get when suspended; cancel email through the outbox (S, Both, Yes).
9. **C-1, C-2 and B-3:** why a call failed, the line check, and search by Zella Voice number (S to M).
10. **S-6 and U-1:** confirm the owner's email before inviting; ownership transfer as its own flow (S + M).

These come next, still Must but already in earlier reports:
- C-4 and C-5 (Messages section, opt-out on the customer's behalf);
- S-2 to S-4 (knowledge, number request and test call in setup);
- P-4 (yearly cancel date);
- OV-3 (quiet line).

---

## 8. Questions for the owner, each with a recommendation

1. **Approver away.** Number orders need a Zella Voice owner who didn't ask (A1). Discounts above 10% (O2) and Custom
   prices need you.
   - What happens when you are the one asking, or you are away?
   - *Recommended:* name a second approver (a deputy) with the `zella_owner` permission for approvals only. Pending
     approvals remind the asker and you after 2 working days and expire after 14, recorded as expired, never approved
     by default.
2. **Moving a number between businesses (N-1).** Should it need a second person and the losing business's written
   consent?
   - *Recommended:* yes to both, with a 24 hour hold you can override. Calls are the product. A wrong move sends one
     business's customers to another.
3. **Cancelling a yearly plan (P-4).** Does it end at the end of the paid year, or at the end of the month with a
   refund?
   - *Recommended:* at the end of the paid year, with no automatic refund. A refund is your decision, per business,
     through the refund flow.
4. **Free packs (M-1).** How much may an admin give without you?
   - *Recommended:* a goodwill limit of $50 of list value per business per month and $500 per admin per month. Above
     that, you approve. Every grant appears in the monthly money report.
5. **Verification for regulated industries (V-2, V-3).** Should there be a second reviewer, and what review target?
   - *Recommended:* a second reviewer for the I4 list, and a 1 business day target with an alert after it.
6. **Suspension and callers (P-2).** While a business is suspended, should calls go to its fallback number, or should
   the receptionist answer with "this business can't take calls right now"?
   - *Recommended:* the fallback number when one is set. Otherwise the receptionist answers with that line and takes
     no booking. Never leave calls unanswered (P1).
7. **Records to the business of Zella Voice's changes (P-6).** Should every admin change on a business show in that
   business's own activity?
   - *Recommended:* yes, in the app only, with who (role, not name), what and the reason. Email needs your approval
     per kind.
8. **Ownership transfer (U-1).** What proof do you accept?
   - *Recommended:* a request from the current owner's signed-in account. When they can't sign in, a documented
     exception: ID matching the verified owner ID, a ticket, your approval and a 48 hour wait.
9. **List export (B-6).** Who may export the businesses list?
   - *Recommended:* a new `businesses.export` permission, owner and admins only. No contact details, every export
     audited.
