| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_location_time_zone.sql` | REQ-LOC-07: `zella_appointment_time_zone(appointment)` = the location's time zone if set, else the business's (server only); to be called by PR #168's reminder planner at merge | One function; **built, not applied**; rollback `sql/rollback/zella_location_time_zone_rollback.sql`; tests `tests/location_time_zone/run.sh` (12 checks) |
