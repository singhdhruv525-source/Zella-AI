# Tests

Every suite runs on the isolated Postgres only (`tests/lib/isolated_guard.sh` refuses anything else; QA-1), with fake
data (SEC-4), and nothing reaches the real world (NN-3).

## Test databases

A database another run may be using is never safe to drop by name alone. Two kinds of suite exist today.

**Suites that keep their own list.** These suites set `ZELLA_OWN_DBS`, or call `zella_install_cleanup_trap` or
`zella_live_copy`. They call `zella_install_cleanup_trap` from `tests/lib/isolated_guard.sh` once, before they make any
database, and set no trap of their own.

The helper owns this process's list. The list's owner file beside it holds the PID and that process's start time.
The handler, the cleanup, the guard and the helper are readonly functions, so `unset -f` or a redefinition is refused.

At exit, the handler:

1. runs the extra cleanup;
2. waits for the run's background jobs;
3. drops every database on the list by its recorded OID.

A failed step prints FAIL and fails the run. Only `KEEP=1` keeps the databases, and the handler names them.

`zella_own_db_create`, `zella_own_db_copy` and every path that records a database refuse unless the handler is in
place. In a tool the suite starts (`tests/lib/build_live.sh`, `sql/baseline/restore.sh`), the list's owner must be
the same running process. `zella_own_db_drop` drops only a database this run recorded. So these suites drop nothing
by name.

Their default names are not all run-unique yet. Nine use a fixed default:

- business_clock (`ztzf_business_clock`)
- closures_local_day (`zt_closures_local_day`)
- contact_window (`ztzf_contact_window`)
- dispatch_destination (`zt5_dispatch`)
- document_second_person (`zt_document_second_person`)
- honest_numbers (`zt_honest_numbers`)
- industry_launch_gate (`zt_industry_launch_gate`)
- timezones (`zella_tz`)
- usage_month (`zella_usage_month`)

A leftover under such a name, or another run using it at the same time, makes the run refuse; it never drops the
other database. Pass another name (`ZT_DB`, `ZTEST_DB` or `ZT5_DB`) to run beside it. extra_line_money_rules tracks
only its drift copy; its main database comes from `tests/locations/lib.sh` without a list.

`tests/lib/helpers_test.sh` checks every such script. With comments removed (a `#` counts only outside quotes):

- the word `trap` is refused;
- a drop by name is refused;
- the helper must come before the first database is made;
- the handler must not be redefined.

`tests/lib/build_live.sh` is a tool: it records into its caller's list, never cleans it, and keeps only its own
three traps.

**Suites that keep no list.** They call `tests/lib/build_live.sh` with a name and no list. They are not converted yet
(follow-up on #288). Counted on 7 Dec 2026, on code lines only (comment lines ignored):

```sh
n=0; nl=0; drop=0
for f in $(find tests sql -name '*.sh' | sort); do
  [ "$f" = tests/lib/build_live.sh ] && continue
  b=$(grep -vE '^[[:space:]]*#' "$f")
  grep -q 'build_live\.sh' <<< "$b" || continue; n=$((n+1))
  grep -qE 'ZELLA_OWN_DBS|zella_install_cleanup_trap|zella_live_copy' <<< "$b" && continue; nl=$((nl+1))
  grep -qiE 'drop[[:space:]]+database' <<< "$b" && drop=$((drop+1))
done; echo "$n call build_live.sh; $nl keep no list; $drop of those drop a database by name"
```

That gives 109 scripts that call `build_live.sh`, 84 that keep no list, and 47 of those that drop a database by name.
The count leaves out the suites that build only through shared library files (`tests/locations/lib.sh`,
`tests/stripe_pipeline/lib.sh`, `tests/lib/aiphone_fixtures.sh`) and keep no list. 52 scripts name one of those files;
on code lines, 49 of them build only through it and keep no list, one also calls `build_live.sh` itself (counted
above), and one names it only in a comment.
Grepping whole files, comments included, gives different totals (a reviewer's grep gave 105 and 46). The counts above
come from the command shown.

Two things are true of these 84 suites:

- A second run under the same name is refused by `build_live.sh`, not dropped. The refusal says how to clear it:
  check that no run uses it, then drop it by its exact name, or run under another name.
- The 47 that drop by name, many with a fixed default name (for example `tests/no_card_details/run.sh`,
  `zlr_no_card_details`), can still drop a database another run made under that name. They are the higher risk and
  are converted first.

### Known limits

Bash can't prevent these, and they are accepted (the coordinator's ruling on #288). The runtime guard still refuses any
database a run tries to make after one of them.

- `exec` replaces the shell, so no exit handler runs.
- An EXIT trap replaced after the run's last database is made: nothing is made after it, so the guard never sees it.
- `KEEP=1` keeps the run's databases, by design (they are named at exit).
- A function named `builtin` or `command` defined after the run's last database is made: the scan refuses it and the
  handler fails at exit (FAIL, exit 1), but that run's databases are left behind.
