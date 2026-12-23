## Offer code attempts (CodeRabbit finding, PR #219; 4 Dec 2026)

**Done, 8 Dec 2026 (owner's approval, card 04d; migration log 20261208182137).** `sql/zella_offer_code_attempts.sql` is applied: check d3cffaba, claim 194a80a2, helper 5a6ad3f6. Checked read only afterwards; every value is in `docs/archive/admin/handoff/deploy-8dec/evidence/deploy-log.md`. **What an operator does now: nothing.** The steps below are kept as the record of the apply, not as instructions: their pre-checks describe production before it. A rollback needs the owner's approval.

`sql/zella_offer_code_attempts.sql` adds one server-only helper and changes `zella_offer_check_code` and
`zella_offer_claim`. It needs nothing deployed first; the web app needs no change (it already shows the
`too_many_attempts` words). Needs the owner's approval (`NN-4`).

1. Apply it at read committed. It stops with VERSION_MISMATCH unless production still runs the versions it was written
   for (preview `f0d8cf10d922fd242839fecf566b05e4`, claim `a41d5ac3b9f97869574860948e97110d`).
2. Verify: `select md5(pg_get_functiondef('public.zella_offer_check_code(uuid,text)'::regprocedure)),
   md5(pg_get_functiondef('public.zella_offer_claim(uuid,uuid,text,text)'::regprocedure));` returns
   `d3cffabad4780d807fe8d6fbb12702e8` and `194a80a25ba0623e5d2b768bb66044f0`.
3. Rollback if needed: `sql/rollback/zella_offer_code_attempts_rollback.sql` through `sql/rollback/run.sh`.
