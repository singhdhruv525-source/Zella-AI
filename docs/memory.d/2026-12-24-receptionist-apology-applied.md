# 24 Dec 2026: a receptionist problem is shown to members as a plain apology (owner approved, #291, D-107)

`zella_receptionist_problem_privacy` went into production, migration log 20261224072839, rehearsed on main `1c47bc67d`.

**Web first:** the web app is not hosted. It runs from the owner's codespace, and main already has the new Receptionist page, which never asks for `sync_error`. An older checkout's Receptionist page would fail to load until it is updated to main.

**Rehearsed first:**
- On the isolated copy of production: applied twice with the same result; its pins held (2964a23d, `sync_error` not readable by authenticated); the rollback was exact; every later pending file still applies.
- `tests/security_fixes/receptionist_problem_privacy.sh`: 75 passed, 0 failed, run from `ec34d4c4a`, the commit before the #681 fallback record. The file and the test are identical there.
- On today's main the same test stops at its fixtures: it makes a live business with no fallback number, which `zella_fallback_number_required` (applied 23 Dec 2026) now refuses with `FALLBACK_NUMBER_REQUIRED`. The fixture needs a valid fallback number. Reported to the PR session. Other suites that make a live business may need the same.

**Read only before:**
- Public functions 2337 `9f799797`.
- `zella_assistant_delivery_status` at `ce9f2dd6`.
- `agent_config_versions`: only the owner's table wide SELECT for authenticated, and no other grants.

**Read only after:**
- Public functions 2337 `d8cb8f84`; `zella_assistant_delivery_status` at `2964a23d`.
- authenticated can't read `sync_error`.
- Fingerprint 256 groups and 8,711 items (`f0e4eb8b`), equal to the isolated build. `tests/lib/live_check.sh` passes.

No switch changed, and no edge function changed.
