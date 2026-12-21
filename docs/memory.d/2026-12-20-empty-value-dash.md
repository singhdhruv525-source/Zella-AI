# 20 Dec 2026: empty values show a small dash (D-317)

- **Decision (owner):** an empty or not set value on an admin page shows one en dash, "–", instead of words such as
  "Not set", "None" or "Not available". A value that failed to load still says so in words with Try again (UX-1).
  Sentences, labels and messages still use no dashes (BRD-6 now names this one exception).
- **Built on `claude/empty-value-dash`:** `EMPTY` and `orDash` in `web/src/lib/format.js`; `EmptyValue` in
  `web/src/admin/adminOps.jsx` (and so `when`, `ago`, `num`, `duration`, `Facts`) draws the dash with a visually
  hidden spoken name; a stat card treats the dash (text or the `EmptyValue` element) like "Not available" (small
  note size); `SettingsKit.jsx` `Facts` keeps "None", since the settings kit is shared with the business app; `check-dashes.mjs` allows a lone dash only as a whole string or JSX text on its own.
- **Not changed on purpose:** the string helpers used in sentences (`whenText`, `numText`, `durationText`, `pct`,
  `SettingsKit` `when` and `money`) keep their words, so a dash never lands inside a sentence.
- **Swept (20 Dec 2026, `claude/empty-value-sweep`):** every admin page now uses `EmptyValue` for a missing value; `web/tests/adminEmptyValue.test.mjs` guards it. The business app and CRM keep their words.
- **Was still to move:** many pages write their own empty words in cells; they move to `EmptyValue` or `orDash` in their
  own changes (several pages are being restyled in open kit pull requests).
