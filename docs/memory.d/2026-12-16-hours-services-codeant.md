# 16 Dec 2026: Hours and services, CodeAnt on #852

- **The database takes only the step's own booking choices** (`sql/zella_operations_save_rules.sql`, BOOKING_INVALID):
  usual length 15 to 120 minutes as listed, gap, shortest notice, book up to and arrival window each one of the step's
  choices, and each a JSON number. Read on production first (read only): no business has a saved booking choice, so
  nothing saved is refused. New md5 of the save: `16462d142966d30482b779f6c609fe60`.
- **The edge** refuses a services list past its request bound in words instead of cutting it, and passes a booking
  choice that isn't a number (a list, an object, true, a word) as refused, never as 0 (`Number([])` is 0).
- **Reading a saved select answer back:** the step saves the option's words ("Both"); `detailsFromSaved`
  (`web/src/wizard/hoursSummary.js`) turns them back into the option's key, so reopening shows the answer and the next
  save keeps it. Lesson: a value saved as display words must be read back through the same option list.
- **Preflight** in the deploy steps also finds duplicate service names and over 100 services (0 of 2 on 16 Dec 2026).
- Tests: `tests/operations_save_rules/run.sh` (isolated copy, 48 pass), edge 466 pass, web unit tests.
- A booking sent as anything but an object or null (words, a list, a number) is now refused with BOOKING_INVALID
  instead of read as "doesn't take bookings" (CodeAnt on #852, sql/zella_operations_save_rules.sql:79). The save's md5
  is now `6d265d47a6e26af9ad0e260ea80117e1` (was `16462d142966d30482b779f6c609fe60`).
