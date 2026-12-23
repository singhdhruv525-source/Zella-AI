| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_ledgers_append_only.sql` | **Built, not applied.** 23 Dec 2026: `usage_records` and `money_ledger` refuse changes, deletes and truncate (BIL-2; audit R5-3), except the reconciliation mark, the link to a deleted call or subscription, and the usage records of a deleted business. Exact rollback. Tests `tests/ledgers_append_only/run.sh`: 39 passed. | 4 triggers on 2 tables; no column or data |
