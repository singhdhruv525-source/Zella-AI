# Zella Voice admin dashboard: status of every screen (owner-reviewer, 5 Dec 2026, read only)

Sources: origin/main `812766f6` (`web/src/OwnerDashboard.jsx` NAVIGATION, `navigation/adminSections.js`, each page's
components), `scratchpad/DESIGN_SYSTEM.main.md`, `docs/admin/CONTROL_MAP.md` (G1 to G9), DECISIONS, the screen-team files,
and the 92 open PRs (`owner/open-prs.txt`). "On patterns" means the page uses the approved shell: TopTabs or
SectionLinks, `Popup`/ConfirmPopup, DataTable with Pager, PageHeader. No screen below has been through the full
screen-team loop (reviewer, design, UX, mock-up, build, post-check) and merged yet, so nothing is marked Done.

**Status words:** **Built** = merged on main, not yet reviewed by the screen team. **Pattern check** = merged but uses
few or none of the shared components. **In progress** = open PRs. **Not started** = no screen.

| # | Sidebar: section / page | Status | What is still missing for the owner to run every business from it |
|---|---|---|---|
| 1 | **Overview** | Built (Metric, Panel); not reviewed | The daily "needs the owner now" list (CONTROL_MAP): businesses stopped for non-payment, number requests waiting for an owner, invitations saved but not emailed, refunds to decide, failed messages, dead letters. |
| 2 | **Businesses / Businesses** (list) | Built (Filters); pattern check | Plan and usage against plan, "at risk" and "stopped" filters, last call. DataTable with Pager. |
| 3 | **Businesses / one business's page** (TopTabs: Overview, Calls, Automations, AI receptionist, Phone & integrations, People, Configuration, Billing, Support) | **In progress**, the #169 rebuild: R1 #401, R2 #602, R3 #603 (reviewer recheck done; 1 MUST open: clipped "Ask to release a number" at 1280); R4 #607 (backend); R5 #688, R6 #704, R7 #697, R10 #701 (reviewer MUSTs sent, fixes pending; design check to do); R8 #705 backend, mock-up approved by the designer, with the owner; R9 brief done (re-scoped to read only, D-163); R11 brief done (upgrade plus the CRM confirm, D-159 to D-161); R12 payment stop #671, #676, #679, #681, #682, #683, #691 | Ownership transfer (G4, SEC-18); the AI model per business (D-147, plan #282); business exports to the owner (D-88, #269); stopped businesses visible in the Billing tab's Needs attention (701.md). |
| 4 | **Businesses / Verification** | Built (Popup); not reviewed | Reviewer step not done. |
| 5 | **Industries / Industry configuration** | Built, on patterns (TopTabs, Popup) | The CRM design section per industry is **parked** until the admin is finished (owner, 5 Dec 2026). |
| 6 | **Industries / Modules & features** | Built; pattern check (no shared components) | Reviewer step not done. |
| 7 | **Plans and offers / Plans & subscriptions** | Built, on patterns (TopTabs: plans home, price list; plan step #227 merged) | The payments live switch screen (CONTROL_MAP §3); refund approval screen (payments v2 A12, not built); payments v2 itself waits for the owner (#689). |
| 8 | **Plans and offers / Offers & promotions** | Built (Popup); not reviewed | Reviewer step not done. |
| 9 | **AI and phone** (Today, Numbers, Receptionists, Calls, Quality, Providers, Switches) | Built, on patterns (PillNav, Popup); Numbers in progress (#401, #602, #603, #607, #266, #275) | AI model and voice defaults and per-business AI cost caps with an 80% alert (G3, AI-19, CST-2, D-147); texting registration status ("Not built yet" banner). |
| 10 | **Messaging** | Built (tabs, Popup); not reviewed | Contact policy: platform contact ceiling and contact-hours windows (G2, COM-3, COM-4; the hours are hard-coded in SQL). |
| 11 | **Operations / Platform operations** | Built; pattern check (no shared components) | Kill switch per feature and "one business first" (G1, INC-1); scheduled jobs on and off exist in `ScheduledJobs`, check they are reachable here. |
| 12 | **Operations / Automations** | Built (tabs, Popup); not reviewed | Reviewer step not done. |
| 13 | **Operations / Integrations** | Built (Metric); pattern check | Reviewer step not done. |
| 14 | **Support** | Built; **old modal**, not on the Popup pattern | Act as a business user (G7, SUP-2: only if the owner wants it); end support access (#274). |
| 15 | **Security / Security & abuse** | Built, on patterns (TopTabs, Popup) | Reviewer step not done. |
| 16 | **Security / Users & access** | Built (Popup); not reviewed | Quarterly access review of Zella Voice staff (G5, SEC-17). |
| 17 | **Security / Audit logs** | Built (Filters); pattern check (no DataTable or Pager) | Reviewer step not done. |
| 18 | **Settings** | Built, on patterns (TopTabs settings workspace) | Sub-processor register (G6, PRV-8); per-business privacy summary and reveal-with-reason everywhere (G9). |
| — | **Go-live control center** (G1, across Switches and Operations) | Partly built: AI and phone Switches (turn off, ask to stop, ask to turn on, message only) and ScheduledJobs | One place for every live switch, including `payments_live`, `payment_stop_live`, `auth_invite_emails_live` and the job groups, with dry-run counts and "one business first". |

## Recommended next admin screens, in order, one at a time

1. **Finish the business page (#3).** It is the screen the owner runs every business from, and most of it is already
   in PRs. Order: close R1 to R3 (one clipped button), then the fixes on R5, R6, R7, R10, then R8, R9 (read only),
   R11. Each goes through the full loop before the next starts. Ownership transfer (G4) comes after R11.
2. **Overview (#1): "needs the owner now".** Once the business page is done, the Overview should list what waits for
   the owner across all businesses. It is the owner's daily entry point.
3. **Go-live control center (G1).** One owner-only page for every live switch with dry-run counts and one business
   first. Nothing goes live safely without it (NN-3, ARC-8).
4. **Support (#14)** onto the Popup pattern, with end support access (#274); act-as only if the owner asks for it.
5. **Users & access (#16)** with the quarterly access review (G5).
6. **AI and phone (#9):** model and voice defaults and cost caps (G3, D-147).
7. **Messaging (#10):** contact policy (G2).
8. **Settings (#18):** sub-processor register (G6) and the privacy summary (G9).
9. **Pattern passes** on the pages that use few shared components: Businesses list, Modules, Platform operations,
   Integrations, Audit logs, then reviewer checks on Verification, Offers, Automations, Security & abuse.

Parked: `owner/crm-industry-design.md` (owner, 5 Dec 2026: admin first).
