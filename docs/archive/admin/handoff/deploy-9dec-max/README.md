# 9 Dec 2026 pm: the maximum safe deploy set (98 files)

On 9 Dec 2026, afternoon, the owner approved applying the maximum safe deploy set ("Yes, all 5 batches"; `NN-4`,
`DEC-1`). All 98 files are now in production and in `sql/MANIFEST` (lines "max 1" to "max 98"). Each file was the
file as on main `b53172dc`; none of the 98 has changed on main since.

- `plan.md`: the plan as prepared before the applies (isolated Postgres 16 only): why each file is in or out, the
  batches, the expected fingerprints, the lock timeouts, and the edge functions and n8n workflows that become
  deployable by name (none was deployed). Paths in it such as `logs-9dec-max/` are the planner's working notes, not in
  this repository.
- `evidence/order.txt`: the 98 files in apply order.
- `evidence/deploy-log.md`: the coordinator's record of every pre- and post-check (counts, md5s and settings only; no
  customer rows, no secrets).
- `evidence/postcheck-b1.txt` to `postcheck-b5.txt`: each batch's functions with their md5 (`signature|md5`), as
  compared read only after the batch.

## How it was applied

| Files | Part | How | Migration log |
|---|---|---|---|
| 1 | `zella_event_dispatch` alone | apply_migration | 20261209122354 |
| 2 to 10 | b1_part1 | apply_migration | 20261209123929 |
| 11 to 13 | b1_part2 | apply_migration | 20261209124427 |
| 14 to 20 | b2_part1 | apply_migration | 20261209125535 |
| 21 to 24 | b2_part2 | apply_migration | 20261209130435 |
| 25 to 28 | b2_part3 | apply_migration | 20261209131409 |
| 29 | b2_part4 | apply_migration | 20261209132112 |
| 30 to 98 | b3_part1 to b5_part2 (11 parts) | the owner, in the Supabase SQL editor | none (no `schema_migrations` row) |

Each part set `lock_timeout` to 5 seconds once at its top; each file kept its own `begin` and `commit`. Four
confirmation prompts for b3_part1 timed out unanswered (nothing applied, checked read only each time), so the owner ran
b3_part1 onwards in the SQL editor. Files 30 to 98 are therefore missing from Supabase's migration log; this record
and `sql/MANIFEST` are where they are listed.

## Checks

- Before: 256 groups, 5,073 items, aggregate `4490c766` (the capture after cards A1 to A3).
- After each batch, read only on production, the fingerprint matched the isolated rehearsal: B1 5,189 / `49b3826c`,
  B2 5,473 / `bf9da7a3`; after B3 plus b4_part1, 6,086 / `a0331f6a`; after b4_part3, 6,284 / `d2ac1a4b`; after all 98,
  **256 groups, 6,530 items, aggregate `5020a1bbbcf2adee03aa55f46eac0e0d`**. Each of the middle values was checked
  against a fresh isolated rehearsal stopped at the same file.
- Every `*_live` switch stayed off; no business was busy; no rollback was needed.
- The isolated build of `sql/baseline` plus this `sql/MANIFEST` (run-unique names on the isolated Postgres 16 server)
  gives 256 groups, 6,530 items and aggregate `5020a1bb`, the same as production. `sql/live/production.fingerprint`
  holds that build's 256 lines: production's per-group lines were read only as their aggregate, and an equal aggregate
  md5 over the same 256 lines means the same lines.

Kind of proof: real production, read-only checks; the isolated rehearsal and each file's own suite before the applies.

## What it means for open work

- **#742 (lock sweep)** edits 72 of these 98 files. Applied files are never edited (`DB-7`): #742 must drop its edits to
  them (listed in this pull request's description), and check that its edits to their rollbacks still undo exactly
  what was applied.
- Still pending: the 54 files left in `docs/admin/deploy-order.txt`, with the reasons in `plan.md` section (2). Three of
  them need a rebuild before they can apply on top of this set: `zella_invitation_resend_authorization`,
  `zella_pack_90_days` and `zella_onboarding_pack_90_days`.
- The security test `offer_code_attempts` step 7 now gets `one_per_year`: that is `zella_offers_owner_only`'s
  one-discount-a-year rule (`REQ-BIL-27`), by design; the test needs updating.
- Edge functions and workflows that now find every database function they call (by name only; each still needs its
  own review and deploy card): `business-email`, `document-link`, `owner-provision-business`, `platform-emails`,
  `staff-invite`, and the n8n workflow `zella-followup-emails`. None was deployed.
