# 23 Dec 2026: a Google lead over the limit is sent again, not lost

- Google sends a lead again only after a 5XX answer; any 4XX is final ("Lead handling" in its webhook docs). `google-lead` answered a
  lead over the limit (120 a minute for one business) with 429, so that lead was gone. It answers 503 now.
- The database never marks a refused lead as seen, so the next try is stored (tests/security/google_leads_test.sql).
- **Lesson:** check which of its own answers a provider retries before choosing a status; "too many" is not always 429.
- Goes live with a deploy of `google-lead` (the owner's approval). No SQL.
