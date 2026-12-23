# Server writer links, part 1 (audit F-04, F-09, F-15, F-16; 22 Dec 2026): deploy steps

Built, not applied: `sql/zella_tenant_writer_links.sql` (rollback `sql/rollback/zella_tenant_writer_links_rollback.sql`). It needs the owner's approval of that exact step
(NN-4). It switches nothing on and sends nothing.

**Before applying (read only).** Rows that would stop it (`REVIEW_NEEDED`, nothing changed). Production had 0 of each on 22 Dec 2026:

```sql
select 'gap calls' k, count(*) from knowledge_gaps g where call_id is not null and not exists (select 1 from calls c where c.id = g.call_id and c.business_id = g.business_id)
union all select 'gap customers', count(*) from knowledge_gaps g where customer_id is not null and not exists (select 1 from customers c where c.id = g.customer_id and c.business_id = g.business_id)
union all select 'gap items', count(*) from knowledge_gaps g where knowledge_item_id is not null and not exists (select 1 from knowledge_items c where c.id = g.knowledge_item_id and c.business_id = g.business_id)
union all select 'item gaps', count(*) from knowledge_items g where gap_id is not null and not exists (select 1 from knowledge_gaps c where c.id = g.gap_id and c.business_id = g.business_id)
union all select 'spam list', count(*) from spam_list_entries g where incident_id is not null and not exists (select 1 from spam_incidents c where c.id = g.incident_id and c.business_id = g.business_id)
union all select 'blocked times', count(*) from blocked_times g where connection_id is not null and not exists (select 1 from calendar_connections c where c.id = g.connection_id and c.business_id = g.business_id)
union all select 'callbacks', count(*) from callbacks g where appointment_id is not null and not exists (select 1 from appointments c where c.id = g.appointment_id and c.business_id = g.business_id);
```

It locks its tables against writes, never reads, and stops with `LOCK_BUSY` after 10 seconds: apply it outside busy hours.

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file**.
2. **Check after applying** (read only): `select count(*) from pg_constraint where convalidated and conname like '%\_business\_%\_fkey' and conname in ('knowledge_gaps_business_call_fkey', 'blocked_times_business_connection_fkey')` (2).
3. **Rollback** (only if needed), with `sql/rollback/run.sh`: exact; roll back `zella_tenant_link_arrays` first (`ROLLBACK_DRIFT` otherwise).
