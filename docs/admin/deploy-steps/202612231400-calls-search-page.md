# The Calls page's search, days and outgoing calls (23 Dec 2026)

One file, `sql/zella_calls_search_page.sql`, with the owner's approval (NN-4): one new read only function, no table, data or permission changes.

1. The order doesn't matter: the web app asks for it, and while it isn't there falls back to `zella_calls_page` and hides the search box, Outgoing and the
   dates.
2. Apply the file at read committed. It stops with `VERSION_MISMATCH`, changing nothing, if a helper it uses isn't the version it was written for.
3. Check (a read): `select has_function_privilege('anon', oid, 'execute') from pg_proc where proname = 'zella_calls_search_page'` answers one row, false.
   Then open Calls as a member: the search box and "All dates" show, and a name finds that caller's calls.
4. Record it: the row to `docs/SCHEMA_STATUS.md`, the name to `sql/MANIFEST`, and `docs/BACKEND_SCHEMA.md` made again.

Rollback: `sql/rollback/zella_calls_search_page_rollback.sql` (exact). The page goes back to the list without search by itself.
