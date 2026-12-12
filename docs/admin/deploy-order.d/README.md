# Deploy order: one file per pending migration

The order in which the pending migrations (built, not applied) reach production. Machine readable, for
`tests/release_rehearsal/run.sh` (`QA-5`); `docs/admin/deploy-steps/` explains each step and its approvals in words.
It replaced `docs/admin/deploy-order.txt` on 9 Dec 2026 (owner: "Fix the files"), keeping its exact order: every pull
request used to append to the same lines of that file, so each merge made every other open pull request conflict.

Pending = every file of `sql/` that is neither in `sql/MANIFEST` (applied after the baseline) nor in
`docs/admin/before-baseline.txt` (before it). Each pending file has exactly one file here; the rehearsal refuses to
start otherwise, and also refuses an applied, unknown or before-baseline file here.

## A file

Named `<YYYYMMDDHHMM>-<sql file name>.txt`, the time being when its pull request added it (UTC). The files converted
from `deploy-order.txt` carry their old position as minutes after 9 Dec 2026 00:00, so that order stands. Lines:

```
# why it goes where it goes (any number of comment lines)
sql: sql/<name>.sql
after: <name>          (optional, one per real dependency: a pending or applied file this one must follow)
skip: <reason>         (optional, see below)
keeps: <tables or indexes>; <reason>   (optional, see below)
```

- `skip: <reason>`: the rehearsal does not apply it, and prints the reason (SKIP). Only for a file that needs data or
  an external precondition an isolated copy can't have, or one `docs/SCHEMA_STATUS.md` marks "never apply"
  (superseded); never to get green (`QA-2`).
- `keeps: <table>[.<column>], ...; <reason>`: its rollback keeps these on purpose (`DB-4`: a rollback never deletes
  data), as its header says. What the file's apply created must stay exactly as that apply left it; a kept table or
  column that existed before the apply must come back exactly as it was before it, with only the declared renames
  applied and nothing the apply added (row security, grants, policies, indexes and triggers included; `QA-5`,
  `SEC-8`). The rehearsal prints them (KEPT) and reports any change, and any expected line that is gone.
- `keeps: index <name>[, ...]; <reason>`: its rollback leaves these indexes on purpose (for example for a separate
  `DROP INDEX CONCURRENTLY` step). Each must be made by the file's apply (not there before it); only its own definition
  and comment lines are left out of the rollback and whole-run comparisons, exactly as applied (#729).
- `keeps: <tables>; rename: <table>.<old> -> <new>[, ...]; <reason>`: the rollback also renames a column of a kept
  table on purpose: that rename is then the only other change accepted, on the lines it touches. The old column must
  exist after the apply and the new name must not. Any other `<word>:` declaration, or a malformed rename, fails.

## The order

`node scripts/deploy_order.mjs` prints it, one line per file in apply order (rollback is the reverse): by file name,
then every `after:` honoured by a stable topological sort (a file moves only as far as an `after:` needs). A cycle, an
`after:` naming a file that is neither here nor in `sql/MANIFEST`, a name in two files, a bad file name or an unknown
line is an error, and the rehearsal's order step fails on it. Tests: `node --test tests/deploy_order/test.mjs`.

A new migration adds its own file here in the same pull request; a file moving to `sql/MANIFEST` deletes its file here.
Older comments in `sql/` and the tests that say "docs/admin/deploy-order.txt" mean this order.

## How the order was made (5 Dec 2026)

The order of each file's first commit, constrained by every order written in the deploy steps (admin redesign, admin
safety, AI and phone, texting, billing chain, plans and offers, contact window after live switches per PR #237,
money_dates last), the locations order (`tests/locations/lib.sh`), and each file's own "apply ... first"
prerequisites. Where two files edit the same production function and neither accepts the other's version, the file more
others build on comes first and the other one fails in the rehearsal until it is rebuilt: zella_usage_month before
zella_plan_limits_closed, zella_plan_catalog_lock before zella_stripe_plan_guard, zella_closures_local_day before
zella_business_clock. zella_texting_sender goes on top of zella_live_switches and zella_contact_window (messaging safety
order, #237).
