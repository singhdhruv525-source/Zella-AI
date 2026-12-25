# Running the database tests

Every database test runs on a throwaway server on this machine, never on production or a hosted database (`QA-1`).
`tests/lib/isolated_guard.sh` accepts exactly two data directories, over a local socket, and only database names that start with `z`.

| Server | Use it for | Socket and port | Start it (also after a restart) |
| --- | --- | --- | --- |
| **PostgreSQL 17.6**, production's version | every release rehearsal (`QA-5`), and the full run of the suites | `/var/lib/postgresql/zella-sec17`, 55434 | `tests/lib/pg17/setup.sh` (as root; `--stop` stops it) |
| PostgreSQL 16 | everyday work; the scripts' default | `/var/lib/postgresql/zella-sec`, 55433 | the command below |

Start 16 (as root, on one line; it listens on its socket only):

```bash
su postgres -c "/usr/lib/postgresql/16/bin/pg_ctl -D /var/lib/postgresql/zella-sec/data -l /var/lib/postgresql/zella-sec/log.txt -o \"-p 55433 -k /var/lib/postgresql/zella-sec -c listen_addresses='' -c max_locks_per_transaction=256\" -w start"
```

Choose the server with two settings; without them a script uses 16:

```bash
tests/lib/pg17/setup.sh
export ZPG_HOST=/var/lib/postgresql/zella-sec17 ZPG_PORT=55434
tests/lib/live_check.sh                          # the repository rebuilds production: 256 of 256 groups
tests/release_rehearsal/run.sh --keep-going      # a release: must end "server: PostgreSQL 17..." and "RESULT: PASSED"
JOBS=2 tests/run_all.sh                          # every suite, two at a time
```

- **Setup:** PostgreSQL 17.6 comes from conda-forge into `/opt/zella-pg17`; `tests/lib/pg17/packages.txt` fixes every file's checksum. To follow
  a new production version, replace that list and `VERSION` in the script together, then move the old folder and cluster away.
- **Nothing is shared between the two:** the server's version is part of every template's fingerprint, and each server has its own locks.
- **Locks:** both servers run with `max_locks_per_transaction = 256` (9 MB more memory each: 143 to 152 MB). With the default, 64, several builds
  at once ran out of shared memory. `show max_locks_per_transaction` gives the value in use; a change counts from the next start. Restart a
  server only when nobody else is connected (`select count(*) from pg_stat_activity where backend_type = 'client backend'` says 1, yourself).
- **Roles belong to a server, not a database.** A file that needs a role must find it on a new server too: add it to
  `sql/baseline/00_supabase_stubs.sql`, never only in one suite.
- **Supabase's own functions have production's arguments in the stand-in.** `vault.create_secret`, `vault.update_secret` and
  `cron.alter_job` there are as production's (read 25 Dec 2026). Production refused a file whose check named an older list of arguments that only the stand-in had
  (`docs/memory.d/2026-12-25-vault-signature.md`). A difference from production is fixed in `sql/baseline/00_supabase_stubs.sql`, for every suite.
- **Catalog names differ:** a database's ICU locale is `daticulocale` on 16 and `datlocale` on 17. Read such a column through `to_jsonb(row)`.

- **Disk:** a full run leaves about 340 databases behind (12 GB) and needs about 10 GB more while it runs. On the 17 server, when nobody uses it,
  drop them all: `tests/lib/pg17/setup.sh --stop`, delete its `data` folder, run the script again.

## Scripts that stand alone (since 24 Dec 2026)

`tests/run_all.sh` runs each `tests/<suite>/run.sh`. A test script beside it that no `run.sh` names goes red unseen: load and scale tests, the
suites' own clean-up tests and three Stripe journeys had. So every one is either run by its suite or listed in `tests/not_run/standalone.txt`
with why it stands alone. `tests/not_run/find.mjs` names the ones that are neither; it runs with the lint and at the end of every
`tests/run_all.sh`, which then fails.

