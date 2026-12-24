| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_payment_stop_call_attempts.sql` | **Built, not applied.** 23 Dec 2026 (D-124, BIL-6): the failed payment stop's list decides `outbound_call_attempts`: not guarded, written by the server (no member can write it; the calls themselves are stopped where they are claimed). Exact rollback. Tests `tests/payment_stop_call_attempts/run.sh` | One row in `payment_stop_tables` |
