# Card P17: Postgres 17 check (isolated only, never production)

**Done, 8 Dec 2026, before card 01** (isolated clusters only): Postgres 17.12 gave the same results as 16 for every card
file; the summary is `../evidence/P17-summary.txt`. The plan below is kept as written when this card was prepared,
before a Postgres 17 binary was available.

Needs: the coordinator's OK to download software into the scratchpad (as on 7 Dec: Postgres 17 from cache.nixos.org with
`nix build nixpkgs#postgresql_17`, user space, removable). Not production: no approval of a production change.

Why: production runs PostgreSQL 17.6; every md5 guard and every rollback comparison in these files was made on the
isolated Postgres 16. On 7 Dec the P17 check found 16 and 17 print every definition identically for #678, #725 and
#727, but it has not been run for the files of cards 01 to 13 and D1 to D5 (HANDOFF build list 1 names it a deploy
blocker for every pending file). No Postgres 17 binary is installed in this session (`/usr/lib/postgresql` has 16
only; no `/nix/store` copy), so it was **not run** for this plan.

Steps (isolated, throwaway cluster on port 55437 in the scratchpad, stopped by its PID after):
1. Restore the baseline plus #729's `sql/MANIFEST` there (`tests/lib/build_live.sh` with `ZPG_PORT=55437`, a run-unique
   template name, never `zlive`); check the fingerprint equals `sql/live/production.fingerprint` (256 groups, 4,951 items).
2. Run `tools/standalone.sh` and `tools/compat.sh` from this plan (kept in the scratchpad) against it for the 16 READY
   files and the D files: each applies alone, runs twice, rolls back exactly; the set applies in card order; every
   other pending file gives the 16 result. Run each card's own suite (each card names it on its "Its own suite" line, `01.md` to `13.md`).
3. Compare every created function's md5 and every created index, constraint and trigger text with the 16 values on the
   cards. Any difference: the file refuses or its rollback refuses `ROLLBACK_DRIFT` on production; the fix is a reviewed
   PR that adds 17's string to the guard. No production card runs until then.
4. Drop everything made; record the evidence.

Time: about 1 hour. Risk to production: none.
