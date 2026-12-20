# A replan never writes a reminder beside an unknown one, not even a skipped one (20 Dec 2026)

The owner's decision (20 Dec 2026), before D2 and D3: a replan (`zella_replace_reminders` for a moved booking,
`zella_resync_reminders` for changed settings) never inserts a reminder row beside an `unknown` one for the same
booking and kind, including a row marked `skipped`. `tests/reminder_unknown` stays as strict as it was.

## The cause

Every replan plans through `zella_schedule_reminders` (from `sql/zella_reminder_times.sql`, applied). A time that can
land in its window is inserted as `pending` with "on conflict do nothing", and the live index
(`appointment_reminders_one_live_idx`, widened to `unknown` by `sql/zella_reminder_unknown.sql`) keeps it out. A time
that can't land is inserted as `skipped`, which no live index covers, so on the test copy bookings S1 and N1 got a
second 24-hour row beside the unknown one.

## The fix, and where

In `sql/zella_reminder_unknown.sql` itself, changed in place: it is still pending (in `docs/admin/deploy-order.d/`,
not in `sql/MANIFEST`), it is the file that brings in `unknown` and that already promised this (its item 5), and it
already edits applied functions the same guarded way (the claim). A new file would have left a pending file shipping a
known hole until a second one landed. The functions' own files stay as they are (never edit an applied migration).

- Step 8 of the file: one exact edit of `zella_schedule_reminders`. Its `skipped` insert also skips a slot that an
  unknown reminder holds (same booking, kind `reminder`, same hours). Production's version only (md5
  `373e5586e6e45137b6a05b153f64f0ad`, read only from production on 20 Dec 2026), archived in `zella_function_archive`
  first; the result is `3250ea4b46151f99c74bcf3d41aa2858`. Missing (production before `zella_reminder_times`, the
  suite's "before" base): nothing to edit, because there the replans write only `pending` rows, which the index covers.
- The rollback restores production's version from the archive, and refuses if the function or its archive row has
  changed since.
- `zella_replace_reminders`, `zella_replan_reminders` and `zella_resync_reminders` are unchanged; their other inserts
  are `pending` rows (the index covers them).

## Checks (isolated Postgres, local)

| Suite | Before | After |
|---|---|---|
| `reminder_unknown` (both bases) | 48 pass, 2 fail | 50 pass, 0 fail |
| `envelope_reminders` | 34 pass | 34 pass |
| `envelope_followup_texts` | 35 pass | 35 pass |
| `reminder_retry_wait` | 11 pass | 11 pass |

Built, not applied; production is unchanged.
