# Evidence of the 7 Dec 2026 deploy

The deploy agent's records for each card it ran (725-1, 725-1-fix, 725-2, 727-0a, 727-0b, 727-1), and
`727-1_prod_after.txt`, the production values read after card 727-1. The cards themselves are in `../cards/`.

## Files these records name that were not kept

The records point to working files the deploy agent kept in its own session workspace (`scratchpad/deploy/`). That
workspace did not outlive the session. On 8 Dec 2026 they were looked for on the session machine (every
`/tmp/claude-0/*/scratchpad`, and the whole file system by name) and in the repository's history on every branch, and
were not found. They were not recreated from memory, so these records are the only account of them:

- the backups `../backup/725-1/`, `../backup/725-2/`, `../backup/727-0b/` and `../backup/727-1/` (each record lists
  what it saved and the md5s it checked);
- `../fn_727_expected.txt`, the expected function md5s that card 727-1's check compared against (the result is in
  `727-1.md` and `727-1_prod_after.txt`);
- `scratchpad/deploy/fix_725-1.sql` (md5 afda68715c0f1619efac85b4a5bd6efa), the exact SQL applied on production as
  migration `zella_message_caller_match_exact_fix` (log 20261207182148). Its effect is fully determined by the
  repository: it rewrote `zella_message_customer` to the text of `sql/zella_message_caller_match.sql` (a5303149), so
  building from that file gives production's function directly (`sql/MANIFEST`, `725-1-fix.md`).

Production's own copies of the replaced definitions are kept in `public.zella_function_archive` by each file, which
is what their rollbacks restore from.
