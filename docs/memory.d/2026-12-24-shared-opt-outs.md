# 24 Dec 2026: sending honors an opt out on a duplicate record (D-384)

- `zella_can_contact` read the switches of the one record it was asked about. A person in the CRM twice could turn off texts on one record and still get them through
  the other. A STOP by text was never affected: it is kept with the number.
- Fixed in `zella_can_contact` and `zella_send_refused` (`sql/zella_shared_opt_outs.sql`, built, not applied). Texting and calling are not live, so nobody was reached this way.
- The review of #1012 added the number a callback really goes to; checking the consent record beside the switches was missed at first, as the test of "one rule" tried switches only.
- **Lesson:** found while fixing the same gap in the buttons (review of #1006). When a rule is corrected in one place, look for every other place that answers the same question.
- Proved locally on isolated copies only; nothing was sent.
