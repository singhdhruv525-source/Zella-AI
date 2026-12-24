# 24 Dec 2026: Tasks as a day board, built (D-370; ARCHITECTURE 18.4b)

- The page of 23 Dec with five tabs became the approved day board: Next up, the day, columns Late, Today, Later and Done today, a list view, and an
  open task from the side. The rules are in `web/src/tasks/tasksModel.js`.
- Messages can be opened from another page: `/app/inbox?open=<conversation>` and `?to=<person>`. A message half written to someone else is never turned
  to another person.
- **Lesson:** a layout approved for one page is not approved for the next: ask first what is different about this page's work.
- Proved locally with made up data in a browser (drag, undo, keyboard, phone, staff, viewer) and by the web tests. Not run against staging.
