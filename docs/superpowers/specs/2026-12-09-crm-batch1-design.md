# CRM redesign batch 1: Today, Inbox and Callbacks, industry by industry

Date: 9 Dec 2026. Batch 1 of `2026-12-09-crm-redesign-design.md` ("Batches", item 1). Owner, 9 Dec: "start working on
crm frontend industry wise" and "step by step every page organise it". So the batch goes one page at a time: Today
first, then Inbox (texts and email), then Calls (its own page, D-274), then Callbacks (Calendar, Dispatch and Recurring
visits sit under Today in the new menu), each with its own mock-up and approval (D-227).

Every card and figure below reads a Zella Voice feature that already exists (`crm-feature-map.md`). Nothing is invented:
no new table, column, function or capability. A page or figure shows only where the business's capabilities
(`zella_capabilities`) and the person's role allow it, and every word comes from the business's terms (`makeTerm`).

## CRM page system (applies to every page of the batch)

Owner, 9 Dec 2026: "clean and professional tabs and popup", "phone mockups are good to go", "desktop crm not looking
clean use space make tools and buttons organised". One shell for every redesigned page, from the admin dashboard's
approved parts. The full rule table is in `docs/DESIGN_SYSTEM.md` "CRM page system"; in short:

1. **Header band** (TopTabs in the industry tint, across the content): title in the industry's word, one primary action,
   everything else in **More**.
2. **Page tabs** (PillTabs) in the band, one row, never wrapping.
3. **Toolbar** under the tabs: date, Refresh and filters left; view options (Show all cards) right.
4. **Figures**: one row of compact cards.
5. **Grid**: 12 columns; the main list in 8, a rail of the next cards in 4, balanced; the rest folded under Show all
   cards; empty cards left out or one quiet line.
6. **Tables**: aligned columns, a status badge column, one `…` per row; the row opens the right-side **drawer**.
7. **Pop-ups**: one system (`Popup`): drawer for record details, dialog for quick actions (New appointment), ConfirmPopup
   for confirmations; the bottom sheet on phones. Focus trap, Escape, focus return, quiet motion.
8. **Phone**: as approved, plus one bottom dock (live strip and main action in one row) and the job word on the work tab.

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

Desktop, in the page system (owner, 9 Dec 2026):

1. Band: Today, the date, AI receptionist live; the family's first action (New service call, New reservation, Add lead);
   More holds the second (Add lead, Seat a walk in, New consultation, New callback). The week as the page tabs.
2. Toolbar: the date and Refresh (left); Show all cards with how many are folded (right).
3. Figures: the family's six, one row.
4. Main column (8 of 12): the day's list (jobs or bookings) with its status pills and counts, "which record" when
   bookings miss theirs (vet, automotive, field), the table layout (restaurants), else the family's third card.
5. Rail (4 of 12): the family's next two cards; the third sits under the list. Field: Callbacks due and AI receptionist
   activity (Open work under the list). Health: Callbacks due and Follow ups (Open work under the list). Restaurant: AI
   receptionist activity, Callbacks due and Follow ups (the table layout under the list). Salon: AI receptionist
   activity and Callbacks due (Follow ups under the list). Advisory: Callbacks due and Open work (the consultations, then
   Follow ups, in the main column).
6. Folded under Show all cards: the rest (Calls this week, Upcoming, record lists).
7. A row opens its drawer: the facts and every action (Confirm, Mark checked in, Reschedule, Mark no show with a
   confirm, Call, Open profile); jobs open the dispatch board from the drawer.

Phone (approved): unchanged, except the bottom dock and the job word on the work tab.

The first version of this section (before the page system):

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

Owner approved Today on 9 Dec 2026 (desktop as in the page system sheets, phone as approved). Then, the same day:
"Separate Calls page" (D-274): the Inbox is texts and email only, and calls have their own page (below). The Inbox
follows the page system. Where it lives: `web/src/crm/inboxLayout.js` (pure: the order and words, tested over 28
industries x 5 roles in `web/tests/inboxLayout.test.mjs`), `web/src/BusinessInbox.jsx` (`redesign`), the browser check
`tests/browser/crm-inbox.cjs`.

Every part is an existing Inbox feature: the server-paged list (`zella_inbox_page`), the unread count it returns,
message previews (`zella_inbox_previews`), the conversation pane (reply, take over or hand back, assign, priority,
status, mark unread, internal notes), New callback (`zella_staff_create_callback`), and links to the Inbox group's other
pages with their own access. Nothing new is read or written.

**Texts and email only.** Of `zella_inbox_page`'s filters, Unread, Texts and Email already held only conversations;
All and Needs a person also held calls. The owner approved the server change ("Yes, add both", 9 Dec 2026):
`sql/zella_inbox_messages_filters.sql` (built, not applied; applying it is a separate approval) adds `messages` (every
conversation, no calls) and `messages_human` (open conversations handed to a person, no calls), and leaves every other
filter exactly as it was. The Inbox's All and Needs a person use them; until the file is applied those two tabs say the
Inbox couldn't load, and Unread, Texts and Email work.

