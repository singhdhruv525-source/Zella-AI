# 23 Dec 2026: the documents say what production really has

- The audit found the documents calling applied migrations "built, not applied". Every current document now gives the day from
  `sql/MANIFEST`. Applied is not switched on: the live switches and the deploy of each edge function are separate.
- **The check:** `node tests/docs_status/applied_test.mjs`, part of `npm run lint` in `web`. It fails when a current document says
  a file of `sql/MANIFEST` is not applied. Two lines of the rulebook (AI-24, AI-25) wait for the owner.
- `tests/anon_functions/run.sh` compares ARCHITECTURE §30's list of functions anyone can call with an isolated copy of production.
- **Lesson:** the pull request that adds a file to `sql/MANIFEST` also corrects the sentences about it, and moves its row from
  `docs/schema-status.d/` to `docs/SCHEMA_STATUS.md`.
