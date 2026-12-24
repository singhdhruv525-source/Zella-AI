# The call list loads fast (23 Dec 2026)

One file, `sql/zella_calls_view_fast.sql`, with the owner's approval (NN-4): one view and one small new function. No table or data changes.

1. The order doesn't matter, and nothing needs publishing: the view keeps its name, columns and permissions.
2. Apply the file at read committed. Replacing the view waits 2 seconds at most for calls being read, then stops having changed nothing; run it again.
   It stops with `VERSION_MISMATCH` if the view or a function it asks isn't the version it was written for.
3. Check (reads): `select reloptions from pg_class where relname = 'calls_view'` answers `security_invoker=false, security_barrier=true`; open Calls as an
   owner and as a staff member: the owner sees transcripts, the staff member only where the owner allows it.
4. Record it: the row to `docs/SCHEMA_STATUS.md`, the name to `sql/MANIFEST`, `docs/BACKEND_SCHEMA.md` made again.

Rollback: `sql/rollback/zella_calls_view_fast_rollback.sql` (exact): the same access, slow again.
