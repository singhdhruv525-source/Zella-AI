# Receptionist problems shown as a plain apology (D-107): deploy steps

## Receptionist problems shown as a plain apology (owner decision D-107, 5 Dec 2026)

`sql/zella_receptionist_problem_privacy.sql` is built, not applied. It needs the owner's approval on its own, with a
backup before and proof after (`NN-4`, `DEC-1`).

1. Deploy the web app with the new Receptionist page first. It never asks for `sync_error`. The old page asks for it,
   so after step 2 it would fail to load ("settings didn't load") until the new page is out. Apply step 2 straight
   after: until it is applied, the status the new page reads still carries the reason in its response (the page never
   shows it). That is no new access: before the file, owners, admins and managers can already call
   `zella_assistant_delivery_status` and read `sync_error` from the table, and the old page reads and shows it
   (`tests/security_fixes/receptionist_problem_privacy.sh`, "before the file"; CodeAnt on #291).
2. Apply `sql/zella_receptionist_problem_privacy.sql` (read committed, schema change lock). Verify:
   `select md5(pg_get_functiondef('public.zella_assistant_delivery_status(uuid)'::regprocedure));` gives
   `2964a23d5e746469b376dcd29cf3f73f`, and
   `select has_column_privilege('authenticated', 'public.agent_config_versions', 'sync_error', 'select');` gives false.
   It refuses with `VERSION_MISMATCH`, changing nothing, when `agent_config_versions` has any privilege, on the table
   or any column, for a role other than its owner and `service_role`, besides the table wide SELECT for
   `authenticated` granted by the owner (or, on a re-run, its column grants): one write grant, a grant to `anon`,
   PUBLIC or any other role, or `authenticated`'s SELECT from another grantor or with the grant option is enough. `service_role`'s grants are
   never checked or changed.

Rollback: `sql/rollback/zella_receptionist_problem_privacy_rollback.sql` restores the function and the table wide
SELECT exactly. It refuses, changing nothing, with `ROLLBACK_DRIFT` if the function changed since or is gone, if the
archived text isn't production's version exactly (stored md5 and text md5 both `ce9f2dd6`), or if the table's grants
(every grantee, privilege, grantor and grant option on the table and each column, besides the owner's and
`service_role`'s) are not exactly the state's: with nothing archived, the owner's table wide SELECT for `authenticated`
alone (a SELECT on `sync_error` alone, or an UPDATE beside the SELECT, is refused); with the archive, the file's column
grants alone. And with
`ROLLBACK_ARCHIVE_MISSING` if the function is this file's version but its archive row is gone. No rows change either
way.
