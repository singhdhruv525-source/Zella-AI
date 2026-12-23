| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_template_scope.sql` | **Built, not applied.** Audit R4-2 (23 Dec 2026; TEN-3): a message template can't name both a business and an industry. Refuses, changing nothing, if such a row exists. Exact rollback. Tests `tests/template_scope/run.sh`: 12 passed, 0 failed (isolated server, 23 Dec 2026) | One check on `message_templates` (`message_templates_one_scope`) |
