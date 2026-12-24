# Five gaps the tests found (23 Dec 2026)

- Repairing the red suites left five that were red for a reason. Built on `claude/test-found-gaps`, not applied: an opt-out rule the last check
  before a provider read its own way, two links without their business's key, an export and a payment stop list each missing a table, and a
  go live checklist that didn't know the fallback number. `sql/zella_voice_model_list.sql` (pending) was brought up to today's `zella_assistant_config`.
- **Lesson:** a file that adds a table or a link must pass the suites that list every table and link (`tenant_isolation_fixes`,
  `payment_stop_writes`, `tenant_isolation`), not only its own.
- **Lesson:** a lookup of the latest consent is never written again: `zella_consent_latest` is the one rule.
- `ZLIVE_PENDING` (`tests/lib/build_live.sh`): a suite whose gap has a fix waiting tests production now with that file, and says so. Set it empty to
  see production as it is; once the file is in `sql/MANIFEST` it does nothing.
  Its last line then reads `production now + pending <files>`, and `tests/run_all.sh` counts it as `green*`, apart from green.
