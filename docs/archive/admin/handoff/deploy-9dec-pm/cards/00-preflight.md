# Card 0 (9 Dec pm): read-only production preflight

Read only: every statement is one SELECT, through Supabase `execute_sql`, on catalogs, on counts, or (F) on the
`*_live` switch rows of `platform_settings`. No DDL, no DML, no live switch, never a customer row's contents or a secret
(PRV-7). Approval covers exactly these reads. Time: about
10 minutes. Risk to live calls: none. If any value differs: stop, record it, report; nothing later runs.

## A. Version
- `select current_setting('server_version_num');` expected 170006 (Postgres 17.6, as on 8 Dec).

## B. Migration log: nothing applied after the 9 Dec morning step
- `select version, name from supabase_migrations.schema_migrations order by version desc limit 3;`
  expected newest first: `20261209051404 zella_industry_identity`, `20261208192357 zella_merge_ledger`,
  `20261208192223 zella_checkout_never_sent`. Anything newer: stop and tell the planner (the plan assumed this state).

## C. Structure fingerprint
- `sql/live/fingerprint.sql` wrapped as one SELECT:
  `select count(*) as groups, sum(items) as items, md5(string_agg(grp || ' ' || left(hash, 8), ',' order by grp)) as agg from (<fingerprint.sql's query>) f;`
  expected `256`, `5071`, `3e610c3c03baeb94a15594ebc2cea69b` (from #750's `sql/live/production.fingerprint`, the 9 Dec
  capture after zella_industry_identity; the isolated build of baseline plus #750's MANIFEST gives the same 256 groups).
  Main's own fingerprint and MANIFEST are older (#729, #745, #750 are not merged): use #750's.

## D. Default privileges (config only; explains the 8 Dec grant difference)
- `select defaclrole::regrole, defaclnamespace::regnamespace, defaclobjtype, defaclacl from pg_default_acl order by 1,2,3;`
  Record it. The rehearsal assumed Supabase's usual default (postgres in public grants all on new tables, functions
  and sequences to anon, authenticated and service_role). Every READY file revokes what it must by name; with that
  default the isolated run gave exactly the intended grants (planner's rehearsal, 9 Dec pm). If production shows something else,
  tell the planner before card A3 (the only one that drops and re-creates a function).

## E. Each READY card's expected production values (md5 of pg_get_functiondef, grants)
- `select p.oid::regprocedure::text, md5(pg_get_functiondef(p.oid)), p.proacl from pg_proc p where p.oid::regprocedure::text = any (array['zella_sms_destination(text)','zella_dispatch_destination_ok(uuid,uuid,text,text)','zella_dispatch_destination_guard()','zella_security_log(uuid,integer,timestamp with time zone)','zella_admin_agent_deliveries_summary(uuid[])']) order by 1;`
  expected, by function (the rows come sorted by name, so match each row by its name, never by position):
  `zella_admin_agent_deliveries_summary(uuid[])` `39670a0a9cf1cc2c70d8002f30bd5e98`;
  `zella_dispatch_destination_guard()` `4f212ddbbd84ed4cf6c923a84843f47e`;
  `zella_dispatch_destination_ok(uuid,uuid,text,text)` `7cbefabbb16b2faf013b3413bd3d7ef9`;
  `zella_security_log(uuid,integer,timestamp with time zone)` `7a694e75d6baed82cb8760f094db0419`;
  `zella_sms_destination(text)` `0b8f40ab34fb826c9e231c59169c18f1`.
  The two dispatch functions and `zella_sms_destination` each `{postgres=X/postgres,service_role=X/postgres}`; record
  the other two's grants as the reference.
- `select relacl, relowner::regrole from pg_class where oid = 'public.auto_reload_cap_overrides'::regclass;`
  expected `{postgres=arwdDxtm/postgres,service_role=arwdDxtm/postgres}`, postgres.
- Absent: `select s, to_regprocedure(s) from unnest(array['public.zella_phone_routing_identity_guard()','public.zella_released_number_record()','public.zella_released_number_record_all()','public.zella_released_number_guard()']) s;` all null;
  `select to_regclass('public.released_phone_numbers'), to_regclass('public.released_phone_ids');` both null;
  `select polname from pg_policy where polrelid = 'public.audit_logs'::regclass order by 1;` expected exactly
  `business members can view audit logs`, `zella_mfa_required`.
- `select migration, count(*) from public.zella_function_archive where migration in ('zella_plan_audit_member_reads','zella_delivery_summary_outcomes') group by 1;` no rows.
- `select count(*) from public.zella_migration_values where migration in ('zella_service_role_default_grants','zella_delivery_summary_outcomes');` 0.

## F. Live switches (read; all stay off, no card changes one)
- `select key, value from public.platform_settings where key ~ '_live$' order by 1;` expected every `*_live` false.

## G. Busy check (run again right before each card)
- `select count(*) from pg_stat_activity where state <> 'idle' and xact_start < now() - interval '1 minute';` expected 0.
- Counts only: `select relname, n_live_tup from pg_stat_user_tables where relname in ('business_phone_numbers','audit_logs','assistant_deliveries') order by 1;` record.
