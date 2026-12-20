# Test fixtures brought up to date for the reminder files and the tenant isolation suite (20 Dec 2026)

The deploy session found these while testing D2 and D3 on a copy of production after group B. Only test files change.

## Shared industry fixtures

`tests/tenant_isolation/suite/fixture.sql`, which the envelope suites share, and `tests/tenant_isolation/proof_test.sql`
made their own test industries, which aren't launched by default. Since `zella_industry_launch_gate`, a business can't
be made in an industry that isn't launched (`INDUSTRY_NOT_LAUNCHED`).

**The fix:** both now mark their test industry launched, but only where the `launch_state` column exists, because some
runs use a copy from before the gate.

## `reminder_unknown`

- **Time of day:** since `zella_recipient_timezone` is live, the business's own time zone wins over the appointment's.
  The test businesses defaulted to New York, so the "due again" and replan cases depended on the hour the test ran. Each
  test business now uses its bookings' zone.
- **Own number:** a text needs the business's own active number and an approved texting registration
  (`zella_text_sender`, `no_own_number`). Business A now has both. The registration row is added only where the table
  exists.

## Still failing (not a fixture problem)

`reminder_unknown` still fails one check: "FAIL a replan scheduled a second 24 hour reminder beside an unknown one". On
the test copy, a replan (`zella_replace_reminders` or `zella_resync_reminders`) adds a 24-hour reminder row marked
`skipped` next to the one held as `unknown` (bookings S1 and N1). A skipped row never sends, but the test says no second
row should exist at all. The test is left as it is, and this goes to the deploy session to decide before D2 and D3.

## Checks

These ran on the isolated test database.

| Suite | Before the fix | After the fix |
|---|---|---|
| `envelope_reminders` | 2 failures, `INDUSTRY_NOT_LAUNCHED` | 20 passed, 0 failed |
| `envelope_followup_texts` | 2 failures, `INDUSTRY_NOT_LAUNCHED` | 21 passed, 0 failed |
| `tenant_isolation` | Stopped in setup, `INDUSTRY_NOT_LAUNCHED` | All 19 cases report: 5 pass, 14 known failures, as designed |
| `reminder_unknown` | Failed at "not due again" | Gets past that and the duplicate check; stops at the replan finding above |
