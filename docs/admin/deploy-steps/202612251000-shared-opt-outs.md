# Opt outs on duplicate records (24 Dec 2026, D-384)

Before `sms_live`, `email_live` or `calls_live` is switched on. With the owner's approval (NN-4). Database only; it sends nothing and changes no row.

1. After `sql/zella_message_suggestions.sql`: apply `sql/zella_shared_opt_outs.sql` at read committed. It builds two small indexes on customers, so saving a customer waits a
   moment. `VERSION_MISMATCH` changes nothing.
2. Check (reads): `select md5(pg_get_functiondef('public.zella_can_contact(uuid,uuid,text,text)'::regprocedure))` is `e36f0d64222e2b6829feb9842bdc3865`, and
   `select has_function_privilege('authenticated', 'public.zella_shared_opt_out(uuid,uuid,text,text,text,text)', 'execute')` is false.
3. Record it: the row to `docs/SCHEMA_STATUS.md`, the name to `sql/MANIFEST`, the order file deleted, production's fingerprint captured again.

Rollback: `sql/rollback/zella_shared_opt_outs_rollback.sql` (exact, safe to run twice). After it a duplicate record can be contacted again, so only for a fault in this file.
