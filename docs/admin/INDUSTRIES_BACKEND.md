# Industries page: backend contract for the builder

Source: `sql/zella_admin_industries.sql` (built, not applied) and
`web/supabase/functions/owner-provision-business/industries.ts`. Owner decisions E3 (industry changes reach businesses
as a reviewed version they accept) and E5 (safety lines owner only).

Call every action through `owner-provision-business` with `{ action, ...fields }`. Each one runs as the signed in
admin; the database checks the permission and the two step sign in again and writes the audit row in the same
transaction. A refusal answers `{ error: "<words>", code: "<CODE>" }` with the HTTP status in the code table. The
older actions `industries_list`, `industry_save` and `industry_create` keep working (DB-6); `industry_save` still
changes every business at once, so the new screen should not use it.

## How versions work

- Every industry has version 1: the configuration in force when the migration ran.
- An industry has at most one **draft**. `revision` counts its saves; every change sends the revision the person saw
  (`expectedRevision`, `0` when there is no draft yet). A mismatch is `STALE`: reload and show the other person's change.
- The version document has five sections: `details` `{ description, booking_model }`, `terminology` (an object of
  words, with `voice` an object of longer phrases), `automation_defaults` (null or `{ type: { enabled, settings } }`),
  `modules` (`[{ slug, name, description, is_active }]`, by slug) and `safety_rules` (text or null).
- **Publishing** turns the draft into the next version and records "update available" for every business of the
  industry that isn't canceled. It changes no business and none of the live tables. Accepting is not built yet, so
  every business stays on the version it runs (version 1) until then.
- Publishing needs a recorded, passing evaluation result for the draft's current revision (`EVAL_REQUIRED`,
  `EVAL_FAILED`). Results are recorded only by the server function `zella_industry_draft_eval_record`, which is not
  wired to a real evaluation run yet: today no draft can be published unless the server records a result.

## `industry_page` (businesses.view)

Request: `{ launchState?: "all" | "not_launched" | "pilot" | "launched", search?: string (≤ 80), page?: number (from 0),
size?: 25 | 50 | 100 }`. Another size is 25; a page past the end is the last page.

Answer:

```json
{ "available": true, "launchState": "all", "search": null, "page": 0, "size": 25, "total": 28,
  "totals": { "all": 28, "not_launched": 27, "pilot": 1, "launched": 0 },
  "rows": [{
    "industry_id": "uuid", "name": "Dental", "slug": "dental", "key": "dental",
    "identity": { "tint": "#…", "deep": "#…", "ink": "#…", "art": "…" },
    "is_active": true, "sensitive": true, "regulated": true, "launch_state": "not_launched", "booking_model": "staff_appointment",
    "businesses": 2, "live": 1, "businesses_by_version": [{ "version": 1, "businesses": 2 }],
    "current_version": 2, "draft_pending": false, "draft_revision": null, "draft_updated_at": null,
    "updates_waiting": 2, "last_changed_at": "timestamp", "last_changed_by": { "id": "uuid", "email": "…" } }] }
```

`businesses` leaves canceled ones out; `live` = not suspended and onboarding status `active`. `current_version` is
null for an industry created after the migration until its first draft. Sorted by name. A database without the
function answers `{ available: false }`.

## `industry_draft_diff` (businesses.view)

Request: `{ industryId }`. Answer:

```json
{ "industry_id": "uuid", "name": "Dental", "slug": "dental", "regulated": true, "launch_state": "not_launched",
  "current_version": 1,
  "draft": { "id": "uuid", "revision": 4, "base_version": 1, "created_at": "…", "created_by": "uuid",
             "updated_at": "…", "updated_by": "uuid", "safety_review": { "by": "uuid", "at": "…", "reason": "…", "legal_review_confirmed": true } },
  "sections": [
    { "section": "details", "changed": true, "before": {}, "after": {}, "added": [], "removed": [], "changed_keys": ["description"] },
    { "section": "terminology", "changed": true, "before": {}, "after": {}, "added": [], "removed": [], "changed_keys": ["customer"] },
    { "section": "automation_defaults", "changed": false, "before": null, "after": null, "added": [], "removed": [], "changed_keys": [] },
    { "section": "modules", "changed": true, "before": [], "after": [], "added": ["smile-plans"], "removed": [], "changed_keys": ["recalls"],
      "switched_off": ["recalls"], "switched_on": [] },
    { "section": "safety_rules", "changed": true, "before": "…", "after": "…" } ],
  "changed": true, "safety_lines_changed": true,
  "module_usage": [{ "slug": "recalls", "businesses": 1 }],
  "businesses_affected": { "total": 2, "live": 1 },
  "businesses_by_version": [{ "version": 1, "businesses": 2 }],
  "eval": { "required": true, "recorded": true, "passed": true, "revision": 4, "recorded_at": "…", "summary": {} },
  "can_publish": true, "publish_needs_owner": true }
```

With no draft: `draft`, `eval` null, `sections` `[]`, `changed` false. `module_usage`: businesses using each module the
draft switches off (what they would lose on accepting it).

## `industry_draft_save` (platform.configure)

