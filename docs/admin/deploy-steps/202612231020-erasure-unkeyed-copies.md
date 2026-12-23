# Customer erasure, follow-up 3: copies with no customer key

`sql/zella_erase_customer_unkeyed_copies.sql` (#696, D-139, D-232), with the owner's approval (NN-4), at read committed, right after
follow-up 2 (`zella_erase_customer_export_copies.sql`). Database only.

- Rows with no customer key that carry one of the customer's ids are redacted: staff alerts and the staff texts copied from them,
  notifications, event payloads and their workflow runs, Meta events by the customer's sender id, usage problems by call, and audit values.
  Who did what and when stays.
- Alerts and events not yet sent or processed are stopped, except a staff text the texting worker had already taken. A workflow run still
  going is ended, so its late finish writes nothing back.
- Left, never guessed at: rows that carry only a number, an email or words (an event with only the caller's number), Meta lead events (no
  sender id), public reviews, and the platform's own alerts and emails.
- Check: the md5 of `pg_get_functiondef` is `20a118e65431ef3fc750ccf5ffe7052f` for `zella_erase_customer_records` and
  `5bf727ffb572621d3dcbab4b80dea26f` for `zella_erase_redact_json`.

Rollback: `sql/rollback/zella_erase_customer_unkeyed_copies_rollback.sql` (exact), before follow-up 2's.
