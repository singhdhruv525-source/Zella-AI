# 16 Dec 2026: the two callback files applied to production (owner approved)

**Live now.** After deploy batch 4, the two files held back from it, in their order: `zella_one_callback_per_transfer`
(migration log 20261216085958; D-95: a refused or failed transfer gives one open callback per call) and
`zella_emergency_callback_late_failure` (migration log 20261216091745; D-108: a transfer that fails late no longer
cancels the emergency's callback, its words stay on a live one; a callback names only its own business's call). Both
went through the Supabase connection, each after a read-only check that the text sent hashed exactly as the file from
`begin;`. Production then had the same text for all 1,817 public functions as an isolated build of batch 4 plus these
two (aggregate `7bd75819...`) and the same fingerprint (7,142 items). Production had no callbacks, so no row was
changed (archive rows only: 3); no live switch changed; nothing was sent.

**Tests.** `tests/one_callback_per_transfer/run.sh` 27/0 and `tests/emergency_callback_late_failure/run.sh` 26/0,
from main with #850's template fix; `tests/lib/live_check.sh`: PASS, 256 of 256 groups, 7,142 items (all on the
isolated local test database).
