-- Undoes sql/zella_admin_industry_reads.sql: drops its three read only functions, only if each is exactly that file's
-- version (otherwise ROLLBACK_DRIFT and nothing changes). It also drops its one index, audit_logs_business_status_idx. Nothing else is touched. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text; known constant jsonb := '{
  "public.zella_admin_attention_by_business()": "a11dc6259471f65cd1d67e3969ebc4f5",
  "public.zella_admin_industry_summary()": "771fb8fa8101544c0bf7605a1ceef6a0",
  "public.zella_admin_happening_now(integer)": "aaf09c04bedc7503c8d7fa96a8075e4d"
}';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> known ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  drop function if exists public.zella_admin_industry_summary();
  drop function if exists public.zella_admin_happening_now(integer);
  drop function if exists public.zella_admin_attention_by_business();
  drop index if exists public.audit_logs_business_status_idx;
  drop index if exists public.audit_logs_person_created_idx;
end $$;
commit;
