| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_emergency_ack.sql` | Emergency acknowledgement within 15 minutes (AP9): `emergency_ack_alerts`, partial index on open emergencies, `zella_emergency_ack_check` (team and on call alerted again, urgent platform alert, at most 4 times), `zella_aiphone_emergencies`; job every 5 minutes, created off | One table, one index, two functions, one job; **built, not applied**; rollback keeps every row; tests `tests/aiphone_emergency_ack/run.sh` (23 checks) |
