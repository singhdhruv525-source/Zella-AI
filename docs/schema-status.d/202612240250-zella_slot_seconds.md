| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_slot_seconds.sql` | **Built, not applied.** 24 Dec 2026 (NN-8): `zella_available_slots` rounds the start up with its seconds. Before, in the first minute of every half hour, the first time offered was up to a minute before the minimum notice (or already past) and booking refused it. Exact rollback. Tests `tests/slot_seconds/run.sh` | No; one function replaced (archived) |
