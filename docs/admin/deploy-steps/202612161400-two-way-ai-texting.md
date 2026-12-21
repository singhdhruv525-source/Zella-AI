## Two way AI texting (D-313, D-314)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.
Nothing is texted by any step here: AI texting stays off until the owner turns `ai_texting_live` on with a second person.

1. Prerequisite: pull request #758 (branch `claude/pricing-v12-owner-limits`, open) merged and applied first. It brings
   price list v12 (`sql/zella_pricing_v12.sql`, D-313), which is in that pull request only, not in this one or on main
   until #758 merges; without it the `ai_texting` add-on doesn't exist and the check below gives 0: stop there.
   Read only: `select count(*) from public.pricing_addon_plans p join public.pricing_catalog_versions v on v.version = p.catalog_version and v.is_current where p.addon_code = 'ai_texting';` gives 4.
2. Prerequisite (read only, 21 Dec 2026): `zella_payment_stop_automations` is applied (in `sql/MANIFEST`), so
   `select md5(pg_get_functiondef('public.zella_message_only(uuid)'::regprocedure));` gives
   `273deb7f67247660b9fc309cf9191673`. The file's guard expects that version; any other stops it with `VERSION_MISMATCH`.
   With it, a business stopped for a failed payment counts as message only, so the AI never replies to it.
3. Apply `sql/zella_ai_texting.sql` at read committed. Verify: `select value from public.platform_settings where key = 'ai_texting_live';`
   gives `false`; `select tgenabled from pg_trigger where tgname = 'zella_kick_ai_text_replies';` gives `D`;
   `select active from cron.job where jobname = 'zella_ai_text_replies';` gives `false`. Record it in `sql/MANIFEST`,
   remove `docs/admin/deploy-order.d/202612151900-zella_ai_texting.txt`, refresh the fingerprint.
4. Deploy `owner-provision-business` (its own approval): the Automations step's load and save of the business's switch.
5. Import `n8n/workflows/zella-ai-text-replies.json` into n8n, inactive. Add the Anthropic key to both AI boxes
   (header `x-api-key`) and the usual "Zella gateway secret" and "Zella Supabase service role" credentials.
6. Going live, later, each its own approval: activate the workflow; `alter table public.ai_text_replies enable trigger
   zella_kick_ai_text_replies;`; the safety net job active; `ai_texting_live` on (two people); a business's own switch on.
   Test with one number you own first, with `sms_live` on only when texting itself is live.
7. Rollback if needed: deactivate the workflow, redeploy the previous `owner-provision-business`, then run
   `sql/rollback/zella_ai_texting_rollback.sql` (read committed): AI replies off, the AI's parts removed, every text,
   conversation, lead and work record kept. It refuses (`ROLLBACK_DRIFT`) if a function changed since.
