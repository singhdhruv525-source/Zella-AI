## Each business's own AI model (owner, 14 Dec 2026, D-295)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_business_ai_model.sql` lets a Zella Voice owner choose a business's AI model from its page in the admin
dashboard. Nothing is chosen by the file: every business keeps the platform model. No edge function deploy is needed;
the web app's AI model card ships with the next web deploy and says "isn't available yet" until this file is applied.
Until an evaluation runner records passing results (`ai_model_eval_runs`), no model can be chosen.

1. Before (read only): `select md5(pg_get_functiondef('public.zella_assistant_config(uuid)'::regprocedure));` gives
   `36ba71051bc6382c08e782d0a9754e20` (production) or `7de86d2928777381c5bc9f4758229541` (after
   `zella_recording_per_plan`). The file archives the definition itself (`zella_function_archive`).
2. Apply at read committed. Verify: the same query gives `c7a61f718834af4aa822f26e294d1f14` or
   `d716cdc50fb488f69ac11f4080bbd3c6` respectively; `select count(*) from public.business_ai_models;` is `0`. Then
   record it in `sql/MANIFEST`, remove `docs/admin/deploy-order.d/202612141500-zella_business_ai_model.txt`, refresh
   `sql/live/production.fingerprint` read only.
3. Rollback if needed: set every business back to the platform default from its page first, then
   `sql/rollback/zella_business_ai_model_rollback.sql` restores `zella_assistant_config` exactly and removes the table
   and functions. It refuses while a business has its own model, or if the function changed since.