### Families: what the Inbox leads with

| Family | Tabs (All first, where the Inbox opens) | Unknown sender | Why |
| --- | --- | --- | --- |
| Health | All, Needs a person, Unread, Texts, Email | Unknown patient | A patient waiting for the front desk comes first. |
| Field service | All, Unread, Needs a person, Texts, Email | Unknown customer | A customer waiting on a reply is a job at risk. |
| Advisory, commerce | All, Unread, Email, Texts, Needs a person | Unknown client, customer | Clients and shoppers write: documents, orders and returns by email. |
| Everyone else (hospitality, beauty, learning, automotive, general) | All, Unread, Texts, Email, Needs a person | their customer word | Customers text to confirm, move and ask. |

Only Unread carries a count (the server returns it); the others show none rather than a made up one. A message bubble
names the sender in the industry's word (Patient, Guest, Client).

### Page organisation: Inbox

1. **Band**: Inbox, "N conversations unread" or "Every text and email from your patients"; one primary action, New
   callback (the page system's dialog); none for viewers. The filters as the band's tabs.
2. **Toolbar**: Refresh (left); links (right) to Calls, Callbacks, To approve, and Sending failed where the menu lets
   this person open it.
3. **Grid**: the list in 4 of 12 columns, the open conversation in 8.
4. **Conversation pane**: who and which channel, the handling state and Take over (or Hand back); **one row of picker
   chips** (owner, 9 Dec 2026: the plain selects "looking too plain"): Assigned to (initials and name, Unassigned muted
   with a person icon; Assign to me first for a signed in member), Priority (a dot and the word: Urgent danger, High
   warning, Normal neutral; the server has no Low), Status (the status badge: Open info, Waiting on them warning, Closed
   neutral), and Mark unread as a quiet icon button with its name and tooltip at the end. Viewers see the three as read
   only text. Then the thread, the reply box (or why a reply isn't possible) and the internal note.
5. Empty: "Nothing here yet. Texts and emails from your patients appear here as soon as messaging is live."

Phone (the approved phone style): the band with the filters as its pill tabs, the list rows with their state dots, a tap
opens the conversation; a picker chip opens its choices in the admin's bottom sheet.

### Mock-up

`scratchpad/gen/batch1/<industry>-inbox-sheet.jpg` (not committed): 1280 and 1440 with a conversation open, the Assigned
to menu open, and the phone list, a conversation and the Priority sheet at 390.

## Calls

Owner, 9 Dec 2026: "Separate Calls page" (D-274). Calls is its own page in the Inbox group, after the Inbox (menu order:
Inbox, Calls, Callbacks), behind the calls module as before. Where it lives: `web/src/crm/callsLayout.js` (pure, tested
over 28 industries x 5 roles in `web/tests/callsLayout.test.mjs`), `web/src/BusinessCalls.jsx` (`redesign`), the
browser check `tests/browser/crm-calls.cjs`.

Every part is an existing Calls feature: the server-paged call history (`zella_calls_page`) with its six filters, the
count of missed calls still waiting for a follow up (`missed_open`), and the call's own pane read in full from
`calls_view` under its privacy rules (summary, recording, transcript, the hand over, Call back, Schedule callback,
Create lead or Open profile, Mark followed up, the outcome and owner). Nothing new is read or written.

### Families

| Family | Tabs (the first is where the page opens) | Why |
| --- | --- | --- |
| Field service | Missed, All, Needs a person, AI answered, Answered, Recordings | A missed call is a lost job: the page opens on what to call back. |
| Health | All, Needs a person, Missed, AI answered, Answered, Recordings | A caller waiting for the front desk comes before a missed call. |
| Everyone else | All, Missed, Needs a person, AI answered, Answered, Recordings | The whole day first. |

Today's Missed calls figure opens Calls on Missed, for every family, where this person can open Calls.

### Page organisation: Calls

1. **Band**: Calls, "N missed calls still waiting for a follow up" or "Every call from your patients, what came of it,
   and who is following up"; one primary action, New callback; the filters as the band's tabs.
2. **Toolbar**: Refresh (left); links to Inbox and Callbacks (right).
3. **Table** (the whole width): Caller (who handled it and the summary under the name), a fixed **Result** badge column
   (Answered, Missed, "Missed, followed up", Needs a person), When, Outcome, Length, Assigned to, one `…`. The row opens
   the call in the **right-side drawer**: the hand over first, the facts, Call back, Create lead or Open profile, Schedule
   callback, Mark followed up, the outcome and owner, follow ups, the transcript and the recording.
4. Phone: the band and tabs, the calls as list rows with their result dot, a tap opens the call in the sheet with Call
   back pinned at the bottom (as approved, D-82).

The Transcripts page keeps its own route for now and reads the same calls.

### Mock-up

`scratchpad/gen/batch1/<industry>-calls-sheet.jpg` (not committed): 1280 and 1440, a call open in the drawer, and the
phone list and a call opened at 390.

## Callbacks

After Inbox.
