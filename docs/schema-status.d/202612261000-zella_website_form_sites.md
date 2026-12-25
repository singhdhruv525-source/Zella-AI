| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_website_form_sites.sql` | **Built, not applied.** 24 Dec 2026 (`NN-6`, audit of #1013): `zella_create_website_form` and `zella_website_form_save` clean the list of websites and refuse an empty or wrong one (`BAD_ORIGIN`); only a form that is off may have none. A form with no website took submissions from any. Goes after the web app of #1013. Exact rollback. Tests `tests/website_form_sites/run.sh`: 35 passed on PostgreSQL 16 and 17. | No; two changed functions |
