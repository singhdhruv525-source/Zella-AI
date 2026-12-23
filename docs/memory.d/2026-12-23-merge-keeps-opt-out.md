# 23 Dec 2026: #728 brought up to today's production

- Still needed: production's merge, contact check, unsubscribe and callback claim are the versions of 9 Dec, so a merge can still undo an
  opt-out. Built, not applied.
- It now takes today's inbound email and erase functions, and the versions that `sql/zella_quarantined_events.sql` and #950's
  `sql/zella_sms_stop_words.sql` make. Both go before it.
- Its suites run twice: on the state they were written for, and on production now (`ZBASE`).
- **Lesson:** an edit that anchors on a line another file rewrites breaks when that file lands; anchor on the statement after it.
