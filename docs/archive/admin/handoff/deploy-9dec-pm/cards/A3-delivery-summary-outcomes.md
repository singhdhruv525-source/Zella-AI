# Card A3: apply sql/zella_delivery_summary_outcomes.sql (#679, merged 9 Dec)

Needs: card 0 as expected (section D recorded). Approval covers this card only. No live switch changes.
File md5 `8a42ed62e4be74b7b5425a254eb05ba1`; rollback `sql/rollback/zella_delivery_summary_outcomes_rollback.sql`
md5 `33964cbf9e8a0b0afaa13fb31e175027`. Escape scan: 0 `\u`, 0 non-ASCII. Schema change lock.

## What changes, in plain words
The 7-day summary on the admin AI agents page gets four more counts (calls closed for usage, over the call limit,
and the two failed-payment outcomes), so every call outcome is counted somewhere. Admin page numbers only.

## Pre-check (read only)
- `zella_admin_agent_deliveries_summary(uuid[])` md5 `39670a0a9cf1cc2c70d8002f30bd5e98`; record its proacl exactly.
- Archive rows for `zella_delivery_summary_outcomes` 0; `zella_migration_values` rows for it 0.

## Apply
`apply_migration`, name `zella_delivery_summary_outcomes`, exact file text. It drops and re-creates the function in one
transaction and puts the recorded grants back exactly, then checks them.

## Post-check (read only)
- md5 `ad61819d3985ebf03d1bac3df36ea7a8`; proacl **identical** to the pre-check's (any extra grantee: report, roll back).
- Archive: one row (definition_md5 `39670a0a…`); `zella_migration_values`: one row, key `acl`.

## Rollback (owner approval)
`sql/rollback/zella_delivery_summary_outcomes_rollback.sql`: the archived definition and grants exactly.

## Risk to live calls / locks
None: an admin read function; no table lock (applies while sessions hold read or write locks on assistant_deliveries).

## What the owner should know
Admin dashboard numbers only. The admin edge function already works with or without the new columns. The rest of #679
(the failed-payment call stop) is **not** ready: it needs the payment stop chain first.

## Evidence (isolated Postgres 16, 9 Dec pm)
Alone: apply 34 ms, second run unchanged, rollback exact, re-apply identical. With Supabase-like default privileges
simulated: grants after apply equal grants before. Release rehearsal: 4 PASS. Suite
`tests/delivery_summary_outcomes/run.sh`: 23 passed, 0 failed.
