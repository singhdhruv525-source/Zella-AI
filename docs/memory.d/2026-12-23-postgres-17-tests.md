# 23 Dec 2026: the database tests also run on PostgreSQL 17.6, production's version

- **Second isolated server:** `tests/lib/pg17/setup.sh` (conda-forge build, checksums fixed), socket `/var/lib/postgresql/zella-sec17`, port 55434.
  Release rehearsals run there (`QA-5`). How to use both: `tests/README.md`. The guard accepts exactly these two data folders.
- **Result:** the repository rebuilds production on 17 (256 of 256 groups), the rehearsal of the pending files passes, and no suite is red on 17
  for a reason that 16 doesn't share.
- **Fault found, not fixed:** some deletes depend on object numbers (`tests/lib/fk_firing_order.sql`, `tests/README.md`). Check it read only on
  production, and after every restore or upgrade.
- **Lessons:** a role made by one old test hid that a new server couldn't build production at all; a `pg_dump` older than the server prints nothing,
  and two empty dumps are equal; a test that needs daytime sets every business's time zone, not only the first ones.
- **Out of shared memory:** several builds at once used up the lock table (`max_locks_per_transaction` 64). Both servers now have 256; 16 uses it from
  its next start. A failed build always names its reason (`tests/lib/build_live_error_test.sh`): it used to look for `ERROR` only, and psql said `FATAL`.
