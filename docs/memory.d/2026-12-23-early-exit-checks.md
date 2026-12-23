# 23 Dec 2026: checks that could pass wrongly when a pipe ends early

- **The pattern:** under `pipefail`, a reader that stops at its first match (`grep -q`, `head`, `grep -m1`) can cut off the writer, and the whole pipe
  fails. `tests/lib/build_live.sh` lost `--until` this way. 25 more pipes into `grep -q`, and 7 other early readers, had it; all now use a here-string.
- **It can't come back unseen:** `tests/early_exit` reads every script and runs with the lint. The rule and the exceptions: `tests/README.md`.
- **Lesson:** a test that names a pending file fails once that file is applied; `tests/lib/pending_until_test.sh` now asks the deploy order.