```bash
tests/run_all.sh --solo                          # every listed script that needs only the test server (about 10 minutes); run it with a full run
tests/run_all.sh ai_texting/load.sh              # one of them
```

## When a file is recorded as applied (since 25 Dec 2026)

A suite that builds production now and then applies its own file is red from the commit that puts the file's name into `sql/MANIFEST`: the
file is already there. In that same pull request the suite moves to `tests/lib/own_state.sh` (its header says how), and so does every other
script that applies the file (`grep -rl "sql/<name>.sql" tests`). It then runs twice: on production just before the file, as when it was
built, and on production now, where nothing is applied or rolled back and every check of what the file does runs again. What a file does
once to the rows it finds (a fill, a respelling) is checked there on the copy's own rows, never on rows the suite adds afterwards.

## A live business in a test (since 23 Dec 2026)

Production refuses a business written as live without a fallback number (`sql/zella_fallback_number_required.sql`). A suite whose subject is
something else sets `ZLIVE_BUSINESSES=1` before it builds: `tests/lib/build_live.sh` then loads `tests/lib/live_businesses.sql` into that copy,
and a business written as live goes the way a real one does: in setup, a default receptionist with a made-up number, then live. Every check of
the rule stays on. The second part of a suite on `tests/lib/own_state.sh` has it by default. Leave it off (`0`) when the suite is about fallback
numbers. A suite that makes the receptionist itself, or updates a business to live, gives its settings a number.

A suite that found a gap on production now, while its fix waits in `docs/admin/deploy-order.d/`, names that file in `ZLIVE_PENDING`: `tests/lib/build_live.sh` applies it
to the copy of production now, unless it is in `sql/MANIFEST`, and prints a NOTE. `ZLIVE_PENDING= tests/<suite>/run.sh` shows production as it is.
Such a pass says nothing about production as it is, so it is never shown as one: the suite's last line reads `production now + pending <files>: passed`
(`tests/lib/own_state.sh`), and `tests/run_all.sh` writes `green*` with the files in `results.tsv` and counts those suites apart. A suite that
applies such a file itself calls `tests/lib/pending_note.sh <file>` after it.

## Never pipe into `grep -q`

With `set -o pipefail`, `echo "$out" | grep -q x` can say no although `x` is there: grep stops at its first match, the writer is cut off, and the
pipeline fails. It depends on timing, so it shows now and then on a busy machine, and a check like `... | grep -q bad && fail || pass` then passes
wrongly. Read the output into a variable and write `grep -q x <<< "$out"`. The same goes for `head`, `grep -m1` and `sed q` where the result is used.

`tests/early_exit/find.mjs` finds both in every script and runs with the lint (`tests/early_exit/test.mjs`). A harmless one goes in
`tests/early_exit/exceptions.txt` with its reason.

## Deletes that depend on object numbers (found 23 Dec 2026, a fault of the schema, not fixed yet)

112 pairs of foreign keys link one table to the same parent twice: one clears or removes the row, the other (`..._same_biz`) only checks.
Postgres fires them by name, and the name ends in the object's number as text, so `100001` comes before `99999`. In a database where the
check comes first, deleting a customer or a knowledge answer fails with a foreign key error. The numbers are given when a database is made,
restored or moved to a new major version, so the same schema works in one copy and fails in another. `tests/lib/fk_firing_order.sql` (read only)
counts them; expect `wrong_order` 0. The 17 server starts its numbers at 10 million so its tests don't fail at random.

## What newer minor versions change (audit, 23 Dec 2026)

Seen on 16.16; production (17.6) and both servers here don't do it yet, and a later 17 minor will.

- **A stamp on every new column:** `pg_attver=<number>` in `pg_attribute.attoptions`, a new number each time. A column dropped and made
  again always differs in it, so a comparison ignores the number.
- **`ALTER COLUMN ... TYPE` is refused** when a function's default or a SQL function body depends on the type. A new migration
  doesn't rely on it: add a column, copy, switch, then drop (`DB-6`).
