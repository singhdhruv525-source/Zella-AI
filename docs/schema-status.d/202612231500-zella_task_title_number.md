| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_task_title_number.sql` | **Built, not applied.** 23 Dec 2026: as a task is written, a phone number in its title moves to its details, because a title is copied into the overdue emails, texts and push notices. No existing row changes; the pages clean older titles as they show them. Exact rollback. Tests `tests/task_title_number/run.sh`: 16 passed on PostgreSQL 16 and 17. | One trigger on `crm_tasks`; no column or data |
