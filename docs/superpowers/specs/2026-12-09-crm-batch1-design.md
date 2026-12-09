# CRM redesign batch 1: Today, Inbox and Callbacks, industry by industry

Date: 9 Dec 2026. Batch 1 of `2026-12-09-crm-redesign-design.md` ("Batches", item 1). Owner, 9 Dec: "start working on
crm frontend industry wise" and "step by step every page organise it". So the batch goes one page at a time: Today
first (this section), then Inbox, then Callbacks (Calendar, Dispatch and Recurring visits sit under Today in the new
menu), each with its own mock-up and approval (D-227).

Every card and figure below reads a Zella Voice feature that already exists (`crm-feature-map.md`). Nothing is invented:
no new table, column, function or capability. A page or figure shows only where the business's capabilities
(`zella_capabilities`) and the person's role allow it, and every word comes from the business's terms (`makeTerm`).

## Today

Where it lives: `web/src/crm/todayLayout.js` (pure: the families, the order and the words; tested over 28 industries x
5 roles in `web/tests/todayLayout.test.mjs`), `web/src/crm/TodayParts.jsx` (the jobs and callbacks cards),
`web/src/crm/useTodayExtras.js` (their reads) and `web/src/BusinessToday.jsx`. Shown in the development preview with
`/app/preview?industry=<slug>&menu=new`; the live menu keeps today's Today until the owner merges.

### Families: what Today leads with

