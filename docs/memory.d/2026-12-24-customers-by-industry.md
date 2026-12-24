# 24 Dec 2026: the Customers page follows each industry (D-375)

- `clientWords(term, industry)` in `web/src/clients/clientModel.js` is the one place: words from the terminology, boxes by industry slug. A web
  test fails if a fixed "visit" comes back on the page.
- Seen locally in a browser with made up data as a salon, a plumber and a lawyer. Not run against staging.
- **Lesson:** `tests/support_identity_hidden` read a word in `where a.action = '...'` as if the function wrote it, and stopped `zella_client_story`,
  which only looks up who added a client. The check now leaves out comparisons (after where, and, or; between when and then) and still catches the same word written anywhere else.
