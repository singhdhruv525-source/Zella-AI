# The Integrations tab's own functions (25 Dec 2026, D-387)

One file, with the owner's approval of its own (NN-4), before the web app that shows the new Integrations tab. It follows no other pending file:
everything it reads and calls is in production already.

What it adds: four functions. No table, column, policy, index or existing function is changed.

- `zella_integrations_overview`: leads in 30 days by the service they came through, the last sync, the newest 10 activity lines and the other CRM the
  business named. It only reads.
- `zella_other_crm_save`: saves that CRM's name in the business's own settings (`businesses.setup_data`, `other_crm`), with an audit record.
- `zella_integration_request`: sends a note as a support ticket, the way a business sends any request from Settings, marked as an integration request.
- `zella_admin_integration_asks`: for the Zella Voice team, the CRMs businesses named and their open requests. It only reads.
  The CRM counts need `businesses.view`; the requests are sent only with `support.manage` as well.

The first three are for the business's owner or Admin only; the fourth for a Zella Voice admin who may see businesses.

1. Apply `sql/zella_integrations_page.sql` at read committed. `VERSION_MISMATCH` changes nothing: a function it relies on is not the version it was
   written against, or a column it reads is not there, so stop and say so.
2. Check (reads): `select proname, provolatile from pg_proc where proname in ('zella_integrations_overview', 'zella_other_crm_save', 'zella_integration_request', 'zella_admin_integration_asks') order by 1`
   gives four rows: `zella_admin_integration_asks` and `zella_integrations_overview` are `s` (they read only), the other two `v`; and
   `select has_function_privilege('anon', 'public.zella_integrations_overview(uuid)', 'execute'), has_function_privilege('service_role', 'public.zella_other_crm_save(uuid,text)', 'execute')`
   gives `f` and `f`.
3. It changes nobody's access to anything that exists, moves no money and sends nothing: a request makes a support ticket, which sends no email, text
   or alert (as a feature request from Settings today). Until the web app with the new tab is deployed, nothing calls these functions.
4. Deploy the edge function `owner-provision-business` (its own step with its own approval), before the web app: its `business_detail` reads and
   returns a support ticket's subject only for an admin with `support.manage`, and says so with `ticketSubjectsShown` (CodeAnt on #1021: the subject
   of an integration request holds the start of its note, and the page showed subjects with `businesses.view` alone). It does not depend on the SQL
   file and may go first. Check after: as an admin without Support access, one business's Support tab names tickets by category and says "You need
   Support access to see what a ticket says."; as one with it, subjects show as before.
5. Then deploy the web app that shows the tab and Operations, Integrations: its own step with its own approval. An older web app with the new
   function shows "No subject" for an admin without Support access, which is safe; the new web app with the older function shows subjects as before.
6. Record it: the row to `docs/SCHEMA_STATUS.md`, the name to `sql/MANIFEST`, the order file deleted, production's fingerprint captured again, and
   the two lines of `tests/permission_matrix/writes.txt` that end "after zella_integrations_page" start to count.

Rollback: the web app first (the tab asks for these functions), then the edge function to its earlier version only if it must go back (that shows
subjects again to admins without Support access), then `sql/rollback/zella_integrations_page_rollback.sql` (exact, safe to run twice).
It removes the four functions and nothing else. No data is touched: a CRM a business named stays in its settings and the requests it sent stay
support tickets.
