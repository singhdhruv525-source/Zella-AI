# 23 Dec 2026: #728 brought up to today's production

- Still needed: production's merge, contact check, unsubscribe and callback claim are the versions of 9 Dec, so a merge can still undo an
  opt-out. Built, not applied.
- It now takes today's inbound email and erase functions, and the versions that `sql/zella_quarantined_events.sql` and #950's
  `sql/zella_sms_stop_words.sql` make. Both go before it.
- Its suites run twice: on the state they were written for, and on production now (`ZBASE`).
- **Lesson:** an edit that anchors on a line another file rewrites breaks when that file lands; anchor on the statement after it.
- Its suite failed at random, one different check each time. `tests/lib/build_live.sh --until <applied file>` looked the name up with
  `printf | grep -q` under `pipefail`; on a busy server grep left early about 3 times in 100, the name read as "not applied yet", and
  the copy was built as production now, without a word. Fixed with a here-string, as #953 does. Any suite that builds a past state
  could fail, or pass, on the wrong state before this. `tests/lib/build_live_until_test.sh` makes the old line fail every time.
- Lesson: an empty error text isn't proof that a file applied. A lost connection gives the same. Check psql's own result.
- `sql/zella_sms_stop_words.sql`, applied on 23 Dec 2026, brought a new latest-consent lookup (`zella_update_outbound_sms`) without the
  D-247 rule. It could only have recorded an extra opt-out. The tie file now covers it; the suite's check on production now found it.
