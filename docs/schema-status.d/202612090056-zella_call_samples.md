| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_call_samples.sql` | Weekly call samples (AP12, AA5, D6): `call_samples`; build (2% up to 5 a business, 200 a week, no sensitive industry), queue, open with a reason (audited, masked), verdict (wrong fact alerts both), owner summary; named permission `calls.content`; job Mondays, created off | One table, six functions, one job; **built, not applied**; rollback keeps every verdict; tests `tests/aiphone_call_samples/run.sh` (31 checks) |
