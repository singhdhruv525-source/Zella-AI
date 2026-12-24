# 24 Dec 2026: the Calendar in the UI Kit (D-376; ARCHITECTURE 18.4b)

- `web/src/calendar/` replaces the calendar in `BusinessPages.jsx`, `BusinessCalendar.jsx`, `BookingPanel.jsx` and the booking, reschedule and
  block time windows. Home, Check ins, Team, a person and a record now use the same forms.
- One way to save: `saves.js`. "Book it anyway" used to show even where the owner hadn't allowed it, and then failed; now it isn't offered there.
- **Lesson:** a press in the middle of an opening labeled with one time must book that time. Only an opening longer than its label's hour reads where
  it was pressed.
- **Lesson:** removing dead styles by class name also hits shared `:is(...)` lists: only the dead name leaves the list.
- Proved locally with made up data in a browser (salon, plumber, restaurant; owner and viewer; before the database file) and by the web tests. Not run
  against staging, a real Google or Outlook calendar, or a real text.
- **On the real functions:** a browser drove the built page on an isolated copy with `zella_calendar_page.sql`, row security on, reading and writing: a
  drag, a refused drag, a booking with a repeat, an approval, an arrival, a move, a viewer, and a restaurant seated by the database. It found what
  made up answers couldn't: a press in a long available time landed on the wrong hour.
- **Words (owner, 24 Dec):** "ageain youre using words like length?" The Calendar's words were gone through and the list in `docs/WRITING.md` grew.
