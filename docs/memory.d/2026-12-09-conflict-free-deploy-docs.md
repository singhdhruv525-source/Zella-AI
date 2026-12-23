# 9 Dec 2026: one file per change for the deploy order, deploy steps, pending status rows and memory entries

The owner approved a structural fix (D-275, "Fix the files (Recommended)", 9 Dec 2026): nearly every pull request appended to the same lines
of `docs/admin/deploy-order.txt`, `docs/admin/DEPLOY_ORDER.md`, `docs/SCHEMA_STATUS.md` and `docs/MEMORY.md`, so each
merge made every other open pull request conflict.

- `docs/admin/deploy-order.d/`: one file per pending migration; `node scripts/deploy_order.mjs` assembles the order
  (file name order, then `after:`, a stable topological sort; a cycle, an unknown name or a duplicate is an error). It
  replaced `deploy-order.txt` with the same order: the assembled list equalled the old file's 171 lines exactly
  (`tests/deploy_order/fixtures/deploy-order-2026-12-09.txt`). The release rehearsal, `tests/payment_stop_calls` and
  the order check read it.
- `docs/admin/deploy-steps/`: the 54 change sections of `DEPLOY_ORDER.md`, one file each, unchanged; `DEPLOY_ORDER.md`
  keeps the intro and "One schema change at a time".
- `docs/schema-status.d/`: the 169 pending files' rows of `SCHEMA_STATUS.md`, one file each, named like the order file.
- `docs/memory.d/`: new dated memory entries, one file each.
- Tests: `node --test tests/deploy_order/test.mjs` (in `npm run lint`), `tests/release_rehearsal/test.sh` (a folder
  order and a cycle).
- Lesson: when every change appends to one shared list, give each change its own file and assemble the list.
- Open pull requests move their own lines into their own files once, in their next merge of main after this lands.
