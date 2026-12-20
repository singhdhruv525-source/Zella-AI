# Card A1: apply sql/zella_service_role_default_grants.sql (#744, merged 9 Dec)

Needs: card 0 as expected. Approval covers this card only (NN-4, DEC-1). No live switch changes.
File md5 `2b6f318ee9c53208326d36f42273a284` (origin/main 083778fe); rollback
`sql/rollback/zella_service_role_default_grants_rollback.sql` md5 `a018a1398c9c9000543952d047e47893`.
Escape scan: 0 `\u`, 0 non-ASCII. Takes the `zella_schema_change` lock; read committed only.

## What changes, in plain words
Tidies up the two permission differences found after the 8 Dec deploy (cards 08 and 09): the server's master key loses
the right to call three internal message-checking functions directly and to write the auto reload limits table
directly (it keeps reading it). Nothing a customer or business sees changes; no data changes.

## Pre-check (read only)
- Card 0 section E values for the three functions and the table, unchanged; owner postgres.
- `select count(*) from public.zella_migration_values where migration = 'zella_service_role_default_grants';` = 0.

## Apply
Supabase `apply_migration`, name `zella_service_role_default_grants`, query = the exact file text (md5 above).

## Post-check (read only)
- The three functions: md5 unchanged (`0b8f40ab…`, `7cbefabb…`, `4f212ddb…`), each proacl `{postgres=X/postgres}`.
- Table: `{postgres=arwdDxtm/postgres,service_role=r/postgres}` (`r`, never `r*`).
- `select value from public.zella_migration_values where migration = 'zella_service_role_default_grants';` one row
  `revoked` listing the 3 functions and table privileges DELETE, INSERT, MAINTAIN, REFERENCES, TRIGGER, TRUNCATE,
  UPDATE (MAINTAIN only exists on 17), grantor postgres. (Isolated 16 with production's grants simulated: same JSON
  without MAINTAIN.)

## Rollback (owner approval)
`sql/rollback/zella_service_role_default_grants_rollback.sql` through `execute_sql` (or `sql/rollback/run.sh`): grants
back exactly what was recorded; refuses with `ROLLBACK_DRIFT` if grants or a function changed since.

## Risk to live calls / locks
None. No table lock that blocks reads or writes (tested: applies while a session holds a write lock on the table).

## What the owner should know
A security tidy-up only. Safe at any time. Undo is exact.

## Evidence (isolated Postgres 16, 9 Dec pm)
Alone: apply 34 ms, second run unchanged, rollback exact, rollback again OK, re-apply identical. With production's
8 Dec grants simulated: revokes exactly as intended. Release rehearsal (main + #750 record): 4 PASS. Suite
`tests/service_role_default_grants/run.sh`: ALL PASSED (56 checks).
