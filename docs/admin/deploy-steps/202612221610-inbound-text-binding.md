# An incoming text belongs to the business that owns the number it was sent to (audit F-07; 22 Dec 2026): deploy steps

Built, not applied: `sql/zella_inbound_text_binding.sql` (rollback `sql/rollback/zella_inbound_text_binding_rollback.sql`). It needs the owner's approval of that exact step
(NN-4). It switches nothing on and sends nothing.

**n8n needs no change.** The event gateway sends the same request; a kept event answers with an id, as a stored one does, so
the sender does not try again. When the gateway is next edited, its reply may also pass on `quarantined` and `reason`.

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file**, after `zella_quarantined_events`.
2. **Check after applying** (read only): `select has_function_privilege('service_role', 'public.zella_handle_inbound_sms_keyword(uuid,text,text)', 'execute')` (false).
3. **Rollback** (only if needed), with `sql/rollback/run.sh`: gives the server's key the handler back; opt outs and kept events stay.
