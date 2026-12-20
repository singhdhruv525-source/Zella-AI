# Two group C suites brought up to date, and one deploy order note (20 Dec 2026)

The deploy session found these while applying group C (recordings).

## Retention suite

- **Problem:** `tests/retention_30_days/run.sh` took the first industry for its businesses. Since `zella_industry_launch_gate`, that industry can be one that isn't launched, so setup failed with `INDUSTRY_NOT_LAUNCHED`.
- **Fix:** the suite now takes the first launched industry.

## Recording suite

`tests/recording_per_plan/run.sh` had two problems.

- **Dental business:** dental stays not launched (L6), so making a dental business failed with `INDUSTRY_NOT_LAUNCHED`. The suite turns the gate off for that one insert only. The business stands for one made before the gate, which keeps working (DB-5). The test checks that dental's recording default is off.
- **French extra language:** plans name only English and Spanish (owner decision E2). Since `zella_plan_limits_closed`, the receptionist speaks only the languages its plan names. So a business that chose French as an extra language gets an English receptionist, says the English recording wording, and records. The test expected "off" for that business, which was written before the rule. It now expects "on". A French-first business still doesn't record.

## Answered calls suite

`tests/call_answered/test.sql` (group B prep) had two problems.

- **Launched industries:** it put its businesses in the first three industries, and one of them can be not launched. It now uses the first three launched industries.
- **The business's own clock:** it expected the "missed calls are up" alert at any hour. Since `zella_business_clock`, `zella_check_kpis` acts for a business only at 08:00 on that business's own clock. So the test passed only at 08:xx UTC. For this one check, business B now gets a fixed-offset zone where it is 08:00 when the test runs, and its missed calls fall at noon on B's own yesterday. Afterwards B goes back to UTC.

## Deploy order

`zella_vapi_recording_30_days` reads `calls_view` as `zella_call_answered_readers` leaves it. Before that file it refuses with `VERSION_MISMATCH`. Its deploy order note now says it comes after `zella_call_answered_readers`.

## Checks

These ran on the isolated test database.

| Suite | Before the fix | After the fix |
|---|---|---|
| `retention_30_days` | Failed in setup | ALL PASSED |
| `recording_per_plan` | 15 failures | ALL PASSED |
| `call_answered` at 09:30 UTC | Failed in setup; with only the industry fix, "the missed calls alert did not fire" | ALL PASSED |
| `deploy_order` (local) | | 9 pass |
