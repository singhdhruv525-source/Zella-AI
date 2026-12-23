# Hours and services, layout B (16 Dec 2026)

The owner chose to build the Hours and services step ("build it" after mock-ups A and B at
`/dev/mockups/create-hours-kit`; B was the recommendation). Built from the shadcn UI Kit, like the AI receptionist step:

- The opening hours stay on the page: a switch and two time lists a day (every 15 minutes, the US way; a saved time off
  the list is still shown), breaks, Copy Monday's hours. It says every location uses these hours (hours are one weekly
  schedule a business, `business_hours`; a plan with 3 locations still has one set).
- Closed days, About the business, Services and Booking are summary rows with Edit, each in a side panel with Cancel and
  Keep changes. Closed days save on their own, so their panel has Done only. The step loads closed days once
  (`web/src/wizard/useClosures.js`), so the summary row and the panel agree.
- A service is added or changed in its own side panel; the panel warns before two services share a name, and the step
  can't add a 101st. A service the database refuses is marked Needs attention.

Rules moved into the database (`sql/zella_operations_save_rules.sql`, built, not applied): before, the edge function cut
a service name at 120 characters, dropped services past 100 and swapped a booking choice it didn't know for a default,
all without a word. Now the edge function passes them on and the database refuses with a reason (NN-6, NN-11).
Lesson: `null >= 0` is true in JavaScript; a "new or existing" index must check for null first.
