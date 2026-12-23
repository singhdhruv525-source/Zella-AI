| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_checkin_ends_reminders.sql` | **Built, not applied.** 23 Dec 2026: Checking in, by any path, cancels that appointment's waiting reminders (REQ-CHK-04; audit R5-2); undoing it before the visit puts back those still ahead. `zella_appointment_after`, `zella_claim_reminders` replaced, archived; exact rollback. Tests `tests/checkin_ends_reminders/run.sh`: 26 passed. | No |
