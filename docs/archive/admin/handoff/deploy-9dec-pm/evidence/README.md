# 9 Dec 2026 pm deploy: evidence

Production applies on 9 Dec 2026 afternoon, each with the owner's approval of card 0 and Batch 1 (`NN-4`, `DEC-1`).
Cards: `../cards/` (as prepared, before the applies). The coordinator's record of every pre- and post-check value:
`deploy-log.md` (counts, md5s and grants only; no customer rows, no secrets).

| Card | File | Migration log | Result |
|---|---|---|---|
| 0 | read-only preflight | — | every value as expected; fingerprint 256 / 5,071 / `3e610c3c` (the 9 Dec morning capture) |
| A1 | `sql/zella_service_role_default_grants.sql` (#744) | 20261209103311 | as the card expected |
| A2 | `sql/zella_plan_audit_member_reads.sql` (#257) | 20261209103428 | as the card expected |
| A3 | `sql/zella_delivery_summary_outcomes.sql` (#679) | 20261209103654 | as the card expected |

After A3, production's fingerprint (read only): 256 groups, 5,073 items, aggregate md5
`4490c7663f37c08f27feffa5cd5f6814`. The isolated build of `sql/baseline` plus `sql/MANIFEST` (this change) gives the same
256 lines (run-unique live check on the isolated Postgres 16 server: 256 of 256 groups, 0 differ, 5,073 items), and
`sql/live/production.fingerprint` is that capture.

How the cards were tested before the applies (isolated Postgres 16 only): each file alone on production's copy (apply,
second apply, exact rollback, rollback again, apply again), applied ahead of every other pending file without making any
of them refuse, a held-lock test (A2 stops after 2 s with nothing changed), a run with Supabase-like default privileges
and production's 8 Dec service_role grants simulated, and each file's own suite (`tests/service_role_default_grants`,
`tests/plan_audit_access`, `tests/delivery_summary_outcomes`: all passed). Kind of proof for the applies themselves:
real production, read-only checks.

Not done here: Batch 2 (`zella_phone_routing_identity`, `zella_released_number_moves`, each its own approval) and every
edge function (`owner-provision-business` waits for other files). No live switch changed.
