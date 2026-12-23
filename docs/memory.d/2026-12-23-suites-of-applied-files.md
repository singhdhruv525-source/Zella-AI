# 23 Dec 2026: a suite must survive its own file being applied

- Once a file is in `sql/MANIFEST`, a suite that builds production now and applies the file again tests nothing, or fails.
  Nine suites of the files applied on 22 and 23 Dec now run twice through `tests/lib/own_state.sh`: just before the file
  (the fault, apply, rollback), then production now with nothing applied. A new suite should start that way.
- All 18 rollbacks were tried on a copy of production now. Sixteen run, and applying the file again gives production back exactly. Two
  refuse on purpose until the later files that use them are rolled back: `zella_quarantined_events`, `zella_tenant_writer_links`.
- A test that seeds a random id for another table's row breaks when that link gets a key: seed a real row.
- A fake provider answer must have the provider's real shape. Three plan change suites answered a schedule without its phases, which
  `zella_stripe_schedule_phases` now refuses on purpose; `opc_sched` (`tests/owner_plan_change/lib.sh`) gives the sandbox's answer.
