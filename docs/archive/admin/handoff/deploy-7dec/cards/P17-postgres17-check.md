# Card P17: Postgres 17 check (isolated only, not production)

Why: production runs PostgreSQL 17.6. The files were built and tested on the isolated Postgres 16.
Already proven read-only on production (no binary needed):
- every function md5 the files start from matches what they expect (all 11 functions these files edit);
- the old index text callbacks_one_live_idx prints exactly as #725 expects;
- the whole structure fingerprint of production equals the isolated copy (a73b64ba00a4e2cf2881f78465b4d4ef, 256 groups).
Not proven: text Postgres prints for things the files CREATE: #725's new index (NULLS NOT DISTINCT), its trigger and
the backfill's constraints; #727's constraint, index and trigger. The rollbacks compare these exactly. If 17 prints
them differently, the rollback refuses ROLLBACK_DRIFT on production.

No Postgres 17 binary is installed here (only 16; no docker daemon; nothing in /nix/store). apt.postgresql.org is not
reachable; cache.nixos.org is.

Proposal (needs the coordinator's OK; it downloads software, though not a system package):
1. nix build nixpkgs#postgresql_17 into the scratchpad (user space, /nix/store; removable with nix-store --gc).
2. Start a throwaway cluster in the scratchpad on port 55437, owned by me, stopped by its PID after.
3. Restore the baseline + MANIFEST there (tests/lib/build_live.sh with ZPG_PORT=55437), run both chain rehearsals and
   both PR suites (tests/callback_customer/run.sh, tests/sms_stop_line/run.sh), then drop everything I made.
4. If any printed string differs, report it; the fix is a reviewed PR that adds 17's string to the guards. No deploy until then.
Other options: (b) apt install postgresql-17 (system package; the repo host is not reachable here); (c) a Supabase
branch (real 17.6, but it is a paid resource on the owner's Supabase account: owner approval needed).

## Result (done 7 Dec 2026, coordinator-approved sandbox action; no production)
Postgres 17.12 built with nix (nixpkgs#postgresql_17) into the scratchpad; a throwaway cluster on port 55437 (data
/var/lib/postgresql/zdep17, postgres user, socket only). Production runs 17.6; definition printing is the same within 17.
- Production-shaped copy on 17: structure fingerprint a73b64ba00a4e2cf2881f78465b4d4ef = production's.
- #725 suite on 17: 69 passed, 0 failed. #727 suite on 17 (head a1f9a04e): 58 passed, 0 failed.
- #725 chain rehearsal on 17 (#678, #725, backfill; apply twice, rollback twice, exact, reapply, full undo): 29 passed, 0 failed.
- #727 chain rehearsal on 17 (contact_key, concurrent prebuild, stop line): 22 passed, 0 failed.
- Every rollback's definition-text checks passed on 17: each rollback ran from the applied state with rc 0 (a mismatch
  would have stopped it with ROLLBACK_DRIFT) and left the exact earlier state.
- Direct comparison: all five files applied on 16 and on 17, then every index, constraint and trigger definition on the
  touched tables, every public function md5 and the touched columns dumped: 1311 lines, IDENTICAL
  (md5 dd8de361171eaaae377a5388bae837dc on both). No file or line needs 17's text added.
Sandbox note: the repo's isolation guard pins the 16 data directory, so the 17 runs used a scratch, non-git copy of each
tree where only that one path was changed to the 17 data directory (every other check kept). Nothing was committed.
Cleanup: cluster stopped by its PID (20532), its data directory removed, every database I made dropped, scratch copies
removed. The nix build stays in /nix/store (scratchpad/pg17 link) for #727's recheck after it merges.
