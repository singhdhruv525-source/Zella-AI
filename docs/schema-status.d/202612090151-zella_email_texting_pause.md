| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_email_texting_pause.sql` | M11 on each texting pause (AA33), to the owners, fixed plain words, never the staff note | One trigger, one function; needs `sql/zella_texting_pause.sql`; **built, not applied**; rollback `sql/rollback/zella_email_texting_pause_rollback.sql`; tests `tests/waiting_emails/run.sh` |
