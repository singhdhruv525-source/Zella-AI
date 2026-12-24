# Task titles without phone numbers (23 Dec 2026)

One file, `sql/zella_task_title_number.sql`, with the owner's approval (NN-4): one trigger on `crm_tasks`, no data changes. The web app can go before
or after it.

1. Apply it at read committed. It waits at most 2 seconds for the table; if it can't have it, nothing changed: run it again.
2. Check (a read): `select tgname from pg_trigger where tgrelid = 'public.crm_tasks'::regclass and tgname = 'zella_task_title_number'` answers one row.
3. Record it: the row to `docs/SCHEMA_STATUS.md`, the name to `sql/MANIFEST`, `docs/BACKEND_SCHEMA.md` made again.

Rollback: `sql/rollback/zella_task_title_number_rollback.sql` (exact).
