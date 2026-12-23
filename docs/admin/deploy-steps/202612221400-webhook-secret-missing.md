# Email webhook secrets: one alert when a signing secret is missing (audit R2; 22 Dec 2026): deploy steps

Built, not applied: `sql/zella_webhook_secret_missing.sql` (rollback
`sql/rollback/zella_webhook_secret_missing_rollback.sql`; order
`docs/admin/deploy-order.d/202612221400-zella_webhook_secret_missing.txt`). Each step needs the owner's approval of that
step (NN-4). It switches nothing on and sends nothing.

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file**. It replaces two functions
   (both archived first); no table or data changes.
2. **Check after applying** (read only):
   `select md5(pg_get_functiondef('public.zella_n8n_resend_auth(text,text,text,text,text,text)'::regprocedure))` is the
   second md5 in the file's guard.
3. **Before `email_live` goes on, in this order** (production, read only, 22 Dec 2026: `zella_resend_webhook_key` and
   `zella_resend_signing_secret` are saved; `zella_resend_inbound_signing_secret` is missing):
   1. In Resend, create the inbound webhook (`email.received`) to n8n's `/webhook/zella/inbound-email?key=...`. Each
      Resend webhook has its own signing secret.
   2. The owner saves it in Supabase, Vault, under the name `zella_resend_inbound_signing_secret`. Never in chat.
   3. Send a Resend test event to each webhook and see it accepted (200). A refusal is 401 and, for a missing secret, one
      alert under Platform health.
   4. Only then turn `email_live` on.
   Secrets first means no event is lost. If one is ever missing, Resend tries a refused event again for about a day, so
   saving the secret within that time brings the events in. Resend turns off a webhook that keeps failing and emails the
   team: if that happened, turn it on again in Resend and replay the missed events.
4. **Rollback** (only if needed): brings both functions back exactly; missing secrets are still refused, without the alert.
