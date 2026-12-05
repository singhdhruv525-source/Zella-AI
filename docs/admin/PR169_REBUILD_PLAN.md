# Plan: rebuild #169 as small pull requests

Owner decision, 5 Dec 2026: PR #169 ("Run a business after setup: numbers, people, billing, closed days", branch
`claude/business-manage-ui`) is too far behind `main` to merge (18 conflicting files, and some screens it edits no
longer exist). Its features are rebuilt on current `main` as small pull requests, one feature each. The owner closes
#169 afterwards. Nothing here is built yet; this file is the plan only.

Read for this plan: #169's diff (87 files, 11 migrations), its description, its 50 review threads (49 resolved, 1
open) and its tests; `main` at `bcc1d044`.

## 1. What #169 adds, and what `main` has today

| # | Feature in #169 | What `main` has today | What is still missing |
|---|---|---|---|
| 1 | **Number and seat limits** on the business page: "N of M numbers on the plan", "N of M seats" (`zella_admin_business_limits`) | `zella_plan_limit_state` (`sql/zella_plan_limits_closed.sql`, with paid extra numbers from `sql/zella_extra_number_capacity.sql`, R8; both built, not applied). It returns the limit the database really enforces, but only to business members and admins with `billing.view`, and no admin screen shows it. | An admin read with `businesses.view` that gives the same numbers (one rule, `ARC-7`), plus open number requests and open invitations, shown on the Phone and People tabs. #169's own count (`no_limit` when no plan) is older than `main`'s rule and is not reused. |
| 2 | **Assigning a number** as a database rule (`zella_admin_number_assign`), a guard so nothing else can move a number between businesses (`zella_number_move_guard`), and a per-business lock so two adds at once can't both pass the limit (`zella_number_capacity_lock`). Moving a number with a typed "transfer reason". | Assigning exists twice: AI & phone, Numbers, "Assign a number", and the business page's Phone numbers card, whose button opens that same dialog (`/ai-phone/numbers?assign=<id>`). Both call the edge action `number_assign`, which writes `business_phone_numbers` directly. Moving a number to another business is the approved number move (`sql/zella_number_moves.sql`, AA14: the losing business's consent, the owner or the partner approves, a 24 hour hold; built, not applied), and `number_assign` refuses a move. Open drafts: #266 (released numbers, D-89) and #275 (a business can stop a move, D-93). | The rule still lives in the edge function (`ARC-2`, `NN-6`): a database function for assign and edit. Nothing in the database stops a direct write from moving a number (only `zella_number_move_complete` should). Two adds at the same moment can both pass the plan limit. **Dropped:** #169's "transfer reason" move, replaced by number moves (AA14). |
| 3 | **Number requests while ordering is off** (owner decision A4, 1 Dec 2026) and the confirm word **REQUEST** instead of BUY (A1). The claim refuses `ORDERS_OFF` in the database. | `number_order_request` is refused while ordering is off or the provider keys are missing; the word is BUY. Approvals belong to the owner or the partner, checked in the database (`sql/zella_number_order_approvers.sql`, D-80, AP4; built, not applied). The claim checks the switch only in the edge. | All of it. The md5 guards are taken from `main`'s `zella_number_order_approvers.sql` versions, not #169's. |
| 4 | **Cancelling an approved order** that was never claimed (owner decision 3 Dec 2026). | `zella_number_order_cancel` cancels requested orders only (the requester, the owner or the partner). An approved order that was never claimed (ordering switched off between approval and claim, or the edge stopped) has no way out. | All of it, with "a Zella Voice owner" as `zella_platform_is_approver` (D-80), not the `zella_owner` role #169 checks (the comment on #169 from #247). |
| 5 | **Release expiry**: a release request nobody decides frees its number after 7 days while ordering isn't live, by a job created switched off. The edge reports whether the provider keys are set (`number_orders_connected`, believed for 24 hours). | Nothing. A release request holds its number until someone decides it, and nobody can decide while ordering is off. | All of it. **One review thread on #169 is still open** (CodeRabbit on `providers.ts`): a failed "keys removed" report, or keys removed while nobody opens the page, can stop expiry, and a 24 hour freshness rule can also expire a release while ordering really is live. Needs an owner choice (question Q3). |
| 6 | **Member roles**: change a member's role from the business page (expected role, STALE refused, the last owner kept) (`zella_admin_member_set_role`). | Deactivate, reactivate and reset two step sign in (`sql/zella_business_member_admin.sql`, applied), the owner invitation's Resend and Cancel. No role change. | Role change. #169 checks the `zella_owner` role; it must use `zella_platform_is_approver` (D-80). Making or removing a business owner needs an owner answer (Q4). |
| 7 | **Staff invitations from the admin**: invite a staff member (`zella_admin_staff_invite`), Send again and Cancel (`sql/zella_admin_staff_invite_manage.sql`), with "N of M seats". | Only the business app invites staff. The admin page can't invite, resend or cancel a staff invitation. | All of it. It sends real email, so it waits for item 8. |
| 8 | **Invitation emails switch** `auth_invite_emails_live` (off by default; owner only; while off every invitation is saved and no email is sent, with a dry run in the business's activity). | No switch. `staff-invite` and the owner invitation (`owner-provision-business`) call Supabase Auth's invitation email directly. `main` now has one live switch system (`sql/zella_live_switches.sql`, D2 and R2: one person turns a switch off, two people turn it on; built, not applied). | The switch, joined to `main`'s live switch list rather than #169's owner-only toggle (Q2). Which invitations it covers is Q2 too. |
| 9 | **Billing panels**: plan, status, period, renewal, grace end, next steps (`zella_admin_billing_state`); "Change plan" by version (`zella_admin_plan_change_request`, `zella_admin_plan_version_ids`). | The Billing tab from the approved mock-up MA5 (`sql/zella_billing_tab_reads.sql`, built, not applied): standing, stage dates, owed, plan and discount, lines, card brand and last 4, payments, timeline. "Change plan" opens the plan step. Owner, 4 Dec 2026: a business paying through Stripe changes plan by picking a catalog plan, built in its own later pull request. | **Nothing from #169.** The billing state panel is covered by MA5; the version-based plan change is replaced by the owner's catalog-plan decision (Q6 asks only to confirm). |
| 10 | **Read only for non-payment** (A3: warnings, then read only, then suspension; `sql/zella_billing_read_only.sql`, a trigger on eight CRM tables). | `BIL-6` changed on 4 Dec 2026 (D-63): a failed plan payment stops everything at once. But two built, not applied files on `main` still point to #169's read only function: `zella_billing_tab_reads.sql` (shows "Read only" only when that function exists) and `zella_email_read_only.sql` (requires it, so it can never be applied without it). | Not rebuilt as it was: it contradicts D-63. What happens to the two files that point to it is Q1. |
| 11 | **Closed days** from the admin page (list, add, remove, with a reason; one shared rule `zella_closure_check`: the business's own today, no overlap, at most 366 days). The business app's add uses the same rule, so overlaps are refused there too. | The business app adds and removes closed days (`zella_add_business_closure`; `sql/zella_business_clock.sql` replaces it so "today" is the business's own, built, not applied). Locations keep their own closed days as a location setting (Locations tab). The admin page can't see or change closed days. | All of it, guarded against `zella_business_clock.sql`'s version of the add. Overlaps refused in the business app is Q5. |

Also in #169 and not rebuilt: the "N of M numbers" request button on the old page layout, `ManageParts.jsx`,
`useManageRead.js` and `businessManage.test.mjs` (old screens). The new pull requests use today's components
(`web/src/business/shared.jsx`, the one pop-up `ui/ConfirmPopup`, top tabs MA6).

## 2. The small pull requests, in order

Every pull request starts from `origin/main`, test first (`QA-3`), and follows the migration conventions: a read
committed check, the `zella_schema_change` lock (`zella_billing_chain` for billing files), md5 guards against what
`main`'s files produce, an exact rollback in `sql/rollback/`, never editing an applied file. Every new function gets a
cross-business test and a wrong-role test (`TEN-7`, `TEN-15`). Docs in the same pull request: `SCHEMA_STATUS`,
`ARCHITECTURE`, `PRODUCT`, `MEMORY`, `DEPLOY_ORDER`. Nothing is applied, deployed or switched on. Admin screens get
360 px and 1280 px screenshots from the real app; CRM screens get functional fixes only.

| PR | Scope | Files | Tests | Needs first |
|---|---|---|---|---|
| **R1. Number requests while ordering is off** (item 3) | A request is recorded while ordering is off; its answer adds `ordering_enabled`; `zella_number_order_claim` refuses `ORDERS_OFF` in the database (`ARC-8`). Confirm word REQUEST (A1). The screen says nothing is bought until ordering is on and an owner or the partner approves. | `sql/zella_number_order_requests_off.sql` + rollback; `owner-provision-business/providers.ts`; `web/src/admin/ProviderOrders.jsx`, `web/src/admin/numberOrders.js` | `tests/number_orders_off/run.sh`; `providers_test.ts`; `web/tests/numberOrders.test.mjs` | `zella_number_order_approvers.sql` (md5 from `main`) |
| **R2. Cancel an approved order** (item 4) | `zella_number_order_cancel_approved(actor, order, reason)`, server only, the owner or the partner (`zella_platform_is_approver`), reason 10 to 300 characters, refused once claimed, audited. "Cancel approved order" on AI & phone, Numbers. | new SQL + rollback; `providers.ts`; `ProviderOrders.jsx`, `numberOrders.js` | `tests/number_order_cancel_approved/run.sh` (with the partner allowed, an admin refused); Deno; web unit | R1 (same files) |
| **R3. Release requests expire** (item 5) | `zella_number_release_expire_due(limit)` and the job `zella_number_release_expiry`, created switched off. When ordering counts as "live" follows Q3. | new SQL + rollback; `providers.ts` only if Q3 keeps the key report | `tests/number_release_expiry/run.sh` (batch limit, `SKIP LOCKED`, purchases untouched, job off) | R1 |
| **R4. Assigning a number is a database rule** (item 2) | `zella_admin_number_assign` (telephony.manage, two step sign in; new or same business only; a number of another business answers "use a number move"); `number_assign` calls it, never writes the table; a guard trigger lets only `zella_number_move_complete` change a number's business; a per-business lock before the plan limit check. | new SQL + rollback (and a marked change to `zella_number_move_complete`, md5 from `main`); `owner-provision-business/settings.ts` | `tests/admin_numbers/run.sh` (direct move refused, a number move still works, two adds at once); `numbers_test.ts` | `zella_number_moves.sql`; check against #266 and #275 at build time |
| **R5. Limits on the business page** (item 1) | `zella_admin_business_limits(business)` (businesses.view, two step sign in): the numbers and seats `zella_plan_limit_state` gives, from one internal function both call, plus open number requests and open invitations. Phone tab: "N of M numbers", open requests, "Request a number" (the R1 dialog with the business filled in) next to the existing Assign link. People tab: "N of M seats". "Not known" when the read fails, never 0. | new SQL + rollback; `owner-provision-business` (read action); `web/src/business/PhoneTab.jsx`, `OverviewCards.jsx`, `PeopleTab.jsx` | `tests/admin_business_limits/run.sh` (a saved plan without a value is 0, paid extras count, other business refused); web unit; screenshots | `zella_plan_limits_closed.sql`, `zella_extra_number_capacity.sql`; R1 for the button |
| **R6. Invitation emails switch** (item 8) | `auth_invite_emails_live`, off, in `main`'s live switch list (Q2); `zella_invite_email_gate(invitation, actor)`, server only, records a dry run when off. The senders (Q2) ask it before calling Auth and never send while off. | new SQL + rollback; `staff-invite/` (deps, logic); `owner-provision-business` if Q2 includes owner invitations; `web/src/copy/liveSwitches.js` | `tests/invite_emails_switch/run.sh`; `staff-invite` Deno; `liveSwitches.test.mjs` | `zella_live_switches.sql` |
| **R7. Change a member's role** (item 6) | `zella_admin_member_set_role` (businesses.manage, two step sign in, expected role, STALE, NO_CHANGE, holds the business row, audited); owner role per Q4. People tab: "Change role" with the one pop-up. | new SQL + rollback; `owner-provision-business/detail.ts`; `web/src/business/PeopleTab.jsx`, `people.js` | `tests/admin_members/run.sh`; Deno; web unit; screenshots | `zella_partner_equal_owner.sql` (for owner checks) |
| **R8. Staff invitations from the admin** (item 7) | Invite a staff member; Send again and Cancel for staff invitations; the same limits as the business app (14 days, 20 an hour and 60 a day, seats, one open invitation per email); every email through R6's gate; the finalizer server only. | `sql/zella_admin_staff_invite.sql`, `sql/zella_admin_staff_invite_manage.sql` + rollbacks; `staff-invite` (admin mode); `detail.ts`; `PeopleTab.jsx` | `tests/admin_staff_invite/run.sh`, `tests/admin_staff_invite_manage/run.sh`; Deno; web unit; screenshots | R6, R7 |
| **R9. Closed days from the admin page** (item 11) | `zella_closure_check` (one rule), `zella_admin_closures(business, page)`, `zella_admin_closure_add`, `zella_admin_closure_remove` (businesses.manage, two step sign in, a reason, audited); the business app's add uses the same rule (Q5). A "Closed days" card on the AI receptionist tab beside hours; location closed days stay on the Locations tab. The business app's hours page only gets the words for the new refusal (functional fix). | new SQL + rollback (md5 against `zella_business_clock.sql`'s add); `owner-provision-business`; `web/src/business/ReceptionistTab.jsx` + a card; `web/src/BusinessHours.jsx` (error words only) | `tests/admin_closures/run.sh` (business time zone at day edges, overlap, two adds at once, other business refused); web unit; screenshots | `zella_business_clock.sql` |
| **R10. Retire the read only stage** (item 10), only if Q1 says so | Remove the read only branch from the built, not applied `zella_billing_tab_reads.sql` and retire `zella_email_read_only.sql`, so nothing points to a function that will not exist; docs say D-63. | those two files and their rollbacks and tests; docs | `tests/billing_tab_reads/run.sh`; `tests/waiting_emails/run.sh` | Q1 |

R1 to R3 touch the same edge file and screen, so they go in that order. R4 to R9 are independent of each other except
where the table says. Each is reported as "NEEDS FINAL REVIEW at <sha>".

## 3. Questions for the owner

**Q1. Read only for non-payment (A3) against D-63.** On 4 Dec you decided that a failed plan payment stops everything at
once (`BIL-6` changed). #169's read only stage was built for the old grace policy. Two built, not applied files on
`main` still expect it.
- A. Drop the read only stage, and remove the references in those two files (R10). *Recommended: it matches D-63 and
  removes dead paths.*
- B. Keep read only as a short stage before the stop. This changes D-63 again.
- C. Leave the two files as they are for now (one of them can then never be applied).

**Q2. The invitation emails switch.** Today invitation emails go to real addresses with no switch (`NN-3`, `ARC-8`).
- Who switches it: A. it joins the live switch list on `main` (one person turns it off, two people turn it on, like every
  other live switch). *Recommended: one system for every switch.* B. Only a Zella Voice owner, as #169 built it.
- What it covers: A. every invitation email, staff and business owner. *Recommended: the owner invitation is a real email
  too.* B. Staff invitations only, as #169.
- At apply: it is added switched off, so no invitation email is sent until it is switched on. If production sends
  owner invitations today, turning it on is a separate approval right after the apply. Please confirm.

**Q3. When a release request may expire.** The open review thread on #169 shows that "the provider keys were reported
set in the last 24 hours" can be wrong both ways: a failed report can keep a hold, and a quiet day can expire a release
while ordering is live.
- A. Expire only while the switch `number_orders_enabled` is off. While it is on and a key is missing, the hold stays,
  the page says "not connected", and turning the switch off lets the expiry run. *Recommended: the database decides from
  its own data, no extra report.*
- B. Keep #169's key report with the 24 hour rule.
- C. Never expire on its own; a person cancels it.

**Q4. Making or removing a business owner from the admin page.** Ownership transfer (G4) is still open.
- A. Role change covers admin, manager, staff and viewer only; owner changes wait for G4. *Recommended.*
- B. As #169: either Zella Voice owner may make or remove a business owner (never the last one), with a reason and a
  second confirmation (`SEC-18`).

**Q5. Overlapping closed days in the business app.** With one shared rule (`ARC-7`), the business app also refuses a
closed day that overlaps one already there.
- A. Yes, one rule everywhere. *Recommended.*
- B. Only the admin page refuses overlaps.

**Q6. Changing plan from the admin page.** #169's version-based plan change is not rebuilt: your 4 Dec decision says a
Stripe business picks a catalog plan, in its own later pull request. Please confirm that it is not part of this rebuild.

## 4. Not changed by this plan

#169's branch is not touched and no pull request is closed. Nothing is applied, deployed, sent or switched on.
