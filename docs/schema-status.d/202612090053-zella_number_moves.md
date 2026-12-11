| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_number_moves.sql` | Number moves (AA14): `number_moves`; prepare (telephony.manage, consent), decide (owner or partner, not the preparer, 24 hour hold), complete (after the hold, number paused at the new business), cancel (no actor: refused), list (with `can_cancel`) | One table, five functions; **built, not applied**; rollback keeps every row, refuses while a move is open; tests `tests/aiphone_number_moves/run.sh` (42 checks) |
