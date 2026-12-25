# Customer erasure, follow-up 3: copies with no customer key

`sql/zella_erase_customer_unkeyed_copies.sql` (#696, D-139, D-232), with the owner's approval (NN-4), at read committed, right after
follow-up 2 (`zella_erase_customer_export_copies.sql`). Database only.

- Rows with no customer key that carry one of the customer's ids are redacted: staff alerts and the staff texts copied from them,
  notifications, event payloads and their workflow runs, Meta events by the customer's sender id, usage problems by call, and audit values.
  Who did what and when stays.
- Alerts and events not yet sent or processed are stopped, except a staff text the texting worker had already taken. A workflow run still
  going is ended, so its late finish writes nothing back.
- A workflow run's steps and provider references are redacted (the references keep their keys, so which provider was called stays
  known), and the step it stopped at is cleared.
- No event of the erased customer is ever run again. An event that failed is rejected too, and marked `customer_erased`; its failed runs
  are cancelled; its dead letters lose their reason and the open ones are dismissed. Each way back (the two admin retries and the
  business's dead letter retry) refuses it, and the new trigger `zella_erased_event_final` on `automation_events` keeps its status.
- The person's own name used as a JSON key goes too (first, last, company, Meta name; any case, accents or spacing). A name that is also a
  word of our own table or column names (Price) goes unless the key starts with a small letter, as our own keys do.
- Left, never guessed at: rows that carry only a number, an email or words (an event with only the caller's number), Meta lead events (no
  sender id), public reviews, and the platform's own alerts and emails.
- Check: the md5 of `pg_get_functiondef` is `c163796f071d51cfebe9b034f095f7ed` for `zella_erase_customer_records` and
  `7a7e7efc28dda49c2f20de1bf10bbf70` for `zella_erase_redact_json(jsonb, text[], text[])`, `2d0876fe91b0ee190ee0c9529fa74105` for
  `zella_erase_redact_json(jsonb, boolean, boolean, text[], text[])`, `c990eefc633d811fa435c2b36749bf33` for `zella_erase_name_words(text)` and
  `0f8262f27cba5629a1f96d84f8cce922` for `zella_erase_key_is_name(text, text[], text[])`, and `bc2863bd3b701c8e495c0a1b21342cae` for
  `zella_erased_event_final()`. The trigger is there: `select count(*) from pg_trigger where tgname = 'zella_erased_event_final';` gives 1.

Rollback: `sql/rollback/zella_erase_customer_unkeyed_copies_rollback.sql` (exact), before follow-up 2's. It drops the trigger too; events
the erasure ended in between stay rejected, with their runs cancelled and their dead letters dismissed.
