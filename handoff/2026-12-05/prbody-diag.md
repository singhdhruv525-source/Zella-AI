## What

The owner asked (5 Dec 2026): "Make sure architecture has all the required diagrams." I swept `docs/ARCHITECTURE.md` from top to bottom. Every section that describes a flow, a boundary, states, or parts that talk to each other, and had no diagram, now has one Mermaid diagram in the style of the existing 26. Where status matters, a one-line note under the diagram says it.

| Section | Diagram | Status shown |
|---|---|---|
| 6.3 Who may act | flow by actor: signed-in person, call, webhook, link, worker, Zella Voice staff | public API dashed: not planned |
| 6.4 Database-level isolation | DEFINER check, row security, composite keys, guard triggers, table scopes | first composite key (#710) built, not applied |
| 6.8 Appointments and double-booking | booking lock, re-check, live guard triggers, capacity, SLOT_TAKEN | `resource_reservations` exclusion constraints dashed: built, not applied |
| 6.9 Automation and n8n | work envelope sequence: claim, send, complete with token, TENANT_MISMATCH / CLAIM_LOST | reminders only, not applied; other queues old claims (F-06) |
| 6.10 Storage and recordings | UUID paths, server check, signed URL, private and public buckets | required design; recording off (D-27) |
| 6.12 Three-business test | suite.sh, fixture A/B/C, one test per fix, acceptance gate | as built in `tests/tenant_isolation/` |
| 7.2 Core entities | entity relationships inside one business | target model |
| 8.3 Dispatcher | kick trigger, once-a-minute job, master switch, due-work check | kick trigger built, not applied, created off; back-off gap noted |
| 9.5 Honest status model | status state diagram | Delivered only with a receipt |
| 14.2 Inbound replies | STOP/START/HELP, inbox, email sender check | sender check built, not applied |
| 15.3 Waitlist | rank, offer one at a time, accept under lock, withdraw | required design; ranking open (D-29) |
| 17.6 Minutes at 100% | stop, auto reload, pay as you go | payments not live |
| 17.8 Billing rules | failed payment state diagram as written today | payments not live; v2 (#689) pending |
| 18.1 Surfaces | public, CRM, admin, customer pages to RPCs and row security | |
| 18.5a Live switches | turn on (both owners) and off (one owner) | built, not applied |
| 19 Integrations | provider adapter: switch, dry run, timeout, result mapping, webhook check | |
| 21 Delivery | branch to deploy, owner approval, smoke test, rollback | required path (rulebook Part 18) |

Not duplicated: the 12 tenant isolation scenario diagrams stay in `docs/TENANT_ISOLATION_AUDIT.md` (#709); 6.9 and 6.12 link to it. Already covered by existing diagrams: the work item life (ARC-4, 8.2), the outbound contact path (9.2), onboarding (10), calls (11.1).

Nothing planned is drawn as live (`NN-11`): parts that are built but not applied, or planned, are dashed or labelled.

## How it was checked

- Every Mermaid block was parsed with `mermaid` 11.4.1 under jsdom (a local `mermaid.parse` of each block): 43 diagrams, 0 failed. I first confirmed the checker reports bad syntax on a test file. Two node names (`map`, `call`) that Mermaid treats as keywords were renamed.
- The section 6 diagrams went to the tenant isolation specialist for an accuracy check. Its fixes are in 3865b199: in 6.3 and 6.4, parts that aren't live today are now dashed or labelled (findings F-06, F-07, F-08, F-10 and F-13), and 6.8, 6.9, 6.10 and 6.12 name today's gaps. Isolation is not accepted yet: #709's proof file records 19 known failures.
- Plain words, no long dashes in added lines, "Zella Voice" in full, no AI model names.

## Impact and rollback

Docs only, one file. No code, migration, workflow or live change. Rollback: revert the commit.

Rules: `ARC-11`, `AGT-8`, `NN-11`, `TEN-15`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
