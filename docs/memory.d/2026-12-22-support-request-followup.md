# Requests to Zella Voice: lost answers and viewers (22 Dec 2026)

- **Lost answer:** every request from the CRM's Settings carries a reference (`metadata.details.ref`). When no answer comes
  back, it is looked up twice: found, the form says it arrived and empties; not found, Try again; the list can't be
  read, Check again, which never sends. Try again sends the same reference, and the server
  answers the first request if that one arrived after all. The cancellation dialog does the same and keeps the reason
  (`web/src/settings/supportRequest.js`).
- **While it isn't known (CodeAnt on #959):** nothing in the form or the cancellation dialog can be changed or thrown away,
  Cancel included, and it is kept outside the page from the moment it is sent (in memory, per person, business and form),
  so closing the dialog or visiting another page brings back the same request with Check again. Reloading the page ends it.
- **Server:** `sql/zella_business_request_viewer.sql`, built, **not applied**: refuses a viewer, and answers a repeated
  reference (same person, same business) with the request already made. Until it is applied, a request that arrives after
  both looks can be stored a second time by Try again.
- **Browser journeys:** `tests/browser/support-replies.cjs` follows the UI Kit's Support page again, and
  `support-request-lost.cjs` is new. The stand in (`local-backend.mjs`) now reads JSON paths in a select and a filter.
- **Lesson:** a function that serves only as the main module (`import.meta.main`) can't be started by importing it:
  `tests/browser/run-function.ts` now runs it as a worker's own main module.
