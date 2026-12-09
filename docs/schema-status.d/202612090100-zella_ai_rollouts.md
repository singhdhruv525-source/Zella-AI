| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_ai_rollouts.sql` | Platform AI change rollout as states (AA4, AP11): `ai_change_rollouts`; propose, approve (owner or partner, passing evaluation), reject, pilot (live, non-regulated), widen (5%, 48 hours), report (regression holds, also while awaiting the owner), tick (to the owner again), cancel, list; job hourly, created off. Applies nothing | One table, nine functions, one job; **built, not applied**; rollback keeps every row, refuses while a rollout is open; tests `tests/aiphone_ai_rollouts/run.sh` (43 checks) |
