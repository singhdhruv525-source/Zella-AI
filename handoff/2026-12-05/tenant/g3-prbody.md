## Purpose

Tenant isolation group G3, part 1 (audit PR #709). A writer could save Business A's row pointing at Business B's
record. This closes five findings and one more link of the same table (`TEN-5`, `TEN-13`):

| Finding | Link | Writer |
|---|---|---|
| F-04 (Sev2) | `knowledge_gaps.call_id`, `customer_id` (also `knowledge_item_id`) | `zella_log_knowledge_gap` (server) |
| F-02 (Sev2) | `callbacks.appointment_id` | `zella_create_callback` (server) |
| F-09 (Sev3) | `spam_list_entries.incident_id`, `spam_incident_events.incident_id` | `zella_spam_list_add` (managers) |
| F-15 (Sev3) | `blocked_times.connection_id` | members' direct insert or update |
| F-16 (Sev3) | `knowledge_items.gap_id` | members' direct insert |

## What changed

- `sql/zella_tenant_writer_links.sql`
  - The one guard, `zella_tenant_link_guard` (trigger `zz_tenant_links`, already on 28 tables), learns the link kinds
    call, appointment, conversation, record, restaurant_table, spam_incident, calendar_connection, knowledge_gap and
    knowledge_item (`ARC-7`: no second guard). Same refusal as today, `TENANT_MISMATCH: <column> is not <a kind> of this
    business` (errcode 23514); the customer, staff and member wording is unchanged. An unknown kind fails closed with
    `UNKNOWN_LINK_KIND` (`SEC-9`). One branch per kind, so each query is prepared only when its kind is used.
  - `zz_tenant_links` added on `knowledge_gaps`, `knowledge_items`, `spam_list_entries`, `spam_incident_events`;
    re-created on `blocked_times` and `callbacks` with the new column next to the ones they check today.
  - Eight composite foreign keys `(business_id, column) -> parent (business_id, id)`: on delete clears only the link
    (`spam_incident_events` cascades with its incident, as its existing key does). Added `NOT VALID`, validated in the
    same transaction only after a locked read only check finds no row naming another business's record or a missing
    one; otherwise `REVIEW_NEEDED` and nothing changes (`DB-5`). One index per key (`DB-15`).
  - A unique index on `(business_id, id)`, `<table>_business_id_id_key`, on calls, customers, appointments,
    knowledge_items, knowledge_gaps, spam_incidents and calendar_connections, only when missing (an index, not a
    constraint, so reads on the call and booking paths never wait). `calls_business_id_id_key` has PR #710's exact
    definition: either may go first. Locks taken together with NOWAIT; `LOCK_BUSY` after 10 seconds, nothing changed.
  - Version guarded (`DB-3`): guard md5 `e192ecafa46d8ce2f96e9a77571e92ba` (production) or this file's
    `cfa36997455dacb14dd7381b0a36bee5`; both re-created triggers production's or this file's; every added object
    absent or exactly this file's. Read committed and the schema change lock. Safe to run twice (`DB-2`).
- `sql/rollback/zella_tenant_writer_links_rollback.sql`: restores production's guard (md5 checked) and triggers
  exactly, drops the keys and indexes, keeps a parent key another foreign key uses; refuses on drift or while a later
  trigger uses a new kind (`DB-4`, `NN-10`).
- Decisions from the tenant isolation specialist (5 Dec 2026): F-16 is closed by the business check, not by clearing
  `gap_id` on insert (`zella_answer_knowledge_gap` inserts with the signed in user's id, so the knowledge guard can't
  tell it from a member's insert, and clearing would break answering). F-15 keeps the members' table grant (column
  grants would trap every future column); the key and the guard stop another business's connection. A platform spam
  entry (no business) naming an incident is refused, and no writer does that; pinned by a test.
- Docs: `docs/admin/DEPLOY_ORDER.md` ("Server writer links, part 1": read only pre-apply check, lock and table size
  note), `docs/SCHEMA_STATUS.md`, `docs/ARCHITECTURE.md` (REQ-DB-ISO-03), `docs/MEMORY.md`. The audit's finding table
  lives on PR #709 (not on main); the specialist updates F-02, F-04, F-09, F-15, F-16 there.
- `tests/tenant_isolation/suite.sh` and `suite/fixture.sql` are byte-identical copies from
  `claude/tenant-record-suggestion` (F-03), so this branch runs on its own; either order merges cleanly.

## Tests (isolated Postgres only, `QA-1`; fake data, `SEC-4`)

- `tests/tenant_writer_links/run.sh`: **20 passed, 0 failed** (red without the file at its first case; pre-apply check
  stops with `REVIEW_NEEDED` on a mismatched row and on a missing record, changing nothing, and agrees with the
  DEPLOY_ORDER query; apply twice; rollback twice restores structure, constraints and guard md5 exactly; reapply;
  rollback refuses while a later trigger uses a new kind; drift refused both ways; a parent index another key uses is
  kept; `LOCK_BUSY` on a busy `calls`; read committed and the schema change lock).
- `tests/tenant_isolation/suite.sh` (three business suite, `TEN-15`): **ALL PASSED** (writer_links_test.sql).
- Audit proof `tests/tenant_isolation/proof_test.sql` (#709) before: 14 KNOWN FAIL; after this file: F-02, F-04, F-09,
  F-15, F-16 **PASS**, the other findings unchanged (F-10: 12 composite keys, was 4).
- `tests/security/run.sh` with this file added to its list (22 test files): 57 PASS lines in the full run; 2 files
  (appointment_records, store_orders) failed at restore with "tuple concurrently updated" in
  `zella_mfa_enforcement.sql`, before this file, while other agents' restores ran on the shared test server; both
  re-run alone: PASS. Run with a database prefix (`zt3_sec_`), not the shared `zsec_` names.
- With PR #710's files (both orders): each applies; rollbacks in reverse order restore constraints and indexes
  exactly; #710's rollback refuses (`ROLLBACK_DRIFT`) while this file's key uses `calls_business_id_id_key`.
- Not run: production (never), CodeAnt (after the PR opens).

## Production impact

Not applied; production needs the owner's approval (`NN-4`). Database only, no function behavior change beyond the
refusal, no grant change, no row change. Apply outside busy hours: the six child tables wait for writes during the
transaction, and calls, customers and appointments wait while their new unique index is built.

## Rollback

`sql/rollback/run.sh sql/rollback/zella_tenant_writer_links_rollback.sql ...` (tested twice, restores production's
structure, constraints and guard md5 exactly). Roll back in reverse order with G1's file if both are applied.

## Not done here

- Recording a refused write (F-13, group REC, PR #712): a raise rolls back everything; REC records on the caller's
  side. The guard keeps the `TENANT_MISMATCH` prefix REC recognises.
- Part 2 (PR B): `appointment_confirmation_codes`, `followup_tasks`, `waitlist_entries` (offered staff, appointment),
  `table_events`, `social_flows`, `usage_processing_issues`, `crm_record_events`.

Rules: TEN-3, TEN-5, TEN-7, TEN-13, TEN-15, DB-1 to DB-5, DB-8, DB-12, DB-15, SEC-5, SEC-9, ARC-7, NN-4, NN-10.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