| Family | Industries | First figures (in order) | Day list | Then | Header actions | Why it suits them |
| --- | --- | --- | --- | --- | --- | --- |
| Field service | hvac, plumbing, electrical, home-services, cleaning-services, pest-control, landscaping-lawn-care, property-management | Jobs today (their job word: "HVAC jobs today"), Unassigned, Callbacks due, Missed calls, Leads today, AI answered calls | Today's jobs from the dispatch board: time, customer and job, technician, job state (Unassigned, Assigned, On the way, On site, Completed, Needs a return visit), where; tabs All, Unassigned, In progress, Completed, Needs a return visit | Which property (bookings missing their record), Callbacks due, AI receptionist activity, Open work (Equipment, Service agreements), Follow ups, Upcoming service calls, Calls this week | New service call (primary), Add lead | The morning question is "who is going where, and is anyone without a technician". A missed call is a lost job, so callbacks and missed calls come before leads. |
| Health | dental, healthcare, pet-care-veterinary | Appointments today, Checked in (of the day's total), Callbacks due, New patients today, Missed calls, On the waitlist | Today's appointments with Checked in as the arrival word | Which pet (vet), Callbacks due, Follow ups, Open work (Recalls, Refill requests), AI receptionist activity, Upcoming appointments, Calls this week. No "Top patients" | New appointment (primary), Add new patient | The front desk runs on the schedule and arrivals; recalls and callbacks are the follow-up work. Ranking patients by visits doesn't fit a clinic, so that card is left out. |
| Hospitality | restaurant, hospitality | Reservations today, Total guests, On the waitlist (restaurant), Seated or Checked in, Missed calls, AI answered calls | Today's reservations with party size and table | Table layout (live floor plan, restaurants with Tables on), AI receptionist activity, Top guests (regulars), Upcoming reservations, Callbacks due, Follow ups, Calls this week | New reservation (primary), Seat a walk in (restaurant) | Service is about covers and seating: how many people, where they sit, who is waiting. Regular guests matter, so Top guests stays near the top. |
| Beauty and wellness | beauty-salon, spa-wellness | Appointments today, Arrived, Leads today, On the waitlist, Missed calls, AI answered calls | Today's appointments with the stylist (therapist) first in each phone row | Top clients, AI receptionist activity, Upcoming appointments, Callbacks due, Follow ups, Open work (Memberships), Calls this week | New appointment (primary), Add a walk in | The chair is the unit of work: who is with which stylist, and regulars who rebook. Walk ins are common. |
| Fitness and learning | fitness, education, childcare | Sessions today (their word: Training sessions, Sessions, Tours), Checked in (where check ins are on), Leads today, Callbacks due, Missed calls, AI answered calls | Today's sessions or tours | Upcoming, AI receptionist activity, Callbacks due, Follow ups, Open work (Memberships, Enrollments), Calls this week | New session (primary), Add lead | Trials, tours and enquiries turn into members or students, so leads sit right after the day's sessions. The Classes page is a gap in the map, so no class card is drawn. |
| Advisory | legal, financial-services, insurance, professional-services, real-estate, travel, photography-events | Leads today, Callbacks due, Consultations today, Open work, Missed calls, AI answered calls | Today's consultations (viewings, bookings), across the page after the two cards above it | Callbacks due and Open work (Matters, Policies, Deals) side by side first, then the day's consultations, Follow ups, AI receptionist activity, Upcoming, Calls this week | Add lead (primary), New consultation | New enquiries and promised call backs win the client; the day has few appointments and the ongoing matters are the real work. |
| Automotive | automotive | Service appointments today, Dropped off, Open work, Callbacks due, Missed calls, Leads today | Today's service appointments, Dropped off as the arrival word | Which vehicle, Open work (Repair orders, Loaner cars), Callbacks due, AI receptionist activity, Follow ups, Calls this week | New service appointment (primary), Add a walk in | The shop day is drop offs and open repair orders; walk ins are common. |
| Commerce | ecommerce | Callbacks due, Open work, Leads today, Missed calls, AI answered calls, Spam | None (no bookings: scheduling is off) | Callbacks due and Follow ups side by side, then Open work across the page (Orders, Returns, Support cases), AI receptionist activity, Calls this week | Add lead (primary), New callback | A shop without bookings works from call backs ("Call back" is its booking word) and open orders and returns. The Orders page is a gap, so Today links to the records instead. |
| General | other | Appointments today, Arrived, Leads today, Callbacks due, Missed calls, AI answered calls | Today's appointments | AI receptionist activity, Callbacks due, Follow ups, Open work, Upcoming, Top customers, Calls this week | New appointment (primary), Add lead | A balanced day for any business. |

Rules that hold for every family:

- At most six figures. Spam is the sixth only where it fits and only for owners, admins and managers (as today).
- Jobs and Unassigned show only where dispatch is on (`capabilityRequired`, as in the menu); Checked in only with check
  ins; On the waitlist only with the waitlist; Total guests only for restaurants and hospitality; Table layout only with
  Tables on; booking figures and cards only with scheduling. A business that switched dispatch off gets its bookings.
- Viewers get no header actions.
- The "connect" placeholders (Revenue, Orders, Reviews "once connected") are left out of the redesign: they describe
  features Zella Voice doesn't show on Today (anti-goal: no element without a feature behind it).
- Empty states in the business's words: "No HVAC jobs today. Book one with New service call.", "No appointments
  today", "No callbacks due", "Nothing to follow up".
- Another day than today: titles and figures drop "today" ("HVAC jobs", not "HVAC jobs today").
- The industry header band: the industry tint, ink and `IndustryArt` (`industryTheme.js`), on desktop as the approved
  `td-head--industry` title block and on phones as `TopTabs tint="ind"` (`PhoneHead`). Coral stays for selected or live.

### Page organisation: Today

In order, top to bottom:

1. **Header band** (identity): the day as the title, the date, the business; Pick a date; the family's two actions,
   the first primary. Reads the workspace and its industry identity.
2. **Needs you now and usage** (phone: Needs you now; both: the usage strip), unchanged.
3. **Figures** (up to six, the family's order). Each reads: bookings, guests and arrivals from `appointments`; jobs and
   unassigned from `zella_dispatch_board`; callbacks due from `callbacks` (the Callbacks page's `queueOf`: due now,
   overdue, needs a person); waitlist from `waitlist_entries` (waiting); leads from `customers` created that day; AI
   answered and missed calls from `calls_view`; open work from `zella_today_operations`; spam from `zella_spam_overview`.
   A figure that didn't load says "Not available", never 0. On phones they are the admin's stat cards, two to a row,
   and Callbacks due, Jobs, Unassigned and Waitlist open their page.
4. **The day list** (field: jobs; others: bookings; commerce: none). Bookings keep their actions (confirm, arrived,
   reschedule, no show, completed, call); jobs show their state and open the dispatch board, where the changes and
   their checks live. Phone: list rows with a dot state; a tap opens the admin pop-up's phone sheet.
5. **The family's cards** in the order of the table above, two to a row on desktop.

Grouped actions: the page's actions are in the header (two at most); a row's actions are on its row (desktop) or in its
sheet (phone); each card's link to its full page is in the card's head (View HVAC jobs, View callbacks, View calendar).

### Mock-up

Sheets (1280 and 390) for dental, hvac, restaurant, beauty-salon and legal, made with invented sample data in the
development preview: `scratchpad/gen/batch1/<industry>-today-sheet.jpg` (not committed).

## Inbox

Next, after Today is approved.

## Callbacks

After Inbox.
