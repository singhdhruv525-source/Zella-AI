# Deploy steps: the CRM tab on an industry's page (`sql/zella_industry_crm_dashboard.sql`, D-366)

Each step needs the owner's approval for that step (NN-4). Nothing here sends anything or changes a business's own settings.

1. **Check first (read only):** `select md5(pg_get_functiondef('public.zella_workspace_navigation(uuid)'::regprocedure))` is
   `bd91ba9c832b5ac91080d8d63010149e` (it was on 23 Dec 2026). Note `select count(*) from public.crm_record_types`.
2. **Apply** `sql/zella_industry_crm_dashboard.sql` at read committed. It adds one column to a table of 28 rows and waits at most
   3 seconds for a lock.
3. **Check after (read only):** `select crm_dashboard, count(*) from public.industry_configurations group by 1` gives crm 4, ecommerce 1,
   hospital 3, hotel 2, logistics 8, pos 1, projects 4, real-estate 2, school 3 (28 industries); the count of `crm_record_types` is as before;
   `select config #>> '{types,2,plural}' from public.industry_crm_presets where key = 'beauty_salon'` is Color cards.
4. **Deploy** `owner-provision-business` (actions `industry_crm_get`, `industry_dashboard_set`, `industry_part_set`; the industries list
   names the dashboard; a copied industry takes its dashboard and parts). Before step 2 it works too: the tab says it isn't installed yet.
5. **Ship the web app.** Before step 4 the tab says its settings couldn't be read, with Try again; every other tab works.

**Rollback:** `sql/rollback/zella_industry_crm_dashboard_rollback.sql` is exact for the functions, the column and the labels. A starting
record set an admin saved since keeps that save, and a part switched since keeps its setting; every dashboard chosen is in Audit logs.

**Existing businesses** keep the names their own records have (one business had "Colour cards" on 23 Dec 2026). They can rename them in
Customize records.
