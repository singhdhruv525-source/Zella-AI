-- Rollback of sql/zella_merge_ledger.sql: drops zella_merge_marker_time, zella_customer_merges (with its rows: merge
-- provenance that sql/zella_merge_keeps_opt_out.sql rebuilds from the customer.merged audit records when applied again),
-- the unique key customers (business_id, id) (with its index, also one the owner prebuilt for the file to take over)
-- and zella_evidence_time, each only when that file created it (its "created" record in zella_function_archive). One it found already there is kept. While another function still uses one it
-- created (#726's form file, #728's tie, callbacks or merge file: roll those back first), it refuses (HELPER_IN_USE),
-- changing nothing. Refuses (ROLLBACK_DRIFT), changing nothing, when a function is there but not exactly that file's
-- version. Read committed only (ISOLATION_REQUIRED), under the zella_schema_change lock. Safe to run twice. Run with
-- sql/rollback/run.sh, with the owner's approval.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';   -- customers carries the voice path: never queue behind it (REL-1)

do $$
declare
  v_mk regprocedure := to_regprocedure('public.zella_merge_marker_time(uuid,jsonb)');
  v_et regprocedure := to_regprocedure('public.zella_evidence_time(jsonb,text)');
  c_mk boolean := exists (select 1 from public.zella_function_archive where migration = 'zella_merge_ledger' and signature = 'created: public.zella_merge_marker_time(uuid,jsonb)');
  c_et boolean := exists (select 1 from public.zella_function_archive where migration = 'zella_merge_ledger' and signature = 'created: public.zella_evidence_time(jsonb,text)');
  c_tb boolean := exists (select 1 from public.zella_function_archive where migration = 'zella_merge_ledger' and signature = 'created: table zella_customer_merges');
  c_ky boolean := exists (select 1 from public.zella_function_archive where migration = 'zella_merge_ledger' and signature = 'created: constraint customers_business_id_id_key');
  v_users text;
begin
  if (v_mk is not null and md5(pg_get_functiondef(v_mk)) <> 'f4a0da9805b015bd84fa1830e4cd8f78')
     or (v_et is not null and md5(pg_get_functiondef(v_et)) <> '4be8b3fa9720cedf95afbadd48ab86ee') then
    raise exception 'ROLLBACK_DRIFT: zella_merge_marker_time or zella_evidence_time is not the version sql/zella_merge_ledger.sql made. Nothing was changed.';
  end if;
  -- what else still uses what this file created (the marker helper itself aside, which goes with it)
  select string_agg(distinct p.oid::regprocedure::text, ', ') into v_users from pg_proc p
   where p.prokind in ('f', 'p') and p.oid is distinct from v_mk
     and ((c_mk and p.prosrc like '%zella_merge_marker_time(%')
       or (c_tb and p.prosrc like '%zella_customer_merges%')
       or (c_et and p.oid is distinct from v_et and p.prosrc like '%zella_evidence_time(%'));
  if v_users is not null then
    raise exception 'HELPER_IN_USE: % still use what sql/zella_merge_ledger.sql made (roll those back first). Nothing was changed.', v_users;
  end if;
  if c_mk and v_mk is not null then drop function public.zella_merge_marker_time(uuid, jsonb); end if;
  if c_tb and to_regclass('public.zella_customer_merges') is not null then drop table public.zella_customer_merges; end if;
  if c_ky and exists (select 1 from pg_constraint where conrelid = 'public.customers'::regclass and conname = 'customers_business_id_id_key') then
    alter table public.customers drop constraint customers_business_id_id_key;
  end if;
  if c_et and v_et is not null then drop function public.zella_evidence_time(jsonb, text); end if;
  delete from public.zella_function_archive where migration = 'zella_merge_ledger';
end $$;
commit;
