# 23 Dec 2026: an unsubscribe link works for a year (D-362)

- Built, not applied: `sql/zella_unsubscribe_link_expiry.sql` and the page's words for a link that is too old.
- Counted from the EMAIL, not from when the link was made: a link is reused for 30 days, so it is accepted a year and 38 days.
- Only the link's hash is kept, in its table and in the rate limits' keys (those used to hold the link itself). A link is still in the
  stored text of the email that carried it, which has its own retention.
- **Lesson:** a value used as a rate limit key is stored too. Use its hash.
