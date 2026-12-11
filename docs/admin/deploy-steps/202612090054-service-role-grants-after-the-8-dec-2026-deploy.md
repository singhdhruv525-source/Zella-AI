## Service role grants after the 8 Dec 2026 deploy (cards 08 and 09)

**Done, 9 Dec 2026 pm (owner's approval, card A1; migration log 20261209103311).** The three functions are
`{postgres=X/postgres}` with md5s unchanged; the table `{postgres=arwdDxtm/postgres,service_role=r/postgres}`; the
record lists the three functions and DELETE, INSERT, MAINTAIN, REFERENCES, TRIGGER, TRUNCATE, UPDATE, grantor postgres,
nothing grantable.

`sql/zella_service_role_default_grants.sql` was built for this. On production, Supabase's default privileges gave
`service_role` EXECUTE on the three dispatch destination functions (`zella_sms_destination`,
`zella_dispatch_destination_ok`, `zella_dispatch_destination_guard`) and every privilege on `auto_reload_cap_overrides`
when cards 08 and 09 created them; the files meant postgres only for the functions and select only for the table (the
isolated copy the cards were rehearsed on has no such default). The file revokes those grants and nothing else
(`SEC-7`). No tenant exposure today: `service_role` is the server's full-access role. Its own approval (`NN-4`), at any
time after cards 08 and 09; nothing else depends on it, and no function body, table or row changes.

1. Read only, before: each function's md5 and grants, and the table's grants (the queries in the file's VERIFY header).
   Expected: `0b8f40ab`, `7cbefabb`, `4f212ddb`, each `{postgres=X/postgres,service_role=X/postgres}`; the table
   `{postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres}`, and postgres owning each function and the table.
   Anything else: stop (the file would refuse with `VERSION_MISMATCH` and change nothing; it checks the owner itself,
   since its grant checks leave the owner's own entry out: CodeAnt round 4; the rollback refuses another owner with
   `ROLLBACK_DRIFT`). Every grant to `service_role` must be postgres's (the grantor after the `/` in the ACL): a grant
   service_role made itself is refused by name (`VERSION_MISMATCH ... made by service_role, not postgres`), since the
   rollback gives grants back as postgres (CodeAnt round 5 on #744; the record says `grantor: postgres`).
2. Apply the file. It records exactly what it revoked in `zella_migration_values`. Where `service_role` held SELECT
   WITH GRANT OPTION (`r*` in the ACL), it keeps SELECT and loses only the option, so it can't pass reads of the table on
   to another role (CodeAnt, round 3); the record says so (`select_grantable`).
3. Read only, after: each function `{postgres=X/postgres}`, the table `{postgres=arwdDxtm/postgres,service_role=r/postgres}`
   (`r`, never `r*`: the file checks the grant option too, not only the privilege names), the md5s unchanged.
4. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_service_role_default_grants_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file), grants back
   exactly what the file recorded, WITH GRANT OPTION where the right had it (refuses with `ROLLBACK_DRIFT` if the grants or a function changed since).

Tests: `tests/service_role_default_grants/run.sh` (its fixture grants `service_role` first, as production has it).
Checked once by hand on a throwaway Postgres 17 cluster too (8 Dec 2026), where the table privileges include maintain:
apply, second apply, exact rollback twice, apply again.
