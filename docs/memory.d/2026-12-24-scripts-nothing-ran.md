# 24 Dec 2026: test scripts nothing ran

- About 110 test scripts were run by no suite, so nobody saw them fail. All that need only the test server ran on PostgreSQL 17; about 20 were red
  and are repaired. `tests/not_run/standalone.txt` lists them, `tests/run_all.sh --solo` runs them, and `tests/not_run/find.mjs` (lint, and the end
  of `tests/run_all.sh`) names any new script nothing runs.
- The Stripe journeys through the fake provider are a suite now (`tests/stripe_e2e/run.sh`). Three were red: the consent words, the owner-only
  plan change, and the fake didn't know that a payment is read with its latest charge.
- `KEEP=1` of `tests/run_all.sh` reached the suites, where `tests/lib/name_claim.sh` read it as "leave my databases": that filled the disk and turned
  the clean-up tests red. The runner keeps it to itself now.
- `tests/lib/aiphone_fixtures.sh` could drop the shared template when a suite was given its name. It checks the name first now.
- Still red, each for a real gap: `admin_plans_page/scale.sh` (the offers list takes 110 to 200 ms for 100 offers since `zella_plans_offers_reads`,
  10 to 15 ms before; the budget is 100) and `tenant_isolation_fixes/proof_mutations.sh` (it needs a clean F-10: see the note of 23 Dec).
