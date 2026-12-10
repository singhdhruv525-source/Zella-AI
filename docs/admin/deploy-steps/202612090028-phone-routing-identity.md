## Phone routing identity (CodeRabbit finding, PR #243; 4 Dec 2026)

Each step needs the owner's approval (`NN-4`).

1. Apply `sql/zella_phone_routing_identity.sql` at read committed. Verify:
   `select tgname from pg_trigger where tgname = 'zella_phone_routing_identity_guard';` returns one row.
2. Deploy `owner-provision-business` (its `number_assign` refuses the same edits first, in plain words). Before this
   step the deployed function still works; an edit the database refuses comes back as an error without the plain words.
3. Rollback if needed: deploy the previous `owner-provision-business`, then run
   `sql/rollback/zella_phone_routing_identity_rollback.sql` through `sql/rollback/run.sh`. Roll back
   `sql/zella_released_number_moves.sql` (#266) first: this rollback refuses (`ROLLBACK_DRIFT`) while any of its triggers
   or functions is installed.
