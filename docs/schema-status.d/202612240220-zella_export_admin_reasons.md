| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_export_admin_reasons.sql` | **Built, not applied.** 23 Dec 2026 (D-185, TEN-9): the business export's list of what is left out names `staff_invitation_admin_reasons` (why a Zella Voice admin invited someone; members can't read it). It was not exported before either; now the list says why, and the check that catches a new table works again. Exact rollback, in any order with other files that add a name. Tests `tests/export_admin_reasons/run.sh` | No; one line in `zella_export_left_out` |
