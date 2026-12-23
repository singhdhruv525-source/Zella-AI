# 15 Dec 2026: a reconciled call gets its cost too (owner decision, option (b); built, not applied)

**The gap.** `sql/zella_call_costs.sql` (#824) records each call's cost after the end-of-call report. When that report
was lost, reconciliation (`zella_reconcile_call`) restored the call from Vapi's call record but never its cost, so the
business's costs came up short with no sign of it.

**The owner's decision (15 Dec 2026, option (b), D-309).** Reconciliation records the call's cost from the same Vapi
record it already receives, by the same rules as the live report: planCallCost's fields and units, the first cost kept,
an invalid part never stored, nothing when the record has no cost.

**Built (in the same file, not applied).** `zella_call_cost_reconcile` reads the record and records through
`zella_record_call_cost`; `zella_reconcile_call` calls it, edited once by two exact text edits on the version at this
file's place in the deploy order (production's plus `sql/zella_call_answered.sql`, md5
`8c7d4a8a469f4964d0fea9ca6b8a080a`, result `640e83020f7a5f2799aa7860917ef605`), archived in `zella_function_archive` and
put back byte for byte by the rollback. The call is reconciled whatever happens to its cost: the cost's answer
(recorded, already, none, refused, failed) goes in the call's reconcile notes (`metadata.reconcile_cost`). The deploy
order now puts the file after `zella_call_answered`.

**Lesson.** In a WHERE clause Postgres may test conditions in any order, so `jsonb_typeof(x) = 'number' and
x::numeric >= 0` can still try to cast a string and fail. Make the value a number inside a CASE first. The test with a
string `characters` found it.

Proved on the isolated copy of production only (local): `tests/call_costs/run.sh`, 30 checks; the same records through
planCallCost give the same values.
