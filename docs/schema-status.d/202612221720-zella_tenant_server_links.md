| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_tenant_server_links.sql` | **Built, not applied.** The last 32 links between two of a business's records that had no key with the business in it (audit F-10; TEN-5): nearly all written only by the server. After it the audit's F-10 case passes: every such link has one, except 18 columns that never can, each named with its reason in the proof. Version guarded, exact rollback. Tests `tests/tenant_isolation_fixes/run.sh` (isolated only). | 32 foreign keys with an index each, a unique index on 8 parent tables; no rows change |
