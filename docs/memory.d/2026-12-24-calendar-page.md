# 24 Dec 2026: the Calendar in the UI Kit (D-376; ARCHITECTURE 18.4b)

- `web/src/calendar/` replaces the calendar in `BusinessPages.jsx`, `BusinessCalendar.jsx`, `BookingPanel.jsx` and the booking, reschedule and
  block time windows. Home, Check ins, Team, a person and a record now use the same forms.
- One way to save: `saves.js`. "Book it anyway" used to show even where the owner hadn't allowed it, and then failed; now it isn't offered there.
- **Lesson:** a press in the middle of an opening labeled with one time must book that time. Only an opening longer than its label's hour reads where
  it was pressed.
- **Lesson:** removing dead styles by class name also hits shared `:is(...)` lists: only the dead name leaves the list.
- Proved locally with made up data in a browser (salon, plumber, restaurant; owner and viewer; before the database file) and by the web tests. Not run
  against staging, a real Google or Outlook calendar, or a real text.
