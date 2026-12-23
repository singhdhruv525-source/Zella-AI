# Scheduler health fix applied; deploy batch 1 complete (15 Dec 2026)

- `sql/zella_scheduler_health_fix.sql` (#842) applied to production with the owner's approval through the Supabase
  connection: migration log 20261215175119. Checked read only: `zella_admin_scheduler_health` md5
  `d48abcf888e7fcc35e387969d1891c11` (the tested text), one `zella_function_archive` row (the slipped version, for the
  exact rollback). Only the header comment above `begin;` was shortened. Batch 1 is complete: all 44 tested functions
  match production.
- Recorded: `sql/MANIFEST`, its row in `docs/SCHEMA_STATUS.md`, its deploy order file removed, and the slip block
  removed from `sql/live/production_text.sql`, so the isolated build makes the tested text, as production now holds.
- Lesson: once a file is recorded as applied, `tests/lib/pending_until.sh` refuses it (it is no longer pending), so
  its suite stopped running (business_clock, document_second_person, timezones, scheduler_health_fix since #844).
  `tests/lib/state_before.sh <db> <name>` gives the state a file meets whether it is pending or applied (for an applied
  one, production just before it: `build_live.sh --until`); a suite should call it rather than `pending_until.sh`.
