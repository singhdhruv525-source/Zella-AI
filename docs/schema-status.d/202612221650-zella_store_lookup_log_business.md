| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_store_lookup_log_business.sql` | **Built, not applied.** A store lookup is logged only on the business's own store connection (audit F-20; TEN-3): both versions of `zella_store_lookup_log` refuse another business's connection, and the server's key can't call them directly (`zella_store_lookup_finish` does). Version guarded, exact rollback, originals in `zella_function_archive` where a function changes. Tests `tests/tenant_isolation_fixes/run.sh` (isolated only). | No |
