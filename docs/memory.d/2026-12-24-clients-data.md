# The Clients page's data (24 Dec 2026)

- The owner approved the Clients page (24 Dec 2026). `sql/zella_clients.sql` and `sql/zella_client_files.sql` are built, not applied. Local tests only, made-up data.
- Bookings never mark a lead won, so a lead who came would stay a lead for ever. For this page a person who has visited is a client; their stage isn't changed.
- `zella_add_lead_note` writes into the one text field `customers.notes` ("good to know"), where a note can't have an author or be removed alone: the team's notes are their own table.
- An erasure reaches the new notes and files through a trigger on its own audit row, so `zella_erase_customer` stays as it is and other waiting changes to it don't clash.
- Lesson: `greatest(null, 0)` is 0 in Postgres, so an unanswered lead would have counted as answered at once.
- Lesson: `grant` after a `revoke` that leaves one role out changes the order of the rights on a second run, so "applies again, changing nothing" fails: revoke from every role first.
