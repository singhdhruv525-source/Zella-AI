# A renewed Google profile sign-in is kept (#270 on top of #951, 23 Dec 2026)

- Built and tested locally only: nothing was applied, published or sent to Google. `sql/zella_google_profile_token_kept.sql` is its
  own file, after `sql/zella_google_profile_sign_in.sql` and before the Review Replies workflow.
- An earlier version left Review Replies out of the rule that a renewed sign-in is kept, because Google normally sends none.
  Now it follows it like calendars and mailboxes, and a token box with no answer is a failed attempt, never a refused sign-in.
- **Lesson:** keeping a renewed token isn't enough. Items of the same run still hold the old one, and a refusal that names only the
  sign-in would mark a working connection "connect again". A refusal has to name the token it is about.
