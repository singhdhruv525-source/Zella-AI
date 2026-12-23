# The sms_stop_line "pre-existing list" failure was the base, not the rollback (20 Dec 2026)

- **The report:** the deploy session ran `tests/sms_stop_line/run.sh` at 87394446e and got 58 passed, 1 failed:
  "pre-existing list and row: rollback [ROLLBACK_DRIFT] rows [235] (was 235)". Here, on the same commit, the suite
  passed 59 of 59 twice.
- **What the numbers show:** "was 235" is the list's row count before the case's own setup. The case builds the state
  before this file (`build_live.sh --until zella_message_caller_match`), where there is no list, and makes a one-row
  list itself. 235 rows is today's production: this file and `zella_payment_stop_writes` applied. On that base the
  setup failed without a word, the file's second run changed nothing, and the rollback refused. Running the old case on
  a full build reproduces the line exactly. Why the deploy session's `--until` build gave a full one is not known; the
  test now says so instead of reporting a rollback problem.
- **Not caused by `zella_payment_stop_writes`:** on today's production the rollback reports this file's list row as it
  made it (`applied:payment_stop_row`). It refuses because of later files: other versions of `zella_prepare_sms` and
  `zella_log_outbound_sms`, and the `zella_mfa_required` policy that `zella_mfa_policy_gap` put on the day table. That
  refusal is the guard working; it changes nothing. No migration changed, and none is needed.
- **The test now:** the case checks its base first and reports a base that already has the list ("nothing tested").
  Its setup fails loudly. A new case checks the rollback on today's production: it refuses, changes nothing, and
  keeps the list's 235 rows. 60 of 60 pass (local, isolated test database).
