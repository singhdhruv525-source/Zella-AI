# #695 brought up to date: the rehearsal proves an undo never loses data (D-134)

- **The rehearsal proves an undo never loses data (owner decision D-134, 5 Dec 2026):** `tests/release_rehearsal/run.sh`
  loads `tests/release_rehearsal/sample_data.sql` (two fake businesses: customers, bookings, text messages, consent and
  an opt-out) into its own disposable copy, never a template, a shared database or production, and checks the seed
  loaded every business and every row it names, by table and id (`-- sample row ids:`; a count alone passes when
  another row takes a missing one's place, CodeAnt on #695). Values are read in UTC and fixed styles, so a time zone
  or style setting never shows as a changed value. After every successful apply, second run, rollback, second rollback run and
  re-apply every row of those businesses must still exist with every value it had (a lost row, a lost column or a
  changed value fails the run). The copy is dropped at the end of every run and, on every exit, the run fails if
  anything of it is left ("but later we have to remove them as well").
