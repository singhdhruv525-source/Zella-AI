# A store lookup is logged only on the business's own store connection (audit F-20; 22 Dec 2026): deploy steps

Built, not applied: `sql/zella_store_lookup_log_business.sql` (rollback `sql/rollback/zella_store_lookup_log_business_rollback.sql`). It needs the owner's approval of that exact step
(NN-4). It switches nothing on and sends nothing.

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file**.
2. **Check after applying** (read only): `select has_function_privilege('service_role', 'public.zella_store_lookup_log(uuid,text,uuid,text,boolean)', 'execute')` (false).
3. **Rollback** (only if needed), with `sql/rollback/run.sh`: exact.
