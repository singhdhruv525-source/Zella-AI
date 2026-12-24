# A time was offered and then refused (24 Dec 2026)

- `tests/calls` failed for 20 industries in a row in the audit's full run and passed alone. It was not load: `zella_available_slots` rounded up by
  minutes and ignored seconds, so for one minute in thirty the first time offered was before the business's minimum notice, and booking refused
  it. Fixed in `sql/zella_slot_seconds.sql` (built, not applied).
- **Lesson:** a test that fails only now and then can be right. Look at when it failed before calling it flaky; the clock is an input.
- **Lesson:** a tolerance in a check hides the fault it allows: `tests/calls` accepted an offer up to a minute early.
- Still true by design: a caller who thinks for a while can pick a time that has meanwhile come inside the notice. Booking refuses it and the
  receptionist offers others.
- A read of `pg_policies` casts a table's name only with its own schema (`format('%I.%I', schemaname, tablename)`): the planner may cast before it filters.