Request: `{ industryId, expectedRevision: 0 | n, changes: { details?, terminology?, automation_defaults?, modules? } }`.
Each section given replaces that section (`details` merges its two keys). Limits: words 1 to 60 characters, `voice`
phrases up to 500, keys `^[a-z][a-z0-9_]{0,39}$`, at most 40 words; description up to 500; booking model from the
list; up to 60 modules, names 1 to 80, descriptions up to 300, unique slugs (a module without a slug gets one from its
name). A module of the published version can't be removed, only switched off (`MODULE_REMOVED`). `safety_rules` is
refused here.

Answer: `{ industry_id, draft_id, revision, base_version, changed: ["terminology", …], created }`.

## `industry_safety_lines` (businesses.view)

Read this before showing or editing an industry's safety lines. Request: `{ industryId }`. Answer:

```json
{ "industry_id": "uuid", "name": "Dental", "regulated": true,
  "current_version": 1,
  "current_safety_lines": "text or null",
  "live_safety_lines": "text or null",
  "draft": null | { "id": "uuid", "revision": 4, "base_version": 1, "safety_lines": "text or null",
                    "safety_review": { "by": "uuid", "at": "…", "reason": "…", "legal_review_confirmed": true } | null } }
```

`current_safety_lines` are the current version's lines (for version 1, the lines in force when versions began).
`live_safety_lines` are what the receptionist reads today; they differ from the current version's only after a
version is published, because no business has accepted it yet. Show the draft's lines when `draft` is set, otherwise
the current version's. Refusals: `NOT_ALLOWED`, `MFA_REQUIRED`, `INVALID_INPUT`, `NOT_FOUND`.

## `industry_safety_lines_save` (zella_owner only)

Request: `{ industryId, expectedRevision, expectedVersion, safetyLines: string | null (≤ 4,000), reason: string (10 to
500), legalReviewConfirmed: boolean }`. Send `expectedRevision: draft.revision` and `expectedVersion:
draft.base_version` from `industry_safety_lines` when a draft exists, otherwise `expectedRevision: 0` and
`expectedVersion: current_version`. A save based on lines the editor never loaded is refused `STALE`. A regulated industry needs `legalReviewConfirmed: true`. Saves into the draft
(starting one when there is none). Answer as `industry_draft_save`, with `changed: ["safety_rules"]`.

## `industry_publish` (platform.configure; zella_owner when the draft changes safety lines)

Request: `{ industryId, expectedRevision: n (≥ 1), note?: string (≤ 500) }`.
Answer: `{ industry_id, version, version_id, changed: [sections], businesses_notified, live_businesses, updates_superseded }`.
Earlier "update available" records still waiting are marked `superseded`; each business has at most one waiting.

## `industry_status_set` (zella_owner only)

Request: `{ industryId, launchState, regulated: boolean, expectedLaunchState, expectedRegulated: boolean, reason (10 to 500) }`.
Answer: `{ industry_id, launch_state, regulated, before: { launch_state, regulated } }`. Nothing is gated on the launch
state yet.

## Refusal codes

| Code | Status | When |
|---|---|---|
| `NOT_PERMITTED` | 403 | the edge's permission check (role lacks the permission) |
| `NOT_ALLOWED` | 403 | the database's permission check |
| `MFA_REQUIRED` | 403 | no two step sign in this session |
| `OWNER_ONLY` | 403 | safety lines, launch state, regulated, or publishing a safety change, by someone who isn't a Zella Voice owner |
| `INVALID_INPUT` | 400 | a value fails the allow-list |
| `NOT_FOUND` | 404 | unknown industry |
| `STALE` | 409 | `expectedRevision`, `expectedVersion` (safety lines) or the expected launch state isn't the current one |
| `NO_CHANGE` | 409 | the save changes nothing |
| `NO_DRAFT` | 409 | publish with no draft |
| `MODULE_REMOVED` | 400 | a published module left out of `modules` |
| `REASON_REQUIRED` | 400 | reason missing or not 10 to 500 characters |
| `LEGAL_REVIEW_REQUIRED` | 400 | safety lines of a regulated industry without `legalReviewConfirmed` |
| `EVAL_REQUIRED` | 409 | no evaluation result recorded for this draft revision |
| `EVAL_FAILED` | 409 | the latest result for this revision failed |
| `NOT_INSTALLED` | 503 | the database doesn't have the functions yet |

Words for each code are in `INDUSTRY_ERRORS` (`industries.ts`). Every code says nothing changed.

## Audit rows (written in the same transaction)

`industry.draft_saved`, `industry.safety_lines_edited`, `industry.draft_eval_recorded`, `industry.version_published`,
`industry.status_changed`: `entity_type` `industry`, `entity_id` the industry, `old_data` and `new_data` with the values
before and after.

## Next tasks (not in this pass)

1. Accepting an update on the business side: apply a version to one business in one transaction, keeping its
   customizations, with undo (REQ-IND-04); until then the live tables stay at what every business runs.
2. Per-business effective configuration from the accepted version (REQ-IND-05), so businesses can be on different
   versions; a business created after a publish should start on the newest version.
3. A real industry evaluation set and run that calls `zella_industry_draft_eval_record`, and the industry journey test.
4. The launch gate on `launch_state` (§22.5), and the regulated overlay driven by `regulated`.
5. Record types, presets and message policy inside the version document; Today cards and KPIs moved out of
   `web/src/todayConfig.js` into configuration.
6. Contract step: remove `industry_save` once the web app uses the draft actions.
