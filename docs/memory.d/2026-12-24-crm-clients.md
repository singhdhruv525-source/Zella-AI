# 24 Dec 2026: Clients and Leads, and one person's page, built (D-371; ARCHITECTURE 18.4b)

- `web/src/clients/` replaces the clients table, the leads board and the profile pop up. A name anywhere opens `/app/customers?person=<id>`.
- Follow ups and callbacks still to come are apart from the story ("Coming up"), so one paused by a late payment never reads as done.
- **Lesson:** `PersonPicker` shows a chosen person by first and last name; giving it only `{ id, name }` drew a blank. It now takes `name` too.
- Proved locally with made up data in a browser and by the web tests. Not run against staging.
