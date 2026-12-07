# Tests

Every suite runs on the isolated Postgres only (`tests/lib/isolated_guard.sh` refuses anything else; QA-1), with fake
data (SEC-4), and nothing reaches the real world (NN-3).

## Test databases

A suite never drops a database by name alone, because another run may be using the same name at the same time. There
are two kinds of suite.

**Suites that keep their own list** (ZELLA_OWN_DBS). They call `zella_install_cleanup_trap` from
`tests/lib/isolated_guard.sh` once, before they make any database, and never set a trap of their own. The helper:

- owns this process's list, with the process's PID in an owner file beside it;
- refuses an EXIT trap set by something else, unless that trap's command is passed as its extra;
- at exit, runs the extra cleanup first, then drops every database on the list by its recorded OID.

A failed extra or cleanup prints FAIL and fails the run. `KEEP=1` keeps the databases and names them.

`zella_own_db_create`, `zella_own_db_copy` and every path that records a database refuse unless the handler is in
place. In a tool the suite starts, such as `tests/lib/build_live.sh` or `sql/baseline/restore.sh`, the list's owner
must still be running. `zella_own_db_drop` drops only a database this run recorded. These suites use run-unique
names (`zella_run_id`), so they never leave a database behind or touch another run's.

`tests/lib/helpers_test.sh` checks every such script. In a suite that keeps its own list:

- the word `trap` is refused, and so are a drop by name, a helper that comes after the first database is made, and a
  redefinition of the handler.
- `tests/lib/build_live.sh` is a tool: it records into its caller's list, never cleans it, and keeps only its own
  three traps.

**Suites that keep no list** call `tests/lib/build_live.sh` with a fixed or per-process name and no list. They are
being converted (follow-up on #288). Their database is left behind at the end, and a second run under the same name is
refused, not dropped. The refusal says how to clear it: check that no run uses it, then drop it by its exact name, or
run under another name. This fails closed: a database that may be another run's is never dropped.
