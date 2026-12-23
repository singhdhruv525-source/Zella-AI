# Four small audit fixes (SB1, SB2, SB3, FE1; 22 Dec 2026)

- **SB1:** every function's `deno.json` asks for supabase-js 2.118.0 exactly (the version the locks held; nothing
  upgraded) and document-link has a `deno.lock`. `web/tests/denoPins.test.mjs` refuses a range or a missing lock.
  The test also refuses a lock whose import text differs from `deno.json` (`--frozen` would refuse it too). billing-api,
  owner-onboarding and signup-check still fail `--frozen`, as on main: their locks hold functions-js 2.120.1 without the
  openai types package it now lists; completing them adds packages, so it is a change of its own.
- **SB2:** the audit read `sql/baseline`; in production those 17 rules already have `(select auth.uid())`. The only bare
  one of 544 was `renewal_checkouts_owner_read`: `sql/zella_renewal_checkouts_policy_initplan.sql`, built, **not
  applied**. Its suite also refuses a bare auth call in any rule.
- **SB3:** Auth errors are told apart by `error.code` first (`web/src/authCodes.js`). New screens use `authErrorIs`, never
  their own match on Auth's words. `validation_failed` and `unexpected_failure` cover many causes, so there the message
  still decides.
- **FE1:** `prefix(tw)` on Tailwind's utilities import too; the built CSS is byte for byte the same.
- **Lesson:** check a database finding against production's `pg_policies`, not `sql/baseline`, which later files change.
