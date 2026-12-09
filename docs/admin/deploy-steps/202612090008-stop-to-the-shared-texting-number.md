## STOP to the shared texting number (owner decision D-178, 5 Dec 2026)

One migration and one workflow change, each its own approval (`NN-4`), in this order:

1. `sql/zella_shared_number_stop.sql`. Before: `select to_regprocedure('public.zella_route_inbound_sms_event(uuid)')`
   is null (nothing to check against customer data; it adds functions and an empty table). After: the same query
   returns the function, and the five md5s match the file's guard.
2. The n8n Event Router (`n8n/workflows/zella-event-router.json`, built from `n8n/src/router-route.js`): inbound texts
   go to `zella_route_inbound_sms_event` with the event id only. Deploy only after step 1, or every inbound text
   dead-letters.

`sql/zella_texting_inbound.sql` calls the rule, so in the texting sender order below it needs step 1 first
(`VERSION_MISMATCH` otherwise). Rollback, newest first: the router back to its previous version, then
`sql/rollback/zella_texting_inbound_rollback.sql` if applied, then `sql/rollback/zella_shared_number_stop_rollback.sql`
(refuses with `IN_USE` while another function calls the rule). Opt-outs it recorded stay recorded (`NN-8`).
