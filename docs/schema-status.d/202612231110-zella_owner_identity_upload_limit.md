| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_owner_identity_upload_limit.sql` | **Built, not applied.** 23 Dec 2026 (`SEC-12`; audit R1-4). New `zella_owner_identity_upload_start`: every check of `zella_owner_identity_upload_check`, then at most 10 upload links a day (UTC) for each owner and business, else `UPLOAD_LIMIT`. Confirming a file isn't counted. Apply before deploying `owner-onboarding`. Exact rollback. Tests `tests/identity_upload_limit/run.sh` | No |
