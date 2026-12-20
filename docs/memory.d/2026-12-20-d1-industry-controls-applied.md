# 20 Dec 2026: D1 (at most 2 call attempts) and the industry owner controls applied, owner-provision-business v31 released (owner approved)

**Live now.** Through the Supabase connection, each after a read-only check that the text sent hashed exactly as the
file from `begin;`: `zella_call_attempts_cap` (migration log 20261220103939; the owner's decision D1, PL2 and D-103 of
5 Dec 2026) and `zella_industry_owner_controls` (20261220114533). Both are ahead of their place in the deploy order;
the files still waiting before them (the work envelopes, `zella_payment_stop_writes`, `zella_partition_monthly_1`) still
apply after them on the isolated copy. Each was checked read only before and after against an isolated build of the same
queue (24 and 3 objects). Production and that build then had the same text for all 1,903 public functions (aggregate
`85242c65...`) and the same fingerprint (7,378 items, lines `a3facd77...`). Switches unchanged.

**The data change D1 approved (5 Dec 2026).** Read only before: 0 call automations and 0 open callbacks above 2, 0
waiting for a third try, 0 at their limit with the AI on. 20 industry starting choices (`industry_configurations`) were 3
and are now 2; all 20 are kept in `zella_call_attempts_cap_industry_backup` for the exact rollback. Production had 20,
the repository build 12 (production has more industries); the file lowers whatever is above 2.

**Edge function.** Then the owner deployed `owner-provision-business` (v31) from `main` `56e07964e` (it carries #863's
industry actions). Read only after: all 42 deployed files equal the files of that commit. Before (rollback): v30, commit
`0b8ac1ede`. Deno tests at `56e07964e`: 494 passed, 0 failed (with `--no-check`; the type check fails on
`_shared/body.ts`'s `setTimeout` type, as it already did at `0b8ac1ede`, and did not stop either deploy). Every RPC it
calls exists on production. The web app is not hosted, so the Industries page buttons are not reachable yet.

**Tests** (isolated local test database): `call_attempts_cap` ALL PASSED; `industry_owner_controls` 33 passed, 0
failed; `tests/lib/live_check.sh` PASS, 256 of 256 groups, 7,378 items.
